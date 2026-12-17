mod common;

use common::{Fixture, json};

const SAMPLE: &str = "器物馆夜班交接单。\n\n\n铜铃一记 蓝漆盒里的雪\n值班员掀开院角的蓝漆盒，发现一小堆雪还没有融化。\n他量过柜底和门边的温差，又给温度计换了一块电池。\n纸条上画了一扇窗。\n\n\n铜铃二记 没有窗的墙\n修缮员照着纸条走到东墙，砖缝里却只露出一颗木钉。\n木钉后面牵着一根红细线，沿着天花板一直通往北屋。\n两个人搬来了梯子。\n\n\n铜铃三记 瓦下的风向标\n北屋的瓦片下藏着一只纸鸟，尾羽还系着那根红细线。\n风从旧烟道里穿过，纸鸟每转一圈便把小铃轻轻提起。\n他们把草图夹进了日志。\n";

#[test]
fn headings_json_lists_only_candidate_positions_and_numbering() {
    let mut fixture = Fixture::new();
    fixture.file("合成候选.txt", SAMPLE);
    let report = json(&fixture.run(["headings", "--json", "合成候选.txt"]), 0);
    assert_eq!(report["schema_version"], 1);
    assert_eq!(report["stage"], "heading_candidates");
    let results = report["results"].as_array().unwrap();
    assert_eq!(results.len(), 1);
    assert_eq!(results[0]["path"], "合成候选.txt");
    let suggestions = results[0]["result"].as_array().unwrap();
    assert_eq!(suggestions.len(), 3);
    assert_eq!(
        suggestions
            .iter()
            .map(|item| item["line"].as_u64().unwrap())
            .collect::<Vec<_>>(),
        [4, 10, 16]
    );
    assert_eq!(
        suggestions
            .iter()
            .map(|item| item["number"].as_u64().unwrap())
            .collect::<Vec<_>>(),
        [1, 2, 3]
    );
    assert!(suggestions.iter().all(|item| item["kind"] == "A"));
    let serialized = report.to_string();
    assert!(!serialized.contains("值班员"));
    assert!(!serialized.contains("铜铃"));
}

#[test]
fn headings_human_output_is_optional_review_only() {
    let mut fixture = Fixture::new();
    fixture.file("合成候选.txt", SAMPLE);
    let output = fixture.run(["headings", "合成候选.txt"]);
    assert_eq!(output.status.code(), Some(0));
    assert_eq!(output.stderr.len(), 0);
    let stdout = String::from_utf8(output.stdout).unwrap();
    assert!(stdout.contains("不改变默认分章和分卷"));
    assert!(stdout.contains("候选　3 条"));
    assert!(stdout.contains("第 4 行"));
    assert!(stdout.contains("第 16 行"));
    assert!(!stdout.contains("值班员"));
}

#[test]
fn headings_failures_are_isolated_and_reported() {
    let mut fixture = Fixture::new();
    fixture.file("损坏.txt", [0xff, 0xfe, 0x00]);
    let report = json(
        &fixture.run(["headings", "--json", "缺失.txt", "损坏.txt"]),
        1,
    );
    let results = report["results"].as_array().unwrap();
    assert_eq!(results.len(), 2);
    assert!(results[0].get("result").is_none());
    assert!(results[0].get("error").is_some());
    assert!(results[1].get("error").is_some());
}
