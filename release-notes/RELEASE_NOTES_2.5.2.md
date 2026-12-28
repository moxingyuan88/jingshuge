# 净书阁 2.5.2 发布说明（Windows 桌面版 2.5.2 + Android 1.7.2）

2026-12-25 · Windows 桌面端、命令行与引擎 2.5.2，Android 1.7.2（versionCode 15）。

本次更新让「目标阅读器」预设真正一键可用、切换不残留，双端统一圆角模块卡片与高对比控件，并为命令行补上一批批量处理与精确导出能力。

## 目标阅读器预设与排版稳定

- 四个目标阅读器预设改为完整推荐快照，双端界面一致：
  - **通用**：标准段落、逐行分段（不合段）、无目录页、默认字号与间距，不叠加预设样式，切回通用固定恢复默认，不再残留上一个预设的值。
  - **微信读书**：书内缩进（CSS `text-indent: 2em`）、段落合并、页边距归零交给阅读器自己的页边距设置，避免阅读器再叠一层缩进或间距。
  - **多看 / Readest**：不缩进、段落合并、不写 `text-indent` 覆盖样式，交由阅读器原生排版，重复点击当前预设即可一键恢复推荐值。
- 修复详细模式第 5 步点击目标阅读器时偶发顶栏/上下栏切到快速模式、界面却停在排版步的不一致问题；模式滑块拖动状态在禁用切换时也会正确回收。
- Android 排版卡精简说明文字，段落样式上移紧邻目标阅读器，字号与间距微调下移；排版顺序在双端保持一致。

## 双端统一卡片与交互细节

- 新增双端共享圆角模块框 `WorkflowModule`（图标、加粗标题与状态胶囊都在框内），桌面的书目信息、封面卡片与快速模式作品信息卡改用该样式；Android 书籍页去掉书名上方重复的 `《书名》` 摘要行，更省纵向空间。
- 单选按钮统一为主题主色实心填充与高对比文字；封面样式/配色、设置字体改为平滑的展开式选择器；Android 排版卡改用单选按钮样式并默认折叠数值微调。
- 长目录自动折叠：多卷按卷折叠，未命名长卷保留首尾各 20 章，浏览大书更轻松。
- 桌面与 Android 来回切换快速/详细模式时保持所在步骤，不再跳回前序步骤；Android 快速模式导出按钮在列表底部以浮动胶囊呈现。

## 命令行与导出计划增强

- `export` 新增等价别名 `export_edit` 与 `export-edit`，帮助与 `capabilities --json` 同步列出。
- 新增 `--no-cleanup` / `--metadata-only`：只应用 `--plan` 的书目、封面、版式、卷首与显式手工修订，不自动采纳清理建议（避免只想改元数据却动了正文的意外）。
- 新增 `--sanitize-xml-controls[=remove|replace|report]`：清除或替换 XML 1.0 非法控制字符（保留制表符与换行），不改动原稿、不改变行号与指纹，回执附带处理统计；`report` 模式只报告统计并在导出时指出问题行。
- 新增 `--volume-start-file`：从 JSON 文件批量读取卷首命名，与 `--volume-start` 同用时命令行参数优先。
- `--plan` 的 `cover` 与 `--cover` 支持 PNG、JPEG、WebP（JPEG/WebP 自动转换为 PNG，上限 16 MiB），相对路径按计划文件所在目录解析。
- `--out-dir` 批量导出遇到不同目录同名文件时，自动保留公共父目录下的相对子目录或追加短哈希区分；磁盘上已存在的目标文件仍拒绝覆盖。
- 导出回执细分 `cleanup_applied` 与 `manual_applied`（`applied` 为两者之和）并新增 `oversized_chapter_count`；`capabilities --json` 补齐回执字段说明。
- Windows 便携包与安装版随附文档新增 `docs/CLEANUP_RULES.md` 与 `docs/EBOOK_FORMATS.md`，并已纳入打包完整性校验。

## 下载文件

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `jingshuge-2.5.2-windows-x64-setup-with-cli.exe` | Windows x64 | 安装程序，含图形界面与命令行 |
| `jingshuge-2.5.2-windows-x64-portable-with-cli.zip` | Windows x64 | 免安装版，解压后使用 |
| `jingshuge-2.5.2-windows-x64-setup-with-cli.json` | Windows x64 | 安装清单，无需运行 |
| `jingshuge-android-1.7.2.apk` | Android 7.0+ arm64-v8a | Android 安装包，版本号 1.7.2+15 |
| `SHA256SUMS.txt` | 通用 | 以上四个文件的 SHA-256 校验值 |
| `RELEASE_NOTES_2.5.2.md` | 通用 | 本发布说明 |

## 安装与使用提示

- Windows 版本未做代码签名，SmartScreen 可能提示未知发布者。安装前可按 `SHA256SUMS.txt` 核对下载文件。
- Android 使用调试签名，仅提供 `arm64-v8a` 包。同签名旧版可覆盖安装并保留书稿数据；若提示签名不一致，请先核对安装包来源，不要卸载或清除应用数据。
- 两端可导出 EPUB、AZW3 和 KFX；UTF-8 TXT 导出仅限桌面端及命令行。KFX 仍为实验格式，建议在目标 Kindle 上检查目录与正文。
