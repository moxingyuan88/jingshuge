# 净书阁命令行

Windows 便携包中可在命令行程序所在目录打开 PowerShell，执行 `.\jingshuge.exe --help`。在源码仓库也可以将下文的 `.\jingshuge.exe` 换为 `cargo run -q -p jingshuge-cli --`。

## 命令一览

| 命令 | 输入 | 作用 | 默认隐藏 |
| --- | --- | --- | --- |
| `inspect` | TXT | 检查编码、字符、行数和行级候选 | 候选标题和正文 |
| `structure` | TXT | 基于整本上下文生成卷、章和原文范围 | 卷名、章节标题和正文 |
| `review` | TXT、EPUB、DOCX | 在原稿上生成清理建议和文本指纹 | 原文和替换内容 |
| `export` | TXT、EPUB、DOCX | 另存为 UTF-8 TXT 或 EPUB 3 | 只报告结果，默认保留每一行 |

每条命令均支持多个输入文件、`--json` 和 `--`。文件名以连字符开头时放在 `--` 后。输出包含用户指定的路径，向外分享报告前请检查文件名和路径。`inspect` 的宽松候选数包含严格候选，候选数、分章数和清理建议数都不能代替人工准确率评估。

## 从诊断到复核

```powershell
.\jingshuge.exe inspect --preview 5 "书稿.txt"
.\jingshuge.exe structure --titles "书稿.txt"
.\jingshuge.exe review "书稿.txt" "第二本.epub" "草稿.docx"
.\jingshuge.exe review --text --protect "作者声明" "书稿.txt"
```

`--preview N` 范围为 0 至 2000，只用于 `inspect`。`--titles` 仅用于 `structure`。`review --text` 会在本机终端或 JSON 中显示被标记行的原文，行内修改还显示替换内容。整行删除时没有替换内容。`--protect` 可多次指定，对原始行做区分大小写的字面子串匹配。命中保护词的整行保留。详见[正文清理规则](CLEANUP_RULES.md)。

## 另存并选择建议

直接另存默认保留所有行。`--out` 仅接受一个输入，格式取决于目标扩展名。EPUB 书名默认取输入文件主名，可用 `--title` 指定。

```powershell
.\jingshuge.exe export --out "书稿副本.txt" "书稿.txt"
.\jingshuge.exe export --title "山水集" --out "山水集.epub" "书稿.txt"
```

按行接受前先查看建议。下例在 PowerShell 中保留复核时的文本指纹，并展示建议明细。仅在确认第 3 行和第 5 行都应修改时执行第二段，并按实际选择调整行号。

```powershell
$review = .\jingshuge.exe review --json --text --protect "作者声明" "书稿.txt" | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { throw $review.results[0].error.message }
$plan = $review.results[0].result
$plan.rows | Format-List line, reason, delete_line, original, replacement
```

```powershell
.\jingshuge.exe export --accept "3,5" --fingerprint $plan.fingerprint --protect "作者声明" --out "选定修改.txt" "书稿.txt"
```

- `--accept` 使用从 1 开始的原稿行号，以英文逗号分隔，不能重复。EPUB、DOCX 行号对应提取后的文本。`--accept` 必须与同一次复核的 `--fingerprint` 一起使用，两者均只允许一个输入文件。
- 指纹是解码或提取后的 UTF-8 文本 SHA-256。导出会重新读取书稿和计算建议。内容已变、所选行已受保护或已无建议时，中止该本导出。导出时请再次提供相同保护词。
- `--apply-all` 与 `--accept` 互斥。前者接受当前书稿全部未保护的建议，可用于批量任务。若希望在单书全部接受前校验内容，也可同时提供 `--fingerprint`。
- `--out-dir` 要求已有目录及 `--format txt` 或 `--format epub`。文件主名追加 `-整理`，例如 `甲.txt` 导出到同目录得到 `甲-整理.txt`。已有目标和重名冲突会逐本报错，继续处理后续书稿。若修订改变原卷章名、章号或回映后的起点，也会停止该本导出。文件夹不会自动创建。批量导出在写入前检查每个输入文件，批次开始时缺失的路径按失败报告，避免把上一项刚生成的副本又当作输入。

```powershell
.\jingshuge.exe export --out-dir "." --format epub "甲.txt" "乙.docx"
.\jingshuge.exe export --apply-all --protect "作者声明" --out-dir "." --format txt "甲.txt" "乙.epub"
```

电子书转换以提取文字为主。原书版式、封面和插图等限制见[电子书格式说明](EBOOK_FORMATS.md)。导出只创建新文件，不能覆盖原稿或已有目标。建议先复核正文，尤其是分隔线、站点名称和联系方式。

## 研发版手动编辑与中止导出

先以 `review --json` 取得书稿指纹。`export --fingerprint <指纹> --replace 2 "修订后的整行" --join 5 --out 新稿.txt 原稿.txt` 替换第 2 行并连接第 5、6 行。行号以解码或抽取的原稿为准，可重复给出不重叠的指令。接句只去掉中间换行，保留第二行行尾和两行所有空格，按两条已应用行修订计数。命令行文字可能留在终端历史中。

手动模式与 `--accept`、`--apply-all` 互斥。禁止改动卷章标题、分隔线、保护词命中行、空白行、含 NUL 或超过 16 KiB 的行。替换文字必须非空、单行、无 NUL 且最多 16 KiB。另存前复查全部卷章。

`export --progress` 向标准错误输出批次序号和阶段。可同时指定 `--cancel-file 停止.flag`，运行时在另一个窗口创建此文件。引擎在阶段切换、严格和宽松扫描及章界确认每 4096 行、EPUB 条目写入每 256 KiB、每 1 MiB 暂存写入前和文件同步后发布前检查标记。读取、上下文计算和清理规划等操作仍需等待下一检查点。发布检查通过后不能撤回。

取消后退出码 130，当前项错误码 `cancelled`，JSON 只含已处理项及取消项。此前完成的输出保留，后续文件不再处理。标记不会自动删除，下一次请使用新的空闲路径。

## 脚本接口

`--json` 在标准输出写入一个 JSON 对象。`schema_version` 当前为 1，`stage` 表明处理阶段，`results` 按输入顺序逐本返回。每项都有 `path`，成功时有 `result`，失败时有 `error`，两者互斥。

| `stage` | 关键结果字段 |
| --- | --- |
| `line_candidates_only` | `encoding`、`strict_candidate_count`、`loose_candidate_count`、`preview` |
| `book_structure` | `encoding`、`book.volumes`、`book.total_lines`，章节范围见 `chapters[].source` |
| `cleanup_review` | `fingerprint`、`volumes`、`chapters`、`total`、`rows[].line/reason/delete_line`，指定 `--text` 后还含非空的 `original`、`replacement` |
| `book_export` | `output`、`applied`、`output_bytes`、`volumes`、`chapters`、`source_hash`、`output_hash`。后者为实际输出文件字节的 SHA-256 |

复核和导出的错误提供 `error.code`（`review_failed` 或 `export_failed`）及中文 `error.message`。退出码 0 表示全部成功，1 表示至少一本失败或输出写入失败，2 表示参数错误。参数错误在读取书稿前报告，标准输出为空，帮助和错误写入标准错误。退出码为 1 时仍应检查每本结果，已成功创建的文件会保留。
