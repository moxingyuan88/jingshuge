//! Validate the actual parsed outline, including where each heading came from.
//! A separator can enable a later jump or a restart despite intervening blanks.
use std::collections::HashSet;

use crate::cleanup::{self, Suggestion};
use crate::structure::{BookStructure, parse_book};

/// Index cumulative shifts once so each heading only needs a binary search.
pub(super) fn preserved(
    before: &BookStructure,
    after: &BookStructure,
    changes: &[Suggestion],
    selected: &HashSet<usize>,
) -> bool {
    let mut shifts = Vec::new();
    let (mut removed, mut added) = (0, 0);
    for edit in changes.iter().filter(|e| selected.contains(&e.line)) {
        if edit.replacement.is_empty() {
            removed += 1;
        } else {
            added += edit.replacement.matches('\n').count();
        }
        shifts.push((edit.line, removed, added));
    }
    before.volumes.len() == after.volumes.len()
        && before.volumes.iter().zip(&after.volumes).all(|(a, b)| {
            a.name == b.name
                && a.chapters.len() == b.chapters.len()
                && a.chapters
                    .iter()
                    .zip(&b.chapters)
                    .all(|(left, right)| left.title == right.title && left.number == right.number)
        })
        && before.volumes.iter().zip(&after.volumes).all(|(a, b)| {
            let shift = |line: usize| {
                let n = shifts.partition_point(|s| s.0 < line);
                shifts[..n].last().map_or(line, |s| line - s.1 + s.2)
            };
            shift(a.start_line) == b.start_line
                && a.chapters
                    .iter()
                    .zip(&b.chapters)
                    .all(|(left, right)| shift(left.source.start_line) == right.source.start_line)
        })
}

pub(crate) fn shifts(
    changes: &[Suggestion],
    selected: &HashSet<usize>,
) -> Vec<(usize, usize, usize)> {
    let mut shifts = Vec::new();
    let (mut removed, mut added) = (0, 0);
    for edit in changes.iter().filter(|e| selected.contains(&e.line)) {
        if edit.replacement.is_empty() {
            removed += 1;
        } else {
            added += edit.replacement.matches('\n').count();
        }
        shifts.push((edit.line, removed, added));
    }
    shifts
}

pub(crate) fn shifted(shifts: &[(usize, usize, usize)], line: usize) -> usize {
    let n = shifts.partition_point(|s| s.0 < line);
    shifts[..n].last().map_or(line, |s| line - s.1 + s.2)
}

/// Output line numbers newly created by selected manual edits that insert lines.
/// Only selected manual revisions are considered; cleanup suggestions alone can
/// never create chapters through this path.
pub(super) fn inserted_line_starts(
    changes: &[Suggestion],
    selected: &HashSet<usize>,
    manual_lines: &HashSet<usize>,
) -> HashSet<usize> {
    let mut inserted = HashSet::new();
    let (mut removed, mut added) = (0, 0);
    for edit in changes.iter().filter(|e| selected.contains(&e.line)) {
        if edit.replacement.is_empty() {
            removed += 1;
            continue;
        }
        let extra = edit.replacement.matches('\n').count();
        if manual_lines.contains(&edit.line) && extra > 0 {
            let start = edit.line - removed + added;
            for offset in 0..=extra {
                inserted.insert(start + offset);
            }
        }
        added += extra;
    }
    inserted
}

/// Map each original chapter (flattened) to its chapter in the revised book.
///
/// Extra chapters are allowed only when their start line is one of the lines
/// inserted by a selected manual revision. Original volume names, volume order,
/// chapter titles, chapter numbers and shifted chapter starts must all remain.
pub(super) fn map_outline(
    before: &BookStructure,
    after: &BookStructure,
    changes: &[Suggestion],
    selected: &HashSet<usize>,
    allowed_extra_starts: &HashSet<usize>,
) -> Option<Vec<usize>> {
    let shifts = shifts(changes, selected);
    if before.volumes.len() != after.volumes.len() {
        return None;
    }
    let renamed: HashSet<_> = changes
        .iter()
        .filter(|c| c.reason == "标题修订" && selected.contains(&c.line))
        .map(|c| c.line)
        .collect();
    let mut mapping = Vec::new();
    let mut after_base = 0;
    for (left, right) in before.volumes.iter().zip(&after.volumes) {
        if (left.name != right.name
            && (right.name.is_empty() || !renamed.contains(&left.start_line)))
            || shifted(&shifts, left.start_line) != right.start_line
        {
            return None;
        }
        let mut at = 0;
        for chapter in &left.chapters {
            let wanted = shifted(&shifts, chapter.source.start_line);
            let mut matched = false;
            while at < right.chapters.len() {
                let candidate = &right.chapters[at];
                if (candidate.title == chapter.title
                    || renamed.contains(&chapter.source.start_line))
                    && candidate.number == chapter.number
                    && candidate.source.start_line == wanted
                {
                    mapping.push(after_base + at);
                    at += 1;
                    matched = true;
                    break;
                }
                if allowed_extra_starts.contains(&candidate.source.start_line) {
                    at += 1;
                    continue;
                }
                return None;
            }
            if !matched {
                return None;
            }
        }
        while at < right.chapters.len() {
            if !allowed_extra_starts.contains(&right.chapters[at].source.start_line) {
                return None;
            }
            at += 1;
        }
        after_base += right.chapters.len();
    }
    Some(mapping)
}

fn keeps_outline(
    text: &str,
    book: &BookStructure,
    changes: &[Suggestion],
    toc_locked: bool,
) -> bool {
    let all = changes.iter().map(|c| c.line).collect();
    let revised = cleanup::apply(text, changes, &all);
    if toc_locked {
        let after =
            crate::source_outline::after_edits(&revised, book, changes, &all, &HashSet::new());
        return preserved(book, &after, changes, &all);
    }
    preserved(book, &parse_book(&revised), changes, &all)
}

/// When removing all separators would change the structure, withhold the last
/// separator immediately preceding an accepted heading, even across blank
/// lines. The parser only needs one separator to set its "separated" context;
/// earlier members of the same run are redundant and stay reviewable. Normal
/// scene breaks also stay reviewable.
fn anchor_separators(text: &str, book: &BookStructure) -> HashSet<usize> {
    let mut anchors = HashSet::new();
    for volume in &book.volumes {
        anchors.insert(volume.start_line);
        anchors.extend(volume.chapters.iter().map(|c| c.source.start_line));
    }
    let mut protected = HashSet::new();
    let mut pending = Vec::new();
    for (i, raw) in crate::txt_inspection::logical_lines(text).enumerate() {
        let line = raw.trim();
        if line.is_empty() {
            continue;
        }
        if crate::book_context::is_separator(line) {
            pending.push(i + 1);
        } else if anchors.contains(&(i + 1)) {
            if let Some(last) = pending.last().copied() {
                protected.insert(last);
            }
            pending.clear();
        } else {
            pending.clear();
        }
    }
    protected
}

/// A second whole-book check handles rules that depend on more distant context.
/// Every final selection, including custom edits, is checked again at export.
pub(super) fn plan(text: &str, book: &BookStructure, allow: &[String]) -> Vec<Suggestion> {
    plan_for_source(text, book, allow, false)
}

pub(crate) fn plan_for_source(
    text: &str,
    book: &BookStructure,
    allow: &[String],
    toc_locked: bool,
) -> Vec<Suggestion> {
    let mut changes = cleanup::suggest(text, book, allow);
    if changes.iter().any(Suggestion::is_separator)
        && !keeps_outline(text, book, &changes, toc_locked)
    {
        let protected = anchor_separators(text, book);
        changes.retain(|edit| !protected.contains(&edit.line));
        if changes.iter().any(Suggestion::is_separator)
            && !keeps_outline(text, book, &changes, toc_locked)
        {
            changes.retain(|edit| !edit.is_separator());
        }
    }
    if !keeps_outline(text, book, &changes, toc_locked) {
        // Non-separator edits (for example removing an ad line that exposed a
        // loose heading) can also change the outline. Try to isolate a single
        // culprit first; if several edits interact, fall back to withholding
        // every non-separator edit and then separators until the outline stays.
        let mut fixed = false;
        let candidates: Vec<usize> = changes
            .iter()
            .filter(|edit| !edit.is_separator())
            .map(|edit| edit.line)
            .collect();
        for line in candidates {
            let candidate: Vec<_> = changes
                .iter()
                .filter(|edit| edit.line != line)
                .cloned()
                .collect();
            if keeps_outline(text, book, &candidate, toc_locked) {
                changes = candidate;
                fixed = true;
                break;
            }
        }
        if !fixed {
            changes.retain(Suggestion::is_separator);
            if !keeps_outline(text, book, &changes, toc_locked) {
                changes.clear();
            }
        }
    }
    changes
}
