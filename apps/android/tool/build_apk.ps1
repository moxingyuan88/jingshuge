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
  # Release APKs ship arm64-v8a only (real phones). The shared engine still
  # builds and verifies an x86_64 library, but packaging it doubled the APK size
  # for emulator-only use, so x86_64 is no longer bundled.
  & $flutter.Source build apk "--$Mode" --target-platform android-arm64
  if ($LASTEXITCODE -ne 0) { throw 'Flutter Android APK build failed.' }
} finally {
  Pop-Location
}
