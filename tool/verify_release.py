# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 JingShuGe contributors

"""Verify a published GitHub Release's asset names, labels, checksums, notes,
APK metadata and tag/source consistency.

Each release combines Windows desktop and Android assets: the Android version,
version code and signing certificate are read from `android-version.json`,
`apps/android/pubspec.yaml` and `apps/android/release-signing.json`. Run
`python -B tool/verify_release.py --repo moxingyuan88/jingshuge --tag v2.4.2`.
The check is read-only and only prints a version-independent JSON summary.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

try:
    from . import verify_apk
except ImportError:
    import verify_apk

API = "https://api.github.com"
RAW = "https://raw.githubusercontent.com"
MAX_ASSET_BYTES = 256 * 1024
MAX_APK_BYTES = 128 * 1024 * 1024
TAG = re.compile(r"^v([0-9]+\.[0-9]+\.[0-9]+)$")
ANDROID_VERSION = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
CERT_SHA256 = re.compile(r"^[0-9a-f]{64}$")
CHECKSUM_LINE = re.compile(r"^([0-9a-f]{64}) [ *]([^\r\n]+)$")
DIGEST = re.compile(r"^sha256:([0-9a-f]{64})$")


class ReleaseError(ValueError):
    """An error code safe to display without local paths or file contents."""


class NetworkError(RuntimeError):
    """A transport failure with a stable, actionable error code."""

    def __init__(self, code: str) -> None:
        super().__init__(code)
        self.code = code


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


def _download(url: str, token: str | None, limit: int = MAX_ASSET_BYTES) -> bytes:
    headers = {"User-Agent": "jingshuge-release-verify", "Accept": "application/octet-stream"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=60) as response:
        raw = response.read(limit + 1)
    _require(len(raw) <= limit, "asset_too_large")
    return raw


def verify(
    release: dict,
    tag: str,
    fetch,
    android_version: str | None = None,
    *,
    apk_version_code: int | None = None,
    apk_cert_sha256: str | None = None,
    apk_verifier=verify_apk.verify_apk_bytes,
) -> dict:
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
    apk_name = None
    if android_version:
        apk_name = f"jingshuge-android-{android_version}.apk"
        binary_names.append(apk_name)

    checksums_text = fetch(records["SHA256SUMS.txt"]["url"]).decode("utf-8-sig")
    _require("\r" not in checksums_text, "invalid_checksum_file")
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

    apk_summary = None
    if apk_name:
        _require(
            type(apk_version_code) is int and apk_version_code > 0
            and isinstance(apk_cert_sha256, str)
            and CERT_SHA256.fullmatch(apk_cert_sha256.lower()) is not None,
            "apk_verification_pin_missing",
        )
        try:
            apk_summary = apk_verifier(
                fetch(records[apk_name]["url"]),
                version=android_version,
                version_code=apk_version_code,
                cert_sha256=apk_cert_sha256,
            )
        except verify_apk.ApkError as error:
            raise ReleaseError(str(error)) from None

    report = {
        "ok": True,
        "version": version,
        "android_version": android_version or "",
        "assets": [
            {"name": name, "label": expected[name], "bytes": record["size"],
             "sha256": record["sha256"]}
            for name, record in sorted(records.items())
        ],
    }
    if apk_summary is not None:
        report["apk"] = {
            "package": apk_summary["package"],
            "version_name": apk_summary["version_name"],
            "version_code": apk_summary["version_code"],
            "min_sdk": apk_summary["min_sdk"],
            "target_sdk": apk_summary["target_sdk"],
            "permissions": apk_summary["permissions"],
            "abis": apk_summary["abis"],
            "cert_sha256": apk_summary["cert_sha256"],
        }
    return report


def verify_tag_source(
    version: str,
    android_version: str | None,
    tag_commit: str,
    version_payload: object,
    android_payload: object,
) -> None:
    """The tag's own tree must carry the versions that were released."""
    _require(bool(tag_commit), "tag_source_unavailable")
    _require(
        isinstance(version_payload, dict) and version_payload.get("version") == version,
        "tag_source_version_mismatch",
    )
    if android_version:
        _require(
            isinstance(android_payload, dict)
            and android_payload.get("version") == android_version,
            "tag_source_android_mismatch",
        )


def _api(url: str, token: str | None, *, retries: int = 2, delay: float = 1.0) -> dict:
    headers = {"User-Agent": "jingshuge-release-verify", "Accept": "application/vnd.github+json",
               "X-GitHub-Api-Version": "2022-11-28"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    last = "network_unreachable"
    for attempt in range(retries + 1):
        request = urllib.request.Request(url, headers=headers)
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                payload = json.loads(response.read().decode("utf-8"))
            _require(isinstance(payload, dict), "invalid_or_unreadable_release")
            return payload
        except urllib.error.HTTPError as error:
            if error.code in (403, 429, 500, 502, 503, 504) and attempt < retries:
                last = "github_api_error"
            elif error.code in (403, 429, 500, 502, 503, 504):
                raise NetworkError("github_api_error") from None
            else:
                raise ReleaseError("github_api_error") from None
        except TimeoutError:
            last = "network_timeout"
        except urllib.error.URLError as error:
            last = "network_timeout" if isinstance(error.reason, TimeoutError) else "network_unreachable"
        except (ValueError, UnicodeDecodeError):
            raise ReleaseError("invalid_or_unreadable_release") from None
        if attempt < retries:
            time.sleep(delay * (attempt + 1))
    raise NetworkError(last)


def _raw_json(repo: str, revision: str, path: str, token: str | None) -> object:
    url = f"{RAW}/{repo}/{revision}/{path}"
    try:
        return json.loads(_download(url, token, MAX_ASSET_BYTES).decode("utf-8"))
    except urllib.error.HTTPError as error:
        if error.code == 404:
            raise ReleaseError("tag_source_file_missing") from None
        raise NetworkError("network_unreachable") from None
    except TimeoutError:
        raise NetworkError("network_timeout") from None
    except urllib.error.URLError:
        raise NetworkError("network_unreachable") from None
    except (ValueError, UnicodeDecodeError):
        raise ReleaseError("tag_source_file_invalid") from None


def _tag_commit(repo: str, tag: str, token: str | None) -> str:
    ref = _api(f"{API}/repos/{repo}/git/ref/tags/{tag}", token)
    target = ref.get("object")
    _require(isinstance(target, dict), "tag_source_unavailable")
    if target.get("type") == "tag":
        annotated = _api(f"{API}/repos/{repo}/git/tags/{target.get('sha')}", token)
        target = annotated.get("object")
        _require(isinstance(target, dict) and target.get("type") == "commit", "tag_source_unavailable")
    _require(target.get("type") == "commit", "tag_source_unavailable")
    commit = str(target.get("sha", ""))
    _require(re.fullmatch(r"[0-9a-f]{40}", commit) is not None, "tag_source_unavailable")
    return commit


def _require_on_main(repo: str, commit: str, token: str | None) -> None:
    compare = _api(f"{API}/repos/{repo}/compare/{commit}...main", token)
    _require(compare.get("status") in ("ahead", "identical"), "tag_not_on_main")


def local_android_version() -> str | None:
    """Android version published in the same combined release, from the repo."""
    path = Path(__file__).resolve().parents[1] / "android-version.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    version = data.get("version") if isinstance(data, dict) else None
    return version if isinstance(version, str) and ANDROID_VERSION.fullmatch(version) else None


def local_android_release() -> tuple[int | None, str | None]:
    """Version code and signing certificate pinned in the repository."""
    root = Path(__file__).resolve().parents[1]
    code = None
    try:
        pubspec = (root / "apps/android/pubspec.yaml").read_text(encoding="utf-8")
        match = re.search(r"^version:\s*\d+\.\d+\.\d+\+(\d+)\s*$", pubspec, re.M)
        if match:
            code = int(match.group(1))
    except (OSError, ValueError):
        code = None
    cert = None
    try:
        signing = json.loads(
            (root / "apps/android/release-signing.json").read_text(encoding="utf-8")
        )
        value = signing.get("certificate_sha256") if isinstance(signing, dict) else None
        if isinstance(value, str) and CERT_SHA256.fullmatch(value.lower()):
            cert = value.lower()
    except (OSError, ValueError):
        cert = None
    return code, cert


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default="moxingyuan88/jingshuge")
    parser.add_argument("--tag", required=True)
    arguments = parser.parse_args(argv)
    token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    try:
        match = TAG.fullmatch(arguments.tag)
        _require(match is not None, "invalid_tag")
        version = match.group(1)
        release = _api(f"{API}/repos/{arguments.repo}/releases/tags/{arguments.tag}", token)
        android_version = local_android_version()
        version_code, cert = local_android_release()

        def fetch(url: str) -> bytes:
            limit = MAX_APK_BYTES if url.endswith(".apk") else MAX_ASSET_BYTES
            try:
                return _download(url, token, limit)
            except TimeoutError:
                raise NetworkError("network_timeout") from None
            except urllib.error.URLError as error:
                if isinstance(error.reason, TimeoutError):
                    raise NetworkError("network_timeout") from None
                raise NetworkError("network_unreachable") from None

        report = verify(
            release,
            arguments.tag,
            fetch,
            android_version,
            apk_version_code=version_code,
            apk_cert_sha256=cert,
        )
        commit = _tag_commit(arguments.repo, arguments.tag, token)
        verify_tag_source(
            version,
            android_version,
            commit,
            _raw_json(arguments.repo, commit, "version.json", token),
            _raw_json(arguments.repo, commit, "android-version.json", token)
            if android_version
            else None,
        )
        _require_on_main(arguments.repo, commit, token)
        report["tag_commit"] = commit
        report["tag_source_ok"] = True
    except ReleaseError as error:
        report = {"ok": False, "error": str(error)}
    except NetworkError as error:
        report = {"ok": False, "error": error.code}
    except (OSError, ValueError, KeyError, TypeError):
        report = {"ok": False, "error": "invalid_or_unreadable_release"}
    print(json.dumps(report, ensure_ascii=True, sort_keys=True))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
