//! Post-processing for the automatic TXT outline. Keep every original line
//! addressable, even where the old parser worked only on cleaned paragraphs.

use super::ParagraphPlan;
use std::borrow::Cow;
use std::sync::LazyLock;

use regex::{Regex, RegexSet};

use super::{Chapter, Decisions, SourceSpan, Volume, is_heading_ad};
use crate::book_context::is_separator;
use crate::chapter_candidate::utf16_len;

const LONG_BODY: usize = 10_000;

/// The caller performs at most one extra loose pass, and only after strict parsing.
pub(super) fn needs_retry(volumes: &[Volume]) -> bool {
    let mut count = 0;
    let mut long = false;
    for chapter in volumes.iter().flat_map(|v| &v.chapters) {
        count += 1;
        if count >= 60 {
            return false;
        }
        long |= chapter.body_units >= LONG_BODY;
    }
    long
}

fn poor_title(title: &str) -> bool {
    static LIST: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"^[0-9０-９]+\s*[.、．]").expect("valid list prefix"));
    let title = title.trim();
    !(3..=34).contains(&utf16_len(title))
        || title.starts_with(['（', '(', '【', '[', '〔'])
        || LIST.is_match(title)
}

pub(super) fn prefer_retry(current: &[Volume], expanded: &[Volume]) -> bool {
    let before: usize = current.iter().map(|v| v.chapters.len()).sum();
    let count: usize = expanded.iter().map(|v| v.chapters.len()).sum();
    count >= before + 5
        && expanded
            .iter()
            .flat_map(|v| &v.chapters)
            .filter(|c| poor_title(&c.title))
            .count()
            <= count / 10
}

fn is_extra(title: &str) -> bool {
    const PREFIXES: &[&str] = &[
        "番外",
        "后记",
        "尾声",
        "终章",
        "最终章",
        "完本感言",
        "作者的话",
        "附录",
        "外传",
        "彩蛋",
        "写在",
    ];
    PREFIXES.iter().any(|prefix| title.starts_with(prefix))
}

fn subheading(text: &str) -> bool {
    static FORMS: LazyLock<RegexSet> = LazyLock::new(|| {
        RegexSet::new([
            r"^\S{2,8}\s*[（(【\[]\s*[0-9一二三四五六七八九十]{1,3}\s*[）)】\]]$",
            r"^关于[^，。]{2,20}的?第?[一二三四五六七八九十0-9]{1,3}[点篇章节][^，。]{0,16}$",
            r"^[0-9]{1,3}\s*[.、．]\s*\S{2,20}$",
            r"^[一二三四五六七八九十]{1,3}\s*[、.．]\s*\S{2,20}$",
            r"^\S{2,10}之[一二三四五六七八九十0-9]{1,3}\s*[:：]?\s*\S{0,18}$",
        ])
        .expect("valid extra subheading expressions")
    });
    if text.len() > 102
        || !(3..=34).contains(&utf16_len(text))
        || text.contains(['，', '。', '！', '？', '…', '；'])
    {
        return false;
    }
    if text.bytes().any(|b| b >= 0xf0) {
        // Only wildcard fields can match a supplementary character in these
        // five patterns. Represent its two JS code units for quantifiers alone.
        let units: String = text
            .encode_utf16()
            .map(|u| char::from_u32(u32::from(u)).unwrap_or(char::REPLACEMENT_CHARACTER))
            .collect();
        return FORMS.is_match(&units);
    }
    FORMS.is_match(text)
}

/// Chapter line numbers are one-based, with the heading itself excluded here.
/// The final span pass still retains separators, warnings and empty lines.
fn paragraphs<'a>(
    lines: &'a [&str],
    source: &SourceSpan,
    plan: &'a ParagraphPlan,
) -> impl Iterator<Item = (usize, Cow<'a, str>)> + use<'a> {
    let start = source.start_line;
    let mut skipped = plan.skipped[plan.skipped.partition_point(|r| r.end <= start)..]
        .iter()
        .peekable();
    let mut parts = lines[start..source.end_line_exclusive - 1]
        .iter()
        .enumerate()
        .filter_map(move |(offset, line)| {
            let i = start + offset;
            while skipped.next_if(|r| r.end <= i).is_some() {}
            let text = line.trim();
            (!skipped.peek().is_some_and(|r| r.contains(&i))
                && !text.is_empty()
                && !is_separator(text)
                && !is_heading_ad(text))
            .then_some((i, text))
        })
        .peekable();
    std::iter::from_fn(move || {
        let (index, first) = parts.next()?;
        let mut text = Cow::Borrowed(first);
        while let Some((_, next)) =
            parts.next_if(|(i, _)| plan.continuations.binary_search(i).is_ok())
        {
            text.to_mut().push_str(next);
        }
        Some((index + 1, text))
    })
}

fn unnumbered(title: &str, start: usize, end: usize, body_units: usize) -> Chapter {
    Chapter {
        title: title.to_owned(),
        number: None,
        context_rule: None,
        source: SourceSpan {
            start_line: start,
            end_line_exclusive: end,
            ..SourceSpan::default()
        },
        body_units,
    }
}

fn carried_units(plan: &ParagraphPlan, chapter: &Chapter) -> usize {
    plan.carry
        .filter(|(start, _)| *start == chapter.source.start_line)
        .map_or(0, |(_, units)| units)
}

fn split_extra(lines: &[&str], chapter: Chapter, out: &mut Vec<Chapter>, plan: &ParagraphPlan) {
    let mut intro_units = carried_units(plan, &chapter);
    let mut parts = Vec::new();
    for (line, text) in paragraphs(lines, &chapter.source, plan) {
        if subheading(&text) {
            parts.push((line, 0_usize, text));
        } else if let Some((_, units, _)) = parts.last_mut() {
            *units += utf16_len(&text);
        } else {
            intro_units += utf16_len(&text);
        }
    }
    if parts.len() < 3 {
        out.push(chapter);
        return;
    }
    if intro_units > 0 {
        out.push(unnumbered(
            &chapter.title,
            chapter.source.start_line,
            parts[0].0,
            intro_units,
        ));
    } else if let Some(previous) = out.last_mut() {
        // No introductory chapter. Preserve the old heading in the preceding
        // span, or in the volume lead when this is its first chapter.
        previous.source.end_line_exclusive = parts[0].0;
    }
    // The original implementation keeps even consecutive subheadings with
    // no paragraph between them. Omitting one would lose a navigation anchor.
    for (index, &(start, units, ref title)) in parts.iter().enumerate() {
        let end = parts
            .get(index + 1)
            .map_or(chapter.source.end_line_exclusive, |p| p.0);
        out.push(unnumbered(title, start, end, units));
    }
}

/// Move only a consecutive run of extras at the end of the final volume.
/// A long tail with no successful subdivision keeps its original grouping.
pub(super) fn regroup(
    lines: &[&str],
    volumes: &mut Vec<Volume>,
    stats: &mut Decisions,
    plan: &ParagraphPlan,
) {
    let Some(last) = volumes.last_mut() else {
        return;
    };
    let first = last
        .chapters
        .iter()
        .rposition(|c| !is_extra(&c.title))
        .map_or(0, |i| i + 1);
    let tail = &last.chapters[first..];
    if tail.iter().map(|c| c.body_units).sum::<usize>() < LONG_BODY {
        return;
    }
    let start_line = if first == 0 {
        last.start_line
    } else {
        tail[0].source.start_line
    };
    let original_count = tail.len();
    let mut chapters = Vec::with_capacity(original_count);
    for chapter in last.chapters.drain(first..) {
        split_extra(lines, chapter, &mut chapters, plan);
    }
    if chapters.len() == original_count {
        last.chapters.append(&mut chapters);
        return;
    }
    stats.extra_splits += chapters.len() - original_count;
    if last.chapters.is_empty() {
        volumes.pop();
    }
    volumes.push(Volume {
        name: "番外".to_owned(),
        start_line,
        lead: SourceSpan::default(),
        chapters,
    });
}

/// Extract just the first standalone closing marker after a nonempty body.
pub(super) fn split_special(
    lines: &[&str],
    volumes: &mut [Volume],
    stats: &mut Decisions,
    plan: &ParagraphPlan,
) {
    let Some(last) = volumes.last_mut() else {
        return;
    };
    let Some(chapter) = last.chapters.last_mut() else {
        return;
    };
    let mut body = carried_units(plan, chapter);
    let mut paras = paragraphs(lines, &chapter.source, plan);
    while let Some((start, text)) = paras.next() {
        if matches!(
            text.as_ref(),
            "完本感言" | "作者的话" | "后记" | "尾声" | "感言"
        ) {
            if body == 0 {
                return;
            }
            let end = chapter.source.end_line_exclusive;
            let tail = paras.map(|(_, t)| utf16_len(&t)).sum();
            chapter.body_units = body;
            chapter.source.end_line_exclusive = start;
            last.chapters.push(unnumbered(&text, start, end, tail));
            stats.extra_splits += 1;
            return;
        }
        body += utf16_len(&text);
    }
}

#[cfg(test)]
mod tests {
    use super::{
        Chapter, Decisions, SourceSpan, Volume, needs_retry, poor_title, prefer_retry, regroup,
        split_special, subheading, unnumbered,
    };
    use crate::structure::parse_book;

    fn volume(chapters: Vec<Chapter>) -> Volume {
        Volume {
            name: "全书".into(),
            start_line: 1,
            lead: SourceSpan::default(),
            chapters,
        }
    }

    #[test]
    fn retry_needs_a_long_chapter_and_fewer_than_sixty_across_all_volumes() {
        let mut books = vec![volume(vec![unnumbered("长篇章", 1, 3, 9999)])];
        assert!(!needs_retry(&[]));
        assert!(!needs_retry(&books));
        books[0].chapters[0].body_units += 1;
        books.push(volume(vec![unnumbered("短篇章", 3, 5, 1); 58]));
        assert!(needs_retry(&books));
        books[1].chapters.push(unnumbered("末一章", 5, 7, 1));
        assert!(!needs_retry(&books));
    }

    #[test]
    fn retry_requires_five_more_chapters_and_at_most_one_tenth_poor_titles() {
        let chapter = unnumbered("旧时光", 1, 3, 20);
        let current = [volume(vec![chapter.clone(); 5])];
        let mut expanded = [volume(vec![chapter.clone(); 9])];
        assert!(!prefer_retry(&current, &expanded));
        expanded[0].chapters.push(chapter);
        expanded[0].chapters[0].title = "一".into();
        assert!(prefer_retry(&current, &expanded));
        expanded[0].chapters[1].title = "３．列表".into();
        assert!(!prefer_retry(&current, &expanded));
        for poor in [
            " 小章 ",
            "（开头",
            "〔引子〕",
            "123 、 目录",
            &"😀".repeat(18),
        ] {
            assert!(poor_title(poor), "{poor}");
        }
        assert!(!poor_title(&"😀".repeat(17)));
        assert!(!poor_title("一、序章"));
    }

    #[test]
    fn extra_subtitles_support_five_families_but_reject_sentence_punctuation() {
        for title in [
            "归乡（1）",
            "关于时光的第三点想法",
            "1. 霜雪",
            "三、寒月",
            "归乡之二：山中",
            "1.😀",
        ] {
            assert!(subheading(title), "{title}");
        }
        for text in [
            "山中",
            "1.甲",
            "归乡之三，长夜",
            "归乡之二：山中！",
            "一、秋天 落叶",
            "1234. 回家",
        ] {
            assert!(!subheading(text), "{text}");
        }
        assert!(!subheading(&format!("一、{}", "😀".repeat(11))));
    }

    #[test]
    fn regroup_requires_a_long_contiguous_tail_and_three_headings_in_one_chapter() {
        let lines = [
            "番外", "1.开端", "2.中篇", "3.结尾", "正篇", "后记", "1.想法", "2.另记",
        ];
        let mut stats = Decisions::default();
        let mut short = vec![volume(vec![unnumbered("番外", 1, 5, 9999)])];
        let original = short.clone();
        regroup(
            &lines,
            &mut short,
            &mut stats,
            &super::ParagraphPlan::default(),
        );
        assert_eq!(short, original);
        let mut interrupted = vec![volume(vec![
            unnumbered("番外", 1, 5, 10_000),
            unnumbered("正篇", 5, 6, 1),
            unnumbered("后记", 6, 9, 10_000),
        ])];
        let original = interrupted.clone();
        regroup(
            &lines,
            &mut interrupted,
            &mut stats,
            &super::ParagraphPlan::default(),
        );
        assert_eq!(interrupted, original);
        assert_eq!(stats.extra_splits, 0);
    }

    #[test]
    fn regroup_moves_the_whole_tail_and_keeps_an_intro_and_empty_sections() {
        let lines = [
            "正篇",
            "正文",
            "番外",
            "引言😀",
            "1.开端",
            "2.中篇",
            "中间",
            "3.结尾",
            "后记",
            "备注",
        ];
        let mut volumes = vec![volume(vec![
            unnumbered("正篇", 1, 3, 2),
            unnumbered("番外", 3, 9, 9900),
            unnumbered("后记", 9, 11, 100),
        ])];
        let mut stats = Decisions::default();
        regroup(
            &lines,
            &mut volumes,
            &mut stats,
            &super::ParagraphPlan::default(),
        );
        assert_eq!(volumes.len(), 2);
        assert_eq!(volumes[0].chapters.len(), 1);
        assert_eq!(volumes[1].name, "番外");
        assert_eq!(volumes[1].start_line, 3);
        assert_eq!(
            volumes[1].chapters,
            [
                unnumbered("番外", 3, 5, 4),
                unnumbered("1.开端", 5, 6, 0),
                unnumbered("2.中篇", 6, 8, 2),
                unnumbered("3.结尾", 8, 9, 0),
                unnumbered("后记", 9, 11, 100),
            ]
        );
        assert_eq!(stats.extra_splits, 3);
    }

    #[test]
    fn a_volume_of_only_extras_keeps_its_original_lead() {
        let lines = [
            "卷首",
            "番外",
            "---",
            "",
            "请退出转码页面",
            "1.开端",
            "2.中篇",
            "3.结尾",
            "尾段",
        ];
        let mut volumes = vec![volume(vec![unnumbered("番外", 2, 10, 10_000)])];
        let mut stats = Decisions::default();
        regroup(
            &lines,
            &mut volumes,
            &mut stats,
            &super::ParagraphPlan::default(),
        );
        assert_eq!(volumes.len(), 1);
        assert_eq!(volumes[0].start_line, 1);
        assert_eq!(volumes[0].chapters[0].source.start_line, 6);
        assert_eq!(volumes[0].chapters[2].source.end_line_exclusive, 10);
        assert_eq!(stats.extra_splits, 2);
    }

    #[test]
    fn whole_book_without_extra_intro_preserves_the_original_heading_in_the_lead() {
        let body = "山".repeat(3400);
        let text = format!(
            "第一章 旧时光\r\n正文\r\n番外\r\n归乡（1）\r\n{body}\r\n归乡（2）\r\n{body}\r\n归乡（3）\r\n{body}"
        );
        let parsed = parse_book(&text);
        assert_eq!(parsed.volumes.len(), 2);
        let extra = &parsed.volumes[1];
        assert_eq!(extra.chapters.len(), 3);
        assert_eq!(
            &text[extra.lead.start_byte..extra.lead.end_byte_exclusive],
            "番外\r\n"
        );
        assert_eq!(
            extra.chapters.last().unwrap().source.end_byte_exclusive,
            text.len()
        );
        assert_eq!(parsed.decisions.extra_splits, 2);
    }

    #[test]
    fn closing_marker_must_follow_body_and_only_the_first_is_extracted() {
        let rows = ["末章", "---", "正文😀", " 感言 ", "几句", "尾声", "一句"];
        let mut stats = Decisions::default();
        let mut books = [volume(vec![unnumbered("末章", 1, 8, 12)])];
        split_special(
            &rows,
            &mut books,
            &mut stats,
            &super::ParagraphPlan::default(),
        );
        assert_eq!(
            books[0].chapters,
            [unnumbered("末章", 1, 4, 4), unnumbered("感言", 4, 8, 6),]
        );
        let mut first = [volume(vec![unnumbered("首章", 3, 8, 8)])];
        split_special(
            &rows,
            &mut first,
            &mut stats,
            &super::ParagraphPlan::default(),
        );
        assert_eq!(first[0].chapters.len(), 1);
        let mut empty = [volume(vec![unnumbered("末章", 1, 5, 6)])];
        split_special(
            &rows,
            &mut empty,
            &mut stats,
            &super::ParagraphPlan::default(),
        );
        assert_eq!(empty[0].chapters[1], unnumbered("感言", 4, 5, 0));
        assert_eq!(stats.extra_splits, 2);
    }
}
