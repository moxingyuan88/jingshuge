# 净书阁 Android 端第三方组件与许可说明

净书阁 Android（包名 `com.jingshuge.app`）自身按 GPL-3.0-or-later 发布，完整许可见同目录 `LICENSE`，版权与第三方声明见 `NOTICE` 与 `THIRD_PARTY_NOTICES.md`。本文件列出 Android 端实际使用的组件；Flutter 引擎、Dart SDK 与全部 pub 依赖的完整许可文本由 Flutter 自动汇总在 APK 的 `assets/flutter_assets/NOTICES.Z`，可在应用内“关于与致谢 → 查看应用内开源许可”离线查看。

## 随 APK 分发的组件

| 组件 | 用途 | 许可 |
| --- | --- | --- |
| Flutter / Dart SDK | 界面框架与运行时 | BSD-3-Clause |
| material_ui / cupertino_ui | Flutter 官方 Material 与 Cupertino 组件库 | BSD-3-Clause |
| file_selector | 系统文件选择 | BSD-3-Clause |
| path_provider | 应用私有目录 | BSD-3-Clause |
| flutter_rust_bridge | Rust 引擎桥接 | MIT |
| AndroidX / Jetpack 运行时 | Android 平台支持库（经 Gradle 依赖打包） | Apache-2.0 |
| boko 0.6.0 | EPUB → AZW3 / KFX 转换，以 Rust 依赖编入共享引擎 | GPL-3.0-or-later |
| Rust 引擎 Cargo 依赖 | 解码、清理、排版与电子书读写 | MIT / Apache-2.0 / BSD-3-Clause / MPL-2.0 等 |
| jingshuge_cover_art / jingshuge_reader_profile | 封面绘制与阅读器预设（本仓库共享包） | GPL-3.0-or-later |
| 净书阁圆体、净书阁楷体 | 应用界面与题字（`assets/fonts/yuanti.ttf`、`assets/fonts/kaiti.ttf`，不嵌入导出书籍） | SIL OFL 1.1（子集修改版） |

## 说明

- boko 0.6.0 未修改源码，官方源码归档、许可证与 Rust 依赖许可见仓库 `third_party/boko` 与 `third_party/boko/licenses`；Android 端与桌面端共用同一份引擎代码。
- 液态玻璃底栏的弹簧与形变参数参考开源实现 `react-native-liquid-tabs` 与 `liquid_glass_easy`，未包含其代码。
- Android 端内置圆体与楷体（`assets/fonts/yuanti.ttf`、`assets/fonts/kaiti.ttf`，SIL OFL 1.1 子集修改版），用于应用界面与题字，不嵌入导出的电子书；不包含桌面端其余三款内置字体（宋体、黑体、仿宋）、Microsoft Visual C++ 运行库与 Windows runner。两款字体的版权、来源、文件哈希与 OFL 全文见 `assets/fonts/OFL.txt`。
- 对应源码：<https://github.com/moxingyuan88/jingshuge>（`apps/android/` 目录；发布标签与合并 Release 对应）。
