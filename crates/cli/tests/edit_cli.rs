mod common;

use std::fs;
use std::io::Read;

use common::{Fixture, json};

fn fingerprint(fixture: &Fixture, book: &str) -> String {
    json(&fixture.run(["review", "--json", book]), 0)["results"][0]["result"]["fingerprint"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn long_book() -> String {
    let fill = "甲".repeat(500);
    let mut text = String::from("第一章 长章\n");
    for _ in 0..50 {
        text.push_str(&fill);
        text.push('\n');
    }
    text.push_str("第二章 短章\n尾段。\n");
    text
}

#[test]
fn lines_reads_exact_body_lines_with_fingerprint_guard() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", "第一章 开头\n正文一。\n正文二。\n");
    let hash = fingerprint(&fixture, "书.txt");

    let report = json(
        &fixture.run([
            "lines",
            "--json",
            "--fingerprint",
            hash.as_str(),
            "--start",
            "2",
            "--count",
            "2",
            "书.txt",
        ]),
        0,
    );
    assert_eq!(report["stage"], "body_lines");
    let result = &report["results"][0]["result"];
    assert_eq!(result["start_line"], 2);
    assert_eq!(result["lines"], serde_json::json!(["正文一。", "正文二。"]));

    let human = fixture.run([
        "lines",
        "--fingerprint",
        hash.as_str(),
        "--start",
        "2",
        "--count",
        "1",
        "书.txt",
    ]);
    assert_eq!(human.status.code(), Some(0));
    let text = String::from_utf8(human.stdout).unwrap();
    assert!(text.contains("第 2 行　正文一。"), "{text}");

    let stale = fixture.run([
        "lines",
        "--json",
        "--fingerprint",
        &"a".repeat(64),
        "--start",
        "1",
        "书.txt",
    ]);
    let report = json(&stale, 1);
    let error = &report["results"][0]["error"];
    assert!(error["code"].is_string());
    assert!(
        error["message"].as_str().unwrap().contains("变化"),
        "{error}"
    );

    let missing_hash = fixture.run(["lines", "--json", "--start", "1", "书.txt"]);
    assert_eq!(missing_hash.status.code(), Some(2));
    let report: serde_json::Value = serde_json::from_slice(&missing_hash.stdout).unwrap();
    assert_eq!(report["error"]["code"], "invalid_arguments");
    assert!(
        report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--fingerprint")
    );

    let too_many = fixture.run([
        "lines",
        "--json",
        "--fingerprint",
        hash.as_str(),
        "--start",
        "1",
        "--count",
        "201",
        "书.txt",
    ]);
    assert_eq!(too_many.status.code(), Some(2));
    let report: serde_json::Value = serde_json::from_slice(&too_many.stdout).unwrap();
    assert!(
        report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--count")
    );
}

#[test]
#[allow(clippy::too_many_lines)]
fn split_plan_and_split_chapter_insert_a_new_chapter() {
    let mut fixture = Fixture::new();
    let source = long_book();
    fixture.file("长书.txt", &source);
    let hash = fingerprint(&fixture, "长书.txt");

    let plan = json(
        &fixture.run([
            "split-plan",
            "--json",
            "--fingerprint",
            hash.as_str(),
            "--chapter",
            "0",
            "长书.txt",
        ]),
        0,
    );
    assert_eq!(plan["stage"], "split_plan");
    let result = &plan["results"][0]["result"];
    assert_eq!(result["chapter_index"], 0);
    assert!(result["mode"].is_string());
    assert!(result["reason"].is_string());
    assert!(result["cuts"].is_array());
    assert!(result["batch_valid"].is_boolean());

    let out = fixture.output("拆分后.txt");
    let exported = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            hash.as_str(),
            "--split",
            "0",
            "27",
            "第一章 长章（续）",
            "--out",
            "拆分后.txt",
            "长书.txt",
        ]),
        0,
    );
    assert_eq!(exported["results"][0]["result"]["chapters"], 3);
    let receipt = &exported["results"][0]["result"];
    assert_eq!(receipt["source_oversized_chapter_count"], 1);
    assert_eq!(receipt["oversized_chapter_count"], 0);
    assert!(
        receipt.get("warnings").is_none(),
        "已切分解决的超大章不应再留在 warnings：{exported}"
    );
    let after_split = json(
        &fixture.run(["structure", "--json", "--summary", "拆分后.txt"]),
        0,
    );
    assert_eq!(
        after_split["results"][0]["result"]["oversized_chapters"],
        serde_json::json!([])
    );
    let text = fs::read_to_string(&out).unwrap();
    let lines: Vec<&str> = text.lines().collect();
    assert_eq!(lines[0], "第一章 长章");
    assert_eq!(lines[26], "第一章 长章（续）");
    assert_eq!(lines.len(), source.lines().count() + 1);
    assert_eq!(lines[lines.len() - 2], "第二章 短章");

    let not_body = fixture.run([
        "export",
        "--json",
        "--fingerprint",
        hash.as_str(),
        "--split",
        "0",
        "1",
        "第一章 长章（续）",
        "--out",
        "不应存在.txt",
        "长书.txt",
    ]);
    let report = json(&not_body, 1);
    let message = report["results"][0]["error"]["message"].as_str().unwrap();
    assert!(message.contains("--split 第 0 章第 1 行"), "{message}");
    assert!(!fixture.directory.join("不应存在.txt").exists());

    fixture.file("短书.txt", "第一章 短章\n只有一行正文。\n");
    let short_hash = fingerprint(&fixture, "短书.txt");
    let short_plan = fixture.run([
        "split-plan",
        "--json",
        "--fingerprint",
        short_hash.as_str(),
        "--chapter",
        "0",
        "短书.txt",
    ]);
    let report = json(&short_plan, 1);
    assert!(
        report["results"][0]["error"]["message"]
            .as_str()
            .unwrap()
            .contains("2 万")
    );
    let short_split = fixture.run([
        "export",
        "--json",
        "--fingerprint",
        short_hash.as_str(),
        "--split",
        "0",
        "2",
        "第二章 新章",
        "--out",
        "短-拆.txt",
        "短书.txt",
    ]);
    let report = json(&short_split, 1);
    assert!(
        report["results"][0]["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--split 第 0 章第 2 行")
    );
}

#[test]
fn volume_start_renames_and_heading_renames_combine_with_a_plan() {
    let mut fixture = Fixture::new();
    fixture.file(
        "书.txt",
        "第一章 甲\n正文甲。\n第二章 乙\n正文乙。\n第三章 丙\n正文丙。\n",
    );
    let hash = fingerprint(&fixture, "书.txt");

    let exported = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            hash.as_str(),
            "--rename-heading",
            "3",
            "第二章 改乙",
            "--volume-start",
            "1",
            "上卷",
            "--volume-start",
            "2",
            "下卷",
            "--out",
            "分卷.epub",
            "书.txt",
        ]),
        0,
    );
    let result = &exported["results"][0]["result"];
    assert_eq!(result["volumes"], 3);
    assert_eq!(result["chapters"], 3);
    assert_eq!(result["epub_check"]["valid"], true);
    assert!(
        result.get("warnings").is_none(),
        "small book has no warnings"
    );

    let verified = json(&fixture.run(["verify", "--json", "分卷.epub"]), 0);
    assert_eq!(verified["results"][0]["chapters"], 3);

    fixture.file(
        "plan.json",
        r#"{"schema_version":1,"title":"合成书名","volume_starts":[{"chapter_index":1,"name":"旧卷"}]}"#,
    );
    let planned = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "plan.json",
            "--fingerprint",
            hash.as_str(),
            "--rename-heading",
            "3",
            "第二章 改乙",
            "--volume-start",
            "1",
            "新卷",
            "--out",
            "计划.epub",
            "书.txt",
        ]),
        0,
    );
    assert_eq!(planned["results"][0]["result"]["volumes"], 2);
    let mut zip =
        zip::ZipArchive::new(fs::File::open(fixture.directory.join("计划.epub")).unwrap()).unwrap();
    let mut nav = String::new();
    zip.by_name("EPUB/nav.xhtml")
        .unwrap()
        .read_to_string(&mut nav)
        .unwrap();
    assert!(nav.contains("新卷"), "{nav}");
    assert!(!nav.contains("旧卷"), "{nav}");
    assert!(nav.contains("改乙"), "{nav}");

    let duplicate = fixture.run([
        "export",
        "--json",
        "--out",
        "x.epub",
        "--volume-start",
        "1",
        "上卷",
        "--volume-start",
        "1",
        "下卷",
        "书.txt",
    ]);
    assert_eq!(duplicate.status.code(), Some(2));
    let report: serde_json::Value = serde_json::from_slice(&duplicate.stdout).unwrap();
    assert!(
        report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--volume-start")
    );
}

#[test]
fn volume_start_alone_needs_no_fingerprint_but_checks_given_one() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", "第一章 甲\n正文甲。\n第二章 乙\n正文乙。\n");

    let plain = fixture.run([
        "export",
        "--json",
        "--volume-start",
        "1",
        "下卷",
        "--out",
        "无指纹.epub",
        "书.txt",
    ]);
    let report = json(&plain, 0);
    assert_eq!(report["results"][0]["result"]["volumes"], 2);

    let stale = fixture.run([
        "export",
        "--json",
        "--fingerprint",
        &"a".repeat(64),
        "--volume-start",
        "1",
        "下卷",
        "--out",
        "旧指纹.epub",
        "书.txt",
    ]);
    let report = json(&stale, 1);
    assert_eq!(report["results"][0]["error"]["code"], "export_failed");
    assert!(
        report["results"][0]["error"]["message"]
            .as_str()
            .is_some_and(|m| m.contains("变化"))
    );
    assert!(!fixture.directory.join("旧指纹.epub").exists());
}

#[test]
#[allow(clippy::too_many_lines)]
fn insert_before_and_multiline_replace_add_content() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", "第一章 甲\n正文第一行。\n正文第二行。\n");
    let hash = fingerprint(&fixture, "书.txt");

    let out = fixture.output("插入.txt");
    json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            hash.as_str(),
            "--insert-before",
            "2",
            "插入甲\n插入乙",
            "--out",
            "插入.txt",
            "书.txt",
        ]),
        0,
    );
    assert_eq!(
        fs::read_to_string(&out).unwrap(),
        "第一章 甲\n插入甲\n插入乙\n正文第一行。\n正文第二行。\n"
    );

    let escaped = fixture.output("转义.txt");
    json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            hash.as_str(),
            "--insert-before",
            "2",
            r"转义甲\n转义乙",
            "--out",
            "转义.txt",
            "书.txt",
        ]),
        0,
    );
    assert_eq!(
        fs::read_to_string(&escaped).unwrap(),
        "第一章 甲\n转义甲\n转义乙\n正文第一行。\n正文第二行。\n"
    );

    let replaced = fixture.output("多行替换.txt");
    json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            hash.as_str(),
            "--replace",
            "3",
            r"改写一\n改写二",
            "--out",
            "多行替换.txt",
            "书.txt",
        ]),
        0,
    );
    let text = fs::read_to_string(&replaced).unwrap();
    assert!(text.contains("改写一\n改写二"), "{text}");
    assert!(text.contains("正文第一行。"), "{text}");
    assert_eq!(text.matches("正文第二行。").count(), 0);

    let protected = fixture.run([
        "export",
        "--json",
        "--fingerprint",
        hash.as_str(),
        "--insert-before",
        "1",
        "不能插在标题前",
        "--out",
        "不应存在.txt",
        "书.txt",
    ]);
    let report = json(&protected, 1);
    assert!(
        report["results"][0]["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--insert-before 第 1 行")
    );
    assert!(!fixture.directory.join("不应存在.txt").exists());

    let no_hash = fixture.run([
        "export",
        "--json",
        "--insert-before",
        "2",
        "新行",
        "--out",
        "不应存在2.txt",
        "书.txt",
    ]);
    assert_eq!(no_hash.status.code(), Some(2));
    let report: serde_json::Value = serde_json::from_slice(&no_hash.stdout).unwrap();
    assert_eq!(report["stage"], "arguments");
    assert!(
        report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--insert-before")
    );
}

#[test]
fn cleanup_choices_combine_with_manual_revisions_and_keep() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", "第一章 甲\n正文一。\n--------\n正文二。\n");
    let hash = fingerprint(&fixture, "书.txt");

    let keep = fixture.output("保留.txt");
    json(
        &fixture.run([
            "export",
            "--json",
            "--apply-all",
            "--keep",
            "3",
            "--fingerprint",
            hash.as_str(),
            "--out",
            "保留.txt",
            "书.txt",
        ]),
        0,
    );
    assert!(fs::read_to_string(&keep).unwrap().contains("--------"));

    let applied = fixture.output("采纳并改写.txt");
    let report = json(
        &fixture.run([
            "export",
            "--json",
            "--apply-all",
            "--replace",
            "4",
            "改写二。",
            "--fingerprint",
            hash.as_str(),
            "--out",
            "采纳并改写.txt",
            "书.txt",
        ]),
        0,
    );
    // One accepted cleanup suggestion plus one manual revision.
    assert_eq!(report["results"][0]["result"]["applied"], 2);
    let text = fs::read_to_string(&applied).unwrap();
    assert!(!text.contains("--------"), "{text}");
    assert!(text.contains("改写二。"), "{text}");

    let accepted = fixture.output("选定并改写.txt");
    let report = json(
        &fixture.run([
            "export",
            "--json",
            "--accept",
            "3",
            "--replace",
            "4",
            "又一改。",
            "--fingerprint",
            hash.as_str(),
            "--out",
            "选定并改写.txt",
            "书.txt",
        ]),
        0,
    );
    assert_eq!(report["results"][0]["result"]["applied"], 2);
    let text = fs::read_to_string(&accepted).unwrap();
    assert!(!text.contains("--------"), "{text}");
    assert!(text.contains("又一改。"), "{text}");

    let invalid = fixture.run([
        "export",
        "--json",
        "--keep",
        "3",
        "--fingerprint",
        hash.as_str(),
        "--out",
        "x.txt",
        "书.txt",
    ]);
    assert_eq!(invalid.status.code(), Some(2));
    let report: serde_json::Value = serde_json::from_slice(&invalid.stdout).unwrap();
    assert!(
        report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--keep")
    );
}

#[test]
fn export_reports_oversized_warning_and_checks_the_epub() {
    let mut fixture = Fixture::new();
    fixture.file("长书.txt", long_book());
    let report = json(
        &fixture.run([
            "export",
            "--json",
            "--title",
            "合成书名",
            "--out",
            "长书.epub",
            "长书.txt",
        ]),
        0,
    );
    let result = &report["results"][0]["result"];
    assert_eq!(result["epub_check"]["valid"], true);
    assert_eq!(result["epub_check"]["errors"], serde_json::json!([]));
    assert_eq!(result["source_oversized_chapter_count"], 1);
    assert_eq!(result["oversized_chapter_count"], 1);
    let warnings = result["warnings"].as_array().unwrap();
    assert_eq!(warnings.len(), 1);
    assert!(warnings[0].as_str().unwrap().contains("split-plan"));
}

#[test]
fn structure_summary_is_compact_and_keeps_diagnostics() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", "第一章 甲\n正文。\n第二章 乙\n正文。\n");
    let output = fixture.run(["structure", "--json", "--summary", "书.txt"]);
    assert_eq!(output.status.code(), Some(0));
    assert_eq!(output.stderr.as_slice(), b"");
    assert!(
        !output.stdout[..output.stdout.len() - 1].contains(&b'\n'),
        "one compact JSON line"
    );
    assert_eq!(output.stdout.last(), Some(&b'\n'));
    let report: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap();
    let result = &report["results"][0]["result"];
    assert!(result.get("book").is_none());
    assert_eq!(result["volumes"].as_array().unwrap().len(), 1);
    assert_eq!(
        result["volumes"][0]["chapters"].as_array().unwrap().len(),
        2
    );
    assert!(result["diagnostics"].is_object());
    assert!(result["oversized_threshold"].as_u64().unwrap() > 0);
    assert_eq!(result["volumes"][0]["chapters"][0]["title"], "");

    let titled = json(
        &fixture.run(["structure", "--json", "--summary", "--titles", "书.txt"]),
        0,
    );
    assert_eq!(
        titled["results"][0]["result"]["volumes"][0]["chapters"][0]["title"],
        "甲"
    );
}
