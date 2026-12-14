#!/usr/bin/env python3
"""Create a body-free baseline from the JingShuGe 100-book comparison set.

The script reads JSON metadata, TXT names and file sizes. It never opens or hashes
TXT files, and it never opens or extracts archives. By default, output goes to
the repository's ignored target/local-baseline/ directory.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import statistics
import sys
import tempfile
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

TXT_RE = re.compile(r"^(\d{3})_.+\.txt$", re.IGNORECASE)
JSON_RE = re.compile(r"^(\d{3})_.+\.json$", re.IGNORECASE)
SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")
LOCAL_REQUIRED = ("chapters", "volumes")
OFFICIAL_REQUIRED = (
    "catalog_complete", "displayed_chapters", "catalog_chapters",
    "volume_count", "volumes",
)
MANIFEST_REQUIRED = ("id", "category", "local_file", "bytes", "sha256")


def read_json(path: Path) -> Any:
    with path.open("r", encoding="utf-8-sig") as handle:
        return json.load(handle)


def obj(value: Any) -> dict[str, Any]:
    return value if isinstance(value, dict) else {}


def value_present(value: Any) -> bool:
    return value is not None and (not isinstance(value, str) or bool(value.strip()))


def as_int(value: Any) -> int | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, int) and value >= 0:
        return value
    if isinstance(value, str) and value.strip().isdigit():
        return int(value.strip())
    return None


def count_value(value: Any) -> int | None:
    number = as_int(value)
    if number is not None:
        return number
    if isinstance(value, list):
        return len(value)
    return None


def file_id(name: str, pattern: re.Pattern[str]) -> str | None:
    match = pattern.match(Path(name).name)
    return match.group(1) if match else None


def category_for(path: Path, root: Path) -> str:
    try:
        top = path.relative_to(root).parts[0]
    except (ValueError, IndexError):
        return "[unclassified]"
    return re.sub(r"^\d{2}[-_]", "", top) or "[unclassified]"


def walk_txt_metadata(root: Path) -> tuple[dict[str, list[dict[str, Any]]], Counter[str], int]:
    """Collect TXT file names and stat sizes only."""
    by_id: dict[str, list[dict[str, Any]]] = defaultdict(list)
    category_counts: Counter[str] = Counter()
    unmatched_names = 0

    for current, directories, names in os.walk(root, followlinks=False):
        current_path = Path(current)
        directories[:] = sorted(
            name for name in directories
            if not (current_path / name).is_symlink()
        )
        for name in names:
            path = current_path / name
            if path.suffix.lower() != ".txt" or path.is_symlink():
                continue
            category = category_for(path, root)
            category_counts[category] += 1
            book_id = file_id(name, TXT_RE)
            if book_id is None:
                unmatched_names += 1
                continue
            try:
                size = path.stat(follow_symlinks=False).st_size
            except OSError:
                size = None
            by_id[book_id].append({
                "id": book_id,
                "category": category,
                "bytes": size,
                "relative_path": path.relative_to(root).as_posix(),
            })
    return by_id, category_counts, unmatched_names


def field_shapes(documents: dict[str, dict[str, Any]]) -> dict[str, Any]:
    sections = ("root", "source", "local", "official")
    signatures: dict[str, Counter[tuple[str, ...]]] = {name: Counter() for name in sections}
    presence: dict[str, Counter[str]] = {name: Counter() for name in sections}
    for document in documents.values():
        values = {
            "root": document,
            "source": obj(document.get("source")),
            "local": obj(document.get("local")),
            "official": obj(document.get("official")),
        }
        for section, value in values.items():
            keys = tuple(sorted(value))
            signatures[section][keys] += 1
            presence[section].update(keys)
    return {
        "schema_variants": {
            section: [
                {"books": count, "fields": list(keys)}
                for keys, count in sorted(counter.items(), key=lambda item: (-item[1], item[0]))
            ]
            for section, counter in signatures.items()
        },
        "field_presence_counts": {
            section: dict(sorted(counter.items()))
            for section, counter in presence.items()
        },
    }


def load_official(directory: Path) -> tuple[dict[str, list[dict[str, Any]]], list[dict[str, str]]]:
    by_id: dict[str, list[dict[str, Any]]] = defaultdict(list)
    issues: list[dict[str, str]] = []
    if not directory.is_dir():
        return by_id, [{"id": "", "issue": "missing official directory"}]
    for path in sorted(directory.iterdir(), key=lambda item: item.name.casefold()):
        if path.suffix.lower() != ".json" or path.is_symlink() or not path.is_file():
            continue
        book_id = file_id(path.name, JSON_RE)
        if book_id is None:
            issues.append({"id": "", "issue": "filename does not match NNN_*.json"})
            continue
        try:
            document = read_json(path)
        except (OSError, UnicodeError, json.JSONDecodeError):
            issues.append({"id": book_id, "issue": "JSON could not be read"})
            continue
        by_id[book_id].append(obj(document))
    return by_id, issues


def load_optional(path: Path) -> tuple[dict[str, Any] | None, str | None]:
    if not path.is_file():
        return None, "missing"
    try:
        value = read_json(path)
    except (OSError, UnicodeError, json.JSONDecodeError):
        return None, "unreadable"
    return (value, None) if isinstance(value, dict) else (None, "not an object")


def inspect_book(
    book_id: str,
    document: dict[str, Any],
    manifest: dict[str, Any] | None,
    txt: dict[str, Any] | None,
    include_titles: bool,
) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    missing: list[dict[str, Any]] = []
    local = obj(document.get("local"))
    official = obj(document.get("official"))

    missing_root = [key for key in ("id", "local", "official") if key not in document or not value_present(document.get(key))]
    local_stats = {key: count_value(local.get(key)) for key in LOCAL_REQUIRED}
    missing_local = [key for key, value in local_stats.items() if value is None]
    if missing_root:
        missing.append({"id": book_id, "section": "root", "fields": missing_root})
    if missing_local:
        missing.append({"id": book_id, "section": "local", "fields": missing_local})

    missing_official = [key for key in OFFICIAL_REQUIRED if key not in official or not value_present(official.get(key))]
    catalog_chapters = as_int(official.get("catalog_chapters"))
    displayed_chapters = as_int(official.get("displayed_chapters"))
    volume_count = as_int(official.get("volume_count"))
    volumes = official.get("volumes")
    if not isinstance(volumes, list):
        volumes = []
        if "volumes" not in missing_official:
            missing_official.append("volumes")

    chapter_array_count = 0
    declared_volume_chapters = 0
    malformed_volumes = 0
    malformed_chapters = 0
    for volume in volumes:
        if not isinstance(volume, dict):
            malformed_volumes += 1
            continue
        declared = as_int(volume.get("chapter_count"))
        chapters = volume.get("chapters")
        if declared is None or not isinstance(chapters, list):
            malformed_volumes += 1
            chapters = chapters if isinstance(chapters, list) else []
        else:
            declared_volume_chapters += declared
        chapter_array_count += len(chapters)
        for chapter in chapters:
            if not isinstance(chapter, dict) or not value_present(chapter.get("title")) or not value_present(chapter.get("url")):
                malformed_chapters += 1

    if missing_official:
        missing.append({"id": book_id, "section": "official", "fields": sorted(set(missing_official))})

    complete = official.get("catalog_complete") is True
    official_consistent = (
        catalog_chapters is not None
        and displayed_chapters == catalog_chapters
        and declared_volume_chapters == catalog_chapters
        and chapter_array_count == catalog_chapters
        and volume_count == len(volumes)
        and malformed_volumes == 0
        and malformed_chapters == 0
    )
    local_details = local.get("volume_details")
    local_detail_count = len(local_details) if isinstance(local_details, list) else None
    local_volume_consistent = (
        local_stats["volumes"] is None
        or local_detail_count is None
        or local_stats["volumes"] == local_detail_count
    )

    row: dict[str, Any] = {
        "id": book_id,
        "category": txt.get("category") if txt else None,
        "txt_bytes": txt.get("bytes") if txt else None,
        "local_chapters": local_stats["chapters"],
        "local_volumes": local_stats["volumes"],
        "official_chapters": catalog_chapters,
        "official_displayed_chapters": displayed_chapters,
        "official_volumes": volume_count,
        "official_catalog_complete": complete,
        "official_chapter_entries": chapter_array_count,
        "metadata_complete": not missing and complete and malformed_chapters == 0,
        "official_counts_consistent": official_consistent,
        "local_volume_details_consistent": local_volume_consistent,
    }
    if include_titles:
        row["local_title"] = document.get("local_title")
        row["local_author"] = document.get("local_author")

    if manifest is not None:
        manifest_bytes = as_int(manifest.get("bytes"))
        source_file = str(manifest.get("local_file", "")).replace("\\", "/").split("/")[-1]
        source_id = file_id(source_file, TXT_RE)
        row["manifest_bytes"] = manifest_bytes
        row["manifest_size_matches_txt"] = (
            txt is not None and manifest_bytes is not None and txt.get("bytes") == manifest_bytes
        )
        row["manifest_filename_id_matches"] = source_id == book_id
        row["manifest_sha256_present"] = (
            isinstance(manifest.get("sha256"), str)
            and SHA256_RE.fullmatch(manifest["sha256"].strip()) is not None
        )
        row["manifest_category_matches"] = (
            not value_present(manifest.get("category"))
            or txt is None
            or str(manifest["category"]).strip() == txt["category"]
        )
        missing_manifest = [
            key for key in MANIFEST_REQUIRED
            if key not in manifest or not value_present(manifest.get(key))
        ]
        if missing_manifest:
            missing.append({"id": book_id, "section": "manifest", "fields": missing_manifest})
    else:
        row.update({
            "manifest_bytes": None,
            "manifest_size_matches_txt": False,
            "manifest_filename_id_matches": False,
            "manifest_sha256_present": False,
            "manifest_category_matches": False,
        })
        missing.append({"id": book_id, "section": "manifest", "fields": ["unique book entry"]})

    document_id = str(document.get("id", "")).strip().zfill(3)
    if document_id != book_id:
        missing.append({"id": book_id, "section": "root", "fields": ["id differs from filename"]})

    return row, missing


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Create a body-free 100-book baseline JSON.")
    parser.add_argument("--dataset", required=True, type=Path, help="comparison-set root directory")
    parser.add_argument("--expected-books", type=int, default=100, help="expected numbered book count")
    parser.add_argument(
        "--output",
        type=Path,
        default=Path(__file__).resolve().parents[1] / "target" / "local-baseline" / "baseline.json",
        help="output JSON path. Defaults to ignored target/local-baseline/baseline.json.",
    )
    parser.add_argument("--include-titles", action="store_true", help="include local title and author fields")
    parser.add_argument("--overwrite", action="store_true", help="replace an existing output")
    args = parser.parse_args(argv)

    dataset = args.dataset.expanduser().resolve()
    if not dataset.is_dir():
        parser.error(f"Dataset directory does not exist: {dataset}")
    if args.expected_books < 1:
        parser.error("--expected-books must be at least 1")
    output = args.output.expanduser().resolve()
    try:
        output.relative_to(dataset)
        parser.error("Output must be outside the source dataset directory.")
    except ValueError:
        pass

    txt_by_id, category_counts, unmatched_txt = walk_txt_metadata(dataset)
    official_by_id, official_issues = load_official(dataset / "官方目录")
    manifest_path = dataset / "清单与对照" / "选书清单.json"
    manifest, manifest_error = load_optional(manifest_path)
    manifest_books = manifest.get("books", []) if manifest else []
    if not isinstance(manifest_books, list):
        manifest_books = []

    manifest_by_id: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for entry in manifest_books:
        if isinstance(entry, dict):
            book_id = str(entry.get("id", "")).strip()
            book_id = book_id.zfill(3) if book_id.isdigit() and len(book_id) <= 3 else ""
            if book_id:
                manifest_by_id[book_id].append(entry)

    expected_ids = [f"{number:03d}" for number in range(1, args.expected_books + 1)]
    expected_set = set(expected_ids)
    duplicate_ids = {
        "txt": sorted(key for key, values in txt_by_id.items() if len(values) > 1),
        "official": sorted(key for key, values in official_by_id.items() if len(values) > 1),
        "manifest": sorted(key for key, values in manifest_by_id.items() if len(values) > 1),
    }
    documents = {
        book_id: rows[0]
        for book_id, rows in official_by_id.items()
        if len(rows) == 1
    }
    schema = field_shapes(documents)

    records: list[dict[str, Any]] = []
    missing_metadata: list[dict[str, Any]] = []
    for book_id in expected_ids:
        txt_rows = txt_by_id.get(book_id, [])
        official_rows = official_by_id.get(book_id, [])
        manifest_rows = manifest_by_id.get(book_id, [])
        txt = txt_rows[0] if len(txt_rows) == 1 else None
        document = official_rows[0] if len(official_rows) == 1 else {}
        manifest_entry = manifest_rows[0] if len(manifest_rows) == 1 else None
        row, missing = inspect_book(book_id, document, manifest_entry, txt, args.include_titles)
        if txt is None:
            missing.append({"id": book_id, "section": "txt", "fields": ["unique filename mapping"]})
        if not document:
            missing.append({"id": book_id, "section": "official", "fields": ["unique JSON mapping"]})
        records.append(row)
        missing_metadata.extend(missing)

    missing_ids = {
        "txt": sorted(expected_set - set(txt_by_id)),
        "official": sorted(expected_set - set(official_by_id)),
        "manifest": sorted(expected_set - set(manifest_by_id)),
    }
    unexpected_ids = {
        "txt": sorted(set(txt_by_id) - expected_set),
        "official": sorted(set(official_by_id) - expected_set),
        "manifest": sorted(set(manifest_by_id) - expected_set),
    }

    sizes = sorted(
        row["txt_bytes"] for row in records
        if isinstance(row.get("txt_bytes"), int)
    )
    local_chapters = sum(row["local_chapters"] or 0 for row in records)
    local_volumes = sum(row["local_volumes"] or 0 for row in records)
    official_chapters = sum(row["official_chapters"] or 0 for row in records)
    official_displayed = sum(row["official_displayed_chapters"] or 0 for row in records)
    official_volumes = sum(row["official_volumes"] or 0 for row in records)
    official_entries = sum(row["official_chapter_entries"] for row in records)
    complete_count = sum(row["official_catalog_complete"] for row in records)
    metadata_complete_count = sum(row["metadata_complete"] for row in records)
    official_consistent_count = sum(row["official_counts_consistent"] for row in records)
    local_stats_complete_count = sum(
        row["local_chapters"] is not None and row["local_volumes"] is not None
        for row in records
    )
    size_mismatches = sum(not row["manifest_size_matches_txt"] for row in records)
    filename_mismatches = sum(not row["manifest_filename_id_matches"] for row in records)
    hash_metadata_missing = sum(not row["manifest_sha256_present"] for row in records)
    category_mismatches = sum(not row["manifest_category_matches"] for row in records)

    title_author_pairs = []
    official_book_ids = []
    for document in documents.values():
        title, author = document.get("local_title"), document.get("local_author")
        if value_present(title) and value_present(author):
            title_author_pairs.append((str(title).strip().casefold(), str(author).strip().casefold()))
        official_id = obj(document.get("official")).get("book_id")
        if value_present(official_id):
            official_book_ids.append(str(official_id).strip())
    duplicate_title_author_pairs = len(title_author_pairs) - len(set(title_author_pairs))
    duplicate_official_book_ids = len(official_book_ids) - len(set(official_book_ids))

    validation_path = dataset / "清单与对照" / "校验结果.json"
    independent_path = dataset / "清单与对照" / "独立校验.json"
    validation, validation_error = load_optional(validation_path)
    independent, independent_error = load_optional(independent_path)

    reference_actual = {
        "total_books": len(records),
        "txt_files": sum(len(items) for items in txt_by_id.values()),
        "official_files": sum(len(items) for items in official_by_id.values()),
        "official_complete": complete_count,
        "duplicates": duplicate_title_author_pairs,
        "official_chapter_rows": official_chapters,
        "official_volume_rows": official_volumes,
        "local_volume_rows": local_volumes,
    }
    reference_mismatches: list[str] = []
    if validation:
        for key, actual in reference_actual.items():
            reference_value = as_int(validation.get(key))
            if reference_value is not None and reference_value != actual:
                reference_mismatches.append(f"校验结果.json:{key}")
    if independent:
        independent_actual = {
            "books": len(records),
            "official_files": sum(len(items) for items in official_by_id.values()),
            "official_chapters": official_chapters,
            "official_volume_groups": official_volumes,
            "local_volume_groups": local_volumes,
            "official_chapter_csv_rows": official_entries,
            "official_volume_csv_rows": official_volumes,
            "local_volume_csv_rows": local_volumes,
        }
        for key, actual in independent_actual.items():
            reference_value = as_int(independent.get(key))
            if reference_value is not None and reference_value != actual:
                reference_mismatches.append(f"独立校验.json:{key}")
        if independent.get("passed") is not True or independent.get("issues") != []:
            reference_mismatches.append("独立校验.json:passed/issues")

    manifest_counts = manifest.get("counts") if manifest else None
    category_count_mismatches = []
    if isinstance(manifest_counts, dict):
        for category, count in category_counts.items():
            expected = as_int(manifest_counts.get(category))
            if expected is not None and expected != count:
                category_count_mismatches.append(category)

    checks = []

    def add(name: str, passed: bool, actual: Any, expected: Any) -> None:
        checks.append({"name": name, "passed": bool(passed), "actual": actual, "expected": expected})

    add("txt_id_coverage", not missing_ids["txt"] and not unexpected_ids["txt"] and not duplicate_ids["txt"] and unmatched_txt == 0, len(set(txt_by_id)), args.expected_books)
    add("official_json_id_coverage", not missing_ids["official"] and not unexpected_ids["official"] and not duplicate_ids["official"] and not official_issues, len(set(official_by_id)), args.expected_books)
    add("manifest_id_coverage", not missing_ids["manifest"] and not unexpected_ids["manifest"] and not duplicate_ids["manifest"] and manifest_error is None, len(set(manifest_by_id)), args.expected_books)
    add("manifest_txt_filename_mapping", filename_mismatches == 0, filename_mismatches, 0)
    add("manifest_txt_size_metadata", size_mismatches == 0, size_mismatches, 0)
    add("manifest_sha256_metadata_present", hash_metadata_missing == 0, hash_metadata_missing, 0)
    add("manifest_category_mapping", category_mismatches == 0, category_mismatches, 0)
    add("official_catalogs_complete", complete_count == args.expected_books, complete_count, args.expected_books)
    add("official_chapter_volume_counts", official_consistent_count == args.expected_books, official_consistent_count, args.expected_books)
    add("local_statistics_present", local_stats_complete_count == args.expected_books, local_stats_complete_count, args.expected_books)
    add("core_metadata_complete", metadata_complete_count == args.expected_books, metadata_complete_count, args.expected_books)
    add("unique_local_title_author_pairs", duplicate_title_author_pairs == 0, duplicate_title_author_pairs, 0)
    add("unique_official_book_ids", duplicate_official_book_ids == 0, duplicate_official_book_ids, 0)
    add("manifest_category_counts", not category_count_mismatches, category_count_mismatches, [])
    add("reference_report_consistency", not reference_mismatches, reference_mismatches, [])
    add("independent_validation_passed", bool(independent and independent.get("passed") is True and independent.get("issues") == []), bool(independent and independent.get("passed") is True and independent.get("issues") == []), True)

    report = {
        "schema_version": 1,
        "generated_at_utc": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
        "dataset": {
            "directory_name": dataset.name,
            "expected_books": args.expected_books,
            "reference_files_present": {
                "selection_manifest_json": manifest_path.is_file(),
                "validation_result_json": validation_path.is_file(),
                "independent_validation_json": independent_path.is_file(),
                "validation_report_md": (dataset / "校验报告.md").is_file(),
                "readme_md": (dataset / "README.md").is_file(),
            },
        },
        "read_policy": {
            "txt_content_read": False,
            "txt_content_hashed": False,
            "archive_opened_or_extracted": False,
            "txt_metadata_used": ["filename", "category directory", "byte length"],
            "chapter_titles_and_urls_emitted": False,
            "local_titles_included": args.include_titles,
        },
        "summary": {
            "books": len(records),
            "txt_files": sum(len(items) for items in txt_by_id.values()),
            "official_json_files": sum(len(items) for items in official_by_id.values()),
            "manifest_books": len(manifest_books),
            "category_counts": dict(sorted(category_counts.items())),
            "id_coverage": {
                "expected_first": expected_ids[0],
                "expected_last": expected_ids[-1],
                "missing": missing_ids,
                "unexpected": unexpected_ids,
                "duplicates": duplicate_ids,
            },
            "txt_size_bytes": {
                "files_with_size": len(sizes),
                "total": sum(sizes),
                "min": sizes[0] if sizes else None,
                "median": statistics.median(sizes) if sizes else None,
                "max": sizes[-1] if sizes else None,
            },
            "local": {"chapters": local_chapters, "volumes": local_volumes},
            "official": {
                "complete_catalogs": complete_count,
                "chapters": official_chapters,
                "displayed_chapters": official_displayed,
                "volumes": official_volumes,
                "chapter_entries": official_entries,
            },
            "metadata": {
                "core_complete_books": metadata_complete_count,
                "missing_field_records": missing_metadata,
                "official_filename_or_json_issues": official_issues,
                "unmatched_txt_filename_count": unmatched_txt,
                "manifest_size_mismatch_count": size_mismatches,
                "manifest_sha256_metadata_missing_count": hash_metadata_missing,
                "manifest_filename_id_mismatch_count": filename_mismatches,
                "manifest_category_mismatch_count": category_mismatches,
                "manifest_category_count_mismatches": category_count_mismatches,
                "duplicate_local_title_author_pairs": duplicate_title_author_pairs,
                "duplicate_official_book_ids": duplicate_official_book_ids,
                **field_shapes(documents),
            },
            "reference_reports": {
                "validation_result": {
                    "present": validation is not None,
                    "error": validation_error,
                    **{
                        key: validation.get(key)
                        for key in reference_actual
                        if validation is not None and key in validation
                    },
                    "checks": validation.get("checks", {}) if validation else {},
                },
                "independent_validation": {
                    "present": independent is not None,
                    "error": independent_error,
                    **{
                        key: independent.get(key)
                        for key in (
                            "books", "official_files", "official_chapters",
                            "official_volume_groups", "local_volume_groups",
                            "official_chapter_csv_rows", "official_volume_csv_rows",
                            "local_volume_csv_rows", "passed",
                        )
                        if independent is not None and key in independent
                    },
                    "issue_count": len(independent.get("issues", [])) if independent and isinstance(independent.get("issues"), list) else None,
                },
            },
        },
        "checks": checks,
        "books": records,
        "notes": [
            "Manifest SHA-256 values are checked for presence and format only. TXT files are never hashed.",
            "Official chapter title and URL fields are checked for presence and count consistency, then omitted from the baseline.",
            "Optional JSON fields can vary. Field-presence counts and schema variants are reported without assuming one full schema.",
        ],
    }

    output = args.output.expanduser().resolve()
    try:
        output.relative_to(dataset)
        parser.error("Output must be outside the source dataset directory.")
    except ValueError:
        pass
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists() and not args.overwrite:
        print(f"Output already exists. Choose another path or pass --overwrite: {output}", file=sys.stderr)
        return 2
    payload = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    temp_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", newline="\n",
            dir=output.parent, prefix=f".{output.name}.", suffix=".tmp", delete=False,
        ) as handle:
            temp_path = Path(handle.name)
            handle.write(payload)
        os.replace(temp_path, output)
    except OSError as error:
        print(f"Could not write baseline: {error}", file=sys.stderr)
        return 2
    finally:
        if temp_path is not None and temp_path.exists():
            temp_path.unlink()

    failed = [item for item in checks if not item["passed"]]
    print(f"Baseline: {output}")
    print(
        f"Summary: books={len(records)} txt={sum(len(items) for items in txt_by_id.values())} "
        f"official_json={sum(len(items) for items in official_by_id.values())} "
        f"local_chapters={local_chapters} local_volumes={local_volumes} "
        f"official_chapters={official_chapters} official_volumes={official_volumes} "
        f"checks={len(checks) - len(failed)}/{len(checks)}"
    )
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
