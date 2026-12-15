param(
  [string]$BundleDirectory,
  [string]$CliExecutable,
  [string]$CrtDirectory,
  [string]$RustNoticesDirectory,
  [string]$OutputDirectory
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
if (-not $BundleDirectory) {
  $BundleDirectory = Join-Path $repositoryRoot 'apps\desktop\build\windows\x64\runner\Release'
}
if (-not $CliExecutable) {
  $CliExecutable = Join-Path $repositoryRoot 'target\release\jingshuge.exe'
}
if (-not $OutputDirectory) {
  $OutputDirectory = Join-Path $repositoryRoot "target\packages\$(Get-Date -Format 'yyyyMMdd-HHmmss')"
}
$BundleDirectory = [System.IO.Path]::GetFullPath($BundleDirectory)
$CliExecutable = [System.IO.Path]::GetFullPath($CliExecutable)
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

# Each run uses a fresh directory so existing packages are kept intact.
if (Test-Path -LiteralPath $OutputDirectory) {
  throw 'The output directory already exists. Choose a fresh output directory.'
}
New-Item -ItemType Directory -Path $OutputDirectory | Out-Null
$manifest = @()
foreach ($includeCli in @($false, $true)) {
  $packageName = if ($includeCli) { 'jingshuge-2.0.0-alpha.3-windows-x64-portable-with-cli' } else { 'jingshuge-2.0.0-alpha.3-windows-x64-portable-gui' }
  $packageFolder = Join-Path $OutputDirectory $packageName
  New-Item -ItemType Directory -Path $packageFolder | Out-Null
  Get-ChildItem -LiteralPath $BundleDirectory -File |
    Where-Object { $_.Extension -in @('.exe', '.dll') -and $_.Name -ne 'jingshuge.exe' } |
    ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $packageFolder }
  Copy-Item -LiteralPath (Join-Path $BundleDirectory 'data') -Destination $packageFolder -Recurse
  Get-ChildItem -LiteralPath $CrtDirectory -Filter '*.dll' -File |
    ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $packageFolder }
  Copy-Item -LiteralPath (Join-Path $repositoryRoot 'LICENSE') -Destination $packageFolder
  $licenseFolder = Join-Path $packageFolder 'licenses'
  New-Item -ItemType Directory -Path $licenseFolder | Out-Null
  Copy-Item -LiteralPath $RustNoticesDirectory -Destination (Join-Path $licenseFolder 'rust') -Recurse
  $supplementalLicenses = Join-Path $repositoryRoot 'third_party\rust-license-supplements'
  if (Test-Path -LiteralPath $supplementalLicenses -PathType Container) {
    Copy-Item -LiteralPath $supplementalLicenses -Destination (Join-Path $licenseFolder 'supplements') -Recurse
  }
  if ($includeCli) {
    Copy-Item -LiteralPath $CliExecutable -Destination (Join-Path $packageFolder 'jingshuge.exe')
  }
  $cliNote = if ($includeCli) {
    '本包还含独立命令行工具。运行 jingshuge.exe --help 查看说明。先用 jingshuge.exe review --text "书稿.txt" 复核建议，再用 jingshuge.exe export --out "新书.epub" "书稿.txt" 原样转换。只有明确指定 --accept 或 --apply-all 才会应用建议。多本另存请用 --out-dir 和 --format。'
  } else {
    '本包仅含图形界面。'
  }
  @"
# 净书阁 V2 · 2.0.0-alpha.3

去芜存菁，净字成书

完整解压文件夹后双击 jingshuge_desktop.exe。请保留旁边的 DLL 和 data 文件夹。此包适用于 Windows x64，属于未经签名的阶段预览。

1. 选择或拖入一本 TXT、EPUB 或 DOCX。书稿只在本机处理。目录和候选使用固定分页，可切卷、搜索和定位。目录最多预览 512 卷、合计 10,000 章，全书统计不受预览上限影响。
2. 打开“清理与导出”。按原稿行号核对建议，可保留、采纳或手工修改建议行。白名单按关键词保护整行，重新应用前请留意对已有选择的影响。修订与保护词只在本次复核有效。
3. 切到“导出”选择 EPUB 或 UTF-8 TXT，指定全新的文件名。未采纳的行保持原样。已有目标不会被覆盖，书稿内容变化会中止导出。遇到 XML 禁用字符时，请先核对原稿，或另存为 TXT。
4. 另存期间可查看处理阶段并点击“取消另存”。等待结果后再操作。取消成功时，本次复核中的修订仍可继续使用。文件发布后无法撤回。

电子书只提取正文文字，未保留原排版、封面、插图或独立脚注。标题和清理建议都可能误判，分隔线可能是作者有意保留的内容。请保留原件，先用副本试读。输入限 256 MiB 和 4,194,304 行，电子书另有解压和文本限额。

$cliNote

项目许可证为 GPL-3.0-or-later，见 LICENSE，配套源码归档随本阶段成果提供。Flutter 及插件等第三方声明见 data/flutter_assets/NOTICES.Z。Rust 依赖许可文本与索引见 licenses/rust，注册源包未携带的官方许可补充见 licenses/supplements。本包包含 Microsoft Visual C++ x64 运行库，相关组件保留各自的许可证。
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
  $manifest += [ordered]@{
    file = [System.IO.Path]::GetFileName($zipPath)
    includes_cli = $includeCli
    bytes = (Get-Item -LiteralPath $zipPath).Length
    sha256 = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
  }
}
$manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $OutputDirectory 'packages.json') -Encoding utf8
Write-Output "Alpha portable packages created at $OutputDirectory"
