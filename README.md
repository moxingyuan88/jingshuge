# 净书阁 JingShuGe

> 面向中文小说的电子书整理工具：TXT / EPUB / DOCX → EPUB / AZW3 / KFX，支持分章分卷、逐条复核与 CLI 批量处理。

[![License](https://img.shields.io/badge/license-GPL--3.0--or--later-a8322a.svg)](#开源与授权)
[![Platform](https://img.shields.io/badge/platform-Windows%2010%2F11%20x64-4a6fa5.svg)](#已知限制)
[![Version](https://img.shields.io/badge/version-1.1.9-6b7a58.svg)](#)

从网上下载的 TXT 小说，最常见的情况是**每一卷重新从 001 开始编号**。绝大多数工具遇到这种书会
整本切不开、或者切出几百个只有一章的「卷」。净书阁按「**位置 + 编号 + 上下文**」三条一起判定：
编号只是标签，位置才是证据。切出正确的卷/章之后，再排成 **EPUB / AZW3 / KFX**。

界面六步：**选择文件 → 章节分卷 → 清理正文 → 书籍信息 → 排版 → 导出**；命令行支持批量处理。

![净书阁 1.1.9：把小说整理成好读的电子书](docs/github-preview.png)

---

## 它解决什么

| 痛点 | 净书阁的做法 |
|---|---|
| 分卷书整本失败 | 卷边界优先看卷标题行（含 `【第X部 卷名】` 这种带方括号的写法），没有就看「编号回到 1」；识别不准还能在第 2 步手动改卷名、设卷首 |
| 广告 / 分隔线 / 重复页眉混在正文 | 逐条列出来，**每一条都能单独改回「保留」**，不是一键全删 |
| 章节看不清哪句被删了 | 第 3 步可以切成「逐行并排」：左边原文逐行（清掉的标红）、右边处理后，点哪行改哪行 |
| 排版难看 | 字号 / 行高 / 左右边距 / 首行缩进 + 三档预设；五款内置中文字体 + 自定义导入；同一屏里能看简繁和字体的实时效果 |
| 封面要么没有、要么难看 | 「封面」可以拖图 / 点选 / Ctrl+V；「生成封面」按八款版式 × 五套配色现画一张（山河远照、线装、素笺……） |
| 只有图形界面、没法批处理 | 命令行 `jingshuge-CLI.exe` + `--batch --jobs` 并发批量，界面仍是单本（有意为之） |
| 已经有 EPUB / Word 稿想重排 | EPUB 按自带 nav/ncx 目录还原卷章、元数据与封面继承；DOCX 按标题样式直接当章名 |

## 数字（这些都有回归脚本兜底）

| 指标 | 结果 |
|---|---|
| 真书调校 | **91 本**（起点），规则逐条对着原文改；每条判据在代码里都注明了「哪本书、什么现象」 |
| 全量回归 | **7,714 本**中文小说语料：**0 崩溃、0 章数下降**，11 本章数上升逐本核验为「真章回收」 |
| 自动化验收 | 全素材且不跳过测试时 **1,581 项** = 源码级 **1,050**（25 套）+ 界面 e2e **531**。源码级入口会对缺素材套件显式 SKIP、对部分素材套件报告部分通过；e2e 的真书专属组在语料不符合前提时显式 SKIP。 |
| 安装包 | **39.0 MB**（装完约 122 MB，含五款内置字体；无数字签名，见「已知限制」） |
| 代码规模 | 约 **1.2 万行**：界面 + 引擎 + 打包器 JS ≈ 1.04 万行（`源码/src`）、命令行 ≈ 2.3 千行（`源码/tools`）、Rust 壳 ≈ 1.1 千行；**零前端框架** |

## 功能

- **输入**：TXT（GBK / GB18030 / Big5 / UTF-8 / UTF-16 自动识别）、EPUB（EPUB2 / EPUB3）、DOCX（Word 2007+，标题样式当章名）
- **输出**：EPUB 3（nav + NCX 双目录）、AZW3、KFX
- **分章**：`第X章/回/节/话`、`001 标题`、`章一 标题`、`卷一 第1回`、`Chapter N`、`Part.N`、
  `【第X章】`、罗马卷号 `Ⅰ–Ⅻ`、`第X幕/夜/折`、古籍体例（纪 / 传 / 志 / 表 / 世家）、无编号短标题兜底
- **分卷**：`第X卷/部/篇/集`、`卷X`、`X之卷`、`【第X部 卷名】`、上/中/下卷、卷名与章名同行、书末番外成卷
- **清理**：整行广告、分隔线、重复页眉（删掉并接句）、空标题并段、编号跳号提示；圈码批注转章末注；重复章合并；诗词韵文识别；**每条广告显示命中的是哪条规则**；设置里可加自己的广告词与白名单（整行原文），误删的行在第 3 步点「以后都保留」即可
- **排版**：字号 60–200%、行高 1–3、边距 0–4em、缩进 0–4em；嵌入 ttf/otf/woff/woff2；追加自定义 CSS；简繁转换（卷名章名正文）
- **插图**：EPUB 输入时正文插图不丢，「这里有一张图」以占位段保留、随章搬走
- **封面**：拖图 / 点选 / Ctrl+V 自动压到 1200×1800；八款自绘版式 × 五套配色；EPUB 输入自动继承原封面
- **命令行**：`--inspect` 体检、`--json` 机器可读、退出码 0/1/2、`--batch --jobs` 并发批量、`--volume` 手动卷首
- **历史记录**：每本书转完都留一条（章数、字数、验收结论、导出位置），明细在 `~/.jingshuge/reports/<id>.json`
- **成品验收**：转完自动拆开查 13 项（mimetype / OPF / 坏链 / spine / nav+NCX / XHTML / 图片字体文件头 / 封面），结论进历史记录，成品旁边不放侧车文件
- **检查更新**：关于页一行入口，点一下才联网（一周最多一次，可在设置里关），有新版只给提示 + 打开下载页，**不自动下载安装**

## 快速开始

### 图形界面

1. 下载 [最新 Release](https://github.com/moxingyuan88/jingshuge/releases/latest) 中的 Windows x64 安装包（约 39 MB）
2. 首次运行会被 SmartScreen / 杀软拦一下（无签名），选「更多信息 → 仍要运行」
3. 拖入 TXT / EPUB / DOCX → 看章节分卷 → 处理问题项 → 填书名作者封面 → 排版 → 导出
4. 默认输出到 `桌面\电子书`（旧位置 `D:\电子书` 已弃用，配置里遇到会自动改用桌面）
5. 覆盖安装不会丢历史与设置（都在 `%USERPROFILE%\.jingshuge`，不在安装目录）

### 命令行

```bat
:: 先体检：几卷几章、有没有切歪
jingshuge-CLI.exe "D:\书\书名.txt" --inspect --chapters --json

:: 转换
jingshuge-CLI.exe "D:\书\书名.txt" --fmt epub --out "D:\书库"

:: EPUB 输入 → Kindle 格式（按原书目录还原卷章）
jingshuge-CLI.exe "D:\书\书名.epub" --fmt azw3 --json

:: 批量（清单 JSON，每本可带自己的卷名 / 封面 / 排版）
jingshuge-CLI.exe --batch 清单.json --jobs 4
```

带 `--json` 时 stdout 只有 JSON；失败时是 `{"ok":false,"错误":"…"}`。原文件（TXT / EPUB / DOCX）只读不写。

## 它是怎么做的

```
TXT ──► 编码探测 ──► 切行 ──► 分卷 ──► 分章 ──► 清理 ──► 卷/章结构 ──┐
EPUB ─► 解包 ──► nav/ncx 目录还原 ──► 段落抽取 ──────────────────────►│
DOCX ─► 解压 document.xml ──► 按 w:p 切段（标题样式当章名）─────────►│
                                                                    ├─► EPUB 打包器（手写 ZIP + OPF3 + nav + NCX）
                                                                    └─► boko（Rust）──► AZW3 / KFX
```

- **解析引擎** `src/engine.js`：纯函数，无 DOM 依赖，浏览器与 Node 共用同一份。界面和命令行不是两套实现。
- **EPUB 打包** `src/epub.js`：零依赖手写 ZIP（mimetype 首项不压缩）、OPF 3.0、nav + NCX 双目录、CSS 参数化。
- **EPUB 读取** `src/epub-in.js`：零依赖解包（`DecompressionStream`），读 nav（EPUB3）/ ncx（EPUB2），
  一篇文件多章按 `id` 锚点切段，卷页不算章。
- **DOCX 读取** `src/docin.js`：复用同一套解包器读 `word/document.xml`，`w:pStyle` / `w:outlineLvl` 当章名提示，不经正则猜。
- **自绘封面** `src/cover-art.js`：八款版式 × 五套配色，直接绘制到画布，无外部素材。
- **Rust 壳** `src-tauri`：文件 IO、导出落盘、历史与配置；Kindle 格式交给 boko。
- **三个宿主同一套逻辑**：Tauri 界面、Node 命令行、验收用的原型服务，都 `import ../src/*.js`，没有副本。

为什么不用「通用」解析：中文网络小说的章节标题没有规范，实体书体例、抓取残留、卷章同行、每卷重编号
全都混在一起。这套规则是拿真书一本一本对着改出来的——**规则就是产品本身**。

## 构建

环境：Rust（MSVC 工具链）、Node 22（仅构建期用）、WebView2（Win10/11 自带）。

```bash
# 重打命令行版（Node SEA，产物在 源码/../命令行/）
cd 源码/tools && node build.mjs

# 打安装包（只打 NSIS；默认会连 MSI 一起打，要下 WiX）
cd 源码 && CARGO_BUILD_JOBS=6 cargo tauri build --bundles nsis
```

版本号只有一个真值：`源码/version.json`。改版本跑 `node 源码/tools/version.mjs --set x.y.z`，
它会把所有字面量一次改完（含 README 徽章与仓库根的更新源清单 `version.json`）；
`node 源码/tools/version.mjs` 反过来核对全部版本引用。

## 测试

```bash
node 验收脚本/run_all.mjs              # 25 套源码级：全素材 1,050 项（每套校验实际条数）
node 验收脚本/run_all.mjs --with-e2e   # 再加界面 e2e；真书专属组会检查语料前提
```

干净克隆没有真书和构建产物时，`run_all` 会让缺素材的套件**显式 SKIP**（缺素材退 2），
`batch_test` 按「缺料最低条数」部分通过，末尾汇总写明实际条数 —— 少跑的部分是预期，不是失败。

单跑某套：

```bash
node 验收脚本/check_tools.mjs      # 29 项：成品 exe 契约 / 三格式文件头 / sidecar 一致 / 版本号一致 / CSP 与命令面
node 验收脚本/regress_engine.mjs   # 48 项：20 本真书基线 + 27 条合成用例
node 验收脚本/ad_test.mjs          # 192 项：广告清理判据
node 验收脚本/notes_test.mjs       # 55 项：圈码批注 → 章末注
node 验收脚本/dup_test.mjs         # 26 项：内容级重复章合并
node 验收脚本/verse_test.mjs       # 72 项：诗词韵文
node 验收脚本/epub_in_test.mjs     # 47 项：EPUB 输入（缺参考成品时最低 23 项）
node 验收脚本/docx_test.mjs        # 34 项：DOCX 输入
node 验收脚本/img_test.mjs         # 45 项：正文插图 + 图片格式口径（SVG/AVIF）
node 验收脚本/font_test.mjs        # 32 项：内置字体嵌入
node 验收脚本/epub_check_test.mjs  # 29 项：成品验收（好成品 + 坏成品）
node 验收脚本/epub_toc_test.mjs    # 30 项：目录页 / 章顶导航
node 验收脚本/rules_test.mjs       # 43 项：自定义清理规则（含灾难性回溯拒绝，含嵌套分组）
node 验收脚本/metadata_test.mjs    # 29 项：元数据扩展
node 验收脚本/zh_test.mjs          # 28 项：简繁转换
node 验收脚本/sections_test.mjs    # 32 项：三级目录 + 自适应
node 验收脚本/guji_test.mjs        # 11 项：古籍体例 + 兜底切章
node 验收脚本/atomic_test.mjs      # 33 项：写盘原子性（中途强杀不留半截 / 占名失败不误删 / 历史坏文件备份）
node 验收脚本/unzip_guard_test.mjs # 19 项：解包上限（ZIP 炸弹四道闸）
node 验收脚本/proc_guard_test.mjs  # 12 项：外部进程超时与输出截断
node 验收脚本/zip_guard_test.mjs   # 4 项：ZIP 写出上限（65,535 条目）
node 验收脚本/proto_auth_test.mjs  # 8 项：原型服务访问控制（token / Origin / 目录白名单）
node 验收脚本/batch_test.mjs       # 62 项：并发 / 原子占名 / 排版 / 字体 / 历史内容指纹
node 验收脚本/update_test.mjs      # 72 项：检查更新（版本比较 / 双镜像 / 一周节流 / 安静失败）
node 验收脚本/version_test.mjs     # 58 项：版本号归一（含沙盒试跑 --set）
```

`run_all.mjs` 会把 `JINGSHUGE_HOME` 指到临时目录，并在跑前跑后给真实配置目录拍快照 ——
多出一条历史或明细就判红。**单跑任何一套也请先设 `JINGSHUGE_HOME`**，否则孤儿明细会落在你的真实目录里。

测试语料（7,714 本 / 3.3 GB）**不随仓库分发**。真书路径通过环境变量 `JSH_BOOK` / `JSH_BOOK2` /
`JSH_BOOKS_DIR` 或 `验收脚本/corpus.local.json` 提供；没有语料时脚本会报「缺素材」并以退出码 2 跳过，
不会甩堆栈（`run_all` 会把这种跳过显式列出来）。
界面 e2e 需要先起原型服务（它直接读 `源码/src`，没有副本）。分卷、问题项、逐条复核等组需要
包含《重塑千禧年代》目标卷名和章节的语料；不满足时这些组会显示 SKIP。原型服务只给开发和验收用，
必须显式带 `JSH_DEV=1` 启动，启动后把一次性 token 写进配置目录并注入页面：

```bash
JSH_DEV=1 JINGSHUGE_HOME=/tmp/jsh-dev node 原型服务/server.js   # 另开一个终端跑 e2e
```

## 开源与授权

本项目按 **GNU GPL-3.0-or-later** 发布，全文见 [`LICENSE`](LICENSE)，第三方组件声明见 [`NOTICE`](NOTICE)。

| 部分 | 来源 |
|---|---|
| 解析引擎、EPUB 打包 / 解包、DOCX 读取、命令行、界面、安装脚本 | **本项目自研** |
| AZW3 / KFX 写出 | [boko](https://github.com/zacharydenton/boko)（Rust，GPL-3.0-or-later） |
| 桌面壳 | [Tauri 2](https://tauri.app/)（MIT / Apache-2.0） |
| 格式规范参考 | [calibre](https://calibre-ebook.com/)（GPL-3）、[kfxlib](https://www.mobileread.com/forums/showthread.php?t=291290) |
| EPUB 校验（仅测试） | [epubcheck](https://github.com/w3c/epubcheck)（BSD-3-Clause） |

> **为什么 Kindle 格式不自己写**：AZW3（KF8）要生成 skeleton / fragment / INDX 索引表，写歪了真机打不开；
> KFX 目前只有 boko 做到「不需要 Kindle Previewer」。这两块复用成熟实现是工程取舍，不是能力缺口。
> **长期策略就是跟随 boko，不自研 Kindle 格式**——把精力留给分章规则和 EPUB 链路。

**本仓库不包含任何书籍内容**，也不包含测试语料。请只转换你合法拥有的文本。

## 已知限制

- **MOBI 做不了**：boko 明确拒绝，亚马逊也已废弃（2021 起 Kindle 不再收 MOBI）
- **KFX / AZW3 依赖 boko**：非自研，但已编译进安装包，用户无感
- **EPUB 输入的正文插图会搬，但 GIF 动图只留首帧**；DRM 加密的 EPUB 读不了；ZIP64 结构的包不支持
- **PDF 输入还没做**；`.doc` 老格式只提示另存为 `.docx`
- **界面一次一本**（有意为之）；批量只走命令行
- **Windows only**（Tauri 壳 + NSIS 安装包）；安装包无数字签名，首次会被拦一下
- **检查更新只提示、不自动装**：要自动下载安装得引入签名密钥，1.0 不做
- 极少数真无章节标记的书（如纯语录体）只能切出十几段，界面会用红字拦住而不是假装成功
- **v1.1.1 的 tag 在清理构建产物时被移动过**（历史重写所致），该版本已发布的安装包不受影响

## Roadmap

- [x] TXT 分章引擎（91 本调校）+ 7,714 本全量回归
- [x] 排版可调 / 嵌入字体 / 自定义 CSS / 简繁转换
- [x] 命令行 + 并发批量
- [x] EPUB 输入（按自带目录还原）、DOCX 输入
- [x] 成品结构验收（13 项 + 报告进历史 + `--verify`）
- [x] 自定义清理规则、元数据扩展、三级目录 + 自适应、古籍体例
- [x] 正文目录页 + 章顶导航
- [x] 八款自绘封面 × 五套配色（山河远照 / 线装 / 素笺…）
- [x] 逐行并排复核（原文与处理后逐行对照，点行即改）
- [x] 设置抽屉（输出 / 外观 / 新书默认 / 清理默认 / 数据五组全局默认）
- [x] 检查更新（查版本 → 给说明 → 打开下载页；一周最多一次，可关）
- [x] 1.0.0：六步流程收口、版本号归一为单一真值
- [x] 1.0.1：更稳的导出写盘与历史记录（重名不误删、坏记录自动备份、界面与命令行同时导出不打架）
- [x] 1.0.2：打开来源不明的 EPUB / DOCX 更安全（解压有上限、卡住会自动中止）+ 大书操作更跟手
- [x] 1.1.0：导出更省内存、图片格式更全（SVG / AVIF）、更新与打开位置更克制 + 界面美术与动效
- [x] 1.1.1：复审整改 —— 修回被误改的标点判据、解包上限按真实解压字节计（条目上限 4000→20000）、
  封面按真实格式写、历史锁归属与内容指纹、输出目录与外部链接白名单、危险正则识别更全
- [x] 1.1.2：目录白名单改按规范化 + 真实路径比较（`..` / `\\?\` / 目录联接都拦得住）、嵌套危险正则一并拦截、
  批量历史补内容指纹、内容指纹改流式、版本核对纳入更新源清单，并从仓库历史里清掉约 355 MB 构建产物
- [x] 1.1.3：关于页加 GitHub 仓库入口；界面右键不再弹系统菜单（输入框照常可复制粘贴）、
  前端权限面收窄到 10 条自研命令
- [x] 1.1.4：广告清理减少正文误删、扩展水印识别，设置中支持自定义广告词与整行白名单
- [x] 1.1.5：修复拖入文件重复读取；回归覆盖，完整源码与界面验收通过
- [x] 1.1.6：逐条复核清理结果、新增横排山水封面、修复大预览切换字体，调整导出和历史报告布局
- [x] 1.1.7：设置分组、系统文件夹选择、主题与连续点击优化，调整分卷和清理导航，重绘青绿山水、墨竹及完成提示
- [x] 1.1.8：改进 EPUB 多层目录与自定义分卷读回、文件名信息识别和封面样式；保留独立章末标记
- [x] 1.1.9：修复网页推广标题误切章节、正文水印漏清和 EPUB 封面误报正文插图缺失；补全对应回归判定
- [ ] PDF 输入（需要坐标聚类 + 跨页重复行剔页眉）
- [ ] 自动更新（签名密钥 + 覆盖安装；私钥不能进仓库）

## 致谢

- [boko](https://github.com/zacharydenton/boko) —— 没有它就没有 AZW3 / KFX
- [Tauri](https://tauri.app/) —— 让 35 MB 的安装包成为可能
- [calibre](https://calibre-ebook.com/) / [kfxlib](https://www.mobileread.com/forums/showthread.php?t=291290) —— 格式规范的公开资料
- [OpenCC](https://github.com/BYVoid/OpenCC) —— 简繁转换的字表底子
- 以及那些「切不开」的书：每一条规则背后都有一本具体的书
