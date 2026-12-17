# Windows 安装包与免安装版（2.0.0）

## 产物

| 类型 | 文件名 | 说明 |
| --- | --- | --- |
| 安装包（GUI+CLI） | `jingshuge-2.0.0-windows-x64-setup-with-cli.exe` | NSIS 单文件安装器，当前用户安装，简体中文 |
| 免安装版（GUI+CLI） | `jingshuge-2.0.0-windows-x64-portable-with-cli.zip` | 解压后双击 `jingshuge.exe`；CLI 为 `jingshuge-cli.exe` |

当前 2.0.0 产物位于交接文件夹 `Releases/`，SHA-256 与字节数见该目录 `SHA256SUMS.txt` 与 `RELEASES_2.0.0.md`。两个包均未代码签名。

## 构建流程

从仓库根目录执行（Windows x64，Python 3.11+，Flutter / Rust / MSVC 已就绪）：

```powershell
# 1. Release 构建：同时编译 Rust engine 与 CLI、Flutter 桌面端，并跑真实桥接冒烟测试
powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_windows.ps1 -Configuration release

# 2. 生成 GUI+CLI 免安装 ZIP（新目录；不加 -WithCliOnly 时同时生成 GUI 版）
powershell -NoProfile -ExecutionPolicy Bypass -File tool\package_windows.ps1 -Version 2.0.0 -WithCliOnly -OutputDirectory "$PWD\target\packages\v2.0.0"
python -B tool\verify_portable.py target\packages\v2.0.0

# 3. 生成 NSIS 安装器（输出路径必须位于 target\installers 且不存在）
python -B tool\package_nsis.py target\packages\v2.0.0 --output target\installers\v2.0.0\jingshuge-2.0.0-windows-x64-setup-with-cli.exe
```

要点：

- `package_windows.ps1` 默认 `-Version '2.0.0'`，版本正则接受 `N.N.N` 与 `N.N.N-alpha.N`，文件保留 UTF-8 BOM；每次必须使用新的输出目录。
- 免安装包内含 `jingshuge.exe`（桌面端）、`jingshuge_engine.dll`、`jingshuge-cli.exe`、`boko.exe`、Flutter 资源、VC++ x64 运行库、五款字体、许可证索引、`files.sha256.json` 与 `开始阅读.md`。
- `package_nsis.py` 从已校验的 GUI+CLI 便携目录生成单文件安装器，写入 `VIProductVersion`（稳定版补齐为 `X.X.X.0`）、开始菜单快捷方式、可选桌面快捷方式与 HKCU 卸载项；输出同名 `.json` 记录字节数与 SHA-256。
- 安装器编译器默认 `%LOCALAPPDATA%\tauri\nsis-3.13\makensis.exe`，可用 `--compiler` 指定。

## 校验

`verify_portable.py` 只读核对：

- ZIP 与解包目录、`packages.json` 的字节数、SHA-256 与文件清单；
- 必需运行文件（GUI、引擎、CLI、boko、运行库、资源、许可索引）；
- 项目 Rust 依赖许可（117 包 / 229 文件 / 3 个补充覆盖）与 boko 0.6.0 固定文件及许可；
- 稳定版与 alpha 归档命名。

安装器可做本机静默安装/卸载验证（不会启动 GUI）：

```powershell
$dest = Join-Path $env:TEMP ("jsg-install-" + [guid]::NewGuid().ToString("N"))
Start-Process -FilePath "<安装器路径>" -ArgumentList '/S', "/D=$dest" -Wait
& "$dest\jingshuge-cli.exe" --version     # 净书阁 CLI 2.0.0 / Rust 引擎 2.0.0（API v7）
(Get-Item "$dest\jingshuge.exe").VersionInfo   # 文件/产品版本 2.0.0+12
Start-Process -FilePath "$dest\uninstall.exe" -ArgumentList '/S' -Wait
```

卸载后应清理安装目录、开始菜单快捷方式、桌面快捷方式（若安装时勾选）与 HKCU `Software\Microsoft\Windows\CurrentVersion\Uninstall\JingShuGe-2.0.0-with-cli`。

## 覆盖安装与升级

- 同版本（如 2.0.0 重新打包）可直接运行新安装包覆盖安装：安装目录固定为 `%LOCALAPPDATA%\Programs\jingshuge`（安装时可改），安装器逐文件删除并替换清单内文件，同名快捷方式与卸载项会被重写，不会产生重复快捷方式；旧版“净书阁 V2 *.lnk”快捷方式会被清理（已实测）。
- 覆盖安装前请退出正在运行的净书阁；`jingshuge.exe` 或 DLL 被占用时文件替换可能失败。
- 安装目录中不属于安装清单的文件不会被删除；卸载器也只删除安装清单内文件，若目录仍有额外文件则保留目录。
- 从旧 alpha 预览版升级：安装目录相同，但旧版卸载注册项与快捷方式名称带旧版本号，不会自动移除；建议先在 Windows“设置 → 应用”卸载旧预览版，再安装 2.0.0。

## 使用与卸载

- 安装器默认安装到 `%LOCALAPPDATA%\Programs\jingshuge`，不修改 PATH，不创建文件关联，不添加开机启动项。
- 免安装版解压后运行 `jingshuge.exe`；CLI 请在 PowerShell 中运行 `.\jingshuge-cli.exe --help`，不要双击（命令结束后窗口会关闭）。
- 安装后应用列表、开始菜单与桌面快捷方式名称均为“净书阁”，版本信息为 2.0.0；开始菜单快捷方式位于“净书阁”文件夹内。
- 卸载：Windows“设置 → 应用 → 已安装的应用”中选择“净书阁”，或运行安装目录下 `uninstall.exe`。
- 旧版本预览包与历史构建保留在原输出目录，不会被 2.0.0 构建覆盖。
