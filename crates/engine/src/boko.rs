//! Conversion to AZW3/KFX through the pinned boko sidecar.
//!
//! The sidecar writes to a private temporary directory, and a result is
//! returned only after the process succeeds and its output passes a minimal
//! container-signature check. Publishing and collision checks stay in the
//! export workflow.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::time::{Duration, Instant};

use sha2::{Digest, Sha256};

const CONVERSION_TIMEOUT: Duration = Duration::from_secs(300);
const POLL_INTERVAL: Duration = Duration::from_millis(80);
const MAX_OUTPUT_BYTES: u64 = 512 * 1024 * 1024;
/// Pinned boko 0.6.0 executable identity from `third_party/boko/manifest.json`.
const PINNED_BYTES: u64 = 7_138_304;
const PINNED_SHA256: &str = "7474ee0dfa5b2c5acc39f2b7ec46eae8331694e87056b0b294a0ac15cd1a92d5";

fn binary_name() -> &'static str {
    if cfg!(windows) { "boko.exe" } else { "boko" }
}

fn verify_binary(path: &Path) -> Result<(), String> {
    let metadata = fs::metadata(path).map_err(|_| "无法读取 boko 组件信息。")?;
    if !metadata.is_file() || metadata.len() != PINNED_BYTES {
        return Err("boko 转换组件校验失败，请重新安装净书阁。".into());
    }
    let bytes = fs::read(path).map_err(|_| "无法读取 boko 转换组件。")?;
    if format!("{:x}", Sha256::digest(&bytes)) != PINNED_SHA256 {
        return Err("boko 转换组件校验失败，请重新安装净书阁。".into());
    }
    Ok(())
}

fn explicit_binary(path: PathBuf) -> Result<PathBuf, String> {
    if path.is_file() {
        return Ok(path);
    }
    if path.is_dir() {
        let candidate = path.join(binary_name());
        if candidate.is_file() {
            return Ok(candidate);
        }
    }
    Err("JINGSHUGE_BOKO 指向的 boko 组件不存在。".into())
}

/// Locate the pinned sidecar next to the application (or via `JINGSHUGE_BOKO`).
/// Development tree fallbacks are compiled in debug builds only.
pub(crate) fn executable() -> Result<PathBuf, String> {
    if let Some(path) = env::var_os("JINGSHUGE_BOKO") {
        let path = explicit_binary(PathBuf::from(path))?;
        verify_binary(&path)?;
        return Ok(path);
    }
    let name = binary_name();
    let mut candidates = Vec::new();
    if let Some(directory) = env::current_exe()
        .ok()
        .and_then(|path| path.parent().map(Path::to_path_buf))
    {
        candidates.push(directory.join(name));
    }
    #[cfg(debug_assertions)]
    {
        if let Ok(executable) = env::current_exe() {
            for ancestor in executable.ancestors().skip(1).take(6) {
                candidates.push(ancestor.join("third_party/boko/windows-x64").join(name));
            }
        }
        if let Ok(directory) = env::current_dir() {
            for relative in [
                "third_party/boko/windows-x64",
                "../../third_party/boko/windows-x64",
                "../third_party/boko/windows-x64",
            ] {
                candidates.push(directory.join(relative).join(name));
            }
        }
    }
    let path = candidates
        .into_iter()
        .find(|path| path.is_file())
        .ok_or_else(|| {
            "未找到 boko 转换组件。请确认它和净书阁程序位于同一目录，或通过 JINGSHUGE_BOKO 指定路径。"
                .to_owned()
        })?;
    verify_binary(&path)?;
    Ok(path)
}

fn stop(child: &mut Child) {
    let _ = child.kill();
    let _ = child.wait();
}

fn wait_for_conversion(
    child: &mut Child,
    format: &str,
    mut progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<(), String> {
    let stage = format!("转换为 {}", format.to_ascii_uppercase());
    let deadline = Instant::now() + CONVERSION_TIMEOUT;
    loop {
        match child.try_wait() {
            Ok(Some(status)) if status.success() => return Ok(()),
            Ok(Some(_)) => {
                return Err(format!(
                    "{} 转换未完成。请检查书稿、可用磁盘空间与 boko 组件后重试。",
                    format.to_ascii_uppercase()
                ));
            }
            Ok(None) => {}
            Err(_) => {
                stop(child);
                return Err("无法等待 boko 转换进程结束。".into());
            }
        }
        if Instant::now() >= deadline {
            stop(child);
            return Err("boko 转换超时。请缩小书稿或稍后重试。".into());
        }
        if let Err(error) = progress(&stage) {
            stop(child);
            return Err(error);
        }
        std::thread::sleep(POLL_INTERVAL);
    }
}

fn valid_container(format: &str, bytes: &[u8]) -> bool {
    match format {
        "azw3" => bytes.len() >= 68 && &bytes[60..68] == b"BOOKMOBI",
        "kfx" => bytes.starts_with(b"CONT"),
        _ => false,
    }
}

/// Convert EPUB bytes to an unencrypted AZW3 or KFX file with boko 0.6.0.
///
/// The callback is polled while the child process runs, so cancellation stops
/// the conversion and removes temporary files. The returned bytes are not
/// published here.
pub(crate) fn convert(
    epub: &[u8],
    format: &str,
    mut progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<Vec<u8>, String> {
    if !matches!(format, "azw3" | "kfx") {
        return Err("不支持的 boko 输出格式。".into());
    }
    let binary = executable()?;
    let stage = format!("转换为 {}", format.to_ascii_uppercase());
    progress(&stage)?;

    let directory = tempfile::Builder::new()
        .prefix("jingshuge-boko-")
        .tempdir()
        .map_err(|_| "无法创建转换临时目录，请检查系统临时目录。")?;
    let input = directory.path().join("input.epub");
    let output = directory.path().join(format!("output.{format}"));
    fs::write(&input, epub).map_err(|_| "无法写入转换临时文件，请检查磁盘空间。")?;

    let mut command = Command::new(&binary);
    command
        .arg("convert")
        .arg("-q")
        .arg("-t")
        .arg(format)
        .arg(&input)
        .arg(&output)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x0800_0000);
    }
    let mut child = command
        .spawn()
        .map_err(|_| "无法启动 boko 转换组件。请确认安装包完整且未被安全软件拦截。")?;
    wait_for_conversion(&mut child, format, &mut progress)?;

    let metadata = fs::metadata(&output).map_err(|_| "boko 未生成输出文件，请稍后重试。")?;
    if !metadata.is_file() || metadata.len() == 0 {
        return Err("boko 未生成有效的输出文件。".into());
    }
    if metadata.len() > MAX_OUTPUT_BYTES {
        return Err("转换后的电子书超过 512 MiB 上限。".into());
    }
    let bytes = fs::read(&output).map_err(|_| "无法读取 boko 转换结果。")?;
    if !valid_container(format, &bytes) {
        return Err("转换结果不是有效的 AZW3/KFX 容器，已停止导出。".into());
    }
    Ok(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pinned_binary_constants_match_the_manifest() {
        let manifest =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../../third_party/boko/manifest.json");
        let value: serde_json::Value =
            serde_json::from_slice(&fs::read(manifest).unwrap()).unwrap();
        let entry = value["files"]
            .as_array()
            .unwrap()
            .iter()
            .find(|entry| entry["path"] == "boko.exe")
            .expect("boko.exe manifest entry");
        assert_eq!(entry["bytes"].as_u64(), Some(PINNED_BYTES));
        assert_eq!(entry["sha256"].as_str(), Some(PINNED_SHA256));
    }

    #[test]
    fn tampered_or_short_binaries_are_rejected() {
        let directory = tempfile::tempdir().unwrap();
        let fake = directory.path().join("boko.exe");
        fs::write(&fake, b"not boko").unwrap();
        assert!(verify_binary(&fake).unwrap_err().contains("校验失败"));
        let padded = directory.path().join("padded.exe");
        fs::write(&padded, vec![0_u8; usize::try_from(PINNED_BYTES).unwrap()]).unwrap();
        assert!(verify_binary(&padded).unwrap_err().contains("校验失败"));
    }
}
