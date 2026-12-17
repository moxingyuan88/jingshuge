import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

if __package__:
    from . import build_manual_review_register as register
else:
    import build_manual_review_register as register


class RegisterTests(unittest.TestCase):
    def test_source_positions_privacy_and_pending_status(self):
        text = 'private-second\r\n=======\rprivate-first\n'
        evidence = register.gaps.analyze_book(text, ['private-first', 'private-second'], set(), set())
        digest = hashlib.sha256(text.encode()).hexdigest()
        review = dict(chapters=0, volumes=0, total=1, fingerprint=digest, rows=[
            dict(line=2, reason='独立分隔线', delete_line=True, original='=======')])
        with patch.object(register.books, 'invoke', return_value=review):
            rows = list(register.collect_book(None, 'private-path', digest, text.encode(), evidence, 0))
        self.assertEqual([(r['kind'], r['position_line'], r['other_line']) for r in rows],
                         [('gap', 1, None), ('gap', 3, None), ('order', 3, 1),
                          ('zero', 1, 3), ('delete', 2, None)])
        self.assertNotIn('private', str(rows))
        self.assertTrue(all(not r['conclusion'] and r['review_status'] == 'pending' for r in rows))
        self.assertEqual(rows[2]['other_sha256'], hashlib.sha256(b'private-second').hexdigest())

    def test_existing_annotations_survive_rerun(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / 'annotated.csv'
            dataset = Path(directory) / 'inputs'
            dataset.mkdir()
            output.write_bytes(b'annotation')
            with self.assertRaises(register.gaps.Failure):
                register.build(dataset, Path('unused'), output)
            self.assertEqual(output.read_bytes(), b'annotation')
