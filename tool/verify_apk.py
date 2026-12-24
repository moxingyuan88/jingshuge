# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 JingShuGe contributors

"""Static checks for the Android release APK.

Reads the APK as a ZIP, parses the binary AndroidManifest.xml (AXML) and the
APK Signing Block with the standard library only, and verifies the package
name, version, permissions, backup policy, ABI set, bundled license assets and
signing certificate fingerprint. Prints a path-independent JSON summary.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
from io import BytesIO
from pathlib import Path
from zipfile import BadZipFile, ZipFile

PACKAGE = "com.jingshuge.app"
MIN_SDK = 24
ALLOWED_PERMISSIONS = {
    "android.permission.INTERNET",
    f"{PACKAGE}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
}
REQUIRED_NATIVE = ("libapp.so", "libflutter.so", "libjingshuge_engine.so")
LICENSE_ASSETS = (
    "assets/flutter_assets/assets/licenses/LICENSE",
    "assets/flutter_assets/assets/licenses/NOTICE",
    "assets/flutter_assets/assets/licenses/THIRD_PARTY_NOTICES.md",
    "assets/flutter_assets/assets/licenses/ANDROID_NOTICES.md",
)
NOTICES_ARCHIVE = "assets/flutter_assets/NOTICES.Z"

REQUIRED_VIEW_QUERY_MIMES = frozenset({
    "application/epub+zip",
    "application/vnd.amazon.ebook",
    "application/x-kfx",
})

RES_STRING_POOL_TYPE = 0x0001
RES_XML_TYPE = 0x0003
RES_XML_START_ELEMENT_TYPE = 0x0102
RES_XML_END_ELEMENT_TYPE = 0x0103
RES_XML_RESOURCE_MAP_TYPE = 0x0180

TYPE_REFERENCE = 0x01
TYPE_STRING = 0x03
TYPE_INT_DEC = 0x10
TYPE_INT_HEX = 0x11
TYPE_INT_BOOLEAN = 0x12

APK_SIG_BLOCK_MAGIC = b"APK Sig Block 42"
SIGNATURE_SCHEME_IDS = (0x7109871A, 0x3BA06F8C, 0x1B93AD61)


class ApkError(ValueError):
    """An error code safe to display without local paths or file contents."""


def _require(ok: object, code: str) -> None:
    if not ok:
        raise ApkError(code)


def _u16(data: bytes, offset: int) -> int:
    return struct.unpack_from("<H", data, offset)[0]


def _u32(data: bytes, offset: int) -> int:
    return struct.unpack_from("<I", data, offset)[0]


def _string_pool(data: bytes, offset: int) -> tuple[list[str], int]:
    header_size = _u16(data, offset + 2)
    chunk_size = _u32(data, offset + 4)
    count = _u32(data, offset + 8)
    flags = _u32(data, offset + 16)
    strings_start = _u32(data, offset + 20)
    utf8 = bool(flags & 0x100)
    offsets = [_u32(data, offset + header_size + 4 * i) for i in range(count)]
    base = offset + strings_start
    strings = []
    for relative in offsets:
        pos = base + relative
        if utf8:
            first = data[pos]
            if first & 0x80:
                pos += 2
            else:
                pos += 1
            length = data[pos]
            if length & 0x80:
                length = ((length & 0x7F) << 8) | data[pos + 1]
                pos += 2
            else:
                pos += 1
            strings.append(data[pos:pos + length].decode("utf-8", "replace"))
        else:
            length = _u16(data, pos)
            pos += 2
            if length & 0x8000:
                length = ((length & 0x7FFF) << 16) | _u16(data, pos)
                pos += 2
            strings.append(data[pos:pos + 2 * length].decode("utf-16-le", "replace"))
    return strings, chunk_size


def _typed_value(strings: list[str], raw: int, data_type: int, value: int) -> object:
    if data_type == TYPE_STRING and value < len(strings):
        return strings[value]
    if data_type == TYPE_REFERENCE:
        return f"@ref/0x{value:08x}"
    if data_type == TYPE_INT_BOOLEAN:
        return bool(value)
    if data_type in (TYPE_INT_DEC, TYPE_INT_HEX):
        return value
    if raw != 0xFFFFFFFF and raw < len(strings):
        return strings[raw]
    return value


def _iter_axml(data: bytes):
    """Yield (chunk_type, element name, attributes) for start/end element chunks."""
    if len(data) < 8 or _u16(data, 0) != RES_XML_TYPE:
        raise ApkError("apk_manifest_unreadable")
    header_size = _u16(data, 2)
    end = min(_u32(data, 4), len(data))
    strings: list[str] = []
    pos = header_size
    while pos + 8 <= end:
        chunk_type = _u16(data, pos)
        chunk_size = _u32(data, pos + 4)
        if chunk_size < 8 or pos + chunk_size > end:
            raise ApkError("apk_manifest_unreadable")
        if chunk_type == RES_STRING_POOL_TYPE:
            strings, _ = _string_pool(data, pos)
        elif chunk_type == RES_XML_RESOURCE_MAP_TYPE:
            pass
        elif chunk_type in (RES_XML_START_ELEMENT_TYPE, RES_XML_END_ELEMENT_TYPE):
            name_index = _u32(data, pos + 20)
            attrs: dict[str, object] = {}
            if chunk_type == RES_XML_START_ELEMENT_TYPE:
                attr_start = _u16(data, pos + 24)
                attr_size = _u16(data, pos + 26)
                attr_count = _u16(data, pos + 28)
                for i in range(attr_count):
                    entry = pos + 16 + attr_start + i * attr_size
                    if entry + 20 > end:
                        raise ApkError("apk_manifest_unreadable")
                    attr_name_index = _u32(data, entry + 4)
                    raw = _u32(data, entry + 8)
                    data_type = data[entry + 15]
                    value = _u32(data, entry + 16)
                    attr_name = (
                        strings[attr_name_index] if attr_name_index < len(strings) else ""
                    )
                    attrs[attr_name] = _typed_value(strings, raw, data_type, value)
            element = strings[name_index] if name_index < len(strings) else ""
            yield chunk_type, element, attrs
        pos += chunk_size


def parse_axml(data: bytes) -> list[tuple[str, dict[str, object]]]:
    """Return (element name, attributes) pairs from a binary XML document."""
    return [
        (name, attrs)
        for kind, name, attrs in _iter_axml(data)
        if kind == RES_XML_START_ELEMENT_TYPE
    ]


def query_view_mimes(data: bytes) -> set[str]:
    """MIME types on ACTION_VIEW intents declared directly inside <queries>."""
    mimes: set[str] = set()
    depth = 0
    queries_depth: int | None = None
    intent: tuple[int, set[str], set[str]] | None = None
    for kind, name, attrs in _iter_axml(data):
        if kind == RES_XML_START_ELEMENT_TYPE:
            depth += 1
            if name == "queries" and queries_depth is None:
                queries_depth = depth
            elif (
                queries_depth is not None
                and name == "intent"
                and depth == queries_depth + 1
                and intent is None
            ):
                intent = (depth, set(), set())
            elif intent is not None and depth == intent[0] + 1:
                if name == "action":
                    action = attrs.get("name")
                    if isinstance(action, str):
                        intent[1].add(action)
                elif name == "data":
                    mime = attrs.get("mimeType")
                    if isinstance(mime, str):
                        intent[2].add(mime)
        elif kind == RES_XML_END_ELEMENT_TYPE:
            if intent is not None and name == "intent" and depth == intent[0]:
                if "android.intent.action.VIEW" in intent[1]:
                    mimes.update(intent[2])
                intent = None
            if queries_depth is not None and name == "queries" and depth == queries_depth:
                queries_depth = None
            depth = max(0, depth - 1)
    return mimes


def parse_manifest(data: bytes) -> dict[str, object]:
    elements = parse_axml(data)
    manifest = next((attrs for name, attrs in elements if name == "manifest"), None)
    if manifest is None:
        raise ApkError("apk_manifest_unreadable")
    application = next((attrs for name, attrs in elements if name == "application"), {})
    uses_sdk = next((attrs for name, attrs in elements if name == "uses-sdk"), {})
    permissions = sorted(
        str(attrs["name"])
        for name, attrs in elements
        if name == "uses-permission" and "name" in attrs
    )
    return {
        "package": manifest.get("package", ""),
        "version_code": manifest.get("versionCode", 0),
        "version_name": manifest.get("versionName", ""),
        "compile_sdk": manifest.get("compileSdkVersion", 0),
        "min_sdk": uses_sdk.get("minSdkVersion", 0),
        "target_sdk": uses_sdk.get("targetSdkVersion", 0),
        "permissions": permissions,
        "allow_backup": application.get("allowBackup"),
        "full_backup_content": application.get("fullBackupContent"),
        "data_extraction_rules": application.get("dataExtractionRules"),
    }


def _v2_certificates(value: bytes) -> list[bytes]:
    result: list[bytes] = []
    try:
        pos = 0
        signers_length = _u32(value, pos)
        pos += 4
        signers_end = min(pos + signers_length, len(value))
        while pos + 4 <= signers_end:
            signer_length = _u32(value, pos)
            pos += 4
            signer_end = min(pos + signer_length, len(value))
            signed_length = _u32(value, pos)
            pos += 4
            digests_length = _u32(value, pos)
            pos += 4 + digests_length
            certificates_length = _u32(value, pos)
            pos += 4
            cert_end = min(pos + certificates_length, signer_end)
            while pos + 4 <= cert_end:
                cert_length = _u32(value, pos)
                pos += 4
                result.append(value[pos:pos + cert_length])
                pos += cert_length
            pos = signer_end
    except (struct.error, IndexError):
        return result
    return result


def signing_certificates(data: bytes) -> list[bytes]:
    """Return DER certificates from the APK Signing Block (v2 / v3)."""
    search_from = max(0, len(data) - 65557)
    eocd = data.rfind(b"PK\x05\x06", search_from)
    if eocd < 0:
        raise ApkError("invalid_apk_archive")
    cd_offset = _u32(data, eocd + 16)
    if cd_offset < 32 or cd_offset > len(data):
        raise ApkError("invalid_apk_archive")
    footer_size = struct.unpack_from("<Q", data, cd_offset - 24)[0]
    if data[cd_offset - 16:cd_offset] != APK_SIG_BLOCK_MAGIC:
        return []
    block_start = cd_offset - footer_size - 8
    if block_start < 0 or struct.unpack_from("<Q", data, block_start)[0] != footer_size:
        return []
    pairs = data[block_start + 8:cd_offset - 24]
    certificates: list[bytes] = []
    pos = 0
    while pos + 12 <= len(pairs):
        pair_length = struct.unpack_from("<Q", pairs, pos)[0]
        if pair_length < 4 or pos + 8 + pair_length > len(pairs):
            break
        pair_id = _u32(pairs, pos + 8)
        value = pairs[pos + 12:pos + 8 + pair_length]
        if pair_id in SIGNATURE_SCHEME_IDS:
            certificates.extend(_v2_certificates(value))
        pos += 8 + pair_length
    return certificates


def verify_apk_bytes(
    data: bytes,
    *,
    version: str | None = None,
    version_code: int | None = None,
    cert_sha256: str | None = None,
    license_root: Path | None = None,
) -> dict:
    try:
        with ZipFile(BytesIO(data)) as archive:
            names = set(archive.namelist())
            if "AndroidManifest.xml" not in names:
                raise ApkError("apk_manifest_unreadable")
            manifest_bytes = archive.read("AndroidManifest.xml")
            manifest = parse_manifest(manifest_bytes)
            license_texts = {
                path: archive.read(path)
                for path in LICENSE_ASSETS
                if path in names
            }
    except ApkError:
        raise
    except (BadZipFile, OSError, KeyError, struct.error, IndexError):
        raise ApkError("invalid_apk_archive") from None

    _require(manifest["package"] == PACKAGE, "apk_package_mismatch")
    if version is not None:
        _require(manifest["version_name"] == version, "apk_version_mismatch")
    if version_code is not None:
        _require(manifest["version_code"] == version_code, "apk_version_code_mismatch")
    _require(manifest["min_sdk"] == MIN_SDK, "apk_min_sdk_mismatch")
    _require(set(manifest["permissions"]) == ALLOWED_PERMISSIONS, "apk_permissions_mismatch")
    _require(manifest["allow_backup"] is False, "apk_backup_enabled")
    _require(manifest["full_backup_content"] is False, "apk_backup_enabled")
    _require(bool(manifest["data_extraction_rules"]), "apk_backup_rules_missing")
    _require(
        REQUIRED_VIEW_QUERY_MIMES <= query_view_mimes(manifest_bytes),
        "apk_queries_mismatch",
    )

    libraries = [name for name in names if name.startswith("lib/") and not name.endswith("/")]
    abis = sorted({name.split("/")[1] for name in libraries if name.count("/") >= 2})
    _require(abis == ["arm64-v8a"], "apk_abi_mismatch")
    native = {name.rsplit("/", 1)[-1] for name in libraries}
    _require(set(REQUIRED_NATIVE) <= native, "apk_abi_mismatch")

    _require(len(license_texts) == len(LICENSE_ASSETS), "apk_license_assets_missing")
    license_text = license_texts["assets/flutter_assets/assets/licenses/LICENSE"]
    _require(b"GNU GENERAL PUBLIC LICENSE" in license_text, "apk_license_assets_missing")
    _require(
        b"JingShuGe" in license_texts["assets/flutter_assets/assets/licenses/NOTICE"],
        "apk_license_assets_missing",
    )
    _require(NOTICES_ARCHIVE in names, "apk_notices_missing")
    _require(
        all(b"\r" not in raw for raw in license_texts.values()),
        "apk_license_line_endings",
    )
    if license_root is not None:
        for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md"):
            source = license_root / name
            if source.is_file():
                key = f"assets/flutter_assets/assets/licenses/{name}"
                _require(license_texts[key] == source.read_bytes(), "apk_license_mismatch")

    certificates = signing_certificates(data)
    _require(bool(certificates), "apk_signature_missing")
    fingerprints = [hashlib.sha256(cert).hexdigest() for cert in certificates]
    if cert_sha256 is not None:
        _require(cert_sha256.lower() in fingerprints, "apk_certificate_mismatch")

    return {
        "ok": True,
        "package": manifest["package"],
        "version_name": manifest["version_name"],
        "version_code": manifest["version_code"],
        "min_sdk": manifest["min_sdk"],
        "target_sdk": manifest["target_sdk"],
        "compile_sdk": manifest["compile_sdk"],
        "permissions": manifest["permissions"],
        "allow_backup": manifest["allow_backup"],
        "abis": abis,
        "license_assets": sorted(license_texts),
        "cert_sha256": fingerprints[0],
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk")
    parser.add_argument("--expect-version")
    parser.add_argument("--expect-code", type=int)
    parser.add_argument("--expect-cert")
    parser.add_argument("--allow-any-cert", action="store_true")
    arguments = parser.parse_args(argv)
    try:
        data = Path(arguments.apk).read_bytes()
        report = verify_apk_bytes(
            data,
            version=arguments.expect_version,
            version_code=arguments.expect_code,
            cert_sha256=None if arguments.allow_any_cert else arguments.expect_cert,
            license_root=Path(__file__).resolve().parents[1],
        )
    except ApkError as error:
        report = {"ok": False, "error": str(error)}
    except OSError:
        report = {"ok": False, "error": "apk_unreadable"}
    print(json.dumps(report, ensure_ascii=True, sort_keys=True))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
