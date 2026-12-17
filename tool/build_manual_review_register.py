"""Create a private source-linked register after full catalog and cleanup validation."""
import argparse
from collections import Counter
import csv
from hashlib import sha256
import io
import json
from pathlib import Path

if __package__:
    from . import check_heading_suggestions as headings
    from . import review_catalog_gaps as gaps, verify_book_roundtrip as books
else:
    import check_heading_suggestions as headings
    import review_catalog_gaps as gaps
    import verify_book_roundtrip as books


def collect_book(cli, path, digest, raw, evidence, chapters, heading_rows=()):
    _, text = books.decode(raw)
    with io.StringIO(text, newline='') as source:
        lines = source.readlines()
    review = books.invoke(cli, path, 'review', '--text')
    books.validate_review(review, lines, sha256(text.encode()).hexdigest())
    gaps.check(review['chapters'] == chapters, 'chapter_count_changed')

    def row(kind, line, group='', other=None):
        def anchor(n):
            return sha256(lines[n-1].rstrip('\r\n').encode()).hexdigest() if n else ''
        return dict(input_sha256=digest, kind=kind, position_line=line, other_line=other,
                    line_sha256=anchor(line), other_sha256=anchor(other), machine_group=group,
                    conclusion='', confidence='', review_reason='', review_status='pending')

    for line, group in evidence.groups.items():
        yield row('gap', line, group)
    for late, early in evidence.inversions:
        yield row('order', late, other=early)
    for candidate in heading_rows:
        yield row('heading', candidate['line'], f"{candidate['kind']}:{candidate['number']}")
    if not chapters:
        yield row('zero', 1, 'whole_book', len(lines))
    for edit in review['rows']:
        yield row('delete' if edit['delete_line'] else 'inline', edit['line'], edit['reason'])


def build(dataset, cli, output, heading_cli=None):
    root = Path(__file__).resolve().parents[1] / 'target'
    output = output.resolve()
    dataset = dataset.resolve(strict=True)
    gaps.check(output.is_relative_to(root) and not output.is_relative_to(dataset)
               and output.suffix == '.csv' and not output.exists(), 'invalid_or_existing_output')
    cli_hash = gaps.diag._snapshot(cli)[0]
    rows = []
    candidates = {}
    if heading_cli:
        index, legacy_sha = gaps.structure._load_legacy(gaps.structure.DEFAULT_LEGACY)
        _, records, _ = gaps._read_comparison(gaps.DEFAULT_COMPARISON, index, legacy_sha)
        catalogs = gaps.structure._load_catalogs(dataset, index)
        example = heading_cli.resolve(strict=True)
        for path in gaps.diag.discover_txt(dataset):
            raw = path.read_bytes()
            digest = sha256(raw).hexdigest()
            completed = gaps.diag.run_cli([str(example), str(path)])
            headings._suggestions(completed, raw, index[digest], records[digest], catalogs[digest])
            candidates[digest] = gaps.structure._json(completed.stdout)['suggestions']
        verified = headings.verify(example, dataset)

    def collect(path, digest, raw, evidence, chapters):
        rows.extend(collect_book(cli, path, digest, raw, evidence, chapters,
                                 candidates.pop(digest) if heading_cli else ()))

    report = gaps._review(dataset, gaps.DEFAULT_COMPARISON, gaps.structure.DEFAULT_LEGACY,
                          100, collect=collect)
    gaps.check(gaps.diag._snapshot(cli)[0] == cli_hash, 'cli_changed')
    counts = Counter(r['kind'] for r in rows)
    if heading_cli:
        gaps.check(not candidates and counts['heading'] == verified['all']['suggestions']
                   and verified['catalog'] == report['catalog'], 'heading_mismatch')
    gaps.check(counts['gap'] == report['catalog']['missing_starts'] and
               counts['order'] == report['order_pairs']['inversions'] and
               (not heading_cli or counts['heading'] == verified['all']['suggestions']), 'count_mismatch')
    rows.sort(key=lambda r: (r['input_sha256'], r['kind'], r['position_line']))
    with output.open('x', newline='', encoding='utf8') as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    return dict(counts=counts, hashes=report['hashes'], review_cli_sha256=cli_hash,
                heading_cli_sha256=verified['example_sha256'] if heading_cli else None,
                register_sha256=sha256(output.read_bytes()).hexdigest())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dataset', type=Path, required=True)
    parser.add_argument('--heading-cli', type=Path)
    parser.add_argument('--cli', type=Path, default=Path('target/release/jingshuge.exe'))
    parser.add_argument('--output', type=Path, default=Path('target/local-baseline/source-review.csv'))
    args = parser.parse_args()
    try:
        print(json.dumps(build(args.dataset, args.cli.resolve(), args.output, args.heading_cli)))
    except Exception as exc:
        parser.exit(1, f'register failed: {type(exc).__name__}\n')


if __name__ == '__main__':
    main()
