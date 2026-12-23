# 可维护性与质量门禁

## 从哪里改

| 变更 | 入口与边界 |
| --- | --- |
| 流程、生命周期与状态 | `review_flow.dart` 保留状态和公共入口。`review_flow_session.dart` 负责恢复，`review_flow_review.dart` 负责分页与编辑，`review_flow_export.dart` 负责导出协调。 |
| 页面与对话框 | `review_flow_presentation.dart` 组织主壳。清理、复核、正文窗口、书籍信息、排版、导出分别在同前缀的 `cleanup_page`、`review_page`、`review_window`、`book_info`、`layout_page`、`export_page` 文件中。人工切分和改行分属 `split_dialog` 和 `line_dialog`。 |
| 封面 | `cover_art.dart` 负责预览和 PNG 输出，`cover_art/` 每种版式一个文件。调色、绘图、文字排版和题字在 `cover_art_*.dart`。`cover_styles.dart` 统一旧键名与别名。 |
| 设置与存储 | `desktop_data.dart` 是公共入口，`desktop_preferences.dart` 处理偏好序列化，`desktop_store.dart` 处理文件、备份、迁移和更新停止请求。 |
| 主窗口与分卷 | `desk_home`、`desk_drawer`、`outline_workspace` 各自保留生命周期，展示和复用组件位于各自的 `_presentation.dart` 和 `_widgets.dart`。 |

以上文件位于 `apps/desktop/lib/workspace/`。同库 `part` 共享私有状态。新增页面应复用已有状态入口，避免再复制一套选择、保存或恢复逻辑。

## 引擎与桌面错误

引擎接口 v8 的可失败桥接调用返回 `EngineError { code, message }`。在 Rust 错误来源指定代码，`rust_book_inspection.dart` 将桥接异常转换为 `EngineFailure`。页面根据代码选择处理方式，直接展示安全提示。不要通过搜索提示语判断异常，也不要将书稿路径、正文或原始运行时异常传到界面。

| 代码 | 使用场景 |
| --- | --- |
| `input.not_found`、`input.permission_denied`、`input.unsupported` | 文件不存在、无读取权限或格式无法导入 |
| `input.limit_exceeded`、`input.decode_failed`、`input.invalid_archive` | 输入超过限制、解码失败或压缩包损坏 |
| `input.changed`、`cleanup.invalid` | 书稿指纹变化或自定义清理规则无效 |
| `output.exists`、`operation.cancelled` | 目标冲突或取消导出，保留当前修订 |
| `engine.failed` | 仍只提供安全提示的内部校验错误 |

CLI 的 JSON 契约以 [命令行说明](CLI.md) 与 `jingshuge-cli capabilities --json` 为准：`--json` 输出单行紧凑 JSON，`results[]` 每项为 `path` + `result|error` 互斥，带 `--json` 的参数错误在标准输出给出 `stage: "arguments"` 的错误对象（退出码 2、标准错误为空）。修改桥接签名后运行 `tool/generate_bridge.ps1`，生成器版本为 2.13.0。同一次构建交付 Dart 端和 DLL，旧版 DLL 与新版桥接不可混用。

## 本地检查

从仓库根目录执行。首次使用需联网获取锁定的工具链与依赖。

```powershell
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
python -B tool/check_consistency.py
python -B tool/check_doc_facts.py
python -B tool/check_repository_hygiene.py
python -B -m unittest discover -s tool -p "test_*.py"
node --test tool/test_run_legacy_baseline.mjs tool/test_run_legacy_structure.mjs
powershell -NoProfile -ExecutionPolicy Bypass -File tool/build_windows.ps1 -Configuration release
powershell -NoProfile -ExecutionPolicy Bypass -File tool/measure_windows_extremes.ps1
```

在 Windows 上运行全部桌面测试时，先构建 Release，并在同一 PowerShell 窗口设置测试路径。

```powershell
$env:JINGSHUGE_ENGINE_DLL = Join-Path $PWD 'target/release/jingshuge_engine.dll'
$shots = Join-Path $PWD 'target/ci-shots'
$env:JINGSHUGE_VISUAL_OUTPUT = Join-Path $shots 'workspace.png'
$env:JINGSHUGE_DIAGNOSTIC_VISUAL_OUTPUT = Join-Path $shots 'diagnostic.png'
$env:JINGSHUGE_REVIEW_VISUAL_OUTPUT = Join-Path $shots 'review.png'
$env:JINGSHUGE_DOCS_SHOTS_DIR = Join-Path $shots 'docs'
$env:FLUTTER_ROOT = Split-Path -Parent (Split-Path -Parent (Get-Command flutter).Source)
Push-Location apps/desktop
try {
    flutter analyze
    flutter test
} finally {
    Pop-Location
}
```

## 文档与存储

`check_doc_facts.py` 检查维护文档相对链接、本机路径、版本、接口号和手写测试数。运行 `python -B tool/check_doc_facts.py --update-index` 可按文档标题重建 README 目录，默认只检查。版本日期按北京时间的发布日记录，测试数量以实际命令和 CI 日志为准。大输入基准保留为可复现入口，历史对照工具列在 [工具索引](../tool/README.md)。

`session_save_controller.dart` 合并连续变更，`session_codec.dart` 读取旧版会话并生成 v2 存储格式。历史和方案兼容旧数组，下一次写入采用 `schemaVersion: 2` 与 `entries`。读改写和迁移持有系统文件锁。先保存不可变封面，再原子替换会话引用，最后清理旧封面。

## CI 的检查范围

- `rust` 检查格式、Clippy 和工作区测试。`coverage` 使用 LLVM 统计 Rust 行覆盖率，排除生成的 `frb_generated.rs`，低于 85% 则失败，报告名为 `rust-coverage`。桥接行为另由真实 DLL 测试覆盖。
- `tools` 运行 Python 和 Node 测试，核对版本号、发布链接、Rust 工具链、字体名称、资产路径和文件。隐私扫描覆盖 Git 跟踪文件及未忽略的新文件，仅识别已知语料标记和 Windows 用户目录。提交前仍要人工检查截图、书名和正文。
- `desktop` 运行静态分析及含合成截图的 Flutter 测试；`android` 单独解析移动应用依赖并运行静态分析，共享桥接从桌面应用的生成文件准备。`windows_release` 运行实际 DLL、boko 导出、合成 EPUB 的 14 项验收和 EPUBCheck、便携包校验与 NSIS 安装器生成。安装卸载和阅读器实机验收范围见 [安装器说明](WINDOWS_INSTALLERS.md) 和 [兼容性矩阵](READER_COMPATIBILITY.md)。
- 合成压力测试覆盖密集标题、超长行、大量空行与大文件的结构分析、复核和导出。非零退出、无效 JSON 版本、缺失内存读数或缺失导出文件都会失败。耗时和峰值工作集用于跨次比较，暂不设置依赖机器性能的硬阈值。CI 仅上传 `windows-synthetic-metrics` 汇总，原始合成输入留在被忽略的 `target/`。

本地复现覆盖率时安装 `llvm-tools-preview` 和 `cargo-llvm-cov`，执行与工作流相同的命令。

```powershell
rustup component add llvm-tools-preview
cargo install cargo-llvm-cov --version 0.9.4 --locked
cargo llvm-cov --workspace --locked --ignore-filename-regex 'frb_generated[.]rs$' --fail-under-lines 85 --lcov --output-path target/coverage.lcov
```
