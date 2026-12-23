# 净书阁 2.3.0 发布说明（Windows 桌面版 2.3.0 + Android 1.5.0）

本次发布在同一个页面提供 Windows 桌面端与 Android 应用。Windows 桌面端（含命令行与引擎）为 2.3.0，Android 为 1.5.0，两端版本号独立维护，更新内容写在同一份说明里。这一版的重点是**电子书富内容的保留与命令行能力补齐**：导入 EPUB 默认保留原封面、插图原位、多级目录、富样式、脚注与内部链接，并提供可选的“保留原书 CSS 样式”；DOCX 也支持带图与富结构转换；命令行对 AI 更友好、补齐与界面一致的编辑能力，并全面支持 EPUB 输入。升级后命令行附带 `docs/CLI.md` 与 `docs/AI_GUIDE.md` 两份使用文档。

## Windows 桌面端、命令行与引擎 2.3.0

- **EPUB 导入默认保留原书内容**：未自选封面时保留原封面原字节（JPG/PNG 不转格式、不套模板封面）并在界面预览；正文插图原位保留并去重打包（PNG/JPG/GIF/WebP，块级图独立成行、行内图留在原处，外链或不支持的图片格式回退替代文字）；原 nav/NCX 多级目录树、小节与卷标签原样保留并落到正文对应位置（目录链接零死链）；书名、作者、译者、出版社、ISBN、语言、主题、简介自动预填，未修改的字段导出时继承。EPUB 输入默认不合并换行。
- **富样式、脚注与链接**：粗斜体、居中、引用、嵌套列表和表格在导出时还原；跨文件、跨章节的内部链接在重新分页后自动重写为新位置（不产生死链），外链不写入 `href`；脚注/尾注导出为 `<aside epub:type="footnote">` 并配好回跳。清理建议或手工删改行后，链接与格式会自动跟随调整。含图片的行受保护，不会被清理或手工改删误伤。纯图片/固定版式书稿会明确提示不支持。
- **新增“保留原书 CSS 样式”开关（默认关闭）**：开启后把原书自带样式表清洗（去除 `@import`、外部图片引用与 `!important`，上限 256 KiB）后合并进导出样式，并保留安全的 `class`；字号、行距与缩进仍以净书阁排版设置为准。桌面在“导出”步骤选择 EPUB 时可见该勾选；命令行对应 `--plan` 的 `layout.preserve_source_css`。
- **DOCX 带图与富结构转换**：DOCX 导出 EPUB/AZW3/KFX 默认原位保留包内 PNG/JPG/GIF/WebP 插图并去重，保留直接粗斜体、居中、引用、列表（含层级）、表格（表头 `<th>`）与软换行、脚注尾注和书签内部链接，继承 `core.xml` 中的书目信息与语言。**DOCX 不自动继承封面**，可在“书籍信息/封面”或命令行计划中指定 PNG 封面。导出 TXT 时插图写为 `[插图]`、表格格间写为制表符。纯文本无富格式的 DOCX 保持逐行原样。注意：样式只认段落/文字直接格式（不完整展开 `styles.xml` 继承链），EMF/WMF/SVG 与外链图不打包，复杂分式/上下标公式和 `altChunk` 需先在 Word 中处理后再导入。
- **命令行对 AI 友好**：`jingshuge-cli capabilities --json` 给出完整工具名片（11 条命令、示例、退出码、计划与规则包字段、五步流程与文档链接）；支持 `--help <命令>` 与 `help <命令>`；`--json` 可放在命令前后且一律输出单行紧凑 JSON。带 `--json` 的参数错误返回标准错误 JSON（退出码 2，标准错误为空），报错信息点名具体选项、字段或状态不一致项。`structure --json --summary` 输出精简结构。导出结果附超大章 `warnings` 和成品自检 `epub_check`。
- **命令行编辑能力对齐界面**：新增 `lines`（按指纹读取正文片段）与 `split-plan`（超大章切分建议）两个只读命令；`export` 新增 `--insert-before`、`--split`（超大章内切分）、`--volume-start`（定卷首/改卷名）、`--keep`，`--replace` 支持一次替换为多行，可与 `--plan`、`--apply-all`、`--accept` 组合使用。
- **命令行支持 EPUB 输入**：`inspect`、`structure`、`headings`、`review`、`lines`、`split-plan`、`export` 均支持直接传入 `.epub`（`.docx` 同样支持）。EPUB 导出默认保留封面、插图、多级目录、富样式、脚注与内部链接；`--plan` 未写 `metadata.language` 时继承原书语言，未指定标题时优先用原书书名。`structure` 的 `chapter_index` 修正为全书连续的 0 起章节序号（卷内序号见 `chapter_index_in_volume`），与 `--split`、`--volume-start` 一致。目录标签同步支持 `--rename-heading`；手工 `--split` 新章在正文正常成章，若需进入原多级目录，可用 `--plan` 指定 `chapters` 或显式指定分卷。
- **随包命令行文档**：安装包与免安装包新增 `docs/CLI.md`（完整参数与 JSON 字段说明）和 `docs/AI_GUIDE.md`（AI 助手五步流程、任务配方与错误对策）。安装版命令行为 `jingshuge-cli`（别名 `txt2epub`；同目录 `jingshuge.exe` 是图形界面）。

## Android 1.5.0

- **导入保留与桌面一致**：与桌面端、命令行共用同一 Rust 引擎，导入 EPUB 默认保留原封面、插图原位、原目录、富样式、脚注与内部链接，导入 DOCX 默认保留支持的插图与富结构；EPUB 导入预填原书目与原封面并在封面卡片显示原封面（自选或模板封面优先），默认不合并换行。
- **“保留原书 CSS 样式”开关**：排版卡片新增该开关（仅对 EPUB 导出生效），选择随会话保存。
- **版本升至 1.5.0（versionCode 9）**，书稿副本、会话与设置可直接覆盖升级保留；仍只打包 `arm64-v8a`，APK 约 28 MB。界面圆体为 App 字体，不等于向电子书嵌入字体（嵌入字体与自由 CSS 文本框仍未在 Android 提供）。

## 下载文件

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `jingshuge-2.3.0-windows-x64-setup-with-cli.exe` | Windows | 安装程序（图形界面 + 命令行，附命令行文档） |
| `jingshuge-2.3.0-windows-x64-portable-with-cli.zip` | Windows | 免安装版（图形界面 + 命令行，附命令行文档） |
| `jingshuge-2.3.0-windows-x64-setup-with-cli.json` | Windows | 安装清单 |
| `jingshuge-android-1.5.0.apk` | Android 7.0+ arm64-v8a | 约 28 MB，导出 EPUB / AZW3 / KFX |
| `SHA256SUMS.txt` | 通用 | 以上四个文件的 SHA-256 校验值 |
| `RELEASE_NOTES_2.3.0.md` | 通用 | 本发布说明 |

## 安装提示

- Windows 安装包与免安装包未做代码签名，SmartScreen 会提示未知发布者。
- Android 包使用调试签名，首次安装需允许浏览器或文件管理器“安装未知应用”；同签名的后续版本可直接覆盖安装并保留书稿副本、会话与设置。
- Android 端只支持 `arm64-v8a` 真机，不提供模拟器 `x86_64` 安装包。
- 从 2.2.0 / 1.4.0 升级：已保存的封面样式、配色、排版与规则设置继续沿用；如需旧行为中的纯文本重排，可手工开启合并软换行（EPUB/DOCX 的插图行与富格式行仍会保留不合并）。

## 验证

- Rust workspace 357 项测试、格式检查、Clippy（`-D warnings`）、Python 工具测试与仓库一致性、文档事实、仓库卫生检查通过。
- 桌面与 Android 静态分析通过；桌面 145 项 Flutter 测试（另 4 项按环境固有跳过）、Android 93 项 Flutter 测试通过。
- 合成 EPUB、合成带图 DOCX 经命令行全流程导出后，通过本引擎 `verify` / `epub_check` 与官方 EPUBCheck 5.4.0（`--failonwarnings`）检查，结果均为 0 错误 0 警告；验证覆盖插图原字节与去重、多级目录、富样式、脚注弹注锚点、跨章内部链接零死链与原书 CSS 清洗。
- 发布附件校验值见 `SHA256SUMS.txt`；Android 端隐私说明见仓库 `apps/android/docs/PRIVACY.md`。真实书籍在第三方阅读器与 Android 真机上的效果验收持续进行中，欢迎反馈。
