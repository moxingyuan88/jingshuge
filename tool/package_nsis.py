"""Build a single-file NSIS installer from one verified GUI+CLI package."""
from __future__ import annotations

import argparse
import hashlib
import json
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
NSIS_DEFAULT = Path.home() / "AppData/Local/tauri/nsis-3.13/makensis.exe"


def create_script(folder: Path, version: str, output: Path) -> str:
    name = "净书阁"
    vi_parts = version.replace("-alpha.", ".").split(".")
    vi_version = ".".join(vi_parts + ["0"] * (4 - len(vi_parts)))
    install_dir = "jingshuge"
    files = sorted((p.relative_to(folder), p.name)
                   for p in folder.rglob('*') if p.is_file())
    dirs = {d for p, _ in files for d in p.parents if d != Path('.')}
    if any(any(c in str(p) for c in '$`*!?\r\n') for p in [folder, output, *(p for p, _ in files)]):
        raise ValueError('unsupported_nsis_path')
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
        'VIAddVersionKey /LANG=2052 "LegalCopyright" "JingShuGe contributors"',
        f'VIAddVersionKey /LANG=2052 "ProductName" "{name}"',
        f'VIAddVersionKey /LANG=2052 "FileDescription" "{name} 安装程序"',
        'VIAddVersionKey /LANG=2052 "CompanyName" "净书阁"',
        '!define MUI_ABORTWARNING',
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
        '!insertmacro MUI_PAGE_INSTFILES',
        '!insertmacro MUI_PAGE_FINISH',
        '!insertmacro MUI_UNPAGE_CONFIRM',
        '!insertmacro MUI_UNPAGE_INSTFILES',
        '!insertmacro MUI_LANGUAGE "SimpChinese"',
        'Section "Application" SEC_APP',
        '  SetOutPath "$INSTDIR"',
        '  SetShellVarContext current',
    ]
    for file, installed_name in files:
        lines.append(f'  SetOutPath "$INSTDIR\\{file.parent}"')
        lines.append(f'  Delete "$INSTDIR\\{installed_name}"')
        lines.append(f'  File "/oname={installed_name}" "{folder / file}"')
    lines += [
        '  SetOutPath "$INSTDIR"',
        '  CreateDirectory "$SMPROGRAMS\\净书阁"',
        '  Delete "$SMPROGRAMS\\净书阁\\净书阁 V2 *.lnk"',
        '  Delete "$DESKTOP\\净书阁 V2 *.lnk"',
        '  CreateShortcut "$SMPROGRAMS\\净书阁\\净书阁.lnk" "$INSTDIR\\jingshuge.exe" "" "$INSTDIR\\jingshuge.exe"',
        '  ${If} $CreateDesktopShortcut == ${BST_CHECKED}',
        '    CreateShortcut "$DESKTOP\\净书阁.lnk" "$INSTDIR\\jingshuge.exe" "" "$INSTDIR\\jingshuge.exe"',
        '  ${EndIf}',
        '  WriteUninstaller "$INSTDIR\\uninstall.exe"',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "DisplayIcon" "$INSTDIR\\jingshuge.exe"',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "NoModify" "1"',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "DisplayName" "' + name + '"',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "UninstallString" \'"$INSTDIR\\uninstall.exe"\'',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "InstallLocation" "$INSTDIR"',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "NoModify" "1"',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "NoRepair" "1"',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "NoModify" "1"',
        '  WriteRegStr HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli" "NoRepair" "1"',
        'SectionEnd',
        'Section "Uninstall"',
        '  Delete "$SMPROGRAMS\\净书阁\\净书阁.lnk"',
        '  Delete "$SMPROGRAMS\\净书阁\\净书阁 V2 *.lnk"',
        '  Delete "$DESKTOP\\净书阁.lnk"',
        '  Delete "$DESKTOP\\净书阁 V2 *.lnk"',
        '  RMDir "$SMPROGRAMS\\净书阁"',
        '  DeleteRegKey HKCU "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\JingShuGe-' + version + '-with-cli"',
        *(f'  Delete "$INSTDIR\\{p}"' for p, _ in files),
        *(f'  RMDir "$INSTDIR\\{p}"' for p in sorted(dirs, reverse=True)),
        '  Delete "$INSTDIR\\uninstall.exe"',
        '  RMDir "$INSTDIR"',
        'SectionEnd',
        'Function .onInit',
        '  StrCpy $CreateDesktopShortcut ${BST_CHECKED}',
        '  ${IfNot} ${AtLeastWin7}',
        '    MessageBox MB_OK "需要 64 位 Windows。" /SD IDOK',
        '    Abort',
        '  ${EndIf}',
        '  SetShellVarContext current',
        'FunctionEnd',
        'Function un.onInit',
        '  SetShellVarContext current',
        'FunctionEnd',
    ]
    return '\n'.join(lines) + '\n'


def build(source: Path, output: Path, compiler: Path) -> dict:
    source = source.resolve(strict=True)
    output = output.resolve()
    if (OUTPUT_ROOT.resolve() not in output.parents or output.exists()
            or output.suffix.lower() != '.exe' or output.with_name('installer.json').exists()):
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
    digest = hashlib.sha256(output.read_bytes()).hexdigest()
    report = {
        'schema_version': 1,
        'file': output.name,
        'version': version,
        'bytes': output.stat().st_size,
        'sha256': digest,
        'arch': 'x64',
        'scope': 'perUser',
        'payload_files': len([p for p in folder.rglob('*') if p.is_file()]),
    }
    manifest = output.with_name('installer.json')
    manifest = output.with_name(output.stem + '.json')
    manifest.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    return report


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--compiler', type=Path, default=NSIS_DEFAULT)
    args = parser.parse_args(argv)
    try:
        report = build(args.source, args.output, args.compiler)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print('NSIS build failed:', error, file=sys.stderr)
        return 1
    print(json.dumps(report, ensure_ascii=True, indent=2))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
