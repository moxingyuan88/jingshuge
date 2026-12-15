//! Evidence that needs a whole TXT book rather than an isolated heading.
//! All indices refer to the original zero-based line slice, including blanks.

use std::collections::{HashMap, HashSet};
use std::sync::LazyLock;

use regex::Regex;

use crate::chapter_candidate::{RecognitionMode, parse_number, recognize, utf16_len};
use crate::structure::{ContextHit, ContextRule, is_heading_ad};

static CLASSIC: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(.{0,10}?)(?:本纪|帝纪|列传|载记|世家|附录|纪|传|志|表|考)([上下中]?)(?:第?([一二三四五六七八九十百千]+))?([上下中]?)$")
        .expect("valid classical history pattern")
});
const CLASSIC_PUNCT: &str = r#"。！？；，、：…—．,.!?;:"“”‘’「」『』（）()《》〈〉【】"#;
const NUMBER_PUNCT: &str = "，。！？；：、,.!?;:…—";

/// Legacy isSep, applied to a trimmed line. Spaces inside a rule count toward
/// the three-character minimum, but at least one symbol must be present.
pub(crate) fn is_separator(text: &str) -> bool {
    let symbol = |c: char| matches!(c, '-' | '=' | '_' | '*' | '~' | '·' | '—');
    text.starts_with(symbol)
        && text.chars().nth(2).is_some()
        && text.chars().all(|c| symbol(c) || c.is_whitespace())
}

/// One reverse pass gives each nonblank line its following nonblank line.
/// Do not copy the text or build a book-sized table of next-line offsets.
#[derive(Clone, Copy)]
struct Line<'a> {
    index: usize,
    text: &'a str,
    indented: bool,
}

fn nonblank<'a>(lines: &[&'a str]) -> impl DoubleEndedIterator<Item = Line<'a>> {
    lines.iter().enumerate().filter_map(|(index, raw)| {
        let text = raw.trim();
        (!text.is_empty()).then(|| Line {
            index,
            text,
            indented: raw.starts_with(char::is_whitespace),
        })
    })
}

pub(crate) fn loose_hits(lines: &[&str]) -> HashMap<usize, ContextHit> {
    let mut hits = HashMap::new();
    let (mut count, mut indented) = (0_usize, 0_usize);
    let mut next = None;
    for line in nonblank(lines).rev() {
        count += 1;
        indented += usize::from(line.indented);
        if !line.indented
            && let Some(hit) = history_heading(line.text, next)
        {
            hits.insert(line.index, hit);
        }
        next = Some(line.text);
    }
    if count == 0 {
        return hits;
    }
    // Geographical lists in histories also contain repeating short labels
    // followed by numerals. A single history hit disables category inference.
    if hits.is_empty() {
        add_categories(lines, &mut hits);
    }
    if indented * 5 > count * 3 {
        let same_indent = indented * 10 >= count * 9;
        add_by_layout(lines, &mut hits, |line, following| {
            let limit = if line.indented { 8 } else { 12 };
            (following.indented
                && (!line.indented || same_indent)
                && short_title(line.text, limit)
                && recognize(line.text, RecognitionMode::Loose).is_none())
            .then_some(ContextRule::ShortHeading)
        });
    } else if indented * 10 < count
        && let Some(toc) = opening_toc(lines, count)
    {
        add_by_layout(lines, &mut hits, |line, following| {
            (!line.indented && toc.contains(line.text) && utf16_len(following.text) > 15)
                .then_some(ContextRule::TableOfContents)
        });
    }
    hits
}

fn classic_core(text: &str) -> Option<(&str, Option<&str>)> {
    let core = text.split_whitespace().next()?;
    let captures = CLASSIC.captures(core)?;
    let number = captures.get(3).map(|m| m.as_str());
    if (number.is_none() && captures[2].is_empty() && captures[4].is_empty() && core != "序纪")
        || utf16_len(&captures[1]) > 10
        || core.contains(|c| CLASSIC_PUNCT.contains(c))
    {
        return None;
    }
    Some((core, number))
}

fn history_heading(text: &str, next: Option<&str>) -> Option<ContextHit> {
    let next = next?;
    if text.len() > 3 * 60 || utf16_len(text) > 60 {
        return None;
    }
    let (core, numeral) = classic_core(text)?;
    let tail = text[core.len()..].trim_start();
    if tail.contains(['。', '！', '？']) || classic_core(next).is_some() || is_heading_ad(text) {
        return None;
    }
    let number = match numeral {
        Some(n) => Some(parse_number(n).filter(|n| (1..=999).contains(n))?),
        None => None,
    };
    // Only the first whitespace run is collapsed by the legacy rule.
    let title = if tail.is_empty() {
        core.to_owned()
    } else {
        format!("{core} {tail}")
    };
    Some(ContextHit {
        number,
        title,
        rule: ContextRule::ClassicHistory,
    })
}

fn category(text: &str) -> Option<(&str, u32)> {
    if text.len() > 3 * 8 || utf16_len(text) > 8 {
        return None;
    }
    // The shortest possible prefix occupies two to five UTF-16 units.
    // It may itself end with a numeral, e.g. 李八百.
    let mut prefix = text.trim_end_matches(|c| "一二三四五六七八九十百".contains(c));
    let mut width = utf16_len(prefix);
    while width < 2 {
        let c = text[prefix.len()..].chars().next()?;
        prefix = &text[..prefix.len() + c.len_utf8()];
        width += c.len_utf16();
    }
    if width > 5 || prefix.len() == text.len() {
        return None;
    }
    let number = parse_number(&text[prefix.len()..]).filter(|n| (1..=999).contains(n))?;
    Some((prefix, number))
}

fn add_categories(lines: &[&str], hits: &mut HashMap<usize, ContextHit>) {
    let mut seen = HashMap::new();
    let mut candidates = Vec::new();
    for (offset, line) in nonblank(lines).rev().enumerate() {
        if !line.indented
            && let Some((prefix, number)) = category(line.text)
            && !is_heading_ad(line.text)
        {
            let (first, multiple) = seen.entry(prefix).or_insert((number, false));
            *multiple |= *first != number;
            // The final nonblank line contributes evidence but has no body.
            if offset != 0 {
                candidates.push((line, prefix, number));
            }
        }
    }
    for (line, prefix, number) in candidates {
        if seen[prefix].1 {
            hits.insert(
                line.index,
                ContextHit {
                    number: Some(number),
                    title: line.text.to_owned(),
                    rule: ContextRule::CategorySequence,
                },
            );
        }
    }
}

fn short_title(text: &str, limit: usize) -> bool {
    text.len() <= 3 * limit
        && utf16_len(text) <= limit
        && text.chars().any(|c| matches!(c, '\u{4e00}'..='\u{9fff}'))
        && !text.contains(|c: char| {
            c.is_whitespace()
                || matches!(c, '0'..='9' | '０'..='９')
                || CLASSIC_PUNCT.contains(c)
                || "〔〕[]·".contains(c)
        })
}

fn opening_toc<'a>(lines: &[&'a str], count: usize) -> Option<HashSet<&'a str>> {
    let mut toc = HashSet::new();
    let (mut run, mut longest) = (0, 0);
    for line in nonblank(&lines[..lines.len().min(40)]) {
        if line.indented && short_title(line.text, 12) {
            toc.insert(line.text);
            run += 1;
            longest = longest.max(run);
        } else {
            run = 0;
        }
    }
    (longest >= 5 && toc.len() >= 5 && toc.len() * 20 <= count).then_some(toc)
}

fn add_by_layout(
    lines: &[&str],
    hits: &mut HashMap<usize, ContextHit>,
    rule: impl Fn(Line<'_>, Line<'_>) -> Option<ContextRule>,
) {
    let mut next = None;
    for line in nonblank(lines).rev() {
        let i = line.index;
        if let Some(following) = next
            && (i == 0 || lines[i - 1].trim().is_empty())
            && !hits.contains_key(&i)
            && let Some(rule) = rule(line, following)
            && !is_heading_ad(line.text)
        {
            hits.insert(
                i,
                ContextHit {
                    number: None,
                    title: line.text.to_owned(),
                    rule,
                },
            );
        }
        next = Some(line);
    }
}

fn bare_prefix(text: &str) -> Option<(u32, &str)> {
    if !text.as_bytes().first()?.is_ascii_digit() {
        return None;
    }
    let (digits, title) = text.split_once(char::is_whitespace)?;
    let digits = digits.trim_start_matches('0');
    if digits.len() > 4 || digits.is_empty() || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    Some((digits.parse().ok()?, title.trim_start()))
}

fn plausible_number(text: &str) -> Option<u32> {
    if !text.as_bytes().first()?.is_ascii_digit() || text.len() > 3 * 26 || utf16_len(text) > 26 {
        return None;
    }
    let (number, title) = bare_prefix(text)?;
    if !(2..=16).contains(&utf16_len(title))
        || !matches!(title.chars().next(), Some('\u{4e00}'..='\u{9fff}'))
        || title.contains(|c| NUMBER_PUNCT.contains(c))
        || ((1900..=2100).contains(&number) && title.starts_with('年'))
    {
        return None;
    }
    Some(number)
}

/// Out-of-order bare numbers need evidence on both sides of the number,
/// a heading position and nearby prose. Use book-wide (not local) neighbours.
pub(crate) fn trusted_numbers(lines: &[&str]) -> HashSet<usize> {
    if lines.len() < 20 {
        return HashSet::new();
    }
    let mut numbers = HashSet::new();
    let mut candidates = Vec::new();
    for (i, raw) in lines.iter().enumerate() {
        if let Some(n) = plausible_number(raw.trim()) {
            numbers.insert(n);
            candidates.push((i, n));
        }
    }
    let mut trusted = HashSet::new();
    for (i, n) in candidates {
        if !numbers.contains(&(n - 1)) || !numbers.contains(&(n + 1)) {
            continue;
        }
        if i > 0 {
            let previous = lines[i - 1].trim();
            if !previous.is_empty() && !is_separator(previous) {
                continue;
            }
        }
        let next = lines[i + 1..]
            .iter()
            .take(3)
            .map(|s| s.trim())
            .find(|s| !s.is_empty());
        if let Some(body) = next
            && body.encode_utf16().nth(20).is_some()
            && !bare_prefix(body).is_some_and(|(number, _)| numbers.contains(&number))
        {
            trusted.insert(i);
        }
    }
    if trusted.len() < 8 {
        trusted.clear();
    }
    trusted
}

#[cfg(test)]
mod tests {
    use super::{ContextRule, is_separator, loose_hits, plausible_number, trusted_numbers};

    const BODY: &str = "这段合成的正文只用来验证标题后的长度限制，内容超过二十字。";
    const INDENTED: &str = "　　这里是普通正文。";

    #[test]
    fn histories_cover_numbered_and_unnumbered_forms_and_preserve_tail_spacing() {
        let lines = [
            "太祖纪一",
            "△星象",
            "末帝纪中",
            "正文",
            "志八　 食货志",
            "正文",
            "载记第一  刘元海（子和  刘宣）",
            "正文",
            "序纪",
            "正文",
            "帝纪上第二下",
            "正文",
        ];
        let hits = loose_hits(&lines);
        assert_eq!(hits.len(), 6);
        for (i, number) in [Some(1), None, Some(8), Some(1), None, Some(2)]
            .into_iter()
            .enumerate()
        {
            assert_eq!(hits[&(i * 2)].number, number);
            assert!(matches!(hits[&(i * 2)].rule, ContextRule::ClassicHistory));
        }
        assert_eq!(hits[&4].title, "志八 食货志");
        assert_eq!(hits[&6].title, "载记第一 刘元海（子和  刘宣）");
    }

    #[test]
    fn history_rejects_contents_runs_invalid_numbers_and_sentence_fragments() {
        let lines = [
            "志一",
            "",
            "　志二",
            "正文",
            "列传",
            "正文",
            "志千",
            "正文",
            "甲，乙志三",
            "正文",
            "载记第三 正文。",
            "正文",
            "志四",
            "",
            "　",
        ];
        assert!(loose_hits(&lines).is_empty());
        let long = format!("志六 {}", "甲".repeat(58));
        let wide = format!("{}纪一", "𠮷".repeat(6));
        assert!(loose_hits(&[&long, BODY, &wide, BODY]).is_empty());
    }

    #[test]
    fn category_requires_distinct_numbers_and_defers_to_history_for_entire_book() {
        let mut lines = vec![
            "神仙一",
            BODY,
            "神仙二",
            BODY,
            "文章一",
            BODY,
            "文章一",
            BODY,
            "张元一",
            BODY,
            "封抱一",
            BODY,
            "　神仙三",
            BODY,
        ];
        let hits = loose_hits(&lines);
        assert_eq!(hits.len(), 2);
        assert!(matches!(hits[&0].rule, ContextRule::CategorySequence));
        assert_eq!(hits[&2].number, Some(2));
        lines.extend(["载记第二", BODY]);
        let hits = loose_hits(&lines);
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[&14].title, "载记第二");
    }

    #[test]
    fn final_category_is_evidence_only_and_prefix_width_is_utf16() {
        let hits = loose_hits(&["𠮷一", BODY, "𠮷二", ""]);
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[&0].number, Some(1));
        assert!(loose_hits(&["𠮷𠮷𠮷一", BODY, "𠮷𠮷𠮷二", BODY]).is_empty());
    }

    #[test]
    fn unindented_short_headings_require_over_sixty_percent_indentation() {
        let mut lines = vec!["松云寺", "", INDENTED, INDENTED, INDENTED, BODY];
        assert!(loose_hits(&lines).is_empty());
        lines.push(INDENTED);
        let hits = loose_hits(&lines);
        assert_eq!(hits.len(), 1);
        assert!(matches!(hits[&0].rule, ContextRule::ShortHeading));
        assert_eq!(hits[&0].number, None);
    }

    #[test]
    fn indented_short_headings_need_ninety_percent_and_eight_utf16_units_at_most() {
        let mut lines = vec!["　归去来", INDENTED, BODY];
        lines.extend([INDENTED; 6]);
        assert!(loose_hits(&lines).is_empty());
        lines.push(INDENTED);
        assert_eq!(loose_hits(&lines)[&0].title, "归去来");
        lines[0] = "　甲乙丙丁戊己庚𠮷";
        assert!(loose_hits(&lines).is_empty());
        lines[0] = "　甲乙丙丁戊己𠮷";
        assert_eq!(loose_hits(&lines).len(), 1);
    }

    #[test]
    fn short_headings_exclude_normal_candidates_symbols_and_inline_text() {
        let mut lines = vec![];
        for title in [
            "※※※",
            "楔子",
            "第一章",
            "莲花２",
            "是吗？",
            "甲 乙",
            "花·雨",
            "春游",
        ] {
            lines.extend([title, INDENTED, INDENTED, INDENTED, ""]);
        }
        lines.extend([INDENTED, "紧接上文", INDENTED, "", "没有下文"]);
        let hits = loose_hits(&lines);
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[&35].title, "春游");
    }

    fn toc_book() -> Vec<&'static str> {
        let mut lines = vec![
            "　恩师",
            "　地图",
            "",
            "　星河",
            "　侵蚀",
            "　求索",
            "",
            "恩师",
            "",
            BODY,
            "地图",
            BODY,
            "",
            "星河",
            "短句",
            "",
            "　侵蚀",
            BODY,
            "",
            "求索",
            BODY,
            "",
            "树洞",
            BODY,
        ];
        let nonempty = lines.iter().filter(|line| !line.is_empty()).count();
        lines.resize(lines.len() + 100 - nonempty, BODY);
        lines
    }

    #[test]
    fn sparse_opening_contents_need_exact_match_blank_before_and_long_body_after() {
        let mut lines = toc_book();
        let hits = loose_hits(&lines);
        assert_eq!(hits.len(), 2);
        assert!(matches!(hits[&7].rule, ContextRule::TableOfContents));
        assert_eq!(hits[&19].title, "求索");
        lines.pop();
        assert!(loose_hits(&lines).is_empty(), "five titles exceed 5% of 99");
    }

    #[test]
    fn contents_need_five_distinct_titles_a_run_and_the_first_forty_lines() {
        let mut lines = toc_book();
        lines[5] = "　地图";
        assert!(loose_hits(&lines).is_empty());
        let mut lines = toc_book();
        lines[2] = BODY;
        assert!(loose_hits(&lines).is_empty());
        let mut lines = toc_book();
        lines.splice(..0, [""; 35]);
        assert!(loose_hits(&lines).is_empty());
        let mut lines = toc_book();
        for line in &mut lines[30..34] {
            *line = INDENTED;
        }
        assert!(loose_hits(&lines).is_empty(), "exactly 10% indented");
    }

    #[test]
    fn separators_need_three_characters_and_at_least_one_symbol() {
        for text in ["---", "—　—", "·_~=*"] {
            assert!(is_separator(text));
        }
        for text in ["", "　　", "   ", "--", "——正", "※※※"] {
            assert!(!is_separator(text));
        }
    }

    #[test]
    fn bare_number_candidates_exclude_dates_punctuation_and_long_lines() {
        for text in [
            "0000 标题",
            "10000 标题",
            "2019 年初",
            "12345 标题",
            "3 标，题",
            "4 X开头",
            "3 甲",
            "１ 标题",
            "甲一 正文",
            "3 第一次出游的那一天我们在郊外看到了晚霞",
            "000000000000000000000000001 序言",
        ] {
            assert_eq!(plausible_number(text), None, "{text}");
        }
        assert_eq!(plausible_number("0000012　回家"), Some(12));
        assert_eq!(plausible_number("1899 年初"), Some(1899));
    }

    #[test]
    fn out_of_order_numbers_need_both_neighbours_and_eight_credible_positions() {
        let mut lines = vec![];
        for title in [
            "05 行路",
            "04 归来",
            "01 花开",
            "07 祭月",
            "08 南行",
            "06 水落",
            "02 花谢",
            "09 北归",
            "03 明日",
            "10 旧梦",
        ] {
            lines.extend([title, BODY, "---"]);
        }
        let trusted = trusted_numbers(&lines);
        assert_eq!(trusted.len(), 8);
        for i in [0, 3, 9, 12, 15, 18, 21, 24] {
            assert!(trusted.contains(&i));
        }
        lines[2] = BODY;
        assert!(
            trusted_numbers(&lines).is_empty(),
            "only seven trusted lines remain"
        );
    }

    #[test]
    fn bare_number_lookahead_is_bounded_and_checks_only_the_first_nonblank_line() {
        let mut lines = vec![];
        for title in [
            "1 初始",
            "2 雨前",
            "3 雨中",
            "4 雨后",
            "5 天晴",
            "6 风起",
            "7 风停",
            "8 雾散",
            "9 归途",
            "10 重逢",
        ] {
            lines.extend([title, "", "", BODY, ""]);
        }
        assert_eq!(trusted_numbers(&lines).len(), 8);
        for replacement in [
            "",
            "甲乙丙丁戊己庚辛壬癸甲乙丙丁戊己庚辛壬癸",
            "00003 这一行虽然也够长却以另一个章节的有效数字开头",
        ] {
            lines[8] = replacement;
            assert!(trusted_numbers(&lines).is_empty());
        }
        lines[8] = BODY;
        lines[6] = "短句";
        assert!(trusted_numbers(&lines).is_empty());
    }
}
