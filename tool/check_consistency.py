#!/usr/bin/env python3
"""Check values that must stay synchronized across the desktop release."""

from __future__ import annotations

import hashlib
import json
import re
import struct
import sys
import xml.etree.ElementTree as ET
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


def license_copy_errors(name: str, root_data: bytes, copy_data: bytes) -> list[str]:
    errors = []
    if b"\r" in root_data or b"\r" in copy_data:
        errors.append(f"{name} 与 Android 许可副本必须保持 LF 行尾（不含 CR）")
    if copy_data != root_data:
        errors.append(f"apps/android/assets/licenses/{name} 与根目录 {name} 字节不一致")
    return errors


def android_license_assets() -> list[str]:
    """APK 内置的许可/声明副本必须与仓库根目录文件逐字节一致且为 LF。"""
    errors = []
    for name in ("LICENSE", "NOTICE", "THIRD_PARTY_NOTICES.md"):
        root = ROOT / name
        copy = ROOT / "apps" / "android" / "assets" / "licenses" / name
        if not copy.is_file() or not root.is_file():
            errors.append(f"缺少 apps/android/assets/licenses/{name} 或根目录 {name}")
        else:
            errors.extend(license_copy_errors(name, root.read_bytes(), copy.read_bytes()))
    if not (ROOT / "apps/android/assets/licenses/ANDROID_NOTICES.md").is_file():
        errors.append("缺少 apps/android/assets/licenses/ANDROID_NOTICES.md")
    if "assets/licenses/" not in read("apps/android/pubspec.yaml"):
        errors.append("apps/android/pubspec.yaml: 未声明 assets/licenses/ 资产")
    return errors


def parse_ofl_font_entries(text: str) -> list[dict[str, str]]:
    """Parse 'N) 净书阁…' blocks before the full OFL text for file name and SHA-256."""
    header_part = text.split("SIL OPEN FONT LICENSE Version 1.1", 1)[0]
    entries: list[dict[str, str]] = []
    current: dict[str, str] | None = None
    for line in header_part.splitlines():
        match = re.match(r"^\d+\)\s*净书阁(\S+)（", line)
        if match:
            if current is not None:
                entries.append(current)
            current = {"label": match.group(1), "file": "", "sha256": ""}
        elif current is not None:
            file_match = re.search(r"文件：([^\s（]+)", line)
            if file_match and not current["file"]:
                current["file"] = file_match.group(1)
            sha_match = re.search(r"SHA-256：([0-9a-f]{64})", line)
            if sha_match and not current["sha256"]:
                current["sha256"] = sha_match.group(1)
    if current is not None:
        entries.append(current)
    return entries


def android_font_license_facts() -> list[str]:
    """Android bundled fonts, OFL hashes and user-visible notices must agree."""
    errors = []
    font_dir = ROOT / "apps" / "android" / "assets" / "fonts"
    fonts = (
        sorted(p for p in font_dir.iterdir() if p.suffix.lower() in (".ttf", ".otf"))
        if font_dir.is_dir()
        else []
    )
    disk_names = {p.name for p in fonts}

    pubspec = read("apps/android/pubspec.yaml")
    declared = dict(
        (asset, family)
        for family, asset in re.findall(
            r"- family:\s*(\S+)\s+fonts:\s+- asset:\s*(\S+)", pubspec
        )
    )
    expected_assets = {f"assets/fonts/{name}" for name in disk_names}
    if set(declared) != expected_assets:
        errors.append("apps/android/pubspec.yaml: 字体声明与 assets/fonts/ 实际字体文件不一致")
    if "assets/fonts/OFL.txt" not in pubspec:
        errors.append("apps/android/pubspec.yaml: 未声明 assets/fonts/OFL.txt")

    entries = parse_ofl_font_entries(read("apps/android/assets/fonts/OFL.txt"))
    by_file: dict[str, dict[str, str]] = {}
    for entry in entries:
        if not entry["file"] or not entry["sha256"]:
            errors.append(f"OFL.txt 字体条目缺少文件名或哈希: {entry}")
        if entry["file"] in by_file:
            errors.append(f"OFL.txt 重复列出字体文件: {entry['file']}")
        by_file[entry["file"]] = entry
    if set(by_file) != disk_names:
        errors.append("apps/android/assets/fonts/OFL.txt: 列出的字体文件与目录内实际字体不一致")

    notices = read("apps/android/assets/licenses/ANDROID_NOTICES.md")
    third_party = read("apps/android/assets/licenses/THIRD_PARTY_NOTICES.md")
    about = read("apps/android/lib/features/home/about_page.dart")
    for path in fonts:
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        entry = by_file.get(path.name, {})
        if entry.get("sha256") != digest:
            errors.append(f"OFL.txt 中 {path.name} 的 SHA-256 与文件不符")
        label = entry.get("label", "")
        if not label or label not in notices or label not in third_party or label not in about:
            errors.append(f"字体名称「{label}」未同步写入 ANDROID_NOTICES.md / THIRD_PARTY_NOTICES.md / about_page.dart")
        asset_ref = f"assets/fonts/{path.name}"
        if asset_ref not in notices or asset_ref not in third_party:
            errors.append(f"许可声明缺少 Android 字体路径 {asset_ref}")
    return errors


ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
REQUIRED_QUERY_MIMES = {
    "application/epub+zip",
    "application/vnd.amazon.ebook",
    "application/x-kfx",
}


def android_queries_facts() -> list[str]:
    """<queries> must declare ACTION_VIEW visibility for every exported format MIME."""
    errors = []
    manifest_text = read("apps/android/android/app/src/main/AndroidManifest.xml")
    try:
        root = ET.fromstring(manifest_text)
    except ET.ParseError:
        return ["AndroidManifest.xml 不是有效 XML"]
    view_mimes: set[str] = set()
    for intent in root.findall("queries/intent"):
        actions = [a.get(ANDROID_NS + "name") for a in intent.findall("action")]
        if "android.intent.action.VIEW" in actions:
            for data in intent.findall("data"):
                mime = data.get(ANDROID_NS + "mimeType")
                if mime:
                    view_mimes.add(mime)

    export_src = read("apps/android/lib/core/engine/export_options.dart")
    switch = re.search(
        r"String exportMimeType\(String format\).*?switch \(format\) \{(.*?)\};",
        export_src,
        re.S,
    )
    if not switch:
        errors.append("export_options.dart: 未找到 exportMimeType switch 定义")
        export_mimes: set[str] = set()
    else:
        export_mimes = set(re.findall(r"=>\s*'([^']+)'", switch.group(1)))
    missing = (REQUIRED_QUERY_MIMES | export_mimes) - view_mimes
    if missing:
        errors.append(
            "AndroidManifest.xml <queries> 缺少 ACTION_VIEW MIME 声明: " + ", ".join(sorted(missing))
        )
    return errors


def ico_frame_sizes(data: bytes) -> set[tuple[int, int]]:
    if len(data) < 6:
        return set()
    reserved, icon_type, count = struct.unpack_from("<HHH", data, 0)
    if reserved != 0 or icon_type != 1 or count == 0 or len(data) < 6 + 16 * count:
        return set()
    sizes: set[tuple[int, int]] = set()
    for index in range(count):
        width, height = struct.unpack_from("<BB", data, 6 + 16 * index)
        sizes.add((width or 256, height or 256))
    return sizes


def windows_icon_facts() -> list[str]:
    """EXE resource icon and NSIS icon must share app_icon.ico, and windows set WM_GETICON."""
    errors = []
    rc = read("apps/desktop/windows/runner/Runner.rc")
    if r"resources\\app_icon.ico" not in rc:
        errors.append(r"Runner.rc: IDI_APP_ICON 必须引用 resources\\app_icon.ico")
    ico_path = ROOT / "apps/desktop/windows/runner/resources/app_icon.ico"
    sizes = ico_frame_sizes(ico_path.read_bytes()) if ico_path.is_file() else set()
    for required in ((16, 16), (24, 24), (32, 32), (48, 48), (256, 256)):
        if required not in sizes:
            errors.append(f"app_icon.ico 缺少图标尺寸 {required[0]}x{required[1]}")
    runner_cpp = read("apps/desktop/windows/runner/win32_window.cpp")
    for token in ("WM_SETICON", "WM_GETICON", "UpdateWindowIcons"):
        if token not in runner_cpp:
            errors.append(f"win32_window.cpp 缺少窗口图标设置: {token}")
    if not (ROOT / "apps/desktop/assets/app_icon.png").is_file():
        errors.append("缺少桌面品牌图标 assets/app_icon.png")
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
    facts.extend(android_font_license_facts())
    facts.extend(android_queries_facts())
    facts.extend(windows_icon_facts())
    if facts:
        print("repository facts:", facts, file=sys.stderr)
        return 1
    print(f"consistency ok: version {version}, fonts 5")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
