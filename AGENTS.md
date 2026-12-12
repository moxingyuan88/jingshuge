# 净书阁 · 给 AI / 脚本与开发者的说明

这个项目有两个人格相同的入口：给人双击的**图形界面**，和给脚本 / AI 用的**命令行**。
两者的解析引擎是同一份代码，成品逐字一致。

---

## 一、只想用命令行转书（最常见）

**不要启动 `净书阁.exe` 的图形界面。** 它是给人双击的；在自动化里启动只会弹出一个关不掉的窗口，
然后调用超时。用命令行版 `jingshuge-CLI.exe`：

```bat
jingshuge-CLI.exe "D:\书\书名.txt" --inspect --json      体检：几卷几章、有没有切歪
jingshuge-CLI.exe "D:\书\书名.txt" --fmt epub --json      转换：出 EPUB
jingshuge-CLI.exe "D:\书\书名.epub" --fmt azw3 --json     EPUB 输入（按自带目录还原卷章）
jingshuge-CLI.exe "D:\书\书名.docx" --fmt epub --json     DOCX 输入（Word 2007+）
jingshuge-CLI.exe --help                                  全部选项
```

要点：

- 路径一律写绝对路径；
- 带 `--json` 时 stdout 只有 JSON，可直接解析；失败时 stdout 是 `{"ok":false,"错误":"…"}`；
- 退出码：`0` 成功 / `1` 参数用法错误 / `2` 文件找不到或转换失败；
- 体检加 `--chapters` 可拿全量章标题（每章带源文件行号），用来逐条核对目录；
- 同名文件不覆盖，自动存成 `书名(2).epub`；原文件只读不写；
- EPUB 输入：JSON 里 `源类型` = `epub`，按原书 nav/ncx 还原，`--volume` 无效（会在 `告警` 里说明）；
- DOCX 输入：`源类型` = `docx`，Word 标题样式直接当章标题，图片 / 脚注不搬、在 `告警` 里计数；
  `.doc` 与 `.pdf` 会明确报错让你换格式，不会读成乱码。

**MCP 服务已移除**，只保留命令行：`jingshuge-CLI.exe mcp` 会立刻退出并给中文指引。

手里只有 `净书阁.exe` 也能用：**带任何参数都会自动转交给同目录的命令行版、不开窗口**
（`净书阁.exe 书.txt --inspect --json` 一样有效）；只有不带参数时才开界面。

---

## 二、要改代码

### 先知道的三件事

1. **解析引擎只有一份**：`源码/src/engine.js`，界面与命令行共同加载。不要在别处复制逻辑。
2. **界面是普通脚本，不是模块**：`index.html` 依次加载 `app-core.js` … `app-shell.js`（9 个文件），
   共用同一个词法作用域 —— **顶层 `const`/`let` 不能重名**，重名就整页白屏。
   `app-core.js` 必须第一个、`app-shell.js` 必须最后（它的 `init()` 一加载就调用其他文件的函数），
   新增文件只能插在两者之间。
3. **两个 exe 别搞混**：`净书阁.exe` 是 Tauri 图形界面；`jingshuge-CLI.exe` 是 Node SEA
   （`源码/tools/build.mjs` 的产物，88 MB 左右，同时会拷一份到 `源码/src-tauri/binaries/` 当 sidecar）。

### 改完必须跑

```bat
node 验收脚本/run_all.mjs              :: 25 套源码级，全素材 944 项；自动用临时配置目录，逐套校验实际条数，跑完核对真实配置没被写脏
node 验收脚本/run_all.mjs --with-e2e   :: 再加界面 e2e，共 1441 项
```

缺真书 / 缺构建产物时，`run_all` 的预期是「**631 项 + 9 套显式 SKIP**」：
套件自己以退出码 2 声明缺素材就跳过；只有 `epub_in_test`（缺参考成品 42→18）
和 `batch_test`（缺 `jingshuge-convert` 62→59）会按清单里的「缺料最低条数」部分通过，
末尾用 `◐` 单独列出来。跑到最低条数以下、或某套有失败项，才判红。

它会自己把 `JINGSHUGE_HOME` 指到临时目录，并在跑前跑后给真实 `%USERPROFILE%\.jingshuge\` 拍快照 ——
多出一条历史或明细就判红。**单跑某一套时也请先设 `JINGSHUGE_HOME`**。

单跑常用几套（按改动范围挑）：

| 改了什么 | 跑哪套 |
|---|---|
| `engine.js`（切章 / 切卷 / 清理判定） | `regress_engine.mjs` **48** + 抽几十本真书 `--inspect` 比章数 |
| `epub.js` / `epub-in.js`（读写、正文插图、图片格式） | `img_test.mjs` **45**、`epub_in_test.mjs` **42**、`zip_guard_test.mjs` **4** |
| `docin.js` / `formats.js` | `docx_test.mjs` **34** |
| `cover-art.js`（自绘封面） | `e2e_suite.mjs` 里的「自绘封面」组 |
| 写盘（落盘 / 临时文件 / 历史 / 明细） | `atomic_test.mjs` **33** |
| 诗词 / 排版（`verseShape`、`markVerse`） | `verse_test.mjs` **72** |
| 字体 / 内置字库 | `font_test.mjs` **32** |
| 界面 / 排版 / 历史页 | `e2e_suite.mjs` **497**（需先起原型服务） |
| 代码结构（挪文件 / 合并函数） | `refactor_guard.mjs`（6 本成品逐条目哈希；改之前先 `--save` 存基线） |
| 命令行参数 / 成品契约 | `check_tools.mjs` **29**、`batch_test.mjs` **62** |
| 原型服务（开发用） | `proto_auth_test.mjs` **8**（token / Origin / 目录白名单） |

**跑 e2e 别和 cargo 编译之类的重活并行** —— 里面全是固定 `sleep` 和 `waitFor`，机器一忙就假红。

### 测试语料

仓库**不分发任何书籍内容**。依赖真书的套件（`check_tools`、`regress_engine`、`e2e_suite`、
`atomic_test`、`font_test`、`metadata_test`、`rules_test`、`zh_test`、`epub_*_test`、`refactor_guard`）
从两处找语料，找不到就打印「缺素材」并以退出码 2 结束（不甩 ENOENT 堆栈）：

```
环境变量：JSH_BOOK（长篇小说）/ JSH_BOOK2（中篇小说）/ JSH_BOOKS_DIR（一批 txt 的目录）
或文件  ：验收脚本/corpus.local.json  { "book": "…", "book2": "…", "booksDir": "…" }（不进仓库）
```

不依赖语料、任何机器都能跑的：`version_test` `update_test` `ad_test` `notes_test` `dup_test`
`verse_test` `docx_test` `img_test` `epub_in_test` `guji_test` `sections_test` `batch_test`。

界面 e2e 需要先起原型服务（它直接读 `源码/src`，没有副本）。原型服务只给开发和验收用，
必须显式带 `JSH_DEV=1` 启动；启动时生成一次性 token 写进配置目录并注入页面，所有 `/api/*` 都要带它：

```bat
set JINGSHUGE_HOME=%TEMP%\jsh-e2e
set JSH_DEV=1
node 原型服务/server.js
```

### 打包

```bat
node 源码/tools/build.mjs                              :: 打 jingshuge-CLI.exe + 放进 src-tauri/binaries
cd 源码 && set CARGO_BUILD_JOBS=6 && cargo tauri build --bundles nsis
```

只打 NSIS：MSI 会因为中文许可证在英文代码页报 `LGHT0311`。
版本号只有一个真值 `源码/version.json`；改版本用 `node 源码/tools/version.mjs --set 1.0.1`，
核对用同一条命令不带参数（会检查全部 18 处，含仓库根的更新源清单 `version.json`）。

打 tag 前的发布门禁：确认没有构建产物入库（1.1.1 就是这样把 ~355 MB 带进了 tag）——

```bat
git ls-files | findstr /R "target/ .build/ 命令行/fonts/"     :: 必须没有输出
```

真进了库就 `git rm -r --cached 源码/tools/convert-rs/target 源码/tools/.build 命令行/fonts`
（保留工作区文件），再提交；已经发布过的 tag 不要强推重写。

### 真硬边界（改之前先想清楚）

- **「关于」页的开源致谢不能删** —— GPL 合规要求，不是审美问题。
- **MOBI 不支持** —— 底层 `boko` 明确拒绝，且亚马逊 2021 起已不收。
- **图形界面一次只处理一本** —— 批量只走命令行，这是产品设计不是缺陷。
- **改 `engine.js` 必须跑回归 + 抽查真书** —— 规则是拿真书一本一本对着改出来的，
  一条放宽可能把别的书切碎。

### 界面预览的字体为什么走 `blob:`

`src-tauri/tauri.conf.json` 的 CSP 里 `font-src 'self' data: blob:` **不能删**。
删了以后界面照样能选字体、也能正常导出（导出走字节，不经 blob），但预览永远回落到系统字体 ——
而且字体名、体积、`getComputedStyle`、`document.fonts.check()` 全都显示正常，在浏览器里也复现不出来。
`check_tools.mjs` 有一项守着这条 CSP。
