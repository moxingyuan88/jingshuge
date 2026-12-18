param(
  [ValidateSet('debug', 'release')]
  [string]$Configuration = 'release',
  [string]$FlutterExecutable = 'flutter'
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$desktopProject = Join-Path $repositoryRoot 'apps\desktop'
$temporaryDrive = $null
$flutterCommand = Get-Command $FlutterExecutable -ErrorAction SilentlyContinue

if (-not $flutterCommand) {
  throw 'Flutter was not found. Add it to PATH or pass -FlutterExecutable with its full path.'
}
foreach ($driveLetter in [char[]](90..80)) {
  $candidateDrive = "${driveLetter}:"
  $existingDrive = Get-PSDrive -Name "$driveLetter" -PSProvider FileSystem -ErrorAction SilentlyContinue
  if ($existingDrive -or (Test-Path "$candidateDrive\")) {
    continue
  }
  & subst.exe $candidateDrive $repositoryRoot
  if ($LASTEXITCODE -eq 0) {
    $temporaryDrive = $candidateDrive
    break
  }
}
if (-not $temporaryDrive) {
  throw 'Could not create an ASCII drive mapping for the Windows build.'
}
$mappedRepositoryRoot = "$temporaryDrive\"
$mappedDesktopProject = Join-Path $mappedRepositoryRoot 'apps\desktop'

Push-Location $repositoryRoot
try {
  $cargoConfiguration = @()
  $engineConfiguration = $Configuration.ToLowerInvariant()
  if ($engineConfiguration -eq 'release') {
    $cargoConfiguration = @('--release')
  }

  cargo build --locked @cargoConfiguration --package jingshuge-engine --package jingshuge-cli
  if ($LASTEXITCODE -ne 0) {
    throw 'Rust engine/CLI build failed.'
  }

  Push-Location $mappedDesktopProject
  try {
    $cmakeCache = Join-Path $desktopProject 'build\windows\x64\CMakeCache.txt'
    if (Test-Path -LiteralPath $cmakeCache) {
      $cachedHome = Select-String -LiteralPath $cmakeCache -Pattern '^CMAKE_HOME_DIRECTORY:INTERNAL=(.+)$'
      $expectedHome = "$mappedDesktopProject\windows".Replace('\', '/')
      if ($cachedHome -and $cachedHome.Matches[0].Groups[1].Value -ine $expectedHome) {
        & $flutterCommand.Source clean
        if ($LASTEXITCODE -ne 0) {
          throw 'Flutter could not clean build files from a previous project path.'
        }
      }
    }
    & $flutterCommand.Source build windows "--$Configuration"
    if ($LASTEXITCODE -ne 0) {
      throw 'Flutter Windows build failed.'
    }
  }
  finally {
    Pop-Location
  }

  $bundleConfiguration = $Configuration.Substring(0, 1).ToUpperInvariant() + $Configuration.Substring(1)
  $bundleDirectory = Join-Path $mappedDesktopProject "build\windows\x64\runner\$bundleConfiguration"
  $localBundleDirectory = Join-Path $desktopProject "build\windows\x64\runner\$bundleConfiguration"
  $engineLibrary = Join-Path $repositoryRoot "target\$engineConfiguration\jingshuge_engine.dll"
  $bundleLibrary = Join-Path $bundleDirectory 'jingshuge_engine.dll'
  $bokoExecutable = Join-Path $repositoryRoot 'third_party\boko\windows-x64\boko.exe'

  if (-not (Test-Path -LiteralPath $engineLibrary -PathType Leaf)) {
    throw "The Rust engine DLL was not produced at $engineLibrary"
  }
  if (-not (Test-Path -LiteralPath $bundleDirectory -PathType Container)) {
    throw "The Flutter app bundle was not produced at $bundleDirectory"
  }
  if (-not (Test-Path -LiteralPath $bokoExecutable -PathType Leaf)) {
    throw "The pinned boko sidecar was not found at $bokoExecutable"
  }

  Copy-Item -LiteralPath $engineLibrary -Destination $bundleLibrary -Force
  Copy-Item -LiteralPath $bokoExecutable -Destination (Join-Path $bundleDirectory 'boko.exe') -Force

  $previousEngineDll = $env:JINGSHUGE_ENGINE_DLL
  $previousBoko = $env:JINGSHUGE_BOKO
  try {
    $env:JINGSHUGE_ENGINE_DLL = $bundleLibrary
    $env:JINGSHUGE_BOKO = Join-Path $bundleDirectory 'boko.exe'
    Push-Location $mappedDesktopProject
    try {
      & $flutterCommand.Source test test\rust_bridge_smoke_test.dart
      if ($LASTEXITCODE -ne 0) {
        throw 'Flutter-to-Rust bridge smoke test failed.'
      }
    }
    finally {
      Pop-Location
    }
  }
  finally {
    $env:JINGSHUGE_ENGINE_DLL = $previousEngineDll
    $env:JINGSHUGE_BOKO = $previousBoko
  }

  Write-Output "Windows $Configuration bundle is ready at $localBundleDirectory"
}
finally {
  Pop-Location
  & subst.exe $temporaryDrive /D
}
