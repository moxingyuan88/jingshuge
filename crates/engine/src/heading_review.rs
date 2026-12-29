//! Optional, read-only review of two recurring heading layouts. No catalog,
//! file name or known book identity participates in the decision. Compiled
//! only with the heading-review feature, never invoked by the book parser.

use std::path::Path;

use serde::Serialize;

use crate::chapter_candidate::parse_number;
use crate::chapter_candidate::utf16_len;
use crate::structure::{BookStructure, Exclusions, check_line_budget, parse_book_with};
use crate::txt_inspection::{TxtInspectionError, logical_lines, with_decoded};

/// Layout names describe the two recurring heading shapes.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub enum HeadingKind {
    /// Two fixed Han characters, a Chinese ordinal and a fixed Han suffix.
    A,
    /// A recurring title stem and an ordinal inside full-width parentheses.
    B,
    /// A short heading found between two accepted chapters where its number
    /// fills a single-book numbering gap. It remains a review suggestion.
    GapCandidate,
}

/// A pointer back to the unmodified physical line, without manuscript text.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub struct HeadingSuggestion {
    pub line: usize,
    pub number: u32,
    pub kind: HeadingKind,
}

/// Examine a TXT once using the same byte and line limits as structure analysis.
///
/// # Errors
/// Returns an inspection error if reading, decoding or input limits fail.
pub fn review_txt(path: &Path) -> Result<Vec<HeadingSuggestion>, TxtInspectionError> {
    review_txt_with(path, &Exclusions::default())
}

/// [`review_txt`] 的带排除规则版本，章首判定与 `structure` 保持一致。
///
/// # Errors
/// 与 [`review_txt`] 相同：输入非法或读取失败时返回结构化错误。
pub fn review_txt_with(
    path: &Path,
    exclusions: &Exclusions,
) -> Result<Vec<HeadingSuggestion>, TxtInspectionError> {
    with_decoded(path, |text, _, _| {
        check_line_budget(text)?;
        Ok(scan(text, &parse_book_with(text, exclusions)))
    })?
}

const NUMERALS: &str = "〇零一二三四五六七八九十百千万两";
const PUNCTUATION: &str = "，。！？!?,；;：:“”「」『』…";

fn chinese_digit(c: char) -> Option<u32> {
    match c {
        '〇' => Some(0),
        '两' => Some(2),
        _ => "零一二三四五六七八九"
            .chars()
            .zip(0..)
            .find(|&(d, _)| d == c)
            .map(|(_, n)| n),
    }
}

// Unlike the compatibility parser, refuse repeated or ascending units and
// distinguish digit strings such as 二〇一 from place-value notation.
fn group_value(s: &str) -> Option<u32> {
    if s.is_empty() {
        return None;
    }
    if s.chars().all(|c| chinese_digit(c).is_some()) {
        return s.chars().try_fold(0_u32, |v, c| {
            v.checked_mul(10)?.checked_add(chinese_digit(c)?)
        });
    }
    let (mut value, mut previous, mut digit) = (0, 10_000, None);
    for c in s.chars() {
        if let Some(d) = chinese_digit(c) {
            if digit.is_some_and(|n| n != 0) {
                return None;
            }
            digit = Some(d);
            continue;
        }
        let unit = match c {
            '千' => 1000,
            '百' => 100,
            '十' => 10,
            _ => return None,
        };
        if unit >= previous || digit == Some(0) || (digit.is_none() && (value != 0 || unit != 10)) {
            return None;
        }
        value += digit.take().unwrap_or(1) * unit;
        previous = unit;
    }
    Some(value + digit.unwrap_or(0))
}

fn ordinal(s: &str) -> Option<u32> {
    if s.is_empty() || s.chars().count() > 12 {
        return None;
    }
    let value = if s.chars().all(|c| matches!(c, '0'..='9' | '０'..='９')) {
        parse_number(s)?
    } else if let Some((high, low)) = s.split_once('万') {
        let high = group_value(high)?;
        let low = if low.is_empty() { 0 } else { group_value(low)? };
        if high == 0 || high >= 10_000 || low >= 10_000 {
            return None;
        }
        high * 10_000 + low
    } else {
        group_value(s)?
    };
    (value > 0).then_some(value)
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Pattern<'a> {
    Prefix([char; 3]),
    Stem(&'a str),
}

fn prefix(left: &str) -> Option<(Pattern<'_>, u32)> {
    let mut chars = left.chars();
    let fixed = [chars.next()?, chars.next()?, chars.next_back()?];
    let token = chars.as_str();
    if fixed
        .iter()
        .any(|&c| !('\u{3400}'..='\u{9fff}').contains(&c) || NUMERALS.contains(c))
        || token.contains('〇') // A requires the entire left field to be in U+3400..U+9FFF.
        || !token.chars().all(|c| NUMERALS.contains(c))
    {
        return None;
    }
    Some((Pattern::Prefix(fixed), ordinal(token)?))
}

fn stem(right: &str) -> Option<(Pattern<'_>, u32)> {
    let (base, token) = right.strip_suffix('）')?.rsplit_once('（')?;
    if base.is_empty() || base.contains(['（', '）']) {
        return None;
    }
    Some((Pattern::Stem(base), ordinal(token)?))
}

fn pattern(line: &str) -> Option<(Pattern<'_>, u32)> {
    let (left, right) = line.split_once(' ')?;
    let right = right.trim_start_matches(' ');
    if right.is_empty()
        || left.contains(char::is_whitespace)
        || right.contains(char::is_whitespace)
        || line.chars().count() > 80
        || line.contains(['。', '；', ';'])
    {
        return None;
    }
    // An ambiguous heading could give two different numbers. Don't guess.
    match (prefix(left), stem(right)) {
        (Some(found), None) | (None, Some(found)) => Some(found),
        _ => None,
    }
}

#[derive(Clone, Copy, Default, Eq, PartialEq)]
enum Boundary {
    #[default]
    None,
    Volume,
    Chapter,
}

// Three separate content lines exclude dense lists. Only some of the members
// need long prose, so a short opening dialogue does not veto a whole series.
fn prose(lines: &[&str], boundaries: &[Boundary], i: usize) -> Option<bool> {
    if i < 2
        || !lines[i - 2].is_empty()
        || !lines[i - 1].is_empty()
        || lines.get(i + 1).is_none_or(|s| s.is_empty())
    {
        return None;
    }
    let (mut count, mut long) = (0, 0);
    for j in i + 1..lines.len() {
        if boundaries[j] != Boundary::None {
            break;
        }
        let line = lines[j];
        if line.is_empty() {
            continue;
        }
        if pattern(line).is_some() {
            break;
        }
        count += 1;
        if line.chars().filter(|c| !c.is_whitespace()).take(20).count() == 20
            && line.chars().any(|c| PUNCTUATION.contains(c))
        {
            long += 1;
        }
        if count == 3 {
            return Some(long >= 2);
        }
    }
    None
}

fn gap_heading(line: &str) -> Option<u32> {
    let text = line.trim();
    let rest = text.strip_prefix('第').unwrap_or(text);
    let mut end = 0;
    for (index, character) in rest.char_indices() {
        let numeral = matches!(
            character,
            '0'..='9'
                | '０'..='９'
                | '零' | '〇' | '一' | '二' | '两' | '兩' | '三' | '四' | '五'
                | '六' | '七' | '八' | '九' | '十' | '百' | '千' | '万' | '萬'
                | '亿' | '億' | '廿' | '卅' | '卌' | '壹' | '贰' | '貳' | '叁'
                | '參' | '肆' | '伍' | '陆' | '陸' | '柒' | '捌' | '玖' | '拾'
                | '佰' | '仟'
        );
        if !numeral {
            end = index;
            break;
        }
    }
    if end == 0 {
        end = rest.len();
    }
    let raw = &rest[..end];
    let tail = rest[end..].trim_start();
    if raw.is_empty()
        || tail.is_empty()
        || !rest[end..].chars().next().is_some_and(char::is_whitespace)
        || utf16_len(tail) > 34
        || tail.contains(['。', '！', '？', '；'])
    {
        return None;
    }
    parse_number(raw).filter(|number| *number > 0)
}

fn gap_candidates(
    lines: &[&str],
    boundaries: &[Boundary],
    book: &BookStructure,
) -> Vec<HeadingSuggestion> {
    let mut output = Vec::new();
    for volume in &book.volumes {
        for pair in volume.chapters.windows(2) {
            let Some(previous) = pair[0].number else {
                continue;
            };
            let Some(current) = pair[1].number else {
                continue;
            };
            if current <= previous.saturating_add(1) || current - previous > 5 {
                continue;
            }
            let expected = (previous + 1)..current;
            for (index, line) in lines
                .iter()
                .enumerate()
                .take(pair[1].source.start_line.saturating_sub(1))
                .skip(pair[0].source.start_line)
            {
                if boundaries[index] != Boundary::None {
                    continue;
                }
                let Some(number) = gap_heading(line) else {
                    continue;
                };
                if !expected.contains(&number) {
                    continue;
                }
                let body_units: usize = lines[index + 1..]
                    .iter()
                    .enumerate()
                    .take_while(|(offset, _)| {
                        boundaries
                            .get(index + 1 + *offset)
                            .copied()
                            .unwrap_or(Boundary::None)
                            == Boundary::None
                    })
                    .map(|(_, value)| value.encode_utf16().count())
                    .sum();
                if body_units < 200 {
                    continue;
                }
                output.push(HeadingSuggestion {
                    line: index + 1,
                    number,
                    kind: HeadingKind::GapCandidate,
                });
            }
        }
    }
    output
}

#[derive(Default)]
struct Series<'a> {
    key: Option<Pattern<'a>>,
    rows: Vec<HeadingSuggestion>,
    supported: usize,
}

impl Series<'_> {
    fn flush(&mut self, output: &mut Vec<HeadingSuggestion>) {
        if self.rows.len() >= 3 && self.supported >= 2 && self.supported * 2 >= self.rows.len() {
            output.append(&mut self.rows);
        }
        self.rows.clear();
        self.key = None;
        self.supported = 0;
    }
}

pub(crate) fn scan(text: &str, book: &BookStructure) -> Vec<HeadingSuggestion> {
    let lines: Vec<_> = logical_lines(text).map(str::trim).collect();
    let mut boundaries = vec![Boundary::None; lines.len()];
    for v in &book.volumes {
        // Empty and preamble-only books can have an implicit volume.
        if let Some(b) = boundaries.get_mut(v.start_line.saturating_sub(1)) {
            *b = Boundary::Volume;
        }
        for chapter in &v.chapters {
            boundaries[chapter.source.start_line - 1] = Boundary::Chapter;
        }
    }
    let mut series = Series::default();
    let mut output = Vec::new();
    let mut previous = Boundary::None;
    for (i, &line) in lines.iter().enumerate() {
        let boundary = boundaries[i];
        if boundary != Boundary::None {
            series.flush(&mut output);
        }
        if line.is_empty() {
            continue;
        }
        let blocked = boundary != Boundary::None || previous == Boundary::Chapter;
        previous = boundary;
        let Some((key, number)) = pattern(line) else {
            continue;
        };
        if blocked {
            series.flush(&mut output);
            continue;
        }
        let Some(supported) = prose(&lines, &boundaries, i) else {
            series.flush(&mut output);
            continue;
        };
        if series.key != Some(key)
            || series
                .rows
                .last()
                .is_some_and(|p| p.number.checked_add(1) != Some(number))
        {
            series.flush(&mut output);
        }
        series.key = Some(key);
        series.supported += usize::from(supported);
        series.rows.push(HeadingSuggestion {
            line: i + 1,
            number,
            kind: match key {
                Pattern::Prefix(_) => HeadingKind::A,
                Pattern::Stem(_) => HeadingKind::B,
            },
        });
    }
    series.flush(&mut output);
    output.extend(gap_candidates(&lines, &boundaries, book));
    output.sort_by_key(|suggestion| suggestion.line);
    output
}

#[cfg(test)]
mod tests;
