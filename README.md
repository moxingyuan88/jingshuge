# 净书阁 V2

这是净书阁的全新 Flutter + Rust 重构项目。旧版继续保存在 `C:\Users\Administrator\Desktop\净书阁交接\jingshuge`，旧仓库当前提交为 `e35e6da6e55f32eee690331129cf373231c9ade4`。新旧项目相互独立，重构不会覆盖旧版。

## 产品方向

- Windows 桌面端优先，GUI 每次处理一本书。
- 批量处理通过独立 Rust CLI 完成。
- 发布安装版与免安装版，每种都提供含 CLI 和不含 CLI 的组合。
- Android 作为桌面版稳定后的后续平台，当前只保持 Rust 核心与平台无关。
- 界面采用清雅古典的视觉方向，保证长时间使用的可读性与操作效率。

## 技术结构

- `crates/engine` 放 Rust 业务核心。
- 后续 `crates/cli` 调用同一 Rust 核心处理批量任务。
- 后续 `apps/desktop` 放 Flutter 桌面应用，通过稳定 FFI 调用 Rust。
- 书籍语料和用户配置不进入代码仓库。

项目计划见 `docs/PROJECT_PLAN.md`。架构决策见 `docs/ARCHITECTURE.md`。语料使用方案见 `docs/DATASET_PLAN.md`。