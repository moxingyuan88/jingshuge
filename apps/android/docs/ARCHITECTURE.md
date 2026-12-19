# 安卓端框架分层与扩展约定

本仓库是独立的 Android 应用，与桌面端主仓库完全分开，但通过同步脚本复用主仓库的 Rust 引擎与生成绑定。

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
- `core/platform/` 是唯一的平台差异边界：引擎库位置（`libjingshuge_engine.so`）与可写数据目录（`path_provider`）。
- `lib/src/rust/` 是生成代码，被 `.gitignore` 忽略；由 `tool/sync_shared_engine.ps1` 从主仓库复制，禁止手改。

## 新增一个功能页面的步骤

1. 在 `lib/features/<功能>/` 新建 `*_controller.dart`，通过构造函数接收 `AppPlatform`、`EngineGateway` 或其他宿主服务；状态用 `ChangeNotifier`，异步结果要处理页面已销毁的情况。
2. 新建 `*_page.dart` 只负责布局；通用组件放 `widgets/`，单项组件控制在约 150 行内，页面文件控制在约 300 行内。
3. 需要新的引擎能力时，先在主仓库 `crates/engine` 增加 API 并重新生成绑定，再由同步脚本更新 `lib/src/rust/`；不要把 Rust 逻辑复制进本仓库。
4. 需要新的系统能力（如 SAF 保存）时，先抽象成 `core/files/` 下的接口，再提供真实实现，测试中用内存替身。

## 测试约定

- `test/home_controller_test.dart`：用 `FakePlatform` / `FakeEngine` 测试控制器状态流转与错误文案。
- `test/home_page_test.dart`：通过向 `HomePage` 注入假引擎与假选择器验证界面，不依赖原生库。
- `test/platform_test.dart`：校验平台配置与格式化辅助函数。
- 运行：`flutter analyze --no-pub` 与 `flutter test --no-pub`。

## 引擎同步与原生库

`tool/sync_shared_engine.ps1` 做两件事：

1. 复制主仓库 `apps/desktop/lib/src/rust/*.dart` 到 `lib/src/rust/`，保证桥接代码和 Rust 侧版本一致。
2. 读取主仓库 `target/android-engine/api24/verification.json`，按记录的 SHA-256 校验 `arm64-v8a` 与 `x86_64` 的 `libjingshuge_engine.so`，再复制到 `android/app/src/main/jniLibs/<abi>/`。

二进制库与生成绑定都不进入 Git；新环境先运行同步脚本，再执行分析、测试或构建。

## 当前限制

- 只包含基础框架与解析试用，不包含完整移动端编辑工作流。
- AZW3 / KFX 依赖桌面端 boko 组件，Android 端暂不支持。
- 文件保存到公共目录的 SAF 流程尚未接入。
