mod common;

use std::fs;

use common::{Fixture, json};

const BOOK: &str = "第一章 开始\n正文一。\n广告：今天更新\n这是广告正文。\n示例书坊\n示例书坊今天很热闹\n第二章 继续\n正文二。\n";
const CLEANED: &str = "第一章 开始\n正文一。\n推广：今天更新\n这是广告正文。\n示例书坊今天很热闹\n第二章 继续\n正文二。\n";

#[test]
fn custom_words_whitelist_and_rules_round_trip_through_review_and_export() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", BOOK);
    let review = json(
        &fixture.run([
            "review",
            "--json",
            "--text",
            "--ad-word",
            "示例书坊",
            "--allow-line",
            "这是广告正文。",
            "--cleanup-rule",
            "广告 => 推广",
            "书.txt",
        ]),
        0,
    );
    let result = &review["results"][0]["result"];
    assert_eq!(result["total"], 2);
    let rows = result["rows"].as_array().unwrap();
    assert_eq!(rows.len(), 2);
    assert_eq!(rows[0]["line"], 3);
    assert_eq!(rows[0]["reason"], "自定义规则");
    assert_eq!(rows[0]["original"], "广告：今天更新");
    assert_eq!(rows[0]["replacement"], "推广：今天更新");
    assert_eq!(rows[1]["line"], 5);
    assert_eq!(rows[1]["reason"], "自定义广告词");
    assert_eq!(rows[1]["delete_line"], true);
    assert_eq!(rows[1]["original"], "示例书坊");
    assert!(rows[1].get("replacement").is_none());
    let hash = result["fingerprint"].as_str().unwrap();

    let report = json(
        &fixture.run([
            "export",
            "--json",
            "--out",
            "清理.txt",
            "--apply-all",
            "--fingerprint",
            hash,
            "--ad-word",
            "示例书坊",
            "--allow-line",
            "这是广告正文。",
            "--cleanup-rule",
            "广告 => 推广",
            "书.txt",
        ]),
        0,
    );
    let receipt = &report["results"][0]["result"];
    assert_eq!(receipt["applied"], 2);
    assert_eq!(
        fs::read_to_string(fixture.directory.join("清理.txt")).unwrap(),
        CLEANED
    );
    assert_eq!(
        fs::read(fixture.directory.join("书.txt")).unwrap(),
        BOOK.as_bytes()
    );
}

#[test]
fn malformed_custom_rule_is_a_reader_facing_review_error() {
    let mut fixture = Fixture::new();
    fixture.file("书.txt", BOOK);
    let report = json(
        &fixture.run(["review", "--json", "--cleanup-rule", "/.*/ =>", "书.txt"]),
        1,
    );
    let entry = &report["results"][0];
    assert_eq!(entry["error"]["code"], "review_failed");
    assert!(
        entry["error"]["message"]
            .as_str()
            .unwrap()
            .contains("空文本")
    );
    assert!(!report.to_string().contains("正文一"));
}

const EXCLUDED_HEADING_BOOK: &str = "第1章 初见\n　　正文第一段。\n第2章 他说这句话的时候\n　　正文第二段。\n第3章 收束\n　　正文第三段。\n";

#[test]
fn structure_headings_and_export_share_rules_pack_exclusions() {
    let mut fixture = Fixture::new();
    fixture.file("排除.txt", EXCLUDED_HEADING_BOOK);
    fixture.file(
        "排除规则.json",
        r#"{"name":"排除示例","exclude":["^第2章 他说"]}"#,
    );

    let plain = json(&fixture.run(["structure", "--json", "排除.txt"]), 0);
    assert_eq!(
        plain["results"][0]["result"]["volumes"][0]["chapters"]
            .as_array()
            .unwrap()
            .len(),
        3
    );

    let structure = json(
        &fixture.run([
            "structure",
            "--json",
            "--rules-file",
            "排除规则.json",
            "排除.txt",
        ]),
        0,
    );
    let chapters = structure["results"][0]["result"]["volumes"][0]["chapters"]
        .as_array()
        .unwrap();
    assert_eq!(chapters.len(), 2, "{structure}");
    assert_eq!(chapters[0]["chapter_index"], 0);
    assert_eq!(chapters[1]["chapter_index"], 1);

    let review = json(
        &fixture.run([
            "review",
            "--json",
            "--rules-file",
            "排除规则.json",
            "排除.txt",
        ]),
        0,
    );
    assert_eq!(review["results"][0]["result"]["chapters"], 2);

    let headings = json(
        &fixture.run([
            "headings",
            "--json",
            "--rules-file",
            "排除规则.json",
            "排除.txt",
        ]),
        0,
    );
    assert_eq!(headings["stage"], "heading_candidates");

    // 目录序号与 structure 一致：按 structure 的序号 1 设卷首应当成功。
    fixture.output("按规则导出.epub");
    let exported = json(
        &fixture.run([
            "export",
            "--json",
            "--no-cleanup",
            "--rules-file",
            "排除规则.json",
            "--volume-start",
            "1",
            "新卷",
            "--out",
            "按规则导出.epub",
            "排除.txt",
        ]),
        0,
    );
    assert_eq!(exported["results"][0]["result"]["chapters"], 2);
    assert_eq!(exported["results"][0]["result"]["volumes"], 2);

    // 无效排除规则在 structure/headings 中同样给出可读的 cleanup.invalid。
    fixture.file("坏规则.json", r#"{"name":"坏规则","exclude":["("]}"#);
    for command in ["structure", "headings"] {
        let failed = json(
            &fixture.run([command, "--json", "--rules-file", "坏规则.json", "排除.txt"]),
            1,
        );
        let error = &failed["results"][0]["error"];
        assert_eq!(error["code"], "cleanup.invalid", "{failed}");
        assert!(
            error["message"].as_str().unwrap().contains("排除规则"),
            "{failed}"
        );
    }
}
