"""Only synthetic fixtures and mocked example processes. No private input is opened."""
from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import io
import json
import subprocess
import unittest
from unittest.mock import patch

if __package__:
    from . import check_heading_suggestions as tool
    from . import test_compare_txt_structure as fixtures
else:
    import check_heading_suggestions as tool
    import test_compare_txt_structure as fixtures


B = {"line": 3, "number": 2, "kind": "B"}
A = {"line": 7, "number": 1, "kind": "A"}
NO_GAPS = {"encoding": "utf8", "catalog": {"missing_lines": []}}


def reply(rows):
    return subprocess.CompletedProcess([], 0, json.dumps({"suggestions": rows}).encode(), b"")


class SuggestionTests(unittest.TestCase):
    def prepare(self, zero=False, repeats=False):
        lines = [*fixtures.LINES]
        lines[2], lines[6] = "雾站手簿 纸鸢测潮（２）", "铜铃一记 墙角"
        if repeats:
            lines[0] = "雾站手簿\t纸鸢测潮（２）"
        raw = "".join(line + "\r\n" for line in lines).encode()
        offsets = [len("".join(t + "\r\n" for t in lines[:i]).encode()) for i in range(8)]
        self.enterContext(patch.multiple(fixtures, LINES=lines, RAW=raw, OFFSETS=offsets))
        case = fixtures.StructureComparisonTests()
        case.setUp()
        self.addCleanup(case.doCleanups)
        self.case = case

        def catalog(_, doc):
            volumes = doc["official"]["volumes"]
            volumes[0]["chapters"][2].update(title="铜铃一记　墙角")
            if repeats:
                volumes[1]["chapters"][1].update(title="铜铃一记\t墙角")
                volumes[1]["chapters"][2].update(title="雾站手簿\u00a0纸鸢测潮（２）")

        _, self.official = case.catalog(catalog)
        if zero:
            old, rust = fixtures.legacy_record(), fixtures.rust_result()
            old["volumes"] = [{"startLine": 0, "nameSha256": fixtures.digest(""), "chapters": []}]
            old["actual"].update(volumes=1, chapters=0)
            old["extraCounts"]["titles"] = 0
            case.save([old])
            rust["book"]["volumes"] = [{"start_line": 1, "lead": fixtures.span(1, 8), "chapters": []}]
            with patch.object(fixtures, "rust_result", return_value=rust):
                case.compare(check_catalog=True)
        else:
            case.compare(check_catalog=True)
        self.comparison = case.output / "results.json"
        self.args = ["--cli", str(case.cli), "--dataset", str(case.dataset), "--expected-count", "1",
                     "--comparison", str(self.comparison), "--legacy", str(case.legacy)]

    def run_example(self, runner):
        case = self.case
        return tool.verify(case.cli, case.dataset, self.comparison, case.legacy, expected_count=1, runner=runner)

    def test_only_anonymous_totals_one_path_argument_and_zero_writes(self):
        self.prepare()
        def snapshot():
            return {p: p.read_bytes() for p in self.case.root.rglob("*") if p.is_file()}

        before = snapshot()
        out, err = io.StringIO(), io.StringIO()
        with patch.object(tool.diag, "run_cli", return_value=reply([B, A])) as call:
            with redirect_stdout(out), redirect_stderr(err):
                self.assertEqual(tool.main(self.args), 0)
        call.assert_called_once_with([str(self.case.cli), str(self.case.input)])
        self.assertEqual(snapshot(), before)
        summary = json.loads(out.getvalue())
        total = summary["all"]
        self.assertEqual((total["suggestions"], total["gap_hits"], total["outside_gaps"]), (2, 1, 1))
        self.assertEqual((total["gap_lines"], total["gaps_remaining"]), (1, 0))
        self.assertEqual(total["by_kind"]["A"]["gap_hits"], 1)
        self.assertEqual(total["by_kind"]["B"]["outside_gaps"], 1)
        self.assertEqual(total["outside_breakdown"], {
            "catalog_repeated": 0, "text_repeated_only": 0, "absent_from_catalog": 1})
        self.assertEqual(summary["zero_chapter"]["books"], 0)
        self.assertEqual(sum(summary["zero_chapter"]["outside_breakdown"].values()), 0)
        self.assertEqual(err.getvalue(), "")
        for private in (self.case.root.name, fixtures.PRIVATE, "铜铃一记", "纸鸢测潮", "missing_lines",
                        "sample_id", fixtures.digest(fixtures.RAW), "private_dataset"):
            self.assertNotIn(private, json.dumps(summary, ensure_ascii=False))

    def test_zero_chapter_subset_counts_books_once_and_empty_results_keep_all_gaps(self):
        self.prepare(zero=True)
        full = self.run_example(lambda _: reply([B, A]))
        self.assertEqual(full["zero_chapter"], full["all"])
        self.assertEqual(full["zero_chapter"]["books_with_suggestions"], 1)
        self.assertEqual(full["zero_chapter"]["gap_hits"], 1)
        empty = self.run_example(lambda _: reply([]))["zero_chapter"]
        self.assertEqual(empty["books_with_suggestions"], 0)
        self.assertEqual(empty["gap_lines"], empty["gaps_remaining"])

    def test_zero_chapter_repeats_are_counted_by_kind_and_against_their_own_catalog(self):
        self.prepare(zero=True, repeats=True)
        result = self.run_example(lambda _: reply([B, A]))
        self.assertEqual(result["all"], result["zero_chapter"])
        total = result["zero_chapter"]
        self.assertEqual(total["outside_breakdown"], {
            "catalog_repeated": 1, "text_repeated_only": 1, "absent_from_catalog": 0})
        self.assertEqual(total["by_kind"]["A"]["outside_breakdown"]["catalog_repeated"], 1)
        self.assertEqual(total["by_kind"]["B"]["outside_breakdown"]["text_repeated_only"], 1)
        self.assertEqual(sum(total["outside_breakdown"].values()), total["outside_gaps"])

    def test_catalog_repeats_take_priority_and_text_repeat_may_follow_the_suggestion(self):
        text = "重复　项\r重复项\n独一项\r\n独一\t项\n未入目录\n未入目录"
        titles = ["重复项", "重复项", "独一项"]
        rows = [("A", "重复项"), ("A", "重复项"), ("B", "独一项"), ("B", "未入目录")]
        self.assertEqual(tool._outside(text, titles, rows), {
            ("A", "catalog_repeated"): 2, ("B", "text_repeated_only"): 1, ("B", "absent_from_catalog"): 1})
        with self.assertRaisesRegex(tool.Failure, "unexplained_unique_title"):
            tool._outside("唯一 整行\n", ["唯一整行"], [("A", "唯一整行")])
        with self.assertRaisesRegex(tool.Failure, "outside_total_mismatch"):
            tool._summary([tool.Counter({("A", False): 1})])

    def test_no_extra_classification_for_empty_or_fully_overlapping_suggestions(self):
        self.prepare()
        with patch.object(tool, "_outside", side_effect=AssertionError("unexpected second scan")):
            for rows in ([], [A]):
                result = self.run_example(lambda _: reply(rows))
                self.assertEqual(result["all"]["outside_gaps"], 0)

    def test_strict_protocol_typed_fields_monotone_lines_and_source_patterns(self):
        self.prepare()
        for rows in (None, [A, B], [B, B], [dict(B, title=fixtures.PRIVATE)], [dict(A, line=0)],
                     [dict(A, line=8)], [dict(B, line=True)], [dict(B, kind="C")], [dict(B, kind="A")],
                     [dict(A, number=False)], [dict(B, number=0)], [dict(B, number=3)], [dict(B, line=5)]):
            with self.subTest(rows=rows), self.assertRaises(tool.Failure):
                tool._suggestions(reply(rows), fixtures.RAW, fixtures.legacy_record(), NO_GAPS, [])

    def test_mixed_endings_map_legacy_lf_to_physical_lines_and_protect_both_boundaries(self):
        raw = "前言\r卷前\r\n铜铃一记 墙角\n雾站手簿 纸鸢测潮（二）\r铜铃一记 新题".encode()
        old = fixtures.legacy_record()
        old["totalLines"] = 3
        old["volumes"] = [{"startLine": 1, "nameSha256": fixtures.digest("卷"),
                           "chapters": [{"startLine": 2, "number": 2, "titleSha256": fixtures.digest("章")}]}]
        old["actual"].update(volumes=1, chapters=1)
        for row in (dict(A, line=3), dict(B, line=4)):
            with self.assertRaisesRegex(tool.Failure, "existing_boundary"):
                tool._suggestions(reply([row]), raw, old, NO_GAPS, [])
        book = tool._suggestions(reply([dict(A, line=5)]), raw, old, NO_GAPS, [])
        self.assertEqual(book["A", "absent_from_catalog"], 1)

    def test_changed_source_or_catalog_report_is_rejected_before_launch(self):
        self.prepare()
        data = json.loads(self.comparison.read_bytes())
        data["results"][0]["result"]["catalog"]["missing_lines"] = [3]
        self.comparison.write_text(json.dumps(data), encoding="utf8")
        with self.assertRaisesRegex(tool.Failure, "catalog_replay_mismatch"):
            self.run_example(lambda _: self.fail("invalid report must not launch the example"))
        self.case.input.write_bytes(b"different")
        with self.assertRaisesRegex(tool.Failure, "unexpected_or_duplicate_input"):
            self.run_example(lambda _: self.fail("changed input must not launch the example"))

    def test_changed_file_example_and_reports_fail_post_check(self):
        self.prepare()
        for file in (self.case.input, self.case.cli, self.comparison, self.case.legacy):
            original = file.read_bytes()

            def change(_):
                file.write_bytes(original + b" ")
                return reply([])

            with self.subTest(file=file.name), self.assertRaisesRegex(tool.Failure, "changed"):
                self.run_example(change)
            file.write_bytes(original)

    def test_catalog_or_dataset_changed_during_the_example_is_not_a_valid_run(self):
        self.prepare()

        def change_catalog(_):
            doc = json.loads(self.official.read_bytes())
            doc["official"]["volumes"][0]["chapters"][2]["title"] = "不同的目录项"
            self.official.write_text(json.dumps(doc), encoding="utf8")
            return reply([A])

        def add_file(_):
            (self.case.dataset / "追加书稿.txt").write_text("新书", encoding="utf8")
            return reply([])

        original = self.official.read_bytes()
        with self.assertRaisesRegex(tool.Failure, "catalog_changed"):
            self.run_example(change_catalog)
        self.official.write_bytes(original)
        with self.assertRaisesRegex(tool.Failure, "input_set_changed"):
            self.run_example(add_file)

    def test_failed_process_untrusted_output_and_argument_errors_do_not_leak(self):
        self.prepare()
        secret = fixtures.PRIVATE.encode()
        for result in (subprocess.CompletedProcess([], 1, secret, secret),
                       subprocess.CompletedProcess([], 0, b'{"suggestions":[]}', secret),
                       subprocess.CompletedProcess([], 0, b'{"suggestions":[],"suggestions":[]}', b""),
                       subprocess.CompletedProcess([], 0, secret, b""), reply([dict(A, title=fixtures.PRIVATE)])):
            out, err = io.StringIO(), io.StringIO()
            with patch.object(tool.diag, "run_cli", return_value=result), redirect_stdout(out), redirect_stderr(err):
                self.assertEqual(tool.main(self.args), 2)
            self.assertEqual(out.getvalue(), "")
            self.assertNotIn(self.case.root.name, err.getvalue())
            self.assertNotIn(fixtures.PRIVATE, err.getvalue())
        with redirect_stderr(err), self.assertRaises(SystemExit):
            tool.main(["--expected-count", fixtures.PRIVATE])
        self.assertNotIn(fixtures.PRIVATE, err.getvalue())


if __name__ == "__main__":
    unittest.main()
