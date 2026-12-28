// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

//! `ai-setup`：把净书阁命令行加入当前用户的 PATH 与 `App Paths`。
//!
//! PATH 只指向专用的 shim 目录（`%LOCALAPPDATA%\JingShuGe\cli`），而不是安装根目录，
//! 避免把同目录的卸载程序或内部工具暴露成全局命令。同时清理旧版本写入 PATH 的
//! 安装根目录（含 App Paths 与历史状态记录中的旧目录）。只改当前用户自己的设置，
//! `--remove` 撤回这些设置。

use std::env;
use std::io::{self, Write};
use std::path::Path;
use std::process::Command;

pub fn run(remove: bool, stdout: &mut impl Write) -> io::Result<u8> {
    if !cfg!(windows) {
        return Err(io::Error::other("ai-setup 只支持 Windows。"));
    }
    let executable = env::current_exe()?;
    let directory = executable
        .parent()
        .ok_or_else(|| io::Error::other("无法确定命令行程序所在目录。"))?
        .to_path_buf();
    let name = exe_name(&executable);

    let mut failures = 0;
    match update_system(&directory, &name, remove) {
        Ok(()) => writeln!(
            stdout,
            "{}",
            if remove {
                "已撤回当前用户的命令行 PATH 与 App Paths 设置。"
            } else {
                "已把命令行 shim 目录加入当前用户 PATH，并注册 App Paths；旧安装目录的 PATH 项已一并清理。"
            }
        )?,
        Err(error) => {
            failures += 1;
            writeln!(stdout, "系统设置未完成：{error}")?;
        }
    }
    Ok(u8::from(failures > 0))
}

fn exe_name(executable: &Path) -> String {
    executable.file_name().map_or_else(
        || "jingshuge-cli.exe".to_owned(),
        |value| value.to_string_lossy().into_owned(),
    )
}

fn update_system(directory: &Path, name: &str, remove: bool) -> io::Result<()> {
    let script = render_script(
        if remove {
            REMOVE_SCRIPT
        } else {
            INSTALL_SCRIPT
        },
        &directory.to_string_lossy(),
        name,
    );
    let encoded = encode_utf16_base64(&script);
    let output = Command::new("powershell.exe")
        .args([
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-EncodedCommand",
        ])
        .arg(encoded)
        .output()?;
    if output.status.success() {
        return Ok(());
    }
    let stderr = String::from_utf8_lossy(&output.stderr).trim().to_owned();
    let details = if stderr.is_empty() {
        String::from_utf8_lossy(&output.stdout).trim().to_owned()
    } else {
        stderr
    };
    Err(io::Error::other(if details.is_empty() {
        "PowerShell 执行失败，PATH 与注册表未改动。".to_owned()
    } else {
        details
    }))
}

fn quote(value: &str) -> String {
    format!("'{}'", value.replace('\'', "''"))
}

fn encode_utf16_base64(script: &str) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut bytes = Vec::with_capacity(script.len() * 2);
    for unit in script.encode_utf16() {
        bytes.extend(unit.to_le_bytes());
    }
    let mut encoded = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let second = *chunk.get(1).unwrap_or(&0);
        let third = *chunk.get(2).unwrap_or(&0);
        let value = (u32::from(chunk[0]) << 16) | (u32::from(second) << 8) | u32::from(third);
        encoded.push(char::from(TABLE[(value >> 18) as usize & 63]));
        encoded.push(char::from(TABLE[(value >> 12) as usize & 63]));
        encoded.push(if chunk.len() > 1 {
            char::from(TABLE[(value >> 6) as usize & 63])
        } else {
            '='
        });
        encoded.push(if chunk.len() > 2 {
            char::from(TABLE[value as usize & 63])
        } else {
            '='
        });
    }
    encoded
}

const BROADCAST_SCRIPT: &str = r#"
  try {
    $signature = '[DllImport("user32.dll", CharSet=CharSet.Auto, SetLastError=true)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
    $broadcast = Add-Type -MemberDefinition $signature -Name 'JsgEnvironment' -Namespace 'JsgAiSetup' -PassThru
    $result = [UIntPtr]::Zero
    $broadcast::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result) | Out-Null
  } catch {
  }
"#;

const INSTALL_SCRIPT: &str = r#"
$ErrorActionPreference = 'Stop'
$directory = __DIRECTORY__
$name = __NAME__
if ($directory.Length -gt 3) { $directory = $directory.TrimEnd('\') }
$executable = Join-Path $directory $name
$shimDir = Join-Path $env:LOCALAPPDATA 'JingShuGe\cli'
New-Item -ItemType Directory -Path $shimDir -Force | Out-Null
# Batch shims are written in the system ANSI code page so non-ASCII install paths work in cmd.exe.
# They invoke the real executable by full path (never symlinks), keeping sibling DLLs resolvable.
$cmdContent = "@echo off`r`n`"$executable`" %*`r`n"
foreach ($alias in @('jingshuge-cli.cmd', 'jsg.cmd', 'txt2epub.cmd')) {
  $aliasPath = Join-Path $shimDir $alias
  [System.IO.File]::WriteAllText($aliasPath, $cmdContent, [System.Text.Encoding]::Default)
}
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\' + $name
$legacyDirs = New-Object 'System.Collections.Generic.List[string]'
$legacyDirs.Add($directory)
$oldItem = Get-Item -Path $key -ErrorAction SilentlyContinue
if ($null -ne $oldItem) {
  $oldExe = [string]$oldItem.GetValue('')
  if ($oldExe) {
    $oldDir = [System.IO.Path]::GetDirectoryName($oldExe)
    if ($oldDir) { $legacyDirs.Add($oldDir) }
  }
}
New-Item -Path $key -Force | Out-Null
New-ItemProperty -Path $key -Name '(default)' -Value $executable -PropertyType String -Force | Out-Null
$stateKey = 'HKCU:\Software\JingShuGe\CliSetup'
$state = Get-ItemProperty -Path $stateKey -ErrorAction SilentlyContinue
if ($null -ne $state -and $state.PSObject.Properties['Directory']) {
  $previousDir = [string]$state.Directory
  if ($previousDir) { $legacyDirs.Add($previousDir) }
}
function ConvertTo-ComparablePath([string]$value) {
  if ($null -eq $value) { return '' }
  return $value.Trim().Trim('"').TrimEnd('\')
}
$shimComparable = ConvertTo-ComparablePath $shimDir
$legacyComparable = @($legacyDirs | ForEach-Object { ConvertTo-ComparablePath $_ } | Where-Object { $_.Length -gt 2 } | Select-Object -Unique)
$envKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $false)
$current = ''
if ($null -ne $envKey) {
  $current = [string]$envKey.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
  $envKey.Dispose()
}
$originalParts = @($current -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
$parts = New-Object 'System.Collections.Generic.List[string]'
foreach ($part in $originalParts) {
  $normalized = ConvertTo-ComparablePath $part
  if ([string]::Equals($normalized, $shimComparable, [StringComparison]::OrdinalIgnoreCase)) { continue }
  $isLegacy = $false
  foreach ($legacy in $legacyComparable) {
    if ([string]::Equals($normalized, $legacy, [StringComparison]::OrdinalIgnoreCase)) { $isLegacy = $true; break }
  }
  if ($isLegacy) { continue }
  $duplicate = $false
  foreach ($existing in $parts) {
    if ([string]::Equals((ConvertTo-ComparablePath $existing), $normalized, [StringComparison]::OrdinalIgnoreCase)) { $duplicate = $true; break }
  }
  if (-not $duplicate) { $parts.Add($part) }
}
$present = $false
foreach ($part in $originalParts) {
  if ([string]::Equals((ConvertTo-ComparablePath $part), $shimComparable, [StringComparison]::OrdinalIgnoreCase)) { $present = $true; break }
}
$parts.Add($shimDir)
$added = '0'
if ($null -ne $state -and [string]$state.ShimDirectory -eq $shimDir -and [string]$state.PathAdded -in @('0', '1')) {
  $added = [string]$state.PathAdded
} elseif (-not $present) {
  $added = '1'
}
New-ItemProperty -Path 'HKCU:\Environment' -Name 'Path' -Value ($parts -join ';') -PropertyType ExpandString -Force | Out-Null
New-Item -Path $stateKey -Force | Out-Null
New-ItemProperty -Path $stateKey -Name 'PathAdded' -Value $added -PropertyType String -Force | Out-Null
New-ItemProperty -Path $stateKey -Name 'Directory' -Value $directory -PropertyType String -Force | Out-Null
New-ItemProperty -Path $stateKey -Name 'ShimDirectory' -Value $shimDir -PropertyType String -Force | Out-Null
__BROADCAST__
"#;

const REMOVE_SCRIPT: &str = r#"
$ErrorActionPreference = 'Stop'
$directory = __DIRECTORY__
$name = __NAME__
if ($directory.Length -gt 3) { $directory = $directory.TrimEnd('\') }
$executable = Join-Path $directory $name
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\' + $name
$item = Get-Item -Path $key -ErrorAction SilentlyContinue
if ($null -ne $item) {
  $registered = [string]$item.GetValue('')
  if ($registered -and [string]::Equals($registered, $executable, [StringComparison]::OrdinalIgnoreCase)) {
    Remove-Item -Path $key -Recurse -Force
  }
}
$stateKey = 'HKCU:\Software\JingShuGe\CliSetup'
$state = Get-ItemProperty -Path $stateKey -ErrorAction SilentlyContinue
$added = ''
$shimDir = Join-Path $env:LOCALAPPDATA 'JingShuGe\cli'
if ($null -ne $state) {
  $added = [string]$state.PathAdded
  if ($state.PSObject.Properties['ShimDirectory'] -and [string]$state.ShimDirectory) { $shimDir = [string]$state.ShimDirectory }
}
function ConvertTo-ComparablePath([string]$value) {
  if ($null -eq $value) { return '' }
  return $value.Trim().Trim('"').TrimEnd('\')
}
$directoryComparable = ConvertTo-ComparablePath $directory
$shimComparable = ConvertTo-ComparablePath $shimDir
$removeShim = $false
if ($added -eq '1') { $removeShim = $true }
$envKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $false)
$current = ''
if ($null -ne $envKey) {
  $current = [string]$envKey.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
  $envKey.Dispose()
}
if ($current -ne '') {
  $parts = @($current -split ';' | ForEach-Object { $_.Trim() } | Where-Object {
    if ([string]::IsNullOrWhiteSpace($_)) { return $false }
    $normalized = ConvertTo-ComparablePath $_
    # The install root itself is removed on uninstall even if it predates the shim layout.
    if ($directoryComparable.Length -gt 2 -and [string]::Equals($normalized, $directoryComparable, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    if ($removeShim -and [string]::Equals($normalized, $shimComparable, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    return $true
  })
  New-ItemProperty -Path 'HKCU:\Environment' -Name 'Path' -Value ($parts -join ';') -PropertyType ExpandString -Force | Out-Null
__BROADCAST__
}
if ($null -ne $state) { Remove-Item -Path $stateKey -Recurse -Force }
foreach ($alias in @('jingshuge-cli.cmd', 'jsg.cmd', 'txt2epub.cmd')) {
  $aliasPath = Join-Path $shimDir $alias
  if (Test-Path -LiteralPath $aliasPath) { Remove-Item -LiteralPath $aliasPath -Force -ErrorAction SilentlyContinue }
}
if (Test-Path -LiteralPath $shimDir) {
  try { [System.IO.Directory]::Delete($shimDir, $false) } catch {}
}
"#;

fn render_script(template: &str, directory: &str, name: &str) -> String {
    template
        .replace("__DIRECTORY__", &quote(directory))
        .replace("__NAME__", &quote(name))
        .replace("__BROADCAST__", BROADCAST_SCRIPT)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scripts_only_touch_the_user_environment_and_app_paths() {
        for script in [INSTALL_SCRIPT, REMOVE_SCRIPT] {
            assert!(!script.contains(".claude"));
            assert!(!script.contains(".codex"));
            assert!(!script.contains("CLAUDE.md"));
            assert!(!script.contains("AGENTS.md"));
            assert!(!script.contains("Get-Content"));
        }
    }

    #[test]
    fn powershell_scripts_are_utf16_base64_encoded() {
        assert_eq!(encode_utf16_base64("hi"), "aABpAA==");
        assert_eq!(encode_utf16_base64(""), "");
        assert_eq!(quote(r"C:\It's"), r"'C:\It''s'");
    }

    #[test]
    fn install_script_uses_isolated_shim_directory_and_cleans_legacy_roots() {
        let install = render_script(INSTALL_SCRIPT, r"C:\净书阁", "jingshuge-cli.exe");
        assert!(
            install
                .contains(r"'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\' + $name")
        );
        assert!(install.contains("Join-Path $env:LOCALAPPDATA 'JingShuGe\\cli'"));
        for alias in ["jingshuge-cli.cmd", "jsg.cmd", "txt2epub.cmd"] {
            assert!(install.contains(alias), "missing {alias}");
        }
        // Shims invoke the full executable path in ANSI encoding (no symlink DLL issues).
        assert!(install.contains("[System.IO.File]::WriteAllText($aliasPath, $cmdContent, [System.Text.Encoding]::Default)"));
        assert!(install.contains("$parts.Add($shimDir)"));
        assert!(!install.contains("$parts += $directory"));
        assert!(install.contains("New-ItemProperty -Path 'HKCU:\\Environment' -Name 'Path' -Value ($parts -join ';') -PropertyType ExpandString -Force | Out-Null"));
        assert!(install.contains("Name 'PathAdded'"));
        assert!(install.contains("Name 'ShimDirectory'"));
        // Legacy install roots come from current dir, previous App Paths and previous state.
        assert!(install.contains("$legacyDirs.Add($directory)"));
        assert!(install.contains("$legacyDirs.Add($oldDir)"));
        assert!(install.contains("$legacyDirs.Add($previousDir)"));
        assert!(install.contains(
            "[string]::Equals($normalized, $legacy, [StringComparison]::OrdinalIgnoreCase)"
        ));
        assert!(install.contains("RegistryValueOptions]::DoNotExpandEnvironmentNames"));
        assert!(!install.contains("__BROADCAST__"));
        assert!(install.contains("SendMessageTimeout"));
    }

    #[test]
    fn remove_script_cleans_shim_and_install_root_without_touching_other_apps() {
        let remove = render_script(REMOVE_SCRIPT, r"C:\净书阁", "jingshuge-cli.exe");
        assert!(remove.contains("Remove-Item -Path $key -Recurse -Force"));
        assert!(remove.contains("ExpandString"));
        assert!(remove.contains(
            "[string]::Equals($registered, $executable, [StringComparison]::OrdinalIgnoreCase)"
        ));
        assert!(!remove.contains("StartsWith"));
        assert!(remove.contains("if ($added -eq '1') { $removeShim = $true }"));
        assert!(remove.contains("[string]::Equals($normalized, $directoryComparable, [StringComparison]::OrdinalIgnoreCase)"));
        assert!(remove.contains("Remove-Item -Path $stateKey -Recurse -Force"));
        assert!(remove.contains("[System.IO.Directory]::Delete($shimDir, $false)"));
        assert!(remove.contains("SendMessageTimeout"));
    }
}
