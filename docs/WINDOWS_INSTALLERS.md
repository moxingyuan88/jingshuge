# Windows 安装包与免安装版（当前版本 2.6.0）

## 当前正式版

v2.6.0 提供图形界面与命令行合并版 NSIS 安装程序及免安装 ZIP，并与 Android 1.7.3 合并在同一个发布页：[GitHub Releases v2.6.0](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.6.0)。桌面与 Android 的下载、校验和与更新说明都在这一页；历史版本保留在各自 Release（v2.0.8 及更早只含 Windows 附件）。GitHub 附件使用 ASCII 文件名，并通过 label 显示中文名称。安装器与便携包未代码签名。

| 产物 | 文件名 |
| --- | --- |
| 安装程序 | `jingshuge-2.6.0-windows-x64-setup-with-cli.exe` |
| 免安装包 | `jingshuge-2.6.0-windows-x64-portable-with-cli.zip` |
| 安装清单 | `jingshuge-2.6.0-windows-x64-setup-with-cli.json` |
| Android 安装包 | `jingshuge-android-1.7.3.apk` |
| 校验和 | `SHA256SUMS.txt`（覆盖上面四个二进制文件） |
| 发布说明 | `RELEASE_NOTES_2.6.0.md`（Windows 与 Android 合并说明） |

安装器会更新开始菜单快捷方式（使用按内容哈希命名的 `jingshuge-link-*.ico` 图标文件），并通知 Windows 刷新图标。勾选创建桌面快捷方式或桌面已有净书阁快捷方式时，也会更新桌面图标。程序 exe 与安装器统一引用 `resources/app_icon.ico`；窗口在创建及 DPI 变化时通过 `WM_SETICON` 设置大小图标并响应 `WM_GETICON`，使运行中的任务栏按钮直接使用窗口当前图标，而不是退回 exe 路径的旧 Shell 图标缓存。

## 构建与打包

Windows x64 构建环境需有 Python 3.11+、Flutter/Dart、Rust、MSVC、Windows SDK 和 NSIS。以下命令从仓库根目录运行。打包脚本要求输出路径不存在；每个版本使用新的目录。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_windows.ps1 -Configuration release

$packages = Join-Path $PWD 'target\packages\v2.6.0'
if (Test-Path -LiteralPath $packages) { throw 'Package output already exists.' }
powershell -NoProfile -ExecutionPolicy Bypass -File tool\package_windows.ps1 -Version 2.6.0 -OutputDirectory $packages
python -B tool\verify_portable.py $packages

$installerDir = Join-Path $PWD 'target\installers\v2.6.0'
if (Test-Path -LiteralPath $installerDir) { throw 'Installer output already exists.' }
New-Item -ItemType Directory -Path $installerDir | Out-Null
python -B tool\package_nsis.py $packages --output $installerDir\jingshuge-2.6.0-windows-x64-setup-with-cli.exe
```

`build_windows.ps1` 会构建 Rust engine、CLI 与 Flutter 桌面端，复制引擎 DLL（boko 0.6.0 已编入其中，没有独立转换程序），并运行真实桥接冒烟测试。`package_windows.ps1` 生成一个合并版便携 ZIP，收集依赖许可并写文件清单，同时把 `docs/CLI.md` 与 `docs/AI_GUIDE.md` 复制到包内 `docs/`（`verify_portable.py` 把两者列为必需文件，并核对 `开始阅读.md` 与别名脚本）。`package_nsis.py` 从已校验包生成安装器和同名 JSON 清单。Android release APK 的构建见 [Android 版本与分发](../apps/android/docs/DISTRIBUTION.md)。

## 发布到 GitHub Releases

**桌面端与 Android 合并在同一个 Release 发布**：以桌面版本为标签（`v2.6.0`），同页放 Windows 安装程序、免安装包、安装清单、Android APK、合并的 `SHA256SUMS.txt` 与合并的 `RELEASE_NOTES_2.6.0.md`（同时写 Windows 与 Android 更新内容）。不再单独创建 Android-only Release。生成 `SHA256SUMS.txt` 时使用 ASCII 文件名，覆盖安装器、ZIP、安装清单与 Android APK（Android 版本见仓库根目录 `android-version.json`）：

```powershell
$version = '2.6.0'
$androidVersion = '1.7.3'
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
$sumsFile = Join-Path $assets 'SHA256SUMS.txt'
[IO.File]::WriteAllText($sumsFile, (($lines -join "`n") + "`n"), [Text.Encoding]::ASCII)
```

`SHA256SUMS.txt` 必须为 LF 行尾：上面用 `[IO.File]::WriteAllText` 显式拼接换行符，不要用 `Set-Content`（Windows PowerShell 会写入 CRLF，Linux `sha256sum -c` 会把文件名末尾的回车符算进文件名而报找不到文件）。上传前可在 Git Bash 或 Linux 运行 `sha256sum -c SHA256SUMS.txt`（工作目录切到清单与四个附件所在目录）自检；`verify_release.py` 会拒绝任何含 `\r` 的清单。历史 v2.3.0、v2.3.1 发布的 `SHA256SUMS.txt` 为 CRLF，这两个旧版本在 Linux/macOS 校验时请改用 `Get-FileHash -Algorithm SHA256` 或去除回车符后再校验。

上传并发布：

```powershell
gh release create v2.6.0 --repo moxingyuan88/jingshuge `
  --title '净书阁 2.6.0（Windows 桌面版 + Android 1.7.3）' `
  --notes-file RELEASE_NOTES_2.6.0.md `
  "target/release-assets/v2.6.0/jingshuge-2.6.0-windows-x64-setup-with-cli.exe#净书阁 2.6.0 图形与命令行版安装程序" `
  "target/release-assets/v2.6.0/jingshuge-2.6.0-windows-x64-portable-with-cli.zip#净书阁 2.6.0 图形与命令行版免安装包" `
  "target/release-assets/v2.6.0/jingshuge-2.6.0-windows-x64-setup-with-cli.json#净书阁 2.6.0 图形与命令行版安装清单" `
  "target/release-assets/v2.6.0/jingshuge-android-1.7.3.apk#净书阁 Android 1.7.3 安装包" `
  "target/release-assets/v2.6.0/SHA256SUMS.txt#净书阁 2.6.0 文件校验和" `
  "target/release-assets/v2.6.0/RELEASE_NOTES_2.6.0.md#净书阁 2.6.0 发布说明"
python -B tool\verify_release.py --repo moxingyuan88/jingshuge --tag v2.6.0
```

`verify_release.py` 会读取 `android-version.json`、`apps/android/pubspec.yaml` 与 `apps/android/release-signing.json`，按六个附件核对名称、中文显示名、合并校验和（必须是 LF 且不含 `\r`）、安装清单、发布说明（说明中需同时出现 `净书阁 2.6.0` 与 `Android 1.7.3`）、APK 内部元数据（版本、versionCode、ABI、权限、备份策略、`<queries>` 导出格式 `VIEW` 声明、内置许可、证书指纹），并读取发布标签指向的源码树确认 `version.json`/`android-version.json` 与发布一致且标签位于 `main`，全部通过返回 `"ok": true`。合并发布若未能从仓库读到合法的 `versionCode` 或固定证书指纹，会直接报 `apk_verification_pin_missing` 拒绝，不会跳过校验。也可在 GitHub Actions 手动运行 `Verify published release` 工作流（输入标签）在服务端复核线上 Release 与固定证书指纹。网络超时、不可达与 GitHub API 错误分别返回 `network_timeout`、`network_unreachable`、`github_api_error`（临时性失败会自动重试）。

## 安装器行为

- 默认安装到 `%LOCALAPPDATA%\Programs\jingshuge`，识别到旧版安装时预填原目录。安装器检查 64 位系统，并清理旧版 `JingShuGe-*` 卸载项。
- 安装时通过 `jingshuge-cli.exe ai-setup` 把**专用 shim 目录** `%LOCALAPPDATA%\JingShuGe\cli` 加入当前用户 PATH，并注册 App Paths；卸载时自动执行 `ai-setup --remove` 撤回。shim 目录内含 `jingshuge-cli.cmd`、`jsg.cmd`、`txt2epub.cmd`（ANSI 编码，按完整路径调用安装目录下的 `jingshuge-cli.exe` 并透传参数），安装根目录本身不再加入 PATH，因此卸载程序等不会被暴露为全局命令。
- **升级时主动迁移旧 PATH**：每次安装运行 `ai-setup` 都会从用户 PATH 中移除旧版留下的安装根目录（来源包括当前安装目录、App Paths 原目标所在目录、上次 `CliSetup` 状态目录，完整路径不区分大小写比对），只保留 shim 目录，同时保留用户 PATH 中其他软件的条目、顺序和未展开的 `%...%` 变量（`ExpandString` 类型）。
- **卸载清理范围**：`HKCU\Software\JingShuGe\CliSetup` 记录 `PathAdded` 与 `ShimDirectory`；当 `PathAdded=1`（PATH 项确由安装脚本追加）时移除 shim 目录的 PATH 项，安装根目录的 PATH 项也会一并清理；随后删除三个 `.cmd` shim 并仅在 shim 目录为空时删除该目录（不影响用户放进该目录的其他文件）。App Paths 仅当默认注册值精确等于当前 `jingshuge-cli.exe` 完整路径时才删除。
- **旧版残留清理**：boko 0.6.0 早已编入引擎 DLL，安装器与卸载器都会额外执行 `Delete "$INSTDIR\boko.exe"`，清理早期版本遗留在安装目录的独立 `boko.exe`；安装前写入循环本身也会先 `Delete` 同名目标文件再覆盖。便携包根目录内自带的 `txt2epub.cmd` 是免安装即时别名（`%~dp0jingshuge-cli.exe`），`verify_portable.py` 会核对它确实转发到同目录 `jingshuge-cli.exe`；它与 `ai-setup` 写入 shim 目录的同名脚本互不冲突。
- 若桌面程序正在运行，安装器可请求程序保存工作流并退出；升级完成后会重新打开并恢复。静默安装不自动启动 GUI。会话文件保存在本机 `%APPDATA%\JingShuGe\`，不进入发布包。
- 免安装版解压后运行 `jingshuge.exe`。CLI 请在 PowerShell 运行 `.\jingshuge-cli.exe --help`；不要双击 CLI。

## 校验与升级

```powershell
python -B -m unittest tool.test_package_nsis tool.test_verify_portable tool.test_verify_release tool.test_verify_apk -v
python -B tool\verify_portable.py target\packages\v2.6.0
```

安装器可通过临时目录做静默安装、版本检查和卸载；验收时使用唯一临时目录，不要指向已有用户安装。Windows 应用列表和开始菜单显示“净书阁”。从旧版升级会识别已安装目录；未监听更新停止请求的早期版本需先手动退出。
