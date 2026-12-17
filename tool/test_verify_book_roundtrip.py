"""All synthetic. Never launch a local CLI or read a user's books in this suite."""
from contextlib import redirect_stderr, redirect_stdout
from hashlib import sha256
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile

if __package__:
    from . import verify_book_roundtrip as verify
else:
    import verify_book_roundtrip as verify

PRIVATE = "合成私有内容"
SOURCE = PRIVATE + "\u2028原段落\r\n---\r独有内容（本章未完）仍在。\n结尾"
HASH = sha256(SOURCE.encode()).hexdigest()


def review():
    return {
        "fingerprint": HASH, "volumes": 1, "chapters": 0, "total": 2,
        "rows": [
            {"line": 2, "reason": "独立分隔线", "delete_line": True, "original": "---"},
            {"line": 3, "reason": "段内分页残片", "delete_line": False,
             "original": "独有内容（本章未完）仍在。", "replacement": "独有内容仍在。"},
        ],
    }


def synthetic_cli(args):
    assert args[2] == "--json" and args[-2] == "--"
    if args[1] == "review":
        assert "--text" in args
        stage = "cleanup_review"
        result = review()
    else:
        stage = "book_export"
        assert args[args.index("--fingerprint") + 1] == HASH
        path = Path(args[args.index("--out") + 1])
        text, applied = SOURCE, 0
        if "--accept" in args:
            assert args[args.index("--accept") + 1] == "2"
            text, applied = SOURCE.replace("---\r", ""), 1
        elif "--apply-all" in args:
            text, applied = SOURCE.replace("---\r", "").replace("（本章未完）", ""), 2
        raw = text.encode()
        path.write_bytes(raw)
        result = {"output": str(path), "output_bytes": len(raw), "applied": applied,
                  "source_hash": HASH, "output_hash": sha256(raw).hexdigest(),
                  "volumes": 1, "chapters": 0}
    document = {"schema_version": 1, "stage": stage, "results": [{"path": args[-1], "result": result}]}
    return subprocess.CompletedProcess(args, 0, json.dumps(document).encode(), b"")


class RoundtripTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.target = self.root / "target"
        self.output = self.target / "new"
        self.dataset = self.root / "data"
        self.dataset.mkdir()
        self.book = self.dataset / (PRIVATE + ".txt")
        self.book.write_bytes(b"\xef\xbb\xbf" + SOURCE.encode())
        self.cli = self.root / "cli"
        self.cli.write_bytes(b"fake")
        replacement = patch.object(verify, "TARGET", self.target)
        replacement.start()
        self.addCleanup(replacement.stop)

    def main(self, runner=synthetic_cli, count=1):
        args = ["--cli", str(self.cli), "--dataset", str(self.dataset), "--output", str(self.output),
                "--expected-count", str(count), "--jobs", "1"]
        captured = io.StringIO()
        with redirect_stdout(captured), redirect_stderr(captured), patch.object(verify.diag, "run_cli", runner):
            code = verify.main(args)
        self.assertNotIn(PRIVATE, captured.getvalue())
        self.assertNotIn(str(self.root), captured.getvalue())
        return code

    def report(self):
        self.assertEqual({p.name for p in self.output.iterdir()}, {"summary.json", "results.json"})
        for path in self.output.iterdir():
            text = path.read_text(encoding="utf8")
            self.assertNotIn(PRIVATE, text)
            self.assertNotIn(str(self.root), text)
            self.assertNotIn("独有内容", text)
        return json.loads((self.output / "summary.json").read_text(encoding="utf8"))

    def test_success_verifies_three_modes_redacts_and_removes_scratch(self):
        self.assertEqual(self.main(), 0)
        summary = self.report()
        self.assertEqual(summary["succeeded"], 1)
        self.assertEqual(summary["unchanged"], 1)
        self.assertEqual(summary["by_reason"], {"独立分隔线": 1, "段内分页残片": 1})
        for key in ("selected_verified", "default_verified", "all_verified", "selected_edits"):
            self.assertEqual(summary[key], 1)
        self.assertEqual(self.book.read_bytes(), b"\xef\xbb\xbf" + SOURCE.encode())

    def test_roundtrip_accepts_the_legacy_and_trailing_watermark_reasons(self):
        for reason in (
            "整行话术",
            "多条话术拼行",
            "多条水印拼行",
            "浏览器推广提示",
            "秒记住水印",
            "方括号水印块",
            "行首站名",
            "话术 + 水印特征",
            "段尾站点网址",
            "自定义广告词",
            "自定义规则",
        ):
            self.assertIn(reason, verify.REASONS)

    def test_equal_text_does_not_excuse_lost_chapters_in_a_selected_export(self):
        def changed(args):
            response = synthetic_cli(args)
            if "--accept" in args:
                doc = json.loads(response.stdout)
                doc["results"][0]["result"]["chapters"] += 1
                response.stdout = json.dumps(doc).encode()
            return response

        self.assertEqual(self.main(changed), 1)
        self.assertEqual(self.report()["errors"], {"selected_outline_changed": 1})

    def test_fresh_output_required_and_no_reads_for_bad_count(self):
        self.assertEqual(self.main(count=2), 2)
        self.assertFalse(self.output.exists())
        self.output.mkdir(parents=True)
        (self.output / "keep").write_bytes(b"original")
        self.assertEqual(self.main(), 2)
        self.assertEqual((self.output / "keep").read_bytes(), b"original")

    def test_rejects_output_inside_dataset_or_outside_target(self):
        for output in (self.dataset / "out", self.root / "out", self.target):
            self.output = output
            self.assertEqual(self.main(), 2)
            self.assertFalse(output.exists())

    def test_disagreement_even_with_consistent_hash_fails_one_book_only(self):
        (self.dataset / "a.txt").write_bytes(SOURCE.encode())

        def wrong(args):
            result = synthetic_cli(args)
            if args[-1].endswith("a.txt") and "--apply-all" in args:
                parsed = json.loads(result.stdout)
                receipt = parsed["results"][0]["result"]
                Path(receipt["output"]).write_bytes(b"lost")
                receipt.update(output_hash=sha256(b"lost").hexdigest(), output_bytes=4)
                result.stdout = json.dumps(parsed).encode()
            return result

        self.assertEqual(self.main(wrong, 2), 1)
        report = self.report()
        self.assertEqual(report["succeeded"], 1)
        self.assertEqual(report["errors"], {"text_mismatch": 1})
        self.assertEqual(report["unchanged"], 2)

    def test_post_run_source_change_is_detected(self):
        def changed(args):
            if "--apply-all" in args:
                self.book.write_bytes(b"new")
            return synthetic_cli(args)

        self.assertEqual(self.main(changed), 1)
        self.assertEqual(self.report()["unchanged"], 0)

    def test_decode_matches_bom_and_fallback_contract(self):
        for expected, prefix, encoding in (
            ("utf8", b"", "utf8"), ("utf8_bom", b"\xef\xbb\xbf", "utf8"),
            ("utf16_le_bom", b"\xff\xfe", "utf-16-le"),
            ("utf16_be_bom", b"\xfe\xff", "utf-16-be"), ("gb18030", b"", "gb18030"),
        ):
            self.assertEqual(verify.decode(prefix + SOURCE.encode(encoding)), (expected, SOURCE))
        for invalid in (b"\xff\xfe\x00", b"\xfe\xff\x00", b"\xef\xbb\xbf\xff"):
            with self.assertRaises(verify.Failure):
                verify.decode(invalid)

    def test_rejects_invalid_or_private_edits_and_wrong_fingerprint(self):
        lines = io.StringIO(SOURCE, newline="").readlines()
        for changes in ({"line": 2}, {"line": -1}, {"line": 5}, {"line": True},
                        {"original": PRIVATE}, {"reason": PRIVATE}, {"delete_line": 0},
                        {"replacement": "a\nb"}, {"replacement": ""}):
            data = review()
            data["rows"][1].update(changes)
            with self.assertRaises(verify.Failure) as failure:
                verify.validate_review(data, lines, HASH)
            self.assertNotIn(PRIVATE, str(failure.exception))
        with self.assertRaisesRegex(verify.Failure, "fingerprint_mismatch"):
            verify.validate_review(review(), lines, "wrong")

    def test_zero_edits_and_last_line_keep_previous_line_terminator(self):
        lines = ["甲\r", "\r\n", "乙\n", "末行"]
        self.assertEqual(verify.expected(lines, {}), "".join(lines).encode())
        self.assertEqual(verify.expected(lines, {4: ""}), "甲\r\r\n乙\n".encode())

    def test_invalid_cli_protocol_does_not_persist_arbitrary_errors(self):
        for status, stdout, stderr in ((0, b'{"k":1,"k":1}', b""), (2, PRIVATE.encode(), b""),
                                       (0, b"{}", PRIVATE.encode()), (0, b'{"k":NaN}', b"")):
            outcome = subprocess.CompletedProcess([], status, stdout, stderr)
            with patch.object(verify.diag, "run_cli", return_value=outcome):
                with self.assertRaises(verify.Failure) as failure:
                    verify.invoke(self.cli, self.book, "review")
                self.assertNotIn(PRIVATE, str(failure.exception))

    def test_only_matching_invalid_xml_refusal_without_created_file_is_allowed(self):
        dest = self.root / "fake.epub"
        error = {"code": "export_failed", "message": "XML U+0000"}
        doc = {"schema_version": 1, "stage": "book_export",
               "results": [{"path": str(self.book), "error": error}]}
        response = subprocess.CompletedProcess([], 1, json.dumps(doc).encode(), b"")
        with patch.object(verify.diag, "run_cli", return_value=response):
            self.assertIsNone(verify.export(self.cli, self.book, dest, HASH, 0, reject="U+0000"))
            with self.assertRaisesRegex(verify.Failure, "wrong_xml_error"):
                verify.export(self.cli, self.book, dest, HASH, 0, reject="U+001B")
            dest.write_bytes(b"partial")
            with self.assertRaisesRegex(verify.Failure, "rejected_export_created_file"):
                verify.export(self.cli, self.book, dest, HASH, 0, reject="U+0000")


    def test_cleaned_epub_uses_original_fingerprint_then_revised_text_and_structure(self):
        original = self.book
        path, digest = self.package()
        raw = "标题\r\n正文".encode()
        output = {"chapters": 1, "volumes": 1, "output_hash": sha256(path.read_bytes()).hexdigest()}
        record = {"unchanged": True}
        with patch.object(verify, "export", side_effect=[output, {**output, "output_hash": digest}]) as writer:
            path.rename(self.root / "cleaned_book.epub")
            verify.verify_variant(self.cli, original, self.root, record, HASH, raw, output, 2, cleaned=True)
            first, second = writer.call_args_list
            self.assertEqual(first.args[3:5], (HASH, 2))
            self.assertIn("--apply-all", first.args)
            self.assertEqual(second.args[3:5], (digest, 0))
            self.assertEqual(second.kwargs["wanted"], raw)
        self.assertEqual(record["cleaned_readback_hash"], digest)
        totals = verify.summarize([record], True)
        self.assertEqual(totals["cleaned_epub_verified"], 1)
        self.assertEqual(totals["epub_verified"], 0)

    def test_cleaned_epub_bad_structure_or_invalid_xml_is_not_success(self):
        record = {"unchanged": True}
        with patch.object(verify, "export", return_value={"chapters": 0, "volumes": 1}) as writer:
            verify.verify_variant(self.cli, self.book, self.root, record, HASH, b"ab\x00", review(), 1, cleaned=True)
            self.assertEqual(writer.call_args.kwargs["reject"], "U+0000")
            self.assertEqual(verify.summarize([record], True)["cleaned_invalid_xml_rejected"], 1)
            with self.assertRaisesRegex(verify.Failure, "epub_outline_changed"):
                verify.verify_variant(self.cli, self.book, self.root, {}, HASH, b"text",
                                      {"chapters": 1, "volumes": 1}, 1, cleaned=True)

    def package(self, *, changes=None, extra=False):
        ns = verify.NS
        digest = sha256("标题\r\n正文".encode()).hexdigest()
        contents = {
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": f'<container xmlns="{ns["oc"]}"><rootfiles>'
                '<rootfile full-path="EPUB/package.opf"/></rootfiles></container>',
            "EPUB/package.opf": f'<package xmlns="{ns["op"]}" version="3.0"><metadata>'
                f'<dc:identifier xmlns:dc="{ns["dc"]}">urn:sha256:{digest}</dc:identifier>'
                '</metadata><manifest><item id="nav" properties="nav" href="nav.xhtml" '
                'media-type="application/xhtml+xml"/><item id="ncx" href="toc.ncx" '
                'media-type="application/x-dtbncx+xml"/><item id="p1" href="p1.xhtml" '
                'media-type="application/xhtml+xml"/></manifest><spine toc="ncx">'
                '<itemref idref="p1"/></spine></package>',
            "EPUB/nav.xhtml": f'<html xmlns="{ns["x"]}" xmlns:epub="{ns["epub"]}">'
                '<body><nav epub:type="toc"><ol><li><a href="p1.xhtml#chapter">标题</a>'
                '</li></ol></nav></body></html>',
            "EPUB/toc.ncx": f'<ncx xmlns="{ns["n"]}"><navMap><navPoint playOrder="1">'
                '<navLabel><text>标题</text></navLabel><content src="p1.xhtml#chapter"/>'
                '</navPoint></navMap></ncx>',
            "EPUB/p1.xhtml": f'<html xmlns="{ns["x"]}"><body id="start">'
                '<h1 id="chapter" data-eol="rn">标题</h1><p data-eol="end">正文</p></body></html>',
        }
        path = self.root / "test.epub"
        with zipfile.ZipFile(path, "w") as book:
            for name, data in contents.items():
                if changes and name in changes:
                    data = data.replace(*changes[name])
                book.writestr(name, data.encode())
            if extra:
                book.writestr("EPUB/hidden.xhtml", b"unused")
        return path, digest

    def test_independent_epub_reader_checks_exact_text_and_eol(self):
        self.assertEqual(verify.verify_epub(*self.package(), 1), {"pages": 1, "links": 1})
        for change in (("正文", "另一份"), ('data-eol="rn"', 'data-eol="n"')):
            with self.assertRaisesRegex(verify.Failure, "xhtml_text_mismatch"):
                verify.verify_epub(*self.package(changes={"EPUB/p1.xhtml": change}), 1)

    def test_manifest_navigation_and_anchor_coverage(self):
        with self.assertRaisesRegex(verify.Failure, "manifest_coverage"):
            verify.verify_epub(*self.package(extra=True), 1)
        for name, change, reason in (
            ("EPUB/package.opf", ('<itemref idref="p1"/>', ""), "spine_coverage"),
            ("EPUB/toc.ncx", ("标题", "不一致"), "navigation_mismatch"),
            ("EPUB/p1.xhtml", ('id="chapter"', 'id="missing"'), "missing_anchor"),
            ("EPUB/package.opf", ("application/x-dtbncx+xml", "text/css"), "navigation_media"),
        ):
            with self.assertRaisesRegex(verify.Failure, reason):
                verify.verify_epub(*self.package(changes={name: change}), 1)


if __name__ == "__main__":
    unittest.main()
