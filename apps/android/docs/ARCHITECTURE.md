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
- `test/home_page_test.dart`：通过向 `HomePage` 注入假引擎与假选择器验证界面：五步横向切换、悬浮 Dock 胶囊随页面滑动、滑页时玻璃块抬起并在落位后沉回、长按抬起玻璃块、按住拖动跟手并落到最近步骤、落位途中滑页后胶囊与页面保持同步、模块入口直达功能页、未导入时直接选择书稿、排版控件无需展开、导出摘要等，不依赖原生库；页面测试不读写真实文件。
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
- 首页界面由 `home_page.dart` 组织：底部 `WorkflowDock` 切换“文件 / 清理 / 书籍 / 排版 / 导出”五页。底栏按 iOS 26 液态玻璃底栏的交互重做（参考开源实现 `react-native-liquid-tabs` 与 `liquid_glass_easy` 的弹簧参数）：整条底栏用 `GestureDetector` 统一处理点按与横向拖动（不再给每个入口放 `InkWell`）；按下后玻璃块经 40ms 延迟抬起（宽、高各放大 36%），下面图标随重合度放大 20% 并着色；拖动方向与手指一致（手指往哪拖，玻璃块往哪去），以 ω=27、ζ=0.7 的欠阻尼弹簧跟随手指（约 52ms 滞后）；抬起后玻璃块是略扁长的对称胶囊（宽 +32%、高 +24%，抬起弹簧 ζ=0.62 带轻微回弹），拖动时参考 `liquid_glass_easy` 的加速度形变沿运动方向拉长、垂直方向压扁（偏差上限 30%、高度压掉 55% 偏差，离最近一格越远越明显，两端保持圆润，不拉尾巴不倾斜）；停下时由 ω=5、ζ=0.7 的果冻弹簧增高 16%、收窄 9%，松手带速度预测落到最近步骤，接近目标后沉回底栏，越过两端时用更硬的弹簧回弹；全部弹簧在单个 `Ticker` 里按固定 4ms 步长积分，静止即停表。性能上底栏底板与玻璃块各自包 `RepaintBoundary`、整条底栏再包一层与页面隔离；玻璃块用 `CustomPainter` 画渐变、镜面高光、内圈厚度高光和三层半透明胶囊叠出的投影，不用 `MaskFilter.blur`；入口文字字重固定、拖动时只变色，避免每帧重排文字；去掉了每帧重算的 `BackdropFilter`。拖动经过步骤时通过 `onSelect` 让页面弹簧切到对应页，松手落到目标页；用户手指直接滑页时（`userScrollDirection` 非 idle 或 `isScrollingNotifier` 为真）进入跟随态：玻璃块 1:1 跟随 `PageController.page`、抬起并放大所在图标，用每帧页面位移估算速度驱动同样的拉长/压扁，页面滑完停下后沉回底栏并触发果冻回弹，跨过步骤中点有轻微震动反馈；落位途中若被手指滑页接管则取消落位并跟随页面，页面弹簧停稳后精确落到整页像素，避免胶囊与页面错位。每页由 `WorkflowModule`（直接展示内容）与 `ModuleGroup` + `ModuleTile`（可直接点击的模块入口）组成，入口点击进入 `pages/` 下的功能页，不再使用折叠展开卡片；未导入书稿时各页显示 `EmptyBookCard`，可直接点按选择书稿。
- 手工修订的行号从 1 开始，重叠规则（同一行只能一条、接句不能与上下行改动冲突）在 `ManualRevisionStore` 内校验，最终仍由引擎复核。
- 只提供 EPUB 导出。TXT 仅为输入格式，AZW3 / KFX 暂不支持，后续再评估。字体嵌入与自由编辑的自定义 CSS 尚未接入；目标阅读器预设见下节。
- APK 只打包 `arm64-v8a` 与 `x86_64`：构建脚本固定 `--target-platform android-arm64,android-x64`，并用 `packaging.jniLibs.excludes` 去掉依赖 AAR 残留的 32 位库。
- EPUB 通过 Android `ACTION_CREATE_DOCUMENT` 保存，并经 `ACTION_VIEW` 交给用户选择的应用打开。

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
- 自动保存由页面在导入完成、控件变化和文字输入时调度，400 ms 合并后串行写入；`restoring` 期间忽略保存，避免用空状态覆盖旧会话。

## 自定义 CSS 与目标阅读器预设

桌面端在排版页提供一个最多 64 KiB 的 CSS 文本框，内容原样追加到 EPUB 样式表。引擎会拒绝 `@import`、外部 `url()`、控制字符和超长内容，因此功能上可以直接复用到安卓，但手机端的实际可用性偏低：

- 输入成本：一段可用的排版 CSS 通常几十到几百行，手机软键盘缺少 `{}`、`:`、`;` 的快捷输入，长文本编辑和查找替换都很吃力。
- 预览缺失：安卓端目前没有导出前预览，写错选择器只能导出后在阅读器里翻看，试错成本远高于桌面端。
- 屏幕与层级：排版页已是完整的长表单，再放多行编辑框会挤压字号、行高这些高频控件，滚动负担明显增加。
- 复用价值有限：目标读者多数只需字号、行高、缩进、段落模式，这些已有滑杆与开关；需要深度定制 CSS 的用户更可能在桌面端完成。

结论：安卓端不提供通用 CSS 编辑框，改为提供“目标阅读器”预设（通用 / 微信读书 / 多看阅读 / Readest，定义在 `packages/reader_profile`）。选中即把推荐值写入 `BookLayoutInput` 的段落模式、目录页、合并换行，并由 `RustEngineGateway` 把该预设的 CSS 传给 `LayoutPlan.customCss`；之后仍可继续手调。预设 CSS 只清空页边距、段间距与首行缩进（`body{margin:0;padding:0}`、微信读书额外 `p{margin:0}`），让手机阅读器用自己左右对称的页边距排版，修正导出后“左窄右宽”的问题。预设标识随会话保存与恢复；自由文本 CSS 仍只在桌面端提供。
