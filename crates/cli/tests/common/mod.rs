use std::ffi::OsStr;
use std::fs;
use std::path::PathBuf;
use std::process::{Command, Output};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use serde_json::Value;

static NEXT_DIRECTORY: AtomicU64 = AtomicU64::new(0);

// All fixtures are synthetic. Cleanup is limited to the exact generated files.
pub(super) struct Fixture {
    pub(super) directory: PathBuf,
    files: Vec<PathBuf>,
}

impl Fixture {
    pub(super) fn new() -> Self {
        let sequence = NEXT_DIRECTORY.fetch_add(1, Ordering::Relaxed);
        let timestamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .expect("system clock")
            .as_nanos();
        let directory = std::env::temp_dir().join(format!(
            "净书阁 CLI 合成测试 {} {timestamp} {sequence}",
            std::process::id()
        ));
        fs::create_dir(&directory).expect("create fixture directory");
        Self {
            directory,
            files: Vec::new(),
        }
    }

    pub(super) fn file(&mut self, name: &str, contents: impl AsRef<[u8]>) -> PathBuf {
        let path = self.output(name);
        fs::write(&path, contents).expect("write synthetic fixture");
        path
    }

    pub(super) fn output(&mut self, name: &str) -> PathBuf {
        let path = self.directory.join(name);
        self.files.push(path.clone());
        path
    }

    pub(super) fn run(&self, arguments: impl IntoIterator<Item = impl AsRef<OsStr>>) -> Output {
        Command::new(env!("CARGO_BIN_EXE_jingshuge"))
            .current_dir(&self.directory)
            .args(arguments)
            .output()
            .expect("run CLI process")
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        for path in &self.files {
            let _ = fs::remove_file(path);
        }
        let _ = fs::remove_dir(&self.directory);
    }
}

pub(super) fn json(output: &Output, expected_code: i32) -> Value {
    assert_eq!(
        output.status.code(),
        Some(expected_code),
        "stderr {}",
        String::from_utf8_lossy(&output.stderr)
    );
    assert_eq!(output.stderr.as_slice(), b"");
    serde_json::from_slice(&output.stdout).expect("one complete JSON document")
}
