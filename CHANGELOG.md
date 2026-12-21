# 更新日志

## [2.1.2] - 2026-12-22（与 Android 1.3.2 合并为同一个发布）

### 引擎与桌面端

- 章节结构（目录）改为直接显示章节起始行的完整原文标题（含“第N章”），不再拆成“编号 + 标题”两列，保留每章字数与点击定位；目录搜索支持“第12章”“12章”“第12”等写法，并忽略标题中的空格差异。
- `api::analyze_txt_book` 返回的 `ChapterPreview` 新增 `heading` 字段（章节起始行去首尾空白后的原文），`title`、`number`、行号与字数口径不变；重新生成桌面与 Android 共用的桥接绑定。
- 其余功能与 2.1.1 一致。

### Android 1.3.2

- 首页章节结构预览与完整目录页按原文标题行显示章节，映射共享引擎新增的 `heading` 字段。
- 版本升至 1.3.2（versionCode 7）。

## [2.1.1] - 2026-12-21（与 Android 1.3.1 合并为同一个发布）

### 引擎与桌面端

- **分章**：`第N章` 后无空格、标题较长（15–34 字）且含逗号的章节，在编号承接上一章时由宽松候选提升为章首；正文里短句或编号不连续的“第X章……”仍留在正文。单字“序”“跋”只有独立成行或后接空白/冒号时才算特殊章，特殊章标题不再接受英文 `? ! , ; .`，避免正文以“序”开头的句子被误拆成章。
- `ai-setup` 记录安装时是否真的向 PATH 追加过目录，卸载只撤销自己追加的项；App Paths 仅在注册值精确等于当前可执行文件时删除。安装器检查 `ai-setup` 退出码，失败只提示不阻断。
- `capabilities --json` 的 `aliases` 改为 `["jingshuge-cli", "txt2epub"]`。
- 封面预览阴影改用主题阴影色，不再固定纯黑。
- `verify_portable.py` 校验 `txt2epub.cmd` 内容必须转发到同目录 `jingshuge-cli.exe`。

### Android 1.3.1

- 清单设置 `android:allowBackup="false"`、`android:fullBackupContent="false"` 与 `dataExtractionRules`，应用私有数据不参与系统云备份与设备迁移；隐私说明同步更新。
- APK 内置 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md` 与 `ANDROID_NOTICES.md`（`assets/licenses/`），“关于与致谢”新增离线查看入口；根 `NOTICE` 与 `THIRD_PARTY_NOTICES.md` 补充 Android 组件清单。
- 自动检查更新仅在拿到确定结果后写入检查时间，离线/超时不再推迟七天。
- 手工修订中上一行已接句时，下一行再改行或再接句都在本地拒绝，与引擎规则一致。
- 会话、书稿副本与设置文件覆盖写改为直接替换，不再先删后改名。
- 版本升至 1.3.1（versionCode 6）。

### 发布工程

- 新增 `tool/verify_apk.py`：纯标准库解析 APK 二进制清单、ABI、权限、备份策略、许可资产与签名证书指纹；`verify_release.py` 下载 APK 核对版本、版本号、证书与内部元数据，并校验发布标签源码树中的 `version.json`/`android-version.json` 与发布一致、标签位于 `main`。
- `verify_release.py` 区分 `network_timeout`、`network_unreachable`、`github_api_error` 等错误并对临时性失败重试。
- 历史标签 `v2.0.9` 重新指向包含 Android 1.2.0 源码的提交 `2b56a4d`，修正对应源码关系。
- CI 的 Android 任务新增 `flutter test --no-pub`；新增 `android_release` 任务构建共享引擎与 release APK、运行 `verify_apk.py` 并上传构建产物。
- 新增 `apps/android/release-signing.json` 固定调试证书 SHA-256 指纹，分发文档补充“发布机必须保留 `~/.android/debug.keystore`”。

## [2.1.0] - 2026-12-21（与 Android 1.3.0 合并为同一个发布）

### Windows 桌面端、命令行与引擎

- AZW3/KFX 转换由外部 `boko.exe` 改为编入引擎的 boko 0.6.0 库（`boko = "=0.6.0"`，关闭默认 `cli` 特性、保留 `parallel`）：桌面端、命令行与 Android 现在走同一条进程内调用路径，转换在内存中完成，不再需要临时文件、子进程、超时轮询与 `JINGSHUGE_BOKO` 环境变量。
- 移除随包 `boko.exe` 及其实测哈希校验；安装包、免安装包与构建脚本不再复制或校验可执行文件，只保留 boko 的许可、官方源码归档、来源记录与依赖许可（`licenses/boko`），GPLv3 对应源码提供义务不变。
- 转换失败改为固定的中文错误，不再暴露组件路径；输出仍限制 512 MiB 并校验 `BOOKMOBI`/`CONT` 容器签名。boko 的导出是同步调用，进度只在开始前回报一次，转换期间无法中途取消。
- 依赖 `encoding_rs` 由 `=0.8.35` 升到 `=0.8.44`（boko 0.6.0 要求），其余依赖不变。
- 桌面“导出”页与关于页文案改为“内置 boko 组件”，不再提示保留 `boko.exe`。

### Android 1.3.0

- 新增 AZW3 与 KFX 导出：导出页提供 EPUB / AZW3 / KFX 三选一，保存面板按格式传入 MIME（`application/epub+zip`、`application/vnd.amazon.ebook`、`application/x-kfx`），保存后交给可打开该格式的应用。
- 与桌面端共用编入引擎的 boko 0.6.0，不再有“Android 不支持 AZW3/KFX”的限制；“关于与致谢”新增 boko 0.6.0 条目并更新说明。
- 版本升至 1.3.0（versionCode 5）。

### 发布与验证

- Windows 与 Android 合并在同一个 GitHub Release（标签 `v2.1.0`），附件含 Windows 安装程序、免安装包、安装清单、Android APK、合并校验和与发布说明。
- Rust workspace 测试、格式与 Clippy、Python 工具测试、桌面与 Android 静态分析均通过；AZW3/KFX 合成测试改为在引擎内回读 KFX 目录（9 项，含卷前、卷与章）。

## [2.0.9] - 2026-12-20（2026-12-21 并入 Android 1.2.0，合并为同一个发布）

### Windows 桌面端

- 重绘山河远照、立轴画卷、朱墙鎏金、水墨寒江；参考青绿山水的矿物色叠染与描金笔法，调整层次和题字留白，覆盖宣纸、绢金、黛青、朱砂、墨黑五套配色。
- 精调桌面浅色与深色主题配色。
- 保留 2.0.8 的三步界面调整与 2.0.7 的实时封面缩略预览、排版页紧凑布局。

### Android 1.2.0

- 首个公开版本（汇总 1.0.0 至 1.2.0）：五步工作流（文件 / 清理 / 书籍 / 排版 / 导出）、模块内就地操作、液态玻璃悬浮 Dock、赭石 / 松绿 / 墨蓝 / 灰紫四套主题、TXT / EPUB / DOCX 导入与 EPUB 导出。
- 应用图标与桌面端一致（朱砂底“書”字），支持自适应图标、Android 13+ 单色主题图标与浅深色启动图。
- 设置页新增“版本与更新”（手动检查更新、每周自动检查，读取仓库根目录 `android-version.json`）与“关于与致谢”（版本、许可、项目仓库 / NOTICE / 隐私说明 / 问题反馈链接与应用内开源许可，只列 Android 端实际使用的组件）；正式版仅声明网络权限用于检查更新。
- 1.2.0 起安装包只打包 `arm64-v8a` 原生库（约 21 MB），不再包含 `x86_64` 模拟器库。
- 版本策略、构建与合并发布步骤见 `apps/android/docs/DISTRIBUTION.md`。

### 发布与验证

- Windows 与 Android 合并在同一个 GitHub Release（标签 `v2.0.9`），附件含 Windows 安装程序、免安装包、安装清单与 Android APK，校验和与发布说明合并为一份。
- 合成数据预览覆盖四款封面及五套配色；Rust workspace 测试、Clippy、Python 工具测试、Node 测试通过；桌面 Flutter 测试 124 项通过（5 项按环境跳过），Android Flutter 测试 81 项通过；两端静态分析通过；发布测试结果以 `RELEASE_NOTES_2.0.9.md` 为准。

## [2.0.8] - 2026-12-20

### 桌面界面

- 清理正文页的问题分类展开列表按窗口剩余高度决定每页条数，标准窗口从最多 4 条提高到约 13 条，不再在下方留下大块空白。
- 书籍信息页的封面样式改为紧凑缩略图网格：8 套样式两行展示、5 套配色一行展示，标准窗口与 1280×720 下都不再需要上下滚动。
- 排版页重排右侧控件：排版预设与阅读器排版各占整行，六款字体单行排列；四个滑杆分别与正文目录页、合并软换行、刷新书籍标识三个勾选项对齐，并移除整体缩放，字号保持正常大小。

### 验证

- 使用合成书稿运行 Flutter 桌面测试、静态分析、Rust 测试、发布一致性检查和 Windows 打包校验。

## [2.0.7] - 2026-12-20

### 桌面界面

- 重排清理正文复核页，问题分类可按剩余空间展开更多项目，原文窗口翻页按钮显示明确的行数和用途。
- 封面样式卡片显示实时缩略预览，点击样式即可比较效果；重做山河远照、立轴画卷和朱墙鎏金三套构图。
- 排版页右侧把预设、阅读器排版、字体、滑杆和选项合并成紧凑布局，标准窗口无需单独滚动。

### 验证

- 使用合成书稿运行 Flutter 桌面测试、Rust 测试、发布一致性检查和 Windows 打包校验。

## [2.0.6] - 2026-12-20

### 阅读器排版

- 新增“目标阅读器”预设：通用、微信读书、多看阅读、Readest。桌面排版页、安卓排版卡片和 CLI `export --plan` 的 `layout.reader_profile` 共用同一套推荐值。
- 非通用预设会合并软换行、不生成目录页，并用书内 CSS 把左右页边距与首行缩进交还阅读器；微信读书另加 `p{margin:0}` 压缩段间距，修正手机端左右边距不一致与强制排版。
- 套用预设后仍可继续调整字号、行高、缩进，或用自定义 CSS 覆盖。

### 命令行与 AI 助手识别

- 新增 `capabilities [--json]` 能力名片，列出输入输出格式、常用命令示例、退出码与阅读器预设，便于 AI 助手在找到程序后直接调用。
- 新增 `ai-setup [--remove]`：Windows 下把命令行目录加入当前用户 PATH、注册 `App Paths`，并在已存在的 Claude Code（`CLAUDE.md`）与 Codex（`AGENTS.md`）全局说明中追加带标记的说明段。安装器每次安装自动执行，卸载自动撤回。该说明段写入已在 2.0.6 之后的源码中撤回，不再读取或修改其他工具的说明文件；`CLAUDE.md` / `AGENTS.md` 与标记段仅作为 2.0.6 的历史记录。
- 安装包新增 `txt2epub.cmd` 别名，命令写 `txt2epub` 与 `jingshuge-cli.exe` 等价。

### 结构与其他

- 封面模板与阅读器预设拆到共享包 `packages/cover_art`、`packages/reader_profile`，桌面端与安卓端共用同一份实现。
- 新增 `apps/android` 开发版（TXT/EPUB/DOCX 导入、章节预览、清理建议、EPUB 导出）。本次只提供源码，未随 Windows 包发布，也未做真机验收。

### 验证

- Rust、CLI、Flutter 桌面、Python 打包工具检查通过；安装器与免安装包在本机完成静默安装、卸载与升级验收。
- 安装器和免安装包仍未代码签名。

本文件记录面向用户与维护者的主要变更；详细规则与格式说明见 `docs/`。

## [2.0.5] - 2026-12-19

### 分章与发布

- 吸收缺号区间复核、编号分类诊断和卷号诊断。
- 修复中文连续数字解析，完善“集、篇”卷章同行识别。
- 发布图形界面与命令行合并版安装程序和免安装包。

### 验证

- Rust、命令行工具、Windows 发布构建、便携包和安装程序检查通过。
- 安装程序和免安装包未进行代码签名。

本文件记录面向用户与维护者的主要变更；详细规则与格式说明见 `docs/`。

## [2.0.4] - 2026-12-19

### 可维护性与稳定性

- 拆分 Rust 导出校验、修订计划、目录复查、桌面分卷计划、渲染与发布阶段，移除导出主流程的超长函数豁免。
- 将导出任务的跨线程输入集中到内部请求 DTO，并增加锁中毒后的取消恢复回归测试。
- 引擎/Flutter 桥接错误统一携带稳定错误码与安全提示，接口版本提升至 v8。应用与 CLI 版本为 2.0.4。
- 拆分桌面工作流页面、对话框和八种封面模板，集中封面别名归一。
- CI 固定 Actions 提交，加入 85% Rust 手写代码行覆盖率门槛、合成性能回归、完整 Windows Release、桥接、便携包与 NSIS 检查。
- 增加版本、工具链、字体资产与隐私检查，更新维护和交接文档。

### 验证

- Rust、Flutter、Python、Node 测试及 Windows Release、DLL 桥接、boko 导出、便携包和安装器验证通过。
- 真实阅读器设备兼容验证仍按兼容矩阵跟踪。

## [2.0.3] - 2026-12-18

### 新增与改进

- **阅读器排版**：新增 `reader_layout`（`standard` / `no-indent` / `preserve`）、`merge_lines`、`refresh_identifier`；现代模式写入内联两端对齐/缩进/标题居中样式、去除 `pre-wrap`、为分卷生成 `epub:type="part"` 页面；桌面排版页新增对应选项并默认使用 `standard`。
- **封面与元数据**：新增 `cover.xhtml` 首页（spine 首位，回读自动跳过）、OPF `<meta name="cover">` 与 `<dc:creator id="creator">` + `aut` 角色；桌面选择封面支持 PNG / JPEG / WebP（非 PNG 自动转 PNG）。
- **CLI 导出计划**：新增 `export --plan plan.json`（`schema_version: 1`，支持元数据、排版、封面、分卷计划、保留行、字体文件等）。

### 修复与加固

- 广告章节标题（如 `第X章 请退出转码页面`）不再被识别为结构章节，复核会生成删除建议，导出不再写入目录与正文。
- EPUB 导入补齐 HTML 4.01 / XHTML 1.x 全部 252 个命名实体（如 `&thinsp;`、`&alpha;`、`&sup2;`）的本地映射，不依赖外部 DTD。
- 桌面存储：首次启动从旧 `~/.jingshuge` 迁移缺失的设置/历史/方案/报告（不覆盖新文件、不改动旧目录）；损坏的 `preferences.json`/`history.json`/`plans.json` 先备份为 `.bad-<时间戳>` 再回退默认值。
- 更新检查：镜像与网络阶段共享总超时预算；更新停止请求在会话保存失败时会重试、`flush` 存储并写 `update-stop.error` 诊断文件。
- 文件名清理支持 Windows 保留设备名带扩展名（如 `CON.txt`）；段尾水印括号/引号按类型分别配对；自定义正则不再把未转义的内部 `/` 当作模式内容（需写成 `\/`）。
- 修正文档中的失效产物路径、本机路径示例与过期阶段名，补充 `.github/workflows/ci.yml`、`rust-toolchain.toml`、`tool/README.md`。

### 许可

- 五款内置字体改名为中性名称（`songti.otf` 净书阁宋体、`heiti.otf` 净书阁黑体、`kaiti.ttf` 净书阁楷体、`fangsong.ttf` 净书阁仿宋、`yuanti.ttf` 净书阁圆体），界面显示“宋体/黑体/楷体/仿宋/圆体”；`OFL.txt` 保留原版权与 OFL 1.1 并补全版本/来源/哈希与朱雀上游版权行。
- 新增 `NOTICE`、`THIRD_PARTY_NOTICES.md`、`third_party/vc-runtime/README.md` 与 README 许可章节；EPUB 嵌入字体时附带 `fonts/OFL.txt`；`verify_portable.py` 增加许可/字体校验；补充 boko MPL-2.0 依赖源码获取说明。

## [2.0.2] - 2026-12-18

- 修复代码审查报告问题：顶栏 `IndexedStack` 保活工作流；手改可撤销并清理同线冲突；自定义规则有界展开与 Rust FFI 校验；批量切分遵守段落/自然标题边界；CLI 批次状态 v2；更新检查 SemVer 与 64 KiB 上限；boko 固定哈希、PNG/CSS 校验加固；卸载注册项清理。
- 正式版本号统一为 `2.0.2`（桌面/引擎/CLI/`version.json`）。
- 发布 Windows 安装包与便携包（未代码签名）。

## [2.0.1] - 2026-12-17

- 安装器与桌面应用图标统一、自动识别已安装目录。
- 检测运行中的净书阁时先保存工作流程再退出，安装后以 `--resume-session` 恢复。
- 启用检查更新：发布 `version.json` 并配置 GitHub raw / jsDelivr 地址。

## [2.0.0] - 2026-12-17

- Flutter Windows 桌面端 + 共享 Rust 引擎 + 独立 CLI 重构版首次发布。
- 六步工作流、TXT/EPUB/DOCX 输入、EPUB 3 / AZW3 / KFX / UTF-8 TXT 输出、自绘封面与嵌入字体。
