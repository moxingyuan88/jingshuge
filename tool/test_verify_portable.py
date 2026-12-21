"""Synthetic Windows package fixtures. No local builds or book files are used."""
from __future__ import annotations

from contextlib import redirect_stderr, redirect_stdout
import hashlib
import io
import json
from pathlib import Path
import stat
import struct
import tempfile
import unittest
from unittest.mock import patch
import warnings
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

if __package__:
    from . import verify_portable as verify
else:
    import verify_portable as verify


GUI = "jingshuge-2.0.0-alpha.2-windows-x64-portable-gui"
WITH_CLI = GUI.removesuffix("gui") + "with-cli"
PRIVATE = "不应展示的本机信息"
RUST_INDEX = "licenses/rust/index.json"
SUPPLEMENT_INDEX = "licenses/supplements/index.json"
BOKO_MANIFEST = "licenses/boko/manifest.json"
BOKO_RUST_INDEX = "licenses/boko/rust/index.json"
BOKO_SUPPLEMENT_INDEX = "licenses/boko/supplements/index.json"


def encoded(value):
    return json.dumps(value, ensure_ascii=False, indent=2).encode("utf-8-sig")


def row(path, content):
    return {"path": path, "bytes": len(content), "sha256": hashlib.sha256(content).hexdigest()}


def synthetic_font(family, postscript, *, cff, cff_name=None):
    """Build a minimal SFNT with a name table (and optional CFF Name INDEX)."""
    names = [(1, family), (4, family), (6, postscript), (16, family)]
    strings = b""
    records = b""
    base = 6 + 12 * len(names)
    for name_id, text in names:
        raw = text.encode("utf-16-be")
        records += struct.pack(">HHHHHH", 3, 1, 0x409, name_id, len(raw), len(strings))
        strings += raw
    tables = [(b"name", struct.pack(">HHH", 0, len(names), base) + records + strings)]
    if cff:
        ps = (cff_name or postscript).encode("ascii")
        names_index = struct.pack(">HB", 1, 1) + bytes([1, 1 + len(ps)]) + ps
        tables.append((b"CFF ", bytes([1, 0, 4, 1]) + names_index))
    header = (b"OTTO" if cff else b"\x00\x01\x00\x00") + struct.pack(">HHHH", len(tables), 0, 0, 0)
    directory = b""
    data = b""
    offset = 12 + 16 * len(tables)
    for tag, content in tables:
        directory += tag + struct.pack(">III", 0, offset + len(data), len(content))
        data += content
    return header + directory + data


def payload(cli):
    files = {path: b"payload" for path in verify.REQUIRED}
    files["开始阅读.md"] = b"with cli" if cli else b"gui"
    files["LICENSE"] = b"GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007\n"
    files["NOTICE"] = b"Copyright (C) 2026 JingShuGe contributors\nGPL-3.0-or-later\n"
    files["licenses/THIRD_PARTY_NOTICES.md"] = (
        b"Copyright 2014 The Flutter Authors\nCopyright 2012, the Dart project authors\n"
    )
    files["licenses/vc-runtime/README.md"] = b"Microsoft Visual C++ x64 runtime\n"
    files["data/flutter_assets/assets/fonts/OFL.txt"] = (
        "SIL OPEN FONT LICENSE Version 1.1\n".encode("utf-8")
        + "、".join(verify.RENAMED_FONTS).encode("utf-8")
    )
    for path, (family, postscript_name) in verify.FONT_ASSETS.items():
        files[path] = synthetic_font(family, postscript_name, cff=path.endswith(".otf"))
    if cli:
        files["jingshuge-cli.exe"] = b"command"
        files["txt2epub.cmd"] = b'@echo off\r\n"%~dp0jingshuge-cli.exe" %*\r\n'
    missing = {"name": "bridge", "version": "1"}
    text = row("example-1/LICENSE", b"notice")
    files["licenses/rust/" + text["path"]] = b"notice"
    files[RUST_INDEX] = encoded({
        "schema_version": 1, "package_count": 2, "file_count": 1,
        "packages": [
            {"name": "example", "version": "1", "directory": "example-1", "files": [text]},
            {**missing, "directory": "bridge-1", "files": []},
        ],
        "missing": [missing],
    })
    files["licenses/supplements/notice.txt"] = b"official"
    files[SUPPLEMENT_INDEX] = encoded({
        "schema_version": 1,
        "licenses": [{**row("notice.txt", b"official"), "packages": [missing], "license": "MIT"}],
    })
    boko_license, boko_source = b"boko-license", b"boko-source"
    files["licenses/boko/LICENSE"] = boko_license
    files["licenses/boko/source/boko-0.6.0-source.tar.gz"] = boko_source
    boko_missing = {"name": "boko-bridge", "version": "1"}
    boko_text = row("boko-example-1/LICENSE", b"boko notice")
    files["licenses/boko/rust/" + boko_text["path"]] = b"boko notice"
    files[BOKO_RUST_INDEX] = encoded({
        "schema_version": 1, "package_count": 2, "file_count": 1,
        "packages": [
            {"name": "boko-example", "version": "1", "directory": "boko-example-1",
             "files": [boko_text]},
            {**boko_missing, "directory": "boko-bridge-1", "files": []},
        ],
        "missing": [boko_missing],
    })
    files["licenses/boko/supplements/notice.txt"] = b"boko official"
    files[BOKO_SUPPLEMENT_INDEX] = encoded({
        "schema_version": 1,
        "licenses": [{**row("notice.txt", b"boko official"), "packages": [boko_missing],
                      "license": "MIT"}],
    })
    files[BOKO_MANIFEST] = encoded({
        "schema_version": 1, "name": "boko", "version": "0.6.0",
        "license": "GPL-3.0-or-later",
        "files": [
            row("licenses/boko/LICENSE", boko_license),
            row("licenses/boko/source/boko-0.6.0-source.tar.gz", boko_source),
        ],
    })
    return files


class PinnedLicenseTests(unittest.TestCase):
    def test_boko_license_bytes_match_indexes_before_packaging(self):
        # A clean checkout must preserve the original line endings and hashes.
        root = Path(__file__).resolve().parents[1] / "third_party/boko/licenses"
        rust = json.loads((root / "rust/index.json").read_bytes())
        extras = json.loads((root / "supplements/index.json").read_bytes())
        texts = [entry for package in rust["packages"] for entry in package["files"]]
        self.assertEqual(len(texts), rust["file_count"])
        for folder, entries in (("rust", texts), ("supplements", extras["licenses"])):
            for entry in entries:
                with self.subTest(folder=folder, path=entry["path"]):
                    content = (root / folder / entry["path"]).read_bytes()
                    self.assertEqual(len(content), entry["bytes"])
                    self.assertEqual(hashlib.sha256(content).hexdigest(), entry["sha256"])


class PortableTests(unittest.TestCase):
    def make(self, *, gui=None, cli=None, change_rows=None, extra_zip=None, transform=None):
        parent = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="portable-")))
        self.root = parent / PRIVATE
        self.root.mkdir()
        self.gui = self.root / GUI
        self.index = self.root / "packages.json"
        self.packages = []
        for name, files in ((WITH_CLI, cli), (GUI, gui)):
            if files is None:
                files = payload(name == WITH_CLI)
            folder = self.root / name
            folder.mkdir()
            rows = [row(path, data) for path, data in files.items()]
            if change_rows and name == GUI:
                change_rows(rows)
            files = {**files, verify.MANIFEST: encoded(rows)}
            target = self.root / (name + ".zip")
            with ZipFile(target, "w", compression=ZIP_DEFLATED) as archive:
                archive.writestr(name + "/", b"")
                archive.writestr(name + "/licenses/", b"")
                for path, data in files.items():
                    disk = folder / path
                    disk.parent.mkdir(exist_ok=True, parents=True)
                    disk.write_bytes(data)
                    member = name + "/" + path
                    if transform and name == GUI:
                        member, data = transform(member, data)
                    archive.writestr(member, data)
                if extra_zip and name == GUI:
                    with warnings.catch_warnings():
                        warnings.simplefilter("ignore", UserWarning)
                        archive.writestr(extra_zip, b"extra")
            item = row(target.name, target.read_bytes())
            self.packages.append({"file": item.pop("path"), "includes_cli": name == WITH_CLI, **item})
        self.index.write_bytes(encoded(self.packages))

    def rejected(self, code):
        with self.assertRaisesRegex(verify.VerificationError, "^" + code + "$"):
            verify.verify(self.root)

    def test_success_read_only_unicode_bom_and_implicit_directories(self):
        self.make()
        def snapshot():
            return {p: (p.stat().st_mtime_ns, p.read_bytes()) for p in self.root.rglob("*") if p.is_file()}
        original = snapshot()
        output = io.StringIO()
        with patch.object(ZipFile, "extractall", side_effect=AssertionError), \
             patch.object(ZipFile, "extract", side_effect=AssertionError), redirect_stdout(output):
            self.assertEqual(verify.main([str(self.root)]), 0)
        self.assertEqual(snapshot(), original)
        report = json.loads(output.getvalue())
        self.assertNotIn(PRIVATE, repr(report))
        self.assertTrue(report["ok"])
        gui, cli = report["packages"]
        self.assertIs(gui["includes_cli"], False)
        self.assertIs(cli["includes_cli"], True)
        self.assertEqual(gui["files"], len(payload(False)))
        self.assertEqual(cli["files"], gui["files"] + 2)
        self.assertEqual(gui["covered_missing_packages"], 1)
        self.assertEqual(gui["boko_version"], "0.6.0")
        self.assertEqual(gui["boko_covered_missing_packages"], 1)
        self.assertEqual(cli["sha256"], self.packages[0]["sha256"])

    def test_package_bytes_and_hash_are_both_checked(self):
        self.make()
        for field, invalid in (("bytes", 1), ("sha256", "0" * 64)):
            with self.subTest(field=field):
                self.index.write_bytes(encoded([self.packages[0], {**self.packages[1], field: invalid}]))
                self.rejected("archive_digest_mismatch")

    def test_manifest_keys_pair_variant_and_version_must_be_unambiguous(self):
        self.make()
        cli, gui = self.packages
        for rows, reason in [
            ([gui], "single_package_must_include_cli"),
            ([cli, cli], "invalid_package_variant"),
            ([gui, {**cli, "includes_cli": 1}], "invalid_package_variant"),
            ([gui, {**cli, "includes_cli": False}], "invalid_package_variant"),
            ([gui, {**cli, "file": "../outside.zip"}], "invalid_path"),
            ([gui, {**cli, "file": cli["file"].replace("alpha.2", "alpha.3")}], "mixed_package_versions"),
            ([gui, {**cli, "bytes": True}], "invalid_fingerprint"),
        ]:
            with self.subTest(reason=reason):
                self.index.write_bytes(encoded(rows))
                self.rejected(reason)
        self.index.write_text('[{"file":"a","file":"b"}]', encoding="utf-8")
        self.rejected("duplicate_json_key")

    def test_stable_release_archive_names_are_accepted(self):
        self.assertEqual(
            verify.ARCHIVE.fullmatch("jingshuge-2.0.0-windows-x64-portable-gui.zip").group(1),
            "2.0.0",
        )
        self.assertEqual(
            verify.ARCHIVE.fullmatch("jingshuge-2.0.0-windows-x64-portable-with-cli.zip").group(1),
            "2.0.0",
        )
        self.assertIsNone(verify.ARCHIVE.fullmatch("jingshuge-2.0.0-windows-x64-portable-beta-gui.zip"))

    def test_no_unlisted_root_member(self):
        self.make()
        (self.root / "extra.zip").write_bytes(b"unlisted")
        self.rejected("package_root_mismatch")

    def test_required_runtime_assets_and_licenses_cannot_be_dropped(self):
        for path in ["msvcp140.dll", "jingshuge_engine.dll", "LICENSE", "NOTICE",
                     "licenses/THIRD_PARTY_NOTICES.md", "licenses/vc-runtime/README.md",
                     "data/flutter_assets/assets/fonts/OFL.txt",
                     "data/flutter_assets/NOTICES.Z", RUST_INDEX, SUPPLEMENT_INDEX,
                     "licenses/boko/source/boko-0.6.0-source.tar.gz",
                     BOKO_MANIFEST, BOKO_RUST_INDEX, BOKO_SUPPLEMENT_INDEX]:
            with self.subTest(path=path):
                gui = payload(False)
                del gui[path]
                self.make(gui=gui)
                self.rejected("missing_required_file")

    def test_legal_texts_and_renamed_fonts_are_checked(self):
        cases = [
            (verify.GUIDE, b"Windows x64 $signatureText", "unexpanded_signature_status"),
            ("LICENSE", b"x" * len(payload(False)["LICENSE"]), "invalid_license_text"),
            ("NOTICE", b"x" * len(payload(False)["NOTICE"]), "invalid_notice_text"),
            ("licenses/THIRD_PARTY_NOTICES.md",
             b"x" * len(payload(False)["licenses/THIRD_PARTY_NOTICES.md"]),
             "invalid_third_party_notices"),
            ("licenses/vc-runtime/README.md",
             b"x" * len(payload(False)["licenses/vc-runtime/README.md"]),
             "invalid_vc_runtime_notice"),
        ]
        for path, data, code in cases:
            with self.subTest(path=path):
                self.make(gui={**payload(False), path: data})
                self.rejected(code)
        ofl = payload(False)["data/flutter_assets/assets/fonts/OFL.txt"]
        for data, code in [
            (b"SIL OPEN FONT LICENSE\n" + "、".join(verify.RENAMED_FONTS).encode("utf-8")
             + "沿用原字体名".encode("utf-8"), "invalid_font_license"),
            (b"SIL OPEN FONT LICENSE\nmissing renamed font names", "invalid_font_license"),
        ]:
            with self.subTest(code=code):
                self.make(gui={**payload(False),
                               "data/flutter_assets/assets/fonts/OFL.txt": data})
                self.rejected(code)
        self.make(gui={**payload(False), "data/flutter_assets/assets/fonts/source-han-serif.otf": b"x"})
        self.rejected("reserved_font_asset")
        self.assertTrue(ofl)

    def test_font_binaries_must_use_neutral_names(self):
        songti = "data/flutter_assets/assets/fonts/songti.otf"
        kaiti = "data/flutter_assets/assets/fonts/kaiti.ttf"
        cases = [
            (songti, synthetic_font("Source Han Serif SC", "JSGSong-Regular", cff=True),
             "reserved_font_name"),
            (songti, synthetic_font("净书阁宋体", "SourceHanSerif-Regular", cff=True),
             "reserved_font_name"),
            (songti, synthetic_font("净书阁宋体", "JSGSong-Regular", cff=True,
                                     cff_name="Other-Regular"), "invalid_font_name"),
            (songti, synthetic_font("旧字体", "JSGSong-Regular", cff=True), "invalid_font_name"),
            (songti, synthetic_font("净书阁宋体", "WrongName", cff=True), "invalid_font_name"),
            (kaiti, synthetic_font("净书阁楷体", "JSGKai-Regular", cff=True), "invalid_font_name"),
            (songti, b"payload", "invalid_font_binary"),
            (kaiti, b"\x00\x01\x00\x00" + b"\x00" * 8, "invalid_font_binary"),
        ]
        for path, data, code in cases:
            with self.subTest(code=code):
                self.make(gui={**payload(False), path: data})
                self.rejected(code)
        self.make(gui={**payload(False),
                       kaiti: synthetic_font("净书阁楷体", "JSGKai-Regular", cff=False)})
        verify.verify(self.root)

    def test_boko_license_and_source_must_match_manifest(self):
        for path in ["licenses/boko/LICENSE",
                     "licenses/boko/source/boko-0.6.0-source.tar.gz"]:
            with self.subTest(path=path):
                gui = payload(False)
                gui[path] = gui[path] + b"x"
                self.make(gui=gui)
                self.rejected("boko_digest_mismatch")

    def test_boko_license_indexes_need_full_missing_package_coverage(self):
        gui = payload(False)
        supplements = json.loads(gui[BOKO_SUPPLEMENT_INDEX])
        supplements["licenses"][0]["packages"][0]["version"] = "2"
        gui[BOKO_SUPPLEMENT_INDEX] = encoded(supplements)
        self.make(gui=gui)
        self.rejected("uncovered_rust_license")

    def test_cli_is_present_only_once_and_only_in_the_cli_variant(self):
        for override in ("jingshuge-cli.exe", "data/JINGSHUGE-CLI.EXE"):
            with self.subTest(override=override):
                self.make(gui={**payload(False), override: b"command"})
                self.rejected("wrong_cli_variant")
        self.make(cli=payload(False))
        self.rejected("wrong_cli_variant")

    def test_cli_alias_must_forward_to_the_cli_executable(self):
        for alias in (b"@echo off\r\necho wrong\r\n", b"@echo off\r\n" + b"x" * 300):
            with self.subTest(alias=alias[:20]):
                broken = payload(True)
                broken["txt2epub.cmd"] = alias
                self.make(cli=broken)
                self.rejected("invalid_cli_alias")
        forwarded = payload(True)
        forwarded["txt2epub.cmd"] = b'@echo off\n"%~dp0jingshuge-cli.exe" %*\n'
        self.make(cli=forwarded)
        self.assertTrue(verify.verify(self.root)["ok"])

    def test_individually_valid_but_inconsistent_shared_payload(self):
        self.make(gui={**payload(False), "data/app.so": b"another build"})
        self.rejected("shared_payload_mismatch")

    def test_unlisted_missing_duplicate_or_self_referential_manifest_entries(self):
        for mutation, code in [
            (lambda rows: rows.pop(), "manifest_inventory_mismatch"),
            (lambda rows: rows.append(row("missing.dll", b"x")), "manifest_inventory_mismatch"),
            (lambda rows: rows.append(row(verify.MANIFEST, b"x")), "manifest_inventory_mismatch"),
            (lambda rows: rows.append(dict(rows[0])), "duplicate_manifest_path"),
            (lambda rows: rows.append(row("license", b"x")), "duplicate_manifest_path"),
            (lambda rows: rows.append(row("../another.dll", b"x")), "invalid_path"),
        ]:
            with self.subTest(code=code):
                self.make(change_rows=mutation)
                self.rejected(code)

    def test_false_inner_digest_or_size_fails_even_with_correct_archive_hash(self):
        for value in ({"bytes": 30}, {"sha256": "a" * 64}):
            with self.subTest(value=value):
                self.make(change_rows=lambda rows: rows[0].update(value))
                self.rejected("file_digest_mismatch")
        self.make(transform=lambda name, data: (
            name, b"x" * len(data) if name.endswith("/LICENSE") else data
        ))
        self.rejected("file_digest_mismatch")

    def test_zip_member_must_match_staging_content_and_even_the_manifest(self):
        for name in ("LICENSE", verify.MANIFEST):
            with self.subTest(name=name):
                self.make()
                path = self.gui / name
                path.write_bytes(b"x" * path.stat().st_size)
                self.rejected("staged_file_mismatch")
        self.make()
        (self.gui / "unexpected.bin").write_bytes(b"outside list")
        self.rejected("folder_inventory_mismatch")

    def test_wrong_root_traversal_devices_and_duplicate_zip_entries(self):
        for name, reason in [
            ("wrong/LICENSE", "wrong_zip_root"),
            (GUI + "/../outside", "invalid_path"),
            (GUI + "/a//b", "invalid_path"),
            (GUI + r"/..\outside", "invalid_path"),
            ("/absolute", "invalid_path"),
            (GUI + "/AUX.txt", "invalid_path"),
            (GUI + "/LICENSE:stream", "invalid_path"),
            (GUI + "/end. ", "invalid_path"),
            (GUI + "/LICENSE", "duplicate_zip_entry"),
            (GUI + "/license", "duplicate_zip_entry"),
            (GUI + "/DATA/other", "windows_name_collision"),
            (GUI + "/LICENSE/other", "windows_name_collision"),
        ]:
            with self.subTest(name=name):
                self.make(extra_zip=name)
                self.rejected(reason)
                self.assertFalse((self.root / "outside").exists())

    def test_zip_link_and_filesystem_link_are_rejected(self):
        link = ZipInfo(GUI + "/link")
        link.create_system = 3
        link.external_attr = (stat.S_IFLNK | 0o777) << 16
        self.make(extra_zip=link)
        self.rejected("unexpected_zip_type")
        self.make()
        outside = self.root.parent / "external"
        outside.mkdir()
        try:
            (self.gui / "link").symlink_to(outside, target_is_directory=True)
        except OSError:
            self.skipTest("Directory symlinks unavailable on this system")
        self.rejected("unexpected_file_type")

    def test_license_indexes_need_valid_digests_and_coverage_for_missing_crates(self):
        for path in ("licenses/rust/example-1/LICENSE", "licenses/supplements/notice.txt"):
            with self.subTest(path=path):
                self.make(gui={**payload(False), path: b"wrong text"})
                self.rejected("license_digest_mismatch_project")
        gui = payload(False)
        supplements = json.loads(gui[SUPPLEMENT_INDEX])
        supplements["licenses"][0]["packages"][0]["version"] = "2"
        gui[SUPPLEMENT_INDEX] = encoded(supplements)
        self.make(gui=gui)
        self.rejected("uncovered_rust_license")

    def test_corrupt_zip_or_json_produces_a_redacted_nonzero_exit(self):
        self.make()
        package = self.root / self.packages[1]["file"]
        package.write_bytes(PRIVATE.encode())
        self.packages[1].update({k: v for k, v in row("", package.read_bytes()).items() if k != "path"})
        for raw in (encoded(self.packages), PRIVATE.encode()):
            self.index.write_bytes(raw)
            error = io.StringIO()
            with redirect_stderr(error):
                self.assertEqual(verify.main([str(self.root)]), 1)
            report = json.loads(error.getvalue())
            self.assertFalse(report["ok"])
            self.assertNotIn(PRIVATE, repr(report))


if __name__ == "__main__":
    unittest.main()
