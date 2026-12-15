//! Validate the actual parsed outline, including where each heading came from.
//! A separator can enable a later jump or a restart despite intervening blanks.
use std::collections::HashSet;

use crate::cleanup::{self, Suggestion};
use crate::structure::{BookStructure, parse_book};

/// The edit plan is sorted by original line. A replacement keeps its terminator
/// and one logical line. Only accepted whole-line deletions shift a heading.
pub(super) fn preserved(
    before: &BookStructure,
    after: &BookStructure,
    changes: &[Suggestion],
    selected: &HashSet<usize>,
) -> bool {
    let removed: Vec<_> = changes
        .iter()
        .filter(|edit| edit.replacement.is_empty() && selected.contains(&edit.line))
        .map(|edit| edit.line)
        .collect();
    let project = |line| line - removed.partition_point(|&n| n < line);
    before.volumes.len() == after.volumes.len()
        && before.volumes.iter().zip(&after.volumes).all(|(a, b)| {
            project(a.start_line) == b.start_line
                && a.name == b.name
                && a.chapters.len() == b.chapters.len()
                && a.chapters.iter().zip(&b.chapters).all(|(left, right)| {
                    project(left.source.start_line) == right.source.start_line
                        && left.title == right.title
                        && left.number == right.number
                })
        })
}

fn keeps_outline(text: &str, book: &BookStructure, changes: &[Suggestion]) -> bool {
    let all = changes.iter().map(|c| c.line).collect();
    let revised = cleanup::apply(text, changes, &all);
    preserved(book, &parse_book(&revised), changes, &all)
}

/// When removing all separators would change the structure, withhold runs
/// immediately preceding an accepted heading, even across blank lines.
/// Only mark the runs in affected books. Normal scene breaks stay reviewable.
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
            protected.extend(pending.drain(..));
        } else {
            pending.clear();
        }
    }
    protected
}

/// A second whole-book check handles rules that depend on more distant context.
/// Every final selection, including custom edits, is checked again at export.
pub(super) fn plan(text: &str, book: &BookStructure, allow: &[String]) -> Vec<Suggestion> {
    let mut changes = cleanup::suggest(text, book, allow);
    if changes.iter().any(Suggestion::is_separator) && !keeps_outline(text, book, &changes) {
        let protected = anchor_separators(text, book);
        changes.retain(|edit| !protected.contains(&edit.line));
        if changes.iter().any(Suggestion::is_separator) && !keeps_outline(text, book, &changes) {
            changes.retain(|edit| !edit.is_separator());
        }
    }
    changes
}
