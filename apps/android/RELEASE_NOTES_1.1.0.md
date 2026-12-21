# 净书阁 Android 1.1.0 发布说明

## 本版更新

- 设置页新增“版本与更新”：显示当前版本，支持手动“检查更新”和“每周自动检查更新”（启动时最多每七天查询一次）。只读取仓库的版本清单并比较版本号，发现新版本时提示并可打开浏览器前往下载页，不会自动下载或安装。
- 设置页新增“关于与致谢”：展示版本、版权、GPL-3.0-or-later 授权、项目仓库、第三方声明（NOTICE）、隐私说明与问题反馈链接，并列出 Android 端实际使用的开源组件与致谢（Flutter / Dart SDK、material_ui / cupertino_ui、flutter_rust_bridge、file_selector、path_provider、Rust 引擎依赖与液态玻璃底栏参考实现），可查看应用内开源许可。
- 为支持检查更新，正式版声明网络权限（`INTERNET`），只访问仓库根目录的 `android-version.json`（GitHub raw，失败时尝试 jsDelivr 镜像）；请求不携带账号、设备标识、书稿或使用数据，不上传任何内容。
- 应用图标、自适应图标、单色主题图标与浅深色启动图与 1.0.0 相同（与桌面端一致）。

## 安装与升级

- 支持 Android 7.0 及以上，`arm64-v8a` 与 `x86_64` 设备；从 1.0.0 或早期预览版 `0.1.0+1` 覆盖安装即可保留书稿副本、会话与设置。
- 项目不做代码签名，本包使用调试签名，首次安装需允许浏览器或文件管理器“安装未知应用”。
- 下载 `jingshuge-android-1.1.0.apk` 后打开安装；校验值见 `SHA256SUMS.txt`。

## 隐私

- 不收集、不上传任何数据；网络权限只用于检查更新，书稿只在本机处理，详见 `apps/android/docs/PRIVACY.md`。

## 验证

- `flutter analyze --no-pub` 无问题，81 项 Flutter 测试通过（新增更新检查逻辑、设置页检查更新与关于页、启动自动检查与设置持久化回归）。
- release APK 在 Redmi Note 11T Pro（Android 14）上覆盖安装并启动，版本显示 1.1.0（versionCode 3）；已声明网络权限，仅用于读取 `android-version.json`。
