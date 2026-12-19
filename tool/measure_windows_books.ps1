#requires -Version 7.4
# Windows only. Use the existing release binary and a fresh private test folder.
[CmdletBinding()]
param(
  [ValidateSet(1,16,64)][int[]]$SizesMiB = @(1,16,64),
  [ValidateSet('utf8','gb18030')][string[]]$Encodings = @('utf8','gb18030'),
  [switch]$SkipEpub
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'This benchmark uses the Windows peak working set counter.' }
$repo = Split-Path -Parent $PSScriptRoot
$cli = Join-Path $repo 'target\release\jingshuge.exe'
if (!(Test-Path -LiteralPath $cli -PathType Leaf)) { throw 'Build the release CLI first.' }
if (!$SizesMiB.Count -or !$Encodings.Count) { throw 'Choose at least one input size and encoding.' }
$cliHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $cli).Hash.ToLowerInvariant()
$version = (& $cli --version) -join ' / '
if ($LASTEXITCODE -ne 0) { throw 'CLI version query failed.' }
$os = Get-CimInstance Win32_OperatingSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$utf8 = [Text.UTF8Encoding]::new($false, $true)
[Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)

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

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool K32GetProcessMemoryInfo(
        SafeProcessHandle handle, out Counters counters, uint size);

    // Keep the child handle open through exit so even short peaks are recorded.
    public static ulong PeakBytes(Process process) {
        Counters counters;
        if (!K32GetProcessMemoryInfo(process.SafeHandle, out counters, (uint)Marshal.SizeOf<Counters>()))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        return counters.peakWorkingSet.ToUInt64();
    }
}
'@
}

# Use only common Chinese characters and punctuation in body lines. Their
# encoded width is constant in both test encodings, including at the last line.
function New-BookSample([string]$Path, [string]$EncodingName, [int]$SizeMiB) {
  $encoding = if ($EncodingName -eq 'utf8') { $utf8 } else {
    [Text.Encoding]::GetEncoding(54936, [Text.EncoderFallback]::ExceptionFallback, [Text.DecoderFallback]::ExceptionFallback)
  }
  $when = @('天刚放亮','傍晚收潮','午后雨停','早市散去','夜雾初起','月光渐亮','晨钟敲过','最后一班船靠岸')
  $where = @('河湾的旧码头','山脚下的茶馆','长桥南端的船坞','柳树旁的旧仓库','河滩上的石阶','集市西边的巷口','灯塔背后的平台','渡口北边的凉亭')
  $who = @('老船工','修桥的木匠','年轻的画师','看守灯塔的老人','渡船上的学徒','卖茶的姑娘','送信的少年','带路的向导')
  $action = @('重新摊开昨天画的水道图','对照旧地图辨认远处的山口','弯腰拾起一片刻着花纹的瓦','抬头望向刚刚亮起的窗户','收起搁在石桌上的笔记本','把一只折好的纸船放进水里','掸去竹筐上沾着的碎叶','仔细核对木牌上褪色的字迹')
  $sound = @('雨点落在青瓦上的脆响','小舟擦过芦苇的沙沙声','岸边忽远忽近的脚步声','远处石桥下回荡的水声','风吹过竹帘的声音','两只水鸟拍打翅膀的声音','晚归的人招呼同伴的喊声','旧木门缓缓打开的响动')
  $end = @('那条河道还藏在树林深处','昨晚留下的记号依旧清楚','桥洞里的水位又低了一寸','北边的云已经散开了','河口的小灯还没有熄灭','新修的堤岸已经露出水面','最后一只白鹭正飞向对岸','那艘挂着蓝布的船又回来了')
  $rng = [Random]::new(20261215)
  $pool = [string[]]::new(4096)
  for ($i = 0; $i -lt $pool.Length; $i++) {
    $pool[$i] = '　　' + $when[$rng.Next(8)] + '，' + $where[$rng.Next(8)] + '还留着一层薄薄的水汽。' +
      $who[$rng.Next(8)] + $action[$rng.Next(8)] + '，一时没有开口。窗外传来' + $sound[$rng.Next(8)] +
      '。大家沿着石板路又走了几步，才发现' + $end[$rng.Next(8)] + '。'
  }
  $width = $encoding.GetByteCount('山')
  $remaining = $SizeMiB * 1MB
  $chapter = $paragraphs = $characters = 0
  $eol = [Environment]::NewLine
  $sha = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
  $stream = [IO.File]::Open($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
  try {
    while ($remaining -gt 0) {
      $chunk = [Text.StringBuilder]::new()
      if ($remaining -gt 512) {
        $chapter++
        $title = "第$chapter" + '章 ' + $where[($chapter - 1) % $where.Count] + $eol
        [void]$chunk.Append($title)
        $remaining -= $encoding.GetByteCount($title)
      }
      for ($i = 0; $i -lt 40 -and $remaining -gt 0; $i++) {
        $line = $pool[$rng.Next($pool.Length)]
        $bytes = $line.Length * $width + 2
        if ($bytes -le $remaining) {
          [void]$chunk.Append($line).Append($eol)
          $remaining -= $bytes
        } else {
          # End exactly at the requested byte size without splitting a code point.
          $n = [Math]::Min($line.Length, [int][Math]::Floor($remaining / $width))
          $line = $line.Substring(0, $n) + ('.' * ($remaining - $n * $width))
          [void]$chunk.Append($line)
          $remaining = 0
        }
        $characters += $line.Length
        $paragraphs++
      }
      $text = $chunk.ToString()
      $payload = $encoding.GetBytes($text)
      $stream.Write($payload, 0, $payload.Length)
      $sha.AppendData($utf8.GetBytes($text))
    }
    $fingerprint = [Convert]::ToHexString($sha.GetHashAndReset()).ToLowerInvariant()
    if ($stream.Length -ne $SizeMiB * 1MB) { throw 'Synthetic size mismatch.' }
  } finally {
    $stream.Dispose()
    $sha.Dispose()
  }
  [ordered]@{
    encoding = $EncodingName; sizeMiB = $SizeMiB; inputBytes = $SizeMiB * 1MB
    lines = $paragraphs + $chapter; headings = $chapter
    meanBodyChars = [Math]::Round($characters / $paragraphs, 2)
    utf8Hash = $fingerprint
    inputHash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
  }
}

function Invoke-BookMeasurement([string[]]$Arguments) {
  $settings = [Diagnostics.ProcessStartInfo]::new($cli)
  $settings.WorkingDirectory = $folder
  $settings.CreateNoWindow = $true
  $settings.UseShellExecute = $false
  $settings.RedirectStandardOutput = $settings.RedirectStandardError = $true
  $settings.StandardOutputEncoding = $settings.StandardErrorEncoding = $utf8
  foreach ($argument in $Arguments) { $settings.ArgumentList.Add($argument) }
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $child = [Diagnostics.Process]::Start($settings)
  try {
    $stdout = $child.StandardOutput.ReadToEndAsync()
    $stderr = $child.StandardError.ReadToEndAsync()
    if (!$child.WaitForExit(180000)) {
      $child.Kill()
      $child.WaitForExit()
      throw 'Test command exceeded 180 seconds.'
    }
    $clock.Stop()
    $peak = [JingshugeMemory]::PeakBytes($child)
    $payload = $stdout.GetAwaiter().GetResult()
    $errors = $stderr.GetAwaiter().GetResult()
    if ($child.ExitCode -ne 0 -or !$peak) { throw "CLI measurement failed. $errors $payload" }
    $report = $payload | ConvertFrom-Json
    if ($report.results.Count -ne 1 -or $report.schema_version -ne $(if ($report.stage -eq 'book_structure') { 2 } else { 1 })) { throw 'Unexpected CLI report.' }
    [pscustomobject]@{
      result = $report.results[0].result
      elapsedMs = [Math]::Round($clock.Elapsed.TotalMilliseconds, 2)
      peakBytes = $peak
      peakMiB = [Math]::Round($peak / 1MB, 2)
    }
  } finally {
    $child.Dispose()
  }
}

function Measure-BookSample([string]$EncodingName, [int]$SizeMiB) {
  $source = Join-Path $folder 'input.txt'
  $plain = Join-Path $folder 'copy.txt'
  $epub = Join-Path $folder 'copy.epub'
  Write-Host "Preparing $EncodingName $SizeMiB MiB..."
  $sample = New-BookSample $source $EncodingName $SizeMiB
  $commands = [ordered]@{
    structure = @('structure','--json','input.txt')
    review = @('review','--json','input.txt')
    txt = @('export','--json','--out','copy.txt','input.txt')
  }
  if (!$SkipEpub -and $SizeMiB -eq 16) {
    $commands.epub = @('export','--json','--out','copy.epub','input.txt')
  }
  $measurements = @()
  foreach ($op in $commands.Keys) {
    $record = Invoke-BookMeasurement $commands[$op]
    $result = $record.result
    $outputBytes = $null
    if ($op -eq 'structure') {
      $book = $result.book
      $chapters = 0
      foreach ($volume in $book.volumes) { $chapters += $volume.chapters.Count }
      if ($book.total_lines -ne $sample.lines -or $result.input_bytes -ne $sample.inputBytes -or
          $result.encoding -ne $EncodingName -or $chapters -ne $sample.headings) {
        throw "Structure mismatch. Expected $($sample.lines) lines, $($sample.headings) headings / got $($book.total_lines) lines, $chapters chapters, $($result.encoding)."
      }
      $sample.chapters = $chapters
      $sample.volumes = $book.volumes.Count
    } elseif ($op -eq 'review') {
      if ($result.fingerprint -ne $sample.utf8Hash -or $result.chapters -ne $sample.chapters -or
          $result.volumes -ne $sample.volumes) { throw 'Review differs from source.' }
      $sample.suggestions = $result.total
    } else {
      $file = if ($op -eq 'txt') { $plain } else { $epub }
      $outputBytes = (Get-Item -LiteralPath $file).Length
      $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
      if ($result.source_hash -ne $sample.utf8Hash -or $result.output_hash -ne $hash -or
          $result.output_bytes -ne $outputBytes -or $result.applied -ne 0 -or
          $result.chapters -ne $sample.chapters -or $result.volumes -ne $sample.volumes) {
        throw 'Export receipt differs from the input or output.'
      }
      if ($op -eq 'txt' -and $hash -ne $sample.utf8Hash) { throw 'Exported text mismatch.' }
      if ($op -eq 'epub') {
        # This independent re-import is outside the export time and memory figures.
        $check = (Invoke-BookMeasurement @('review','--json','copy.epub')).result
        if ($check.fingerprint -ne $sample.utf8Hash -or $check.chapters -ne $sample.chapters) {
          throw 'EPUB round trip mismatch.'
        }
      }
    }
    $measurements += [ordered]@{
      operation = $op; elapsedMs = $record.elapsedMs; peakWorkingSetBytes = $record.peakBytes
      peakWorkingSetMiB = $record.peakMiB; outputBytes = $outputBytes
    }
    Write-Host "  $op  $($record.elapsedMs) ms  $($record.peakMiB) MiB"
  }
  if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $sample.inputHash) {
    throw 'Source changed during the benchmark.'
  }
  $sample.measurements = $measurements
  return $sample
}

$root = Join-Path $repo 'target\windows-book-bench'
$folder = Join-Path $root ([Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $folder)
$summary = [ordered]@{
  schemaVersion = 1; started = [DateTimeOffset]::Now.ToString('o'); cli = $version; cliSha256 = $cliHash
  os = $os.Caption; osBuild = $os.Version; cpu = $cpu.Name; cores = $cpu.NumberOfCores
  logicalProcessors = $cpu.NumberOfLogicalProcessors; visibleMemoryMiB = [Math]::Round($os.TotalVisibleMemorySize / 1024)
  powerShell = $PSVersionTable.PSVersion.ToString(); samples = @()
}
foreach ($size in $SizesMiB) {
  foreach ($name in $Encodings) {
    try {
      $summary.samples += Measure-BookSample $name.ToLowerInvariant() $size
    } finally {
      foreach ($leaf in 'input.txt','copy.txt','copy.epub') {
        $file = Join-Path $folder $leaf
        if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force }
      }
    }
  }
}
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $cli).Hash -ne $cliHash) { throw 'CLI binary changed.' }
$summary.completed = [DateTimeOffset]::Now.ToString('o')
$result = Join-Path $folder 'results.json'
$summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $result -Encoding utf8NoBOM
Write-Output "Verified results: $result"
