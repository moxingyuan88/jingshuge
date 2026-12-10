# 源码 · 给 AI 的约定

完整背景在上一级 `AGENTS.md` 与 `交接文档.md`，这里只写改代码时最容易踩的几条。

> **工作风格（用户授权）**：界面不是写死的，测试阶段可大胆调布局/文案/交互，多尝试别循规蹈矩，用户看效果、不对会说。
> 文档里「说死」的早期约定不是铁律，可调整。**真硬边界**：GPL 致谢不能删、MOBI 做不了、GUI 保持单本、改 engine.js 必跑回归 46 + 随机抽几十~上百本抽查（出问题且修了才跑 7714 全量，F:\zxcs）、别覆盖 baseline。
> 测试一律 `JINGSHUGE_HOME` 隔离 + 还原 outDir，真实默认输出 `桌面\电子书`。详见上一级 `AGENTS.md`。

## 两个 exe 别搞混

| 文件 | 是什么 | 谁用 |
| --- | --- | --- |
| `净书阁.exe` | Tauri 图形界面（本 crate 编出来的） | 人双击 |
| `jingshuge-CLI.exe` | Node SEA，`tools/` 打包 | AI、脚本（命令行） |

`净书阁.exe` 的入口做过分流（`src-tauri/src/main.rs` 末尾）：

- 带任何参数 → 原样转交同目录 `jingshuge-CLI.exe`，**不建窗口**；
- 不带参数、stdout 被管道/文件接管 → 打印指引，退出码 1，**不建窗口**；
- 不带参数、stdout 是控制台或空 → 开界面；
- `--gui` 强制开界面。

（MCP 服务与 `--link-ai` 自动写客户端配置已在第八棒整体移除，不要再加回来。）

改这段时别破坏三条：`--json` 输出不能被多余文字污染；GUI 双击仍然正常开窗；
转交后退出码要跟子进程一致。

## 引擎只有一份

`src/engine.js` 同时被界面（`app.js`）、命令行（`tools/lib.mjs`）加载。
改解析规则只改这一份，改完两边都要回归，别在 `lib.mjs` 里复制逻辑。

## 验收与打包

```bat
node 验收脚本/check_tools.mjs        命令行自检（26 项）
node 验收脚本/regress_engine.mjs     引擎回归（46 项）
node 验收脚本/batch_test.mjs         命令行批量（60 项；JSH_EXE 可切成品 exe）
node 验收脚本/font_test.mjs          字体/内置字库（32 项）
node 验收脚本/e2e_suite.mjs          界面 e2e（279 项；需原型服务 127.0.0.1:8777）
node tools/build.mjs                 打 jingshuge-CLI.exe + 放进 src-tauri/binaries
CARGO_BUILD_JOBS=6 cargo tauri build --bundles nsis   出安装包（MSI 会因中文代码页报错，别打）
```

`src-tauri/binaries/` 里的 sidecar（约 88 MB）是编译前提，不要删。

## 内置字体（T8）

`源码/fonts/` 是五款内置字体的母本（子集化、沿用原厂名，含 OFL.txt）。改字体只改这里，
`node tools/build.mjs` 会同步到 `命令行/fonts/` 和 `src-tauri/fonts/`（安装包 resources）。
界面用 Rust `read_font` 读，命令行按 exe 同级 `fonts` 找；**不要把它放回 `src/`**（会被前端资源再嵌一份）。

**界面预览的字体走 `blob:` URL**，所以 `src-tauri/tauri.conf.json` 的 CSP 里
`font-src 'self' data: blob:` 不能删：删了以后界面照样能选字体、也能导出（导出走字节，不经 blob），
但预览永远回落到系统字体 —— 而且字体名、体积、`getComputedStyle`、`document.fonts.check()` 全部显示正常，
在浏览器（原型服务）里也复现不出来。`check_tools` 有一项守着这条 CSP。
