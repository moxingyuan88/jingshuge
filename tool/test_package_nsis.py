"""Script-level checks for the NSIS installer generator (no compiler required)."""
from __future__ import annotations

from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

if __package__:
    from . import package_nsis
else:
    import package_nsis


class InstallerScriptTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory(prefix="nsis-script-")
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.folder = self.root / "payload"
        (self.folder / "data").mkdir(parents=True)
        (self.folder / "LICENSE").write_text("license", encoding="utf-8")
        (self.folder / "jingshuge.exe").write_bytes(b"gui")
        (self.folder / "data" / "app.so").write_bytes(b"asset")
        self.output = self.root / "setup.exe"

    def script(self, version="2.0.1", **kwargs):
        return package_nsis.create_script(
            self.folder, version, self.output, **kwargs)

    def test_nested_license_never_deletes_the_root_license(self):
        nested = Path("data") / "LICENSE"
        (self.folder / nested).write_text("third party", encoding="utf-8")
        install = self.script().split('Section "Uninstall"', 1)[0]
        self.assertEqual(install.count(r'Delete "$INSTDIR\LICENSE"'), 1)
        self.assertIn(f'Delete "$INSTDIR\\{nested}"', install)

    def test_installer_uses_the_desktop_icon(self):
        script = self.script()
        icon = package_nsis.APP_ICON.resolve().as_posix()
        self.assertTrue(package_nsis.APP_ICON.is_file())
        self.assertIn(f'!define MUI_ICON "{icon}"', script)
        self.assertIn(f'!define MUI_UNICON "{icon}"', script)
        with self.assertRaisesRegex(ValueError, "missing_installer_icon"):
            self.script(icon=self.root / "missing.ico")

    def test_upgrade_refreshes_existing_links_without_global_icon_reset(self):
        from hashlib import sha256
        icon = self.root / 'shortcut.ico'
        icon.write_bytes(b'old')
        old = self.script(icon=icon)
        icon.write_bytes(b'new')
        install, uninstall = self.script(icon=icon).split('Section "Uninstall"')
        source = 'jingshuge-link-' + sha256(b'new').hexdigest()[:16] + '.ico'
        self.assertNotIn(source, old)
        self.assertIn(f'File "/oname={source}"', install)
        self.assertIn(r'${OrIf} ${FileExists} "$DESKTOP\净书阁.lnk"', install)
        for link in (r'$DESKTOP\净书阁.lnk', r'$SMPROGRAMS\净书阁\净书阁.lnk'):
            create = rf'CreateShortcut "{link}" "$INSTDIR\jingshuge.exe" "" "$INSTDIR\{source}" 0'
            notify = f'SHChangeNotify(i 0x2000, i 0x1005, w "{link}", p 0)'
            self.assertLess(install.index(create), install.index(notify))
        self.assertIn(rf'Delete "$INSTDIR\{source}"', uninstall)

    def test_version_metadata_and_registry_key(self):
        script = self.script("2.0.1")
        self.assertIn('VIProductVersion "2.0.1.0"', script)
        self.assertIn('VIAddVersionKey /LANG=2052 "FileVersion" "2.0.1"', script)
        self.assertIn('VIAddVersionKey /LANG=2052 "ProductVersion" "2.0.1"', script)
        self.assertIn('"DisplayName" "净书阁"', script)
        self.assertIn('"DisplayVersion" "2.0.1"', script)
        self.assertIn("JingShuGe-2.0.1-with-cli", script)
        self.assertIn("Call CleanupOldUninstallKeys", script)
        alpha = self.script("2.0.2-alpha.3")
        self.assertIn('VIProductVersion "2.0.2.3"', alpha)

    def test_installer_detects_an_existing_install_directory(self):
        script = self.script()
        self.assertIn("Function DetectInstalledDir", script)
        self.assertIn('ReadRegStr $3 HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\$1" "InstallLocation"', script)
        self.assertIn('IfFileExists "$3\\jingshuge.exe" 0 detect_loop', script)
        self.assertIn('${If} $INSTDIR == "$LOCALAPPDATA\\Programs\\jingshuge"', script)
        self.assertIn("StrCpy $INSTDIR $DetectedInstallDir", script)
        self.assertIn("Call DetectInstalledDir", script)

    def test_running_app_page_stops_app_and_saves_workflow(self):
        script = self.script()
        self.assertIn("Page custom RunningPageCreate RunningPageLeave", script)
        self.assertIn("Function RunningPageCreate", script)
        self.assertIn("中止正在运行的净书阁", script)
        self.assertIn("OnStopRunningClick", script)
        self.assertIn("Function StopJingShuGe", script)
        self.assertIn("$APPDATA\\JingShuGe\\update-stop.request", script)
        self.assertIn('tasklist /FI "IMAGENAME eq jingshuge.exe" /NH | find /I "jingshuge.exe" >nul', script)
        self.assertNotIn("taskkill /F /IM jingshuge.exe", script)
        self.assertIn("update-stop.error", script)
        self.assertIn("EnableWindow $0 0", script)
        self.assertIn("EnableWindow $0 1", script)

    def test_ai_setup_always_runs_on_install_and_uninstall(self):
        script = self.script()
        self.assertNotIn("AiSetupCheckbox", script)
        install, uninstall = script.split('Section "Uninstall"', 1)
        self.assertIn(
            'nsExec::Exec \'"$INSTDIR\\jingshuge-cli.exe" ai-setup\'', install)
        self.assertLess(install.index('SetOutPath "$INSTDIR"'),
                        install.index("ai-setup'"))
        self.assertIn('IfFileExists "$INSTDIR\\jingshuge-cli.exe" 0 ai_setup_removed', uninstall)
        self.assertIn(
            'nsExec::Exec \'"$INSTDIR\\jingshuge-cli.exe" ai-setup --remove\'', uninstall)
        self.assertLess(uninstall.index("ai-setup --remove"),
                        uninstall.index('Delete "$INSTDIR\\'))
        # 安装与卸载都检查 ai-setup 退出码，失败时只记录提示、不阻断流程。
        self.assertEqual(install.count('${If} $0 != "0"'), 1)
        self.assertEqual(uninstall.count('${If} $0 != "0"'), 1)
        self.assertIn("将继续卸载", uninstall)

    def test_installer_removes_legacy_boko_binary_and_uses_shim_path_setup(self):
        install, uninstall = self.script().split('Section "Uninstall"', 1)
        self.assertIn('Delete "$INSTDIR\\boko.exe"', install)
        self.assertIn('Delete "$INSTDIR\\boko.exe"', uninstall)
        self.assertIn("自动清理旧安装目录的 PATH 项", install)
        # Legacy cleanup happens before ai-setup runs on the newly placed CLI.
        self.assertLess(install.index('Delete "$INSTDIR\\boko.exe"'), install.index("ai-setup'"))

    def test_architecture_and_uninstall_key_cleanup(self):
        script = self.script()
        self.assertIn("${IfNot} ${RunningX64}", script)
        self.assertIn("Function un.CleanupUninstallKeys", script)
        self.assertIn("Call un.CleanupUninstallKeys", script)
        self.assertIn('DeleteRegKey HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\$1"', script)

    def test_stopped_app_is_relaunched_with_resume_session(self):
        script = self.script()
        self.assertIn("Function .onInstSuccess", script)
        self.assertIn("${If} $StoppedRunning == 1", script)
        self.assertIn("${IfNot} ${Silent}", script)
        self.assertIn("Exec '\"$INSTDIR\\jingshuge.exe\" --resume-session'", script)
        self.assertIn("StrCpy $StoppedRunning 1", script)

    def test_compiler_override_and_discovery(self):
        local = self.root / "tauri/nsis-3.13/makensis.exe"
        local.parent.mkdir(parents=True)
        local.touch()
        override = self.root / "other.exe"
        override.touch()
        with patch.dict("os.environ", {"LOCALAPPDATA": str(self.root)}, clear=True):
            self.assertEqual(package_nsis.find_compiler(override), override.resolve())
            self.assertEqual(package_nsis.find_compiler(None), local)
            with self.assertRaises(FileNotFoundError):
                package_nsis.find_compiler(self.root / "missing.exe")

    def test_missing_compiler_explains_override(self):
        with patch.dict("os.environ", {"LOCALAPPDATA": str(self.root)}, clear=True), \
                patch("shutil.which", return_value=None):
            with self.assertRaisesRegex(FileNotFoundError, "--compiler"):
                package_nsis.find_compiler(None)

    def test_unsafe_paths_are_rejected(self):
        bad = self.root / "bad$name"
        bad.mkdir()
        with self.assertRaisesRegex(ValueError, "unsupported_nsis_path"):
            package_nsis.create_script(bad, "2.0.1", self.output)


if __name__ == "__main__":
    unittest.main()
