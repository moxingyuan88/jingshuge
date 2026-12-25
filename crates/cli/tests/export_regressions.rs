use std::fmt::Write as _;
use std::fs;
use std::io::Cursor;
use std::path::PathBuf;
use std::process::{Command, Output};
use std::time::{SystemTime, UNIX_EPOCH};

use serde_json::Value;

struct TestDir(PathBuf);

impl TestDir {
    fn new(tag: &str) -> Self {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .expect("clock")
            .as_nanos();
        let path = std::env::temp_dir().join(format!(
            "jingshuge-regression-{tag}-{}-{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&path).unwrap();
        Self(path)
    }

    fn write(&self, rel: &str, contents: impl AsRef<[u8]>) -> PathBuf {
        let path = self.0.join(rel);
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent).unwrap();
        }
        fs::write(&path, contents).unwrap();
        path
    }

    fn run(&self, args: &[&str]) -> Output {
        Command::new(env!("CARGO_BIN_EXE_jingshuge"))
            .current_dir(&self.0)
            .args(args)
            .output()
            .expect("run CLI")
    }
}

impl Drop for TestDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn json(output: &Output, expected_code: i32) -> Value {
    assert_eq!(
        output.status.code(),
        Some(expected_code),
        "stderr: {} stdout: {}",
        String::from_utf8_lossy(&output.stderr),
        String::from_utf8_lossy(&output.stdout)
    );
    assert_eq!(output.stderr.as_slice(), b"");
    serde_json::from_slice(&output.stdout).expect("valid json")
}

const AD_BOOK: &str = "第一章 风起\n正文第一段。\n---\n笔趣阁\n第二章 云动\n正文第二段。\n";

#[test]
fn out_dir_disambiguates_same_stem_from_subdirs_and_extensions() {
    let dir = TestDir::new("outdir");
    dir.write("coll/a/同名.txt", AD_BOOK);
    dir.write("coll/b/同名.txt", AD_BOOK);
    dir.write("同名.txt", AD_BOOK);
    dir.write("staging.txt", AD_BOOK);
    json(
        &dir.run(&["export", "--json", "--out", "staging.epub", "staging.txt"]),
        0,
    );
    fs::rename(dir.0.join("staging.epub"), dir.0.join("同名.epub")).unwrap();
    fs::remove_file(dir.0.join("staging.txt")).unwrap();

    fs::create_dir_all(dir.0.join("out")).unwrap();
    let report = json(
        &dir.run(&[
            "export",
            "--json",
            "--out-dir",
            "out",
            "--format",
            "epub",
            "coll/a/同名.txt",
            "coll/b/同名.txt",
            "同名.txt",
            "同名.epub",
        ]),
        0,
    );
    let results = report["results"].as_array().unwrap();
    assert_eq!(results.len(), 4);
    let mut outputs = Vec::new();
    for item in results {
        let output = item["result"]["output"].as_str().expect("output path");
        assert!(dir.0.join(output).is_file(), "missing {output}");
        outputs.push(output.to_owned());
    }
    outputs.sort();
    outputs.dedup();
    assert_eq!(outputs.len(), 4, "each input must map to a distinct output");
    assert!(dir.0.join("out").is_dir());
}

#[test]
fn out_dir_still_never_overwrites_preexisting_or_duplicate_input_outputs() {
    let dir = TestDir::new("outdir-noclobber");
    dir.write("a.txt", AD_BOOK);
    fs::create_dir_all(dir.0.join("out")).unwrap();
    dir.write("out/a-整理.txt", "已有文件");

    let report = json(
        &dir.run(&[
            "export",
            "--json",
            "--out-dir",
            "out",
            "--format",
            "txt",
            "a.txt",
        ]),
        1,
    );
    assert!(
        report["results"][0]["error"]["message"]
            .as_str()
            .unwrap()
            .contains("目标文件已存在")
    );
    assert_eq!(
        fs::read_to_string(dir.0.join("out/a-整理.txt")).unwrap(),
        "已有文件"
    );

    fs::create_dir_all(dir.0.join("out2")).unwrap();
    let dup = json(
        &dir.run(&[
            "export",
            "--json",
            "--out-dir",
            "out2",
            "--format",
            "txt",
            "a.txt",
            "a.txt",
        ]),
        1,
    );
    assert!(dup["results"][0]["result"]["output"].is_string());
    assert!(
        dup["results"][1]["error"]["message"]
            .as_str()
            .unwrap()
            .contains("目标文件已存在")
    );

    let missing_root = json(
        &dir.run(&[
            "export",
            "--json",
            "--out-dir",
            "out2_missing",
            "--format",
            "txt",
            "a.txt",
        ]),
        1,
    );
    assert!(missing_root["results"][0]["error"].is_object());
    assert!(!dir.0.join("out2_missing").exists());
}

#[test]
fn sanitize_xml_controls_remove_replace_and_report_preserve_source_and_lines() {
    let dir = TestDir::new("sanitize");
    let raw_text = "第一章 青溪\n第一段\u{8}含退格\u{0}和空字符。\n第二段\u{1d}末尾。\n";
    dir.write("脏稿.txt", raw_text);
    let original_bytes = fs::read(dir.0.join("脏稿.txt")).unwrap();
    let fingerprint = json(&dir.run(&["review", "--json", "脏稿.txt"]), 0)["results"][0]["result"]
        ["fingerprint"]
        .as_str()
        .unwrap()
        .to_owned();

    let failed = json(
        &dir.run(&["export", "--json", "--out", "strict.epub", "脏稿.txt"]),
        1,
    );
    assert!(failed["results"][0]["error"]["code"].is_string());
    assert!(!dir.0.join("strict.epub").exists());

    let removed = json(
        &dir.run(&[
            "export",
            "--json",
            "--sanitize-xml-controls",
            "--fingerprint",
            &fingerprint,
            "--out",
            "clean.epub",
            "脏稿.txt",
        ]),
        0,
    )["results"][0]["result"]
        .clone();
    assert_eq!(removed["source_hash"].as_str().unwrap(), fingerprint);
    assert_eq!(removed["xml_sanitization"]["mode"], "remove");
    assert_eq!(removed["xml_sanitization"]["total"], 3);
    assert_eq!(removed["xml_sanitization"]["modified"], 3);
    assert_eq!(removed["xml_sanitization"]["by_codepoint"]["U+0000"], 1);
    assert!(removed["epub_check"]["valid"].as_bool().unwrap());
    assert_eq!(
        fs::read(dir.0.join("脏稿.txt")).unwrap(),
        original_bytes,
        "original file must never be modified"
    );

    let replaced = json(
        &dir.run(&[
            "export",
            "--json",
            "--sanitize-xml-controls=replace",
            "--out",
            "replaced.txt",
            "脏稿.txt",
        ]),
        0,
    );
    assert_eq!(
        replaced["results"][0]["result"]["xml_sanitization"]["mode"],
        "replace"
    );
    let replaced_txt = fs::read_to_string(dir.0.join("replaced.txt")).unwrap();
    assert!(replaced_txt.contains("\u{fffd}含退格\u{fffd}和空字符"));
    assert!(!replaced_txt.contains('\u{8}'));
    assert_eq!(replaced_txt.lines().count(), raw_text.lines().count());

    let reported = json(
        &dir.run(&[
            "export",
            "--json",
            "--sanitize-xml-controls=report",
            "--out",
            "reported.epub",
            "脏稿.txt",
        ]),
        1,
    );
    let message = reported["results"][0]["error"]["message"].as_str().unwrap();
    assert!(message.contains("XML 非法字符统计"), "{message}");
    assert!(message.contains("U+0008"), "{message}");
    assert!(!dir.0.join("reported.epub").exists());
    assert_eq!(fs::read(dir.0.join("脏稿.txt")).unwrap(), original_bytes);

    // Bare flag followed by another flag must default to remove without swallowing flags.
    let bare = json(
        &dir.run(&[
            "export",
            "--json",
            "--sanitize-xml-controls",
            "--out",
            "bare.txt",
            "脏稿.txt",
        ]),
        0,
    );
    assert_eq!(
        bare["results"][0]["result"]["xml_sanitization"]["mode"],
        "remove"
    );
}

#[test]
fn no_cleanup_and_metadata_only_do_not_alter_manuscript_text() {
    let dir = TestDir::new("no-cleanup");
    dir.write("书稿.txt", AD_BOOK);
    dir.write(
        "plan.json",
        serde_json::json!({
            "schema_version": 1,
            "title": "青溪纪事",
            "author": "示例作者",
            "metadata": {"description": "只改元数据"}
        })
        .to_string(),
    );

    let plan_default = json(
        &dir.run(&[
            "export",
            "--json",
            "--plan",
            "plan.json",
            "--out",
            "default.epub",
            "书稿.txt",
        ]),
        0,
    );
    let default_receipt = &plan_default["results"][0]["result"];
    assert!(default_receipt["cleanup_applied"].as_u64().unwrap() > 0);

    for flag in ["--no-cleanup", "--metadata-only"] {
        let out = format!("{}.txt", &flag[2..]);
        let kept = json(
            &dir.run(&[
                "export",
                "--json",
                "--plan",
                "plan.json",
                flag,
                "--out",
                &out,
                "书稿.txt",
            ]),
            0,
        );
        let receipt = &kept["results"][0]["result"];
        assert_eq!(receipt["cleanup_applied"], 0);
        assert_eq!(receipt["applied"], 0);
        assert_eq!(
            fs::read_to_string(dir.0.join(&out)).unwrap(),
            AD_BOOK,
            "--plan {flag} should preserve every line"
        );
    }

    // Conflicting flags are rejected with exit code 2 before touching files.
    json(
        &dir.run(&[
            "export",
            "--json",
            "--no-cleanup",
            "--apply-all",
            "--out",
            "never.epub",
            "书稿.txt",
        ]),
        2,
    );
    assert!(!dir.0.join("never.epub").exists());
}

#[test]
fn applied_equals_cleanup_plus_manual_breakdown() {
    let dir = TestDir::new("applied-split");
    dir.write("书稿.txt", AD_BOOK);
    let review = json(&dir.run(&["review", "--json", "书稿.txt"]), 0);
    let fp = review["results"][0]["result"]["fingerprint"]
        .as_str()
        .unwrap();

    let result = json(
        &dir.run(&[
            "export",
            "--json",
            "--fingerprint",
            fp,
            "--accept",
            "3",
            "--rename-heading",
            "5",
            "第二章 新名",
            "--out",
            "部分采纳.txt",
            "书稿.txt",
        ]),
        0,
    )["results"][0]["result"]
        .clone();
    let applied = result["applied"].as_u64().unwrap();
    let cleanup = result["cleanup_applied"].as_u64().unwrap();
    let manual = result["manual_applied"].as_u64().unwrap();
    assert_eq!(applied, cleanup + manual);
    assert_eq!(cleanup, 1);
    assert_eq!(manual, 1);
    assert_eq!(result["oversized_chapter_count"], 0);
}

#[test]
fn volume_start_file_supports_json_forms_and_cli_override() {
    let dir = TestDir::new("volume-file");
    dir.write(
        "书稿.txt",
        "第一章 起\n甲。\n第二章 承\n乙。\n第三章 转\n丙。\n第四章 合\n丁。\n",
    );
    dir.write(
        "vols.json",
        r#"[{"chapter_index":0,"name":"第一卷 起风"},{"index":2,"name":"第二卷 云涌"}]"#,
    );
    let result = json(
        &dir.run(&[
            "export",
            "--json",
            "--volume-start-file",
            "vols.json",
            "--volume-start",
            "2",
            "第二卷 覆盖名",
            "--out",
            "分卷.epub",
            "书稿.txt",
        ]),
        0,
    );
    assert_eq!(result["results"][0]["result"]["volumes"], 2);

    dir.write("pairs.json", r#"[[0,"甲卷"],[1,"乙卷"]]"#);
    let result2 = json(
        &dir.run(&[
            "export",
            "--json",
            "--volume-start-file",
            "pairs.json",
            "--out",
            "分卷2.epub",
            "书稿.txt",
        ]),
        0,
    );
    assert_eq!(result2["results"][0]["result"]["volumes"], 2);
}

#[test]
fn export_edit_is_a_real_alias_and_capabilities_commands_all_have_help() {
    let dir = TestDir::new("alias-help");
    dir.write("书稿.txt", AD_BOOK);
    let via_alias = json(
        &dir.run(&[
            "export_edit",
            "--json",
            "--volume-start",
            "0",
            "正文卷",
            "--out",
            "别名导出.epub",
            "书稿.txt",
        ]),
        0,
    );
    assert_eq!(via_alias["results"][0]["result"]["volumes"], 1);

    let help = dir.run(&["export_edit", "--help"]);
    assert_eq!(help.status.code(), Some(0));
    assert!(String::from_utf8_lossy(&help.stdout).contains("export"));

    let topic_help = dir.run(&["help", "export_edit"]);
    assert_eq!(topic_help.status.code(), Some(0));

    let caps = json(&dir.run(&["capabilities", "--json"]), 0);
    for command in caps["commands"].as_array().unwrap() {
        let name = command["name"].as_str().unwrap();
        let out = dir.run(&[name, "--help"]);
        assert_eq!(
            out.status.code(),
            Some(0),
            "command {name} listed in capabilities must support --help"
        );
    }
}

#[test]
fn jpeg_cover_is_converted_to_png_and_bad_cover_reports_resolved_path() {
    let dir = TestDir::new("cover-jpeg");
    dir.write("书稿.txt", "第一章 封面\n正文内容。\n");
    let mut jpeg_bytes = Vec::new();
    let rgb = image::RgbImage::from_pixel(8, 8, image::Rgb([120, 40, 30]));
    image::DynamicImage::ImageRgb8(rgb)
        .write_to(&mut Cursor::new(&mut jpeg_bytes), image::ImageFormat::Jpeg)
        .expect("encode jpeg");
    dir.write("cover.jpg", &jpeg_bytes);
    dir.write(
        "plan.json",
        serde_json::json!({"schema_version": 1, "cover": "cover.jpg"}).to_string(),
    );

    let report = json(
        &dir.run(&[
            "export",
            "--json",
            "--plan",
            "plan.json",
            "--out",
            "带封面.epub",
            "书稿.txt",
        ]),
        0,
    );
    assert!(
        report["results"][0]["result"]["epub_check"]["valid"]
            .as_bool()
            .unwrap()
    );
    assert!(dir.0.join("带封面.epub").is_file());

    dir.write(
        "bad-plan.json",
        serde_json::json!({"schema_version": 1, "cover": "missing/sub/cover.jpg"}).to_string(),
    );
    let bad = json(
        &dir.run(&[
            "export",
            "--json",
            "--plan",
            "bad-plan.json",
            "--out",
            "坏封面.epub",
            "书稿.txt",
        ]),
        1,
    );
    let message = bad["results"][0]["error"]["message"].as_str().unwrap();
    assert!(message.contains("missing"), "{message}");
    assert!(message.contains("cover.jpg"), "{message}");
    let dir_name = dir.0.file_name().unwrap().to_string_lossy().into_owned();
    assert!(
        message.contains(&dir_name) && message.contains("cover.jpg"),
        "{message}"
    );
}

#[test]
fn exported_epub_structure_summary_matches_original_volume_and_chapter_counts() {
    let dir = TestDir::new("epub-roundtrip");
    let mut source =
        String::from("青溪纪事\n\n卷前有一段说明文字，记录成书缘起。\n\n第一卷 风起\n");
    for i in 1..=6 {
        let _ = write!(
            source,
            "第{i}章 青溪\n这是虚构合成正文第 {i} 段，字数足够形成独立段落。\n\n"
        );
    }
    source.push_str("第二卷 云归\n");
    for i in 7..=10 {
        let _ = write!(source, "第{i}章 归云\n虚构正文段落 {i}，继续铺陈情节。\n\n");
    }
    dir.write("书稿.txt", source);

    let structure = json(
        &dir.run(&["structure", "--json", "--titles", "书稿.txt"]),
        0,
    );
    let book = &structure["results"][0]["result"]["volumes"];
    let orig_volumes = book.as_array().unwrap().len();
    let orig_chapters: usize = book
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v["chapters"].as_array().map_or(0, Vec::len))
        .sum();

    let exported = json(
        &dir.run(&["export", "--json", "--out", "成品.epub", "书稿.txt"]),
        0,
    )["results"][0]["result"]
        .clone();
    assert_eq!(
        usize::try_from(exported["volumes"].as_u64().unwrap()).unwrap(),
        orig_volumes
    );
    assert_eq!(
        usize::try_from(exported["chapters"].as_u64().unwrap()).unwrap(),
        orig_chapters
    );

    let roundtrip = json(
        &dir.run(&["structure", "--json", "--summary", "成品.epub"]),
        0,
    );
    let volumes = roundtrip["results"][0]["result"]["volumes"]
        .as_array()
        .unwrap();
    assert_eq!(
        volumes.len(),
        orig_volumes,
        "roundtrip structure must not add an extra 卷前内容 volume"
    );
    let rt_chapters: usize = volumes
        .iter()
        .map(|v| v["chapters"].as_array().map_or(0, Vec::len))
        .sum();
    assert_eq!(rt_chapters, orig_chapters);
}
