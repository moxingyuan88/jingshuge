#requires -Version 5.1
# Extreme synthetic cases for structure/review/export. Output remains under ignored target/.
[CmdletBinding()]
param([int]$MiB = 16)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
if ($env:OS -ne 'Windows_NT') { throw 'This measurement requires Windows.' }
$cli = Join-Path $repo 'target\release\jingshuge.exe'
if (!(Test-Path $cli)) { throw 'Build target/release/jingshuge.exe first.' }
$id = [guid]::NewGuid().ToString('N')
$dir = Join-Path $repo "target\windows-book-bench\extreme-$id"
[void](New-Item -ItemType Directory $dir)
if (!('JingshugeMemory' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class JingshugeMemory {
  [StructLayout(LayoutKind.Sequential)]
  private struct Counters {
    public uint size, pageFaults;
    public UIntPtr peakWorkingSet, workingSet, peakPaged, paged,
                   peakNonPaged, nonPaged, pageFile, peakPageFile;
  }
  [DllImport("kernel32.dll", SetLastError=true)]
  private static extern bool K32GetProcessMemoryInfo(SafeProcessHandle handle, out Counters counters, uint size);
  public static ulong PeakBytes(Process process) {
    Counters counters;
    if (!K32GetProcessMemoryInfo(process.SafeHandle, out counters, (uint)Marshal.SizeOf(typeof(Counters))))
      throw new Win32Exception(Marshal.GetLastWin32Error());
    return counters.peakWorkingSet.ToUInt64();
  }
}
'@
}
$mode = @('dense-headings','long-line','blank-lines','large-file')
$samples = @()
foreach ($case in $mode) {
  $path = Join-Path $dir "$case.txt"
  $writer=[IO.StreamWriter]::new($path,$false,[Text.UTF8Encoding]::new($false))
  $writer.NewLine="`r`n"
  switch ($case) {
    'dense-headings' { $writer.WriteLine('第一章 合成标题'); for($i=1;$i -le 20000;$i++){ $writer.WriteLine("第$i 章 合成标题") }; for($i=0;$i -lt $MiB*8;$i++){ $writer.WriteLine('正文内容。') } }
    'long-line' { $writer.Write('第一章 合成标题'); $writer.Write("`r`n"); $writer.Write(('正文' * ([Math]::Max(1,[int]($MiB*128KB))))) }
    'blank-lines' { $writer.WriteLine('第一章 合成标题'); for($i=0;$i -lt 200000;$i++){ $writer.WriteLine() }; $writer.WriteLine('正文内容。') }
    'large-file' { $writer.WriteLine('第一章 合成标题'); $line='这是用于测量资源边界的合成正文。'; $target=$MiB*1MB; while($writer.BaseStream.Position -lt $target){$writer.WriteLine($line)} }
  }
  $writer.Dispose()
  $inputHash=(Get-FileHash $path -Algorithm SHA256).Hash.ToLowerInvariant(); $bytes=(Get-Item $path).Length
  foreach($op in @('structure','review','export')) {
    $out=Join-Path $dir "$case-out.txt"; $args=if($op -eq 'export'){@('export','--json','--out',$out,$path)}else{@($op,'--json',$path)}
    $quoted=($args | ForEach-Object { '"' + ($_ -replace '(\\*)"','$1$1\"' -replace '(\\+)$','$1$1') + '"' }) -join ' '
    $start=[Diagnostics.ProcessStartInfo]::new(); $start.FileName=$cli; $start.Arguments=$quoted; $start.WorkingDirectory=$dir; $start.UseShellExecute=$false; $start.CreateNoWindow=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
    $watch=[Diagnostics.Stopwatch]::StartNew(); $proc=[Diagnostics.Process]::Start($start); $stdoutTask=$proc.StandardOutput.ReadToEndAsync(); $stderrTask=$proc.StandardError.ReadToEndAsync(); $proc.WaitForExit(); $stdout=$stdoutTask.Result; $stderrText=$stderrTask.Result; $watch.Stop()
    $peak=[JingshugeMemory]::PeakBytes($proc); $exitCode=$proc.ExitCode
    $result=$null; try{$result=$stdout | ConvertFrom-Json}catch{}
    $outputHash=if(Test-Path $out){(Get-FileHash $out -Algorithm SHA256).Hash.ToLowerInvariant()}else{$null}
    $samples += [pscustomobject]@{case=$case;operation=$op;inputBytes=$bytes;inputSha256=$inputHash;exitCode=$exitCode;elapsedMs=[math]::Round($watch.Elapsed.TotalMilliseconds,2);peakWorkingSetBytes=$peak;outputSha256=$outputHash;jsonSchemaVersion=$result.schema_version;stderrBytes=$stderrText.Length}
    $proc.Dispose()
    if(Test-Path $out){Remove-Item $out}
  }
}
$summary=[ordered]@{schemaVersion=1;cliSha256=(Get-FileHash $cli -Algorithm SHA256).Hash.ToLowerInvariant();samples=$samples}
$summary | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $dir 'extreme-results.json') -Encoding utf8
$invalid = @($samples | Where-Object {
  $_.exitCode -ne 0 -or $_.jsonSchemaVersion -ne $(if ($_.operation -eq 'structure') { 2 } else { 1 }) -or $_.peakWorkingSetBytes -le 0 -or
  ($_.operation -eq 'export' -and !$_.outputSha256)
})
if ($invalid.Count -gt 0) {
  $invalid | Format-Table case,operation,exitCode,jsonSchemaVersion | Out-String | Write-Warning
  throw "Synthetic workload failed. See $dir"
}
Write-Output (Join-Path $dir 'extreme-results.json')
