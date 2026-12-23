use super::{BookStructure, Suggestion, cleanup, logical_lines};
use std::collections::BTreeMap;

#[derive(Debug, Eq, PartialEq)]
pub enum Revision {
    Replace(usize, String),
    JoinNext(usize),
    RenameHeading(usize, String),
}

pub(super) fn preview(
    text: &str,
    book: &BookStructure,
    allow: &[String],
    line: usize,
) -> Result<crate::api::BodyLine, String> {
    let mut lines = logical_lines(text);
    let raw = lines
        .nth(line.checked_sub(1).ok_or("行号从 1 开始。")?)
        .ok_or("行号超出书稿范围。")?;
    let protected = cleanup::headings(book);
    check(&protected, allow, line, raw)?;
    let next = lines
        .next()
        .filter(|next| check(&protected, allow, line + 1, next).is_ok())
        .map(str::to_owned);
    Ok(crate::api::BodyLine {
        original: raw.to_owned(),
        next,
    })
}

fn check(
    protected: &std::collections::HashSet<usize>,
    allow: &[String],
    line: usize,
    raw: &str,
) -> Result<(), String> {
    if protected.contains(&line)
        || cleanup::allowlisted(raw, allow)
        || raw.contains('\0')
        || raw.len() > cleanup::MAX_REVIEW_LINE_BYTES
        || crate::book_context::is_separator(raw.trim())
        || raw.trim().is_empty()
    {
        return Err("无法编辑标题、空行、分隔线、受保护或超限的行。".into());
    }
    Ok(())
}

pub(super) fn plan(
    text: &str,
    book: &BookStructure,
    allow: &[String],
    edits: &[Revision],
    multiline: bool,
) -> Result<Vec<Suggestion>, String> {
    let mut requested = BTreeMap::new();
    if edits.is_empty() {
        return Ok(Vec::new());
    }
    for edit in edits {
        let line = match edit {
            Revision::Replace(n, _) | Revision::JoinNext(n) | Revision::RenameHeading(n, _) => *n,
        };
        if line == 0 || line > book.total_lines || requested.insert(line, edit).is_some() {
            return Err("修订行号越界或重复。".into());
        }
    }
    let protected = cleanup::headings(book);
    let mut changes = Vec::new();
    let mut lines = logical_lines(text).enumerate().peekable();
    while let Some((i, raw)) = lines.next() {
        let line = i + 1;
        let Some(edit) = requested.get(&line) else {
            continue;
        };
        if let Revision::RenameHeading(_, value) = edit {
            if !protected.contains(&line)
                || cleanup::allowlisted(raw, allow)
                || allow.contains(&cleanup::encode_custom_allow_line(raw.trim()))
            {
                return Err("标题修订只能作用于未加入白名单的卷章标题。".into());
            }
            if value.trim().is_empty()
                || value.contains(['\r', '\n', '\0'])
                || crate::book_context::is_separator(value.trim())
                || crate::chapter_candidate::matches_ad_chapter_title(value.trim())
                || value.len() > cleanup::MAX_REVIEW_LINE_BYTES
            {
                return Err("新标题必须是非空、单行且不含广告标题或分隔线。".into());
            }
            let replacement = rename(raw, value.trim(), book, line)?;
            changes.push(Suggestion {
                line,
                reason: "标题修订".into(),
                replacement,
            });
            continue;
        }
        check(&protected, allow, line, raw)?;
        let replacement = match edit {
            Revision::Replace(_, value) => value.clone(),
            Revision::JoinNext(_) => {
                let (_, next) = lines.peek().ok_or("末行无法接句。")?;
                check(&protected, allow, line + 1, next)?;
                if requested.contains_key(&(line + 1)) {
                    return Err("接句与其他修订重叠。".into());
                }
                // Keep the second line's terminator, including an unterminated EOF.
                changes.push(Suggestion {
                    line,
                    reason: "接句".into(),
                    replacement: String::new(),
                });
                changes.push(Suggestion {
                    line: line + 1,
                    reason: "接句".into(),
                    replacement: format!("{raw}{next}"),
                });
                continue;
            }
            Revision::RenameHeading(_, _) => unreachable!(),
        };
        if !multiline && (replacement.is_empty() || replacement.contains('\n')) {
            return Err("请提供非空、单行正文。".into());
        }
        if replacement.contains(['\r', '\0'])
            || replacement.ends_with('\n')
            || replacement
                .lines()
                .map(str::trim)
                .any(crate::book_context::is_separator)
            || replacement
                .lines()
                .map(str::trim)
                .any(crate::chapter_candidate::matches_ad_chapter_title)
            || replacement.len() > 256 * 1024
            || replacement.lines().count() > 64
            || replacement
                .lines()
                .any(|line| line.trim().is_empty() || line.len() > cleanup::MAX_REVIEW_LINE_BYTES)
        {
            return Err("修订最多 64 行、总计不超过 256 KiB，且每行须为非空正文。".into());
        }
        changes.push(Suggestion {
            line,
            reason: "手动修订".into(),
            replacement,
        });
    }
    Ok(changes)
}

fn rename(raw: &str, value: &str, book: &BookStructure, line: usize) -> Result<String, String> {
    use crate::chapter_candidate::{RecognitionMode, recognize};
    let volume = book.volumes.iter().any(|v| {
        v.start_line == line
            && !v.name.is_empty()
            && !v.chapters.iter().any(|c| c.source.start_line == line)
    });
    let candidate = if volume {
        if crate::volume::volume_heading(value, RecognitionMode::Strict).is_none() {
            return Err("修订卷名时请提供完整卷标题。".into());
        }
        value.to_owned()
    } else if recognize(value, RecognitionMode::Loose).is_some() {
        value.to_owned()
    } else {
        let original =
            recognize(raw, RecognitionMode::Loose).ok_or("请提供含原章号的完整章标题。")?;
        let prefix = raw
            .trim()
            .strip_suffix(&original.title)
            .ok_or("请提供含原章号的完整章标题。")?;
        format!("{} {value}", prefix.trim_end())
    };
    if candidate.len() > cleanup::MAX_REVIEW_LINE_BYTES
        || crate::structure::is_heading_ad(&candidate)
    {
        return Err("新标题过长或包含推广内容。".into());
    }
    Ok(candidate)
}
