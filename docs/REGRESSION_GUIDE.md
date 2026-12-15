# 回归与差异复核

## 分开解读回归结果

| 结果 | 用途 | 当前能证明的范围 |
| --- | --- | --- |
| 数据集元数据检查 | 核对编号、数量、目录统计来源 | 数据映射与现成材料完整性 |
| 旧引擎统计复跑 | 固定重构前的实际行为 | 相同输入和参数下的统计可复现 |
| Rust 候选诊断 | 检查解码、候选规则、桥接与入口 | 能完整读取样本并返回受限诊断 |
| 新旧引擎结构对照 | 按源文件散列关联，按原文行号对齐卷章 | 定位边界、命名、章号、模式和指定处理计数的变化，验证原文范围覆盖 |
| 可选的官方目录核对 | 找到在目录与 TXT 中均唯一的整行标题 | 在可定位的子集内发现需要复核的原文行和顺序异常 |
| 留出集结构与原文重建 | 对照未用于本轮调试的 10 本 TXT | 按章节范围拼回解码文本，按散列比较两轮结构 |
| 复核与 TXT 导出 | 检查建议行、默认、按行和全采纳导出 | 结果逐字节符合原文或选定建议，无法判定建议是否应当接受 |
| EPUB 导出与回读 | 核对压缩包、清单、阅读顺序、导航与正文 | 检查本程序生成文件的两种回读结果，并对 XML 禁用字符单独核对拒绝行为 |

2026-12-15 的结构对照中，100 本的 408 卷、91,314 章均复现旧版结构，其中 1 本两版都未分出章节。官方目录核对还发现 705 个可唯一定位的原文行未落在 Rust 章首。候选数量、旧版兼容性和这部分官方匹配结果均不能推算全书准确率。完整口径与实测见 [语料与回归计划](DATASET_PLAN.md)。

## 本机数据保护

从新仓库根目录执行，替换本机路径占位符。保持旧仓库和原始语料只读，报告放在两者之外的 `target/local-baseline` 或 `target/holdout-alpha3`。保留原有阶段报告，复跑使用独立输出目录。下列命令使用 Windows PowerShell 和已构建的 Release CLI，运行过程中不要重新构建或替换同一个可执行文件。

结构对照工具逐本调用 `jingshuge structure --json --titles -- <TXT>`，清理校验调用 `jingshuge review --json --text -- <TXT>`。原始 CLI 输出包含本机路径、卷名、章名或建议所涉及的原文，由脚本在内存中处理。不要转存或上传原始输出、输入清单、官方目录和逐样本报告。仓库中只保留代码、合成测试及脱敏汇总。

## 复跑整本结构对照

以下 PowerShell 示例生成一组新的旧版与 Rust 报告。若旧版引擎、语料和参数均未变化，也可复用通过校验的 `target/local-baseline/legacy-structure/results.json`，跳过旧版步骤并将该文件传给 `--legacy`。

```powershell
$dataset = "<100本对照集目录>"
$legacyRepo = "<旧版仓库目录>"
$run = Join-Path "target/local-baseline" ("structure-rerun-" + [guid]::NewGuid().ToString("N"))
$old = Join-Path $run "legacy"
$new = Join-Path $run "rust"

node tool/run_legacy_structure.mjs --legacy-repo $legacyRepo --dataset $dataset --output $old
if ($LASTEXITCODE -ne 0) { throw "旧版结构基准未通过校验" }
cargo build --release --package jingshuge-cli
if ($LASTEXITCODE -ne 0) { throw "Release CLI 构建失败" }
python -B tool/compare_txt_structure.py --cli target/release/jingshuge.exe --dataset $dataset --legacy (Join-Path $old "results.json") --output $new --check-catalog
$comparisonExit = $LASTEXITCODE
if ($comparisonExit -eq 2) { throw "检查对照输入、参数或输出位置" }
Get-Content -LiteralPath (Join-Path $new "summary.json") -Encoding UTF8 -Raw
```

省略 `--output` 时，旧版工具默认写入 `target/local-baseline/legacy-structure`，Rust 对照默认写入 `target/local-baseline/v2-structure`。同目录复跑会替换同名报告。留存的两轮 Rust 报告位于 `target/local-baseline/v2-structure-alpha2-release` 和 `target/local-baseline/v2-structure-alpha3-guarded`。省略 `--check-catalog` 时，Python 不读取官方目录和选书清单，仅用旧版结构报告对照。

两个结构工具的退出码 0 表示所有已启用的兼容性检查通过，1 表示存在单书失败或差异，2 表示参数、前置校验或报告写出失败。前置校验失败时，目录内可能仍有上一次的结果。Python 的目录匹配缺口和顺序异常单独记录，不改变旧版兼容性判定。若请求核对的目录元数据本身无效，Python 会在运行 CLI 前报错。

### 如何看报告

1. 先核验 `summary.json` 中的引擎或 CLI 散列、输入检查、成功数、失败数和耗时。旧版工具使用 `decodeBuffer`、`stripInvisibles`、LF 分行、`detectSegments(minChapters=3)`、默认 `parse` 和 `splitSpecial`，保留、删除与接句集合均为空。只有多段时才传入各段起点，单段由第 0 行开始。旧版结构基准包含章首行及标题散列，早期 `legacy-rerun-v2` 统计报告缺少这些字段。
2. Rust 对照根据输入 SHA-256 和字节数关联旧版记录，独立解码核对每个卷前区间与章节区间。行号从 1 开始，字节偏移从 0 开始，均采用左闭右开范围。字节偏移以去 BOM 后的 UTF-8 文本为准。旧版按 LF 分行，保留尾部空行，基准行号从 0 开始。工具按实际 CR、LF、CRLF 映射到原文行号，避免尾部换行或单独 CR 引起错位。
3. 查看 `results.json` 中各条 `results[].sample_id` 和 `error`。成功记录的 `result.volume_differences` 按卷首行比较卷名散列和卷内章数，`result.chapter_differences` 按章首行比较标题散列和编号。缺失的旧版合成篇章行号标为 `unknown_legacy_line`，不按同名标题猜位置。核对 `mode_changed` 与 `decision_differences`，后者覆盖重复页眉、实际接句、重复块及空章折叠前的接受数。
4. 启用 `--check-catalog` 后，工具按选书清单的 SHA-256 和编号关联本地官方 JSON，核对路径、编号、卷章计数及顺序。仅去掉 Unicode 空白，在同书官方目录与 TXT 整行中均唯一的标题才进入统计。按 `result.catalog.missing_lines` 复核未重合行，按 `strictly_increasing` 查找顺序异常。汇总中的 `books_with_matches` 表示有可核对行的书数。

旧版结构报告包含清理后各章的段落数、UTF-16 长度和正文散列。Rust 的 `body_units` 是清理前的工作长度。结构对照未将上述正文指标加入相等判定。清理与导出完整性由下方的独立步骤验证。

### 复核官方目录疑点

完成 `--check-catalog` 后，下面的命令汇总可核对行、未重合行和有顺序倒置的书数，不显示原稿内容。复用已有报告时，可将 `$new` 指向一份成功且启用了目录核对的结果目录。

```powershell
$comparison = Get-Content -LiteralPath (Join-Path $new "results.json") -Raw -Encoding UTF8 | ConvertFrom-Json
if ($comparison.summary.failed -ne 0 -or $null -eq $comparison.summary.catalog) { throw "缺少完整的目录核对结果" }
$catalogs = @($comparison.results | ForEach-Object { $_.result.catalog })
[pscustomobject]@{
    MatchedLines = ($catalogs | Measure-Object -Property matched_lines -Sum).Sum
    MissingStarts = ($catalogs | Measure-Object -Property missing_starts -Sum).Sum
    BooksWithMissing = @($catalogs | Where-Object { $_.missing_starts -gt 0 }).Count
    BooksOutOfOrder = @($catalogs | Where-Object { -not $_.strictly_increasing }).Count
}
```

两轮复跑都得到 41,219 个唯一整行匹配，40,514 个落在章首，另有 29 本的 705 个位置待查，2 本存在顺序倒置。命令到此只重建候查集合。后续应按 [目录疑点复核](CATALOG_REVIEW.md) 的优先级检查倒序端点、开头连续目录、章节附近的长句和证据不足项。首轮分组依次为 1、0、606、98 行，属于版式证据，尚无逐章人工结论。复核时保留原书顺序，另检查重复标题、卷章同行和版本差异。

## 复跑 10 本留出集

本步骤复用本机 `target/holdout-alpha3/samples.json` 与 `inputs/`，不重新扫描或解压归档。先确认已保留 `target/local-baseline/v2-structure-alpha2-release/results.json` 的 100 本对照散列，以及 `target/holdout-alpha3/alpha2-structure/results.json` 的逐本参考结构。新克隆的代码仓库不含上述本机材料。

```powershell
$runName = "structure-" + [guid]::NewGuid().ToString("N")
python -B tool/run_local_holdout.py --cli target/release/jingshuge.exe --run $runName --reference alpha2-structure
if ($LASTEXITCODE -ne 0) { throw "留出集输入、结构或重建存在差异，请检查本次报告" }
Get-Content -LiteralPath (Join-Path "target/holdout-alpha3" "$runName/summary.json") -Raw -Encoding UTF8
```

`--run` 使用未占用的新目录名。`--reference` 接收同一留出根目录下的报告目录名，省略后只校验本轮输入和重建，仍然需要 100 本对照散列。工具核对清单、单书大小、SHA-256、留出集内去重和对照集交集。随后按各卷前导区和章区间重新拼接解码文本，比较全文散列。指定参考报告后，再按原件散列关联并核对含章名的完整结构散列。

本轮 10/10 本覆盖与重建通过，60 卷、6,193 章，`control_hash_overlap` 与 `structures_different` 均为 0。退出码 0 表示本次检查通过，1 表示单书失败或参考结构有差异，2 表示参数、输入材料、CLI 变化或报告写入等问题。留出集的完整性和跨版本稳定性仍需与章节语义准确性分开判断。

## 验证清理建议、TXT 导出与 EPUB 回读

工具要求 `--output` 指向仓库 `target` 下尚不存在的目录，且与输入目录分离。用本机已有的 100 本和 10 本样本分别执行。下例同时启用 EPUB 检查。若只检查复核及三种 TXT 导出，移除对应命令的 `--epub`。

```powershell
$dataset = "<100本对照集目录>"
$batch = "roundtrip-" + [guid]::NewGuid().ToString("N")
$controls = Join-Path "target/local-baseline" $batch
$holdout = Join-Path "target/holdout-alpha3" $batch

python -B tool/verify_book_roundtrip.py --cli target/release/jingshuge.exe --dataset $dataset --expected-count 100 --output $controls --jobs 4 --epub
if ($LASTEXITCODE -ne 0) { throw "对照集导出校验未通过" }
python -B tool/verify_book_roundtrip.py --cli target/release/jingshuge.exe --dataset target/holdout-alpha3/inputs --expected-count 10 --output $holdout --jobs 3 --epub
if ($LASTEXITCODE -ne 0) { throw "留出集导出校验未通过" }
```

1. Python 按 BOM、严格 UTF-8 与 GB18030 回退规则独立解码，计算 UTF-8 文本 SHA-256。逐条检查 `review` 的指纹、总数、递增行号、建议原文、类别、删除标志和替换内容。行号只按 CR、LF、CRLF 切分，原始行尾保留。
2. 每本都做默认导出和 `--apply-all` 导出。有建议的书另做 `--accept` 导出，按建议顺序隔项或加大间隔抽取，每本最多 128 条。所有导出传入 `--fingerprint`。脚本在独立行表上应用所选建议，核对 TXT 实际字节、应用数量、长度和输出散列。原件采用不同编码或带 BOM 时，比较的是去编码 BOM 后的 UTF-8 文本。
3. 启用 `--epub` 后，分别以原稿和全部采纳后的文字生成 EPUB。每种 TXT 与 EPUB 都核对卷数和章数。检查 ZIP 首条、CRC、OPF 清单覆盖、spine 阅读顺序、导航与 NCX 的目标和标题、锚点及顺序。再从各页 XHTML 及行尾标记重建正文散列，另用 CLI 将该 EPUB 转回 TXT 并逐字节核对。若独立检查发现 XML 禁用字符，必须返回匹配的码位且不生成目标，才计为预期拒绝。
4. `summary.json` 中，`succeeded` 包含符合预期的拒绝，原文与全采纳模式的成功回读本数分别看 `epub_verified` 和 `cleaned_epub_verified`。本轮对照集 97 本回读通过、3 本明确拒绝，留出集 10 本回读通过、0 本拒绝。`selected_verified` 的分母是有建议的书数，本轮分别为 98 和 10。`by_reason` 只统计建议类型，不代表正确删除数。

`--jobs` 可设 1 至 8，并行数越高同时驻留的书稿越多。单书失败会继续处理其他输入。工具退出码 0 表示本次检查通过，1 表示有单书失败或运行前后 CLI 散列变化，2 表示前置检查或报告写出失败。每本使用独立临时目录，完成后清除成品。正常结束时输出目录仅含脱敏的 `summary.json` 和 `results.json`，后者包含逐书散列，留在本机。若失败，先查 `errors`、`unchanged`、`cli_unchanged`，再按散列定位单书。

上述导出核对不评价误删率、漏检率、桌面手工修订、外部 EPUB/DOCX 的复杂排版或实体阅读器兼容性。原始清理规则与电子书限制分别见 [清理规则](CLEANUP_RULES.md) 和 [电子书格式说明](EBOOK_FORMATS.md)。

## 单独复跑早期统计与候选诊断

```powershell
python -B tool/build_local_baseline.py --dataset "<100本对照集目录>" --output "target/local-baseline/metadata-rerun.json"
node tool/run_legacy_baseline.mjs --legacy-repo "<旧版仓库目录>" --dataset "<100本对照集目录>" --output "target/local-baseline/legacy-stats-rerun"
cargo build --release --package jingshuge-cli
python -B tool/run_txt_diagnostics.py --cli target/release/jingshuge.exe --dataset "<100本对照集目录>" --output "target/local-baseline/diagnostic-rerun"
```

旧清单中的 `total_chars` 对应清理后 `parse.stats.bodyChars`，按 JavaScript UTF-16 长度计算。Rust 的 `decoded_characters` 统计去除 BOM 后的 Unicode scalar 数，包含换行与空字符。两种字符统计各自有明确用途。

## 合成与桥接测试

```powershell
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
python -B -m unittest discover -s tool -p "test_*.py" -v
node --test tool/test_run_legacy_baseline.mjs tool/test_run_legacy_structure.mjs
Push-Location apps/desktop
flutter analyze
flutter test
Pop-Location
```

结构工具的合成测试使用独立临时目录，无需真实小说。旧版结构工具 8 项测试覆盖行号缺失、特殊篇章、匿名散列和写入保护。Python 对照工具 21 项测试覆盖按散列配对、逐行差异定位、处理计数、跨编码字节边界、输入变化及目录去重与路径保护。单独运行时使用 `node --test tool/test_run_legacy_structure.mjs` 和 `python -B -m unittest discover -s tool -p "test_compare_txt_structure.py" -v`。

留出集和导出工具可单独运行 `python -B -m unittest tool.test_run_local_holdout tool.test_verify_book_roundtrip -v`。两套测试使用合成书稿与模拟 CLI，覆盖输入重叠、参考结果变化、复核行错位、错误散列、单书失败隔离、临时目录清理、EPUB 清单缺项、导航目标异常和非法 XML 字符拒绝等情况。

普通 Flutter 测试会跳过需要 DLL 和 Windows 字体的可选用例。`tool/build_windows.ps1` 会用本次构建的 DLL 执行真实 FFI 测试，覆盖成功统计、候选预览、空字符计数和错误提示。

三张可选图由组件测试渲染，卷章和建议采用合成数据。需要 `FLUTTER_ROOT` 以及 `JINGSHUGE_VISUAL_OUTPUT`、`JINGSHUGE_DIAGNOSTIC_VISUAL_OUTPUT`、`JINGSHUGE_REVIEW_VISUAL_OUTPUT` 三个 PNG 输出路径。真实桌面窗口另行实测，结果见[本轮记录](M1_WORKFLOW_REPORT.md)。

## 后续差异处理

1. 记录输入散列、引擎版本、参数、统计口径和规则编号。
2. 将差异定位到解码、输入规范化、候选、上下文、分卷或导出层。
3. 对有问题的行为构造最小合成用例，先复现，再修复并保留回归测试。
4. 在本机复核少量关键章节及前后文，记录保留旧行为或修正行为的理由。
5. 修复后复跑整个对照集，关注已有样本是否退化。仍有语义争议的部分进入用户验收清单。

不为追求目录计数一致而批量改写规则。官方分组可能因版本和平台策略不同而变化。先核实书内目录、重复标题、特殊篇章和版本差异，再用独立留出语料检查边界判断，并另行验证清理和导出后的正文。
