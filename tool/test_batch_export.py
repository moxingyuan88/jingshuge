"""Synthetic coverage for the batch manifest and standalone preview."""
import tempfile
from pathlib import Path
import unittest
import csv
import json
from unittest.mock import patch
from contextlib import redirect_stdout
from io import StringIO

try:
    from . import batch_export as batch, epub_mobile_preview as preview
except ImportError:
    import batch_export as batch
    import epub_mobile_preview as preview


class BatchTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.manifest = self.root / "books.csv"

    def test_csv_handles_structured_values_and_titles(self):
        with self.manifest.open("w", newline="", encoding="utf-8-sig") as file:
            writer = csv.writer(file)
            writer.writerow(["input", "title", "layout", "watermarks", "cover"])
            writer.writerow(["a.txt", "试,排", '{"toc_page":true}', "false", ""])
        item, = batch.load_items(self.manifest)
        self.assertIs(item["watermarks"], False)
        self.assertNotIn("cover", item)
        _, output, plan, _ = batch.prepare(self.root, item, self.root)
        self.assertEqual(output.name, "试,排.epub")
        self.assertTrue(plan["layout"]["toc_page"])

    def test_rejects_inconsistent_columns_and_extensions(self):
        for text in ["input,input\na,b", "input,title\na,b,c", "input,watermarks\na,1"]:
            self.manifest.write_text(text, encoding="utf-8")
            with self.assertRaises(ValueError):
                batch.load_items(self.manifest)
        with self.assertRaises(ValueError):
            batch.prepare(self.root, {"input": "a", "output": "b.txt", "format": "epub"}, None)

    def test_resume_preserves_success_after_reversible_conflict(self):
        self.manifest.write_text("input,output\na.txt,b.txt", encoding="utf-8")
        exe, state = self.root / "cli", self.root / "state.json"
        exe.write_bytes(b"test")
        (self.root / "a.txt").write_bytes(b"source")
        output = self.root / "b.txt"

        def export(*args, **kwargs):
            output.write_bytes(b"book")
            receipt = dict(applied=1, volumes=1, chapters=3, output_hash=batch.digest(output))
            return batch.subprocess.CompletedProcess([], 0, json.dumps({"results": [{"result": receipt}]}))

        argv = ["batch", str(self.manifest), "--cli", str(exe), "--state", str(state)]
        with patch("sys.argv", argv), patch.object(batch.subprocess, "run", side_effect=export) as run, redirect_stdout(StringIO()):
            self.assertEqual(batch.main(), 0)
            output.write_bytes(b"modified")
            self.assertEqual(batch.main(), 1)
            self.assertEqual(output.read_bytes(), b"modified")
            self.assertEqual(json.loads(state.read_text(encoding="utf-8"))["retry_indices"], [1])
            output.write_bytes(b"book")
            self.assertEqual(batch.main(), 0)
            run.assert_called_once()

    def test_preview_preserves_nesting_and_escapes_markup(self):
        source = '<html><body><ol><li>卷<ol><li><a href="p2.xhtml#chapter">晨</a></li></ol></li></ol><p>　　风&amp;雨</p><script>bad</script></body></html>'
        page = preview.body_html(source.encode(), "EPUB/p1.xhtml")
        self.assertEqual(page.count("晨"), 1)
        self.assertIn(preview.target_id("EPUB/p2.xhtml#chapter"), page)
        self.assertIn("　　风&amp;雨", page)
        self.assertNotIn("bad", page)
