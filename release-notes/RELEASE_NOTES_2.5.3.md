# 净书阁 2.5.3 发布说明（Windows 桌面版 2.5.3 + Android 1.7.2）

2026-12-28 · Windows 桌面端、命令行与引擎 2.5.3，Android 1.7.2（versionCode 15）。

本次主要更新 Windows 命令行与安装体验：命令行改用独立的命令转发目录接入用户 PATH 并自动清理旧配置，新增适合 Windows 脚本与 AI 助手调用的纯 ASCII JSON 输出、参数文件和标准 JSON Schema。Android 端应用代码无变化，保持 1.7.2 版本号并合并到同一发布页。

## 命令行 PATH 与安装器改进

- 安装后用户 PATH 只加入专用命令转发目录 `%LOCALAPPDATA%\JingShuGe\cli`，目录内提供 `jingshuge-cli`、`jsg` 和 `txt2epub` 三个等价命令入口（转发到真实程序，不依赖软链接）。
- 新增 `jsg` 短别名，命令写法更短（例如 `jsg review --json 书稿.txt`）。
- 从旧版升级时，安装器会自动清理旧版留在用户 PATH 中的安装目录项（保留其他软件和未展开的环境变量），避免安装目录里的卸载程序等文件出现在全局命令搜索中；卸载时会一并撤回转发目录与旧安装目录的 PATH 项，并清理对应 App Paths 注册。
- 安装与卸载会自动清理早期版本遗留在安装目录的独立 `boko.exe`（AZW3/KFX 转换已内置在引擎中，不需要独立转换程序）。

## 命令行调用增强（适合脚本与 AI 助手）

- 新增 `--json-ascii`：效果等同于 `--json`，并把非 ASCII 字符转义为 `\uXXXX`，输出纯 ASCII 单行 JSON。在 Windows PowerShell 5.1 中直接管道给 `ConvertFrom-Json` 不会再因默认 GBK 解码导致中文乱码或解析失败。
- 新增 `--args-file 参数.json`：从 UTF-8 JSON 字符串数组一次读入完整命令与参数（数组首元素为子命令名，上限 4 MiB，不嵌套），长参数列表或含中文路径的调用不再需要处理多层命令行转义。
- `capabilities --json` 新增标准 Draft 2020-12 JSON Schema：`plan_json_schema`（导出计划）与 `rules_pack_json_schema`（JSON 规则包），可直接用于参数校验；原有中文说明字段保持不变。
- 便携包与安装版随附的 `docs/CLI.md`、`docs/AI_GUIDE.md` 已同步上述用法与 PowerShell 5.1 注意事项；并明确批量并行导出等辅助脚本（如 `tool/batch_export.py`）仅随源码仓库提供，调用已安装或解压版命令行即可。

## Android 1.7.2 说明

- Android 应用代码本次没有改动，版本保持 **1.7.2（versionCode 15）**，与 Windows 2.5.3 合并在同一个 Release 页面发布。
- Android 已安装 1.7.2 的用户无需重新安装（同版本不会提示更新）；如需重装，可直接下载本页的 `jingshuge-android-1.7.2.apk` 覆盖安装以保留数据。

## 下载文件

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `jingshuge-2.5.3-windows-x64-setup-with-cli.exe` | Windows x64 | 安装程序，含图形界面与命令行，自动接入并迁移命令行 PATH |
| `jingshuge-2.5.3-windows-x64-portable-with-cli.zip` | Windows x64 | 免安装版，解压后使用（含便携别名 `txt2epub.cmd`，不自动改 PATH） |
| `jingshuge-2.5.3-windows-x64-setup-with-cli.json` | Windows x64 | 安装清单，无需运行 |
| `jingshuge-android-1.7.2.apk` | Android 7.0+ arm64-v8a | Android 安装包，版本号 1.7.2+15 |
| `SHA256SUMS.txt` | 通用 | 以上四个文件的 SHA-256 校验值 |
| `RELEASE_NOTES_2.5.3.md` | 通用 | 本发布说明 |

## 安装与使用提示

- Windows 版本未做代码签名，SmartScreen 可能提示未知发布者。安装前可按 `SHA256SUMS.txt` 核对下载文件。
- 安装后已打开的命令行或 PowerShell 窗口不会立即继承新 PATH，请重新打开终端再直接运行 `jingshuge-cli`、`jsg` 或 `txt2epub`。
- Android 使用调试签名，仅提供 `arm64-v8a` 包。同签名旧版可覆盖安装并保留书稿数据；若提示签名不一致，请先核对安装包来源，不要卸载或清除应用数据。
- 两端可导出 EPUB、AZW3 和 KFX；UTF-8 TXT 导出仅限桌面端及命令行。KFX 仍为实验格式，建议在目标 Kindle 上检查目录与正文。
