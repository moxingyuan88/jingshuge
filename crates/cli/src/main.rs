// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

use std::env;
use std::ffi::{OsStr, OsString};
use std::fs;
use std::io::{self, Write};
use std::path::PathBuf;
use std::process::ExitCode;

use jingshuge_engine::txt_inspection::MAX_PREVIEW;
use jingshuge_engine::{ENGINE_API_VERSION, engine_version};

mod ai_setup;
mod commands;
mod edit;
mod json_ascii;
mod reports;
mod verify;

/// Canonical command name printed in help and the machine-readable tool card.
/// The installed GUI also ships as `jingshuge.exe`, so examples never use the
/// bare `jingshuge` name.
pub(crate) const PROGRAM: &str = "jingshuge-cli";

const USAGE: &str = "净书阁命令行工具

用法
  jingshuge-cli --help [命令]    查看总用法或某个命令的用法
  jingshuge-cli --version
  jingshuge-cli capabilities [--json]
  jingshuge-cli ai-setup [--remove]
  jingshuge-cli inspect [--json] [--preview N] [--] <file>...
  jingshuge-cli structure [--json] [--titles] [--summary] [清理选项] [--] <file>...
  jingshuge-cli headings [--json] [清理选项] [--] <file>...
  jingshuge-cli lines [--json] --fingerprint 哈希 --start N [--count M] [--] <file>
  jingshuge-cli verify [--json] [--] <file>...
  jingshuge-cli audit [--json] [--] <file>...
  jingshuge-cli review [--json] [--text] [清理选项] [--] <file>...
  jingshuge-cli split-plan [--json] --fingerprint 哈希 --chapter 章节序号 [清理选项] [--] <file>
  jingshuge-cli export [--json] [清理与采纳] [修订] [--plan 计划.json] (--out 输出文件 | --out-dir 目录 --format txt|epub|azw3|kfx) [--] <file>...
  jingshuge-cli help [命令]

命令（inspect、structure、headings、lines、review、split-plan、export 均接受 TXT、EPUB、DOCX 输入）
  inspect     检查 TXT 编码与行数、行级章节候选；EPUB/DOCX 检查提取文本的行级候选（只读）。
  structure   按整本上下文分章分卷，EPUB 优先沿用原书目录（只读）；--titles 显示标题，--summary 只输出精简 JSON。
  headings    只读列出非标准章首复核候选；不改变默认分章和分卷。
  lines       按行号读取正文片段（只读，供人工切分和修订前查看）。
  review      复核 TXT、EPUB、DOCX 的清理建议与文本指纹；默认隐藏正文，--text 显示原文和替换内容。
  split-plan  为超过 2 万字的超大章给出切分建议（只读）。
  verify      检查 EPUB 的 ZIP、mimetype、OPF、导航、正文、封面、目录章号与残留；audit 同义（仅 EPUB）。
  export      另存为 TXT、EPUB、AZW3 或 KFX；默认不清理、不覆盖已有文件。

清理选项（review、structure、headings、split-plan、export 通用）
  structure 与 headings 接受以下全部选项用于与复核/导出一致的命令行；其中只有规则包 exclude 规则会改变卷章判定，其余选项经过校验但不影响结构结果。
  --protect 关键词        保护含关键词的整行，可重复。
  --ad-word 词组          自定义广告词（2–30 字），可重复。
  --allow-line 整行       整行白名单，可重复。
  --cleanup-rule 规则     逐行规则“查找 => 替换”或“/正则/标志 => 替换”，可重复。
  --rules-file 文件       逐行规则文本，或以 { 开头的 JSON 规则包。
  --watermarks            清理括号网址与站点尾缀水印。

export 的采纳与修订（详见 jingshuge-cli export --help）
  --apply-all 采纳全部建议；--accept 1,3 只采纳指定行；--keep 2,4 保留指定行不被自动采纳。
  --accept、--replace、--join、--insert-before、--rename-heading、--split 需要 review 给出的 --fingerprint。
  --replace 行号 文字 整行替换；--insert-before 行号 文字 在行前插入一行或多行（文字中的 \\n 表示换行）。
  --join 行号 与下一行接句；--rename-heading 行号 新标题 改写已识别的章名或卷名。
  --split 章节序号 行号 新标题 在超大章内插入新章标题行，切出新的章节。
  --volume-start 章节序号 卷名 从该章拆出新卷并命名（全书章节序号从 0 起，见 structure --json 的 chapter_index）。
  --volume-start-file 卷首.json 从 JSON 文件批量读取卷首命名（可用 [{\"chapter_index\":0,\"name\":\"卷一\"}] 或 [{\"index\":0,\"name\":\"卷一\"}] 或 [[0,\"卷一\"]]）。
  --plan 计划.json 使用与桌面端相同的导出计划（书目、封面、版式、卷首、章节清单）；注意：默认会采纳未列入 keep_lines 的清理建议！
  --no-cleanup / --metadata-only 只应用 --plan 的书目/封面/版式/卷首与显式手动修订，不自动采纳清理建议（不与 --apply-all/--accept 同用）。
  --sanitize-xml-controls[=remove|replace|report] 处理 XML 1.0 非法控制字符：remove 删除（默认，空格或 = 写值均可）、replace 替换为 U+FFFD、report 只统计不改动（遇非法字符导出仍会拒绝，并在错误信息给出统计）。行号不变，不改原文件。
  --out 按扩展名决定格式；--out-dir 已有目录加 --format 批量导出，默认文件名加 -整理；批内不同路径同名撞名时自动保留公共目录下的相对子目录或加短哈希，已存在的旧文件仍不覆盖。

EPUB 输入（.epub）
  指纹是提取后正文的 SHA-256；structure 的 chapter_index 按原书目录给出全书序号，可直接用于 --split/--volume-start/split-plan。
  导出 EPUB/AZW3/KFX 时默认继承原封面、原多级目录、插图、粗斜体/居中/引用/列表/表格/脚注与内部链接、未改动的书目字段，且默认不合并段落（merge_lines=false）；
  导出 TXT 时插图位置写为 [插图]。--plan 的 layout.preserve_source_css=true 可额外保留清洗后的原书 CSS（默认 false）。
  纯图片/固定版式 EPUB 无正文可提取时会明确报错，不会生成空书。

DOCX 输入（.docx）
  导出 EPUB/AZW3/KFX 时保留包内未加密的 PNG/JPG/GIF/WebP 插图原位（去重打包，独占段落成独立图段、行内图留在原处）、直接粗斜体/居中/引用/numPr 列表/表格（表头 tblHeader）、
  <w:br/> 软换行、脚注尾注 aside 与 noteref 回跳、书签内部链接（外链与失效书签只留文字）以及未在 --plan 中改动的书目字段；Heading 1–3/outlineLvl 0–2 分章并沿用导入文本的合成章序号。
  不继承原封面（--plan 的 cover 可指定 PNG）；默认 merge_lines=false（图片/软换行/富样式行始终不合并）。导出 TXT 时插图写为 [插图]、表格格间写为制表符。
  含图片锚点的行受保护不能手工改删；EMF/WMF/SVG/外链图片回退替代文字或〔插图〕；分式/上下标等复杂公式请先改写为普通文本。
  --progress 向标准错误打印阶段；--cancel-file 标记文件出现时停止（退出码 130）。
  多文件可用 --state-file 状态.json 保存批次状态，重启时加 --resume。

通用
  --json 输出结构化 JSON，可放在命令前或命令后。带 --json 的参数错误在标准输出给出
  {\"schema_version\":1,\"stage\":\"arguments\",\"error\":{\"code\":\"invalid_arguments\",\"message\":\"…\"}}。
  --json-ascii 隐含 --json，并把非 ASCII 字符转义为 \\uXXXX（纯 ASCII 输出，不受 Windows 控制台代码页影响）。
  --args-file 参数.json 从 UTF-8 JSON 字符串数组读取命令与参数（数组元素即 argv，含子命令名；不嵌套，上限 4 MiB；数组内写 --json 时命令行可同时写 --json，视为一次）。
  退出码：0 全部成功；1 文件或输出失败；2 参数错误；130 用户取消。
  -- 之后的参数都作为文件路径。AZW3/KFX 由内置 boko 0.6.0 转换，无需外部程序。
  安装版里的 jingshuge.exe 是图形界面；命令行请用 jingshuge-cli，或别名 jsg、txt2epub。";

const HELP_CAPABILITIES: &str = "jingshuge-cli capabilities [--json] [--json-ascii]
输出工具名片：命令、格式、退出码、标准 JSON Schema（plan_json_schema、rules_pack_json_schema）、计划与规则包说明、JSON 约定。--json-ascii 隐含 --json 并输出纯 ASCII 转义 JSON。";

const HELP_AI_SETUP: &str = "jingshuge-cli ai-setup [--remove]
仅 Windows：在专用 shim 目录（%LOCALAPPDATA%\\JingShuGe\\cli）生成 jingshuge-cli、jsg、txt2epub 转发脚本，把该 shim 目录加入当前用户 PATH，并注册 App Paths；同时清理旧版本留在 PATH 中的安装根目录。只改当前用户自己的设置，不改其他工具的配置文件；安装版每次安装自动执行并迁移旧 PATH，卸载时自动撤回。--remove 撤回这些设置。";

const HELP_INSPECT: &str = "jingshuge-cli inspect [--json] [--preview N] [--] <file>...
检查 TXT、EPUB、DOCX 的行数与行级章节候选。只读，不改动原文件。
  --preview N   显示至多 N 个候选标题，默认 0，上限 2000。
对 TXT 检查文件编码；对 EPUB/DOCX 检查提取后的 UTF-8 文本（encoding 为 utf8，input_bytes 为压缩包字节数），只看行形候选，章节目录请以 structure 为准。
nul_character_count 只统计正文中的 NUL 控制字符，不含 EPUB/DOCX 内部图片锚点。
宽松候选包含严格候选；候选数不能代替人工准确率评估。查看整本分章分卷请用 structure。";

const HELP_STRUCTURE: &str =
    "jingshuge-cli structure [--json] [--titles] [--summary] [清理选项] [--] <file>...
按整本上下文对 TXT、EPUB、DOCX 分章分卷，只读；EPUB 有可用导航目录时优先沿用原书卷章与标题，与 review/export 一致。
  --titles   显示默认隐藏的卷名和章节标题。
  --summary  只输出精简 JSON：volumes、diagnostics、oversized_chapters，不含重复的 book 明细。
  清理选项（--protect/--ad-word/--allow-line/--cleanup-rule/--rules-file/--watermarks）与 review/export 相同；其中只有规则包的 exclude 排除规则会改变卷章判定，其余选项仅校验格式。
  出错时 error.code：TXT 读取/解码失败为 read_failed、decode_failed 等；清理选项无效为 cleanup.invalid；EPUB/DOCX 其余引擎错误码见 docs/CLI.md。
  nul_character_count 只统计正文中的 NUL 控制字符，不含 EPUB/DOCX 内部图片锚点。
--json 的 schema_version 为 2；volumes[].chapters[].chapter_index 是全书章节序号（从 0 起，可直接用于 --split、--volume-start、split-plan --chapter），
chapter_index_in_volume 是卷内序号；oversized_chapters 为超过 2 万字的章节提示。";

const HELP_HEADINGS: &str = "jingshuge-cli headings [--json] [清理选项] [--] <file>...
对 TXT、EPUB 或 DOCX 只读列出两类非标准章首复核候选（固定前后缀中的中文序号、固定题干后的括号分节号）和缺号区间候选；不改变默认分章和分卷。
接受与 structure/review 相同的清理选项；其中只有规则包的 exclude 排除规则会改变候选判定。";

const HELP_LINES: &str =
    "jingshuge-cli lines [--json] --fingerprint 哈希 --start N [--count M] [--] <file>
按行号读取正文片段（只读），用于人工切分和修订前查看原文。
  --fingerprint 哈希   review 返回的 64 位十六进制文本指纹。
  --start N           起始行号（从 1 开始）。
  --count M           读取行数，默认 50，范围 1–200。
返回 start_line 与 lines；单行超过 16 KiB 或范围超出书稿时报错。
出错时 error.code 为引擎错误码（如 input.not_found、input.changed、input.decode_failed、cleanup.invalid、engine.failed）。";

const HELP_VERIFY: &str = "jingshuge-cli verify [--json] [--] <file>...
只读检查 EPUB 的 ZIP、mimetype、OPF、资源清单、导航、NCX、书目、阅读顺序、正文、封面、目录章号连续性和常见残留。
返回 valid、checks、chapters、volumes、leftovers、numbering_missing、numbering_duplicates、warnings、errors。章号缺口与重复只作提示，不影响 valid。audit 与其同义。
volumes 为成品中带 epub:type=\"part\" 的卷分区页数（无显式卷页时为 0），不等同于 export 回执的 volumes（分卷数，含隐式第一卷）。
verify 的每项结果不使用 error.code；失败时 valid 为 false 并在 errors[] 给出中文原因。";

const HELP_REVIEW: &str = "jingshuge-cli review [--json] [--text] [清理选项] [--] <file>...
对 TXT、EPUB 或 DOCX 生成正文清理建议和文本指纹（只读）。
  --text          显示建议涉及的原文和替换内容；不带时隐藏正文。
  --protect/--ad-word/--allow-line/--cleanup-rule/--rules-file/--watermarks 见总帮助。
--json 返回 fingerprint、volumes、chapters、total、rows[line, reason, delete_line, original, replacement]。
出错时 error.code 为 review_failed。";

const HELP_SPLIT_PLAN: &str = "jingshuge-cli split-plan [--json] --fingerprint 哈希 --chapter 章节序号 [清理选项] [--] <file>
为超过 2 万字的超大章给出平衡切分建议（只读）。
  --fingerprint 哈希   review 返回的 64 位十六进制文本指纹。
  --chapter 章节序号   全书章节序号（从 0 起，见 structure --json 的 chapter_index；与 --split 的第一个参数相同）。
返回 mode、reason、cuts[line, heading, preview, natural, units]、segments 与 batch_valid。
清理选项与 review/export 相同，规则包的 exclude 排除规则会同时用于切分规划与导出校验。
出错时 error.code 为引擎错误码（如 input.not_found、input.changed、cleanup.invalid、engine.failed）。
采纳切分时把每个 cut 作为 export 的 --split 章节序号 行号 新标题 参数；导出会重新校验。";

const HELP_EXPORT: &str = "jingshuge-cli export [--json] [清理与采纳] [修订] [--title 书名] [--plan 计划.json] (--out 输出文件 | --out-dir 已有目录 --format txt|epub|azw3|kfx) [--] <file>...
清理并另存为 UTF-8 TXT、EPUB 3、AZW3 或 KFX；默认保留每一行，不覆盖已有文件。输入支持 TXT、EPUB、DOCX。

清理与采纳
  默认不清理。--apply-all 采纳全部建议；--accept 1,3 只采纳指定行号；--keep 2,4 在自动采纳或计划模式下保留指定行号。
  --protect/--ad-word/--allow-line/--cleanup-rule/--rules-file/--watermarks 见总帮助。
  --fingerprint 哈希  review 给出的指纹（提取后正文的 SHA-256）；--accept 与改行/改标题/切分修订都需要它（--volume-start 单独使用可不带），书稿内容变化会被拒绝。

修订（行号指解码或提取后的原稿行号，从 1 开始）
  --replace 行号 文字        整行替换。文字可含 \\n 换行，从而把一行拆成多行或插入新内容。
  --insert-before 行号 文字  在指定行（须为可编辑正文行）前插入一行或多行；文字中的 \\n 表示换行。
  --join 行号                与下一行接句。
  --rename-heading 行号 新标题  改写已识别的章名或卷名；卷名需带完整卷标。
  --split 章节序号 行号 新标题  在超大章（超过 2 万字）的指定行前插入新章标题行，切分出新的章节（章节序号从 0 起，为全书序号）。
  --volume-start 章节序号 卷名  从该章拆出新卷并命名（章节序号从 0 起，为全书序号；只调整分卷不改行号，单独使用可不传 --fingerprint）。

EPUB 输入
  导出 EPUB/AZW3/KFX 默认保留原封面（未自选封面时按原格式字节写回）、原多级目录、插图原位、粗斜体/居中/引用/列表/表格与表格单元格（TXT 导出转为制表符）、
  脚注 aside 与内部链接（重写到新页锚点，坏链退化为纯文本）以及未在 --plan 中改动的书目字段；默认 merge_lines=false，不合并段落。
  导出 TXT 时插图写为 [插图]、表格格间写为制表符。含图片锚点的行受保护，不能手工改删；纯图片 EPUB 报明确错误。

DOCX 输入
  导出 EPUB/AZW3/KFX 默认保留包内 PNG/JPG/GIF/WebP 插图原位（去重打包）、直接粗斜体/居中/引用/numPr 列表/表格（表头 tblHeader）、
  软换行 <br/>、脚注尾注 aside 与 noteref、书签内部链接（外链与失效书签只留文字）以及未改动的书目字段；不继承原封面（--plan 的 cover 可指定 PNG）。
  导出 TXT 同样把插图写为 [插图]、表格格间写为制表符；含图片锚点的行不能手工改删；复杂公式需先在 Word 改写为普通文本。
  --plan 的 cover 对 DOCX 用于指定封面（支持 PNG、JPEG、WebP）；layout.preserve_source_css 的原书 CSS 仅 EPUB 有，不影响 DOCX 直接格式保留。

导出计划（--plan 计划.json）
  与桌面端相同的 JSON：schema_version 为 1；字段 schema_version、title、author、keep_lines、cover(PNG/JPEG/WebP)、volume_starts、chapters、metadata、layout。
  注意：计划默认采纳未列入 keep_lines 的清理建议；只想改书目/封面/版式/卷名而一字不改清理正文时，请加 --no-cleanup（或 --metadata-only）。
  计划中的 cover 支持 PNG（原字节嵌入）与 JPEG/WebP（自动转 PNG），≤16 MiB；相对路径按计划文件所在目录解析，读取失败报错带绝对路径与原因。
  --no-cleanup / --metadata-only：保留所有清理建议涉及的行，仅应用计划的元数据、封面、版式、volume_starts 及显式修订（不能与 --apply-all/--accept 同用）。
  layout.preserve_source_css=true 额外保留清洗后的原书 CSS（默认 false，仅 EPUB 输入生效）。
  完整的字段与取值见 jingshuge-cli capabilities --json 或 docs/CLI.md。

XML 控制字符净化与分卷批量命名
  --sanitize-xml-controls[=remove|replace|report]：处理解码后正文中的 XML 1.0 非法控制字符（如 U+0000–0008、U+000B、U+000C、U+000E–001F、U+FFFE、U+FFFF，不含制表/换行/回车）。
    不带值默认 remove（删除）；replace 替换为 U+FFFD；report 只统计不修改（若含非法字符导出 EPUB 仍拒绝，错误信息附统计与样例行号）。
    只处理内存中的文本，绝不改原稿；不删除换行符，行号保持与原稿一致。回执 xml_sanitization 给出 mode、total、modified、by_codepoint、sample_lines；source_hash 仍是原稿文本指纹。
  --volume-start-file 文件.json：从 UTF-8 JSON 文件读取卷首数组，支持 [{\"chapter_index\":0,\"name\":\"卷一\"}]（chapter_index 也可写 index）或 [[0,\"卷一\"]]。
    文件内序号不可重复；与 --volume-start 同用时 --volume-start 覆盖同序号项。卷首参数限单输入使用，无需 --fingerprint。

输出与批次
  --out 输出文件 仅接受一个输入，格式由扩展名决定；--title 指定书名（EPUB/DOCX 输入省略时优先用原书书名）。
  --out-dir 已有目录 --format txt|epub|azw3|kfx 批量导出，默认文件名加 -整理；同一批不同输入（不同子目录同名或同名不同扩展）撞名时，自动保留公共父目录下的相对子目录，仍撞名则追加短哈希；已存在的同名文件仍拒绝覆盖。
  回执计数：applied 为本次应用的修订总行数（cleanup_applied + manual_applied）；cleanup_applied 是清理建议应用数，manual_applied 是手动修订按受影响原稿行去重的计数（--join 合并两行计 2，--replace/--insert-before/--rename-heading 单行计 1）。oversized_chapter_count 为导出成品中仍超过 2 万 UTF-16 单元的超大章数量（--split 后按最终结构重算）；source_oversized_chapter_count 为清理与修订前源稿的超大章数量。output_hash 是本次输出文件字节的 SHA-256；EPUB 的 dcterms:modified 取当前 UTC 秒，跨秒重复导出同一书稿时 output_hash 可能不同。
  --progress 向标准错误打印批次序号和阶段；--cancel-file 停止标记出现时退出码 130。
  --state-file 状态.json 保存批次状态（须同时用 --json），重启时加 --resume。状态/恢复失败时退出码 1，--json 下在标准输出给出 {schema_version, stage:\"book_export\", results:[], error:{code, message}}（code 为 state_mismatch、state_corrupt、state_io 或 state_exists）。
  别名：export_edit、export-edit 是 export 的等价别名，可用 export_edit --help 查看本帮助。

示例
  jingshuge-cli review --json --text 书稿.txt
  jingshuge-cli export --json --accept 3,5 --fingerprint <指纹> --out 选定修改.txt 书稿.txt
  jingshuge-cli export --json --fingerprint <指纹> --rename-heading 8 \"第8章 新章名\" --volume-start 12 下卷 --out 新书.epub 书稿.txt
  jingshuge-cli export --json --fingerprint <指纹> --split 3 120 \"第4章 新章\" --out 新书.epub 书稿.txt
  jingshuge-cli export --json --plan 计划.json --out 成品.epub 书稿.txt
  jingshuge-cli export --json --out 整理后.epub 原书.epub";

const HELP_TOPICS: &[(&str, &str)] = &[
    ("capabilities", HELP_CAPABILITIES),
    ("ai-setup", HELP_AI_SETUP),
    ("inspect", HELP_INSPECT),
    ("structure", HELP_STRUCTURE),
    ("headings", HELP_HEADINGS),
    ("lines", HELP_LINES),
    ("verify", HELP_VERIFY),
    ("audit", HELP_VERIFY),
    ("review", HELP_REVIEW),
    ("split-plan", HELP_SPLIT_PLAN),
    ("export", HELP_EXPORT),
    ("export_edit", HELP_EXPORT),
    ("export-edit", HELP_EXPORT),
];

fn topic_help(topic: &str) -> Option<&'static str> {
    HELP_TOPICS
        .iter()
        .find(|(name, _)| *name == topic)
        .map(|(_, text)| *text)
}

#[derive(Debug, Eq, PartialEq)]
enum Command {
    Help { topic: Option<String> },
    Version,
    Capabilities { json: bool },
    AiSetup { remove: bool },
    Inspect(InspectOptions),
    Structure(StructureOptions),
    Headings(HeadingOptions),
    Verify(VerifyOptions),
    Lines(edit::LinesOptions),
    SplitPlan(edit::SplitPlanOptions),
    Workflow(Box<commands::Options>),
}

#[derive(Debug, Eq, PartialEq)]
struct InspectOptions {
    json: bool,
    max_preview: usize,
    files: Vec<PathBuf>,
}

#[derive(Debug, Eq, PartialEq)]
struct StructureOptions {
    json: bool,
    titles: bool,
    summary: bool,
    protect: Vec<String>,
    files: Vec<PathBuf>,
}

#[derive(Debug, Eq, PartialEq)]
struct HeadingOptions {
    json: bool,
    protect: Vec<String>,
    files: Vec<PathBuf>,
}

#[derive(Debug, Eq, PartialEq)]
struct VerifyOptions {
    json: bool,
    files: Vec<PathBuf>,
}

fn main() -> ExitCode {
    let stdout = io::stdout();
    let stderr = io::stderr();
    ExitCode::from(run(
        env::args_os().skip(1),
        &mut stdout.lock(),
        &mut stderr.lock(),
    ))
}

/// True when `--json` (or `--json-ascii`) appears before a `--` separator, so
/// argument errors can still be reported as one JSON object on standard output.
fn wants_json(arguments: &[OsString]) -> bool {
    arguments
        .iter()
        .take_while(|argument| *argument != "--")
        .any(|argument| argument == "--json" || argument == "--json-ascii")
}

const ARGS_FILE_LIMIT: u64 = 4 * 1024 * 1024;

fn read_args_file(path: &OsStr) -> Result<Vec<OsString>, String> {
    let text_path = path
        .to_str()
        .ok_or("--args-file 的参数文件路径必须是有效文本。")?;
    let metadata = fs::metadata(text_path)
        .map_err(|error| format!("无法读取 --args-file 参数文件（{text_path}）：{error}。"))?;
    if !metadata.is_file() || metadata.len() > ARGS_FILE_LIMIT {
        return Err(format!(
            "--args-file 参数文件无效或超过 {ARGS_FILE_LIMIT} 字节上限（{text_path}）。"
        ));
    }
    let raw = fs::read_to_string(text_path).map_err(|error| {
        format!("--args-file 参数文件不是有效 UTF-8 文本（{text_path}）：{error}。")
    })?;
    let tokens: Vec<String> =
        serde_json::from_str(raw.trim_start_matches('\u{feff}')).map_err(|error| {
            format!("--args-file 参数文件须为 JSON 字符串数组（{text_path}）：{error}。")
        })?;
    if tokens.iter().any(|token| token == "--args-file") {
        return Err("--args-file 不支持在参数文件内嵌套指定。".into());
    }
    Ok(tokens.into_iter().map(OsString::from).collect())
}

/// Expand `--args-file` in place and normalize `--json-ascii` (which implies
/// `--json`) before the command parser runs. Relative paths inside an args file
/// resolve against the current working directory, just like inline arguments.
fn prepare_arguments(arguments: Vec<OsString>) -> Result<(Vec<OsString>, bool), String> {
    let mut expanded = arguments;
    let positions: Vec<usize> = expanded
        .iter()
        .enumerate()
        .take_while(|(_, argument)| *argument != "--")
        .filter(|(_, argument)| *argument == "--args-file")
        .map(|(index, _)| index)
        .collect();
    if positions.len() > 1 {
        return Err("--args-file 不能重复指定。".into());
    }
    if let Some(&position) = positions.first() {
        let file_arg = expanded
            .get(position + 1)
            .cloned()
            .ok_or("--args-file 后需要参数文件路径。")?;
        if file_arg.is_empty() || file_arg.to_string_lossy().starts_with('-') {
            return Err("--args-file 后需要有效的参数文件路径，而不是空值或其他选项。".into());
        }
        // `--json`/`--json-ascii` on the command line and inside the args file
        // mean the same single request; keep only one so flags from both
        // sources can be combined freely. Duplicates within either source
        // still fail as before.
        let outer_tokens: Vec<&OsString> = expanded[..position]
            .iter()
            .chain(expanded[position + 2..].iter())
            .take_while(|argument| *argument != "--")
            .collect();
        let outer_json = outer_tokens.iter().any(|argument| *argument == "--json");
        let outer_ascii = outer_tokens
            .iter()
            .filter(|argument| **argument == "--json-ascii")
            .count();
        let mut tokens = read_args_file(&file_arg)?;
        let inner_ascii = tokens
            .iter()
            .filter(|token| *token == "--json-ascii")
            .count();
        if outer_ascii > 1 || inner_ascii > 1 {
            return Err("--json-ascii 不能重复指定。".into());
        }
        if outer_json && let Some(index) = tokens.iter().position(|token| token == "--json") {
            tokens.remove(index);
        }
        if outer_ascii == 1
            && inner_ascii == 1
            && let Some(index) = tokens.iter().position(|token| token == "--json-ascii")
        {
            tokens.remove(index);
        }
        expanded.splice(position..position + 2, tokens);
    }

    let mut ascii = false;
    let mut result = Vec::with_capacity(expanded.len());
    let mut paths_only = false;
    for argument in expanded {
        if !paths_only && argument == "--" {
            paths_only = true;
            result.push(argument);
        } else if !paths_only && argument == "--json-ascii" {
            if ascii {
                return Err("--json-ascii 不能重复指定。".into());
            }
            ascii = true;
        } else {
            result.push(argument);
        }
    }
    if ascii && !wants_json(&result) {
        result.insert(0, OsString::from("--json"));
    }
    Ok((result, ascii))
}

#[allow(clippy::too_many_lines)]
fn parse_arguments(arguments: impl IntoIterator<Item = OsString>) -> Result<Command, String> {
    let mut arguments: Vec<OsString> = arguments.into_iter().collect();
    let mut leading_json = false;
    while arguments
        .first()
        .is_some_and(|argument| argument == "--json")
    {
        leading_json = true;
        arguments.remove(0);
    }
    let Some(command) = arguments.first().cloned() else {
        return if leading_json {
            Err("--json 后缺少命令。".into())
        } else {
            Ok(Command::Help { topic: None })
        };
    };
    let mut rest: Vec<OsString> = arguments[1..].to_vec();
    if leading_json {
        if matches!(
            command.to_str(),
            Some("help" | "--help" | "-h" | "--version" | "-V" | "ai-setup")
        ) {
            return Err("--json 只能用于支持 JSON 输出的命令。".into());
        }
        rest.insert(0, OsString::from("--json"));
    }
    if command == "--help" || command == "-h" {
        return match rest.as_slice() {
            [] => Ok(Command::Help { topic: None }),
            [topic] => {
                let topic = topic.to_string_lossy();
                if topic_help(&topic).is_some() {
                    Ok(Command::Help {
                        topic: Some(topic.into_owned()),
                    })
                } else {
                    Err(format!("未知帮助主题：{topic}。"))
                }
            }
            _ => Err("--help 只能单独使用，或后跟一个命令名。".into()),
        };
    }
    if command == "--version" || command == "-V" {
        return if rest.is_empty() {
            Ok(Command::Version)
        } else {
            Err("版本参数必须单独使用。".into())
        };
    }
    if command == "help" {
        return match rest.as_slice() {
            [] => Ok(Command::Help { topic: None }),
            [topic] => {
                let topic = topic.to_string_lossy();
                if topic_help(&topic).is_some() {
                    Ok(Command::Help {
                        topic: Some(topic.into_owned()),
                    })
                } else {
                    Err(format!("未知帮助主题：{topic}。"))
                }
            }
            _ => Err("help 只能后跟一个命令名。".into()),
        };
    }
    if let Some(name) = command.to_str() {
        let asks_help = matches!(rest.as_slice(), [flag] if flag == "--help" || flag == "-h")
            || matches!(
                rest.as_slice(),
                [json, flag] if json == "--json" && (flag == "--help" || flag == "-h")
            );
        if asks_help {
            if topic_help(name).is_some() {
                return Ok(Command::Help {
                    topic: Some(name.to_owned()),
                });
            }
            return Err(format!("未知帮助主题：{name}。"));
        }
    }
    if command == "capabilities" || command == "--capabilities" {
        let mut json = false;
        for argument in rest {
            if argument == "--json" && !json {
                json = true;
            } else {
                return Err(format!(
                    "capabilities 仅支持可选的 --json，收到：{}。",
                    argument.to_string_lossy()
                ));
            }
        }
        return Ok(Command::Capabilities { json });
    }
    if command == "ai-setup" {
        let mut remove = false;
        for argument in rest {
            if argument == "--remove" && !remove {
                remove = true;
            } else {
                return Err(format!(
                    "ai-setup 仅支持可选的 --remove，收到：{}。",
                    argument.to_string_lossy()
                ));
            }
        }
        return Ok(Command::AiSetup { remove });
    }
    let Some(name) = command.to_str() else {
        return Err("未知命令。使用 jingshuge-cli --help 查看全部命令。".into());
    };
    if !matches!(
        name,
        "inspect"
            | "structure"
            | "headings"
            | "verify"
            | "audit"
            | "review"
            | "export"
            | "export_edit"
            | "export-edit"
            | "lines"
            | "split-plan"
    ) {
        let shown = command.to_string_lossy();
        return Err(if name.starts_with('-') {
            format!("未知选项：{shown}。使用 {PROGRAM} --help 查看全部命令。")
        } else {
            format!("未知命令：{shown}。使用 {PROGRAM} --help 查看全部命令。")
        });
    }
    match name {
        "review" => commands::parse(false, rest.into_iter())
            .map(|options| Command::Workflow(Box::new(options))),
        "export" | "export_edit" | "export-edit" => commands::parse(true, rest.into_iter())
            .map(|options| Command::Workflow(Box::new(options))),
        "lines" => edit::parse_lines(rest.into_iter()).map(Command::Lines),
        "split-plan" => edit::parse_split_plan(rest.into_iter()).map(Command::SplitPlan),
        _ => parse_files(name, rest.into_iter()),
    }
}

fn parse_files(
    command: &str,
    arguments: impl Iterator<Item = OsString>,
) -> Result<Command, String> {
    let mut files = Vec::new();
    let mut json = false;
    let mut titles = false;
    let mut summary = false;
    let mut preview: Option<usize> = None;
    let mut protect = Vec::new();
    let mut paths_only = false;
    let mut arguments = arguments.peekable();
    while let Some(argument) = arguments.next() {
        if argument == OsStr::new("") {
            return Err("文件路径不能为空。".into());
        } else if paths_only {
            files.push(PathBuf::from(argument));
        } else if argument == "--" {
            paths_only = true;
        } else if argument == "--json" {
            if json {
                return Err("--json 不能重复指定。".into());
            }
            json = true;
        } else if command == "structure" && argument == "--titles" {
            if titles {
                return Err("--titles 不能重复指定。".into());
            }
            titles = true;
        } else if command == "structure" && argument == "--summary" {
            if summary {
                return Err("--summary 不能重复指定。".into());
            }
            summary = true;
        } else if command == "inspect" && argument == "--preview" {
            if preview.is_some() {
                return Err("--preview 不能重复指定。".into());
            }
            let value = arguments.next().ok_or("--preview 后需要预览数量。")?;
            let value = value.to_str().ok_or("预览数量必须是 0 到 2000 的整数。")?;
            if value.is_empty() || !value.bytes().all(|byte| byte.is_ascii_digit()) {
                return Err("预览数量必须是 0 到 2000 的整数。".into());
            }
            let limit = value
                .parse()
                .map_err(|_| "预览数量必须是 0 到 2000 的整数。".to_string())?;
            if limit > MAX_PREVIEW {
                return Err("预览数量不能超过 2000。".into());
            }
            preview = Some(limit);
        } else if argument.to_string_lossy().starts_with('-') {
            if matches!(command, "structure" | "headings") {
                let flag = argument.to_string_lossy().into_owned();
                if commands::parse_cleanup_option(&flag, &mut arguments, &mut protect)? {
                    continue;
                }
            }
            return Err(format!(
                "未知选项：{}。以连字符开头的文件名请放在 -- 后。",
                argument.to_string_lossy()
            ));
        } else {
            files.push(PathBuf::from(argument));
        }
    }
    if files.is_empty() {
        return Err(if command == "verify" || command == "audit" {
            "verify/audit 至少需要一个 EPUB 文件。".into()
        } else {
            format!("{command} 至少需要一个 TXT、EPUB 或 DOCX 文件。")
        });
    }
    if command == "structure" {
        Ok(Command::Structure(StructureOptions {
            json,
            titles,
            summary,
            protect,
            files,
        }))
    } else if command == "headings" {
        Ok(Command::Headings(HeadingOptions {
            json,
            protect,
            files,
        }))
    } else if command == "verify" || command == "audit" {
        Ok(Command::Verify(VerifyOptions { json, files }))
    } else {
        Ok(Command::Inspect(InspectOptions {
            json,
            max_preview: preview.unwrap_or(0),
            files,
        }))
    }
}

/// Machine-readable tool card. AI assistants that found the binary consume
/// this instead of guessing flags from the long help text.
#[allow(clippy::too_many_lines)]
fn capabilities_json() -> String {
    let docs_base = format!(
        "https://github.com/moxingyuan88/jingshuge/blob/v{}/docs",
        env!("CARGO_PKG_VERSION")
    );
    serde_json::json!({
        "tool": "净书阁",
        "binary": "jingshuge-cli.exe",
        "aliases": ["jingshuge-cli", "jsg", "txt2epub"],
        "gui_note": "安装版同目录的 jingshuge.exe 是图形界面，命令行请用 jingshuge-cli（短别名 jsg）或 txt2epub。",
        "version": env!("CARGO_PKG_VERSION"),
        "summary": "本机书稿整理与格式转换：TXT、EPUB、DOCX 转为 EPUB 3、AZW3、KFX 或 UTF-8 TXT。",
        "input_formats": ["txt", "epub", "docx"],
        "output_formats": ["epub", "azw3", "kfx", "txt"],
        "stdout_encoding": "utf-8",
        "json_flag": "--json",
        "json_ascii_flag": "--json-ascii",
        "json_ascii_note": "隐含 --json，非 ASCII 字符转义为 \\uXXXX，输出纯 ASCII；适合默认使用 GBK 控制台解码的 Windows PowerShell 5.1。",
        "args_file": "--args-file 参数.json",
        "args_file_note": "UTF-8 JSON 字符串数组（含子命令名在内的完整 argv），大小上限 4 MiB，不嵌套；数组内相对路径按当前工作目录解析。数组内写 --json 时命令行可同时写 --json，视为同一次请求；--json-ascii 隐含 --json 并输出纯 ASCII。",
        "json_flag_position": "--json 与 --json-ascii 均可放在命令前或命令后（--json-ascii 隐含 --json）。",
        "exit_codes": {
            "0": "全部成功",
            "1": "文件或输出失败",
            "2": "参数错误",
            "130": "用户取消"
        },
        "reader_profiles": ["generic", "wechat", "zhangyue", "qqreader", "duokan", "migu", "readest", "kobo"],
        "workflow": [
            "jingshuge-cli structure --json --titles 书稿.txt",
            "jingshuge-cli review --json --text 书稿.txt",
            "jingshuge-cli lines --json --fingerprint <指纹> --start 1 --count 50 书稿.txt",
            "jingshuge-cli export --json --fingerprint <指纹> --apply-all --out 成品.epub 书稿.txt",
            "jingshuge-cli verify --json 成品.epub"
        ],
        "commands": [
            {
                "name": "capabilities",
                "usage": "jingshuge-cli capabilities --json",
                "purpose": "输出本能力清单（--json-ascii 输出纯 ASCII 转义版本）"
            },
            {
                "name": "inspect",
                "usage": "jingshuge-cli inspect --json 书稿.txt",
                "input_formats": ["txt", "epub", "docx"],
                "purpose": "检查行级章节候选与行数（TXT 另报文件编码；EPUB/DOCX 报提取文本的行级候选，整本目录请看 structure）"
            },
            {
                "name": "structure",
                "usage": "jingshuge-cli structure --json --titles 书稿.txt",
                "input_formats": ["txt", "epub", "docx"],
                "purpose": "分章分卷（EPUB 优先沿用原书目录，只读）；--summary 输出精简 JSON；volumes[].chapters[].chapter_index 为全书序号（从 0 起），可直接供 --split、--volume-start、split-plan 使用；接受与 review/export 相同的清理选项，其中仅规则包 exclude 影响卷章判定"
            },
            {
                "name": "headings",
                "usage": "jingshuge-cli headings --json 书稿.txt",
                "input_formats": ["txt", "epub", "docx"],
                "purpose": "列出非标准章首复核候选（TXT/EPUB/DOCX，只读）；接受清理选项，其中仅规则包 exclude 影响候选判定"
            },
            {
                "name": "lines",
                "usage": "jingshuge-cli lines --json --fingerprint <指纹> --start 1 --count 50 书稿.txt",
                "input_formats": ["txt", "epub", "docx"],
                "purpose": "按行号读取正文片段（只读，最多 200 行）"
            },
            {
                "name": "review",
                "usage": "jingshuge-cli review --json --text 书稿.txt",
                "input_formats": ["txt", "epub", "docx"],
                "purpose": "生成清理建议与文本指纹；默认隐藏正文，--text 显示原文与替换"
            },
            {
                "name": "split-plan",
                "usage": "jingshuge-cli split-plan --json --fingerprint <指纹> --chapter 0 书稿.txt",
                "input_formats": ["txt", "epub", "docx"],
                "purpose": "为超过 2 万字的超大章给出切分建议；cuts[].line 与 heading 可直接用于 export --split；清理选项中的规则包 exclude 会同步影响切分规划与导出校验"
            },
            {
                "name": "verify",
                "usage": "jingshuge-cli verify --json 成品.epub",
                "input_formats": ["epub"],
                "purpose": "检查 EPUB 结构、导航、封面、章号与残留（audit 同义）；volumes 为带 epub:type=\"part\" 的卷分区数（无显式卷页为 0），不等同于 export 回执的 volumes（分卷数）"
            },
            {
                "name": "export",
                "usage": "jingshuge-cli export --json --apply-all --out-dir out --format epub 书稿.txt",
                "input_formats": ["txt", "epub", "docx"],
                "aliases": ["export_edit", "export-edit"],
                "purpose": "清理并转换为 EPUB、AZW3、KFX 或 TXT；--plan 使用与桌面端相同的导出计划；EPUB/DOCX 输入默认保留插图/富样式/脚注与内部链接（EPUB 另继承封面与原目录）"
            },
            {
                "name": "export_edit",
                "alias_of": "export",
                "usage": "jingshuge-cli export_edit --json --fingerprint <指纹> --rename-heading 8 \"第8章 新名\" --volume-start 12 下卷 --out 新书.epub 书稿.txt",
                "input_formats": ["txt", "epub", "docx"],
                "purpose": "export 的等价别名（export-edit 亦可），可用 export_edit --help 查看帮助：--replace、--insert-before、--join、--rename-heading、--split、--volume-start 可与 --plan、--apply-all、--accept、--keep 组合"
            },
            {
                "name": "ai-setup",
                "usage": "jingshuge-cli ai-setup",
                "purpose": "Windows：在专用 shim 目录生成 jingshuge-cli/jsg/txt2epub 转发脚本加入用户 PATH，注册 App Paths 并清理旧安装目录 PATH；--remove 撤回"
            }
        ],
        "json_envelope": {
            "success": "inspect/structure/headings/lines/split-plan/review/export：{schema_version, stage, results:[{path, result} 或 {path, error:{code,message}}]}，每项 result 与 error 互斥。例外：verify/audit 每项为平铺对象（含 path、valid、checks 等字段，不包 result 层）。",
            "verify_success": "{schema_version:1, stage:\"book_verify\", results:[{path, format:\"epub\", checks:{...}, valid, chapters, volumes, leftovers, numbering_missing, numbering_duplicates, elapsed_ms, warnings[], errors[]}]}；verify 每项不使用 error.code，失败时 valid=false 并在 errors[] 给出原因",
            "argument_error": "{schema_version:1, stage:\"arguments\", error:{code:\"invalid_arguments\", message}}（退出码 2，带 --json 或 --json-ascii 时）",
            "item_error": "{code, message}。review/export 每一项固定为 review_failed / export_failed（导出取消为 cancelled）；inspect/structure/headings 对 TXT 用 unsupported_extension、not_a_regular_file、too_many_lines、file_too_large、read_failed(附 operation/kind)、decode_failed(附 encoding)，对 EPUB/DOCX 把常见的 input.not_found/input.permission_denied/input.read_failed/input.unsupported/input.not_file 映射为上述码，其余引擎码原样透传；lines/split-plan 直接使用引擎码 input.not_found、input.permission_denied、input.not_file、input.read_failed、input.decode_failed、input.unsupported、input.changed、input.limit_exceeded、input.invalid_archive、cleanup.invalid、engine.failed；structure/headings 的清理选项无效为 cleanup.invalid",
            "state_error": "批处理 --state-file/--resume 失败时（退出码 1，仅 --json 下）为 {schema_version:1, stage:\"book_export\", results:[], error:{code, message}}；code 为 state_mismatch（参数/目录/输入不匹配或已记账输出被改动/缺失）、state_corrupt（状态文件 JSON 无效或记录无效）、state_io（状态文件缺失/不可读写）、state_exists（未加 --resume 但状态文件已存在）",
            "stages": ["line_candidates_only", "book_structure", "heading_candidates", "body_lines", "split_plan", "book_verify", "cleanup_review", "book_export", "arguments"]
        },
        "export_revision_options": {
            "--replace": "行号 文字：整行替换；文字可含 \\n 换行，最多 64 行",
            "--insert-before": "行号 文字：在可编辑正文行前插入一行或多行",
            "--join": "行号：与下一行接句",
            "--rename-heading": "行号 新标题：改写已识别的章名或卷名（卷名需带完整卷标）",
            "--split": "章节序号 行号 新标题：在超大章指定行前插入新章标题行（章节序号从 0 起）",
            "--volume-start": "章节序号 卷名：从该章拆出新卷并命名（章节序号从 0 起，与 structure 的 chapter_index 一致）",
            "--volume-start-file": "UTF-8 JSON 文件路径：数组元素支持 {\"chapter_index\":0,\"name\":\"卷一\"}、{\"index\":0,\"name\":\"卷一\"} 或 [0,\"卷一\"]；文件内序号不可重复，与 --volume-start 同用时后者覆盖同序号项；限单输入",
            "fingerprint": "--replace、--insert-before、--join、--rename-heading、--split 与 --accept 都需要 review 返回的 --fingerprint，书稿变化会被拒绝；--volume-start 与 --volume-start-file 只调整分卷、不改行号，单独使用可不带 --fingerprint（与其他修订同用或需确认书稿未变时可传入）"
        },
        "export_control_options": {
            "--no-cleanup / --metadata-only": "同义开关：只应用 --plan 的元数据/封面/版式/volume_starts 与显式手动修订，不自动采纳清理建议（不能与 --apply-all/--accept 同用）。不加此开关时 --plan 默认采纳未在 keep_lines 中的建议！",
            "--sanitize-xml-controls[=remove|replace|report]": "处理 XML 1.0 非法控制字符（保留 \\t\\n\\r）。不带值默认 remove；可用空格或 = 指定 remove（删除）、replace（替换 U+FFFD）、report（只统计不改字，若正文含非法字符导出 EPUB 仍会拒绝并在错误信息附统计与样例行号）。行号不变、原稿不动、指纹按原稿核对。",
            "--out-dir 同名处理": "默认输出 主名-整理.格式；同一批不同输入路径输出名冲突时，保留公共父目录下的相对子目录，仍冲突则文件名追加短哈希；磁盘上已存在的目标文件仍拒绝覆盖（export_failed: 目标文件已存在）",
            "receipt_fields": "applied = cleanup_applied + manual_applied（applied 保留原总应用行数口径）；cleanup_applied 为清理建议应用数；manual_applied 为手动修订按受影响原稿行去重的计数（--join 合并两行计 2，--replace/--insert-before/--rename-heading 单行计 1，--replace 多行文本替换 1 个原稿行仍计 1）；oversized_chapter_count 为导出成品中仍超过 2 万 UTF-16 单元的超大章数（--split 后按最终结构重算，已解决则 warnings 不再提示）；source_oversized_chapter_count 为清理与修订前源稿的超大章数；xml_sanitization 仅在使用 --sanitize-xml-controls 时出现，含 {mode, total, modified, by_codepoint:{\"U+XXXX\":n}, sample_lines:[...]}；output_hash 为本次产物字节 SHA-256（EPUB 的 dcterms:modified 取当前 UTC 秒，跨秒重复导出可能不同，不要跨次比较）"
        },
        "input_notes": {
            "fingerprint": "review 返回的 fingerprint 是提取后正文的 SHA-256；lines、--accept 与改行/改标题/切分修订共用这份行号（1 起），EPUB 改包内文件而不改正文可能不改变指纹，但指纹只承诺正文一致。",
            "chapter_index": "structure --json 的 volumes[].chapters[].chapter_index 是全书 0 起章节序号（chapter_index_in_volume 才是卷内序号），与 --split、--volume-start、split-plan --chapter、volume_starts.chapter_index 完全一致；EPUB 优先沿用原书 nav/NCX 目录。",
            "epub_preservation": "EPUB 输入导出 EPUB/AZW3/KFX 时：原多级目录、插图原位（去重打包）、原封面（plan.cover 提供 PNG 时优先）、粗斜体/居中/引用/嵌套列表/表格、脚注 aside 与 noteref、跨文件/锚点内部链接重写、未改动的作者/译者/出版社/ISBN/主题/简介/语言均默认保留。目录约定：未用 --plan chapters 锁清单时沿用原书多级 nav（--rename-heading 会同步更新对应章的目录标签；手工 --split 的新章在正文成章，原多级 nav 分组保持不变；显式使用 --volume-start 或 --plan volume_starts 时按调整后的卷章重建目录）。",
            "epub_defaults": "EPUB 输入默认 merge_lines=false（--plan 的 layout.merge_lines 或 reader_profile 可显式开启）；书名未指定时优先取原书 dc:title 再回退文件主名。导出 TXT 时插图写为 [插图]、表格格间转为制表符。",
            "epub_limits": "纯图片/固定版式且无正文文字的 EPUB 报错不支持；含图片锚点的行受保护不能手工改删；含脚注/图片/富样式的页不带 data-jsg-lines，重导入按普通 HTML 恢复富样式；外链与坏锚点不输出死链。",
            "docx_preservation": "DOCX 输入导出 EPUB/AZW3/KFX 时：包内未加密 PNG/JPG/GIF/WebP 插图原位保留并去重打包（独占段落成独立图段、行内图留在原处，替代文字优先 descr/title）；直接 run 粗体/斜体（含 val=0 关闭与段落 rPr 默认）、居中 jc=center、引用 pStyle（Quote/引用等）、段落 numPr 列表（读 numbering.xml 区分有序/无序，ilvl 决定层级）、表格（tblHeader 行作表头 th，其余 td，单元格内粗斜体保留）、<w:br/> 软换行（<br/>）、脚注/尾注 <aside epub:type=\"footnote\"> 与 noteref 回跳（注正文行内显示为 〔注id〕 前缀，正文引用显示为 〔注id〕）、bookmarkStart 书签内部链接均保留并重写到新页锚点；外链与失效书签只留文字不产生死链。Heading 1–3/标题1–3/outlineLvl 0–2 识别为章标题（与导入文本一致，未自带章号时加合成“第N章 ”前缀），分章按导入文本走普通分章（不沿用 Word 导航窗格目录树）。",
            "docx_defaults": "书名未指定时优先取 docProps/core.xml 的 dc:title 再回退文件主名；导出 EPUB/AZW3/KFX 时未在 --plan 指定的作者/译者/出版社/ISBN/主题/简介/语言继承 core.xml（dc:language 有值则继承，否则默认 zh）；不自动继承封面（--plan 的 cover 可指定 PNG 封面，未指定按普通排版规则无封面）。默认 merge_lines=false（--plan 的 layout.merge_lines 或 reader_profile 可开启）；图片行、行内图所在行、软换行与富样式行始终不被合并。导出 TXT 时插图写为 [插图]、表格格间转为 Tab、软换行转为换行。",
            "docx_limits": "插图仅支持包内未加密的 PNG/JPG/GIF/WebP；EMF/WMF/SVG/外链（TargetMode=External 或 r:link 外链）/缺失或非 image 关系图片回退为替代文字或 〔插图〕 且不打包。含图片锚点的行受清理与手工改删保护（lines 中图片 token 显示为 [插图]）。列表只认段落直接 numPr（不展开 styles.xml 继承链自动编号）；样式只认直接 run/段落格式（不完整解析 styles.xml 继承链，表格内不设块级列表/引用/居中）。分式/上下标/矩阵等复杂 Office Math 报错需先在 Word 改写为普通文本（线性公式保留）；不读取 altChunk 外部嵌入文档；layout.preserve_source_css 的原书 CSS 仅 EPUB 输入有，DOCX 直接格式不受该开关影响。",
            "inspect_on_epub": "inspect 对 EPUB/DOCX 只统计提取后文本的行形候选，encoding 为 utf8、input_bytes 为电子书文件字节数；分章与目录请以 structure 或 review 为准。nul_character_count 只统计正文中的 NUL 字符，不含内部图片锚点（图片锚点显示为 [插图]）。",
            "exclude_scope": "规则包 exclude 排除规则同时影响 structure、headings、split-plan、review 与 export 的卷章/候选判定，各命令结果保持一致；其余清理选项（protect、ad-word、allow-line、cleanup-rule、watermarks）在 structure/headings 中只校验不改变结构结果。",
            "verify_volumes": "verify/audit 的 volumes 是成品中带 epub:type=\"part\" 的卷分区页数（无显式卷页为 0）；export 回执的 volumes 是分卷数（含隐式第一卷），两者口径不同，不能直接对比。"
        },
        "plan_schema": {
            "schema_version": 1,
            "fields": {
                "schema_version": "整数，必须为 1",
                "title": "书名；省略时 TXT 取输入文件主名，EPUB/DOCX 优先取原书书名（无则取文件主名），--title 可覆盖",
                "author": "作者；省略或为空且输入为 EPUB/DOCX 时继承原作者",
                "keep_lines": "整数数组：在默认采纳建议时保留的行号",
                "cover": "封面图片路径（相对计划文件所在目录解析；PNG 原字节嵌入，JPEG/WebP 自动解码转 PNG；不超过 16 MiB）；省略时 EPUB 输入继承原封面（含 JPG），DOCX/TXT 输入无原封面可继承（指定后生成封面页）",
                "volume_starts": "数组 [{chapter_index: 从 0 起的全书章节序号, name: 卷名}]；name 为空串或纯空白时沿用自动命名「第N卷」",
                "chapters": "数组 [{line: 原稿行号, title: 与原行去掉两端空白后相同}]，锁定章节清单；使用后导出必须带 --fingerprint，且 EPUB 原目录树不再锁定",
                "metadata": "{translator, publisher, isbn, language, subjects[], description, date(YYYY-MM-DD), identifier, series, series_index}；导出 EPUB/AZW3/KFX 时 EPUB/DOCX 输入下省略的译者/出版社/ISBN/主题/简介/语言继承原书（language 省略时继承原书语言，TXT 或原书无语言时默认 zh）",
                "layout": "{font_size_percent(0或50-300), line_height_percent(0或100-300), page_margin_tenths(0-200), first_line_indent_tenths(0-100), font_name, font_file(TTF/OTF，须配 font_name), toc_page, custom_css(≤64KiB), reader_profile(generic|wechat|zhangyue|qqreader|duokan|migu|readest|kobo), reader_layout(standard|indent-css|no-indent|preserve), merge_lines, refresh_identifier, chapter_links, group_size, preserve_source_css}"
            },
            "rules": "未知字段和类型错误会被拒绝，报错会指出具体字段；reader_profile 非 generic 时覆盖 reader_layout、merge_lines、toc_page 并追加推荐 CSS。layout.preserve_source_css 默认 false，开启时把清洗后的原书 CSS（剔除 @import、外部 url、!important，上限 256 KiB）放在基础样式之后、custom_css 之前，仅对 EPUB 输入导出电子书生效；DOCX 直接粗斜体/表格/图片等富内容始终保留，不依赖该开关。标准 JSON Schema 校验结构、类型、范围与基本格式（非空 font_file 须配非空 font_name、ISBN 位数形态、YYYY-MM-DD 形态）；ISBN 校验和、真实日历日期、封面/字体文件存在与内容、卷名语义等运行时校验以 CLI 为准，错误信息带具体字段名。"
        },
        "rules_pack_schema": {
            "version": "出现时必须为 1",
            "name": "1–60 字，仅供识别",
            "cleanup": "字符串数组：逐行规则",
            "allowLines": "字符串数组：整行白名单",
            "adWords": "字符串数组：自定义广告词",
            "exclude": "字符串数组：行级排除正则（命中的行不作章首、卷首）",
            "rules": "全部可选，只追加不覆盖内置规则；未知字段会被拒绝并指出字段名。标准 JSON Schema 见 rules_pack_json_schema。"
        },
        "plan_json_schema": commands::plan_json_schema(),
        "rules_pack_json_schema": commands::rules_pack_json_schema(),
        "notes": [
            "导出默认不覆盖已有文件。",
            "--plan 默认采纳未保留的清理建议；只想写元数据/封面/版式/卷名时请加 --no-cleanup（或 --metadata-only）。",
            "路径可包含中文，PowerShell 中请加引号。",
            "结构、正文与清理建议可能误判，导出前请用 review 与 verify 复核合成样书之外的内容。",
            "完整文字说明见随包文档 docs/CLI.md、docs/AI_GUIDE.md、docs/CLEANUP_RULES.md、docs/EBOOK_FORMATS.md 或在线文档。"
        ],
        "docs": {
            "cli": format!("{docs_base}/CLI.md"),
            "agent_guide": format!("{docs_base}/AI_GUIDE.md"),
            "cleanup_rules": format!("{docs_base}/CLEANUP_RULES.md"),
            "formats": format!("{docs_base}/EBOOK_FORMATS.md"),
            "shipped": ["docs/CLI.md", "docs/AI_GUIDE.md", "docs/CLEANUP_RULES.md", "docs/EBOOK_FORMATS.md"]
        },
        "help": "jingshuge-cli --help"
    })
    .to_string()
}

fn capabilities_text() -> String {
    format!(
        "净书阁 CLI {} · 能力清单\n\
         输入：TXT、EPUB、DOCX\n\
         输出：EPUB 3、AZW3、KFX、UTF-8 TXT\n\
         常用命令\n\
         \x20 jingshuge-cli structure --json --titles \"书稿.txt\"\n\
         \x20 jingshuge-cli review --json --text \"书稿.txt\"\n\
         \x20 jingshuge-cli export --json --apply-all --out-dir out --format epub \"书稿.txt\"\n\
         \x20 jingshuge-cli export --json --plan plan.json --out \"成品.epub\" \"书稿.txt\"\n\
         \x20 jingshuge-cli verify --json \"成品.epub\"\n\
         修订：--replace、--insert-before、--join、--rename-heading、--split（需 --fingerprint）；--volume-start 单独使用可不带 --fingerprint\n\
         输入保留：EPUB 继承封面/目录/插图/富样式；DOCX 保留插图/富样式/脚注链接但不继承封面（--plan cover 可指定 PNG）\n\
         阅读器预设：generic、wechat、zhangyue、qqreader、duokan、migu、readest、kobo（计划中的 layout.reader_profile）\n\
         退出码：0 成功，1 文件或输出失败，2 参数错误，130 取消\n\
         完整用法：jingshuge-cli --help；分命令用法：jingshuge-cli <命令> --help\n\
         机器可读：jingshuge-cli capabilities --json",
        env!("CARGO_PKG_VERSION")
    )
}

fn report_argument_error(
    message: &str,
    json: bool,
    ascii: bool,
    stdout: &mut impl Write,
    stderr: &mut impl Write,
) -> u8 {
    let written = if json {
        let body = serde_json::json!({
            "schema_version": 1,
            "stage": "arguments",
            "error": {
                "code": "invalid_arguments",
                "message": message
            }
        })
        .to_string();
        let body = if ascii {
            json_ascii::escape_text(&body)
        } else {
            body
        };
        writeln!(stdout, "{body}").and_then(|()| stdout.flush())
    } else {
        writeln!(
            stderr,
            "参数错误。{message}\n使用 {PROGRAM} --help 查看用法，{PROGRAM} <命令> --help 查看分命令用法。"
        )
        .and_then(|()| stderr.flush())
    };
    if written.is_ok() { 2 } else { 1 }
}

fn run(
    arguments: impl IntoIterator<Item = OsString>,
    stdout: &mut impl Write,
    stderr: &mut impl Write,
) -> u8 {
    let raw_arguments: Vec<OsString> = arguments.into_iter().collect();
    let raw_ascii = raw_arguments
        .iter()
        .take_while(|argument| *argument != "--")
        .any(|argument| argument == "--json-ascii");
    let raw_json = raw_ascii || wants_json(&raw_arguments);
    let (arguments, ascii) = match prepare_arguments(raw_arguments) {
        Ok(prepared) => prepared,
        Err(message) => {
            return report_argument_error(&message, raw_json, raw_ascii, stdout, stderr);
        }
    };
    let json = wants_json(&arguments);
    let command = match parse_arguments(arguments) {
        Ok(command) => command,
        Err(message) => return report_argument_error(&message, json, ascii, stdout, stderr),
    };
    let result = if ascii {
        let mut writer = json_ascii::AsciiWriter::new(stdout);
        execute(&command, &mut writer).and_then(|exit_code| writer.finish().map(|()| exit_code))
    } else {
        execute(&command, stdout).and_then(|exit_code| stdout.flush().map(|()| exit_code))
    };
    match result {
        Ok(exit_code) => exit_code,
        Err(error) => {
            let message = if matches!(
                error.kind(),
                io::ErrorKind::BrokenPipe | io::ErrorKind::WriteZero
            ) {
                "输出写入失败。".to_owned()
            } else {
                error.to_string()
            };
            let _ = writeln!(stderr, "{message}");
            1
        }
    }
}

fn execute(command: &Command, stdout: &mut impl Write) -> io::Result<u8> {
    match command {
        Command::Help { topic } => {
            if let Some(topic) = topic
                && let Some(text) = topic_help(topic)
            {
                writeln!(stdout, "{text}")?;
            } else {
                writeln!(stdout, "{USAGE}")?;
            }
            Ok(0)
        }
        Command::Version => {
            writeln!(
                stdout,
                "净书阁 CLI {}\nRust 引擎 {}（API v{ENGINE_API_VERSION}）",
                env!("CARGO_PKG_VERSION"),
                engine_version(),
            )?;
            Ok(0)
        }
        Command::Capabilities { json } => {
            if *json {
                writeln!(stdout, "{}", capabilities_json())?;
            } else {
                writeln!(stdout, "{}", capabilities_text())?;
            }
            Ok(0)
        }
        Command::AiSetup { remove } => ai_setup::run(*remove, stdout),
        Command::Inspect(options) => reports::inspect_files(options, stdout),
        Command::Structure(options) => reports::structure_files(options, stdout),
        Command::Headings(options) => reports::heading_files(options, stdout),
        Command::Verify(options) => verify::verify_files(options, stdout),
        Command::Lines(options) => edit::run_lines(options, stdout),
        Command::SplitPlan(options) => edit::run_split_plan(options, stdout),
        Command::Workflow(options) => commands::execute(options, stdout),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(arguments: &[&str]) -> Result<Command, String> {
        parse_arguments(arguments.iter().map(OsString::from))
    }

    fn options(arguments: &[&str]) -> InspectOptions {
        match parse(arguments).expect("valid inspection arguments") {
            Command::Inspect(options) => options,
            _ => panic!("expected inspect command"),
        }
    }

    #[test]
    fn capabilities_accepts_only_an_optional_json_flag() {
        for arguments in [&["capabilities"][..], &["--capabilities"][..]] {
            assert_eq!(parse(arguments), Ok(Command::Capabilities { json: false }));
        }
        for arguments in [
            &["capabilities", "--json"][..],
            &["--capabilities", "--json"][..],
            &["--json", "capabilities"][..],
        ] {
            assert_eq!(
                parse(arguments).unwrap(),
                Command::Capabilities { json: true }
            );
        }
        for arguments in [
            &["capabilities", "book.txt"][..],
            &["capabilities", "--json", "--json"][..],
        ] {
            assert!(parse(arguments).is_err());
        }
    }

    #[test]
    fn ai_setup_accepts_only_an_optional_remove_flag() {
        assert_eq!(parse(&["ai-setup"]), Ok(Command::AiSetup { remove: false }));
        assert_eq!(
            parse(&["ai-setup", "--remove"]),
            Ok(Command::AiSetup { remove: true })
        );
        for arguments in [
            &["ai-setup", "book.txt"][..],
            &["ai-setup", "--json"][..],
            &["ai-setup", "--remove", "--remove"][..],
            &["--ai-setup"][..],
            &["--json", "ai-setup"][..],
        ] {
            assert!(parse(arguments).is_err());
        }
    }

    #[test]
    #[allow(clippy::too_many_lines)]
    fn capabilities_json_lists_every_command_formats_and_schemas() {
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        let code = run(
            [OsString::from("capabilities"), OsString::from("--json")],
            &mut stdout,
            &mut stderr,
        );
        assert_eq!(code, 0);
        assert_eq!(stderr, Vec::<u8>::new());
        let value: serde_json::Value =
            serde_json::from_slice(&stdout).expect("valid capabilities JSON");
        assert_eq!(
            value["aliases"],
            serde_json::json!(["jingshuge-cli", "jsg", "txt2epub"])
        );
        assert_eq!(
            value["output_formats"],
            serde_json::json!(["epub", "azw3", "kfx", "txt"])
        );
        assert_eq!(
            value["reader_profiles"],
            serde_json::json!([
                "generic", "wechat", "zhangyue", "qqreader", "duokan", "migu", "readest", "kobo"
            ])
        );
        let names: Vec<_> = value["commands"]
            .as_array()
            .expect("command list")
            .iter()
            .filter_map(|row| row["name"].as_str())
            .collect();
        for expected in [
            "capabilities",
            "inspect",
            "structure",
            "headings",
            "lines",
            "review",
            "split-plan",
            "verify",
            "export",
            "export_edit",
            "ai-setup",
        ] {
            assert!(names.contains(&expected), "missing {expected}");
        }
        for row in value["commands"].as_array().unwrap() {
            let usage = row["usage"].as_str().unwrap();
            assert!(
                usage.starts_with("jingshuge-cli "),
                "usage must name the CLI: {usage}"
            );
        }
        assert_eq!(value["help"], "jingshuge-cli --help");
        assert!(
            value["plan_schema"]["fields"]
                .get("volume_starts")
                .is_some()
        );
        assert!(value["rules_pack_schema"].get("allowLines").is_some());
        assert!(
            value["docs"]["cli"]
                .as_str()
                .unwrap()
                .starts_with("https://")
        );
        assert!(
            value["export_revision_options"]
                .get("--volume-start")
                .is_some()
        );
        assert!(
            value["plan_schema"]["fields"]["layout"]
                .as_str()
                .unwrap()
                .contains("preserve_source_css")
        );
        assert!(value["input_notes"].is_object());
        for key in ["docx_preservation", "docx_defaults", "docx_limits"] {
            assert!(
                value["input_notes"][key].is_string(),
                "缺少 input_notes.{key}"
            );
        }
        assert_eq!(value["stdout_encoding"], "utf-8");
        assert_eq!(
            value["plan_json_schema"]["additionalProperties"],
            serde_json::json!(false)
        );
        assert_eq!(
            value["plan_json_schema"]["properties"]["schema_version"]["const"],
            serde_json::json!(1)
        );
        assert_eq!(
            value["plan_json_schema"]["properties"]["layout"]["properties"]["preserve_source_css"]
                ["type"],
            serde_json::json!("boolean")
        );
        assert_eq!(
            value["rules_pack_json_schema"]["properties"]["allowLines"]["type"],
            serde_json::json!("array")
        );
        assert!(
            value["plan_schema"]["fields"]["cover"]
                .as_str()
                .unwrap()
                .contains("DOCX")
        );
        assert!(
            value["plan_json_schema"]["properties"]["volume_starts"]["items"]["properties"]["name"]
                .get("minLength")
                .is_none()
        );
        assert!(
            value["plan_json_schema"]["properties"]["metadata"]["properties"]["isbn"]["pattern"]
                .is_string()
        );
        assert!(
            value["plan_json_schema"]["properties"]["metadata"]["properties"]["date"]["pattern"]
                .is_string()
        );
        assert_eq!(
            value["plan_json_schema"]["properties"]["layout"]["then"]["required"],
            serde_json::json!(["font_name"])
        );
        assert!(value["rules_pack_json_schema"]["properties"]["name"]["pattern"].is_string());
        let item_error = value["json_envelope"]["item_error"].as_str().unwrap();
        for expected in [
            "review_failed",
            "export_failed",
            "input.not_found",
            "input.decode_failed",
            "cleanup.invalid",
        ] {
            assert!(
                item_error.contains(expected),
                "missing {expected}: {item_error}"
            );
        }
        let state_error = value["json_envelope"]["state_error"].as_str().unwrap();
        for expected in [
            "state_mismatch",
            "state_corrupt",
            "state_io",
            "state_exists",
        ] {
            assert!(state_error.contains(expected), "missing {expected}");
        }
        assert!(value["input_notes"]["verify_volumes"].is_string());
        assert!(value["input_notes"]["exclude_scope"].is_string());
        assert!(
            value["export_control_options"]["receipt_fields"]
                .as_str()
                .unwrap()
                .contains("source_oversized_chapter_count")
        );
    }

    #[test]
    fn capabilities_text_names_the_cli_binary() {
        let text = capabilities_text();
        assert!(text.contains("jingshuge-cli review"));
        assert!(!text.contains(" jingshuge "));
    }

    #[test]
    fn empty_help_version_and_per_command_help_are_supported() {
        assert_eq!(parse(&[]), Ok(Command::Help { topic: None }));
        for argument in ["--help", "-h"] {
            assert_eq!(parse(&[argument]), Ok(Command::Help { topic: None }));
            for name in [
                "inspect",
                "structure",
                "headings",
                "lines",
                "verify",
                "review",
                "split-plan",
                "export",
                "capabilities",
                "ai-setup",
            ] {
                assert_eq!(
                    parse(&[name, argument]),
                    Ok(Command::Help {
                        topic: Some(name.to_owned())
                    })
                );
            }
        }
        for argument in ["--version", "-V"] {
            assert_eq!(parse(&[argument]), Ok(Command::Version));
        }
        assert_eq!(
            parse(&["help", "export"]),
            Ok(Command::Help {
                topic: Some("export".to_owned())
            })
        );
        assert_eq!(
            parse(&["--help", "structure"]),
            Ok(Command::Help {
                topic: Some("structure".to_owned())
            })
        );
        assert!(parse(&["help", "unknown"]).is_err());
        assert!(parse(&["--help", "unknown", "extra"]).is_err());
    }

    #[test]
    fn per_command_help_is_shorter_than_the_overview() {
        let mut overview = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run([OsString::from("--help")], &mut overview, &mut stderr),
            0
        );
        let overview = String::from_utf8(overview).unwrap();
        for topic in [
            "inspect",
            "structure",
            "lines",
            "review",
            "split-plan",
            "verify",
        ] {
            let mut stdout = Vec::new();
            assert_eq!(
                run(
                    [OsString::from(topic), OsString::from("--help")],
                    &mut stdout,
                    &mut stderr
                ),
                0
            );
            let text = String::from_utf8(stdout).unwrap();
            assert!(
                text.starts_with(&format!("jingshuge-cli {topic}")),
                "{text}"
            );
            assert!(text.len() < overview.len(), "{topic} help is not shorter");
        }
    }

    #[test]
    fn json_flag_may_precede_or_follow_the_command() {
        for arguments in [
            &["--json", "inspect", "书稿.txt"][..],
            &["inspect", "--json", "书稿.txt"][..],
        ] {
            let Command::Inspect(options) = parse(arguments).unwrap() else {
                panic!("expected inspect");
            };
            assert!(options.json);
            assert_eq!(options.files, [PathBuf::from("书稿.txt")]);
        }
        let review = parse(&["--json", "review", "书稿.txt"]).unwrap();
        assert!(matches!(review, Command::Workflow(_)));
        assert!(format!("{review:?}").contains("json: true"), "{review:?}");
        let exported = parse(&["export", "--out", "x.txt", "--json", "书稿.txt"]).unwrap();
        assert!(matches!(exported, Command::Workflow(_)));
        assert!(
            format!("{exported:?}").contains("json: true"),
            "{exported:?}"
        );
        assert!(parse(&["--json"]).is_err());
        assert!(parse(&["--json", "--version"]).is_err());
        assert!(parse(&["--json", "help"]).is_err());
    }

    #[test]
    fn argument_errors_with_json_print_one_json_object_on_stdout() {
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        let code = run(
            [
                OsString::from("inspect"),
                OsString::from("--json"),
                OsString::from("--unknown"),
                OsString::from("missing.txt"),
            ],
            &mut stdout,
            &mut stderr,
        );
        assert_eq!(code, 2);
        assert_eq!(stderr, Vec::<u8>::new());
        let value: serde_json::Value = serde_json::from_slice(&stdout).unwrap();
        assert_eq!(value["schema_version"], 1);
        assert_eq!(value["stage"], "arguments");
        assert_eq!(value["error"]["code"], "invalid_arguments");
        let message = value["error"]["message"].as_str().unwrap();
        assert!(message.contains("--unknown"), "{message}");
    }

    #[test]
    fn argument_errors_without_json_name_the_offending_option() {
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run(
                [
                    OsString::from("export"),
                    OsString::from("--bogus"),
                    OsString::from("--out"),
                    OsString::from("x.txt"),
                    OsString::from("a.txt")
                ],
                &mut stdout,
                &mut stderr
            ),
            2
        );
        assert_eq!(stdout.as_slice(), b"");
        let text = String::from_utf8(stderr).unwrap();
        assert!(text.contains("参数错误"));
        assert!(text.contains("--bogus"), "{text}");
        assert!(!text.contains("用法\n  jingshuge-cli --help"), "{text}");
    }

    #[test]
    fn defaults_hide_titles_and_preserve_chinese_space_paths() {
        let parsed = options(&["inspect", "中文 书稿.txt", "另一本.txt"]);
        assert!(!parsed.json);
        assert_eq!(parsed.max_preview, 0);
        assert_eq!(
            parsed.files,
            [PathBuf::from("中文 书稿.txt"), PathBuf::from("另一本.txt")]
        );
    }

    #[test]
    fn options_may_be_interleaved_with_files() {
        for limit in ["0", "2000"] {
            let parsed = options(&[
                "inspect",
                "one.txt",
                "--json",
                "two.txt",
                "--preview",
                limit,
            ]);
            assert!(parsed.json);
            assert_eq!(parsed.max_preview.to_string(), limit);
            assert_eq!(parsed.files.len(), 2);
        }
    }

    #[test]
    fn separator_preserves_all_following_file_arguments() {
        let parsed = options(&["inspect", "--", "-中文.txt", "--json", "--preview"]);
        assert!(!parsed.json);
        assert_eq!(
            parsed.files,
            [
                PathBuf::from("-中文.txt"),
                PathBuf::from("--json"),
                PathBuf::from("--preview")
            ]
        );
    }

    #[test]
    fn structure_options_are_not_reinterpreted_after_separator() {
        assert_eq!(
            parse(&[
                "structure",
                "一本.txt",
                "--json",
                "--titles",
                "--",
                "--summary",
                "-二.txt"
            ]),
            Ok(Command::Structure(StructureOptions {
                json: true,
                titles: true,
                summary: false,
                protect: Vec::new(),
                files: vec!["一本.txt".into(), "--summary".into(), "-二.txt".into()],
            }))
        );
    }

    #[test]
    fn structure_accepts_summary_flag() {
        assert_eq!(
            parse(&["structure", "--json", "--summary", "一本.txt"]),
            Ok(Command::Structure(StructureOptions {
                json: true,
                titles: false,
                summary: true,
                protect: Vec::new(),
                files: vec!["一本.txt".into()],
            }))
        );
    }

    #[test]
    fn invalid_arguments_are_rejected_before_file_access() {
        let cases: &[&[&str]] = &[
            &["unknown"],
            &["--help", "extra"],
            &["--version", "extra"],
            &["inspect"],
            &["inspect", "--"],
            &["inspect", "--json"],
            &["inspect", "--unknown", "book.txt"],
            &["inspect", "--preview"],
            &["inspect", "--preview", "-1", "book.txt"],
            &["inspect", "--preview", "+1", "book.txt"],
            &["inspect", "--preview", "1.5", "book.txt"],
            &["inspect", "--preview", "text", "book.txt"],
            &["inspect", "--preview", "2001", "book.txt"],
            &[
                "inspect",
                "--preview",
                "99999999999999999999999999999999",
                "book.txt",
            ],
            &["inspect", "--preview", "", "book.txt"],
            &["inspect", "--preview", "--", "book.txt"],
            &["inspect", "--preview", "1", "--preview", "2", "book.txt"],
            &["inspect", "--json", "--json", "book.txt"],
            &["inspect", "book.txt", "--help"],
            &["inspect", ""],
            &["inspect", "--", ""],
        ];
        for arguments in cases {
            assert!(
                parse(arguments).is_err(),
                "unexpectedly accepted {arguments:?}"
            );
        }
    }

    #[test]
    fn parameter_errors_use_stderr_and_exit_two() {
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run([OsString::from("unknown")], &mut stdout, &mut stderr),
            2
        );
        assert_eq!(stdout.as_slice(), b"");
        assert!(
            String::from_utf8(stderr)
                .expect("UTF-8 message")
                .contains("参数错误")
        );
    }

    struct FailingWriter;

    impl Write for FailingWriter {
        fn write(&mut self, _: &[u8]) -> io::Result<usize> {
            Err(io::Error::new(io::ErrorKind::BrokenPipe, "test writer"))
        }

        fn flush(&mut self) -> io::Result<()> {
            Err(io::Error::new(io::ErrorKind::BrokenPipe, "test flush"))
        }
    }

    struct FlushFailingWriter;

    impl Write for FlushFailingWriter {
        fn write(&mut self, buffer: &[u8]) -> io::Result<usize> {
            Ok(buffer.len())
        }

        fn flush(&mut self) -> io::Result<()> {
            Err(io::Error::new(io::ErrorKind::BrokenPipe, "test flush"))
        }
    }

    #[test]
    fn output_errors_return_one_without_panicking() {
        assert_eq!(
            run(
                [OsString::from("--help")],
                &mut FailingWriter,
                &mut Vec::new()
            ),
            1
        );
        assert_eq!(
            run(
                [OsString::from("unknown")],
                &mut Vec::new(),
                &mut FailingWriter
            ),
            1
        );
        assert_eq!(
            run(
                [
                    OsString::from("inspect"),
                    OsString::from("--json"),
                    OsString::from("--unknown"),
                    OsString::from("missing.txt")
                ],
                &mut FailingWriter,
                &mut Vec::new()
            ),
            1
        );
    }

    #[test]
    fn buffered_output_errors_reach_the_caller() {
        for args in [
            vec!["structure", "不支持.epub"],
            vec!["structure", "--json", "不支持.epub"],
            vec!["review", "--json", "不支持.xxx"],
            vec!["export", "--out", "输出.txt", "不支持.xxx"],
        ] {
            let mut stderr = Vec::new();
            assert_eq!(
                run(
                    args.into_iter().map(OsString::from),
                    &mut FailingWriter,
                    &mut stderr
                ),
                1
            );
            assert!(String::from_utf8(stderr).unwrap().contains("输出写入失败"));
        }
    }

    #[test]
    fn output_flush_errors_return_one_for_help_version_and_parameter_errors() {
        for argument in ["--help", "--version"] {
            assert_eq!(
                run(
                    [OsString::from(argument)],
                    &mut FlushFailingWriter,
                    &mut Vec::new()
                ),
                1
            );
        }
        assert_eq!(
            run(
                [OsString::from("unknown")],
                &mut Vec::new(),
                &mut FlushFailingWriter
            ),
            1
        );
    }

    #[cfg(windows)]
    #[test]
    fn non_unicode_os_arguments_are_preserved_or_rejected_without_panicking() {
        use std::os::windows::ffi::OsStringExt;

        let path = OsString::from_wide(&[0xd800, 0x002e, 0x0074, 0x0078, 0x0074]);
        let parsed = parse_arguments([OsString::from("inspect"), path.clone()]).expect("OS path");
        assert_eq!(
            parsed,
            Command::Inspect(InspectOptions {
                json: false,
                max_preview: 0,
                files: vec![PathBuf::from(path.clone())]
            })
        );
        assert!(parse_arguments([path.clone()]).is_err());
        assert!(
            parse_arguments([OsString::from("inspect"), OsString::from("--preview"), path])
                .is_err()
        );
    }

    #[test]
    fn json_ascii_produces_pure_ascii_for_reports_and_argument_errors() {
        for arguments in [
            vec!["capabilities", "--json-ascii"],
            vec!["--json-ascii", "capabilities"],
            vec!["--json", "capabilities", "--json-ascii"],
        ] {
            let mut stdout = Vec::new();
            let mut stderr = Vec::new();
            assert_eq!(
                run(
                    arguments.into_iter().map(OsString::from),
                    &mut stdout,
                    &mut stderr
                ),
                0
            );
            assert_eq!(stderr, Vec::<u8>::new());
            assert!(stdout.is_ascii(), "output must be pure ASCII");
            let value: serde_json::Value = serde_json::from_slice(&stdout).unwrap();
            assert_eq!(value["tool"], "净书阁");
        }

        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run(
                ["inspect", "--json-ascii", "--未知选项", "合成.txt"]
                    .into_iter()
                    .map(OsString::from),
                &mut stdout,
                &mut stderr,
            ),
            2
        );
        assert_eq!(stderr, Vec::<u8>::new());
        assert!(stdout.is_ascii());
        let value: serde_json::Value = serde_json::from_slice(&stdout).unwrap();
        assert_eq!(value["error"]["code"], "invalid_arguments");
        assert!(
            value["error"]["message"]
                .as_str()
                .unwrap()
                .contains("--未知选项")
        );

        for invalid in [
            vec!["--json-ascii", "--json-ascii", "capabilities"],
            vec!["--json-ascii", "ai-setup"],
        ] {
            let mut stdout = Vec::new();
            let mut stderr = Vec::new();
            assert_eq!(
                run(
                    invalid.into_iter().map(OsString::from),
                    &mut stdout,
                    &mut stderr
                ),
                2
            );
            assert!(stdout.is_ascii());
            assert!(serde_json::from_slice::<serde_json::Value>(&stdout).is_ok());
        }
    }

    #[test]
    fn top_level_unknown_option_is_reported_as_an_option_not_a_command() {
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run([OsString::from("--bogus")], &mut stdout, &mut stderr),
            2
        );
        assert_eq!(stdout.as_slice(), b"");
        let text = String::from_utf8(stderr).unwrap();
        assert!(text.contains("未知选项：--bogus"), "{text}");
        assert!(!text.contains("未知命令"), "{text}");

        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run(
                [OsString::from("--json"), OsString::from("--bogus")],
                &mut stdout,
                &mut stderr
            ),
            2
        );
        assert_eq!(stderr.as_slice(), b"");
        let value: serde_json::Value = serde_json::from_slice(&stdout).unwrap();
        assert_eq!(value["stage"], "arguments");
        assert_eq!(value["error"]["code"], "invalid_arguments");
        assert!(
            value["error"]["message"]
                .as_str()
                .unwrap()
                .contains("未知选项：--bogus")
        );

        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run([OsString::from("bogus-command")], &mut stdout, &mut stderr),
            2
        );
        assert!(
            String::from_utf8(stderr)
                .unwrap()
                .contains("未知命令：bogus-command")
        );
    }

    #[test]
    fn args_file_json_and_command_line_json_count_as_one_request() {
        let dir = std::env::temp_dir().join(format!("jingshuge-args-json-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let args_path = dir.join("args.json");
        let book_path = dir.join("合成.txt");
        fs::write(&book_path, "第一章 开始\n正文。\n").unwrap();
        fs::write(
            &args_path,
            serde_json::json!(["inspect", "--json", book_path.to_string_lossy()]).to_string(),
        )
        .unwrap();
        let args_flag = args_path.to_string_lossy().into_owned();

        // 命令行 --json + 数组内 --json：只算一次，正常输出 JSON。
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run(
                [
                    OsString::from("--json"),
                    OsString::from("--args-file"),
                    OsString::from(&args_flag),
                ],
                &mut stdout,
                &mut stderr,
            ),
            0,
            "stderr: {}",
            String::from_utf8_lossy(&stderr)
        );
        assert_eq!(stderr.as_slice(), b"");
        let value: serde_json::Value = serde_json::from_slice(&stdout).unwrap();
        assert_eq!(value["stage"], "line_candidates_only");

        // 命令顺序反过来也一样。
        let prepared = prepare_arguments(vec![
            OsString::from("inspect"),
            OsString::from("--args-file"),
            OsString::from(&args_flag),
            OsString::from("--json"),
        ])
        .unwrap()
        .0;
        let command = parse_arguments(prepared).unwrap();
        assert!(matches!(command, Command::Inspect(options) if options.json));

        // 数组内重复写 --json 仍然报重复错误。
        fs::write(
            &args_path,
            serde_json::json!(["inspect", "--json", "--json", book_path.to_string_lossy()])
                .to_string(),
        )
        .unwrap();
        let duplicate = prepare_arguments(vec![
            OsString::from("--args-file"),
            OsString::from(&args_flag),
        ])
        .unwrap()
        .0;
        assert!(parse_arguments(duplicate).is_err());

        fs::remove_file(&args_path).ok();
        fs::remove_file(&book_path).ok();
        fs::remove_dir(&dir).ok();
    }

    #[test]
    fn args_file_and_command_line_json_ascii_combine_as_one_request() {
        let dir = std::env::temp_dir().join(format!("jingshuge-args-ascii-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let args_path = dir.join("args.json");
        let args_flag = args_path.to_string_lossy().into_owned();

        for (contents, outer) in [
            (r#"["capabilities","--json-ascii"]"#, &[][..]),
            (r#"["capabilities","--json-ascii"]"#, &["--json"][..]),
            (r#"["capabilities","--json-ascii"]"#, &["--json-ascii"][..]),
            (r#"["capabilities","--json"]"#, &["--json-ascii"][..]),
        ] {
            fs::write(&args_path, contents).unwrap();
            let mut arguments: Vec<OsString> = outer.iter().map(OsString::from).collect();
            arguments.push(OsString::from("--args-file"));
            arguments.push(OsString::from(&args_flag));
            let mut stdout = Vec::new();
            let mut stderr = Vec::new();
            assert_eq!(
                run(arguments, &mut stdout, &mut stderr),
                0,
                "{contents} {outer:?}: {}",
                String::from_utf8_lossy(&stderr)
            );
            assert_eq!(stderr.as_slice(), b"");
            assert!(stdout.is_ascii(), "{contents} {outer:?}");
            let value: serde_json::Value = serde_json::from_slice(&stdout).unwrap();
            assert_eq!(value["tool"], "净书阁");
        }

        fs::write(
            &args_path,
            r#"["capabilities","--json-ascii","--json-ascii"]"#,
        )
        .unwrap();
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run(
                [
                    OsString::from("--json-ascii"),
                    OsString::from("--args-file"),
                    OsString::from(&args_flag),
                ],
                &mut stdout,
                &mut stderr,
            ),
            2
        );
        assert_eq!(stderr.as_slice(), b"");
        assert!(stdout.is_ascii());
        let value: serde_json::Value = serde_json::from_slice(&stdout).unwrap();
        assert_eq!(value["error"]["code"], "invalid_arguments");

        fs::remove_file(&args_path).ok();
        fs::remove_dir(&dir).ok();
    }

    #[test]
    fn args_file_expands_tokens_and_reports_errors_in_requested_format() {
        let dir = std::env::temp_dir().join(format!("jingshuge-args-file-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("参数.json");
        let flag = path.to_string_lossy().into_owned();

        fs::write(&path, r#"["capabilities", "--json-ascii"]"#).unwrap();
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run(
                [OsString::from("--args-file"), OsString::from(&flag)],
                &mut stdout,
                &mut stderr,
            ),
            0
        );
        assert!(stdout.is_ascii());
        assert!(serde_json::from_slice::<serde_json::Value>(&stdout).is_ok());

        fs::write(&path, r#"["inspect", "--json", "--bogus", "合成书稿.txt"]"#).unwrap();
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run(
                [OsString::from("--args-file"), OsString::from(&flag)],
                &mut stdout,
                &mut stderr,
            ),
            2
        );
        assert_eq!(stderr, Vec::<u8>::new());
        let value: serde_json::Value = serde_json::from_slice(&stdout).unwrap();
        assert_eq!(value["stage"], "arguments");
        assert!(
            value["error"]["message"]
                .as_str()
                .unwrap()
                .contains("--bogus")
        );

        for bad in [
            r#"{"command":"capabilities"}"#,
            r#"["--args-file","other.json"]"#,
            r"[123]",
            "not json",
        ] {
            fs::write(&path, bad).unwrap();
            let mut stdout = Vec::new();
            let mut stderr = Vec::new();
            assert_eq!(
                run(
                    [OsString::from("--args-file"), OsString::from(&flag)],
                    &mut stdout,
                    &mut stderr,
                ),
                2,
                "unexpectedly accepted {bad}"
            );
        }
        fs::remove_file(&path).ok();
        fs::remove_dir(&dir).ok();

        let missing = dir.join("missing.json");
        for arguments in [
            vec![OsString::from("--args-file")],
            vec![OsString::from("--args-file"), missing.into_os_string()],
            vec![
                OsString::from("--args-file"),
                OsString::from("a.json"),
                OsString::from("--args-file"),
                OsString::from("b.json"),
            ],
            vec![OsString::from("--args-file"), OsString::from("--json")],
        ] {
            let mut stdout = Vec::new();
            let mut stderr = Vec::new();
            assert_eq!(run(arguments, &mut stdout, &mut stderr), 2);
        }

        // After `--`, `--args-file` is just a file path.
        let prepared = prepare_arguments(vec![
            OsString::from("inspect"),
            OsString::from("--"),
            OsString::from("--args-file"),
        ])
        .unwrap()
        .0;
        assert_eq!(
            prepared,
            vec![
                OsString::from("inspect"),
                OsString::from("--"),
                OsString::from("--args-file")
            ]
        );
    }
}
