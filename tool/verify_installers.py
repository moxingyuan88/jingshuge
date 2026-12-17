"""Read-only MSI inspection and embedded CAB extraction. No msiexec, install, or registration."""
from __future__ import annotations

import argparse
import ctypes as ct
from ctypes import wintypes as wt
from contextlib import contextmanager
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import zipfile

if __package__:
    from . import verify_portable as portable
else:
    import verify_portable as portable

WORK = Path(__file__).resolve().parents[1] / "target" / "installer-work"
require = portable._require


def product_name(version, cli):
    return "净书阁 " + version + ("（含命令行）" if cli else "（图形版）")


def directory_name(version, cli):
    return "JingShuGe-" + version + ("-with-cli" if cli else "-gui")


def filename(version, cli):
    return "jingshuge-" + version + "-windows-x64-installer-" + ("with-cli" if cli else "gui") + ".msi"


def msi_version(version):
    match = re.fullmatch(r"(\d+)\.(\d+)\.(\d+)-alpha\.(\d+)", version)
    require(match and all(int(match[i]) <= 255 for i in (1, 2)) and int(match[3]) == 0
            and int(match[4]) <= 65535, "unsupported_preview_version")
    return ".".join((match[1], match[2], match[4]))


def pairs(source):
    data = json.loads((source / "packages.json").read_text(encoding="utf-8-sig"))
    for record in sorted(data, key=lambda row: row["includes_cli"]):
        match = portable.ARCHIVE.fullmatch(record["file"])
        yield (source / record["file"]).with_suffix(""), match[1], record["includes_cli"]


class Database:
    """Windows Installer read-only database access. Never invoke installation sequences."""
    def __init__(self, path):
        self.msi = ct.WinDLL("msi.dll", winmode=0x800)
        self.handle = wt.DWORD()
        self.ok(self.msi.MsiOpenDatabaseW(str(path), None, ct.byref(self.handle)))

    @staticmethod
    def ok(status):
        require(status == 0, f"msi_database_error_{status}")

    def close(self):
        self.msi.MsiCloseHandle(self.handle)

    @contextmanager
    def view(self, sql):
        view = wt.DWORD()
        self.ok(self.msi.MsiDatabaseOpenViewW(self.handle, sql, ct.byref(view)))
        try:
            self.ok(self.msi.MsiViewExecute(view, 0))
            yield view
        finally:
            self.msi.MsiCloseHandle(view)

    def query(self, sql):
        with self.view(sql) as view:
            record = wt.DWORD()
            while True:
                status = self.msi.MsiViewFetch(view, ct.byref(record))
                if status == 259:
                    break
                self.ok(status)
                try:
                    cells = []
                    for field in range(1, self.msi.MsiRecordGetFieldCount(record) + 1):
                        buffer = ct.create_unicode_buffer(32768)
                        length = wt.DWORD(len(buffer))
                        self.ok(self.msi.MsiRecordGetStringW(record, field, buffer, ct.byref(length)))
                        cells.append(buffer.value)
                    yield tuple(cells)
                finally:
                    self.msi.MsiCloseHandle(record)

    def table(self, name, *columns):
        fields = ", ".join(f"`{c}`" for c in columns) if columns else "*"
        return list(self.query(f"SELECT {fields} FROM `{name}`"))

    def summary(self):
        info = wt.DWORD()
        self.ok(self.msi.MsiGetSummaryInformationW(self.handle, None, 0, ct.byref(info)))
        try:
            values = {}
            for key in (7, 9, 15):
                kind, number = wt.DWORD(), ct.c_int()
                text = ct.create_unicode_buffer(512)
                size = wt.DWORD(len(text))
                self.ok(self.msi.MsiSummaryInfoGetPropertyW(
                    info, key, ct.byref(kind), ct.byref(number), None, text, ct.byref(size)))
                values[key] = number.value if key == 15 else text.value
            return values
        finally:
            self.msi.MsiCloseHandle(info)

    def cabinet(self, target):
        with self.view("SELECT `Data` FROM `_Streams` WHERE `Name` = 'files.cab'") as view:
            record = wt.DWORD()
            self.ok(self.msi.MsiViewFetch(view, ct.byref(record)))
            try:
                data = ct.create_string_buffer(1024 * 1024)
                with target.open("xb") as output:
                    while True:
                        size = wt.DWORD(len(data))
                        self.ok(self.msi.MsiRecordReadStream(record, 1, data, ct.byref(size)))
                        if not size.value:
                            break
                        output.write(data.raw[:size.value])
            finally:
                self.msi.MsiCloseHandle(record)


def check_cabinet(path, members):
    """Only flat, unique WiX identifiers may be passed to expand.exe."""
    with path.open("rb") as source:
        header = struct.unpack("<4s5IBB5H", source.read(36))
        require(header[0] == b"MSCF" and header[2] == path.stat().st_size and
                header[9] == len(members) and header[10] == 0, "invalid_cabinet")
        source.seek(header[4])
        entries = {}
        for _ in range(header[9]):
            size, _, folder, _, _, attrs = struct.unpack("<IIHHHH", source.read(16))
            key = source.read(26)
            require(folder < header[8] and not (attrs & 0x10) and
                    re.fullmatch(rb"F[0-9a-f]{24}\x00", key), "unexpected_cabinet_path")
            entries[key[:-1].decode()] = size
        require(entries == members, "cabinet_file_mismatch")


def expanded(cab, scratch, expected):
    check_cabinet(cab, {item: info[0] for item, info in expected.items()})
    folder = scratch / "expanded"
    folder.mkdir()
    expand = Path(os.environ["SystemRoot"]) / "System32" / "expand.exe"
    subprocess.run([expand, "-F:*", cab, folder], cwd=scratch, check=True, capture_output=True,
                   timeout=90, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    require({p.name for p in folder.iterdir()} == set(expected), "expanded_inventory_mismatch")
    for name, fingerprint in expected.items():
        member = folder / name
        portable._regular(member)
        with member.open("rb") as stream:
            require(portable._fingerprint(stream) == fingerprint, "expanded_content_mismatch")


def metadata(db, version, cli):
    summary = db.summary()
    require(summary[7] == "x64;2052" and summary[15] == 10, "wrong_summary")
    props = dict(db.table("Property", "Property", "Value"))
    label = product_name(version, cli)
    require(props.get("ProductName") == label and props.get("ProductVersion") == msi_version(version)
            and props.get("ProductLanguage") == "2052" and props.get("WixUI_Mode") == "Minimal"
            and "ALLUSERS" not in props and "MSIINSTALLPERUSER" not in props
            and "ARPSYSTEMCOMPONENT" not in props and "ARPNOREMOVE" not in props, "wrong_product")
    require(db.table("LaunchCondition", "Condition") ==
            [("Installed OR (VersionNT64 AND NOT ALLUSERS)",)], "wrong_scope")
    actions = {action for (action,) in db.table("InstallExecuteSequence", "Action")}
    require(actions == {
        "CostInitialize", "FileCost", "CostFinalize", "InstallValidate", "InstallInitialize",
        "InstallFiles", "InstallFinalize", "CreateShortcuts", "PublishFeatures", "PublishProduct",
        "LaunchConditions", "ValidateProductID", "ProcessComponents", "UnpublishFeatures",
        "RemoveRegistryValues", "RemoveShortcuts", "RemoveFiles", "WriteRegistryValues",
        "RegisterUser", "RegisterProduct",
    }, "unexpected_install_action")
    require(db.table("CustomAction") == [("WixUIPrintEula", "65", "WixUIWixca", "PrintEula", "")],
            "unexpected_custom_action")
    require(not any(name in {"Upgrade", "MoveFiles", "DuplicateFile", "Environment", "RemoveRegistry",
                             "ServiceInstall", "ServiceControl", "SelfReg", "IniFile", "RemoveIniFile"}
                    for (name,) in db.table("_Tables", "Name")), "unexpected_system_changes")
    require(("WelcomeEulaDlg",) in db.table("InstallUISequence", "Action"), "missing_install_ui")
    return props["ProductCode"], props["UpgradeCode"], summary[9]


def check_directories(db, base):
    entries = {key: (parent, name.split("|")[-1]) for key, parent, name in db.table("Directory")}
    for key, value in {
        "TARGETDIR": ("", "SourceDir"), "ProgramMenuFolder": ("TARGETDIR", "."),
        "LocalAppDataFolder": ("TARGETDIR", "."), "UserPrograms": ("LocalAppDataFolder", "Programs"),
        "INSTALLDIR": ("UserPrograms", base),
    }.items():
        require(entries.get(key) == value, "invalid_install_directory")
    names = {"INSTALLDIR": ""}
    pending = set(entries) - {"TARGETDIR", "ProgramMenuFolder", "UserPrograms", "LocalAppDataFolder",
                              "INSTALLDIR"}
    while pending:
        ready = {key for key in pending if entries[key][0] in names}
        require(ready, "unexpected_directory_parent")
        for key in ready:
            parent, name = entries[key]
            require("/" not in name, "invalid_install_directory")
            names[key] = names[parent] + portable._path(name) + "/"
        pending -= ready
    remove = db.table("RemoveFile", "FileName", "DirProperty", "InstallMode")
    require(len(remove) == len(names) and set(remove) == {("", key, "2") for key in names},
            "unsafe_remove_rule")
    return names


def inventory(db, folder, version, cli):
    base = directory_name(version, cli)
    names = check_directories(db, base)
    registry = {row[0]: row[1:] for row in db.table("Registry")}
    components, guids = {}, set()
    for component, guid, directory, attributes, condition, key in db.table("Component"):
        require(directory in names and attributes == "260" and not condition and guid
                and guid not in guids, "wrong_component")
        guids.add(guid)
        require(registry.pop(key, None) == ("1", "Software\\JingShuGe\\Previews\\" + base,
                                           directory, "#1", component), "unexpected_registry_write")
        components[component] = directory
    require(not registry and set(db.table("FeatureComponents")) ==
            {("Application", key) for key in components}, "component_set_mismatch")
    shortcuts = db.table("Shortcut", "Directory_", "Name", "Target", "Arguments", "WkDir")
    require(len(shortcuts) == 1, "wrong_shortcut_count")
    targets = {}
    expected = {}
    sequences = set()
    for key, component, name, size, _, _, attrs, sequence in db.table("File"):
        long_name = name.split("|")[-1]
        require(re.fullmatch("F[0-9a-f]{24}", key) and "/" not in long_name
                and attrs == "512", "invalid_file_mapping")
        relative = names[components[component]] + portable._path(long_name)
        source_relative = ("jingshuge_desktop.exe" if relative == names[components[component]] + "jingshuge.exe"
                           and (folder / "jingshuge_desktop.exe").exists()
                           else "jingshuge.exe" if relative == names[components[component]] + "jingshuge-cli.exe"
                           else relative)
        require(relative not in targets, "duplicate_installed_path")
        targets[relative] = key
        sequences.add(int(sequence))
        with (folder / source_relative).open("rb") as source:
            expected[key] = portable._fingerprint(source)
        require(int(size) == expected[key][0], "wrong_installed_size")
    expected_targets = set()
    for p in folder.rglob("*"):
        if not p.is_file():
            continue
        relative = p.relative_to(folder).as_posix()
        if relative == "jingshuge_desktop.exe":
            relative = "jingshuge.exe"
        elif relative == "jingshuge.exe" and (folder / "jingshuge_desktop.exe").exists():
            relative = "jingshuge-cli.exe"
        expected_targets.add(relative)
    require(set(targets) == expected_targets
            and sequences == set(range(1, len(targets) + 1)), "install_inventory_mismatch")
    require(db.table("Media", "DiskId", "LastSequence", "Cabinet") ==
            [("1", str(len(expected)), "#files.cab")], "wrong_media")
    directory, shortcut, target, args, cwd = shortcuts[0]
    require(directory == "ProgramMenuFolder" and shortcut.split("|")[-1] == product_name(version, cli)
            and target == "[#" + targets["jingshuge.exe"] + "]" and not args
            and cwd == "INSTALLDIR", "invalid_start_menu_entry")
    return expected, guids


def verify(source, output, *, manifest=True):
    require(os.name == "nt" and WORK.resolve() == WORK, "windows_required")
    source, output = source.resolve(strict=True), output.resolve(strict=True)
    portable.verify(source)
    WORK.mkdir(exist_ok=True, parents=True)
    expected_names = {"installers.json"} if manifest else set()
    packages = []
    identities = set()
    for folder, version, cli in pairs(source):
        name = filename(version, cli)
        expected_names.add(name)
        msi = output / name
        portable._regular(msi)
        with msi.open("rb") as stream:
            size, sha = portable._fingerprint(stream)
        with tempfile.TemporaryDirectory(prefix="inspect-", dir=WORK) as temp:
            scratch = Path(temp)
            db = Database(msi)
            try:
                product, upgrade, package = metadata(db, version, cli)
                files, guids = inventory(db, folder, version, cli)
                all_codes = {product, upgrade, package} | guids
                require(not identities.intersection(all_codes) and len(all_codes) == len(guids) + 3,
                        "shared_product_or_component")
                identities.update(all_codes)
                db.cabinet(scratch / "files.cab")
            finally:
                db.close()
            expanded(scratch / "files.cab", scratch, files)
        with msi.open("rb") as stream:
            require(portable._fingerprint(stream) == (size, sha), "installer_changed")
        packages.append({"file": name, "includes_cli": cli, "bytes": size, "sha256": sha,
                         "payload_files": len(files), "product_code": product,
                         "scope": "perUser", "arch": "x64"})
    require({p.name for p in output.iterdir()} == expected_names, "wrong_output_inventory")
    report = {"schema_version": 1, "verification": "readonly_msi_and_cab_sha256", "installers": packages}
    if manifest:
        index = output / "installers.json"
        portable._regular(index)
        with index.open("rb") as stream:
            require(portable._json(stream) == report, "installer_manifest_mismatch")
    return report


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Original verified portable pair")
    parser.add_argument("output", type=Path, help="Installer pair and installers.json")
    args = parser.parse_args(argv)
    try:
        report = verify(args.source, args.output)
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, struct.error,
            subprocess.SubprocessError, zipfile.BadZipFile) as exc:
        print("Installer inspection failed:", str(exc), file=sys.stderr)
        return 1
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
