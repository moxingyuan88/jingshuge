# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 JingShuGe contributors

"""Verify both Windows portable ZIPs and their staging directories without extracting.

Run python -B tool/verify_portable.py <directory containing packages.json>.
The JSON report contains counts and archive fingerprints only. This checks
internal consistency, not publisher identity or executable behavior.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import stat
import struct
import sys
from typing import BinaryIO
from zipfile import BadZipFile, ZipFile, ZipInfo
import zlib


ARCHIVE = re.compile(
    r"jingshuge-([0-9]+\.[0-9]+\.[0-9]+(?:-alpha\.[0-9]+)?)-windows-x64-portable-(gui|with-cli)\.zip"
)
MANIFEST = "files.sha256.json"
CLI = "jingshuge-cli.exe"
CLI_ALIAS = "txt2epub.cmd"
GUIDE = "开始阅读.md"
CLI_DOC = "docs/CLI.md"
AI_GUIDE = "docs/AI_GUIDE.md"
CLEANUP_DOC = "docs/CLEANUP_RULES.md"
FORMAT_DOC = "docs/EBOOK_FORMATS.md"
RUST = "licenses/rust/"
SUPPLEMENTS = "licenses/supplements/"
BOKO = "licenses/boko/"
BOKO_MANIFEST = BOKO + "manifest.json"
BOKO_RUST = BOKO + "rust/"
BOKO_SUPPLEMENTS = BOKO + "supplements/"
THIRD_PARTY_NOTICES = "licenses/THIRD_PARTY_NOTICES.md"
VC_RUNTIME_NOTICE = "licenses/vc-runtime/README.md"
FONT_LICENSE = "data/flutter_assets/assets/fonts/OFL.txt"
FONT_ASSETS = {
    "data/flutter_assets/assets/fonts/songti.otf": ("净书阁宋体", "JSGSong-Regular"),
    "data/flutter_assets/assets/fonts/heiti.otf": ("净书阁黑体", "JSGHei-Regular"),
    "data/flutter_assets/assets/fonts/kaiti.ttf": ("净书阁楷体", "JSGKai-Regular"),
    "data/flutter_assets/assets/fonts/fangsong.ttf": ("净书阁仿宋", "JSGFangsong-Regular"),
    "data/flutter_assets/assets/fonts/yuanti.ttf": ("净书阁圆体", "JSGYuan-Regular"),
}
REQUIRED = {
    "jingshuge.exe", "jingshuge_engine.dll", "flutter_windows.dll",
    "desktop_drop_plugin.dll", "file_selector_windows_plugin.dll",
    "msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll",
    "data/app.so", "data/icudtl.dat", "data/flutter_assets/NOTICES.Z",
    "data/flutter_assets/packages/material_ui/shaders/ink_sparkle.frag",
    "LICENSE", "NOTICE", GUIDE, CLI_DOC, AI_GUIDE, CLEANUP_DOC, FORMAT_DOC, THIRD_PARTY_NOTICES, VC_RUNTIME_NOTICE,
    FONT_LICENSE, RUST + "index.json", SUPPLEMENTS + "index.json",
    BOKO + "LICENSE", BOKO + "README.md", BOKO + "UPSTREAM.md",
    BOKO_MANIFEST, BOKO + "source/boko-0.6.0-source.tar.gz",
    BOKO + "upstream/README.md", BOKO + "upstream/CHANGELOG.md",
    BOKO_RUST + "index.json", BOKO_SUPPLEMENTS + "index.json",
    *FONT_ASSETS,
}
# Limit in-memory indexes, independently of streamed DLL and asset sizes.
MAX_INDEX = 8 * 1024 * 1024
MAX_LICENSE_TEXT = 256 * 1024
MAX_FONT_BYTES = 16 * 1024 * 1024
BAD_COMPONENT = re.compile(r'[\x00-\x1f<>:"\\|?*\ud800-\udfff]')
DEVICE = re.compile(r"(?:CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(?:COM|LPT)[0-9¹²³])", re.I)
OLD_FONT_ASSET = re.compile(r"(?:source-han-|lxgw-wenkai|zhuque-fangsong|975maru)", re.I)
RESERVED_FONT_NAME = re.compile(r"source|思源|lxgw|wenkai|zhuque|朱雀|975maru", re.I)
RENAMED_FONTS = ("净书阁宋体", "净书阁黑体", "净书阁楷体", "净书阁仿宋", "净书阁圆体")
Fingerprint = tuple[int, str]


class VerificationError(ValueError):
    """An error code safe to display without local paths or file contents."""


def _require(ok: object, code: str) -> None:
    if not ok:
        raise VerificationError(code)


def _unique(pairs: list[tuple[str, object]]) -> dict:
    result = dict(pairs)
    _require(len(result) == len(pairs), "duplicate_json_key")
    return result


def _json(stream: BinaryIO):
    raw = stream.read(MAX_INDEX + 1)
    _require(len(raw) <= MAX_INDEX, "index_too_large")
    return json.loads(raw.decode("utf-8-sig"), object_pairs_hook=_unique)


def _text(archive: ZipFile, member: ZipInfo) -> str:
    """Read a small UTF-8 license notice without trusting its declared size."""
    _require(member.file_size <= MAX_LICENSE_TEXT, "license_text_too_large")
    with archive.open(member) as stream:
        raw = stream.read(MAX_LICENSE_TEXT + 1)
    _require(len(raw) <= MAX_LICENSE_TEXT, "license_text_too_large")
    return raw.decode("utf-8-sig")


def _font_bytes(archive: ZipFile, member: ZipInfo) -> bytes:
    _require(member.file_size <= MAX_FONT_BYTES, "invalid_font_binary")
    with archive.open(member) as stream:
        raw = stream.read(MAX_FONT_BYTES + 1)
    _require(len(raw) <= MAX_FONT_BYTES, "invalid_font_binary")
    return raw


def _font_names(data: bytes) -> tuple[set[str], set[str], set[str], set[str]]:
    """Read family, PostScript, CFF and all relevant names without fonttool dependencies."""
    def need(ok: object) -> None:
        if not ok:
            raise VerificationError("invalid_font_binary")

    need(len(data) >= 12 and data[:4] in (b"OTTO", b"\x00\x01\x00\x00", b"true"))
    count = struct.unpack(">H", data[4:6])[0]
    need(0 < count <= 512 and 12 + count * 16 <= len(data))
    tables = {}
    for index in range(count):
        record = data[12 + index * 16:28 + index * 16]
        tag = record[:4]
        offset, length = struct.unpack(">II", record[8:16])
        need(tag not in tables and length > 0 and offset + length <= len(data))
        tables[tag] = (offset, length)
    need(b"name" in tables)
    offset, length = tables[b"name"]
    table = data[offset:offset + length]
    need(len(table) >= 6)
    _fmt, records, strings = struct.unpack(">HHH", table[:6])
    need(6 + records * 12 <= len(table) and strings <= len(table))
    families, postscript, all_names = set(), set(), set()
    for index in range(records):
        platform, encoding, _language, name_id, size, start = struct.unpack(
            ">HHHHHH", table[6 + index * 12:18 + index * 12]
        )
        need(strings + start + size <= len(table))
        if name_id not in (1, 4, 6, 16):
            continue
        raw = table[strings + start:strings + start + size]
        try:
            if platform == 3 or platform == 0:
                value = raw.decode("utf-16-be")
            elif platform == 1 and encoding == 0:
                value = raw.decode("latin1")
            else:
                continue
        except UnicodeDecodeError as error:
            raise VerificationError("invalid_font_binary") from error
        need(bool(value))
        all_names.add(value)
        if name_id in (1, 16):
            families.add(value)
        elif name_id == 6:
            postscript.add(value)
    cff_names: set[str] = set()
    if b"CFF " in tables:
        offset, length = tables[b"CFF "]
        cff = data[offset:offset + length]
        need(len(cff) >= 4)
        header_size = cff[2]
        need(header_size + 3 <= len(cff))
        name_count, off_size = struct.unpack(">HB", cff[header_size:header_size + 3])
        need(off_size in (1, 2, 3, 4) and name_count >= 1)
        base = header_size + 3
        need(base + (name_count + 1) * off_size <= len(cff))
        offsets = []
        for index in range(name_count + 1):
            chunk = cff[base + index * off_size:base + (index + 1) * off_size]
            offsets.append(int.from_bytes(chunk, "big"))
        need(offsets[0] >= 1 and all(offsets[i] <= offsets[i + 1] for i in range(name_count)))
        data_base = base + (name_count + 1) * off_size - 1
        need(data_base + offsets[-1] <= len(cff))
        for index in range(name_count):
            raw = cff[data_base + offsets[index]:data_base + offsets[index + 1]]
            try:
                cff_names.add(raw.decode("ascii"))
            except UnicodeDecodeError as error:
                raise VerificationError("invalid_font_binary") from error
    return families, postscript, cff_names, all_names


def _fonts(archive: ZipFile, members: dict[str, ZipInfo]) -> None:
    for path, (family, postscript_name) in FONT_ASSETS.items():
        families, postscript, cff_names, all_names = _font_names(
            _font_bytes(archive, members[path])
        )
        names = all_names | cff_names
        _require(not any(RESERVED_FONT_NAME.search(name) for name in names),
                 "reserved_font_name")
        _require(family in families and postscript == {postscript_name}
                 and cff_names <= {postscript_name}, "invalid_font_name")
        if path.endswith(".otf"):
            _require(cff_names == {postscript_name}, "invalid_font_name")
        else:
            _require(not cff_names, "invalid_font_name")


def _legal_texts(archive: ZipFile, members: dict[str, ZipInfo],
                 files: dict[str, Fingerprint]) -> None:
    guide = _text(archive, members[GUIDE])
    _require("$signatureText" not in guide and "${signatureText}" not in guide, "unexpanded_signature_status")
    license_text = _text(archive, members["LICENSE"])
    _require("GNU GENERAL PUBLIC LICENSE" in license_text, "invalid_license_text")
    notice = _text(archive, members["NOTICE"])
    _require("GPL-3.0-or-later" in notice and "JingShuGe contributors" in notice,
             "invalid_notice_text")
    third_party = _text(archive, members[THIRD_PARTY_NOTICES])
    _require("Copyright 2014 The Flutter Authors" in third_party
             and "Copyright 2012, the Dart project authors" in third_party,
             "invalid_third_party_notices")
    runtime = _text(archive, members[VC_RUNTIME_NOTICE])
    _require("Microsoft" in runtime, "invalid_vc_runtime_notice")
    font_license = _text(archive, members[FONT_LICENSE])
    _require("SIL OPEN FONT LICENSE" in font_license
             and "沿用原字体名" not in font_license
             and all(name in font_license for name in RENAMED_FONTS),
             "invalid_font_license")
    _require(all(not OLD_FONT_ASSET.search(name) for name in files), "reserved_font_asset")
    _fonts(archive, members)


def _path(name: object) -> str:
    _require(type(name) is str and name, "invalid_path")
    for part in name.split("/"):
        _require(part and not part.endswith((" ", ".")) and not BAD_COMPONENT.search(part)
                 and not DEVICE.fullmatch(part.split(".", 1)[0].rstrip()), "invalid_path")
    return name


def _regular(path: Path, *, directory: bool = False) -> None:
    info = path.lstat()
    _require(not getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
             and (stat.S_ISDIR if directory else stat.S_ISREG)(info.st_mode), "unexpected_file_type")


def _fingerprint(stream: BinaryIO) -> Fingerprint:
    sha = hashlib.sha256()
    size = 0
    while chunk := stream.read(1024 * 1024):
        size += len(chunk)
        sha.update(chunk)
    return size, sha.hexdigest()


def _claimed(item: dict) -> Fingerprint:
    size, sha = item["bytes"], item["sha256"]
    _require(type(size) is int and size >= 0 and type(sha) is str
             and re.fullmatch("[0-9a-f]{64}", sha), "invalid_fingerprint")
    return size, sha


def _files(rows: list) -> dict[str, Fingerprint]:
    _require(type(rows) is list, "invalid_file_list")
    files = {_path(row["path"]): _claimed(row) for row in rows}
    _require(len({path.casefold() for path in files}) == len(rows), "duplicate_manifest_path")
    return files


def _inventory(zip_file: ZipFile, folder: Path) -> dict[str, ZipInfo]:
    """Check Windows names, file types, explicit entries and implicit parent directories."""
    files, directories, seen = {}, set(), set()
    for info in zip_file.infolist():
        raw = info.orig_filename
        _require(raw == info.filename, "invalid_path")
        name = _path(raw.removesuffix("/"))
        _require(name.casefold() not in seen, "duplicate_zip_entry")
        seen.add(name.casefold())
        kind = stat.S_IFMT(info.external_attr >> 16)
        _require(not (info.external_attr & stat.FILE_ATTRIBUTE_REPARSE_POINT)
                 and not (info.flag_bits & 1)
                 and kind in (0, stat.S_IFDIR if info.is_dir() else stat.S_IFREG),
                 "unexpected_zip_type")
        root, _, relative = name.partition("/")
        _require(root == folder.name and (relative or info.is_dir()), "wrong_zip_root")
        if info.is_dir():
            _require(info.file_size == 0, "nonempty_directory")
            if relative:
                directories.add(relative)
        else:
            files[relative] = info
        parent = relative.rpartition("/")[0]
        while parent and parent not in directories:
            directories.add(parent)
            parent = parent.rpartition("/")[0]
    _require(len({path.casefold() for path in files.keys() | directories})
             == len(files) + len(directories), "windows_name_collision")

    # Enumerate actual children before opening any path from an archive.
    # A directory junction must never be followed during verification.
    disk_files, disk_dirs = set(), set()
    _regular(folder, directory=True)
    pending = [folder]
    while pending:
        for path in pending.pop().iterdir():
            relative = _path(path.relative_to(folder).as_posix())
            if stat.S_ISDIR(path.lstat().st_mode):
                _regular(path, directory=True)
                disk_dirs.add(relative)
                pending.append(path)
            else:
                _regular(path)
                disk_files.add(relative)
    _require(files.keys() == disk_files and directories == disk_dirs, "folder_inventory_mismatch")
    return files


def _identity(package: dict) -> tuple[str, str]:
    name, version = package["name"], package["version"]
    _require(type(name) is str and name and type(version) is str and version, "invalid_package")
    return name, version


def _license_set(rust: dict, supplements: dict, files: dict[str, Fingerprint],
                 rust_prefix: str, supplements_prefix: str) -> dict:
    packages, extras = rust["packages"], supplements["licenses"]
    _require(rust["schema_version"] == supplements["schema_version"] == 1
             and type(packages) is list and packages and type(extras) is list and extras
             and rust["package_count"] == len(packages), "invalid_license_index")
    texts, missing, covered = [], set(), set()
    for package in packages:
        identity = _identity(package)
        folder = _path(package["directory"]) + "/"
        _require(type(package["files"]) is list and all(
            _path(row["path"]).startswith(folder) for row in package["files"]
        ), "invalid_license_path")
        if not package["files"]:
            missing.add(identity)
        texts.extend(package["files"])
    for extra in extras:
        covered.update(_identity(package) for package in extra["packages"])
    _require(missing == {_identity(p) for p in rust["missing"]} and missing <= covered,
             "uncovered_rust_license")
    _require(texts and rust["file_count"] == len(texts), "invalid_license_count")
    for prefix, entries in ((rust_prefix, texts), (supplements_prefix, extras)):
        for name, claimed in _files(entries).items():
            code = "license_digest_mismatch_boko" if prefix.startswith(BOKO) else "license_digest_mismatch_project"
            _require(claimed[0] > 0 and files.get(prefix + name) == claimed, code)
    return {"rust_packages": len(packages), "rust_license_files": len(texts),
            "supplement_files": len(extras), "covered_missing_packages": len(missing)}


def _notices(rust: dict, supplements: dict, files: dict[str, Fingerprint]) -> dict:
    return _license_set(rust, supplements, files, RUST, SUPPLEMENTS)


def _boko(manifest: dict, files: dict[str, Fingerprint]) -> dict:
    _require(manifest["schema_version"] == 1 and manifest["name"] == "boko"
             and manifest["version"] == "0.6.0"
             and manifest["license"] == "GPL-3.0-or-later", "invalid_boko_manifest")
    listed = _files(manifest["files"])
    required = {BOKO + "LICENSE", BOKO + "source/boko-0.6.0-source.tar.gz"}
    _require(all(path.startswith(BOKO) for path in listed),
             "invalid_boko_manifest")
    _require(required <= listed.keys() and listed.keys() <= files.keys(),
             "invalid_boko_manifest")
    _require(all(files.get(path) == claimed for path, claimed in listed.items()),
             "boko_digest_mismatch")
    return {"boko_version": manifest["version"], "boko_pinned_files": len(listed)}


def _package(folder: Path, archive: ZipFile, cli: bool) -> tuple[dict, dict]:
    members = _inventory(archive, folder)
    _require(MANIFEST in members, "missing_file_manifest")
    with archive.open(members[MANIFEST]) as stream:
        files = _files(_json(stream))
    _require(MANIFEST not in files and members.keys() == files.keys() | {MANIFEST},
             "manifest_inventory_mismatch")
    _require(all(files.get(name, (0,))[0] > 0 for name in REQUIRED), "missing_required_file")
    cli_files = {name for name in files if name.rsplit("/", 1)[-1].casefold() == CLI}
    _require(cli_files == ({CLI} if cli else set()) and (not cli or files[CLI][0] > 0),
             "wrong_cli_variant")
    _require(not cli or files.get(CLI_ALIAS, (0,))[0] > 0, "missing_cli_alias")
    if cli:
        with archive.open(members[CLI_ALIAS]) as stream:
            alias = stream.read(256)
        expected_alias = b'@echo off\r\n"%~dp0jingshuge-cli.exe" %*\r\n'
        normalized_alias = alias.replace(b"\r\n", b"\n")
        expected_normalized = expected_alias.replace(b"\r\n", b"\n")
        _require(normalized_alias == expected_normalized, "invalid_cli_alias")
    for name, member in members.items():
        original = folder / name
        _require(member.file_size == original.stat().st_size, "file_size_mismatch")
        with archive.open(member) as stream:
            actual = _fingerprint(stream)
        _require(name == MANIFEST or files[name] == actual, "file_digest_mismatch")
        with original.open("rb") as stream:
            _require(_fingerprint(stream) == actual, "staged_file_mismatch")
    _legal_texts(archive, members, files)
    with archive.open(members[RUST + "index.json"]) as stream:
        rust = _json(stream)
    with archive.open(members[SUPPLEMENTS + "index.json"]) as stream:
        notices = _notices(rust, _json(stream), files)
    with archive.open(members[BOKO_MANIFEST]) as stream:
        boko = _boko(_json(stream), files)
    with archive.open(members[BOKO_RUST + "index.json"]) as stream:
        boko_rust = _json(stream)
    with archive.open(members[BOKO_SUPPLEMENTS + "index.json"]) as stream:
        boko_notices = _license_set(
            boko_rust, _json(stream), files, BOKO_RUST, BOKO_SUPPLEMENTS
        )
    boko_notices = {f"boko_{key}": value for key, value in boko_notices.items()}
    common = {name: entry for name, entry in files.items()
              if name not in (GUIDE, CLI, CLI_ALIAS)}
    return {"includes_cli": cli, "files": len(files), **notices, **boko, **boko_notices}, common


def verify(root: Path) -> dict:
    """Validate the pair and return a path-independent verification summary."""
    _regular(root, directory=True)
    index = root / "packages.json"
    _regular(index)
    with index.open("rb") as stream:
        rows = _json(stream)
    _require(type(rows) is list and len(rows) in (1, 2), "invalid_package_count")
    _require(len(rows) != 1 or rows[0].get("includes_cli") is True,
             "single_package_must_include_cli")
    variants, versions, names = {}, set(), {index.name}
    for row in rows:
        filename, cli = _path(row["file"]), row["includes_cli"]
        match = ARCHIVE.fullmatch(filename)
        _require(match and type(cli) is bool and cli == (match[2] == "with-cli")
                 and cli not in variants, "invalid_package_variant")
        versions.add(match[1])
        names.update((filename, filename.removesuffix(".zip")))
        variants[cli] = (root / filename, _claimed(row))
    _require(len(versions) == 1, "mixed_package_versions")
    _require({path.name for path in root.iterdir()} == names, "package_root_mismatch")
    reports, payloads = [], []
    for cli in (False, True):
        if cli not in variants:
            continue
        path, claimed = variants[cli]
        _regular(path)
        with path.open("rb") as stream:
            _require(_fingerprint(stream) == claimed, "archive_digest_mismatch")
            stream.seek(0)
            with ZipFile(stream) as archive:
                summary, common = _package(path.with_suffix(""), archive, cli)
        reports.append({**summary, "bytes": claimed[0], "sha256": claimed[1]})
        payloads.append(common)
    if len(payloads) == 2:
        _require(payloads[0] == payloads[1], "shared_payload_mismatch")
    return {"ok": True, "packages": reports}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="Package directory created by package_windows.ps1")
    arguments = parser.parse_args(argv)
    try:
        report = verify(arguments.root)
    except VerificationError as exc:
        report = {"ok": False, "error": str(exc)}
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, BadZipFile, EOFError,
            zlib.error, OverflowError):
        report = {"ok": False, "error": "invalid_or_unreadable_package"}
    print(json.dumps(report, sort_keys=True), file=sys.stdout if report["ok"] else sys.stderr)
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
