# Rust 依赖许可证补充

本目录补充注册源包根目录缺少的官方许可文本，并保留随 dart-sys 分发的 Dart SDK 许可。

- `flutter_rust_bridge-2.13.0-MIT.txt` 来自发布包记录的官方 Git 提交，适用于 flutter_rust_bridge 与 flutter_rust_bridge_macros 2.13.0。
- `dart-sys-4.1.5-MIT.md` 来自发布包记录的官方 Git 提交。该包声明 MIT OR Apache-2.0，本次选择 MIT 条款。
- `dart-sys-4.1.5-dart-sdk-BSD-3-Clause.txt` 是 dart-sys 4.1.5 中 Dart SDK 组件的 BSD-3-Clause 许可。其原始字节已与 crates.io 发布归档核对，归档 SHA-256 与 Cargo.lock 一致。
- `selectors-0.42.0-MPL-2.0.txt` 是 Mozilla Public License 2.0 官方文本。boko 0.6.0 编入引擎后 `selectors` 进入本仓库依赖树，而 crates.io 归档未附带许可文件。

`index.json` 记录适用包及版本、固定提交来源 URL、相对文件路径、字节数与 SHA-256。SDK 文本同时记录发布归档 URL、归档成员路径与归档 SHA-256。

本目录与自动收集的 Rust 许可目录一同分发。自动收集索引中的 missing 字段保留其原始扫描结果。
