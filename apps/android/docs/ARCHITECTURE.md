# 安卓端框架分层与扩展约定

Android 是与桌面应用并列的独立 Flutter 应用，和桌面端共享同一 Git 仓库中的 Rust 引擎及生成绑定。

## 依赖方向

```text
features/  ──▶  core/engine/  ──▶  core/platform/
   │                │                    │
   ▼                ▼                    ▼
 widgets/      EngineGateway        AppPlatform
               RustEngineGateway    AndroidPlatform
                    │
                    ▼
        lib/src/rust/（主仓库同步的生成绑定）
```

- `features/` 只能依赖 `core/` 中暴露的接口与模型，不直接导入 `lib/src/rust/`。
- `core/engine/` 封装生成绑定并把异常映射为 `EngineFailure`，页面只展示安全提示。
- `packages/reader_profile`（纯 Dart）与桌面端共用 `ReaderProfile` 预设；`BookLayoutInput.readerProfile` 只存标识，导出时由网关把该预设的 CSS 传给引擎，安卓端不保存自由文本 CSS。
- `core/platform/` 是唯一的平台差异边界：引擎库位置（`libjingshuge_engine.so`）与可写数据目录（`path_provider`）。
- `lib/src/rust/` 是生成代码，被 `.gitignore` 忽略；由 `tool/sync_shared_engine.ps1` 从桌面应用同步，禁止手改。

## 新增一个功能页面的步骤

1. 在 `lib/features/<功能>/` 新建 `*_controller.dart`，通过构造函数接收 `AppPlatform`、`EngineGateway` 或其他宿主服务；状态用 `ChangeNotifier`，异步结果要处理页面已销毁的情况。
2. 新建 `*_page.dart` 只负责布局；通用组件放 `widgets/`，单项组件控制在约 150 行内，页面文件控制在约 300 行内。
3. 需要新的引擎能力时，在仓库根目录的 `crates/engine` 增加 API 并重新生成绑定，再由同步脚本更新 `lib/src/rust/`；不要把 Rust 逻辑复制到 Flutter 应用。
4. 需要新的系统能力（如 SAF 保存）时，先抽象成 `core/files/` 下的接口，再提供真实实现，测试中用内存替身。

## 测试约定

- `test/home_controller_test.dart`：用 `FakePlatform` / `FakeEngine` 测试控制器状态流转与错误文案。
- `test/home_page_test.dart`：通过向 `HomePage` 注入假引擎与假选择器验证界面：五步横向切换、悬浮 Dock 胶囊随页面滑动、滑页时玻璃块抬起并在落位后沉回、长按抬起玻璃块、按住拖动跟手并落到最近步骤、落位途中滑页后胶囊与页面保持同步、常用模块就地编辑与复核、完整目录入口、未导入时直接选择书稿、排版控件无需展开、导出摘要、设置页检查更新（检查中、新版本、已是最新、失败与打开下载页）、每周自动检查开关与关于致谢页（仓库链接、Android 端组件与应用内开源许可）等，不依赖原生库；页面测试不读写真实文件。
- `test/update_check_test.dart`：验证版本解析与比较、响应体上限、镜像重试与总超时预算，并校验仓库根目录 `android-version.json` 与 `kAndroidAppVersion` 一致、其 `url` 与桌面端 `version.json` 相同（同一个合并 Release）。
- `test/jingshuge_app_test.dart`：验证启动时每周自动检查更新会记录检查时间并提示新版本，七天内不重复查询，关闭自动检查后不发起请求。
- `test/app_settings_test.dart`：主题与更新检查设置（`autoCheckUpdates`、`lastUpdateCheckAt`）的读写、旧版 `settings.json` 兼容与异常值回落。
- `test/book_library_test.dart`：在系统临时目录验证私有副本的写入、命名与越界文件名拒绝。
- `test/session_store_test.dart`：验证会话快照往返、封面清理、损坏文件隔离与清除。
- `test/session_controller_test.dart`：验证导入后保存、下次启动恢复、副本缺失或指纹变化时安全丢弃。
- `test/platform_test.dart`：校验平台配置与格式化辅助函数。
- 运行：`flutter analyze --no-pub` 与 `flutter test --no-pub`。

## 引擎同步与原生库

`tool/sync_shared_engine.ps1` 做两件事：

1. 复制 `apps/desktop/lib/src/rust/*.dart` 到 `apps/android/lib/src/rust/`，保证桥接代码和 Rust 侧版本一致。
2. 读取仓库根目录 `target/android-engine/api24/verification.json`，按记录的 SHA-256 校验 `arm64-v8a` 与 `x86_64` 的 `libjingshuge_engine.so`，再复制到 `apps/android/android/app/src/main/jniLibs/<abi>/`。

二进制库与生成绑定都不进入 Git；新环境先从仓库根目录运行 `powershell -File apps/android/tool/sync_shared_engine.ps1`，再执行分析、测试或构建。

## 当前限制

- 已支持 TXT / EPUB / DOCX 导入、章节预览、清理建议逐条采纳；书名、作者与书目信息（`BookMetadataInput`）、排版（`BookLayoutInput`）、封面（本地图片或共享模板包生成）、按行号的改行/接句（`ManualRevision`）都会经 `ExportOptions` 组装成 `ExportRequest`，由 `EngineGateway.exportEpub` 映射为共享 `DesktopPlan` 与 `manualEdits` / `joins`。
- 封面模板位于 `packages/cover_art`，桌面端与安卓端共用同一份绘制代码；包内引用桌面字体族名，安卓未打包字体时回落到系统默认字体。
- 首页由四个控制器分工：`HomeController` 负责引擎、解析、私有副本、复核与导出；`ManualRevisionController` 负责按行读取、校验与修订清单；`CoverController` 负责图片来源、模板选择与生成；`SessionController` 负责恢复与自动保存。任一控制器变更都会通过 `Listenable.merge` 刷新页面。
- 首页界面由 `home_page.dart` 组织。`widgets/workflow_dock.dart` 负责组合交互区域；`WorkflowDockMotion`（`widgets/workflow_dock_motion.dart`）集中处理点按、长按拖动、PageView 滑动同步、落位与弹簧状态，并在固定 4 ms 步长中推进动画，静止后停止 Ticker。`widgets/workflow_dock_presentation.dart` 负责底板、玻璃块绘制和入口展示。Dock 的页面切换、长按拖动、滑页跟随与中途接管回归由 `test/home_page_test.dart` 验证。
- 工作流模块把常用操作留在五步主页内：书名与作者、完整书目信息、封面图片或模板、清理建议快速复核、手工修订和排版均可直接操作；完整卷章目录和全量清理建议作为长内容页面单独打开。没有折叠卡片，也不需要先进入功能页才能编辑常见字段。
- 手工修订的行号从 1 开始，重叠规则（同一行只能一条、接句不能与上下行改动冲突）在 `ManualRevisionStore` 内校验，最终仍由引擎复核。
- 导出支持 EPUB、AZW3 与 KFX，TXT 仅为输入格式。富内容保留完全由共享 Rust 引擎决定，界面不自行过滤图片或样式：EPUB 输入默认保留封面、原目录、插图与富样式，DOCX 输入默认保留支持的插图原位、直接富样式、表格、脚注与书签链接（不继承封面，封面由 `CoverController` 选择），含插图锚点行在手工修订与导出修订中同样受引擎保护。AZW3/KFX 由编入共享引擎的 boko 0.6.0 直接转换，与桌面端走同一条调用路径，不额外分发转换程序。字体嵌入、自由编辑的自定义 CSS 与 TXT 导出尚未接入；目标阅读器预设见下节。
- 隐私与许可：清单关闭系统自动备份与设备迁移（`allowBackup=false`、`fullBackupContent=false`、`dataExtractionRules` 排除全部私有数据）；APK 在 `assets/licenses/` 内置 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md` 与 `ANDROID_NOTICES.md`，关于页通过 `DefaultAssetBundle` 离线读取并展示。
- 本地存储（会话、书稿副本、设置）的覆盖写直接 `rename` 替换目标文件，不再先删除旧文件。
- APK 自 1.2.0 起只打包 `arm64-v8a`：构建脚本固定 `--target-platform android-arm64`，并用 `packaging.jniLibs.excludes` 去掉依赖 AAR 残留的 32 位与 `x86` / `x86_64` 库（共享引擎仍构建并校验两种 ABI，便于以后单独出模拟器包）；APK 体积由约 45 MB 降到约 21 MB。
- 导出文件通过 Android `ACTION_CREATE_DOCUMENT` 保存，按格式传 MIME（EPUB `application/epub+zip`、AZW3 `application/vnd.amazon.ebook`、KFX `application/x-kfx`），并经 `ACTION_VIEW` 交给用户选择的应用打开；`AndroidManifest.xml` 的 `<queries>` 声明这三个 MIME 的 `VIEW` 可见性，保证 Android 11+ 下 `queryIntentActivities` 能查到外部阅读器，不开启导出后误报无可用应用。
- 设置页（`settings_page.dart`）在主题与运行状态之外提供“版本与更新”（当前版本、手动检查更新、每周自动检查开关、新版本说明与下载入口）和“关于与致谢”入口；关于页（`about_page.dart`）展示版本、版权、GPL-3.0-or-later 授权、项目仓库 / NOTICE / 隐私说明 / 问题反馈链接、应用内开源许可，以及 Android 端实际使用的开源组件（Flutter / Dart SDK、material_ui / cupertino_ui、flutter_rust_bridge、file_selector、path_provider、boko 0.6.0、Rust 引擎依赖与液态玻璃底栏参考实现），说明内置圆体与楷体仅用于界面与题字，不列桌面端独有的宋体/黑体/仿宋与 VC++ 运行库。外部链接经 `AppPlatform.openUrl` 交给 `MainActivity`，只允许 http / https。
- 检查更新位于 `core/update/update_check.dart`，规则与桌面端 `apps/desktop/lib/workspace/update_check.dart` 一致（同一套版本解析、比较、64 KiB 响应上限、3 秒总超时与双镜像），但读取仓库根目录的 `android-version.json`（桌面端为 `version.json`）；`kAndroidAppVersion`、`pubspec.yaml` 与 `android-version.json` 由 `tool/check_consistency.py` 校验。正式版只声明 `INTERNET` 权限用于该功能，只查询版本号，不自动下载或安装；检查记录与自动检查开关保存在 `settings.json`。

## 长期私有副本与会话恢复

数据布局（均在应用私有 files 目录下）：

```text
<files>/library/<指纹>.<扩展名>   导入书稿的长期副本
<files>/session/session.json     会话快照
<files>/session/cover.png        会话封面（无封面时删除）
<files>/exports/                 导出中间文件，交付后立即删除
```

- 导入时 `HomeController` 先经引擎解析，再由 `BookLibrary` 把原稿复制成 `<指纹>.<扩展名>`，之后复核与导出都指向该副本，系统清理缓存不影响编辑。复制失败或私有目录不可用时保留原路径并提示“本次会话不会自动恢复”。
- `SessionSnapshot` 只存读者可感知的状态：书稿指纹与副本文件名、原文件名、书名、作者、书目、排版、封面模板、已采纳行号与手工修订；封面 PNG 单独存放，避免把十几 MB 的 base64 塞进 JSON。
- `SessionStore` 先写 `.tmp` 再重命名，保证写入中断时仍是上一份完整记录；解不开的 `session.json` 改名成 `.bad-<时间戳>` 备份并删掉旧封面，启动流程不会因此失败。
- `SessionController.restore` 依次校验：私有副本存在 → 引擎重新解析 → 指纹与记录一致。任一校验失败即清除记录并给出说明；成功后把书稿、已采纳行、手工修订与封面写回各控制器，书名、作者、书目与排版通过 `RestoredDraft` 由页面回填（`LayoutCard` / `BookMetadataCard` 用 `initial` 参数重建）。
- 会话只在覆盖安装新版本后首次启动时恢复：快照里的应用版本与当前版本一致即视为正常重开，清除记录并从首页开始；导出成功后同样清空工位与会话。
- 自动保存由页面在导入完成、控件变化和文字输入时调度，400 ms 合并后串行写入；`restoring` 期间忽略保存，避免用空状态覆盖旧会话。

## 自定义 CSS 与目标阅读器预设

桌面端在排版页提供一个最多 64 KiB 的 CSS 文本框，内容原样追加到 EPUB 样式表。引擎会拒绝 `@import`、外部 `url()`、控制字符和超长内容，因此功能上可以直接复用到安卓，但手机端的实际可用性偏低：

- 输入成本：一段可用的排版 CSS 通常几十到几百行，手机软键盘缺少 `{}`、`:`、`;` 的快捷输入，长文本编辑和查找替换都很吃力。
- 预览缺失：安卓端目前没有导出前预览，写错选择器只能导出后在阅读器里翻看，试错成本远高于桌面端。
- 屏幕与层级：排版页已是完整的长表单，再放多行编辑框会挤压字号、行高这些高频控件，滚动负担明显增加。
- 复用价值有限：目标读者多数只需字号、行高、缩进、段落模式，这些已有滑杆与开关；需要深度定制 CSS 的用户更可能在桌面端完成。

结论：安卓端不提供通用 CSS 编辑框，改为提供“目标阅读器”预设（通用 / 微信读书 / 掌阅 / QQ阅读 / 多看阅读 / 咪咕阅读 / Readest / Kobo，定义在 `packages/reader_profile`）。选中即把推荐值写入 `BookLayoutInput` 的段落模式、目录页、合并换行，并由 `RustEngineGateway` 把该预设的 CSS 传给 `LayoutPlan.customCss`；首行缩进按「阅读器接管的不管、不接管则预设给」分配：微信读书由自身「首行缩进 / 首行顶格」开关接管（实测会覆盖书内内联 `text-indent`），掌阅、多看、咪咕阅读与 Readest 默认自带首行缩进，这五家用“不缩进”（`no-indent`）不写书内缩进；QQ阅读默认不加首行缩进，与无缩进设置的 Kobo 一样用“标准段落”在正文写两个全角空格缩进（不新增内联样式、不被 CSS 清洗剥掉）。之后仍可继续手调。预设 CSS 只清空页边距（`body{margin:0;padding:0}`；Kobo 另加 `font-size:inherit;line-height:inherit` 中和桌面快照的显式字号与行高），段距与首行缩进交给阅读器或文本全角空格，让手机阅读器用自己左右对称的页边距排版，修正导出后“左窄右宽”的问题。预设标识随会话保存与升级恢复；自由文本 CSS 仍只在桌面端提供。
