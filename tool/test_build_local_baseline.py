"""Synthetic tests for the metadata-only local baseline builder.

Run from the repository root with
    python -B -m unittest discover -s tool -p test_build_local_baseline.py -v
All datasets and outputs live in TemporaryDirectory instances.
"""
from __future__ import annotations

import builtins
import contextlib
import importlib.util
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock


SCRIPT_PATH = Path(__file__).with_name("build_local_baseline.py")
SPEC = importlib.util.spec_from_file_location("build_local_baseline_under_test", SCRIPT_PATH)
assert SPEC is not None and SPEC.loader is not None
BASELINE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(BASELINE)


class BuildLocalBaselineTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="jingshuge-baseline-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.dataset = self.root / "dataset"
        self.output = self.root / "output" / "baseline.json"
        self.txt_paths: dict[str, Path] = {}
        self.official_paths: dict[str, Path] = {}

    def write_json(self, path: Path, value: object) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(value, ensure_ascii=False), encoding="utf-8")

    def make_dataset(self, count: int = 1) -> None:
        books = []
        for number in range(1, count + 1):
            book_id = f"{number:03d}"
            txt = self.dataset / "01-玄幻" / f"{book_id}_synthetic.txt"
            txt.parent.mkdir(parents=True, exist_ok=True)
            # Deliberately invalid UTF-8. Metadata-only processing must never decode it.
            txt.write_bytes(b"\xff\xfeBODY_MUST_NEVER_APPEAR_" + book_id.encode("ascii"))
            self.txt_paths[book_id] = txt
            document = {
                "id": book_id,
                "local_title": f"Synthetic title {book_id}",
                "local_author": f"Synthetic author {book_id}",
                "source": {},
                "local": {
                    "chapters": 2,
                    "volumes": 1,
                    "volume_details": [{"name": "Synthetic volume"}],
                },
                "official": {
                    "book_id": f"official-{book_id}",
                    "catalog_complete": True,
                    "displayed_chapters": 2,
                    "catalog_chapters": 2,
                    "volume_count": 1,
                    "volumes": [{
                        "chapter_count": 2,
                        "chapters": [
                            {"title": "Synthetic chapter one", "url": "https://example.invalid/1"},
                            {"title": "Synthetic chapter two", "url": "https://example.invalid/2"},
                        ],
                    }],
                },
            }
            official_path = self.dataset / "官方目录" / f"{book_id}_synthetic.json"
            self.write_json(official_path, document)
            self.official_paths[book_id] = official_path
            books.append({
                "id": book_id,
                "category": "玄幻",
                "local_file": txt.relative_to(self.dataset).as_posix(),
                "bytes": txt.stat().st_size,
                # This value is intentionally unrelated to the body. Only its format is used.
                "sha256": "0" * 64,
            })
        self.manifest_path = self.dataset / "清单与对照" / "选书清单.json"
        self.write_json(self.manifest_path, {"books": books, "counts": {"玄幻": count}})
        self.write_json(self.dataset / "清单与对照" / "校验结果.json", {
            "total_books": count,
            "txt_files": count,
            "official_files": count,
            "official_complete": count,
            "duplicates": 0,
            "official_chapter_rows": count * 2,
            "official_volume_rows": count,
            "local_volume_rows": count,
        })
        self.write_json(self.dataset / "清单与对照" / "独立校验.json", {
            "books": count,
            "official_files": count,
            "official_chapters": count * 2,
            "official_volume_groups": count,
            "local_volume_groups": count,
            "official_chapter_csv_rows": count * 2,
            "official_volume_csv_rows": count,
            "local_volume_csv_rows": count,
            "passed": True,
            "issues": [],
        })

    def invoke(self, expected_books: int = 1, output: Path | None = None,
               overwrite: bool = False) -> tuple[int, str, str]:
        arguments = ["--dataset", str(self.dataset), "--expected-books", str(expected_books),
                     "--output", str(output if output is not None else self.output)]
        if overwrite:
            arguments.append("--overwrite")
        stdout, stderr = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            result = BASELINE.main(arguments)
        return result, stdout.getvalue(), stderr.getvalue()

    def report(self) -> dict:
        return json.loads(self.output.read_text(encoding="utf-8"))

    def check(self, report: dict, name: str) -> dict:
        return next(item for item in report["checks"] if item["name"] == name)

    def test_invalid_utf8_txt_is_never_opened_hashed_or_emitted(self) -> None:
        self.make_dataset()
        txt = self.txt_paths["001"]
        original_open = Path.open
        original_builtin_open = builtins.open
        original_io_open = io.open
        original_os_open = BASELINE.os.open

        def reject_txt(path: object) -> None:
            if isinstance(path, (str, bytes, Path)) and str(path).casefold().endswith(".txt"):
                raise AssertionError(f"TXT body was opened: {path}")

        def guard_open(path: Path, *args, **kwargs):
            reject_txt(path)
            return original_open(path, *args, **kwargs)

        def guard_builtin_open(path, *args, **kwargs):
            reject_txt(path)
            return original_builtin_open(path, *args, **kwargs)

        def guard_io_open(path, *args, **kwargs):
            reject_txt(path)
            return original_io_open(path, *args, **kwargs)

        def guard_os_open(path, *args, **kwargs):
            reject_txt(path)
            return original_os_open(path, *args, **kwargs)

        with mock.patch.object(Path, "open", guard_open), \
                mock.patch("builtins.open", guard_builtin_open), \
                mock.patch.object(io, "open", guard_io_open), \
                mock.patch.object(BASELINE.os, "open", guard_os_open):
            result, stdout, stderr = self.invoke()
        self.assertEqual(result, 0, stdout + stderr)
        payload = self.output.read_text(encoding="utf-8")
        self.assertNotIn("BODY_MUST_NEVER_APPEAR", payload)
        self.assertNotIn("Synthetic title", payload)
        report = json.loads(payload)
        self.assertEqual(report["books"][0]["txt_bytes"], txt.stat().st_size)
        self.assertFalse(report["read_policy"]["txt_content_read"])
        self.assertFalse(report["read_policy"]["txt_content_hashed"])
        self.assertTrue(self.check(report, "manifest_sha256_metadata_present")["passed"])

    def test_two_book_numbered_coverage_uses_zero_padded_ids(self) -> None:
        self.make_dataset(2)
        result, stdout, stderr = self.invoke(expected_books=2)
        self.assertEqual(result, 0, stdout + stderr)
        report = self.report()
        self.assertEqual([book["id"] for book in report["books"]], ["001", "002"])
        coverage = report["summary"]["id_coverage"]
        self.assertEqual((coverage["expected_first"], coverage["expected_last"]), ("001", "002"))
        for name in ("txt_id_coverage", "official_json_id_coverage", "manifest_id_coverage"):
            self.assertTrue(self.check(report, name)["passed"], name)
        self.assertTrue(all(item["passed"] for item in report["checks"]))

    def test_missing_number_is_reported_for_all_three_sources(self) -> None:
        self.make_dataset(2)
        self.txt_paths["002"].unlink()
        self.official_paths["002"].unlink()
        manifest = json.loads(self.manifest_path.read_text(encoding="utf-8"))
        manifest["books"] = manifest["books"][:1]
        self.write_json(self.manifest_path, manifest)
        result, _, _ = self.invoke(expected_books=2)
        self.assertEqual(result, 1)
        report = self.report()
        for source in ("txt", "official", "manifest"):
            self.assertEqual(report["summary"]["id_coverage"]["missing"][source], ["002"])
        for name in ("txt_id_coverage", "official_json_id_coverage", "manifest_id_coverage"):
            self.assertFalse(self.check(report, name)["passed"], name)

    def test_duplicate_number_is_reported_for_all_three_sources(self) -> None:
        self.make_dataset()
        (self.txt_paths["001"].parent / "001_duplicate.txt").write_bytes(b"duplicate body")
        duplicate_document = json.loads(self.official_paths["001"].read_text(encoding="utf-8"))
        self.write_json(self.official_paths["001"].with_name("001_duplicate.json"), duplicate_document)
        manifest = json.loads(self.manifest_path.read_text(encoding="utf-8"))
        manifest["books"].append(dict(manifest["books"][0]))
        self.write_json(self.manifest_path, manifest)
        result, _, _ = self.invoke()
        self.assertEqual(result, 1)
        report = self.report()
        for source in ("txt", "official", "manifest"):
            self.assertEqual(report["summary"]["id_coverage"]["duplicates"][source], ["001"])
        for name in ("txt_id_coverage", "official_json_id_coverage", "manifest_id_coverage"):
            self.assertFalse(self.check(report, name)["passed"], name)

    def test_unexpected_number_is_reported_for_all_three_sources(self) -> None:
        self.make_dataset(2)
        result, _, _ = self.invoke(expected_books=1)
        self.assertEqual(result, 1)
        report = self.report()
        for source in ("txt", "official", "manifest"):
            self.assertEqual(report["summary"]["id_coverage"]["unexpected"][source], ["002"])
        for name in ("txt_id_coverage", "official_json_id_coverage", "manifest_id_coverage"):
            self.assertFalse(self.check(report, name)["passed"], name)

    def test_source_directory_outputs_are_rejected_before_any_write(self) -> None:
        self.make_dataset()
        for candidate in (self.dataset / "baseline.json",
                          self.dataset / "new-output" / "baseline.json",
                          self.dataset / "outside" / ".." / "baseline.json"):
            with self.subTest(output=candidate):
                stderr = io.StringIO()
                with contextlib.redirect_stderr(stderr), self.assertRaises(SystemExit) as error:
                    self.invoke(output=candidate)
                self.assertEqual(error.exception.code, 2)
                self.assertFalse((self.dataset / "baseline.json").exists())
                self.assertFalse((self.dataset / "new-output").exists())
                self.assertFalse((self.dataset / "outside").exists())

    def test_existing_output_is_preserved_without_overwrite(self) -> None:
        self.make_dataset()
        self.output.parent.mkdir(parents=True)
        sentinel = b"PRESERVE_EXISTING_OUTPUT\x00\xff"
        self.output.write_bytes(sentinel)
        result, _, stderr = self.invoke()
        self.assertEqual(result, 2)
        self.assertIn("Output already exists", stderr)
        self.assertEqual(self.output.read_bytes(), sentinel)
        self.assertEqual(list(self.output.parent.iterdir()), [self.output])

    def test_explicit_overwrite_replaces_existing_output(self) -> None:
        self.make_dataset()
        self.output.parent.mkdir(parents=True)
        self.output.write_bytes(b"old output")
        result, stdout, stderr = self.invoke(overwrite=True)
        self.assertEqual(result, 0, stdout + stderr)
        self.assertEqual(self.report()["summary"]["books"], 1)
        self.assertEqual(list(self.output.parent.iterdir()), [self.output])

    def test_archives_are_never_opened_or_extracted(self) -> None:
        self.make_dataset()
        for name in ("sample.zip", "sample.7z", "sample.rar", "sample.tar.gz"):
            (self.dataset / name).write_bytes(b"\xffARCHIVE_BODY_MUST_NEVER_APPEAR")
        original_open = Path.open
        original_os_open = BASELINE.os.open

        def archive_path(value: object) -> bool:
            return isinstance(value, (str, bytes, Path)) and any(
                str(value).casefold().endswith(suffix) for suffix in (".zip", ".7z", ".rar", ".gz"))

        def guard_open(path: Path, *args, **kwargs):
            if archive_path(path):
                raise AssertionError(f"Archive was opened: {path}")
            return original_open(path, *args, **kwargs)

        def guard_os_open(path, *args, **kwargs):
            if archive_path(path):
                raise AssertionError(f"Archive was opened through os.open: {path}")
            return original_os_open(path, *args, **kwargs)

        with mock.patch.object(Path, "open", guard_open), \
                mock.patch.object(BASELINE.os, "open", guard_os_open), \
                mock.patch("builtins.open", side_effect=AssertionError("Unexpected builtins.open")), \
                mock.patch("zipfile.ZipFile", side_effect=AssertionError("ZIP archive accessed")), \
                mock.patch("tarfile.open", side_effect=AssertionError("TAR archive accessed")), \
                mock.patch("shutil.unpack_archive", side_effect=AssertionError("Archive extraction attempted")):
            result, stdout, stderr = self.invoke()
        self.assertEqual(result, 0, stdout + stderr)
        report = self.report()
        self.assertFalse(report["read_policy"]["archive_opened_or_extracted"])
        self.assertNotIn("ARCHIVE_BODY_MUST_NEVER_APPEAR", self.output.read_text(encoding="utf-8"))
        self.assertEqual(report["summary"]["txt_files"], 1)
        self.assertFalse(any(path.is_dir() for path in self.dataset.iterdir()
                             if path.name not in ("01-玄幻", "官方目录", "清单与对照")))


if __name__ == "__main__":
    unittest.main()
