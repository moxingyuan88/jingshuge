//! 原书目录树映射出的卷章结构：导入、复核、预览、切分与导出共用同一套边界。
//! 目录边界按原始行号记录；修订只平移行号，不靠正则重新猜标题。

use std::collections::{HashMap, HashSet};

use crate::chapter_candidate::{RecognitionMode, recognize};
use crate::cleanup::Suggestion;
use crate::structure::{BookStructure, Chapter, Decisions, SourceSpan, Volume};
use crate::txt_inspection::logical_lines;
use crate::workflow::outline_guard::{shifted, shifts};

#[derive(Clone, Debug)]
pub(crate) struct TocNode {
    pub label: String,
    pub line: usize,
    pub children: Vec<TocNode>,
}

#[derive(Clone, Debug)]
pub(crate) struct OutlineChapter {
    pub title: String,
    pub number: Option<u32>,
    pub line: usize,
}

#[derive(Clone, Debug)]
pub(crate) struct OutlineVolume {
    pub name: String,
    pub chapters: Vec<OutlineChapter>,
}

#[derive(Clone, Debug)]
pub(crate) struct SourceOutline {
    pub volumes: Vec<OutlineVolume>,
    pub toc: Vec<TocNode>,
}

#[derive(Clone, Debug)]
pub(crate) struct NavItem {
    pub label: String,
    pub line: usize,
    pub children: Vec<NavItem>,
}

fn fill_units(text: &str, book: &mut BookStructure) {
    for volume in &mut book.volumes {
        for chapter in &mut volume.chapters {
            chapter.body_units = text
                .get(chapter.source.start_byte..chapter.source.end_byte_exclusive)
                .map_or(0, |slice| slice.encode_utf16().count());
        }
    }
}

fn base_structure(text: &str, volumes: Vec<Volume>) -> BookStructure {
    let total_lines = logical_lines(text).count();
    let chapter_count = volumes.iter().map(|v| v.chapters.len()).sum();
    BookStructure {
        total_lines,
        decoded_utf8_bytes: text.len(),
        nul_character_count: crate::ebook::nul_character_count(text),
        strict_count: chapter_count,
        segment_loose: false,
        loose: false,
        decisions: Decisions::default(),
        volumes,
    }
}

fn chapter(title: String, number: Option<u32>, start_line: usize) -> Chapter {
    Chapter {
        title,
        number,
        context_rule: None,
        source: SourceSpan {
            start_line,
            end_line_exclusive: start_line,
            start_byte: 0,
            end_byte_exclusive: 0,
        },
        body_units: 0,
    }
}

/// 由导入时记录的目录边界构造 `BookStructure`。各章起始行在导入时已去重递增。
pub(crate) fn from_outline(text: &str, outline: &SourceOutline) -> BookStructure {
    let total_lines = logical_lines(text).count();
    let mut volumes: Vec<Volume> = Vec::new();
    let mut last_line = 0;
    for item in &outline.volumes {
        let mut chapters = Vec::new();
        for entry in &item.chapters {
            if entry.line == 0 || entry.line > total_lines || entry.line <= last_line {
                continue;
            }
            last_line = entry.line;
            chapters.push(chapter(entry.title.clone(), entry.number, entry.line));
        }
        if chapters.is_empty() {
            continue;
        }
        let start_line = chapters[0].source.start_line;
        volumes.push(Volume {
            name: item.name.clone(),
            start_line,
            lead: SourceSpan::default(),
            chapters,
        });
    }
    let mut book = base_structure(text, volumes);
    book.set_spans(text);
    fill_units(text, &mut book);
    book
}

/// 修订后按原目录行号平移重建目录，并把人工切分插入的可识别标题行补为新章。
pub(crate) fn after_edits(
    revised: &str,
    before: &BookStructure,
    changes: &[Suggestion],
    selected: &HashSet<usize>,
    inserted: &HashSet<usize>,
) -> BookStructure {
    let shift_list = shifts(changes, selected);
    let renamed: HashSet<usize> = changes
        .iter()
        .filter(|c| c.reason == "标题修订" && selected.contains(&c.line))
        .map(|c| c.line)
        .collect();
    let lines: Vec<&str> = logical_lines(revised).collect();
    let total = lines.len();

    let mut volumes = Vec::with_capacity(before.volumes.len());
    let mut existing = HashSet::new();
    for v in &before.volumes {
        let chapters: Vec<Chapter> = v
            .chapters
            .iter()
            .map(|c| {
                let mapped = shifted(&shift_list, c.source.start_line).min(total.max(1));
                existing.insert(mapped);
                let mut title = c.title.clone();
                if renamed.contains(&c.source.start_line)
                    && let Some(raw) = mapped.checked_sub(1).and_then(|i| lines.get(i))
                {
                    let trimmed = raw.trim();
                    if !trimmed.is_empty() {
                        title = recognize(trimmed, RecognitionMode::Loose)
                            .map_or_else(|| trimmed.to_owned(), |c| c.title);
                    }
                }
                chapter(title, c.number, mapped)
            })
            .collect();
        volumes.push(Volume {
            name: v.name.clone(),
            start_line: shifted(&shift_list, v.start_line),
            lead: SourceSpan::default(),
            chapters,
        });
    }

    let mut extras: Vec<usize> = inserted.iter().copied().collect();
    extras.sort_unstable();
    for line in extras {
        if line == 0 || line > total || existing.contains(&line) {
            continue;
        }
        let raw = lines[line - 1];
        if raw.contains('\0') {
            continue;
        }
        let Some(cand) = recognize(raw.trim(), RecognitionMode::Loose) else {
            continue;
        };
        // 只把落在原章节正文内部的新切分标题补为章，避免改变卷首 lead 与 start_line 契约。
        let target = volumes.iter().enumerate().rposition(|(_, v)| {
            v.chapters
                .first()
                .is_some_and(|first| first.source.start_line <= line)
        });
        if let Some(vi) = target {
            existing.insert(line);
            volumes[vi]
                .chapters
                .push(chapter(cand.title, cand.number, line));
            volumes[vi]
                .chapters
                .sort_unstable_by_key(|c| c.source.start_line);
        }
    }

    let mut book = base_structure(revised, volumes);
    book.set_spans(revised);
    fill_units(revised, &mut book);
    book
}

/// 原始行号经修订后的当前行号（已删除行落到其后一行）。
pub(crate) fn mapped_line(original: usize, shift_list: &[(usize, usize, usize)]) -> usize {
    shifted(shift_list, original)
}

fn span_for_line(spans: &[(usize, usize)], target: usize) -> Option<&(usize, usize)> {
    spans
        .iter()
        .find(|s| s.0 <= target && target < s.1.max(s.0 + 1))
        .or_else(|| spans.iter().rev().find(|s| s.0 <= target))
        .or_else(|| spans.first())
}

fn anchor_line(target: usize, spans: &[(usize, usize)], lines: &[&str]) -> usize {
    if lines.is_empty() {
        return 1;
    }
    let total = lines.len();
    let clamped = target.clamp(1, total);
    let Some(span) = span_for_line(spans, clamped) else {
        return clamped;
    };
    let lo = span.0.max(1).min(total);
    let hi = (span.1.saturating_sub(1)).min(total).max(lo);
    for (index, raw) in lines.iter().enumerate().take(hi).skip(lo - 1) {
        if !raw.trim().is_empty() {
            return index + 1;
        }
    }
    for index in (lo - 1..hi).rev() {
        if !lines[index].trim().is_empty() {
            return index + 1;
        }
    }
    lo
}

/// 将多级目录节点映射到修订后正文中的可锚定行。超深节点提升到最深层级，避免目录过深。
pub(crate) fn resolve_nav(
    toc: &[TocNode],
    text: &str,
    book: &BookStructure,
    shift_list: &[(usize, usize, usize)],
) -> Vec<NavItem> {
    const MAX_NAV_DEPTH: usize = 12;
    fn convert(
        nodes: &[TocNode],
        depth: usize,
        lines: &[&str],
        spans: &[(usize, usize)],
        shift_list: &[(usize, usize, usize)],
    ) -> Vec<NavItem> {
        let mut out = Vec::new();
        for node in nodes {
            let line = anchor_line(mapped_line(node.line, shift_list), spans, lines);
            let children = convert(&node.children, depth + 1, lines, spans, shift_list);
            if depth >= MAX_NAV_DEPTH {
                out.push(NavItem {
                    label: node.label.clone(),
                    line,
                    children: Vec::new(),
                });
                out.extend(children);
            } else {
                out.push(NavItem {
                    label: node.label.clone(),
                    line,
                    children,
                });
            }
        }
        out
    }

    let lines: Vec<&str> = logical_lines(text).collect();
    let mut spans: Vec<(usize, usize)> = Vec::new();
    for volume in &book.volumes {
        if volume.lead.end_line_exclusive > volume.lead.start_line {
            spans.push((volume.lead.start_line, volume.lead.end_line_exclusive));
        }
        for c in &volume.chapters {
            spans.push((c.source.start_line, c.source.end_line_exclusive));
        }
    }
    spans.sort_unstable_by_key(|s| s.0);
    convert(toc, 1, &lines, &spans, shift_list)
}

/// Reflect explicit manual heading renames in the mapped navigation tree
/// without changing the original navigation topology or other labels.
pub(crate) fn apply_nav_renames(items: &mut [NavItem], renamed: &HashMap<usize, String>) {
    for item in items {
        if let Some(label) = renamed.get(&item.line) {
            label.clone_into(&mut item.label);
        }
        apply_nav_renames(&mut item.children, renamed);
    }
}
