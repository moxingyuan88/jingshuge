"""Synthetic MSI metadata/CAB fixtures. Never download or execute an installer."""
from __future__ import annotations

import base64
import hashlib
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch

if __package__:
    from . import package_installers as package
    from . import verify_installers as verify
else:
    import package_installers as package
    import verify_installers as verify


VERSION = "2.0.0-alpha.3"
BASE = verify.directory_name(VERSION, False)
ERROR = verify.portable.VerificationError


class Tables:
    def __init__(self):
        self.data = {
            "Directory": [
                ("TARGETDIR", "", "SourceDir"), ("ProgramMenuFolder", "TARGETDIR", "."),
                ("LocalAppDataFolder", "TARGETDIR", "."),
                ("UserPrograms", "LocalAppDataFolder", "Programs"),
                ("INSTALLDIR", "UserPrograms", "short|" + BASE),
                ("D1", "INSTALLDIR", "data"),
            ],
            "RemoveFile": [("", "INSTALLDIR", "2"), ("", "D1", "2")],
        }

    def table(self, name, *columns):
        return self.data[name]


class InstallerTests(unittest.TestCase):
    def setUp(self):
        verify.WORK.mkdir(parents=True, exist_ok=True)
        scratch = tempfile.TemporaryDirectory(prefix="test-", dir=verify.WORK)
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)

    def test_product_and_folder_ids_are_specific_to_preview_and_variant(self):
        cases = [(version, cli) for version in ("2.0.0-alpha.2", VERSION) for cli in (True, False)]
        for function in (verify.product_name, verify.directory_name, verify.filename):
            self.assertEqual(len({function(*args) for args in cases}), 4)
        codes = [package.guid(verify.directory_name(*args) + ":INSTALLDIR") for args in cases]
        self.assertEqual(len(set(codes)), 4)
        self.assertEqual(codes[-1], package.guid(BASE + ":INSTALLDIR"))

    def test_version_must_fit_msi_triplet(self):
        self.assertEqual(verify.msi_version(VERSION), "2.0.4")
        for invalid in ("2.0.0", "2.0.1-alpha.2", "3.0.0-alpha.65536", "2.256.0-alpha.3"):
            with self.assertRaises(ERROR):
                verify.msi_version(invalid)

    def test_document_current_user_shortcut_and_exact_file_list(self):
        app = self.root / "app"
        (app / "data" / "子目录").mkdir(parents=True)
        (app / "jingshuge_desktop.exe").write_bytes(b"fake-gui")
        (app / "jingshuge-cli.exe").write_bytes(b"cli")
        (app / "data" / "子目录" / "清单.json").write_bytes(b"{}")
        xml = package.document(app, BASE, VERSION, False, self.root / "EULA.rtf")
        product = xml.find("Product")
        setup = product.find("Package").attrib
        self.assertEqual(setup["InstallScope"], "perUser")
        self.assertEqual(setup["InstallPrivileges"], "limited")
        self.assertIn("NOT ALLUSERS", product.findtext("Condition"))
        self.assertEqual({file.get("Name") for file in xml.findall(".//File")},
                         {"jingshuge.exe", "jingshuge-cli.exe", "清单.json"})
        shortcuts = xml.findall(".//Shortcut")
        self.assertEqual(len(shortcuts), 1)
        self.assertEqual(shortcuts[0].get("Directory"), "ProgramMenuFolder")
        self.assertEqual(shortcuts[0].get("WorkingDirectory"), "INSTALLDIR")
        self.assertEqual(shortcuts[0].get("Target"),
                         "[#" + package.identifier("F", "jingshuge.exe") + "]")
        self.assertFalse(xml.findall(".//RemoveFile"))
        self.assertFalse(xml.findall(".//CustomAction"))
        self.assertFalse(xml.findall(".//Environment"))
        self.assertEqual(len(xml.findall(".//RemoveFolder")), 3)
        for component in xml.findall(".//Component"):
            self.assertEqual(component.get("Win64"), "yes")
            self.assertEqual(component.find("RegistryValue").get("Root"), "HKCU")

    def test_license_rtf_preserves_unicode_and_escapes_treatable_content(self):
        rtf = package.rtf("甲\n{b}\\author")
        self.assertTrue(rtf.isascii())
        self.assertIn(r"\u30002?", rtf)
        self.assertIn(r"\{b\}\\author", rtf)
        self.assertIn(r"\par", rtf)

    def test_wix_download_pin_is_checked_before_extraction(self):
        with patch.object(package, "WORK", self.root):
            (self.root / "wix.3.14.1.nupkg").write_bytes(b"not the official package")
            with self.assertRaisesRegex(ValueError, "wix_package_hash_mismatch"):
                package.wix_tools(self.root)
        self.assertFalse((self.root / "wix").exists())
        self.assertEqual(len(base64.b64decode(package.WIX_HASH)), hashlib.sha512().digest_size)

    def test_directory_relationships_and_remove_empty_dirs_only(self):
        table = Tables()
        self.assertEqual(verify.check_directories(table, BASE), {"INSTALLDIR": "", "D1": "data/"})
        for invalid in (("*.*", "D1", "2"), ("", "UserPrograms", "2"), ("", "D1", "1")):
            table.data["RemoveFile"][1] = invalid
            with self.assertRaisesRegex(ERROR, "unsafe_remove_rule"):
                verify.check_directories(table, BASE)

    def test_redirected_or_escaping_application_directories_fail(self):
        for parent, name in (("UserPrograms", "data"), ("D1", "data"), ("INSTALLDIR", ".."),
                             ("INSTALLDIR", "sub/path"), ("INSTALLDIR", r"..\other")):
            table = Tables()
            table.data["Directory"][-1] = ("D1", parent, name)
            with self.assertRaises(ERROR):
                verify.check_directories(table, BASE)

    def test_cabinet_allows_only_wix_file_ids_and_matching_sizes(self):
        key = "F" + "1" * 24
        path = self.root / "test.cab"

        def write(name):
            table = struct.pack("<IIHHHH", 33, 0, 0, 0, 0, 32) + name.encode() + b"\0"
            header = struct.pack("<4s5IBB5H", b"MSCF", 0, 36 + len(table), 0, 36, 0, 3, 1, 1, 1, 0, 0, 0)
            path.write_bytes(header + table)

        write(key)
        verify.check_cabinet(path, {key: 33})
        with self.assertRaisesRegex(ERROR, "cabinet_file_mismatch"):
            verify.check_cabinet(path, {key: 99})
        write("../" + "z" * 22)
        with self.assertRaisesRegex(ERROR, "unexpected_cabinet_path"):
            verify.check_cabinet(path, {key: 33})


if __name__ == "__main__":
    unittest.main()

