# 回归与差异复核

## 三种结果分别记录

| 结果 | 用途 | 当前能证明的范围 |
| --- | --- | --- |
| 数据集元数据检查 | 核对编号、数量、目录统计来源 | 数据映射与现成材料完整性 |
| 旧引擎复跑 | 固定重构前的实际行为 | 相同输入和参数下的统计可复现 |
| Rust 候选诊断 | 检查解码、候选规则、桥接与入口 | 能完整读取样本并返回受限诊断 |

Rust 候选统计尚不涉及章节接受、分卷边界或正文清理。候选数与官方目录数、旧引擎最终章数的差异暂不用于计算正确率。

## 本机运行

以下命令从仓库根目录运行，路径按本机语料位置指定。结果写入 Git 忽略的 `target/local-baseline`。输出仅供本机回归使用。

```powershell
python tool/build_local_baseline.py --dataset "<100本对照集目录>"
node tool/run_legacy_baseline.mjs --legacy-repo "<旧版仓库目录>" --dataset "<100本对照集目录>"
cargo build --release --package jingshuge-cli
python tool/run_txt_diagnostics.py --cli target/release/jingshuge.exe --dataset "<100本对照集目录>"
```

旧版复跑按照原 GUI 回归流程执行解码、不可见字符处理、分段、解析和特殊篇章拆分，使用空的保留、删除与连接编辑集合。分段参数为 `minChapters=3`，其余沿用原始默认值。

旧清单中的 `total_chars` 对应清理后 `parse.stats.bodyChars`，按 JavaScript UTF-16 长度计算。Rust 的 `decoded_characters` 统计去除 BOM 后的 Unicode scalar 数，包含换行与空字符。两种字符统计各自有明确用途。

## 合成与桥接测试

```powershell
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
python -B -m unittest discover -s tool -p "test_*.py" -v
node --test tool/test_run_legacy_baseline.mjs
Push-Location apps/desktop
flutter analyze
flutter test
Pop-Location
```

普通 Flutter 测试会跳过需要 DLL 和 Windows 字体的可选用例。`tool/build_windows.ps1` 会用本次构建的 DLL 执行真实 FFI 测试，覆盖成功统计、候选预览、空字符计数和错误提示。

两张可选截图由组件测试渲染。诊断图采用人工构造的合成数据并在图上标注。截图测试需要 `FLUTTER_ROOT`，以及 `JINGSHUGE_VISUAL_OUTPUT` 或 `JINGSHUGE_DIAGNOSTIC_VISUAL_OUTPUT` 输出路径。它们没有操作实际程序窗口。

## 后续差异处理

1. 记录输入散列、引擎版本、参数、统计口径和规则编号。
2. 将差异定位到解码、输入规范化、候选、上下文、分卷或导出层。
3. 对有问题的行为构造最小合成用例，先复现，再修复并保留回归测试。
4. 在本机复核少量关键章节及前后文，记录保留旧行为或修正行为的理由。
5. 修复后复跑整个对照集，关注已有样本是否退化。仍有语义争议的部分进入用户验收清单。

不为追求目录计数一致而批量改写规则。官方分组可能因版本和平台策略不同而变化，逐章边界与正文完整性将在后续迁移中单独验证。
