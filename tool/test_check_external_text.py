import tempfile
import unittest
import zipfile
from pathlib import Path

if __package__:
    from .check_external_text import reference
else:
    from check_external_text import reference


class ExternalText(unittest.TestCase):
    def book(self, ext, entries):
        path = Path(self.enterContext(tempfile.TemporaryDirectory())) / ('book.' + ext)
        with zipfile.ZipFile(path, 'w') as archive:
            for part, text in entries.items():
                archive.writestr(part, text)
        return ''.join(reference(path))

    def test_spine_order_including_supplement_and_inline_tail(self):
        text = self.book('epub', {
            'META-INF/container.xml': '<container><rootfile full-path="O/p"/></container>',
            'O/p': '<package><manifest><item id="a" href="a"/><item id="b" href="b%20c#id"/>'
                   '</manifest><spine><itemref idref="b"/><itemref idref="a" linear="no"/></spine></package>',
            'O/a': '<html><body>尾</body></html>',
            'O/b c': '<html><head>忽略</head><body>甲<nav>目录</nav>乙<img alt="图"/>丙</body></html>',
        })
        self.assertEqual(text, '甲乙图丙尾')

    def test_word_main_part_and_revisions(self):
        text = self.book('docx', {
            '_rels/.rels': '<R><r Type="word/officeDocument" Target="/main"/></R>',
            'main': '<doc xmlns="word"><body><t>甲</t><del><t>删</t></del><ins><t>乙</t></ins></body></doc>',
        })
        self.assertEqual(text, '甲乙')
