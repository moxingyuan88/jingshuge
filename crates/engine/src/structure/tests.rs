use super::{BookStructure, ContextRule, Exclusions, parse_book, parse_book_with, segments};
use std::fmt::Write as _;

fn synthetic(headings: &[&str]) -> String {
    let mut text = String::new();
    for h in headings {
        writeln!(text, "{h}\n　　正文内容，普通的一段话。\n").unwrap();
    }
    text
}

fn check_partition(text: &str) -> BookStructure {
    let result = parse_book(text);
    let mut reconstructed = String::new();
    let mut next_line = 1;
    let mut next_byte = 0;
    for vol in &result.volumes {
        for span in std::iter::once(&vol.lead).chain(vol.chapters.iter().map(|c| &c.source)) {
            assert_eq!((span.start_line, span.start_byte), (next_line, next_byte));
            let original = &text[span.start_byte..span.end_byte_exclusive];
            assert_eq!(
                super::logical_lines(original).count(),
                span.end_line_exclusive - span.start_line
            );
            reconstructed.push_str(original);
            next_line = span.end_line_exclusive;
            next_byte = span.end_byte_exclusive;
        }
    }
    assert_eq!(next_line, result.total_lines + 1);
    assert_eq!(reconstructed, text);
    result
}

fn numbers(book: &BookStructure) -> Vec<Option<u32>> {
    book.volumes
        .iter()
        .flat_map(|v| v.chapters.iter().map(|c| c.number))
        .collect()
}

#[test]
fn glued_long_comma_headings_split_when_numbers_continue() {
    let mut text = String::new();
    text.push_str("第1章 初见\n　　正文第一段。\n");
    text.push_str("第2章某标题，某副标题加长版继续加长直到超过二十字！\n　　正文第二段。\n");
    text.push_str("第3章另一个标题，带问号的更长标题？\n　　正文第三段。\n");
    text.push_str("第4章 收束\n　　序来?\"\n　　第2章写完了，他就走了，留下我一个人在房间里发呆。\n　　正文第四段。\n");
    text.push_str("第5章写完了，他就走了。\n　　正文第五段。\n");
    let book = check_partition(&text);
    assert_eq!(
        numbers(&book),
        [Some(1), Some(2), Some(3), Some(4)],
        "short prose-like glued lines stay in the body"
    );
    let chapters: Vec<_> = book.volumes[0].chapters.iter().collect();
    assert_eq!(
        chapters[1].title,
        "某标题，某副标题加长版继续加长直到超过二十字！"
    );
    assert_eq!(chapters[2].title, "另一个标题，带问号的更长标题？");
    assert_eq!(chapters[3].source.start_line, 7);
    assert_eq!(chapters[3].source.end_line_exclusive, 13);
}

#[test]
fn empty_or_heading_free_sources_are_wholly_recoverable() {
    for text in [
        "",
        "\r\n",
        "只有普通正文。",
        "　\n\r\n\0",
        "第一章\n第二章\n---\n",
        "\u{200b}\r\u{200c}\n\u{2060}",
    ] {
        let parsed = check_partition(text);
        assert_eq!(parsed.chapter_count(), 0, "{text}");
        assert_eq!(parsed.volumes.len(), 1);
        assert_eq!(parsed.volumes[0].lead.end_byte_exclusive, text.len());
    }
}

#[test]
fn recognition_normalization_does_not_move_original_bytes_or_lines() {
    let text =
        "卷前材料🪶\r\n第\u{200b}一章\u{a0}初见\r甲\0乙\n第\u{feff}二章 离开\r\n普通内容。🌷\n";
    let r = check_partition(text);
    assert_eq!(r.nul_character_count, 1);
    assert_eq!(r.total_lines, 5);
    let ch = &r.volumes[0].chapters;
    assert_eq!(ch[0].title, "初见");
    assert_eq!(ch[0].source.start_line, 2);
    assert_eq!(ch[1].source.start_line, 4);
    assert_eq!(&text[..ch[0].source.start_byte], "卷前材料🪶\r\n");
    assert_eq!(ch[0].body_units, 3);
    assert_eq!(ch[1].body_units, 7);
}

#[test]
fn specials_do_not_consume_numbers_and_untrusted_jumps_stay_in_body() {
    let text = synthetic(&[
        "001 开局",
        "番外",
        "002 出发",
        "005 未证实",
        "003 归来",
        "第89章 终点",
    ]);
    let r = check_partition(&text);
    assert_eq!(numbers(&r), [Some(1), None, Some(2), Some(3), Some(89)]);
    assert_eq!(r.decisions.rejected_candidates, 1);
    assert_eq!(r.decisions.numbering_anomalies, 1);
    let source = &r.volumes[0].chapters[2].source;
    assert!(text[source.start_byte..source.end_byte_exclusive].contains("005 未证实"));
}

#[test]
fn separator_survives_blanks_but_not_intervening_prose() {
    let r = check_partition("001 开始\n甲。\n---\n\n018 已跳号\n乙。\n___\n旁白。\n022 误报\n丙。");
    assert_eq!(numbers(&r), [Some(1), Some(18)]);
    assert_eq!(r.decisions.numbering_anomalies, 1);
    assert_eq!(r.decisions.rejected_candidates, 1);
}

#[test]
fn malformed_expected_heading_recovers_one_or_two_numbers_only() {
    for (next, count) in [(3, 2), (4, 2), (5, 1)] {
        let text = format!(
            "001 开始\n正文。\n002 无法成立。还有下文。\n保留的段落。\n{next:03} 续行\n下一段。"
        );
        let r = check_partition(&text);
        assert_eq!(r.chapter_count(), count);
        assert_eq!(r.decisions.recovered_numbers, count - 1);
    }
}

#[test]
fn repeated_headers_are_distinct_from_immediately_duplicated_titles() {
    let text = "第1章 【初雪】\n\n第9章 初雪\n甲。\n第1章 【初雪】\n乙。\n第2章 【初雪】\n丙。\n第3章 【初雪二】\n丁。";
    let r = check_partition(text);
    assert_eq!(numbers(&r), [Some(1), Some(2), Some(3)]);
    assert_eq!(r.decisions.duplicate_headings, 1);
    assert_eq!(r.decisions.repeated_headers, 1);
    assert_eq!(r.volumes[0].chapters[0].body_units, 4);
}

#[test]
fn normalized_duplicates_need_a_short_gap_and_nonempty_key() {
    let r = check_partition("第1章 初见\n\n\n\n\n第2章 初见\n正文。");
    assert_eq!(r.decisions.duplicate_headings, 0);
    assert_eq!(r.decisions.folded_empty, 1);
    let r = check_partition("第1章 【】\n第2章 【】\n正文。");
    assert_eq!(r.decisions.duplicate_headings, 0);
}

#[test]
fn exact_block_dedup_needs_two_paragraphs_and_never_discards_source() {
    for (a, b, expected) in [
        ("甲。\n乙。", "甲。\n乙。", 1),
        ("甲。", "甲。", 0),
        ("甲。\n乙。", "甲。\n丙。", 0),
    ] {
        let r = check_partition(&format!(
            "第一章 起\n{a}\n第一章 起\n{b}\n第二章 终\n末段。"
        ));
        assert_eq!(r.decisions.repeated_blocks, expected);
        assert_eq!(r.chapter_count(), 2);
    }
}

#[test]
fn fold_empty_directory_entries_and_keep_initial_lead() {
    let r = check_partition("题记\n第一章 目录\n第二章 实章\n正文。\n第三章 空章\n第四章 另一空章");
    assert_eq!(numbers(&r), [Some(2)]);
    assert_eq!(r.decisions.folded_empty, 3);
    assert_eq!(r.volumes[0].lead.end_line_exclusive, 3);
    assert_eq!(r.volumes[0].chapters[0].source.end_line_exclusive, 7);
}

#[test]
fn only_numbered_titles_are_tidied_with_nonempty_fallback() {
    let r = check_partition(&synthetic(&[
        "第1章 清风（求月票）",
        "第2章 花影 4k",
        "第3章 （二合一）",
        "番外（感谢）",
    ]));
    let titles: Vec<_> = r.volumes[0]
        .chapters
        .iter()
        .map(|c| c.title.as_str())
        .collect();
    assert_eq!(titles, ["清风", "花影", "（二合一）", "番外 （感谢）"]);
}

#[test]
fn explicit_volumes_include_leading_and_restarted_text() {
    let text = "书前说明。\n【第一部 归途】\n第一章 甲\n甲。\n第二章 乙\n乙。\n第三章 丙\n丙。\n第二部 相聚\n第一章 丁\n丁。\n第二章 戊\n戊。\n第三章 己\n己。";
    let r = check_partition(text);
    assert_eq!(r.volumes.len(), 2);
    assert_eq!(r.volumes[0].name, "第一部 归途");
    assert_eq!(r.volumes[0].start_line, 2);
    assert_eq!(r.volumes[0].lead.start_line, 1);
    assert_eq!(r.volumes[1].start_line, 9);
    assert_eq!(r.volumes[1].chapters[0].source.start_line, 10);
    assert_eq!(
        numbers(&r),
        [Some(1), Some(2), Some(3), Some(1), Some(2), Some(3)]
    );
}

#[test]
fn repeated_inline_prefixes_form_one_volume_per_key() {
    let r = check_partition(&synthetic(&[
        "第Ⅰ卷 风起 第001章 东",
        "第Ⅰ卷 风起 第002章 西",
        "第Ⅰ卷 风起 第003章 南",
        "第Ⅱ卷 云落 第001章 甲",
        "第Ⅱ卷 云落 第002章 乙",
        "第Ⅱ卷 云落 第003章 丙",
    ]));
    assert!(!r.loose);
    assert_eq!(r.volumes.len(), 2);
    assert_eq!(r.chapter_count(), 6);
    assert_eq!(r.volumes[1].chapters[0].title, "甲");
}

#[test]
fn short_unnamed_introduction_and_short_late_segments_are_merged() {
    let r = check_partition(&synthetic(&[
        "序章",
        "第一卷 风",
        "第一章 甲",
        "第二章 乙",
        "第三章 丙",
        "第二卷 雨",
        "第一章 丁",
        "第二章 戊",
        "第三章 己",
        "第三卷 月",
        "第一章 最后",
    ]));
    assert_eq!(r.volumes.len(), 2);
    assert_eq!(r.volumes[0].start_line, 1);
    assert_eq!(r.volumes[0].name, "第一卷 风");
    assert_eq!(r.volumes[1].chapters.len(), 4);
    assert_eq!(r.chapter_count(), 8);
}

#[test]
fn restart_requires_ten_before_three_and_a_separator_for_bare_numbers() {
    for (unit, split, expected) in [(true, false, 2), (false, true, 2), (false, false, 1)] {
        let mut text = String::new();
        for i in 1..=10 {
            writeln!(text, "{i:03} 先行{i}\n正文。").unwrap();
        }
        if split {
            text.push_str("----\n");
        }
        for i in 1..=3 {
            let h = if unit {
                format!("第{i}章")
            } else {
                format!("{i:03}")
            };
            writeln!(text, "{h} 后续{i}\n正文。").unwrap();
        }
        let r = check_partition(&text);
        assert_eq!(r.volumes.len(), expected);
        assert_eq!(r.chapter_count(), if expected == 2 { 13 } else { 10 });
    }
}

#[test]
fn strict_to_loose_thresholds_use_nonblank_density_and_growth() {
    assert!(segments::should_try_loose(4, 4));
    assert!(!segments::should_try_loose(5, 600));
    assert!(segments::should_try_loose(5, 601));
    assert!(!segments::prefer_loose(5, 7, 601));
    assert!(segments::prefer_loose(5, 8, 601));
    assert!(!segments::prefer_loose(0, 13, 38));
    assert!(segments::prefer_loose(0, 13, 39));
    assert!(segments::prefer_loose(0, 12, 24));
    assert!(!segments::prefer_loose(4, 4, 300));
}

#[test]
fn legacy_loose_and_strict_whole_books() {
    for (heads, count, loose) in [
        (
            [
                "一、灯市",
                "二、渡口",
                "三、春耕",
                "四、秋收",
                "五、归来",
                "六、冬藏",
            ],
            6,
            true,
        ),
        (
            [
                "001 开局",
                "002 出发",
                "003 抵达",
                "004 交手",
                "005 收尾",
                "006 归来",
            ],
            6,
            false,
        ),
        (
            [
                "太祖纪一",
                "太祖纪二",
                "太祖纪三",
                "末帝纪上",
                "末帝纪中",
                "末帝纪下",
            ],
            6,
            true,
        ),
        (
            ["神仙一", "神仙二", "神仙三", "文章一", "文章二", "文章三"],
            6,
            true,
        ),
        (["甲", "乙", "丙", "丁", "戊", "己"], 0, false),
    ] {
        let r = check_partition(&synthetic(&heads));
        assert_eq!((r.chapter_count(), r.loose), (count, loose), "{heads:?}");
    }
}

#[test]
fn context_recognition_uses_raw_indentation_and_skips_symbol_only_lines() {
    let mut text = String::new();
    for h in ["远方", "春日", "风声", "落雪", "归来", "渡口"] {
        text.push_str(h);
        text.push_str(
            "\n　　正文甲。\n\n※※※\n\n　　正文乙。\n　　正文丙。\n　　正文丁。\n　　正文戊。\n\n",
        );
    }
    let r = check_partition(&text);
    assert!(r.loose);
    assert_eq!(r.chapter_count(), 6);
    assert!(
        r.volumes[0]
            .chapters
            .iter()
            .all(|c| c.context_rule == Some(ContextRule::ShortHeading))
    );
}

#[test]
fn closing_sections_use_joined_paragraphs_not_repeated_headers() {
    for text in [
        "第一章 初雪\n正文一。\n第一章 初雪\n感言\n单独尾段。",
        "第一章 初雪\n第一章 初雪\n感言\n单独尾段。",
        "第一章 初雪\n正文一。\n感言\n第一章 初雪\n尚未写完。",
    ] {
        assert_eq!(check_partition(text).chapter_count(), 1, "{text}");
    }
    let text = "第一章 初雪\n正文一。\n第一章 初雪\n接上句。\n感言\n单独尾段。";
    let book = check_partition(text);
    assert_eq!(book.chapter_count(), 2);
    assert_eq!(book.volumes[0].chapters[1].source.start_line, 5);
}

#[test]
fn trusted_out_of_order_bare_numbers_are_used_in_both_passes() {
    let mut text = String::new();
    for n in [1, 2, 4, 3, 5, 6, 7, 8, 9, 10, 11, 12] {
        writeln!(
            text,
            "{n:03} 山水{n}\n　　此处有一段超过二十个字的合成正文，帮助识别这类连续章节。\n"
        )
        .unwrap();
    }
    let parsed = check_partition(&text);
    assert_eq!(parsed.strict_count, 12);
    assert_eq!(parsed.chapter_count(), 12);
    assert_eq!(parsed.decisions.trusted_numbers, 3);
    assert_eq!(parsed.decisions.numbering_anomalies, 1);
}

#[test]
fn very_long_chapter_retries_loose_without_changing_volume_detection() {
    let mut text = synthetic(&[
        "第一章 山河初见",
        "第二章 春山远客",
        "第三章 流云往事",
        "第四章 迟来书信",
        "第五章 重逢故人",
    ]);
    text.push_str(&"云".repeat(10_000));
    text.push('\n');
    text.push_str(&synthetic(&[
        "六、山路尽头",
        "七、月上柳梢",
        "八、清风如许",
        "九、明日远行",
        "十、旅途终点",
    ]));
    let parsed = check_partition(&text);
    assert!(!parsed.segment_loose);
    assert!(parsed.loose);
    assert_eq!(parsed.chapter_count(), 10);
}

#[test]
fn oversized_chapters_are_reported_without_changing_the_outline() {
    let mut text = synthetic(&["第一章 短章", "第二章 长章"]);
    text.push_str(&"云".repeat(20_001));
    text.push('\n');
    let parsed = check_partition(&text);
    let flagged = super::oversized_chapters(&parsed, super::OVERSIZED_BODY_UNITS);
    assert_eq!(flagged.len(), 1);
    assert_eq!(flagged[0].volume, 1);
    assert_eq!(flagged[0].chapter, 2);
    assert_eq!(flagged[0].number, Some(2));
    assert_eq!(flagged[0].start_line, 4);
    assert_eq!(flagged[0].end_line_exclusive, 8);
    assert!(flagged[0].body_units > super::OVERSIZED_BODY_UNITS);
    assert_eq!(parsed.chapter_count(), 2);
    assert_eq!(super::oversized_chapters(&parsed, 30_000).len(), 0);
}

#[test]
fn loose_mode_keeps_an_afterword_date_inside_the_previous_chapter() {
    let mut text = synthetic(&["一、灯市", "二、渡口", "三、春耕", "四、秋收"]);
    text.push_str("后记\n合成后记正文。\n2011.11\n");
    let parsed = check_partition(&text);
    assert!(parsed.loose);
    assert_eq!(parsed.chapter_count(), 5);
    let last = parsed
        .volumes
        .last()
        .and_then(|volume| volume.chapters.last())
        .expect("afterword chapter");
    assert_eq!(last.title, "后记");
    assert!(last.body_units > 0);
}

#[test]
fn structural_ad_stamps_do_not_turn_empty_headings_into_chapters() {
    let text = "第一章 目录\n更新时间2025-1-2 字数：3000\n第二章 正文\n合成正文。\n第三章 尾页免费阅读：。\n";
    let parsed = check_partition(text);
    assert_eq!(numbers(&parsed), [Some(2)]);
    assert_eq!(parsed.decisions.folded_empty, 1);
}

#[test]
fn ad_chapter_titles_never_become_structure_headings() {
    let text = "第一章 开端\n正文一。\n第二章 请退出转码页面\n更多正文。\n第三章 最快更新请浏览器输入阅读\n结尾。\n第四章 终章\n完。";
    let parsed = check_partition(text);
    assert_eq!(numbers(&parsed), [Some(1), Some(4)]);
    assert_eq!(parsed.chapter_count(), 2);
}

#[test]
fn leading_empty_title_counts_as_a_paragraph_before_a_closing_section() {
    let r = check_partition("第一章 目录\n第二章 开篇\n感言\n正文短句。");
    assert_eq!(numbers(&r), [Some(2), None]);
    assert_eq!(r.volumes[0].lead.end_line_exclusive, 2);
    assert_eq!(r.volumes[0].chapters[0].body_units, 6);
    assert_eq!(r.volumes[0].chapters[1].source.start_line, 3);
    assert_eq!(r.decisions.folded_empty, 1);
    assert_eq!(r.decisions.extra_splits, 1);
    assert_eq!(
        check_partition("第二章 开篇\n感言\n正文短句。").chapter_count(),
        1
    );
}

#[test]
fn dense_volume_labels_keep_the_initial_merge_and_final_named_volume() {
    let mut text = String::from("序章\n书前说明。\n第一卷 旧城\n第一章 春\n东风。\n");
    text.push_str(&"第二卷 待续\n".repeat(2048));
    text.push_str("第三卷 远行\n第一章 夏\n晴。\n第二章 秋\n霜。\n第三章 冬\n雪。");
    let parsed = check_partition(&text);
    assert_eq!(parsed.volumes.len(), 2);
    assert_eq!(parsed.volumes[0].name, "第一卷 旧城");
    assert_eq!(parsed.volumes[1].name, "第三卷 远行");
    assert_eq!(parsed.volumes[1].chapters.len(), 3);
}

#[test]
fn repeated_block_separator_still_enables_later_chapters() {
    let text = "001 开始\n甲段。\n乙段。\n001 开始\n甲段。\n乙段。\n---\n018 跳号\n丙段。\n019 归途\n丁段。\n";
    let parsed = check_partition(text);
    assert_eq!(parsed.decisions.repeated_blocks, 1);
    assert_eq!(parsed.decisions.rejected_candidates, 0);
    assert_eq!(parsed.chapter_count(), 3);
    assert_eq!(numbers(&parsed), [Some(1), Some(18), Some(19)]);
}

#[test]
fn first_body_after_a_repeated_header_clears_the_join_state() {
    let text = "第一章 开篇\n\n\n\n\n第一章 开篇\n正文一。\n感言\n正文二。\n";
    let parsed = check_partition(text);
    assert_eq!(parsed.decisions.repeated_headers, 1);
    assert_eq!(parsed.decisions.joined_headers, 0);
    assert_eq!(parsed.chapter_count(), 2);
    assert_eq!(
        parsed
            .volumes
            .iter()
            .flat_map(|volume| volume.chapters.iter())
            .map(|chapter| chapter.title.as_str())
            .collect::<Vec<_>>(),
        ["开篇", "感言"]
    );
}

#[test]
fn loose_is_chosen_only_when_it_actually_fixes_oversized_chapters() {
    let strict = segments::Quality {
        chapters: 5,
        oversized: 1,
        tiny: 0,
    };
    assert!(segments::needs_loose(strict, 5, 600));
    assert!(segments::prefer_loose_quality(
        strict,
        segments::Quality {
            chapters: 30,
            oversized: 0,
            tiny: 1,
        },
        600
    ));
    // 修好了超大章，但短碎片章明显增多时仍保留严格结果。
    assert!(!segments::prefer_loose_quality(
        strict,
        segments::Quality {
            chapters: 60,
            oversized: 0,
            tiny: 40,
        },
        600
    ));
    // 超大章没变少但也没变差、章节又确实增加，可以采用。
    assert!(segments::prefer_loose_quality(
        strict,
        segments::Quality {
            chapters: 30,
            oversized: 1,
            tiny: 0,
        },
        600
    ));
    // 超大章反而变多，或者章节数变少，都不采用。
    assert!(!segments::prefer_loose_quality(
        strict,
        segments::Quality {
            chapters: 30,
            oversized: 3,
            tiny: 0,
        },
        600
    ));
    assert!(!segments::prefer_loose_quality(
        strict,
        segments::Quality {
            chapters: 4,
            oversized: 0,
            tiny: 0,
        },
        600
    ));
    // 没有超大章时仍沿用原来的命中增长规则。
    let plain = segments::Quality {
        chapters: 30,
        oversized: 0,
        tiny: 0,
    };
    assert!(!segments::prefer_loose_quality(
        plain,
        segments::Quality {
            chapters: 31,
            oversized: 0,
            tiny: 0,
        },
        3000
    ));
    assert!(!segments::needs_loose(plain, 30, 3000));
}

#[test]
fn long_blank_runs_let_an_out_of_order_number_open_a_chapter() {
    let mut body = String::new();
    for n in 1..=10 {
        writeln!(body, "第{n}章 短章{n}\n　　正文。").unwrap();
    }
    let accepted = format!("{body}{}020 新篇\n　　正文。\n", "\n".repeat(8));
    let parsed = check_partition(&accepted);
    assert_eq!(parsed.chapter_count(), 11);
    assert_eq!(numbers(&parsed).last(), Some(&Some(20)));
    // 少于阈值时保持原样，空行本身不会制造新章。
    let short = format!("{body}{}020 新篇\n　　正文。\n", "\n".repeat(7));
    assert_eq!(check_partition(&short).chapter_count(), 10);
}

#[test]
fn oversized_strict_chapter_is_resplit_by_loose_markers_only() {
    let mut text = String::new();
    for n in 1..=40 {
        writeln!(text, "第{n}章 短章{n}\n　　正文。").unwrap();
    }
    text.push_str("第41章 长夜\n");
    text.push_str(&"云".repeat(7000));
    text.push('\n');
    for heading in ["一、风起", "二、云散", "三、归来"] {
        writeln!(text, "{heading}\n{}", "云".repeat(6000)).unwrap();
    }
    let parsed = check_partition(&text);
    assert!(
        !parsed.segment_loose,
        "整本宽松切分会超过行数上限，必须保留严格分段"
    );
    assert!(parsed.loose, "超大章内部改用宽松标记");
    assert_eq!(parsed.chapter_count(), 44);
    assert_eq!(
        super::oversized_chapters(&parsed, super::OVERSIZED_BODY_UNITS).len(),
        0
    );
    assert_eq!(numbers(&parsed)[40], Some(41));
}

#[test]
fn whole_book_switches_to_loose_when_only_that_fixes_oversized_chapters() {
    let mut text = String::new();
    for n in 1..=5 {
        writeln!(text, "第{n}章 短章{n}\n　　正文。").unwrap();
    }
    text.push_str("第6章 长夜\n");
    text.push_str(&"云".repeat(7000));
    text.push('\n');
    for heading in ["一、风起", "二、云散", "三、归来"] {
        writeln!(text, "{heading}\n{}", "云".repeat(6000)).unwrap();
    }
    let parsed = check_partition(&text);
    assert!(parsed.segment_loose);
    assert_eq!(parsed.chapter_count(), 9);
    assert_eq!(
        super::oversized_chapters(&parsed, super::OVERSIZED_BODY_UNITS).len(),
        0
    );
}

#[test]
fn book_without_any_heading_gets_length_sections() {
    let mut text = String::new();
    for _ in 0..40 {
        writeln!(text, "{}\n", "云".repeat(500)).unwrap();
    }
    let parsed = check_partition(&text);
    assert_eq!(parsed.chapter_count(), 3);
    assert_eq!(numbers(&parsed), [Some(1), Some(2), Some(3)]);
    assert_eq!(
        parsed.volumes[0]
            .chapters
            .iter()
            .map(|chapter| chapter.title.as_str())
            .collect::<Vec<_>>(),
        ["第1节", "第2节", "第3节"]
    );
    assert!(
        parsed
            .volumes
            .iter()
            .flat_map(|volume| &volume.chapters)
            .all(|chapter| (5_000..=9_600).contains(&chapter.body_units))
    );
}

#[test]
fn oversized_single_chapter_keeps_its_name_and_gains_sections() {
    let mut text = String::from("第一章 长夜\n");
    for _ in 0..60 {
        writeln!(text, "{}\n", "云".repeat(500)).unwrap();
    }
    let parsed = check_partition(&text);
    assert!(parsed.chapter_count() >= 3);
    let chapters = &parsed.volumes[0].chapters;
    assert_eq!(chapters[0].title, "长夜");
    assert_eq!(chapters[0].number, Some(1));
    assert_eq!(chapters[1].title, "第2节");
    assert_eq!(numbers(&parsed)[2], Some(3));
}

#[test]
fn short_unsegmented_book_keeps_a_single_body() {
    let mut text = String::new();
    for _ in 0..4 {
        writeln!(text, "{}\n", "云".repeat(500)).unwrap();
    }
    let parsed = check_partition(&text);
    assert_eq!(parsed.chapter_count(), 0);
}

#[test]
fn fallback_sections_continue_the_original_chapter_number() {
    let mut text = String::from("第十二章 长夜\n");
    for _ in 0..60 {
        writeln!(text, "{}\n", "云".repeat(500)).unwrap();
    }
    let parsed = check_partition(&text);
    assert_eq!(parsed.volumes[0].chapters[0].title, "长夜");
    assert_eq!(parsed.volumes[0].chapters[1].title, "第13节");
    assert_eq!(
        numbers(&parsed)[..3].to_vec(),
        [Some(12), Some(13), Some(14)]
    );
}

#[test]
fn boilerplate_tiny_chapter_folds_into_the_previous_chapter() {
    let mut text = String::new();
    writeln!(text, "第一章 长章").unwrap();
    for _ in 0..30 {
        writeln!(text, "{}", "云".repeat(60)).unwrap();
    }
    writeln!(text, "第二章 （本章完）\n本章完，感谢支持。").unwrap();
    writeln!(text, "第三章 长章").unwrap();
    for _ in 0..30 {
        writeln!(text, "{}", "云".repeat(60)).unwrap();
    }
    let parsed = check_partition(&text);
    assert_eq!(parsed.chapter_count(), 2);
    assert_eq!(numbers(&parsed), [Some(1), Some(3)], "只丢标题，不丢正文");
    assert!(parsed.decisions.folded_empty >= 1);
}

#[test]
fn short_but_real_chapter_is_kept() {
    let mut text = String::new();
    writeln!(text, "第一章 长章").unwrap();
    for _ in 0..30 {
        writeln!(text, "{}", "云".repeat(60)).unwrap();
    }
    writeln!(text, "第二章 短章\n尾段。").unwrap();
    let parsed = check_partition(&text);
    assert_eq!(parsed.chapter_count(), 2);
}

#[test]
fn tiny_boilerplate_after_a_short_chapter_is_kept() {
    let text = "第一章 短章\n正文。\n第二章 （本章完）\n本章完。\n";
    let parsed = check_partition(text);
    assert_eq!(parsed.chapter_count(), 2);
}

#[test]
fn exclusion_rule_turns_a_prose_heading_back_into_body() {
    let text = "第1章 初见\n　　正文第一段。\n第2章 他说这句话的时候\n　　正文第二段。\n第3章 收束\n　　正文第三段。\n";
    let default = check_partition(text);
    assert_eq!(default.chapter_count(), 3);
    let rules = Exclusions::new(&[r"^第2章 他说".to_owned()]).expect("valid exclusion");
    let parsed = parse_book_with(text, &rules);
    assert_eq!(parsed.chapter_count(), 2, "被排除的行回到正文里");
    assert_eq!(numbers(&parsed), [Some(1), Some(3)]);
}

#[test]
fn exclusion_rule_keeps_the_line_in_its_chapter_span() {
    let text = "第1章 初见\n　　正文第一段。\n第2章 他说这句话的时候\n　　正文第二段。\n";
    let rules = Exclusions::new(&[r"^第2章 他说".to_owned()]).expect("valid exclusion");
    let parsed = parse_book_with(text, &rules);
    assert_eq!(parsed.chapter_count(), 1);
    let chapter = &parsed.volumes[0].chapters[0];
    assert_eq!(chapter.source.end_line_exclusive, 5, "被排除的行仍属上一章");
}

#[test]
fn empty_exclusions_reproduce_the_default_outline() {
    let text = synthetic(&["第一章 甲", "第二章 乙", "第三章 丙"]);
    let rules = Exclusions::default();
    assert_eq!(parse_book_with(&text, &rules), parse_book(&text));
}

#[test]
fn invalid_exclusion_reports_its_position() {
    let error =
        Exclusions::new(&[r"^第1章".to_owned(), "(".to_owned()]).expect_err("invalid regex");
    assert!(error.contains("第 2 条"), "{error}");
}
#[test]
fn numbering_report_counts_skipped_chapter_numbers() {
    let text = "第1章 甲\n正文。\n第2章 乙\n正文。\n第5章 丙\n正文。\n";
    let report = check_partition(text).numbering();
    assert_eq!(report.missing, 2, "第 3、4 章缺失");
    assert_eq!(report.duplicates, 0);
    assert_eq!(report.volumes_with_missing, 1);
    assert_eq!(report.volumes_starting_after_one, 0);
}

#[test]
fn numbering_report_counts_repeated_chapter_numbers() {
    let gap = "\n\n\n\n\n\n\n\n";
    let text = format!("第1章 甲\n正文。{gap}第1章 乙\n正文。{gap}第3章 丙\n正文。\n");
    let report = check_partition(&text).numbering();
    assert_eq!(report.duplicates, 1, "同一卷内第 1 章出现两次");
    assert_eq!(report.missing, 1);
    assert_eq!(report.volumes_with_duplicates, 1);
}

#[test]
fn numbering_report_flags_a_volume_that_starts_after_one() {
    let text = "第5章 甲\n正文。\n第6章 乙\n正文。\n第7章 丙\n正文。\n";
    let report = check_partition(text).numbering();
    assert_eq!(report.volumes_starting_after_one, 1);
    assert_eq!(report.missing, 0);
}

#[test]
fn numbering_report_is_empty_for_unnumbered_books() {
    let text = "楔子\n正文。\n尾声\n正文。\n";
    let report = check_partition(text).numbering();
    assert_eq!(report, super::NumberingReport::default());
}
