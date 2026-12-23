# 净书阁 Android

Android 是主仓库 `apps/android/` 下独立维护的 Flutter 应用，与 Windows 桌面端使用不同界面、依赖和应用版本，共享仓库 Rust 引擎及生成绑定。应用当前版本 `1.5.0`（`pubspec.yaml` 写 `1.5.0+9`，其中 `+9` 是 Android 内部 `versionCode`），包名 `com.jingshuge.app`，最低 API 24。桌面正式版版本号不代表 Android 应用版本。Android 1.5.0 与 Windows 2.3.1 合并在同一个 [GitHub Release v2.3.1](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.3.1) 发布（APK 附件 `jingshuge-android-1.5.0.apk`）。

## 功能范围

从系统文件选择器导入 TXT、EPUB、DOCX，查看卷章结构（目录按原文标题行显示，含“第N章”）；手机主流程按“文件 / 清理 / 书籍 / 排版 / 导出”五步左右滑动，底部悬浮胶囊 Dock 跟随页面与手指拖动。每步把常用功能直接做成可操作模块：清理建议可就地勾选、手工修订可直接读行改行，书名、作者、书目信息、封面和排版控件都常驻显示，导出摘要也可直接操作；完整目录与全部清理建议保留专门页面。无需先点模块再进入编辑页，页面按内容纵向滚动；未导入书稿时可在任一步直接选择书稿。清理建议逐项复核并采纳；可选择本地图片或生成模板封面，调整字号、行高、页边距、首行缩进、段落模式（含书内缩进）、目录页与合并换行后导出 EPUB、AZW3 或 KFX。排版卡片顶部的“目标阅读器”可一键套用通用 / 微信读书 / 多看阅读 / Readest 推荐值，再按需微调。Android 系统保存面板询问保存位置后，显示可处理对应格式的应用列表供选择。所选文档解析后复制到应用私有目录的 `library/`，书名、书目、排版、封面、已采纳行与手工修订自动保存到会话文件；正常关闭重开后从首页开始，只有覆盖安装新版本时才恢复上次工作流程，导出成功后工位自动清空。

导出支持 EPUB、AZW3 与 KFX，TXT 仅为导入格式。EPUB 与 DOCX 导入导出电子书时与桌面端共用同一富内容管线：EPUB 默认保留封面、原目录、插图原位与富样式；DOCX 默认保留包内支持的 PNG/JPG/GIF/WebP 插图原位（去重）、直接粗斜体/居中/引用/`numPr` 列表/表格、脚注尾注与书签内部链接（不继承封面，可在封面卡片自选封面），含插图锚点的行受保护不可手工改删，复杂 Office Math 公式需先在 Word 改写。AZW3/KFX 由编入共享引擎的 boko 0.6.0 直接转换，与桌面端同一套代码，不需要额外的转换程序。模板封面使用系统默认字体（不打包桌面端字体，避免 APK 增大约 12 MB）。字体嵌入与自由编辑的自定义 CSS 尚未实现；已提供目标阅读器预设，手机端不复用桌面的 CSS 文本框，评估见 `docs/ARCHITECTURE.md`。

界面按窗口宽度自适应：功能按书稿、章节结构、清理建议、手工修订、书名与作者、书目信息、封面、排版设置、电子书导出划分为独立模块，统一使用带图标、状态摘要与圆角容器的模块卡片和入口；手机使用五步横向分页（文件 / 清理 / 书籍 / 排版 / 导出），每页按任务排列可直接编辑和执行的模块卡片，页内纵向滚动并限制正文最大宽度；完整目录和完整清理建议另有专门页面；底部固定圆角胶囊 Dock 显示五个步骤，选中项带随页面滑动的玻璃胶囊底板；左右滑页时玻璃块跟着页面移动并抬起形变，滑完沉回；长按抬起玻璃块并放大所在步骤图标，按住拖动时玻璃块跟着手指走（方向与手指一致），沿运动方向拉长、垂直方向压扁成对称胶囊，停下时果冻回弹，松手落到最近的步骤；右上角“设置”页集中管理主题样式、系统明暗说明、版本与更新（手动“检查更新”与每周自动检查）、关于与致谢（版本、许可、仓库链接与开源组件）和运行状态。平板横屏与展开的折叠屏在载入书稿后改为双栏，左栏是书稿，右栏是清理、书籍、排版与导出的模块入口；检测到竖直铰链或折痕时按它分栏，内容不压在铰链上；铰链两侧过窄则退回较宽一侧的单栏。应用以边到边模式绘制到系统栏后面（Android 15 起由系统强制，Android 14 及以下启动时显式开启），状态栏与底部手势条区域透明并关闭系统对比度遮罩，内容自行按系统栏留白，图标颜色跟随系统明暗主题；窗口也延伸到相机挖孔区域，横屏时不再留出黑色边条，内容仍按安全区避开挖孔。

## 图标与启动图

- 应用图标与桌面端同源：`apps/desktop/assets/app_icon.png`（朱砂圆角底、浅色描边与“書”字）。
- 传统图标 `mipmap-*/ic_launcher.png` 由桌面图标直接缩放到各密度；API 26+ 使用自适应图标 `mipmap-anydpi-v26/ic_launcher.xml`（朱砂渐变底 `drawable/ic_launcher_background.xml` + 同比例“書”字前景 `mipmap-*/ic_launcher_foreground.png`）；Android 13+ 的 `mipmap-anydpi-v33/ic_launcher.xml` 额外提供单色主题图标（复用前景字形，由系统着色）。
- 启动图：浅色为宣纸底 `#F2EEE3`、深色为纸面底 `#171A1B`（与赭石主题纸面一致），居中显示桌面同款图标（`drawable-xxxhdpi/splash_logo.png` 与 `launch_background.xml`）；Android 12+ 由 `values-v31`、`values-night-v31` 的 `windowSplashScreenBackground` 与 `windowSplashScreenAnimatedIcon` 接管。

## 版本、分发与隐私

- 版本独立于桌面 v2.x，采用语义化版本；`pubspec.yaml` 写 `versionName+versionCode`（当前 `1.5.0+9`），用户可见版本为 `1.5.0`，`+N` 仅用于系统判断覆盖升级且每次发布递增。Android 不单独发 Release：与 Windows 合并在同一个标签 `v<桌面版本>` 的发布页，标题为“净书阁 <桌面版本>（Windows 桌面版 + Android <安卓版本>）”，更新说明写在同一份 `RELEASE_NOTES_<桌面版本>.md` 中。
- 检查更新读取仓库根目录的 `android-version.json`（与桌面端的 `version.json` 分开维护）；发布时同步更新该文件、`lib/core/update/update_check.dart` 的 `kAndroidAppVersion` 与 `pubspec.yaml`，`tool/check_consistency.py` 会校验三者一致，并要求 `android-version.json` 与 `version.json` 的 `url` 指向同一个合并 Release。
- 构建、附件命名、发布步骤与用户安装说明见 [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md)；当前版本的合并发布说明见 [RELEASE_NOTES_2.3.1.md](../../RELEASE_NOTES_2.3.1.md)。
- 项目不做代码签名，`release` 包使用调试签名，仅通过 GitHub Release 分发 APK；安装时需允许“安装未知应用”。发布机必须保留 `~/.android/debug.keystore`，证书 SHA-256 指纹固定在 `apps/android/release-signing.json`，供 `tool/verify_release.py` 核对。
- 隐私说明见 [docs/PRIVACY.md](docs/PRIVACY.md)：不收集、不上传数据；正式版仅申请网络权限用于检查更新（只读取 `android-version.json`，可关闭每周自动检查），书稿与编辑内容只在本机处理；清单关闭系统自动备份与设备迁移（`allowBackup=false`、`fullBackupContent=false`、`dataExtractionRules` 全部排除）。
- 许可：APK 在 `assets/licenses/` 内置 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md` 与 `ANDROID_NOTICES.md`，“关于与致谢”可离线查看；`assets/licenses/` 中的前三个文件与仓库根目录保持同步，由 `tool/check_consistency.py` 校验。

## 代码位置

- `lib/core/platform/`：平台接口与 Android 实现。
- `lib/core/engine/`：`EngineGateway`、书稿摘要、导出选项（`ExportOptions` / `ExportRequest`）、排版、封面与手工修订模型、错误映射。模板封面经 `cover_template.dart` 调用共享包 `packages/cover_art`。
- `packages/cover_art/`：桌面端与安卓端共用的封面绘制（8 种样式 × 5 种配色，900×1200 PNG），不打包字体。
- `packages/reader_profile/`：桌面端与安卓端共用的目标阅读器预设（`ReaderProfile`），只存推荐值与该阅读器的追加 CSS。
- `lib/core/files/`：系统文件选择。
- `lib/core/library/`：把导入书稿复制到应用私有目录，按引擎指纹命名，供复核、导出与会话恢复复用。
- `lib/core/session/`：会话快照模型与存储，写到 `<应用私有目录>/session/`（`session.json` 与 `cover.png`）。
- `lib/core/update/`：检查更新。`update_check.dart` 与桌面端同一套版本解析、比较、镜像与超时规则，读取仓库根目录 `android-version.json`；`kAndroidAppVersion` 与 `pubspec.yaml`、`android-version.json` 由 `tool/check_consistency.py` 校验。
- `lib/features/home/`：首页工作流。`HomeController` 管引擎、解析、私有副本、复核与导出；`ManualRevisionController`、`CoverController`、`SessionController` 分别管手工修订、封面和会话恢复；`home_page.dart` 组合流程页和控制器；`settings_page.dart` 是设置页（外观、版本与更新、关于入口、运行状态），`about_page.dart` 是关于与致谢页（版本、许可、仓库链接、Android 端实际使用的开源组件与致谢）。`home_layout.dart` 只做横排布局计算（单栏、双栏、铰链分栏）。
- `lib/features/home/pages/`：只保留较长内容的完整页面——章节结构 `outline_page.dart` 与全量清理建议 `review_page.dart`；常用编辑和复核在五步首页模块内直接完成。
- `lib/features/home/widgets/`：模块外壳 `workflow_module.dart`、章节目录分组 `module_group.dart`；`workflow_dock.dart` 组合底栏，`workflow_dock_motion.dart` 管交互与动画，`workflow_dock_presentation.dart` 管底板、玻璃块和入口绘制；其余包括未导入引导 `empty_book_card.dart`、书稿导入 `probe_card.dart`、排版控件 `layout_card.dart`、导出卡片 `book_export_card.dart`（EPUB / AZW3 / KFX 格式选择）和状态卡片 `status_card.dart`。
- `lib/app/system_bars.dart`：状态栏与导航栏样式，透明底、图标随主题明暗，关闭对比度遮罩。
- `lib/src/rust/`：桌面端同步来的生成绑定，忽略且不手改。
- `android/app/src/main/jniLibs/`：校验后同步的引擎库，忽略且不入库。
- `tool/`：共享引擎同步与 APK 构建脚本。
- `docs/ARCHITECTURE.md`：分层和桥接约定。

## 环境与共享引擎

需要 Flutter 3.50.3 稳定版、Android SDK、JDK 17+、Rust Android 目标与 NDK 28.2.13676358。原生库目标为 Android API 24，共享引擎提供 `arm64-v8a` 与 `x86_64` 两种库；自 1.2.0 起安装包只打包 `arm64-v8a`（真机），不再包含 `x86_64` 模拟器库。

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

构建脚本默认同步共享文件，并固定 `--target-platform android-arm64`，安装包只含 `arm64-v8a`（自 1.2.0 起不再打包 `x86_64` 模拟器库，1.3.0 起因内置 boko 增至约 25 MB；Gradle 同时排除 32 位与 x86 / x86_64 残留库）。`-SkipSync` 只适用于本地已准备好绑定及原生库的构建。APK 输出为 `build/app/outputs/flutter-apk/app-debug.apk`；`-Mode release` 输出 `app-release.apk`（AOT，调试签名），真机验收手感与流畅度时优先安装 release 包。中文路径下 release 的 AOT 快照器会因路径编码失败，需把 `apps/android`、`packages/cover_art`、`packages/reader_profile` 按原相对位置复制到纯 ASCII 路径后执行 `flutter build apk --release --target-platform android-arm64`（本地已用此方式生成并安装 `app-release.apk`）。

本次复核（2026-12-23）：静态分析通过，93 项 Flutter 测试通过，其中覆盖五步横向切换、Dock 点按与拖动、滑页跟随动效、清理建议就地复核、手工修订就地编辑（含相邻接句重叠本地拒绝）、书名与书目信息就地编辑、封面图片和模板操作（六款重绘模板与五套配色）、完整目录入口、未导入时直接选择书稿、排版控件与书内缩进、导出摘要与 EPUB / AZW3 / KFX 格式选择、导出成功后清空工位、正常重开不恢复会话与升级恢复、主题配色对比度、自适应布局与系统栏样式、检查更新（版本比较、镜像与超时、设置页手动检查与下载提示、启动每周自动检查与设置持久化、失败不记检查时间）、存储覆盖写不残留临时文件、关于与致谢页（仓库链接、Android 端组件、应用内开源许可、内置许可文档离线查看）。当前版本 `1.5.0`（versionCode 9），只包含 arm64-v8a（不再打包 x86_64 模拟器库），APK 约 28 MB（界面圆体使安装包比 1.3.2 大约 3 MB）。release 包使用调试签名；项目不做正式代码签名。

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

真机验收（2026-12-20）：Redmi Note 11T Pro（22041216C，Android 14，1080×2460，440 dpi）安装调试 APK，用合成样书 `sample.txt` 验证：系统文件选择器导入并保存私有副本、章节预览与清理建议（5 条，采纳 1 条）、书目信息（译者）编辑并随导出写入包内、多看阅读预设、导出到系统保存面板并改名保存、桌面 `jingshuge verify` 通过、系统应用列表选多看阅读 8.4.28（确认外部导入）与 Legado 阅读 3.23.110211 均正常打开渲染、取消保存与取消选择阅读器提示正常、强杀重启后会话恢复且默认排版保持在默认字号。横屏（约 895 dp 宽）显示双栏，左右两栏可独立滚动。底部手势条区域边到边沉浸：浅色与深色模式下背景都与页面一致，内容可延伸到其后，底部按钮不被遮挡。横屏两侧方向都确认窗口延伸到挖孔区、不再出现黑色边条，双栏内容仍避开挖孔（分栏逻辑只认铰链与折痕，不把挖孔当铰链）。折叠屏铰链分栏仍待实机验证；平板横屏双栏已由用户手测通过（2026-12-21）；以上只涉及合成样书。2026-12-21 底栏改版后用 release APK 在同一台 Redmi Note 11T Pro 验证：点按切页、长按抬起玻璃块、按住拖动跟手与落位、手指滑页时玻璃块抬起跟随并沉回均正常；本地 `build/app/outputs/flutter-apk/` 只保留 `app-release.apk`，其余构建中间产物已清理。同日发布 1.0.0：桌面同款图标与自适应 / 单色主题图标、浅深色启动图上线，release APK 覆盖安装并启动正常，版本显示 1.0.0（versionCode 2）。同日发布 1.1.0：设置页新增“版本与更新”检查更新与“关于与致谢”，正式版仅声明网络权限用于读取 `android-version.json`；release APK 覆盖安装并启动正常，版本显示 1.1.0（versionCode 3）。同日发布 1.2.0：安装包只打包 `arm64-v8a`，体积由约 45 MB 降到约 21 MB；release APK 仅含 `lib/arm64-v8a/` 原生库，覆盖安装并启动正常，版本显示 1.2.0（versionCode 4），设置页检查更新显示“已是最新版 v1.2.0。”。2026-12-21 发布 1.3.0：新增 AZW3 / KFX 导出（boko 0.6.0 编入共享引擎）；release APK（约 25 MB）在同一台 Redmi Note 11T Pro 覆盖安装并启动正常，版本显示 1.3.0（versionCode 5），`AndroidRuntime` 无报错。AZW3 / KFX 在真机上的阅读器打开效果待下一轮验收。同日发布 1.3.1：关闭系统自动备份与设备迁移、APK 内置许可与离线查看、自动检查更新失败不记时间、相邻接句本地拒绝、存储覆盖写直接替换；release APK（约 25 MB）已通过 `tool/verify_apk.py` 静态校验（包名、版本 1.3.1、versionCode 6、仅 `arm64-v8a`、权限集合、`allowBackup=false`、`fullBackupContent=false`、`dataExtractionRules`、四个内置许可文档、`NOTICES.Z`、调试证书指纹），85 项 Flutter 测试与静态分析通过；真机覆盖安装、启动与检查更新显示“已是最新版 v1.3.1。”待设备重新连接后复核。2026-12-22 发布 1.3.2：章节结构预览与完整目录按原文标题行显示（含“第N章”），同步共享引擎新增的原文标题字段；release APK（约 25 MB）已通过 `tool/verify_apk.py` 静态校验（包名、版本 1.3.2、versionCode 7、仅 `arm64-v8a`、权限集合、`allowBackup=false`、`fullBackupContent=false`、`dataExtractionRules`、四个内置许可文档、`NOTICES.Z`、调试证书指纹），85 项 Flutter 测试与静态分析通过；真机覆盖安装、启动与检查更新显示“已是最新版 v1.3.2。”待设备重新连接后复核。2026-12-23 发布 1.4.0：合并软换行按句末标点与行首缩进断段（修好正文挤成一整段）、新增书内缩进、界面圆体与字数千位、导出后清空工位、正常重开不恢复会话、六款封面重绘；release APK（约 28 MB）已通过 `tool/verify_apk.py` 静态校验（包名、版本 1.4.0、versionCode 8、仅 `arm64-v8a`、权限集合、`allowBackup=false`、`fullBackupContent=false`、`dataExtractionRules`、四个内置许可文档、`NOTICES.Z`、调试证书指纹），90 项 Flutter 测试与静态分析通过；真机覆盖安装、启动与阅读器打开效果待设备重新连接后复核。2026-12-23 发布 1.5.0：EPUB 导入默认保留原封面、插图原位、原多级目录与富样式/脚注/内部链接并预填书目与原封面，DOCX 导入保留支持的插图原位与直接富格式/列表/表格/脚注/书签链接（不自动继承封面），排版新增「保留原书 CSS 样式」开关（仅 EPUB）；release APK（约 28.5 MB）已通过 `tool/verify_apk.py` 静态校验（包名、版本 1.5.0、versionCode 9、仅 `arm64-v8a`、权限集合、`allowBackup=false`、`fullBackupContent=false`、`dataExtractionRules`、四个内置许可文档、`NOTICES.Z`、调试证书指纹），93 项 Flutter 测试与静态分析通过；真机覆盖安装、启动与阅读器打开效果待设备重新连接后复核。

## 发布构建

项目决定不做代码签名，`release` 构建继续使用调试签名，分发 APK 时需提示用户允许安装未知来源；应用商店上架暂不考虑。Android 版本独立于桌面 v2.x.x，但不单独发布：当前 Android 1.5.0 随合并 Release `v2.3.1`（标题“净书阁 2.3.1（Windows 桌面版 + Android 1.5.0）”）发布，同页附件含 Windows 安装程序、免安装包、安装清单、`jingshuge-android-1.5.0.apk`、合并的 `SHA256SUMS.txt` 与 `RELEASE_NOTES_2.3.1.md`；版本递增、ASCII 路径构建、校验与 `gh release create` 合并发布步骤见 [docs/DISTRIBUTION.md](docs/DISTRIBUTION.md)。
