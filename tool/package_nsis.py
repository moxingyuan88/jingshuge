# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 JingShuGe contributors

"""Build a single-file NSIS installer from one verified GUI+CLI package."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile

if __package__:
    from . import verify_portable
else:
    import verify_portable

ROOT = Path(__file__).resolve().parents[1]
OUTPUT_ROOT = ROOT / "target" / "installers"
APP_ICON = ROOT / "apps" / "desktop" / "windows" / "runner" / "resources" / "app_icon.ico"


def find_compiler(compiler: Path | None) -> Path:
    """Prefer an explicit override, then the bundled or system NSIS."""
    if compiler is not None:
        return compiler.resolve(strict=True)
    local = Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData/Local")
    candidates = [local / "tauri/nsis-3.13/makensis.exe"]
    for key in ("ProgramFiles(x86)", "ProgramFiles"):
        if base := os.environ.get(key):
            candidates.append(Path(base) / "NSIS/makensis.exe")
    for candidate in candidates:
        if candidate.is_file():
            return candidate
    if executable := shutil.which("makensis.exe"):
        return Path(executable)
    raise FileNotFoundError("NSIS not found. Install NSIS or pass --compiler <makensis.exe>.")


def create_script(folder: Path, version: str, output: Path,
                  icon: Path | None = None) -> str:
    name = "净书阁"
    vi_parts = version.replace("-alpha.", ".").split(".")
    vi_version = ".".join(vi_parts + ["0"] * (4 - len(vi_parts)))
    install_dir = "jingshuge"
    icon_path = (icon or APP_ICON).resolve()
    if not icon_path.is_file():
        raise ValueError('missing_installer_icon')
    # Explorer caches icons by source path and index, even across EXE upgrades.
    from hashlib import sha256
    shortcut_icon = 'jingshuge-link-' + sha256(icon_path.read_bytes()).hexdigest()[:16] + '.ico'
    files = sorted((p.relative_to(folder), p.name)
                   for p in folder.rglob('*') if p.is_file())
    dirs = {d for p, _ in files for d in p.parents if d != Path('.')}
    if any(any(c in str(p) for c in '$`*!?\r\n')
           for p in [folder, output, icon_path, *(p for p, _ in files)]):
        raise ValueError('unsupported_nsis_path')
    uninstall_key = f'JingShuGe-{version}-with-cli'
    lines = [
        '!include "MUI2.nsh"',
        '!include "LogicLib.nsh"',
        '!include "nsDialogs.nsh"',
        '!include "WinVer.nsh"',
        'Unicode true',
        'SetCompressor /SOLID lzma',
        f'OutFile "{output.as_posix()}"',
        'RequestExecutionLevel user',
        'InstallDir "$LOCALAPPDATA\\Programs\\jingshuge"',
        f'Name "{name}"',
        f'VIProductVersion "{vi_version}"',
        f'VIAddVersionKey /LANG=2052 "FileVersion" "{version}"',
        f'VIAddVersionKey /LANG=2052 "ProductVersion" "{version}"',
        'VIAddVersionKey /LANG=2052 "LegalCopyright" "Copyright (C) 2026 JingShuGe contributors. GPL-3.0-or-later."',
        f'VIAddVersionKey /LANG=2052 "ProductName" "{name}"',
        f'VIAddVersionKey /LANG=2052 "FileDescription" "{name} 安装程序"',
        'VIAddVersionKey /LANG=2052 "CompanyName" "净书阁"',
        '!define MUI_ABORTWARNING',
        f'!define MUI_ICON "{icon_path.as_posix()}"',
        f'!define MUI_UNICON "{icon_path.as_posix()}"',
        '!include "x64.nsh"',
        '!define MUI_LANGDLL_ALLLANGUAGES',
        '!define MUI_PAGE_CUSTOMFUNCTION_LEAVE DirectoryLeave',
        '!define MUI_DIRECTORYPAGE_VARIABLE $INSTDIR',
        'ShowInstDetails show',
        'ShowUninstDetails show',
        '!insertmacro MUI_PAGE_WELCOME',
        '!insertmacro MUI_PAGE_LICENSE "' + (folder / 'LICENSE').as_posix().replace('\\', '/') + '"',
        '!insertmacro MUI_PAGE_DIRECTORY',
        'Function DirectoryLeave',
        'FunctionEnd',
        'Var CreateDesktopShortcut',
        'Var DesktopShortcutCheckbox',
        'Var StopButton',
        'Var RunningStatusLabel',
        'Var Running',
        'Var StoppedRunning',
        'Var DetectedInstallDir',
        'Page custom DesktopShortcutPage DesktopShortcutPageLeave',
        'Function DesktopShortcutPage',
        '  nsDialogs::Create 1018',
        '  Pop $0',
        '  ${If} $0 == error',
        '    Abort',
        '  ${EndIf}',
        '  ${NSD_CreateCheckbox} 0 0 100% 12u "创建桌面快捷方式"',
        '  Pop $DesktopShortcutCheckbox',
        '  ${NSD_Check} $DesktopShortcutCheckbox',
        '  nsDialogs::Show',
        'FunctionEnd',
        'Function DesktopShortcutPageLeave',
        '  ${NSD_GetState} $DesktopShortcutCheckbox $CreateDesktopShortcut',
        'FunctionEnd',
        'Page custom RunningPageCreate RunningPageLeave',
        '!insertmacro MUI_PAGE_INSTFILES',
        '!insertmacro MUI_PAGE_FINISH',
        '!insertmacro MUI_UNPAGE_CONFIRM',
        '!insertmacro MUI_UNPAGE_INSTFILES',
        '!insertmacro MUI_LANGUAGE "SimpChinese"',
        'Function DetectInstalledDir',
        '  StrCpy $DetectedInstallDir ""',
        '  StrCpy $0 0',
        '  detect_loop:',
        '    EnumRegKey $1 HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall" $0',
        '    StrCmp $1 "" detect_default',
        '    IntOp $0 $0 + 1',
        '    StrCpy $2 $1 10',
        '    StrCmp $2 "JingShuGe-" 0 detect_loop',
        '    ReadRegStr $3 HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\$1" "InstallLocation"',
        '    StrCmp $3 "" detect_loop',
        '    IfFileExists "$3\\jingshuge.exe" 0 detect_loop',
        '    StrCpy $DetectedInstallDir $3',
        '    Return',
        '  detect_default:',
        '    IfFileExists "$LOCALAPPDATA\\Programs\\jingshuge\\jingshuge.exe" 0 detect_done',
        '    StrCpy $DetectedInstallDir "$LOCALAPPDATA\\Programs\\jingshuge"',
        '  detect_done:',
        '    Return',
        'FunctionEnd',
        'Function CheckRunning',
        '  nsExec::ExecToStack \'cmd /c tasklist /FI "IMAGENAME eq jingshuge.exe" /NH | find /I "jingshuge.exe" >nul\'',
        '  Pop $0',
        '  Pop $1',
        '  ${If} $0 == "0"',
        '    StrCpy $Running 1',
        '  ${Else}',
        '    StrCpy $Running 0',
        '  ${EndIf}',
        'FunctionEnd',
        'Function StopJingShuGe',
        '  SetShellVarContext current',
        '  CreateDirectory "$APPDATA\\JingShuGe"',
        '  Delete "$APPDATA\\JingShuGe\\update-stop.request"',
        '  Delete "$APPDATA\\JingShuGe\\update-stop.error"',
        '  ClearErrors',
        '  FileOpen $0 "$APPDATA\\JingShuGe\\update-stop.request" w',
        '  IfErrors stop_failed',
        '  FileWrite $0 "stop"',
        '  FileClose $0',
        '  IfErrors stop_failed',
        '  StrCpy $2 0',
        '  stop_wait:',
        '    IfFileExists "$APPDATA\\JingShuGe\\update-stop.error" stop_failed',
        '    Call CheckRunning',
        '    StrCmp $Running 0 stop_finish',
        '    Sleep 250',
        '    IntOp $2 $2 + 1',
        '    IntCmp $2 16 stop_force stop_wait stop_wait',
        '  stop_force:',
        '    Goto stop_failed',
        '  stop_finish:',
        '    IfFileExists "$APPDATA\\JingShuGe\\update-stop.error" stop_failed stop_success',
        '  stop_failed:',
        '    Delete "$APPDATA\\JingShuGe\\update-stop.request"',
        '    StrCpy $Running 1',
        '    Return',
        '  stop_success:',
        '    Delete "$APPDATA\\JingShuGe\\update-stop.request"',
        'FunctionEnd',
        'Function RunningPageCreate',
        '  Call CheckRunning',
        '  ${If} $Running == 0',
        '    Abort',
        '  ${EndIf}',
        '  !insertmacro MUI_HEADER_TEXT "净书阁正在运行" "请先保存并中止正在运行的净书阁。"',
        '  nsDialogs::Create 1018',
        '  Pop $0',
        '  ${If} $0 == error',
        '    Abort',
        '  ${EndIf}',
        '  ${NSD_CreateLabel} 0 0 100% 30u "检测到净书阁正在运行。点击下方按钮，净书阁会先保存当前工作流程再退出；安装完成后会自动重新打开并恢复该流程。"',
        '  Pop $0',
        '  ${NSD_CreateButton} 0 40u 168u 18u "中止正在运行的净书阁"',
        '  Pop $StopButton',
        '  ${NSD_OnClick} $StopButton OnStopRunningClick',
        '  ${NSD_CreateLabel} 0 68u 100% 24u "请点击按钮中止正在运行的净书阁。"',
        '  Pop $RunningStatusLabel',
        '  GetDlgItem $0 $HWNDPARENT 1',
        '  EnableWindow $0 0',
        '  nsDialogs::Show',
        'FunctionEnd',
        'Function OnStopRunningClick',
        '  EnableWindow $StopButton 0',
        '  ${NSD_SetText} $RunningStatusLabel "正在保存工作流程并中止净书阁…"',
        '  Call StopJingShuGe',
        '  ${If} $Running == 0',
        '    StrCpy $StoppedRunning 1',
        '    ${NSD_SetText} $RunningStatusLabel "已保存工作流程并中止净书阁，点击“下一步”继续安装。"',
        '    GetDlgItem $0 $HWNDPARENT 1',
        '    EnableWindow $0 1',
        '  ${Else}',
        '    ${NSD_SetText} $RunningStatusLabel "未能确认工作流程已保存。请检查磁盘空间和权限，手动保存后重试。"',
        '    EnableWindow $StopButton 1',
        '  ${EndIf}',
        'FunctionEnd',
        'Function RunningPageLeave',
        '  Call CheckRunning',
        '  ${If} $Running == 1',
        '    MessageBox MB_OK|MB_ICONEXCLAMATION "净书阁仍在运行，请先点击“中止正在运行的净书阁”。"',
        '    Abort',
        '  ${EndIf}',
        '  StrCpy $StoppedRunning 1',
        'FunctionEnd',
        'Function CleanupOldUninstallKeys',
        '  StrCpy $0 0',
        '  clean_loop:',
        '    EnumRegKey $1 HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall" $0',
        '    StrCmp $1 "" clean_done',
        '    StrCpy $2 $1 10',
        '    StrCmp $2 "JingShuGe-" 0 clean_next',
        f'    StrCmp $1 "{uninstall_key}" 0 clean_delete',
        '    Goto clean_next',
        '  clean_delete:',
        '    DeleteRegKey HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\$1"',
        '    StrCpy $0 0',
        '    Goto clean_loop',
        '  clean_next:',
        '    IntOp $0 $0 + 1',
        '    Goto clean_loop',
        '  clean_done:',
        'FunctionEnd',
        'Section "Application" SEC_APP',
        '  Call CheckRunning',
        '  ${If} $Running == 1',
        '    Call StopJingShuGe',
        '    ${If} $Running == 1',
        '      MessageBox MB_OK|MB_ICONSTOP "未能确认工作流程已保存，安装已中止。请手动保存并退出净书阁后重试。" /SD IDOK',
        '      Abort',
        '    ${EndIf}',
        '    StrCpy $StoppedRunning 1',
        '  ${EndIf}',
        '  SetOutPath "$INSTDIR"',
        '  SetShellVarContext current',
    ]
    for file, installed_name in files:
        lines.append(f'  SetOutPath "$INSTDIR\\{file.parent}"')
        lines.append(f'  Delete "$INSTDIR\\{file}"')
        lines.append(f'  File "/oname={installed_name}" "{folder / file}"')
    lines += [
        '  SetOutPath "$INSTDIR"',
        '  Delete "$INSTDIR\\boko.exe"',
        '  DetailPrint "接入命令行工具 shim 目录到用户 PATH（自动清理旧安装目录的 PATH 项）"',
        "  nsExec::Exec '\"$INSTDIR\\jingshuge-cli.exe\" ai-setup'",
        '  Pop $0',
        '  ${If} $0 != "0"',
        '    DetailPrint "命令行 PATH 设置未完成（退出码 $0），可稍后手动运行 jingshuge-cli.exe ai-setup。"',
        '  ${EndIf}',
        '  CreateDirectory "$SMPROGRAMS\\净书阁"',
        '  Delete "$SMPROGRAMS\\净书阁\\净书阁 V2 *.lnk"',
        '  Delete "$DESKTOP\\净书阁 V2 *.lnk"',
        f'  File "/oname={shortcut_icon}" "{icon_path}"',
        f'  CreateShortcut "$SMPROGRAMS\\净书阁\\净书阁.lnk" "$INSTDIR\\jingshuge.exe" "" "$INSTDIR\\{shortcut_icon}" 0',
        r'''  System::Call 'shell32::SHChangeNotify(i 0x2000, i 0x1005, w "$SMPROGRAMS\净书阁\净书阁.lnk", p 0)' ''',
        '  ${If} $CreateDesktopShortcut == ${BST_CHECKED}',
        '  ${OrIf} ${FileExists} "$DESKTOP\\净书阁.lnk"',
        f'    CreateShortcut "$DESKTOP\\净书阁.lnk" "$INSTDIR\\jingshuge.exe" "" "$INSTDIR\\{shortcut_icon}" 0',
        r'''    System::Call 'shell32::SHChangeNotify(i 0x2000, i 0x1005, w "$DESKTOP\净书阁.lnk", p 0)' ''',
        '  ${EndIf}',
        '  WriteUninstaller "$INSTDIR\\uninstall.exe"',
        '  Call CleanupOldUninstallKeys',
        f'  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{uninstall_key}" "DisplayIcon" "$INSTDIR\\jingshuge.exe"',
        f'  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{uninstall_key}" "DisplayName" "{name}"',
        f'  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{uninstall_key}" "DisplayVersion" "{version}"',
        f'  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{uninstall_key}" "UninstallString" \'"$INSTDIR\\uninstall.exe"\'',
        f'  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{uninstall_key}" "InstallLocation" "$INSTDIR"',
        f'  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{uninstall_key}" "NoModify" "1"',
        f'  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{uninstall_key}" "NoRepair" "1"',
        'SectionEnd',
        'Section "Uninstall"',
        '  IfFileExists "$INSTDIR\\jingshuge-cli.exe" 0 ai_setup_removed',
        "  nsExec::Exec '\"$INSTDIR\\jingshuge-cli.exe\" ai-setup --remove'",
        '  Pop $0',
        '  ${If} $0 != "0"',
        '    DetailPrint "撤回命令行 PATH 设置未完成（退出码 $0），将继续卸载。"',
        '  ${EndIf}',
        '  ai_setup_removed:',
        '  Delete "$SMPROGRAMS\\净书阁\\净书阁.lnk"',
        '  Delete "$SMPROGRAMS\\净书阁\\净书阁 V2 *.lnk"',
        '  Delete "$DESKTOP\\净书阁.lnk"',
        '  Delete "$DESKTOP\\净书阁 V2 *.lnk"',
        '  RMDir "$SMPROGRAMS\\净书阁"',
        '  Call un.CleanupUninstallKeys',
        f'  Delete "$INSTDIR\\{shortcut_icon}"',
        *(f'  Delete "$INSTDIR\\{p}"' for p, _ in files),
        '  Delete "$INSTDIR\\boko.exe"',
        *(f'  RMDir "$INSTDIR\\{p}"' for p in sorted(dirs, reverse=True)),
        '  Delete "$INSTDIR\\uninstall.exe"',
        '  RMDir "$INSTDIR"',
        'SectionEnd',
        'Function un.CleanupUninstallKeys',
        '  StrCpy $0 0',
        '  un_clean_loop:',
        '    EnumRegKey $1 HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall" $0',
        '    StrCmp $1 "" un_clean_done',
        '    StrCpy $2 $1 10',
        '    StrCmp $2 "JingShuGe-" 0 un_clean_next',
        '    DeleteRegKey HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\$1"',
        '    StrCpy $0 0',
        '    Goto un_clean_loop',
        '  un_clean_next:',
        '    IntOp $0 $0 + 1',
        '    Goto un_clean_loop',
        '  un_clean_done:',
        'FunctionEnd',
        'Function .onInit',
        '  StrCpy $CreateDesktopShortcut ${BST_CHECKED}',
        '  StrCpy $StoppedRunning 0',
        '  StrCpy $Running 0',
        '  ${IfNot} ${AtLeastWin7}',
        '    MessageBox MB_OK "需要 64 位 Windows。" /SD IDOK',
        '    Abort',
        '  ${EndIf}',
        '  ${IfNot} ${RunningX64}',
        '    MessageBox MB_OK "需要 64 位 Windows。" /SD IDOK',
        '    Abort',
        '  ${EndIf}',
        '  SetShellVarContext current',
        '  Call DetectInstalledDir',
        '  ${If} $DetectedInstallDir != ""',
        '    ${If} $INSTDIR == "$LOCALAPPDATA\\Programs\\jingshuge"',
        '      StrCpy $INSTDIR $DetectedInstallDir',
        '    ${EndIf}',
        '  ${EndIf}',
        'FunctionEnd',
        'Function .onInstSuccess',
        '  ${If} $StoppedRunning == 1',
        '    ${IfNot} ${Silent}',
        '      Exec \'"$INSTDIR\\jingshuge.exe" --resume-session\'',
        '    ${EndIf}',
        '  ${EndIf}',
        'FunctionEnd',
        'Function un.onInit',
        '  SetShellVarContext current',
        'FunctionEnd',
    ]
    return '\n'.join(lines) + '\n'


def build(source: Path, output: Path, compiler: Path, signing_thumbprint: str | None = None) -> dict:
    source = source.resolve(strict=True)
    output = output.resolve()
    if (OUTPUT_ROOT.resolve() not in output.parents or output.exists()
            or output.suffix.lower() != '.exe' or output.with_name('installer.json').exists() or output.with_suffix('.json').exists()):
        raise ValueError('use_fresh_output_under_target_installers')
    verify_portable.verify(source)
    packages = json.loads((source / 'packages.json').read_text(encoding='utf-8-sig'))
    if len(packages) != 1 or packages[0].get('includes_cli') is not True:
        raise ValueError('requires_single_gui_cli_package')
    match = verify_portable.ARCHIVE.fullmatch(packages[0]['file'])
    if not match:
        raise ValueError('invalid_package_version')
    version = match[1]
    folder = source / packages[0]['file'].removesuffix('.zip')
    if signing_thumbprint:
        signer = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                  str(Path(__file__).with_name("verify_signature.ps1").resolve()), "-Thumbprint", signing_thumbprint]
        for name in ("jingshuge.exe", "jingshuge-cli.exe", "jingshuge_engine.dll"):
            subprocess.run([*signer, "-Path", str(folder / name)], check=True, timeout=90)
    compiler = compiler.resolve(strict=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='nsis-', dir=OUTPUT_ROOT) as temp:
        scratch = Path(temp)
        script = scratch / 'installer.nsi'
        script.write_text(create_script(folder, version, output), encoding='utf-8-sig')
        result = subprocess.run([str(compiler), '/V2', str(script)], cwd=scratch,
                                capture_output=True, text=True, errors='replace', timeout=300)
        if result.returncode:
            raise RuntimeError((result.stdout + result.stderr)[-12000:])
    if signing_thumbprint:
        subprocess.run([*signer, "-Path", str(output), "-Sign"], check=True, timeout=120)
    digest = hashlib.sha256(output.read_bytes()).hexdigest()
    report = {
        'schema_version': 1,
        'file': f'jingshuge-{version}-windows-x64-setup-with-cli.exe',
        'version': version,
        'bytes': output.stat().st_size,
        'sha256': digest,
        'arch': 'x64',
        'scope': 'perUser',
        'payload_files': len([p for p in folder.rglob('*') if p.is_file()]),
    }
    manifest = output.with_name(output.stem + '.json')
    manifest.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    return report


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--compiler', type=Path, help='Override automatic NSIS detection')
    parser.add_argument('--signing-thumbprint', help='Sign and verify using a local code signing certificate')
    args = parser.parse_args(argv)
    try:
        report = build(args.source, args.output, find_compiler(args.compiler), args.signing_thumbprint)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print('NSIS build failed:', error, file=sys.stderr)
        return 1
    print(json.dumps(report, ensure_ascii=True, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
