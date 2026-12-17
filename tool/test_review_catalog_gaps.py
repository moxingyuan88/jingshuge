"""Synthetic regression checks. Never open the user's local catalog or books."""
from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import io
import json
import unittest
from unittest.mock import patch

if __package__:
    from . import review_catalog_gaps as gaps
    from . import test_compare_txt_structure as fixtures
else:
    import review_catalog_gaps as gaps
    import test_compare_txt_structure as fixtures


def analyze(text, headings, starts=(), volumes=()):
    titles = ["".join(s.split()) for s in headings]
    return gaps.analyze_book(text, titles, set(starts), set(volumes))


class GapEvidenceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Two synthetic examples with the two recurring heading layouts.
        paragraph = "\n".join([
            "修缮员照着纸条走到东墙，砖缝里却只露出一颗木钉。",
            "木钉后面牵着一根红细线，沿着天花板一直通往北屋。",
            "两个人搬来了梯子。",
        ])

        def make(heads):
            return "器物馆夜班交接单。" + "".join(
                f"\n\n\n{head}\n{paragraph}" for head in heads)

        cls.examples = [
            make(["铜铃一记 小院", "铜铃二记 来客", "铜铃三记 风声"]),
            make(["甲 纸鸢（一）", "乙 纸鸢（二）", "丙 纸鸢（三）"]),
        ]

    def test_both_documented_examples_have_three_ordered_headings_and_prose(self):
        self.assertEqual(len(self.examples), 2)
        for kind, text in zip(("A", "B"), self.examples, strict=True):
            with self.subTest(kind=kind):
                titles = [text.splitlines()[n - 1] for n in (4, 10, 16)]
                book = analyze(text, titles)
                self.assertEqual(book.catalog["missing_lines"], [4, 10, 16])
                self.assertEqual(book.counts["paragraph"], 3)
                self.assertEqual(book.counts["blank_layout"], 3)
                self.assertEqual(book.formats[kind], {"rows": 3, "series": 1,
                                                       "series_rows": 3, "series_paragraph": 3})

    def test_left_ordinal_without_intervening_prose_is_only_a_toc(self):
        titles = [self.examples[0].splitlines()[n - 1] for n in (4, 10, 16)]
        book = analyze("\n\n".join(titles) + "\n一段文字。", titles)
        self.assertEqual(book.counts["toc"], 3)
        self.assertEqual(book.counts["paragraph"], 0)
        self.assertEqual(book.formats["A"]["series_paragraph"], 0)

    def test_right_ordinal_repeat_gap_and_inline_aside_cannot_extend_a_sequence(self):
        text = self.examples[1]
        for changed in (text.replace("（二）", "（三）"),
                        text.replace("（二）", "（二）仅为段中标记"),
                        text.replace("（二）", "（四）")):
            titles = [changed.splitlines()[n - 1] for n in (4, 10, 16)]
            self.assertEqual(analyze(changed, titles).formats["B"]["series"], 0)

    def test_sequence_requires_stable_stem_and_adjacent_official_indices(self):
        text = self.examples[0]
        titles = [text.splitlines()[n - 1] for n in (4, 10, 16)]
        self.assertEqual(analyze(text, [titles[0], "另有一项", *titles[1:]]).formats["A"]["series"], 0)
        changed = text.replace("铜铃二记", "风车二记")
        self.assertEqual(analyze(changed, [changed.splitlines()[n - 1] for n in (4, 10, 16)])
                         .formats["A"]["series"], 0)

    def test_ordinal_forms_and_nonstandard_spacing(self):
        self.assertEqual(gaps._patterns("铜铃一百零三记  山谷")["A"][1], 103)
        self.assertEqual(gaps._patterns("别册 新题（１２）")["B"][1], 12)
        self.assertEqual(gaps._patterns("铜铃九记\t山谷"), {})
        self.assertEqual(gaps._patterns("铜铃十十记 山谷"), {})
        self.assertIsNone(gaps._number("9" * 10000))

    def test_order_endpoints_take_priority_and_do_not_require_a_gap(self):
        headings = ["甲", "乙", "丙"]
        text = "丙\r\n甲\r乙\n"
        book = analyze(text, headings, starts=[3])
        self.assertEqual(book.catalog["missing_lines"], [2, 1])
        self.assertEqual((book.counts["order"], book.counts["toc"]), (1, 1))
        self.assertEqual(book.counts["one_accepted"], 1)
        complete = analyze(text, headings, starts=[1, 2, 3])
        self.assertEqual((complete.counts["gaps"], complete.counts["both_accepted"]), (0, 1))

    def test_duplicate_catalog_and_duplicate_text_are_not_unique_matches(self):
        book = analyze("首 项\r丙\n重复\r\n重复\n同名\n", ["首项", "丙", "重复", "同名", "同名"])
        self.assertEqual(book.catalog["missing_lines"], [1, 2])
        self.assertEqual(book.catalog["unique_catalog_titles"], 3)
        # Even a repeated official title can contribute to the three-line TOC test.
        self.assertEqual(book.counts["toc"], 2)

    def test_observation_stops_at_a_volume_or_chapter_and_checks_previous_heading(self):
        sentence = "这行足够长，句子里用到标点并且在末尾还有若干个字。"
        text = "\n".join(["前一行", "待定题", sentence, sentence, "末行"])
        self.assertEqual(analyze(text, ["待定题"]).counts["paragraph"], 1)
        self.assertEqual(analyze(text, ["待定题"], starts=[1]).counts["previous_accepted"], 1)
        self.assertEqual(analyze(text, ["待定题"], volumes=[5]).counts["short_window"], 1)
        self.assertEqual(analyze(text, ["待定题"], starts=[4]).counts["short_window"], 1)
        self.assertEqual(analyze(text, ["待定题", "末行"]).counts["short_window"], 2)
        sparse = analyze(text.replace(sentence, "短句。"), ["待定题"])
        self.assertEqual(sparse.counts["sparse"], 1)

    def test_late_contiguous_matches_are_not_a_book_opening(self):
        text = "间隔句。\n" * 250 + "甲\n乙\n丙"
        book = analyze(text, ["甲", "乙", "丙"])
        self.assertEqual(book.counts["toc"], 0)
        self.assertEqual(book.counts["neighbor_title"], 3)

    def test_focus_uses_gap_count_and_includes_ties_without_sample_ids(self):
        books = [analyze("甲\n乙\n丙", list("甲乙丙")[:n]) for n in (1, 2, 0, 3, 2)]
        selected = gaps._focus(books)
        self.assertEqual(sorted(b.counts["gaps"] for b in selected), [2, 2, 3])
        self.assertEqual(gaps._focus([books[2]]), [])
        self.assertEqual(gaps._focus([books[2], books[0]]), [books[0]])

    def test_series_never_joins_across_books(self):
        first = analyze("铜铃一记 甲\n铜铃二记 乙", ["铜铃一记 甲", "铜铃二记 乙"])
        second = analyze("铜铃三记 丙", ["铜铃三记 丙"])
        totals = gaps._aggregate([first, second])
        self.assertEqual(totals["A"]["rows"], 3)
        self.assertEqual(totals["A"]["series"], 0)


class GapReplayTests(unittest.TestCase):
    def setUp(self):
        # Reuse the actual comparison runner and its entirely synthetic data set.
        case = fixtures.StructureComparisonTests()
        case.setUp()
        self.addCleanup(case.doCleanups)
        self.fixture = case
        _, self.official = case.catalog()
        case.compare(check_catalog=True)
        self.comparison = case.output / "results.json"

    def replay(self):
        return gaps.review(self.fixture.dataset, self.comparison, self.fixture.legacy, expected_count=1)

    def mutate(self, callback):
        data = json.loads(self.comparison.read_text(encoding="utf8"))
        callback(data)
        self.comparison.write_text(json.dumps(data), encoding="utf8")

    def test_only_aggregates_and_digests_are_printed_and_inputs_unchanged(self):
        before = {p: p.read_bytes() for p in self.fixture.root.rglob("*") if p.is_file()}
        out = io.StringIO()
        with redirect_stdout(out):
            code = gaps.main(["--dataset", str(self.fixture.dataset), "--comparison", str(self.comparison),
                              "--legacy", str(self.fixture.legacy), "--expected-count", "1"])
        self.assertEqual(code, 0)
        summary = json.loads(out.getvalue())
        self.assertEqual(summary["verified_inputs"], 1)
        self.assertEqual(summary["all"]["gaps"], 1)
        self.assertEqual(summary["focus"]["gaps"], 1)
        self.assertEqual(summary["hashes"]["comparison_sha256"], fixtures.digest(before[self.comparison]))
        decoded = json.dumps(summary, ensure_ascii=False)
        for secret in (self.fixture.root.name, fixtures.PRIVATE, "段落一", "missing_lines", "sample_id",
                       "章丙", "private_dataset", fixtures.digest(fixtures.RAW)):
            self.assertNotIn(secret, decoded)
        self.assertEqual(before, {p: p.read_bytes() for p in self.fixture.root.rglob("*") if p.is_file()})

    def test_rejects_an_unaligned_legacy_result(self):
        self.mutate(lambda d: d["results"][0]["result"].update(identical=False))
        with self.assertRaisesRegex(gaps.Failure, "unverified_structure"):
            self.replay()

    def test_reports_must_reference_the_same_legacy_snapshot(self):
        self.fixture.legacy.write_bytes(self.fixture.legacy.read_bytes() + b" ")
        with self.assertRaisesRegex(gaps.Failure, "legacy_mismatch"):
            self.replay()

    def test_replayed_catalog_must_match_the_original_physical_lines(self):
        self.mutate(lambda d: d["results"][0]["result"]["catalog"].update(missing_lines=[2]))
        with self.assertRaisesRegex(gaps.Failure, "catalog_replay_mismatch"):
            self.replay()

    def test_rejects_inconsistent_catalog_totals(self):
        self.mutate(lambda d: d["summary"]["catalog"].update(missing_starts=300))
        with self.assertRaisesRegex(gaps.Failure, "catalog_summary_mismatch"):
            self.replay()

    def test_book_changed_between_passes(self):
        original = gaps.diag._snapshot
        with patch.object(gaps.diag, "_snapshot",
                          side_effect=lambda p: ("0" * 64, 1) if p == self.fixture.input else original(p)):
            with self.assertRaisesRegex(gaps.Failure, "input_changed"):
                self.replay()

    def test_errors_do_not_leak_private_paths_or_untrusted_metadata(self):
        self.official.write_text(fixtures.PRIVATE, encoding="utf8")
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = gaps.main(["--dataset", str(self.fixture.dataset), "--comparison", str(self.comparison),
                              "--legacy", str(self.fixture.legacy), "--expected-count", "1"])
        self.assertEqual(code, 2)
        self.assertEqual(out.getvalue(), "")
        self.assertNotIn(self.fixture.root.name, err.getvalue())
        self.assertNotIn(fixtures.PRIVATE, err.getvalue())


if __name__ == "__main__":
    unittest.main()
