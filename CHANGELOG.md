# 更新日志

## [2.0.5] - 2026-12-19

### 分章与发布

- 吸收缺号区间复核、编号分类诊断和卷号诊断。
- 修复中文连续数字解析，完善“集、篇”卷章同行识别。
- 发布图形界面与命令行合并版安装程序和免安装包。

### 验证

- Rust、命令行工具、Windows 发布构建、便携包和安装程序检查通过。
- 安装程序和免安装包未进行代码签名。

本文件记录面向用户与维护者的主要变更；详细规则与格式说明见 `docs/`。

## [2.0.4] - 2026-12-19

### 可维护性与稳定性

- 拆分 Rust 导出校验、修订计划、目录复查、桌面分卷计划、渲染与发布阶段，移除导出主流程的超长函数豁免。
- 将导出任务的跨线程输入集中到内部请求 DTO，并增加锁中毒后的取消恢复回归测试。
- 引擎/Flutter 桥接错误统一携带稳定错误码与安全提示，接口版本提升至 v8。应用与 CLI 版本为 2.0.4。
- 拆分桌面工作流页面、对话框和八种封面模板，集中封面别名归一。
- CI 固定 Actions 提交，加入 85% Rust 手写代码行覆盖率门槛、合成性能回归、完整 Windows Release、桥接、便携包与 NSIS 检查。
- 增加版本、工具链、字体资产与隐私检查，更新维护和交接文档。

### 验证

- Rust、Flutter、Python、Node 测试及 Windows Release、DLL 桥接、boko 导出、便携包和安装器验证通过。
- 真实阅读器设备兼容验证仍按兼容矩阵跟踪。

## [2.0.3] - 2026-12-18

### 新增与改进

- **阅读器排版**：新增 `reader_layout`（`standard` / `no-indent` / `preserve`）、`merge_lines`、`refresh_identifier`；现代模式写入内联两端对齐/缩进/标题居中样式、去除 `pre-wrap`、为分卷生成 `epub:type="part"` 页面；桌面排版页新增对应选项并默认使用 `standard`。
- **封面与元数据**：新增 `cover.xhtml` 首页（spine 首位，回读自动跳过）、OPF `<meta name="cover">` 与 `<dc:creator id="creator">` + `aut` 角色；桌面选择封面支持 PNG / JPEG / WebP（非 PNG 自动转 PNG）。
- **CLI 导出计划**：新增 `export --plan plan.json`（`schema_version: 1`，支持元数据、排版、封面、分卷计划、保留行、字体文件等）。

### 修复与加固

- 广告章节标题（如 `第X章 请退出转码页面`）不再被识别为结构章节，复核会生成删除建议，导出不再写入目录与正文。
- EPUB 导入补齐 HTML 4.01 / XHTML 1.x 全部 252 个命名实体（如 `&thinsp;`、`&alpha;`、`&sup2;`）的本地映射，不依赖外部 DTD。
- 桌面存储：首次启动从旧 `~/.jingshuge` 迁移缺失的设置/历史/方案/报告（不覆盖新文件、不改动旧目录）；损坏的 `preferences.json`/`history.json`/`plans.json` 先备份为 `.bad-<时间戳>` 再回退默认值。
- 更新检查：镜像与网络阶段共享总超时预算；更新停止请求在会话保存失败时会重试、`flush` 存储并写 `update-stop.error` 诊断文件。
- 文件名清理支持 Windows 保留设备名带扩展名（如 `CON.txt`）；段尾水印括号/引号按类型分别配对；自定义正则不再把未转义的内部 `/` 当作模式内容（需写成 `\/`）。
- 修正文档中的失效产物路径、本机路径示例与过期阶段名，补充 `.github/workflows/ci.yml`、`rust-toolchain.toml`、`tool/README.md`。

### 许可

- 五款内置字体改名为中性名称（`songti.otf` 净书阁宋体、`heiti.otf` 净书阁黑体、`kaiti.ttf` 净书阁楷体、`fangsong.ttf` 净书阁仿宋、`yuanti.ttf` 净书阁圆体），界面显示“宋体/黑体/楷体/仿宋/圆体”；`OFL.txt` 保留原版权与 OFL 1.1 并补全版本/来源/哈希与朱雀上游版权行。
- 新增 `NOTICE`、`THIRD_PARTY_NOTICES.md`、`third_party/vc-runtime/README.md` 与 README 许可章节；EPUB 嵌入字体时附带 `fonts/OFL.txt`；`verify_portable.py` 增加许可/字体校验；补充 boko MPL-2.0 依赖源码获取说明。

## [2.0.2] - 2026-12-18

- 修复代码审查报告问题：顶栏 `IndexedStack` 保活工作流；手改可撤销并清理同线冲突；自定义规则有界展开与 Rust FFI 校验；批量切分遵守段落/自然标题边界；CLI 批次状态 v2；更新检查 SemVer 与 64 KiB 上限；boko 固定哈希、PNG/CSS 校验加固；卸载注册项清理。
- 正式版本号统一为 `2.0.2`（桌面/引擎/CLI/`version.json`）。
- 发布 Windows 安装包与便携包（未代码签名）。

## [2.0.1] - 2026-12-17

- 安装器与桌面应用图标统一、自动识别已安装目录。
- 检测运行中的净书阁时先保存工作流程再退出，安装后以 `--resume-session` 恢复。
- 启用检查更新：发布 `version.json` 并配置 GitHub raw / jsDelivr 地址。

## [2.0.0] - 2026-12-17

- Flutter Windows 桌面端 + 共享 Rust 引擎 + 独立 CLI 重构版首次发布。
- 六步工作流、TXT/EPUB/DOCX 输入、EPUB 3 / AZW3 / KFX / UTF-8 TXT 输出、自绘封面与嵌入字体。

