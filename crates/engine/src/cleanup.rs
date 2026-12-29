//! Reviewable TXT cleanup. No disk access and no implicit acceptance.
//!
//! Plan and apply against the same decoded snapshot. Line numbers refer to the
//! source, so declining an earlier suggestion never shifts later decisions.

use std::collections::{HashMap, HashSet};

use serde::Serialize;

use crate::book_context::is_separator;
use crate::structure::BookStructure;
use crate::txt_inspection::logical_lines;

mod anomaly;
mod category;
mod custom;
mod inline;
mod lexicon;
mod rules;
mod tail;
#[cfg(test)]
mod tests;

/// One proposed edit to an original logical line. No line ending is stored.
#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct Suggestion {
    /// One-based line in the unchanged decoded input.
    pub line: usize,
    pub reason: String,
    /// Empty means remove the whole line including its own line ending.
    pub replacement: String,
}

const SEPARATOR_REASON: &str = "独立分隔线";

impl Suggestion {
    pub(crate) fn category(&self) -> category::Category {
        category::Category::for_reason(&self.reason)
    }

    pub(crate) fn is_separator(&self) -> bool {
        self.reason == SEPARATOR_REASON
    }
}

// Keep complete rows reviewable over the desktop bridge. Never propose a
// destructive edit based on a shortened preview of a very long source line.
pub(crate) const MAX_REVIEW_LINE_BYTES: usize = 16 * 1024;

pub(crate) fn headings(book: &BookStructure) -> HashSet<usize> {
    let mut protected = HashSet::new();
    for volume in &book.volumes {
        // The implicit, unnamed first volume also starts at 1 when that line
        // is just front matter, e.g. an isolated watermark before any title.
        if volume.start_line > 1 || !volume.name.is_empty() {
            protected.insert(volume.start_line);
        }
        protected.extend(volume.chapters.iter().map(|c| c.source.start_line));
    }
    protected
}

pub(crate) fn allowlisted(raw: &str, words: &[String]) -> bool {
    words
        .iter()
        .any(|word| !word.trim().is_empty() && raw.contains(word.as_str()))
}

/// Encode a literal custom ad phrase for the existing allow-list channel.
#[must_use]
pub fn encode_custom_ad_word(word: &str) -> String {
    custom::encode(custom::AD_TAG, word)
}

/// Encode an exact trimmed whole-line whitelist entry.
#[must_use]
pub fn encode_custom_allow_line(line: &str) -> String {
    custom::encode(custom::ALLOW_TAG, line)
}

/// Encode one `find => replace` or `/regex/flags => replace` custom rule.
#[must_use]
pub fn encode_custom_rule(rule: &str) -> String {
    custom::encode(custom::RULE_TAG, rule)
}

/// Encode one line-level exclusion pattern for chapter and volume detection.
#[must_use]
pub fn encode_exclusion_rule(pattern: &str) -> String {
    custom::encode(custom::EXCLUDE_TAG, pattern)
}

/// 从保护通道里取出用户排除规则并编译。排除规则只影响卷章判定。
pub(crate) fn exclusions(allowlist: &[String]) -> Result<crate::structure::Exclusions, String> {
    let (_, config) = custom::parse(allowlist)?;
    crate::structure::Exclusions::new(&config.excludes)
}

/// Validate all custom entries before a review or export starts. Plain
/// protection words are left untouched.
pub(crate) fn validate_custom(allowlist: &[String]) -> Result<(), String> {
    custom::parse(allowlist).map(|_| ())
}

/// Propose at most one edit per source line, in ascending order. A nonblank
/// allow-list entry protects any raw line containing that literal substring.
/// Pass the same source snapshot that was used to produce `book`.
#[must_use]
pub fn suggest(text: &str, book: &BookStructure, allowlist: &[String]) -> Vec<Suggestion> {
    if text.len() != book.decoded_utf8_bytes {
        return Vec::new();
    }
    let Ok((plain_allow, custom)) = custom::parse(allowlist) else {
        return Vec::new();
    };
    let protected = headings(book);
    // Only count short, structurally plausible watermark fragments. Repeated
    // ordinary prose must never become deletion evidence by frequency alone.
    let mut counts = HashMap::<&str, u8>::new();
    let mut tail_counts = HashMap::<String, u8>::new();
    let mut total = 0;
    for raw in logical_lines(text) {
        total += 1;
        if raw.len() > MAX_REVIEW_LINE_BYTES {
            continue;
        }
        let trimmed = raw.trim();
        if trimmed.is_empty()
            || protected.contains(&total)
            || raw.contains('\0')
            || custom.exact_allowed(raw)
            || allowlisted(raw, &plain_allow)
            || is_separator(trimmed)
        {
            continue;
        }
        if let Some(watermark) = tail::find(raw) {
            let count = tail_counts.entry(watermark.core).or_default();
            *count = (*count + 1).min(tail::REPEAT_THRESHOLD);
        }
        if rules::repeat_threshold(trimmed).is_some() {
            let count = counts.entry(trimmed).or_default();
            *count = (*count + 1).min(3);
        }
    }
    if total != book.total_lines {
        return Vec::new();
    }

    let mut plan = Vec::new();
    let mut code_fence = None;
    for (index, raw) in logical_lines(text).enumerate() {
        let line = index + 1;
        let fenced = code_fence.is_some();
        let trimmed_start = raw.trim_start();
        if trimmed_start.starts_with("```") || trimmed_start.starts_with("~~~") {
            let marker = &trimmed_start[..3];
            if code_fence == Some(marker) {
                code_fence = None;
            } else if code_fence.is_none() {
                code_fence = Some(marker);
            }
            continue;
        }
        if raw.len() > MAX_REVIEW_LINE_BYTES {
            continue;
        }
        let trimmed = raw.trim();
        if trimmed.is_empty()
            || protected.contains(&line)
            || raw.contains('\0')
            || custom.exact_allowed(raw)
        {
            continue;
        }
        let standard = standard_edit(raw, trimmed, &counts, &tail_counts, !fenced);
        let chosen = match standard {
            Some((reason, replacement)) if replacement.is_empty() => Some((reason, replacement)),
            Some((reason, replacement)) => {
                if custom.ad_word_hit(raw) {
                    Some((custom::AD_REASON.to_owned(), String::new()))
                } else if let Some(updated) = custom.apply_rules(&replacement) {
                    Some((custom::RULE_REASON.to_owned(), updated))
                } else {
                    Some((reason, replacement))
                }
            }
            None => {
                if custom.ad_word_hit(raw) {
                    Some((custom::AD_REASON.to_owned(), String::new()))
                } else {
                    custom
                        .apply_rules(raw)
                        .map(|updated| (custom::RULE_REASON.to_owned(), updated))
                }
            }
        };
        if let Some((reason, replacement)) = chosen
            && (replacement.is_empty() || replacement != raw)
            && !allowlisted(raw, &plain_allow)
        {
            plan.push(Suggestion {
                line,
                reason,
                replacement,
            });
        }
    }
    plan
}

fn standard_edit(
    raw: &str,
    trimmed: &str,
    counts: &HashMap<&str, u8>,
    tail_counts: &HashMap<String, u8>,
    check_anomaly: bool,
) -> Option<(String, String)> {
    if let Some((reason, replacement)) = check_anomaly.then(|| anomaly::replacement(raw)).flatten()
    {
        Some((reason.to_owned(), replacement))
    } else if is_separator(trimmed) {
        Some((SEPARATOR_REASON.to_owned(), String::new()))
    } else if let Some(reason) = rules::whole(trimmed) {
        Some((reason.to_owned(), String::new()))
    } else if !counts.is_empty()
        && rules::repeat_threshold(trimmed)
            .is_some_and(|required| counts.get(trimmed).is_some_and(|&n| n >= required))
    {
        Some(("同书重复水印".to_owned(), String::new()))
    } else if let Some((reason, replacement)) = inline::replacement(raw) {
        Some((reason.to_owned(), replacement))
    } else if let Some((reason, replacement)) = tail::replacement(raw, tail_counts) {
        Some((reason.to_owned(), replacement))
    } else {
        None
    }
}

/// Return a new string with only explicitly accepted edits. Every other byte,
/// including indentation, blank lines and CR/LF/CRLF endings, is copied as-is.
/// Duplicate edits and multi-line replacements are ignored.
#[must_use]
pub fn apply<S: std::hash::BuildHasher>(
    text: &str,
    suggestions: &[Suggestion],
    accepted: &HashSet<usize, S>,
) -> String {
    apply_edits(text, suggestions, accepted, false)
}

pub(crate) fn apply_edits<S: std::hash::BuildHasher>(
    text: &str,
    suggestions: &[Suggestion],
    accepted: &HashSet<usize, S>,
    multiline: bool,
) -> String {
    let mut edits = HashMap::new();
    for edit in suggestions {
        if accepted.contains(&edit.line) {
            let valid = multiline || !edit.replacement.contains(['\r', '\n']);
            let replacement = valid.then_some(edit.replacement.as_str());
            edits
                .entry(edit.line)
                .and_modify(|entry| *entry = None)
                .or_insert(replacement);
        }
    }
    if edits.is_empty() {
        return text.to_owned();
    }
    let mut result = String::with_capacity(text.len());
    let (mut offset, mut copied) = (0, 0);
    for (index, raw) in logical_lines(text).enumerate() {
        let end = offset + raw.len();
        let after = end
            + if text[end..].starts_with("\r\n") {
                2
            } else {
                usize::from(end < text.len())
            };
        if let Some(Some(replacement)) = edits.get(&(index + 1)) {
            result.push_str(&text[copied..offset]);
            result.push_str(replacement);
            copied = if replacement.is_empty() { after } else { end };
        }
        offset = after;
    }
    result.push_str(&text[copied..]);
    result
}
