# 安卓版本、构建与分发

Android 应用与 Windows 桌面端共享仓库的 Rust 引擎，版本号独立维护；但**发布不分开**：每个 GitHub Release 同时放 Windows 桌面端与 Android 的下载文件，更新说明也写在同一份发布说明里。桌面版本号（当前 2.x）不代表 Android 版本，两者各自递增并在标题、文件名与说明中注明。隐私说明见 [PRIVACY.md](PRIVACY.md)。

## 版本策略与合并发布

- Android 版本号采用语义化版本 `主版本.次版本.修订号`，与桌面版本互不关联。首个公开版本为 **1.0.0**，当前为 **1.7.5**。
- `apps/android/pubspec.yaml` 的 `version` 写成 `1.7.5+18` 的形式：
  - `+` 前是 `versionName`（如 `1.7.5`），是用户、应用信息页和发布标题里显示的版本号；
  - `+` 后是 Android 的 `versionCode`（如 `12`），只用于系统判断覆盖安装与升级，每次对外发布必须递增，不出现在应用名、标题或附件名中。
- 递增规则：问题修复、文档与小调整递增修订号（`1.0.1`）；向后兼容的新功能或分发调整递增次版本（`1.1.0`、`1.2.0`）；不兼容的大改版递增主版本（`2.0.0`）。每次发布 `versionCode` 至少加 1。
- **合并发布规则**：每个 GitHub Release 以桌面版本为标签（`v<桌面版本>`，如 `v2.1.0`），标题为 `净书阁 <桌面版本>（Windows 桌面版 + Android <安卓版本>）`，同一页同时提供 Windows 安装程序、免安装包、安装清单与 Android APK，校验和与发布说明各只有一份。不再单独创建 Android-only Release，也不再创建 `android-v*` 标签。即使某次只有 Android 改动，也随一个新的桌面版本标签一起发布（桌面端如无改动，在发布说明中注明）。
- 当前发布记录（Android 侧）：

| Android 版本 | versionCode | 所在合并 Release | 日期 | 说明 |
| --- | --- | --- | --- | --- |
| 1.7.5 | 18 | [v2.7.1](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.7.1) | 2026-12-31 | 目标阅读器预设扩充至 8 个并接入双端快速/详细模式共享选择器（支持微调提示与再点恢复）；微信读书改用不预写书内缩进，QQ阅读改用全角空格两字符缩进，新增掌阅、咪咕阅读与 Kobo 预设；排版与封面标签、界面文案细节优化。详见[合并发布说明](../../../RELEASE_NOTES_2.7.1.md) |
| 1.7.4 | 17 | [v2.7.0](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.7.0) | 2026-12-30 | 结构化清理分类与乱码异常识别清理，广告、网址与站点、重复水印、分隔线、乱码异常默认清理；导出前检查清单与两阶段确认面板；文件页目录与结构原位展开；目标阅读器文字预览与导出段落一致。详见[已归档的合并发布说明](../../../release-notes/RELEASE_NOTES_2.7.0.md) |
| 1.7.3 | 16 | [v2.6.0](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.6.0) | 2026-12-29 | 清理复核主页直接处理与状态折叠、全书/本类跨页批量与撤销、问题导航、按段落修改正文；修复无名多卷目录分组；命令行超大章与 NUL 统计修正。详见[合并发布说明](../../../release-notes/RELEASE_NOTES_2.6.0.md) |
| 1.0.0 | 2 | `v2.0.9` | 2026-12-21 | 首个公开版，基于 `0.1.0+1` 预览版基线构建；桌面同款图标、自适应与单色主题图标、浅深色启动图、分发与隐私说明（提交 `c909aea`） |
| 1.1.0 | 3 | `v2.0.9` | 2026-12-21 | 设置页新增“版本与更新”检查更新与“关于与致谢”；正式版声明网络权限仅用于读取 `android-version.json`（提交 `3032022`） |
| 1.2.0 | 4 | `v2.0.9` | 2026-12-21 | 安装包只打包 `arm64-v8a` 真机库，体积由约 45 MB 降到约 21 MB；不再包含 `x86_64` 模拟器库，功能不变（提交 `993a6ca`） |
| 1.3.0 | 5 | `v2.1.0` | 2026-12-21 | 新增 AZW3 与 KFX 导出，与桌面端共用编入引擎的 boko 0.6.0；保存面板按格式传 MIME；“关于与致谢”新增 boko 条目 |
| 1.3.1 | 6 | `v2.1.2` | 2026-12-21 | 关闭系统自动备份与设备迁移；APK 内置 GPL 许可、NOTICE、第三方与 Android 组件声明并可在“关于与致谢”离线查看；自动检查更新失败不再记时间；相邻接句本地拒绝；存储覆盖写直接替换 |
| 1.3.2 | 7 | `v2.1.2` | 2026-12-22 | 首页章节结构预览与完整目录按原文标题行显示（含“第N章”），同步共享引擎的原文标题字段 |
| 1.4.0 | 8 | `v2.2.0` | 2026-12-23 | 修好合并模式下正文挤成一坨、微信读书与 Readest 排版异常；排版新增“书内缩进”；字数千位显示、界面圆体、目标阅读器胶囊单选、卷名自动识别与模式切换淡入；导出成功后清空工位，正常重开不恢复旧会话；六款封面模板重绘 |
| 1.5.0 | 9 | `v2.3.0` | 2026-12-23 | 导入 EPUB 默认保留原封面、插图原位、原多级目录与富样式、脚注和内部链接，DOCX 保留支持的插图与富结构；排版新增“保留原书 CSS 样式”开关（仅 EPUB） |
| 1.5.0 | 9 | `v2.3.1` | 2026-12-23 | 随 Windows 2.3.1 合并发布；Android 端无功能改动（仍为 1.5.0+9），已安装 1.5.0 的设备不会收到升级提示 |
| 1.6.0 | 10 | [v2.4.0](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.4.0) | 2026-12-23 | 简单模式选书与保存布局、宣纸导入动效、四套主题和设置页、模式切换与底栏动效、「墨山」图标和 Android 12+ 启动图。详见[已归档的合并发布说明](../../../release-notes/RELEASE_NOTES_2.4.0.md) |
| 1.6.1 | 11 | [v2.4.1](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.4.1) | 2026-12-24 | 简单模式导入时墨迹从选书触点晕开，只显示固定题字和「净书阁」朱印，不再从书稿或简介摘句。详见[已归档的合并发布说明](../../../release-notes/RELEASE_NOTES_2.4.1.md) |
| 1.7.0 | 13 | [v2.5.0](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.5.0) | 2026-12-24 | 简单模式更名快速模式；导入页收起底栏并在墨迹导入动画后浮现；主题深浅切换平滑过渡；共享滑块文字过渡优化；修复分享默认文件名与导入边界。详见[合并发布说明](../../../release-notes/RELEASE_NOTES_2.5.0.md) |
| 1.7.1 | 14 | [v2.5.1](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.5.1) | 2026-12-25 | 设置页深浅色选择改为小书页预览卡（浅色、深色、跟随系统），半明半暗分割预览一目了然，与桌面端共用同一组件、和主题色卡风格统一。详见[已归档的合并发布说明](../../../release-notes/RELEASE_NOTES_2.5.1.md) |
| 1.7.2 | 15 | [v2.5.2](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.5.2) | 2026-12-25 | 阅读器预设回切通用固定收敛；书籍页统一圆角模块框并去除重复书名摘要；排版卡调整顺序并精简副标题；单选按钮与封面/字号选择器统一；长目录折叠。详见[合并发布说明](../../../release-notes/RELEASE_NOTES_2.5.2.md) |
| 1.6.2 | 12 | [v2.4.2](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.4.2) | 2026-12-24 | 可从其他应用分享单本 TXT、EPUB 或 DOCX；顶栏胶囊支持拖动切换模式；明暗默认跟随系统，可手动指定；调整详细模式布局，兼容 EPUB 内同名同内容的文件。详见[合并发布说明](../../../RELEASE_NOTES_2.4.2.md) |

> 2026-12-21 当天曾把 1.0.0、1.1.0、1.2.0 作为独立安卓 Release 发布；同日整理为与桌面端合并发布，三个独立 Release 与 `android-v*` 标签已撤下，内容并入 `v2.0.9` 发布页，对应提交保留在 `main` 历史中。

## 发布附件（同一个 Release）

每次发布使用 ASCII 文件名并附中文显示名，上传到 GitHub Release（`https://github.com/moxingyuan88/jingshuge/releases`）：

| 附件 | 说明 |
| --- | --- |
| `jingshuge-<桌面版本>-windows-x64-setup-with-cli.exe` | Windows 安装程序（图形界面 + 命令行） |
| `jingshuge-<桌面版本>-windows-x64-portable-with-cli.zip` | Windows 免安装版（图形界面 + 命令行） |
| `jingshuge-<桌面版本>-windows-x64-setup-with-cli.json` | Windows 安装清单 |
| `jingshuge-android-<安卓版本>.apk` | Android APK（显示名 `净书阁 Android <安卓版本> 安装包`）；自 1.2.0 起只含 `arm64-v8a` 原生库 |
| `SHA256SUMS.txt` | 覆盖上面四个二进制文件的 SHA-256 校验值 |
| `RELEASE_NOTES_<桌面版本>.md` | 两端合并的发布说明（同时包含 Windows 与 Android 更新内容） |

## 系统要求与签名

- 最低 Android 7.0（API 24）。自 1.2.0 起只支持 `arm64-v8a` 真机，不包含 32 位 `armeabi-v7a` 与 `x86_64` 模拟器库，也不提供模拟器安装包。
- 自 1.1.0 起，正式版仅为手动与每周自动检查更新申请 `android.permission.INTERNET`：读取仓库根目录的 `android-version.json`（GitHub raw，失败时尝试 jsDelivr 镜像），请求不携带账号、设备标识、书稿或使用数据；不申请存储、位置、相机权限。
- 项目不做代码签名，`release` 包使用调试签名。首次安装需在系统设置中允许当前应用（浏览器、文件管理器等）安装未知应用；应用商店上架暂不考虑，只通过 GitHub Release 分发 APK。
- 同签名的后续版本可直接覆盖安装并保留应用数据（书稿副本、会话、设置）。发布机必须保留原有 `debug.keystore`。若提示签名冲突，请停止安装并核实证书，不要卸载旧版或清除数据。
- 证书 SHA-256 指纹固定在 `apps/android/release-signing.json`（`a9798966…15d52a`），`tool/verify_release.py` 下载 APK 后会核对版本、versionCode、ABI、权限、备份策略、内置许可与证书指纹。CI 构建的 APK 使用 CI 运行器自己的调试密钥，仅作构建验证与构建产物留存，不作为正式发布附件。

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

产物位于 `build\app\outputs\flutter-apk\app-release.apk`，包名 `com.jingshuge.app`，只含 `arm64-v8a` 原生库。发布前把它重命名为 `jingshuge-android-<安卓版本>.apk`，与其他附件一起生成一份合并的校验值（见 [Windows 安装包与打包说明](../../../docs/WINDOWS_INSTALLERS.md)）：

```powershell
python -B tool\verify_apk.py jingshuge-android-1.7.5.apk --expect-version 1.7.5 --expect-code 18 --expect-cert (Get-Content apps\android\release-signing.json -Raw | ConvertFrom-Json).certificate_sha256
Get-FileHash -Algorithm SHA256 -LiteralPath 'jingshuge-android-1.7.5.apk'
# SHA256SUMS.txt 用 LF 行尾，每行格式：<小写十六进制哈希>  jingshuge-android-1.7.5.apk
```

`verify_apk.py` 只用 Python 标准库，核对包名、versionName/versionCode、minSdk、权限集合、`allowBackup`/`fullBackupContent`/`dataExtractionRules`、仅 `arm64-v8a` 的原生库、`<queries>` 中用于打开导出文件的 `VIEW` MIME 声明、内置 `assets/licenses/` 许可（须为 LF 且与仓库根目录对应文件字节一致）与 `NOTICES.Z`、APK Signature Scheme v2/v3 证书指纹。CI 的 `android_release` 任务在临时 GitHub Runner 上构建，使用的是当次任务临时生成的 debug 密钥（证书指纹每次不同），所以 CI 这一步只校验签名存在与 APK 元数据而传 `--allow-any-cert`；`--allow-any-cert` 仅限这一场景，发布验收禁止使用。发布固定证书指纹的权威校验在 `verify_release.py`（读取 `apps/android/release-signing.json`，且版本号/指纹缺失时直接失败），发布后必须执行 `verify_release.py` 并在 GitHub Actions 手动运行 `Verify published release` 工作流复核线上附件。

核对 APK 的版本、权限与原生库（Android SDK 的 `build-tools` 与 `adb`）：

```powershell
adb install -r jingshuge-android-1.7.5.apk
adb shell dumpsys package com.jingshuge.app | Select-String 'versionName|versionCode'
aapt2 dump permissions jingshuge-android-1.7.5.apk
aapt2 dump badging jingshuge-android-1.7.5.apk | Select-String 'native-code'
```

`native-code` 应只列出 `arm64-v8a`。`release` 包只应声明 `android.permission.INTERNET`（仅用于检查更新）与 AndroidX 自动生成的 `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`，不应出现其他权限。`debug` 与 `profile` 清单里的 `INTERNET` 供 Flutter 调试连接使用，与正式版用途无关。

## 发布流程

1. 更新 `apps/android/pubspec.yaml` 的版本号与 `versionCode`、`apps/android/lib/core/update/update_check.dart` 的 `kAndroidAppVersion`、仓库根目录 `android-version.json`（`version` 为安卓版本，`url` 与 `version.json` 相同，指向新的合并 Release）、`CHANGELOG.md`、`README.md` 与合并后的 `RELEASE_NOTES_<桌面版本>.md`；运行 `flutter analyze --no-pub`、`flutter test --no-pub` 和 `python -B tool\check_consistency.py`、`python -B tool\check_doc_facts.py`、`python -B tool\check_repository_hygiene.py`。`check_consistency.py` 会校验 `pubspec.yaml`、`kAndroidAppVersion`、`android-version.json` 与 `CHANGELOG.md` 中的安卓版本一致，并要求 `android-version.json` 与 `version.json` 的发布地址相同。
2. 提交改动并推送 `main`，从该提交构建 Android release APK 并整理附件（Windows 安装程序、免安装包、安装清单、Android APK、合并的 `SHA256SUMS.txt` 与 `RELEASE_NOTES_<桌面版本>.md`）；用 `python -B tool\verify_apk.py <apk> --expect-version <安卓版本> --expect-code <versionCode> --expect-cert <固定指纹>` 核对 APK。
3. 打附注标签并推送：`git tag -a v2.7.1 -m "净书阁 2.7.1"`，`git push origin main v2.7.1`（新版本替换为对应的桌面版本号）。标签必须指向与发布附件对应的提交；`verify_release.py` 会读取标签树中的 `version.json` 与 `android-version.json`，并确认该提交位于 `main` 历史中。
4. 创建合并 Release 并上传六个附件（`--latest` 保持最新发布为当前合并版本）：

```powershell
gh release create v2.7.1 --repo moxingyuan88/jingshuge `
  --title "净书阁 2.7.1（Windows 桌面版 + Android 1.7.5）" `
  --notes-file RELEASE_NOTES_2.7.1.md `
  "jingshuge-2.7.1-windows-x64-setup-with-cli.exe#净书阁 2.7.1 图形与命令行版安装程序" `
  "jingshuge-2.7.1-windows-x64-portable-with-cli.zip#净书阁 2.7.1 图形与命令行版免安装包" `
  "jingshuge-2.7.1-windows-x64-setup-with-cli.json#净书阁 2.7.1 图形与命令行版安装清单" `
  "jingshuge-android-1.7.5.apk#净书阁 Android 1.7.5 安装包" `
  "SHA256SUMS.txt#净书阁 2.7.1 文件校验和" `
  "RELEASE_NOTES_2.7.1.md#净书阁 2.7.1 发布说明"
python -B tool\verify_release.py --repo moxingyuan88/jingshuge --tag v2.7.1
```

5. `verify_release.py` 返回 `"ok": true`（读取 `android-version.json`、`apps/android/pubspec.yaml` 与 `apps/android/release-signing.json`，核对 Android APK 附件、版本与 versionCode、ABI、权限、备份策略、内置许可、证书指纹、合并校验和、发布说明，以及标签源码树与 `main` 包含关系）；再用 `gh release view` 核对附件，重新下载 APK 校验 SHA-256，并在真机确认安装、启动与版本号。

## 用户安装说明

1. 打开 [Releases](https://github.com/moxingyuan88/jingshuge/releases) 最新发布页，按平台下载：Windows 选安装程序或免安装版，Android 选 `jingshuge-android-<安卓版本>.apk`。
2. Android 系统提示时允许浏览器或文件管理器“安装未知应用”，然后打开 APK 安装；已装旧版时选择“更新”即可保留数据。1.2.0 起仅支持 `arm64-v8a` 真机。
3. 需要校验时，把下载文件与 `SHA256SUMS.txt` 放在同一目录，在 PowerShell 运行 `Get-FileHash -Algorithm SHA256 .\jingshuge-android-1.7.5.apk` 或 Linux/macOS 运行 `sha256sum -c SHA256SUMS.txt`，与清单一致后再安装。历史 v2.3.0、v2.3.1 的清单带 CRLF 行尾，`sha256sum -c` 会误报文件名不存在，这两个旧版本请用 `Get-FileHash` 比对或先去除回车符。
4. 卸载应用会同时删除应用私有目录中的书稿副本、会话与设置；已导出的 EPUB / AZW3 / KFX 保存在用户自己选择的位置，不受影响。
