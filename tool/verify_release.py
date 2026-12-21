# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 JingShuGe contributors

"""Verify a published GitHub Release's asset names, labels, checksums and notes.

Each release combines Windows desktop and Android assets: the Android version is
read from the repository's `android-version.json` (same release page as
`version.json`). Run `python -B tool/verify_release.py --repo moxingyuan88/jingshuge
--tag v2.0.9`. The check is read-only and only prints a version-independent JSON
summary.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

API = "https://api.github.com"
MAX_ASSET_BYTES = 256 * 1024
TAG = re.compile(r"^v([0-9]+\.[0-9]+\.[0-9]+)$")
ANDROID_VERSION = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
CHECKSUM_LINE = re.compile(r"^([0-9a-f]{64}) [ *]([^\r\n]+)$")
DIGEST = re.compile(r"^sha256:([0-9a-f]{64})$")


class ReleaseError(ValueError):
    """An error code safe to display without local paths or file contents."""


def _require(ok: object, code: str) -> None:
    if not ok:
        raise ReleaseError(code)


def expected_assets(version: str, android_version: str | None = None) -> dict[str, str]:
    assets = {
        f"jingshuge-{version}-windows-x64-portable-with-cli.zip": (
            f"净书阁 {version} 图形与命令行版免安装包"
        ),
        f"jingshuge-{version}-windows-x64-setup-with-cli.exe": (
            f"净书阁 {version} 图形与命令行版安装程序"
        ),
        f"jingshuge-{version}-windows-x64-setup-with-cli.json": (
            f"净书阁 {version} 图形与命令行版安装清单"
        ),
        "SHA256SUMS.txt": f"净书阁 {version} 文件校验和",
        f"RELEASE_NOTES_{version}.md": f"净书阁 {version} 发布说明",
    }
    if android_version:
        assets[f"jingshuge-android-{android_version}.apk"] = (
            f"净书阁 Android {android_version} 安装包"
        )
    return assets


def _download(url: str, token: str | None) -> bytes:
    headers = {"User-Agent": "jingshuge-release-verify", "Accept": "application/octet-stream"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=60) as response:
        raw = response.read(MAX_ASSET_BYTES + 1)
    _require(len(raw) <= MAX_ASSET_BYTES, "asset_too_large")
    return raw


def verify(release: dict, tag: str, fetch, android_version: str | None = None) -> dict:
    match = TAG.fullmatch(tag)
    _require(match is not None, "invalid_tag")
    version = match.group(1)
    _require(release.get("tag_name") == tag, "release_tag_mismatch")
    _require(version in str(release.get("name", "")), "release_title_missing_version")
    assets = release.get("assets")
    _require(isinstance(assets, list), "invalid_asset_list")
    expected = expected_assets(version, android_version)
    names = [asset.get("name") for asset in assets if isinstance(asset, dict)]
    _require(len(names) == len(assets) and set(names) == set(expected), "asset_set_mismatch")

    records = {}
    for asset in assets:
        name = asset["name"]
        _require(asset.get("label") == expected[name], "asset_label_mismatch")
        digest = DIGEST.fullmatch(str(asset.get("digest", "")))
        size = asset.get("size")
        _require(digest is not None and type(size) is int and size > 0, "invalid_asset_digest")
        _require(str(asset.get("browser_download_url", "")).startswith("https://"),
                 "invalid_download_url")
        records[name] = {"size": size, "sha256": digest.group(1),
                         "url": asset["browser_download_url"]}

    exe_name = f"jingshuge-{version}-windows-x64-setup-with-cli.exe"
    zip_name = f"jingshuge-{version}-windows-x64-portable-with-cli.zip"
    json_name = f"jingshuge-{version}-windows-x64-setup-with-cli.json"
    notes_name = f"RELEASE_NOTES_{version}.md"
    binary_names = [zip_name, json_name, exe_name]
    if android_version:
        binary_names.append(f"jingshuge-android-{android_version}.apk")

    checksums_text = fetch(records["SHA256SUMS.txt"]["url"]).decode("utf-8-sig")
    checksums = {}
    for line in checksums_text.splitlines():
        if not line.strip():
            continue
        entry = CHECKSUM_LINE.fullmatch(line)
        _require(entry is not None, "invalid_checksum_file")
        digest, filename = entry.groups()
        _require(filename not in checksums, "invalid_checksum_file")
        checksums[filename] = digest
    _require(checksums == {name: records[name]["sha256"] for name in binary_names},
             "checksum_mismatch")

    installer = json.loads(fetch(records[json_name]["url"]).decode("utf-8-sig"))
    _require(isinstance(installer, dict), "installer_manifest_mismatch")
    canonical = f"jingshuge-{version}-windows-x64-setup-with-cli.exe"
    documented = f"净书阁-{version}-图形与命令行版-安装程序.exe"
    _require(installer.get("schema_version") == 1
             and installer.get("version") == version
             and installer.get("file") in (canonical, documented)
             and installer.get("bytes") == records[exe_name]["size"]
             and installer.get("sha256") == records[exe_name]["sha256"]
             and installer.get("arch") == "x64"
             and installer.get("scope") == "perUser"
             and type(installer.get("payload_files")) is int
             and installer["payload_files"] > 0,
             "installer_manifest_mismatch")

    notes = fetch(records[notes_name]["url"]).decode("utf-8")
    _require(f"净书阁 {version}" in notes and "SHA256SUMS.txt" in notes,
             "invalid_release_notes")
    if android_version:
        _require(f"Android {android_version}" in notes, "invalid_release_notes")

    return {
        "ok": True,
        "version": version,
        "android_version": android_version or "",
        "assets": [
            {"name": name, "label": expected[name], "bytes": record["size"],
             "sha256": record["sha256"]}
            for name, record in sorted(records.items())
        ],
    }


def _api(url: str, token: str | None) -> dict:
    headers = {"User-Agent": "jingshuge-release-verify", "Accept": "application/vnd.github+json",
               "X-GitHub-Api-Version": "2022-11-28"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.loads(response.read().decode("utf-8"))


def local_android_version() -> str | None:
    """Android version published in the same combined release, from the repo."""
    path = Path(__file__).resolve().parents[1] / "android-version.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    version = data.get("version") if isinstance(data, dict) else None
    return version if isinstance(version, str) and ANDROID_VERSION.fullmatch(version) else None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default="moxingyuan88/jingshuge")
    parser.add_argument("--tag", required=True)
    arguments = parser.parse_args(argv)
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    try:
        release = _api(f"{API}/repos/{arguments.repo}/releases/tags/{arguments.tag}", token)
        report = verify(
            release,
            arguments.tag,
            lambda url: _download(url, token),
            local_android_version(),
        )
    except ReleaseError as error:
        report = {"ok": False, "error": str(error)}
    except (OSError, ValueError, KeyError, TypeError, urllib.error.URLError):
        report = {"ok": False, "error": "invalid_or_unreadable_release"}
    print(json.dumps(report, ensure_ascii=True, sort_keys=True))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
