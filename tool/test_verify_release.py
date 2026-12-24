"""Synthetic release metadata fixtures for the post-publish verification."""
from __future__ import annotations

import hashlib
import json
import unittest

try:
    from . import verify_release
    from .test_verify_apk import CERT_SHA, build_synthetic_apk
except ImportError:
    import verify_release
    from test_verify_apk import CERT_SHA, build_synthetic_apk


VERSION = "2.0.5"
TAG = "v2.0.5"
ANDROID_VERSION = "1.2.0"
ANDROID_CODE = 6


def payloads(chinese_installer_name=False):
    zip_bytes, exe_bytes = b"portable zip payload", b"installer exe payload"
    apk_bytes = build_synthetic_apk(version=ANDROID_VERSION, version_code=ANDROID_CODE)
    installer = {
        "schema_version": 1,
        "file": (f"净书阁-{VERSION}-图形与命令行版-安装程序.exe"
                 if chinese_installer_name
                 else f"jingshuge-{VERSION}-windows-x64-setup-with-cli.exe"),
        "version": VERSION,
        "bytes": len(exe_bytes),
        "sha256": hashlib.sha256(exe_bytes).hexdigest(),
        "arch": "x64",
        "scope": "perUser",
        "payload_files": 691,
    }
    installer_bytes = (json.dumps(installer, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    names = {
        "zip": f"jingshuge-{VERSION}-windows-x64-portable-with-cli.zip",
        "exe": f"jingshuge-{VERSION}-windows-x64-setup-with-cli.exe",
        "json": f"jingshuge-{VERSION}-windows-x64-setup-with-cli.json",
        "apk": f"jingshuge-android-{ANDROID_VERSION}.apk",
        "sums": "SHA256SUMS.txt",
        "notes": f"RELEASE_NOTES_{VERSION}.md",
    }
    hashes = {
        names["zip"]: hashlib.sha256(zip_bytes).hexdigest(),
        names["exe"]: hashlib.sha256(exe_bytes).hexdigest(),
        names["json"]: hashlib.sha256(installer_bytes).hexdigest(),
        names["apk"]: hashlib.sha256(apk_bytes).hexdigest(),
    }
    sums = "".join(
        f"{hashes[names[key]]} *{names[key]}\n" for key in ("zip", "json", "exe", "apk")
    ).encode("utf-8")
    notes = (
        f"# 净书阁 {VERSION} 发布说明（Windows 桌面版 {VERSION} + Android {ANDROID_VERSION}）\n\n"
        "发布内容包含安装程序、免安装包与 Android APK。文件校验和见 SHA256SUMS.txt。\n"
    ).encode("utf-8")
    files = {
        names["zip"]: zip_bytes, names["exe"]: exe_bytes, names["json"]: installer_bytes,
        names["apk"]: apk_bytes, names["sums"]: sums, names["notes"]: notes,
    }
    return files


def release_data(files):
    labels = verify_release.expected_assets(VERSION, ANDROID_VERSION)
    assets = [
        {
            "name": name,
            "label": labels[name],
            "size": len(data),
            "digest": "sha256:" + hashlib.sha256(data).hexdigest(),
            "browser_download_url": f"https://example.invalid/{name}",
        }
        for name, data in files.items()
    ]
    return {
        "tag_name": TAG,
        "name": f"净书阁 {VERSION}（Windows 桌面版 + Android {ANDROID_VERSION}）",
        "assets": assets,
    }


def fetcher(files):
    return lambda url: files[url.rsplit("/", 1)[-1]]


def verify(files):
    return verify_release.verify(
        release_data(files), TAG, fetcher(files), ANDROID_VERSION,
        apk_version_code=ANDROID_CODE, apk_cert_sha256=CERT_SHA,
    )


class ReleaseVerificationTests(unittest.TestCase):
    def test_valid_release_passes(self):
        files = payloads()
        report = verify(files)
        self.assertTrue(report["ok"])
        self.assertEqual(report["android_version"], ANDROID_VERSION)
        self.assertEqual(len(report["assets"]), 6)
        self.assertNotIn("example.invalid", json.dumps(report))

    def test_legacy_chinese_installer_name_in_manifest_passes(self):
        files = payloads(chinese_installer_name=True)
        report = verify(files)
        self.assertTrue(report["ok"])
        for item in report["assets"]:
            self.assertEqual(item["sha256"], hashlib.sha256(files[item["name"]]).hexdigest())

    def test_asset_set_and_labels_are_exact(self):
        files = payloads()
        release = release_data(files)
        release["assets"].pop()
        with self.assertRaisesRegex(verify_release.ReleaseError, "^asset_set_mismatch$"):
            verify_release.verify(release, TAG, fetcher(files), ANDROID_VERSION)
        release = release_data(files)
        release["assets"][0]["label"] = "portable"
        with self.assertRaisesRegex(verify_release.ReleaseError, "^asset_label_mismatch$"):
            verify_release.verify(release, TAG, fetcher(files), ANDROID_VERSION)
        release = release_data(files)
        release["name"] = "净书阁 合并包"
        with self.assertRaisesRegex(verify_release.ReleaseError, "^release_title_missing_version$"):
            verify_release.verify(release, TAG, fetcher(files), ANDROID_VERSION)

    def test_android_apk_is_required_for_combined_release(self):
        files = payloads()
        apk_name = f"jingshuge-android-{ANDROID_VERSION}.apk"
        release = release_data(files)
        release["assets"] = [asset for asset in release["assets"] if asset["name"] != apk_name]
        with self.assertRaisesRegex(verify_release.ReleaseError, "^asset_set_mismatch$"):
            verify_release.verify(release, TAG, fetcher(files), ANDROID_VERSION)
        # Without the Android version the legacy five-asset layout is still recognised.
        release = release_data(files)
        release["assets"] = [asset for asset in release["assets"] if asset["name"] != apk_name]
        legacy_files = dict(files)
        legacy_files["SHA256SUMS.txt"] = "".join(
            line + "\n"
            for line in files["SHA256SUMS.txt"].decode("utf-8").splitlines()
            if ".apk" not in line
        ).encode("utf-8")
        legacy_release = release_data(legacy_files)
        legacy_release["assets"] = [
            asset for asset in legacy_release["assets"] if asset["name"] != apk_name
        ]
        self.assertTrue(verify_release.verify(legacy_release, TAG, fetcher(legacy_files))["ok"])

    def test_checksum_file_must_cover_all_binaries(self):
        files = payloads()
        sums_name = "SHA256SUMS.txt"
        prefix = files[sums_name].decode("utf-8").replace(" *", "  ")
        files[sums_name] = prefix.encode("utf-8")
        self.assertTrue(verify(files)["ok"])
        files[sums_name] = b"0" * 64 + b" *jingshuge-2.0.5-windows-x64-portable-with-cli.zip\n"
        with self.assertRaisesRegex(verify_release.ReleaseError, "^checksum_mismatch$"):
            verify(files)
        files = payloads()
        lines = files[sums_name].decode("utf-8").splitlines()
        files[sums_name] = ("\n".join(line for line in lines if ".apk" not in line) + "\n").encode("utf-8")
        with self.assertRaisesRegex(verify_release.ReleaseError, "^checksum_mismatch$"):
            verify(files)

    def test_checksum_file_rejects_crlf_and_bare_carriage_returns(self):
        files = payloads()
        files["SHA256SUMS.txt"] = files["SHA256SUMS.txt"].replace(b"\n", b"\r\n")
        with self.assertRaisesRegex(verify_release.ReleaseError, "^invalid_checksum_file$"):
            verify(files)

        files = payloads()
        files["SHA256SUMS.txt"] = files["SHA256SUMS.txt"].replace(b"\n", b"\r", 1) + b"\n"
        with self.assertRaisesRegex(verify_release.ReleaseError, "^invalid_checksum_file$"):
            verify(files)

    def test_installer_manifest_and_notes_are_checked(self):
        files = payloads()
        json_name = f"jingshuge-{VERSION}-windows-x64-setup-with-cli.json"
        tampered = json.loads(files[json_name])
        tampered["bytes"] += 1
        files[json_name] = json.dumps(tampered, ensure_ascii=False).encode("utf-8")
        hashes = {name: hashlib.sha256(data).hexdigest() for name, data in files.items()}
        files["SHA256SUMS.txt"] = "".join(
            f"{hashes[name]} *{name}\n" for name in (
                "jingshuge-2.0.5-windows-x64-portable-with-cli.zip",
                json_name,
                "jingshuge-2.0.5-windows-x64-setup-with-cli.exe",
                f"jingshuge-android-{ANDROID_VERSION}.apk",
            )
        ).encode("utf-8")
        with self.assertRaisesRegex(verify_release.ReleaseError, "^installer_manifest_mismatch$"):
            verify(files)
        files = payloads()
        files[f"RELEASE_NOTES_{VERSION}.md"] = f"# 净书阁 {VERSION}\n".encode("utf-8")
        with self.assertRaisesRegex(verify_release.ReleaseError, "^invalid_release_notes$"):
            verify(files)
        files = payloads()
        notes = files[f"RELEASE_NOTES_{VERSION}.md"].decode("utf-8")
        files[f"RELEASE_NOTES_{VERSION}.md"] = notes.replace(f"Android {ANDROID_VERSION}", "Android").encode("utf-8")
        with self.assertRaisesRegex(verify_release.ReleaseError, "^invalid_release_notes$"):
            verify(files)

    def test_apk_metadata_is_verified_against_the_expected_release(self):
        files = payloads()
        apk_name = f"jingshuge-android-{ANDROID_VERSION}.apk"
        files[apk_name] = build_synthetic_apk(version="9.9.9", version_code=ANDROID_CODE)
        self._rehash(files)
        with self.assertRaisesRegex(verify_release.ReleaseError, "^apk_version_mismatch$"):
            verify(files)
        files = payloads()
        files[apk_name] = build_synthetic_apk(version=ANDROID_VERSION, version_code=7)
        self._rehash(files)
        with self.assertRaisesRegex(verify_release.ReleaseError, "^apk_version_code_mismatch$"):
            verify(files)
        files = payloads()
        files[apk_name] = build_synthetic_apk(
            version=ANDROID_VERSION, version_code=ANDROID_CODE,
            manifest=None, cert=b"other-certificate",
        )
        self._rehash(files)
        with self.assertRaisesRegex(verify_release.ReleaseError, "^apk_certificate_mismatch$"):
            verify(files)

    def _rehash(self, files):
        names = (
            f"jingshuge-{VERSION}-windows-x64-portable-with-cli.zip",
            f"jingshuge-{VERSION}-windows-x64-setup-with-cli.json",
            f"jingshuge-{VERSION}-windows-x64-setup-with-cli.exe",
            f"jingshuge-android-{ANDROID_VERSION}.apk",
        )
        hashes = {name: hashlib.sha256(data).hexdigest() for name, data in files.items()}
        files["SHA256SUMS.txt"] = "".join(
            f"{hashes[name]} *{name}\n" for name in names
        ).encode("utf-8")

    def test_combined_release_requires_pinned_apk_certificate_and_code(self):
        files = payloads()
        for code, cert in ((None, CERT_SHA), (ANDROID_CODE, None), (ANDROID_CODE, "bad")):
            with self.subTest(code=code, cert=cert):
                with self.assertRaisesRegex(
                    verify_release.ReleaseError, "^apk_verification_pin_missing$"
                ):
                    verify_release.verify(
                        release_data(files), TAG, fetcher(files), ANDROID_VERSION,
                        apk_version_code=code, apk_cert_sha256=cert,
                    )

    def test_tag_tree_must_carry_the_released_versions(self):
        verify_release.verify_tag_source(
            VERSION, ANDROID_VERSION, "a" * 40,
            {"version": VERSION}, {"version": ANDROID_VERSION},
        )
        cases = [
            ("", {"version": VERSION}, {"version": ANDROID_VERSION}, "tag_source_unavailable"),
            ("a" * 40, {"version": "2.0.4"}, {"version": ANDROID_VERSION},
             "tag_source_version_mismatch"),
            ("a" * 40, {"version": VERSION}, None, "tag_source_android_mismatch"),
            ("a" * 40, {"version": VERSION}, {"version": "1.1.0"}, "tag_source_android_mismatch"),
        ]
        for commit, desktop, android, code in cases:
            with self.subTest(code=code, commit=commit[:4], android=android):
                with self.assertRaisesRegex(verify_release.ReleaseError, f"^{code}$"):
                    verify_release.verify_tag_source(VERSION, ANDROID_VERSION, commit, desktop, android)
        # 只有 Windows 的历史发布不要求 android-version.json。
        verify_release.verify_tag_source(VERSION, None, "b" * 40, {"version": VERSION}, None)

    def test_local_android_release_reads_pinned_code_and_certificate(self):
        code, cert = verify_release.local_android_release()
        self.assertIsInstance(code, int)
        self.assertGreater(code, 0)
        self.assertRegex(cert or "", "^[0-9a-f]{64}$")


if __name__ == "__main__":
    unittest.main()
