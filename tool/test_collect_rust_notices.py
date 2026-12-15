"""Synthetic tests for the offline Rust license collector."""
from __future__ import annotations

import contextlib
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest


SPEC = importlib.util.spec_from_file_location(
    "rust_notices_under_test", Path(__file__).with_name("collect_rust_notices.py"),
)
assert SPEC is not None and SPEC.loader is not None
NOTICES = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(NOTICES)


class RustNoticesTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="jingshuge-notices-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.metadata = self.root / "metadata.json"
        self.output = self.root / "notices"
        self.document = {"workspace_members": [], "packages": []}

    def package(self, name="example", version="1.0.0", source="registry+https://example.invalid/index", **extra):
        directory = self.root / f"crate-{len(self.document['packages'])}"
        directory.mkdir()
        package = {
            "id": f"{source}#{name}@{version}", "name": name, "version": version,
            "source": source, "manifest_path": str(directory / "Cargo.toml"),
            "license": "MIT OR Apache-2.0", "license_file": None,
        }
        package.update(extra)
        self.document["packages"].append(package)
        return directory, package

    def collect(self):
        self.metadata.write_text(json.dumps(self.document), encoding="utf-8")
        return NOTICES.collect_notices(self.metadata, self.output)

    def test_prefixes_bytes_hash_and_no_local_paths(self):
        directory, _ = self.package()
        names = ["LICENSE", "license-MIT", "Licence.txt", "COPYING", "Notice.md", "UNLICENSE"]
        for name in names:
            (directory / name).write_bytes(b"license\r\n\xff\x00")
        (directory / "README.md").write_text("unrelated", encoding="utf-8")
        (directory / "LICENSE-directory").mkdir()
        index = self.collect()
        self.assertEqual(index["file_count"], len(names))
        for item in index["packages"][0]["files"]:
            self.assertEqual((self.output / item["path"]).read_bytes(), b"license\r\n\xff\x00")
            self.assertEqual(item["sha256"], hashlib.sha256(b"license\r\n\xff\x00").hexdigest())
            self.assertEqual(item["bytes"], len(b"license\r\n\xff\x00"))
            self.assertFalse(Path(item["path"]).is_absolute())
        raw_index = (self.output / "index.json").read_text(encoding="utf-8")
        self.assertNotIn(str(self.root), raw_index)
        self.assertNotIn("manifest_path", raw_index)
        self.assertEqual(index["missing"], [])

    def test_only_r_efi_authors_with_a_grant_is_a_license(self):
        valid, _ = self.package("r-efi", "7.2.0")
        other, _ = self.package("other")
        invalid, _ = self.package("r-efi", "0.1.0")
        grant = b"AUTHORS-MIT:\nPermission is hereby granted, free of charge"
        for directory in (valid, other):
            (directory / "AUTHORS").write_bytes(grant)
        (invalid / "AUTHORS").write_bytes(b"Authors only")
        index = self.collect()
        self.assertEqual(index["file_count"], 1)
        self.assertEqual((self.output / "r-efi-7.2.0/AUTHORS").read_bytes(), grant)
        self.assertEqual(len(index["missing"]), 2)

    def test_workspace_and_non_registry_are_excluded(self):
        _, workspace = self.package("workspace")
        self.document["workspace_members"].append(workspace["id"])
        self.package("git-package", source="git+https://example.invalid/repo")
        self.package("local-package", source=None)
        directory, _ = self.package("registry-package")
        (directory / "LICENSE").write_text("license", encoding="utf-8")
        index = self.collect()
        self.assertEqual([item["name"] for item in index["packages"]], ["registry-package"])

    def test_nested_declared_file_and_null_license(self):
        directory, _ = self.package(license_file="legal/terms.txt", license=None)
        (directory / "legal").mkdir()
        (directory / "legal" / "terms.txt").write_bytes(b"terms")
        index = self.collect()
        self.assertEqual(index["file_count"], 1)
        self.assertIsNone(index["packages"][0]["license"])
        self.assertEqual(index["packages"][0]["files"][0]["path"], "example-1.0.0/legal/terms.txt")

    def test_absolute_declared_file_inside_crate_and_deduplication(self):
        directory, package = self.package()
        path = directory / "LICENSE"
        path.write_bytes(b"terms")
        package["license_file"] = str(path)
        self.assertEqual(self.collect()["file_count"], 1)

    def test_outside_declared_file_is_not_read(self):
        secret = self.root / "private.txt"
        secret.write_text("private payload", encoding="utf-8")
        self.package(license_file=str(secret))
        index = self.collect()
        self.assertEqual(index["file_count"], 0)
        self.assertIn("license_path_outside_crate", index["packages"][0]["issues"])
        self.assertEqual(index["missing"][0]["reason"], "license_text_not_found")
        self.assertNotIn("private", json.dumps(index))

    def test_parent_relative_declared_file_is_not_read(self):
        (self.root / "outside.txt").write_bytes(b"outside")
        self.package(license_file="../outside.txt")
        self.assertEqual(self.collect()["file_count"], 0)

    def test_outside_symlink_is_not_read(self):
        directory, _ = self.package()
        outside = self.root / "outside.txt"
        outside.write_bytes(b"private payload")
        try:
            (directory / "LICENSE").symlink_to(outside)
        except OSError:
            self.skipTest("Creating symlinks is unavailable")
        index = self.collect()
        self.assertEqual(index["file_count"], 0)
        self.assertIn("license_path_outside_crate", index["packages"][0]["issues"])

    def test_missing_texts_do_not_fail_cli(self):
        self.package(license="Apache-2.0/MIT")
        self.metadata.write_text(json.dumps(self.document), encoding="utf-8")
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            result = NOTICES.main(["--metadata", str(self.metadata), "--output", str(self.output)])
        self.assertEqual(result, 0)
        self.assertIn("example 1.0.0", output.getvalue())
        index = json.loads((self.output / "index.json").read_text(encoding="utf-8"))
        self.assertEqual(len(index["missing"]), 1)
        self.assertEqual(index["packages"][0]["license"], "Apache-2.0/MIT")

    def test_existing_output_is_preserved(self):
        self.package()
        self.output.mkdir()
        marker = self.output / "keep.txt"
        marker.write_bytes(b"unchanged")
        with self.assertRaisesRegex(ValueError, "output_already_exists"):
            self.collect()
        self.assertEqual(list(self.output.iterdir()), [marker])
        self.assertEqual(marker.read_bytes(), b"unchanged")

    def test_output_inside_crate_is_rejected(self):
        directory, _ = self.package()
        self.output = directory / "new-output"
        with self.assertRaisesRegex(ValueError, "output_inside_crate"):
            self.collect()
        self.assertFalse(self.output.exists())

    def test_same_name_version_different_registries_do_not_collide(self):
        first, _ = self.package()
        second, _ = self.package(source="registry+https://another.invalid/index")
        (first / "LICENSE").write_bytes(b"first")
        (second / "LICENSE").write_bytes(b"second")
        index = self.collect()
        self.assertEqual(len({item["directory"] for item in index["packages"]}), 2)
        self.assertEqual({(self.output / item["files"][0]["path"]).read_bytes() for item in index["packages"]}, {b"first", b"second"})


if __name__ == "__main__":
    unittest.main()
