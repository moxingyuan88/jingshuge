# 净书阁 V2

**去芜存菁，净字成书**

净书阁的 Flutter + Rust 重构项目。旧版源码保留在原交接目录，另有完整 Git bundle 备份。当前在独立仓库的 `v2-rewrite` 分支开发，没有修改 GitHub main，也没有上传书籍语料。

## 当前阶段

当前为 **2.0.0-alpha.3 清理与导出预览**。单本工作台和列表固定分页，鼠标滚轮和拖动不会滚动页面。点击上下页、页码或搜索结果定位。Windows 桌面可选择或拖入一本 TXT、EPUB 或 DOCX，Rust 只在本机解析。默认显示卷章目录、章号、原文行号和部分处理统计，支持切卷、跨卷搜索章名或章号、从结果定位原卷。目录预览最多 512 卷、合计 10,000 章，截断时会提示。可切换到候选诊断，查看编码、字符与行数、严格和宽松补充候选、最多 200 条预览及空字符警告。

100 本对照集中，408 卷和 91,314 章的起点、命名、卷内章数及章号均与旧版对齐。两版均有 1 本未分出章节。独立比对官方目录时，705 个可唯一定位的标题行没有对应章首，仍待复核。计数和旧版兼容性不能代替准确率验收。详见 [M1 实测记录](docs/M1_STRUCTURE_REPORT.md)。

打开“清理与导出”可按行比较原文与建议，修改替换文字或保留原文。每组最多 128 条，支持跨组选择。白名单关键词保护整行。选择和保护词仅在当前复核窗口有效。默认保留原文，另存时复查内容指纹，只应用已采纳的修订，拒绝覆盖已有目标。

可另存为 UTF-8 TXT 或带卷章导航的 EPUB 3。三种输入共享文本流程。外部 EPUB 和 DOCX 按纯文本处理，暂不保留原版式、插图和独立脚注。含 XML 禁止字符的文本不能直接导出 EPUB，仍可使用 TXT。详见[本轮记录](docs/M1_WORKFLOW_REPORT.md)、[清理规则](docs/CLEANUP_RULES.md)、[电子书格式](docs/EBOOK_FORMATS.md)和[目录差异](docs/CATALOG_REVIEW.md)。

已生成 Windows 安装版与免安装版的四种阶段预览，各自含 CLI 或不含 CLI，见 [Windows 安装说明](docs/WINDOWS_INSTALLERS.md)。Android 工具链已配置，ARM64 和 x86_64 原生库已构建，x86_64 在临时模拟器中验证了加载和桥接符号。Android 应用待桌面稳定后实施，见[环境记录](docs/ANDROID_SETUP.md)。

## 后续实验

[非标准章首复核](docs/HEADING_REVIEW.md)单独提供两类连续分节的只读建议，默认关闭。100 本中有 2 本触发，原先零章书的 96 个可唯一定位的官方标题全部落在建议中。仍需核实章与小节的层级，桌面包和默认解析不变。

## 代码结构

- `crates/engine` 提供解码、候选规则、整本上下文、最终分章分卷、原文范围、清理与修订、电子书读写和 Flutter 桥接 API。
- `crates/cli` 直接依赖同一 Rust 核心。
- `apps/desktop` 提供 Flutter 桌面界面，通过 flutter_rust_bridge 调用 Rust。
- `tool` 提供构建、绑定生成、打包与本地回归工具。
- 真实语料、配置和本地报告均不进入仓库。

## 命令行

批处理参数、指纹和选择采纳示例见[命令行说明](docs/CLI.md)。`review` 默认隐藏原文，`export` 默认不应用清理建议。

```powershell
cargo run --package jingshuge-cli -- --version
cargo run --release --package jingshuge-cli -- review --text "书稿.docx"
cargo run --release --package jingshuge-cli -- export --out "新书.epub" "书稿.txt"
cargo run --release --package jingshuge-cli -- structure --titles "书稿一.txt"
cargo run --release --package jingshuge-cli -- structure --json -- "书稿一.txt" "书稿二.txt"
cargo run --release --package jingshuge-cli -- inspect --json --preview 0 "书稿一.txt" "书稿二.txt"
```

`structure` 输出卷章结构，默认隐藏卷名与章名，可用 `--titles` 开启。JSON 包含全部原文范围，行号从 1 开始，字节偏移从 0 开始，终点均不含在内。偏移对应去除编码 BOM 后的解码文本按 UTF-8 表示的字节。`inspect` 只做候选诊断，默认预览数量为 0，可用 `--preview N` 开启标题预览，上限 2000。两者均输出路径，不输出正文。`--` 后全部参数作为路径。全部成功返回 0，至少一个文件或输出失败返回 1，参数错误返回 2。失败文件不影响后续文件的诊断。

文件入口暂设 256 MiB 单文件资源保护限额，整本结构解析另限 4,194,304 行。支持严格 UTF-8、带 BOM 的 UTF-8/UTF-16 和 GB18030 回退。字节序列合法不能保证语义上没有乱码，界面会显示本次采用的编码。NUL 被保留并计数。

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
./tool/package_windows.ps1 -OutputDirectory "$PWD/target/packages/alpha3-local"
python -B tool/verify_portable.py target/packages/alpha3-local
```

构建脚本自动选择 Z 至 P 之间的可用临时 ASCII 盘符，规避 MSBuild 在中文路径下的编码问题。缓存路径变化时自动清理，完成后解除本脚本创建的映射。Debug/Release 均会携带同配置 Rust DLL，并执行真实 Flutter/Rust 冒烟测试。

打包脚本生成两种 alpha 免安装 ZIP，包含 x64 Visual C++ 运行库、许可证和 SHA-256 清单。脚本从锁定的离线 Cargo 元数据收集 Rust 依赖许可，同时附带 `third_party/rust-license-supplements` 的官方许可补充。每次打包使用新的输出目录。校验脚本核对两个 ZIP、同目录解包前的文件、依赖许可、运行库与 CLI 差异。本机已实测合成 TXT 导入、切卷、按中文章名和章号检索、定位和候选诊断。当前包未签名，其他电脑兼容性、实际安装卸载、签名和用户最终验收仍待验证。

## 重新生成绑定

```powershell
./tool/generate_bridge.ps1 -GeneratorExecutable "D:\DevTools\frb-codegen-2.13.0\bin\flutter_rust_bridge_codegen.exe" -FlutterExecutable "D:\DevTools\flutter\bin\flutter.bat"
```

生成配置位于 `flutter_rust_bridge.yaml`。生成后自动按本项目格式整理 Rust 文件。业务核心与 UI 模型分离，桌面适配层负责显示文案。

项目管理见 `docs/PROJECT_PLAN.md`，架构见 `docs/ARCHITECTURE.md`，语料计划见 `docs/DATASET_PLAN.md`，回归流程见 `docs/REGRESSION_GUIDE.md`，alpha.1 历史实测见 `docs/PHASE_1_REPORT.md`，alpha.2 结构对齐见 `docs/M1_STRUCTURE_REPORT.md`，本轮见 `docs/M1_WORKFLOW_REPORT.md`。
