# boko 0.6.0（固定版本）

净书阁以 Rust 依赖方式（`boko = "=0.6.0"`，关闭默认的 `cli` 特性、保留 `parallel`）把 boko 0.6.0 编入引擎，桌面与安卓共用同一套进程内转换，为两端提供未加密的 AZW3/KFX 输出；不再随包分发独立的转换程序。boko 许可证为 **GPL-3.0-or-later**，与本项目同族；本目录保存许可文本、上游说明与源码归档，随 Windows 包放入 `licenses/boko`。

- 上游仓库：https://github.com/zacharydenton/boko
- 发布页：https://github.com/zacharydenton/boko/releases/tag/v0.6.0
- 版本：0.6.0（release 标题 `0.6.0 - 2026-11-03`，发布日期 2026-11-04）
- 发布提交：`9ac23f67a51e6911125a78fc0f876c8367388f3d`
- 构建平台：Windows x64 与 Android arm64-v8a 由同一份源码编译进 `jingshuge_engine.dll` / `libjingshuge_engine.so`
- 接入方式：净书阁先生成中间 EPUB，再调用 `boko::Book::from_bytes(epub, Format::Epub)` 与 `book.export(Format::Azw3|Kfx, writer)`，在内存中完成转换，成功后再由净书阁以不覆盖已有目标的方式发布。boko 的导出是同步调用，因此进度只在开始转换前回报一次。
- 目录兼容：送给 boko 的中间 EPUB 使用元素锚点（`#chapter` 指向卷前/卷/章的正文元素），以规避 boko 0.6.0 KFX 导出丢弃 `body#start` 目录项的问题。该中间 EPUB 只用于转换，不替代净书阁正常 EPUB 输出。

## 固定产物与校验

| 文件 | 字节 | SHA-256 |
| --- | ---: | --- |
| 官方 `source.tar.gz`（本目录副本） | 4,854,802 | `cedbd44d81447cbf04bbbf9e8df096e5eb5f6fdcb32d040088e51aa903f662da` |

- 下载地址：https://github.com/zacharydenton/boko/releases/download/v0.6.0/source.tar.gz
- 上游发布页同时提供 `.sha256` 附件；上表哈希为本仓库保存的原始文件实测值。
- `README.md`、`CHANGELOG.md` 来自官方 0.6.0 发行包，未改动。

## 升级约束

不要静默升级 boko。升级前须重新核对版本、源码归档哈希、GPL 义务、目录锚点规避方案和 AZW3/KFX 合成测试；升级后更新本文件、`manifest.json` 与包内校验值，并确认 boko 仍满足 `rust-version = 1.91` 与 `parallel` 特性。

## 依赖许可说明（MPL-2.0）

boko 0.6.0 的 Rust 依赖清单与许可文本随包放在 `licenses/boko/rust/` 与 `licenses/boko/supplements/`。其中 4 个依赖采用 **MPL-2.0**（文件级弱著佐权）：

- `cssparser 0.38.0`
- `cssparser-macros 0.7.1`
- `dtoa-short 0.3.5`
- `selectors 0.42.0`

对应源码可按包名与版本从 crates.io 获取（`https://crates.io/crates/<name>/<version>`，例如 https://crates.io/crates/cssparser/0.38.0 ），也可在构建时通过 Cargo 缓存取得。净书阁未修改这些依赖；如后续修改其源文件，须按 MPL-2.0 要求公开修改后的源文件。boko 官方源码归档保存在 `source/boko-0.6.0-source.tar.gz`。
