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

const CONVERSION_TIMEOUT: Duration = Duration::from_secs(300);
const POLL_INTERVAL: Duration = Duration::from_millis(80);
const MAX_OUTPUT_BYTES: u64 = 512 * 1024 * 1024;

fn binary_name() -> &'static str {
    if cfg!(windows) { "boko.exe" } else { "boko" }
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

/// Locate the pinned sidecar next to the application or in a development tree.
pub(crate) fn executable() -> Result<PathBuf, String> {
    if let Some(path) = env::var_os("JINGSHUGE_BOKO") {
        return explicit_binary(PathBuf::from(path));
    }
    let name = binary_name();
    let mut candidates = Vec::new();
    if let Some(directory) = env::current_exe()
        .ok()
        .and_then(|path| path.parent().map(Path::to_path_buf))
    {
        candidates.push(directory.join(name));
        candidates.push(directory.join("boko").join(name));
    }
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
    candidates
        .into_iter()
        .find(|path| path.is_file())
        .ok_or_else(|| {
            "未找到 boko 转换组件。请确认它和净书阁程序位于同一目录，或通过 JINGSHUGE_BOKO 指定路径。"
                .into()
        })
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
