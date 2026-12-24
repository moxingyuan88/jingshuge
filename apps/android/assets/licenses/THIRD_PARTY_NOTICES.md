# 第三方组件声明

净书阁自身按 GPL-3.0-or-later 发布，完整说明见根目录 [NOTICE](NOTICE) 与 [LICENSE](LICENSE)。本文保存源码树中需要随附的第三方许可文本；Windows 发布包还会在 `licenses/` 下附带运行时依赖许可材料。

## Flutter / Dart SDK

桌面与 Android 界面都使用 Flutter 与 Dart SDK（BSD-3-Clause）；桌面端通过 Flutter 提供的 Windows runner 模板生成后改造（`apps/desktop/windows/`）。构建产物中的 `data/flutter_assets/NOTICES.Z`（Windows）与 `assets/flutter_assets/NOTICES.Z`（Android APK）包含 Flutter 引擎、Dart SDK 及全部 pub 依赖的许可通知。

### Flutter

```text
Copyright 2014 The Flutter Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### Dart SDK

```text
Copyright 2012, the Dart project authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:
    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google LLC nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## Android 端组件

Android APK 在 `assets/licenses/` 内置本项目 `LICENSE`、`NOTICE`、`THIRD_PARTY_NOTICES.md` 与 `ANDROID_NOTICES.md`，应用内“关于与致谢”可离线查看；`assets/flutter_assets/NOTICES.Z` 由 Flutter 自动汇总 Flutter 引擎、Dart SDK 与全部 pub 依赖的许可文本。Android 端实际使用的组件：

- Flutter / Dart SDK（BSD-3-Clause）
- `material_ui` / `cupertino_ui`（Flutter 官方 Material 与 Cupertino 组件库，BSD-3-Clause）
- `file_selector`、`path_provider`（BSD-3-Clause）
- `flutter_rust_bridge`（MIT）
- `boko 0.6.0`（GPL-3.0-or-later，编入共享引擎；源码归档与许可见 `third_party/boko`）
- Rust 引擎 Cargo 依赖（MIT / Apache-2.0 / BSD-3-Clause / MPL-2.0 等，清单见 `Cargo.lock`、`NOTICE` 与 `third_party/boko/licenses`）
- AndroidX / Jetpack 运行时（Apache-2.0，经 Gradle 依赖打包）
- 液态玻璃底栏的弹簧与形变参数参考 `react-native-liquid-tabs` 与 `liquid_glass_easy`，未包含其代码

Android 端内置圆体与楷体（`assets/fonts/yuanti.ttf`、`assets/fonts/kaiti.ttf`，SIL OFL 1.1 子集修改版），用于应用界面与题字，不嵌入导出的电子书；不包含桌面端其余三款内置字体（宋体、黑体、仿宋）、VC++ 运行库与 Windows runner。两款字体的版权、来源、版本与 OFL 全文见 `assets/fonts/OFL.txt`。

## 其他随包组件

- **Rust 依赖**：构建时由 `tool/collect_rust_notices.py` 按 `Cargo.lock` 收集，随包放入 `licenses/rust` 与 `licenses/supplements`。
- **boko 0.6.0**：GPL-3.0-or-later，源码归档、许可与依赖声明见 `third_party/boko` 与包内 `licenses/boko`。
- **内置字体**：宋体、黑体、楷体、仿宋、圆体均为 SIL OFL 1.1 子集修改版并已改名，版权、来源、版本、哈希与 OFL 全文见 `apps/desktop/assets/fonts/OFL.txt`；Android 随包的圆体与楷体许可见 `apps/android/assets/fonts/OFL.txt`。
- **Microsoft Visual C++ x64 运行库**：随 Windows 包分发，说明见 `third_party/vc-runtime/README.md` 与包内 `licenses/vc-runtime/README.md`。
- **格式参考与开发期验证工具**：calibre、kfxlib、EPUBCheck 未随包分发、未复制其代码，详见 [NOTICE](NOTICE)。
