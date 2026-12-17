# boko 依赖许可证补充

本目录补齐 boko 0.6.0 的 5 个注册源依赖在 crates.io 归档中未随包附带的许可文本。它们与自动收集的 Rust 许可目录、boko 自身 GPL-3.0-or-later 许可和官方源码归档一同放入 Windows 包的 `licenses/boko`。

- `anes-0.1.6`、`delegate-0.12.0`：同时附 MIT 与 Apache-2.0 文本，来源为 crates.io 归档记录的上游提交。
- `selectors-0.42.0`：MPL-2.0 标准文本，来源为 Mozilla 官方许可证地址；源包归档未含许可文件。
- `winapi-i686-pc-windows-gnu-0.4.0`、`winapi-x86_64-pc-windows-gnu-0.4.0`：同时附 MIT 与 Apache-2.0 文本，来源为 winapi-rs 上游仓库；该仓库没有 0.4.0 标签，因此记录上游分支地址而非提交号。

`index.json` 记录适用包及版本、固定来源 URL、提交号（若有）、字节数和 SHA-256。自动收集索引中的 `missing` 字段保留原始扫描结果；本目录覆盖其中列出的 5 个包。
