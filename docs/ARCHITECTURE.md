# 架构决策

## 业务与平台边界

`2.7.1` 的 Flutter 桌面端负责单本书的选书、章节分卷、清理正文、书目信息、排版和导出；设置抽屉、历史记录与关于页围绕同一工作流组织。独立 CLI 负责批量与脚本化处理，同样可做修订（`lines`、`split-plan` 与 `export` 的 `--replace`、`--insert-before`、`--join`、`--rename-heading`、`--split`、`--volume-start`；`--split` 复用桌面端同一个 `preview_chapter_split` 校验），`--json` 输出单行结构化报告，能力清单见 `jingshuge-cli capabilities --json` 与 [CLI](CLI.md)、[AI 助手快速上手](AI_GUIDE.md)。两端共用 `crates/engine` 中的 Rust 文本提取、结构解析、清理规则、编辑校验和导出实现。输入支持 TXT、EPUB、DOCX，另存支持 UTF-8 TXT、EPUB 3、AZW3 和 KFX。非标准章首只读复核通过 CLI `headings` 提供，不参与默认解析。自定义广告词、整行白名单和逐行自定义规则经既有 allowlist 通道进入同一清理引擎（U+001F 内部标记），默认不配置时行为不变。桌面“清理正文”另可在“超大章”中确认保留或人工切分超过 2 万字的章节；人工切分在导出时以“原行替换为可识别的新章节标题行 + 原行”的手工修订实现。

结构识别提供两种结果。候选诊断回答哪些行具有标题形态。整本目录给出引擎结合上下文接受的卷章及其原文范围。两者各有用途，计数不能直接换算为章节正确率。规则及边界详见 [引擎迁移覆盖表](../crates/engine/ENGINE_RULE_COVERAGE.md)。

### 双端界面与导入动效

Windows 和 Android 共用 `packages/cover_art` 的主题色、插画和快速模式导入组件。`BookArrival` 由新选定书稿的请求序号触发，不因恢复会话或切回快速模式重播。读取结束后可以跳过，读取失败时直接显示错误。系统禁用动画时不播放。

墨迹以选书触点或桌面拖放位置为起点，无坐标时从中心展开。`ImportArt` 在可用区域内绘制固定题字「去芜存菁，净字成书」，读取成功后再落下「净书阁」朱印。动画不读取书稿或简介，也不参与清理和导出。

## 输入和内存边界

Android 通过 `ACTION_SEND` 或 `ACTION_VIEW` 接收其他应用交给净书阁的单本 TXT、EPUB 或 DOCX。首次启动和应用已运行时的请求分别由 `MainActivity.onCreate` 与 `onNewIntent` 接收。

`crates/engine/src/ebook/archive.rs` 逐条索引 ZIP 中央目录，重名项也计入条目上限。EPUB 在实际读取重名路径时逐份比对解压内容，相同才复用，冲突时不以首份或末份代替。可选的封面、目录等资源也不能因失败回退而掩盖冲突。DOCX 在建立索引时即拒绝重名项。

`txt_inspection::with_decoded` 统一检查扩展名、普通文件类型和输入大小。文件元数据和受限读取都执行 256 MiB 上限。带 BOM 的 UTF-8、UTF-16 LE 或 BE 按声明严格解码，失败即返回错误。无 BOM 时先尝试 UTF-8，再回退到 GB18030。解码器不插入替换字符，合法的字节序列仍可能解出乱码。

按 CRLF、LF 或 CR 划分逻辑行。空文件为零行，末尾的换行不额外生成空行。NUL 原样保留并计数。整本文件入口 `structure::structure_txt` 和 `api::analyze_txt_book` 在建立行索引前另检查 4,194,304 行上限。超出时返回 `TooManyLines`，仍可在文件字节限额内单独运行 `inspect`。直接接收已解码字符串的 `structure::parse_book` 不承担文件读取和这两项限额检查。

解析期间内存中保有整本解码文本、行索引和候选事件。分卷与分章共享卷名前缀频率、可信裸编号和相应模式已识别的标题。桌面预览上限控制跨桥接传输量，解析仍覆盖全书。普通书稿的峰值内存与耗时随本机环境不同，按需实测。流式输入与极端内存评估留待后续实现；导出任务的进度轮询与取消标志见下文。

## 从文本到目录

1. `txt_inspection::inspect_decoded` 按原始逻辑行分别运行严格和宽松候选规则。宽松计数包含严格候选。它独立于整本目录流程，预览满后继续统计。
2. `structure::parse_book` 先按原始换行分行，再为识别构造视图。视图移除指定的零宽和方向控制字符，把不换行空格转成普通空格。即使某行只含不可见字符，也保留它的行号。带用户规则的场景走 `parse_book_with` / `structure_txt_with`：`structure::Exclusions` 是一组行级正则，命中整行的行仍留在原章正文里，但不参与章首、卷首判定。默认集合为空，因此不开规则时结果与 `parse_book` 完全一致。
3. `book_context` 判断裸编号是否有全书邻号、标题位置和后续正文支持。宽松识别还处理史书体例、类别序列、依赖缩进的无编号短标题和卷首目录匹配。`volume` 区分独立卷名和卷章同行，通过前缀及连号证据识别重复出现的卷名；显式卷/集前缀可携带较长的集名，避免把卷章同行误并成大章。`chapter_candidate` 拒绝纯日期行（如 `2011.11`）成为章节，并识别 `第X次 …（N）` 这类小节序列标题。`行首站名` 与粘连 `txt小说` 网址的清理护栏见清理规则文档。`第N章` 后无空格、标题 15–34 字且含逗号的粘连长标题（如 `第12章某标题，某副标题加长版！`）由 `recognize_glued_chapter` 交给分卷扫描，只在编号承接上一章（或全书开头 1–3 章）时提升为章首，正文里的短句或不连续编号仍留在正文。单字 `序`、`跋` 只有独立成行或后接空白/冒号时才算特殊章，特殊章标题拒绝英文 `? ! , ; .`。
4. `structure::segments` 估算卷章。卷名变化、独立卷首和有证据的编号回退可切卷。没有卷名且不足十章的首段并入下一段，后续不足三章的段落并入上一卷。最终只有一段或没有分段时，从首行建立一个未命名卷。
5. 严格估计少于五章、平均每章超过 120 个非空行，或严格结果里仍有超过 20,000 单元的超大章时，才并联跑一次宽松分卷。宽松估计必须不低于严格章数且不超过 `max(12, floor(非空行数 / 3))`；严格结果无超大章时沿用旧增长规则（严格已满五章则宽松须达 1.5 倍），有超大章时改为三条同时成立才采纳：超大章数不比严格多、章节数确有增加、碎片章不超过 `严格碎片数 + max(宽松章数 / 4, 4)`。`strict_count` 记录严格分段估计，`segment_loose` 记录选定的分卷模式。采纳宽松结果后，仍超 20,000 单元的章只用宽松标记在自己的行范围内局部重切，拆成多章且最大一章不超过原章 70% 时才替换；全书仅一章或没有标题时，按约 6000 字把整块正文切成连续编号的 `第N节` 兜底。少于 120 字且命中套话、目录残留的章，在相邻已保留章不短于 400 字时折叠进上一章。
6. `structure::accept` 在每个卷内重新判断章号、分隔线、跳号、漏号和重复标题。显式编号允许跳号，纯数字等形式需要更强的位置或连续性证据。当前章尚无正文时，距章首不超过四行且归一化后同名的编号标题计为重复标题。重复页眉与相邻重复章块另行计数。缺少有效正文的标题从目录折叠，原文仍在相邻范围内。`ParagraphPlan` 记录跳过的范围和页眉后的接句位置，供末卷的段落判断复用。
7. `structure::extras` 只处理末卷末尾连续的番外类章节。合计达到 10,000 个 UTF-16 单元且至少一章有三个合格子标题时，才将尾部重组为番外卷。引言及相邻子标题均保留。严格解析得到 1 至 59 章且存在至少 10,000 单元的长章时，允许沿用原卷界再做一次宽松分章。新结果须至少多五章，且过短、过长或形似列表的标题占比不超过 10%。因此最终分章模式 `loose` 可能与 `segment_loose` 不同。最后检查末章正文后的独立感言等标题。
8. `BookStructure::set_spans` 按最终卷章顺序单次遍历原文，补齐行和字节范围。`Decisions` 汇总重复页眉、接句、即时重复标题、重复块、漏号恢复、候选拒绝、空标题折叠、编号异常、可信裸编号命中和书末新增章节。`BookStructure::numbering()` 另按卷统计重复章号、缺章号、含重复的卷数、含缺口的卷数和首章不从 1 开始的卷数，只读不改目录；桌面书稿面板据此给出一条章号提示，`verify` 用同口径核对成品 `h1` 目录。`structure` 输出另附 `oversized_chapters` 诊断（`body_units` 严格大于 20,000），不改变分章；CLI 人类输出和桌面章节页会对特大单章给出警告，提示复核标题与缺失章界。桌面目录预览另带每章 `body_units` 与章节起始行的去空白原文 `heading`（目录按原文标题行显示并供查找），供“清理正文 → 超大章”逐章确认/切分。

## 人工确认与人工切分（2.0.0）

- 桌面“清理正文”新增“超大章”页：列出 `body_units > 20,000` 的章节；每章可“确认保留原文”“人工切分”，或“全部确认保留”。未确认且未切分的章节在导出前触发确认对话框，要求“去处理”或“全部确认保留并继续”。
- 人工切分先调用 `preview_large_lines` 读取正文页、`large_chapter_suggestions` 获取段落/空行均衡候选，再以 `preview_chapter_split` 校验“原章范围 + 切分行 + 新标题行”。通过后保存一条手工修订（原稿第 L 行 → `新标题行\n原第 L 行`）和精确两段字数；同一原章可多次切分、逐点撤销。
- 导出前的目录保护以 `map_outline` 判定：原卷名数量/顺序、原章标题/章号/移位后起点必须保持；只允许新增章节，且新章节起点必须是所选手工修订新插入的行。清理建议本身仍不能插入章节。卷首 `volumeStarts` 按原章索引映射到切分后的新索引；EPUB/AZW3/KFX 导航与 TXT 回读共用该结果。
- 复核方案版本 4 保存 `splits` 与 `largeConfirmed`；旧版本方案仍可载入。原稿文件保持只读。
- **批量方案**：`workflow/split_plan.rs` 实现 `large_chapter_split_plan(path,fingerprint,allowlist,chapter_index) -> SplitPlan`。`SplitPlan` 含 `mode/reason/cuts/segments/natural_candidates/natural_residual_over_20k/natural_cuts/paragraph_cuts/batch_valid`；`SplitCut` 含 `line/heading/replacement/preview/natural/units`。逐行权重按 `body_units` 归一，贪心求最少段数、二分最小上限做均衡；自然边界优先成组，长段内部段落补齐；`【…】`/`〔…〕`/`（一）`/序号列表/行内加标点的散文不作自然切点。方案一次性应用全部插入并 `map_outline` 验证，返回解析后的实际段长；`suggest` 失败回退段落，`both` 有自然标记时不静默改为段落，无自然标记时用段落方案；`keep` 不生成批量切点。
- `ChapterPreview` 增加 `oversized_mode`（`suggest`/`both`/`keep`）与 `oversized_reason`，由通用形态规则计算，不按书 ID 硬编码；桌面超大章行显示建议与原因，主次按钮随建议切换。切分对话框使用批量方案展示摘要/切点标签/正文行自然与段落标记，支持应用全部建议、仅应用自然切点、以及手动选行/改标题走单点 `preview_chapter_split` 校验；导出摘要与结果页计入人工切分数量。合成 3 章实测与用户视角见历史归档文档。

## 原文范围契约

`BookStructure` 保存卷列表以及全书行数、解码后 UTF-8 字节数、NUL 数（只统计正文，不含 EPUB/DOCX 内部图片锚点自带的 NUL）、模式和决策统计。每卷有起始行、卷首范围 `lead` 与章节列表。每章有标题、可空章号、可空的上下文规则标识、原文范围 `source` 和内部估算长度 `body_units`。特殊篇章可以没有章号。

| 字段 | 口径 |
| --- | --- |
| `input_bytes` | 源文件字节数，包含编码 BOM |
| `decoded_characters` | 候选诊断中的 Unicode 标量值数，去除编码 BOM，包含换行和 NUL |
| `decoded_utf8_bytes` | 去除编码 BOM 后，原始解码文本按 UTF-8 表示的总字节数 |
| `start_line .. end_line_exclusive` | 逻辑行从 1 开始，含起点，排除终点。全书终点为 `total_lines + 1` |
| `start_byte .. end_byte_exclusive` | 从 0 开始的解码文本 UTF-8 字节范围，含起点，排除终点。GB18030 或 UTF-16 文件需先按同一规则解码才能切片 |
| `body_units` | 供结构规则使用的 UTF-16 长度估算，尚未执行旧版完整正文清理，不能用作导出正文字数 |

按卷顺序连接每卷的 `lead` 和该卷所有 `source`，应能逐字节重建去除编码 BOM 后的解码文本，范围相邻且不重叠。卷首可以为空。第一卷的 `lead` 还包含检测到的卷起点之前的材料。章节范围从原始标题行开始，保留换行、被拒候选、重复页眉及折叠到相邻范围的行。没有可用章节时，文本仍由卷首范围覆盖。范围契约只保证解码文本可追溯，书稿语义、章界合理性和清理后的正文完整性需要另外验证。

## Flutter 桥接与独立 CLI

当前 `ENGINE_API_VERSION` 为 8。桥接失败返回 `EngineError { code, message }`，Flutter 根据 `code` 判断冲突，提示使用 `message`。CLI 的 JSON 格式保持不变。flutter_rust_bridge 生成器与运行依赖固定为 2.13.0。桌面行预览 API 核对指纹后返回指定正文行，并拒绝标题、分隔线、空行和保护词内容。另存任务接收建议修订、正文改写、接句和 `DesktopPlan`；`DesktopPlan` 除保留行、作者、封面和卷首外，还携带 `BookMetadata` 与 `LayoutPlan`（字号、行高、页边距、首行缩进、字体嵌入、正文目录页、自定义 CSS、阅读器排版 `reader_layout`、合并软换行 `merge_lines`、刷新标识 `refresh_identifier`、保留清洗后原书 CSS `preserve_source_css`）。CLI `export --plan plan.json` 使用同一份 `DesktopPlan` 字段（封面与字体按计划文件相对路径读取），计划 JSON 的 `schema_version` 必须为 1。手动修订与建议冲突时拒绝发布。任务异步执行，界面每 150 毫秒查询阶段，取消只设置该任务标志，最终状态由后台结果决定。保留 `export_book` 供无需进度的调用者使用。`DeskHome` 用请求序号和组件挂载状态拦截旧结果，切换书稿后已启动的分析任务仍会执行至结束。`ExportTask.run` 的输出扩展名决定 TXT、EPUB、AZW3 或 KFX；AZW3/KFX 由 `crates/engine/src/boko.rs` 通过编入引擎的 boko 0.6.0 库转换后发布。

| 入口 | 数据范围与显示策略 |
| --- | --- |
| `api::analyze_txt_book` → `TxtWorkspace` | 桌面异步调用，保留原函数名，按扩展名读取或提取三种格式，返回格式、文本指纹、候选诊断与目录摘要。候选预览 200 条。目录最多返回前 512 卷，按卷顺序合计最多 10,000 章。全书和逐卷计数取截断前结果。 |
| `OutlineWorkspace` | 在已返回的目录中显示章节表（标题按 `heading` 直接显示完整原文标题行，含“第N章”）、每章非空白字符数、卷表和卷名，支持按标题、原文标题或“第N章”等章号形式查找并设为卷首。超过预览上限时提示搜索范围。界面显示的末行 `end_line_inclusive` 等于原文范围的排除终点减一。 |
| `api::inspect_txt_book`、CLI `inspect` | 保留只做候选诊断的路径。Rust 默认预览 200 条，核心上限 2,000。CLI 默认 0，可用 `--preview N` 开启；CLI 对 TXT、EPUB、DOCX 均可用（EPUB/DOCX 检查提取的 UTF-8 文本行形候选）。JSON 阶段为 `line_candidates_only`。 |
| CLI `structure` | 逐本解析并输出，接受 TXT、EPUB、DOCX（EPUB 经 `workflow::structure_source` 使用 `source_book` 沿用原书导航目录）。`--json`（`schema_version = 2`）返回完整卷章范围和决策统计，没有桌面预览上限；`volumes[].chapters[].chapter_index` 为全书 0 起序号，`chapter_index_in_volume` 为卷内序号。默认省略卷名与章名，`--titles` 显式开启。JSON 阶段为 `book_structure`。 |
| `api::review_book`、CLI `review` | 重读并计算建议。桌面核对正文指纹，每次最多取 128 个完整建议行。CLI 默认隐藏原文，`--text` 显式展示。 |
| `api::export_book`、CLI `export` | 桌面按建议行接受或修订，CLI 支持默认保留、指定行或全部接受。输出扩展名或 `--format` 支持 `txt`、`epub`、`azw3`、`kfx`。导出返回实际输出文件的散列、字节数、应用条数和重新解析后的卷章数。 |

CLI 的批量 JSON 均带 `schema_version`（`inspect`、`headings` 等为 `1`，`structure` 为 `2`），按输入顺序输出 `results`。`inspect`、`structure`、`headings` 的 `error` 与 `lines`、`review`、`export` 一样含 `code` 与 `message`。每项含输入路径和 `result` 或 `error`，单本失败后继续其余输入。退出码 0 表示全部成功，1 表示文件或输出失败，2 表示参数错误。`inspect` 和 `structure` 不输出整段正文。输出中的路径和主动开启的标题预览可能包含隐私信息，回归脚本另行脱敏。

## 复核、排版与另存

`workflow::with_document` 把 TXT 解码文本或 `ebook::import` 提取的 EPUB、DOCX 文字交给同一解析管线。电子书行号针对提取文本。EPUB 按 OPF 的阅读顺序读取，DOCX 取主文档段落、表格与注文。包内资源只在内存中处理，限制解压量、XML 规模和引用范围。导出 EPUB/AZW3/KFX 时，EPUB 与 DOCX 的插图锚点、富样式、脚注与书签链接共用 `workflow` 的富内容映射与打包管线（EPUB 另继承封面与原目录树，DOCX 不继承封面；无富内容的纯文本 DOCX 仍走逐行 `data-jsg-lines` 路径），原书版式不作为导出模板，参见[格式说明](EBOOK_FORMATS.md)。

1. `fingerprint` 计算解码或提取后的 UTF-8 字节散列。桌面复核和导出均重读并核验，CLI 按行接受也要求指纹。只更换编码且文字与换行相同会产生同一指纹。
2. `cleanup::suggest` 排除已接受标题、保护词命中行、含 NUL 及超过 16 KiB 的行。建议始终保留原稿行号，每行至多一条。桌面按组加载，按窗口可见高度分页，选择以行号为键。跨组保留修订，未提交的手改在离开时提示。应用不同保护词会重新复核并清空旧决定。
3. `workflow::export` 重新计算建议，仅修改获准行。换行、NUL、重复行号或已无匹配的手动修订会被拒绝。替换为空表示连同行尾删除，其他行原样保留。修改后重新分章，拒绝空白结果。`workflow::outline_guard` 在建议阶段保护影响结构的分隔线，在导出时逐一校验回映后的卷章起点、标题与编号，发生变化时停止写出。
4. EPUB 3 由完整原文区间生成，包含卷前文字、导航与 NCX，并以 `data-eol` 保留换行。遇 XML 禁用字符时明确报错。TXT 直接写 UTF-8。TXT 与 EPUB 均在目标目录暂存，写完并同步后用 `persist_noclobber` 发布，不覆盖已有文件。
5. 批量另存先核对全部输入初始存在状态，逐本报告失败。选择和保护词只在当前复核中生效，默认不存储路径和正文。
6. GUI 的 EPUB 导出可携带作者、译者、出版社、ISBN、语言、分类、简介、封面、卷首调整和排版计划；排版会追加字体声明、字号、行高、页边距、首行缩进、正文目录页、自定义 CSS、阅读器排版（`standard`/`indent-css`/`no-indent`/`preserve`）、合并软换行与刷新标识。未设置或全零的默认计划保持原导出行为；桌面默认使用 `standard`。字体仅接受 TTF/OTF，字体大小与文件签名分别校验；自定义 CSS 限制在 64 KiB，校验前解码 CSS 转义并去除注释，拒绝 `@import` 与外部资源链接（仅允许相对路径、`#` 片段与 `data:`）；封面 PNG 校验签名、块顺序、CRC、IHDR 与 64 百万像素上限。封面额外写入 `cover.xhtml` 与 OPF `meta name="cover"`，作者写入 `aut` 角色。
7. 保留换行（及旧默认）下首行缩进在源稿行首空白的基础上追加，二者可能同时生效；`standard`/`indent-css`/`no-indent` 模式会去除源行首尾空白，`standard` 用全角空格实现缩进（首行缩进为 0 时默认 2 个，否则按十分之一 em 换算），`indent-css` 不插全角空格而在每个 `<p>` 的内联样式写 `text-indent:2em` 并以同名 CSS 兜底（供手动选择或需要内联缩进的阅读器使用），`no-indent` 不缩进。合并软换行（`merge_lines`）时，上一行以句末标点收尾、或下一行以全角空格、两个半角空格、制表符起首即另起段落，其余行接成一段。
8. AZW3、KFX 先按同一套书稿与 `DesktopPlan` 生成中间 EPUB。为规避 boko 0.6.0 的 KFX 目录项丢失问题，中间 EPUB 将卷前、卷和章的目标锚定到首个正文元素（`#chapter`），并让 nav/NCX 指向该元素；普通 EPUB 输出仍保持 `#start`。转换使用私有临时目录和隐藏控制台窗口，调用 `boko convert -q -t <格式> input.epub output.<格式>`；状态轮询期间检查宿主的取消回调，超时 300 秒会终止子进程。仅接受带 `BOOKMOBI`（AZW3）或 `CONT`（KFX）签名且不超过 512 MiB 的结果，成功后才用 `persist_noclobber` 发布。
9. boko 版本固定为 0.6.0，以 Rust 依赖（关闭默认 `cli` 特性、保留 `parallel`）编入引擎，桌面与安卓共用同一套进程内转换；源码归档、许可与固定文件哈希见 `third_party/boko/`，其中 `manifest.json` 记录许可与源码归档的 SHA-256。转换在内存中完成，不再需要外部程序、临时文件或环境变量；只有非空且以 `BOOKMOBI`（偏移 60）或 `CONT` 开头的结果才会被接受。boko 的导出是同步调用，进度只在开始前回报一次，因此转换阶段无法中途取消；转换失败、输出为空或格式不符均不留下最终目标文件。

## 核验与交付

合成测试逐段切片并重建原文。`tool/compare_txt_structure.py` 按输入 SHA-256 关联旧版报告，独立解码、检查每个区间并将旧版 LF 行号映射到物理行，再逐起点比较卷名散列、卷内章数、章名散列和章号。分卷模式、最终分章模式、页眉数、接句数、重复块数及折叠前接受数另行核对。官方目录的唯一整行匹配用于定位待复核行，详见 [回归与差异复核](REGRESSION_GUIDE.md)。

Windows 已验证 Flutter 3.50.3、Dart 3.14.3、Rust 1.100.1、MSVC 和 Windows SDK。`rust-toolchain.toml` 锁定 Rust 版本与组件。`tool/build_windows.ps1` 使用临时 ASCII 盘符规避中文路径构建问题，结束时解除脚本创建的映射。Debug 和 Release 使用对应配置的 DLL 做真实 FFI 测试，桥接冒烟同时导出 AZW3/KFX；构建脚本只把引擎 DLL 放入应用目录，boko 已编入该 DLL，不再有独立转换程序。桌面程序从可执行文件所在目录加载 `jingshuge_engine.dll`。

`tool/package_windows.ps1` 每次只生成一个图形界面与命令行合并版便携 ZIP（`jingshuge-版本-windows-x64-portable-with-cli.zip`），校验器允许单包目录且要求该包包含 CLI。脚本校验并携带 boko 官方源码归档、许可与来源记录；`verify_portable.py` 同时核对 boko 固定文件清单、许可证覆盖和项目许可索引。2.7.1 正式交付提供含 CLI 的 NSIS 安装包与免安装包，见[Windows 安装包说明](WINDOWS_INSTALLERS.md)。安装器使用桌面应用图标，自动识别已安装目录；检测到运行中的净书阁时先写入 `%APPDATA%\JingShuGe\update-stop.request` 让程序把当前工作流程写入 `session.json` 后退出，安装完成后以 `--resume-session` 启动并恢复流程。包内一致性、运行时冒烟、签名和实际窗口交互分别验收。实际升级、配置迁移和多机兼容性仍待验证。

## 能力边界

目前支持按行复核、手工改行与接句、手动卷首、书目信息、字体嵌入、排版、EPUB/AZW3/KFX 与 TXT 输出；引擎识别诗词和尾注，CLI 计划支持三级目录与章顶导航，圈码转章末注与简繁转换见 [CLI 指南](CLI.md)。外部 EPUB 默认保留原封面、插图原位、多级目录、常用富样式、脚注与内部链接（可选保留清洗后的原书 CSS）；DOCX 默认保留包内支持的插图原位、直接富格式、列表、表格、脚注与书签内部链接（不继承封面），其余文本类书稿按行与分章规则排版。KFX 已能导出未加密文件，并在合成样例中保留卷前/卷/章目录，但实体 Kindle、Fire、移动应用与长中文书冻结场景尚未验收，仍属实验性格式；评估背景见历史归档文档。Android 应用位于 apps/android/，与桌面端共享 Rust 引擎及生成桥接。当前支持 TXT / EPUB / DOCX 导入、章节预览（按原文标题行显示）、清理建议复核、书名与完整书目编辑、封面、按行手工修订、排版设置、会话保存与恢复、EPUB / AZW3 / KFX 导出和系统阅读器选择；不支持 TXT 导出，也不提供字体嵌入或自由 CSS 编辑。

## 导出检查与结构化复核

引擎 `cleanup/category.rs` 统一维护规则原因到稳定类别代码及展示标签的映射，`ReviewRow` 将 `category_code` / `category_label` 同时提供给 CLI 和生成桥接。`cleanup/anomaly.rs` 生成可复核的异常字符与疑似乱码行建议；原稿、标题、图片及结构保护继续生效。`packages/cleanup_review` 优先消费代码，旧数据缺少代码时才回退原因文本。GUI 默认采纳异常建议，用户可保留原文；CLI 全采纳选项仍是显式批量授权。

双端复用 `packages/cover_art/lib/export_preflight.dart` 的检查清单及汇总确认框，各端控制器先完整读取分页，再仅处理待确认行。桌面第二步通过现有 `ReviewFlow` 进入超大章检查，并读取同一确认/切分状态。安卓新增整行清理修订类型 `deleteLine`，沿用会话原有 `kind` / `line` / `replacement` 字段；旧会话仍可读取，原生导出仍执行既有人工修订和结构校验。

结构检查在桌面目录步骤内部切换视图，继续复用同一个 `ReviewFlowState`；返回目录及继续清理不重建修订或切分决定。Android `OutlineContents` 同时供目录独立页和主页原位展开使用。导出前确认采用共享选择控件，选择保留/清理后需再点确认；窄屏使用底部面板。双端普通文字预览共用阅读器包中的有界段落投影，并以真实 EPUB 输出回归验证。
