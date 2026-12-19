# Sync the shared Rust engine bindings and Android libraries from the main repository.
[CmdletBinding()]
param(
  [string]$SharedRepo,
  [int]$ApiLevel = 24,
  [switch]$BuildEngine,
  [switch]$SkipBindings,
  [switch]$SkipLibraries
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $SharedRepo) {
  $SharedRepo = (git -C $repoRoot rev-parse --show-toplevel)
  if ($LASTEXITCODE -ne 0 -or -not $SharedRepo) {
    throw 'Cannot find the shared JingShuGe repository root.'
  }
}
$SharedRepo = [System.IO.Path]::GetFullPath($SharedRepo)
$engineManifest = Join-Path $SharedRepo 'crates\engine\Cargo.toml'
if (-not (Test-Path -LiteralPath $engineManifest -PathType Leaf)) {
  throw "Shared repository not found. Pass -SharedRepo <path to 净书阁 仓库>. Looked in $SharedRepo"
}

if (-not $SkipBindings) {
  $bindingsSource = Join-Path $SharedRepo 'apps\desktop\lib\src\rust'
  $bindingsTarget = Join-Path $repoRoot 'lib\src\rust'
  [void][IO.Directory]::CreateDirectory($bindingsTarget)
  $copied = 0
  foreach ($file in Get-ChildItem -LiteralPath $bindingsSource -Filter '*.dart' -File) {
    Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $bindingsTarget $file.Name) -Force
    $copied += 1
  }
  if ($copied -eq 0) {
    throw "No generated Dart bindings found in $bindingsSource. Run tool/generate_bridge.ps1 in the shared repository first."
  }
  Write-Output "Synced $copied generated Dart bindings from $bindingsSource"
}

if (-not $SkipLibraries) {
  $engineRoot = Join-Path $SharedRepo "target\android-engine\api$ApiLevel"
  $verification = Join-Path $engineRoot 'verification.json'
  if ($BuildEngine -or -not (Test-Path -LiteralPath $verification -PathType Leaf)) {
    & (Join-Path $SharedRepo 'tool\build_android_engine.ps1') -ApiLevel $ApiLevel
    if ($LASTEXITCODE -ne 0) { throw 'Shared Android engine build failed.' }
  }
  $report = Get-Content -LiteralPath $verification -Raw -Encoding UTF8 | ConvertFrom-Json
  $destination = Join-Path $repoRoot 'android\app\src\main\jniLibs'
  $copied = 0
  foreach ($target in @($report.targets)) {
    $source = Join-Path $engineRoot "jniLibs\$($target.abi)\libjingshuge_engine.so"
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
      throw "Missing Android engine library for $($target.abi)."
    }
    $expected = [string]$target.sha256
    $actual = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($expected -and $actual -ne $expected) {
      throw "Engine library digest does not match verification.json for $($target.abi)."
    }
    $folder = Join-Path $destination $target.abi
    [void][IO.Directory]::CreateDirectory($folder)
    $copiedFile = Join-Path $folder 'libjingshuge_engine.so'
    Copy-Item -LiteralPath $source -Destination $copiedFile -Force
    if ((Get-FileHash -LiteralPath $copiedFile -Algorithm SHA256).Hash.ToLowerInvariant() -ne $actual) {
      throw "Engine library copy verification failed for $($target.abi)."
    }
    $copied += 1
  }
  if ($copied -eq 0) { throw 'verification.json does not contain any ABI targets.' }
  Write-Output "Synced $copied Android engine libraries to $destination"
}
