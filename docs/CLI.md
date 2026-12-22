# 净书阁命令行

## 批次状态与恢复

`export` 多文件批次可用 `--state-file <路径>` 持久化状态（必须同时使用 `--json`，否则在参数阶段拒绝）。重启时使用相同参数和完整有序输入清单并添加 `--resume`。状态协议 v2 包含阶段 `book_export`、当前工作目录、导出参数规范化序列、按输入顺序排列的路径与 SHA-256（开始时缺失的输入记为未读取并按单本失败继续）、逐项完成的 JSON 结果。状态文件创建采用独占写入；每项完成后写临时文件、同步后原子替换。恢复前校验 schema、阶段、工作目录、参数、输入路径顺序和全部输入散列，并核对已记账成功输出存在且 SHA-256 匹配；状态损坏、工作目录变化、输出缺失或被改动或不匹配时失败关闭，不会把其他目录的报告当作成功。

取消项不记为完成；带状态文件的取消运行返回退出码 130，不输出半截 JSON。恢复后已记账的成功项不再导出，成功完成时 `--json` 返回包含历史和本次结果的完整批次 JSON。已记账的失败项也保留在结果中，恢复从下一项继续。导出发布后若进程在状态更新前崩溃，重启遇到已存在目标会失败关闭，不覆盖也不重复发布。状态文件不应手工编辑。此协议不提供状态文件与输出文件的跨文件事务。

```powershell
jingshuge export --json --state-file batch-state.json --out-dir out --format txt a.txt b.txt
jingshuge export --json --state-file batch-state.json --resume --out-dir out --format txt a.txt b.txt
```

Windows 便携包中可在命令行程序所在目录打开 PowerShell，执行 `.\jingshuge-cli.exe --help`。在源码仓库也可以将下文的 `.\jingshuge-cli.exe` 换为 `cargo run -q -p jingshuge-cli --`。`export` 的 AZW3/KFX 由引擎内置的 boko 0.6.0 直接转换，不需要外部程序，也没有额外环境变量。

## 命令一览

| 命令 | 输入 | 作用 | 默认隐藏 |
| --- | --- | --- | --- |
| `capabilities` | 无 | 输出机器可读或中文能力清单，供 AI 助手识别命令、格式、示例与退出码 | 无 |
| `ai-setup` | 无 | Windows 下把命令行加入当前用户 PATH 并注册 App Paths；`--remove` 撤回 | 无 |
| `inspect` | TXT | 检查编码、字符、行数和行级候选 | 候选标题和正文 |
| `structure` | TXT | 基于整本上下文生成卷、章和原文范围 | 卷名、章节标题和正文 |
| `headings` | TXT | 只读列出非标准章首和缺号区间复核候选，不改变默认分章分卷 | 正文、卷章标题 |
| `verify` | EPUB | 检查 ZIP、mimetype、OPF、spine、导航、封面、目录章号连续性和常见残留 | 正文内容 |
| `review` | TXT、EPUB、DOCX | 在原稿上生成清理建议和文本指纹 | 原文和替换内容 |
| `export` | TXT、EPUB、DOCX | 另存为 UTF-8 TXT、EPUB 3、AZW3 或 KFX | 只报告结果，默认保留每一行 |

每条命令均支持多个输入文件、`--json` 和 `--`。文件名以连字符开头时放在 `--` 后。输出包含用户指定的路径，向外分享报告前请检查文件名和路径。`inspect` 的宽松候选数包含严格候选，候选数、分章数和清理建议数都不能代替人工准确率评估。

`capabilities` 输出工具名片：`.\jingshuge-cli.exe capabilities --json` 返回 JSON，`.\jingshuge-cli.exe capabilities` 返回中文摘要。内容包括输入/输出格式、常用命令示例、退出码、阅读器预设与 `docs/CLI.md` 提示，便于 AI 助手在找到程序后直接学会调用，不必猜参数。

`ai-setup` 只改当前用户自己的设置：把命令行程序所在目录加入用户 PATH（已有则去重后置末）、写入 `HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\jingshuge-cli.exe`，并广播环境变量变更。它不修改其他工具的配置文件。安装版每次安装都会自动执行它，卸载时自动执行 `ai-setup --remove` 撤回这些设置；免安装版可手动运行。非 Windows 平台直接报错退出。

`ai-setup` 不读取、也不修改任何其他工具的配置文件；`--remove` 只撤回 PATH 与 App Paths，不碰别的东西。

安装包与免安装包还带 `txt2epub.cmd` 别名：`txt2epub export --out "成品.epub" "书稿.txt"` 与 `jingshuge-cli.exe export ...` 完全等价，参数相同。已加入 PATH 后，在终端直接输入 `jingshuge-cli` 或 `txt2epub` 即可。

## 从诊断到复核

```powershell
.\jingshuge-cli.exe inspect --preview 5 "书稿.txt"
.\jingshuge-cli.exe structure --titles "书稿.txt"
.\jingshuge-cli.exe headings --json "书稿.txt"
.\jingshuge-cli.exe verify --json "成品.epub"
python -B tool\epub_mobile_preview.py "成品.epub" --output "成品-手机预览.html"
python -B tool\batch_export.py books.json --cli .\jingshuge-cli.exe --state batch-state.json --jobs 2
.\jingshuge-cli.exe review "书稿.txt" "第二本.epub" "草稿.docx"
.\jingshuge-cli.exe review --text --protect "作者声明" "书稿.txt"
.\jingshuge-cli.exe review --text --ad-word "示例书坊" --allow-line "整行保留" --cleanup-rule "广告 => 推广" "书稿.txt"
```

`--preview N` 范围为 0 至 2000，只用于 `inspect`。`--titles` 仅用于 `structure`。`review --text` 会在本机终端或 JSON 中显示被标记行的原文，行内修改还显示替换内容。整行删除时没有替换内容。`--protect` 可多次指定，对原始行做区分大小写的字面子串匹配。命中保护词的整行保留。详见[正文清理规则](CLEANUP_RULES.md)。

`headings` 只返回候选行号、版式类别和序号，供人工复核非标准章首或缺号区间候选；不会修改原文，也不会改变默认分章、分卷或导出目录。候选规则与限制见引擎实现及测试。

`review` 与 `export` 还支持 `--ad-word`（自定义广告词）、`--allow-line`（整行精确白名单）、`--cleanup-rule`（逐行自定义规则）和 `--rules-file`（UTF-8 规则文件），均可重复。`--rules-file` 按文件首字符分流：以 `{` 开头按 JSON 规则包解析，其余按逐行文本解析（每行一条，空行和 `#` 注释跳过）。文本规则格式为 `查找 => 替换` 或 `/正则/标志 => 替换`，正则支持 `g/i/m/s/u/x` 和 `$1` 捕获，替换留空且整行清空时删除该行；格式或正则无效时该本报错并停止。复核与导出必须提供相同的自定义选项；具体护栏和与旧版的差异见[正文清理规则](CLEANUP_RULES.md)。

### JSON 规则包（`--rules-file`）

规则包用于把一组规则共享给别人，只追加、不覆盖内置规则。字段全部可选：`version`（出现时必须为 `1`）、`name`（1–60 字，仅供识别）、`cleanup`（同文本规则）、`allowLines`（整行白名单）、`adWords`（自定义广告词）、`exclude`（行级排除正则）。未知字段会直接报错，避免拼错字段后静默失效。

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

`exclude` 里的正则命中整行时，该行仍留在正文里，但不再被当作章首或卷首，用来修正“正文里正好长得像章节标题”的误判。它只做减法，默认不提供任何排除规则，因此不开规则包时行为与内置规则完全一致。

## 另存并选择建议

直接另存默认保留所有行。`--out` 仅接受一个输入，格式取决于目标扩展名（`.txt`、`.epub`、`.azw3` 或 `.kfx`）。电子书书名默认取输入文件主名，可用 `--title` 指定。AZW3/KFX 会先生成带元素锚点的中间 EPUB，再由内置 boko 0.6.0 库转换；中间文件与最终目标都不会覆盖已有文件。

### 导出计划（`--plan plan.json`）

`--plan` 让 CLI 使用与桌面端相同的导出计划（书目信息、封面、卷首调整、字体、阅读器排版与目录页）。仅支持单个输入文件，不能与 `--accept`、`--replace`、`--join` 同用；使用计划时按桌面端默认清理建议处理（可用 `keep_lines` 保留指定行号），`--title` 可覆盖计划中的 `title`。计划文件为 UTF-8 JSON，`schema_version` 必须为 `1`，未知字段和错误类型会被拒绝；`cover` 与 `layout.font_file` 为相对计划文件所在目录的路径（也支持绝对路径），分别限制 16 MiB 与 32 MiB。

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

`layout.reader_profile` 可选 `generic`（默认，不改动）、`wechat`（微信读书）、`duokan`（多看阅读）或 `readest`。非 `generic` 时，计划中的 `reader_layout`、`merge_lines`、`toc_page` 会被替换为该阅读器的推荐值（两端对齐、合段、无目录页），推荐 CSS 追加在自定义 CSS 之前：`body{margin:0;padding:0}` 把左右边距交还给阅读器，微信读书另加 `p{margin:0}` 压缩段间距，多看与 Readest 加 `p{text-indent:0}` 避免缩进叠加。微信读书会丢弃行首全角空格，因此它的 `reader_layout` 为 `indent-css`：正文每个 `<p>` 的内联样式写 `text-indent:2em`，样式表再追加同值规则兜底。自定义 CSS 仍排在最后，可覆盖预设；合计超过 64 KiB 时引擎拒绝导出。`reader_profile` 也与桌面排版页、安卓排版卡片适用同一套推荐值。

`layout.reader_layout` 可选 `standard`（默认，两端对齐 + 全角空格缩进）、`indent-css`（两端对齐 + 内联 `text-indent:2em`，微信读书等丢弃行首空白的阅读器用）、`no-indent`（两端对齐无缩进）或 `preserve`（保留原始换行的旧输出）；`merge_lines` 合并软换行：空行、上一行以句末标点收尾或下一行带行首缩进时另起段落；`refresh_identifier` 在标识中混入导出时间以刷新阅读器缓存。`layout.font_name` 可指定已安装字体族；同时给出 `font_file` 时嵌入该 TTF/OTF（需填写 `font_name`）。`toc_page` 生成可点击正文目录页。`cover` 仅接受 PNG（桌面端可直接选 JPEG/WebP 自动转 PNG）。

```powershell
.\jingshuge-cli.exe export --json --plan plan.json --out "示例书名.epub" "书稿.txt"
```

```powershell
.\jingshuge-cli.exe export --out "书稿副本.txt" "书稿.txt"
.\jingshuge-cli.exe export --title "山水集" --out "山水集.epub" "书稿.txt"
.\jingshuge-cli.exe export --title "山水集" --out "山水集.azw3" "书稿.txt"
.\jingshuge-cli.exe export --title "山水集" --out "山水集.kfx" "书稿.txt"
```

按行接受前先查看建议。下例在 PowerShell 中保留复核时的文本指纹，并展示建议明细。仅在确认第 3 行和第 5 行都应修改时执行第二段，并按实际选择调整行号。

```powershell
$review = .\jingshuge-cli.exe review --json --text --protect "作者声明" "书稿.txt" | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw $review.results[0].error.message }
$plan = $review.results[0].result
$plan.rows | Format-List line, reason, delete_line, original, replacement
```

```powershell
.\jingshuge-cli.exe export --accept "3,5" --fingerprint $plan.fingerprint --protect "作者声明" --out "选定修改.txt" "书稿.txt"
```

- `--accept` 使用从 1 开始的原稿行号，以英文逗号分隔，不能重复。EPUB、DOCX 行号对应提取后的文本。`--accept` 必须与同一次复核的 `--fingerprint` 一起使用，两者均只允许一个输入文件。
- 指纹是解码或提取后的 UTF-8 文本 SHA-256。导出会重新读取书稿和计算建议。内容已变、所选行已受保护或已无建议时，中止该本导出。导出时请再次提供相同保护词。
- `--apply-all` 与 `--accept` 互斥。前者接受当前书稿全部未保护的建议，可用于批量任务。若希望在单书全部接受前校验内容，也可同时提供 `--fingerprint`。
- 自定义清理条目（`--ad-word`、`--allow-line`、`--cleanup-rule`）同样用于 `export`；复核时采用的自定义条目应与导出时一致，否则所选行可能已不在建议中而被拒绝。保存复核方案时，桌面端自定义规则为全局设置，打开书稿时读取。
- `--out-dir` 要求已有目录及 `--format txt|epub|azw3|kfx`。文件主名追加 `-整理`，例如 `甲.txt` 导出到同目录得到 `甲-整理.txt`。已有目标和重名冲突会逐本报错，继续处理后续书稿。若修订改变原卷章名、章号或回映后的起点，也会停止该本导出。文件夹不会自动创建。批量导出在写入前检查每个输入文件，批次开始时缺失的路径按失败报告，避免把上一项刚生成的副本又当作输入。

```powershell
.\jingshuge-cli.exe export --out-dir "." --format epub "甲.txt" "乙.docx"
.\jingshuge-cli.exe export --out-dir "." --format kfx "甲.txt" "乙.docx"
.\jingshuge-cli.exe export --apply-all --protect "作者声明" --out-dir "." --format txt "甲.txt" "乙.epub"
```

电子书转换以提取文字为主。原书版式、封面和插图等限制见[电子书格式说明](EBOOK_FORMATS.md)。AZW3/KFX 在引擎内转换；转换失败时该本导出给出中文错误，不产生半成品。导出只创建新文件，不能覆盖原稿或已有目标。建议先复核正文，尤其是分隔线、站点名称和联系方式。

## 研发版手动编辑与中止导出

先以 `review --json` 取得书稿指纹。`export --fingerprint <指纹> --replace 2 "修订后的整行" --join 5 --rename-heading 8 "新章名" --out 新稿.txt 原稿.txt` 替换第 2 行、连接第 5、6 行并修订第 8 行的已识别章节标题。行号以解码或抽取的原稿为准，可重复给出不重叠的指令。标题修订必须命中当前结构中的卷章标题，导出时会重新解析并校验章号、卷章数量和起点。接句只去掉中间换行，保留第二行行尾和两行所有空格，按两条已应用行修订计数。命令行文字可能留在终端历史中。

手动模式与 `--accept`、`--apply-all` 互斥。`--replace` 和 `--join` 不能改动卷章标题，`--rename-heading` 专门用于已识别标题。普通手动编辑仍禁止分隔线、保护词命中行、空白行、含 NUL 或超过 16 KiB 的行。替换文字必须非空、单行、无 NUL 且最多 16 KiB。另存前复查全部卷章。

`export --progress` 向标准错误输出批次序号和阶段。可同时指定 `--cancel-file 停止.flag`，运行时在另一个窗口创建此文件。引擎在阶段切换、严格和宽松扫描及章界确认每 4096 行、EPUB 条目写入每 256 KiB、每 1 MiB 暂存写入前和文件同步后发布前检查标记；boko 转换是同步调用，期间无法中断，取消标记在转换结束后的发布前检查点生效。读取、上下文计算和清理规划等操作仍需等待下一检查点。发布检查通过后不能撤回。

多文件批次恢复见本文开头的[批次状态与恢复](#批次状态与恢复)，通过 `--state-file` 和 `--resume` 启用。

取消后退出码 130，当前项错误码 `cancelled`，普通批次 JSON 含已处理项及取消项；启用持久状态时 stdout 为空，详细状态保存在状态文件。此前完成的输出保留，后续文件不再处理。标记不会自动删除，下一次请使用新的空闲路径。

## 脚本接口

`--json` 在标准输出写入一个 JSON 对象。结构报告为 `schema_version: 2`，其余命令为 1，`stage` 表明处理阶段，`results` 按输入顺序逐本返回。验收结果直接包含 `valid` 及诊断字段。其他命令每项都有 `path`，成功时有 `result`，失败时有 `error`，两者互斥。普通批次报告只包含本次执行结果；带状态恢复且成功完成的报告包含状态中全部历史与本次结果。带状态批次若被取消，stdout 为空，退出码为 130，已完成项可从状态文件恢复。

| `stage` | 关键结果字段 |
| --- | --- |
| `line_candidates_only` | `encoding`、`strict_candidate_count`、`loose_candidate_count`、`preview` |
| `book_structure` | `encoding`、`book.volumes`、`book.total_lines`，章节范围见 `chapters[].source`；另有顶层 `volumes[]`（`volume_index`、`name`、`start_line`、`chapters[]`，章内含 `volume_index`、`chapter_index`、`heading_line`、`start_line`、`end_line_exclusive`）、`diagnostics.duplicate_chapters`、`diagnostics.numbering_jumps`、`diagnostics.numbering_gaps`、`diagnostics.duplicate_numbering`、`diagnostics.numbering_resets`、`diagnostics.volume_numbering_gaps`、`diagnostics.duplicate_volume_numbering`、`diagnostics.volume_numbering_resets` 和 `oversized_chapters[]`（`volume`、`chapter`、`number`、`start_line`、`end_line_exclusive`、`body_units`，不含标题） |
| `book_verify` | 每个文件返回 `checks`（14 项明细）、`valid`、`chapters`、`volumes`、`leftovers`、`numbering_missing`、`numbering_duplicates`、`warnings`、`errors`、`elapsed_ms` |
| `cleanup_review` | `fingerprint`、`volumes`、`chapters`、`total`、`rows[].line/reason/delete_line`，指定 `--text` 后还含非空的 `original`、`replacement` |
| `book_export` | `output`、`applied`、`output_bytes`、`volumes`、`chapters`、`source_hash`、`output_hash`。后者为实际输出文件字节的 SHA-256 |

复核和导出的错误提供 `error.code`（`review_failed` 或 `export_failed`）及中文 `error.message`。退出码 0 表示全部成功，1 表示至少一本失败或输出写入失败，2 表示参数错误。参数错误在读取书稿前报告，标准输出为空，帮助和错误写入标准错误。退出码为 1 时仍应检查每本结果，已成功创建的文件会保留。

`structure` 将工作长度（`body_units`，UTF-16 单元，含行内空白和标点）严格大于 20,000 的章节列入 `oversized_chapters`，人类可读输出同时打印警告和起止行。该字段只做诊断，不改变分章；如提示存在特大单章，请先复核标题格式和缺失章界，再决定是否导出。`oversized_chapters` 不包含标题，标题仍只在显式 `--titles` 时由 `book` 返回。

人工确认与人工切分目前只在桌面“清理正文 → 超大章”提供（`preview_large_lines`、`large_chapter_suggestions`、`preview_chapter_split` 经共享引擎供桌面调用）；CLI 没有交互式清理页，`structure` 仅只读告警，`export` 不会因超大章强制拦截。CLI `export` 的目录保护仍要求卷章目录不变，不能用 `--replace` 插入新章节标题来切分。

## 外部章节清单、排版扩展与修订

计划在原有 `schema_version: 1` 下支持以下可选字段。`chapters` 的 `line` 从 1 开始，按原始行号严格递增，`title` 必须与原行去掉两端空白后相同。此模式以清单为准，导出时必须传 `review --json` 的 `--fingerprint`。删掉分隔线后重新定位章首，并复查每个标题。`volume_starts` 按从 0 开始的全书章节序号分卷，番外可直接归到最后一卷。

```json
{
  "schema_version": 1,
  "chapters": [{"line": 3, "title": "山口"}, {"line": 8, "title": "溪桥"}],
  "volume_starts": [{"chapter_index": 0, "name": "上卷"}],
  "metadata": {"series": "山行", "series_index": 1, "date": "2026-12-19", "identifier": "urn:local:walk:1"},
  "layout": {"chapter_links": true, "group_size": 50, "toc_page": true}
}
```

`group_size` 大于 0 且卷内章节数超过该值时增加分组层级。`chapter_links` 在章顶加入“返回目录”。`refresh_identifier` 优先于固定标识。只有书名、作者等元数据的卷前页保留正文，不单列导航。`--rename-heading` 修订章名可只写新名称，卷名需带完整卷标。修订原稿后需重新复核并更新计划行号与指纹。

## 规则预览与目录差异

- `review --json --text --watermarks --rules-file rules.txt 稿件.txt` 只读预览，`total` 为该组合命中的建议行数。导出时使用相同选项。`--watermarks` 清理括号中的网址和带站点尾缀的首发标记。`@inline 水印 =>` 仅删片段，若会清空整行则跳过该规则。`/^整行$/ =>` 做整行匹配，`/前缀(.+)/ => $1` 保留捕获组。规则按行依次应用。
- `python -B tool/manuscript.py 稿件.txt --cli target/release/jingshuge.exe --catalogue 目录.txt` 读取本机 UTF-8 目录，每行一个章名。统一中文数字、全角数字及前导零，按目录顺序消耗同名同号章节。`missing_indices` 为目录缺项，`extra_lines` 为多出的书稿行，`different_title_indices` 表示同号异名，均需人工复核。不会连接网站或自动改稿。
- 换成 `--endnotes --script traditional --out 新稿.txt` 可把无歧义的 `①（注文）` 等移到各章末尾，并通过 Windows 语言服务转繁体。`simplified` 转简体。两个功能可单用，转换仅接受 UTF-8 TXT，输出须为新文件。诗词与章末注的样式由引擎识别。

## 按书批量导出

支持 JSON 或 UTF-8 CSV。CSV 首行写字段名，必填 input，空单元格表示未指定。数组、对象和 watermarks 列按 JSON 解析，包含逗号或引号的内容使用标准 CSV 引号转义。

```json
{"books":[
  {"input":"甲.txt","title":"甲书","author":"合成作者","cover":"封面.png","rules_file":"规则.txt","format":"epub"},
  {"input":"乙.txt","plan":"乙.json","output":"成品/乙.epub","protect":["后记"]}
]}
```

`python -B tool/batch_export.py books.json --cli target/release/jingshuge.exe --state state.json --out-dir 成品 --jobs 2 --retry 1`。清单内路径相对清单，计划内资源相对计划。同名配置由清单覆盖，按书支持 `metadata`、`layout`、`volume_starts`、`chapters`、`fingerprint`、`watermarks`。省略 `output` 时按书名命名。按计划导出默认采纳未保护的清理建议。

每本结束后原子更新状态。复跑校验 CLI、参数、源文件、规则、计划、字体、封面和输出摘要；发生冲突不覆盖已有目标。`retry_indices` 为失败项序号，`--only 2` 单独重跑第 2 本。状态中 `results` 键从 0 开始，记录输入输出哈希、改动数和卷章数。成功重导时 delta 列出清理条数、卷数和章节数的变化。发生冲突时保留上次成功记录和摘要差异，恢复原文件与配置即可续跑。请勿并行启动两个进程写同一状态文件。

## 1.1.9 功能迁移范围

| 旧版能力 | 当前入口与边界 |
| --- | --- |
| 验收与批次历史 | `verify` / `audit` 逐项检查输入、压缩包、mimetype、容器、包文档、资源清单、导航、NCX、书目、阅读顺序、正文、封面、章号和残留。导航包含目标锚点校验，未执行的检查单独标记。章号检查读取正文 `h1`，遇到卷另起一卷统计，缺口与重复只标“提示”并给出 `numbering_missing`、`numbering_duplicates` 两个数字，不影响 `valid`。批次历史留在本机状态文件，GUI 有导出历史。未沿用旧版开关和原报告格式。 |
| 简繁与注释诗词 | `manuscript.py` 另存简繁与圈码注释。EPUB 输出保留诗词和尾注样式。 |
| 分卷与章顶导航 | `volume_starts`、`group_size` 和 `chapter_links`，通过 CLI 计划启用。 |
| 持久保留 | 复核页“以后都保留”将本行加入整行白名单，当前行立即保留，以后打开的书稿应用白名单。 |
| 备份、恢复和更新 | 自动迁移旧数据、损坏文件隔离、系统文件锁、独立封面、首页恢复、每周更新开关。 |
