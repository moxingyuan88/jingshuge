# Windows 安装包与免安装版（当前版本 2.4.2）

## 当前正式版

v2.4.2 提供图形界面与命令行合并版 NSIS 安装程序及免安装 ZIP，并与 Android 1.6.2 合并在同一个发布页：[GitHub Releases v2.4.2](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.4.2)。桌面与 Android 的下载、校验和与更新说明都在这一页；历史版本保留在各自 Release（v2.0.8 及更早只含 Windows 附件）。GitHub 附件使用 ASCII 文件名，并通过 label 显示中文名称。安装器与便携包未代码签名。

| 产物 | 文件名 |
| --- | --- |
| 安装程序 | `jingshuge-2.4.2-windows-x64-setup-with-cli.exe` |
| 免安装包 | `jingshuge-2.4.2-windows-x64-portable-with-cli.zip` |
| 安装清单 | `jingshuge-2.4.2-windows-x64-setup-with-cli.json` |
| Android 安装包 | `jingshuge-android-1.6.2.apk` |
| 校验和 | `SHA256SUMS.txt`（覆盖上面四个二进制文件） |
| 发布说明 | `RELEASE_NOTES_2.4.2.md`（Windows 与 Android 合并说明） |

安装器会更新开始菜单快捷方式，并通知 Windows 刷新图标。勾选创建桌面快捷方式或桌面已有净书阁快捷方式时，也会更新桌面图标。

## 构建与打包

Windows x64 构建环境需有 Python 3.11+、Flutter/Dart、Rust、MSVC、Windows SDK 和 NSIS。以下命令从仓库根目录运行。打包脚本要求输出路径不存在；每个版本使用新的目录。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_windows.ps1 -Configuration release

$packages = Join-Path $PWD 'target\packages\v2.4.2'
if (Test-Path -LiteralPath $packages) { throw 'Package output already exists.' }
powershell -NoProfile -ExecutionPolicy Bypass -File tool\package_windows.ps1 -Version 2.4.2 -OutputDirectory $packages
python -B tool\verify_portable.py $packages

$installerDir = Join-Path $PWD 'target\installers\v2.4.2'
if (Test-Path -LiteralPath $installerDir) { throw 'Installer output already exists.' }
New-Item -ItemType Directory -Path $installerDir | Out-Null
python -B tool\package_nsis.py $packages --output $installerDir\jingshuge-2.4.2-windows-x64-setup-with-cli.exe
```

`build_windows.ps1` 会构建 Rust engine、CLI 与 Flutter 桌面端，复制引擎 DLL（boko 0.6.0 已编入其中，没有独立转换程序），并运行真实桥接冒烟测试。`package_windows.ps1` 生成一个合并版便携 ZIP，收集依赖许可并写文件清单，同时把 `docs/CLI.md` 与 `docs/AI_GUIDE.md` 复制到包内 `docs/`（`verify_portable.py` 把两者列为必需文件，并核对 `开始阅读.md` 与别名脚本）。`package_nsis.py` 从已校验包生成安装器和同名 JSON 清单。Android release APK 的构建见 [Android 版本与分发](../apps/android/docs/DISTRIBUTION.md)。

## 发布到 GitHub Releases

**桌面端与 Android 合并在同一个 Release 发布**：以桌面版本为标签（`v2.4.2`），同页放 Windows 安装程序、免安装包、安装清单、Android APK、合并的 `SHA256SUMS.txt` 与合并的 `RELEASE_NOTES_2.4.2.md`（同时写 Windows 与 Android 更新内容）。不再单独创建 Android-only Release。生成 `SHA256SUMS.txt` 时使用 ASCII 文件名，覆盖安装器、ZIP、安装清单与 Android APK（Android 版本见仓库根目录 `android-version.json`）：

```powershell
$version = '2.4.2'
$androidVersion = '1.6.2'
$assets = Join-Path $PWD "target\release-assets\v$version"
if (Test-Path -LiteralPath $assets) { throw 'Release asset directory already exists.' }
New-Item -ItemType Directory -Path $assets | Out-Null
Copy-Item "target\installers\v$version\jingshuge-$version-windows-x64-setup-with-cli.exe" $assets
Copy-Item "target\packages\v$version\jingshuge-$version-windows-x64-portable-with-cli.zip" $assets
Copy-Item "target\installers\v$version\jingshuge-$version-windows-x64-setup-with-cli.json" $assets
Copy-Item "jingshuge-android-$androidVersion.apk" $assets
Copy-Item "RELEASE_NOTES_$version.md" $assets
$names = @(
  "jingshuge-$version-windows-x64-setup-with-cli.exe",
  "jingshuge-$version-windows-x64-portable-with-cli.zip",
  "jingshuge-$version-windows-x64-setup-with-cli.json",
  "jingshuge-android-$androidVersion.apk"
)
$lines = foreach ($name in $names) {
  $hash = (Get-FileHash (Join-Path $assets $name) -Algorithm SHA256).Hash.ToLowerInvariant()
  "$hash  $name"
}
$lines | Set-Content (Join-Path $assets 'SHA256SUMS.txt') -Encoding ascii
```

上传并发布：

```powershell
gh release create v2.4.2 --repo moxingyuan88/jingshuge `
  --title '净书阁 2.4.2（Windows 桌面版 + Android 1.6.2）' `
  --notes-file RELEASE_NOTES_2.4.2.md `
  "target/release-assets/v2.4.2/jingshuge-2.4.2-windows-x64-setup-with-cli.exe#净书阁 2.4.2 图形与命令行版安装程序" `
  "target/release-assets/v2.4.2/jingshuge-2.4.2-windows-x64-portable-with-cli.zip#净书阁 2.4.2 图形与命令行版免安装包" `
  "target/release-assets/v2.4.2/jingshuge-2.4.2-windows-x64-setup-with-cli.json#净书阁 2.4.2 图形与命令行版安装清单" `
  "target/release-assets/v2.4.2/jingshuge-android-1.6.2.apk#净书阁 Android 1.6.2 安装包" `
  "target/release-assets/v2.4.2/SHA256SUMS.txt#净书阁 2.4.2 文件校验和" `
  "target/release-assets/v2.4.2/RELEASE_NOTES_2.4.2.md#净书阁 2.4.2 发布说明"
python -B tool\verify_release.py --repo moxingyuan88/jingshuge --tag v2.4.2
```

`verify_release.py` 会读取 `android-version.json`、`apps/android/pubspec.yaml` 与 `apps/android/release-signing.json`，按六个附件核对名称、中文显示名、合并校验和、安装清单、发布说明（说明中需同时出现 `净书阁 2.4.2` 与 `Android 1.6.2`）、APK 内部元数据（版本、versionCode、ABI、权限、备份策略、内置许可、证书指纹），并读取发布标签指向的源码树确认 `version.json`/`android-version.json` 与发布一致且标签位于 `main`，全部通过返回 `"ok": true`。网络超时、不可达与 GitHub API 错误分别返回 `network_timeout`、`network_unreachable`、`github_api_error`（临时性失败会自动重试）。

## 安装器行为

- 默认安装到 `%LOCALAPPDATA%\Programs\jingshuge`，识别到旧版安装时预填原目录。安装器检查 64 位系统，并清理旧版 `JingShuGe-*` 卸载项。
- 安装时把命令行目录加入当前用户 PATH，并注册 App Paths；卸载时撤回。安装脚本会记录本次是否真的追加过 PATH 目录（`HKCU\Software\JingShuGe\CliSetup`），卸载只撤销自己追加的项，且仅当 App Paths 注册值精确等于当前 `jingshuge-cli.exe` 时才删除。便携包内 `txt2epub.cmd` 是 CLI 别名，`verify_portable.py` 会核对它确实转发到 `jingshuge-cli.exe`。
- 若桌面程序正在运行，安装器可请求程序保存工作流并退出；升级完成后会重新打开并恢复。静默安装不自动启动 GUI。会话文件保存在本机 `%APPDATA%\JingShuGe\`，不进入发布包。
- 免安装版解压后运行 `jingshuge.exe`。CLI 请在 PowerShell 运行 `.\jingshuge-cli.exe --help`；不要双击 CLI。

## 校验与升级

```powershell
python -B -m unittest tool.test_package_nsis tool.test_verify_portable tool.test_verify_release tool.test_verify_apk -v
python -B tool\verify_portable.py target\packages\v2.4.2
```

安装器可通过临时目录做静默安装、版本检查和卸载；验收时使用唯一临时目录，不要指向已有用户安装。Windows 应用列表和开始菜单显示“净书阁”。从旧版升级会识别已安装目录；未监听更新停止请求的早期版本需先手动退出。
