"""Synthetic APK fixtures for the static APK verifier."""
from __future__ import annotations

import hashlib
import io
import json
import struct
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_STORED, ZipFile

try:
    from . import verify_apk
except ImportError:
    import verify_apk


def _string_pool(strings: list[str]) -> bytes:
    data = bytearray()
    offsets = []
    for value in strings:
        offsets.append(len(data))
        encoded = value.encode("utf-8")
        data += bytes([len(value), len(encoded)]) + encoded + b"\x00"
    header_size = 28
    strings_start = header_size + 4 * len(strings)
    size = strings_start + len(data)
    header = struct.pack(
        "<HHIIIIII", 0x0001, header_size, size, len(strings), 0, 0x100, strings_start, 0
    )
    return header + b"".join(struct.pack("<I", offset) for offset in offsets) + bytes(data)


def _start_element(name: str, attributes: list[tuple[str, str, object]]) -> bytes:
    strings: list[str] = []
    index: dict[str, int] = {}

    def intern(value: str) -> int:
        if value not in index:
            index[value] = len(strings)
            strings.append(value)
        return index[value]

    intern(name)
    encoded = []
    for attr_name, kind, value in attributes:
        name_index = intern(attr_name)
        if kind == "string":
            encoded.append((name_index, 0x03, intern(str(value))))
        elif kind == "int":
            encoded.append((name_index, 0x10, int(value)))
        elif kind == "bool":
            encoded.append((name_index, 0x12, 0xFFFFFFFF if value else 0))
        elif kind == "ref":
            encoded.append((name_index, 0x01, int(value)))
        else:
            raise ValueError(kind)
    size = 36 + 20 * len(encoded)
    body = bytearray()
    body += struct.pack("<HH", 0x0102, 16)
    body += struct.pack("<I", size)
    body += struct.pack("<I", 1)  # line number
    body += struct.pack("<I", 0xFFFFFFFF)  # comment
    body += struct.pack("<I", 0xFFFFFFFF)  # namespace
    body += struct.pack("<I", 0)  # name index
    body += struct.pack("<HHHHHH", 20, 20, len(encoded), 0, 0, 0)
    for name_index, data_type, value in encoded:
        body += struct.pack("<III", 0xFFFFFFFF, name_index, 0xFFFFFFFF)
        body += struct.pack("<HBB", 8, 0, data_type)
        body += struct.pack("<I", value)
    return _string_pool(strings) + bytes(body)


def _end_element(name: str) -> bytes:
    body = bytearray()
    body += struct.pack("<HH", 0x0103, 16)
    body += struct.pack("<I", 24)
    body += struct.pack("<I", 1)  # line number
    body += struct.pack("<I", 0xFFFFFFFF)  # comment
    body += struct.pack("<II", 0xFFFFFFFF, 0)  # namespace, name index
    return _string_pool([name]) + bytes(body)


def _view_intent_chunks(mime: str) -> list[bytes]:
    return [
        _start_element("intent", []),
        _start_element("action", [("name", "string", "android.intent.action.VIEW")]),
        _end_element("action"),
        _start_element("data", [("mimeType", "string", mime)]),
        _end_element("data"),
        _end_element("intent"),
    ]


def build_manifest(
    *,
    version: str = "1.3.1",
    version_code: int = 6,
    package: str = "com.jingshuge.app",
    min_sdk: int = 24,
    target_sdk: int = 36,
    allow_backup: bool | None = False,
    full_backup_content: bool | None = False,
    data_extraction_rules: bool = True,
    view_query_mimes: tuple[str, ...] = (
        "application/epub+zip",
        "application/vnd.amazon.ebook",
        "application/x-kfx",
    ),
    activity_view_mimes: tuple[str, ...] = (),
    permissions: tuple[str, ...] = (
        "android.permission.INTERNET",
        "com.jingshuge.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
    ),
) -> bytes:
    chunks = [
        _start_element(
            "manifest",
            [
                ("package", "string", package),
                ("versionCode", "int", version_code),
                ("versionName", "string", version),
                ("compileSdkVersion", "int", 36),
            ],
        ),
        _start_element(
            "uses-sdk", [("minSdkVersion", "int", min_sdk), ("targetSdkVersion", "int", target_sdk)]
        ),
        _end_element("uses-sdk"),
    ]
    for permission in permissions:
        chunks.extend([
            _start_element("uses-permission", [("name", "string", permission)]),
            _end_element("uses-permission"),
        ])
    application: list[tuple[str, str, object]] = []
    if allow_backup is not None:
        application.append(("allowBackup", "bool", allow_backup))
    if full_backup_content is not None:
        application.append(("fullBackupContent", "bool", full_backup_content))
    if data_extraction_rules:
        application.append(("dataExtractionRules", "ref", 0x7F0E0000))
    chunks.append(_start_element("application", application))
    if activity_view_mimes:
        chunks.append(_start_element("activity", []))
        chunks.append(_start_element("intent-filter", []))
        for mime in activity_view_mimes:
            chunks.extend(_view_intent_chunks(mime))
        chunks.append(_end_element("intent-filter"))
        chunks.append(_end_element("activity"))
    chunks.append(_end_element("application"))
    chunks.append(_start_element("queries", []))
    for mime in view_query_mimes:
        chunks.extend(_view_intent_chunks(mime))
    chunks.append(_end_element("queries"))
    chunks.append(_end_element("manifest"))
    payload = b"".join(chunks)
    header = struct.pack("<HHI", 0x0003, 8, 8 + len(payload))
    return header + payload


def build_synthetic_apk(
    *,
    version: str = "1.3.1",
    version_code: int = 6,
    cert: bytes = b"jingshuge-synthetic-certificate",
    manifest: bytes | None = None,
    extra_files: dict[str, bytes] | None = None,
    omit: tuple[str, ...] = (),
    abis: tuple[str, ...] = ("arm64-v8a",),
    signed: bool = True,
) -> bytes:
    files: dict[str, bytes] = {
        "AndroidManifest.xml": manifest
        if manifest is not None
        else build_manifest(version=version, version_code=version_code),
        "assets/flutter_assets/NOTICES.Z": b"notices",
        "assets/flutter_assets/assets/licenses/LICENSE": (
            b"GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007\n"
        ),
        "assets/flutter_assets/assets/licenses/NOTICE": b"JingShuGe Copyright (C) 2026\n",
        "assets/flutter_assets/assets/licenses/THIRD_PARTY_NOTICES.md": b"# notices\n",
        "assets/flutter_assets/assets/licenses/ANDROID_NOTICES.md": b"# android notices\n",
        "res/xml/data_extraction_rules.xml": b"<data-extraction-rules/>",
    }
    for abi in abis:
        for library in ("libapp.so", "libflutter.so", "libjingshuge_engine.so"):
            files[f"lib/{abi}/{library}"] = b"\x7fELF"
    files.update(extra_files or {})
    for name in omit:
        files.pop(name, None)
    buffer = io.BytesIO()
    with ZipFile(buffer, "w", compression=ZIP_STORED) as archive:
        for name, data in files.items():
            archive.writestr(name, data)
    raw = bytearray(buffer.getvalue())
    if not signed:
        return bytes(raw)
    eocd = raw.rfind(b"PK\x05\x06")
    cd_offset = struct.unpack_from("<I", raw, eocd + 16)[0]
    cert_entry = struct.pack("<I", len(cert)) + cert
    certificates = struct.pack("<I", len(cert_entry)) + cert_entry
    signed_body = struct.pack("<I", 0) + certificates
    signed_data = struct.pack("<I", len(signed_body)) + signed_body
    signer = struct.pack("<I", len(signed_data)) + signed_data
    value = struct.pack("<I", len(signer)) + signer
    pair = struct.pack("<Q", 4 + len(value)) + struct.pack("<I", 0x7109871A) + value
    size = len(pair) + 24
    block = struct.pack("<Q", size) + pair + struct.pack("<Q", size) + b"APK Sig Block 42"
    signed_bytes = bytearray(raw[:cd_offset]) + block + bytearray(raw[cd_offset:])
    new_eocd = signed_bytes.rfind(b"PK\x05\x06")
    struct.pack_into("<I", signed_bytes, new_eocd + 16, cd_offset + len(block))
    return bytes(signed_bytes)


CERT = b"jingshuge-synthetic-certificate"
CERT_SHA = hashlib.sha256(CERT).hexdigest()


class ApkVerificationTests(unittest.TestCase):
    def verify(self, **overrides):
        data = build_synthetic_apk(cert=CERT, **overrides)
        return verify_apk.verify_apk_bytes(
            data, version="1.3.1", version_code=6, cert_sha256=CERT_SHA
        )

    def test_valid_synthetic_apk_passes(self):
        report = self.verify()
        self.assertTrue(report["ok"])
        self.assertEqual(report["package"], "com.jingshuge.app")
        self.assertEqual(report["version_name"], "1.3.1")
        self.assertEqual(report["version_code"], 6)
        self.assertEqual(report["min_sdk"], 24)
        self.assertEqual(report["abis"], ["arm64-v8a"])
        self.assertEqual(report["cert_sha256"], CERT_SHA)
        self.assertIs(report["allow_backup"], False)
        self.assertEqual(len(report["license_assets"]), 4)

    def test_manifest_fields_and_policy_are_enforced(self):
        cases = [
            ({"version": "9.9.9"}, "apk_version_mismatch"),
            ({"version_code": 7}, "apk_version_code_mismatch"),
            ({"package": "com.example.other"}, "apk_package_mismatch"),
            ({"min_sdk": 21}, "apk_min_sdk_mismatch"),
            ({"permissions": ("android.permission.INTERNET", "android.permission.CAMERA")},
             "apk_permissions_mismatch"),
            ({"allow_backup": True}, "apk_backup_enabled"),
            ({"allow_backup": None}, "apk_backup_enabled"),
            ({"full_backup_content": True}, "apk_backup_enabled"),
            ({"full_backup_content": None}, "apk_backup_enabled"),
            ({"data_extraction_rules": False}, "apk_backup_rules_missing"),
        ]
        for overrides, code in cases:
            with self.subTest(overrides=overrides):
                manifest = build_manifest(**{"version": "1.3.1", "version_code": 6, **overrides})
                data = build_synthetic_apk(cert=CERT, manifest=manifest)
                with self.assertRaisesRegex(verify_apk.ApkError, f"^{code}$"):
                    verify_apk.verify_apk_bytes(
                        data, version="1.3.1", version_code=6, cert_sha256=CERT_SHA
                    )

    def test_abi_and_native_library_set_are_enforced(self):
        with self.assertRaisesRegex(verify_apk.ApkError, "^apk_abi_mismatch$"):
            self.verify(abis=("arm64-v8a", "x86_64"))
        with self.assertRaisesRegex(verify_apk.ApkError, "^apk_abi_mismatch$"):
            self.verify(omit=("lib/arm64-v8a/libjingshuge_engine.so",))

    def test_license_assets_and_notices_must_be_bundled(self):
        for path in verify_apk.LICENSE_ASSETS + (verify_apk.NOTICES_ARCHIVE,):
            with self.subTest(path=path):
                with self.assertRaises(verify_apk.ApkError) as caught:
                    self.verify(omit=(path,))
                self.assertIn(caught.exception.args[0], {
                    "apk_license_assets_missing", "apk_notices_missing"
                })
        data = build_synthetic_apk(
            cert=CERT,
            extra_files={
                "assets/flutter_assets/assets/licenses/LICENSE": b"not a license",
            },
        )
        with self.assertRaisesRegex(verify_apk.ApkError, "^apk_license_assets_missing$"):
            verify_apk.verify_apk_bytes(data, version="1.3.1", version_code=6)

    def test_queries_require_view_mimes_for_exported_formats(self):
        self.assertEqual(
            verify_apk.query_view_mimes(
                build_manifest(view_query_mimes=("application/epub+zip",))
            ),
            {"application/epub+zip"},
        )
        for mimes in (
            (),
            ("application/epub+zip",),
            ("application/epub+zip", "application/vnd.amazon.ebook"),
            ("application/epub+zip", "application/x-kfx"),
        ):
            with self.subTest(mimes=mimes):
                with self.assertRaisesRegex(verify_apk.ApkError, "^apk_queries_mismatch$"):
                    self.verify(manifest=build_manifest(view_query_mimes=mimes))

        # MIME filters on our own activity do not grant package visibility for queries.
        with self.assertRaisesRegex(verify_apk.ApkError, "^apk_queries_mismatch$"):
            self.verify(
                manifest=build_manifest(
                    view_query_mimes=(),
                    activity_view_mimes=tuple(verify_apk.REQUIRED_VIEW_QUERY_MIMES),
                )
            )

    def test_license_assets_reject_crlf_and_repo_byte_mismatch(self):
        crlf_license = b"GNU GENERAL PUBLIC LICENSE\r\nVersion 3\r\n"
        with self.assertRaisesRegex(verify_apk.ApkError, "^apk_license_line_endings$"):
            self.verify(extra_files={
                "assets/flutter_assets/assets/licenses/LICENSE": crlf_license,
            })

        with TemporaryDirectory() as folder:
            root = Path(folder)
            sources = {
                "LICENSE": b"GNU GENERAL PUBLIC LICENSE\nVersion 3\n",
                "NOTICE": b"JingShuGe Copyright (C) 2026\n",
                "THIRD_PARTY_NOTICES.md": b"# notices\n",
            }
            for name, data in sources.items():
                (root / name).write_bytes(data)
            extra = {
                f"assets/flutter_assets/assets/licenses/{name}": data
                for name, data in sources.items()
            }
            apk = build_synthetic_apk(cert=CERT, extra_files=extra)
            report = verify_apk.verify_apk_bytes(
                apk, version="1.3.1", version_code=6,
                cert_sha256=CERT_SHA, license_root=root,
            )
            self.assertTrue(report["ok"])

            (root / "LICENSE").write_bytes(sources["LICENSE"].replace(b"\n", b"\r\n"))
            with self.assertRaisesRegex(verify_apk.ApkError, "^apk_license_mismatch$"):
                verify_apk.verify_apk_bytes(
                    apk, version="1.3.1", version_code=6,
                    cert_sha256=CERT_SHA, license_root=root,
                )

    def test_signature_certificate_and_archive_errors(self):
        with self.assertRaisesRegex(verify_apk.ApkError, "^apk_signature_missing$"):
            self.verify(signed=False)
        with self.assertRaisesRegex(verify_apk.ApkError, "^apk_certificate_mismatch$"):
            verify_apk.verify_apk_bytes(
                build_synthetic_apk(cert=b"other-cert"),
                version="1.3.1",
                version_code=6,
                cert_sha256=CERT_SHA,
            )
        with self.assertRaisesRegex(verify_apk.ApkError, "^invalid_apk_archive$"):
            verify_apk.verify_apk_bytes(b"not a zip")
        manifest = build_manifest(version="1.3.1", version_code=6)
        with self.assertRaisesRegex(verify_apk.ApkError, "^apk_manifest_unreadable$"):
            self.verify(extra_files={"AndroidManifest.xml": manifest[:12]})

    def test_cli_reports_json_for_valid_and_invalid_files(self):
        repo_root = Path(verify_apk.__file__).resolve().parents[1]
        real_licenses = {
            f"assets/flutter_assets/assets/licenses/{name}": (repo_root / name).read_bytes()
            for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md")
        }
        with TemporaryDirectory() as folder:
            apk = Path(folder) / "sample.apk"
            apk.write_bytes(build_synthetic_apk(cert=CERT, extra_files=real_licenses))
            output = io.StringIO()
            with redirect_stdout(output):
                code = verify_apk.main([
                    str(apk), "--expect-version", "1.3.1", "--expect-code", "6",
                    "--expect-cert", CERT_SHA,
                ])
            self.assertEqual(code, 0)
            self.assertTrue(json.loads(output.getvalue())["ok"])
            output = io.StringIO()
            with redirect_stdout(output):
                code = verify_apk.main([str(apk), "--expect-version", "2.0.0"])
            self.assertEqual(code, 1)
            self.assertEqual(json.loads(output.getvalue())["error"], "apk_version_mismatch")
            output = io.StringIO()
            with redirect_stdout(output):
                code = verify_apk.main([str(Path(folder) / "missing.apk")])
            self.assertEqual(code, 1)
            self.assertEqual(json.loads(output.getvalue())["error"], "apk_unreadable")


if __name__ == "__main__":
    unittest.main()
