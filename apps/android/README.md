# 净书阁 Android

Android 是主仓库 `apps/android/` 下独立维护的 Flutter 应用，与 Windows 桌面端使用不同界面、依赖和应用版本，共享仓库 Rust 引擎及生成绑定。应用当前版本 `0.1.0+1`，包名 `com.jingshuge.app`，最低 API 24。桌面正式版版本号不代表 Android 应用版本。

## 功能范围

从系统文件选择器导入 TXT、EPUB、DOCX，查看卷章结构；手机主流程按“文件 / 清理 / 书籍 / 排版 / 导出”五步左右滑动，底部悬浮胶囊 Dock 的选中胶囊随页面滑动，与左右滑页同步：手指滑页时玻璃块抬起、跟着页面移动并随速度形变，停下后沉回底栏并果冻回弹；也可以长按底栏抬起玻璃块，按住左右拖动到任意步骤，手指拖到哪玻璃块就到哪，移动时沿拖动方向拉长、垂直方向压扁成对称胶囊，松手落到最近的步骤；每一步由可直接点击的模块组成：文件页导入书稿并进入章节结构，清理页进入清理建议与手工修订，书籍页进入书名与作者、书目信息与封面，排版页直接展示全部排版控件，导出页核对摘要并导出 EPUB；点击模块入口直接进入功能页，不需要先展开折叠卡片，未导入书稿时各步骤页提供“选择书稿”按钮直接导入。清理建议逐项复核并采纳；可改书名、作者与书目信息（译者、出版社、ISBN、语言、主题、简介），选择本地图片或按桌面端样式生成模板封面，按行号改行或与下一行接句，并调整字号、行高、页边距、首行缩进、段落模式、目录页与合并换行后导出 EPUB。排版卡片顶部的“目标阅读器”可一键套用通用 / 微信读书 / 多看阅读 / Readest 的推荐值：合并软换行、关闭目录页，并用书内 CSS 把左右页边距与首行缩进交还给阅读器，避免手机端出现“左窄右宽”。Android 系统保存面板询问保存位置后，显示可处理 EPUB 的应用列表供选择。所选文档解析后复制到应用私有目录的 `library/`，书名、书目、排版、封面、已采纳行与手工修订自动保存到会话文件，重启应用后自动恢复。

当前只提供 EPUB 导出。TXT 仅为导入格式，不支持 TXT、AZW3 或 KFX 导出。AZW3 和 KFX 后续再评估。模板封面使用系统默认字体（不打包桌面端字体，避免 APK 增大约 12 MB）。字体嵌入与自由编辑的自定义 CSS 尚未实现；已提供目标阅读器预设，手机端不复用桌面的 CSS 文本框，评估见 `docs/ARCHITECTURE.md`。

界面按窗口宽度自适应：功能按书稿、章节结构、清理建议、手工修订、书名与作者、书目信息、封面、排版设置、EPUB 导出划分为独立模块，统一使用带图标、状态摘要与圆角容器的模块卡片和入口；手机使用五步横向分页（文件 / 清理 / 书籍 / 排版 / 导出），每页由模块卡片或可直接点击的模块入口组成，页内按内容纵向滚动，并限制正文最大宽度；底部固定圆角胶囊 Dock 显示五个步骤，选中项带随页面滑动的玻璃胶囊底板；左右滑页时玻璃块跟着页面移动并抬起形变，滑完沉回；长按抬起玻璃块并放大所在步骤图标，按住拖动时玻璃块跟着手指走（方向与手指一致），沿运动方向拉长、垂直方向压扁成对称胶囊，停下时果冻回弹，松手落到最近的步骤；右上角“设置”页集中管理主题样式、系统明暗说明和运行状态。平板横屏与展开的折叠屏在载入书稿后改为双栏，左栏是书稿，右栏是清理、书籍、排版与导出的模块入口；检测到竖直铰链或折痕时按它分栏，内容不压在铰链上；铰链两侧过窄则退回较宽一侧的单栏。应用以边到边模式绘制到系统栏后面（Android 15 起由系统强制，Android 14 及以下启动时显式开启），状态栏与底部手势条区域透明并关闭系统对比度遮罩，内容自行按系统栏留白，图标颜色跟随系统明暗主题；窗口也延伸到相机挖孔区域，横屏时不再留出黑色边条，内容仍按安全区避开挖孔。

## 代码位置

- `lib/core/platform/`：平台接口与 Android 实现。
- `lib/core/engine/`：`EngineGateway`、书稿摘要、导出选项（`ExportOptions` / `ExportRequest`）、排版、封面与手工修订模型、错误映射。模板封面经 `cover_template.dart` 调用共享包 `packages/cover_art`。
- `packages/cover_art/`：桌面端与安卓端共用的封面绘制（8 种样式 × 5 种配色，900×1200 PNG），不打包字体。
- `packages/reader_profile/`：桌面端与安卓端共用的目标阅读器预设（`ReaderProfile`），只存推荐值与该阅读器的追加 CSS。
- `lib/core/files/`：系统文件选择。
- `lib/core/library/`：把导入书稿复制到应用私有目录，按引擎指纹命名，供复核、导出与会话恢复复用。
- `lib/core/session/`：会话快照模型与存储，写到 `<应用私有目录>/session/`（`session.json` 与 `cover.png`）。
- `lib/features/home/`：首页工作流。`HomeController` 管引擎、解析、私有副本、复核与导出；`ManualRevisionController`、`CoverController`、`SessionController` 分别管手工修订、封面和会话恢复，文件保持短小。`home_layout.dart` 只做横排布局计算（单栏、双栏、铰链分栏）。
- `lib/features/home/pages/`：从模块入口直接进入的功能页——章节结构 `outline_page.dart`、清理建议 `review_page.dart`（打开即自动载入）、手工修订 `manual_revision_page.dart`、书名与作者 `title_author_page.dart`、书目信息 `metadata_page.dart`、封面 `cover_page.dart`。
- `lib/features/home/widgets/`：模块外壳 `workflow_module.dart`、模块分组与入口 `module_tile.dart`、底部悬浮胶囊栏 `workflow_dock.dart`、未导入引导 `empty_book_card.dart`、书稿导入 `probe_card.dart`、排版控件 `layout_card.dart`、导出摘要 `epub_export_card.dart`、状态卡片 `status_card.dart`。
- `lib/app/system_bars.dart`：状态栏与导航栏样式，透明底、图标随主题明暗，关闭对比度遮罩。
- `lib/src/rust/`：桌面端同步来的生成绑定，忽略且不手改。
- `android/app/src/main/jniLibs/`：校验后同步的引擎库，忽略且不入库。
- `tool/`：共享引擎同步与 APK 构建脚本。
- `docs/ARCHITECTURE.md`：分层和桥接约定。

## 环境与共享引擎

需要 Flutter 3.50.3 稳定版、Android SDK、JDK 17+、Rust Android 目标与 NDK 28.2.13676358。原生库目标为 Android API 24，支持 `arm64-v8a` 与 `x86_64`。

首次在主仓库准备原生引擎：

```powershell
Set-Location -LiteralPath '<主仓库路径>'
rustup target add aarch64-linux-android x86_64-linux-android
powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_android_engine.ps1 -ApiLevel 24
```

同步生成绑定和已校验的 `.so` 文件：

```powershell
Set-Location apps\android
powershell -NoProfile -ExecutionPolicy Bypass -File tool\sync_shared_engine.ps1
```

默认从 Git 仓库根目录同步。可用 `-SharedRepo <路径>` 指定来源，或加 `-BuildEngine` 先重建引擎。同步会把绑定放到 `lib/src/rust/`，并根据 `verification.json` 校验两种 ABI 的库。跳过校验不适合交付构建。

## 分析、测试与构建

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_apk.ps1 -Mode debug
```

构建脚本默认同步共享文件，并固定 `--target-platform android-arm64,android-x64`，与共享引擎提供的两种 ABI 一致。`-SkipSync` 只适用于本地已准备好绑定及原生库的构建。APK 输出为 `build/app/outputs/flutter-apk/app-debug.apk`；`-Mode release` 输出 `app-release.apk`（AOT，调试签名），真机验收手感与流畅度时优先安装 release 包。中文路径下 release 的 AOT 快照器会因路径编码失败，需把 `apps/android`、`packages/cover_art`、`packages/reader_profile` 按原相对位置复制到纯 ASCII 路径后执行 `flutter build apk --release --target-platform android-arm64,android-x64`（本地已用此方式生成并安装 `app-release.apk`）。

本次复核（2026-12-21）：静态分析通过，64 项 Flutter 测试通过，其中覆盖五步横向切换、悬浮 Dock 胶囊弹簧跟随页面滑动、滑页时玻璃块抬起并在落位后沉回、长按抬起玻璃块、按住拖动跟手（手指方向）并落到最近步骤、落位途中滑页后胶囊与页面保持同步、模块入口直达功能页、未导入时直接选择书稿、排版控件无需展开、导出摘要、主题配色对比度、自适应布局、系统栏样式与挖孔处理。调试 APK 版本 `0.1.0`，只包含 arm64-v8a 与 x86_64，与共享引擎提供的原生库保持一致。调试 APK 使用调试签名；项目不做正式代码签名。

首次在新环境构建时，请先设置下列镜像变量，否则 Flutter 引擎产物会从 `storage.googleapis.com` 拉取并在国内网络下长时间停滞：

```powershell
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
```

中文路径兼容项已设置 `android.overridePathCheck=true`。

新环境构建原生引擎的完整说明见主仓库 `tool/build_android_engine.ps1`。APK 不要提交。

## 安装到连接的设备

启用 USB 调试并授权电脑 RSA 密钥后，在 Android 应用目录运行：

```powershell
adb devices -l
adb install -r build\app\outputs\flutter-apk\app-release.apk   # 手感与流畅度验收优先用 release（AOT）
# 或调试包：adb install -r build\app\outputs\flutter-apk\app-debug.apk
adb shell monkey -p com.jingshuge.app 1
```

设备显示 `unauthorized` 时在解锁手机确认授权；`offline` 时重连设备再查。之后用合成样书验证导入、建议复核、EPUB 保存和系统阅读器选择，换文件名重复导出并记录取消状态。当前本机样书位于 Git 忽略的 `target/check-local/delivery-readers/sample.txt`，新环境不会自动带有。

真机验收（2026-12-20）：Redmi Note 11T Pro（22041216C，Android 14，1080×2460，440 dpi）安装调试 APK，用合成样书 `sample.txt` 验证：系统文件选择器导入并保存私有副本、章节预览与清理建议（5 条，采纳 1 条）、书目信息（译者）编辑并随导出写入包内、多看阅读预设、导出到系统保存面板并改名保存、桌面 `jingshuge verify` 通过、系统应用列表选多看阅读 8.4.28（确认外部导入）与 Legado 阅读 3.23.110211 均正常打开渲染、取消保存与取消选择阅读器提示正常、强杀重启后会话恢复且默认排版保持在默认字号。横屏（约 895 dp 宽）显示双栏，左右两栏可独立滚动。底部手势条区域边到边沉浸：浅色与深色模式下背景都与页面一致，内容可延伸到其后，底部按钮不被遮挡。横屏两侧方向都确认窗口延伸到挖孔区、不再出现黑色边条，双栏内容仍避开挖孔（分栏逻辑只认铰链与折痕，不把挖孔当铰链）。折叠屏铰链分栏与平板尚未实机验证；以上只涉及合成样书。2026-12-21 底栏改版后用 release APK 在同一台 Redmi Note 11T Pro 验证：点按切页、长按抬起玻璃块、按住拖动跟手与落位、手指滑页时玻璃块抬起跟随并沉回均正常；本地 `build/app/outputs/flutter-apk/` 只保留 `app-release.apk`，其余构建中间产物已清理。

## 发布构建

项目决定不做代码签名，`release` 构建继续使用调试签名，分发 APK 时需提示用户允许安装未知来源；应用商店上架暂不考虑。Android 版本独立于桌面 v2.x.x。
