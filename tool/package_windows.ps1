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
    $metadata = & cargo metadata --format-version 1 --locked --offline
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
  $packageName = if ($includeCli) { 'jingshuge-2.0.0-alpha.2-windows-x64-portable-with-cli' } else { 'jingshuge-2.0.0-alpha.2-windows-x64-portable-gui' }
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
    '本包含独立 CLI。运行 jingshuge.exe structure --titles "书稿一.txt" "书稿二.txt" 查看卷章目录，使用 --json 输出原文范围。运行 jingshuge.exe inspect --json --preview 0 "书稿一.txt" 查看行级候选统计。退出码 0 为全部成功，1 为至少一个文件失败，2 为参数错误。'
  } else {
    '本包仅含 GUI，不含独立 CLI。'
  }
  @"
# 净书阁 V2 阶段预览

完整解压此文件夹后双击 jingshuge_desktop.exe。请保留旁边的 DLL 和 data 文件夹。

本包面向 Windows x64，是未经签名的 alpha 阶段预览。可以选择或拖入单本 TXT，在本机按整本上下文分章分卷，查看卷章目录与原文行号，或切换到候选诊断。桌面目录最多显示 512 卷、合计 10000 章，统计覆盖全书。原始书稿不会被改写或上传。

目录为自动判断结果，遇到特殊标题可能漏章或误切。未识别出章节时，原始书稿仍完整保留。正文清理、手工修订和导出尚未开放。EPUB、DOCX 当前只可选中，解析还未开放。候选数量不能代表最终章节正确率。单文件限 256 MiB，整本结构解析另限 4,194,304 行。编码回退只能确认字节合法，不能保证语义上没有乱码。

$cliNote

已在本机 Windows 实际窗口中导入合成 TXT，检查切卷、跨卷按章号搜索、定位与候选诊断。其他电脑兼容性、长期使用、正式安装包和用户最终验收仍待验证。

项目许可证为 GPL-3.0-or-later，见 LICENSE，配套源码归档随本阶段成果提供。Flutter 及插件等第三方声明见 data/flutter_assets/NOTICES.Z。Rust 依赖许可文本与索引见 licenses/rust，注册源包未携带的官方许可补充见 licenses/supplements。本包包含 Microsoft Visual C++ x64 运行库，相关组件保留各自的许可证。
"@ | Set-Content -LiteralPath (Join-Path $packageFolder '开始阅读.md') -Encoding utf8

  $files = @(Get-ChildItem -LiteralPath $packageFolder -Recurse -File | ForEach-Object {
    [ordered]@{
      path = [System.IO.Path]::GetRelativePath($packageFolder, $_.FullName).Replace('\', '/')
      bytes = $_.Length
      sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    }
  })
  $files | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $packageFolder 'files.sha256.json') -Encoding utf8
  $zipPath = "$packageFolder.zip"
  Compress-Archive -LiteralPath $packageFolder -DestinationPath $zipPath -CompressionLevel Optimal
  $manifest += [ordered]@{
    file = [System.IO.Path]::GetFileName($zipPath)
    includes_cli = $includeCli
    bytes = (Get-Item -LiteralPath $zipPath).Length
    sha256 = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
  }
}
$manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $OutputDirectory 'packages.json') -Encoding utf8
Write-Output "Alpha portable packages created at $OutputDirectory"
