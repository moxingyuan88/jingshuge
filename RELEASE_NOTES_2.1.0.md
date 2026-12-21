# 净书阁 2.1.0 发布说明（Windows 桌面版 2.1.0 + Android 1.3.0）

本次发布在同一个页面提供 Windows 桌面端与 Android 应用。Windows 桌面端为 2.1.0，Android 为 1.3.0，两端版本号独立维护，更新内容写在同一份说明里。

## Windows 桌面端 2.1.0

- AZW3/KFX 转换改用编入引擎的 boko 0.6.0 库，不再需要同目录的 `boko.exe`：转换在引擎内完成，安装包与免安装包里都没有独立转换程序，也不会再因为组件缺失或哈希不符而失败。
- 桌面端与 Android 现在共用同一套转换代码，后续只需维护这一条调用路径；`JINGSHUGE_BOKO` 环境变量与组件路径搜索一并移除。
- 输出仍限制 512 MiB 并校验 `BOOKMOBI` / `CONT` 容器签名；转换失败给出固定的中文提示。boko 的导出是同步调用，进度只在开始前回报一次，转换期间无法中途取消。
- 桌面“导出”页与“关于”页文案改为“内置 boko 组件”；boko 的许可、官方源码归档与依赖许可仍随包放在 `licenses/boko`。
- 其余界面与 2.0.9 一致。

## Android 1.3.0

- 新增 AZW3 与 KFX 导出：导出页可在 EPUB、AZW3、KFX 之间切换，保存面板按格式传入 MIME，保存后交给能打开该格式的应用。
- AZW3/KFX 由与桌面端相同的引擎内 boko 0.6.0 转换，均为未加密文件；“关于与致谢”新增 boko 0.6.0 条目，并移除“Android 不支持 AZW3/KFX”的说明。
- 版本升至 1.3.0（versionCode 5），书稿副本、会话与设置可直接覆盖升级保留。
- 仍只打包 `arm64-v8a` 真机原生库，APK 约 22 MB；不提供 TXT 导出与字体嵌入。

## 下载文件

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `jingshuge-2.1.0-windows-x64-setup-with-cli.exe` | Windows | 安装程序（图形界面 + 命令行） |
| `jingshuge-2.1.0-windows-x64-portable-with-cli.zip` | Windows | 免安装版（图形界面 + 命令行） |
| `jingshuge-2.1.0-windows-x64-setup-with-cli.json` | Windows | 安装清单 |
| `jingshuge-android-1.3.0.apk` | Android 7.0+ arm64-v8a | 约 22 MB，导出 EPUB / AZW3 / KFX |
| `SHA256SUMS.txt` | 通用 | 以上文件的 SHA-256 校验值 |
| `RELEASE_NOTES_2.1.0.md` | 通用 | 本发布说明 |

## 安装提示

- Windows 安装包与免安装包未做代码签名，SmartScreen 会提示未知发布者。
- Android 包使用调试签名，首次安装需允许浏览器或文件管理器“安装未知应用”；同签名的后续版本可直接覆盖安装并保留书稿副本、会话与设置。
- Android 端只支持 `arm64-v8a` 真机，不提供模拟器 `x86_64` 安装包。

## 验证

- Rust workspace 测试、格式检查、Clippy、Python 工具测试、Node 测试通过。
- 桌面与 Android 静态分析通过；Android Flutter 测试包含导出格式选择与保存面板 MIME 传递。
- 合成书稿的 AZW3/KFX 测试改为在引擎内回读 KFX 目录（9 项，含卷前、卷与章两级），不再依赖外部转换程序。
- 发布附件校验值见 `SHA256SUMS.txt`；Android 端隐私说明见仓库 `apps/android/docs/PRIVACY.md`。
