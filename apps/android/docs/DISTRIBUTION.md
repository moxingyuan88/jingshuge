# 安卓版本、构建与分发

Android 应用独立于 Windows 桌面端维护版本、构建与发布，共享仓库的 Rust 引擎；桌面版本号（当前 2.x）不代表 Android 版本。本文记录版本策略、正式包构建、GitHub 分发与升级说明；隐私说明见 [PRIVACY.md](PRIVACY.md)。

## 版本策略

- 版本号采用语义化版本 `主版本.次版本.修订号`，与桌面版本互不关联。首个公开版本为 **1.0.0**。
- `apps/android/pubspec.yaml` 的 `version` 写成 `1.0.0+2` 的形式：
  - `+` 前是 `versionName`（如 `1.2.0`），是用户、应用信息页和发布标题里显示的版本号；
  - `+` 后是 Android 的 `versionCode`（如 `4`），只用于系统判断覆盖安装与升级，每次对外发布必须递增，不出现在应用名、标签、发布标题或附件名中。
- 递增规则：问题修复、文档与小调整递增修订号（`1.0.1`）；向后兼容的新功能或分发调整递增次版本（`1.1.0`、`1.2.0`）；不兼容的大改版递增主版本（`2.0.0`）。每次发布 `versionCode` 至少加 1。
- Git 标签使用 `android-v<版本号>`（如 `android-v1.2.0`），与桌面的 `v2.x.x` 标签区分；GitHub Release 标题使用 `净书阁 Android <版本号>`。
- 当前发布记录：

| 版本 | versionCode | Git 标签 | 日期 | 说明 |
| --- | --- | --- | --- | --- |
| 1.0.0 | 2 | `android-v1.0.0` | 2026-12-21 | 首个公开版，基于 `0.1.0+1` 预览版基线构建；桌面同款图标、自适应与单色主题图标、浅深色启动图、分发与隐私说明 |
| 1.1.0 | 3 | `android-v1.1.0` | 2026-12-21 | 设置页新增“版本与更新”检查更新与“关于与致谢”；正式版声明网络权限仅用于读取 `android-version.json` |
| 1.2.0 | 4 | `android-v1.2.0` | 2026-12-21 | 安装包只打包 `arm64-v8a` 真机库，体积由约 45 MB 降到约 21 MB；不再包含 `x86_64` 模拟器库，功能不变 |

## 发布附件

每次发布使用 ASCII 文件名，上传到 GitHub Release（`https://github.com/moxingyuan88/jingshuge/releases`）：

| 附件 | 说明 |
| --- | --- |
| `jingshuge-android-<版本号>.apk` | 自 1.2.0 起只含 `arm64-v8a` 原生库（真机，约 21 MB）；1.0.0 / 1.1.0 同时含 `x86_64` 模拟器库 |
| `SHA256SUMS.txt` | APK 的 SHA-256 校验值 |
| `RELEASE_NOTES_ANDROID_<版本号>.md` | 面向用户的发布说明 |

## 系统要求与签名

- 最低 Android 7.0（API 24）。自 1.2.0 起只支持 `arm64-v8a` 真机，不再包含 32 位 `armeabi-v7a` 与 `x86_64` 模拟器库（1.1.0 及更早版本同时含 `x86_64`，可用于模拟器）。
- 自 1.1.0 起，正式版只声明 `android.permission.INTERNET`，仅用于设置页的“检查更新”：读取仓库根目录的 `android-version.json`（GitHub raw，失败时尝试 jsDelivr 镜像），请求不携带账号、设备标识、书稿或使用数据；不声明存储、位置、相机等其他权限。
- 项目不做代码签名（见需求清单 RQ-002），`release` 包使用调试签名。首次安装需在系统设置中允许当前应用（浏览器、文件管理器等）安装未知应用；应用商店上架暂不考虑，只通过 GitHub Release 分发 APK。
- 同签名的后续版本可直接覆盖安装并保留应用数据（书稿副本、会话、设置）；从早期预览版 `0.1.0+1` 或 1.0.0 / 1.1.0 也可直接覆盖升级。

## 构建正式 APK

`release` 包（AOT）用于真机验收手感与流畅度。中文路径下 AOT 快照器会因路径编码失败，需要把 `apps/android`、`packages/cover_art`、`packages/reader_profile` 按原相对位置复制到纯 ASCII 路径（例如 `C:\jsh_android_build\`）。构建前确认 `lib/src/rust/` 绑定与 `android/app/src/main/jniLibs/` 原生库已按 `README.md` 同步并校验。

```powershell
# 在仓库的 apps/android 目录：先跑静态分析与测试
flutter analyze --no-pub
flutter test --no-pub

# 复制到纯 ASCII 路径后构建（三个目录保持相对位置）
Set-Location -LiteralPath 'C:\jsh_android_build\apps\android'
flutter pub get
flutter build apk --release --target-platform android-arm64
```

产物位于 `build\app\outputs\flutter-apk\app-release.apk`，包名 `com.jingshuge.app`，只含 `arm64-v8a` 原生库（约 21 MB）。发布前把它重命名为 `jingshuge-android-<版本号>.apk`，在 PowerShell 生成校验值：

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath 'jingshuge-android-1.2.0.apk'
# SHA256SUMS.txt 每行格式：<小写十六进制哈希>  jingshuge-android-1.2.0.apk
```

核对 APK 的版本、权限与原生库（Android SDK 的 `build-tools` 与 `adb`）：

```powershell
adb install -r jingshuge-android-1.2.0.apk
adb shell dumpsys package com.jingshuge.app | Select-String 'versionName|versionCode'
aapt2 dump permissions jingshuge-android-1.2.0.apk
aapt2 dump badging jingshuge-android-1.2.0.apk | Select-String 'native-code'
```

`native-code` 应只列出 `arm64-v8a`。`release` 包只应声明 `android.permission.INTERNET`（仅用于检查更新）与 AndroidX 自动生成的 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`，不应出现其他权限。`debug` 与 `profile` 清单里的 `INTERNET` 供 Flutter 调试连接使用，与正式版用途无关。

## 发布流程

1. 更新 `apps/android/pubspec.yaml` 的版本号与 `versionCode`、`apps/android/lib/core/update/update_check.dart` 的 `kAndroidAppVersion`、仓库根目录 `android-version.json`（`version` 与 `url` 指向新标签）、`CHANGELOG.md`、`apps/android/README.md` 与发布说明，运行 `flutter analyze --no-pub`、`flutter test --no-pub` 和 `python -B tool\check_consistency.py`、`python -B tool\check_doc_facts.py`、`python -B tool\check_repository_hygiene.py`。`check_consistency.py` 会校验 `pubspec.yaml`、`kAndroidAppVersion`、`android-version.json` 与 `CHANGELOG.md` 中的安卓版本一致。
2. 提交改动并推送 `main`，确认没有书稿、构建产物或密钥进入提交；从该提交构建 release APK 并整理三个附件。
3. 打标签并推送：`git tag -a android-v1.2.0 -m "净书阁 Android 1.2.0"`，`git push origin main android-v1.2.0`。
4. 创建 Release 并上传三个附件（`--latest=false` 让仓库的 Latest 仍指向桌面正式版）：

```powershell
gh release create android-v1.2.0 --repo moxingyuan88/jingshuge `
  --title "净书阁 Android 1.2.0" --latest=false `
  --notes-file RELEASE_NOTES_ANDROID_1.2.0.md `
  jingshuge-android-1.2.0.apk SHA256SUMS.txt RELEASE_NOTES_ANDROID_1.2.0.md
```

5. 用 `gh release view android-v1.2.0 --repo moxingyuan88/jingshuge --json assets` 核对附件名与大小，重新下载 APK 校验 SHA-256 与本地产物一致，并在真机确认安装、启动与版本号。

## 用户安装说明

1. 在 Release 页面下载 `jingshuge-android-<版本号>.apk`（1.2.0 起适用于 `arm64-v8a` 真机；模拟器请用 1.1.0 或更早版本）。
2. 系统提示时允许浏览器或文件管理器“安装未知应用”，然后打开 APK 安装；已装旧版时选择“更新”即可保留数据。
3. 需要校验时，把 APK 与 `SHA256SUMS.txt` 放在同一目录，在 PowerShell 运行 `Get-FileHash -Algorithm SHA256 .\jingshuge-android-1.2.0.apk` 或 Linux/macOS 运行 `sha256sum -c SHA256SUMS.txt`，与清单一致后再安装。
4. 卸载应用会同时删除应用私有目录中的书稿副本、会话与设置；已导出的 EPUB 保存在用户自己选择的位置，不受影响。
