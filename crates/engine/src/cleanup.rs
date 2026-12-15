//! Reviewable TXT cleanup. No disk access and no implicit acceptance.
//!
//! Plan and apply against the same decoded snapshot. Line numbers refer to the
//! source, so declining an earlier suggestion never shifts later decisions.

use std::collections::{HashMap, HashSet};

use serde::Serialize;

use crate::book_context::is_separator;
use crate::structure::BookStructure;
use crate::txt_inspection::logical_lines;

mod inline;
mod lexicon;
mod rules;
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

/// Propose at most one edit per source line, in ascending order. A nonblank
/// allow-list entry protects any raw line containing that literal substring.
/// Pass the same source snapshot that was used to produce `book`.
#[must_use]
pub fn suggest(text: &str, book: &BookStructure, allowlist: &[String]) -> Vec<Suggestion> {
    if text.len() != book.decoded_utf8_bytes {
        return Vec::new();
    }
    let protected = headings(book);
    // Only count short, structurally plausible watermark fragments. Repeated
    // ordinary prose must never become deletion evidence by frequency alone.
    let mut counts = HashMap::<&str, u8>::new();
    let mut total = 0;
    for raw in logical_lines(text) {
        total += 1;
        if raw.len() > MAX_REVIEW_LINE_BYTES {
            continue;
        }
        let line = raw.trim();
        if rules::repeat_threshold(line).is_some()
            && !protected.contains(&total)
            && !allowlisted(raw, allowlist)
        {
            let count = counts.entry(line).or_default();
            *count = (*count + 1).min(3);
        }
    }
    if total != book.total_lines {
        return Vec::new();
    }

    let mut plan = Vec::new();
    for (index, raw) in logical_lines(text).enumerate() {
        let line = index + 1;
        if raw.len() > MAX_REVIEW_LINE_BYTES {
            continue;
        }
        let trimmed = raw.trim();
        if trimmed.is_empty() || protected.contains(&line) || raw.contains('\0') {
            continue;
        }
        let (reason, replacement) = if is_separator(trimmed) {
            (SEPARATOR_REASON, String::new())
        } else if let Some(reason) = rules::whole(trimmed) {
            (reason, String::new())
        } else if !counts.is_empty()
            && rules::repeat_threshold(trimmed)
                .is_some_and(|required| counts.get(trimmed).is_some_and(|&n| n >= required))
        {
            ("同书重复水印", String::new())
        } else if let Some(edit) = inline::replacement(raw) {
            edit
        } else {
            continue;
        };
        if !allowlisted(raw, allowlist) {
            plan.push(Suggestion {
                line,
                reason: reason.to_owned(),
                replacement,
            });
        }
    }
    plan
}

/// Return a new string with only explicitly accepted edits. Every other byte,
/// including indentation, blank lines and CR/LF/CRLF endings, is copied as-is.
/// Duplicate edits for one line or replacements that inject lines are ignored.
#[must_use]
pub fn apply<S: std::hash::BuildHasher>(
    text: &str,
    suggestions: &[Suggestion],
    accepted: &HashSet<usize, S>,
) -> String {
    let mut edits = HashMap::new();
    for edit in suggestions {
        if accepted.contains(&edit.line) {
            let replacement =
                (!edit.replacement.contains(['\r', '\n'])).then_some(edit.replacement.as_str());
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
