#requires -Version 7.4
# Windows only. Never launch the original AVD or issue unscoped adb device commands.
[CmdletBinding()]
param([string]$SdkRoot, [string]$AvdHome)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$target = Join-Path $repo 'target\android-engine\api24'
$library = Join-Path $target 'jniLibs\x86_64\libjingshuge_engine.so'
$report = Get-Content -Raw -LiteralPath (Join-Path $target 'verification.json') | ConvertFrom-Json
$build = $report.targets | Where-Object abi -CEQ 'x86_64'
$symbols = @($build.verifiedExports)
if ($build.apiLevel -ne 24 -or $report.ndkVersion -notmatch '^\d+\.\d+\.\d+$' -or
    $symbols.Count -lt 11 -or ($symbols -cnotmatch '^[a-z_][a-z_0-9]*$') -or
    (Get-FileHash -LiteralPath $library -Algorithm SHA256).Hash -ne $build.sha256) {
  throw 'Rebuild both libraries with tool/build_android_engine.ps1 before testing.'
}
$generated = Get-Content -Raw -LiteralPath (Join-Path $repo 'crates\engine\src\frb_generated.rs')
if ($generated -notmatch 'FLUTTER_RUST_BRIDGE_CODEGEN_CONTENT_HASH:\s*i32\s*=\s*(-?\d+);') {
  throw 'Missing FRB generated content hash.'
}
$expectedHash = [int]$Matches[1]

function Find-AndroidSetting([string[]]$Names) {
  foreach ($scope in 'Process', 'User') {
    foreach ($key in $Names) {
      $value = [Environment]::GetEnvironmentVariable($key, $scope)
      if ($value) { return $value }
    }
  }
  throw "Supply a path explicitly or configure $($Names -join ' or ')."
}
if (!$SdkRoot) { $SdkRoot = Find-AndroidSetting 'ANDROID_HOME','ANDROID_SDK_ROOT' }
if (!$AvdHome) { $AvdHome = Find-AndroidSetting 'ANDROID_AVD_HOME' }
$SdkRoot = (Resolve-Path -LiteralPath $SdkRoot).ProviderPath
$sourceAvd = Join-Path $AvdHome 'medium_phone.avd'
$image = 'system-images/android-36/google_apis_playstore/x86_64/'
$config = Get-Content -LiteralPath (Join-Path $sourceAvd 'config.ini')
if (!($config -contains "image.sysdir.1=$image") -or !($config -contains 'abi.type=x86_64')) {
  throw 'Expected medium_phone with the API 36 Google Play x86_64 system image.'
}
$emulator = Join-Path $SdkRoot 'emulator\emulator.exe'
$adb = Join-Path $SdkRoot 'platform-tools\adb.exe'
$clang = Join-Path $SdkRoot "ndk\$($report.ndkVersion)\toolchains\llvm\prebuilt\windows-x86_64\bin\clang.exe"
foreach ($path in $emulator, $adb, $clang, (Join-Path $SdkRoot "$image/system.img")) {
  if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing Android tool or image: $path" }
}
$smoke = Join-Path $target 'smoke'
[void][IO.Directory]::CreateDirectory($smoke)
$probe = Join-Path $smoke 'probe'
$source = Join-Path $PSScriptRoot 'android_engine_probe.c'
& $clang --target=x86_64-linux-android24 -fPIE -pie -O2 -Wall -Wextra -Werror '-Wl,-z,max-page-size=16384' $source -ldl -o $probe
if ($LASTEXITCODE -ne 0) { throw 'NDK probe compilation failed.' }

function Get-SourceState {
  $files = @(Get-ChildItem -LiteralPath $sourceAvd -Filter 'userdata*' -File)
  $snapshots = Join-Path $sourceAvd 'snapshots'
  if (Test-Path -LiteralPath $snapshots) { $files += Get-ChildItem -LiteralPath $snapshots -File -Recurse }
  return ($files | Sort-Object FullName | ForEach-Object {
    "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)"
  }) -join [Environment]::NewLine
}
if (Get-Process -Name 'emulator','qemu-system-*' -ErrorAction SilentlyContinue) {
  throw 'Another emulator is active. No device was contacted.'
}
$before = Get-SourceState
$existingAdb = @(Get-Process -Name adb -ErrorAction SilentlyContinue)
$run = 'jsg_' + [Guid]::NewGuid().ToString('N')
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).ProviderPath.TrimEnd('\')
$stage = Join-Path $tempRoot $run
$homeAndroid = Join-Path $stage '.android'
$avds = Join-Path $homeAndroid 'avd'
$blank = Join-Path $avds "$run.avd"
$remote = "/data/local/tmp/$run"
$used = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Port
do { $consolePort = 2 * (Get-Random -Minimum 10000 -Maximum 20000) }
while ($consolePort -in $used -or ($consolePort + 1) -in $used)
$devicePort = $consolePort + 1
do { $serverPort = Get-Random -Minimum 40000 -Maximum 48000 } while ($serverPort -in $used)
$childEnv = @{
  ANDROID_HOME = $SdkRoot; ANDROID_SDK_ROOT = $SdkRoot; ANDROID_SDK_HOME = $stage
  ANDROID_USER_HOME = $homeAndroid; ANDROID_EMULATOR_HOME = $homeAndroid; ANDROID_AVD_HOME = $avds
  HOME = $stage; USERPROFILE = $stage; APPDATA = $stage; LOCALAPPDATA = $stage
  TEMP = $stage; TMP = $stage; ANDROID_SERIAL = $null; ADB_VENDOR_KEYS = $null
  ANDROID_ADB_SERVER_PORT = "$serverPort"; ADB_SERVER_SOCKET = "tcp:$serverPort"
  ADB_LOCAL_TRANSPORT_MAX_PORT = '5553'; ADB_MDNS_AUTO_CONNECT = '0'
}

function Start-TestProcess([string]$Exe, [string[]]$Options, [string]$Log) {
  $settings = @{
    FilePath = $Exe; ArgumentList = $Options; Environment = $childEnv; WorkingDirectory = $stage
    RedirectStandardOutput = "$stage\$Log.out"; RedirectStandardError = "$stage\$Log.err"
  }
  Start-Process @settings -WindowStyle Hidden -PassThru
}
function Assert-TestListener([Diagnostics.Process]$Process, [int]$Port) {
  $bindings = @(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue)
  if ($Process.HasExited -or !$bindings.Count -or
      ($bindings | Where-Object { $_.OwningProcess -ne $Process.Id -or $_.LocalAddress -notin '127.0.0.1','::1' })) {
    throw "Local port $Port is not exclusively owned by the test process."
  }
}
function Invoke-TestAdb([string[]]$Options, [switch]$AllowOffline) {
  if ($server.HasExited -or $guest.HasExited) { throw 'Isolated test process exited.' }
  # Quoted host paths may include spaces. All guest paths and symbol names are constrained.
  $quoted = $Options | ForEach-Object { '"' + $_ + '"' }
  $client = Start-TestProcess $adb (@('-H','127.0.0.1','-P',"$serverPort") + $quoted) 'client'
  if (!$client.WaitForExit(20000)) { $client.Kill(); throw 'Private adb request timed out.' }
  $client.WaitForExit()
  $output = [IO.File]::ReadAllText("$stage\client.out").Trim()
  if ($client.ExitCode -ne 0) {
    if ($AllowOffline) { return '' }
    throw "$output $([IO.File]::ReadAllText("$stage\client.err"))"
  }
  return $output
}
function Find-TestGuest {
  $filter = "Name='qemu-system-x86_64-headless.exe' AND ParentProcessId=$($launcher.Id)"
  $candidate = Get-CimInstance Win32_Process -Filter $filter | Where-Object {
    $_.CommandLine.Contains($run) -and $_.CommandLine.Contains('-read-only') -and $_.CommandLine.Contains('-no-window')
  }
  if ($candidate) { return [Diagnostics.Process]::GetProcessById($candidate.ProcessId) }
}
function Stop-TestProcess([Diagnostics.Process]$Process) {
  if ($Process -and !$Process.HasExited) {
    $Process.Kill()
    if (!$Process.WaitForExit(10000)) { throw 'A test process failed to exit.' }
  }
}
$server = $launcher = $guest = $result = $null
[void](New-Item -ItemType Directory -Path $stage)
try {
  [void][IO.Directory]::CreateDirectory($blank)
  @('avd.ini.encoding=UTF-8', "path=$blank", 'target=android-36') | Set-Content "$avds\$run.ini" -Encoding utf8NoBOM
  @("AvdId=$run", "avd.ini.displayname=$run", "image.sysdir.1=$image", 'abi.type=x86_64',
    'hw.cpu.arch=x86_64', 'hw.cpu.ncore=2', 'hw.ramSize=2048', 'hw.lcd.width=1080', 'hw.lcd.height=2400',
    'hw.lcd.density=420', 'disk.dataPartition.size=6G', 'tag.id=google_apis_playstore', 'PlayStore.enabled=true',
    'hw.sdCard=no', 'hw.keyboard=yes') | Set-Content "$blank\config.ini" -Encoding utf8NoBOM
  # Use a unique nonexistent USB serial, no local emulator scan, and no mDNS auto-connect.
  $server = Start-TestProcess $adb @('-L',"tcp:$serverPort",'--one-device',$run,'server','nodaemon') 'server'
  Start-Sleep -Seconds 1
  Assert-TestListener $server $serverPort
  $launcher = Start-TestProcess $emulator @('-avd',$run,'-ports',"$consolePort,$devicePort",
    '-no-window','-read-only','-no-snapshot','-no-audio','-no-metrics','-no-boot-anim','-no-cache',
    '-gpu','swiftshader','-accel','on','-camera-back','none','-camera-front','none') 'emulator'
  Write-Host 'Waiting for an isolated headless Android 36 emulator...'
  $deadline = [DateTime]::UtcNow.AddSeconds(180)
  do {
    Start-Sleep -Seconds 1
    if ($launcher.HasExited) { throw 'Headless emulator failed to start.' }
    if (!$guest) { $guest = Find-TestGuest }
    $listening = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Port
    if ($guest -and $devicePort -in $listening) { break }
    if ([DateTime]::UtcNow -gt $deadline) { throw 'Could not verify the headless QEMU child.' }
  } while ($true)
  Assert-TestListener $guest $devicePort
  Assert-TestListener $guest $consolePort
  Assert-TestListener $server $serverPort
  # Wait for the emulator to register with our server. Do not use adb connect
  # during cold boot, which can compete with the existing emulator transport.
  $device = @('-s',"emulator-$consolePort")
  do {
    Start-Sleep -Seconds 2
    if ([DateTime]::UtcNow -gt $deadline) { throw 'Android boot timed out.' }
    $ready = Invoke-TestAdb ($device + @('shell','getprop','sys.boot_completed')) -AllowOffline
  } while ($ready -ne '1')
  $qemu = Invoke-TestAdb ($device + @('shell','getprop','ro.boot.qemu'))
  $abi = Invoke-TestAdb ($device + @('shell','getprop','ro.product.cpu.abi'))
  $api = Invoke-TestAdb ($device + @('shell','getprop','ro.build.version.sdk'))
  if ($qemu -ne '1' -or $abi -ne 'x86_64' -or $api -ne '36') { throw 'Unexpected guest.' }
  Assert-TestListener $guest $devicePort
  $transport = Get-NetTCPConnection -State Established -OwningProcess $server.Id -RemotePort $devicePort
  if ($transport.RemoteAddress -notin '127.0.0.1','::1') { throw 'Unexpected adb transport.' }
  $guestLibrary = "$remote/libjingshuge_engine.so"
  Copy-Item -LiteralPath $probe,$library -Destination $stage
  [void](Invoke-TestAdb ($device + @('shell','mkdir',$remote)))
  [void](Invoke-TestAdb ($device + @('push','probe',"$remote/probe")))
  [void](Invoke-TestAdb ($device + @('push','libjingshuge_engine.so',$guestLibrary)))
  [void](Invoke-TestAdb ($device + @('shell','chmod','700',"$remote/probe")))
  $checksum = Invoke-TestAdb ($device + @('shell','sha256sum',$guestLibrary))
  if (($checksum -split '\s+')[0] -ne $build.sha256) { throw 'Guest library checksum mismatch.' }
  $result = Invoke-TestAdb ($device + @('shell',"$remote/probe",$guestLibrary) + $symbols) | ConvertFrom-Json
  if ($result.exports -ne $symbols.Count -or $result.contentHash -ne $expectedHash) { throw 'FRB ABI mismatch.' }
  [void](Invoke-TestAdb ($device + @('shell','rm',"$remote/probe",$guestLibrary)))
  [void](Invoke-TestAdb ($device + @('shell','rmdir',$remote)))
}
catch {
  foreach ($log in 'server.err','emulator.err','emulator.out','client.err') {
    $file = Join-Path $stage $log
    if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file -Tail 8 | Out-Host }
  }
  throw
}
finally {
  # Even on error the complete guest writable layer disappears with the test AVD.
  if ($launcher -and !$guest -and !$launcher.HasExited) { $guest = Find-TestGuest }
  Stop-TestProcess $guest
  Stop-TestProcess $launcher
  Stop-TestProcess $server
  $actual = (Resolve-Path -LiteralPath $stage).ProviderPath
  if ((Split-Path $actual -Parent) -ne $tempRoot -or (Split-Path $actual -Leaf) -cne $run) {
    throw 'Refusing to remove an unexpected temporary path.'
  }
  Remove-Item -LiteralPath $actual -Recurse -Force
  if ((Get-SourceState) -cne $before -or ($existingAdb | Where-Object HasExited)) {
    throw 'Original emulator data metadata or adb process state changed during the test.'
  }
}
$summary = [ordered]@{
  apiLevel = [int]$api; abi = $abi; sha256 = $build.sha256; verifiedExports = $symbols
  contentHash = $result.contentHash; pageSize = $result.pageSize; guestFilesRemoved = $true
  sourceAvdMetadataUnchanged = $true; existingAdbPreserved = $true
}
$summary | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $smoke 'result.json') -Encoding utf8NoBOM
$summary | ConvertTo-Json
