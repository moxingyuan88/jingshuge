# 阅读器适配与实机验收

> 目标：导出的 EPUB / AZW3 / KFX 在主流阅读器导入后，目录、封面、元数据、正文对齐/缩进、字体嵌入、分卷页与缓存刷新表现稳定，避免“本机好看、放进阅读器体验差”。
>
> 状态：三套合成 EPUB 已通过 EPUBCheck 5.4.0；阅读器仍待实机验收。验收只用合成书稿/公开合成样张，不记录真实语料。

## 1. 阅读器验收矩阵

| 阅读器 | 重点验证项 | 已知关注点 | 状态 |
| --- | --- | --- | --- |
| 微信读书 | 书名/作者/封面识别（`dc:creator` 角色、`meta name="cover"`、`cover.xhtml`）；两级/分卷目录；两端对齐、首行缩进、段落间距；嵌入字体；改版后缓存刷新 | 外置 CSS 常被覆盖，行首全角空格会被丢弃：2.2.0 起该预设改用书内缩进，在每个 `<p>` 内联 `text-indent:2em`；`refresh_identifier` 刷新旧缓存 | 待验收 |
| 多看阅读 | 封面页与封面识别；内联 `style`、`white-space:normal`、标题居中；目录/锚点与正文目录页跳转；字体嵌入；旧书残留/重导入缓存 | `pre-wrap` 会破坏两端对齐；旧 `dc:identifier`/文件名可能命中缓存 | 待验收 |
| Readest | EPUB 3 XHTML 合法性、nav/NCX 两级目录、`epub:type="part"` 分卷页、内联样式、嵌入字体、可点击目录页、深色主题 | 新式阅读器对 EPUB3 结构更严格，需确认 `data-*`、`epub:type` 正常解析 | 待验收 |
| Kindle（AZW3 / KFX，经 boko 0.6.0） | 转换后的封面、两级目录锚点（`#chapter`）、正文对齐/缩进、嵌入字体、设备与 Kindle App 差异 | KFX 仍属实验性格式；实体设备与长中文书需单独验证 | 待验收 |
| 抽检：Apple Books / 静读天下 / Calibre | 封面与元数据、目录、注释/诗词样式、字体回退 | 作为每次输出改动的质量门禁 | 待验收 |

## 2. 合成样书与记录

运行 `python -B tool/reader_samples.py --cli target/release/jingshuge.exe --output target/reader-run --kindle`，输出路径须不存在。会生成三套 EPUB 及 375 像素预览、两种 Kindle 格式和 `验收记录.csv`。脚本验证两卷六章、清理结果、书目、封面声明、跳转锚点和残留。附加 `--epubcheck <epubcheck.jar 路径>` 可用 Java 逐本检查。Windows CI 固定校验工具版本及下载摘要。预览是静态文字近似，不代表阅读器实际渲染。

三套样书的 EPUBCheck 5.4.0 结果均为 0 错误、0 警告。标准版按 EPUB 3 规范使用内联 CSS 对齐，分组与首章共用目标时复用 NCX 播放序号。章顶链接优先返回正文目录，未生成正文目录时把导航文件列入非线性阅读顺序。

从标准版开始测试目录层级、章顶跳转、字体和注释。微信读书及多看遇到重复缩进时，对比无缩进版；缓存未刷新时更换标识及文件名。Readest 对比标准版与保留换行版的深色主题。Kindle 分别导入 AZW3、KFX，记录设备及应用差异。这些是验收步骤，尚未形成实测推荐。

每项记录设备、版本、导入方式、结果及合成截图。发现兼容问题时保留能复现的最小合成样例，调整设置或修复代码后复测。不得将真实书稿上传到阅读器服务。

## 3. 当前可用的兼容相关选项

- 排版：`reader_layout` 可选 `standard`（两端对齐 + 全角空格缩进）、`indent-css`（两端对齐 + 每个 `<p>` 内联 `text-indent:2em`）、`no-indent`（两端对齐无缩进）、`preserve`（保留换行的旧输出）；桌面默认 `standard`，微信读书预设使用 `indent-css`，CLI 可用 `--plan plan.json` 指定。
- 段落：`merge_lines` 合并软换行，空行、上一行以句末标点收尾或下一行带行首缩进时另起段落（适合被硬换行切断的文本）。
- 缓存：`refresh_identifier` 在 `urn:sha256` 标识中混入导出时间，避免阅读器沿用旧排版/封面缓存。
- 封面：PNG 直传；桌面选择 JPEG/WebP 时自动转 PNG；输出含 `cover.xhtml`、OPF `meta name="cover"` 与 `cover-image` 清单项。
- 字体：内置五款 SIL OFL 1.1 子集修改版（宋体/黑体/楷体/仿宋/圆体），仅用户选中时嵌入，并在 EPUB 内附 `fonts/OFL.txt`。

## 4. 目标阅读器预设

桌面排版页、安卓排版卡片与 CLI 导出计划的 `layout.reader_profile` 提供同一套“目标阅读器”预设。选中即套用推荐值，之后仍可继续手调；桌面端与 CLI 的自定义 CSS 最后追加，可以覆盖预设。

| 预设 | 结构建议 | 追加 CSS |
| --- | --- | --- |
| 通用 | 不改动任何值 | 无 |
| 微信读书 | 合并软换行、关闭目录页、两端对齐、内联首行缩进 | `body{margin:0;padding:0}` + `p{margin:0;text-align:justify}`，正文 `<p>` 内联 `text-indent:2em` |
| 多看阅读 | 合并软换行、关闭目录页、两端对齐 | `body{margin:0;padding:0}` + `p{text-indent:0}` |
| Readest | 合并软换行、关闭目录页、两端对齐 | `body{margin:0;padding:0}` + `p{text-indent:0}` |

`body{margin:0;padding:0}` 会覆盖字号页边距设置：正文左右边距交给手机阅读器自己的对称留白，避免出现“左窄右宽”。桌面端若要以滑杆控制边距，选“通用”，或在自定义 CSS 中重写 `body{margin:...}`；预设 CSS 在前、自定义 CSS 在后，合计不得超过 64 KiB。

微信读书会把导入的 EPUB 转成自有格式，外部 CSS 多数不生效，还会丢掉行首全角空格，因此该预设使用 `indent-css` 排版：每个 `<p>` 的内联样式直接写 `text-indent:2em`，样式表再追加同值规则兜底，不再依赖全角空格；合段、无空段与无目录页仍按结构处理，`p{margin:0}` 只在部分版本生效。多看阅读忽略 CSS `text-indent`（使用私有属性），因此书内不写缩进。Readest 默认尊重书内样式，清空边距与缩进可避免与阅读器设置叠加。
