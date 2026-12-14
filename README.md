# 净书阁 V2

净书阁的 Flutter + Rust 重构项目。旧版源码保留在原交接目录，另有完整 Git bundle 备份。当前在独立仓库的 `v2-rewrite` 分支开发，没有修改 GitHub main，也没有上传书籍语料。

## 当前阶段

已建立 Windows 古典纸墨风工作台、共享 Rust 引擎和独立 CLI。GUI 一次选择或拖入一本 TXT，显示本机只读诊断，包括编码、字符与行数、严格候选、宽松补充候选及最多 200 条预览。含空字符的书稿会显示警告，原文保持不变。

CLI 支持多文件 TXT 候选诊断、JSON 和退出码。最终章节切分、分卷、清理、EPUB/DOCX 解析与导出仍在迁移。当前阶段预览尚不能替代旧版完整流程。

最终计划提供 Windows 安装版与免安装版，各自含 CLI 或不含 CLI。Android 在桌面稳定后进入实施阶段，当前 Rust 核心保持平台独立。

## 代码结构

- `crates/engine` 提供解码、候选规则、诊断和 Flutter 桥接 API。
- `crates/cli` 直接依赖同一 Rust 核心。
- `apps/desktop` 提供 Flutter 桌面界面，通过 flutter_rust_bridge 调用 Rust。
- `tool` 提供构建、绑定生成、打包与本地回归工具。
- 真实语料、配置和本地报告均不进入仓库。

## 命令行诊断

```powershell
cargo run --package jingshuge-cli -- --version
cargo run --release --package jingshuge-cli -- inspect --json --preview 0 "书稿一.txt" "书稿二.txt"
```

默认预览数量为 0，可用 `--preview N` 开启标题预览，上限 2000。`--` 后全部参数作为路径。全部成功返回 0，至少一个文件或输出失败返回 1，参数错误返回 2。失败文件不影响后续文件的诊断。

诊断暂设 256 MiB 单文件资源保护限额。支持严格 UTF-8、带 BOM 的 UTF-8/UTF-16 和 GB18030 回退。字节序列合法不能保证语义上没有乱码，界面会显示本次采用的编码。NUL 被保留并计数。

## Windows 构建

本机已验证 Flutter 3.50.3、Dart 3.14.3、Rust 1.100.1、MSVC 和 Windows SDK。绑定生成器及 Dart/Rust 桥接依赖固定为 2.13.0。

```powershell
cargo test --workspace
Push-Location apps/desktop
flutter analyze
flutter test
Pop-Location
./tool/build_windows.ps1 -Configuration release -FlutterExecutable "D:\DevTools\flutter\bin\flutter.bat"
cargo build --release --package jingshuge-cli
./tool/package_windows.ps1
```

构建脚本自动选择 Z 至 P 之间的可用临时 ASCII 盘符，规避 MSBuild 在中文路径下的编码问题。缓存路径变化时自动清理，完成后解除本脚本创建的映射。Debug/Release 均会携带同配置 Rust DLL，并执行真实 Flutter/Rust 冒烟测试。

打包脚本生成两种 alpha 免安装 ZIP，包含 x64 Visual C++ 运行库、许可证和 SHA-256 清单。脚本从锁定的离线 Cargo 元数据收集 Rust 依赖许可，同时附带 `third_party/rust-license-supplements` 的官方许可补充。它们尚未签名，实际窗口交互、其他电脑兼容性和正式安装包仍待验收。

## 重新生成绑定

```powershell
./tool/generate_bridge.ps1 -GeneratorExecutable "D:\DevTools\frb-codegen-2.13.0\bin\flutter_rust_bridge_codegen.exe" -FlutterExecutable "D:\DevTools\flutter\bin\flutter.bat"
```

生成配置位于 `flutter_rust_bridge.yaml`。生成后自动按本项目格式整理 Rust 文件。业务核心与 UI 模型分离，桌面适配层负责显示文案。

项目管理见 `docs/PROJECT_PLAN.md`，架构见 `docs/ARCHITECTURE.md`，语料计划见 `docs/DATASET_PLAN.md`，回归流程见 `docs/REGRESSION_GUIDE.md`，第一阶段实测见 `docs/PHASE_1_REPORT.md`。
