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


def payloads(chinese_installer_name=False):
    zip_bytes, exe_bytes = b"portable zip payload", b"installer exe payload"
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
        "sums": "SHA256SUMS.txt",
        "notes": f"RELEASE_NOTES_{VERSION}.md",
    }
    hashes = {
        names["zip"]: hashlib.sha256(zip_bytes).hexdigest(),
        names["exe"]: hashlib.sha256(exe_bytes).hexdigest(),
        names["json"]: hashlib.sha256(installer_bytes).hexdigest(),
    }
    sums = "".join(f"{hashes[names[key]]} *{names[key]}\n" for key in ("zip", "json", "exe")).encode("utf-8")
    notes = (
        f"# 净书阁 {VERSION} 发布说明\n\n发布内容包含安装程序和免安装包。"
        "文件校验和见 SHA256SUMS.txt。\n"
    ).encode("utf-8")
    files = {
        names["zip"]: zip_bytes, names["exe"]: exe_bytes, names["json"]: installer_bytes,
        names["sums"]: sums, names["notes"]: notes,
    }
    return files


def release_data(files):
    labels = verify_release.expected_assets(VERSION)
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
    return {"tag_name": TAG, "name": f"净书阁 {VERSION} 图形界面与命令行合并包", "assets": assets}


def fetcher(files):
    return lambda url: files[url.rsplit("/", 1)[-1]]


class ReleaseVerificationTests(unittest.TestCase):
    def test_valid_release_passes(self):
        files = payloads()
        report = verify_release.verify(release_data(files), TAG, fetcher(files))
        self.assertTrue(report["ok"])
        self.assertEqual(len(report["assets"]), 5)
        self.assertNotIn("example.invalid", json.dumps(report))

    def test_legacy_chinese_installer_name_in_manifest_passes(self):
        files = payloads(chinese_installer_name=True)
        report = verify_release.verify(release_data(files), TAG, fetcher(files))
        self.assertTrue(report["ok"])
        for item in report["assets"]:
            self.assertEqual(item["sha256"], hashlib.sha256(files[item["name"]]).hexdigest())

    def test_asset_set_and_labels_are_exact(self):
        files = payloads()
        release = release_data(files)
        release["assets"].pop()
        with self.assertRaisesRegex(verify_release.ReleaseError, "^asset_set_mismatch$"):
            verify_release.verify(release, TAG, fetcher(files))
        release = release_data(files)
        release["assets"][0]["label"] = "portable"
        with self.assertRaisesRegex(verify_release.ReleaseError, "^asset_label_mismatch$"):
            verify_release.verify(release, TAG, fetcher(files))
        release = release_data(files)
        release["name"] = "净书阁 合并包"
        with self.assertRaisesRegex(verify_release.ReleaseError, "^release_title_missing_version$"):
            verify_release.verify(release, TAG, fetcher(files))

    def test_checksum_file_must_cover_all_three_binaries(self):
        files = payloads()
        sums_name = "SHA256SUMS.txt"
        prefix = files[sums_name].decode("utf-8").replace(" *", "  ")
        files[sums_name] = prefix.encode("utf-8")
        self.assertTrue(verify_release.verify(release_data(files), TAG, fetcher(files))["ok"])
        files[sums_name] = b"0" * 64 + b" *jingshuge-2.0.5-windows-x64-portable-with-cli.zip\n"
        with self.assertRaisesRegex(verify_release.ReleaseError, "^checksum_mismatch$"):
            verify_release.verify(release_data(files), TAG, fetcher(files))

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
            )
        ).encode("utf-8")
        release = release_data(files)
        with self.assertRaisesRegex(verify_release.ReleaseError, "^installer_manifest_mismatch$"):
            verify_release.verify(release, TAG, fetcher(files))
        files = payloads()
        files[f"RELEASE_NOTES_{VERSION}.md"] = f"# 净书阁 {VERSION}\n".encode("utf-8")
        release = release_data(files)
        with self.assertRaisesRegex(verify_release.ReleaseError, "^invalid_release_notes$"):
            verify_release.verify(release, TAG, fetcher(files))


if __name__ == "__main__":
    unittest.main()
