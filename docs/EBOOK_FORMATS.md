# 电子书导入与 EPUB 3 / AZW3 / KFX 导出

## 处理范围

`crates/engine/src/ebook.rs` 提供电子书导入与 EPUB 生成；`crates/engine/src/boko.rs` 通过编入引擎的 boko 0.6.0 库提供 AZW3/KFX 转换。调用方负责选择文件、复核与清理、重新解析最终文本，以及安全写出成品。

- `ebook::import(path)` 只读打开 EPUB 或 DOCX，返回可直接传给 `structure::parse_book` 的纯文本。扩展名不区分大小写，路径可含中文和空格。
- `ebook::epub(text, book, title)` 接受书稿、由这份书稿生成的 `BookStructure` 和书名，返回内存中的 EPUB 3 字节。编辑正文后必须用新文本重新分章。导出会检查行号、UTF-8 字节边界及范围连续性，无法单靠范围识别所有等长改字。

### EPUB 输入

1. 从 `META-INF/container.xml` 优先选取 OEBPS package，缺少类型声明时回退到首个 rootfile。按 spine 阅读顺序跳过 `linear="no"` 及非文字资源。
2. 支持符合 XML 语法的 XHTML、HTML 及 SVG 文字。保留段落、标题、列表、表格、换行、图片替代文字和内联文本。跳过导航、脚本、样式和注音标记里的辅助读音。常见 XHTML 空白、引号和破折号等命名实体由固定表转换。外部 XHTML 的普通段落会跨行内标签将相邻的 ASCII 空格、制表符或换行折叠为一个空格，忽略块级元素之间的排版缩进。全角空格、不换行空格、`pre` 内的空白与显式 `br` 换行会保留。自导 EPUB 有独立的逐行回读路径。
3. 相对引用按包内目录解析，可含 UTF-8 百分号编码、片段和查询串。从 nav 或 NCX 提取目录提示，按包内路径对齐正文，补充缺少的可识别卷章标题。提取出的纯文本继续走共享 Rust 分章规则。

### DOCX 输入

优先读取 `_rels/.rels` 指定的主文档。根关系文件缺失时尝试 `word/document.xml`。按主文档顺序拼接分散在不同格式片段中的文字，保留普通段落、表格单元格内的段落、超链接显示文字、正文制表符与显式换行。忽略段落格式中的制表位、注音的辅助读音、修订中已删除或移走的文字和域指令。`mc:AlternateContent` 按文档顺序只取第一份有可读文字的内容。`Choice` 仅有图形或空段时会继续尝试其他选择和 `Fallback`。包含 `altChunk` 的复合文档会提示先在 Word 中合并正文。

支持过渡版和严格版 Office Math 的线性公式，例如多个文字片段组成的 `2+3=5`。遇到分式、上下标、根式等依赖结构才能表达含义的公式，以及空公式或不能识别的公式结构，整书导入会中止并提示先在 Word 中改写为普通文本。图片形式的公式仍属于图片处理范围。

### 当前限制

外部 EPUB 及 DOCX 提取书名和作者，导出时可继承未指定的作者、出版社、简介及有效 PNG 封面。Word 读取 Heading 1–3、标题 1–3、outlineLvl 0–2 及标准脚注、尾注文件。正文图片保留替代文字或插图占位。重排不会复制原 CSS、正文图片二进制、复杂表格、任意嵌套目录或跨文件脚注跳转。请保留原件并检查章节顺序。

## EPUB 3 输出

- ZIP 首条为不压缩的 `mimetype`，内容为 `application/epub+zip`。其余条目使用 Deflate，包含 OCF 容器、OPF 3.0、XHTML 阅读顺序、EPUB 3 导航、兼容旧阅读器的 NCX 和基础样式表。包内标注中文语言、书名、基于正文 SHA-256 的标识和 UTC 修改时间。
- 桌面导出计划可以额外提供书名作者以外的书目信息、ISBN、语言、分类、简介、PNG 封面、译者角色、卷首调整、字号、行高、页边距、首行缩进、嵌入字体、正文目录页、自定义 CSS 以及阅读器排版（`reader_layout`/`merge_lines`/`refresh_identifier`）。嵌入字体时会在 EPUB 内同时写入 `fonts/OFL.txt`（SIL OFL 1.1 全文与字体版权声明）并登记到 manifest。未提供或全零的默认计划保持旧导出行为；CLI 默认不携带该计划，可用 `--plan plan.json` 传入。封面 PNG 会校验块结构、CRC、IHDR 与 64 百万像素上限（桌面选择时同时完整解码，JPEG/WebP 会转为 PNG）；自定义 CSS 在解码转义和去除注释后拒绝 `@import` 与外部链接。
- 阅读器排版模式：空字符串/`preserve` 保持旧的 `pre-wrap` 与逐行 `<p>`；`standard`、`indent-css` 与 `no-indent` 使用面向阅读器的样式表与内联 `style`（两端对齐、`white-space:normal`、`word-break:normal`、`line-break:strict`、标题显式居中）。`standard` 会在正文行首加全角空格（首行缩进为 0 时默认 2 个，否则按十分之一 em 换算），`indent-css` 不插全角空格而把 `text-indent:2em` 写进每个 `<p>` 的内联样式并以同名 CSS 兜底，`no-indent` 不加缩进；三者都会去除源行首尾的空白，并不再追加 CSS `text-indent`。分卷 lead 页写入 `epub:type="part"`，没有 lead 的分卷生成独立 part 页。`merge_lines` 把连续非空原始行合并为段落：遇空行、上一行以句末标点（`。！？!?….`、右引号、右括号等）收尾，或下一行以全角空格、两个半角空格、制表符起首时另起段落，英文/数字相邻处补一个空格；`refresh_identifier` 将导出时间混入 `urn:sha256` 标识，便于阅读器刷新缓存。默认计划（旧行为）与 `no-indent` 模式的自身回读可逐字还原。
- 封面存在时额外写入 `cover.xhtml` 并置于 spine 首位（`data-jsg-skip="1"`，回读时跳过），OPF 中同时写入 `<meta name="cover" content="cover-image"/>` 与 `cover-image` 清单项；作者写入 `<dc:creator id="creator">` 并附加 `marc:relators` 的 `aut` 角色声明。
- 卷、章有独立导航目标。初卷之前的材料单列入口。卷章同行时，两级目标指向同页的不同锚点。没有识别出章节但含正文的书稿仍能按全文导出。长段在行间分页，分页不会新增目录章。
- 正文来自各卷前导区间和每章完整原文范围，按源顺序写入。标题行使用原始文本，导航标签使用结构中的卷名和章名。所有原文只在可见 XHTML 中写入一份。空行、制表符和缩进可保留，行末的 `data-eol` 属性区分 CR、LF、CRLF 和无尾换行。本程序回读自己生成且未被外部工具改写的 EPUB 时，按这些标记恢复换行。
- XML 特殊符号会转义。书名、卷章名或正文含 NUL 等 XML 1.0 禁止字符时，导出报出首个发现的码位并中止，由用户复核。导出本身不清理或删改正文。空书名、空白书稿、区间断裂或结构与书稿长度不符也会报错。

## AZW3 与 KFX 输出

- 两种格式都先生成当前书稿与导出计划对应的 EPUB，再交给编入引擎的 boko 0.6.0（`crates/engine/src/boko.rs`，依赖声明见 `crates/engine/Cargo.toml`）转换。AZW3 是未加密的独立 KF8；KFX 是未加密的单文件 KDF/Ion KFX。输出不会伪装扩展名，也不包含 Amazon DRM。桌面、命令行与安卓共用这一条转换路径。
- 为兼容 boko 0.6.0 的 KFX 导航解析，送给 boko 的中间 EPUB 将卷前、卷和章目录目标改到首个正文元素锚点（`#chapter`），nav 与 NCX 同步修改；正常 EPUB 输出仍使用 `<body id="start">` / `#start`。合成两卷六章样例实测 KFX 目录从 6 项恢复为 9 项（卷前、卷、章两级）。
- 转换在内存中完成：`boko::Book::from_bytes(epub, Format::Epub)` 之后调用 `book.export(Format::Azw3|Kfx, &mut Cursor)`，不写临时文件、不启动子进程、不创建控制台窗口。boko 的导出是同步调用，因此进度只在开始转换前回报一次，转换期间无法中途取消。
- 只有以 `BOOKMOBI`（偏移 60）或 `CONT` 开头的非空结果才会被接受，且限制 512 MiB。成功后由现有 `persist_noclobber` 发布，因此最终目标路径只由净书阁写入。已有目标、源稿变化、修订守卫失败或发布冲突都不会留下半成品。
- 解析或转换失败时返回中文错误，不暴露内部细节；不再需要定位外部可执行文件，也没有 `JINGSHUGE_BOKO` 之类的覆盖入口。
- boko 0.6.0 为 GPL-3.0-or-later，关闭默认 `cli` 特性、保留 `parallel`；Windows 包在 `licenses/boko` 放入其许可、官方源码归档、固定文件清单、上游说明和依赖许可。boko 的 AZW3 写入时间戳会变化，不能用输出 SHA-256 要求逐字节可复现；KFX 在相同源 EPUB 下字节稳定。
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
