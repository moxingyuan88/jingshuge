from __future__ import annotations

import os
import unittest

try:
    from . import manuscript
except ImportError:
    import manuscript


class ManualEditionTests(unittest.TestCase):
    def test_align_normalized_numbers_and_preserve_order(self):
        chapters = [{"title": "晨光", "number": 1, "heading_line": 1},
                    {"title": "归途", "number": 2, "heading_line": 5},
                    {"title": "归途", "number": 2, "heading_line": 9}]
        report = manuscript.compare([{"chapters": chapters}], ["001 晨光", "第二章 归途", "第3章 缺失"])
        self.assertEqual(report["extra_lines"], [9])
        self.assertEqual(report["missing_indices"], [3])
        self.assertEqual(report["different_title_indices"], [])
        self.assertEqual(manuscript.number("一万零二百三十一"), 10231)

    def test_only_move_unambiguous_circled_notes(self):
        self.assertEqual(manuscript.endnotes("春\r\n风①（注文）。\r\n后文\r\n"),
                         "春\r\n风①。\r\n后文\r\n①注文\r\n")
        for body in ["风①（注文）又①", "风②（注文）", "风（注文）"]:
            self.assertEqual(manuscript.endnotes("春\n" + body), "春\n" + body)

    @unittest.skipUnless(os.name == "nt", "Windows NLS")
    def test_script_conversion_with_supplementary_characters(self):
        original = "书风🌿\r\n"
        converted = manuscript.convert(original, "traditional")
        self.assertEqual(converted, "書風🌿\r\n")
        self.assertEqual(manuscript.convert(converted, "simplified"), original)
