import unittest
from unittest.mock import patch
from tempfile import TemporaryDirectory
from contextlib import redirect_stderr
from io import StringIO

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_repository_hygiene as hygiene


class RepositoryHygieneTests(unittest.TestCase):
    def test_local_references_are_rejected_without_echoing_contents(self):
        with TemporaryDirectory() as directory:
            sample = Path(directory) / 'example.md'
            with patch.object(hygiene, 'ROOT', Path(directory)), patch.object(
                hygiene, 'repository_files', return_value=[sample]
            ):
                for marker in ('E:' + '/Users/', 'c:' + r'\users\\', 'external-' + 'epub-check',
                               'EPUB' + '电子书', 'D:/' + '净书阁导出'):
                    sample.write_text(marker + 'private', encoding='utf8')
                    errors = StringIO()
                    with redirect_stderr(errors):
                        self.assertEqual(hygiene.main(), 1)
                    self.assertNotIn('private', errors.getvalue())

    def test_current_repository_is_clean(self):
        self.assertEqual(hygiene.main(), 0)


if __name__ == '__main__':
    unittest.main()
