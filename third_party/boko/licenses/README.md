# boko 0.6.0 许可与源码说明

本目录随净书阁 Windows 包分发。boko 0.6.0 以 Rust 依赖形式编入 `jingshuge_engine.dll`，桌面与安卓共用同一套转换代码，包内不再有独立的转换程序。

- `LICENSE`：boko 自身的 **GPL-3.0-or-later** 许可全文。
- `UPSTREAM.md`：上游版本、发布页、下载地址、接入方式与固定产物 SHA-256。
- `upstream/README.md`、`upstream/CHANGELOG.md`：官方 0.6.0 发行包内附带的上游说明。
- `source/boko-0.6.0-source.tar.gz`：boko 0.6.0 官方源码归档（与 UPSTREAM.md 记录哈希一致），用于满足 GPLv3 对应源码提供义务。
- `rust/`：从 boko `Cargo.lock` 的离线元数据自动收集的 Rust 依赖许可文本与 `index.json`。
- `supplements/`：补充 5 个在 crates.io 归档中未随包附带许可文本的依赖；`index.json` 记录来源 URL、适用版本、字节数与 SHA-256。
- `manifest.json`：固定 boko 许可与源码归档的字节数和 SHA-256，供包校验器复核。

净书阁自身源码为 GPL-3.0-or-later。boko 的修改（如有）与对应源码须按 GPLv3 提供；当前未修改 boko 源码，直接以 crates.io 0.6.0 版本编入引擎。
