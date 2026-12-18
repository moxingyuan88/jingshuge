# 电子书导入与 EPUB 3 / AZW3 / KFX 导出

## 处理范围

`crates/engine/src/ebook.rs` 提供电子书导入与 EPUB 生成；`crates/engine/src/boko.rs` 提供 AZW3/KFX 的 sidecar 转换。调用方负责选择文件、复核与清理、重新解析最终文本，以及安全写出成品。

- `ebook::import(path)` 只读打开 EPUB 或 DOCX，返回可直接传给 `structure::parse_book` 的纯文本。扩展名不区分大小写，路径可含中文和空格。
- `ebook::epub(text, book, title)` 接受书稿、由这份书稿生成的 `BookStructure` 和书名，返回内存中的 EPUB 3 字节。编辑正文后必须用新文本重新分章。导出会检查行号、UTF-8 字节边界及范围连续性，无法单靠范围识别所有等长改字。

### EPUB 输入

1. 从 `META-INF/container.xml` 的首个 `rootfile` 找到 OPF。根据 manifest 解析 spine 中的引用，按阅读顺序读取，包括标记为 `linear="no"` 的补充内容。只读取引用到的正文资源，不按 ZIP 条目顺序拼接。
2. 支持符合 XML 语法的 XHTML、HTML 及 SVG 文字。保留段落、标题、列表、表格、换行、图片替代文字和内联文本。跳过导航、脚本、样式和注音标记里的辅助读音。常见 XHTML 空白、引号和破折号等命名实体由固定表转换。外部 XHTML 的普通段落会跨行内标签将相邻的 ASCII 空格、制表符或换行折叠为一个空格，忽略块级元素之间的排版缩进。全角空格、不换行空格、`pre` 内的空白与显式 `br` 换行会保留。自导 EPUB 有独立的逐行回读路径。
3. 相对引用按包内目录解析，可含 UTF-8 百分号编码、片段和查询串。片段仅用于定位所在文件，当前未按外部 EPUB 的 nav、NCX 或页内锚点重建原目录。提取出的纯文本继续走共享 Rust 分章规则。

### DOCX 输入

优先读取 `_rels/.rels` 指定的主文档。根关系文件缺失时尝试 `word/document.xml`。按主文档顺序拼接分散在不同格式片段中的文字，保留普通段落、表格单元格内的段落、超链接显示文字、正文制表符与显式换行。忽略段落格式中的制表位、注音的辅助读音、修订中已删除或移走的文字和域指令。`mc:AlternateContent` 按文档顺序只取第一份有可读文字的内容。`Choice` 仅有图形或空段时会继续尝试其他选择和 `Fallback`。包含 `altChunk` 的复合文档会提示先在 Word 中合并正文。

支持过渡版和严格版 Office Math 的线性公式，例如多个文字片段组成的 `2+3=5`。遇到分式、上下标、根式等依赖结构才能表达含义的公式，以及空公式或不能识别的公式结构，整书导入会中止并提示先在 Word 中改写为普通文本。图片形式的公式仍属于图片处理范围。

### 当前限制

输入以提取文字为目标。原书封面、图片二进制、CSS、字体、复杂表格布局、独立页眉页脚、脚注和尾注文件尚未迁移。Word 标题样式、自动编号和原书目录层级不会自动成为强制分章指令。图片中的文字需要另做 OCR。纯图片书稿若没有可提取文字，会明确提示。重排外部电子书时应在本机核对顺序、缩进、插图位置和附注，保留原件。

## EPUB 3 输出

- ZIP 首条为不压缩的 `mimetype`，内容为 `application/epub+zip`。其余条目使用 Deflate，包含 OCF 容器、OPF 3.0、XHTML 阅读顺序、EPUB 3 导航、兼容旧阅读器的 NCX 和基础样式表。包内标注中文语言、书名、基于正文 SHA-256 的标识和 UTC 修改时间。
- 桌面导出计划可以额外提供书名作者以外的书目信息、ISBN、语言、分类、简介、PNG 封面、译者角色、卷首调整、字号、行高、页边距、首行缩进、嵌入字体、正文目录页、自定义 CSS 以及阅读器排版（`reader_layout`/`merge_lines`/`refresh_identifier`）。嵌入字体时会在 EPUB 内同时写入 `fonts/OFL.txt`（SIL OFL 1.1 全文与字体版权声明）并登记到 manifest。未提供或全零的默认计划保持旧导出行为；CLI 默认不携带该计划，可用 `--plan plan.json` 传入。封面 PNG 会校验块结构、CRC、IHDR 与 64 百万像素上限（桌面选择时同时完整解码，JPEG/WebP 会转为 PNG）；自定义 CSS 在解码转义和去除注释后拒绝 `@import` 与外部链接。
- 阅读器排版模式：空字符串/`preserve` 保持旧的 `pre-wrap` 与逐行 `<p>`；`standard` 与 `no-indent` 使用面向阅读器的样式表与内联 `align`/`style`（两端对齐、`white-space:normal`、`word-break:normal`、`line-break:strict`、标题显式居中）。`standard` 会在正文行首加全角空格（首行缩进为 0 时默认 2 个，否则按十分之一 em 换算），`no-indent` 不加缩进；两者都会去除源行首尾的空白，并不再追加 CSS `text-indent`。分卷 lead 页写入 `epub:type="part"`，没有 lead 的分卷生成独立 part 页。`merge_lines` 把连续非空原始行合并为段落，遇空行分段（英文/数字相邻处补一个空格）；`refresh_identifier` 将导出时间混入 `urn:sha256` 标识，便于阅读器刷新缓存。默认计划（旧行为）与 `no-indent` 模式的自身回读可逐字还原。
- 封面存在时额外写入 `cover.xhtml` 并置于 spine 首位（`data-jsg-skip="1"`，回读时跳过），OPF 中同时写入 `<meta name="cover" content="cover-image"/>` 与 `cover-image` 清单项；作者写入 `<dc:creator id="creator">` 并附加 `marc:relators` 的 `aut` 角色声明。
- 卷、章有独立导航目标。初卷之前的材料单列入口。卷章同行时，两级目标指向同页的不同锚点。没有识别出章节但含正文的书稿仍能按全文导出。长段在行间分页，分页不会新增目录章。
- 正文来自各卷前导区间和每章完整原文范围，按源顺序写入。标题行使用原始文本，导航标签使用结构中的卷名和章名。所有原文只在可见 XHTML 中写入一份。空行、制表符和缩进可保留，行末的 `data-eol` 属性区分 CR、LF、CRLF 和无尾换行。本程序回读自己生成且未被外部工具改写的 EPUB 时，按这些标记恢复换行。
- XML 特殊符号会转义。书名、卷章名或正文含 NUL 等 XML 1.0 禁止字符时，导出报出首个发现的码位并中止，由用户复核。导出本身不清理或删改正文。空书名、空白书稿、区间断裂或结构与书稿长度不符也会报错。

## AZW3 与 KFX 输出

- 两种格式都先生成当前书稿与导出计划对应的 EPUB，再调用固定版本 boko 0.6.0（`third_party/boko/windows-x64/boko.exe`）转换。AZW3 是未加密的独立 KF8；KFX 是未加密的单文件 KDF/Ion KFX。输出不会伪装扩展名，也不包含 Amazon DRM。
- 为兼容 boko 0.6.0 的 KFX 导航解析，送给 boko 的中间 EPUB 将卷前、卷和章目录目标改到首个正文元素锚点（`#chapter`），nav 与 NCX 同步修改；正常 EPUB 输出仍使用 `<body id="start">` / `#start`。合成两卷六章样例实测 KFX 目录从 6 项恢复为 9 项（卷前、卷、章两级）。
- 转换在私有临时目录（`input.epub`、`output.azw3|kfx`）进行，标准输出与标准错误被抑制，Windows 下不创建控制台窗口。宿主每 80 毫秒轮询子进程并检查取消回调，默认超时 300 秒；取消、超时、boko 非零退出、未生成文件或签名不合法都会终止并清理。
- 只有以 `BOOKMOBI`（偏移 60）或 `CONT` 开头的非空结果才会被接受，且限制 512 MiB。成功后由现有 `persist_noclobber` 发布；boko 自身会覆盖目标，因此绝不会直接调用最终目标路径。已有目标、源稿变化、修订守卫失败或发布冲突都不会留下半成品。
- 转换依赖 `boko.exe` 与净书阁程序位于同一目录；源码树调试构建可自动搜索固定路径，正式构建只接受同目录或 `JINGSHUGE_BOKO` 指定路径，并在执行前校验固定字节数与 SHA-256。缺少组件或校验失败时返回中文错误。
- boko 0.6.0 为 GPL-3.0-or-later；Windows 包在 `licenses/boko` 放入其许可、官方源码归档、固定文件清单、上游说明和依赖许可。boko 的 AZW3 写入时间戳会变化，不能用输出 SHA-256 要求逐字节可复现；KFX 在相同源 EPUB 下字节稳定。
- 外部格式兼容性仍有限：合成测试验证了文本与目录，未验证实体 Kindle、Fire、移动应用、旧固件和 KFX 长中文书冻结场景。KFX 仍属实验性格式，界面和说明均不应承诺所有设备表现一致；评估背景与待测矩阵见历史归档的 AZW3/KFX 输出评估报告。

## 资源与路径保护

ZIP 条目只在内存中读取，不解压到用户目录。正文引用越出压缩包根目录、指向外部主文档或使用外部 URI 时会拒绝处理。普通网页链接、图片及外部样式不会联网获取。拒绝重复条目名，不执行脚本，不加载外部实体。可忽略标准 HTML 文档类型声明，自定义 DTD 和内部实体声明被拒绝。

| 项目 | 阶段上限 |
| --- | --- |
| 输入文件与输出 EPUB | 各 256 MiB |
| ZIP 条目及输入阅读顺序项 | 各 20,000 项 |
| 单个被读取或写出的包内文件 | 64 MiB |
| 累计解压读取量或写出前各条目大小总和 | 256 MiB，重复读取仍计入 |
| 嵌入字体 / 自定义 CSS | 字体 32 MiB；CSS 64 KiB |
| 纯文本 | 128 MiB UTF-8，最多 4,194,304 行 |
| AZW3/KFX 中间 EPUB 与转换输出 | 中间 EPUB 沿用 128 MiB 正文上限；boko 输出 512 MiB，默认转换超时 300 秒 |
| 单个 XML 文档 | 1,500,000 个节点，非空元素嵌套最多 32 层 |
| 导出单行及单个标题 | 正文单行 8 MiB，书名、卷名或章名各 4096 个 UTF-8 字节 |

输入 XML 支持 UTF-8 和带 BOM 的 UTF-16，压缩格式支持 Store 与 Deflate。解压同时核对声明大小和实际读取量，深度检查先于递归 XML 解析。上限用于保护当前内存实现，不代表峰值内存占用。加密、损坏或不支持的必需资源会使整书导入失败。

## 合成验证

## 独立来源核验与 sidecar 盘点（2026-12-16）

从仓库父目录发现此前已登记的 `EPUB电子书` 和 `EPUB电子书（测试）` 两个数据目录实际存在，共有 4 个 EPUB、合计 10,979,567 字节（分别约 7.9 MB、其余三个合计约 3.0 MB）。以 SHA-256 排序映射为 `EXT-EPUB-01..04`，本地只读读取且未复制源文件。输入集合 SHA-256 为 `dd578577fb47c3258c6ca684a17447e623ee62d064b3da9641aac17809452be4`；导出文本与独立 ZIP/XML spine 顺序抽取的非空白文本逐本完全匹配，4/4；导出前后源文件散列均未变化。匿名逐项摘要保存在 Git 忽略目录 `target/local-baseline/external-epub-check-dec16.json`，报告 SHA-256 为 `4d9b6db4129f58132972392056fea5a24e061d3305f37acd806dd27f86fc3b6c`。

四本 spine 项数分别为 30、30、31、1,414；各本都有 EPUB 3 nav 和 NCX，合计识别到 4 个 `linear="no"` 项。长 spine 案例也完成导出文本一致性核验。该检查比较阅读顺序中的可见文本，忽略空白差异；不核验 CSS 视觉布局、图片位置、脚注呈现或实体阅读器渲染。当前 4 本均为 EPUB，独立 DOCX 仍不可用；桌面候选 DOCX 属项目生成预览样例，未用作外部来源。

本次上游盘点确认 boko 0.6.0 为 Rust crate/CLI（Rust edition 2024、最低 Rust 1.91），支持 EPUB、KFX、AZW3、MOBI 输入，输出 KFX、AZW3、EPUB、Markdown，不再必须调用 Kindle Previewer。上游 Cargo.toml 与 LICENSE 均为 GPL-3.0-or-later。基于评估结论，净书阁现已固定接入 boko 0.6.0 Windows x64 sidecar：仓库 `third_party/boko` 保存官方二进制、官方 `source.tar.gz`、许可、上游说明和固定哈希清单；Windows 包在 `licenses/boko` 一并分发这些材料及自动收集的依赖许可。接入使用二进制 sidecar 而非 Rust 库，不改变项目的 Cargo 依赖；GPL 源码提供和依赖通知仍须随每次发布保持。完整的两条路线对比、自研工作量、许可与验证矩阵见历史归档的 AZW3/KFX 输出评估报告。参考：[上游 README](https://github.com/zacharydenton/boko/blob/master/README.md)、[Cargo.toml](https://github.com/zacharydenton/boko/blob/master/Cargo.toml)、[LICENSE](https://github.com/zacharydenton/boko/blob/master/LICENSE)。

代码级边界已由合成测试覆盖 spine 阅读顺序、EPUB 导航锚点限制、DOCX 段落/表格和公式拒绝等；独立来源 EPUB 文本顺序已有上述抽样证据。boko sidecar 接入新增真实 AZW3/KFX 合成输出测试，核对容器签名、KFX 卷前/卷/章目录与已有目标不覆盖；但仍未验证实体阅读器、设备上 KFX 显示/冻结、长中文书压力、取消/超时的人工演练和外机兼容。

在仓库根目录运行以下命令。测试仅使用内存中的合成 ZIP 和临时目录，不依赖真实小说、联网服务或外部阅读器。独立 EPUB 只读对照可复跑：

```powershell
python -B tool/check_external_text.py --cli target/release/jingshuge.exe "<EPUB 文件路径>"...
```

```powershell
cargo test -p jingshuge-engine ebook
cargo clippy -p jingshuge-engine --all-targets -- -D warnings
```

共享引擎现有 202 项测试（含 1 项 Windows boko sidecar 导出测试），CLI 现有 54 项测试。电子书测试覆盖默认兼容、元数据转义/角色/ISBN、布局单位与覆盖规则、TTF/OTF 内嵌、非法字体、自定义 CSS、正文目录页回读、阅读器排版/合并软换行/分卷 part 页/封面页与标识刷新，以及默认兼容；工作流测试核对元数据、排版、字体和目录页穿透导出链路，并验证 AZW3/KFX 输出签名、KFX 两级目录以及已有目标拒绝覆盖。原有中文路径、DOCX 关系与表格、兼容内容、EPUB 顺序、解压预算、导航锚点、混合换行和长书分页等用例继续保留。另用 W3C EPUBCheck 5.4.0 核验七份合成 EPUB；实体阅读器及多来源 EPUB/DOCX 的兼容性仍需单独验收。
