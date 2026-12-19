# Windows 安装包与免安装版（2.0.6）

## 产物

| 类型 | 文件名 | 说明 |
| --- | --- | --- |
| 安装程序（图形界面与命令行） | `净书阁-2.0.6-图形与命令行版-安装程序.exe` | 当前用户安装，简体中文 |
| 免安装版（图形界面与命令行） | `净书阁-2.0.6-图形与命令行版-免安装.zip` | 解压后含图形界面与命令行工具 |

2.0.6 正式包通过 [GitHub Releases v2.0.6](https://github.com/moxingyuan88/jingshuge/releases/tag/v2.0.6) 发布；Git 仓库不提交二进制发行包，旧版本保留在原发布页。GitHub 会剥离附件文件名中的非 ASCII 字符，因此 Release 附件名使用稳定的 ASCII 名（见下文“发布到 GitHub Releases”），附件界面显示名（label）、发布标题和说明使用中文。安装器和便携包未代码签名。

## 构建流程

从仓库根目录执行（Windows x64，Python 3.11+，Flutter / Rust / MSVC 已就绪）：

```powershell
# 1. Release 构建：同时编译 Rust engine 与 CLI、Flutter 桌面端，并跑真实桥接冒烟测试
powershell -NoProfile -ExecutionPolicy Bypass -File tool\build_windows.ps1 -Configuration release

# 2. 生成图形界面与命令行合并版免安装包（每次使用新的输出目录）
$packages = Join-Path $PWD 'target\packages\v2.0.6'
powershell -NoProfile -ExecutionPolicy Bypass -File tool\package_windows.ps1 -Version 2.0.6 -OutputDirectory $packages
python -B tool\verify_portable.py $packages

# 3. 生成 NSIS 安装器（输出路径必须位于 target\installers 且不存在；建议直接用 ASCII 附件名）
python -B tool\package_nsis.py $packages --output target\installers\v2.0.6\jingshuge-2.0.6-windows-x64-setup-with-cli.exe
```

安装清单的 `file` 字段固定写 ASCII 附件名 `jingshuge-版本-windows-x64-setup-with-cli.exe`，与上传的附件一致；安装器输出到别的文件名时会同时生成同名清单，复制或改名后字节与哈希不变。中文只用在 Release 标题、说明、资产显示名和本地交接副本上。

要点：

- `package_windows.ps1` 默认 `-Version '2.0.6'`，版本正则接受 `N.N.N` 与 `N.N.N-alpha.N`，文件保留 UTF-8 BOM；每次必须使用新的输出目录，并且只生成一个图形界面与命令行合并版免安装包 `jingshuge-版本-windows-x64-portable-with-cli`。
- 免安装包内含 `jingshuge.exe`（桌面端）、`jingshuge_engine.dll`、`jingshuge-cli.exe`、`txt2epub.cmd`（CLI 别名）、`boko.exe`、Flutter 资源、VC++ x64 运行库、五款字体（宋体、黑体、楷体、仿宋、圆体）、许可证索引、`LICENSE`、`NOTICE`、`licenses/THIRD_PARTY_NOTICES.md`、`licenses/vc-runtime/README.md`、`files.sha256.json` 与 `开始阅读.md`。
- `package_nsis.py` 从已校验的 GUI+CLI 便携目录生成单文件安装器：安装器与卸载器图标使用桌面应用图标 `apps/desktop/windows/runner/resources/app_icon.ico`（`MUI_ICON`/`MUI_UNICON`），写入 `VIProductVersion`（稳定版补齐为 `X.X.X.0`）、开始菜单快捷方式、可选桌面快捷方式与 HKCU 卸载项；输出同名 `.json` 记录字节数与 SHA-256。
- `.gitattributes` 固定 `third_party/boko/**` 与 `third_party/rust-license-supplements/**` 不转换换行，避免 Windows 克隆后许可哈希校验失败。
- 可用 `--compiler` 指定 NSIS 编译器。未指定时依次检查 `%LOCALAPPDATA%\tauri\nsis-3.13\makensis.exe`、Program Files 下的 NSIS 和 PATH。

## 发布到 GitHub Releases

GitHub 会把附件文件名中的中文等非 ASCII 字符剥离（例如 `净书阁-2.0.6-图形与命令行版-安装程序.exe` 会变成 `-2.0.6-.-.exe`），因此附件文件名必须使用稳定的 ASCII 名，面向用户的附件显示名通过 `文件#中文显示名` 的 label 指定。2.0.6 发布页包含五个附件：

| 附件文件名 | 界面显示名（label） | 说明 |
| --- | --- | --- |
| `jingshuge-2.0.6-windows-x64-setup-with-cli.exe` | 净书阁 2.0.6 图形与命令行版安装程序 | 本地交接副本可保留中文文件名 |
| `jingshuge-2.0.6-windows-x64-portable-with-cli.zip` | 净书阁 2.0.6 图形与命令行版免安装包 | 本地交接副本可保留中文文件名 |
| `jingshuge-2.0.6-windows-x64-setup-with-cli.json` | 净书阁 2.0.6 图形与命令行版安装清单 | 来自 `package_nsis.py` 的同名 JSON |
| `SHA256SUMS.txt` | 净书阁 2.0.6 文件校验和 | `sha256sum` 格式，对应上面三个附件名 |
| `RELEASE_NOTES_2.0.6.md` | 净书阁 2.0.6 发布说明 | 中文发布说明 |

创建发布的命令格式（`#` 后面是中文显示名，不是文件名）：

```powershell
gh release create v2.0.6 --repo moxingyuan88/jingshuge --title "净书阁 2.0.6 图形界面与命令行合并包" --notes-file RELEASE_NOTES_2.0.6.md "jingshuge-2.0.6-windows-x64-setup-with-cli.exe#净书阁 2.0.6 图形与命令行版安装程序" "jingshuge-2.0.6-windows-x64-portable-with-cli.zip#净书阁 2.0.6 图形与命令行版免安装包" "jingshuge-2.0.6-windows-x64-setup-with-cli.json#净书阁 2.0.6 图形与命令行版安装清单" "SHA256SUMS.txt#净书阁 2.0.6 文件校验和" "RELEASE_NOTES_2.0.6.md#净书阁 2.0.6 发布说明"
```

上传后运行发布验收（只读，核对附件名、中文显示名、安装清单、校验和与发布说明）：

```powershell
python -B tool\verify_release.py --repo moxingyuan88/jingshuge --tag v2.0.6
```

## 签名与校验（本地新增）

签名构建需在当前用户证书库安装带私钥的有效代码签名证书。便携包命令传 `-SigningThumbprint <指纹>`，NSIS 传 `--signing-thumbprint <同一指纹>`。先在暂存目录签 GUI、CLI 与引擎 DLL，确认签名有效、发布者及时间戳匹配，再计算 ZIP 哈希。安装器构建会复核这些签名并在生成报告前签署安装器。`verify_signature.ps1 -Path <文件> -Thumbprint <指纹>` 可只读校验。不传参数仍生成未签名的测试产物。勿在发布目录原地签名。

## 安装器行为（本地未发布改动）

- **自动识别已安装目录**：启动时读取 HKCU `Software\Microsoft\Windows\CurrentVersion\Uninstall` 下 `JingShuGe-*` 项的 `InstallLocation`（目录中须存在 `jingshuge.exe`），或回退检查默认目录 `%LOCALAPPDATA%\Programs\jingshuge`。检测到旧安装时，安装目录页直接预填旧目录，无需重新浏览；命令行 `/D=` 显式指定的目录优先。安装与卸载都会清理 `JingShuGe-*` 卸载注册项，应用列表只保留一条“净书阁”，卸载后不留旧版本悬空条目。安装器同时通过 `${RunningX64}` 检查 64 位系统。
- **让本机 AI 助手识别净书阁（每次安装必做）**：文件复制完成后安装器执行 `"$INSTDIR\jingshuge-cli.exe" ai-setup`：把安装目录加入当前用户 PATH（重复项去重后置末）、写入 `HKCU\Software\Microsoft\Windows\CurrentVersion\App Paths\jingshuge-cli.exe`、广播环境变量变更，并在已存在的 `%USERPROFILE%\.claude\CLAUDE.md` 与 `%USERPROFILE%\.codex\AGENTS.md` 中追加 `<!-- jingshuge-ai:begin -->`…`<!-- jingshuge-ai:end -->` 说明段（不新建文件，重复安装只替换该段）。不再提供勾选项，静默安装 `/S` 同样执行。卸载时先执行 `ai-setup --remove` 撤回 PATH、注册表与说明段，再删除文件。
- **检测运行中的净书阁**：若发现 `jingshuge.exe` 正在运行，会在文件复制前显示“净书阁正在运行”页面，下一步按钮初始禁用。点击“中止正在运行的净书阁”后，安装器写入 `%APPDATA%\JingShuGe\update-stop.request`，新版本程序看到后立即把当前工作流程写入 `%APPDATA%\JingShuGe\session.json` 并退出；若 4 秒内仍未退出（例如更早版本不监听请求），安装器会停止安装并清理请求文件。保存失败写入 `update-stop.error`，应用保持运行，检查磁盘空间与权限后重试。继续安装前还会再次检测进程，确保文件不被占用。
- **更新后自动恢复流程**：若安装前中止了正在运行的净书阁，安装成功后安装器会以 `--resume-session` 参数自动启动新版本（静默安装 `/S` 不自动启动）。程序读取 `session.json` 恢复书稿路径、当前步骤、卷首设置、清理决定/保留原文/手工修订/人工切分/超大章确认、书目信息、排版、封面、输出目录与导出格式；书稿指纹不一致或会话损坏时回退到新载入状态并提示。普通启动可在首页手动恢复，封面单独保存在会话目录。
- 会话文件只保存在本机 `%APPDATA%\JingShuGe\`，不写入仓库或发布包；导出完成后流程回到首页。

## 校验

`verify_portable.py` 只读核对：

- ZIP 与解包目录、`packages.json` 的字节数、SHA-256 与文件清单；
- 必需运行文件（GUI、引擎、CLI、boko、运行库、资源、许可索引）与法律文本（`LICENSE`、`NOTICE`、字体 `OFL.txt`、`THIRD_PARTY_NOTICES.md`、VC++ 运行库说明）；`OFL.txt` 须包含改名后的五款字体且不得残留“沿用原字体名”，包内不得出现旧字体文件名；
- 项目 Rust 依赖许可（117 包 / 229 文件 / 3 个补充覆盖）与 boko 0.6.0 固定文件及许可；
- 稳定版与 alpha 归档命名；
- 五款内置字体的二进制 `name` 表与 CFF 名称表须为中性新名，不得残留保留字体名。

`python -B tool\verify_release.py --repo moxingyuan88/jingshuge --tag v2.0.6` 只读核对 GitHub Release 的附件集合、ASCII 文件名、中文显示名、`SHA256SUMS.txt`、安装清单与 `RELEASE_NOTES_2.0.6.md` 是否一致。

`python -B -m unittest tool.test_package_nsis -v` 检查 NSIS 脚本生成内容（桌面图标、自动识别目录、运行检测/中止/恢复参数、始终执行的 AI 识别设置与卸载清理、版本元数据）。

安装器可做本机静默安装/卸载验证（不会启动 GUI）：

```powershell
$dest = Join-Path $env:TEMP ("jsg-install-" + [guid]::NewGuid().ToString("N"))
Start-Process -FilePath "<安装器路径>" -ArgumentList '/S', "/D=$dest" -Wait
& "$dest\jingshuge-cli.exe" --version     # 净书阁 CLI 2.0.6 / Rust 引擎 2.0.6（已发布版 API v8）
(Get-Item "$dest\jingshuge.exe").VersionInfo   # 文件/产品版本 2.0.6
Start-Process -FilePath "$dest\uninstall.exe" -ArgumentList '/S' -Wait
```

卸载后应清理安装目录、开始菜单快捷方式、桌面快捷方式（若安装时勾选）、HKCU `Software\Microsoft\Windows\CurrentVersion\Uninstall\JingShuGe-2.0.6-with-cli`，以及安装时写入的用户 PATH 条目、`App Paths\jingshuge-cli.exe` 和两份全局说明中的 `jingshuge-ai` 标记段。

自动识别目录验证：先静默安装到临时目录 A（`/D=A` 会写入 `InstallLocation`），再以不带 `/D` 的参数静默运行同一安装器，安装应落到 A 而不是默认目录。运行中处理验证：可用同名测试进程模拟，静默安装会写入并随后清理 `update-stop.request`，保存失败或超时必须停止安装并保留运行进程。

## 覆盖安装与升级

- 同版本（如 2.0.6 重新打包）可直接运行新安装包覆盖安装：安装器逐文件删除并替换清单内文件，同名快捷方式与卸载项会被重写，不会产生重复快捷方式；旧版“净书阁 V2 *.lnk”快捷方式会被清理（已实测）。
- 从 2.0.0 升级：安装器会自动识别 2.0.0 的安装目录并预填，直接继续即可；2.0.0 不会监听中止请求，应先手动退出，2.0.0 本身没有会话自动保存，升级后从首页开始。
- 安装目录中不属于安装清单的文件不会被删除；卸载器也只删除安装清单内文件，若目录仍有额外文件则保留目录。
- 从旧 alpha 预览版升级：安装器同样会自动识别目录，旧卸载注册项会被清理；仍建议先在 Windows“设置 → 应用”卸载旧预览版，再安装 2.0.6。

## 使用与卸载

- 安装器默认安装到 `%LOCALAPPDATA%\Programs\jingshuge`（检测到旧安装时使用旧目录），不创建文件关联，不添加开机启动项；安装时总会把安装目录加入当前用户 PATH 并写 App Paths，卸载时由 `ai-setup --remove` 撤回。安装目录中的 `txt2epub.cmd` 是 `jingshuge-cli.exe` 的别名。
- 免安装版解压后运行 `jingshuge.exe`；CLI 请在 PowerShell 中运行 `.\jingshuge-cli.exe --help`，不要双击（命令结束后窗口会关闭）。
- 安装后应用列表、开始菜单与桌面快捷方式名称均为“净书阁”，版本信息为 2.0.6；开始菜单快捷方式位于“净书阁”文件夹内。
- 卸载：Windows“设置 → 应用 → 已安装的应用”中选择“净书阁”，或运行安装目录下 `uninstall.exe`。
- 旧版本预览包与历史构建保留在原输出目录，不会被 2.0.6 构建覆盖。

