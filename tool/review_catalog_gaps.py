"""Recheck whole-line catalog gaps against an aligned structure report.

Offline and read-only. Print only aggregate figures and digests. See the
evidence thresholds and interpretation documented in the tool tests.
"""
from __future__ import annotations

import argparse
from bisect import bisect_left, bisect_right
from collections import Counter
from dataclasses import dataclass
import hashlib
import io
import json
from pathlib import Path
import re
import sys

if __package__:
    from . import compare_txt_structure as structure
    from . import run_txt_diagnostics as diag
else:
    import compare_txt_structure as structure
    import run_txt_diagnostics as diag


DEFAULT_COMPARISON = Path("target/local-baseline/v2-structure-alpha3-guarded/results.json")
Failure = diag.DiagnosticFailure
check = structure._check
PUNCTUATION = re.compile(r"[，。！？!?,；;：:“”「」『』…]")
NUMBERS = "〇零一二三四五六七八九十百千万两"
LEFT = re.compile(rf"([^{NUMBERS}]{{2}})([{NUMBERS}]+)([^{NUMBERS}])")
RIGHT = re.compile(rf"(.+)（([{NUMBERS}]+|[0-9０-９]+)）")
DIGITS = dict(zip("零一二三四五六七八九", range(10))) | {"〇": 0, "两": 2}
UNITS = {"十": 10, "百": 100, "千": 1000}
CATEGORIES = ("order", "toc", "paragraph", "unclear")
TOTALS = ("official_chapters", "unique_catalog_titles", "matched_lines", "rust_chapter_starts", "missing_starts")


def _number(token: str) -> int | None:
    """Read a decimal or ordinary Chinese ordinal. Malformed units break a run."""
    if not token or len(token) > 12:
        return None
    if token.isdecimal():
        return int(token)
    if all(ch in DIGITS for ch in token):
        return int("".join(str(DIGITS[ch]) for ch in token))
    if "万" in token:
        high, _, low = token.partition("万")
        if "万" in low:
            return None
        a, b = _number(high), _number(low) if low else 0
        return a * 10000 + b if a and b is not None and b < 10000 else None
    total, digit, previous = 0, 0, 10000
    for ch in token:
        if ch in DIGITS:
            if digit:
                return None
            digit = DIGITS[ch]
        else:
            unit = UNITS.get(ch)
            if not unit or unit >= previous or (not digit and total):
                return None
            total += (digit or 1) * unit
            previous, digit = unit, 0
    return total + digit


def _patterns(line: str) -> dict[str, tuple[str, int]]:
    parts = re.split(" +", line.strip())
    if len(parts) != 2 or any(ch.isspace() for part in parts for ch in part):
        return {}
    left, right = parts
    found = {}
    match = LEFT.fullmatch(left)
    if match and all("\u3400" <= ch <= "\u9fff" for ch in left):
        value = _number(match[2])
        if value is not None:
            found["A"] = (match[1] + match[3], value)
    match = RIGHT.fullmatch(right)
    if match:
        value = _number(match[2])
        if value is not None:
            found["B"] = (match[1], value)
    return found


@dataclass
class BookEvidence:
    # The catalog field includes line numbers for in-memory verification only.
    catalog: dict
    counts: Counter
    formats: dict[str, Counter]
    inversions: list[tuple[int, int]]
    groups: dict[int, str]


def _series(items: list[tuple[int, int, str, int, bool]]) -> Counter:
    """Items are in source order; missing official ordinals interrupt the run."""
    result = Counter(rows=len(items), series=0, series_rows=0, series_paragraph=0)
    start = 0
    while start < len(items):
        end = start + 1
        while end < len(items):
            _, i, key, value, _ = items[end - 1]
            _, j, next_key, next_value, _ = items[end]
            if j != i + 1 or next_key != key or next_value != value + 1:
                break
            end += 1
        if end - start >= 3:
            result["series"] += 1
            result["series_rows"] += end - start
            result["series_paragraph"] += sum(row[-1] for row in items[start:end])
        start = end
    return result


def analyze_book(text: str, titles: list[str], starts: set[int], volumes: set[int]) -> BookEvidence:
    """Use normalized official titles and one-based physical chapter/volume lines."""
    frequency = Counter(titles)
    unique = {title: None for title, n in frequency.items() if n == 1}
    lines = [""]
    nonempty, hit = [], set()
    with io.StringIO(text, newline=None) as source:
        for line, raw in enumerate(source, 1):
            lines.append(raw)
            key = "".join(raw.split())
            if not key:
                continue
            if key in frequency:
                hit.add(len(nonempty))
            nonempty.append(line)
            if key in unique:
                unique[key] = line if unique[key] is None else 0
    total = len(lines) - 1
    matches = [(i, unique[t]) for i, t in enumerate(titles) if unique.get(t)]
    missing = [line for _, line in matches if line not in starts]
    reverse = [(a[1], b[1]) for a, b in zip(matches, matches[1:]) if a[1] > b[1]]
    groups = {}
    endpoints = {line for pair in reverse for line in pair}
    catalog = {
        "official_chapters": len(titles), "unique_catalog_titles": len(unique),
        "matched_lines": len(matches), "rust_chapter_starts": len(matches) - len(missing),
        "missing_starts": len(missing), "missing_lines": missing, "strictly_increasing": not reverse,
    }
    counts = Counter(gaps=len(missing), inversions=len(reverse))
    ordered_starts = sorted(starts)
    for late, early in reverse:
        counts["both_accepted"] += late in starts and early in starts
        counts["one_accepted"] += (late in starts) != (early in starts)
        counts["back_to_opening"] += late * 2 > total and early * 20 <= total
        counts["over_100_starts"] += bisect_left(ordered_starts, late) - bisect_right(ordered_starts, early) > 100
    boundaries = sorted(starts | volumes | {line for _, line in matches} | {total + 1})
    patterns = {"A": [], "B": []}
    for ordinal, line in sorted(matches, key=lambda pair: pair[1]):
        if line in starts:
            continue
        k = bisect_left(nonempty, line)
        opening = k < 200 or line * 50 <= total
        counts["opening"] += opening
        counts["neighbor_title"] += k - 1 in hit or k + 1 in hit
        dense = any({i, i + 1, i + 2} <= hit for i in range(k - 2, k + 1))
        stop = boundaries[bisect_right(boundaries, line)]
        following = ["".join(lines[q].split()) for q in nonempty[k + 1:k + 4] if q < stop]
        if line in endpoints:
            category = "order"
        elif opening and dense:
            category = "toc"
        elif k and nonempty[k - 1] in starts:
            category = "unclear"
            counts["previous_accepted"] += 1
        elif len(following) < 3:
            category = "unclear"
            counts["short_window"] += 1
        elif sum(len(s) >= 20 and PUNCTUATION.search(s) is not None for s in following) >= 2:
            category = "paragraph"
        else:
            category = "unclear"
            counts["sparse"] += 1
        counts[category] += 1
        groups[line] = category
        raw = lines[line].strip()
        counts["two_fields"] += bool(re.fullmatch(r"\S+ +\S+", raw))
        counts["blank_layout"] += (line >= 3 and (not k or nonempty[k - 1] <= line - 3)
                                   and k + 1 < len(nonempty) and nonempty[k + 1] == line + 1)
        shapes = _patterns(raw)
        counts["overlap"] += len(shapes) == 2
        counts["neither"] += not shapes
        for kind, (key, number) in shapes.items():
            patterns[kind].append((line, ordinal, key, number, category == "paragraph"))
    return BookEvidence(catalog, counts, {name: _series(items) for name, items in patterns.items()}, reverse, groups)


def _aggregate(books: list[BookEvidence]) -> dict:
    counts = Counter()
    for book in books:
        counts.update(book.counts)
    result = {
        "books": len(books), "gaps": counts["gaps"],
        "classification": {k: counts[k] for k in CATEGORIES},
        "books_by_class": {k: sum(b.counts[k] > 0 for b in books) for k in CATEGORIES},
        "unclear_reasons": {k: counts[k] for k in ("previous_accepted", "short_window", "sparse")},
        **{k: counts[k] for k in ("opening", "neighbor_title", "two_fields", "blank_layout", "overlap", "neither")},
    }
    for kind in ("A", "B"):
        result[kind] = {k: sum(b.formats[kind][k] for b in books)
                        for k in ("rows", "series", "series_rows", "series_paragraph")}
    return result


def _focus(books: list[BookEvidence]) -> list[BookEvidence]:
    """Include all ties at the second rank, without relying on sample IDs."""
    ranked = sorted((b.counts["gaps"] for b in books if b.counts["gaps"]), reverse=True)
    if not ranked:
        return []
    cutoff = ranked[1] if len(ranked) > 1 else ranked[0]
    return [book for book in books if book.counts["gaps"] >= cutoff]


def _read_comparison(path: Path, legacy: dict, legacy_sha: str) -> tuple[dict, dict, str]:
    raw = path.read_bytes()
    doc = structure._json(raw)
    summary, records = doc["summary"], doc["results"]
    check(diag._uint(summary["schema_version"]) == 1 and summary["stage"] == structure.STAGE
          and diag._uint(summary["line_base"]) == 1 and summary["legacy_report_sha256"] == legacy_sha,
          "comparison_version_or_legacy_mismatch")
    check(type(records) is list and len(records) == len(legacy) and diag._uint(summary["failed"]) == 0,
          "incomplete_comparison")
    for field in ("samples", "succeeded", "input_sha256_unchanged", "source_coverage_verified",
                  "books_identical", "books_volume_boundaries_equal", "books_chapter_boundaries_equal"):
        check(diag._uint(summary[field]) == len(legacy), "comparison_not_aligned")
    index = {}
    for entry in records:
        sha = structure._digest(entry["sha256_before"])
        check(sha in legacy and sha not in index and entry["sample_id"] == legacy[sha]["id"]
              and entry["input_unchanged"] is True and entry["sha256_after"] == sha, "comparison_input_mismatch")
        result = entry["result"]
        check(result["identical"] is True and result["source_coverage_verified"] is True
              and result["volume_differences"] == [] and result["chapter_differences"] == []
              and "catalog" in result, "unverified_structure_or_missing_catalog")
        check(diag._uint(entry["input_bytes_before"]) == diag._uint(entry["input_bytes_after"])
              == diag._uint(result["input_bytes"]) == legacy[sha]["inputBytes"], "input_byte_count_mismatch")
        index[sha] = result
    return summary, index, hashlib.sha256(raw).hexdigest()


def _validate_book(raw: bytes, old: dict, result: dict, titles: list[str]) -> BookEvidence:
    offsets, physical, text = structure._source(raw, result["encoding"])
    check(len(raw) == result["input_bytes"] and len(offsets) - 1 == diag._uint(result["total_lines"])
          and offsets[-1] == diag._uint(result["decoded_utf8_bytes"])
          and text.count("\0") == diag._uint(result["nul_character_count"]), "decoded_statistics_mismatch")
    volumes, chapters = structure._legacy_rows(old, physical)
    for kind, rows in (("volume", volumes), ("chapter", chapters)):
        counts = result["counts"]
        check(all(n is not None for n, _ in rows) and len(rows) == diag._uint(counts[f"rust_{kind}s"])
              == diag._uint(counts[f"{kind}_identical"]) == diag._uint(counts[f"legacy_{kind}s"]),
              "unaligned_source_lines")
    book = analyze_book(text, titles, {n for n, _ in chapters}, {n for n, _ in volumes})
    check(json.dumps(book.catalog, sort_keys=True) == json.dumps(result["catalog"], sort_keys=True),
          "catalog_replay_mismatch")
    return book


def _review(dataset: Path, comparison: Path, legacy: Path, expected_count: int, *, collect=None) -> dict:
    dataset = dataset.resolve(strict=True)
    index, legacy_sha = structure._load_legacy(legacy)
    check(type(expected_count) is int and len(index) == expected_count > 0, "unexpected_book_count")
    summary, records, comparison_sha = _read_comparison(comparison, index, legacy_sha)
    catalogs = structure._load_catalogs(dataset, index)
    files = diag.discover_txt(dataset)
    check(len(files) == expected_count, "unexpected_file_count")
    books, sources = [], {}
    for path in files:
        raw = path.read_bytes()
        sha = hashlib.sha256(raw).hexdigest()
        check(sha not in sources and sha in index, "unexpected_or_duplicate_input")
        sources[sha] = path
        books.append(_validate_book(raw, index[sha], records[sha], catalogs[sha]))
        if collect is not None:
            collect(path, sha, raw, books[-1], records[sha]["counts"]["rust_chapters"])
        del raw

    # Verify every input again after the last book, including those processed first.
    for sha, path in sources.items():
        check(diag._snapshot(path) == (sha, index[sha]["inputBytes"]), "input_changed")
    check(diag._snapshot(legacy)[0] == legacy_sha and diag._snapshot(comparison)[0] == comparison_sha,
          "report_changed")
    check(structure._load_catalogs(dataset, index) == catalogs, "catalog_changed")
    catalog = {
        "books_checked": len(books), "books_with_matches": sum(b.catalog["matched_lines"] > 0 for b in books),
        "books_with_missing": sum(b.counts["gaps"] > 0 for b in books),
        "books_out_of_order": sum(b.counts["inversions"] > 0 for b in books),
        **{k: sum(b.catalog[k] for b in books) for k in TOTALS},
    }
    check(all(diag._uint(summary["catalog"][k]) == value for k, value in catalog.items()),
          "catalog_summary_mismatch")
    totals = {"input_bytes": sum(r["input_bytes"] for r in records.values()),
              **{f"rust_{key}": sum(diag._uint(r["counts"][f"rust_{key}"]) for r in records.values())
                 for key in ("chapters", "volumes")}}
    check(all(diag._uint(summary["totals"][k]) == v for k, v in totals.items()), "structure_summary_mismatch")
    unordered = [b for b in books if b.counts["inversions"]]
    return {
        "stage": "catalog_gap_review", "schema_version": 1,
        "verified_inputs": len(sources), "verified_catalogs": len(books), **totals,
        "hashes": {
            "comparison_sha256": comparison_sha, "legacy_sha256": legacy_sha,
            "reported_cli_sha256": structure._digest(summary["cli_sha256"]),
            "input_set_sha256": hashlib.sha256("".join(sorted(sources)).encode("ascii")).hexdigest(),
            "normalized_catalogs_sha256": hashlib.sha256(json.dumps(
                sorted(catalogs.items()), separators=(",", ":"), ensure_ascii=False).encode("utf8")).hexdigest(),
        },
        "catalog": catalog, "all": _aggregate(books), "focus": _aggregate(_focus(books)),
        "out_of_order": _aggregate(unordered),
        "order_pairs": {k: sum(b.counts[k] for b in books) for k in
                        ("inversions", "one_accepted", "both_accepted", "back_to_opening", "over_100_starts")},
    }


def review(dataset: Path, comparison: Path = DEFAULT_COMPARISON, legacy: Path = structure.DEFAULT_LEGACY,
           *, expected_count: int = 100) -> dict:
    try:
        return _review(dataset, comparison, legacy, expected_count)
    except (KeyError, OSError, RuntimeError, ValueError, TypeError, IndexError, OverflowError) as exc:
        raise Failure("invalid_or_unreadable_input") from exc


def main(arguments=None) -> int:
    parser = argparse.ArgumentParser(description="只读复核整行目录匹配差异，仅输出匿名汇总及散列。")
    parser.add_argument("--dataset", type=Path, required=True)
    parser.add_argument("--comparison", type=Path, default=DEFAULT_COMPARISON)
    parser.add_argument("--legacy", type=Path, default=structure.DEFAULT_LEGACY)
    parser.add_argument("--expected-count", type=int, default=100)
    args = parser.parse_args(arguments)
    try:
        result = review(args.dataset, args.comparison, args.legacy, expected_count=args.expected_count)
    except Failure as exc:
        print(f"目录差异复核未完成，错误码 {exc.code}。", file=sys.stderr)
        return 2
    print(json.dumps(result, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
