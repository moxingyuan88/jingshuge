"""Compare ordered non-whitespace body text of local XML books with CLI TXT output."""
import argparse
from collections import Counter
import hashlib
from pathlib import Path
import posixpath
import subprocess
import tempfile
from urllib.parse import unquote, urlsplit
import xml.etree.ElementTree as ET
import zipfile


def name(node):
    return node.tag.rsplit('}', 1)[-1]


def content(node, word):
    tag = name(node)
    if word:
        if tag in {'del', 'moveFrom', 'rt', 'pPr', 'rPr'}:
            return
        if tag in {'AlternateContent', 'altChunk'}:
            raise ValueError('unsupported Word source')
        if tag == 't':
            yield node.text or ''
    else:
        if tag in {'head', 'script', 'style', 'nav', 'rt', 'rp', 'template'}:
            return
        if tag == 'img':
            yield node.get('alt', '')
        yield node.text or ''
    for child in node:
        yield from content(child, word)
        if not word:
            yield child.tail or ''


def reference(path):
    budget = 256 << 20
    with zipfile.ZipFile(path) as archive:
        def xml(part):
            nonlocal budget
            size = archive.getinfo(part).file_size
            if size > min(budget, 64 << 20):
                raise ValueError('part limit')
            budget -= size
            return ET.fromstring(archive.read(part))

        if path.suffix.lower() == '.docx':
            part = 'word/document.xml'
            if '_rels/.rels' in archive.namelist():
                rel = next(x for x in xml('_rels/.rels') if x.get('Type', '').endswith('/officeDocument'))
                part = unquote(rel.attrib['Target']).lstrip('/')
            yield from content(xml(part).find('{*}body'), True)
            return
        opf = xml('META-INF/container.xml').find('.//{*}rootfile').attrib['full-path']
        package = xml(opf)
        items = {x.attrib['id']: x.attrib['href'] for x in package.findall('{*}manifest/{*}item')}
        for entry in package.findall('{*}spine/{*}itemref'):
            href = unquote(urlsplit(items[entry.attrib['idref']]).path)
            part = posixpath.normpath(posixpath.join(posixpath.dirname(opf), href))
            root = xml(part)
            body = root if name(root) == 'svg' else root.find('{*}body')
            if body is None:
                raise ValueError('missing body')
            yield from content(body, False)


def compare(cli, path):
    with tempfile.TemporaryDirectory() as tmp:
        target = Path(tmp) / 'out.txt'
        run = subprocess.run([cli, 'export', '--out', target, '--', path], capture_output=True)
        if run.returncode:
            return 'export_failed'
        actual = ''.join(target.read_text(encoding='utf8').split())
        try:
            expected = ''.join(''.join(reference(path)).split())
        except (ValueError, KeyError, ET.ParseError, StopIteration, RuntimeError, zipfile.BadZipFile):
            return 'reference_failed'
        return 'matched' if actual and actual == expected else 'different'


def digest(path):
    with path.open('rb') as source:
        return hashlib.file_digest(source, 'sha256').digest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cli', type=Path, required=True)
    parser.add_argument('files', type=Path, nargs='+')
    args = parser.parse_args()
    counts = Counter()
    for path in args.files:
        ext = path.suffix.lower()
        if ext not in {'.epub', '.docx'}:
            return 2
        before = digest(path)
        result = compare(args.cli, path)
        counts[ext, result if digest(path) == before else 'changed'] += 1
    for (ext, result), total in sorted(counts.items()):
        print(ext, result, total)
    return int(any(result != 'matched' for _, result in counts))


if __name__ == '__main__':
    raise SystemExit(main())
