# 净书阁

**去芜存菁，净字成书。**

[![License](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](#许可证与版权)
[![Version](https://img.shields.io/badge/version-2.7.1-6b7a58.svg)](#)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%2F11%20x64%20%7C%20Android%207.0%2B%20arm64-4a6fa5.svg)](#已知限制)

把 TXT、EPUB 或 DOCX 整理成一本带目录和封面的书。**书稿只在本机处理，原文件不变。**

**对 AI 友好**：命令行提供结构化 JSON 输出、一键接入工具 `ai-setup` 与专门的 [AI 助手快速上手](docs/AI_GUIDE.md)，AI 助手可以直接读稿、分章、复核与批量导出。

[下载 Windows 与 Android 版](#下载) · [看手机界面](#界面预览) · [命令行指南](docs/CLI.md) · [历史更新](CHANGELOG.md)

![净书阁双端预览：左侧为 Windows 书籍信息与封面，右侧为 Android 海上月深色主题设置](docs/screenshots/overview.png)

赶时间时，用**快速模式**自动分章、清理正文，确认书名和封面就能导出。想逐行核对删改，或自己调整分卷、排版，随时切换到**详细模式**。

**Windows 桌面端**（当前版本 **2.7.1**，与引擎和 CLI 同步）和 **Android 应用**（当前版本 **1.7.5**）共用 Rust 引擎，独立编号，在同一个 GitHub Release 发布。

## 下载

最新发布页：[净书阁 2.7.1（Windows 桌面版 2.7.1 + Android 1.7.5）](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.7.1)

| 平台 | 下载文件 | 说明 |
| --- | --- | --- |
| Windows 10/11 x64 | `jingshuge-2.7.1-windows-x64-setup-with-cli.exe` | 安装程序（图形界面 + 命令行），安装时自动把命令行 shim 目录接入 PATH 与 App Paths 并迁移旧 PATH |
| Windows 10/11 x64 | `jingshuge-2.7.1-windows-x64-portable-with-cli.zip` | 免安装版（图形界面 + 命令行） |
| Android 7.0+（arm64-v8a） | `jingshuge-android-1.7.5.apk` | 导出 EPUB、AZW3 或 KFX；调试签名，安装需允许未知来源 |
| 校验 | `SHA256SUMS.txt` | 以上文件的 SHA-256 校验值 |
| 说明 | `RELEASE_NOTES_2.7.1.md` | 两端更新内容与安装提示 |

Windows 安装包与免安装包未做代码签名（SmartScreen 会提示未知发布者），Android 包使用调试签名；安装与校验步骤见 [Windows 安装包说明](docs/WINDOWS_INSTALLERS.md) 与 [Android 版本与分发](apps/android/docs/DISTRIBUTION.md)。

## 界面预览

### Android · 从选书到复核

| 快速模式 · 丹霞 | 详细模式 · 花信 | 主题设置 · 海上月 |
| :---: | :---: | :---: |
| ![安卓选书首页](docs/screenshots/android-home.png) | ![安卓详细模式与底部导航](docs/screenshots/android-detail.png) | ![安卓深色设置与四套主题](docs/screenshots/android-indigo.png) |

### Windows · 从书稿到成书

<details>
<summary>展开查看桌面端 8 张大图：导入、分章、复核、封面、排版、导出与设置</summary>

![净书阁主界面](docs/screenshots/01-home.png)

| 章节分卷 | 清理正文（三栏复核） |
| --- | --- |
| ![章节分卷](docs/screenshots/02-outline.png) | ![清理正文](docs/screenshots/03-cleanup.png) |

| 书籍信息与封面 | 排版 |
| --- | --- |
| ![书籍信息与封面](docs/screenshots/04-book-info.png) | ![排版](docs/screenshots/05-layout.png) |

| 导出 | 设置 · 检查更新 |
| --- | --- |
| ![导出](docs/screenshots/06-export.png) | ![设置与检查更新](docs/screenshots/07-settings-update.png) |

| 深色主题 |
| --- |
| ![深色主题](docs/screenshots/08-dark-cleanup.png) |

</details>

以上界面由两端应用的组件测试渲染，书稿均为合成样例。[截图说明](docs/screenshots/README.md)

## 功能概览

两端均可导出 EPUB、AZW3 和实验性的 KFX；Windows 另支持 UTF-8 TXT。

导入 EPUB 时，压缩包内出现同名文件不再一律报错。读取某个路径时，若各份内容一致即可继续；内容不一致则停止导入，避免选错正文或插图。DOCX 仍拒绝重名文件。

两端共用丹霞、竹影、海上月、花信四套明暗主题，深浅色通过设置里的浅色 / 深色 / 跟随系统小书页预览卡选择（平滑交叉淡化过渡），也可点顶栏图标一键切换明暗。导入书稿时（快速与详细模式均播放）墨迹从选书触点或桌面拖放位置晕开，显出「去芜存菁，净字成书」，最后落下「净书阁」朱印；空导入页会收起工作栏或底部导航，动画结束或点击跳过后再浮现；启用系统减弱动画时不播放。界面主题不影响导出的书籍封面。

### Windows 桌面端

详细模式分六步：**选择文件 → 章节分卷 → 清理正文 → 书籍信息 → 排版 → 导出**。窗口初始大小 1180 × 860，最小 940 × 640。快速模式导出成功后自动返回首页，右上角提示可“打开位置”，也可直接导入下一本书。

EPUB 输入默认保留封面、原目录、插图与富样式；DOCX 输入保留支持的 PNG/JPG/GIF/WebP 插图、直接格式、列表、表格、脚注尾注与书签内部链接，不继承封面。Android 与 CLI 也遵循这些[格式规则](docs/EBOOK_FORMATS.md)。

- **章节分卷**：显示编码、行数、卷数、章节数、平均字数、卷表与卷名；章节列表直接显示完整原文标题行（含“第N章”，例如“第12章 示例标题，示例副标题！”），可按标题、原文标题或“第12章”“12”等章号形式查找并设为卷首；超过 2 万字的章节在列表上方告警，章号异常与超大章可直接在本页查看，并在原位打开结构检查、返回目录或继续进入清理。
- **清理正文**：三栏复核（问题分类、200 行原文窗口、处理后预览），支持逐条接受/保留、整类清除/保留、手工改行/接句、保护词、自定义广告词/整行白名单/自定义规则，以及“超大章”人工确认与批量切分（自然标题优先、最少刀数、段落补齐）。清理建议按引擎给出的结构化类别归并：广告推广、网址与站点、分隔线、重复水印、章尾与网页提示、乱码与异常字符、自定义规则与其他规则；广告、网址与站点、重复水印、分隔线与乱码异常默认采纳，章尾提示、自定义规则与未知类别须确认后导出，明确保留与手工修订始终优先。乱码清理支持只删乱码字符保留该行正文或整行清理，疑似符号乱码段按行提示，孤立生僻字、正常外文、网址与代码不误伤。
- **书籍信息**：书名、作者、译者、出版社、ISBN、语言、分类、简介；PNG 封面与 8 款离线模板（巷口烟火 `bind`、雨夜长街 `jian`、花间比翼 `horizon`、荷塘佳人 `scroll`、星海远航 `gong`、霓光矩阵 `shuimo`、青绿山水 `qinglv`、月下风竹 `bamboo`）× 5 套配色（宣纸 `xuan`、杏暖 `silk`、天青 `dai`、桃夭 `zhu`、藤雾 `mo`），兼容旧版 key（`label→bind`、`ruled→jian`、`mountain→qinglv`、`gold→gong`、`ink→shuimo`、`jin→silk`）。
- **排版**：标准 / 舒朗 / 紧凑 / 自定义预设，五款内置字体（宋体、黑体、楷体、仿宋、圆体，各为 SIL OFL 1.1 子集修改版并已改名）与系统默认字体（选内置字体时可按需嵌入 EPUB）、字号、行高、边距、首行缩进、正文目录页、自定义 CSS。可先选择**目标阅读器**（通用 / 微信读书 / 掌阅 / QQ阅读 / 多看阅读 / 咪咕阅读 / Readest / Kobo）一键套用推荐值：合并软换行、不生成目录页、页边距清零交给阅读器；首行缩进遵循「阅读器接管则不预写、不接管则预设默认给」——掌阅、多看、咪咕阅读、Readest 默认自带首行缩进，微信读书由自身「首行缩进 / 首行顶格」设置接管，这五家均不写书内缩进（`no-indent`）；QQ阅读默认不加首行缩进、Kobo 无缩进设置，均用 `standard` 在正文写两个全角空格缩进（Kobo 另以 `inherit` 中和桌面快照的字号与行高），之后仍可继续手调或用自定义 CSS 覆盖。阅读器排版可选**两端对齐 / 无缩进 / 保留换行 / 书内缩进**：前两者写入内联两端对齐样式、显式标题居中、去除 `pre-wrap`，其中两端对齐另加全角空格缩进，并为分卷生成独立 `epub:type="part"` 页面；书内缩进写入段落内联 `text-indent:2em`，不生成全角空格，保留阅读器自己的段间距与分页；可勾选**合并软换行**（按空行、句末标点与行首缩进分段）与**刷新书籍标识**（避免阅读器沿用旧缓存）。桌面快速模式对非通用目标阅读器同样套用字号、行高、边距与首行缩进推荐值；界面中的阅读器文字预览与导出段落保持一致。
- **导出**：EPUB 3、AZW3、KFX（由引擎内置的 boko 0.6.0 库从中间 EPUB 转换）、UTF-8 TXT；导出前核对书稿指纹与卷章结构，不覆盖已有目标，任务可取消。导出页常驻“导出前检查”卡片（书名/封面、超大章未确认数、清理未确认数）；点击导出后在一个汇总面板里先选“全部保留原文”或“按推荐清理”、确认超大章，再显式点击“确认并导出”。封面会同时写入 `cover.xhtml` 首页与 OPF `<meta name="cover">`，作者写入 `aut` 角色；支持 JPEG/WebP 封面自动转为 PNG。
- **设置与更新**：桌面设置抽屉分常用、排版与目录、正文清理、数据与更新四组；“数据与更新 → 版本与更新”提供手动“检查更新”（启动时默认每七天检查一次，可关闭。单次检查总预算 3 秒，仅查询版本 JSON，记录最近检查时间，不自动下载安装）。版本地址为仓库根目录 `version.json` 的 GitHub raw 与 jsDelivr 镜像，当前 `2.7.1` 会提示“已是最新版 v2.7.1。”；有新版本且地址为 http/https 时显示“去下载”。
- **应用图标**：桌面程序（`Runner.rc` 与窗口 `WM_SETICON`/`WM_GETICON` 大小图标）和安装器/快捷方式统一使用同一份 `app_icon.ico`「墨山」图标，ICO 包含 16 至 256 像素的十种尺寸，关于页与加载指示器也显示同一图标；顶栏标题仅显示「净书阁」文字。安装器更新快捷方式后会通知 Windows 刷新图标。

### Android

应用位于 [`apps/android`](apps/android/README.md)，与桌面端共享 Rust 引擎，当前版本 1.7.5，支持 Android 7.0 及以上 `arm64-v8a` 真机。

- **从其他应用导入**：选中单个 TXT、EPUB 或 DOCX 文件，点“分享”或“打开方式”，选择净书阁。一次导入一本书。
- **切换模式**：点按或左右拖动顶栏胶囊，可在快速模式和详细模式之间切换。
- **快速模式**：选书卡片居中，保存按钮靠近屏幕底部。键盘弹出、字号较大或高度不足时，按钮随页面滚动。
- **详细模式**：文件 / 清理 / 书籍 / 排版 / 导出，左右滑页或点按底部悬浮栏切换。
- **模块内就地操作**：清理建议直接勾选采纳，手工修订直接读行改行、与下一行接句，书名、作者、书目信息、封面和排版控件常驻显示；完整卷章目录（按原文标题行显示）与全量清理建议保留专门页面，文件页的目录与结构也可原位展开。清理页按结构化类别展示并沿用与桌面一致的默认清理范围；导出页提供检查清单与两阶段确认面板；目标阅读器的文字预览与导出段落一致（微信读书、掌阅、多看阅读、咪咕阅读与 Readest 不预写首行缩进，QQ阅读与 Kobo 按标准段落显示两字符缩进）。
- **封面与排版**：选择本地图片，或按 8 款版式 × 5 套配色生成模板封面；字号、行高、页边距、首行缩进、段落模式、目录页、合并软换行，以及通用 / 微信读书 / 掌阅 / QQ阅读 / 多看阅读 / 咪咕阅读 / Readest / Kobo 目标阅读器预设。
- **主题与布局**：点选插画切换主题。明暗默认跟随系统，也可在设置页的三张外观预览卡中固定为浅色或深色（跟随系统为左浅右深分割预览），切换带平滑交叉淡化。详细模式在宽屏上可分栏显示；折叠屏按铰链位置调整，空间不足时回退为单栏。
- **图标与启动图**：使用与 Windows 同款的「墨山」图标。Android 12 起由系统显示无底板启动图，Android 13 起支持单色主题图标。
- **设置页**：“版本与更新”提供手动检查更新与每周自动检查（只查询仓库根目录 `android-version.json`，不自动下载或安装）；“关于与致谢”展示版本、许可、项目仓库 / NOTICE / 隐私说明 / 问题反馈链接与应用内开源许可。
- **导出与限制**：导出 EPUB、AZW3 或 KFX（AZW3/KFX 由编入共享引擎的 boko 0.6.0 转换，与桌面端同一套代码），保存面板按扩展名传入对应 MIME 并交给可打开它的应用；导出成功后工位自动清空，正常重开从首页开始，只有覆盖安装新版本时才恢复上次工作流程。不提供 TXT 导出与字体嵌入。版本策略、构建与发布步骤见 [Android 版本与分发](apps/android/docs/DISTRIBUTION.md)，隐私说明见 [Android 隐私说明](apps/android/docs/PRIVACY.md)。

## 代码结构

- `crates/engine`：解码、候选规则、整本上下文、分章分卷、清理与修订、电子书读写、AZW3/KFX 调用、Flutter 桥接 API。
- `crates/cli`：直接依赖同一 Rust 核心的命令行工具。
- `apps/desktop`：Flutter Windows 桌面应用，通过 flutter_rust_bridge 调用 Rust。
- `apps/android`：独立 Flutter Android 应用，共享 Rust 引擎与生成绑定，支持 TXT / EPUB / DOCX 导入、清理复核、书目、封面、手工修订、排版、会话恢复与 EPUB / AZW3 / KFX 导出。
- `packages/cover_art`、`packages/reader_profile`：桌面端与 Android 共用的封面绘制、界面主题、导入动效与目标阅读器预设。
- `tool`：构建、绑定生成、打包、校验与回归脚本。
- `third_party/boko`：固定版本 boko 0.6.0 的许可、来源记录与源码归档（以 Rust 依赖编入引擎）。
- 真实语料、配置、本机报告与构建产物不进入仓库。

## 命令行

完整参数见[命令行说明](docs/CLI.md)，给 AI 助手的精简流程与错误对策见 [AI 助手快速上手](docs/AI_GUIDE.md)；两份文档随 Windows 包放在程序目录的 `docs/` 下。命令名是 `jingshuge-cli`（等价别名 `jsg`、`txt2epub`），`--json` 输出 UTF-8 单行结构化报告，`--json-ascii` 输出纯 ASCII 转义 JSON（适合 Windows PowerShell 5.1 管道接 `ConvertFrom-Json`），`--args-file 参数.json` 可从 UTF-8 JSON 字符串数组读入整组参数，`jingshuge-cli capabilities --json` 给出全部命令、示例、退出码、计划/规则包字段与标准 JSON Schema（`plan_json_schema`、`rules_pack_json_schema`）。安装版只把 shim 目录加入用户 PATH 并自动清理旧版安装目录的 PATH 项。`review` 默认隐藏原文，`export` 默认保留全部行；改行与标题修订（`--replace`、`--insert-before`、`--join`、`--rename-heading`、`--split`）用 `review` 的指纹防呆，可与 `--plan`、`--apply-all`、`--accept`、`--keep` 组合；`--volume-start` 只调整分卷、不改行号，单独使用可不带 `--fingerprint`（与其他修订同用时可一并传入）。

```powershell
cargo run --package jingshuge-cli -- --version
cargo run --package jingshuge-cli -- capabilities --json
cargo run --release --package jingshuge-cli -- review --text "书稿.docx"
cargo run --release --package jingshuge-cli -- structure --json --summary --titles "书稿.txt"
cargo run --release --package jingshuge-cli -- lines --json --fingerprint <指纹> --start 1 --count 50 "书稿.txt"
cargo run --release --package jingshuge-cli -- split-plan --json --fingerprint <指纹> --chapter 0 "书稿.txt"
cargo run --release --package jingshuge-cli -- export --out "新书.epub" "书稿.txt"
cargo run --release --package jingshuge-cli -- export --out "整理后.epub" "原书.epub"
cargo run --release --package jingshuge-cli -- export --out "带图整理后.epub" "带图原稿.docx"
cargo run --release --package jingshuge-cli -- export --plan plan.json --out "新书.epub" "书稿.txt"
cargo run --release --package jingshuge-cli -- export --json --fingerprint <指纹> --volume-start 12 下卷 --rename-heading 8 "新章名" --out "新书.epub" "书稿.txt"
cargo run --release --package jingshuge-cli -- export --out "新书.kfx" "书稿.txt"
cargo run --release --package jingshuge-cli -- headings --json "书稿.txt"
cargo run --release --package jingshuge-cli -- verify --json "成品.epub"
```

`inspect`、`structure`、`headings`、`lines`、`review`、`split-plan` 与 `export` 均接受 TXT、EPUB、DOCX 输入，`verify`/`audit` 仅检查 EPUB。`structure` 输出卷章结构（EPUB 优先沿用原书导航目录），默认隐藏卷名与章名，`--titles` 开启，`--summary` 只保留精简 JSON；JSON 中 `chapter_index` 是全书 0 起章节序号（供 `--split`、`--volume-start` 使用），`chapter_index_in_volume` 为卷内序号。EPUB 输入导出电子书默认保留原封面、插图原位、多级目录、粗斜体/居中/引用/列表/表格、脚注与内部链接，且不合并段落；`--plan` 的 `layout.preserve_source_css` 可额外保留清洗后的原书 CSS。DOCX 输入导出电子书默认保留支持的插图原位（去重打包）、直接富样式、表格、脚注与书签内部链接，继承未改写的书目字段但不继承封面（`--plan` 的 `cover` 可指定 PNG 封面），导出 TXT 时插图写为 `[插图]`、表格格间写为制表符。`verify` 对 EPUB 执行 ZIP、mimetype、OPF、导航、spine、封面和常见残留扫描。`inspect` 只做候选诊断，默认预览 0 条。输入的 TXT 单文件限额 256 MiB，整本结构解析限额 4,194,304 行；支持严格 UTF-8、带 BOM 的 UTF-8/UTF-16 与 GB18030 回退。AZW3/KFX 由引擎内置的 boko 0.6.0 直接转换，不需要外部程序。源码构建的命令行可执行文件位于 `target\release\jingshuge.exe`，与发行包里的 `jingshuge-cli.exe` 是同一程序；安装版里的 `jingshuge.exe` 是图形界面。

## 构建、测试与打包

Windows 开发使用 Flutter 3.50.3、Dart 3.14.3、MSVC 和 Windows SDK。`rust-toolchain.toml` 锁定 Rust 1.100.1，桥接生成器与依赖固定为 2.13.0。首次构建需要联网安装锁定的 Rust 工具链组件。

```powershell
cargo test --workspace --locked --offline
Push-Location apps/desktop
flutter analyze
$env:JINGSHUGE_ENGINE_DLL = "$PWD\..\..\target\release\jingshuge_engine.dll"
flutter test
Pop-Location

# 构建 Release（同时编译 engine 与 CLI、Flutter 桌面端，并跑真实桥接冒烟测试）
powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_windows.ps1 -Configuration release

# 打包图形界面与命令行合并版免安装包（默认版本 2.7.1）
powershell -NoProfile -ExecutionPolicy Bypass -File tool\package_windows.ps1 -Version 2.7.1 -OutputDirectory "$PWD\target\packages\v2.7.1"
python -B tool\verify_portable.py target\packages\v2.7.1

# 从已校验的合并版免安装包生成安装程序（输出必须是不存在的新路径；建议直接用 ASCII 附件名）
python -B tool\package_nsis.py target\packages\v2.7.1 --output target\installers\v2.7.1\jingshuge-2.7.1-windows-x64-setup-with-cli.exe
```

首次克隆如果本地没有 Cargo 缓存，先在仓库根目录联网执行一次 `cargo fetch --locked`（或去掉 `--offline`）再运行离线测试。

`build_windows.ps1` 会自动选择临时 ASCII 盘符规避 MSBuild 中文路径问题。`package_windows.ps1` 保留 UTF-8 BOM，版本正则接受 `N.N.N` 与 `N.N.N-alpha.N`，并校验 boko 许可与源码归档、收集 Rust 依赖许可；同时生成 `txt2epub.cmd` 命令行别名。安装器使用与桌面应用相同的图标，会自动识别已安装目录；检测到净书阁正在运行时提供“中止正在运行的净书阁”按钮，程序先保存当前工作流程再退出，安装完成后自动重新打开并恢复该流程；安装时自动执行 `jingshuge-cli.exe ai-setup` 把专用 shim 目录（含 `jingshuge-cli`、`jsg`、`txt2epub` 转发脚本）接入用户 PATH 与 `App Paths`、清理旧安装根目录的 PATH 项并删除历史残留的 `boko.exe`（不改其他工具配置），卸载时自动撤回；同时校验 64 位系统并清理旧版卸载注册项。正式版本号格式统一为 `2.x.x`，不再附带构建号。安装器与免安装包均未代码签名，项目不计划签名。

发布时 Windows 与 Android 合并到同一个 GitHub Release：附件用 ASCII 名并附中文显示名，包含安装程序、免安装包、安装清单、Android APK、合并的 `SHA256SUMS.txt` 与 `RELEASE_NOTES_版本.md`；上传后运行 `python -B tool\verify_release.py --repo moxingyuan88/jingshuge --tag v2.7.1` 校验（核对 6 个附件、合并校验和、安装清单、发布说明、APK 内部元数据，以及标签源码树中的版本文件与 `main` 包含关系）。也可单独运行 `python -B tool\verify_apk.py <apk> --expect-version 1.7.5 --expect-code 18` 检查 APK 的包名、版本、ABI、权限、备份策略、内置许可资产与证书指纹。Android 端的分析、测试与构建见 [Android 应用说明](apps/android/README.md)。详细步骤见[Windows 安装包与打包说明](docs/WINDOWS_INSTALLERS.md)、[Android 版本与分发](apps/android/docs/DISTRIBUTION.md)，回归与测试入口见[回归指南](docs/REGRESSION_GUIDE.md)。

## 已知限制

- 外部 EPUB 导入默认保留原书多级目录、封面（PNG/JPG 原格式）、插图原位与常用富样式（粗斜体、居中、引用、列表、表格）、脚注与内部链接，导出时重写链接锚点并继承未改写的书目字段；纯图片/固定版式或提取不出正文的 EPUB 明确拒绝，含插图行受保护不可手工删改。DOCX 读取 Heading 1–3/outlineLvl 0–2 标题层级、标准脚注/尾注（`<aside>` 与 `noteref`）、书签内部链接、包内 PNG/JPG/GIF/WebP 插图原位（去重打包）、直接粗斜体/居中/引用/`numPr` 列表/表格与软换行；不继承封面（可指定封面），EMF/WMF/SVG/外链图回退替代文字或 `〔插图〕`，列表与样式只认段落/run 直接格式（不完整展开 `styles.xml` 继承链），含插图锚点的行不可手工改删，分式等复杂 Office Math 公式与 `altChunk` 需先在 Word 改写/合并。KFX 仍属实验性格式，实体设备显示与目录需另行验收。
- [阅读器适配清单](docs/READER_COMPATIBILITY.md)提供合成样书、EPUBCheck 检查和验收表。微信读书、掌阅、QQ阅读、多看阅读、咪咕阅读、Readest、Kobo 和 Kindle 等仍待实机验收。
- 工作区的“以后都保留”按完整行匹配。当前行立即保留，其他匹配项在重新打开书稿时生效。
- 发布新版本时需同步更新仓库根目录 `version.json`（Windows）与 `android-version.json`（Android），两者的 `url` 指向同一个合并 Release；并保持 `apps/desktop/lib/workspace/update_check.dart` 与 `apps/android/lib/core/update/update_check.dart` 的地址可用。
- Android 应用位于 [`apps/android`](apps/android/README.md)，支持 TXT/EPUB/DOCX 导入、章节预览、清理建议复核、书名与书目、封面、手工修订、排版、会话恢复与 EPUB/AZW3/KFX 导出，并交由用户选择应用打开。当前版本 1.7.5 与 Windows 2.7.1 同页发布（调试签名，安装需允许未知来源；只打包 `arm64-v8a` 真机库，不提供模拟器 `x86_64` 包），图标与桌面端一致，设置页含“版本与更新”检查更新与“关于与致谢”（网络权限仅用于读取 `android-version.json`；APK 内置 GPL 许可与第三方声明可离线查看；已关闭系统自动备份与设备迁移）。Android 不提供 TXT 导出与字体嵌入。

## 许可证与版权

本项目按 **GNU GPL-3.0-or-later** 发布，版权归 `JingShuGe contributors` 所有，许可证全文见 [`LICENSE`](LICENSE)，版权与第三方组件声明见 [`NOTICE`](NOTICE)，Flutter / Dart 等第三方许可文本见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。GitHub 的许可证识别目录只提供 GPL-3.0 条目，仓库页面可能只显示 `GPL-3.0`；这不改变本项目 GPL-3.0-or-later 的授权，以本段、`NOTICE` 与 `Cargo.toml` 的 `license` 字段为准。

**对应源码**：<https://github.com/moxingyuan88/jingshuge>（标签 `v2.7.1` 同时包含 Windows 2.7.1 与 Android 1.7.5 的源码；也可在 GitHub 的 Code → Download ZIP 获取）。获取源码后按本文件“构建、测试与打包”章节即可自行构建；boko 0.6.0 的对应源码归档随 Windows 包放在 `licenses/boko/source/`。

| 部分 | 来源 / 许可 |
| --- | --- |
| 解析引擎、EPUB 打包/解包、DOCX 读取、命令行、桌面界面、Android 界面、安装与校验脚本 | 本项目自研（GPL-3.0-or-later） |
| AZW3 / KFX 转换 | [boko](https://github.com/zacharydenton/boko) 0.6.0（GPL-3.0-or-later） |
| 桌面与 Android 框架 | [Flutter](https://flutter.dev/) / [Dart SDK](https://dart.dev/)（BSD-3-Clause） |
| Rust 依赖 | 各 crate 许可（MIT / Apache-2.0 / BSD-3-Clause / MPL-2.0 等），随包见 `licenses/rust`、`licenses/supplements` |
| 内置字体 | Windows 端内置宋体、黑体、楷体、仿宋、圆体（SIL OFL 1.1 子集修改版，见 `apps/desktop/assets/fonts/OFL.txt`，可嵌入 EPUB）；Android 端仅随包内置圆体与楷体用于界面与题字（见 `apps/android/assets/fonts/OFL.txt`，不嵌入导出书籍） |
| VC++ 运行库 | Microsoft Visual C++ x64 Redistributable，见 `third_party/vc-runtime/README.md` |
| 格式规范参考（未随包分发） | [calibre](https://calibre-ebook.com/)（GPL-3.0）、[kfxlib](https://www.mobileread.com/forums/showthread.php?t=291290) |
| 开发期校验（未随包分发） | [EPUBCheck](https://github.com/w3c/epubcheck)（BSD-3-Clause） |

本仓库不包含任何书籍内容或真实语料，请只转换自己合法拥有的文本。

## 文档

<!-- docs-index:start -->
- [净书阁命令行 · AI 助手快速上手](docs/AI_GUIDE.md)
- [架构决策](docs/ARCHITECTURE.md)
- [正文清理与复核](docs/CLEANUP_RULES.md)
- [净书阁命令行](docs/CLI.md)
- [电子书导入与 EPUB 3 / AZW3 / KFX 导出](docs/EBOOK_FORMATS.md)
- [可维护性与质量门禁](docs/MAINTAINABILITY.md)
- [阅读器适配与实机验收](docs/READER_COMPATIBILITY.md)
- [回归指南](docs/REGRESSION_GUIDE.md)
- [Windows 安装包与免安装版（当前版本 2.7.1）](docs/WINDOWS_INSTALLERS.md)
<!-- docs-index:end -->

- [Android 应用说明](apps/android/README.md)
- [Android 版本、构建与分发](apps/android/docs/DISTRIBUTION.md)
- [Android 隐私说明](apps/android/docs/PRIVACY.md)
- [2.7.1 发布说明（Windows + Android）](RELEASE_NOTES_2.7.1.md)
- 上一版（Windows 2.7.0 + Android 1.7.4）的发布说明已移入 [release-notes/](release-notes/)。
- [更新日志](CHANGELOG.md)
- [引擎规则覆盖表](crates/engine/ENGINE_RULE_COVERAGE.md)
- [界面截图说明](docs/screenshots/README.md)
- [版权与第三方组件声明](NOTICE)
- [第三方许可文本](THIRD_PARTY_NOTICES.md)
