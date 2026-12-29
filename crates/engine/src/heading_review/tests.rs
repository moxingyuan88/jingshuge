use super::*;
use crate::structure::parse_book;

const LONG: &str = "修缮员照着纸条走到东墙，砖缝里却只露出一颗木钉。\n木钉后面牵着一根红细线，沿着天花板一直通往北屋。\n两个人搬来了梯子。";
const SHORT: &str = "开门。\n出去。\n下雨了。";

fn make(heads: &[&str]) -> String {
    let mut text = String::from("器物馆夜班交接单。");
    for head in heads {
        text.push_str("\n\n\n");
        text.push_str(head);
        text.push('\n');
        text.push_str(LONG);
    }
    text
}

fn review(text: &str) -> Vec<HeadingSuggestion> {
    scan(text, &parse_book(text))
}

fn example(i: usize) -> String {
    match i {
        2 => make(&["铜铃一记 小院", "铜铃二记 来客", "铜铃三记 风声"]),
        3 => make(&["甲 纸鸢（一）", "乙 纸鸢（二）", "丙 纸鸢（三）"]),
        _ => panic!("unknown synthetic heading example"),
    }
}

#[test]
fn both_published_examples_match_without_mutating_book_or_source_spans() {
    for (i, kind) in [(2, HeadingKind::A), (3, HeadingKind::B)] {
        for sep in ["\r\n", "\r", "\n"] {
            let text = example(i).replace('\n', sep);
            let book = parse_book(&text);
            let original = book.clone();
            let found = scan(&text, &book);
            assert_eq!(
                found,
                [1_u32, 2, 3].map(|number| HeadingSuggestion {
                    line: 4 + (number as usize - 1) * 6,
                    number,
                    kind,
                })
            );
            assert_eq!(book, original);
            let rebuilt: String = book
                .volumes
                .iter()
                .flat_map(|v| std::iter::once(&v.lead).chain(v.chapters.iter().map(|c| &c.source)))
                .map(|s| &text[s.start_byte..s.end_byte_exclusive])
                .collect();
            assert_eq!(rebuilt, text);
        }
    }
}

#[test]
fn no_dense_contents_or_inventory_or_running_header() {
    let heads = ["木箱一号 蓝签", "木箱二号 白签", "木箱三号 红签"];
    for sep in ["\n", "\n\n\n"] {
        assert_eq!(
            review(&format!("库存单\n\n\n{}\n{LONG}", heads.join(sep))),
            Vec::<HeadingSuggestion>::new()
        );
    }
    assert_eq!(
        review(&make(&heads).replace(LONG, SHORT)),
        Vec::<HeadingSuggestion>::new()
    );
    assert_eq!(
        review(&make(&[heads[0]; 4])),
        Vec::<HeadingSuggestion>::new()
    );
    assert_eq!(
        review(&make(&heads).replace("\n\n\n", "\n\n")),
        Vec::<HeadingSuggestion>::new()
    );
    assert_eq!(
        review(&make(&heads).replace("签\n", "签\n\n")),
        Vec::<HeadingSuggestion>::new()
    );
}

#[test]
fn number_gaps_stem_changes_and_inline_notes_break_a_series() {
    for heads in [
        ["甲 纸鸢（一）", "乙 纸鸢（三）", "丙 纸鸢（三）"],
        ["甲 纸鸢（一）", "乙 木鸢（二）", "丙 纸鸢（三）"],
        ["甲 纸鸢（一）", "乙 纸鸢（二）旁注", "丙 纸鸢（三）"],
        ["铜铃一记 小院", "铜铃二则 来客", "铜铃三记 风声"],
        ["铜铃一记 小院", "铜铃三记 来客", "铜铃四记 风声"],
    ] {
        assert_eq!(
            review(&make(&heads)),
            Vec::<HeadingSuggestion>::new(),
            "{heads:?}"
        );
    }
}

#[test]
fn series_support_allows_one_short_dialogue_but_not_two() {
    let book = make(&["甲 纸鸢（９）", "乙 纸鸢（十）", "丙 纸鸢（11）"]);
    let found = review(&book.replacen(LONG, SHORT, 1));
    assert_eq!(
        found.iter().map(|row| row.number).collect::<Vec<_>>(),
        [9, 10, 11]
    );
    assert_eq!(
        review(&book.replacen(LONG, SHORT, 2)),
        Vec::<HeadingSuggestion>::new()
    );
    assert_eq!(
        review(&book.replacen(LONG, "开门。\n出去。", 1)),
        Vec::<HeadingSuggestion>::new()
    );
}

#[test]
fn accepted_volume_or_chapter_interrupts_a_series() {
    let text = make(&["铜铃一记 小院", "铜铃二记 来客", "铜铃三记 风声"]);
    let mut book = parse_book(&text);
    assert_eq!(scan(&text, &book).len(), 3);
    let mut v = book.volumes[0].clone();
    v.start_line = 11;
    book.volumes.push(v);
    assert_eq!(scan(&text, &book), Vec::<HeadingSuggestion>::new());
    let marked = text.replace("铜铃二记 来客", "第十二章 途中\n正文。\n\n\n铜铃二记 来客");
    let parsed = parse_book(&marked);
    assert_eq!(parsed.chapter_count(), 1);
    assert_eq!(scan(&marked, &parsed), Vec::<HeadingSuggestion>::new());
}

#[test]
fn gap_candidates_are_reported_without_changing_the_outline() {
    let body = "这是缺号章节的正文，内容足够长。".repeat(24);
    let text = format!("第一章 开始\n已有正文。\n第二 缺号标题\n{body}\n第三章 结束\n结尾。\n");
    let book = parse_book(&text);
    assert_eq!(book.chapter_count(), 2);
    let suggestions = review(&text);
    assert_eq!(
        suggestions,
        [HeadingSuggestion {
            line: 3,
            number: 2,
            kind: HeadingKind::GapCandidate,
        }]
    );
}

#[test]
fn unrelated_groups_and_resets_do_not_merge_or_repeat() {
    let text = make(&[
        "铜铃一记 小院",
        "铜铃二记 来客",
        "铜铃三记 风声",
        "铜铃一记 小院",
        "铜铃二记 来客",
        "甲 纸鸢（一）",
        "乙 纸鸢（二）",
        "丙 纸鸢（三）",
    ]);
    let found = review(&text);
    assert_eq!(
        found.iter().map(|row| row.line).collect::<Vec<_>>(),
        [4, 10, 16, 34, 40, 46]
    );
}

#[test]
fn restricted_numbers_patterns_and_lengths() {
    for (s, expected) in [
        ("一百零三", 103),
        ("两千三百四十五", 2345),
        ("二〇一", 201),
        ("９３", 93),
        ("一万零七", 10_007),
        ("十二", 12),
    ] {
        assert_eq!(ordinal(s), Some(expected), "{s}");
    }
    for s in [
        "",
        "零",
        "０",
        "甲",
        "十十",
        "一十百",
        "万",
        "四万万",
        "壹",
        "１三",
        "4294967296",
        "1234567890123",
    ] {
        assert_eq!(ordinal(s), None, "{s}");
    }
    for s in [
        "铜铃一记 纸鸢（二）",
        "山一二记 回信",
        "铜铃1记 回信",
        "铜铃一记\t回信",
        "甲 （一）",
        "甲 缺失）",
        "铜铃一记 一 二",
        "甲 解释。（一）",
    ] {
        assert_eq!(pattern(s), None, "{s}");
    }
    assert!(pattern(&format!("铜铃一记 {}", "字".repeat(80))).is_none());
}

#[test]
fn bounded_file_entry_handles_boms_and_rejects_wrong_types() {
    use std::fs;
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("合成 测试.TXT");
    let bytes: Vec<_> = std::iter::once(0xfeff)
        .chain(example(2).encode_utf16())
        .flat_map(u16::to_le_bytes)
        .collect();
    fs::write(&file, &bytes).unwrap();
    assert_eq!(review_txt(&file).unwrap(), review(&example(2)));
    assert_eq!(fs::read(&file).unwrap(), bytes);
    assert_eq!(
        review_txt(&file.with_extension("docx")),
        Err(TxtInspectionError::UnsupportedExtension)
    );
    assert_eq!(review(""), Vec::<HeadingSuggestion>::new());
    assert_eq!(review("一段短文"), Vec::<HeadingSuggestion>::new());
}
