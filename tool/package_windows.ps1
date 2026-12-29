# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 JingShuGe contributors

param(
  [string]$BundleDirectory,
  [string]$CliExecutable,
  [string]$CrtDirectory,
  [string]$RustNoticesDirectory,
  [string]$BokoDirectory,
  [string]$OutputDirectory,
  [string]$SigningThumbprint,
[string]$Version = '2.6.0'
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
if (-not $BundleDirectory) {
  $BundleDirectory = Join-Path $repositoryRoot 'apps\desktop\build\windows\x64\runner\Release'
}
if (-not $CliExecutable) {
  $CliExecutable = Join-Path $repositoryRoot 'target\release\jingshuge.exe'
}
if (-not $BokoDirectory) {
  $BokoDirectory = Join-Path $repositoryRoot 'third_party\boko'
}
if (-not $OutputDirectory) {
  $OutputDirectory = Join-Path $repositoryRoot "target\packages\$(Get-Date -Format 'yyyyMMdd-HHmmss')"
}
$BundleDirectory = [System.IO.Path]::GetFullPath($BundleDirectory)
$CliExecutable = [System.IO.Path]::GetFullPath($CliExecutable)
$BokoDirectory = [System.IO.Path]::GetFullPath($BokoDirectory)
$OutputDirectory = [System.IO.Path]::GetFullPath($OutputDirectory)

foreach ($required in @('jingshuge_desktop.exe', 'jingshuge_engine.dll', 'flutter_windows.dll', 'data\flutter_assets\NOTICES.Z')) {
  if (-not (Test-Path -LiteralPath (Join-Path $BundleDirectory $required) -PathType Leaf)) {
    throw "Required release bundle file is missing: $required"
  }
}
if (-not (Test-Path -LiteralPath $CliExecutable -PathType Leaf)) {
  throw 'Build the release CLI before packaging.'
}

if (-not $CrtDirectory) {
  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  if (Test-Path -LiteralPath $vswhere -PathType Leaf) {
    $visualStudio = & $vswhere -latest -products '*' -property installationPath
    if ($LASTEXITCODE -eq 0 -and $visualStudio) {
      $redistRoot = Join-Path $visualStudio 'VC\Redist\MSVC'
      $CrtDirectory = Get-ChildItem -LiteralPath $redistRoot -Directory |
        Where-Object Name -Match '^\d+\.\d+\.\d+$' |
        Sort-Object { [version]$_.Name } -Descending |
        ForEach-Object { Join-Path $_.FullName 'x64\Microsoft.VC143.CRT' } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Container } |
        Select-Object -First 1
    }
  }
}
if (-not $CrtDirectory) {
  throw 'The x64 Visual C++ redistributable DLL directory was not found. Pass -CrtDirectory.'
}
foreach ($required in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
  if (-not (Test-Path -LiteralPath (Join-Path $CrtDirectory $required) -PathType Leaf)) {
    throw "Required Visual C++ runtime file is missing: $required"
  }
}

if (-not $RustNoticesDirectory) {
  $noticeWork = Join-Path $repositoryRoot "target\package-notices\$([guid]::NewGuid().ToString('N'))"
  New-Item -ItemType Directory -Path $noticeWork -Force | Out-Null
  $metadataPath = Join-Path $noticeWork 'metadata.json'
  $RustNoticesDirectory = Join-Path $noticeWork 'licenses'
  Push-Location $repositoryRoot
  try {
    $previousEncoding = [Console]::OutputEncoding
    try {
      [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
      $metadata = & cargo metadata --format-version 1 --locked --offline
    } finally { [Console]::OutputEncoding = $previousEncoding }
    if ($LASTEXITCODE -ne 0) { throw 'Could not collect locked Cargo dependency metadata.' }
    [System.IO.File]::WriteAllText($metadataPath, ($metadata -join "`n"), [System.Text.UTF8Encoding]::new($false))
    & python -B (Join-Path $PSScriptRoot 'collect_rust_notices.py') --metadata $metadataPath --output $RustNoticesDirectory
    if ($LASTEXITCODE -ne 0) { throw 'Rust dependency license collection failed.' }
  }
  finally { Pop-Location }
}
if (-not (Test-Path -LiteralPath (Join-Path $RustNoticesDirectory 'index.json') -PathType Leaf)) {
  throw 'Rust dependency license index is missing.'
}
if ($Version -notmatch '^\d+\.\d+\.\d+(?:-alpha\.\d+)?$') {
  throw 'Version must use the N.N.N or N.N.N-alpha.N format.'
}

$bokoManifestPath = Join-Path $BokoDirectory 'manifest.json'
foreach ($required in @(
  'LICENSE',
  'README.md',
  'CHANGELOG.md',
  'UPSTREAM.md',
  'manifest.json',
  'source\boko-0.6.0-source.tar.gz',
  'licenses\README.md',
  'licenses\rust\index.json',
  'licenses\supplements\index.json'
)) {
  if (-not (Test-Path -LiteralPath (Join-Path $BokoDirectory $required) -PathType Leaf)) {
    throw "Required boko file is missing: $required"
  }
}
$bokoManifest = Get-Content -LiteralPath $bokoManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($bokoManifest.schema_version -ne 1 -or $bokoManifest.name -ne 'boko' -or $bokoManifest.version -ne '0.6.0' -or $bokoManifest.license -ne 'GPL-3.0-or-later') {
  throw 'The boko manifest does not describe the pinned 0.6.0 GPL release.'
}
$bokoPinnedSources = @{
  'licenses/boko/LICENSE' = Join-Path $BokoDirectory 'LICENSE'
  'licenses/boko/source/boko-0.6.0-source.tar.gz' = Join-Path $BokoDirectory 'source\boko-0.6.0-source.tar.gz'
}
foreach ($entry in @($bokoManifest.files)) {
  $sourcePath = $bokoPinnedSources[[string]$entry.path]
  if (-not $sourcePath -or -not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
    throw "The boko manifest lists an unsupported file: $($entry.path)"
  }
  $sourceItem = Get-Item -LiteralPath $sourcePath
  $sourceHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($sourceItem.Length -ne [int64]$entry.bytes -or $sourceHash -ne [string]$entry.sha256) {
    throw "Pinned boko file hash mismatch: $($entry.path)"
  }
}
if (@($bokoManifest.files).Count -ne $bokoPinnedSources.Count) {
  throw 'The boko manifest must pin the license and source archive.'
}

# Each run uses a fresh directory so existing packages are kept intact.
if (Test-Path -LiteralPath $OutputDirectory) {
  throw 'The output directory already exists. Choose a fresh output directory.'
}
New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
$manifest = [System.Collections.Generic.List[object]]::new()
# Release distribution always ships one combined graphics and CLI package.
$packageName = "jingshuge-$Version-windows-x64-portable-with-cli"
$packageFolder = Join-Path $OutputDirectory $packageName
New-Item -ItemType Directory -Path $packageFolder | Out-Null
Get-ChildItem -LiteralPath $BundleDirectory -File |
  Where-Object { $_.Extension -eq '.dll' } |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $packageFolder }
Copy-Item -LiteralPath (Join-Path $BundleDirectory 'jingshuge_desktop.exe') -Destination (Join-Path $packageFolder 'jingshuge.exe')
Copy-Item -LiteralPath (Join-Path $BundleDirectory 'data') -Destination $packageFolder -Recurse
Get-ChildItem -LiteralPath $CrtDirectory -Filter '*.dll' -File |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $packageFolder }
Copy-Item -LiteralPath (Join-Path $repositoryRoot 'LICENSE') -Destination $packageFolder
Copy-Item -LiteralPath (Join-Path $repositoryRoot 'NOTICE') -Destination $packageFolder
$licenseFolder = Join-Path $packageFolder 'licenses'
New-Item -ItemType Directory -Path $licenseFolder | Out-Null
Copy-Item -LiteralPath (Join-Path $repositoryRoot 'THIRD_PARTY_NOTICES.md') -Destination (Join-Path $licenseFolder 'THIRD_PARTY_NOTICES.md')
Copy-Item -LiteralPath (Join-Path $repositoryRoot 'third_party\vc-runtime') -Destination (Join-Path $licenseFolder 'vc-runtime') -Recurse
Copy-Item -LiteralPath $RustNoticesDirectory -Destination (Join-Path $licenseFolder 'rust') -Recurse
$supplementalLicenses = Join-Path $repositoryRoot 'third_party\rust-license-supplements'
if (Test-Path -LiteralPath $supplementalLicenses -PathType Container) {
  Copy-Item -LiteralPath $supplementalLicenses -Destination (Join-Path $licenseFolder 'supplements') -Recurse
}
$bokoLicenseFolder = Join-Path $licenseFolder 'boko'
New-Item -ItemType Directory -Path $bokoLicenseFolder | Out-Null
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'LICENSE') -Destination (Join-Path $bokoLicenseFolder 'LICENSE')
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'UPSTREAM.md') -Destination (Join-Path $bokoLicenseFolder 'UPSTREAM.md')
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'manifest.json') -Destination (Join-Path $bokoLicenseFolder 'manifest.json')
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'licenses\README.md') -Destination (Join-Path $bokoLicenseFolder 'README.md')
$bokoUpstreamFolder = Join-Path $bokoLicenseFolder 'upstream'
New-Item -ItemType Directory -Path $bokoUpstreamFolder | Out-Null
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'README.md') -Destination (Join-Path $bokoUpstreamFolder 'README.md')
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'CHANGELOG.md') -Destination (Join-Path $bokoUpstreamFolder 'CHANGELOG.md')
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'source') -Destination (Join-Path $bokoLicenseFolder 'source') -Recurse
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'licenses\rust') -Destination (Join-Path $bokoLicenseFolder 'rust') -Recurse
Copy-Item -LiteralPath (Join-Path $BokoDirectory 'licenses\supplements') -Destination (Join-Path $bokoLicenseFolder 'supplements') -Recurse
Copy-Item -LiteralPath $CliExecutable -Destination (Join-Path $packageFolder 'jingshuge-cli.exe')
$aliasPath = Join-Path $packageFolder 'txt2epub.cmd'
@'
@echo off
"%~dp0jingshuge-cli.exe" %*
'@ | Set-Content -LiteralPath $aliasPath -Encoding ascii
$docsFolder = Join-Path $packageFolder 'docs'
New-Item -ItemType Directory -Path $docsFolder | Out-Null
Copy-Item -LiteralPath (Join-Path $repositoryRoot 'docs\CLI.md') -Destination (Join-Path $docsFolder 'CLI.md')
Copy-Item -LiteralPath (Join-Path $repositoryRoot 'docs\AI_GUIDE.md') -Destination (Join-Path $docsFolder 'AI_GUIDE.md')
Copy-Item -LiteralPath (Join-Path $repositoryRoot 'docs\CLEANUP_RULES.md') -Destination (Join-Path $docsFolder 'CLEANUP_RULES.md')
Copy-Item -LiteralPath (Join-Path $repositoryRoot 'docs\EBOOK_FORMATS.md') -Destination (Join-Path $docsFolder 'EBOOK_FORMATS.md')
$cliNote = '本包还含独立命令行工具 jingshuge-cli.exe（同目录的 txt2epub.cmd 是它的别名，命令前写 txt2epub 效果相同）。请从 PowerShell 或命令提示符运行，不要双击它；双击后控制台会在命令结束时关闭，看起来像窗口闪退。先运行 .\jingshuge-cli.exe --help 查看说明，或运行 .\jingshuge-cli.exe capabilities --json 查看机器可读的命令、退出码、标准 JSON Schema 与字段清单（中文 JSON 管道解析异常时可改用 --json-ascii 输出纯 ASCII 转义版本）；完整说明在本包 docs\CLI.md，给 AI 助手的精简流程与错误对策在 docs\AI_GUIDE.md。可先用 .\jingshuge-cli.exe review --text "书稿.txt" 复核建议，再用 .\jingshuge-cli.exe export --out "新书.epub" "书稿.txt" 原样转换；--out 和 --format 支持 txt、epub、azw3、kfx。--accept 或 --apply-all 会应用所选建议，--plan 默认应用未明确保留的建议；修改章节名、卷名、定卷首、插入内容或切分超大章可用 --rename-heading、--volume-start、--insert-before、--replace、--split，配合 --fingerprint 使用。多本另存请用 --out-dir 和 --format。安装版会把专用 shim 目录接入用户 PATH 并注册 App Paths（自动清理旧安装目录的 PATH 项），安装完可直接运行 jingshuge-cli、jsg 或 txt2epub；免安装版可选运行 .\jingshuge-cli.exe ai-setup 完成同样设置。图形界面请双击 jingshuge.exe。'
$signatureText = '未经代码签名'
if ($SigningThumbprint) {
  foreach ($name in @('jingshuge.exe','jingshuge_engine.dll','jingshuge-cli.exe')) {
    $binary = Join-Path $packageFolder $name
    if (Test-Path -LiteralPath $binary -PathType Leaf) {
      & (Join-Path $PSScriptRoot 'verify_signature.ps1') -Path $binary -Thumbprint $SigningThumbprint -Sign
    }
  }
  $signatureText = '净书阁程序和引擎已通过代码签名及时间戳校验'
}

@"
# 净书阁 $Version

去芜存菁，净字成书

完整解压文件夹后双击 jingshuge.exe 启动图形界面。请保留旁边的 DLL 和 data 文件夹。此包适用于 Windows x64，$signatureText。

1. “选择文件”：选择或拖入一本 TXT、EPUB 或 DOCX，书稿只在本机处理；已载入后仍可直接拖入新书稿更换，也可点击“更换书稿”。
2. “章节分卷”：查看编码、行数、卷数、章节数、平均字数和每章字数；可按章名或章号查找，并将章节设为卷首。
3. “清理正文”：左侧按广告、分隔线、章尾等类别查看建议，右侧并排对照原稿与清理结果；广告和分隔线默认清理，逐项检查后可保留原文或修改。按原稿行号可预览并编辑正文。超大章可查看正文并人工切分，或明确确认保留原文；导出前也会检查未确认项目。
4. “书籍信息”：填写书名、作者、译者、出版社、ISBN、语言、分类和简介；可选择自己的 PNG 封面，也可生成古风封面并应用到封面预览。
5. “排版”：选择标准、舒朗、紧凑或自定义预设，调整字号、行高、边距和首行缩进；可嵌入随包字体、加入正文目录页，并追加自定义 CSS。原稿行首已有的空白会保留，首行缩进会在其上追加。
6. “导出”：选择保存目录并导出 EPUB 3、AZW3、KFX 或 UTF-8 TXT。AZW3/KFX 会先生成 EPUB，再由内置的 boko 0.6.0 库转换为未加密文件。未采纳的行保持原样，已有目标不会被覆盖；书稿内容变化会中止导出，另存期间可以取消。遇到 XML 禁用字符时，请先核对原稿，或另存为 TXT。文件发布后无法撤回。

顶部“转换/历史记录/关于”和设置抽屉用于全局操作；设置会记住输出目录、默认格式、主题、默认字体与排版、封面默认版式和默认保护词。浅色为宣纸朱砂，深色为墨砚纸墨，也可跟随系统。AZW3 为未加密 KF8；KFX 的显示与目录支持仍取决于目标阅读设备，建议先在设备上核对。

EPUB 导入默认保留原封面、插图原位、多级目录、常用富样式、脚注与内部链接（可在导出页勾选“保留原书 CSS 样式”）；DOCX 默认保留包内支持的插图原位与直接富格式、列表、表格、脚注和书签链接（不自动继承封面）；纯文本类书稿主要按行与分章规则整理，原排版不照搬。标题和清理建议都可能误判，分隔线可能是作者有意保留的内容。请保留原件，先用副本试读。输入限 256 MiB 和 4,194,304 行，电子书另有解压和文本限额。

$cliNote

项目许可证为 GPL-3.0-or-later（GPL-3.0 或更高版本），版权归 JingShuGe contributors 所有，见 LICENSE 与 NOTICE。对应源码见 https://github.com/moxingyuan88/jingshuge/tree/v$Version （可按仓库 README 的构建步骤自行构建）；boko 0.6.0 的对应源码归档随本包放在 licenses/boko/source。Flutter 及插件等第三方声明见 data/flutter_assets/NOTICES.Z，Flutter / Dart SDK 许可文本见 licenses/THIRD_PARTY_NOTICES.md；内置五款字体（宋体、黑体、楷体、仿宋、圆体，均为 SIL OFL 1.1 子集修改版并已改名）的版权、来源与许可见 data/flutter_assets/assets/fonts/OFL.txt。Rust 依赖许可文本与索引见 licenses/rust，注册源包未携带的官方许可补充见 licenses/supplements。AZW3/KFX 转换使用 boko 0.6.0（GPL-3.0-or-later）：其许可、官方源码归档、依赖许可与来源记录见 licenses/boko；boko 已编入 jingshuge_engine.dll，无需另外安装 Kindle 工具或转换组件。本包包含 Microsoft Visual C++ x64 运行库，版权归 Microsoft Corporation，再分发与许可说明见 licenses/vc-runtime/README.md。
"@ | Set-Content -LiteralPath (Join-Path $packageFolder '开始阅读.md') -Encoding utf8

$files = @(Get-ChildItem -LiteralPath $packageFolder -Recurse -File | ForEach-Object {
  [ordered]@{
    path = $_.FullName.Substring($packageFolder.Length + 1).Replace('\', '/')
    bytes = $_.Length
    sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
  }
})
$files | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $packageFolder 'files.sha256.json') -Encoding utf8
$zipPath = "$packageFolder.zip"
# Windows PowerShell 5 Compress-Archive uses backslashes in ZIP member names.
& python -B -m zipfile -c $zipPath $packageFolder
if ($LASTEXITCODE -ne 0) { throw 'Portable ZIP creation failed.' }
$manifest.Add([ordered]@{
  file = [System.IO.Path]::GetFileName($zipPath)
  includes_cli = $true
  bytes = (Get-Item -LiteralPath $zipPath).Length
  sha256 = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
})
$manifestJson = '[' + (($manifest | ForEach-Object { ConvertTo-Json -InputObject $_ -Depth 4 -Compress }) -join ',') + ']'
Set-Content -LiteralPath (Join-Path $OutputDirectory 'packages.json') -Value $manifestJson -Encoding utf8
Write-Output "Portable packages created at $OutputDirectory"

