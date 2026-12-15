# 净书阁 V2 · 非标准章首复核实验

2026-12-15　·　M1　·　对应桌面预览 2.0.0-alpha.3 之后的独立实验

**暂时保留默认分章规则。** 在 100 本对照书稿中，新工具只对其中 2 本提出建议。两版均为零章的那本书获得 145 条复核建议，其中 96 条覆盖了该书全部能够唯一定位的官方标题。另 49 条仍需结合上下文核实。桌面版、批处理和 EPUB 的现有目录保持不变。

## 结果如何理解

先让工具只读书稿并查找连续分节，再独立对照官方目录。目录、书名、散列和历史结果均不参与引擎判断。核对时去掉全部空白，标题必须在同书官方目录和原稿中都只出现一次，且单独占一整行。原有 41,219 个这样的对应点中，40,514 个与默认章首重合，其余 705 个形成了第一轮复核集合。候选数量和目录重合数都不能用来推算准确率。

| 范围 | 建议行 | 命中原有 705 条线索 | 目录同名重复 | 仅原稿同名重复 | 目录无完全相同的标题 |
| --- | ---: | ---: | ---: | ---: | ---: |
| A · 固定前后缀中的中文序号 | 356 | 294 | 0 | 0 | 62 |
| B · 固定题干末尾的括号分节号 | 165 | 111 | 2 | 0 | 52 |
| 对照集共 100 本 | 521 | 405 | 2 | 0 | 114 |
| 其中原有零章书 1 本 | 145 | 96 | 2 | 0 | 47 |

最后一行属于上一行的子集。其余 98 本对照书均未触发。705 条线索中还有 300 条未被这两类规则覆盖。表中“目录同名重复”优先统计，只有目录唯一、原稿重复时才计入“仅原稿同名重复”。同一标题可能多次出现在书稿中，按建议行计数。标题在不同版次中可能增删副题或更换标点。没有整行匹配时，不能直接判为误切，也不能认定为缺章。

10 本留出书稿共 36,953,792 字节，与 100 本对照集无散列重叠，均未触发建议。两批输入散列前后相同。这批留出书没有提供独立的正例证据。后续需在其他来源中寻找这两类格式，检查少量长对白、目录、插页、页眉、附录和章内小节，尤其要分清小节与独立章。两本重点书已经参与规则设计。

## 何时给出建议

- 沿用 256 MiB 输入和 4,194,304 物理行上限，复用 TXT 解码与默认整本解析。每个建议仅返回行号、序数和 A 或 B。原文、卷章对象及其字节范围均只读。
- 标题去除两端空白后长度最多 80 个 Unicode 码点。用一段半角空格分为两段，段内不能再有空白。排除句号和分号，两个模式同时成立时跳过。
- A 的左段由两个固定汉字、中文序数和一个固定汉字组成。左段字形限 U+3400 至 U+9FFF，右段可变化。B 的右段由固定题干和全角括号中的正序数组成，支持中文及半角、全角数字，左段可变化。固定部分只在同一书稿的连续组内比较。
- 标题前须有至少两行空白，下一行立即有文字。到下个可识别的同类版式、卷章边界或文件末尾之前，至少要有 3 个非空行。已经接受的卷首和章首会中断连续组，上一条非空行是已接受章首时也跳过。
- 同一模式、相同固定部分、数值逐项加一，连续至少 3 项。每项查看其后的前 3 个非空行，若其中至少 2 行去空白后各有 20 个以上码点且含指定标点，该项获得长句支持。整组至少 2 项且至少一半有支持才给出建议。这样允许一节以短对话起头。
- 只按书内顺序输出，遇到序数重置便重新起算。工具不会根据官方目录重排、补写章名或修改原文件。

## 复跑

在包含本次实验的源码根目录执行。默认构建关闭 `heading-review`，单独开启才会编译示例。合成正例直接读取 `docs/CATALOG_REVIEW.md` 中的两篇原创短文，期望位置都为第 4、10、16 行。

```powershell
cargo test --workspace --locked --all-features
cargo clippy --workspace --locked --all-targets --all-features -- -D warnings
cargo build --release --locked -p jingshuge-engine --features heading-review --example heading_suggestions
python -B -m unittest discover -s tool -p test_check_heading_suggestions.py -v
./target/release/examples/heading_suggestions.exe "用于复核的书稿.txt"
python -X utf8 -B tool/check_heading_suggestions.py --cli target/release/examples/heading_suggestions.exe --dataset "<本机对照集目录>"
```

最后一条命令在本机依赖 `target/local-baseline/legacy-structure/results.json` 和 `target/local-baseline/v2-structure-alpha3-guarded/results.json`。先重算目录差异，核对输入、对照报告、原始目录与程序摘要。对每条建议再核对序号、格式、顺序、物理行号和现有边界。只在标准输出中打印匿名汇总。真实语料与本机逐书报告不随源码提供。

留出集在本机仓库根目录通过以下短脚本复跑。先检查清单、输入大小、散列和与对照集的重合，再逐本运行，最后重查清单和全部输入。

```python
from tool import run_local_holdout as h
from pathlib import Path
import json, subprocess
exe = Path('target/release/examples/heading_suggestions.exe').resolve(strict=True)
control = h._controls(Path('target/local-baseline/v2-structure-alpha3-guarded/results.json'))
files = h._inputs(h.ROOT, control)
assert len(files) == 10
counts=[]
for path,sha,size in files:
    result = subprocess.run([exe,path],capture_output=True,check=True)
    assert not result.stderr
    doc=json.loads(result.stdout)
    assert list(doc)==['suggestions'] and isinstance(doc['suggestions'],list)
    counts.append(len(doc['suggestions']))
assert h._inputs(h.ROOT,control)==files
print('holdouts checked:', len(files),'bytes:', sum(x[2] for x in files),'books with suggestions:', sum(x>0 for x in counts), 'suggestions:',sum(counts))
```

## 验证记录

本次实验新增 8 项 Rust 测试与 11 项 Python 测试。覆盖密集目录、跳号、重号、题干变化、长短句交替、卷章阻断、不同换行、UTF-16、原文范围重建、文件变化、统计分组和输出隐私。重新运行 Rust 全功能 160 项、Python 149 项、Node 28 项和 Flutter 53 项，共 390 项通过。另跑默认 Rust 152 项，未重复计入。格式检查、严格 Clippy 与 Flutter analyze 通过。Flutter 使用桌面交付版的实际 DLL。

Windows 四种包和 Android 引擎归档仍对应本地提交 `ee0df66`。本实验只交付复核源码、匿名统计和说明，没有改动这些文件或桌面快捷方式。
