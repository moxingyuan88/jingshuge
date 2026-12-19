"""Compare TXT structure with a hashed legacy run, without storing paths or text.

Every span is checked against an independent decode of the same input.
Line numbers in the report use the one-based Rust convention. Body counts
use different processing stages and are intentionally excluded from equality.
Optional catalog observations cover only unique whole-line matches and have
no bearing on legacy equality.
"""
from __future__ import annotations

import argparse
from array import array
from collections import Counter
import hashlib
import io
import json
from pathlib import Path, PureWindowsPath
import re
import subprocess
import sys
import time
from typing import Sequence

if __package__:
    from . import run_txt_diagnostics as diag
else:
    import run_txt_diagnostics as diag


DEFAULT_LEGACY = Path("target/local-baseline/legacy-structure/results.json")
DEFAULT_OUTPUT = Path("target/local-baseline/v2-structure")
STAGE = "txt_structure_comparison"
DECISIONS = {
    "repeated_headers", "joined_headers", "duplicate_headings", "repeated_blocks", "recovered_numbers",
    "rejected_candidates", "folded_empty", "numbering_anomalies", "trusted_numbers", "extra_splits",
}
CONTEXT_RULES = ("classic_history", "category_sequence", "short_heading", "table_of_contents")
Failure = diag.DiagnosticFailure


def _check(ok: bool, code: str) -> None:
    if not ok:
        raise Failure(code)


def _json(raw: bytes) -> dict:
    try:
        value = json.loads(raw, object_pairs_hook=diag._unique_object,
                           parse_constant=lambda _: diag._reject("nonfinite_json_number"))
    except (ValueError, UnicodeError, RecursionError) as exc:
        raise Failure("invalid_json") from exc
    _check(type(value) is dict, "invalid_object")
    return value


def _digest(value: object) -> str:
    _check(type(value) is str and re.fullmatch("[0-9a-f]{64}", value), "invalid_digest")
    return value


def _hash_text(value: object) -> str:
    _check(type(value) is str, "invalid_title")
    try:
        return hashlib.sha256(value.encode("utf-8")).hexdigest()
    except UnicodeError as exc:
        raise Failure("invalid_title") from exc


def _number(value: object) -> int | None:
    if value is not None:
        _check(0 < diag._uint(value) <= 2**32 - 1, "invalid_chapter_number")
    return value


def _load_legacy(path: Path) -> tuple[dict, str]:
    try:
        raw = path.read_bytes()
        doc = _json(raw)
        summary, records = doc["summary"], doc["records"]
        _check(type(records) is list and records and type(summary) is dict, "invalid_legacy")
        _check(diag._uint(summary["schemaVersion"]) == 1 and summary["stage"] == "legacy_structure"
               and diag._uint(summary["lineBase"]) == 0, "legacy_version_mismatch")
        for field in ("total", "succeeded", "statisticsMatched", "perVolumeCountsMatched"):
            _check(diag._uint(summary[field]) == len(records), "incomplete_legacy")
        index = {}
        ids = set()
        for r in records:
            _check(type(r) is dict and r["ok"] is True and r["inputHashMatch"] is True
                   and r["inputBytesMatch"] is True and r["postRunHashMatch"] is True
                   and r["unchangedDuringRun"] is True, "unverified_legacy")
            sha = _digest(r["inputSha256"])
            _check(r["postRunSha256"] == sha and sha not in index, "ambiguous_legacy_digest")
            _check(type(r["id"]) is str and re.fullmatch("[0-9]{1,12}", r["id"])
                   and r["id"] not in ids, "invalid_legacy_id")
            ids.add(r["id"])
            diag._uint(r["inputBytes"])
            _check(type(r["loose"]) is bool and type(r["segmentLoose"]) is bool, "invalid_legacy_mode")
            index[sha] = r
        return index, hashlib.sha256(raw).hexdigest()
    except OSError as exc:
        raise Failure("legacy_read_failed") from exc
    except (KeyError, TypeError, IndexError) as exc:
        raise Failure("invalid_legacy") from exc


def _catalog_json(dataset: Path, name: str, book_id: str | None = None) -> dict:
    # The manifest may use Windows separators even on a non-Windows runner.
    _check(type(name) is str and bool(name) and "\0" not in name, "invalid_catalog_path")
    rel = PureWindowsPath(name)
    _check(not rel.anchor and ".." not in rel.parts and rel.suffix.lower() == ".json",
           "invalid_catalog_path")
    path = dataset.joinpath(*rel.parts).resolve(strict=True)
    _check(diag._inside(path, dataset) and path.is_file() and path.suffix.lower() == ".json",
           "catalog_outside_dataset")
    if book_id is not None:
        _check(rel.name.startswith(book_id + "_") and path.name.startswith(book_id + "_"),
               "catalog_filename_mismatch")
    return _json(path.read_bytes())


def _catalog_titles(book: dict, doc: dict) -> list[str]:
    meta, official = book["official"], doc["official"]
    _check(doc["id"] == book["id"] and type(official["book_id"]) is str and official["book_id"]
           and official["book_id"] == meta["book_id"] == book["official_id"], "catalog_id_mismatch")
    _check(meta["catalog_complete"] is True and official["catalog_complete"] is True, "catalog_incomplete")
    volumes = official["volumes"]
    summary = meta["volumes_summary"]
    _check(type(volumes) is list and type(summary) is list and len(volumes) == len(summary),
           "catalog_volume_mismatch")
    titles = []
    for vi, (v, expected) in enumerate(zip(volumes, summary, strict=True), 1):
        chapters = v["chapters"]
        _check(type(chapters) is list and diag._uint(v["index"]) == vi == diag._uint(expected["index"])
               and diag._uint(v["chapter_count"]) == len(chapters) == diag._uint(expected["chapter_count"]),
               "catalog_volume_mismatch")
        for ci, chapter in enumerate(chapters, 1):
            _check(diag._uint(chapter["index"]) == ci
                   and diag._uint(chapter["global_index"]) == len(titles) + 1, "catalog_order_mismatch")
            _check(type(chapter["title"]) is str and chapter["title"].strip(), "invalid_catalog_title")
            titles.append("".join(chapter["title"].split()))
    for source in (meta, official):
        _check(diag._uint(source["volume_count"]) == len(volumes)
               and diag._uint(source["catalog_chapters"]) == len(titles)
               and diag._uint(source["displayed_chapters"]) == len(titles), "catalog_count_mismatch")
    return titles


def _load_catalogs(dataset: Path, index: dict) -> dict[str, list[str]]:
    """Validate all catalog metadata before launching the CLI or replacing reports."""
    try:
        manifest = _catalog_json(dataset, "清单与对照/选书清单.json")
        books = manifest["books"]
        _check(type(books) is list and len(books) == len(index) == diag._uint(manifest["total"]),
               "catalog_manifest_count_mismatch")
        catalogs = {}
        for book in books:
            sha = _digest(book["sha256"])
            _check(sha in index and sha not in catalogs and book["id"] == index[sha]["id"]
                   and diag._uint(book["bytes"]) == index[sha]["inputBytes"], "catalog_manifest_mismatch")
            doc = _catalog_json(dataset, book["official"]["official_file"], book["id"])
            catalogs[sha] = _catalog_titles(book, doc)
        return catalogs
    except (KeyError, TypeError, IndexError, OSError, ValueError, RuntimeError) as exc:
        raise Failure("invalid_catalog_metadata") from exc


def _catalog_check(titles: list[str], text: str, starts: set[int]) -> dict:
    # Counter preserves catalog order. A second occurrence of the normalized
    # line anywhere in the TXT (including a TOC) makes the origin ambiguous.
    unique = {title: None for title, frequency in Counter(titles).items() if frequency == 1}
    with io.StringIO(text, newline=None) as source:
        for line, raw in enumerate(source, 1):
            key = "".join(raw.split())
            if key in unique:
                unique[key] = line if unique[key] is None else 0
    matched = [line for line in unique.values() if line]
    missing = [line for line in matched if line not in starts]
    return {
        "official_chapters": len(titles), "unique_catalog_titles": len(unique),
        "matched_lines": len(matched), "rust_chapter_starts": len(matched) - len(missing),
        "missing_starts": len(missing), "missing_lines": missing,
        "strictly_increasing": all(a < b for a, b in zip(matched, matched[1:])),
    }


def _source(raw: bytes, encoding: str) -> tuple[array, array, str]:
    """Return Rust byte offsets, physical starts of legacy LF lines and independently decoded text."""
    try:
        if raw.startswith(b"\xef\xbb\xbf"):
            label, text = "utf8_bom", raw[3:].decode("utf8")
        elif raw.startswith((b"\xff\xfe", b"\xfe\xff")):
            label = "utf16_le_bom" if raw.startswith(b"\xff\xfe") else "utf16_be_bom"
            text = raw.decode("utf-16")
        else:
            try:
                label, text = "utf8", raw.decode("utf8")
            except UnicodeDecodeError:
                label, text = "gb18030", raw.decode("gb18030")
    except UnicodeError as exc:
        raise Failure("independent_decode_failed") from exc
    _check(label == encoding, "encoding_mismatch")
    utf8 = text.encode("utf8")
    offsets, legacy = array("Q", [0]), array("Q", [1])
    for ending in re.finditer(rb"\r\n?|\n", utf8):
        offsets.append(ending.end())
        if utf8[ending.end() - 1] == 10:
            legacy.append(len(offsets))
    if offsets[-1] != len(utf8):
        offsets.append(len(utf8))
    return offsets, legacy, text


def _legacy_rows(record: dict, physical: array) -> tuple[list, list]:
    """Allow null source lines from synthetic legacy extras, without guessing positions."""
    def line(value):
        if value is None:
            return None
        _check(diag._uint(value) < len(physical), "legacy_line_out_of_range")
        return physical[value]

    volumes, chapters = [], []
    try:
        _check(diag._uint(record["totalLines"]) == len(physical), "legacy_line_count_mismatch")
        _check(type(record["volumes"]) is list and record["volumes"], "invalid_legacy_volumes")
        for v in record["volumes"]:
            _check(type(v["chapters"]) is list, "invalid_legacy_chapters")
            volumes.append((line(v["startLine"]), {
                "name_sha256": _digest(v["nameSha256"]), "chapters": len(v["chapters"]),
            }))
            for c in v["chapters"]:
                chapters.append((line(c["startLine"]), {
                    "title_sha256": _digest(c["titleSha256"]), "number": _number(c["number"]),
                }))
        _check(diag._uint(record["actual"]["volumes"]) == len(volumes)
               and diag._uint(record["actual"]["chapters"]) == len(chapters), "legacy_count_mismatch")
        for rows in (volumes, chapters):
            known = [n for n, _ in rows if n is not None]
            _check(known == sorted(set(known)), "invalid_legacy_order")
        return volumes, chapters
    except (KeyError, TypeError, IndexError) as exc:
        raise Failure("invalid_legacy_structure") from exc


def _rust_rows(book: dict, offsets: array) -> tuple[list, list]:
    volumes, chapters = [], []
    cursor = 1

    def consume(span, *, allow_empty=False):
        nonlocal cursor
        diag._object(span, {"start_line", "end_line_exclusive", "start_byte", "end_byte_exclusive"})
        start, end = diag._uint(span["start_line"]), diag._uint(span["end_line_exclusive"])
        _check(start == cursor and start <= end <= len(offsets) and (allow_empty or end > start),
               "source_line_coverage")
        _check(diag._uint(span["start_byte"]) == offsets[start - 1]
               and diag._uint(span["end_byte_exclusive"]) == offsets[end - 1], "source_byte_coverage")
        cursor = end
        return start

    _check(type(book["volumes"]) is list and book["volumes"], "invalid_volumes")
    for i, v in enumerate(book["volumes"]):
        _check(type(v) is dict, "invalid_volume")
        diag._object(v, {"start_line", "lead", "chapters"} | ({"name"} if "name" in v else set()))
        line = diag._uint(v["start_line"])
        _check(1 <= line <= max(1, len(offsets) - 1) and (i == 0 or line == cursor > volumes[-1][0]),
               "invalid_volume_start")
        consume(v["lead"], allow_empty=True)
        _check(line <= cursor and type(v["chapters"]) is list, "invalid_volume_lead")
        volumes.append((line, {"name_sha256": _hash_text(v.get("name", "")), "chapters": len(v["chapters"])}))
        for c in v["chapters"]:
            _check(type(c) is dict, "invalid_chapter")
            diag._object(c, {"number", "source", "body_units", "context_rule"} | ({"title"} if "title" in c else set()))
            diag._uint(c["body_units"])
            _check(c["context_rule"] is None or c["context_rule"] in CONTEXT_RULES, "invalid_context_rule")
            chapters.append((consume(c["source"]), {
                "title_sha256": _hash_text(c.get("title", "")), "number": _number(c["number"]),
            }))
    _check(cursor == len(offsets), "incomplete_source_coverage")
    return volumes, chapters


def _diff(kind: str, old: list, new: list, counts: Counter) -> list[dict]:
    """Match by source position, so a missing heading cannot shift later comparisons."""
    fields = ("name_sha256", "chapters") if kind == "volume" else ("title_sha256", "number")
    rows = [{"line": None, "legacy_ordinal": i, "legacy": item, "kind": "unknown_legacy_line"}
            for i, (line, item) in enumerate(old, 1) if line is None]
    left = {line: value for line, value in old if line is not None}
    right = dict(new)
    counts.update({
        f"legacy_{kind}s": len(old), f"rust_{kind}s": len(new),
        f"{kind}_unknown_legacy": len(rows), f"{kind}_common": len(left.keys() & right.keys()),
        f"{kind}_legacy_only": len(left.keys() - right.keys()), f"{kind}_rust_only": len(right.keys() - left.keys()),
        f"{kind}_identical": 0, **{f"{kind}_{key}_changes": 0 for key in fields},
    })
    for line in sorted(left.keys() | right.keys()):
        a, b = left.get(line), right.get(line)
        if a == b:
            counts[f"{kind}_identical"] += 1
        elif not a or not b:
            rows.append({"line": line, "kind": "legacy_only" if a else "rust_only", "legacy": a, "rust": b})
        else:
            changes = [key for key in fields if a[key] != b[key]]
            for key in changes:
                counts[f"{kind}_{key}_changes"] += 1
            rows.append({"line": line, "kind": "changed", "fields": changes, "legacy": a, "rust": b})
    return rows


def _compare(result: object, legacy: dict, raw: bytes, catalog: list[str] | None = None) -> dict:
    diag._object(result, {"input_bytes", "encoding", "book"})
    _check(diag._uint(result["input_bytes"]) == len(raw) == legacy["inputBytes"], "input_byte_count_mismatch")
    offsets, physical, text = _source(raw, result["encoding"])
    book = diag._object(result["book"], {
        "total_lines", "decoded_utf8_bytes", "nul_character_count", "strict_count",
        "segment_loose", "loose", "decisions", "volumes",
    })
    _check(diag._uint(book["total_lines"]) == len(offsets) - 1
           and diag._uint(book["decoded_utf8_bytes"]) == offsets[-1]
           and diag._uint(book["nul_character_count"]) == text.count("\0"), "decoded_statistics_mismatch")
    _check(diag._uint(book["strict_count"]) <= book["total_lines"], "invalid_strict_count")
    _check(type(book["segment_loose"]) is bool and type(book["loose"]) is bool, "invalid_mode")
    decisions = diag._object(book["decisions"], DECISIONS)
    old_volumes, old_chapters = _legacy_rows(legacy, physical)
    new_volumes, new_chapters = _rust_rows(book, offsets)
    counts = Counter()
    v_diff = _diff("volume", old_volumes, new_volumes, counts)
    c_diff = _diff("chapter", old_chapters, new_chapters, counts)
    # Count decisions separately from final boundaries. The legacy "folded"
    # excludes empty headings before the first nonempty chapter, so use the
    # pre-fold total instead. Synthetic extras are created after folding.
    extra = legacy.get("extraCounts")
    _check(type(extra) is dict and type(extra.get("dup")) is dict, "invalid_legacy_decisions")
    trace = {
        "repeated_headers": (extra.get("headers"), decisions["repeated_headers"]),
        "joined_headers": (extra.get("joins"), decisions["joined_headers"]),
        "repeated_blocks": (extra["dup"].get("chapters"), decisions["repeated_blocks"]),
        "accepted_before_fold": (extra.get("titles"), len(new_chapters)
                                 + diag._uint(decisions["folded_empty"]) - diag._uint(decisions["extra_splits"])),
    }
    trace_diff = {key: {"legacy": a, "rust": b} for key, (a, b) in trace.items()
                  if diag._uint(a) != diag._uint(b)}
    mode_change = legacy["segmentLoose"] != book["segment_loose"] or legacy["loose"] != book["loose"]
    comparison = {
        "encoding": result["encoding"], "input_bytes": len(raw), "source_coverage_verified": True,
        **{key: book[key] for key in ("total_lines", "decoded_utf8_bytes", "nul_character_count",
                                    "strict_count", "segment_loose", "loose")},
        "legacy_segment_loose": legacy["segmentLoose"], "legacy_loose": legacy["loose"],
        "decisions": {key: diag._uint(decisions[key]) for key in sorted(DECISIONS)},
        "counts": dict(counts), "mode_changed": mode_change, "identical": not (mode_change or v_diff or c_diff or trace_diff),
        "decision_differences": trace_diff,
        "volume_differences": v_diff, "chapter_differences": c_diff,
    }
    if catalog is not None:
        comparison["catalog"] = _catalog_check(catalog, text, {line for line, _ in new_chapters})
    return comparison


def _cli_result(completed: subprocess.CompletedProcess, path: Path) -> dict:
    _check(type(completed.returncode) is int and completed.returncode in (0, 1), "invalid_exit_code")
    _check(completed.stderr in (b"", "") and type(completed.stdout) in (bytes, str), "unexpected_cli_output")
    doc = diag._object(_json(completed.stdout), {"schema_version", "stage", "results"})
    _check(diag._uint(doc["schema_version"]) in (1, 2) and doc["stage"] == "book_structure", "invalid_cli_version")
    _check(type(doc["results"]) is list and len(doc["results"]) == 1, "result_count_mismatch")
    key = "error" if completed.returncode else "result"
    item = diag._object(doc["results"][0], {"path", key})
    _check(item["path"] == str(path), "result_path_mismatch")
    if key == "error":
        if type(item[key]) is dict and item[key].get("code") == "too_many_lines":
            error = diag._object(item[key], {"code", "limit_lines"})
            _check(diag._uint(error["limit_lines"]) > 0, "invalid_line_limit")
            raise Failure("cli_too_many_lines")
        raise Failure("cli_" + diag._validate_error(item[key])["code"])
    if doc["schema_version"] == 2:
        result = item[key]
        _check(isinstance(result, dict) and isinstance(result.get("volumes"), list)
               and isinstance(result.get("diagnostics"), dict), "invalid_cli_outline")
        return {k: v for k, v in result.items() if k not in ("volumes", "diagnostics")}
    return item[key]


def _summary(rows: list[dict], elapsed: float, cli_sha: str, legacy_sha: str, check_catalog: bool) -> dict:
    results = [r["result"] for r in rows if "result" in r]
    totals, decisions = Counter(), Counter()
    for item in results:
        totals.update(item["counts"])
        totals.update({field: item[field] for field in ("input_bytes", "total_lines", "decoded_utf8_bytes",
                                                         "nul_character_count", "strict_count")})
        decisions.update(item["decisions"])
    summary = {
        "schema_version": 1, "stage": STAGE, "line_base": 1,
        "legacy_report_sha256": legacy_sha, "cli_sha256": cli_sha,
        "samples": len(rows), "succeeded": len(results), "failed": len(rows) - len(results),
        "input_sha256_unchanged": sum(r["input_unchanged"] for r in rows),
        "source_coverage_verified": sum(r["source_coverage_verified"] for r in results),
        "books_identical": sum(r["identical"] for r in results),
        "books_different": sum(not r["identical"] for r in results),
        "books_mode_changed": sum(r["mode_changed"] for r in results),
        "books_decisions_equal": sum(not r["decision_differences"] for r in results),
        "books_without_chapters": sum(r["counts"]["rust_chapters"] == 0 for r in results),
        "books_loose": sum(r["loose"] for r in results),
        "elapsed_seconds": round(elapsed, 3),
        "totals": dict(totals), "decisions": dict(decisions),
        "body_comparison": "excluded: legacy cleaned paragraphs and Rust working lengths differ in scope",
    }
    for kind in ("chapter", "volume"):
        summary[f"books_{kind}_boundaries_equal"] = sum(
            not any(r["counts"][f"{kind}_{key}"] for key in ("unknown_legacy", "legacy_only", "rust_only"))
            for r in results
        )
        summary[f"books_{kind}s_identical"] = sum(not r[f"{kind}_differences"] for r in results)
    if check_catalog:
        catalogs = [r["catalog"] for r in results]
        summary["catalog"] = {
            "scope": "unique catalog titles matching a unique whole TXT line after whitespace removal",
            "books_checked": len(catalogs),
            "books_with_matches": sum(c["matched_lines"] > 0 for c in catalogs),
            "books_with_missing": sum(c["missing_starts"] > 0 for c in catalogs),
            "books_out_of_order": sum(not c["strictly_increasing"] for c in catalogs),
            **{key: sum(c[key] for c in catalogs) for key in (
                "official_chapters", "unique_catalog_titles", "matched_lines", "rust_chapter_starts", "missing_starts",
            )},
        }
    return summary


def run_comparison(
    cli: Path, dataset: Path, legacy: Path = DEFAULT_LEGACY, output: Path = DEFAULT_OUTPUT,
    *, runner: diag.Runner = diag.run_cli, check_catalog: bool = False,
) -> dict:
    """Use one process per book to bound payload memory and isolate file failures."""
    started = time.perf_counter()
    cli, dataset, output = diag._paths(cli, dataset, output)
    try:
        legacy = legacy.resolve(strict=True)
        cli_sha = diag._snapshot(cli)[0]
    except (OSError, ValueError, RuntimeError) as exc:
        raise Failure("input_unavailable") from exc
    _check(output != legacy.parent and cli not in (output / "results.json", output / "summary.json"),
           "output_overlaps_input")
    index, legacy_sha = _load_legacy(legacy)
    catalogs = _load_catalogs(dataset, index) if check_catalog else {}
    files = diag.discover_txt(dataset)
    _check(len(files) == len(index), "unexpected_file_count")
    rows, seen = [], set()
    for path in files:
        row = {"sample_id": None, "sha256_before": None, "input_bytes_before": None}
        rows.append(row)
        try:
            sha, size = diag._snapshot(path)
            row.update(sha256_before=sha, input_bytes_before=size)
            _check(sha in index and size == index[sha]["inputBytes"], "legacy_input_mismatch")
            _check(sha not in seen, "duplicate_input_digest")
            seen.add(sha)
            row["sample_id"] = index[sha]["id"]
        except Failure as exc:
            row["error"] = exc.code
        except OSError:
            row["error"] = "input_read_failed"
    for path, row in zip(files, rows, strict=True):
        if "error" in row:
            continue
        try:
            command = [str(cli), "structure", "--json", "--titles", "--", str(path)]
            _check(diag.command_units(command) <= diag.WINDOWS_COMMAND_LIMIT, "command_argument_too_long")
            parsed = _cli_result(runner(command), path)
            raw = path.read_bytes()
            sha = row["sha256_before"]
            _check(hashlib.sha256(raw).hexdigest() == sha, "input_changed")
            row["result"] = _compare(parsed, index[sha], raw, catalogs.get(sha))
            del parsed, raw
        except Failure as exc:
            row["error"] = exc.code
        except subprocess.TimeoutExpired:
            row["error"] = "cli_timeout"
        except OSError:
            row["error"] = "cli_or_source_unavailable"
    for path, row in zip(files, rows, strict=True):
        try:
            after, size = diag._snapshot(path)
        except OSError:
            after, size = None, None
        unchanged = after is not None and after == row["sha256_before"] and size == row["input_bytes_before"]
        row.update(sha256_after=after, input_bytes_after=size, input_unchanged=unchanged)
        if not unchanged:
            row.pop("result", None)
            row["error"] = "input_changed" if after and row["sha256_before"] else "input_read_failed"
    summary = _summary(rows, time.perf_counter() - started, cli_sha, legacy_sha, check_catalog)
    try:
        output.mkdir(parents=True, exist_ok=True)
        _check(output.resolve() == output and not diag._inside(output, dataset), "output_path_changed")
        diag._write_json(output / "results.json", {"summary": summary, "results": rows})
        diag._write_json(output / "summary.json", summary)
    except (OSError, RuntimeError, ValueError) as exc:
        raise Failure("output_write_failed") from exc
    return summary


def main(arguments: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="只读比对 TXT 卷章边界、标题散列和原文范围，输出匿名差异。")
    parser.add_argument("--cli", type=Path, required=True)
    parser.add_argument("--dataset", type=Path, required=True)
    parser.add_argument("--legacy", type=Path, default=DEFAULT_LEGACY, help="旧版结构 results.json")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--check-catalog", action="store_true",
                        help="另核对官方目录与原文均唯一的整行标题，不影响旧版兼容性判定")
    options = parser.parse_args(arguments)
    try:
        summary = run_comparison(options.cli, options.dataset, options.legacy, options.output,
                                 check_catalog=options.check_catalog)
    except Failure as exc:
        print(f"对照失败，错误码 {exc.code}。", file=sys.stderr)
        return 2
    print(json.dumps(summary, ensure_ascii=False, indent=2, allow_nan=False))
    return int(bool(summary["failed"] or summary["books_different"]))


if __name__ == "__main__":
    raise SystemExit(main())
