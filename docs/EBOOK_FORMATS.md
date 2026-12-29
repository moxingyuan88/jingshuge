# 电子书导入与 EPUB 3 / AZW3 / KFX 导出

## 处理范围

`crates/engine/src/ebook.rs` 提供电子书导入与 EPUB 生成；`crates/engine/src/boko.rs` 通过编入引擎的 boko 0.6.0 库提供 AZW3/KFX 转换。调用方负责选择文件、复核与清理、重新解析最终文本，以及安全写出成品。

- `ebook::import(path)` 只读打开 EPUB 或 DOCX，返回提取后的 UTF-8 正文（含内部图片锚点与表格分隔标记，纯文本书稿可直接传给 `structure::parse_book`）。扩展名不区分大小写，路径可含中文和空格。`ebook::import_checked(path)` 另返回与锚点顺序一致的图片信息、行级富样式/链接/脚注旁表与原书书目元数据（EPUB 另含目录树、原书样式表和封面），供工作流导出与重导入使用。
- `ebook::epub(text, book, title)` 接受书稿、由这份书稿生成的 `BookStructure` 和书名，返回内存中的 EPUB 3 字节。编辑正文后必须用新文本重新分章。导出会检查行号、UTF-8 字节边界及范围连续性，无法单靠范围识别所有等长改字。

### EPUB 输入

1. 从 `META-INF/container.xml` 优先选取 OEBPS package，缺少类型声明时回退到首个 rootfile。按 spine 阅读顺序跳过 `linear="no"` 及非文字资源。
2. 支持符合 XML 语法的 XHTML、HTML 及 SVG 文字。保留段落、标题、列表、表格、换行、图片与内联文本。跳过导航、脚本、样式和注音标记里的辅助读音。常见 XHTML 空白、引号和破折号等命名实体由固定表转换。外部 XHTML 的普通段落会跨行内标签将相邻的 ASCII 空格、制表符或换行折叠为一个空格，忽略块级元素之间的排版缩进。全角空格、不换行空格、`pre` 内的空白与显式 `br` 换行（文本中记作 U+2028）会保留。导入时同时提取插图 token、原封面字节与富样式旁表（粗斜体、居中、引用、嵌套列表、表格单元格、脚注、链接锚点与 class/CSS 映射），并计算修订后的行映射；纯图片等提取不出文字的包直接报错。
3. 相对引用按包内目录解析（含子目录 `../`、UTF-8 百分号编码、片段和查询串）。从 nav 或 NCX 提取多级目录树 `SourceOutline`（卷分组、章、子小节层级），按包内路径对齐正文；导出时默认沿用该目录树，未用目录锁定时回退共享分章规则。桌面、Android 与 CLI 的 `review`/`structure`/`export` 共用这条导入入口。

### DOCX 输入

优先读取 `_rels/.rels` 指定的主文档（拒绝外部模式的 OfficeDocument 关系并回退 `word/document.xml`）。根关系文件缺失时尝试 `word/document.xml`。按主文档顺序拼接分散在不同格式片段中的文字，保留普通段落、表格单元格内的段落、超链接显示文字、正文制表符与显式换行（`<w:br/>`/`<w:cr>` 记作段内软换行，导出为 `<br/>`；分页/分栏换行分段）。忽略段落格式中的制表位、注音的辅助读音、修订中已删除或移走的文字和域指令。`mc:AlternateContent` 按文档顺序只取第一份非空内容（含成功提取的插图锚点）；`Choice` 仅有空图形框、纯书签或空段时回滚其中间状态并继续尝试其他选择和 `Fallback`。包含 `altChunk` 的复合文档会提示先在 Word 中合并正文，不读取外部嵌入内容。

支持过渡版和严格版 Office Math 的线性公式，例如多个文字片段组成的 `2+3=5`。遇到分式、上下标、根式等依赖结构才能表达含义的公式，以及空公式或不能识别的公式结构，整书导入会中止并提示先在 Word 中改写为普通文本。图片形式的公式仍属于图片处理范围。

DOCX 读取 Heading 1–3、标题 1–3、outlineLvl 0–2 作为标题（未自带章号时加合成“第N章 ”前缀并计入章序号，分章按导入文本的普通分章规则，不读取 Word 导航窗格目录树），并读取标准脚注与尾注。导出 EPUB/AZW3/KFX（桌面、Android 与 CLI 共用同一富内容管线）时原位保留支持的插图与常用富结构：

- **插图原位与去重**：解析主文档 `.rels` 中的图片关系，支持包内未加密的 PNG、JPEG、GIF、WebP（按文件头识别格式，按真实后缀与 MIME 打包）。支持 `w:drawing`（`a:blip` 的 `r:embed`/`r:link`）与旧版 VML `w:pict/v:imagedata`（`r:id`/`r:relid`）。目标路径可含子目录、`..` 相对层级与 `%20` 等转义。段落内除图片外没有文字、制表符、换行或公式的插图独占一个图段；否则插图锚点留在文字中的原位置。多张图片按包内真实路径去重，同一图片多次引用只打包一份文件，每张 `<img>` 保留对应位置的替代文字（优先 `docPr` 的 `descr`/`title`、VML `imagedata` 的 `title`、再到 `docPr` 的 `name`）。
- **富样式与表格**：直接 run 格式的粗体/斜体（含 `bCs`/`iCs`、`w:val="0"` 或 `false`/`off` 关闭，并叠加 `pPr/rPr` 段落默认）、`jc=center` 居中、`pStyle` 为 Quote/BlockQuote/BlockText/IntenseQuote/引用/引文 的引用块；段落直接 `numPr` 列表（`numId>0`，`ilvl` 决定 1–16 层级；有 `numbering.xml` 时按 `numFmt` 区分有序/无序，`none` 不设列表）。表格按行输出，带 `tblHeader` 的行输出表头 `<th>`，其余输出 `<td>`；单元格内多段以空格连接、软换行转为空格，单元格内的粗斜体仍保留。
- **脚注、尾注与书签链接**：`footnotes.xml` / `endnotes.xml` 中无 `w:type` 或 `type="normal"` 的条目按脚注输出为 `<aside epub:type="footnote">`，正文 `footnoteReference` / `endnoteReference` 输出 `noteref` 链接并支持回跳；正文中未匹配的注 id 显示为 `〔注id〕` 纯文字，脚注/尾注正文行以 `〔注id〕` 开头。`bookmarkStart`/`bookmarkEnd` 记录的内部书签可被 `w:hyperlink w:anchor="..."` 指向，导出时重写到新页锚点；外部 URL 超链接与指向不存在书签的链接只保留文字，不输出死链。
- **默认与修订保护**：导出 EPUB/AZW3/KFX 时继承 `docProps/core.xml` 的书名（未显式指定时）、作者、译者、出版社、ISBN、主题、简介和语言（`dc:language` 缺失时默认 `zh`）。DOCX 不继承原封面，可通过界面封面设置或 CLI `--plan` 的 `cover` 指定封面。默认 `merge_lines=false`；插图行、含行内图的行、表格行、软换行所在行与富样式行不会被合并。导出 TXT 时插图写作 `[插图]`、表格单元格间写作制表符 Tab、软换行写作普通换行。含插图锚点的行受清理与手工修订保护（`lines` 显示为 `[插图]`，不能改行或作为接句/插入点），也不进清理建议。无插图与富样式的纯文本 DOCX 导出仍走逐行原样保留路径，回读文本一致。

### 当前限制

EPUB 输入导出 EPUB/AZW3/KFX（桌面、Android 与 CLI 一致）默认继承原封面（未自选封面时按原 PNG/JPG 字节写入）、插图二进制（原位引用并按包内路径去重打包）、原多级目录树、粗斜体/居中/引用/嵌套列表/表格/`<br/>`、脚注 `<aside epub:type="footnote">` 与 `noteref`，并重写内部链接锚点（外部 URL 和失效锚点降级为纯文本），同时继承未在计划中改写的书名、作者、译者、出版社、ISBN、主题、简介和语言。原书 CSS 默认不带入，开启 `preserve_source_css` 后写入清洗后的 CSS（剔除 `@import`、外部 `url()` 和 `!important`，上限 256 KiB）。带插图、富样式或 class 的页省略逐行 `data-jsg-lines` 标记，重导入按普通 XHTML 恢复富样式；插图所在行受保护，不可手工改删。原书多级目录在锁定期间保留原分组：章标题重命名同步改目录标签，手工切分的新章在正文成章但不改动原 nav 树拓扑，显式拆卷（`volume_starts`）或 `--plan` 的 `chapters` 清单则按新卷/清单生成目录。纯图片、固定版式或提取不出正文的 EPUB 明确拒绝。

DOCX 插图仅打包包内未加密 PNG/JPG/GIF/WebP；EMF、WMF、SVG、外链图片、缺失文件或非图片关系的绘图回退为替代文字或 `〔插图〕`，不写入图片包。列表只认段落直接 `numPr`（不展开 `styles.xml` 样式继承链自动编号），样式只认直接 run/段落格式（不完整解析 `styles.xml` 继承链，表格单元格内不设块级列表/引用/居中）。含复杂版式、分栏、文本框嵌套或特殊 DrawingML 结构的 DOCX 不保证完整还原；`layout.preserve_source_css` 的原书样式表仅 EPUB 输入有，DOCX 直接格式不受其开关影响。复杂 Office Math 公式与 `altChunk` 需要先改写或在 Word 中合并。请保留原件并检查章节顺序。

## EPUB 3 输出

- ZIP 首条为不压缩的 `mimetype`，内容为 `application/epub+zip`。其余条目使用 Deflate，包含 OCF 容器、OPF 3.0、XHTML 阅读顺序、EPUB 3 导航、兼容旧阅读器的 NCX 和基础样式表。语言取书目 `metadata.language` 或继承的原书语言（未指定时默认中文），并写入书名、基于正文 SHA-256 的标识和 UTC 修改时间。
- 桌面导出计划可以额外提供书名作者以外的书目信息、ISBN、语言、分类、简介、PNG 封面、译者角色、卷首调整、字号、行高、页边距、首行缩进、嵌入字体、正文目录页、自定义 CSS 以及阅读器排版（`reader_layout`/`merge_lines`/`refresh_identifier`）。嵌入字体时会在 EPUB 内同时写入 `fonts/OFL.txt`（SIL OFL 1.1 全文与字体版权声明）并登记到 manifest。未提供或全零的默认计划保持旧导出行为；CLI 默认不携带该计划，可用 `--plan plan.json` 传入。封面 PNG 会校验块结构、CRC、IHDR 与 64 百万像素上限（桌面选择时同时完整解码，JPEG/WebP 会转为 PNG）；自定义 CSS 在解码转义和去除注释后拒绝 `@import` 与外部链接。
- 阅读器排版模式：空字符串/`preserve` 保持旧的 `pre-wrap` 与逐行 `<p>`；`standard`、`indent-css` 与 `no-indent` 使用面向阅读器的样式表与内联 `style`（两端对齐、`white-space:normal`、`word-break:normal`、`line-break:strict`、标题显式居中）。`standard` 会在正文行首加全角空格（首行缩进为 0 时默认 2 个，否则按十分之一 em 换算），`indent-css` 不插全角空格而把 `text-indent:2em` 写进每个 `<p>` 的内联样式并以同名 CSS 兜底，`no-indent` 不加缩进；三者都会去除源行首尾的空白，并不再追加 CSS `text-indent`。分卷 lead 页写入 `epub:type="part"`，没有 lead 的分卷生成独立 part 页。`merge_lines` 把连续非空原始行合并为段落：遇空行、上一行以句末标点（`。！？!?….`、右引号、右括号等）收尾，或下一行以全角空格、两个半角空格、制表符起首时另起段落，英文/数字相邻处补一个空格；`refresh_identifier` 将导出时间混入 `urn:sha256` 标识，便于阅读器刷新缓存。默认计划（旧行为）与 `no-indent` 模式的自身回读可逐字还原。
- EPUB 原书样式与富内容：EPUB 输入默认不合并段落（`merge_lines=false`），并用富样式渲染保留插图、粗斜体、居中、引用、列表、表格、脚注与链接锚点。`layout.preserve_source_css`（桌面“保留原书样式”开关与 CLI `--plan` 同名项，默认 `false`）开启后，把经清洗的原书 CSS（剔除 `@import`、外部 `url()` 和 `!important`，上限 256 KiB）按基础样式 → 原书 CSS → `custom_css` 的顺序写入 `style.css`，正文标签上的安全原书 `class` 也仅在开启时保留。
- 封面存在时额外写入 `cover.xhtml` 并置于 spine 首位（`data-jsg-skip="1"`，回读时跳过），OPF 中同时写入 `<meta name="cover" content="cover-image"/>` 与 `cover-image` 清单项；作者写入 `<dc:creator id="creator">` 并附加 `marc:relators` 的 `aut` 角色声明。
- 卷、章有独立导航目标。初卷之前的材料单列入口。卷章同行时，两级目标指向同页的不同锚点。没有识别出章节但含正文的书稿仍能按全文导出。长段在行间分页，分页不会新增目录章。
- 正文来自各卷前导区间和每章完整原文范围，按源顺序写入。标题行使用原始文本，导航标签使用结构中的卷名和章名。所有原文只在可见 XHTML 中写入一份。空行、制表符和缩进可保留，行末的 `data-eol` 属性区分 CR、LF、CRLF 和无尾换行。本程序回读自己生成且未被外部工具改写的 EPUB 时，按这些标记恢复换行。
- XML 特殊符号会转义。书名、卷章名或正文含 NUL 等 XML 1.0 禁止字符时，导出报出首个发现的码位并中止，由用户复核。导出本身不清理或删改正文。EPUB/DOCX 导入时内部图片锚点自带的 NUL 只用于定位插图，不计入 `inspect`/`structure` 的 `nul_character_count` 诊断，也不影响正常导出。空书名、空白书稿、区间断裂或结构与书稿长度不符也会报错。

## AZW3 与 KFX 输出

- 两种格式都先生成当前书稿与导出计划对应的 EPUB，再交给编入引擎的 boko 0.6.0（`crates/engine/src/boko.rs`，依赖声明见 `crates/engine/Cargo.toml`）转换。AZW3 是未加密的独立 KF8；KFX 是未加密的单文件 KDF/Ion KFX。输出不会伪装扩展名，也不包含 Amazon DRM。桌面、命令行与安卓共用这一条转换路径。
- 为兼容 boko 0.6.0 的 KFX 导航解析，送给 boko 的中间 EPUB 将卷前、卷和章目录目标改到首个正文元素锚点（`#chapter`），nav 与 NCX 同步修改；正常 EPUB 输出仍使用 `<body id="start">` / `#start`。合成两卷六章样例实测 KFX 目录从 6 项恢复为 9 项（卷前、卷、章两级）。
- 转换在内存中完成：`boko::Book::from_bytes(epub, Format::Epub)` 之后调用 `book.export(Format::Azw3|Kfx, &mut Cursor)`，不写临时文件、不启动子进程、不创建控制台窗口。boko 的导出是同步调用，因此进度只在开始转换前回报一次，转换期间无法中途取消。
- 只有以 `BOOKMOBI`（偏移 60）或 `CONT` 开头的非空结果才会被接受，且限制 512 MiB。成功后由现有 `persist_noclobber` 发布，因此最终目标路径只由净书阁写入。已有目标、源稿变化、修订守卫失败或发布冲突都不会留下半成品。
- 解析或转换失败时返回中文错误，不暴露内部细节；不再需要定位外部可执行文件，也没有 `JINGSHUGE_BOKO` 之类的覆盖入口。
- boko 0.6.0 为 GPL-3.0-or-later，关闭默认 `cli` 特性、保留 `parallel`；Windows 包在 `licenses/boko` 放入其许可、官方源码归档、固定文件清单、上方说明和依赖许可。EPUB 自身也会把 `dcterms:modified` 写为当前 UTC 时间（秒级），同一书稿在不同秒重复导出时 `output_hash` 与文件 SHA-256 可能不同（ZIP 条目时间戳固定为 1980-01-01），不能要求跨次逐字节可复现；boko 的 AZW3 写入时间戳同样会变化，不能用输出 SHA-256 要求逐字节可复现；KFX 在相同源 EPUB 下字节稳定。
- 外部格式兼容性仍有限：合成测试验证了文本与目录，未验证实体 Kindle、Fire、移动应用、旧固件和 KFX 长中文书冻结场景。KFX 仍属实验性格式，界面和说明均不应承诺所有设备表现一致；评估背景与待测矩阵见历史归档的 AZW3/KFX 输出评估报告。

## 资源与路径保护

ZIP 条目只在内存中读取，不解压到用户目录。正文引用越出压缩包根目录、指向外部主文档或使用外部 URI 时会拒绝处理。普通网页链接、图片及外部样式不会联网获取。拒绝重复条目名，不执行脚本，不加载外部实体。可忽略标准 HTML 文档类型声明，自定义 DTD 和内部实体声明被拒绝。

| 项目 | 阶段上限 |
| --- | --- |
| 输入文件与输出 EPUB | 各 256 MiB |
| EPUB 压缩包条目、输入阅读顺序项、目录项 | 各 60,000 项；DOCX 压缩包仍为 20,000 项 |
| 单个被读取或写出的包内文件 | 64 MiB |
| 累计解压读取量或写出前各条目大小总和 | 256 MiB，重复读取仍计入 |
| 嵌入字体 / 自定义 CSS | 字体 32 MiB；CSS 64 KiB |
| 纯文本 | 128 MiB UTF-8，最多 4,194,304 行 |
| AZW3/KFX 中间 EPUB 与转换输出 | 中间 EPUB 沿用 128 MiB 正文上限；转换输出 512 MiB |
| 单个 XML 文档 | 1,500,000 个节点，非空元素嵌套最多 32 层 |
| 导出单行及单个标题 | 正文单行 8 MiB，书名、卷名或章名各 4096 个 UTF-8 字节 |

输入 XML 支持 UTF-8 和带 BOM 的 UTF-16，压缩格式支持 Store 与 Deflate。解压同时核对声明大小和实际读取量，深度检查先于递归 XML 解析。上限用于保护当前内存实现，不代表峰值内存占用。加密、损坏或不支持的必需资源会使整书导入失败。

## 合成验证

验证只使用仓库内的合成 EPUB、DOCX 和 TXT 夹具，以及临时目录中的随机测试数据。

外部来源核验、逐书结果、输入文件哈希和源文件路径不写入仓库文档。需要进行本机只读核验时，结果保存在被 Git 忽略的 `target/` 子目录，并只在本机查看。发布前通过文档敏感信息检查，避免把真实语料信息带入提交、截图或发布包。

在仓库根目录运行以下命令。测试仅使用内存中的合成 ZIP 和临时目录，不依赖真实小说、联网服务或外部阅读器。独立 EPUB 只读对照可复跑：

```powershell
python -B tool/check_external_text.py --cli target/release/jingshuge.exe "<EPUB 文件路径>"...
```

```powershell
cargo test -p jingshuge-engine ebook
cargo clippy -p jingshuge-engine --all-targets -- -D warnings
```

当前测试数以 `cargo test --workspace --locked` 输出为准。电子书测试覆盖默认兼容、元数据转义/角色/ISBN、布局单位与覆盖规则、TTF/OTF 内嵌、非法字体、自定义 CSS、正文目录页回读、阅读器排版/合并软换行/分卷 part 页/封面页与标识刷新，以及默认兼容；工作流测试核对元数据、排版、字体和目录页穿透导出链路，并验证 AZW3/KFX 输出签名、KFX 两级目录以及已有目标拒绝覆盖。原有中文路径、DOCX 关系与表格、兼容内容、EPUB 顺序、解压预算、导航锚点、混合换行和长书分页等用例继续保留。另用 W3C EPUBCheck 5.4.0 核验七份合成 EPUB；实体阅读器及多来源 EPUB/DOCX 的兼容性仍需单独验收。
