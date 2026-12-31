# 净书阁命令行 · AI 助手快速上手

本页给使用净书阁命令行的 AI 助手（或想用脚本调用的用户）一份最短的可靠路径。完整字段与细节见[命令行说明](CLI.md)；程序自带 `jingshuge-cli capabilities --json` 可随时输出机器可读的工具名片与字段清单。

## 什么时候用

- 把 TXT、EPUB、DOCX 书稿整理并导出为 EPUB 3、AZW3、KFX 或 UTF-8 TXT；**EPUB 输入导出电子书默认保留原封面、插图原位、多级目录、粗斜体/居中/引用/列表/表格、脚注与内部链接**；**DOCX 输入导出电子书默认保留包内支持的 PNG/JPG/GIF/WebP 插图原位（去重打包）、直接粗斜体/居中/引用/`numPr` 列表/表格（表头 `tblHeader`）、软换行 `<br/>`、脚注尾注 `<aside>` 与 `noteref`、书签内部链接**（不继承原封面，复杂公式需先在 Word 改写）。
- 需要复核清理建议（广告、分隔线、水印）、修改章名卷名、设置卷首、切分超大章、插入或替换正文。
- 需要与桌面端一致的导出计划（书名、作者、封面、版式、阅读器预设、原书 CSS 开关）。

命令名是 `jingshuge-cli`，短别名 `jsg`、长一点的别名 `txt2epub` 与它完全等价；安装版里的 `jingshuge.exe` 是图形界面，不要用它跑命令行。安装版把专用 shim 目录（`%LOCALAPPDATA%\JingShuGe\cli`）加入用户 PATH（内含上述三个名字的 `.cmd` 转发脚本），并自动清理旧版留在 PATH 中的安装根目录。所有命令非交互，`--json`（或纯 ASCII 转义的 `--json-ascii`）可放在命令前或命令后；参数很多或命令行转义麻烦时可用 `--args-file 参数.json`（UTF-8 JSON 字符串数组，首元素为子命令名，上限 4 MiB，不嵌套，数组内相对路径按当前工作目录解析；`--json` 写在数组内或命令行上均可，两边同时写视为一次，不报重复）；有疑问先看 `jingshuge-cli <命令> --help`（`export_edit` / `export-edit` 是 `export` 的等价别名，也可正常 `--help`）。

## 五步流程

以下五步对 `书稿.txt` 和 `书稿.epub`（以及 `书稿.docx`）完全相同，直接替换文件名即可（第 5 步 `verify` 只验导出的 `.epub`）：

1. 看结构：`jingshuge-cli structure --json --summary --titles 书稿.txt`
   得到 `volumes[].chapters[]` 的 `chapter_index`（**全书** 0 起序号，供 `--split`/`--volume-start`/`split-plan` 使用；`chapter_index_in_volume` 才是卷内序号）、`heading_line`、行范围与 `oversized_chapters`。EPUB 优先沿用原书 nav/NCX 目录。
2. 复核：`jingshuge-cli review --json --text 书稿.txt`
   得到 64 位 `fingerprint`（提取后正文的 SHA-256）、`rows[]` 的 `line/reason/delete_line`。带 `--text` 时另有 `original/replacement` 文本字段；不带 `--text` 时**直接省略这两个键**（隐藏正文，按字段不存在判断，不要断言为 `""`）。
3. 看正文：`jingshuge-cli lines --json --fingerprint <指纹> --start 100 --count 30 书稿.txt`
   只读，最多 200 行；任何修订前先用它确认原文与行号（EPUB 与 DOCX 的插图锚点在 `lines` 中都显示为 `[插图]`，含插图锚点的行——包括行内图所在行——受保护不能改）。
4. 导出：`jingshuge-cli export --json --fingerprint <指纹> --apply-all --out 成品.epub 书稿.txt`
   不带清理选项时保留每一行；EPUB 输入默认不合并段落并保留插图/封面/目录/富样式/脚注；DOCX 输入默认保留插图/富样式/脚注与书签链接（不继承封面，默认 `merge_lines=false`，导出 TXT 时插图写 `[插图]`、表格格间写 Tab）；导出成功的结果里有 `warnings`（仅当成品仍有超大章时出现）、`oversized_chapter_count`（成品剩余超大章数，`--split` 后按最终结构重算）、`source_oversized_chapter_count`（源稿超大章数）与 `epub_check`（成品自检）。
5. 验收：`jingshuge-cli verify --json 成品.epub`
   看 `results[0].valid`、`errors`、`warnings`；`checks` 是 14 项明细（章号缺口/重复只进 warnings，不影响 `valid`）。`verify` 的 `volumes` 是带 `epub:type="part"` 的卷分区页数（无显式卷页为 0），与导出回执 `volumes`（分卷数）口径不同，不要直接比较。

退出码：`0` 全部成功、`1` 文件或输出失败（仍输出 JSON 报告，逐本看 `error`）、`2` 参数错误、`130` 取消。

## 常见任务配方

| 任务 | 写法 |
| --- | --- |
| 看结构时使用 `--rules-file`（含 `exclude`） | `structure --json --rules-file 规则.json 书稿.txt`：`structure`、`headings`、`split-plan`、`review`、`export` 都接受同一组清理选项，规则包 `exclude` 同步影响目录与 `chapter_index`；其余清理选项在 `structure`/`headings` 中只校验、不改变结构结果 |
| 只看不改 | `inspect`、`structure`、`headings`、`lines`、`review`、`split-plan`、`verify` 都是只读 |
| 采纳全部清理建议 | `export --json --fingerprint <指纹> --apply-all --out 成品.epub 书稿.txt` |
| 只采纳指定行 | `export --json --accept 3,5 --fingerprint <指纹> --out 成品.txt 书稿.txt`（保护选项需与复核时一致） |
| 自动采纳但保留某几行 | `export --json --apply-all --keep 2,4 --fingerprint <指纹> --out 成品.txt 书稿.txt` |
| 改一行 | `--replace 12 "新的整行。"`（文字里可直接换行或用 `\n` 转义，最多 64 行） |
| 插入新内容 | `--insert-before 120 "新的一行。\n再一行。"`（插在第 120 行前，目标行须是可编辑正文行） |
| 接句 | `--join 20` |
| 改章节名 | `--rename-heading 8 "新章名"`（自动保留原“第8章 ”前缀；卷名要写完整卷标） |
| 改卷名 / 定卷首 | `--volume-start 12 下卷`（从全书第 13 章起拆出新卷；`--volume-start 0 第一卷` 给第一卷命名） |
| 切分超大章 | 先 `split-plan --json --fingerprint <指纹> --chapter 3 书稿.txt` 看 `cuts[]`，再 `export --json --fingerprint <指纹> --split 3 120 "第4章 新章" --out 成品.epub 书稿.txt` |
| 完整排版导出 | 写 `plan.json`（中文说明见 `capabilities --json` 的 `plan_schema`，标准 Draft 2020-12 JSON Schema 见 `plan_json_schema`），`export --json --plan plan.json --out 成品.epub 书稿.txt`，**默认会采纳未保留的清理建议**，可与修订和 `--volume-start` 同用 |
| 只改元数据/封面/版式/卷名，不清理正文 | 在上面命令加 `--no-cleanup`（同义 `--metadata-only`）；所有清理建议自动保留，回执 `cleanup_applied` 为 0 |
| 批量改多卷卷名/定卷首 | `volume-starts.json` 写 `[{"chapter_index":0,"name":"卷一"},{"chapter_index":50,"name":"卷二"}]`（也支持 `"index"` 键或 `[0,"卷名"]`），执行 `export --json --no-cleanup --volume-start-file volume-starts.json --out 成品.epub 书稿.txt`（限单输入） |
| TXT 含 XML 非法控制符导出失败 | 加 `--sanitize-xml-controls`（默认删除非法字符）或 `--sanitize-xml-controls=replace`（替换 U+FFFD）重试；想先看规模用 `--sanitize-xml-controls=report`（不改字，含非法符时 EPUB 仍拒绝但错误信息附统计与样例行号）。不改原稿、行号不变 |
| 封面是 JPEG / WebP | `plan.json` 的 `"cover"` 直接写 `.jpg`/`.webp` 路径（相对 plan.json 所在目录，≤16 MiB），CLI 自动转 PNG；PNG 原字节嵌入。报错 message 含绝对路径和原因 |
| 微信读书 / 掌阅 / QQ阅读 / 多看 / 咪咕 / Readest / Kobo | `plan.json` 里写 `"layout": {"reader_profile": "wechat"}`（或 `zhangyue`、`qqreader`、`duokan`、`migu`、`readest`、`kobo`；只写 `reader_profile` 即可，CLI 不注入字号/行高/边距快照） |
| 批量导出 | `export --json --out-dir out --format epub a.txt b.txt`（文件名默认加 `-整理`；批内不同输入同名撞名时自动保留相对子目录或加短哈希；已存在文件仍拒绝覆盖不绕过） |
| 批量断点续跑 | 加 `--state-file 状态.json`，重启时原样加 `--resume`；参数、目录或输入变了会拒绝并说明原因 |
| 自定义清理 | `--protect 关键词`、`--ad-word 词组`、`--allow-line 整行`、`--cleanup-rule "查找 => 替换"`、`--rules-file 规则.json` |
| 取消长任务 | `--cancel-file 停止.flag`，出现该文件后退出码 130、不留半成品 |
| EPUB 转干净 EPUB（保留原书封面/插图/目录/富样式） | 原样保留：`export --json --out 整理后.epub 原书.epub`；同时清理广告/分隔线：先 `review --json` 再 `export --json --apply-all --fingerprint <指纹> --out 整理后.epub 原书.epub` |
| EPUB 里挑选部分清理行或改正文 | 行号与指纹取自该 `.epub` 的 `review`/`lines`，其余参数与 TXT 完全相同（`--accept`、`--replace`、`--insert-before`、`--rename-heading` 等） |
| EPUB 导出纯文本 TXT | `export --json --out 纯文本.txt 原书.epub`（插图写 `[插图]`、表格格间写 Tab，不清理） |
| 保留原书样式 CSS | 在 `plan.json` 写 `{"schema_version":1,"layout":{"preserve_source_css":true}}`，导出加 `--plan plan.json`（默认 `false`；引擎自动剔除 `@import`、外部 `url()` 与 `!important`） |
| EPUB 指定章拆新卷 | 从 `structure --json --titles 原书.epub` 取该章**全书** `chapter_index`，执行 `export --json --fingerprint <指纹> --volume-start <chapter_index> 新卷名 --out 新.epub 原书.epub`（目录同步按新卷生成） |
| EPUB 超大章切分 | 先 `split-plan --json --fingerprint <指纹> --chapter <全书 chapter_index> 原书.epub` 再 `--split`；切分章在正文独立成章，原多级 nav 分组保持不变。若要让目录也按新章列表生成，改用 `--plan` 的 `chapters` 清单（与 `--split` 不能同用） |
| DOCX 带图转 EPUB（默认保留插图与富结构） | `export --json --out 整理后.epub 书稿.docx`（保留包内 PNG/JPG/GIF/WebP 插图原位并去重、粗斜体/居中/引用/`numPr` 列表/表格/`<br/>`、脚注尾注 `<aside>` 与 `noteref`、书签内部链接；不继承封面；随后 `verify --json 整理后.epub`） |
| DOCX 清理并修订后导出带图 EPUB | 先 `review --json --text 书稿.docx` 拿指纹与建议，需要改行先 `lines --json --fingerprint <指纹> --start N --count M 书稿.docx`，再 `export --json --apply-all --fingerprint <指纹> --replace 行号 "新文本" --out 成品.epub 书稿.docx`（图片行会拒绝改删） |
| DOCX 指定封面与阅读器预设导出 | 在 `plan.json` 写 `{"schema_version":1,"cover":"封面.png","layout":{"reader_profile":"wechat"}}`（`cover` 支持 PNG/JPEG/WebP，路径相对 `plan.json`；只想加封面不清理正文时加 `--no-cleanup`；`merge_lines` 开启时图片/软换行/富样式行仍不合并），执行 `export --json --plan plan.json --out 成品.epub 书稿.docx` 后跑 `verify --json 成品.epub` |
| DOCX 导出纯文本 TXT | `export --json --out 纯文本.txt 书稿.docx`（插图原位写 `[插图]`，表格格间写 Tab，软换行转换行） |

所有修订（`--replace`、`--insert-before`、`--join`、`--rename-heading`、`--split`）以及 `--accept` 都需要先用 `review --json` 取指纹并传入 `--fingerprint`；书稿内容变化会被拒绝，重新 `review` 即可。修订不能作用于受保护的标题、空行、分隔线或保护词命中行（`--rename-heading` 与 `--split` 是标题的专用入口）。

## 错误 → 对策

| 看到什么 | 含义与做法 |
| --- | --- |
| 退出码 2；`error.code` 为 `invalid_arguments`（带 `--json` 或 `--json-ascii` 时） | 参数写错（也可能是 `--args-file` 读取或格式问题），例如“未知选项：--bogus”“--count 范围是 1 到 200。”“--plan 不能与 --accept 同用。”。`error.message` 会点名出错的选项或原因，按提示改参数或读 `--help` / `capabilities --json`。注意：导出计划或规则包内部的格式错误不是参数错误，而是退出码 1 的 `review_failed`/`export_failed`（见下文） |
| `results[].error.code` 为 `read_failed` / `decode_failed` / `unsupported_extension` / `not_a_regular_file` / `too_many_lines` / `file_too_large` | 出现在 `inspect`、`structure`、`headings`（对 TXT 直接使用这些码；对 EPUB/DOCX 把 `input.not_found`/`input.permission_denied`/`input.read_failed` 映射为 `read_failed`、`input.not_file` 映射为 `not_a_regular_file`、`input.unsupported` 映射为 `unsupported_extension`）。`read_failed` 附 `operation` 与 `kind`（`not_found` 等），`decode_failed` 附 `encoding`，`message` 为中文原因 |
| `input.not_found` / `input.permission_denied` / `input.not_file` / `input.read_failed` / `input.decode_failed` / `input.unsupported` / `input.changed` / `input.limit_exceeded` / `input.invalid_archive` / `cleanup.invalid` / `engine.failed` | `lines` 与 `split-plan` 直接返回这些引擎错误码（`structure`/`headings` 的清理选项无效也是 `cleanup.invalid`，EPUB/DOCX 的其余引擎码同样透传）；`message` 有中文说明，不要对同一坏包或过期指纹盲目重试。`input.changed` 表示指纹过期，重新 `review` |
| `unsupported_extension` | 扩展名不在 TXT/EPUB/DOCX 之内（`verify`/`audit` 只收 `.epub`）。改用正确扩展名 |
| `review_failed` / `export_failed` | `review`/`export` 的每一项失败（文件不存在、TXT 编码错误、坏 EPUB/DOCX 压缩包、导出计划或规则包格式错误、选中行已受保护、`verify` 之外的目标已存在等）都使用这两个码之一，细因在中文 `message` 里（例如“未找到书稿，请重新选择文件。”“无法打开电子书，请检查文件和读取权限。”）。`verify`/`audit` 不使用 `error.code`，失败时看 `valid:false` 与 `errors[]` |
| message 含“纯图片或固定版式”或“没有可提取的文字” | 这本 EPUB 提取不出正文文字（如纯漫画/扫描图），引擎拒绝导出也不会写出空书；向用户说明不支持纯图 EPUB |
| `export_failed` 或读取报错且 message 提示“公式”或“改写为普通文本” | DOCX 含分式/上下标/矩阵等复杂 Office Math 公式（或含 `altChunk`）：先在 Word 中把公式改写为普通文本（线性公式如 `x+y=1` 可保留）、把外部嵌入内容合并进正文，再重新导入与 `review` 取新指纹；失败不会创建输出文件 |
| message 含“无法编辑标题、空行、分隔线、受保护” | 手工修订落在了插图行（`[插图]`）或受保护行上：先用 `lines` 换到正常正文行再改 |
| `review_failed` / `export_failed` 且 message 含“导出计划无效：unknown field …” | 计划文件字段拼错或类型不对，按点名的字段修正；`schema_version` 必须为 `1` |
| message 含“书稿内容已变化”或“不在本次建议中” | 指纹过期或行号已失效：重新 `review --json` 并更新行号 |
| message 含“目标文件已存在” | 不覆盖已有文件：换输出名或目录（同一批内不同输入同名撞名 CLI 已自动分目录/加短哈希，此报错通常是磁盘上已有旧成品或同一输入重复传入） |
| message 含“XML 无法表示的字符”或“非法 XML 控制字符” | TXT 含 XML 1.0 非法控制字符：加 `--sanitize-xml-controls`（删除）或 `--sanitize-xml-controls=replace` 重试；只想统计规模用 `--sanitize-xml-controls=report`。原稿不会被改动 |
| message 含“无法读取计划中的封面文件”或“封面图片” | 检查报错里给出的解析后绝对路径是否存在、是否超过 16 MiB、是否为有效 PNG/JPEG/WebP |
| message 含“计划默认”或正文被意外清理 | `--plan` 默认采纳未保留建议；若只想改元数据/封面/版式，请加 `--no-cleanup`（或 `--metadata-only`）重导 |
| message 含“第 N 行已有明确选择” | 同一行既有采纳/保留又有手工修订：去掉其中一个 |
| message 含“--split 第 N 章第 M 行：…” | 切分点不满足条件（该章不足 2 万字、行不在正文内、新标题不可识别或切分后为空章），按提示换行或换标题 |
| message 含“保留行与本次清理不匹配” | `--keep` 的行号不是清理建议行：用 `review` 返回的 `rows[].line` |
| 批处理 `--state-file`/`--resume` 失败（退出码 1，`--json` 下） | 标准输出为 `{schema_version:1, stage:"book_export", results:[], error:{code, message}}`，不再写入标准错误。`error.code`：`state_mismatch`（工作目录/导出参数/输入清单或内容哈希/结果数量不匹配，或已记账输出缺失/被改动）、`state_corrupt`（状态文件 JSON 无效或记录无效）、`state_io`（状态文件缺失/不可读写、状态目录不存在或写入失败）、`state_exists`（未加 `--resume` 但状态文件已存在）。`message` 为中文原因；按提示恢复原调用参数与文件，或换新的状态文件路径 |
| 退出码 130 或 `cancelled` | 出现取消标记；已完成项保留，换新的标记路径重新运行或用 `--resume` |
| 导出结果 `warnings` 提到超大章（或 `oversized_chapter_count > 0`） | `oversized_chapter_count` 是**导出成品中剩余**的超大章数量（`--split` 成功后按最终结构重算，已解决时该项为 `0` 且 `warnings` 省略）；`source_oversized_chapter_count` 是清理/修订前源稿的数量。剩余大于 0 时先用 `structure --json --summary` 找 `oversized_chapters`，再用 `split-plan` / `--split` 处理或接受现状 |
| `epub_check.valid` 为 `false` | 成品自检未通过：看 `epub_check.errors`，并单独运行 `verify --json 成品.epub` 查看 14 项明细 |

## 输出约定速查

- 成功：`{"schema_version":1,"stage":"…","results":[{"path":"…","result":{…}}]}`；失败项改为 `"error":{"code","message"}`，两者互斥；`structure` 的 `schema_version` 为 2。**例外**：`verify`/`audit` 的 `results[]` 每项是平铺对象（`path`、`valid`、`checks` 等直接在顶层，不包在 `result` 里）。
- 导出回执计数：`applied` 是本次应用的修订总行数，恒等于 `cleanup_applied`（采纳的清理建议条数）+ `manual_applied`（手动修订按受影响原稿行去重的计数：`--join` 合并两行计 2，`--replace`/`--insert-before`/`--rename-heading` 单行计 1，`--replace` 多行文本替换一个原稿行仍计 1）。核对清理效果请直接读 `cleanup_applied`；`oversized_chapter_count` 是导出成品中仍有的超大章数量（`--split` 后重算，已解决为 `0` 且 `warnings` 省略），`source_oversized_chapter_count` 是源稿数量。`output_hash` 是本次输出文件字节的 SHA-256；EPUB 的 `dcterms:modified` 写入当前 UTC 秒，同一书稿跨秒重复导出时 `output_hash` 可能不同，不要跨次比较。
- 批处理状态/恢复（`--state-file`/`--resume`）在 `--json` 下失败时输出 `{"schema_version":1,"stage":"book_export","results":[],"error":{"code":"state_mismatch|state_corrupt|state_io|state_exists","message":"…"}}`，退出码为 1，标准错误为空。
- 带 `--json` 或 `--json-ascii` 的参数错误：`{"schema_version":1,"stage":"arguments","error":{"code":"invalid_arguments","message":"…"}}`，退出码 2，标准错误为空。若 `--args-file` 文件本身无法读取或不是合法 JSON 字符串数组，只有原始命令行（`--` 前）已带 `--json` 或 `--json-ascii` 时才输出这个 JSON 错误体，否则输出到标准错误。
- 全部 `--json` / `--json-ascii` 输出都是单行紧凑 JSON。标准输出编码为 UTF-8（名片 `stdout_encoding: "utf-8"`）。**Windows PowerShell 5.1 下管道接 `ConvertFrom-Json` 时优先用 `--json-ascii`**（非 ASCII 全部转义成 `\uXXXX`，纯 ASCII 不受 GBK 默认解码影响，解析后中文不变）；PowerShell 7 或 Python 直接按 UTF-8 解码时用 `--json` 即可。需要摘要时：`structure --json --summary`，或只取需要的字段。
- 只读命令都接受多个文件；`lines`、`split-plan`、`--plan` 与修订选项只接受一个文件。`structure` 与 `headings` 也接受与 `review`/`export` 相同的清理选项，其中只有规则包 `exclude` 会改变卷章/候选判定。
- `inspect`、`structure`、`headings`、`lines`、`review`、`split-plan`、`export` 都接受 `.txt`、`.epub`、`.docx`（不区分大小写）；只有 `verify`/`audit` 只收 `.epub`。`inspect`/`structure`/`headings` 的 `error` 同样含 `message`；`inspect`/`structure` 的 `nul_character_count` 不含 EPUB/DOCX 内部图片锚点（正常带插图电子书为 `0`）。
- 标准 JSON Schema（`plan_json_schema`/`rules_pack_json_schema`）用于结构、类型、范围与基本格式预检（含 `volume_starts[].name` 允许空串、非空 `font_file` 须配非空 `font_name`、ISBN 位数形态、`YYYY-MM-DD` 形态、规则包 `name` 不含换行/NUL）；ISBN 校验和、真实日历日期、封面/字体文件读取等语义校验以 CLI 运行时中文报错为准。
- EPUB 输入默认保留封面/插图/原目录/富样式/脚注且不合并段落；DOCX 输入默认保留支持的插图/直接富样式/表格/脚注与书签内部链接（不继承封面，目录按导入文本章标题生成）。两者行号与指纹都针对提取后的文本，段内软换行（`<br/>`）不占新行号。`capabilities --json` 的 `input_notes`（`epub_preservation` 与 `docx_preservation`/`docx_defaults`/`docx_limits`）、`plan_schema` 与标准 JSON Schema 键 `plan_json_schema` 已写明这些规则与边界；JSON 规则包的标准 Schema 在 `rules_pack_json_schema`。仓库 `tool/batch_export.py` 只随源码仓库提供（发行包不含 `tool/`），调用已安装或解压版的 `jingshuge-cli.exe` 即可。

## 注意

- 只用合成样书或你有权处理的文本测试；报告会包含你传入的路径。
- 默认不清理、不覆盖已有文件；清理建议可能误判，导出前先复核，导出后用 `verify` 检查。
- 手工切分、改卷首、改章名与桌面端“章节分卷 / 清理正文 → 超大章”的校验一致；只有新插入的章节标题行和标题修订是被允许的目录变化。
