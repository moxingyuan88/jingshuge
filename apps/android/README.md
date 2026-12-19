# 净书阁安卓端（基础框架）

独立的 Android 应用仓库，与桌面端主仓库 `../仓库` 分开维护，放在交接目录下。本仓库只包含 Android 宿主工程、通用平台层、移动壳界面与测试；Rust 引擎和生成绑定以主仓库为唯一来源，通过同步脚本获取，不复制引擎源码。

## 与主仓库的关系

| 来源 | 本仓库如何使用 |
| --- | --- |
| `../仓库/crates/engine` 与 `../仓库/apps/desktop/lib/src/rust/` | `tool/sync_shared_engine.ps1` 复制生成的 Dart 绑定到 `lib/src/rust/`（已忽略），两端共用同一套引擎 API |
| `../仓库/tool/build_android_engine.ps1` 产物 | 同步脚本按 `verification.json` 校验并复制 `libjingshuge_engine.so` 到 `android/app/src/main/jniLibs/<abi>/`（已忽略） |
| 桌面端代码与配置 | 不做修改；无需在桌面端仓库保留安卓工程 |

## 目录结构

```text
lib/
  main.dart                         入口
  app/                              MaterialApp 与主题
  core/
    platform/                       AppPlatform 抽象与 AndroidPlatform 实现
    engine/                         EngineGateway 契约、RustEngineGateway、书稿摘要、错误映射
    files/                          文件选择
  features/
    home/                           安卓基础框架首页（控制器、页面、通用卡片）
  src/rust/                         由主仓库同步的生成绑定（不入库）
android/                            Flutter Android 宿主工程（包名 com.jingshuge.app，minSdk 24）
tool/
  sync_shared_engine.ps1            同步生成绑定与已校验的 .so
  build_apk.ps1                     同步后构建 APK
test/                               平台、控制器与页面测试
docs/ARCHITECTURE.md                分层与扩展约定
```

## 通用分层约定

- **平台差异隔离**：只有 `lib/core/platform/` 关心引擎库名与数据目录；新增平台时实现 `AppPlatform` 即可，界面与功能代码不写死平台分支。
- **引擎接入隔离**：功能代码依赖 `EngineGateway` 接口而不是生成的 FFI 文件；默认的 `RustEngineGateway` 负责 `RustLib.init`、`ExternalLibrary.open` 与 API 调用。
- **功能按目录拆分**：每个功能一个目录；`*_controller.dart` 管状态（`ChangeNotifier`，不依赖 Widget），`*_page.dart` 管布局，通用组件放 `widgets/`。
- **可测试性**：宿主服务通过构造函数注入，测试可完全离线运行，不加载原生库或调用系统插件。
- **文件规模**：新文件尽量控制在约 300 行内，按职责继续拆分，不把逻辑堆进入口或页面文件。

详细说明见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 构建与运行

需要本机具备 Flutter 3.50.x、Android SDK（`ANDROID_HOME`）、JDK 17+ 与 Rust Android 目标。

1. 在主仓库准备引擎库（首次需要联网安装目标）：

   ```powershell
   cd ..\仓库
   rustup target add aarch64-linux-android x86_64-linux-android
   powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_android_engine.ps1 -ApiLevel 24
   ```

2. 同步共享绑定与引擎库到本仓库：

   ```powershell
   cd ..\安卓仓库
   powershell -NoProfile -ExecutionPolicy Bypass -File tool\sync_shared_engine.ps1
   ```

   默认主仓库为 `..\仓库`，也可以用 `-SharedRepo <路径>` 指定；加 `-BuildEngine` 会在同步前触发重新编译引擎库。

3. 获取依赖、静态分析与测试：

   ```powershell
   flutter pub get
   flutter analyze --no-pub
   flutter test --no-pub
   ```

4. 构建 APK：

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_apk.ps1 -Mode debug
   ```

   或在本仓库根目录直接执行 `flutter build apk --debug`。仓库位于中文交接路径时，`android/gradle.properties` 已设置 `android.overridePathCheck=true`（本项目无 CMake 原生编译）。如果 Gradle 或 Flutter 引擎包下载受阻，可先设置 `$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'`，再用本机 Gradle 执行 `cd android; gradle --no-daemon assembleDebug`；APK 输出在 `build/app/outputs/flutter-apk/app-debug.apk`。

## 当前范围与限制

- 已接入：共享 Rust 引擎加载（`libjingshuge_engine.so`）、应用私有目录（`path_provider`）、`file_selector` 选书、`analyze_txt_book` 解析摘要与错误提示。
- 待接入：书稿私有副本导入、章节分卷与清理复核界面、排版与 EPUB/TXT 导出、通过系统保存面板（SAF）保存到公共目录。
- 暂不支持 AZW3 / KFX：转换组件 boko 暂无 Android 产物，移动端首版只保留 EPUB 与 TXT。
- 安卓文件选择器会先把所选文件复制到应用缓存目录再返回路径；大文件流式拷贝与私有副本导入留待后续。
- 发布签名未配置，`android/app/build.gradle.kts` 的 release 构建仅使用调试签名做本地验证。
