# Windows 安装包与免安装版（当前版本 2.0.9）

## 当前正式版

v2.0.9 提供图形界面与命令行合并版 NSIS 安装程序及免安装 ZIP。正式附件发布在 [GitHub Releases v2.0.9](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.0.9)。历史版本保留在各自 Release。GitHub 附件使用 ASCII 文件名，并通过 label 显示中文名称。安装器与便携包未代码签名。

| 产物 | 文件名 |
| --- | --- |
| 安装程序 | `jingshuge-2.0.9-windows-x64-setup-with-cli.exe` |
| 免安装包 | `jingshuge-2.0.9-windows-x64-portable-with-cli.zip` |
| 安装清单 | `jingshuge-2.0.9-windows-x64-setup-with-cli.json` |
| 校验和 | `SHA256SUMS.txt` |
| 发布说明 | `RELEASE_NOTES_2.0.9.md` |

## 构建与打包

Windows x64 构建环境需有 Python 3.11+、Flutter/Dart、Rust、MSVC、Windows SDK 和 NSIS。以下命令从仓库根目录运行。打包脚本要求输出路径不存在；每个版本使用新的目录。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_windows.ps1 -Configuration release

$packages = Join-Path $PWD 'target\packages\v2.0.9'
if (Test-Path -LiteralPath $packages) { throw 'Package output already exists.' }
powershell -NoProfile -ExecutionPolicy Bypass -File tool\package_windows.ps1 -Version 2.0.9 -OutputDirectory $packages
python -B tool\verify_portable.py $packages

$installerDir = Join-Path $PWD 'target\installers\v2.0.9'
if (Test-Path -LiteralPath $installerDir) { throw 'Installer output already exists.' }
New-Item -ItemType Directory -Path $installerDir | Out-Null
python -B tool\package_nsis.py $packages --output $installerDir\jingshuge-2.0.9-windows-x64-setup-with-cli.exe
```

`build_windows.ps1` 会构建 Rust engine、CLI 与 Flutter 桌面端，复制引擎 DLL 和固定版 boko，并运行真实桥接冒烟测试。`package_windows.ps1` 生成一个合并版便携 ZIP，收集依赖许可并写文件清单。`package_nsis.py` 从已校验包生成安装器和同名 JSON 清单。

## 发布到 GitHub Releases

Release 应包含上述五个附件。生成 `SHA256SUMS.txt` 时使用 ASCII 文件名，覆盖安装器、ZIP 和安装清单：

```powershell
$version = '2.0.9'
$assets = Join-Path $PWD "target\release-assets\v$version"
if (Test-Path -LiteralPath $assets) { throw 'Release asset directory already exists.' }
New-Item -ItemType Directory -Path $assets | Out-Null
Copy-Item "target\installers\v$version\jingshuge-$version-windows-x64-setup-with-cli.exe" $assets
Copy-Item "target\packages\v$version\jingshuge-$version-windows-x64-portable-with-cli.zip" $assets
Copy-Item "target\installers\v$version\jingshuge-$version-windows-x64-setup-with-cli.json" $assets
Copy-Item "RELEASE_NOTES_$version.md" $assets
$names = @(
  "jingshuge-$version-windows-x64-setup-with-cli.exe",
  "jingshuge-$version-windows-x64-portable-with-cli.zip",
  "jingshuge-$version-windows-x64-setup-with-cli.json"
)
$lines = foreach ($name in $names) {
  $hash = (Get-FileHash (Join-Path $assets $name) -Algorithm SHA256).Hash.ToLowerInvariant()
  "$hash  $name"
}
$lines | Set-Content (Join-Path $assets 'SHA256SUMS.txt') -Encoding ascii
```

上传并发布：

```powershell
gh release create v2.0.9 --repo moxingyuan88/jingshuge `
  --title '净书阁 2.0.9 图形界面与命令行合并包' `
  --notes-file RELEASE_NOTES_2.0.9.md `
  "target/release-assets/v2.0.9/jingshuge-2.0.9-windows-x64-setup-with-cli.exe#净书阁 2.0.9 图形与命令行版安装程序" `
  "target/release-assets/v2.0.9/jingshuge-2.0.9-windows-x64-portable-with-cli.zip#净书阁 2.0.9 图形与命令行版免安装包" `
  "target/release-assets/v2.0.9/jingshuge-2.0.9-windows-x64-setup-with-cli.json#净书阁 2.0.9 图形与命令行版安装清单" `
  "target/release-assets/v2.0.9/SHA256SUMS.txt#净书阁 2.0.9 文件校验和" `
  "target/release-assets/v2.0.9/RELEASE_NOTES_2.0.9.md#净书阁 2.0.9 发布说明"
python -B tool\verify_release.py --repo moxingyuan88/jingshuge --tag v2.0.9
```

## 安装器行为

- 默认安装到 `%LOCALAPPDATA%\Programs\jingshuge`，识别到旧版安装时预填原目录。安装器检查 64 位系统，并清理旧版 `JingShuGe-*` 卸载项。
- 安装时把命令行目录加入当前用户 PATH，并注册 App Paths；卸载时撤回。便携包内 `txt2epub.cmd` 是 CLI 别名。
- 若桌面程序正在运行，安装器可请求程序保存工作流并退出；升级完成后会重新打开并恢复。静默安装不自动启动 GUI。会话文件保存在本机 `%APPDATA%\JingShuGe\`，不进入发布包。
- 免安装版解压后运行 `jingshuge.exe`。CLI 请在 PowerShell 运行 `.\jingshuge-cli.exe --help`；不要双击 CLI。

## 校验与升级

```powershell
python -B -m unittest tool.test_package_nsis tool.test_verify_portable -v
python -B tool\verify_portable.py target\packages\v2.0.9
```

安装器可通过临时目录做静默安装、版本检查和卸载；验收时使用唯一临时目录，不要指向已有用户安装。Windows 应用列表和开始菜单显示“净书阁”。从旧版升级会识别已安装目录；未监听更新停止请求的早期版本需先手动退出。
