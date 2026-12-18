//! Remove only a repeated site-domain watermark that follows a sentence
//! boundary at the very end of a prose line. The domain match is performed on
//! a full-width-normalized copy; the edit itself uses the original byte span,
//! so indentation, prose, punctuation and line endings stay untouched.

use std::collections::HashMap;
use std::sync::LazyLock;

use regex::Regex;

pub(super) const TAIL_REASON: &str = "段尾站点网址";
pub(super) const REPEAT_THRESHOLD: u8 = 5;
const BOUNDARY: &str = "。！？…”’」』）)】]";
const PUNCTUATION_FOR_KEEP: &str = "。.!！?？…";

static TAIL: LazyLock<Regex> = LazyLock::new(|| {
    let labels = r"[a-z0-9-]+(?:\s+[a-z0-9-]+)*";
    let tlds = "com|net|cc|la|info|org|cn|me|tv|xyz|co|so|io|top|club|vip|app|site|online|store|book|wang|xin|ren|icu|link|pro|mobi";
    Regex::new(&format!(
        r"(?i)(?:(?:(?:https?://)(?:[a-z0-9-]+\s*\.\s*)*)|(?:www\s*\.\s*(?:{labels}\s*\.\s*)+))(?:{tlds})(?::\d{{1,5}})?(?:[/#?][a-z0-9%./?=&_:#@+~-]*)?\s*[。.]?\s*$"
    ))
    .expect("valid trailing site watermark")
});

pub(super) struct TailWatermark {
    pub(super) start: usize,
    pub(super) end: usize,
    pub(super) core: String,
}

fn normalized_char(ch: char) -> char {
    match ch {
        '\u{3000}' => ' ',
        '\u{FF01}'..='\u{FF5E}' => char::from_u32(u32::from(ch) - 0xFEE0).unwrap_or(ch),
        _ => ch,
    }
}

/// Return a normalized copy plus, for every normalized character, the byte
/// position of its source character. The current mapping is one-to-one.
fn normalized_view(raw: &str) -> (String, Vec<usize>) {
    let mut normalized = String::with_capacity(raw.len());
    let mut starts = Vec::with_capacity(raw.chars().count());
    for (byte, ch) in raw.char_indices() {
        normalized.push(normalized_char(ch));
        starts.push(byte);
    }
    (normalized, starts)
}

pub(super) fn find(raw: &str) -> Option<TailWatermark> {
    if raw.len() > 16 * 1024 || !(raw.contains('.') || raw.contains('．')) {
        return None;
    }
    let (normalized, starts) = normalized_view(raw);
    let matched = TAIL.find(&normalized)?;
    let start_char = normalized[..matched.start()].chars().count();
    let end_char = normalized[..matched.end()].chars().count();
    let start = *starts.get(start_char)?;
    let end = starts.get(end_char).copied().unwrap_or(raw.len());
    if start >= end {
        return None;
    }
    let core = matched
        .as_str()
        .chars()
        .filter(|c| !c.is_whitespace())
        .collect::<String>()
        .to_lowercase();
    let core = core.trim_end_matches(['。', '.']).to_owned();
    (!core.is_empty()).then_some(TailWatermark { start, end, core })
}

fn balanced_before(prefix: &str) -> bool {
    let (mut ascii_round, mut full_round, mut ascii_square, mut cjk_square) =
        (0_i32, 0_i32, 0_i32, 0_i32);
    let (mut curly_double, mut corner, mut white_corner) = (0_i32, 0_i32, 0_i32);
    for ch in prefix.chars() {
        match ch {
            '(' => ascii_round += 1,
            ')' => ascii_round = (ascii_round - 1).max(0),
            '（' => full_round += 1,
            '）' => full_round = (full_round - 1).max(0),
            '[' => ascii_square += 1,
            ']' => ascii_square = (ascii_square - 1).max(0),
            '【' => cjk_square += 1,
            '】' => cjk_square = (cjk_square - 1).max(0),
            '“' => curly_double += 1,
            '”' => curly_double = (curly_double - 1).max(0),
            '「' => corner += 1,
            '」' => corner = (corner - 1).max(0),
            '『' => white_corner += 1,
            '』' => white_corner = (white_corner - 1).max(0),
            _ => {}
        }
    }
    ascii_round == 0
        && full_round == 0
        && ascii_square == 0
        && cjk_square == 0
        && curly_double == 0
        && corner == 0
        && white_corner == 0
}

fn keeps_enough_prose(prefix: &str) -> bool {
    prefix
        .chars()
        .filter(|c| !c.is_whitespace() && !PUNCTUATION_FOR_KEEP.contains(*c))
        .count()
        >= 4
}

/// Build an inline edit for a repeated line-end site watermark. The caller
/// applies the same allow-list, heading/NUL and whole-line protections as for
/// other cleanup suggestions.
pub(super) fn replacement(
    raw: &str,
    counts: &HashMap<String, u8>,
) -> Option<(&'static str, String)> {
    let watermark = find(raw)?;
    if counts.get(&watermark.core).copied().unwrap_or(0) < REPEAT_THRESHOLD {
        return None;
    }
    let prefix = raw.get(..watermark.start)?;
    let stripped = prefix.trim_end();
    if !stripped
        .chars()
        .next_back()
        .is_some_and(|c| BOUNDARY.contains(c))
        || !balanced_before(prefix)
        || !keeps_enough_prose(stripped)
    {
        return None;
    }
    let suffix = raw.get(watermark.end..)?;
    Some((TAIL_REASON, format!("{stripped}{suffix}")))
}

#[cfg(test)]
mod tests {
    use super::balanced_before;

    #[test]
    fn balanced_prefix_requires_matching_bracket_types() {
        assert!(balanced_before("（正文）"));
        assert!(balanced_before("(正文)"));
        assert!(balanced_before("“正文”「引文」『注』"));
        assert!(!balanced_before("(正文）"));
        assert!(!balanced_before("（正文)"));
        assert!(!balanced_before("【正文]"));
        assert!(!balanced_before("“正文」"));
    }
}
