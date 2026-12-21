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
    readme_version = re.search(r"当前版本\s*\*\*(\d+\.\d+\.\d+)\*\*", read("README.md"))
    found = {
        "Cargo.toml": cargo.group(1) if cargo else "",
        "pubspec.yaml": pubspec.group(1) if pubspec else "",
        "package_windows.ps1": package.group(1) if package else "",
        "desktop_data.dart": dart.group(1) if dart else "",
        "version.json": release["version"],
        "release URL": tag.group(1) if tag else "",
        "README badge": badge.group(1) if badge else "",
        "README version": readme_version.group(1) if readme_version else "",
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


def repository_facts(version: str) -> list[str]:
    errors = []
    engine = read("crates/engine/src/lib.rs")
    declared = re.search(r"ENGINE_API_VERSION:\s*u32\s*=\s*(\d+)", engine)
    asserted = re.search(r"assert_eq!\(ENGINE_API_VERSION,\s*(\d+)\)", engine)
    if not declared or not asserted or declared.group(1) != asserted.group(1):
        errors.append("crates/engine/src/lib.rs: ENGINE_API_VERSION 与测试断言不一致")
    readme = read("README.md")
    if "## 许可证与版权" not in readme or "GPL-3.0-or-later" not in readme:
        errors.append("README.md: 缺少许可证与版权章节或 GPL-3.0-or-later 声明")
    for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md"):
        if not (ROOT / name).is_file():
            errors.append(f"缺少 {name}")
    if f"## [{version}]" not in read("CHANGELOG.md"):
        errors.append("CHANGELOG.md: 缺少当前版本的更新条目")
    return errors


def android_version_facts() -> list[str]:
    errors = []
    pubspec = re.search(
        r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$", read("apps/android/pubspec.yaml"), re.M
    )
    if not pubspec:
        return ["apps/android/pubspec.yaml: 缺少 版本号+versionCode"]
    name, code = pubspec.group(1), pubspec.group(2)
    if int(code) < 1:
        errors.append("apps/android/pubspec.yaml: versionCode 必须为正整数")
    dart = re.search(
        r"^const String kAndroidAppVersion = '([^']+)';",
        read("apps/android/lib/core/update/update_check.dart"),
        re.M,
    )
    if not dart or dart.group(1) != name:
        errors.append("apps/android/lib/core/update/update_check.dart: kAndroidAppVersion 与 pubspec.yaml 不一致")
    release = json.loads(read("android-version.json"))
    if release.get("version") != name:
        errors.append("android-version.json: 版本与 apps/android/pubspec.yaml 不一致")
    desktop_release = json.loads(read("version.json"))
    if release.get("url") != desktop_release.get("url"):
        errors.append("android-version.json: 发布地址应与 version.json 相同（同一合并 Release）")
    if f"Android {name}" not in read("CHANGELOG.md"):
        errors.append("CHANGELOG.md: 缺少当前安卓版本的更新条目")
    return errors


def android_license_assets() -> list[str]:
    """APK 内置的许可/声明副本必须与仓库根目录文件一致。"""
    errors = []
    for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md"):
        root = ROOT / name
        copy = ROOT / "apps" / "android" / "assets" / "licenses" / name
        if not copy.is_file():
            errors.append(f"缺少 apps/android/assets/licenses/{name}")
        elif copy.read_text(encoding="utf-8").replace("\r\n", "\n") != root.read_text(
            encoding="utf-8"
        ).replace("\r\n", "\n"):
            errors.append(f"apps/android/assets/licenses/{name} 与根目录 {name} 不一致")
    if not (ROOT / "apps/android/assets/licenses/ANDROID_NOTICES.md").is_file():
        errors.append("缺少 apps/android/assets/licenses/ANDROID_NOTICES.md")
    if "assets/licenses/" not in read("apps/android/pubspec.yaml"):
        errors.append("apps/android/pubspec.yaml: 未声明 assets/licenses/ 资产")
    return errors


def main() -> int:
    versions = version_values()
    if not versions or len(set(versions.values())) != 1:
        print("version mismatch:", versions, file=sys.stderr)
        return 1
    version = next(iter(versions.values()))
    channel = re.search(r'^channel\s*=\s*"([^"]+)"', read("rust-toolchain.toml"), re.M)
    pinned = re.findall(r"^\s*toolchain:\s*(\S+)", read(".github/workflows/ci.yml"), re.M)
    if not channel or set(pinned) != {channel.group(1)}:
        print("Rust version mismatch between CI and rust-toolchain.toml", file=sys.stderr)
        return 1
    missing = font_assets()
    if missing:
        print("font mismatch:", sorted(missing), file=sys.stderr)
        return 1
    facts = repository_facts(version)
    facts.extend(android_version_facts())
    facts.extend(android_license_assets())
    if facts:
        print("repository facts:", facts, file=sys.stderr)
        return 1
    print(f"consistency ok: version {version}, fonts 5")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
