# Build only the Rust shared library. No Gradle, Flutter, adb, SDK or rustup changes.
[CmdletBinding()]
param(
  [string]$SdkRoot,
  [ValidatePattern('^\d+\.\d+\.\d+$')]
  [string]$NdkVersion = '28.2.13676358',
  [ValidateRange(24, 999)]
  [int]$ApiLevel = 24,
  [switch]$Offline
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repository = Split-Path -Parent $PSScriptRoot
$targetRoot = Join-Path $repository "target\android-engine\api$ApiLevel"
$cargoTarget = Join-Path $targetRoot 'cargo'
$library = 'libjingshuge_engine.so'
$platforms = @(
  @{ Abi = 'arm64-v8a'; Triple = 'aarch64-linux-android'; Machine = 183 },
  @{ Abi = 'x86_64'; Triple = 'x86_64-linux-android'; Machine = 62 }
)
$requiredSymbols = @(
  'frb_get_rust_content_hash', 'frb_init_frb_dart_api_dl',
  'frb_pde_ffi_dispatcher_primary', 'frb_pde_ffi_dispatcher_sync',
  'frb_rust_vec_u8_new', 'frb_rust_vec_u8_resize', 'frb_rust_vec_u8_free',
  'frb_free_wire_sync_rust2dart_sse', 'frb_dart_fn_deliver_output',
  'frb_create_shutdown_callback', 'store_dart_post_cobject'
)

function Resolve-AndroidSdkDirectory {
  if ($SdkRoot) { return (Resolve-Path -LiteralPath $SdkRoot).ProviderPath }
  foreach ($scope in 'Process', 'User') {
    foreach ($key in 'ANDROID_HOME', 'ANDROID_SDK_ROOT') {
      $value = [Environment]::GetEnvironmentVariable($key, $scope)
      if ($value -and (Test-Path -LiteralPath $value -PathType Container)) {
        return (Resolve-Path -LiteralPath $value).ProviderPath
      }
    }
  }
  throw 'Android SDK missing. Set ANDROID_HOME or use -SdkRoot.'
}

function Set-AndroidBuildVariable([string]$Key, $Value) {
  if (-not $saved.ContainsKey($Key)) {
    $saved[$Key] = [Environment]::GetEnvironmentVariable($Key, 'Process')
  }
  # PowerShell 7.5+ can coerce $null to an existing, empty string. Cargo
  # treats an empty CARGO_ENCODED_RUSTFLAGS as an override, so remove it.
  if ($null -eq $Value) { $Value = [NullString]::Value }
  [Environment]::SetEnvironmentVariable($Key, $Value, 'Process')
}

function Test-AndroidLibrary([string]$Path, [hashtable]$Platform) {
  $file = [IO.File]::OpenRead($Path)
  try {
    $header = [byte[]]::new(20)
    if ($file.Read($header, 0, 20) -ne 20 -or
        [BitConverter]::ToString($header, 0, 7) -ne '7F-45-4C-46-02-01-01' -or
        [BitConverter]::ToUInt16($header, 16) -ne 3 -or
        [BitConverter]::ToUInt16($header, 18) -ne $Platform.Machine) {
      throw "Expected a little-endian ELF64 shared object for $($Platform.Abi)."
    }
  }
  finally { $file.Dispose() }

  $programs = & $readElf --wide --program-headers $Path
  if ($LASTEXITCODE -ne 0) { throw 'Cannot read ELF program headers.' }
  $alignments = @(
    foreach ($line in $programs) {
      if ($line -notmatch '^\s*LOAD\s+') { continue }
      $fields = $line.Trim() -split '\s+'
      $offset = [Convert]::ToUInt64($fields[1], 16)
      $address = [Convert]::ToUInt64($fields[2], 16)
      $align = [Convert]::ToUInt64($fields[-1], 16)
      if ($align -lt 16384 -or ($align -band ($align - 1)) -ne 0 -or
          ($address % $align) -ne ($offset % $align)) {
        throw "Invalid LOAD alignment for $($Platform.Abi): $line"
      }
      $align
    }
  )
  if ($alignments.Count -eq 0) { throw 'ELF has no LOAD segments.' }

  # Check the NDK's Android note rather than trusting the requested target alone.
  $note = & $readElf --hex-dump=.note.android.ident $Path
  if ($LASTEXITCODE -ne 0) { throw 'Cannot read the Android API note.' }
  $hex = -join @(
    foreach ($line in $note) {
      if ($line -match '^\s*0x[0-9a-f]+\s+((?:[0-9a-f]{8}\s+){1,4})') {
        $Matches[1] -replace '\s', ''
      }
    }
  )
  $apiHex = [BitConverter]::ToString([BitConverter]::GetBytes([int]$ApiLevel)).Replace('-', '')
  if ($hex -notmatch "416e64726f696400$apiHex") { throw "Missing or incorrect Android API $ApiLevel note." }

  $exports = & $nm --dynamic --defined-only --format=posix $Path
  if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect dynamic symbols.' }
  foreach ($name in $requiredSymbols) {
    if (-not ($exports -cmatch "^$name\s+[TW]\s")) { throw "Missing exported Flutter Rust bridge function: $name" }
  }
  $dynamic = & $readElf --dynamic --wide $Path
  if ($LASTEXITCODE -ne 0 -or -not ($dynamic -match '\(SONAME\).*\[libjingshuge_engine\.so\]')) {
    throw 'Unexpected native library SONAME.'
  }
  $needed = @(
    foreach ($entry in $dynamic) {
      if ($entry -match '\(NEEDED\).*\[([^\]]+)\]') { $Matches[1] }
    }
  )
  return [ordered]@{
    abi = $Platform.Abi
    rustTarget = $Platform.Triple
    elfMachine = $Platform.Machine
    apiLevel = $ApiLevel
    loadAlignments = $alignments
    needed = $needed
    verifiedExports = $requiredSymbols
    bytes = (Get-Item -LiteralPath $Path).Length
    sha256 = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
  }
}

$ndk = Join-Path (Resolve-AndroidSdkDirectory) "ndk\$NdkVersion"
$metadata = Get-Content -LiteralPath (Join-Path $ndk 'meta\platforms.json') -Raw | ConvertFrom-Json
if ($ApiLevel -lt $metadata.min -or $ApiLevel -gt $metadata.max) {
  throw "API level $ApiLevel is not supported by NDK $NdkVersion."
}
$revision = Get-Content -LiteralPath (Join-Path $ndk 'source.properties')
if (-not ($revision -match ('^Pkg\.Revision\s*=\s*' + [regex]::Escape($NdkVersion) + '\s*$'))) {
  throw 'The installed NDK does not match the requested version.'
}
$bin = Join-Path $ndk 'toolchains\llvm\prebuilt\windows-x86_64\bin'
$clang = Join-Path $bin 'clang.exe'
$ar = Join-Path $bin 'llvm-ar.exe'
$readElf = Join-Path $bin 'llvm-readelf.exe'
$nm = Join-Path $bin 'llvm-nm.exe'
foreach ($tool in $clang, $ar, $readElf, $nm) {
  if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) { throw "Missing NDK tool: $tool" }
}
$cargo = (Get-Command cargo.exe -CommandType Application).Source
$rustc = (Get-Command rustc.exe -CommandType Application).Source
$saved = @{}
Push-Location -LiteralPath $repository
try {
  $version = & $rustc --version
  if ($LASTEXITCODE -ne 0) { throw 'Rust compiler unavailable.' }
  # Encoded/global flags otherwise take priority over per-target Rust flags.
  Set-AndroidBuildVariable 'RUSTFLAGS' $null
  Set-AndroidBuildVariable 'CARGO_ENCODED_RUSTFLAGS' $null
  $reports = @()
  foreach ($platform in $platforms) {
    $triple = $platform.Triple
    $target = $triple.Replace('-', '_')
    $key = 'CARGO_TARGET_' + $target.ToUpperInvariant()
    $androidTarget = "--target=$triple$ApiLevel"
    $flags = @(
      "-Clink-arg=$androidTarget", '-Clink-arg=-Wl,-z,max-page-size=16384',
      '-Clink-arg=-Wl,-z,common-page-size=16384', "-Clink-arg=-Wl,-soname,$library",
      '-Cstrip=symbols'
    )
    Set-AndroidBuildVariable ($key + '_LINKER') $clang
    Set-AndroidBuildVariable ($key + '_RUSTFLAGS') ($flags -join ' ')
    foreach ($suffix in $triple, $target) {
      Set-AndroidBuildVariable "CC_$suffix" $clang
      Set-AndroidBuildVariable "AR_$suffix" $ar
      Set-AndroidBuildVariable "CFLAGS_$suffix" $androidTarget
    }
    $options = @('build', '--release', '--locked', '--lib', '--package', 'jingshuge-engine',
      '--target', $triple, '--target-dir', $cargoTarget)
    if ($Offline) { $options += '--offline' }
    Write-Host "Building $triple for Android API $ApiLevel..."
    & $cargo @options
    if ($LASTEXITCODE -ne 0) { throw "Android engine build failed for $triple." }
    $so = Join-Path $cargoTarget "$triple\release\$library"
    $reports += Test-AndroidLibrary $so $platform
  }
  # Publish only after both targets have passed all checks.
  foreach ($report in $reports) {
    $folder = Join-Path $targetRoot "jniLibs\$($report.abi)"
    [void][IO.Directory]::CreateDirectory($folder)
    $dest = Join-Path $folder $library
    Copy-Item -LiteralPath (Join-Path $cargoTarget "$($report.rustTarget)\release\$library") -Destination $dest -Force
    if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne $report.sha256) {
      throw "Native artifact copy failed for $($report.abi)."
    }
    Write-Host "Verified $($report.abi) $($report.bytes) bytes SHA-256 $($report.sha256)"
  }
  $summary = [ordered]@{ ndkVersion = $NdkVersion; rustc = $version; library = $library; targets = $reports }
  [IO.File]::WriteAllText((Join-Path $targetRoot 'verification.json'), ($summary | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
  Write-Output "Android engine libraries verified in $targetRoot"
}
finally {
  foreach ($key in $saved.Keys) { Set-AndroidBuildVariable $key $saved[$key] }
  Pop-Location
}
