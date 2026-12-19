# Build the Android APK after syncing shared bindings and engine libraries.
[CmdletBinding()]
param(
  [ValidateSet('debug', 'profile', 'release')]
  [string]$Mode = 'debug',
  [switch]$SkipSync,
  [switch]$BuildEngine
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $SkipSync) {
  & (Join-Path $PSScriptRoot 'sync_shared_engine.ps1') -BuildEngine:$BuildEngine
}
$flutter = Get-Command flutter.bat -ErrorAction SilentlyContinue
if (-not $flutter) {
  throw 'flutter.bat is not on PATH. Install Flutter 3.50.x before building the Android app.'
}
Push-Location -LiteralPath $repoRoot
try {
  # The shared engine only ships arm64-v8a and x86_64 libraries; building all
  # default ABIs would produce an APK that crashes on 32-bit devices.
  & $flutter.Source build apk "--$Mode" --target-platform android-arm64,android-x64
  if ($LASTEXITCODE -ne 0) { throw 'Flutter Android APK build failed.' }
} finally {
  Pop-Location
}
