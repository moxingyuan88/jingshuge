# 净书阁 2.1.2 发布说明（Windows 桌面版 2.1.2 + Android 1.3.2）

本次发布在同一个页面提供 Windows 桌面端与 Android 应用。Windows 桌面端为 2.1.2，Android 为 1.3.2，两端版本号独立维护，更新内容写在同一份说明里。本版把章节结构（目录）的标题显示改为与原文一致：直接显示完整原文标题行（如“第12章 示例标题，示例副标题！”），并支持按“第12章”这样的写法查找章节；共享引擎同时补充原文标题字段，Android 目录同步更新。

## Windows 桌面端、命令行与引擎 2.1.2

- **目录显示原文标题**：桌面“章节结构”不再把标题拆成“编号 + 标题”两列，改为直接显示章节起始行的完整原文标题（含“第N章”，例如“第12章 示例标题，示例副标题！”），右侧仍显示每章字数；点击章节定位与分卷设置保持不变。
- **查找更顺手**：目录搜索框支持输入“第12章”“12章”“第12”或纯数字“12”，也能匹配带空格或标点的原文标题片段，找到后可直接设为卷首。
- **引擎字段**：`api::analyze_txt_book` 返回的 `ChapterPreview` 新增 `heading` 字段，值为章节起始行去掉首尾空白后的原文；原有 `title`、`number`、行号范围与字数口径不变，清理、复核、排版与导出行为不变。
- 其余功能与 2.1.1 一致。

## Android 1.3.2

- **目录显示原文标题**：首页“章节结构”预览与完整目录页按原文标题行显示章节（含“第N章”），与桌面端一致；共享引擎新增的 `heading` 字段同步到 Android 绑定。
- **版本升至 1.3.2（versionCode 7）**，书稿副本、会话与设置可直接覆盖升级保留；仍只打包 `arm64-v8a`，APK 约 25 MB。
- 其余功能与 1.3.1 一致。

## 下载文件

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `jingshuge-2.1.2-windows-x64-setup-with-cli.exe` | Windows | 安装程序（图形界面 + 命令行） |
| `jingshuge-2.1.2-windows-x64-portable-with-cli.zip` | Windows | 免安装版（图形界面 + 命令行） |
| `jingshuge-2.1.2-windows-x64-setup-with-cli.json` | Windows | 安装清单 |
| `jingshuge-android-1.3.2.apk` | Android 7.0+ arm64-v8a | 约 25 MB，导出 EPUB / AZW3 / KFX |
| `SHA256SUMS.txt` | 通用 | 以上文件的 SHA-256 校验值 |
| `RELEASE_NOTES_2.1.2.md` | 通用 | 本发布说明 |

## 安装提示

- Windows 安装包与免安装包未做代码签名，SmartScreen 会提示未知发布者。
- Android 包使用调试签名，首次安装需允许浏览器或文件管理器“安装未知应用”；同签名的后续版本可直接覆盖安装并保留书稿副本、会话与设置。
- Android 端只支持 `arm64-v8a` 真机，不提供模拟器 `x86_64` 安装包。

## 验证

- Rust workspace 测试、格式检查、Clippy、Python 工具测试、Node 测试通过。
- 桌面与 Android 静态分析通过；桌面 125 项 Flutter 测试、Android 85 项 Flutter 测试通过。
- 合成书稿测试覆盖：目录按原文标题行显示、按“第N章”前缀查找并设为卷首、引擎 `heading` 字段与原文行一致、桌面与 Android 映射保留该字段。
- 发布附件校验值见 `SHA256SUMS.txt`；Android 端隐私说明见仓库 `apps/android/docs/PRIVACY.md`。
