mod common;

use std::fs;

use common::{Fixture, json};

const BOOK: &str = "第一章 合成标题\r\n未标记的原始正文。\r---\n笔趣阁\r\n　独有内容（本章未完）仍在。\t\n尾行保留。";

fn fingerprint(fixture: &Fixture, book: &str) -> String {
    json(&fixture.run(["review", "--json", book]), 0)["results"][0]["result"]["fingerprint"]
        .as_str()
        .unwrap()
        .to_owned()
}

#[test]
fn manual_revisions_use_source_indices_and_keep_final_terminators() {
    let mut f = Fixture::new();
    let source = "第一章 出门\r\n向\r东。\n第二章 归来\r\n原句。";
    let input = f.file("a.txt", source);
    let hash = fingerprint(&f, "a.txt");
    let out = f.output("b.txt");
    let result = json(
        &f.run([
            "export",
            "--json",
            "--fingerprint",
            &hash,
            "--replace",
            "5",
            "新句。",
            "--join",
            "2",
            "--out",
            "b.txt",
            "a.txt",
        ]),
        0,
    );
    assert_eq!(result["results"][0]["result"]["applied"], 3);
    assert_eq!(
        fs::read_to_string(out).unwrap(),
        "第一章 出门\r\n向东。\n第二章 归来\r\n新句。"
    );
    assert_eq!(fs::read_to_string(input).unwrap(), source);
}

#[cfg(windows)]
#[test]
fn sidecar_formats_export_through_out_and_out_dir() {
    let mut f = Fixture::new();
    f.file("a.txt", BOOK);
    let azw3 = f.output("b.azw3");
    let result = json(
        &f.run([
            "export", "--json", "--title", "合成", "--out", "b.azw3", "a.txt",
        ]),
        0,
    );
    let bytes = fs::read(&azw3).unwrap();
    assert!(bytes.len() >= 68);
    assert_eq!(&bytes[60..68], b"BOOKMOBI");
    assert_eq!(
        result["results"][0]["result"]["output_bytes"],
        bytes.len() as u64
    );

    f.file("c.txt", BOOK);
    let kfx = f.output("c-整理.kfx");
    let result = json(
        &f.run([
            "export",
            "--json",
            "--title",
            "合成",
            "--out-dir",
            ".",
            "--format",
            "kfx",
            "c.txt",
        ]),
        0,
    );
    let bytes = fs::read(&kfx).unwrap();
    assert!(bytes.starts_with(b"CONT"));
    assert_eq!(
        result["results"][0]["result"]["output_bytes"],
        bytes.len() as u64
    );
}

#[test]
fn export_plan_carries_metadata_layout_and_cover() {
    let mut f = Fixture::new();
    f.file(
        "book.txt",
        "第一章 开端\n正文一。\n第二章 结尾\n结尾正文。\n",
    );
    let png = b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x01\0\0\0\x01\x08\x04\0\0\0\xb5\x1c\x0c\x02\0\0\0\x0bIDATx\xdac\x64\xf8\x0f\0\x01\x05\x01\x01\x27\x18\xe3\x66\0\0\0\0IEND\xaeB\x60\x82";
    f.file("cover.png", png);
    let plan = serde_json::json!({
        "schema_version": 1,
        "title": "计划书名",
        "author": "合成作者",
        "cover": "cover.png",
        "volume_starts": [{"chapter_index": 1, "name": "下卷"}],
        "metadata": {
            "language": "zh-CN",
            "subjects": ["小说"],
            "description": "一段合成简介。"
        },
        "layout": {
            "reader_layout": "standard",
            "merge_lines": false,
            "refresh_identifier": false
        }
    });
    f.file("plan.json", plan.to_string());
    let out = f.output("book.epub");
    let result = json(
        &f.run([
            "export",
            "--json",
            "--plan",
            "plan.json",
            "--out",
            "book.epub",
            "book.txt",
        ]),
        0,
    );
    assert_eq!(result["results"][0]["result"]["chapters"], 2);
    assert_eq!(result["results"][0]["result"]["volumes"], 2);
    assert!(
        result["results"][0]["result"]["output_bytes"]
            .as_u64()
            .unwrap()
            > 100
    );
    assert!(fs::read(&out).unwrap().starts_with(b"PK"));
}

#[test]
fn export_plan_rejects_multiple_inputs_and_manual_edits() {
    let mut f = Fixture::new();
    f.file("a.txt", "第一章 甲\n正文。\n");
    f.file("b.txt", "第一章 乙\n正文。\n");
    f.file("plan.json", r#"{"schema_version":1}"#);
    for args in [
        vec![
            "export",
            "--out",
            "o.epub",
            "--plan",
            "plan.json",
            "a.txt",
            "b.txt",
        ],
        vec![
            "export",
            "--out",
            "o.epub",
            "--plan",
            "plan.json",
            "--replace",
            "2",
            "改写",
            "a.txt",
        ],
        vec![
            "export",
            "--out",
            "o.epub",
            "--plan",
            "plan.json",
            "--accept",
            "2",
            "a.txt",
        ],
    ] {
        let output = f.run(&args);
        assert_eq!(output.status.code(), Some(2), "{args:?}");
        assert_eq!(output.stdout.as_slice(), b"");
        assert!(String::from_utf8_lossy(&output.stderr).contains("参数错误"));
    }
    let bad = f.run([
        "export",
        "--json",
        "--out",
        "o.epub",
        "--plan",
        "missing.json",
        "a.txt",
    ]);
    let report = json(&bad, 1);
    assert_eq!(report["results"][0]["error"]["code"], "export_failed");
    assert!(!f.directory.join("o.epub").exists());
}

#[test]
fn manual_edits_fail_closed() {
    let mut f = Fixture::new();
    f.file("a.txt", BOOK);
    let hash = fingerprint(&f, "a.txt");
    let out = f.output("b.txt");
    for edit in [
        vec!["--replace", "1", "改名"],
        vec!["--replace", "2", "第二章 新章"],
        vec!["--join", "2"],
        vec!["--join", "6"],
        vec!["--replace", "2", "改", "--protect", "正文"],
        vec!["--join", "5", "--replace", "6", "改"],
    ] {
        let mut args = vec![
            "export",
            "--json",
            "--out",
            "b.txt",
            "a.txt",
            "--fingerprint",
            hash.as_str(),
        ];
        args.extend(edit);
        json(&f.run(args), 1);
        assert!(!out.exists());
    }
    // A protected heading still cannot be replaced, even with multi-line text.
    let heading = [
        "export",
        "--json",
        "--out",
        "b.txt",
        "a.txt",
        "--fingerprint",
        hash.as_str(),
        "--replace",
        "1",
        "改\n名",
    ];
    json(&f.run(heading), 1);
    assert!(!out.exists());
}

#[test]
fn cancellation_ends_batch_with_valid_json() {
    let mut f = Fixture::new();
    f.file("stop", "");
    f.file("a.txt", BOOK);
    f.file("b.txt", BOOK);
    let result = json(
        &f.run([
            "export",
            "--json",
            "--cancel-file",
            "stop",
            "--out-dir",
            ".",
            "--format",
            "txt",
            "a.txt",
            "b.txt",
        ]),
        130,
    );
    assert_eq!(result["results"].as_array().unwrap().len(), 1);
    assert_eq!(result["results"][0]["error"]["code"], "cancelled");
    assert_eq!(fs::read_dir(&f.directory).unwrap().count(), 3);
}

#[test]
#[allow(clippy::too_many_lines)]
fn persisted_batch_resumes_without_republishing_and_rejects_changed_state() {
    let mut f = Fixture::new();
    f.file("stop", "");
    let a = f.file("a.txt", BOOK);
    f.file("b.txt", BOOK);
    let state = f.output("batch.json");
    let first = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--cancel-file",
        "stop",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    assert_eq!(first.status.code(), Some(130));
    assert_eq!(first.stdout.len(), 0);
    let partial: serde_json::Value = serde_json::from_slice(&fs::read(&state).unwrap()).unwrap();
    assert_eq!(partial["results"].as_array().unwrap().len(), 0);
    fs::remove_file(f.directory.join("stop")).unwrap();
    let resumed = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--resume",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    let report = json(&resumed, 0);
    assert_eq!(report["results"].as_array().unwrap().len(), 2);
    assert_eq!(report["stage"], "book_export");
    assert_eq!(report["results"][0]["path"], "a.txt");
    assert_eq!(report["results"][1]["path"], "b.txt");
    assert!(f.directory.join("a-整理.txt").exists());
    assert!(f.directory.join("b-整理.txt").exists());
    assert!(fs::read_to_string(&state).unwrap().contains("\"results\""));

    let parameter_change = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--resume",
        "--apply-all",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    assert_ne!(parameter_change.status.code(), Some(0));
    assert!(
        String::from_utf8_lossy(&parameter_change.stderr).is_empty(),
        "state errors under --json must stay JSON on stdout"
    );
    let parameter_report: serde_json::Value =
        serde_json::from_slice(&parameter_change.stdout).unwrap();
    assert_eq!(parameter_report["stage"], "book_export");
    assert_eq!(parameter_report["error"]["code"], "state_mismatch");
    assert_eq!(parameter_report["results"], serde_json::json!([]));
    assert!(
        parameter_report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("不匹配")
    );
    let reordered = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--resume",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "b.txt",
        "a.txt",
    ]);
    assert_ne!(reordered.status.code(), Some(0));
    let reordered_report: serde_json::Value = serde_json::from_slice(&reordered.stdout).unwrap();
    assert_eq!(reordered_report["error"]["code"], "state_mismatch");

    let corrupt = f.output("corrupt.json");
    fs::write(&corrupt, "{").unwrap();
    let bad = f.run([
        "export",
        "--json",
        "--state-file",
        "corrupt.json",
        "--resume",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    assert_ne!(bad.status.code(), Some(0));
    assert!(String::from_utf8_lossy(&bad.stderr).is_empty());
    let bad_report: serde_json::Value = serde_json::from_slice(&bad.stdout).unwrap();
    assert_eq!(bad_report["stage"], "book_export");
    assert_eq!(bad_report["error"]["code"], "state_corrupt");
    assert!(
        !bad_report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("EOF while parsing"),
        "state JSON errors should use a Chinese reason: {bad_report}"
    );
    fs::write(&a, BOOK.replace("正文", "变化")).unwrap();
    let changed = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--resume",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    assert_ne!(changed.status.code(), Some(0));
    let changed_report: serde_json::Value = serde_json::from_slice(&changed.stdout).unwrap();
    assert_eq!(changed_report["error"]["code"], "state_mismatch");

    // Missing state file, existing state without --resume and an unwritable
    // state directory all fail closed with structured state_* errors.
    let missing_state = f.run([
        "export",
        "--json",
        "--state-file",
        "nope.json",
        "--resume",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    let missing_report = json(&missing_state, 1);
    assert_eq!(missing_report["error"]["code"], "state_io");
    assert!(
        missing_report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("缺失")
    );
    let exists = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    let exists_report = json(&exists, 1);
    assert_eq!(exists_report["error"]["code"], "state_exists");
    let missing_dir = f.run([
        "export",
        "--json",
        "--state-file",
        "no-such-dir/batch.json",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    let missing_dir_report = json(&missing_dir, 1);
    assert_eq!(missing_dir_report["error"]["code"], "state_io");
    assert!(
        missing_dir_report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("不存在"),
        "io errors must be mapped to Chinese: {missing_dir_report}"
    );
}

#[test]
fn resume_fails_closed_when_output_was_published_before_state_update() {
    let mut f = Fixture::new();
    f.file("a.txt", BOOK);
    f.file("b.txt", BOOK);
    let state = f.output("batch.json");
    let initial = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);
    json(&initial, 0);
    let published = f.directory.join("a-整理.txt");
    let published_bytes = fs::read(&published).unwrap();

    // Simulate a process crash after publishing the first output but before
    // recording that item as complete in the batch state.
    let mut batch: serde_json::Value = serde_json::from_slice(&fs::read(&state).unwrap()).unwrap();
    batch["results"] = serde_json::json!([]);
    fs::write(&state, serde_json::to_vec(&batch).unwrap()).unwrap();
    let resumed = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--resume",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "b.txt",
    ]);

    assert_eq!(resumed.status.code(), Some(1));
    let report = json(&resumed, 1);
    assert_eq!(report["results"].as_array().unwrap().len(), 2);
    assert_eq!(report["results"][0]["error"]["code"], "export_failed");
    assert_eq!(fs::read(published).unwrap(), published_bytes);
    assert!(f.directory.join("b-整理.txt").exists());
}

#[test]
fn state_file_requires_json_and_reports_missing_inputs_per_file() {
    let mut f = Fixture::new();
    f.file("a.txt", BOOK);
    let rejected = f.run([
        "export",
        "--state-file",
        "batch.json",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "missing.txt",
    ]);
    assert_eq!(rejected.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&rejected.stderr).contains("--state-file 需要同时使用 --json"));
    assert!(!f.directory.join("batch.json").exists());

    let partial = f.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--out-dir",
        ".",
        "--format",
        "txt",
        "a.txt",
        "missing.txt",
    ]);
    let report = json(&partial, 1);
    assert_eq!(report["results"].as_array().unwrap().len(), 2);
    assert!(report["results"][0]["result"]["output"].is_string());
    assert_eq!(report["results"][1]["error"]["code"], "export_failed");
    assert!(f.directory.join("a-整理.txt").exists());
    assert!(f.directory.join("batch.json").exists());
}

#[test]
fn resume_is_bound_to_the_working_directory_and_checks_recorded_outputs() {
    use std::path::Path;
    use std::process::Command;

    let mut f = Fixture::new();
    let root = f.directory.clone();
    let first_dir = root.join("A");
    let second_dir = root.join("B");
    fs::create_dir_all(first_dir.join("out")).unwrap();
    fs::create_dir_all(second_dir.join("out")).unwrap();
    f.file("A/a.txt", BOOK);
    f.file("A/b.txt", BOOK);
    f.file("B/a.txt", BOOK);
    f.file("B/b.txt", BOOK);
    let state = f.output("resume-state.json");

    let run_in = |directory: &Path, arguments: &[&str]| {
        Command::new(env!("CARGO_BIN_EXE_jingshuge"))
            .current_dir(directory)
            .args(arguments)
            .output()
            .expect("run CLI process")
    };
    let initial = run_in(
        &first_dir,
        &[
            "export",
            "--json",
            "--state-file",
            "../resume-state.json",
            "--out-dir",
            "out",
            "--format",
            "txt",
            "a.txt",
            "b.txt",
        ],
    );
    json(&initial, 0);
    assert!(first_dir.join("out/a-整理.txt").exists());

    let elsewhere = run_in(
        &second_dir,
        &[
            "export",
            "--json",
            "--state-file",
            "../resume-state.json",
            "--resume",
            "--out-dir",
            "out",
            "--format",
            "txt",
            "a.txt",
            "b.txt",
        ],
    );
    assert_eq!(elsewhere.status.code(), Some(1));
    assert_eq!(elsewhere.stderr.as_slice(), b"");
    let elsewhere_report = json(&elsewhere, 1);
    assert_eq!(elsewhere_report["stage"], "book_export");
    assert_eq!(elsewhere_report["error"]["code"], "state_mismatch");
    assert!(
        elsewhere_report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("不匹配")
    );
    assert!(!second_dir.join("out/a-整理.txt").exists());

    fs::remove_file(first_dir.join("out/a-整理.txt")).unwrap();
    let missing_output = run_in(
        &first_dir,
        &[
            "export",
            "--json",
            "--state-file",
            "../resume-state.json",
            "--resume",
            "--out-dir",
            "out",
            "--format",
            "txt",
            "a.txt",
            "b.txt",
        ],
    );
    assert_eq!(missing_output.status.code(), Some(1));
    assert_eq!(missing_output.stderr.as_slice(), b"");
    let missing_report = json(&missing_output, 1);
    assert_eq!(missing_report["error"]["code"], "state_mismatch");
    assert!(
        missing_report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("缺失"),
        "report: {missing_report}"
    );
    assert!(state.exists());
    let _ = fs::remove_dir_all(&first_dir);
    let _ = fs::remove_dir_all(&second_dir);
}

#[test]
fn review_is_redacted_by_default_and_continues_after_failure() {
    let mut fixture = Fixture::new();
    let source = fixture.file("-书 稿.TXT", BOOK);
    let report = json(
        &fixture.run(["review", "--json", "不存在.txt", "--", "-书 稿.TXT"]),
        1,
    );
    assert_eq!(report["schema_version"], 1);
    assert_eq!(report["stage"], "cleanup_review");
    let entries = report["results"].as_array().unwrap();
    assert_eq!(entries.len(), 2);
    assert_eq!(entries[0]["error"]["code"], "review_failed");
    assert!(entries[0].get("result").is_none());
    assert_eq!(entries[1]["path"], "-书 稿.TXT");
    assert!(entries[1].get("error").is_none());
    let result = &entries[1]["result"];
    assert_eq!(result["total"], 3);
    assert_eq!(result["fingerprint"].as_str().unwrap().len(), 64);
    let rows = result["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 3);
    for (n, row) in rows.iter().enumerate() {
        assert_eq!(row["line"], 3 + n);
        assert_eq!(row["delete_line"], n < 2);
        assert!(row["reason"].is_string());
        assert!(row.get("original").is_none() && row.get("replacement").is_none());
    }
    for hidden in ["合成标题", "笔趣阁", "独有内容", "未标记的原始正文"] {
        assert!(!report.to_string().contains(hidden));
    }
    assert_eq!(fs::read(source).unwrap(), BOOK.as_bytes());
}

#[test]
fn text_flag_shows_only_flagged_lines_and_literal_protection_is_repeatable() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", BOOK);
    let report = json(
        &fixture.run([
            "review",
            "--text",
            "--json",
            "--protect",
            "---",
            "书.txt",
            "--protect",
            "笔趣",
        ]),
        0,
    );
    let result = &report["results"][0]["result"];
    assert_eq!(result["total"], 1);
    let row = &result["rows"][0];
    assert_eq!(row["line"], 5);
    assert_eq!(row["original"], "　独有内容（本章未完）仍在。\t");
    assert_eq!(row["replacement"], "　独有内容仍在。\t");
    assert!(!report.to_string().contains("未标记的原始正文"));
    for show in [false, true] {
        let mut args = vec!["review", "书.txt"];
        if show {
            args.push("--text");
        }
        let output = fixture.run(args);
        assert_eq!(output.status.code(), Some(0));
        let text = String::from_utf8(output.stdout).unwrap();
        assert!(text.contains("清理建议 3 条") && text.contains("第 5 行"));
        assert_eq!(text.contains("独有内容"), show);
        assert!(!text.contains("未标记的原始正文"));
    }
}

#[test]
fn default_export_preserves_decoded_text_and_refuses_overwrite() {
    let mut fixture = Fixture::new();
    let source = fixture.file("初稿.txt", BOOK);
    let destination = fixture.output("导出.TXT");
    let args = ["export", "--json", "--out", "导出.TXT", "初稿.txt"];
    let report = json(&fixture.run(args), 0);
    assert_eq!(report["stage"], "book_export");
    let result = &report["results"][0]["result"];
    assert_eq!(result["output"], "导出.TXT");
    assert_eq!(result["output_bytes"], BOOK.len());
    assert_eq!(result["applied"], 0);
    assert_eq!(result["output_hash"], fingerprint(&fixture, "初稿.txt"));
    assert_eq!(result["output_hash"], result["source_hash"]);
    assert!(!report.to_string().contains("独有内容"));
    fs::write(&destination, "已有文件").unwrap();
    let failure = json(&fixture.run(args), 1);
    assert_eq!(failure["results"][0]["error"]["code"], "export_failed");
    assert_eq!(fs::read_to_string(destination).unwrap(), "已有文件");
    let same = fixture.run(["export", "--out", "初稿.txt", "初稿.txt"]);
    assert_eq!(same.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&same.stdout).contains("已存在"));
    assert_eq!(fs::read(source).unwrap(), BOOK.as_bytes());
}

#[test]
fn accept_uses_original_numbers_and_rejects_protected_or_obsolete_rows() {
    let mut fixture = Fixture::new();
    let source = fixture.file("书.txt", BOOK);
    let destination = fixture.output("结果.txt");
    let hash = fingerprint(&fixture, "书.txt").to_ascii_uppercase();
    let args = [
        "export",
        "--json",
        "--accept",
        "5,3",
        "--fingerprint",
        &hash,
        "--out",
        "结果.txt",
        "书.txt",
    ];
    let error = json(
        &fixture.run(args.into_iter().chain(["--protect", "---"])),
        1,
    );
    assert!(
        error["results"][0]["error"]["message"]
            .as_str()
            .unwrap()
            .contains("已受保护")
    );
    assert!(!destination.exists());
    let report = json(&fixture.run(args), 0);
    assert_eq!(report["results"][0]["result"]["applied"], 2);
    assert_eq!(
        fs::read_to_string(&destination).unwrap(),
        BOOK.replace("---\n", "").replace("（本章未完）", "")
    );
    fs::remove_file(&destination).unwrap();
    fs::write(source, BOOK.replace("独有内容", "等长改字")).unwrap();
    let failure = json(&fixture.run(args), 1);
    assert!(
        failure["results"][0]["error"]["message"]
            .as_str()
            .unwrap()
            .contains("内容已变化")
    );
    assert!(!destination.exists());
}

#[test]
fn batch_adds_suffix_and_continues_past_conflicts_and_unreadable_files() {
    let mut fixture = Fixture::new();
    let existing = fixture.file("已有-整理.txt", "请勿覆盖");
    fixture.file("已有.txt", BOOK);
    let source = fixture.file("另一.本.txt", BOOK);
    let destination = fixture.output("另一.本-整理.txt");
    let report = json(
        &fixture.run([
            "export",
            "--json",
            "--apply-all",
            "--protect",
            "笔趣阁",
            "--out-dir",
            ".",
            "--format",
            "txt",
            "已有.txt",
            "丢失.txt",
            "另一.本.txt",
            "另一.本.txt",
        ]),
        1,
    );
    let entries = report["results"].as_array().unwrap();
    assert_eq!(entries.len(), 4);
    for n in [0, 1, 3] {
        assert_eq!(entries[n]["error"]["code"], "export_failed");
        assert!(entries[n].get("result").is_none());
    }
    assert_eq!(entries[2]["result"]["applied"], 2);
    assert_eq!(fs::read_to_string(existing).unwrap(), "请勿覆盖");
    assert_eq!(
        fs::read_to_string(destination).unwrap(),
        BOOK.replace("---\n", "").replace("（本章未完）", "")
    );
    assert_eq!(fs::read(source).unwrap(), BOOK.as_bytes());
}

#[test]
fn epub_export_reimports_through_both_commands_without_dropping_lines() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", BOOK);
    fixture.output("书-整理.epub");
    let dest = fixture.output("回读.txt");
    let export = fixture.run([
        "export",
        "--out-dir",
        ".",
        "--format",
        "epub",
        "--title",
        "书名 & 特殊符号",
        "书.txt",
    ]);
    assert_eq!(
        export.status.code(),
        Some(0),
        "{}",
        String::from_utf8_lossy(&export.stdout)
    );
    assert!(String::from_utf8_lossy(&export.stdout).contains("已应用 0 条"));
    assert_eq!(
        fingerprint(&fixture, "书-整理.epub"),
        fingerprint(&fixture, "书.txt")
    );
    let report = json(
        &fixture.run(["export", "--json", "--out", "回读.txt", "书-整理.epub"]),
        0,
    );
    assert_eq!(report["results"][0]["result"]["applied"], 0);
    assert_eq!(fs::read_to_string(dest).unwrap(), BOOK);
}

#[test]
fn batch_does_not_reimport_its_own_output_as_a_missing_input() {
    let mut fixture = Fixture::new();
    fixture.file("甲.txt", BOOK);
    fixture.file("乙.txt", "下一本");
    let first = fixture.output("甲-整理.txt");
    let last = fixture.output("乙-整理.txt");
    let report = json(
        &fixture.run([
            "export",
            "--json",
            "--out-dir",
            ".",
            "--format",
            "txt",
            "甲.txt",
            "甲-整理.txt",
            "乙.txt",
        ]),
        1,
    );
    let rows = report["results"].as_array().unwrap();
    assert_eq!(rows.len(), 3);
    assert_eq!(rows[1]["error"]["code"], "export_failed");
    assert!(rows[0]["result"].is_object() && rows[2]["result"].is_object());
    assert_eq!(fs::read_to_string(first).unwrap(), BOOK);
    assert_eq!(fs::read_to_string(last).unwrap(), "下一本");
    assert!(!fixture.directory.join("甲-整理-整理.txt").exists());
}

#[test]
fn missing_output_directory_fails_without_creating_it() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", BOOK);
    let result = json(
        &fixture.run([
            "export",
            "--json",
            "--out-dir",
            "不存在",
            "--format",
            "txt",
            "书.txt",
        ]),
        1,
    );
    assert_eq!(result["results"][0]["error"]["code"], "export_failed");
    assert!(!fixture.directory.join("不存在").exists());
}

#[test]
fn invalid_combinations_exit_two_and_do_not_create_outputs() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", BOOK);
    let hash = "a".repeat(64);
    for args in [
        vec!["review"],
        vec!["review", "--text", "--text", "书.txt"],
        vec!["review", "--out", "x.txt", "书.txt"],
        vec!["export", "书.txt"],
        vec!["export", "--out", "x.txt", "--text", "书.txt"],
        vec!["export", "--out", "x.txt", "--protect", "  ", "书.txt"],
        vec!["export", "--out", "x.txt", "--title", "", "书.txt"],
        vec!["export", "--out", "x.docx", "书.txt"],
        vec!["export", "--out", "x.txt", "书.txt", "书.txt"],
        vec!["export", "--out", "x.txt", "--out-dir", ".", "书.txt"],
        vec!["export", "--out-dir", ".", "书.txt"],
        vec!["export", "--out-dir", ".", "--format", "docx", "书.txt"],
        vec!["export", "--out", "x.txt", "--accept", "3", "书.txt"],
        vec!["export", "--out", "x.txt", "--fingerprint", "abc", "书.txt"],
        vec![
            "export",
            "--out",
            "x.txt",
            "--fingerprint",
            &hash,
            "--accept",
            "3",
            "--apply-all",
            "书.txt",
        ],
        vec![
            "export",
            "--out-dir",
            ".",
            "--format",
            "txt",
            "--fingerprint",
            &hash,
            "书.txt",
            "书.txt",
        ],
    ] {
        let output = fixture.run(&args);
        assert_eq!(output.status.code(), Some(2), "{args:?}");
        assert_eq!(output.stdout.as_slice(), b"");
        assert!(String::from_utf8_lossy(&output.stderr).contains("参数错误"));
    }
    // `--json` is consumed as the missing value of `--protect`, yet the token is
    // present, so the argument error is reported as one JSON object on stdout.
    let misplaced = fixture.run(["review", "--protect", "--json", "书.txt"]);
    assert_eq!(misplaced.status.code(), Some(2));
    let report: serde_json::Value = serde_json::from_slice(&misplaced.stdout).unwrap();
    assert_eq!(report["error"]["code"], "invalid_arguments");
    assert!(
        report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--protect")
    );
    for lines in ["0", "+1", "1,,3", "3,03", "1,", "A", "1 2", "2，3"] {
        let output = fixture.run([
            "export",
            "--out",
            "x.txt",
            "--fingerprint",
            &hash,
            "--accept",
            lines,
            "书.txt",
        ]);
        assert_eq!(output.status.code(), Some(2), "{lines}");
    }
    assert_eq!(fs::read_dir(&fixture.directory).unwrap().count(), 1);
}

#[test]
fn confirmed_headings_survive_cleanup_and_metadata_stays_out_of_navigation() {
    use std::io::{Read, Write};
    let mut fixture = Fixture::new();
    fixture.file("source.txt","书名：试排\r\n作者：合成\r\n起风\r\n前文[https://abc.example]连着后文。\r\n--------\r\n雨停\r\n结束。\r\n");
    let hash=json(&fixture.run(["review","--json","source.txt"]),0)["results"][0]["result"]["fingerprint"].as_str().unwrap().to_owned();
    fixture.file("plan.json",r#"{"schema_version":1,"chapters":[{"line":3,"title":"起风"},{"line":6,"title":"雨停"}],"metadata":{"date":"2024-02-29","series":"山&水","series_index":1,"identifier":"urn:synthetic:one"},"layout":{"chapter_links":true}}"#);
    let out = fixture.output("out.epub");
    let args = [
        "export",
        "--json",
        "--plan",
        "plan.json",
        "--watermarks",
        "--out",
        "out.epub",
        "source.txt",
    ];
    json(&fixture.run(args), 1);
    assert!(!out.exists());
    let mut valid = args.to_vec();
    valid.extend(["--fingerprint", &hash]);
    let data = json(&fixture.run(valid), 0);
    assert_eq!(data["results"][0]["result"]["applied"], 2);
    let audit = json(&fixture.run(["verify", "--json", "out.epub"]), 0);
    assert_eq!(audit["results"][0]["chapters"], 2);
    let checks = &audit["results"][0]["checks"];
    assert_eq!(checks.as_object().unwrap().len(), 14);
    assert_eq!(checks["导航"], "通过");
    assert_eq!(checks["章号"], "通过");
    assert_eq!(checks["封面"], "未声明");
    let mut zip = zip::ZipArchive::new(fs::File::open(&out).unwrap()).unwrap();
    let mut read = |name: &str| {
        let mut s = String::new();
        zip.by_name(name).unwrap().read_to_string(&mut s).unwrap();
        s
    };
    assert!(!read("EPUB/nav.xhtml").contains("卷前内容"));
    assert!(read("EPUB/package.opf").contains("山&amp;水"));
    assert!(read("EPUB/p2.xhtml").contains("前文连着后文。"));
    assert!(read("EPUB/p3.xhtml").contains("返回目录"));
    // Leave every linked resource present but break a fragment in the nav.
    let broken = fixture.output("broken.epub");
    let mut writer = zip::ZipWriter::new(fs::File::create(&broken).unwrap());
    for i in 0..zip.len() {
        let mut entry = zip.by_index(i).unwrap();
        let name = entry.name().unwrap().into_owned();
        let opts = zip::write::SimpleFileOptions::default().compression_method(entry.compression());
        writer.start_file(&name, opts).unwrap();
        if name == "EPUB/nav.xhtml" {
            let mut nav = String::new();
            entry.read_to_string(&mut nav).unwrap();
            writer
                .write_all(nav.replace("#chapter", "#missing").as_bytes())
                .unwrap();
        } else {
            std::io::copy(&mut entry, &mut writer).unwrap();
        }
    }
    writer.finish().unwrap();
    let bad = json(&fixture.run(["audit", "--json", "broken.epub"]), 1);
    assert_eq!(bad["results"][0]["checks"]["导航"], "失败");
    assert_eq!(bad["results"][0]["checks"]["NCX"], "通过");
}

#[test]
fn rename_keeps_chapter_number_and_guards_volume_boundaries() {
    let mut fixture = Fixture::new();
    fixture.file(
        "book.txt",
        "第一卷 春景\n第一章 晨\n合成正文。\n第二章 雨\n合成正文。\n第三章 霞\n合成正文。\n第二卷 秋景\n第一章 叶\n合成正文。\n第二章 月\n合成正文。\n第三章 水\n合成正文。",
    );
    let report = json(&fixture.run(["review", "--json", "book.txt"]), 0);
    let hash = report["results"][0]["result"]["fingerprint"]
        .as_str()
        .unwrap()
        .to_owned();
    let out = fixture.output("renamed.txt");
    let run = |name: &str| {
        fixture.run([
            "export",
            "--json",
            "--fingerprint",
            &hash,
            "--rename-heading",
            "1",
            "第一卷 春日",
            "--rename-heading",
            "2",
            name,
            "--out",
            "renamed.txt",
            "book.txt",
        ])
    };
    json(&run("第八章 改号"), 1);
    assert!(!out.exists());
    json(&run("晨光"), 0);
    assert!(
        fs::read_to_string(out)
            .unwrap()
            .starts_with("第一卷 春日\n第一章 晨光\n")
    );
}

#[test]
fn verify_reports_chapter_number_gaps_as_a_hint() {
    let mut f = Fixture::new();
    let source = "第一章 甲\n正文第一段。\n第二章 乙\n正文第二段。\n第五章 丙\n正文第三段。\n";
    f.file("a.txt", source);
    let out = f.output("b.epub");
    let exported = json(&f.run(["export", "--json", "--out", "b.epub", "a.txt"]), 0);
    assert_eq!(exported["results"][0]["result"]["chapters"], 3);
    let report = json(&f.run(["verify", "--json", "b.epub"]), 0);
    let result = &report["results"][0];
    assert_eq!(result["valid"], true, "章号缺口只提示，不判失败");
    assert_eq!(result["checks"]["章号"], "提示");
    assert_eq!(result["numbering_missing"], 2);
    assert_eq!(result["numbering_duplicates"], 0);
    assert!(fs::metadata(out).is_ok());
}
