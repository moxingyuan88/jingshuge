# 净书阁 · AI 代理入口

本仓库是 Windows 桌面与 Android 的本地书稿整理工具：导入 TXT / EPUB / DOCX，复核清理建议，另存为 EPUB 3、AZW3、KFX 或 UTF-8 TXT。命令行与桌面端共用 `crates/engine`。本文件只写仓库内的开发约定；接手整包交接资料时，先读交接目录一级的 `AGENTS.md`（先读我），再回到本文件按任务进入对应文档。

## 先看哪里

- 命令行用法与导出计划 JSON：`docs/CLI.md`（`schema_version: 1`，未知字段会被拒绝；`--rules-file` 既可读逐行文本，也可读 JSON 规则包）
- 分章、清理与章号体检的实现边界：`crates/engine/ENGINE_RULE_COVERAGE.md`、`docs/ARCHITECTURE.md`、`docs/CLEANUP_RULES.md`
- 阅读器兼容与“目标阅读器”预设：`docs/READER_COMPATIBILITY.md`
- 构建、打包与签名：`docs/WINDOWS_INSTALLERS.md`
- 架构与维护约定：`docs/ARCHITECTURE.md`、`docs/MAINTAINABILITY.md`

## 找到可执行文件

- 安装版：`%LOCALAPPDATA%\Programs\jingshuge\jingshuge-cli.exe`。安装时会自动运行 `ai-setup`，把它加入用户 PATH 并注册 `App Paths`；卸载时自动撤回。免安装版可手动运行 `jingshuge-cli.exe ai-setup`（`--remove` 撤回）。同目录的 `txt2epub.cmd` 是等价别名，`txt2epub` 可代替命令名。
- 免安装包：解压目录下的 `jingshuge-cli.exe`。
- 源码：在仓库根目录运行 `cargo run -q -p jingshuge-cli -- --help`；或 `cargo build --release -p jingshuge-cli` 后使用 `target\release\jingshuge.exe`。
- `jingshuge-cli.exe` 与 `jingshuge.exe` 是同一个命令行程序的不同分发文件名；桌面 GUI 是同目录的 `jingshuge.exe`（安装版）。

## 常用命令

```powershell
jingshuge-cli.exe --help
jingshuge-cli.exe capabilities --json
jingshuge-cli.exe inspect --json "书稿.txt"
jingshuge-cli.exe review --json --text "书稿.txt"
jingshuge-cli.exe export --json --plan plan.json --out "成品.epub" "书稿.txt"
jingshuge-cli.exe export --apply-all --out-dir out --format epub "书稿.txt"
```

- `--json` 输出机器可读结果；退出码 0 成功、1 文件或输出失败、2 参数错误、130 取消。
- 批量导出可加 `--state-file` 与 `--resume`，详见 `docs/CLI.md` 的“批次状态与恢复”。
- 中文路径可直接使用；在 PowerShell 中给路径加引号。

## 目标阅读器预设

导出计划的 `layout.reader_profile` 可选 `generic`、`wechat`、`duokan`、`readest`。非 `generic` 时会套用该阅读器的段落、合段与目录页建议，并把推荐 CSS 追加在自定义 CSS 之前；用于修正手机阅读器的左右边距与段间距。桌面排版页与安卓排版卡片使用同一套推荐值。

## 约束

- 只用合成样书和示例路径；不要把真实书名、作者、正文、语料路径或本机私有配置写进测试、报告或提交。
- 会推送到 GitHub 的内容（代码、注释、文档、提交说明、发布说明）只用用户可见名称：不写内部代号（需求编号、审查条目编号、内部规则编号）、本机路径和具体交接目录名。
- 导出默认不覆盖已有文件；不要建议绕过 `persist_noclobber` 的流程。
- `apps/*/lib/src/rust/` 与 `apps/android/.../jniLibs/` 是同步产物，不要手改；改引擎后按 `tool/sync_shared_engine.ps1` 重新同步。
- 桌面端与安卓端的阅读器预设定义在 `packages/reader_profile`，CLI 的对应实现在 `crates/cli/src/commands/reader.rs`，修改时两处保持一致。
