# 净书阁 2.0.9 发布说明（Windows 桌面版 2.0.9 + Android 1.2.0）

本次发布在同一个页面提供 Windows 桌面端与 Android 应用。Windows 桌面端为 2.0.9，Android 为 1.2.0，两端版本号独立维护。

## Windows 桌面端 2.0.9

- 重绘“山河远照”“立轴画卷”“朱墙鎏金”“水墨寒江”四款封面，强化山体层次、装裱细节、朱墙光影和水墨留白；覆盖宣纸、绢金、黛青、朱砂、墨黑五套配色。
- 精调桌面浅色和深色主题。
- 保留 2.0.8 的三步界面调整与 2.0.7 的实时封面缩略预览、排版页紧凑布局。
- 安装版和免安装版均含图形界面与 CLI，安装时自动把命令行接入用户 PATH 与 App Paths，卸载时自动撤回。

## Android 1.2.0

- 首个公开版本（汇总 1.0.0 至 1.2.0）：手机主流程为“文件 / 清理 / 书籍 / 排版 / 导出”五步，清理建议、手工修订、书名与作者、书目信息、封面和排版都在模块内就地操作，完整目录与全量建议保留专页。
- 底部液态玻璃悬浮 Dock、赭石 / 松绿 / 墨蓝 / 灰紫四套主题（各含浅色与深色）、手机竖屏单栏与横屏双栏、平板横屏双栏；支持 TXT / EPUB / DOCX 导入，只导出 EPUB。
- 应用图标与桌面端一致（朱砂底“書”字），支持自适应图标、Android 13+ 单色主题图标与浅深色启动图。
- 设置页提供“版本与更新”（手动检查更新、每周自动检查，只查询版本清单，不自动下载安装）与“关于与致谢”（版本、许可、项目仓库 / NOTICE / 隐私说明 / 问题反馈链接与应用内开源许可）。
- 1.2.0 起安装包只打包 `arm64-v8a` 真机原生库（约 21 MB），不再包含 `x86_64` 模拟器库。
- 暂不提供 TXT、AZW3、KFX 导出与字体嵌入。

## 下载文件

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `jingshuge-2.0.9-windows-x64-setup-with-cli.exe` | Windows | 安装程序（图形界面 + 命令行） |
| `jingshuge-2.0.9-windows-x64-portable-with-cli.zip` | Windows | 免安装版（图形界面 + 命令行） |
| `jingshuge-2.0.9-windows-x64-setup-with-cli.json` | Windows | 安装清单 |
| `jingshuge-android-1.2.0.apk` | Android 7.0+ arm64-v8a | 约 21 MB，仅导出 EPUB |
| `SHA256SUMS.txt` | 通用 | 以上文件的 SHA-256 校验值 |
| `RELEASE_NOTES_2.0.9.md` | 通用 | 本发布说明 |

## 安装提示

- Windows 安装包与免安装包未做代码签名，SmartScreen 会提示未知发布者。
- Android 包使用调试签名，首次安装需允许浏览器或文件管理器“安装未知应用”；同签名的后续版本可直接覆盖安装并保留书稿副本、会话与设置。
- Android 端只支持 `arm64-v8a` 真机，不提供模拟器 `x86_64` 安装包。

## 验证

- Rust workspace 测试、Clippy、Python 工具测试、Node 测试通过。
- 桌面 Flutter 测试 124 项通过（5 项按环境跳过），Android Flutter 测试 81 项通过；两端静态分析通过。
- Windows Release 构建和真实 Rust 桥接冒烟测试通过；Android release APK 仅含 `arm64-v8a` 原生库，在 Redmi Note 11T Pro（Android 14）覆盖安装并启动，版本显示 1.2.0。
- 发布附件校验值见 `SHA256SUMS.txt`；Android 端隐私说明见仓库 `apps/android/docs/PRIVACY.md`。
