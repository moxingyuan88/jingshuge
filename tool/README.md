# tool 脚本索引

## 发布与打包（必需）

- `build_windows.ps1`：编译 Rust workspace 与 Flutter Windows Release，复制引擎 DLL / boko 并运行真实桥接冒烟测试。
- `package_windows.ps1`：只生成图形界面与命令行合并版免安装包，校验 boko 固定文件与哈希、收集依赖许可并写入许可文件、`开始阅读.md` 与随包的 `docs/CLI.md`、`docs/AI_GUIDE.md`、`docs/CLEANUP_RULES.md`、`docs/EBOOK_FORMATS.md`。
- `package_nsis.py`：从已校验的便携目录生成 NSIS 单文件安装器与同名 `.json` 报告。
- `package_installers.py` / `verify_installers.py`：历史 WiX/MSI 预览链路，当前 2.0.x 发布不使用；保留供回归/存档参考。
- `verify_portable.py`：只读校验便携 ZIP/目录、清单、哈希、必需文件、许可文本及字体二进制 `name`/CFF 名称表中的中性新名。
- `verify_release.py`：发布后只读核对合并 Release 的附件名、中文显示名、安装清单、合并的 `SHA256SUMS.txt` 与发布说明；按仓库 `android-version.json` 一并核对 Android APK 附件（Windows 与 Android 同页发布）。
- `check_repository_hygiene.py`：扫描受 Git 跟踪及未忽略的新文件中的已知语料标识和 Windows 用户目录，作为 CI 文档隐私门禁。

## 构建与测试

- `check_consistency.py` 检查版本、发布链接、Rust 工具链、API 版本断言、README 许可章节、CHANGELOG 及五款字体声明与实物；`check_doc_facts.py` 同时拦截发布位置过期描述与已废弃的打包参数，见 [维护指南](../docs/MAINTAINABILITY.md)。
- `generate_bridge.ps1`：按 `flutter_rust_bridge` 2.13.0 重新生成 Rust/Dart 桥接代码并格式化。
- `collect_rust_notices.py`：按 Cargo 元数据收集 Rust 依赖许可文本与索引。
- `build_windows.ps1`、`build_android_engine.ps1`、`test_android_engine.ps1`：桌面/Android 引擎构建与探测。
- `test_*.py`：Python 打包/校验/回归脚本单元测试（`python -B -m unittest discover -s tool -p 'test_*.py'`）。
- `measure_windows_extremes.ps1`：使用合成大输入测量结构分析、复核、导出的耗时和峰值工作集，输出只写入被忽略的 `target/`。
- `test_run_legacy_baseline.mjs`、`test_run_legacy_structure.mjs`：Node 旧版对照工具测试（`node --test ...`）。

## 回归、对照与研究脚本

- `check_external_text.py`、`verify_book_roundtrip.py`、`compare_txt_structure.py`、`run_txt_diagnostics.py`、`run_local_holdout.py`、`run_legacy_baseline.mjs`、`run_legacy_structure.mjs`：本地合成/外部语料对照，输入与报告应放在 Git 忽略目录，不得提交真实语料。
- `check_heading_suggestions.py`、`build_local_baseline.py`、`build_manual_review_register.py`、`review_catalog_gaps.py`、`measure_windows_books.ps1`：标题复核、基线/评审清单与性能测量等研究/一次性工具。
- `android_engine_probe.c`：Android 引擎探测辅助源码。

## 本地整理与回归

- `batch_export.py` 按书并行、重试与断点续跑。`manuscript.py` 做本机目录对照、简繁转换和圈码章末注。参数见 [CLI](../docs/CLI.md)。
- `reader_samples.py` 生成合成样书和验收记录。`epub_mobile_preview.py` 生成静态窄屏文字预览。
- `check_doc_facts.py` 检查维护文档。`verify_signature.ps1` 校验或签署暂存的 Windows 文件。
- `measure_windows_books.ps1` 保留为本地 UTF-8 / GB18030 多容量基准，`measure_windows_extremes.ps1` 作为 CI 极端输入基准。两者仍可复用，未移入历史归档。
