mod common;

use std::fs;

use common::{Fixture, json};

const BOOK: &str = "第一卷 山水卷名甲\r\n第一章 独有标题甲\n独有正文甲\0\r第二章 独有标题乙\n独有正文乙\n第三章 独有标题丙\n独有正文丙\n\
第二卷 山水卷名乙\n第一章 独有标题丁\n独有正文丁\n第二章 独有标题戊\n独有正文戊\n第三章 独有标题己\n独有正文己\n";

#[test]
fn default_json_preserves_order_and_spans_without_titles_names_or_body() {
    let mut fixture = Fixture::new();
    let first = fixture.file("中文 书稿.txt", BOOK);
    fixture.file("-第二本.TXT", "第一章 晨风\n独有正文庚\n");
    let output = fixture.run(["structure", "中文 书稿.txt", "--json", "--", "-第二本.TXT"]);
    let report = json(&output, 0);
    assert_eq!(report.as_object().unwrap().len(), 3);
    assert_eq!(report["schema_version"], 2);
    let view = &report["results"][0]["result"];
    assert_eq!(view["volumes"][1]["chapters"][0]["heading_line"], 9);
    assert_eq!(
        view["diagnostics"]["numbering_jumps"],
        serde_json::json!([])
    );
    assert_eq!(report["stage"], "book_structure");
    let results = report["results"].as_array().unwrap();
    assert_eq!(results.len(), 2);
    assert_eq!(results[0]["path"], "中文 书稿.txt");
    assert_eq!(results[1]["path"], "-第二本.TXT");
    assert_eq!(results[0]["result"]["input_bytes"], BOOK.len());
    assert_eq!(results[0]["result"]["encoding"], "utf8");
    let book = &results[0]["result"]["book"];
    assert_eq!(book["total_lines"], 14);
    assert_eq!(book["nul_character_count"], 1);
    assert_eq!(book["decoded_utf8_bytes"], BOOK.len());
    let volumes = book["volumes"].as_array().unwrap();
    assert_eq!(volumes.len(), 2);
    assert_eq!(volumes[1]["start_line"], 8);
    for volume in volumes {
        assert!(volume.get("name").is_none());
        let chapters = volume["chapters"].as_array().unwrap();
        assert_eq!(chapters.len(), 3);
        for chapter in chapters {
            assert!(chapter.get("title").is_none());
        }
    }
    let opening = &volumes[0]["chapters"][0]["source"];
    assert_eq!(opening["start_line"], 2);
    assert_eq!(opening["end_line_exclusive"], 4);
    assert_eq!(opening["start_byte"], BOOK.find("第一章").unwrap());
    assert_eq!(opening["end_byte_exclusive"], BOOK.find("第二章").unwrap());
    assert_eq!(
        volumes[1]["chapters"][2]["source"]["end_byte_exclusive"],
        BOOK.len()
    );
    let serialized = report.to_string();
    for excluded in ["独有标题", "山水卷名", "独有正文", "晨风"] {
        assert!(!serialized.contains(excluded));
    }
    assert_eq!(fs::read(first).unwrap(), BOOK.as_bytes());
}

#[test]
fn diagnostics_separate_gaps_duplicates_resets_and_volume_gaps() {
    let mut fixture = Fixture::new();
    fixture.file(
        "编号诊断.txt",
        "第一卷 甲\n第一章 开始\n正文\n第三章 跳号\n正文\n第三章 同号\n正文\n第二章 回退\n正文\n第二卷 乙\n第一章 续\n正文\n第二章 再续\n正文\n第三章 终\n正文\n第四卷 丙\n第一章 结尾\n正文\n第二章 结束\n正文\n第三章 完\n正文\n",
    );
    let report = json(&fixture.run(["structure", "--json", "编号诊断.txt"]), 0);
    let diagnostics = &report["results"][0]["result"]["diagnostics"];
    assert_eq!(diagnostics["numbering_gaps"].as_array().unwrap().len(), 1);
    assert_eq!(
        diagnostics["duplicate_numbering"].as_array().unwrap().len(),
        1
    );
    assert_eq!(diagnostics["numbering_resets"].as_array().unwrap().len(), 1);
    assert_eq!(
        diagnostics["volume_numbering_gaps"]
            .as_array()
            .unwrap()
            .len(),
        1
    );
}

#[test]
fn explicit_titles_in_json_include_named_volumes_and_headings_only() {
    let mut fixture = Fixture::new();
    fixture.file("测试.txt", BOOK);
    let report = json(
        &fixture.run(["structure", "--json", "测试.txt", "--titles"]),
        0,
    );
    let volumes = &report["results"][0]["result"]["book"]["volumes"];
    assert_eq!(volumes[0]["name"], "第一卷 山水卷名甲");
    assert_eq!(volumes[1]["name"], "第二卷 山水卷名乙");
    assert_eq!(volumes[0]["chapters"][0]["title"], "独有标题甲");
    assert_eq!(volumes[1]["chapters"][2]["title"], "独有标题己");
    assert!(!report.to_string().contains("独有正文"));
}

#[test]
fn context_only_headings_report_their_rule_and_source_position() {
    let mut fixture = Fixture::new();
    fixture.file(
        "古籍.txt",
        "志八 食货志\n合成正文甲。\n志九 刑法志\n合成正文乙。\n",
    );
    let report = json(&fixture.run(["structure", "--json", "古籍.txt"]), 0);
    let book = &report["results"][0]["result"]["book"];
    assert_eq!(book["loose"], true);
    let chapters = book["volumes"][0]["chapters"].as_array().unwrap();
    assert_eq!(chapters.len(), 2);
    assert_eq!(chapters[0]["context_rule"], "classic_history");
    assert_eq!(chapters[1]["number"], 9);
    assert_eq!(chapters[1]["source"]["start_line"], 3);
}

#[test]
fn failures_remain_structured_and_do_not_skip_subsequent_inputs() {
    let mut fixture = Fixture::new();
    fixture.file("损坏.txt", [0xff, 0xfe, 0x00]);
    fixture.file("成功.txt", "第一章 清晨\n合成正文。\n");
    let report = json(
        &fixture.run([
            "structure",
            "--json",
            "缺失.txt",
            "损坏.txt",
            "不支持.mobi",
            "成功.txt",
        ]),
        1,
    );
    let results = report["results"].as_array().unwrap();
    assert_eq!(results.len(), 4);
    for entry in results {
        assert_eq!(entry.as_object().unwrap().len(), 2);
        assert_ne!(entry.get("result").is_some(), entry.get("error").is_some());
    }
    assert_eq!(results[0]["error"]["code"], "read_failed");
    assert_eq!(results[0]["error"]["kind"], "not_found");
    assert_eq!(results[1]["error"]["code"], "decode_failed");
    assert_eq!(results[2]["error"]["code"], "unsupported_extension");
    assert_eq!(results[3]["result"]["book"]["total_lines"], 2);
}

#[test]
fn human_output_warns_for_nul_and_shows_titles_only_on_request() {
    let mut fixture = Fixture::new();
    fixture.file("报告.txt", BOOK);
    for titles in [false, true] {
        let mut args = vec!["structure", "缺失.txt", "报告.txt"];
        if titles {
            args.push("--titles");
        }
        let output = fixture.run(args);
        assert_eq!(output.status.code(), Some(1));
        assert_eq!(output.stderr.as_slice(), b"");
        let text = String::from_utf8(output.stdout).unwrap();
        assert!(text.contains("文件不存在"));
        assert!(text.contains("结构　2 卷，6 章"));
        assert!(text.contains("警告　检测到 1 个 NUL 字符"));
        assert_eq!(text.contains("山水卷名甲"), titles);
        assert_eq!(text.contains("第 2 行　独有标题甲"), titles);
        assert!(!text.contains("独有正文"));
    }
}

#[test]
fn oversized_chapters_are_reported_without_exposing_hidden_titles() {
    let mut fixture = Fixture::new();
    let long = "云".repeat(20_001);
    let source = format!("第一章 短章\n合成正文甲。\n\n第二章 独有长章\n{long}\n");
    fixture.file("书稿.txt", &source);
    let report = json(&fixture.run(["structure", "--json", "书稿.txt"]), 0);
    let result = &report["results"][0]["result"];
    assert_eq!(result["oversized_threshold"], 20_000);
    let flagged = result["oversized_chapters"].as_array().unwrap();
    assert_eq!(flagged.len(), 1);
    assert_eq!(flagged[0]["volume"], 1);
    assert_eq!(flagged[0]["chapter"], 2);
    assert_eq!(flagged[0]["number"], 2);
    assert_eq!(flagged[0]["start_line"], 4);
    assert_eq!(flagged[0]["end_line_exclusive"], 6);
    assert!(flagged[0]["body_units"].as_u64().unwrap() > 20_000);
    assert!(!report.to_string().contains("独有长章"));
    let output = fixture.run(["structure", "书稿.txt"]);
    assert_eq!(output.status.code(), Some(0));
    let text = String::from_utf8(output.stdout).unwrap();
    assert!(text.contains("警告　存在 1 个超过 20000 个 UTF-16 单元的章节"));
    assert!(text.contains("卷 1 第 2 章　第 4-5 行"));
    assert!(!text.contains("独有长章"));
}

#[test]
fn options_are_command_specific_and_invalid_arguments_do_not_read_files() {
    let fixture = Fixture::new();
    for args in [
        vec!["structure"],
        vec!["structure", "--titles"],
        vec!["structure", "--titles", "缺失.txt", "--titles"],
        vec!["structure", "--preview", "1", "缺失.txt"],
        vec!["structure", "--", ""],
        vec!["inspect", "--titles", "缺失.txt"],
    ] {
        let output = fixture.run(args);
        assert_eq!(output.status.code(), Some(2));
        assert_eq!(output.stdout.as_slice(), b"");
        assert!(String::from_utf8_lossy(&output.stderr).contains("参数错误"));
    }
    let duplicate = fixture.run(["structure", "--json", "--json", "缺失.txt"]);
    assert_eq!(duplicate.status.code(), Some(2));
    assert_eq!(duplicate.stderr.as_slice(), b"");
    let report: serde_json::Value = serde_json::from_slice(&duplicate.stdout).unwrap();
    assert_eq!(report["stage"], "arguments");
    assert_eq!(report["error"]["code"], "invalid_arguments");
    assert!(
        report["error"]["message"]
            .as_str()
            .unwrap()
            .contains("--json")
    );
    let help = fixture.run(["structure", "--help"]);
    assert_eq!(help.status.code(), Some(0));
    let help_text = String::from_utf8_lossy(&help.stdout);
    assert!(help_text.contains("structure [--json] [--titles] [--summary]"));
    assert!(help_text.contains("--summary"));
}

#[test]
fn unsplit_book_warns_and_keeps_the_full_source_in_its_lead() {
    let mut fixture = Fixture::new();
    let source = "没有章节标志的书稿。\n第二段。\n";
    fixture.file("无章.txt", source);
    let report = json(&fixture.run(["structure", "--json", "无章.txt"]), 0);
    let volume = &report["results"][0]["result"]["book"]["volumes"][0];
    assert_eq!(volume["chapters"], serde_json::json!([]));
    assert_eq!(volume["lead"]["end_byte_exclusive"], source.len());
    let output = fixture.run(["structure", "无章.txt"]);
    assert_eq!(output.status.code(), Some(0));
    let text = String::from_utf8(output.stdout).unwrap();
    assert!(text.contains("未识别出可用章节"));
    assert!(!text.contains("没有章节标志的书稿"));
}

#[test]
fn protects_the_line_index_before_allocation_and_continues_the_batch() {
    use jingshuge_engine::structure::MAX_STRUCTURE_LINES;
    let mut fixture = Fixture::new();
    fixture.file("过多空行.txt", vec![b'\n'; MAX_STRUCTURE_LINES + 1]);
    fixture.file("短篇.txt", "第一章 相逢\n正文。");
    let report = json(
        &fixture.run(["structure", "--json", "过多空行.txt", "短篇.txt"]),
        1,
    );
    let rows = &report["results"];
    assert_eq!(rows[0]["error"]["code"], "too_many_lines");
    assert_eq!(rows[0]["error"]["limit_lines"], MAX_STRUCTURE_LINES);
    assert!(rows[1].get("result").is_some());
}
