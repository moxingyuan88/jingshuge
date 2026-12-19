// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

//! `ai-setup`：把净书阁命令行加入当前用户的 PATH 与 `App Paths`。
//!
//! 只动自己的注册表范围，不改其他工具的说明文件。`--remove` 撤回这些设置；
//! 安装和 `--remove` 都会清掉 2.0.6 曾写入 Claude Code / Codex 全局说明的
//! `jingshuge-ai` 标记段，帮助升级用户恢复原文件。

use std::env;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::Command;

const BEGIN_MARKER: &str = "<!-- jingshuge-ai:begin -->";
const END_MARKER: &str = "<!-- jingshuge-ai:end -->";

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
                "已从当前用户的 PATH 移除，并删除 App Paths 注册。"
            } else {
                "已加入当前用户的 PATH，并注册 App Paths。"
            }
        )?,
        Err(error) => {
            failures += 1;
            writeln!(stdout, "系统设置未完成：{error}")?;
        }
    }

    if let Ok(home) = home_directory() {
        for target in hint_targets(&home) {
            match remove_legacy_hint(&target) {
                Ok(true) => writeln!(stdout, "已清理旧版说明段：{}", target.display())?,
                Ok(false) if remove => {
                    writeln!(stdout, "没有旧版标记，跳过：{}", target.display())?;
                }
                Ok(false) => {}
                Err(error) => {
                    failures += 1;
                    writeln!(stdout, "未清理：{}（{error}）", target.display())?;
                }
            }
        }
    }
    Ok(u8::from(failures > 0))
}

fn home_directory() -> io::Result<PathBuf> {
    if let Some(profile) = env::var_os("USERPROFILE") {
        return Ok(PathBuf::from(profile));
    }
    match (env::var_os("HOMEDRIVE"), env::var_os("HOMEPATH")) {
        (Some(mut drive), Some(path)) => {
            drive.push(path);
            Ok(PathBuf::from(drive))
        }
        _ => Err(io::Error::other("无法确定当前用户的主目录。")),
    }
}

fn hint_targets(home: &Path) -> [PathBuf; 2] {
    [
        home.join(".claude").join("CLAUDE.md"),
        home.join(".codex").join("AGENTS.md"),
    ]
}

fn exe_name(executable: &Path) -> String {
    executable.file_name().map_or_else(
        || "jingshuge-cli.exe".to_owned(),
        |value| value.to_string_lossy().into_owned(),
    )
}

fn remove_legacy_hint(path: &Path) -> io::Result<bool> {
    if !path.is_file() {
        return Ok(false);
    }
    let original = fs::read_to_string(path)?;
    let Some(updated) = strip_hint(&original) else {
        return Ok(false);
    };
    fs::write(path, updated)?;
    Ok(true)
}

fn markers(text: &str) -> Option<(usize, usize)> {
    let start = text.find(BEGIN_MARKER)?;
    let end = text[start..].find(END_MARKER)? + start + END_MARKER.len();
    Some((start, end))
}

fn strip_hint(existing: &str) -> Option<String> {
    let (start, end) = markers(existing)?;
    let newline = if existing.contains("\r\n") {
        "\r\n"
    } else {
        "\n"
    };
    let prefix = existing[..start].trim_end_matches(['\r', '\n']);
    let suffix = existing[end..].trim_start_matches(['\r', '\n']);
    let mut updated = String::with_capacity(existing.len());
    updated.push_str(prefix);
    if !prefix.is_empty() {
        updated.push_str(newline);
        if !suffix.is_empty() {
            updated.push_str(newline);
        }
    }
    updated.push_str(suffix);
    Some(updated)
}

fn update_system(directory: &Path, name: &str, remove: bool) -> io::Result<()> {
    let script = (if remove {
        REMOVE_SCRIPT
    } else {
        INSTALL_SCRIPT
    })
    .replace("__DIRECTORY__", &quote(&directory.to_string_lossy()))
    .replace("__NAME__", &quote(name));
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

const INSTALL_SCRIPT: &str = r#"
$ErrorActionPreference = 'Stop'
$directory = __DIRECTORY__
$name = __NAME__
if ($directory.Length -gt 3) { $directory = $directory.TrimEnd('\') }
$executable = Join-Path $directory $name
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\' + $name
New-Item -Path $key -Force | Out-Null
New-ItemProperty -Path $key -Name '(default)' -Value $executable -PropertyType String -Force | Out-Null
$current = ''
$item = Get-ItemProperty -Path 'HKCU:\Environment' -Name 'Path' -ErrorAction SilentlyContinue
if ($null -ne $item) { $current = [string]$item.Path }
$parts = @($current -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' -and $_ -ne $directory })
$parts += $directory
New-ItemProperty -Path 'HKCU:\Environment' -Name 'Path' -Value ($parts -join ';') -PropertyType ExpandString -Force | Out-Null
try {
  $signature = '[DllImport("user32.dll", CharSet=CharSet.Auto, SetLastError=true)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
  $broadcast = Add-Type -MemberDefinition $signature -Name 'JsgEnvironment' -Namespace 'JsgAiSetup' -PassThru
  $result = [UIntPtr]::Zero
  $broadcast::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result) | Out-Null
} catch {
}
"#;

const REMOVE_SCRIPT: &str = r#"
$ErrorActionPreference = 'Stop'
$directory = __DIRECTORY__
$name = __NAME__
if ($directory.Length -gt 3) { $directory = $directory.TrimEnd('\') }
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\' + $name
$item = Get-Item -Path $key -ErrorAction SilentlyContinue
if ($null -ne $item) {
  $registered = [string]$item.GetValue('')
  if ($registered -and $registered.StartsWith($directory, [StringComparison]::OrdinalIgnoreCase)) {
    Remove-Item -Path $key -Recurse -Force
  }
}
$current = ''
$item = Get-ItemProperty -Path 'HKCU:\Environment' -Name 'Path' -ErrorAction SilentlyContinue
if ($null -ne $item) { $current = [string]$item.Path }
if ($current -ne '') {
  $parts = @($current -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' -and $_ -ne $directory })
  New-ItemProperty -Path 'HKCU:\Environment' -Name 'Path' -Value ($parts -join ';') -PropertyType ExpandString -Force | Out-Null
  try {
    $signature = '[DllImport("user32.dll", CharSet=CharSet.Auto, SetLastError=true)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
    $broadcast = Add-Type -MemberDefinition $signature -Name 'JsgEnvironment' -Namespace 'JsgAiSetup' -PassThru
    $result = [UIntPtr]::Zero
    $broadcast::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result) | Out-Null
  } catch {
  }
}
"#;

#[cfg(test)]
mod tests {
    use super::*;

    const BLOCK: &str = "<!-- jingshuge-ai:begin -->\n说明\n<!-- jingshuge-ai:end -->\n";

    #[test]
    fn removal_restores_the_original_text() {
        let original = "# 我的说明\n";
        let legacy = format!("{original}\n{BLOCK}");
        assert_eq!(strip_hint(&legacy).as_deref(), Some(original));
        assert_eq!(strip_hint(original), None);
        assert_eq!(strip_hint("前文\n"), None, "没有标记时不应修改");
    }

    #[test]
    fn removal_keeps_surrounding_text() {
        let text = "前文\n\n<!-- jingshuge-ai:begin -->\n说明\n<!-- jingshuge-ai:end -->\n\n后文\n";
        assert_eq!(strip_hint(text).as_deref(), Some("前文\n\n后文\n"));
    }

    #[test]
    fn crlf_files_keep_their_line_endings() {
        let text =
            "# 说明\r\n\r\n<!-- jingshuge-ai:begin -->\r\n说明\r\n<!-- jingshuge-ai:end -->\r\n";
        let updated = strip_hint(text).expect("应当移除标记段");
        assert_eq!(updated, "# 说明\r\n");
    }

    #[test]
    fn hint_targets_match_the_legacy_locations() {
        let home = Path::new(r"C:\Home\示例");
        let [claude, codex] = hint_targets(home);
        assert_eq!(claude, home.join(".claude").join("CLAUDE.md"));
        assert_eq!(codex, home.join(".codex").join("AGENTS.md"));
    }

    #[test]
    fn powershell_scripts_are_utf16_base64_encoded() {
        assert_eq!(encode_utf16_base64("hi"), "aABpAA==");
        assert_eq!(encode_utf16_base64(""), "");
        assert_eq!(quote(r"C:\It's"), r"'C:\It''s'");
    }

    #[test]
    fn scripts_register_and_remove_the_expected_registry_key() {
        let install = INSTALL_SCRIPT
            .replace("__DIRECTORY__", &quote(r"C:\净书阁"))
            .replace("__NAME__", &quote("jingshuge-cli.exe"));
        assert!(
            install
                .contains(r"'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\' + $name")
        );
        assert!(install.contains("$parts += $directory"));
        assert!(install.contains("ExpandString"));
        let remove = REMOVE_SCRIPT
            .replace("__DIRECTORY__", &quote(r"C:\净书阁"))
            .replace("__NAME__", &quote("jingshuge-cli.exe"));
        assert!(remove.contains("Remove-Item -Path $key -Recurse -Force"));
        assert!(remove.contains("$_.Trim()"));
    }
}
