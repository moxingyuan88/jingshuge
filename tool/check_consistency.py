#!/usr/bin/env python3
"""Check values that must stay synchronized across the desktop release."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def version_values() -> dict[str, str]:
    cargo = re.search(r'^version\s*=\s*"([^"]+)"', read("Cargo.toml"), re.M)
    pubspec = re.search(r"^version:\s*([^\s]+)", read("apps/desktop/pubspec.yaml"), re.M)
    package = re.search(r"^\s*\[string\]\s*\$Version\s*=\s*'([^']+)'", read("tool/package_windows.ps1"), re.M)
    dart = re.search(r"^const kAppVersion = '([^']+)'", read("apps/desktop/lib/workspace/desktop_data.dart"), re.M)
    release = json.loads(read("version.json"))
    tag = re.search(r"/releases/tag/v([^/]+)$", release["url"])
    badge = re.search(r"badge/version-(\d+\.\d+\.\d+)-", read("README.md"))
    found = {
        "Cargo.toml": cargo.group(1) if cargo else "",
        "pubspec.yaml": pubspec.group(1) if pubspec else "",
        "package_windows.ps1": package.group(1) if package else "",
        "desktop_data.dart": dart.group(1) if dart else "",
        "version.json": release["version"],
        "release URL": tag.group(1) if tag else "",
        "README badge": badge.group(1) if badge else "",
    }
    return found


def font_assets() -> set[str]:
    pubspec = read("apps/desktop/pubspec.yaml")
    data = read("apps/desktop/lib/workspace/desktop_data.dart")
    expected = {
        ("净书阁宋体", "assets/fonts/songti.otf"),
        ("净书阁黑体", "assets/fonts/heiti.otf"),
        ("净书阁楷体", "assets/fonts/kaiti.ttf"),
        ("净书阁仿宋", "assets/fonts/fangsong.ttf"),
        ("净书阁圆体", "assets/fonts/yuanti.ttf"),
    }
    flutter = re.findall(r"- family:\s*(\S+)\s+fonts:\s+- asset:\s*(\S+)", pubspec)
    dart = re.findall(r"family:\s*'([^']+)',\s*asset:\s*'([^']+)'", data)
    errors = set()
    for name, pairs in (("pubspec.yaml", flutter), ("desktop_data.dart", dart)):
        for family, asset in expected.symmetric_difference(pairs):
            errors.add(f"{name}: {family} / {asset}")
        if len(set(pairs)) != len(pairs):
            errors.add(f"{name}: duplicate declaration")
    for _, asset in expected:
        if not (ROOT / "apps/desktop" / asset).is_file():
            errors.add(f"missing file: {asset}")
    return errors


def main() -> int:
    versions = version_values()
    if not versions or len(set(versions.values())) != 1:
        print("version mismatch:", versions, file=sys.stderr)
        return 1
    channel = re.search(r'^channel\s*=\s*"([^"]+)"', read("rust-toolchain.toml"), re.M)
    pinned = re.findall(r"^\s*toolchain:\s*(\S+)", read(".github/workflows/ci.yml"), re.M)
    if not channel or set(pinned) != {channel.group(1)}:
        print("Rust version mismatch between CI and rust-toolchain.toml", file=sys.stderr)
        return 1
    missing = font_assets()
    if missing:
        print("font mismatch:", sorted(missing), file=sys.stderr)
        return 1
    print(f"consistency ok: version {next(iter(versions.values()))}, fonts 5")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
