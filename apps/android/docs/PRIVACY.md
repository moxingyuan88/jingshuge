# 净书阁 Android 隐私说明

生效日期：2026-12-21　·　适用版本：1.1.0 起　·　包名：`com.jingshuge.app`

净书阁 Android 是本地离线的书稿整理工具。你的书稿与编辑内容只在本机处理，应用不收集、不上传、不分享任何个人信息或文件内容。

## 我们收集什么

不收集任何信息。应用没有账号体系，不接入广告、统计埋点、崩溃上报或第三方分析服务，也不提供云同步。

## 权限与联网

- `release` 正式版只申请网络权限（`android.permission.INTERNET`），且仅用于设置页的“检查更新”：在你点按“检查更新”或开启“每周自动检查更新”时，向本项目的版本清单 `android-version.json` 发起一次只读请求（地址为 GitHub raw，失败时尝试 jsDelivr 镜像）。请求不携带账号、设备标识、书稿或使用数据，只比较版本号，不会自动下载或安装；每周自动检查可在设置中关闭。
- 除检查更新外，应用不访问网络，不上传书稿或任何个人信息。
- 不申请存储、位置、相机、通讯录、短信或电话权限。
- 导入书稿通过系统文件选择器完成，导出通过系统保存面板完成，应用只能读取和写入你明确选择的文件。

## 书稿与数据如何处理

- 导入的书稿经解析后复制到应用私有目录（`library/`），用于后续复核、导出与升级后恢复上次工作流程；书名、书目、排版、封面、已采纳建议与手工修订保存在应用私有目录（`session/`）；导出用的中间文件放在私有目录（`exports/`），交付后立即删除。
- 清理、书目、封面、排版与 EPUB / AZW3 / KFX 导出全部由应用内置的 Rust 引擎在本机完成，不经过任何服务器。
- 导出时由你在系统保存面板选择位置，只有你确认后才会写入文件；若选择用某个阅读器打开导出结果，文件会交给你所选的应用处理，该应用对数据的处理适用其自身的隐私说明。
- 应用不参与 Android 系统的自动云备份与设备间迁移：清单中设置 `android:allowBackup="false"`、`android:fullBackupContent="false"` 与 `android:dataExtractionRules`（排除全部应用私有数据），书稿副本、会话、导出中间文件与设置不会进入 Google 账号云备份，也不会随系统迁移到新设备。
- 卸载应用会删除应用私有目录中的全部数据（系统行为）。已导出到其他位置的文件不会被删除。

## 第三方组件

应用界面基于 Flutter，文件选择使用系统组件（`file_selector`、`path_provider`），共享引擎桥接使用 `flutter_rust_bridge`，封面绘制与阅读器预设来自本仓库的共享包，AZW3/KFX 转换使用编入共享引擎的 boko 0.6.0。以上组件均不包含数据收集行为，除应用自身的检查更新外不会发起网络请求。

APK 在 `assets/licenses/` 内置本项目 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md` 与 `ANDROID_NOTICES.md`（Android 端实际使用的组件清单），可在“关于与致谢”中离线查看；Flutter 引擎、Dart SDK 与全部 pub 依赖的完整许可文本由 Flutter 自动汇总在 APK 的 `assets/flutter_assets/NOTICES.Z`。仓库侧的对应文件为根目录 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md`、`apps/android/assets/licenses/ANDROID_NOTICES.md` 与 `apps/android/pubspec.lock`。

## 开源与反馈

- 源码：<https://github.com/moxingyuan88/jingshuge>（`apps/android/` 目录）
- 问题反馈：<https://github.com/moxingyuan88/jingshuge/issues>
- 许可证：GNU GPL-3.0-or-later

反馈时请勿粘贴真实书稿内容、书名或作者信息；排查问题请使用合成样书。
