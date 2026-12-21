# 净书阁 2.1.1 发布说明（Windows 桌面版 2.1.1 + Android 1.3.1）

本次发布在同一个页面提供 Windows 桌面端与 Android 应用。Windows 桌面端为 2.1.1，Android 为 1.3.1，两端版本号独立维护，更新内容写在同一份说明里。本版主要修复上一轮 AI 审查报告（针对 2.0.9 + Android 1.2.0）列出的问题，并改进 TXT 分章对粘连长标题与特殊章的识别。

## Windows 桌面端、命令行与引擎 2.1.1

- **分章改进**：`第N章` 后无空格、标题较长且含逗号或句末标点的章节（如“第12章某标题，某副标题加长版！”）现在会在编号承接上一章时被识别为章首，不再并入上一章；正文里以“第X章”开头的普通句子仍不会误拆。单字“序”“跋”只有在独立成行或后接空白/冒号时才算特殊章，避免正文“序来?”之类的句子被误判成章；特殊章标题不再接受英文问号、感叹号等标点。
- **卸载更保守**：`ai-setup` 安装时记录本次是否真的向用户 PATH 追加过目录，卸载时只撤销自己追加的项；App Paths 仅在注册值精确等于当前 `jingshuge-cli.exe` 时删除，不再按目录前缀匹配。
- **安装器**：安装与卸载都检查 `ai-setup` 的退出码，失败时只记录提示、不阻断流程。
- **能力清单**：`jingshuge capabilities --json` 的 `aliases` 改为实际可用的 `jingshuge-cli` 与 `txt2epub`。
- **封面预览**：封面预览阴影改为跟随当前主题的阴影色，不再固定为纯黑。
- **便携包校验**：`verify_portable.py` 除检查 `txt2epub.cmd` 存在外，还核对其内容确实转发到同目录的 `jingshuge-cli.exe`。
- 其余功能与 2.1.0 一致。

## Android 1.3.1

- **隐私与备份**：清单设置 `android:allowBackup="false"`、`android:fullBackupContent="false"` 与 `dataExtractionRules`（排除全部应用私有数据），书稿副本、会话、导出中间文件与设置不再进入系统云备份或设备迁移；隐私说明同步更新。
- **许可合规**：APK 在 `assets/licenses/` 内置 GPL-3.0 全文、`NOTICE`、`THIRD_PARTY_NOTICES.md` 与 `ANDROID_NOTICES.md`；“关于与致谢”新增离线查看入口，不联网也能读到许可与声明。仓库根 `NOTICE` 与 `THIRD_PARTY_NOTICES.md` 补充 Android 端组件清单。
- **自动检查更新**：只有拿到确定结果才写入检查时间，离线或超时不再把下一次自动检查推迟七天；新增失败路径回归测试。
- **相邻接句**：手工修订中上一行已接句时，下一行再改行或再接句都会在本地拒绝，不再等到导出才由引擎报错。
- **存储更稳**：会话、书稿副本与设置文件的覆盖写改为直接替换，不再先删后改名，避免短暂缺失窗口。
- **版本升至 1.3.1（versionCode 6）**，书稿副本、会话与设置可直接覆盖升级保留；仍只打包 `arm64-v8a`，APK 约 25 MB。

## 发布工程

- 新增 `tool/verify_apk.py`：仅用标准库静态解析 APK 的二进制清单、ABI、权限、备份策略、许可资产与签名证书指纹；`tool/verify_release.py` 现会下载 APK 核对版本、版本号、证书与内部元数据，并校验发布标签指向的源码树确实包含本次发布的 `version.json` 与 `android-version.json`。
- `verify_release.py` 区分网络超时、不可达与 GitHub API 错误，并对临时性失败自动重试；历史标签 `v2.0.9` 已重新指向包含 Android 1.2.0 源码的提交，修正源码对应关系。
- CI 的 Android 任务新增 `flutter test --no-pub`，并新增 `android_release` 任务在 Linux 上构建共享 Rust 引擎与 release APK、校验 APK 元数据后上传构建产物。
- 发布机需保留 `~/.android/debug.keystore`；证书 SHA-256 指纹固定在 `apps/android/release-signing.json`，丢失该密钥库后新包无法覆盖安装旧版。

## 下载文件

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `jingshuge-2.1.1-windows-x64-setup-with-cli.exe` | Windows | 安装程序（图形界面 + 命令行） |
| `jingshuge-2.1.1-windows-x64-portable-with-cli.zip` | Windows | 免安装版（图形界面 + 命令行） |
| `jingshuge-2.1.1-windows-x64-setup-with-cli.json` | Windows | 安装清单 |
| `jingshuge-android-1.3.1.apk` | Android 7.0+ arm64-v8a | 约 25 MB，导出 EPUB / AZW3 / KFX |
| `SHA256SUMS.txt` | 通用 | 以上文件的 SHA-256 校验值 |
| `RELEASE_NOTES_2.1.1.md` | 通用 | 本发布说明 |

## 安装提示

- Windows 安装包与免安装包未做代码签名，SmartScreen 会提示未知发布者。
- Android 包使用调试签名，首次安装需允许浏览器或文件管理器“安装未知应用”；同签名的后续版本可直接覆盖安装并保留书稿副本、会话与设置。
- Android 端只支持 `arm64-v8a` 真机，不提供模拟器 `x86_64` 安装包。

## 验证

- Rust workspace 测试、格式检查、Clippy、Python 工具测试、Node 测试通过。
- 桌面与 Android 静态分析通过；Android Flutter 测试覆盖相邻接句、自动检查失败不记时间、覆盖写不残留临时文件、离线许可文档与导出格式。
- 合成书稿的粘连长标题分章测试覆盖：长逗号标题在编号连续时拆章、短句与不连续编号不拆章、正文“序来?”不再误判。
- 发布附件校验值见 `SHA256SUMS.txt`；Android 端隐私说明见仓库 `apps/android/docs/PRIVACY.md`。
