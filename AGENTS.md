# 净书阁 · AI 代理与开发约定

本仓库是 Windows 桌面与 Android 的本地书稿整理工具：导入 TXT / EPUB / DOCX，分章分卷、复核清理建议、补书目封面与排版，导出 EPUB 3、AZW3、KFX（Windows 桌面与命令行另支持 UTF-8 TXT）。命令行、桌面端与 Android 共用 `crates/engine`。

当前正式版本以 `version.json`（Windows 桌面、CLI 与引擎）和 `android-version.json`（Android）为准，两者指向同一个合并 Release；当前为 Windows / CLI / 引擎 **2.7.1**、Android **1.7.5+18**（标签 `v2.7.1`）。

## 先看哪里

- 命令行用法与导出计划 JSON：`docs/CLI.md`（`schema_version: 1`，未知字段会被拒绝；`--rules-file` 既可读逐行文本，也可读 JSON 规则包）
- 给 AI 助手的调用流程与错误对策：`docs/AI_GUIDE.md`
- 分章、清理与章号体检的实现边界：`crates/engine/ENGINE_RULE_COVERAGE.md`、`docs/ARCHITECTURE.md`、`docs/CLEANUP_RULES.md`
- 电子书富内容导入与已知限制：`docs/EBOOK_FORMATS.md`
- 阅读器兼容与「目标阅读器」预设：`docs/READER_COMPATIBILITY.md`
- 构建、打包与签名：`docs/WINDOWS_INSTALLERS.md`、`apps/android/docs/DISTRIBUTION.md`
- 架构与维护约定：`docs/ARCHITECTURE.md`、`docs/MAINTAINABILITY.md`

## 代码结构与共享组件

- `crates/engine`：共享 Rust 引擎（解析、清理、结构保护、EPUB/DOCX 富内容、EPUB 3 打包、boko AZW3/KFX 转换、flutter_rust_bridge 桥接 API）。
- `crates/cli`：直接链接同一引擎的命令行程序。`crates/cli/Cargo.toml` 中 bin 名为 `jingshuge`，因此 `cargo build --release -p jingshuge-cli` 产出的是 CLI `target/release/jingshuge.exe`；打包脚本会把它复制为 `jingshuge-cli.exe` 分发。
- `apps/desktop`：Flutter Windows 桌面端。详细模式六步（选择文件、章节分卷、清理正文、书籍信息、排版、导出）；设置抽屉四组页签复用加长滑块。
- `apps/android`：Flutter Android 应用（包名 `com.jingshuge.app`，API 24+，发行包仅 `arm64-v8a`）。详细模式五步（文件、清理、书籍、排版、导出），可接收系统分享单本 TXT/EPUB/DOCX。
- `packages/cover_art`：封面绘制与双端共享界面组件：
  - `mode_switch_slider.dart`：`ModeSwitchSlider`（顶栏快速/详细双档滑块）与 `ModeSwitchSlider.tabs`（桌面设置四页签滑块）。文字随滑钮 stadium 路径裁切变色，外层用 `GestureDetector`，不要加回 InkWell 灰膜。
  - `appearance_mode_picker.dart`：`AppearanceModePicker`（浅色 / 深色 / 跟随系统三张小书页预览卡，「跟随系统」为左浅右深分割加半明半暗圆标，顺序默认浅色、深色、跟随系统）。桌面设置抽屉与安卓设置页「界面主题」共用此组件，持久化键不变。
  - `theme_crossfade.dart`：`ThemeCrossfade`（整屏快照交叉淡化）。双端 `MaterialApp` 必须保持 `themeAnimationDuration: Duration.zero` 并在最外层包 `ThemeCrossfade`（`material_ui` 的主题 lerp 会对输入框装饰硬切、插画按 brightness 跳变）。
  - `book_arrival.dart`：`BookArrival` 墨迹导入动画，快速与详细模式导入均播放；空导入页隐藏工作栏 / 底部 Dock，动画结束或跳过后再浮现。
  - `workflow_module.dart`：`WorkflowModule` 圆角模块卡（图标 + 加粗标题 + 可选状态胶囊融入框内），双端书目/封面/排版等模块共用，安卓入口文件仅 re-export。
  - `review_batch_actions.dart` / `review_action_style.dart`：双端批量范围入口和主题动作反馈。全书/本类批量跨全部分页，复用共享 `cleanupCandidates` 保留明确保留和手工修订；仅本章范围明确、可撤销。桌面替换框按需展开并保护草稿。
  - `review_issue_navigation.dart`：双端共用上/下一个问题，主题动作反馈与首尾禁用；Android 放卡片底部，桌面原文阅读交滚轮，导航不隐式改变清理决定。
  - `review_category_badge.dart`：类别按钮内的主题色状态标签；完成/保留/混合处理/待确认语义由共享清理包提供，未读完分页不得误标完成。完成自动折叠，允许用户重开复查与撤销。
  - `choice_controls.dart` / `outline_folding.dart`：双端高对比实心单选按钮与展开式选择器；多卷与长目录头尾 20 折叠。
- `packages/reader_profile`：8 个目标阅读器预设（通用、微信读书、掌阅、QQ阅读、多看阅读、咪咕阅读、Readest、Kobo），界面端为完整快照（含段落模式、合段、目录页、字号/行距/边距/缩进与 CSS），重复点击当前预设恢复推荐值；通用固定收敛为基础设置（目录页在桌面沿用用户偏好）。CLI 对应实现在 `crates/cli/src/commands/reader.rs`，修改时保持两端各自约定的映射一致。
- `packages/cleanup_review`：纯 Dart、无 Flutter UI 依赖的双端清理复核领域逻辑，集中建议类别归并、队列筛选、原稿行号、决定状态、批量决定和进度统计。桌面与 Android 可保留不同布局，但不得各自复制类别或决定语义；更新此包时运行包内 `dart test` 及双端完整测试。详细模式默认采纳广告、网址与站点、重复水印、分隔线和乱码异常（仍受引擎结构保护），章尾提示、自定义规则和未知类别需明确采纳或保留；导出前核对全部分页，手工保留通过导出 keepLines 撤回；新增功能必须同时验证队列与真实导出结果。

桌面类别展开列表与计数必须同为全书范围，跨组定位不能丢展开或未保存草稿。导入预读使用共享 `packages/cleanup_review/lib/review_page_cache.dart`：缓存作用域为书稿和规则，前后台同页请求合并；失败页可重试、换书释放，不能绕过原生导出指纹校验。正文缓存必须有界，不将整书正文保存在界面状态中。

共享目录 `CollapsibleOutline` 必须按真实卷边界分组，多卷即使全为空名也显示第N卷；不要再以是否有卷名决定平铺。占位卷名仅显示，不写回原稿或导出计划；单卷沿用头尾折叠。

桌面关于入口仅在设置内，弹层复用原内容，关闭回设置；不要重新加回主导航。Android 同样从设置进入。

## 找到可执行文件

- 安装版 GUI：`%LOCALAPPDATA%\Programs\jingshuge\jingshuge.exe`；安装版 CLI：`%LOCALAPPDATA%\Programs\jingshuge\jingshuge-cli.exe`。安装时自动运行 `ai-setup`：在专用 shim 目录 `%LOCALAPPDATA%\JingShuGe\cli` 生成 `jingshuge-cli.cmd`、`jsg.cmd`、`txt2epub.cmd`（完整路径调用原 exe），把该 shim 目录加入用户 PATH、注册 `App Paths`，并清理旧版留在 PATH 中的安装根目录；卸载时自动撤回。免安装版可手动运行 `jingshuge-cli.exe ai-setup`（`--remove` 撤回）；免安装包根目录另附便携别名 `txt2epub.cmd`（不自动改 PATH）。
- 免安装包：解压目录下 GUI 为 `jingshuge.exe`，CLI 为 `jingshuge-cli.exe`（GUI 与 CLI 同名区分见上节）。
- 源码运行 CLI：仓库根目录 `cargo run -q -p jingshuge-cli -- --help`，或 `cargo build --release -p jingshuge-cli` 后运行 `target/release/jingshuge.exe`（此路径在源码构建下是 CLI，不是 GUI）。

## 常用 CLI 命令

```powershell
jingshuge-cli.exe --help
jingshuge-cli.exe capabilities --json
jingshuge-cli.exe inspect --json "书稿.txt"
jingshuge-cli.exe review --json --text "书稿.txt"
jingshuge-cli.exe export --json --plan plan.json --out "成品.epub" "书稿.txt"
jingshuge-cli.exe export --apply-all --out-dir out --format epub "书稿.txt"
```

- `--json` 输出 UTF-8 单行紧凑 JSON；`--json-ascii` 隐含 `--json` 并把非 ASCII 转义为 `\uXXXX`（纯 ASCII 输出，规避 Windows PowerShell 5.1 默认 GBK 解码把中文 JSON 管道给 `ConvertFrom-Json` 出错的问题）；退出码 `0` 成功、`1` 业务或文件失败、`2` 参数错误、`130` 取消。
- 长参数列表或转义复杂时可写 UTF-8 JSON 字符串数组文件（含子命令名，如 `["inspect","--json","书稿.txt"]`），用 `--args-file 参数.json` 原地展开（上限 4 MiB、不嵌套，相对路径按当前工作目录解析）。`capabilities --json` 还提供标准 Draft 2020-12 JSON Schema `plan_json_schema` 与 `rules_pack_json_schema`。
- 批量导出可加 `--state-file` 与 `--resume`，详见 `docs/CLI.md` 的「批次状态与恢复」。
- 中文路径可直接使用；在 PowerShell 中给路径加引号。`tool/batch_export.py` 只在源码仓库提供，不随发行包分发。

## 目标阅读器预设

导出计划的 `layout.reader_profile` 可选 `generic`、`wechat`、`zhangyue`、`qqreader`、`duokan`、`migu`、`readest`、`kobo`。GUI 中每个预设都是完整快照（段落样式、合并软换行、目录页、字号间距与预设 CSS 一起写入），重复点击会恢复推荐值，切回 `generic` 也收敛到固定基准；CLI 的 `generic` 保留计划中的显式排版字段，非 `generic` 时覆盖 `reader_layout`、`merge_lines`、`toc_page` 并把推荐 CSS 追加在自定义 CSS 之前。双端界面与 CLI 的非通用预设推荐值保持一致，首行缩进原则是「阅读器接管的不管、不接管（默认不给首行缩进）的由预设给」：微信读书（由自身「首行缩进 / 首行顶格」开关接管内联缩进）、掌阅、多看、咪咕与 Readest（默认自带 2 字缩进）均为 `no-indent` + `body{margin:0;padding:0}`（不写书内缩进、不压缩段间距）；QQ阅读（实测默认顶格不加缩进）与 Kobo 用 `standard` 写两个全角空格缩进（不依赖内联 CSS，不被样式清洗剥掉），CSS 分别为 `body{margin:0;padding:0}` 与 `body{font-size:inherit;line-height:inherit;margin:0;padding:0}`（Kobo 中和桌面显式字号/行高）。双端快速与详细界面共用 `packages/cover_art/lib/reader_profile_picker.dart` 的 `ReaderProfilePicker`（自适应 4 列网格）；手动微调后显示「已微调 · 再点恢复」（预设 CSS 仍随所选阅读器叠加），再点一次恢复完整快照；桌面会话恢复须保留 0 边距与 `indent-css`（`readerLayoutModes` 在预设包统一维护）。

## 常用测试与门禁（仓库根目录）

```powershell
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked --offline -- -D warnings
cargo test --workspace --locked --offline
cargo build --release --locked -p jingshuge-engine -p jingshuge-cli
python -B -m unittest discover -s tool -p "test_*.py"
node --test tool/test_run_legacy_baseline.mjs tool/test_run_legacy_structure.mjs
python -B tool/check_consistency.py
python -B tool/check_doc_facts.py
python -B tool/check_repository_hygiene.py
```

- 桌面：设环境变量 `JINGSHUGE_ENGINE_DLL` 指向刚编出的 `target/release/jingshuge_engine.dll`，在 `apps/desktop` 跑 `flutter analyze --no-pub` 与 `flutter test --no-pub`（不设 DLL 时部分 FFI 测试会按设计跳过）。中文路径下若 MSBuild 报路径乱码，用 `robocopy` 复制到纯 ASCII 临时目录构建（保持 `apps/desktop` 与 `packages/...` 相对层级），打包细节见 `docs/WINDOWS_INSTALLERS.md`。
- Android：先运行 `tool/build_android_engine.ps1 -ApiLevel 24 -Offline` 与 `apps/android/tool/sync_shared_engine.ps1 -SharedRepo <仓库绝对路径> -ApiLevel 24`，再在 `apps/android` 跑 `flutter pub get` / `flutter analyze --no-pub` / `flutter test --no-pub`。Release APK 需在纯 ASCII 路径构建（AOT 快照器在中文路径读取 `app.dill` 会报编码错误），并用 `tool/verify_apk.py` 核对固定证书指纹、版本号与 `versionCode`。
- 改桥接签名后运行 `tool/generate_bridge.ps1` 重新生成绑定。

## 约束

- 只用合成样书和示例路径；不要把真实书名、作者、正文、语料路径或本机私有配置写进测试、报告或提交。
- 推送到 GitHub 的内容（代码、注释、文档、提交说明、发布说明）只用用户可见名称：不写内部需求或审查编号、本机用户目录绝对路径、本机私有目录名，以及门禁禁止的词组（可用占位路径如 `/path/to/...` 举例）。
- 导出默认不覆盖已有文件（`persist_noclobber`）；不要建议绕过该保护。
- `apps/*/lib/src/rust/` 与 `apps/android/android/app/src/main/jniLibs/` 是同步产物，不要手改；改引擎后按上述同步脚本重新生成。
- `tool/package_windows.ps1` 等 `.ps1` 文件必须保持 UTF-8 BOM；改根 `README.md` 或 `docs/*.md` 一级标题后运行 `python -B tool/check_doc_facts.py --update-index` 更新文档索引。
- 提交、推送、打 tag、创建或修改 Release 前须获得用户当次明确授权；禁止 force-push、改写已发布 tag 或删除历史附件。
