# 回归指南

本文只列 2.5.2 有效的测试与回归入口。历史语料对照报告已归档，不在仓库内。

## 合成与组件测试

```powershell
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace --locked --offline
python -B -m unittest discover -s tool -p "test_*.py" -v
node --test tool/test_run_legacy_baseline.mjs tool/test_run_legacy_structure.mjs
Push-Location apps/desktop
flutter analyze
$env:JINGSHUGE_ENGINE_DLL = "$PWD\..\..\target\release\jingshuge_engine.dll"
flutter test
Pop-Location
```

- Rust 测试覆盖解码、候选规则、整本结构（含行级排除规则与缺章号、重复章号统计）、清理规则（含自定义广告词/白名单/正则/排除规则与放大上限）、重复块与分隔线、人工确认与切分（段落/自然边界与段长校验）、合并模式下的分段（句末标点与行首缩进）、四种阅读器排版（含书内缩进内联样式）、导出与回读、`verify` 的章号提示、取消与发布保护；`crates/engine/src/lib.rs` 断言版本为 `2.5.2`。
- Python `tool/test_*.py` 覆盖便携包校验、安装器脚本（图标、目录识别、运行中止与恢复参数、64 位检查与卸载项清理）、结构对照、清理/导出回读与批处理恢复等工具；不依赖真实语料。
- 压缩包边界：用合成 EPUB 对照同路径同内容、被引用的同路径不同内容、未读取的重名资源，分别验证可读、拒绝与不误拦；确认重名项仍计入条目与解压预算，DOCX 仍拒绝重名项。
- 界面回归：核对 Windows 和 Android 详细模式在小窗口、大字号下的布局。Android 冷启动和已打开时分别从其他应用分享单本 TXT、EPUB、DOCX；确认后只导入一次，取消时保留原工作台。另核对顶栏胶囊点按与拖动切换、明暗默认跟随系统及手动选择后的持久化。
- 共享动效：桌面测试 `book_arrival_test.dart` 覆盖快慢读取、失败、换书、跳过和减弱动画。仅用合成书稿，在丹霞、竹影、海上月、花信四套主题下核对选书触点、桌面拖放落点和键盘居中回退；确认画面不展示正文或简介，只有成功后才出现「净书阁」朱印。
- Flutter 桌面测试包含六步集成流程、快速模式（拖放、切换、导出后自动回首页与右上角提示）、三栏清理复核、设置与主题对比度、更新检查、工作流程会话保存/恢复（`session_restore_test.dart`）、顶栏切页状态保持、封面模板与配色（`cover_art_test.dart`）与 Release DLL 桥接冒烟测试。未设置 `JINGSHUGE_ENGINE_DLL` 时，少量依赖本机 DLL 或字体的用例按环境跳过。
- Android 测试覆盖选书卡片居中、切换模式时底栏升降、详细模式五步横向滑页与底栏拖动、清理复核与手工修订、书目与封面、目录、排版、导出、主题切换与窄屏大字号、手动与自动检查更新、关于与许可。启动图标过渡、折叠屏及阅读器显示效果还需真机核对。
- `tool/build_windows.ps1` 会用本次构建的 DLL 执行真实 FFI 冒烟测试（含 AZW3/KFX 桥接）。AZW3/KFX 由编入 DLL 的 boko 0.6.0 完成，测试环境不需要额外安装转换程序。

## 隐私与数据保护

- 真实语料、配置、逐书结果、源语料路径与本机报告不得写入仓库、文档、测试、截图或安装包。
- 仓库只保留代码、合成测试与脱敏汇总；本机材料放在 `target/`（已忽略）或其他只读位置。
- 回归脚本输出可能含路径、卷章名或建议原文，只在内存处理，不转存、不上传。
- 源稿只读，导出只创建新文件，不覆盖已有目标。

## 可选：真实语料回归

仅在本机只读语料上按需运行，输出写入 `target/` 下独立目录，不改动源文件：

```powershell
cargo build --release --package jingshuge-cli
python -B tool/verify_book_roundtrip.py --cli target/release/jingshuge.exe --dataset "<语料目录>" --expected-count <本数> --output "<target 下新目录>" --jobs 4 --epub
python -B tool/compare_txt_structure.py --cli target/release/jingshuge.exe --dataset "<语料目录>" --output "<target 下新目录>"
python -B tool/run_local_holdout.py --cli target/release/jingshuge.exe --run "<新目录名>"
```

- `verify_book_roundtrip.py`：逐本核对 `review` 指纹与建议行，比较默认/`--apply-all`/抽样 `--accept` 导出字节，可选校验 EPUB 包结构、导航与回读。
- `compare_txt_structure.py`：按输入 SHA-256 关联旧版报告，逐卷章比较边界、命名、章号、模式与决策计数。
- 退出码 0 表示通过，1 表示存在单书失败或差异，2 表示参数、前置校验或报告写出失败。

## 差异处理原则

1. 记录输入散列、引擎版本、参数、统计口径与规则编号。
2. 将差异定位到解码、规范化、候选、上下文、分卷、清理或导出层。
3. 构造最小合成用例先复现，再修复并保留回归测试。
4. 修复后复跑合成测试与必要的真实语料对照，确认无退化；语义争议留给人工复核。

## 可选视觉冒烟

`test/visual_smoke_test.dart` 在设置 `JINGSHUGE_VISUAL_OUTPUT`、`JINGSHUGE_REVIEW_VISUAL_OUTPUT`、`JINGSHUGE_DIAGNOSTIC_VISUAL_OUTPUT` 时输出合成界面截图；截图只使用合成数据，保存在本机临时目录，不进入仓库。
