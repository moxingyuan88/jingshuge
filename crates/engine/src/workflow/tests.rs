use super::*;
use crate::api::{analyze_txt_book, export_book, review_book};
use std::fs;
use tempfile::tempdir;

const MANUSCRIPT: &str =
    "第一章 见山\r\n　　风从海边来。\r\n---\n第二章 行舟\r晚潮平。\nhttps://example.com\n";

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
    assert!(err.contains("已变化"));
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
    assert!(result.unwrap_err().contains("没有可导出"));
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
        assert!(result.unwrap_err().contains("改变卷章目录"));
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
fn only_structural_runs_are_withheld_in_a_separator_dependent_book() {
    let text = "001 开始\n甲。\n---\n旁白。\n---\n\n___\r\n\n018 跳号\n乙。\n019 归途\n丙。";
    let book = structure::parse_book(text);
    assert_eq!(book.chapter_count(), 3);
    let plan = outline_guard::plan(text, &book, &[]);
    assert_eq!(plan.iter().map(|c| c.line).collect::<Vec<_>>(), [3]);
    let selected = HashSet::from([3]);
    let revised = cleanup::apply(text, &plan, &selected);
    assert_eq!(revised, text.replacen("---\n", "", 1));
    assert!(outline_guard::preserved(
        &book,
        &structure::parse_book(&revised),
        &plan,
        &selected
    ));
}
