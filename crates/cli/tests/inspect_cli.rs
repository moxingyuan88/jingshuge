use std::ffi::OsStr;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use serde_json::Value;

static NEXT_DIRECTORY: AtomicU64 = AtomicU64::new(0);

// All fixtures are synthetic. Cleanup is limited to the exact generated files.
struct Fixture {
    directory: PathBuf,
    files: Vec<PathBuf>,
}

impl Fixture {
    fn new() -> Self {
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

    fn file(&mut self, name: &str, contents: impl AsRef<[u8]>) -> PathBuf {
        let path = self.directory.join(name);
        fs::write(&path, contents).expect("write synthetic fixture");
        self.files.push(path.clone());
        path
    }

    fn run(&self, arguments: impl IntoIterator<Item = impl AsRef<OsStr>>) -> Output {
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

fn json(output: &Output, expected_code: i32) -> Value {
    assert_eq!(
        output.status.code(),
        Some(expected_code),
        "stderr {}",
        String::from_utf8_lossy(&output.stderr)
    );
    assert_eq!(output.stderr.as_slice(), b"");
    serde_json::from_slice(&output.stdout).expect("one complete JSON document")
}

fn inspect_json(fixture: &Fixture, paths: &[&Path]) -> Output {
    fixture.run(
        [OsStr::new("inspect"), OsStr::new("--json")]
            .into_iter()
            .chain(paths.iter().map(|path| path.as_os_str())),
    )
}

#[test]
fn multiple_chinese_space_paths_produce_valid_json_without_titles_or_body_by_default() {
    let mut fixture = Fixture::new();
    let contents = "书名占位\n第一章 唯一标题甲\n唯一正文甲不得出现在报告\n第二章 唯一标题乙\n";
    let first = fixture.file("中文 书稿甲.txt", contents);
    let second = fixture.file("另一本 中文书稿.TXT", "第1章 唯一标题丙\n唯一正文丙\n");
    let report = json(&inspect_json(&fixture, &[&first, &second]), 0);
    assert_eq!(report["schema_version"], 1);
    assert_eq!(report["stage"], "line_candidates_only");
    let results = report["results"].as_array().expect("results array");
    assert_eq!(results.len(), 2);
    assert_eq!(
        results[0]["path"],
        first.to_str().expect("fixture Unicode path")
    );
    for result in results {
        assert!(result.get("error").is_none());
        assert_eq!(result["result"]["preview_limit"], 0);
        assert_eq!(result["result"]["preview"], serde_json::json!([]));
    }
    let serialized = report.to_string();
    assert!(!serialized.contains("唯一标题"));
    assert!(!serialized.contains("唯一正文"));
    assert_eq!(
        fs::read(first).expect("unchanged fixture"),
        contents.as_bytes()
    );
}

#[test]
fn human_output_is_chinese_candidate_statistics_with_no_default_title_or_body() {
    let mut fixture = Fixture::new();
    let path = fixture.file(
        "人读 报告.txt",
        "第一章 独有候选标题\n独有正文不可输出\n第二章 另一个标题\n",
    );
    let output = fixture.run([OsStr::new("inspect"), path.as_os_str()]);
    assert_eq!(output.status.code(), Some(0));
    assert_eq!(output.stderr.as_slice(), b"");
    let stdout = String::from_utf8(output.stdout).expect("UTF-8 output");
    assert!(stdout.contains("严格 2，宽松 2，仅宽松 0"));
    assert!(stdout.contains("最终分章与书稿导出尚未开放"));
    assert!(stdout.contains("候选标题预览已关闭"));
    assert!(!stdout.contains("独有候选标题"));
    assert!(!stdout.contains("独有正文"));
}

#[test]
fn explicit_preview_is_bounded_and_keeps_source_line_numbers() {
    let mut fixture = Fixture::new();
    let path = fixture.file(
        "限定 预览.txt",
        "普通前言内容\n第一章 唯一标题甲\n正文不输出\n第二章 唯一标题乙\n",
    );
    let output = fixture.run([
        OsStr::new("inspect"),
        OsStr::new("--json"),
        OsStr::new("--preview"),
        OsStr::new("1"),
        path.as_os_str(),
    ]);
    let report = json(&output, 0);
    let result = &report["results"][0]["result"];
    assert_eq!(result["strict_candidate_count"], 2);
    assert_eq!(result["preview_limit"], 1);
    assert_eq!(result["preview_truncated"], true);
    assert_eq!(result["preview"].as_array().expect("preview").len(), 1);
    assert_eq!(result["preview"][0]["line_number"], 2);
    assert!(
        result["preview"][0]["title"]
            .as_str()
            .expect("title")
            .contains("唯一标题甲")
    );
    assert!(!String::from_utf8_lossy(&output.stdout).contains("正文不输出"));
}

#[test]
fn file_failures_do_not_skip_later_files_and_have_exclusive_error_results() {
    let mut fixture = Fixture::new();
    let missing = fixture.directory.join("缺失.txt");
    let valid = fixture.file("成功.txt", "第一章 有效候选\n合成正文\n");
    let unsupported = fixture.file("不支持.epub", "synthetic");
    let invalid = fixture.file("无法解码.txt", [0xff, 0xfe, 0x00]);
    let report = json(
        &inspect_json(&fixture, &[&missing, &valid, &unsupported, &invalid]),
        1,
    );
    let results = report["results"].as_array().expect("results");
    assert_eq!(results.len(), 4);
    for result in results {
        assert_ne!(
            result.get("result").is_some(),
            result.get("error").is_some()
        );
    }
    assert_eq!(results[0]["error"]["code"], "read_failed");
    assert_eq!(results[0]["error"]["kind"], "not_found");
    assert_eq!(results[1]["result"]["strict_candidate_count"], 1);
    assert_eq!(results[2]["error"]["code"], "unsupported_extension");
    assert_eq!(results[3]["error"]["code"], "decode_failed");
}

#[test]
fn parameter_failures_exit_two_and_leave_stdout_empty() {
    let fixture = Fixture::new();
    for arguments in [
        vec!["inspect"],
        vec!["inspect", "--json", "--preview", "2001", "missing.txt"],
        vec!["inspect", "--preview"],
        vec!["inspect", "--json", "--unknown", "missing.txt"],
        vec!["inspect", "--", ""],
    ] {
        let output = fixture.run(arguments);
        assert_eq!(output.status.code(), Some(2));
        assert_eq!(output.stdout.as_slice(), b"");
        assert!(String::from_utf8_lossy(&output.stderr).contains("参数错误"));
    }
}

#[test]
fn separator_allows_a_file_name_that_starts_with_a_hyphen() {
    let mut fixture = Fixture::new();
    fixture.file("-中文 书稿.txt", "第一章 合成标题\n");
    let report = json(
        &fixture.run(["inspect", "--json", "--", "-中文 书稿.txt"]),
        0,
    );
    assert_eq!(report["results"][0]["path"], "-中文 书稿.txt");
    assert_eq!(report["results"][0]["result"]["strict_candidate_count"], 1);
}

#[test]
fn help_and_version_work_as_real_processes() {
    let fixture = Fixture::new();
    for arguments in [
        vec![],
        vec!["--help"],
        vec!["inspect", "--help"],
        vec!["--version"],
    ] {
        let output = fixture.run(arguments);
        assert_eq!(output.status.code(), Some(0));
        assert_eq!(output.stderr.as_slice(), b"");
        assert_ne!(output.stdout.as_slice(), b"");
    }
}

#[test]
fn nul_characters_are_counted_and_warned_without_exposing_titles_or_body() {
    let mut fixture = Fixture::new();
    let contents = "第一章 NUL测试独有标题\nNUL测试独有正文\0\0\n";
    let path = fixture.file("NUL 统计.txt", contents);
    let report = json(&inspect_json(&fixture, &[&path]), 0);
    assert_eq!(report["results"][0]["result"]["nul_character_count"], 2);
    assert_eq!(
        report["results"][0]["result"]["decoded_characters"],
        contents.chars().count()
    );
    let human = fixture.run([OsStr::new("inspect"), path.as_os_str()]);
    assert_eq!(human.status.code(), Some(0));
    let stdout = String::from_utf8(human.stdout).expect("UTF-8 human output");
    assert!(stdout.contains("警告　检测到 2 个 NUL 字符"));
    assert!(!stdout.contains("NUL测试独有标题"));
    assert!(!stdout.contains("NUL测试独有正文"));
    assert_eq!(
        fs::read(path).expect("unchanged input"),
        contents.as_bytes()
    );
}
