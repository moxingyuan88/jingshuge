"""Synthetic release metadata fixtures for the post-publish verification."""
from __future__ import annotations

import hashlib
import json
import unittest

try:
    from . import verify_release
except ImportError:
    import verify_release


VERSION = "2.0.5"
TAG = "v2.0.5"
ANDROID_VERSION = "1.2.0"


def payloads(chinese_installer_name=False):
    zip_bytes, exe_bytes = b"portable zip payload", b"installer exe payload"
    apk_bytes = b"android apk payload"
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
        release_data(files), TAG, fetcher(files), ANDROID_VERSION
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


if __name__ == "__main__":
    unittest.main()
