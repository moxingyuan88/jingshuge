# boko 0.6.0（固定版本）

净书阁以独立进程（sidecar）方式接入 boko 0.6.0，为桌面与命令行提供未加密的 AZW3/KFX 输出。boko 许可证为 **GPL-3.0-or-later**，与本项目同族；本目录同时保存上游源码归档与许可文本，随 Windows 包放入 `licenses/boko`。

- 上游仓库：https://github.com/zacharydenton/boko
- 发布页：https://github.com/zacharydenton/boko/releases/tag/v0.6.0
- 版本：0.6.0（release 标题 `0.6.0 - 2026-11-03`，发布日期 2026-11-04）
- 发布提交：`9ac23f67a51e6911125a78fc0f876c8367388f3d`
- 平台：Windows x64（其余平台的官方产物不随本仓库保存）
- 接入方式：净书阁生成 EPUB 后调用 `boko.exe convert -q <输入.epub> <输出.azw3|kfx>`；转换在净书阁的临时目录进行，成功后再由净书阁以不覆盖已有目标的方式发布。
- 目录兼容：送给 boko 的中间 EPUB 使用元素锚点（`#chapter` 指向卷前/卷/章的正文元素），以规避 boko 0.6.0 KFX 导出丢弃 `body#start` 目录项的问题。该中间 EPUB 只用于转换，不替代净书阁正常 EPUB 输出。

## 固定产物与校验

| 文件 | 字节 | SHA-256 |
| --- | ---: | --- |
| 官方 `boko-x86_64-pc-windows-msvc.zip` | 3,075,643 | `92c18c24c0abd9afcc2ce9d2a3c37839dafd455b23ebd332cc6b8c105b043681` |
| 解包后的 `windows-x64/boko.exe` | 7,138,304 | `7474ee0dfa5b2c5acc39f2b7ec46eae8331694e87056b0b294a0ac15cd1a92d5` |
| 官方 `source.tar.gz`（本目录副本） | 4,854,802 | `cedbd44d81447cbf04bbbf9e8df096e5eb5f6fdcb32d040088e51aa903f662da` |

- 下载地址：
  - https://github.com/zacharydenton/boko/releases/download/v0.6.0/boko-x86_64-pc-windows-msvc.zip
  - https://github.com/zacharydenton/boko/releases/download/v0.6.0/source.tar.gz
- 上游发布页同时提供 `.sha256` 附件；上表哈希为本仓库保存的原始文件实测值。
- `LICENSE`、`README.md`、`CHANGELOG.md` 来自官方 Windows 发行包，未改动。

## 升级约束

不要静默升级 boko。升级前须重新核对版本、源码归档、二进制哈希、GPL 义务、目录锚点规避方案和 AZW3/KFX 合成测试；升级后更新本文件与包内校验值。

## 依赖许可说明（MPL-2.0）

boko 0.6.0 的 Rust 依赖清单与许可文本随包放在 `licenses/boko/rust/` 与 `licenses/boko/supplements/`。其中 4 个依赖采用 **MPL-2.0**（文件级弱著佐权）：

- `cssparser 0.38.0`
- `cssparser-macros 0.7.1`
- `dtoa-short 0.3.5`
- `selectors 0.42.0`

对应源码可按包名与版本从 crates.io 获取（`https://crates.io/crates/<name>/<version>`，例如 https://crates.io/crates/cssparser/0.38.0 ），也可在构建时通过 Cargo 缓存取得。净书阁未修改这些依赖；如后续修改其源文件，须按 MPL-2.0 要求公开修改后的源文件。boko 官方源码归档保存在 `source/boko-0.6.0-source.tar.gz`。
