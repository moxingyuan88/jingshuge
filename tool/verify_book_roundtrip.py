"""Verify decoded TXT, reviewed edits and optional EPUB roundtrips locally.

Run in the repository root. Output must be a NEW directory under target.
Only hashes, validated reason categories, counts and fixed errors leave memory.
Agreement with the selected edits does not measure editorial correctness.
"""
from __future__ import annotations

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import io
import json
from pathlib import Path
import re
import sys
import tempfile
import time
from xml.etree import ElementTree as ET
import zipfile

if __package__:
    from . import run_txt_diagnostics as diag
else:
    import run_txt_diagnostics as diag

Failure = diag.DiagnosticFailure
TARGET = Path(__file__).resolve().parents[1] / "target"
REASONS = frozenset("""
整行网址 站名与网址 推广语与网址 翻页提示 阅读应用推广 社群或推广账号 整理上传声明
拆字水印 独立站点提示 站点记忆提示 站点导航栏 免费阅读广告标题 更新时间与字数记录
浏览器推广提示 独立阅读站名 独立分隔线 同书重复水印 多条水印拼行 多条话术拼行
整行话术 方括号水印块 秒记住水印 行首站名
段尾推广与分页残片 段尾推广水印 段内分页残片
段尾站点网址 自定义广告词 自定义规则 分页残片 网页推广残片 广告标题
""".split()) | {"话术 + 水印特征"}
INVALID_XML = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]")
NS = {
    "oc": "urn:oasis:names:tc:opendocument:xmlns:container",
    "op": "http://www.idpf.org/2007/opf",
    "x": "http://www.w3.org/1999/xhtml",
    "n": "http://www.daisy.org/z3986/2005/ncx/",
    "epub": "http://www.idpf.org/2007/ops",
    "dc": "http://purl.org/dc/elements/1.1/",
}


def check(ok, code):
    if not ok:
        raise Failure(code)


def decode(raw: bytes) -> tuple[str, str]:
    try:
        if raw.startswith(b"\xef\xbb\xbf"):
            return "utf8_bom", raw[3:].decode()
        if raw.startswith(b"\xff\xfe"):
            return "utf16_le_bom", raw[2:].decode("utf-16-le")
        if raw.startswith(b"\xfe\xff"):
            return "utf16_be_bom", raw[2:].decode("utf-16-be")
        try:
            return "utf8", raw.decode()
        except UnicodeDecodeError:
            return "gb18030", raw.decode("gb18030")
    except UnicodeDecodeError as exc:
        raise Failure("decode_failed") from exc


def invoke(cli, path, command, *flags, reject=None):
    args = [str(cli), command, "--json", *flags, "--", str(path)]
    check(diag.command_units(args) <= diag.WINDOWS_COMMAND_LIMIT, "command_too_long")
    response = diag.run_cli(args)
    check(type(response.returncode) is int and response.returncode == int(reject is not None)
          and response.stderr in (b"", ""),
          "expected_xml_refusal" if reject else command + "_failed")
    try:
        data = json.loads(response.stdout, object_pairs_hook=diag._unique_object,
                          parse_constant=lambda _: diag._reject("invalid_number"))
    except (ValueError, UnicodeError, RecursionError) as exc:
        raise Failure("invalid_json") from exc
    diag._object(data, {"schema_version", "stage", "results"})
    stage = "cleanup_review" if command == "review" else "book_export"
    check(diag._uint(data["schema_version"]) == 1 and data["stage"] == stage, "invalid_stage")
    results = data["results"]
    check(type(results) is list and len(results) == 1, "invalid_result_count")
    item = diag._object(results[0], {"path", "error" if reject else "result"})
    check(item["path"] == str(path), "path_mismatch")
    if reject:
        error = diag._object(item["error"], {"code", "message"})
        check(error["code"] == "export_failed" and type(error["message"]) is str
              and "XML" in error["message"] and reject in error["message"], "wrong_xml_error")
        return None
    return item["result"]


def validate_review(data, lines, digest):
    diag._object(data, {"volumes", "chapters", "total", "rows", "fingerprint"})
    check(data["fingerprint"] == digest, "fingerprint_mismatch")
    for key in ("volumes", "chapters"):
        diag._uint(data[key])
    rows = data["rows"]
    check(type(rows) is list and diag._uint(data["total"]) == len(rows), "wrong_review_count")
    edits = {}
    previous = 0
    counts = Counter()
    for row in rows:
        check(type(row) is dict and type(row.get("delete_line")) is bool, "invalid_edit")
        delete = row["delete_line"]
        diag._object(row, {"line", "delete_line", "original", "reason"}
                     | (set() if delete else {"replacement"}))
        number = diag._uint(row["line"])
        check(previous < number <= len(lines), "invalid_edit_order")
        previous = number
        raw = lines[number - 1]
        original = raw.rstrip("\r\n")
        check(original and original == row["original"], "original_line_mismatch")
        reason = row["reason"]
        check(type(reason) is str and reason in REASONS, "unknown_reason")
        counts[reason] += 1
        if delete:
            edits[number] = ""
        else:
            changed = row["replacement"]
            check(type(changed) is str and changed and changed != original
                  and not any(c in changed for c in "\r\n\0"), "invalid_replacement")
            edits[number] = changed + raw[len(original):]
    return edits, dict(sorted(counts.items()))


def expected(lines, edits):
    """Replace entire indexed strings including their own terminator, then concatenate."""
    copy = lines.copy()
    for number, new in edits.items():
        copy[number - 1] = new
    return "".join(copy).encode()


def export(cli, path, dest, digest, applied, *flags, wanted=None, reject=None):
    data = invoke(cli, path, "export", "--fingerprint", digest, "--out", str(dest),
                  *flags, reject=reject)
    if reject:
        check(not dest.exists(), "rejected_export_created_file")
        return None
    diag._object(data, {"output", "applied", "volumes", "chapters", "output_bytes",
                        "source_hash", "output_hash"})
    check(data["output"] == str(dest) and data["source_hash"] == digest, "wrong_export_source")
    for key in ("volumes", "chapters", "applied", "output_bytes"):
        diag._uint(data[key])
    check(data["applied"] == applied, "wrong_applied_count")
    check(dest.is_file() and not dest.is_symlink(), "missing_export")
    actual = dest.read_bytes()
    check(data["output_bytes"] == len(actual) and data["output_hash"] == sha256(actual).hexdigest(),
          "wrong_output_hash")
    if wanted is not None:
        check(actual == wanted, "text_mismatch")
    return data


def verify_epub(path: Path, digest: str, chapters: int):
    """Independently inspect this generator's ZIP, inventory, links and visible reading order."""
    types = {"application/xhtml+xml", "application/x-dtbncx+xml", "text/css"}
    eol = {"r": b"\r", "n": b"\n", "rn": b"\r\n", "end": b""}
    with zipfile.ZipFile(path) as book:
        names = book.namelist()
        check(names and names[0] == "mimetype" and len(names) == len(set(names))
              and book.infolist()[0].compress_type == zipfile.ZIP_STORED
              and book.read("mimetype") == b"application/epub+zip", "bad_zip")
        container = ET.fromstring(book.read("META-INF/container.xml"))
        package = container.find("oc:rootfiles/oc:rootfile", NS)
        check(package is not None and package.get("full-path") == "EPUB/package.opf",
              "bad_container")
        opf = ET.fromstring(book.read("EPUB/package.opf"))
        check(opf.get("version") == "3.0" and
              opf.findtext("op:metadata/dc:identifier", namespaces=NS) == "urn:sha256:" + digest,
              "bad_metadata")
        items = opf.findall("op:manifest/op:item", NS)
        manifest = {item.attrib["id"]: item.attrib["href"] for item in items}
        check(len(items) == len(manifest) == len(set(manifest.values()))
              and all(i.get("id") and i.get("media-type") in types
                      and re.fullmatch(r"[\w.-]+", i.attrib["href"])
                      for i in items), "bad_manifest")
        check(set(names) == {"mimetype", "META-INF/container.xml", "EPUB/package.opf",
                             *("EPUB/" + value for value in manifest.values())}, "manifest_coverage")
        navs = [item.attrib["href"] for item in items if "nav" in item.get("properties", "").split()]
        spine = opf.find("op:spine", NS)
        check(len(navs) == 1 and spine is not None, "missing_navigation")
        ncx_name = manifest[spine.attrib["toc"]]
        media = {i.attrib["href"]: i.attrib["media-type"] for i in items}
        check(media[navs[0]] == "application/xhtml+xml"
              and media[ncx_name] == "application/x-dtbncx+xml", "navigation_media")
        pages = [manifest[ref.attrib["idref"]] for ref in spine.findall("op:itemref", NS)]
        content = {item.attrib["href"] for item in items
                   if item.get("media-type") == "application/xhtml+xml"} - {navs[0]}
        check(pages and len(pages) == len(content) and set(pages) == content, "spine_coverage")
        check(book.testzip() is None, "zip_crc")
        nav = ET.fromstring(book.read("EPUB/" + navs[0]))
        toc = nav.find("x:body/x:nav[@epub:type='toc']", NS)
        check(toc is not None, "missing_toc")
        links = [(a.attrib["href"], a.text) for a in toc.findall(".//x:a", NS)]
        ncx = ET.fromstring(book.read("EPUB/" + ncx_name))
        points = ncx.findall("n:navMap//n:navPoint", NS)
        targets = [(p.find("n:content", NS).attrib["src"], p.findtext("n:navLabel/n:text", namespaces=NS))
                   for p in points]
        check(links and links == targets and all(title for _, title in links)
              and all(p.get("playOrder") == str(i) for i, p in enumerate(points, 1)), "navigation_mismatch")
        body_hash = sha256()
        anchors = {}
        for page in pages:
            tree = ET.fromstring(book.read("EPUB/" + page))
            body = tree.find("x:body", NS)
            check(body is not None and body.get("id") == "start" and len(body), "invalid_body")
            for element in body.iter():
                if "id" in element.attrib:
                    key = page + "#" + element.attrib["id"]
                    check(key not in anchors, "duplicate_anchor")
                    anchors[key] = len(anchors)
            for line in body:
                check(line.tag in {f'{{{NS["x"]}}}p', f'{{{NS["x"]}}}h1'}, "bad_paragraph")
                body_hash.update("".join(line.itertext()).encode())
                body_hash.update(eol[line.attrib["data-eol"]])
        check(all(href in anchors for href, _ in links), "missing_anchor")
        order = [anchors[href] for href, _ in links]
        check(order == sorted(set(order)) and
              sum(h.endswith("#chapter") for h, _ in links) == chapters ==
              sum(h.endswith("#chapter") for h in anchors), "bad_navigation_order")
        check(body_hash.hexdigest() == digest, "xhtml_text_mismatch")
        return {"pages": len(pages), "links": len(links)}


def verify_book(cli, path, scratch, record, epub):
    raw = path.read_bytes()
    record["input_hash"] = sha256(raw).hexdigest()
    encoding, text = decode(raw)
    del raw
    encoded = text.encode()
    digest = sha256(encoded).hexdigest()
    record.update(encoding=encoding, fingerprint=digest)
    review = invoke(cli, path, "review", "--text")
    # newline="" preserves CR, LF and CRLF. str.splitlines() would also split NEL and U+2028.
    with io.StringIO(text, newline="") as source:
        lines = source.readlines()
    edits, reasons = validate_review(review, lines, digest)
    record.update(reviewed=True, reasons=reasons, suggestions=len(edits),
                  deletes=sum(not v for v in edits.values()), lines=len(lines))
    plain = export(cli, path, scratch / "default.txt", digest, 0, wanted=encoded)
    check(all(plain[k] == review[k] for k in ("volumes", "chapters")), "structure_changed")
    record["default_hash"] = plain["output_hash"]
    if edits:
        # Bounded, evenly spread, proper subset when possible. No giant Windows argument.
        keys = list(edits)
        chosen = keys[::max(2, (len(keys) + 127) // 128)]
        subset = {number: edits[number] for number in chosen}
        partial = export(cli, path, scratch / "selected.txt", digest, len(chosen),
                         "--accept", ",".join(map(str, chosen)), wanted=expected(lines, subset))
        check(all(partial[k] == review[k] for k in ("volumes", "chapters")), "selected_outline_changed")
        record.update(selected_hash=partial["output_hash"], selected=len(chosen))
    all_edits = export(cli, path, scratch / "all.txt", digest, len(edits),
                       "--apply-all", wanted=expected(lines, edits))
    check(all(all_edits[k] == review[k] for k in ("volumes", "chapters")), "all_outline_changed")
    record["all_hash"] = all_edits["output_hash"]
    if epub:
        verify_variant(cli, path, scratch, record, digest, encoded, review, 0, cleaned=False)
        verify_variant(cli, path, scratch, record, digest, expected(lines, edits), all_edits,
                       len(edits), cleaned=True)


def verify_variant(cli, path, scratch, record, source_hash, wanted, outline, applied, *, cleaned):
    """Verify original and opt-in cleanup independently against the expected final text."""
    prefix = "cleaned_" if cleaned else ""
    dest = scratch / (prefix + "book.epub")
    final_hash = sha256(wanted).hexdigest()
    invalid = INVALID_XML.search(wanted.decode("utf8"))
    reject = f"U+{ord(invalid[0]):04X}" if invalid else None
    flags = ["--title", "本机验证"]
    if cleaned:
        flags.append("--apply-all")
    receipt = export(cli, path, dest, source_hash, applied, *flags, reject=reject)
    if reject:
        record[prefix + "epub"] = "invalid_xml_rejected"
        return
    check(all(receipt[k] == outline[k] for k in ("volumes", "chapters")), "epub_outline_changed")
    verified = verify_epub(dest, final_hash, outline["chapters"])
    readback = export(cli, dest, scratch / (prefix + "readback.txt"), final_hash, 0, wanted=wanted)
    check(all(readback[k] == outline[k] for k in ("volumes", "chapters")), "readback_outline_changed")
    check(diag._snapshot(dest)[0] == receipt["output_hash"], "epub_changed_on_read")
    verified.update(epub="verified", epub_hash=receipt["output_hash"],
                    readback_hash=readback["output_hash"])
    record.update({prefix + key: value for key, value in verified.items()})


def run_one(cli, path, output, epub):
    record = {}
    try:
        with tempfile.TemporaryDirectory(prefix=".verify-", dir=output) as scratch:
            verify_book(cli, path, Path(scratch), record, epub)
    except Failure as exc:
        record["error"] = exc.code
    except (OSError, ValueError, RuntimeError, KeyError, IndexError, TypeError, AttributeError,
            zipfile.BadZipFile, ET.ParseError, OverflowError):
        record["error"] = "io_or_protocol_failure"
    finally:
        try:
            record["unchanged"] = diag._snapshot(path)[0] == record.get("input_hash")
        except OSError:
            record["unchanged"] = False
        if not record["unchanged"]:
            record.setdefault("error", "source_changed")
    return record


def summarize(records, epub):
    counts = Counter()
    for book in records:
        counts.update(book.get("reasons", {}))
    total = sum(counts.values())
    deleted = sum(r.get("deletes", 0) for r in records)
    return {
        "total": len(records), "succeeded": sum("error" not in r for r in records),
        "unchanged": sum(r["unchanged"] for r in records),
        "errors": dict(Counter(r["error"] for r in records if "error" in r)),
        "reviews_verified": sum("reviewed" in r for r in records),
        "suggestions": total, "deletions": deleted, "inline": total - deleted,
        "by_reason": dict(sorted(counts.items())),
        "books_with_suggestions": sum(bool(r.get("suggestions")) for r in records),
        "default_verified": sum("default_hash" in r for r in records),
        "selected_verified": sum("selected_hash" in r for r in records),
        "selected_edits": sum(r.get("selected", 0) for r in records),
        "all_verified": sum("all_hash" in r for r in records),
        "epub_requested": epub,
        "epub_verified": sum(r.get("epub") == "verified" for r in records),
        "invalid_xml_rejected": sum(r.get("epub") == "invalid_xml_rejected" for r in records),
        "epub_pages": sum(r.get("pages", 0) for r in records),
        "epub_links": sum(r.get("links", 0) for r in records),
        "cleaned_epub_verified": sum(r.get("cleaned_epub") == "verified" for r in records),
        "cleaned_invalid_xml_rejected": sum(
            r.get("cleaned_epub") == "invalid_xml_rejected" for r in records),
        "cleaned_epub_pages": sum(r.get("cleaned_pages", 0) for r in records),
        "cleaned_epub_links": sum(r.get("cleaned_links", 0) for r in records),
    }


def run(cli, dataset, output, count, epub=False, jobs=4):
    started = time.monotonic()
    cli, dataset, output = diag._paths(cli, dataset, output)
    root = TARGET.resolve()
    check(root == TARGET and output != root and diag._inside(output, root), "output_outside_target")
    check(not output.exists(), "fresh_output_required")
    check(1 <= jobs <= 8 and count > 0, "invalid_arguments")
    paths = diag.discover_txt(dataset)
    check(len(paths) == count, "unexpected_input_count")
    before = diag._snapshot(cli)[0]
    output.mkdir(parents=True, exist_ok=False)
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        records = list(pool.map(lambda path: run_one(cli, path, output, epub), paths))
    check(not any(output.iterdir()), "temporary_files_remain")
    summary = summarize(records, epub)
    summary.update(schema_version=1, stage="book_roundtrip", cli_sha256=before,
                   cli_unchanged=diag._snapshot(cli)[0] == before,
                   elapsed_seconds=round(time.monotonic() - started, 3))
    diag._write_json(output / "results.json", {"summary": summary, "results": records})
    diag._write_json(output / "summary.json", summary)
    return summary


def main(argv=None):
    parser = argparse.ArgumentParser(description="只校对导出是否忠实应用建议，不评估误删率。")
    parser.add_argument("--cli", type=Path, required=True)
    parser.add_argument("--dataset", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True, help="target 下尚不存在的报告目录")
    parser.add_argument("--expected-count", type=int, default=100)
    parser.add_argument("--epub", action="store_true", help="另核对原稿和全部采纳两种 EPUB 的清单、目录和正文回读")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args(argv)
    try:
        summary = run(args.cli, args.dataset, args.output, args.expected_count, args.epub, args.jobs)
    except Failure as exc:
        print("核验未完成，错误码 " + exc.code, file=sys.stderr)
        return 2
    except (OSError, RuntimeError, ValueError):
        print("无法准备输入或写入报告。", file=sys.stderr)
        return 2
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    return int(summary["succeeded"] != summary["total"] or not summary["cli_unchanged"])


if __name__ == "__main__":
    sys.exit(main())
