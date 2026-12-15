"""Synthetic structure protocol, alignment, source integrity and privacy tests."""
from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

if __package__:
    from . import compare_txt_structure as compare
else:
    import compare_txt_structure as compare


PRIVATE = "原始标题不可留在报告"
LINES = ["封面😀", PRIVATE, "段落一", "章乙", "正文\x00", "章丙", "尾段"]
RAW = "".join(s + "\r\n" for s in LINES).encode()
OFFSETS = [len("".join(s + "\r\n" for s in LINES[:i]).encode()) for i in range(len(LINES) + 1)]


def digest(text):
    return hashlib.sha256(text.encode() if isinstance(text, str) else text).hexdigest()


def span(start, end):
    return {"start_line": start, "end_line_exclusive": end,
            "start_byte": OFFSETS[start - 1], "end_byte_exclusive": OFFSETS[end - 1]}


def chapter(start, end, n):
    return {"title": LINES[start - 1], "number": n, "context_rule": None,
            "body_units": 998, "source": span(start, end)}


def rust_result():
    return {
        "input_bytes": len(RAW), "encoding": "utf8",
        "book": {
            "total_lines": 7, "decoded_utf8_bytes": len(RAW), "nul_character_count": 1,
            "strict_count": 3, "segment_loose": False, "loose": True,
            "decisions": {field: 0 for field in compare.DECISIONS},
            "volumes": [
                {"start_line": 2, "lead": span(1, 2), "name": PRIVATE,
                 "chapters": [chapter(2, 4, 1), chapter(4, 6, 2)]},
                {"start_line": 6, "lead": span(6, 6), "chapters": [chapter(6, 8, None)]},
            ],
        },
    }


def legacy_record():
    def old_chapter(line, number):
        return {"startLine": line, "number": number, "titleSha256": digest(LINES[line]), "bodyChars": 3}
    return {
        "id": "078", "ok": True, "inputHashMatch": True, "postRunHashMatch": True,
        "inputBytesMatch": True, "unchangedDuringRun": True, "inputBytes": len(RAW),
        "inputSha256": digest(RAW), "postRunSha256": digest(RAW),
        "extraCounts": {"headers": 0, "joins": 0, "titles": 3, "dup": {"chapters": 0}},
        "totalLines": 8, "segmentLoose": False, "loose": True, "actual": {"chapters": 3, "volumes": 2},
        "volumes": [
            {"startLine": 1, "nameSha256": digest(PRIVATE),
             "chapters": [old_chapter(1, 1), old_chapter(3, 2)]},
            {"startLine": 5, "nameSha256": digest(""), "chapters": [old_chapter(5, None)]},
        ],
    }


class StructureComparisonTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.dataset = self.root / "private_dataset"
        self.dataset.mkdir()
        self.input = self.dataset / (PRIVATE + " 书名.TXT")
        self.input.write_bytes(RAW)
        self.output = self.root / "stats"
        self.legacy = self.root / "legacy" / "results.json"
        self.legacy.parent.mkdir()
        self.cli = self.root / "unused CLI.exe"
        self.cli.write_bytes(b"mock")
        self.save([legacy_record()])

    def save(self, records):
        summary = {
            "stage": "legacy_structure", "lineBase": 0, "schemaVersion": 1,
            **dict.fromkeys(("total", "succeeded", "statisticsMatched", "perVolumeCountsMatched"), len(records)),
        }
        self.legacy.write_text(json.dumps({"summary": summary, "records": records}), encoding="utf8")

    def runner(self, arguments):
        self.assertEqual(arguments[:5], [str(self.cli), "structure", "--json", "--titles", "--"])
        self.assertEqual(len(arguments), 6)
        doc = {"schema_version": 1, "stage": "book_structure",
               "results": [{"path": arguments[-1], "result": rust_result()}]}
        return subprocess.CompletedProcess(arguments, 0, json.dumps(doc).encode(), b"")

    def compare(self, runner=None, *, check_catalog=False):
        return compare.run_comparison(self.cli, self.dataset, self.legacy, self.output,
                                      runner=runner or self.runner, check_catalog=check_catalog)

    def catalog(self, modify=None):
        manifest = self.dataset / "清单与对照" / "选书清单.json"
        official = self.dataset / "官方目录" / "078_匿名目录.json"
        manifest.parent.mkdir(exist_ok=True)
        official.parent.mkdir(exist_ok=True)
        meta = {"book_id": "123", "catalog_complete": True, "catalog_chapters": 6,
                "displayed_chapters": 6, "volume_count": 2}
        counts = [{"index": 1, "chapter_count": 3}, {"index": 2, "chapter_count": 3}]
        book = {"id": "078", "sha256": digest(RAW), "bytes": len(RAW), "official_id": "123",
                "official": {**meta, "volumes_summary": counts, "official_file": "官方目录\\078_匿名目录.json"}}
        titles = [[PRIVATE, "章\u3000乙", "尾\t段"], ["章丙", "段落一", "段\u00a0落一"]]
        volumes = [
            {**counts[i], "chapters": [
                {"index": j + 1, "global_index": 3 * i + j + 1, "title": title}
                for j, title in enumerate(group)
            ]} for i, group in enumerate(titles)
        ]
        doc = {"id": "078", "official": {**meta, "volumes": volumes}}
        if modify:
            modify(book, doc)
        manifest.write_text(json.dumps({"total": 1, "books": [book]}), encoding="utf-8-sig")
        official.write_text(json.dumps(doc), encoding="utf8")
        return manifest, official

    def rows(self):
        raw = (self.output / "results.json").read_text(encoding="utf8")
        for value in (PRIVATE, "书名", "尾段", "章丙", "private_dataset", self.root.name):
            self.assertNotIn(value, raw)
        data = json.loads(raw)
        self.assertEqual(data["summary"], json.loads((self.output / "summary.json").read_text(encoding="utf8")))
        return data["results"]

    def test_matching_source_and_hashes_without_storing_text(self):
        summary = self.compare()
        self.assertEqual(summary["source_coverage_verified"], 1)
        self.assertEqual(summary["books_identical"], 1)
        self.assertEqual(summary["totals"]["chapter_identical"], 3)
        self.assertEqual(summary["totals"]["volume_common"], 2)
        row, = self.rows()
        self.assertEqual(row["sample_id"], "078")
        self.assertEqual(row["sha256_before"], row["sha256_after"])
        self.assertEqual(row["result"]["chapter_differences"], [])
        self.assertEqual(row["result"]["volume_differences"], [])

    def test_catalog_optional_and_ignored_by_default(self):
        manifest, _ = self.catalog()
        manifest.write_bytes(b"not JSON")
        self.assertNotIn("catalog", self.compare())
        self.assertNotIn("catalog", self.rows()[0]["result"])
        with self.assertRaisesRegex(compare.Failure, "invalid_json"):
            self.compare(check_catalog=True)

    def test_catalog_missing_out_of_order_and_ambiguous_do_not_change_legacy_equality(self):
        manifest, official = self.catalog()
        before = [p.read_bytes() for p in (manifest, official)]
        summary = self.compare(check_catalog=True)
        self.assertEqual([p.read_bytes() for p in (manifest, official)], before)
        self.assertEqual((summary["books_identical"], summary["books_different"]), (1, 0))
        catalog = self.rows()[0]["result"]["catalog"]
        self.assertEqual(catalog, {
            "official_chapters": 6, "unique_catalog_titles": 4, "matched_lines": 4,
            "rust_chapter_starts": 3, "missing_starts": 1,
            "missing_lines": [7], "strictly_increasing": False,
        })
        for field in ("books_checked", "books_with_matches", "books_with_missing", "books_out_of_order"):
            self.assertEqual(summary["catalog"][field], 1)
        self.assertEqual(summary["catalog"]["matched_lines"], 4)
        self.assertEqual(summary["catalog"]["missing_starts"], 1)

    def test_catalog_requires_exact_whole_lines_unique_in_both_directions(self):
        text = "\t甲\u3000乙\r重复\r\n重\u2009复\n多次\n多次\n多次\r半句结尾\n唯一\n"
        result = compare._catalog_check(["甲乙", "重复", "多次", "结尾", "唯一", "重复标题", "重复标题"], text, {1})
        self.assertEqual(result["matched_lines"], 2)
        self.assertEqual(result["rust_chapter_starts"], 1)
        self.assertEqual(result["missing_lines"], [8])
        self.assertTrue(result["strictly_increasing"])
        self.assertEqual(compare._catalog_check(["甲"], "甲乙\n", set())["matched_lines"], 0)

    def test_invalid_catalog_id_digest_counts_and_order_fail_before_parsing(self):
        self.compare()
        previous = (self.output / "results.json").read_bytes()
        for change in (
            lambda b, d: b.update(sha256="e" * 64),
            lambda b, d: b.update(id="077"),
            lambda b, d: b.update(official_id="456"),
            lambda b, d: d.update(id="077"),
            lambda b, d: b["official"].update(displayed_chapters=5),
            lambda b, d: d["official"].update(catalog_chapters=1),
            lambda b, d: d["official"].update(catalog_complete=False),
            lambda b, d: d["official"]["volumes"][1].update(chapter_count=4),
            lambda b, d: d["official"]["volumes"][1]["chapters"][1].update(global_index=9),
            lambda b, d: d["official"]["volumes"][0]["chapters"][0].update(title=" \u3000"),
        ):
            self.catalog(change)
            with self.assertRaises(compare.Failure):
                self.compare(lambda _: self.fail("must not parse invalid catalog input"), check_catalog=True)
            self.assertEqual(previous, (self.output / "results.json").read_bytes())

    def test_catalog_paths_and_external_links_are_checked_before_read(self):
        for path in ("../078_escape.json", r"C:\outside\078_x.json", "/078_x.json", "078_x.txt"):
            self.catalog(lambda b, d: b["official"].update(official_file=path))
            with self.assertRaisesRegex(compare.Failure, "invalid_catalog_path"):
                self.compare(check_catalog=True)
        _, official = self.catalog()
        outside = self.root / "078_external.json"
        outside.write_bytes(b"not JSON")
        official.unlink()
        try:
            official.symlink_to(outside)
        except OSError:
            # Windows without Developer Mode may not provide file symlinks.
            with patch.object(Path, "resolve", return_value=outside):
                with self.assertRaisesRegex(compare.Failure, "catalog_outside_dataset"):
                    compare._catalog_json(self.dataset, "官方目录/078_匿名目录.json", "078")
        else:
            with self.assertRaisesRegex(compare.Failure, "catalog_outside_dataset"):
                self.compare(check_catalog=True)

    def test_catalog_flag_preserves_success_exit_for_partial_matches(self):
        args = ["--cli", str(self.cli), "--dataset", str(self.dataset), "--check-catalog"]
        summary = {"books_different": 0, "failed": 0, "catalog": {"missing_starts": 2}}
        with patch.object(compare, "run_comparison", return_value=summary) as run:
            with redirect_stdout(io.StringIO()):
                self.assertEqual(compare.main(args), 0)
            self.assertTrue(run.call_args.kwargs["check_catalog"])

    def test_matching_by_digest_independent_of_manifest_order(self):
        other = self.dataset / "a.txt"
        data = RAW.replace("尾段".encode(), "正文".encode())
        other.write_bytes(data)
        record = dict(legacy_record(), id="095", inputSha256=digest(data), postRunSha256=digest(data))
        self.save([legacy_record(), record])
        self.assertEqual(self.compare()["succeeded"], 2)
        self.assertEqual([row["sample_id"] for row in self.rows()], ["095", "078"])

    def test_shifted_boundary_does_not_shift_later_comparisons(self):
        old = legacy_record()
        old["volumes"][0]["chapters"][0]["startLine"] += 1
        self.save([old])
        stats = self.compare()
        self.assertEqual(stats["books_different"], 1)
        self.assertEqual(stats["books_chapter_boundaries_equal"], 0)
        self.assertEqual(stats["totals"]["chapter_identical"], 2)
        diff = self.rows()[0]["result"]["chapter_differences"]
        self.assertEqual([(d["line"], d["kind"]) for d in diff], [(2, "rust_only"), (3, "legacy_only")])

    def test_same_boundaries_with_changed_names_numbers_and_modes(self):
        old = legacy_record()
        old["segmentLoose"] = True
        old["volumes"][0]["nameSha256"] = digest("private_volume")
        old["volumes"][0]["chapters"][1].update(titleSha256=digest("private_title"), number=18)
        self.save([old])
        stats = self.compare()
        self.assertEqual(stats["books_chapter_boundaries_equal"], 1)
        self.assertEqual(stats["books_mode_changed"], 1)
        self.assertEqual(stats["totals"]["volume_name_sha256_changes"], 1)
        diff = self.rows()[0]["result"]["chapter_differences"]
        self.assertEqual(diff[0]["fields"], ["title_sha256", "number"])
        self.assertEqual(diff[0]["line"], 4)

    def test_trace_differences_are_visible_even_when_the_outline_is_unchanged(self):
        old = legacy_record()
        old["extraCounts"].update(headers=1, joins=1, titles=4)
        self.save([old])
        stats = self.compare()
        self.assertEqual(stats["books_identical"], 0)
        self.assertEqual(stats["books_decisions_equal"], 0)
        self.assertEqual(stats["books_chapters_identical"], 1)
        diff = self.rows()[0]["result"]["decision_differences"]
        self.assertEqual(set(diff), {"repeated_headers", "joined_headers", "accepted_before_fold"})
        self.assertEqual(diff["accepted_before_fold"], {"legacy": 4, "rust": 3})

    def test_synthetic_unknown_lines_are_explicit(self):
        old = legacy_record()
        old["volumes"][1]["startLine"] = None
        old["volumes"][1]["chapters"][0]["startLine"] = None
        self.save([old])
        stats = self.compare()
        self.assertEqual(stats["totals"]["chapter_unknown_legacy"], 1)
        self.assertEqual(stats["totals"]["volume_unknown_legacy"], 1)
        self.assertEqual(self.rows()[0]["result"]["chapter_differences"][0]["kind"], "unknown_legacy_line")

    def test_reject_gaps_overlap_wrong_byte_boundary_and_truncation(self):
        for key, value in (("start_line", 3), ("end_line_exclusive", 5), ("start_byte", 2),
                           ("end_byte_exclusive", 17), ("end_line_exclusive", 2)):
            with self.subTest(key=key, value=value):
                current = rust_result()
                current["book"]["volumes"][0]["chapters"][0]["source"][key] = value
                with self.assertRaises(compare.Failure):
                    compare._compare(current, legacy_record(), RAW)
        current = rust_result()
        current["book"]["volumes"][1]["chapters"][0]["source"] = span(6, 7)
        with self.assertRaisesRegex(compare.Failure, "incomplete_source_coverage"):
            compare._compare(current, legacy_record(), RAW)

    def test_contiguous_but_wrong_multibyte_cut_is_rejected(self):
        current = rust_result()
        volume = current["book"]["volumes"][0]
        volume["lead"]["end_byte_exclusive"] -= 1
        volume["chapters"][0]["source"]["start_byte"] -= 1
        with self.assertRaisesRegex(compare.Failure, "source_byte_coverage"):
            compare._compare(current, legacy_record(), RAW)

    def test_decode_boms_cr_and_trailing_line_endings(self):
        text = "卷\r章\r\n尾\n"
        for codec, label, bom in (("utf8", "utf8_bom", b"\xef\xbb\xbf"), ("gb18030", "gb18030", b""),
                                  ("utf-16-le", "utf16_le_bom", b"\xff\xfe"), ("utf-16-be", "utf16_be_bom", b"\xfe\xff")):
            with self.subTest(label=label):
                offsets, mapping, _ = compare._source(bom + text.encode(codec), label)
                self.assertEqual(list(offsets), [0, 4, 9, 13])
                self.assertEqual(list(mapping), [1, 3, 4])
        self.assertEqual(list(compare._source(b"", "utf8")[0]), [0])
        with self.assertRaisesRegex(compare.Failure, "encoding_mismatch"):
            compare._source(RAW, "gb18030")

    def test_invalid_protocol_and_unexpected_strings_do_not_escape(self):
        def bad(arguments):
            completed = self.runner(arguments)
            completed.stdout = completed.stdout.replace(b'"strict_count": 3', b'"secret": "private_dataset"')
            return completed
        self.assertEqual(self.compare(bad)["failed"], 1)
        self.assertEqual(self.rows()[0]["error"], "unexpected_fields")
        for data in (b'{"key":1,"key":2}', b'[1]', b'{"x":NaN}', b'not JSON'):
            with self.assertRaises(compare.Failure):
                compare._json(data)

    def test_untrusted_paths_errors_and_exit_codes_are_rejected(self):
        for code, value in ((1, {"error": {"code": PRIVATE}}), (0, {"result": {}}), (2, {})):
            data = {"schema_version": 1, "stage": "book_structure",
                    "results": [{"path": str(self.input) if code else PRIVATE, **value}]}
            completed = subprocess.CompletedProcess([], code, json.dumps(data).encode(), b"")
            with self.assertRaises(compare.Failure) as exc:
                compare._cli_result(completed, self.input)
            self.assertNotIn(PRIVATE, str(exc.exception))

    def test_changed_input_discards_comparison(self):
        def mutate(arguments):
            completed = self.runner(arguments)
            self.input.write_bytes(b"changed")
            return completed
        self.assertEqual(self.compare(mutate)["input_sha256_unchanged"], 0)
        row, = self.rows()
        self.assertEqual(row["error"], "input_changed")
        self.assertNotIn("result", row)

    def test_missing_or_duplicate_legacy_hashes_never_create_false_matches(self):
        self.input.write_bytes(b"synthetic mutation")
        self.assertEqual(self.compare(lambda _: self.fail("must not parse an unknown hash"))["failed"], 1)
        self.assertEqual(self.rows()[0]["error"], "legacy_input_mismatch")
        self.save([legacy_record(), dict(legacy_record(), id="088")])
        with self.assertRaisesRegex(compare.Failure, "ambiguous_legacy_digest"):
            self.compare()

    def test_protected_inputs_and_invalid_legacy_preserve_previous_report(self):
        self.compare()
        saved = (self.output / "results.json").read_bytes()
        for output in (self.dataset, self.dataset / "subdir", self.legacy.parent):
            with self.assertRaises(compare.Failure):
                compare.run_comparison(self.cli, self.dataset, self.legacy, output, runner=self.runner)
        self.save([dict(legacy_record(), id=PRIVATE)])
        with self.assertRaisesRegex(compare.Failure, "invalid_legacy_id"):
            self.compare()
        self.assertEqual(saved, (self.output / "results.json").read_bytes())
        self.assertEqual(self.input.read_bytes(), RAW)

    def test_cli_distinguishes_differences_failures_and_invalid_setup(self):
        args = ["--cli", str(self.cli), "--dataset", str(self.dataset)]
        for failed, different, expected in ((0, 0, 0), (0, 1, 1), (1, 0, 1)):
            with patch.object(compare, "run_comparison", return_value={"failed": failed, "books_different": different}):
                with redirect_stdout(io.StringIO()):
                    self.assertEqual(compare.main(args), expected)
        with patch.object(compare, "run_comparison", side_effect=compare.Failure("invalid_legacy")):
            with redirect_stderr(io.StringIO()) as errors:
                self.assertEqual(compare.main(args), 2)
            self.assertNotIn(str(self.dataset), errors.getvalue())


if __name__ == "__main__":
    unittest.main()
