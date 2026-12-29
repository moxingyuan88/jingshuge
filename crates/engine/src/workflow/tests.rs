use super::*;
use crate::api::{analyze_txt_book, export_book, review_book};
use std::fs;
use std::io::Read;
use tempfile::tempdir;

const MANUSCRIPT: &str =
    "第一章 见山\r\n　　风从海边来。\r\n---\n第二章 行舟\r晚潮平。\nhttps://example.com\n";

#[test]
fn bridge_errors_have_stable_codes_and_do_not_disclose_paths() {
    let dir = tempdir().unwrap();
    for (extension, code) in [
        ("txt", "input.not_found"),
        ("epub", "input.not_found"),
        ("docx", "input.not_found"),
        ("other", "input.unsupported"),
    ] {
        let path = dir.path().join(format!("private-marker.{extension}"));
        let error = analyze_txt_book(path.display().to_string())
            .err()
            .expect("invalid input");
        assert_eq!(error.code, code);
        assert!(!error.message.contains("private-marker"));
    }
}

fn fixture() -> (tempfile::TempDir, String, String) {
    let dir = tempdir().unwrap();
    let path = dir.path().join("山 稿.txt");
    fs::write(&path, MANUSCRIPT).unwrap();
    let hash = analyze_txt_book(path.display().to_string())
        .unwrap()
        .fingerprint;
    assert_eq!(hash, fingerprint(MANUSCRIPT));
    (dir, path.display().to_string(), hash)
}

fn edit(line: usize, replacement: &str) -> ReviewEdit {
    ReviewEdit {
        line,
        replacement: replacement.to_owned(),
    }
}

fn long_book_text() -> String {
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
fn manual_split_preview_and_export_add_one_chapter() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("长章.txt");
    let text = long_book_text();
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let before = structure::parse_book(&text);
    assert!(before.volumes[0].chapters[0].body_units > 20_000);
    let page = preview_large_lines(&path, &hash, 2, 3).unwrap();
    assert_eq!(page.start_line, 2);
    assert_eq!(page.lines.len(), 3);
    assert_eq!(page.lines[0], "甲".repeat(500));
    assert!(preview_large_lines(&path, &hash, 2, 201).is_err());
    assert!(preview_large_lines(&path, &hash, 0, 2).is_err());
    let suggestions = large_chapter_suggestions(&path, &hash, 0).unwrap();
    assert!(!suggestions.is_empty());
    assert!(suggestions.iter().all(|suggestion| {
        suggestion.line > 1
            && suggestion.line < 52
            && suggestion.before_units > 0
            && suggestion.after_units > 0
            && !suggestion.preview.is_empty()
    }));
    assert!(large_chapter_suggestions(&path, &hash, 1).is_err());

    let heading = "第一章 长章（续）";
    let preview = preview_chapter_split(&path, &hash, &[], 0, 27, heading).unwrap();
    assert_eq!(preview.line, 27);
    assert_eq!(preview.heading, heading);
    assert!(preview.replacement.starts_with("第一章 长章（续）\n"));
    assert!(preview.first_units > 10_000 && preview.second_units > 10_000);
    let rejected = preview_chapter_split(&path, &hash, &[], 0, 27, "新标题").unwrap_err();
    assert!(rejected.message.contains("未被识别"), "{rejected}");
    assert!(preview_chapter_split(&path, &hash, &[], 0, 1, heading).is_err());
    assert!(preview_chapter_split(&path, &hash, &[], 0, 52, heading).is_err());

    let out = dir.path().join("切分.txt");
    let receipt = export(
        &path,
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "长章",
            selection: Selection::Desktop(
                &[],
                &[Revision::Replace(27, preview.replacement.clone())],
                &crate::api::DesktopPlan::default(),
            ),
        },
    )
    .unwrap();
    assert_eq!(receipt.applied, 1);
    assert_eq!(receipt.chapters, 3);
    let written = fs::read_to_string(&out).unwrap();
    assert!(written.contains("第一章 长章（续）\n"));
    assert_eq!(structure::parse_book(&written).chapter_count(), 3);

    let plan = crate::api::DesktopPlan {
        volume_starts: vec![crate::api::VolumeStart {
            chapter_index: 1,
            name: "下卷".into(),
        }],
        ..Default::default()
    };
    let epub = dir.path().join("切分.epub");
    let receipt = export(
        &path,
        &epub,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "长章",
            selection: Selection::Desktop(
                &[],
                &[Revision::Replace(27, preview.replacement.clone())],
                &plan,
            ),
        },
    )
    .unwrap();
    assert_eq!((receipt.volumes, receipt.chapters), (2, 3));
    let nav = epub_text(&epub, "EPUB/nav.xhtml");
    let continuation = nav.find("长章（续）").unwrap();
    let second_volume = nav.find("下卷").unwrap();
    let next_chapter = nav.find("短章").unwrap();
    assert!(
        continuation < second_volume && second_volume < next_chapter,
        "{nav}"
    );
}

#[test]
fn manual_split_accepts_unnumbered_special_chapter() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("序章.txt");
    let fill = "甲".repeat(500);
    let mut text = String::from("序章\n");
    for _ in 0..50 {
        text.push_str(&fill);
        text.push('\n');
    }
    text.push_str("第一章 开始\n正文。\n");
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let preview = preview_chapter_split(&path, &hash, &[], 0, 27, "序章（续）").unwrap();
    assert!(preview.first_units > 0 && preview.second_units > 0);
    let out = dir.path().join("序章-切分.txt");
    let receipt = export(
        &path,
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "序章",
            selection: Selection::Desktop(
                &[],
                &[Revision::Replace(27, preview.replacement)],
                &crate::api::DesktopPlan::default(),
            ),
        },
    )
    .unwrap();
    assert_eq!(receipt.chapters, 3);
    let written = fs::read_to_string(&out).unwrap();
    assert!(written.contains("序章（续）\n"));
}

#[test]
fn two_manual_splits_keep_both_original_chapters_and_both_new_ones() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("两处切分.txt");
    let text = long_book_text();
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let first = preview_chapter_split(&path, &hash, &[], 0, 15, "第一章 长章（续一）").unwrap();
    let second = preview_chapter_split(&path, &hash, &[], 0, 35, "第一章 长章（续二）").unwrap();
    let out = dir.path().join("两处切分-结果.txt");
    let receipt = export(
        &path,
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "长章",
            selection: Selection::Desktop(
                &[],
                &[
                    Revision::Replace(15, first.replacement),
                    Revision::Replace(35, second.replacement),
                ],
                &crate::api::DesktopPlan::default(),
            ),
        },
    )
    .unwrap();
    assert_eq!(receipt.chapters, 4);
    let written = fs::read_to_string(&out).unwrap();
    assert!(written.contains("第一章 长章（续一）\n"));
    assert!(written.contains("第一章 长章（续二）\n"));
    let parsed = structure::parse_book(&written);
    assert_eq!(parsed.chapter_count(), 4);
    let titles: Vec<_> = parsed
        .volumes
        .iter()
        .flat_map(|volume| volume.chapters.iter())
        .map(|chapter| chapter.title.as_str())
        .collect();
    assert_eq!(titles, ["长章", "长章（续一）", "长章（续二）", "短章"]);
}

#[test]
fn manual_split_combines_with_a_cleanup_deletion_before_the_split_line() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("分隔线加切分.txt");
    let fill = "甲".repeat(500);
    let mut text = String::from("第一章 长章\n");
    for _ in 0..25 {
        text.push_str(&fill);
        text.push('\n');
    }
    text.push_str("---\n");
    for _ in 0..25 {
        text.push_str(&fill);
        text.push('\n');
    }
    text.push_str("第二章 短章\n尾段。\n");
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let preview = preview_chapter_split(&path, &hash, &[], 0, 40, "第一章 长章（续）").unwrap();
    let out = dir.path().join("分隔线加切分-结果.txt");
    let receipt = export(
        &path,
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "长章",
            selection: Selection::Desktop(
                &[edit(27, "")],
                &[Revision::Replace(40, preview.replacement)],
                &crate::api::DesktopPlan::default(),
            ),
        },
    )
    .unwrap();
    assert_eq!(receipt.applied, 2);
    assert_eq!(receipt.chapters, 3);
    let written = fs::read_to_string(&out).unwrap();
    assert!(!written.contains("---"));
    assert!(written.contains("第一章 长章（续）\n"));
    let parsed = structure::parse_book(&written);
    assert_eq!(parsed.chapter_count(), 3);
    let titles: Vec<_> = parsed
        .volumes
        .iter()
        .flat_map(|volume| volume.chapters.iter())
        .map(|chapter| chapter.title.as_str())
        .collect();
    assert_eq!(titles, ["长章", "长章（续）", "短章"]);
}

#[test]
fn suggestions_work_for_the_last_chapter_with_a_trailing_newline() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("末章.txt");
    let fill = "甲".repeat(500);
    let mut text = String::from("第一章 短章\n正文。\n第二章 长章\n");
    for _ in 0..50 {
        text.push_str(&fill);
        text.push('\n');
    }
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let before = structure::parse_book(&text);
    let last = &before.volumes[0].chapters[1];
    assert!(last.body_units > 20_000);
    let suggestions = large_chapter_suggestions(&path, &hash, 1).unwrap();
    assert!(!suggestions.is_empty());
    for suggestion in &suggestions {
        assert!(suggestion.line > last.source.start_line);
        assert!(suggestion.line < last.source.end_line_exclusive);
        assert_eq!(
            suggestion.before_units + suggestion.after_units,
            last.body_units
        );
    }
}

#[test]
fn split_plan_gives_minimal_balanced_cuts_and_exports_all_at_once() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("批量长章.txt");
    let text = long_book_text();
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let plan = large_chapter_split_plan(&path, &hash, &[], 0).unwrap();
    assert_eq!(plan.mode, "suggest");
    assert!(plan.batch_valid);
    assert_eq!(plan.natural_candidates, 0);
    assert_eq!(plan.cuts.len(), 1);
    assert_eq!(plan.segments.len(), 2);
    assert_eq!(plan.paragraph_cuts, 1);
    assert_eq!(plan.natural_cuts, 0);
    assert!(plan.segments.iter().all(|units| *units <= 20_000));
    let cut = &plan.cuts[0];
    assert!(cut.line > 1 && cut.line < 52);
    assert!(!cut.natural);
    assert_eq!(cut.heading, "第1章 长章（续）");
    assert!(cut.replacement.starts_with("第1章 长章（续）\n"));
    assert_eq!(cut.units, plan.segments[1]);
    let out = dir.path().join("批量长章-结果.txt");
    let receipt = export(
        &path,
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "长章",
            selection: Selection::Desktop(
                &[],
                &[Revision::Replace(cut.line, cut.replacement.clone())],
                &crate::api::DesktopPlan::default(),
            ),
        },
    )
    .unwrap();
    assert_eq!(receipt.chapters, 3);
    let parsed = structure::parse_book(&fs::read_to_string(&out).unwrap());
    assert_eq!(parsed.chapter_count(), 3);
    assert!(
        parsed
            .volumes
            .iter()
            .flat_map(|volume| volume.chapters.iter())
            .all(|chapter| chapter.body_units <= 20_000)
    );
}

#[test]
fn split_plan_groups_natural_sections_instead_of_cutting_every_one() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("自然小节.txt");
    let fill = "甲".repeat(500);
    let mut text = String::from("第一章 长章\n");
    for section in 1..=20 {
        text.push_str("Section ");
        text.push_str(&section.to_string());
        text.push('\n');
        for _ in 0..12 {
            text.push_str(&fill);
            text.push('\n');
        }
    }
    text.push_str("第二章 短章\n尾段。\n");
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let plan = large_chapter_split_plan(&path, &hash, &[], 0).unwrap();
    assert!(plan.batch_valid);
    assert!(plan.natural_candidates >= 20);
    assert_eq!(plan.natural_cuts, 6);
    assert_eq!(plan.paragraph_cuts, 0);
    assert_eq!(plan.cuts.len(), 6);
    assert!(plan.cuts.iter().all(|cut| cut.natural));
    assert_eq!(plan.segments.len(), 7);
    assert!(plan.segments.iter().all(|units| *units <= 20_000));
    assert_eq!(plan.cuts[0].heading, "第1章 长章（续）");
    assert_eq!(plan.cuts[1].heading, "第1章 长章（续二）");
}

#[test]
fn split_plan_does_not_fragment_at_bracket_subsections() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("方括号小节.txt");
    let fill = "甲".repeat(500);
    let mut text = String::from("第一章 长章\n");
    for section in 1..=60 {
        text.push_str("【小节");
        text.push_str(&section.to_string());
        text.push_str("】\n");
        text.push_str(&fill);
        text.push('\n');
    }
    text.push_str("第二章 短章\n尾段。\n");
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let plan = large_chapter_split_plan(&path, &hash, &[], 0).unwrap();
    assert_eq!(plan.mode, "suggest");
    assert!(plan.batch_valid);
    assert_eq!(plan.natural_candidates, 0);
    assert_eq!(plan.natural_cuts, 0);
    assert_eq!(plan.cuts.len(), 1);
    assert!(plan.segments.iter().all(|units| *units <= 20_000));
}

#[test]
fn split_plan_keeps_finale_without_structure_and_reports_the_hint() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("大结局.txt");
    let fill = "甲".repeat(500);
    let mut text = String::from("第一章 起程\n短。\n第二章 大结局\n");
    for _ in 0..50 {
        text.push_str(&fill);
        text.push('\n');
    }
    text.push_str("第三章 后记\n短。\n");
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let plan = large_chapter_split_plan(&path, &hash, &[], 1).unwrap();
    assert_eq!(plan.mode, "keep");
    assert!(plan.cuts.is_empty());
    assert_eq!(plan.segments, vec![plan.segments[0]]);
    assert!(plan.segments[0] > 20_000);
    assert!(plan.reason.contains("确认保留"));
    assert!(plan.batch_valid);
    let workspace = analyze_txt_book(path.display().to_string()).unwrap();
    let chapter = &workspace.volumes[0].chapters[1];
    assert_eq!(chapter.oversized_mode, "keep");
    assert!(chapter.oversized_reason.contains("确认保留"));
}

#[test]
fn oversized_summary_uses_the_total_chapter_count_for_the_last_chapter() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("两卷末章.txt");
    let text = format!(
        "第一卷 上\n第一章 甲\n短。\n第二章 乙\n短。\n第三章 丙\n短。\n第二卷 下\n第一章 丁\n短。\n第二章 戊\n短。\n第三章 己\n{}\n",
        "甲".repeat(110_000)
    );
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let workspace = analyze_txt_book(path.display().to_string()).unwrap();
    let chapters: Vec<_> = workspace
        .volumes
        .iter()
        .flat_map(|volume| volume.chapters.iter())
        .collect();
    assert_eq!(chapters.len(), 6);
    let summary = &chapters[5];
    assert!(summary.body_units > 100_000);
    let plan = large_chapter_split_plan(&path, &hash, &[], 5).unwrap();
    assert_eq!(summary.oversized_mode, plan.mode);
    assert_eq!(summary.oversized_mode, "both");
}

#[test]
fn split_plan_ignores_heading_ads_and_never_cuts_on_them() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("广告间隔长章.txt");
    let fill = "甲".repeat(500);
    let mut text = String::from("第一章 长章\n");
    for _ in 0..20 {
        for _ in 0..250 {
            text.push_str("更新时间2025-1-2 字数：3000\n");
        }
        text.push_str(&fill);
        text.push('\n');
    }
    for _ in 0..180 {
        text.push_str(&fill);
        text.push('\n');
    }
    text.push_str("第二章 短章\n尾段。\n");
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let plan = large_chapter_split_plan(&path, &hash, &[], 0).unwrap();
    assert!(plan.batch_valid, "{}", plan.reason);
    assert!(!plan.cuts.is_empty());
    assert!(
        plan.segments
            .iter()
            .all(|units| *units > 0 && *units <= 20_000)
    );
    for cut in &plan.cuts {
        let raw = text.lines().nth(cut.line - 1).unwrap();
        assert!(
            !raw.starts_with("更新时间"),
            "cut landed on heading ad line"
        );
    }
}

#[test]
fn split_plan_keeps_multiline_paragraphs_and_oversized_natural_titles_together() {
    let dir = tempdir().unwrap();
    // (a) A paragraph spans several physical lines; cuts must be between paragraphs.
    let path = dir.path().join("多行段落.txt");
    let mut text = String::from("第一章 长章\n");
    for _ in 0..49 {
        text.push_str(&"甲".repeat(500));
        text.push('\n');
        for _ in 0..4 {
            text.push_str(&"乙".repeat(10));
            text.push('\n');
        }
        text.push('\n');
    }
    text.push_str("第二章 短章\n尾段。\n");
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let plan = large_chapter_split_plan(&path, &hash, &[], 0).unwrap();
    assert!(plan.batch_valid, "{}", plan.reason);
    assert_eq!(plan.cuts.len(), 1);
    for cut in &plan.cuts {
        assert_eq!((cut.line - 2) % 6, 0, "cut {} split a paragraph", cut.line);
    }
    assert!(
        plan.segments
            .iter()
            .all(|units| *units > 0 && *units <= 20_000)
    );

    // (b) An oversized natural section keeps its title at the start of a part.
    let path = dir.path().join("自然节超长.txt");
    let mut text = String::from("第一章 长章\nSection 1\n");
    for _ in 0..29 {
        text.push_str(&"甲".repeat(500));
        text.push('\n');
    }
    text.push_str(&"甲".repeat(491));
    text.push_str("\nSection 2\n");
    for _ in 0..60 {
        text.push_str(&"乙".repeat(500));
        text.push('\n');
    }
    text.push_str("第二章 短章\n尾段。\n");
    fs::write(&path, &text).unwrap();
    let hash = fingerprint(&text);
    let plan = large_chapter_split_plan(&path, &hash, &[], 0).unwrap();
    assert!(plan.batch_valid, "{}", plan.reason);
    let cut = plan
        .cuts
        .iter()
        .find(|cut| cut.line == 33)
        .expect("cut before Section 2");
    assert!(cut.natural);
    assert!(cut.replacement.starts_with("第1章 长章（续）\nSection 2"));
    assert!(plan.cuts.iter().all(|cut| cut.line != 34));
    assert!(
        plan.segments
            .iter()
            .all(|units| *units > 0 && *units <= 20_000)
    );
}

fn conversion_options<'a>(hash: &'a str, title: &'a str) -> ExportOptions<'a> {
    ExportOptions {
        expected: Some(hash),
        allow: &[],
        title,
        selection: Selection::None,
    }
}

fn epub_entry(path: &Path, name: &str) -> Vec<u8> {
    use std::io::Read;
    let mut zip = zip::ZipArchive::new(fs::File::open(path).unwrap()).unwrap();
    let mut bytes = Vec::new();
    zip.by_name(name).unwrap().read_to_end(&mut bytes).unwrap();
    bytes
}

fn epub_text(path: &Path, name: &str) -> String {
    String::from_utf8(epub_entry(path, name)).unwrap()
}

#[test]
fn desktop_cleans_unseen_pages_and_honors_exceptions() {
    let (dir, path, _) = fixture();
    let text = format!("第一章 见山\n正文\n{}", "---\n正文\n".repeat(130));
    fs::write(&path, &text).unwrap();
    let plan = crate::api::DesktopPlan {
        keep_lines: vec![3],
        ..Default::default()
    };
    let out = dir.path().join("clean.txt");
    let receipt = export(
        Path::new(&path),
        &out,
        &ExportOptions {
            expected: Some(&fingerprint(&text)),
            allow: &[],
            title: "",
            selection: Selection::Desktop(&[], &[Revision::Replace(2, "手动".into())], &plan),
        },
    )
    .unwrap();
    assert_eq!(receipt.applied, 130);
    let revised = fs::read_to_string(out).unwrap();
    assert!(revised.starts_with("第一章 见山\n手动\n---\n正文\n"));
    assert_eq!(revised.matches("---").count(), 1);
}

#[test]
fn malformed_custom_rules_fail_review_and_export_without_publishing() {
    let (dir, path, hash) = fixture();
    let bad = crate::cleanup::encode_custom_rule("/.*/ =>");
    let Err(error) = review(
        Path::new(&path),
        Some(&hash),
        std::slice::from_ref(&bad),
        false,
        0,
        128,
    ) else {
        panic!("invalid custom rule accepted by review");
    };
    assert!(error.contains("空文本"), "{error}");
    let out = dir.path().join("不应写出.txt");
    let Err(error) = export(
        Path::new(&path),
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: std::slice::from_ref(&bad),
            title: "",
            selection: Selection::All,
        },
    ) else {
        panic!("invalid custom rule accepted by export");
    };
    assert!(error.contains("空文本"), "{error}");
    assert!(!out.exists());
}

#[test]
fn desktop_epub_writes_metadata_cover_and_new_volume() {
    use std::io::Read;
    let (dir, path, hash) = fixture();
    let out = dir.path().join("book.epub");
    let plan = crate::api::DesktopPlan {
        author: "甲 & 乙".into(),
        cover_png: b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x01\0\0\0\x01\x08\x04\0\0\0\xb5\x1c\x0c\x02\0\0\0\x0bIDATx\xdac\x64\xf8\x0f\0\x01\x05\x01\x01\x27\x18\xe3\x66\0\0\0\0IEND\xaeB\x60\x82".to_vec(),
        volume_starts: vec![crate::api::VolumeStart { chapter_index: 1, name: "下卷 <潮>".into() }],
        ..Default::default()
    };
    let receipt = export(
        Path::new(&path),
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "山河",
            selection: Selection::Desktop(&[], &[], &plan),
        },
    )
    .unwrap();
    assert_eq!((receipt.volumes, receipt.chapters), (2, 2));
    let mut zip = zip::ZipArchive::new(fs::File::open(out).unwrap()).unwrap();
    let mut opf = String::new();
    zip.by_name("EPUB/package.opf")
        .unwrap()
        .read_to_string(&mut opf)
        .unwrap();
    assert!(opf.contains("<dc:title>山河</dc:title>"));
    assert!(opf.contains("<dc:creator id=\"creator\">甲 &amp; 乙</dc:creator>"));
    assert!(opf.contains(
        "<meta refines=\"#creator\" property=\"role\" scheme=\"marc:relators\">aut</meta>"
    ));
    assert!(opf.contains("<meta name=\"cover\" content=\"cover-image\"/>"));
    assert!(opf.contains(
        "<item id=\"cover-page\" href=\"cover.xhtml\" media-type=\"application/xhtml+xml\"/>"
    ));
    assert!(opf.contains("href=\"cover.png\" media-type=\"image/png\" properties=\"cover-image\""));
    let mut png = Vec::new();
    zip.by_name("EPUB/cover.png")
        .unwrap()
        .read_to_end(&mut png)
        .unwrap();
    assert_eq!(png, plan.cover_png);
    let mut nav = String::new();
    zip.by_name("EPUB/nav.xhtml")
        .unwrap()
        .read_to_string(&mut nav)
        .unwrap();
    assert!(nav.contains("下卷 &lt;潮&gt;"));
}

fn collect_toc_titles(entries: &[boko::TocEntry], titles: &mut Vec<String>) {
    for entry in entries {
        titles.push(entry.title.clone());
        collect_toc_titles(&entry.children, titles);
    }
}

#[test]
fn bundled_boko_writes_azw3_and_kfx_with_complete_kfx_navigation() {
    let text = "卷前资料。\n第一卷 初开\n第一章 甲\n文甲。\n第二章 乙\n文乙。\n\
第三章 丙\n文丙。\n第二卷 再始\n第一章 丁\n文丁。\n第二章 戊\n文戊。\n第三章 己\n文己。";
    let dir = tempdir().unwrap();
    let input = dir.path().join("多卷.txt");
    fs::write(&input, text).unwrap();
    let hash = fingerprint(text);

    let azw3 = dir.path().join("样书.azw3");
    let receipt = export(&input, &azw3, &conversion_options(&hash, "合成样书")).unwrap();
    let bytes = fs::read(&azw3).unwrap();
    assert_eq!(receipt.output_bytes, bytes.len());
    assert_eq!(receipt.chapters, 6);
    assert!(bytes.len() >= 68);
    assert_eq!(&bytes[60..68], b"BOOKMOBI");

    let kfx = dir.path().join("样书.kfx");
    let receipt = export(&input, &kfx, &conversion_options(&hash, "合成样书")).unwrap();
    let bytes = fs::read(&kfx).unwrap();
    assert_eq!(receipt.output_bytes, bytes.len());
    assert_eq!(receipt.chapters, 6);
    assert!(bytes.starts_with(b"CONT"));

    let before = fs::read(&kfx).unwrap();
    let collision = export(&input, &kfx, &conversion_options(&hash, "合成样书")).unwrap_err();
    assert!(collision.contains("已存在"));
    assert_eq!(fs::read(&kfx).unwrap(), before);

    let book = boko::Book::from_bytes(&bytes, boko::Format::Kfx).unwrap();
    let mut titles = Vec::new();
    collect_toc_titles(book.toc(), &mut titles);
    assert_eq!(titles.len(), 9, "{titles:?}");
    for entry in ["卷前内容", "第一卷 初开", "第二卷 再始", "甲"] {
        assert!(
            titles.iter().any(|title| title.contains(entry)),
            "missing KFX navigation entry: {entry} in {titles:?}"
        );
    }
}

#[test]
fn volume_adjustments_reject_reordered_duplicate_and_out_of_range_chapters() {
    let source = structure::parse_book(MANUSCRIPT);
    let cases = [
        vec![
            crate::api::VolumeStart {
                chapter_index: 1,
                name: "乙".into(),
            },
            crate::api::VolumeStart {
                chapter_index: 0,
                name: "甲".into(),
            },
        ],
        vec![
            crate::api::VolumeStart {
                chapter_index: 1,
                name: "乙".into(),
            },
            crate::api::VolumeStart {
                chapter_index: 1,
                name: "丙".into(),
            },
        ],
        vec![crate::api::VolumeStart {
            chapter_index: 2,
            name: "越界".into(),
        }],
    ];
    for starts in cases {
        let mut book = source.clone();
        assert!(adjust_volumes(&mut book, &starts).is_err());
        assert_eq!(book.chapter_count(), source.chapter_count());
    }
}

#[test]
fn combined_suggestion_replacement_and_manual_join_are_applied_together() {
    let (dir, path, _hash) = fixture();
    let source = "第一章 起\n---\n甲行\n乙行\n第二章 承\n丙行";
    fs::write(&path, source).unwrap();
    let hash = fingerprint(source);
    let output = dir.path().join("combined.txt");
    let accepted = [edit(2, "")];
    let manual = [Revision::JoinNext(3), Revision::Replace(6, "改行".into())];
    let options = ExportOptions {
        expected: Some(&hash),
        allow: &[],
        selection: Selection::Combined(&accepted, &manual),
        title: "",
    };
    export(Path::new(&path), &output, &options).unwrap();
    let text = fs::read_to_string(output).unwrap();
    assert_eq!(text, "第一章 起\n甲行乙行\n第二章 承\n改行");
}

#[test]
fn manual_multiline_replacement_preserves_later_chapter_boundaries() {
    let (dir, path, _) = fixture();
    let source = "第一章 起\n甲行\n乙行\n第二章 承\n丙行";
    fs::write(&path, source).unwrap();
    let hash = fingerprint(source);
    let output = dir.path().join("multiline.txt");
    let manual = [Revision::Replace(2, "甲段第一行\n甲段第二行".into())];
    export(
        Path::new(&path),
        &output,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            selection: Selection::Desktop(&[], &manual, &crate::api::DesktopPlan::default()),
            title: "",
        },
    )
    .unwrap();
    assert_eq!(
        fs::read_to_string(output).unwrap(),
        "第一章 起\n甲段第一行\n甲段第二行\n乙行\n第二章 承\n丙行"
    );
}

#[test]
fn desktop_delete_uses_the_same_removed_line_projection_as_export() {
    let source = "第一章 起\n甲行\n乙行\n第二章 承\n丙行";
    let before = structure::parse_book(source);
    let changes = [Suggestion {
        line: 2,
        reason: "手动修订".into(),
        replacement: String::new(),
    }];
    let selected = HashSet::from([2]);
    let revised = cleanup::apply_edits(source, &changes, &selected, true);
    assert_eq!(revised, "第一章 起\n乙行\n第二章 承\n丙行");
    let after = structure::parse_book(&revised);
    assert_eq!(after.volumes[0].chapters[1].source.start_line, 3);
    assert!(outline_guard::preserved(
        &before, &after, &changes, &selected
    ));
    assert_eq!(
        before.volumes[0].chapters[1].title,
        after.volumes[0].chapters[1].title
    );
}

#[test]
fn combined_multiline_and_join_preserve_mixed_endings_and_unselected_separator() {
    let (dir, path, _) = fixture();
    let source = "第一章 夏天\r\n山里有蝉声。\n---\r第二章 秋天\n山里有雨声。\n雨落青石。\nhttps://example.com\n";
    fs::write(&path, source).unwrap();
    let output = dir.path().join("mixed.txt");
    let manual = [
        Revision::Replace(2, "山中第一句。\n山中第二句。".into()),
        Revision::JoinNext(5),
    ];
    export(
        Path::new(&path),
        &output,
        &ExportOptions {
            expected: Some(&fingerprint(source)),
            allow: &["example".into()],
            title: "",
            selection: Selection::Combined(&[], &manual),
        },
    )
    .unwrap();
    assert_eq!(
        fs::read_to_string(output).unwrap(),
        source
            .replace("山里有蝉声。", "山中第一句。\n山中第二句。")
            .replace("雨声。\n雨落", "雨声。雨落")
    );
}

#[test]
fn combined_respects_custom_text_and_leaves_unselected_suggestions_alone() {
    let (dir, path, hash) = fixture();
    let output = dir.path().join("selected.txt");
    let options = ExportOptions {
        expected: Some(&hash),
        allow: &[],
        title: "",
        selection: Selection::Combined(
            &[edit(3, "链接已核验")],
            &[Revision::Replace(2, "山中有雾。".into())],
        ),
    };
    export(Path::new(&path), &output, &options).unwrap();
    assert_eq!(
        fs::read_to_string(output).unwrap(),
        MANUSCRIPT
            .replace("　　风从海边来。", "山中有雾。")
            .replace("---", "链接已核验")
    );
}

#[test]
fn combined_join_cannot_swallow_an_accepted_suggestion() {
    let (dir, path, hash) = fixture();
    let output = dir.path().join("conflict.txt");
    let accepted = [edit(6, "")];
    let manual = [Revision::JoinNext(5)];
    let options = ExportOptions {
        expected: Some(&hash),
        allow: &[],
        selection: Selection::Combined(&accepted, &manual),
        title: "",
    };
    assert!(
        export(Path::new(&path), &output, &options)
            .unwrap_err()
            .contains("第 6 行")
    );
    assert!(!output.exists());
    assert_eq!(fs::read_to_string(path).unwrap(), MANUSCRIPT);
}

#[test]
fn interrupt_scan_recheck_and_packaging_before_publication() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("source.txt");
    let output = dir.path().join("out.epub");
    let text = format!("{MANUSCRIPT}{}", "风平浪静。\n".repeat(9000));
    fs::write(&path, &text).unwrap();
    let options = ExportOptions {
        expected: Some(&fingerprint(&text)),
        allow: &[],
        selection: Selection::Lines(&[6]),
        title: "测试",
    };
    for (stage, stop) in [
        ("严格扫描", 2),
        ("宽松扫描", 2),
        ("确认章界", 2),
        ("严格扫描", 5),
        ("打包 EPUB", 5),
    ] {
        let mut count = 0;
        let result = export_with_progress(&path, &output, &options, |current| {
            if current == stage {
                count += 1;
                if count == stop {
                    return Err("停止".into());
                }
            }
            Ok(())
        });
        assert_eq!(result.unwrap_err(), "停止", "{stage} {stop}");
        assert_eq!(fs::read_to_string(&path).unwrap(), text);
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
    }
    export(&path, &output, &options).unwrap();
    assert_eq!(
        crate::ebook::import(&output).unwrap(),
        text.replace("https://example.com\n", "")
    );
}

#[test]
fn cancellation_drops_staging_even_after_sync() {
    let dir = tempfile::tempdir().unwrap();
    for stop in [2, 3] {
        let mut checkpoints = 0;
        let result = publish(
            &dir.path().join("new.txt"),
            &vec![42; 1024 * 1024 + 1],
            &mut |_| {
                checkpoints += 1;
                if checkpoints == stop {
                    Err("cancel".into())
                } else {
                    Ok(())
                }
            },
        );
        assert_eq!(result, Err("cancel".into()));
        assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 0);
    }
}

#[test]
fn accepts_only_chosen_edits_and_keeps_mixed_endings() {
    let (dir, path, hash) = fixture();
    let out = dir.path().join("新稿.txt");
    let plan = review_book(path.clone(), hash.clone(), vec![], 0).unwrap();
    assert_eq!(plan.total, 2);
    assert_eq!(plan.rows[0].original, "---");
    assert_eq!(plan.rows[1].line, 6);
    let result = export_book(
        path.clone(),
        hash.clone(),
        out.display().to_string(),
        "山稿".into(),
        vec![],
        vec![edit(3, "　　分节")],
    )
    .unwrap();
    assert_eq!(result.applied, 1);
    assert_eq!(result.chapters, 2);
    let text = fs::read_to_string(out).unwrap();
    assert_eq!(text, MANUSCRIPT.replace("---", "　　分节"));
    assert_eq!(result.output_hash, fingerprint(&text));
    assert_eq!(fs::read_to_string(path).unwrap(), MANUSCRIPT);
}

#[test]
fn protected_and_non_suggested_lines_cannot_be_removed() {
    let (dir, path, hash) = fixture();
    let words = vec!["example".into()];
    let plan = review_book(path.clone(), hash.clone(), words.clone(), 0).unwrap();
    assert_eq!(plan.total, 1);
    for edits in [
        vec![edit(6, "")],
        vec![edit(1, "")],
        vec![edit(0, "")],
        vec![edit(3, "跨行\n字")],
        vec![edit(3, "字\0")],
        vec![edit(3, "甲"), edit(3, "乙")],
    ] {
        let out = dir.path().join("安全.txt");
        assert!(
            export_book(
                path.clone(),
                hash.clone(),
                out.display().to_string(),
                "书名".into(),
                words.clone(),
                edits
            )
            .is_err()
        );
        assert!(!out.exists());
    }
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn changed_source_invalidates_both_paging_and_export() {
    let (dir, path, hash) = fixture();
    fs::write(&path, MANUSCRIPT.replace("风", "云")).unwrap();
    assert!(review_book(path.clone(), hash.clone(), vec![], 0).is_err());
    let err = export_book(
        path,
        hash,
        dir.path().join("新稿.epub").display().to_string(),
        "标题".into(),
        vec![],
        vec![],
    )
    .unwrap_err();
    assert_eq!(err.code, "input.changed");
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn pages_do_not_drop_or_repeat_rows() {
    let dir = tempdir().unwrap();
    let file = dir.path().join("多页.txt");
    let data = "---\r\n".repeat(259);
    fs::write(&file, &data).unwrap();
    let hash = fingerprint(&data);
    for (start, size) in [(0, 128), (128, 128), (256, 3), (259, 0), (usize::MAX, 0)] {
        let page = page(&file, &hash, &[], start).unwrap();
        assert_eq!(page.rows.len(), size);
        assert_eq!(page.total, 259);
        for (i, row) in page.rows.iter().enumerate() {
            assert_eq!(row.line, start + i + 1);
        }
    }
}

#[test]
fn refuse_all_empty_results_and_bad_destinations_without_side_effects() {
    let (dir, path, hash) = fixture();
    for dst in [
        dir.path().join("山 稿.txt"),
        dir.path().join("目标.docx"),
        dir.path().join("missing/out.txt"),
    ] {
        assert!(
            export_book(
                path.clone(),
                hash.clone(),
                dst.display().to_string(),
                "标题".into(),
                vec![],
                vec![]
            )
            .is_err()
        );
    }
    assert_eq!(fs::read_to_string(&path).unwrap(), MANUSCRIPT);
    fs::write(&path, "---").unwrap();
    let result = export_book(
        path,
        fingerprint("---"),
        dir.path().join("空稿.txt").display().to_string(),
        "标题".into(),
        vec![],
        vec![edit(1, "")],
    );
    assert!(result.unwrap_err().message.contains("没有可导出"));
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn two_writers_racing_for_a_name_publish_only_one_complete_copy() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("竞争.txt");
    let data = [vec![b'a'; 50_000], vec![b'b'; 40_000]];
    let published = std::thread::scope(|scope| {
        let handles: Vec<_> = data
            .iter()
            .map(|d| scope.spawn(|| save_new(&path, d)))
            .collect();
        handles
            .into_iter()
            .filter_map(|h| h.join().unwrap().ok())
            .count()
    });
    assert_eq!(published, 1);
    assert!(data.contains(&fs::read(&path).unwrap()));
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
}

#[test]
fn ffi_export_reimport_epub_preserves_utf8_and_does_not_duplicate_title() {
    let (dir, path, hash) = fixture();
    let dest = dir.path().join("山.epub");
    let location = dest.display().to_string();
    let receipt = export_book(
        path,
        hash,
        location.clone(),
        "山 & 远方".into(),
        vec![],
        vec![edit(6, "")],
    )
    .unwrap();
    assert_eq!(receipt.applied, 1);
    let reimport = analyze_txt_book(location).unwrap();
    assert_eq!(reimport.source_format, "epub");
    assert_eq!(reimport.chapter_count, 2);
    assert_eq!(
        reimport.fingerprint,
        fingerprint(&MANUSCRIPT.replace("https://example.com\n", ""))
    );
}

#[test]
fn protected_separator_does_not_collapse_later_numbered_chapters() {
    let text = "001 开始\r\n甲。\r\n---\n\n018 已跳号\n乙。\nhttps://example.com\n019 归途\n丙。";
    let before = structure::parse_book(text);
    assert_eq!(before.chapter_count(), 3);
    assert!(structure::parse_book(&text.replace("---\n", "")).chapter_count() < 3);
    let dir = tempdir().unwrap();
    let path = dir.path().join("跳号.txt");
    fs::write(&path, text).unwrap();
    let page = review(&path, None, &[], true, 0, 128).unwrap();
    assert_eq!(page.total, 1);
    assert_eq!(page.rows[0].line, 7);
    for ext in ["txt", "epub"] {
        let out = dir.path().join(format!("出书.{ext}"));
        let receipt = export(
            &path,
            &out,
            &ExportOptions {
                expected: Some(&page.fingerprint),
                allow: &[],
                selection: Selection::All,
                title: "跳号",
            },
        )
        .unwrap();
        assert_eq!((receipt.chapters, receipt.applied), (3, 1));
        let check = review(&out, None, &[], true, 0, 128).unwrap();
        assert_eq!(check.chapters, 3);
        assert_eq!(
            check.fingerprint,
            fingerprint(&text.replace("https://example.com\n", ""))
        );
    }
}

#[test]
fn an_edit_that_inserts_a_heading_stops_before_publishing() {
    let (dir, path, _) = fixture();
    let body = MANUSCRIPT.replace("---\n", "---\n原有的另一段正文。\n");
    fs::write(&path, &body).unwrap();
    let hash = fingerprint(&body);
    for ext in ["txt", "epub"] {
        let dst = dir.path().join(format!("新增标题.{ext}"));
        let result = export_book(
            path.clone(),
            hash.clone(),
            dst.display().to_string(),
            "示例".into(),
            vec![],
            vec![edit(3, "第八章 新章"), edit(7, "这一处保持原有正文。")],
        );
        assert!(result.unwrap_err().message.contains("改变卷章目录"));
        assert!(!dst.exists());
    }
}

#[test]
fn equal_counts_cannot_mask_changed_boundaries_or_reordered_titles() {
    let before = structure::parse_book("第一章 甲\n正文\n第二章 乙\n下文\n");
    assert_eq!(before.chapter_count(), 2);
    let mut after = before.clone();
    after.volumes[0].chapters[1].source.start_line += 1;
    assert!(!outline_guard::preserved(
        &before,
        &after,
        &[],
        &HashSet::new()
    ));
    after = before.clone();
    after.volumes[0].chapters[0].title = "改名".into();
    assert!(!outline_guard::preserved(
        &before,
        &after,
        &[],
        &HashSet::new()
    ));
    after = before.clone();
    after.volumes[0].chapters[0].number = Some(99);
    assert!(!outline_guard::preserved(
        &before,
        &after,
        &[],
        &HashSet::new()
    ));
}

#[test]
fn only_one_separator_per_structural_run_is_withheld() {
    let text = "001 开始\n甲。\n---\n旁白。\n---\n\n___\r\n\n018 跳号\n乙。\n019 归途\n丙。";
    let book = structure::parse_book(text);
    assert_eq!(book.chapter_count(), 3);
    let plan = outline_guard::plan(text, &book, &[]);
    assert_eq!(plan.iter().map(|c| c.line).collect::<Vec<_>>(), [3, 5]);
    let selected = HashSet::from([3, 5]);
    let revised = cleanup::apply(text, &plan, &selected);
    assert_eq!(revised, text.replacen("---\n", "", 2));
    assert!(outline_guard::preserved(
        &book,
        &structure::parse_book(&revised),
        &plan,
        &selected
    ));
}

#[test]
fn desktop_defaults_to_cleaning_reviewable_scene_separators() {
    let text = "001 开始\n正文。\n---\n场景转换。\n___\n后记。";
    let book = structure::parse_book(text);
    let changes = outline_guard::plan(text, &book, &[]);
    assert_eq!(
        changes.iter().map(|edit| edit.line).collect::<Vec<_>>(),
        [3, 5]
    );
    let dir = tempdir().unwrap();
    let path = dir.path().join("scenes.txt");
    fs::write(&path, text).unwrap();
    let review = review(&path, None, &[], false, 0, 128).unwrap();
    let output = dir.path().join("cleaned.txt");
    let receipt = export(
        &path,
        &output,
        &ExportOptions {
            expected: Some(&review.fingerprint),
            allow: &[],
            selection: Selection::Desktop(&[], &[], &crate::api::DesktopPlan::default()),
            title: "",
        },
    )
    .unwrap();
    assert_eq!(receipt.applied, 2);
    assert_eq!(
        fs::read_to_string(output).unwrap(),
        "001 开始\n正文。\n场景转换。\n后记。"
    );
}

#[test]
fn review_withholds_non_separator_edits_that_would_change_the_outline() {
    let text = "远方\n笔趣阁\n　　这是普通正文，请继续往后阅读。\n　　这是普通正文，请继续往后阅读。\n　　这是普通正文，请继续往后阅读。\n　　这是普通正文，请继续往后阅读。\n";
    let book = structure::parse_book(text);
    assert_eq!(book.chapter_count(), 0);
    let changes = outline_guard::plan(text, &book, &[]);
    assert!(
        !changes.iter().any(|edit| edit.line == 2),
        "removing the ad line would expose a heading, so it must not be suggested"
    );
    let dir = tempdir().unwrap();
    let path = dir.path().join("outline-guard.txt");
    fs::write(&path, text).unwrap();
    let review = review(&path, None, &[], false, 0, 128).unwrap();
    assert_eq!(review.total, changes.len());
    let output = dir.path().join("outline-guard-clean.txt");
    let receipt = export(
        &path,
        &output,
        &ExportOptions {
            expected: Some(&review.fingerprint),
            allow: &[],
            selection: Selection::Desktop(&[], &[], &crate::api::DesktopPlan::default()),
            title: "",
        },
    )
    .unwrap();
    assert_eq!(receipt.chapters, 0);
    assert_eq!(fs::read_to_string(output).unwrap(), text);
}

#[test]
fn desktop_epub_applies_metadata_layout_font_and_toc_page() {
    const TTF: &[u8] = b"\x00\x01\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00synthetic-truetype-font";
    let (dir, path, _) = fixture();
    let source = "第一章 见山\n　　风从海边来。\n第二章 行舟\n晚潮平。\n";
    fs::write(&path, source).unwrap();
    let hash = fingerprint(source);
    let plan = crate::api::DesktopPlan {
        author: "甲 & 乙".into(),
        volume_starts: vec![crate::api::VolumeStart {
            chapter_index: 1,
            name: "下卷 <潮>".into(),
        }],
        metadata: crate::api::BookMetadata {
            translator: "李 & <译>".into(),
            publisher: "出版社 \"甲\"".into(),
            isbn: "978-0-306-40615-7".into(),
            language: "zh-Hans".into(),
            subjects: vec!["小说".into(), "武侠 & 历史".into()],
            description: "简介 <b>不解析</b>。".into(),
        },
        layout: crate::api::LayoutPlan {
            font_size_percent: 110,
            line_height_percent: 180,
            page_margin_tenths: 50,
            first_line_indent_tenths: 20,
            font_name: "测试字体".into(),
            font_bytes: TTF.to_vec(),
            font_extension: "ttf".into(),
            toc_page: true,
            custom_css: "p{color:#222}".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let out = dir.path().join("book.epub");
    let receipt = export(
        Path::new(&path),
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "山河",
            selection: Selection::Desktop(&[], &[], &plan),
        },
    )
    .unwrap();
    assert_eq!((receipt.volumes, receipt.chapters), (2, 2));
    let opf = epub_text(&out, "EPUB/package.opf");
    assert!(opf.contains("<dc:title>山河</dc:title>"));
    assert!(opf.contains("<dc:creator id=\"creator\">甲 &amp; 乙</dc:creator>"));
    assert!(opf.contains("<dc:contributor id=\"translator\">李 &amp; &lt;译&gt;</dc:contributor>"));
    assert!(opf.contains("scheme=\"marc:relators\">trl</meta>"));
    assert!(opf.contains("<dc:publisher>出版社 &quot;甲&quot;</dc:publisher>"));
    assert!(opf.contains("<dc:identifier id=\"isbn\">urn:isbn:9780306406157</dc:identifier>"));
    assert!(opf.contains("<dc:language>zh-Hans</dc:language>"));
    assert!(opf.contains("<dc:subject>小说</dc:subject><dc:subject>武侠 &amp; 历史</dc:subject>"));
    assert!(opf.contains("<dc:description>简介 &lt;b&gt;不解析&lt;/b&gt;。</dc:description>"));
    assert!(opf.contains("<item id=\"font\" href=\"fonts/font.ttf\" media-type=\"font/ttf\"/>"));
    assert!(
        opf.contains(
            "<item id=\"font-license\" href=\"fonts/OFL.txt\" media-type=\"text/plain\"/>"
        )
    );
    assert!(epub_text(&out, "EPUB/fonts/OFL.txt").contains("SIL OPEN FONT LICENSE Version 1.1"));
    assert!(opf.contains("xml:lang=\"zh-Hans\""));
    assert!(opf.contains("<spine toc=\"ncx\"><itemref idref=\"p1\"/><itemref idref=\"p2\"/>"));
    let css = epub_text(&out, "EPUB/style.css");
    assert!(css.starts_with("body{line-height:1.75;margin:5%;font-family:serif}\n"));
    assert!(css.contains(
        "@font-face{font-family:\"测试字体\";src:url(\"fonts/font.ttf\") format(\"truetype\")"
    ));
    assert!(css.contains(
        "body{font-size:110%;line-height:1.8;margin:5em;font-family:\"测试字体\",serif}"
    ));
    assert!(css.contains("p{text-indent:2em}"));
    assert!(css.ends_with("p{color:#222}"));
    assert_eq!(epub_entry(&out, "EPUB/fonts/font.ttf"), TTF);
    let toc = epub_text(&out, "EPUB/p1.xhtml");
    assert!(toc.contains("<h1>目录</h1>"));
    assert!(toc.contains("下卷 &lt;潮&gt;"));
    assert!(toc.contains("href=\"p2.xhtml#start\""));
    let nav = epub_text(&out, "EPUB/nav.xhtml");
    assert!(nav.contains("href=\"p2.xhtml#start\""));
    assert!(nav.contains("下卷 &lt;潮&gt;"));
    assert!(!nav.contains("href=\"p1.xhtml"));
    assert_eq!(crate::ebook::import(&out).unwrap(), source);
}

#[test]
fn ad_chapter_titles_are_suggested_for_removal_and_not_exported_as_chapters() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("广告标题.txt");
    let source =
        "第一章 开端\n正文一。\n第二章 请退出转码页面\n更多正文。\n第三章 请退出转码页面\n结尾。\n";
    fs::write(&path, source).unwrap();
    let hash = fingerprint(source);
    let reviewed = review(&path, Some(&hash), &[], true, 0, 128).unwrap();
    assert_eq!(reviewed.chapters, 1);
    assert!(reviewed.total >= 2);
    assert!(reviewed.rows.iter().any(|row| row.line == 3));
    assert!(reviewed.rows.iter().any(|row| row.line == 5));
    let out = dir.path().join("book.epub");
    let receipt = export(
        &path,
        &out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "广告清理",
            selection: Selection::All,
        },
    )
    .unwrap();
    assert_eq!(receipt.chapters, 1);
    let mut zip = zip::ZipArchive::new(fs::File::open(&out).unwrap()).unwrap();
    let names: Vec<String> = zip
        .file_names()
        .map(|name| name.unwrap().into_owned())
        .collect();
    for name in names {
        let mut text = String::new();
        zip.by_name(&name)
            .unwrap()
            .read_to_string(&mut text)
            .unwrap();
        assert!(!text.contains("请退出转码页面"), "{name}");
    }
}

#[test]
fn desktop_epub_rejects_invalid_plan_without_publishing() {
    let (dir, path, _) = fixture();
    let source = "第一章 见山\n　　风从海边来。\n第二章 行舟\n晚潮平。\n";
    fs::write(&path, source).unwrap();
    let hash = fingerprint(source);
    let bad_font = crate::api::DesktopPlan {
        layout: crate::api::LayoutPlan {
            font_name: "坏字体".into(),
            font_bytes: b"not a font file".to_vec(),
            font_extension: "ttf".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let bad_out = dir.path().join("bad-font.epub");
    let error = export(
        Path::new(&path),
        &bad_out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "山河",
            selection: Selection::Desktop(&[], &[], &bad_font),
        },
    )
    .unwrap_err();
    assert!(error.contains("TTF"));
    assert!(!error.contains("见山"));
    assert!(!bad_out.exists());
    let bad_meta = crate::api::DesktopPlan {
        metadata: crate::api::BookMetadata {
            isbn: "9780306406158".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let bad_meta_out = dir.path().join("bad-meta.epub");
    let error = export(
        Path::new(&path),
        &bad_meta_out,
        &ExportOptions {
            expected: Some(&hash),
            allow: &[],
            title: "山河",
            selection: Selection::Desktop(&[], &[], &bad_meta),
        },
    )
    .unwrap_err();
    assert!(error.contains("ISBN"));
    assert!(!bad_meta_out.exists());
}

#[test]
fn anomaly_review_defaults_to_cleanup_and_preserves_source_structure() {
    let dir = tempdir().unwrap();
    let path = dir.path().join("synthetic-anomaly.txt");
    let text = "第一章 晨光\n窗外传来轻轻的鸟鸣。\n风\u{fffd}吹过\u{e001}\u{e002}树梢。\nThis is ordinary English with punctuation, 42 apples!\n第二章 暮色\n灯火渐渐亮起。\n";
    fs::write(&path, text).unwrap();
    let hash = fingerprint(text);
    let review = review(&path, Some(&hash), &[], true, 0, 128).unwrap();
    let anomaly = review
        .rows
        .iter()
        .find(|r| r.category_code == "anomaly")
        .unwrap();
    assert_eq!(anomaly.line, 3);
    assert_eq!(anomaly.replacement, "风吹过树梢。");
    assert!(!anomaly.delete_line);
    for mode in ["implicit", "keep", "clean", "delete"] {
        let out = dir.path().join(format!("{mode}.epub"));
        let plan = crate::api::DesktopPlan {
            keep_lines: if mode == "keep" { vec![3] } else { vec![] },
            ..Default::default()
        };
        let edits = match mode {
            "clean" => vec![edit(3, &anomaly.replacement)],
            "delete" => vec![edit(3, "")],
            _ => vec![],
        };
        let receipt = export(
            &path,
            &out,
            &ExportOptions {
                expected: Some(&hash),
                allow: &[],
                title: "合成样书",
                selection: Selection::Desktop(&edits, &[], &plan),
            },
        )
        .unwrap();
        assert_eq!(receipt.chapters, 2);
        let imported = crate::ebook::import(&out).unwrap();
        assert!(imported.contains("This is ordinary English"));
        match mode {
            "keep" => {
                assert!(imported.contains("风\u{fffd}吹过\u{e001}\u{e002}树梢。"));
            }
            "implicit" | "clean" => assert!(imported.contains("风吹过树梢。")),
            _ => assert!(!imported.contains("树梢")),
        }
    }
    assert_eq!(fs::read_to_string(path).unwrap(), text);
}
