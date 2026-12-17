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
