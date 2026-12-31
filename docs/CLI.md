# 净书阁命令行

`jingshuge-cli` 与桌面端共用同一套 Rust 引擎，输入支持 TXT、EPUB、DOCX（仅 `verify`/`audit` 只收 `.epub`），可批量整理、修订并导出 EPUB 3、AZW3、KFX 或 UTF-8 TXT，全程非交互、支持 `--json` 与纯 ASCII 的 `--json-ascii`。EPUB 作为输入时，导出电子书默认保留原封面、插图、多级目录、常用富样式、脚注与内部链接；DOCX 作为输入时，默认保留支持的插图原位、常用富样式、表格、脚注与书签内部链接（不继承封面与原书样式表）。免安装包根目录带有 `txt2epub.cmd` 别名，安装后 PATH 中提供 `jingshuge-cli`、`jsg` 和 `txt2epub` 三个等价入口（`jsg export …`、`txt2epub export …` 与 `jingshuge-cli export …` 完全等价）；安装版同目录的 `jingshuge.exe` 是图形界面，命令行请用上述三个名字之一。

- 完整的命令行文字说明是本文件，随包放在程序目录的 `docs/CLI.md`；面向 AI 助手的精简说明在 `docs/AI_GUIDE.md`，随包 `docs/` 目录还同时附有[正文清理规则](CLEANUP_RULES.md)与[电子书格式说明](EBOOK_FORMATS.md)，四份也随版本发布在仓库的 `docs/` 目录。
- 在命令行程序所在目录可直接运行 `.\jingshuge-cli.exe --help`；源码仓库里可把下文命令中的 `jingshuge-cli` 换为 `cargo run -q -p jingshuge-cli --`，或构建后使用 `target\release\jingshuge.exe`（源码构建的命令行可执行文件与 `jingshuge-cli.exe` 是同一程序）。
- 安装版会把专用 shim 目录（`%LOCALAPPDATA%\JingShuGe\cli`）加入用户 PATH 并注册 App Paths，安装后可直接输入 `jingshuge-cli`、`jsg` 或 `txt2epub`；升级安装会自动清理旧版写入用户 PATH 的安装根目录。免安装版可手动运行 `jingshuge-cli ai-setup` 完成同样接入（`--remove` 撤回）。

## 先让工具自我介绍

```powershell
jingshuge-cli capabilities --json        # 机器可读工具名片：命令、格式、退出码、JSON 约定、标准 JSON Schema 与字段说明
jingshuge-cli capabilities --json-ascii  # 同上，但非 ASCII 字符转义为 \uXXXX，输出纯 ASCII
jingshuge-cli --help                     # 总用法（也可放在任何命令后：jingshuge-cli export --help）
jingshuge-cli --version
```

`capabilities --json` 包含全部命令与示例、各命令的 `input_formats`、`input_notes`（输入格式说明，含 `epub_preservation`/`epub_defaults`/`epub_limits` 与 `docx_preservation`/`docx_defaults`/`docx_limits` 保留规则和边界）、`exit_codes`、`json_envelope`、`export_revision_options`、中文说明键 `plan_schema`/`rules_pack_schema`、标准 JSON Schema（Draft 2020-12）键 `plan_json_schema`/`rules_pack_json_schema`（`additionalProperties: false`，可直接用于校验器或生成参数）以及 `docs` 链接，AI 助手或脚本读完这一条即可开始调用，不必猜参数。名片中的 `stdout_encoding` 固定为 `utf-8`，`aliases` 列出 `jingshuge-cli`、`jsg`、`txt2epub`。`--json` 与 `--json-ascii` 都可放在命令前或命令后；每条命令都有独立的分命令帮助（`jingshuge-cli <命令> --help`）。

## 命令一览

| 命令 | 输入 | 作用 |
| --- | --- | --- |
| `capabilities` | 无 | 输出机器可读或中文能力清单，供 AI 助手识别命令、格式、示例与退出码 |
| `ai-setup` | 无 | Windows 下在专用 shim 目录生成 `jingshuge-cli`/`jsg`/`txt2epub` 转发脚本，加入当前用户 PATH、注册 App Paths 并清理旧安装目录 PATH；`--remove` 撤回 |
| `inspect` | TXT、EPUB、DOCX | 检查行数和行级候选；TXT 另报文件编码，EPUB/DOCX 只统计提取文本的行形候选（`encoding` 为 `utf8`，不解析原书样式与附件） |
| `structure` | TXT、EPUB、DOCX | 基于整本上下文生成卷、章和原文范围（EPUB 优先沿用原书导航目录）；`--titles` 显示标题，`--summary` 只输出精简 JSON；接受与 `review`/`export` 相同的清理选项，其中仅规则包 `exclude` 影响卷章判定 |
| `headings` | TXT、EPUB、DOCX | 只读列出非标准章首和缺号区间复核候选，不改变默认分章分卷；接受清理选项，其中仅规则包 `exclude` 影响候选判定 |
| `lines` | TXT/EPUB/DOCX | 按行号读取正文片段（只读，最多 200 行），供人工切分和修订前查看 |
| `verify` / `audit` | EPUB | 检查 ZIP、mimetype、OPF、spine、导航、封面、目录章号连续性和常见残留 |
| `review` | TXT、EPUB、DOCX | 在原稿上生成清理建议和文本指纹；默认隐藏正文，`--text` 显示原文和替换内容 |
| `split-plan` | TXT/EPUB/DOCX | 为超过 2 万字的超大章给出切分建议（只读） |
| `export` | TXT、EPUB、DOCX | 另存为 UTF-8 TXT、EPUB 3、AZW3 或 KFX；默认不清理、不覆盖已有文件 |

`export_edit` 与 `export-edit` 是 `export` 的等价别名（`export_edit --help` 也可正常查看导出帮助）。`capabilities.commands` 中列出的每个命令名（含 `export_edit`）都能直接运行或通过 `--help` 查看用法。

每条命令均支持多个输入文件（`lines`、`split-plan`、`--plan`、修订选项除外，只接受一个文件）、`--json` 和 `--`。文件名以连字符开头时放在 `--` 后。输出包含用户指定的路径，向外分享报告前请检查文件名和路径。`inspect` 的宽松候选数包含严格候选，候选数、分章数和清理建议数都不能代替人工准确率评估。

`ai-setup` 只改当前用户自己的设置，不修改其他工具的配置文件：

- **shim 目录与 PATH**：用户 PATH 只加入 `%LOCALAPPDATA%\JingShuGe\cli`（去重后置于末尾），不再把安装根目录放进 PATH。该目录里生成 `jingshuge-cli.cmd`、`jsg.cmd` 和 `txt2epub.cmd` 三个 ANSI 编码转发脚本，内容是用完整路径调用原 `jingshuge-cli.exe` 并透传 `%*`（不用符号链接，避免 Windows 下加载同目录 `jingshuge_engine.dll` 失败）。安装根目录因此不会把卸载程序或其他内部文件暴露到全局命令搜索中。
- **旧 PATH 自动迁移**：每次运行 `ai-setup`（包括安装器每次安装时自动执行）都会从用户 PATH 中移除旧安装根目录。清理目标来自当前程序所在目录、App Paths 原默认目标所在目录以及上次 `CliSetup` 状态记录的目录，按不区分大小写的完整路径比对，不会误删子目录或其他软件目录。
- **App Paths 与状态**：写入 `HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\jingshuge-cli.exe`（默认值为当前 `jingshuge-cli.exe` 完整路径）；在 `HKCU\Software\JingShuGe\CliSetup` 记录 `PathAdded`（本次是否新追加 shim 目录到 PATH）、`Directory` 与 `ShimDirectory`。读写 PATH 保留原值的 `ExpandString` 类型及其中未展开的 `%...%` 变量，完成后广播环境变量变更（已打开的终端需重开才会看到新 PATH）。
- **卸载与撤回**：安装版卸载时自动执行 `ai-setup --remove`，便携版可手动运行。撤回时删除上述三个 `.cmd` 文件并尝试删除空的 shim 目录（目录非空时保留其他文件）；当 `PathAdded` 为 `1` 时从用户 PATH 移除 shim 目录，安装根目录的 PATH 项一并移除；App Paths 仅在其默认注册值精确等于当前 `jingshuge-cli.exe` 路径时删除。

非 Windows 平台运行 `ai-setup` 直接报错退出。

## 通用输出与参数文件：`--json`、`--json-ascii`、`--args-file`

- **`--json`**：标准输出写入 UTF-8 编码的单行紧凑 JSON（末尾一个换行），可放在子命令前或后。不带 `--json` 的文本输出也是 UTF-8（名片中 `stdout_encoding` 即 `"utf-8"`）。
- **`--json-ascii`**：隐含 `--json`，把输出中所有非 ASCII 字符转义为 `\uXXXX`（补充平面字符按 UTF-16 代理对写成两个 `\uXXXX`），最终输出为纯 ASCII，JSON 解析后中文原文不变。参数错误（退出码 2）的 JSON 错误体同样按 ASCII 转义输出。与 `--json` 一样可放在子命令前后；重复指定 `--json-ascii` 或用于不支持 `--json` 的命令（如 `ai-setup`、`--help`）会报参数错误。与 `--json` 同时出现时按 `--json-ascii` 输出纯 ASCII。
  - **Windows PowerShell 5.1 特别说明**：Windows PowerShell 5.1 默认用系统代码页（简体中文系统为 GBK）解码原生子进程的标准输出，直接管道 `jingshuge-cli ... --json | ConvertFrom-Json` 可能把 UTF-8 中文解成乱码，甚至破坏 JSON 引号导致转换报错。改用 `jingshuge-cli ... --json-ascii | ConvertFrom-Json` 可彻底避免（纯 ASCII 在 GBK 与 UTF-8 下字节完全相同）。也可以改用 PowerShell 7（默认 UTF-8），或先执行 `[Console]::OutputEncoding = [System.Text.Encoding]::UTF8`。Python 脚本读取时建议 `subprocess.run(..., capture_output=True)` 后 `stdout.decode('utf-8')` 再 `json.loads`，不依赖控制台代码页。
- **`--args-file 参数.json`**：从 UTF-8 JSON 文件（允许 UTF-8 BOM）读取一个**字符串数组**作为完整参数列表展开到 `--args-file` 所在位置。数组元素就是独立的 argv 项，**第一个元素应是子命令名**（例如 `["review", "--json", "--text", "我的书稿.txt"]`），不需要也不应再写程序名。
  - 文件大小上限 4 MiB；数组内每个元素必须是字符串（数字、对象等会被拒绝）；不支持在参数文件内再写 `--args-file` 嵌套；命令行上 `--args-file` 也不能重复指定，其后必须紧跟非空、且不以 `-` 开头的文件路径（因此如果路径以 `-` 开头，请改用 `./-名称.json` 形式）。`--` 之后的 `--args-file` 不展开，只当普通文件路径。
  - 数组内的相对路径（书稿、`--plan`、`--rules-file`、封面等）按**当前工作目录**解析，与直接写在命令行上完全一致；参数文件本身则按命令行给出的路径读取。数组内可以写 `--json`/`--json-ascii`，也可以在命令行上写 `--json`/`--json-ascii` 与之混用：两边同时写 `--json` 视为同一次请求（不报重复），`--json-ascii` 隐含 `--json` 并输出纯 ASCII；只有同一来源内重复写（例如命令行两次 `--json`，或数组内两次 `--json`）才报参数错误。读取或解析参数文件失败的参数错误，只有在原始命令行（`--` 前）已带 `--json` 或 `--json-ascii` 时才输出 JSON 错误对象。

## 退出码与参数错误

- 退出码 `0` 表示全部成功；`1` 表示至少一本失败或输出写入失败；`2` 表示参数错误；`130` 表示取消。
- 参数错误在读取书稿前报告，不会创建任何输出。**带 `--json` 或 `--json-ascii` 时**标准输出写入一条 JSON 错误对象（`--json-ascii` 时非 ASCII 转义为 `\uXXXX`），标准错误为空：

```json
{"schema_version":1,"stage":"arguments","error":{"code":"invalid_arguments","message":"未知选项：--bogus。以连字符开头的文件名请放在 -- 后。"}}
```

- 不带 `--json` / `--json-ascii` 时标准输出为空，标准错误第一行是“参数错误。”加具体原因（未知选项、重复或冲突的选项会点名选项本身），并提示用 `--help` 查看用法；不再打印整段帮助。
- 退出码为 `1` 时标准输出仍是完整的 JSON 报告，应逐本检查每项的 `error.code` 与 `error.message`；已成功创建的文件会保留。

## 从诊断到复核

```powershell
jingshuge-cli inspect --preview 5 "书稿.txt"
jingshuge-cli structure --titles "书稿.txt"
jingshuge-cli structure --json --summary "书稿.txt"
jingshuge-cli headings --json "书稿.txt"
jingshuge-cli verify --json "成品.epub"
jingshuge-cli review --text "书稿.txt" "第二本.epub" "草稿.docx"
jingshuge-cli lines --json --fingerprint <指纹> --start 100 --count 30 "书稿.txt"
jingshuge-cli split-plan --json --fingerprint <指纹> --chapter 0 "书稿.txt"
```

`structure --json` 的 `schema_version` 为 `2`，`volumes[].chapters[]` 给出 `volume_index`、`chapter_index`（**全书**章节序号，从 0 起跨卷连续递增，可直接用于 `--split`、`--volume-start`、`split-plan --chapter` 与 `volume_starts`）、`chapter_index_in_volume`（**卷内**序号，每卷从 0 起）、`title`（不含章号的标题文字，原书目录标签见导出后的 nav 或 `--titles` 行原文）、`number`（可空章号）、`heading_line`、`start_line`、`end_line_exclusive`；`diagnostics` 里的 `chapter_index` 也是全书序号、`chapter_index_in_volume` 是卷内序号。EPUB 有可用 nav/NCX 目录时 `structure` 沿用该目录的卷章划分，章序号与 `review`、`split-plan`、`export` 完全一致；EPUB/DOCX 顶层 `encoding` 为 `"utf8"`（提取文本编码），`input_bytes` 为电子书文件字节数。`diagnostics` 给出重章、缺号、重号、回退与卷号异常；`oversized_chapters` 列出工作长度（`body_units`，UTF-16 单元，含行内空白和标点）严格大于 20,000 的章节。`--summary` 只保留 `volumes`、`oversized_threshold`、`oversized_chapters`、`diagnostics`，去掉重复的 `book` 明细，适合大书。标题默认隐藏，`--titles` 才显示。`inspect` 与 `structure` 的 `nul_character_count` 只统计正文里的 NUL 控制字符，不含 EPUB/DOCX 内部图片锚点（正常带插图的电子书为 `0`，不再触发 NUL 警告）。`verify --json` 的 `volumes` 是成品中带 `epub:type="part"` 的卷分区页数（没有显式卷页时为 `0`），与 `export` 回执的 `volumes`（分卷数，含隐式第一卷）口径不同，不要直接比较。

`lines` 按行号读取正文（从 1 开始；`--count` 默认 50，范围 1–200），必须带 `review` 返回的 `--fingerprint`，书稿变化会被拒绝。`split-plan --chapter 章节序号` 给出 `mode`、`reason`、`cuts[line, heading, preview, natural, units]`、`segments` 与 `batch_valid`；把每个 cut 作为 `export --split 章节序号 行号 新标题` 即可采纳，导出时会重新校验。两个命令都只读，`--json` 的 `stage` 分别为 `body_lines`、`split_plan`。

`--preview N` 范围为 0 至 2000，只用于 `inspect`。`review --text` 会在本机终端或 JSON 中显示被标记行的原文，行内修改还显示替换内容；整行删除时没有替换内容。`--protect` 可多次指定，对原始行做区分大小写的字面子串匹配，命中保护词的整行保留。`headings` 只返回候选行号、版式类别和序号，供人工复核非标准章首或缺号区间候选，不会修改原文或改变默认分章、分卷、导出目录。详见[正文清理规则](CLEANUP_RULES.md)。

## 清理选项（review、structure、headings、split-plan、export 通用）

| 选项 | 说明 |
| --- | --- |
| `--protect 关键词` | 保护含关键词的整行（字面匹配，可重复） |
| `--ad-word 词组` | 自定义广告词，2–30 字，可重复 |
| `--allow-line 整行` | 整行白名单（去首尾空白精确匹配），可重复 |
| `--cleanup-rule 规则` | 逐行自定义规则“查找 => 替换”或 `/正则/标志 => 替换`，可重复 |
| `--rules-file 文件` | UTF-8 规则文件：逐行文本，或以 `{` 开头的 JSON 规则包 |
| `--watermarks` | 清理括号网址与“首发更新@…”站点尾缀水印 |

文本规则格式为 `查找 => 替换` 或 `/正则/标志 => 替换`，正则支持 `g/i/m/s/u/x` 和 `$1` 捕获，替换留空且整行清空时删除该行。复核与导出必须提供相同的自定义选项；格式或正则无效时该本报错并停止（报错包含条号与原因，例如“自定义规则第 1 条包含不支持的正则标志 b；支持 g、i、m、s、u、x”）。

### JSON 规则包（`--rules-file`）

规则包只追加、不覆盖内置规则。字段全部可选：`version`（出现时必须为 `1`）、`name`（1–60 字单行文本，不含换行或 NUL，仅供识别）、`cleanup`（同文本规则）、`allowLines`（整行白名单）、`adWords`（自定义广告词）、`exclude`（行级排除正则）。未知字段、拼错字段或类型错误会直接报错，并指出具体字段（例如 `unknown field \`excludes\``）。标准 JSON Schema（Draft 2020-12）见 `capabilities --json` 的 `rules_pack_json_schema`；导出计划的对应 Schema 见 `plan_json_schema`（含 `font_size_percent` 等范围与 `additionalProperties: false`）。

```json
{
  "version": 1,
  "name": "示例规则包",
  "cleanup": ["某词 => 某替换"],
  "allowLines": ["某整行"],
  "adWords": ["某站点"],
  "exclude": ["^第\\d+章 他说"]
}
```

`exclude` 里的正则命中整行时，该行仍留在正文里，但不再被当作章首或卷首，用来修正“正文里正好长得像章节标题”的误判。它只做减法，默认不提供任何排除规则，因此不开规则包时行为与内置规则完全一致。`exclude` 同时作用于 `structure`、`headings`、`split-plan`、`review` 与 `export`，各命令的卷章目录与 `chapter_index` 因此保持一致；其余清理选项（`--protect`、`--ad-word`、`--allow-line`、`--cleanup-rule`、`--watermarks`）在 `structure`/`headings` 中只校验格式与正则有效性，不改变结构或候选结果。

规则包的 `rules_pack_json_schema` 校验结构、类型、范围与基本格式（含 `name` 长度 1–60 且不含换行/NUL）；`exclude`/`cleanup` 正则能否编译等语义校验以 CLI 运行时中文报错为准。

## 采纳清理建议

`export` 默认保留每一行。要采纳建议，有三种互相独立的清理选择：

| 写法 | 含义 |
| --- | --- |
| （不写） | 不清理，逐行保留原稿 |
| `--apply-all` | 采纳当前书稿全部未保护的建议 |
| `--accept 3,5` | 只采纳指定原稿行号（从 1 起，英文逗号分隔，不能重复），须搭配 `--fingerprint` 与相同保护选项 |
| `--keep 2,4` | 在自动采纳或计划模式下保留指定行不被采纳，须与 `--apply-all` 或 `--plan` 同用 |
| `--no-cleanup`（同义 `--metadata-only`） | 只应用 `--plan` 的元数据/封面/版式/`volume_starts` 与显式手动修订，不自动采纳任何清理建议；不能与 `--apply-all` 或 `--accept` 同用 |

**注意**：`--plan` 使用与桌面端相同的导出计划，默认采纳未明确保留的建议（`keep_lines` 与 `--keep` 中列出的行除外）。只想写入书名、作者、封面、版式或卷名而不自动清理正文时，请加 `--no-cleanup`（或 `--metadata-only`）。`--accept` 与 `--plan` 不能同用。

核对指纹的流程：

```powershell
$review = jingshuge-cli review --json-ascii --text --protect "作者声明" "书稿.txt" | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw $review.results[0].error.message }
$plan = $review.results[0].result
$plan.rows | Format-List line, reason, delete_line, original, replacement
jingshuge-cli export --accept "3,5" --fingerprint $plan.fingerprint --protect "作者声明" --out "选定修改.txt" "书稿.txt"
```

- 指纹是解码或提取后的 UTF-8 文本 SHA-256。导出会重新读取书稿和计算建议；内容已变、所选行已受保护或已无建议时中止该本导出。
- `--apply-all` 与 `--accept` 互斥。`--apply-all` 也可同时提供 `--fingerprint` 以确认书稿未变。
- 自定义清理条目（`--ad-word`、`--allow-line`、`--cleanup-rule`）同样用于 `export`；复核时采用的自定义条目应与导出时一致，否则所选行可能已不在建议中而被拒绝。

## 修订与编辑（改章节名、卷名、定卷首、添加内容、切分超大章）

行号修订（`--replace`、`--insert-before`、`--join`、`--rename-heading`、`--split`）与 `--accept` 都先以 `review --json` 取得 64 位十六进制 `--fingerprint`；它证明你看到的是同一份提取文本。`--volume-start` 只调整分卷、不改变行号，单独使用时可不传 `--fingerprint`（与其他修订同用或希望确认书稿未变时可一并传入，传入时同样会校验指纹）。行号是解码或提取后的原稿行号（从 1 开始，对 `.epub` 与 `.docx` 均指提取后正文的逻辑行号，段内软换行不占新行号）；`--split` 与 `--volume-start` 的章节序号取 `structure --json` 中的**全书** `chapter_index`（从 0 开始，不要误用卷内的 `chapter_index_in_volume`）。修订选项可重复给出，不能作用于同一行两次，且会自动拒绝标题、空行、分隔线、受保护行、超长行、含 NUL 或含插图锚点的行（`--rename-heading` 与 `--split` 专门针对标题）。

| 选项 | 作用 |
| --- | --- |
| `--replace 行号 文字` | 整行替换。文字可含换行（参数里可直接换行，或用 `\n` 转义），最多 64 行、合计不超过 256 KiB，可用来把一个段落行拆成多行或补充内容；每一行都必须是非空正文 |
| `--insert-before 行号 文字` | 在指定可编辑正文行之前插入一行或多行（`\n` 转义表示换行）。目标行必须是可编辑正文行，不能是标题、空行、分隔线或受保护行 |
| `--join 行号` | 与下一行接句，保留第二行行尾和两行所有空格 |
| `--rename-heading 行号 新标题` | 改写已识别的章名或卷名。章名可只写新名称，自动保留原章号前缀（如“第8章 ”）；卷名需带完整卷标（如“第二卷 下”）；新标题不能含广告标题或分隔线 |
| `--split 章节序号 行号 新标题` | 在超过 2 万字的超大章内，于指定正文行之前插入一个“新章节标题行”，把一章切成两章。新标题必须能被本书识别为章节标题（如“第一章 长章（续）”）；切分点不能是章节标题行，切分后两章都必须有正文。与桌面端“人工切分”使用同一套校验 |
| `--volume-start 章节序号 卷名` | 从该章开始拆出一个新卷并命名（设为卷首 / 调整卷名）。章节序号从 0 起；`--volume-start 0 第一卷` 给第一卷命名。可与计划文件里的 `volume_starts` 同用，同名章节序号的 `--volume-start` 覆盖计划中的条目；仅在导出非 TXT 格式时生效，导出结果与目录会按新分卷重排 |
| `--volume-start-file 文件.json` | 从 UTF-8 JSON 文件批量读取卷首数组（≤4 MiB），元素支持 `{"chapter_index":0,"name":"卷一"}`、`{"index":0,"name":"卷一"}` 或 `[0,"卷一"]`。文件内序号不可重复；与 `--volume-start` 同用时后者覆盖同序号项。与 `--volume-start` 一样只限单输入、不改行号、单独使用可不带 `--fingerprint` |

批量重命名整本多卷的示例：

```powershell
# volume-starts.json: [{"chapter_index":0,"name":"第一卷 风起"},{"chapter_index":50,"name":"第二卷 云动"}]
jingshuge-cli export --json --no-cleanup --volume-start-file volume-starts.json --out 重命名卷.epub 书稿.txt
```

示例：

```powershell
# 修正错行、接句、改章名
jingshuge-cli export --json --fingerprint <指纹> --replace 12 "修订后的整行。" --join 20 --rename-heading 8 "新章名" --out 新稿.txt 原稿.txt
# 在正文第 120 行前插入两行新内容（\n 转义）
jingshuge-cli export --json --fingerprint <指纹> --insert-before 120 "新插入的第一行。\n新插入的第二行。" --out 新稿.txt 原稿.txt
# 人工切分超大章：先看建议，再按 cut 施加
jingshuge-cli split-plan --json --fingerprint <指纹> --chapter 3 原稿.txt
jingshuge-cli export --json --fingerprint <指纹> --split 3 120 "第4章 新章" --out 新稿.epub 原稿.txt
# 定卷首、改卷名，并同时套用导出计划（书目、封面、版式）
jingshuge-cli export --json --plan 计划.json --fingerprint <指纹> --volume-start 1 上卷 --volume-start 12 下卷 --rename-heading 12 "第十二章 转折" --out 成品.epub 原稿.txt
```

组合规则：

- 修订可与 `--plan`、`--apply-all`、`--accept`、`--volume-start`、`--keep` 一起使用：`--replace`/`--join`/`--rename-heading`/`--split`/`--insert-before` 作用于与清理建议不同的行；若某行既有采纳/保留的选择又被手工修订，导出会报“第 N 行已有明确选择”并停止，请先撤销其中一项。
- `--plan` 含 `chapters` 章节清单（见下文）时不能与修订同用，且必须提供 `--fingerprint`。
- `--split` 在导出前用与桌面端相同的校验重新检查切分点（章节序号存在、该章超过 2 万字、切分行位于正文内部、新标题可识别、切分后两章非空）；错误信息会带上“--split 第 N 章第 M 行：…”前缀。
- 手工修订或切分改变卷章结构时导出会失败关闭（“所选修订或人工切分会改变卷章目录，已停止导出…”），不会产出目录错乱的文件；只有 `--split` 与 `--insert-before` 插入的新章节标题行、以及 `--rename-heading` 的新标题是被允许的结构变化。

## 导出计划（`--plan plan.json`）

`--plan` 让命令行使用与桌面端相同的导出计划（书目信息、封面、卷首调整、字体、阅读器排版与目录页）。仅支持单个输入文件，不能与 `--accept` 同用；与修订、`--volume-start`、`--keep` 可同用；`--title` 可覆盖计划中的 `title`。计划文件为 UTF-8 JSON，`schema_version` 必须为 `1`；未知字段和错误类型会被拒绝并指出具体字段。`cover` 与 `layout.font_file` 为相对计划文件所在目录的路径（也支持绝对路径），分别限制 16 MiB 与 32 MiB。`cover` 支持 **PNG、JPEG、WebP**：PNG 按原字节直接嵌入，JPEG/WebP 自动解码并转为 PNG 后嵌入（转换与解码均限单张宽高不超过 16384 像素、PNG 成品不超过 16 MiB）；读取或解析失败时错误信息会给出解析后的绝对路径与具体原因（文件不存在、超限、格式不支持或解码失败）。

除 `schema_version` 必填外，其余字段均可选：

| 字段 | 说明 |
| --- | --- |
| `schema_version` | 必填，必须为 `1` |
| `title` / `author` | 书名与作者；`title` 省略时 TXT 取输入文件主名，EPUB/DOCX 优先取原书书名（无则取文件主名），`--title` 可覆盖；`author` 留空时 EPUB/DOCX 继承原作者 |
| `keep_lines` | 整数数组：默认采纳建议时保留的行号 |
| `cover` | 封面路径：支持 PNG（原字节嵌入）与 JPEG/WebP（自动转 PNG），相对计划文件所在目录解析；省略时 EPUB 输入继承原封面（原 PNG/JPG 字节直写）；DOCX 与 TXT 无原封面继承，指定后生成封面页 |
| `volume_starts` | `[{chapter_index, name}]`，从 0 起的全书章节序号分卷并命名；番外可归到最后一卷 |
| `chapters` | `[{line, title}]`，外置章节清单：`line` 从 1 起严格递增，`title` 必须与原行去掉两端空白后相同。使用后必须传 `review --json` 的 `--fingerprint`，按清单锁定目录（删除分隔线后会重新定位章首并复查每个标题）；EPUB 输入使用后解除原导航树锁定，按该清单生成目录 |
| `metadata.translator` / `publisher` / `isbn` | 译者、出版社、ISBN（10 或 13 位，允许空格连字符）；EPUB/DOCX 输入省略时继承原书 |
| `metadata.language` | BCP 47 语言码；TXT 默认 `zh-CN`。EPUB/DOCX 输入下未显式填写该字段时继承原书语言（原书也无语言时回退默认语言） |
| `metadata.subjects` | 分类数组 |
| `metadata.description` | 简介 |
| `metadata.date` | `YYYY-MM-DD` |
| `metadata.identifier` | 固定标识；`layout.refresh_identifier` 优先 |
| `metadata.series` / `series_index` | 丛书名与序号 |
| `layout.font_size_percent` | 字号百分比，0 保持默认；否则 50–300 |
| `layout.line_height_percent` | 行高百分比，0 保持默认；否则 100–300 |
| `layout.page_margin_tenths` | 页边距（0.1 em），0 保持默认；0–200 |
| `layout.first_line_indent_tenths` | 首行缩进（0.1 em），0 保持默认；0–100 |
| `layout.font_name` / `font_file` | 字体族名，可同时嵌入 TTF/OTF（须同时填写 `font_name`） |
| `layout.toc_page` | 生成可点击的正文目录页 |
| `layout.custom_css` | 追加在推荐 CSS 之后的 CSS，合计不超过 64 KiB |
| `layout.preserve_source_css` | 布尔，默认 `false`：仅 EPUB 输入导出电子书时生效，把清洗后的原书 CSS（剔除 `@import`、外部 `url()` 与 `!important`，上限 256 KiB）放在基础样式之后、`custom_css` 之前；DOCX 直接粗斜体/表格/插图等富内容始终保留，不受该开关影响 |
| `layout.reader_profile` | `generic`（默认）或 `wechat`、`zhangyue`、`qqreader`、`duokan`、`migu`、`readest`、`kobo` |
| `layout.reader_layout` | `standard`（默认）、`indent-css`、`no-indent`、`preserve` |
| `layout.merge_lines` | 合并软换行为段落 |
| `layout.refresh_identifier` | 在标识中混入导出时间以刷新阅读器缓存 |
| `layout.chapter_links` | 在章顶加入“返回目录” |
| `layout.group_size` | 卷内章节数超过该值时增加目录分组层级 |

完整示例：

```json
{
  "schema_version": 1,
  "title": "示例书名",
  "author": "示例作者",
  "keep_lines": [],
  "cover": "cover.png",
  "volume_starts": [{"chapter_index": 0, "name": "上卷"}],
  "metadata": {
    "translator": "",
    "publisher": "",
    "isbn": "",
    "language": "zh-CN",
    "subjects": ["示例分类"],
    "description": "示例简介"
  },
  "layout": {
    "font_size_percent": 0,
    "line_height_percent": 0,
    "page_margin_tenths": 0,
    "first_line_indent_tenths": 0,
    "font_name": "",
    "font_file": "",
    "toc_page": false,
    "custom_css": "",
    "reader_profile": "generic",
    "reader_layout": "standard",
    "merge_lines": false,
    "refresh_identifier": false
  }
}
```

`layout.reader_profile` 非 `generic` 时，计划中的 `reader_layout`、`merge_lines`、`toc_page` 会被替换为该阅读器的推荐值：首行缩进按「阅读器接管则不预写、不接管则由预设给」分配——微信读书（由阅读器自身「首行缩进 / 首行顶格」开关控制，书内内联缩进会被其设置覆盖）、掌阅（`zhangyue`）、多看阅读、咪咕阅读（`migu`）与 Readest（默认自带首行缩进）均为 `no-indent` 不预写缩进；QQ阅读（`qqreader`，实测默认不自动加首行缩进）与 Kobo（`kobo`）为 `standard` 标准段落（正文段前写两个全角空格，不使用内联 `text-indent`，文本级缩进不被 CSS 覆盖或剥除）。所有非通用预设均合并软换行并关闭目录页，推荐 CSS 追加在自定义 CSS 之前：`body{margin:0;padding:0}` 把左右边距交还给阅读器（不再额外写 `p{margin:0}`，段距留给阅读器）；Kobo 使用 `body{font-size:inherit;line-height:inherit;margin:0;padding:0}`，用 `inherit` 中和桌面快照可能写入的显式字号与行高，避免固定行高或百分比字号削弱 Kobo 的字号/行距滑杆（CLI 本身不注入 100/180 等 metrics，最小计划只需写 `reader_profile`）。`generic`（含默认空值）不改动计划中的显式排版字段。自定义 CSS 仍排在最后，可覆盖预设；合计超过 64 KiB 时引擎拒绝导出。`reader_profile` 也与桌面排版页、安卓排版卡片适用同一套推荐值。

`capabilities --json` 的 `plan_json_schema` 与运行时校验的范围：Schema 覆盖结构、类型、枚举、数值范围与基本格式（`volume_starts[].name` 允许空串或纯空白，此时沿用自动命名「第N卷」；写入非空 `font_file` 时要求同时有非空 `font_name`；`metadata.isbn` 校验 10/13 位位数形态；`metadata.date` 校验 `YYYY-MM-DD` 形态）；ISBN 校验和、真实日历日期（如闰年）、封面/字体文件是否存在、大小与内容匹配等语义校验由 CLI 在运行时完成，中文字段名或解析后的绝对路径会出现在错误信息中。

`layout.reader_layout` 可选 `standard`（默认，两端对齐 + 全角空格缩进）、`indent-css`（两端对齐 + 内联 `text-indent:2em`，供手动选择或需要内联缩进的其他阅读器使用）、`no-indent`（两端对齐无缩进）或 `preserve`（保留原始换行的旧输出）；`merge_lines` 合并软换行：空行、上一行以句末标点收尾或下一行带行首缩进时另起段落；插图行、含行内图的行、表格行与富样式行不会被合并。`chapters` 模式以清单为准，删掉分隔线后重新定位章首并复查每个标题。

## 另存与批量

直接另存默认保留所有行。`--out` 仅接受一个输入，格式取决于目标扩展名（`.txt`、`.epub`、`.azw3` 或 `.kfx`，不区分大小写）。TXT 电子书书名默认取输入文件主名，EPUB/DOCX 优先取原书书名（无则取文件主名），均可用 `--title` 指定。AZW3/KFX 会先生成带元素锚点的中间 EPUB，再由内置 boko 0.6.0 库转换；中间文件与最终目标都不会覆盖已有文件。

`--out-dir` 要求已有目录及 `--format txt|epub|azw3|kfx`。文件主名默认追加 `-整理`，例如 `甲.txt` 导出到该目录得到 `甲-整理.txt`。为避免同一批输入撞名导致后半批失败：**同一批内不同输入路径的目标文件名冲突时**（例如 `coll/a/同名.txt` 与 `coll/b/同名.txt`，或同目录下 `同名.txt` 与 `同名.epub`），工具会自动为冲突项保留这些输入公共父目录下的相对子目录（必要时自动创建该内部子目录），仍冲突则文件名追加输入路径短哈希。磁盘上已存在的旧目标文件**仍然拒绝覆盖**，逐本报 `目标文件已存在，请另选文件名` 并继续处理后续书稿；把同一个输入路径重复传两次也会因目标已存在而第二本失败。若修订改变原卷章名、章号或回映后的起点，也会停止该本导出。`--out-dir` 根目录本身不会自动创建。批量导出在写入前检查每个输入文件，批次开始时缺失的路径按失败报告，避免把上一项刚生成的副本又当作输入。

导出回执的 `output_hash` 是当次输出文件字节的 SHA-256，用于核对“这份成品是否被改动”；EPUB 的 `dcterms:modified` 写入当前 UTC 时间（秒级），同一书稿在不同秒重复导出时 `output_hash` 与文件 SHA-256 可能不同，不要用跨次导出的哈希比较来判断可复现。AZW3 写入时间戳也会变化，KFX 在相同源 EPUB 下字节稳定（见[电子书格式说明](EBOOK_FORMATS.md)）。

### XML 1.0 非法控制字符处理（`--sanitize-xml-controls`）

部分旧 TXT 带有 NUL、`U+0008`、`U+000B` 等 XML 1.0 不允许的控制字符，EPUB 打包器会拒绝导出（默认严格防护不变）。`export` 提供显式开关（只在内存中的解码文本上处理，**绝不修改原文件**，不删除换行符，因此行号与修订行号保持与原稿一致）：

```powershell
# 删除非法控制字符（裸写 --sanitize-xml-controls 默认即 remove）
jingshuge-cli export --json --sanitize-xml-controls --out 净化后.epub 原稿.txt
# 或 --sanitize-xml-controls=remove / =replace / =report（空格分隔值也支持）
jingshuge-cli export --json --sanitize-xml-controls=replace --out 替换后.epub 原稿.txt
jingshuge-cli export --json --sanitize-xml-controls=report --out 报告测试.epub 原稿.txt
```

- 处理范围与导出校验完全一致：除制表符、换行、回车以外的 `U+0000–U+001F` 控制符，以及 `U+FFFE`、`U+FFFF`。
- `remove`（默认）删除这些字符；`replace` 替换为 `U+FFFD`；`report` 只统计不改字——若正文确实含非法字符，导出 EPUB 仍会拒绝，但错误信息会附上总数、按码点统计与样例行号，方便先摸清规模再决定 `remove` 或 `replace`。
- 指纹与哈希：若传入 `--fingerprint`，仍按**未净化的原稿解码文本**核对；回执 `source_hash` 也是未净化原稿文本的 SHA-256（与 `review` 的 `fingerprint` 一致），成品 `output_hash` 是输出文件字节哈希。
- 回执新增 `xml_sanitization`（仅在使用该开关时输出）：`{"mode":"remove","total":12,"modified":12,"by_codepoint":{"U+0008":5,"U+0000":7},"sample_lines":[3,18]}`。

```powershell
jingshuge-cli export --out-dir "." --format epub "甲.txt" "乙.docx"
jingshuge-cli export --out-dir "." --format kfx "甲.txt" "乙.docx"
jingshuge-cli export --apply-all --protect "作者声明" --out-dir "." --format txt "甲.txt" "乙.epub"
```

EPUB 输入导出 EPUB/AZW3/KFX 默认继承原封面、原插图、多级目录、粗斜体、居中、引用、列表、表格、脚注与内部链接，细节见下文「EPUB 输入（EPUB in）」；DOCX 输入同样默认保留支持的插图、表格、脚注、富样式与内部链接（不继承封面与原书 CSS），细节见「DOCX 输入（DOCX in）」。格式边界见[电子书格式说明](EBOOK_FORMATS.md)。AZW3/KFX 在引擎内转换；转换失败时该本导出给出中文错误，不产生半成品。导出只创建新文件，不能覆盖原稿或已有目标。建议先复核正文，尤其是分隔线、站点名称和联系方式。

## EPUB 输入（EPUB in）

`.epub` 可以直接传给 `inspect`、`structure`、`headings`、`lines`、`review`、`split-plan` 和 `export`，命令参数、指纹与行号规则与 `.txt` 完全相同：

```powershell
jingshuge-cli structure --json --titles 原书.epub
jingshuge-cli review --json --text 原书.epub
jingshuge-cli export --json --out 整理后.epub 原书.epub
jingshuge-cli export --json --apply-all --fingerprint <指纹> --out 清理后.epub 原书.epub
```

- **指纹与行号**：`fingerprint` 是提取后 UTF-8 文本的 SHA-256；行号从 1 起。段内 `<br/>` 记作同一个逻辑行内的换行符（U+2028），不另占行号。`--accept`、`--keep` 与所有修订参数共用这套行号。源 EPUB 被外部工具重新打包但正文文字未变时指纹不变；`export` 回执的 `source_hash` 也是这份正文指纹。
- **默认保留什么（导出 EPUB，或作为中间产物的 AZW3/KFX）**：不带 `--plan`、`--fingerprint` 也一样保留——
  - **封面**：原封面按原始字节与原格式（PNG 或 JPG）写入；`--plan` 提供 `cover`（PNG/JPEG/WebP，非 PNG 自动转 PNG）时优先使用自选封面。
  - **插图**：插图在原位置引用并按包内路径去重打包（多页引用同一图只存一份文件）；导出 TXT 时插图原位写作 `[插图]`。
  - **富样式**：粗体/斜体/粗斜体、居中、引用块、嵌套列表、表格（导出 TXT 时单元格间写制表符 Tab）、`<br/>` 软换行。
  - **脚注与链接**：EPUB 脚注输出为 `<aside epub:type="footnote">`，`noteref` 链接跳到对应脚注；跨文件相对链接（含子目录 `../` 链接）与同文件锚点链接重写到新页面锚点；外部 URL 与失效锚点降级为纯文本，不输出死链。全部内部链接与锚点可在导出后用 `verify` 复核。
  - **目录**：未用 `--plan` 的 `chapters` 锁清单且未显式拆卷时，沿用原书多级 nav/NCX 目录树（含子小节与分组标签）。
  - **书目**：未在 `--plan` 或 `--title` 里改写的书名、作者、译者、出版社、ISBN、主题、简介、语言自动继承原书。
- **目录与修订的配合**：
  - `--rename-heading` 改写某章标题行时，目录里指向该章的标签同步更新为新标题。
  - `--split` 在超大章正文里切出的新章会成为正文中的独立章（回执 `chapters` 增加），同时保持原书多级 nav 分组结构不变（与桌面端原目录树锁定约定一致）。若希望目录也按切分后的新章节列表重建，改用 `--plan` 的 `chapters` 给出全部目标章标题行与标题（使用 `chapters` 后按清单生成目录，不能再与 `--split` 等修订同用）。
  - 显式给出非空 `--volume-start` 或 `--plan` 的 `volume_starts` 时，按调整后的卷章生成目录，新拆出的卷名会写入 nav/NCX。
- **段落合并与原书 CSS**：EPUB 输入默认 `merge_lines=false`，不合并段落；`--plan` 中 `layout.merge_lines` 或 `reader_profile` 预设可显式开启，合并模式下富样式与插图同样保留。原书 CSS 默认不直接搬用（使用净书阁基础样式 + 富样式结构），需要时设 `--plan` 的 `"layout": {"preserve_source_css": true}`（引擎会清洗后再写入 `style.css`）。
- **超大章提示**：EPUB 有超大章时，`structure --json --summary` 的 `oversized_chapters`、`export --json` 的 `oversized_chapter_count` 数值字段与 `warnings` 都会提示（与 TXT 一致），可用 `split-plan` + `--split` 处理。
- **保护行与失败路径**：`lines` 把插图行显示为 `[插图]`；含插图锚点的行受保护，不能 `--replace`、`--join` 或作为插入点。纯图片/固定版式等提取不出正文文字（去掉插图占位后为空）的 EPUB 会报“电子书中没有可提取的文字，纯图片或固定版式电子书暂不支持整理导入”并失败退出，**不会创建输出文件**；损坏的 ZIP/EPUB 报 `input.invalid_archive` 等带 `message` 的错误。`inspect` 对 EPUB 只报告提取文本的行形候选（`encoding` 为 `utf8`），整本卷章请以 `structure` 为准。
- **重导入与批次**：带富样式/插图/脚注的页不依赖逐行 `data-jsg-lines`，净书阁重新导入自己导出的这类 EPUB 时按普通 HTML 恢复段落与富样式。`--out-dir` 批量、`--state-file`/`--resume` 断点续跑对 `.epub` 输入同样可用（状态记录每个输入 `.epub` 文件自身的 SHA-256 与导出参数，换文件或改导出选项后拒绝恢复）。

## DOCX 输入（DOCX in）

`.docx` 可以直接传给 `inspect`、`structure`、`headings`、`lines`、`review`、`split-plan` 和 `export`，参数、指纹与行号规则与 `.txt` 相同（指纹是提取后 UTF-8 文本的 SHA-256；段内 `<w:br/>` 软换行记作同一逻辑行内的换行，不占新行号；`structure` 按导入文本的标题行分章并带合成章序号）：

```powershell
jingshuge-cli structure --json --titles 书稿.docx
jingshuge-cli review --json --text 书稿.docx
jingshuge-cli export --json --out 带图整理后.epub 书稿.docx
jingshuge-cli export --json --plan 计划.json --out 带图成品.epub 书稿.docx
jingshuge-cli verify --json 带图整理后.epub
```

- **默认保留什么（导出 EPUB/AZW3/KFX）**：不带 `--plan` 或 `--fingerprint` 同样生效。
  - **插图原位与去重**：包内未加密的 PNG/JPG/GIF/WebP 按原位置保留（独占段落成独立图段，行内图留在文字原处），按包内路径去重打包（多段引用同一图只存一份文件，各 `<img>` 使用各自替代文字）。导出 TXT 时插图写作 `[插图]`。
  - **富样式与表格**：直接粗体/斜体（含 `val=0` 关闭与段落 `rPr` 默认）、居中、引用块、`numPr` 列表（区分有序/无序与嵌套层级）、表格（`tblHeader` 行作表头 `<th>`，其余 `<td>`）与 `<w:br/>` 软换行 `<br/>`。导出 TXT 时表格单元格间写制表符 Tab，软换行写为换行。
  - **脚注与链接**：标准脚注、尾注输出为 `<aside epub:type="footnote">`，注引用生成 `noteref` 链接跳到注文行；正文中注标记显示为 `〔注id〕`（脚注正文行也以 `〔注id〕` 开头）。`bookmarkStart` 书签与 `w:hyperlink w:anchor` 内部链接重写到新页锚点；外部 URL 与失效书签只保留文字，不生成死链。
  - **书目**：未在 `--plan` 或 `--title` 中改写的书名、作者、译者、出版社、ISBN、主题、简介与语言继承 `docProps/core.xml`（无 `dc:language` 时默认 `zh`）。
- **封面与目录**：DOCX 不继承原封面。`--plan` 的 `cover` 指定 PNG/JPEG/WebP 封面时生成封面页（非 PNG 自动转 PNG）；桌面与 Android 界面同样可在“书籍信息 / 封面”选择封面。目录按导入文本的章标题生成（`Heading 1–3` / `标题 1–3` / `outlineLvl 0–2` 识别为章标题，未自带章号时加合成“第N章 ”前缀），支持 `--rename-heading`、`--split`、`--volume-start` 和 `--plan` 的 `volume_starts` / `chapters`（`chapters` 锁清单按清单生成目录）。不沿用原 Word 的导航窗格目录树。
- **合并与原书 CSS**：默认 `merge_lines=false`；`--plan` 的 `layout.merge_lines` 或 `reader_profile` 预设开启合并时，插图行、行内图所在行、表格行、软换行与富样式行仍不会被合并。`layout.preserve_source_css` 对 DOCX 无原书样式表可继承（仅 EPUB 有），设为 `true` 不影响 DOCX 直接格式保留。
- **保护行与失败边界**：
  - `lines` 把图片锚点显示为 `[插图]`；含插图锚点的行（包括行内图所在行）受清理与手工修订保护，不能 `--replace`、`--join` 或作为 `--insert-before` 插入点，也不会出现在 `review` 的清理建议行中。
  - EMF、WMF、SVG、外链图片（`TargetMode="External"`）与缺失或非图片关系的绘图回退为替代文字或 `〔插图〕`，不打包进图片文件。
  - 列表只认段落直接 `numPr`（不展开 `styles.xml` 继承链自动编号）；样式只认直接 run/段落格式（不完整解析 `styles.xml` 继承链，表格单元格内不设块级列表/引用/居中）。
  - 分式、上下标、矩阵等复杂 Office Math 会明确报错并要求先在 Word 改写为普通文本（线性公式如 `x+y=1` 原样保留）；`altChunk` 外部嵌入内容报错不读取。
  - 以上报错均写入失败结果并退出码为 1，**不会创建目标文件**，原 DOCX 始终只读不改。

## 进度、取消与批次恢复

`export --progress` 向标准错误输出批次序号和阶段。`--cancel-file 停止.flag` 可在运行时于另一个窗口创建标记文件停止：引擎在阶段切换、严格和宽松扫描及章界确认每 4096 行、EPUB 条目写入每 256 KiB、每 1 MiB 暂存写入前和文件同步后发布前检查标记；boko 转换是同步调用，期间无法中断，取消标记在转换结束后的发布前检查点生效。读取、上下文计算和清理规划等操作仍需等待下一检查点。发布检查通过后不能撤回。

取消后退出码 130，当前项错误码 `cancelled`，普通批次 JSON 含已处理项及取消项；启用持久状态时 stdout 为空，详细状态保存在状态文件。此前完成的输出保留，后续文件不再处理。标记不会自动删除，下一次请使用新的空闲路径。

`export` 多文件批次可用 `--state-file <路径>` 持久化状态（必须同时使用 `--json`，否则在参数阶段拒绝）。重启时使用相同参数和完整有序输入清单并添加 `--resume`。状态协议 v2 包含阶段 `book_export`、当前工作目录、导出参数规范化序列、按输入顺序排列的路径与 SHA-256（开始时缺失的输入记为未读取并按单本失败继续）、逐项完成的 JSON 结果。状态文件创建采用独占写入；每项完成后写临时文件、同步后原子替换。恢复前校验 schema、阶段、工作目录、参数、输入路径顺序和全部输入散列，并核对已记账成功输出存在且 SHA-256 匹配；状态损坏、工作目录变化、导出参数变化、输入清单或内容变化、输出缺失或被改动时失败关闭，并在错误信息里说明是哪一项不匹配，不会把其他目录的报告当作成功。

取消项不记为完成；带状态文件的取消运行返回退出码 130，不输出半截 JSON。恢复后已记账的成功项不再导出，成功完成时 `--json` 返回包含历史和本次结果的完整批次 JSON。已记账的失败项也保留在结果中，恢复从下一项继续。导出发布后若进程在状态更新前崩溃，重启遇到已存在目标会失败关闭，不覆盖也不重复发布。状态文件不应手工编辑。此协议不提供状态文件与输出文件的跨文件事务。

状态/恢复失败时退出码为 1；在 `--json` / `--json-ascii` 下不再输出半截批次报告或英文系统错误，而是在标准输出给出 `{"schema_version":1,"stage":"book_export","results":[],"error":{"code":"…","message":"…"}}`（标准错误为空）：`state_mismatch` 表示工作目录、导出参数、输入清单或内容哈希、结果数量不匹配，或已记账输出缺失/被改动；`state_corrupt` 表示状态文件 JSON 无效或记录无效；`state_io` 表示状态文件缺失/不可读写、状态目录不存在或写入失败；`state_exists` 表示未加 `--resume` 但状态文件已存在。文件系统错误会映射为中文原因（如“文件或目录不存在”“没有访问权限”）。

```powershell
jingshuge-cli export --json --state-file batch-state.json --out-dir out --format txt a.txt b.txt
jingshuge-cli export --json --state-file batch-state.json --resume --out-dir out --format txt a.txt b.txt
```

## 脚本接口（`--json`）

`--json`（以及纯 ASCII 转义变体 `--json-ascii`）在标准输出写入一个紧凑的单行 JSON 对象（换行结尾）。结构报告为 `schema_version: 2`，其余命令为 `1`，`stage` 表明处理阶段，`results` 按输入顺序逐本返回。除 `verify`/`audit` 外（其 `results[]` 每项是带 `path` 的平铺校验报告，不包 `result` 层），其他命令每项都有 `path`，成功时有 `result`，失败时有 `error`，两者互斥。普通批次报告只包含本次执行结果；带状态恢复且成功完成的报告包含状态中全部历史与本次结果。带状态批次若被取消，stdout 为空，退出码为 130，已完成项可从状态文件恢复。

| `stage` | 关键结果字段 |
| --- | --- |
| `line_candidates_only` | `encoding`、`strict_candidate_count`、`loose_candidate_count`、`preview` |
| `book_structure` | `encoding`、`book.volumes`、`book.total_lines`，章节范围见 `chapters[].source`；另有 `volumes[]`（`volume_index`、`name`、`start_line`、`chapters[]`，章内含 `volume_index`、`chapter_index`（全书序号）、`chapter_index_in_volume`（卷内序号）、`heading_line`、`start_line`、`end_line_exclusive`）、`diagnostics`（`duplicate_chapters`、`numbering_jumps`、`numbering_gaps`、`duplicate_numbering`、`numbering_resets`、`volume_numbering_gaps`、`duplicate_volume_numbering`、`volume_numbering_resets`）和 `oversized_chapters[]`（`volume`、`chapter`、`number`、`start_line`、`end_line_exclusive`、`body_units`，不含标题）；`--summary` 时只有 `volumes`、`oversized_threshold`、`oversized_chapters`、`diagnostics` |
| `heading_candidates` | 候选数组：`line`、`kind`（`a`/`b`/`gap_candidate`）、`number` |
| `body_lines` | `start_line`、`lines[]`（逐行正文） |
| `split_plan` | `chapter_index`、`mode`、`reason`、`cuts[]`（`line`、`heading`、`preview`、`natural`、`units`）、`segments`、`natural_candidates`、`natural_residual_over_20k`、`natural_cuts`、`paragraph_cuts`、`batch_valid` |
| `book_verify` | 每个文件返回 `checks`（14 项明细）、`valid`、`chapters`、`volumes`（带 `epub:type="part"` 的卷分区页数，无显式卷页为 `0`）、`leftovers`、`numbering_missing`、`numbering_duplicates`、`warnings`、`errors`、`elapsed_ms`；每项不使用 `error.code`，失败时 `valid` 为 `false` 并在 `errors[]` 给出原因 |
| `cleanup_review` | `fingerprint`、`volumes`、`chapters`、`total`、`rows[].line/reason/delete_line`，指定 `--text` 后还含非空的 `original`、`replacement` |
| `book_export` | `output`、`applied`（本次应用的修订总行数，恒等于 `cleanup_applied + manual_applied`）、`cleanup_applied`（实际采纳的清理建议条数）、`manual_applied`（手动修订按受影响原稿行去重的计数：`--join` 合并两行计 2，`--replace`/`--insert-before`/`--rename-heading` 单行计 1，`--replace` 多行文本替换一个原稿行仍计 1）、`oversized_chapter_count`（导出成品中仍超过 20,000 UTF-16 单元的超大章数，`--split` 后按最终结构重算，无超大章时为 `0`）、`source_oversized_chapter_count`（清理与修订前源稿的超大章数）、`output_bytes`、`volumes`、`chapters`、`source_hash`、`output_hash`（本次输出文件字节的 SHA-256；EPUB 的 `dcterms:modified` 取当前 UTC 秒，跨秒重复导出可能不同）；使用 `--sanitize-xml-controls` 时另有 `xml_sanitization`；仅当成品仍有剩余超大章时才出现 `warnings[]`（解决后省略该键），导出 EPUB 时还有 `epub_check: {valid, errors[]}`（对成品重新做一次与 `verify` 相同的检查） |
| `arguments` | 仅参数错误：顶层 `error: {code: "invalid_arguments", message}`，无 `results` |

出错时 `error` 至少含 `code` 与 `message`，不同命令的错误码如下：

| 命令 | `results[].error.code`（每项失败）或顶层错误码 |
| --- | --- |
| `review` / `export` | 每项固定为 `review_failed` / `export_failed`（导出取消为 `cancelled`，退出码 130）；文件不存在、编码或压缩包错误、导出计划/规则包格式错误、选中行已受保护等都在中文 `message` 里说明。 |
| `inspect` / `structure` / `headings`（TXT） | `unsupported_extension`、`not_a_regular_file`、`too_many_lines`、`file_too_large`、`read_failed`（附 `operation`、`kind`，如 `kind:"not_found"`）、`decode_failed`（附 `encoding`）；`structure`/`headings` 清理选项无效为 `cleanup.invalid`。 |
| `inspect` / `structure` / `headings`（EPUB/DOCX） | 常见的 `input.not_found`、`input.permission_denied`、`input.read_failed` 映射为 `read_failed`，`input.not_file` 映射为 `not_a_regular_file`，`input.unsupported` 映射为 `unsupported_extension`；其余引擎错误码原样返回（如 `input.invalid_archive`、`input.limit_exceeded`、`input.decode_failed`、`engine.failed`）；`structure`/`headings` 清理选项无效为 `cleanup.invalid`。 |
| `lines` / `split-plan` | 直接返回引擎错误码：`input.not_found`、`input.permission_denied`、`input.not_file`、`input.read_failed`、`input.decode_failed`、`input.unsupported`、`input.changed`（指纹过期）、`input.limit_exceeded`、`input.invalid_archive`、`cleanup.invalid`、`engine.failed`（行号越界、章节不是超大章、切分点不可用等）。 |
| 参数错误 | 退出码 2，`stage:"arguments"`，`error.code:"invalid_arguments"`。 |
| 批处理状态/恢复（`--state-file` / `--resume` 且 `--json`） | 退出码 1，顶层 `error.code` 为 `state_mismatch`、`state_corrupt`、`state_io`、`state_exists`，`results` 为空数组 `[]`。 |

均带中文 `message`。`structure` 将工作长度（`body_units`，UTF-16 单元，含行内空白和标点）严格大于 20,000 的章节列入 `oversized_chapters`，人类可读输出同时打印警告和起止行；该字段只做诊断，不改变分章。`structure` 仅只读告警，`export` 不会因超大章强制拦截，但会在导出结果的 `warnings` 里提示剩余超大章。`inspect`/`structure` 的 `nul_character_count` 只统计正文里的 NUL 控制字符，不含 EPUB/DOCX 内部图片锚点。

## 辅助脚本（仅源码仓库 `tool/` 目录）

以下脚本只存在于源码仓库的 `tool/` 目录，**安装版与免安装版发行包都不包含 `tool/` 目录**。已安装或解压发行包的用户如需调用，把命令里的 `--cli` 指向已安装的 `jingshuge-cli.exe`（或解压目录中的完整路径）即可；`epub_mobile_preview.py` 等不调用 CLI 的脚本可直接从仓库取来使用。

- `python -B tool/epub_mobile_preview.py "成品.epub" --output "成品-手机预览.html"`：生成手机尺寸的预览页。
- `python -B tool/manuscript.py 稿件.txt --cli target/release/jingshuge.exe --catalogue 目录.txt`：读取本机 UTF-8 目录（每行一个章名），统一中文数字、全角数字及前导零，按目录顺序消耗同名同号章节，报告 `missing_indices`、`extra_lines`、`different_title_indices`；`--endnotes --script traditional --out 新稿.txt` 可把无歧义的 `①（注文）` 等移到各章末尾并转繁体/简体（`--script simplified`）。不会连接网站或自动改稿。
- `python -B tool/batch_export.py books.json --cli target/release/jingshuge.exe --state state.json --out-dir 成品 --jobs 2 --retry 1`：按书并行导出（见下）。清单支持 JSON 或 UTF-8 CSV（必填 `input`，数组、对象和 watermarks 列按 JSON 解析）。

`batch_export.py` 每本结束后原子更新状态，复跑校验 CLI、参数、源文件、规则、计划、字体、封面和输出摘要，发生冲突不覆盖已有目标；`retry_indices` 为失败项序号，`--only 2` 单独重跑第 2 本。清单内路径相对清单，计划内资源相对计划；同名配置由清单覆盖，按书支持 `metadata`、`layout`、`volume_starts`、`chapters`、`fingerprint`、`watermarks`，省略 `output` 时按书名命名。成功重导时 delta 列出清理条数、卷数和章节数的变化；发生冲突时保留上次成功记录和摘要差异，恢复原文件与配置即可续跑。请勿并行启动两个进程写同一状态文件。

## 与旧版能力的对应

| 旧版能力 | 当前入口与边界 |
| --- | --- |
| 验收与批次历史 | `verify` / `audit` 逐项检查输入、压缩包、mimetype、容器、包文档、资源清单、导航、NCX、书目、阅读顺序、正文、封面、章号和残留。导航包含目标锚点校验，未执行的检查单独标记。章号检查读取正文 `h1`，遇到卷另起一卷统计，缺口与重复只标“提示”并给出 `numbering_missing`、`numbering_duplicates` 两个数字，不影响 `valid`。批次历史留在本机状态文件，GUI 有导出历史。未沿用旧版开关和原报告格式。 |
| 简繁与注释诗词 | `manuscript.py` 另存简繁与圈码注释。EPUB 输出保留诗词和尾注样式。 |
| 分卷与章顶导航 | `volume_starts`（或 `--volume-start`）、`group_size` 和 `chapter_links`，通过计划或命令行启用。 |
| 持久保留 | 复核页“以后都保留”将本行加入整行白名单，当前行立即保留，以后打开的书稿应用白名单；命令行用 `--allow-line`，或在自动采纳/计划模式下用 `--keep` 按行号保留。 |
| 备份、恢复和更新 | 自动迁移旧数据、损坏文件隔离、系统文件锁、独立封面、首页恢复、每周更新开关。 |

## 给 AI 助手

`docs/AI_GUIDE.md` 用更短篇幅给出五步流程、常见任务配方和“错误 → 对策”速查表；机器可读入口始终是 `jingshuge-cli capabilities --json`。命令行对 AI 友好的约定：可预期的退出码、单行 JSON 报告、带字段名的参数/计划/规则包报错、指纹防呆、只读诊断命令不少于修复所需信息、导出后自检与提示字段。

### 清理建议的结构化类别

`review` 的每个建议行新增 `category_code` 和 `category_label`，即使不传 `--text` 也会返回；原 `reason`、`line`、`delete_line` 及隐私省略原文规则保持兼容。类别代码与乱码建议的处理边界见 [正文清理与复核](CLEANUP_RULES.md)。未知类别应交人工复核；不要从中文原因文本猜测采纳策略。
