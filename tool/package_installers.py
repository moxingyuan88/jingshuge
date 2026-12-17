"""Build two per-user preview MSIs from verified Windows portable pairs.

Run from the repository root with Python 3.11+ on Windows x64. WiX is
downloaded from NuGet if needed. Only the pinned package is unpacked.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from urllib.request import urlopen
import uuid
import xml.etree.ElementTree as ET
import zipfile

if __package__:
    from . import verify_portable as portable
    from . import verify_installers as inspector
else:
    import verify_portable as portable
    import verify_installers as inspector

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / "target" / "installer-work"
OUTPUT = ROOT / "target" / "installers"
WIX_URL = "https://api.nuget.org/v3-flatcontainer/wix/3.14.1/wix.3.14.1.nupkg"
# SHA-512 from https://api.nuget.org/v3/catalog0/data/2024.03.23.00.07.40/wix.3.14.1.json
WIX_HASH = "UnChdB0hjeAgMK0v4C+QjEUhZB1OO1PLttenMhi4T3HV58TClIpk6s9nSMm2SLSqIsAaEmdBPD9APCBQ9nn70A=="
add = ET.SubElement


def wix_tools(work):
    cache = WORK / "wix.3.14.1.nupkg"
    if not cache.exists():
        with urlopen(WIX_URL, timeout=45) as response:
            payload = response.read(64 * 1024 * 1024)
    else:
        payload = cache.read_bytes()
    if hashlib.sha512(payload).digest() != base64.b64decode(WIX_HASH):
        raise ValueError("wix_package_hash_mismatch")
    if not cache.exists():
        with cache.open("xb") as target:
            target.write(payload)
    # Unpack from verified bytes instead of trusting a previously extracted tool folder.
    with zipfile.ZipFile(io.BytesIO(payload)) as archive:
        archive.extractall(work / "wix", members=[n for n in archive.namelist() if n.startswith("tools/")])
    return work / "wix" / "tools"


def guid(key):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, "urn:jingshuge:preview:" + key)).upper()


def identifier(prefix, relative):
    return prefix + hashlib.sha256(relative.encode()).hexdigest()[:24]


def rtf(text):
    out = [r"{\rtf1\ansi\ansicpg1252\uc1\deff0{\fonttbl{\f0 Segoe UI;}}\f0\fs18 "]
    for c in text:
        if c == "\n":
            out.append("\\par\n")
        elif c in "\\{}":
            out.append("\\" + c)
        elif ord(c) < 128:
            out.append(c)
        else:
            encoded = c.encode("utf-16-le")
            for i in range(0, len(encoded), 2):
                out.append("\\u" + str(int.from_bytes(encoded[i:i+2], "little", signed=True)) + "?")
    return "".join(out) + "}"


def document(folder: Path, base: str, version: str, cli: bool, license_path: Path):
    """Use per-directory HKCU key paths and only remove empty application folders."""
    label = inspector.product_name(version, cli)
    xml = ET.Element("Wix", xmlns="http://schemas.microsoft.com/wix/2006/wi")
    product = add(xml, "Product", Id=guid(base), UpgradeCode=guid(base + ":upgrade"),
                  Name=label, Manufacturer="净书阁", Language="2052",
                  Version=inspector.msi_version(version), Codepage="936")
    add(product, "Package", Id="*", InstallerVersion="500", Compressed="yes",
        InstallScope="perUser", InstallPrivileges="limited", SummaryCodepage="936",
        Description=label, Manufacturer="净书阁")
    add(product, "Media", Id="1", Cabinet="files.cab", EmbedCab="yes", CompressionLevel="high")
    add(product, "Condition", Message="本预览版仅供当前用户在 64 位 Windows 上安装。").text = (
        "Installed OR (VersionNT64 AND NOT ALLUSERS)")
    desktop_source = folder / ("jingshuge_desktop.exe" if (folder / "jingshuge_desktop.exe").exists() else "jingshuge.exe")
    add(product, "Icon", Id="JingShuGe.exe", SourceFile=str(desktop_source))
    add(product, "Property", Id="ARPPRODUCTICON", Value="JingShuGe.exe")
    add(product, "UIRef", Id="WixUI_Minimal")
    add(product, "WixVariable", Id="WixUILicenseRtf", Value=str(license_path))
    target = add(product, "Directory", Id="TARGETDIR", Name="SourceDir")
    add(target, "Directory", Id="ProgramMenuFolder")
    local = add(target, "Directory", Id="LocalAppDataFolder")
    programs = add(local, "Directory", Id="UserPrograms", Name="Programs")
    app = add(programs, "Directory", Id="INSTALLDIR", Name=base)
    feature = add(product, "Feature", Id="Application", Title=label, Level="1", Absent="disallow")
    directories = {folder: app}
    components = {}
    for path in sorted(folder.rglob("*"), key=lambda p: p.relative_to(folder).as_posix()):
        rel = path.relative_to(folder).as_posix()
        if path.is_dir():
            directories[path] = add(directories[path.parent], "Directory",
                                    Id=identifier("D", rel), Name=path.name)
            continue
        is_desktop = rel in {"jingshuge_desktop.exe", "jingshuge.exe"} and rel != "jingshuge-cli.exe"
        if rel == "jingshuge_desktop.exe" or (rel == "jingshuge.exe" and not (folder / "jingshuge_desktop.exe").exists()):
            rel = "jingshuge.exe"
        elif rel == "jingshuge.exe":
            rel = "jingshuge-cli.exe"
        parent = directories[path.parent]
        key = parent.attrib["Id"]
        if key not in components:
            component = add(parent, "Component", Id="C" + key, Guid=guid(base + ":" + key), Win64="yes")
            add(feature, "ComponentRef", Id="C" + key)
            add(component, "RegistryValue", Root="HKCU", Key="Software\\JingShuGe\\Previews\\" + base,
                Name=key, Value="1", Type="integer", KeyPath="yes")
            add(component, "RemoveFolder", Id="R" + key, Directory=key, On="uninstall")
            components[key] = component
        file_id = identifier("F", rel)
        add(components[key], "File", Id=file_id, Source=str(path), Name=rel.rsplit("/", 1)[-1])
        if is_desktop:
            add(components[key], "Shortcut", Id="StartMenu", Directory="ProgramMenuFolder",
                Name=label, Target="[#" + file_id + "]", WorkingDirectory="INSTALLDIR",
                Icon="JingShuGe.exe", IconIndex="0", Advertise="no")
    # Empty intermediate folders also belong exclusively to this preview.
    for node in directories.values():
        key = node.attrib["Id"]
        if key not in components:
            add(components["INSTALLDIR"], "RemoveFolder", Id="R" + key, Directory=key, On="uninstall")
    ET.indent(xml)
    return ET.ElementTree(xml)


def build_one(folder, version, cli, tools, work):
    base = inspector.directory_name(version, cli)
    wxs = work / (base + ".wxs")
    obj = work / (base + ".wixobj")
    output = work / inspector.filename(version, cli)
    license_path = work / (base + ".rtf")
    license_path.write_text(rtf((folder / "LICENSE").read_text(encoding="utf-8-sig")), encoding="ascii")
    document(folder, base, version, cli, license_path).write(wxs, encoding="utf-8", xml_declaration=True)
    env = {**os.environ, "TEMP": str(work), "TMP": str(work)}
    for args in (
        [tools / "candle.exe", "-nologo", "-wx", "-arch", "x64", "-out", obj, wxs],
        [tools / "light.exe", "-nologo", "-wx", "-sval", "-spdb", "-cultures:zh-cn",
         "-ext", tools / "WixUIExtension.dll", "-out", output, obj],
    ):
        process = subprocess.run(args, cwd=work, env=env, timeout=150, capture_output=True,
                                 creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        if process.returncode:
            raise RuntimeError((process.stdout + process.stderr).decode("mbcs", errors="replace"))
    return output


def build(source, output, version=None):
    source, output = source.resolve(strict=True), output.resolve()
    if os.name != "nt" or WORK.resolve() != WORK or OUTPUT.resolve() != OUTPUT:
        raise ValueError("requires_windows_and_local_target")
    if OUTPUT not in output.parents or output.exists() or source in output.parents:
        raise ValueError("use_fresh_directory_under_target_installers")
    portable.verify(source)
    if version is None:
        index = json.loads((source / "packages.json").read_text(encoding="utf-8-sig"))
        match = portable.ARCHIVE.fullmatch(index[0]["file"])
        if not match:
            raise ValueError("invalid_package_version")
        version = match[1]
    for _, pair_version, _ in inspector.pairs(source):
        if pair_version != version:
            raise ValueError("package_version_mismatch")
    WORK.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix="build-", dir=WORK) as scratch:
        work = Path(scratch)
        tools = wix_tools(work)
        staged = work / "staged"
        staged.mkdir()
        for folder, version, cli in inspector.pairs(source):
            msi = build_one(folder, version, cli, tools, work)
            shutil.copyfile(msi, staged / msi.name)
        report = inspector.verify(source, staged, manifest=False)
        (staged / "installers.json").write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf8")
        output.parent.mkdir(parents=True, exist_ok=True)
        staged.rename(output)
        return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Verified portable package directory")
    parser.add_argument("--output", type=Path, required=True, help="NEW directory under target/installers")
    parser.add_argument("--version", help="Preview version encoded in the package names")
    args = parser.parse_args(argv)
    try:
        report = build(args.source, args.output, args.version)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, zipfile.BadZipFile,
            KeyError, TypeError) as error:
        print("Installer build failed:", str(error), file=sys.stderr)
        return 1
    print(json.dumps(report, ensure_ascii=True, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
