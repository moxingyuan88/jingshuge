# 回归与差异复核

## 分开解读回归结果

| 结果 | 用途 | 当前能证明的范围 |
| --- | --- | --- |
| 数据集元数据检查 | 核对编号、数量、目录统计来源 | 数据映射与现成材料完整性 |
| 旧引擎统计复跑 | 固定重构前的实际行为 | 相同输入和参数下的统计可复现 |
| Rust 候选诊断 | 检查解码、候选规则、桥接与入口 | 能完整读取样本并返回受限诊断 |
| 新旧引擎结构对照 | 按源文件散列关联，按原文行号对齐卷章 | 定位边界、命名、章号、模式和指定处理计数的变化，验证原文范围覆盖 |
| 可选的官方目录核对 | 找到在目录与 TXT 中均唯一的整行标题 | 在可定位的子集内发现需要复核的原文行和顺序异常 |

2026-12-15 的结构对照中，100 本的 408 卷、91,314 章均复现旧版结构，其中 1 本两版都未分出章节。官方目录核对还发现 705 个可唯一定位的原文行未落在 Rust 章首。候选数量、旧版兼容性和这部分官方匹配结果均不能推算全书准确率。完整口径与实测见 [语料与回归计划](DATASET_PLAN.md)。

## 本机数据保护

从新仓库根目录执行，替换本机路径占位符。保持旧仓库和原始语料只读，报告放在两者之外的 `target/local-baseline`。保留原有阶段报告，复跑使用独立输出目录。

结构对照工具逐本调用 `jingshuge structure --json --titles -- <TXT>`。原始 CLI 输出包含本机路径、卷名和章名，由脚本在内存中处理。不要转存或上传原始输出、输入清单、官方目录和逐样本报告。仓库中只保留合成测试及脱敏汇总。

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

省略 `--output` 时，旧版工具默认写入 `target/local-baseline/legacy-structure`，Rust 对照默认写入 `target/local-baseline/v2-structure`。同目录复跑会替换同名报告。已归档的本次 Rust 报告在 `target/local-baseline/v2-structure-alpha2-release`。省略 `--check-catalog` 时，Python 不读取官方目录和选书清单，仅用旧版结构报告对照。

两个结构工具的退出码 0 表示所有已启用的兼容性检查通过，1 表示存在单书失败或差异，2 表示参数、前置校验或报告写出失败。前置校验失败时，目录内可能仍有上一次的结果。Python 的目录匹配缺口和顺序异常单独记录，不改变旧版兼容性判定。若请求核对的目录元数据本身无效，Python 会在运行 CLI 前报错。

### 如何看报告

1. 先核验 `summary.json` 中的引擎或 CLI 散列、输入检查、成功数、失败数和耗时。旧版工具使用 `decodeBuffer`、`stripInvisibles`、LF 分行、`detectSegments(minChapters=3)`、默认 `parse` 和 `splitSpecial`，保留、删除与接句集合均为空。只有多段时才传入各段起点，单段由第 0 行开始。旧版结构基准包含章首行及标题散列，早期 `legacy-rerun-v2` 统计报告缺少这些字段。
2. Rust 对照根据输入 SHA-256 和字节数关联旧版记录，独立解码核对每个卷前区间与章节区间。行号从 1 开始，字节偏移从 0 开始，均采用左闭右开范围。字节偏移以去 BOM 后的 UTF-8 文本为准。旧版按 LF 分行，保留尾部空行，基准行号从 0 开始。工具按实际 CR、LF、CRLF 映射到原文行号，避免尾部换行或单独 CR 引起错位。
3. 查看 `results.json` 中各条 `results[].sample_id` 和 `error`。成功记录的 `result.volume_differences` 按卷首行比较卷名散列和卷内章数，`result.chapter_differences` 按章首行比较标题散列和编号。缺失的旧版合成篇章行号标为 `unknown_legacy_line`，不按同名标题猜位置。核对 `mode_changed` 与 `decision_differences`，后者覆盖重复页眉、实际接句、重复块及空章折叠前的接受数。
4. 启用 `--check-catalog` 后，工具按选书清单的 SHA-256 和编号关联本地官方 JSON，核对路径、编号、卷章计数及顺序。仅去掉 Unicode 空白，在同书官方目录与 TXT 整行中均唯一的标题才进入统计。按 `result.catalog.missing_lines` 复核未重合行，按 `strictly_increasing` 查找顺序异常。汇总中的 `books_with_matches` 表示有可核对行的书数。

旧版结构报告包含清理后各章的段落数、UTF-16 长度和正文散列。Rust 的 `body_units` 是清理前的工作长度。当前只核对原文范围与结构，上述正文指标未加入相等判定。原文覆盖通过也不能证明后续清理、接句或导出后的内容完整。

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

普通 Flutter 测试会跳过需要 DLL 和 Windows 字体的可选用例。`tool/build_windows.ps1` 会用本次构建的 DLL 执行真实 FFI 测试，覆盖成功统计、候选预览、空字符计数和错误提示。

两张可选截图由组件测试渲染。诊断图采用人工构造的合成数据并在图上标注。截图测试需要 `FLUTTER_ROOT`，以及 `JINGSHUGE_VISUAL_OUTPUT` 或 `JINGSHUGE_DIAGNOSTIC_VISUAL_OUTPUT` 输出路径。它们没有操作实际程序窗口。

## 后续差异处理

1. 记录输入散列、引擎版本、参数、统计口径和规则编号。
2. 将差异定位到解码、输入规范化、候选、上下文、分卷或导出层。
3. 对有问题的行为构造最小合成用例，先复现，再修复并保留回归测试。
4. 在本机复核少量关键章节及前后文，记录保留旧行为或修正行为的理由。
5. 修复后复跑整个对照集，关注已有样本是否退化。仍有语义争议的部分进入用户验收清单。

不为追求目录计数一致而批量改写规则。官方分组可能因版本和平台策略不同而变化。先核实书内目录、重复标题、特殊篇章和版本差异，再用独立留出语料检查边界判断，并另行验证清理和导出后的正文。
