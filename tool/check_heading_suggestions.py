"""Read-only check of an experimental Rust heading example against aligned reports.

From the repository root:
  python -B tool/check_heading_suggestions.py --cli <example> --dataset <directory>
Only whole-line gaps unique in both the catalog and the TXT count as overlaps.
Neither an overlap nor a suggestion outside this subset determines correctness.
"""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import io
import json
from pathlib import Path
import subprocess
import sys

if __package__:
    from . import review_catalog_gaps as gaps
else:
    import review_catalog_gaps as gaps

diag, structure = gaps.diag, gaps.structure
check, Failure = gaps.check, gaps.Failure
OUTSIDE = ("catalog_repeated", "text_repeated_only", "absent_from_catalog")


def _outside(text: str, titles: list[str], unmatched: list[tuple[str, str]]) -> Counter:
    """Count suggestion lines, not distinct titles. Catalog repeats take priority."""
    official = Counter(titles)  # _load_catalogs has already removed all whitespace.
    unique = {key for _, key in unmatched if official[key] == 1}
    if unique:
        # Recheck occurrences before and after the proposed row. A single
        # occurrence in both sources must already be in the audited gap set.
        with io.StringIO(text, newline=None) as source:
            occurrences = Counter(key for row in source if (key := "".join(row.split())) in unique)
        check(all(occurrences[key] > 1 for key in unique), "unexplained_unique_title")
    return Counter((kind, "catalog_repeated" if official[key] > 1 else
                    "text_repeated_only" if official[key] == 1 else "absent_from_catalog")
                   for kind, key in unmatched)


def _suggestions(completed, raw: bytes, old: dict, result: dict, titles: list[str]) -> Counter:
    check(completed.returncode == 0 and not completed.stderr, "example_failed")
    rows = diag._object(structure._json(completed.stdout), {"suggestions"})["suggestions"]
    check(type(rows) is list, "invalid_suggestions")
    missing = set(result["catalog"]["missing_lines"])
    book = Counter(gaps=len(missing))
    if not rows:
        return book
    offsets, physical, text = structure._source(raw, result["encoding"])
    volumes, chapters = structure._legacy_rows(old, physical)
    protected = {line for line, _ in volumes + chapters}
    selected = {}
    previous = 0
    for row in rows:
        diag._object(row, {"line", "number", "kind"})
        line, number, kind = diag._uint(row["line"]), diag._uint(row["number"]), row["kind"]
        check(previous < line < len(offsets), "invalid_line_or_order")
        check(line not in protected, "existing_boundary")
        check(number > 0 and kind in ("A", "B"), "invalid_kind_or_number")
        selected[line] = (kind, number)
        previous = line
    # Universal newlines match the engine's physical CR, LF and CRLF lines.
    unmatched = []
    with io.StringIO(text, newline=None) as source:
        for line, value in enumerate(source, 1):
            if line in selected:
                kind, number = selected[line]
                shape = gaps._patterns(value).get(kind)
                check(shape is not None and shape[1] == number, "source_heading_mismatch")
                book[kind, line in missing] += 1
                if line not in missing:
                    unmatched.append((kind, "".join(value.split())))
            if line == previous:
                break
    if unmatched:
        book.update(_outside(text, titles, unmatched))
    return book


def _summary(books: list[Counter]) -> dict:
    def counts(kinds):
        hits = [sum(book[k, True] for k in kinds) for book in books]
        other = [sum(book[k, False] for k in kinds) for book in books]
        breakdown = {name: sum(book[k, name] for book in books for k in kinds) for name in OUTSIDE}
        check(sum(breakdown.values()) == sum(other), "outside_total_mismatch")
        return {
            "books_with_suggestions": sum(a + b > 0 for a, b in zip(hits, other)),
            "books_with_gap_hits": sum(n > 0 for n in hits),
            "books_with_outside_gaps": sum(n > 0 for n in other),
            "suggestions": sum(hits) + sum(other), "gap_hits": sum(hits), "outside_gaps": sum(other),
            "outside_breakdown": breakdown,
        }
    total = counts(("A", "B"))
    missing = sum(book["gaps"] for book in books)
    return {"books": len(books), "gap_lines": missing, "gaps_remaining": missing - total["gap_hits"],
            **total, "by_kind": {k: counts((k,)) for k in ("A", "B")}}


def verify(cli: Path, dataset: Path, comparison: Path = gaps.DEFAULT_COMPARISON,
           legacy: Path = structure.DEFAULT_LEGACY, *, expected_count: int = 100, runner=None) -> dict:
    try:
        cli, dataset = cli.resolve(strict=True), dataset.resolve(strict=True)
        check(cli.is_file() and not diag._inside(cli, dataset), "invalid_example_path")
        executable = diag._snapshot(cli)
        # Replay the existing independent catalog and boundary audit before any
        # example invocation. Bind the private per-book rows to those exact reports.
        audit = gaps.review(dataset, comparison, legacy, expected_count=expected_count)
        index, old_sha = structure._load_legacy(legacy)
        summary, records, new_sha = gaps._read_comparison(comparison, index, old_sha)
        check(old_sha == audit["hashes"]["legacy_sha256"] and new_sha == audit["hashes"]["comparison_sha256"],
              "report_changed")
        catalogs = structure._load_catalogs(dataset, index)
        encoded = json.dumps(sorted(catalogs.items()), separators=(",", ":"), ensure_ascii=False).encode("utf8")
        check(hashlib.sha256(encoded).hexdigest() == audit["hashes"]["normalized_catalogs_sha256"], "catalog_changed")
        del encoded
        sources, books, zero = {}, [], []
        for path in diag.discover_txt(dataset):
            raw = path.read_bytes()
            sha = hashlib.sha256(raw).hexdigest()
            check(sha in index and sha not in sources, "unexpected_or_duplicate_input")
            sources[sha] = path
            result = records[sha]
            completed = (runner or diag.run_cli)([str(cli), str(path)])
            book = _suggestions(completed, raw, index[sha], result, catalogs[sha])
            del raw
            books.append(book)
            if result["counts"]["rust_chapters"] == 0:
                zero.append(book)
        check(len(books) == expected_count and len(zero) == diag._uint(summary["books_without_chapters"]),
              "book_count_mismatch")
        check(diag.discover_txt(dataset) == list(sources.values()), "input_set_changed")
        for sha, path in sources.items():
            check(diag._snapshot(path) == (sha, index[sha]["inputBytes"]), "input_changed")
        check(diag._snapshot(cli) == executable, "example_changed")
        check(diag._snapshot(legacy)[0] == old_sha and diag._snapshot(comparison)[0] == new_sha, "report_changed")
        check(structure._load_catalogs(dataset, index) == catalogs, "catalog_changed")
        return {
            "schema_version": 1, "stage": "heading_suggestion_check", "example_sha256": executable[0],
            "verified_inputs": len(sources), "catalog": audit["catalog"],
            "all": _summary(books), "zero_chapter": _summary(zero),
        }
    except (OSError, ValueError, TypeError, KeyError, IndexError, RuntimeError, OverflowError,
            subprocess.SubprocessError) as exc:
        raise Failure("invalid_or_unreadable_input") from exc


class _Parser(argparse.ArgumentParser):
    def error(self, message):
        self.exit(2, "参数无效，请查看 --help。\n")


def main(arguments=None) -> int:
    parser = _Parser(description="只读核验实验章首建议。仅输出匿名汇总，重合数不代表准确率。")
    parser.add_argument("--cli", type=Path, required=True, help="Rust 示例可执行文件")
    parser.add_argument("--dataset", type=Path, required=True)
    parser.add_argument("--comparison", type=Path, default=gaps.DEFAULT_COMPARISON)
    parser.add_argument("--legacy", type=Path, default=structure.DEFAULT_LEGACY)
    parser.add_argument("--expected-count", type=int, default=100)
    args = parser.parse_args(arguments)
    try:
        result = verify(**vars(args))
    except Failure as exc:
        print(f"章首建议核验未完成，错误码 {exc.code}。", file=sys.stderr)
        return 2
    print(json.dumps(result, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
