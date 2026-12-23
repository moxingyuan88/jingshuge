# 净书阁 2.3.1 发布说明（Windows 桌面版 2.3.1 + Android 1.5.0）

本次发布在同一个页面提供 Windows 桌面端与 Android 应用。Windows 桌面端（含命令行与引擎）为 2.3.1，Android 为 1.5.0（本次无 Android 功能改动），两端版本号独立维护，更新内容写在同一份说明里。本版为桌面端界面修复小版本：修复简单模式首页拖放框宽度远小于详细模式的问题，其余功能与 2.3.0 一致。

## Windows 桌面端、命令行与引擎 2.3.1

- **修复简单模式拖放框过窄**：此前简单模式首页的虚线拖放框处于松散宽度约束下，收缩成了最宽文字的自然宽度（1440 宽窗口下仅约 512px），比详细模式的拖放框小很多。现在与详细模式一致，横向铺满可用工作区（宽窗口下最大 1200px，窄窗口按边距自适应），点击与拖放区域同步变大。
- 命令行与引擎版本号同步升至 2.3.1，`jingshuge-cli capabilities --json` 的文档链接指向 `v2.3.1` 标签；CLI 与引擎功能、导入导出规则与 2.3.0 一致。
- 安装包与免安装包继续随附 `docs/CLI.md` 与 `docs/AI_GUIDE.md`。安装版命令行为 `jingshuge-cli`（别名 `txt2epub`；同目录 `jingshuge.exe` 是图形界面）。

## Android 1.5.0

- Android 端本版没有代码改动，版本保持 **1.5.0（versionCode 9）**；发布清单 `android-version.json` 的下载页地址已同步指向合并标签 `v2.3.1`，已安装 1.5.0 的设备检查更新会显示已是最新，**无需重装**。
- 本发布页仍提供与 Windows 2.3.1 同源码树构建的 `jingshuge-android-1.5.0.apk`（arm64-v8a，调试签名，约 28 MB），方便新用户在同一页面下载两端安装包；功能与 1.5.0 发布说明一致。

## 下载文件

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `jingshuge-2.3.1-windows-x64-setup-with-cli.exe` | Windows | 安装程序（图形界面 + 命令行，附命令行文档） |
| `jingshuge-2.3.1-windows-x64-portable-with-cli.zip` | Windows | 免安装版（图形界面 + 命令行，附命令行文档） |
| `jingshuge-2.3.1-windows-x64-setup-with-cli.json` | Windows | 安装清单 |
| `jingshuge-android-1.5.0.apk` | Android 7.0+ arm64-v8a | 约 28 MB，导出 EPUB / AZW3 / KFX（与 1.5.0 相同版本） |
| `SHA256SUMS.txt` | 通用 | 以上四个文件的 SHA-256 校验值 |
| `RELEASE_NOTES_2.3.1.md` | 通用 | 本发布说明 |

## 安装提示

- Windows 安装包与免安装包未做代码签名，SmartScreen 会提示未知发布者。桌面端可直接覆盖安装或解压便携版升级。
- Android 包使用调试签名，首次安装需允许浏览器或文件管理器“安装未知应用”。已安装 1.5.0 的用户本次不需要重新安装；新安装用户可用 `adb install -r jingshuge-android-1.5.0.apk` 安装并保留同签名旧版数据。
- Android 端只支持 `arm64-v8a` 真机，不提供模拟器 `x86_64` 安装包。

## 验证

- Rust workspace 测试、格式检查、Clippy（`-D warnings`）、Python 工具测试、Node 测试与仓库一致性、文档事实、仓库卫生检查通过。
- 桌面与 Android 静态分析通过；桌面与 Android 的 Flutter 测试全部通过（含新增的简单模式拖放框尺寸回归测试）。
- 发布附件通过 `tool/verify_release.py` 全量核对（六个附件名称与显示名、合并 SHA-256、安装清单、APK 元数据与签名指纹、标签源码树与 `main` 一致性），校验值见 `SHA256SUMS.txt`。
