# Windows x64 安装包预览

## 使用与卸载

本阶段提供两款未签名的 MSI。二者都面向 64 位 Windows 的当前用户，安装界面为简体中文。双击选定的 MSI，核对产品名称与许可后安装。安装完成后，可在开始菜单按完整产品名查找图形界面。

| 版本 | 开始菜单名称 | 当前用户程序目录 |
| --- | --- | --- |
| 图形版 | 净书阁 2.0.0-alpha.3（图形版） | `%LOCALAPPDATA%\Programs\JingShuGe-2.0.0-alpha.3-gui` |
| 含 CLI 版 | 净书阁 2.0.0-alpha.3（含命令行） | `%LOCALAPPDATA%\Programs\JingShuGe-2.0.0-alpha.3-with-cli` |

含 CLI 版额外提供 `jingshuge.exe`，使用方式见 [命令行说明](CLI.md)。安装包不修改 PATH，不创建文件关联，不添加开机启动项。可在 PowerShell 里按路径启动 CLI。

```powershell
& "$env:LOCALAPPDATA\Programs\JingShuGe-2.0.0-alpha.3-with-cli\jingshuge.exe" --help
```

不同预览版本和两种产品各有独立的安装目录、开始菜单快捷方式、产品标识与 HKCU 组件标记。新版本不会自动移除旧预览。对同一版本及同一变体重新打包后，请先卸载旧构建再安装替换版。

卸载时先退出应用，在 Windows“设置 → 应用 → 已安装的应用”中按完整产品名选择对应条目。MSI 声明仅移除安装清单内的文件、对应快捷方式、自己的注册表标记和已空的应用目录。未配置通配符删除、递归删目录或书稿扫描。建议将书稿和导出结果放在独立的文档目录，不要用用户文件替换安装清单里的程序或许可文件。

## 已完成的验证

已用 alpha.2 图形版验证构建和解包流程，再由 alpha.3 的两套已核对便携目录与 ZIP 生成 MSI。构建脚本先执行便携包一致性检查，随后对成品进行只读检查。两款 MSI 均已独立复验通过。

| alpha.3 安装包 | 解包并核对的文件数 | 差异 |
| --- | ---: | ---: |
| `jingshuge-2.0.0-alpha.3-windows-x64-installer-gui.msi` | 263 | 0 |
| `jingshuge-2.0.0-alpha.3-windows-x64-installer-with-cli.msi` | 264 | 0 |

计数包含便携目录内的 `files.sha256.json` 本身，因此比该文件所列条目数多 1。GUI、引擎、Flutter 资源、插件、运行库、使用说明与许可证均来自对应便携包。随构建生成的 `installers.json` 记录本轮每个 MSI 的文件名、字节数、SHA-256、文件数、产品代码、架构与安装范围。每次构建会生成新的包代码，MSI 散列可能变化。

验证脚本调用 Windows Installer 的只读数据库接口，检查 x64 平台、语言、当前用户约束、安装目录、HKCU 键路径、文件和功能映射、开始菜单目标、安装动作与空目录删除规则。脚本校验内嵌 CAB 的文件标识与大小，用系统 `expand.exe` 解包到独立临时目录，再对照已验证的便携包逐文件核对 SHA-256。它不运行安装序列，不通过 `msiexec` 安装、管理安装或注册产品。

另用系统 `msiexec /a` 分别在全新本地目录展开两款 MSI 的管理映像。两个映像的 263 和 264 个载荷文件逐一与便携版散列相符，两项产品的注册状态在展开前后均为未知产品（-1）。

**尚未在本机实际安装、启动已安装的程序、修复或卸载。** 本次验证覆盖数据库配置和成品载荷，不能代替干净系统上的实际验收。两款 MSI 没有代码签名，尚未验证不同 Windows 版本、账户权限、组织策略或系统提示的兼容性。打包使用 WiX 的 `-sval`，未运行 Windows Installer 的完整 ICE 验证套件。

## 本机构建与复验

从仓库根目录运行。需要 Windows x64、Python 3.11 或更新版本、可运行 WiX 3 的 .NET Framework 4.x，以及 `tool/package_windows.ps1` 生成的两个便携目录、对应 ZIP 和 `packages.json`。构建器拒绝复用已有输出目录。首次使用时需要网络，已有核验通过的缓存时可离线重建。

```powershell
$portable = "target/packages/alpha3-guard-verified"
$destination = Join-Path "target/installers" ("alpha3-" + [guid]::NewGuid().ToString("N"))
python -B tool/package_installers.py $portable --output $destination
if ($LASTEXITCODE -ne 0) { throw "安装包构建或校验失败" }
python -B tool/verify_installers.py $portable $destination
if ($LASTEXITCODE -ne 0) { throw "安装包独立复验失败" }
```

本轮目录可直接执行以下检查。第二条命令仅使用合成数据，不需要成品、网络或已安装的净书阁。

```powershell
python -B tool/verify_installers.py target/packages/alpha3-guard-verified target/installers/alpha3-guard-verified
python -B -m unittest tool.test_verify_installers -v
```

### 工具来源与隔离

构建脚本使用 [NuGet 上的 WiX Toolset 3.14.1](https://www.nuget.org/packages/wix/3.14.1)，不全局安装工具，不修改 PATH。下载文件保存在 `target/installer-work/wix.3.14.1.nupkg`。每次使用前都按 [NuGet Catalog 元数据](https://api.nuget.org/v3/catalog0/data/2024.03.23.00.07.40/wix.3.14.1.json) 固定的 SHA-512 核对完整包，只有校验通过的字节会解包进入本次临时目录。

WiX 源文件、许可文本及中间产物在 `target/installer-work` 下按次隔离。构建使用 `candle.exe` 和 `light.exe`，采用 `WixUI_Minimal`、中文版界面和便携目录中的完整 GPL 许可。MSI 三段版本号把 `2.0.0-alpha.3` 映射为 `2.0.3`，显示名称保留完整预览版本。当前脚本只处理补丁号为 0 的 alpha 版本，正式发布前仍需确定正式版升级和签名策略。

## 待做的实际安装验收

1. 在独立的普通用户 Windows x64 测试环境中核对散列后先安装图形版。检查许可页、目录、开始菜单启动、DLL 加载与图形工作流。
2. 再安装含 CLI 版，确认两款开始菜单项能分别启动，CLI 能处理合成书稿，并检查 PATH 和文件关联未变化。
3. 记录文档目录里合成书稿及导出结果的散列。在应用目录另放一份与安装清单无重名的合成文件。先卸载其中一款，检查另一款仍可启动，合成文件及用户书稿完整保留。
4. 卸载另一款后，检查仅移除相应快捷方式、注册项和安装文件。另测取消安装、修复与不同预览版本并存。
