//! Batch manual-split planning for oversized chapters.
//!
//! The plan uses per-line body weights (scaled to the engine's `body_units`),
//! prefers natural volume/part/chapter/section boundaries, groups natural
//! sections with the minimum number of balanced cuts, and falls back to
//! paragraph boundaries inside overlong natural sections. Internal bracket,
//! list and interpunct subsection markers are deliberately *not* treated as
//! default cut points.
use std::collections::HashSet;
use std::path::Path;
use std::sync::LazyLock;

use regex::Regex;

use crate::api::{EngineError, SplitCut, SplitPlan};
use crate::book_context::is_separator;
use crate::chapter_candidate::utf16_len;
use crate::cleanup;
use crate::structure::{BookStructure, Chapter, OVERSIZED_BODY_UNITS, is_heading_ad};
use crate::txt_inspection::logical_lines;

use super::{Revision, checked, manual, outline_guard, with_document};

const TARGET_UNITS: usize = 20_000;
/// Keep one inserted heading's worth of headroom so actual parsed segments
/// stay at or below the advertised 20,000-unit threshold.
const CAP_UNITS: usize = TARGET_UNITS - 64;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Kind {
    Volume,
    Chapter,
    Section,
    Exercise,
    Special,
    Book,
}

static VOLUME_LINE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^(?:第\s*[0-9０-９一二三四五六七八九十百千零〇两廿卅卌]{1,9}\s*[卷部篇集册]|卷\s*[0-9０-９一二三四五六七八九十百千零〇两廿卅卌]{1,9})",
    )
    .expect("valid volume line expression")
});
static BRACKET_VOLUME: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^【\s*卷\s*[0-9０-９一二三四五六七八九十百千零〇两廿卅卌]{1,9}[^】]*】")
        .expect("valid bracketed volume expression")
});
static VOLUME_SUFFIX: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"[傳传]\s*第\s*[0-9０-９一二三四五六七八九十百千零〇两廿卅卌]{1,9}")
        .expect("valid volume suffix expression")
});
static BOOK_LINE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^《[^》]{2,30}》$").expect("valid book line expression"));
static CIXI_ORDINAL: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^[^\s，。！？；：、]{1,12}第[一二三四五六七八九十0-9]{1,3}$")
        .expect("valid cixi ordinal expression")
});
static CHAPTER_LINE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^第\s*[0-9０-９一二三四五六七八九十百千零〇两廿卅卌]{1,9}\s*[章回话]")
        .expect("valid chapter line expression")
});
static PREFIX_CHAPTER: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^.{1,24}[篇卷部]\s*第\s*[0-9０-９一二三四五六七八九十百千零〇两廿卅卌]{1,9}\s*[章回节话幕]")
        .expect("valid prefixed chapter expression")
});
static SECTION_LINE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^(?:第\s*[0-9０-９一二三四五六七八九十百千零〇两廿卅卌]{1,9}\s*[节幕场]|(?:Section|SECTION)\s*[0-9A-Za-z一二三四五六七八九十]*)",
    )
    .expect("valid section line expression")
});
static EXERCISE_LINE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^(?:Exercise|EXERCISE|Part|PART|练习|練習|習題)\s*[0-9A-Za-z一二三四五六七八九十]*",
    )
    .expect("valid exercise line expression")
});
static SPECIAL_LINE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^(?:特别篇|外传|番外[0-9一二三四五六七八九十]*|附录[0-9一二三四五六七八九十]*|完本感言|作者的话|内容简介|收官章[0-9一二三四五六七八九十]{0,2}|最终章|终章|大结局|序章|序幕|序言|自序|代序|译者序|编者序|引子|前言|后记|尾声|卷首诗|跋|序)(?:\s|:|：|$)",
    )
    .expect("valid special line expression")
});
static LIST_LINE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:[0-9]{1,3}[.、．)]|[一二三四五六七八九十]{1,3}[、.．)]|[A-Za-z][.)、])")
        .expect("valid list expression")
});
static FINALE_TITLE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"(?:大结局|终章|最终章|尾声|完本|合定|合集|合订|全集|附录|后记)")
        .expect("valid finale title expression")
});
static FRONT_TITLE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:序章|自序|代序|序言|序幕|序|跋|引言|前言|后记|附录)")
        .expect("valid front title expression")
});
static SPECIAL_HEADING_PREFIX: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^(?:楔\s*子|序\s*章|序\s*幕|序\s*言|引\s*子|前\s*言|自\s*序|代\s*序|译者序|编者序|后\s*记|尾\s*声|终\s*章|最\s*终\s*章|收\s*官\s*章[一二三四五六七八九十0-9]{0,2}|大\s*结\s*局|卷首诗|番外[一二三四五六七八九十0-9]*|附录[一二三四五六七八九十0-9]*|完本感言|作者的话|内容简介|跋|序)",
    )
    .expect("valid special heading prefix expression")
});

fn natural_kind(trimmed: &str) -> Option<Kind> {
    if trimmed.starts_with('【') {
        return BRACKET_VOLUME.is_match(trimmed).then_some(Kind::Volume);
    }
    if trimmed.starts_with(['〔', '[', '（', '(']) || LIST_LINE.is_match(trimmed) {
        return None;
    }
    if BOOK_LINE.is_match(trimmed) {
        return Some(Kind::Book);
    }
    let short_volume = trimmed.chars().count() <= 30
        && !trimmed.contains(['，', '。', '；', '！', '？', '、', '“', '”']);
    if (VOLUME_LINE.is_match(trimmed) && short_volume)
        || (trimmed.chars().count() <= 48 && VOLUME_SUFFIX.is_match(trimmed))
    {
        return Some(Kind::Volume);
    }
    if EXERCISE_LINE.is_match(trimmed) && trimmed.chars().count() <= 40 {
        return Some(Kind::Exercise);
    }
    if SPECIAL_LINE.is_match(trimmed)
        && trimmed.chars().count() <= 30
        && !trimmed.contains(['。', '！', '？', '；'])
    {
        return Some(Kind::Special);
    }
    if (CHAPTER_LINE.is_match(trimmed) || PREFIX_CHAPTER.is_match(trimmed))
        && trimmed.chars().count() <= 60
        && !trimmed.contains(['。', '！', '？', '；'])
    {
        return Some(Kind::Chapter);
    }
    if SECTION_LINE.is_match(trimmed)
        && trimmed.chars().count() <= 30
        && !trimmed.contains(['。', '！', '？', '；'])
    {
        return Some(Kind::Section);
    }
    if trimmed.len() <= 24 && CIXI_ORDINAL.is_match(trimmed) {
        return Some(Kind::Volume);
    }
    None
}

#[derive(Clone, Copy)]
struct Atom {
    start_idx: usize,
    weight: usize,
    natural: bool,
    /// An overlong natural section begins here; the cut must land on this atom
    /// so the section title is never stranded at the end of the previous part.
    hard_start: bool,
}

#[derive(Default)]
struct Metrics {
    blanks: usize,
    nonempty: usize,
    total: usize,
    max_line: usize,
}

struct Analysis<'a> {
    body: Vec<(usize, &'a str)>,
    weights: Vec<usize>,
    natural: Vec<(usize, Kind)>,
    structural_residual: usize,
    mode: &'static str,
    reason: String,
}

fn round_scale(weight: usize, total: usize, target: usize) -> usize {
    if total == 0 {
        return 0;
    }
    let weight = u128::try_from(weight).unwrap_or(u128::MAX);
    let total = u128::try_from(total).unwrap_or(u128::MAX);
    let target = u128::try_from(target).unwrap_or(u128::MAX);
    let value = (weight.saturating_mul(target) + total / 2) / total;
    usize::try_from(value).unwrap_or(usize::MAX)
}

fn body_from_lines<'a>(lines: &[&'a str], chapter: &Chapter) -> Vec<(usize, &'a str)> {
    let start = chapter.source.start_line;
    let end = chapter.source.end_line_exclusive;
    if start >= end || end - 1 > lines.len() {
        return Vec::new();
    }
    lines[start..end - 1]
        .iter()
        .enumerate()
        .map(|(index, raw)| (start + 1 + index, *raw))
        .collect()
}

fn analyse_body<'a>(body: Vec<(usize, &'a str)>, chapter: &Chapter, is_last: bool) -> Analysis<'a> {
    let mut metrics = Metrics::default();
    let mut natural = Vec::new();
    let mut raw_weights = Vec::with_capacity(body.len());
    for (index, (_line, raw)) in body.iter().enumerate() {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            metrics.blanks += 1;
            raw_weights.push(0);
            continue;
        }
        if is_separator(trimmed) || is_heading_ad(trimmed) {
            raw_weights.push(0);
            continue;
        }
        let units = utf16_len(trimmed);
        metrics.nonempty += 1;
        metrics.total += units;
        metrics.max_line = metrics.max_line.max(units);
        raw_weights.push(units);
        if let Some(kind) = natural_kind(trimmed) {
            natural.push((index, kind));
        }
    }
    let weights = if metrics.total == 0 {
        vec![0; body.len()]
    } else {
        raw_weights
            .iter()
            .map(|weight| round_scale(*weight, metrics.total, chapter.body_units))
            .collect()
    };
    let structural: Vec<_> = natural
        .iter()
        .copied()
        .filter(|(_, kind)| *kind != Kind::Special)
        .collect();
    let structural_residual = residual_over(&weights, &structural);
    let structural_count = structural.len();
    let special_count = natural.len().saturating_sub(structural_count);
    let volume_like = structural
        .iter()
        .any(|(_, kind)| matches!(kind, Kind::Volume | Kind::Book));
    let exercise_like = structural.iter().any(|(_, kind)| *kind == Kind::Exercise);
    let avg_line = metrics.total.checked_div(metrics.nonempty).unwrap_or(0);
    let title = chapter.title.trim();
    let finale = FINALE_TITLE.is_match(title);
    let front = FRONT_TITLE.is_match(title);
    let poetry = metrics.blanks == 0 && avg_line > 0 && avg_line < 40;
    let appended = structural_count == 0
        && special_count == 0
        && (1..=2).contains(&metrics.blanks)
        && avg_line > 120
        && metrics.max_line > 600;
    let huge = chapter.body_units > 400_000 && structural_residual > 0;
    let merged_no_nat = structural_count == 0 && special_count == 0 && finale;
    let both = (structural_count > 0 && structural_residual > 0)
        || (structural_count == 0 && is_last && chapter.body_units > 100_000)
        || front
        || poetry
        || (structural_count > 0 && (volume_like || exercise_like));
    let mode = if huge || merged_no_nat || appended {
        "keep"
    } else if both {
        "both"
    } else {
        "suggest"
    };
    let reason = if huge {
        "体量很大，且使用自然标记后仍有多个超过 2 万字的段落；建议确认保留原文，或人工选行分多次切分。"
    } else if merged_no_nat {
        "终章、合定或合集类章节且无内部标题；建议确认保留原文。"
    } else if appended {
        "末章疑似后附独立长段，缺少自然分段；建议确认保留原文。"
    } else if poetry {
        "诗词或短行文本且没有空行，建议确认保留；如确需切分，请只按卷、词牌等自然边界人工选行。"
    } else if mode == "both" && structural_residual > 0 {
        "可切，但自然标题用尽后仍有超长段，需要补切；语义上也建议保留，请复核后决定。"
    } else if mode == "both" {
        "语义或结构上建议保留；如确需切分，已给出自然边界或段落补齐方案，请复核。"
    } else if structural_count > 0 {
        "按自然标题分组，必要时在长段内按段落补齐，给出最少切分方案；请复核切点。"
    } else {
        "未发现自然小节标题，按段落边界给出最少切分方案；请复核切点。"
    };
    Analysis {
        body,
        weights,
        natural,
        structural_residual,
        mode,
        reason: reason.to_owned(),
    }
}

fn analyse_lines<'a>(lines: &[&'a str], chapter: &Chapter, is_last: bool) -> Analysis<'a> {
    analyse_body(body_from_lines(lines, chapter), chapter, is_last)
}

fn residual_over(weights: &[usize], markers: &[(usize, Kind)]) -> usize {
    if markers.is_empty() {
        return 0;
    }
    let mut starts: Vec<usize> = markers.iter().map(|(index, _)| *index).collect();
    starts.sort_unstable();
    starts.dedup();
    let mut residual = 0usize;
    let mut at = 0usize;
    starts.push(weights.len());
    for end in starts {
        if end > weights.len() {
            continue;
        }
        let sum: usize = weights[at..end].iter().sum();
        if sum > TARGET_UNITS {
            residual += 1;
        }
        at = end;
    }
    residual
}

fn is_prose_line(trimmed: &str) -> bool {
    !trimmed.is_empty()
        && !trimmed.contains('\0')
        && !is_separator(trimmed)
        && !is_heading_ad(trimmed)
}

/// Split a line range into physical paragraphs: blank lines, separators and
/// structural ad lines end a paragraph; otherwise contiguous lines stay bound.
fn paragraph_ranges(body: &[(usize, &str)], start: usize, end: usize) -> Vec<(usize, usize)> {
    let mut ranges = Vec::new();
    let mut index = start;
    while index < end {
        if !is_prose_line(body[index].1.trim()) {
            index += 1;
            continue;
        }
        let first = index;
        index += 1;
        while index < end && is_prose_line(body[index].1.trim()) {
            index += 1;
        }
        ranges.push((first, index));
    }
    ranges
}

fn push_range_atoms(
    atoms: &mut Vec<Atom>,
    weights: &[usize],
    (start, end): (usize, usize),
    natural_start: bool,
    hard_start: bool,
    force_lines: bool,
) {
    let weight: usize = weights[start..end].iter().sum();
    if weight <= CAP_UNITS && !force_lines {
        atoms.push(Atom {
            start_idx: start,
            weight,
            natural: natural_start,
            hard_start,
        });
        return;
    }
    let mut first = true;
    for (offset, weight) in weights[start..end].iter().copied().enumerate() {
        atoms.push(Atom {
            start_idx: start + offset,
            weight,
            natural: natural_start && first,
            hard_start: hard_start && first,
        });
        first = false;
    }
}

fn atoms_from_paragraphs(body: &[(usize, &str)], weights: &[usize]) -> Vec<Atom> {
    let mut atoms = Vec::new();
    for range in paragraph_ranges(body, 0, body.len()) {
        push_range_atoms(&mut atoms, weights, range, false, false, false);
    }
    atoms
}

fn atoms_from_natural(
    body: &[(usize, &str)],
    weights: &[usize],
    natural: &[(usize, Kind)],
) -> Vec<Atom> {
    let mut markers: Vec<usize> = natural
        .iter()
        .map(|(index, _)| *index)
        .filter(|index| *index < body.len())
        .collect();
    markers.sort_unstable();
    markers.dedup();
    let mut starts = vec![0usize];
    starts.extend(markers.iter().copied().filter(|index| *index > 0));
    starts.sort_unstable();
    starts.dedup();
    starts.push(body.len());
    let natural_set: HashSet<usize> = markers.into_iter().collect();
    let mut atoms = Vec::new();
    for pair in starts.windows(2) {
        let (start, end) = (pair[0], pair[1]);
        if start >= end || end > body.len() {
            continue;
        }
        let weight: usize = weights[start..end].iter().sum();
        if weight == 0 {
            continue;
        }
        let natural_here = natural_set.contains(&start);
        if weight <= CAP_UNITS {
            atoms.push(Atom {
                start_idx: start,
                weight,
                natural: natural_here,
                hard_start: false,
            });
            continue;
        }
        // An overlong natural section is split at paragraph boundaries; its
        // opening atom starts a new segment so the title stays with the body.
        let ranges = paragraph_ranges(body, start, end);
        let force_split_second = natural_here
            && matches!(ranges.as_slice(), [first, second, ..]
                if weights[first.0..first.1].iter().sum::<usize>()
                    + weights[second.0..second.1].iter().sum::<usize>()
                    > CAP_UNITS);
        for (position, range) in ranges.into_iter().enumerate() {
            let opening = position == 0 && natural_here;
            let force_lines = position == 1 && force_split_second;
            push_range_atoms(&mut atoms, weights, range, opening, opening, force_lines);
        }
    }
    atoms
}

fn build_atoms(
    body: &[(usize, &str)],
    weights: &[usize],
    natural: &[(usize, Kind)],
    use_natural: bool,
) -> Vec<Atom> {
    if use_natural && !natural.is_empty() {
        atoms_from_natural(body, weights, natural)
    } else {
        atoms_from_paragraphs(body, weights)
    }
}

fn greedy_segments(atoms: &[Atom], limit: usize) -> Option<Vec<(usize, usize, usize)>> {
    if atoms.is_empty() || atoms.iter().any(|atom| atom.weight > limit) {
        return None;
    }
    let mut segments = Vec::new();
    let mut start = 0usize;
    let mut weight = 0usize;
    for (index, atom) in atoms.iter().enumerate() {
        if weight > 0 && (atom.hard_start || weight.saturating_add(atom.weight) > limit) {
            segments.push((start, index, weight));
            start = index;
            weight = 0;
        }
        weight = weight.saturating_add(atom.weight);
    }
    segments.push((start, atoms.len(), weight));
    Some(segments)
}

fn balanced_segments(atoms: &[Atom]) -> Option<Vec<(usize, usize, usize)>> {
    let minimal = greedy_segments(atoms, CAP_UNITS)?;
    if minimal.len() <= 1 {
        return Some(minimal);
    }
    let count = minimal.len();
    let max_atom = atoms.iter().map(|atom| atom.weight).max().unwrap_or(0);
    let (mut low, mut high) = (max_atom, CAP_UNITS);
    while low < high {
        let mid = low + (high - low) / 2;
        match greedy_segments(atoms, mid) {
            Some(segments) if segments.len() <= count => high = mid,
            _ => low = mid + 1,
        }
    }
    greedy_segments(atoms, high)
}

fn chinese_ordinal(value: usize) -> String {
    let digits = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"];
    if value < 10 {
        return digits[value].to_owned();
    }
    if value < 20 {
        return format!(
            "十{}",
            if value.is_multiple_of(10) {
                String::new()
            } else {
                digits[value % 10].to_owned()
            }
        );
    }
    if value < 100 {
        return format!(
            "{}{}",
            digits[value / 10],
            if value.is_multiple_of(10) {
                "十".to_owned()
            } else {
                format!("十{}", digits[value % 10])
            }
        );
    }
    value.to_string()
}

fn suffix(ordinal: usize) -> String {
    if ordinal == 1 {
        "（续）".to_owned()
    } else if ordinal <= 99 {
        format!("（续{}）", chinese_ordinal(ordinal))
    } else {
        format!("（续{ordinal}）")
    }
}

fn heading_for(chapter: &Chapter, chapter_index: usize, ordinal: usize) -> String {
    let title: String = chapter.title.trim().chars().take(24).collect();
    let base = if title.is_empty() {
        "续章".to_owned()
    } else {
        title
    };
    let tail = suffix(ordinal);
    if let Some(number) = chapter.number {
        return format!("第{number}章 {base}{tail}");
    }
    if SPECIAL_HEADING_PREFIX.is_match(&base) {
        format!("{base}{tail}")
    } else {
        format!("第{}章 {base}{tail}", chapter_index + 1)
    }
}

fn cut_for(
    body: &[(usize, &str)],
    atoms: &[Atom],
    segments: &[(usize, usize, usize)],
    chapter: &Chapter,
    chapter_index: usize,
) -> Vec<SplitCut> {
    segments
        .iter()
        .skip(1)
        .enumerate()
        .map(|(cut_index, segment)| {
            let atom = atoms[segment.0];
            let line = body[atom.start_idx].0;
            let raw = body[atom.start_idx].1;
            let heading = heading_for(chapter, chapter_index, cut_index + 1);
            let replacement = format!("{heading}\n{raw}");
            let preview: String = raw.trim().chars().take(40).collect();
            SplitCut {
                line,
                heading,
                replacement,
                preview,
                natural: atom.natural,
                units: segment.2,
            }
        })
        .collect()
}

#[allow(clippy::too_many_arguments)]
fn validate_cuts(
    text: &str,
    before: &BookStructure,
    allow: &[String],
    exclusions: &crate::structure::Exclusions,
    chapter_index: usize,
    cuts: &mut [SplitCut],
    toc_locked: bool,
) -> Option<Vec<usize>> {
    if cuts.is_empty() {
        return None;
    }
    let lines: Vec<&str> = logical_lines(text).collect();
    if cuts.iter().any(|cut| {
        lines.get(cut.line.saturating_sub(1)).is_none_or(|raw| {
            let trimmed = raw.trim();
            trimmed.is_empty()
                || raw.contains('\0')
                || is_separator(trimmed)
                || is_heading_ad(trimmed)
        })
    }) {
        return None;
    }
    let revisions: Vec<_> = cuts
        .iter()
        .map(|cut| Revision::Replace(cut.line, cut.replacement.clone()))
        .collect();
    let changes = manual::plan(text, before, allow, &revisions, true).ok()?;
    let selected: HashSet<usize> = cuts.iter().map(|cut| cut.line).collect();
    if selected.len() != cuts.len() {
        return None;
    }
    let revised = cleanup::apply_edits(text, &changes, &selected, true);
    let after = if toc_locked {
        crate::source_outline::after_edits(&revised, before, &changes, &selected, &selected)
    } else {
        crate::structure::parse_book_with(&revised, exclusions)
    };
    let manual_lines = selected.clone();
    let inserted = outline_guard::inserted_line_starts(&changes, &selected, &manual_lines);
    let mapping = outline_guard::map_outline(before, &after, &changes, &selected, &inserted)?;
    let after_chapters: Vec<_> = after
        .volumes
        .iter()
        .flat_map(|volume| volume.chapters.iter())
        .collect();
    let mapped: HashSet<usize> = mapping.iter().copied().collect();
    let mut extras: Vec<usize> = (0..after_chapters.len())
        .filter(|index| !mapped.contains(index))
        .collect();
    extras.sort_unstable_by_key(|index| after_chapters[*index].source.start_line);
    if extras.len() != cuts.len() {
        return None;
    }
    let mut expected = Vec::with_capacity(cuts.len());
    for (index, cut) in cuts.iter().enumerate() {
        expected.push(cut.line + index);
    }
    for (index, extra) in extras.iter().enumerate() {
        if after_chapters[*extra].source.start_line != expected[index] {
            return None;
        }
    }
    let original = *mapping.get(chapter_index)?;
    let first = after_chapters.get(original)?.body_units;
    let mut segments = vec![first];
    for extra in &extras {
        segments.push(after_chapters.get(*extra)?.body_units);
    }
    if segments
        .iter()
        .any(|&units| units == 0 || units > OVERSIZED_BODY_UNITS)
    {
        return None;
    }
    for (index, cut) in cuts.iter_mut().enumerate() {
        cut.units = segments.get(index + 1).copied().unwrap_or(0);
    }
    Some(segments)
}

#[allow(clippy::too_many_arguments)]
fn try_plan(
    text: &str,
    book: &BookStructure,
    allow: &[String],
    exclusions: &crate::structure::Exclusions,
    chapter_index: usize,
    chapter: &Chapter,
    analysis: &Analysis<'_>,
    use_natural: bool,
    toc_locked: bool,
) -> Option<(Vec<SplitCut>, Vec<usize>)> {
    let atoms = build_atoms(
        &analysis.body,
        &analysis.weights,
        &analysis.natural,
        use_natural,
    );
    let segments = balanced_segments(&atoms)?;
    let mut cuts = cut_for(&analysis.body, &atoms, &segments, chapter, chapter_index);
    let segments = validate_cuts(
        text,
        book,
        allow,
        exclusions,
        chapter_index,
        &mut cuts,
        toc_locked,
    )?;
    Some((cuts, segments))
}

#[allow(clippy::too_many_arguments)]
fn effective_plan(
    text: &str,
    book: &BookStructure,
    allow: &[String],
    exclusions: &crate::structure::Exclusions,
    chapter_index: usize,
    chapter: &Chapter,
    analysis: &Analysis<'_>,
    toc_locked: bool,
) -> SplitPlan {
    let base = SplitPlan {
        mode: analysis.mode.to_owned(),
        reason: analysis.reason.clone(),
        cuts: Vec::new(),
        segments: vec![chapter.body_units],
        natural_candidates: analysis.natural.len(),
        natural_residual_over_20k: analysis.structural_residual,
        natural_cuts: 0,
        paragraph_cuts: 0,
        batch_valid: true,
    };
    if analysis.mode == "keep" {
        return base;
    }
    let plan = if analysis.mode == "both" {
        // "both" defaults to keeping the text. When natural markers exist we
        // only offer natural plans; if inserting chapters would disturb the
        // following outline we leave the decision to the reader instead of
        // silently switching to arbitrary paragraph cuts.
        if analysis.natural.is_empty() {
            try_plan(
                text,
                book,
                allow,
                exclusions,
                chapter_index,
                chapter,
                analysis,
                false,
                toc_locked,
            )
        } else {
            try_plan(
                text,
                book,
                allow,
                exclusions,
                chapter_index,
                chapter,
                analysis,
                true,
                toc_locked,
            )
        }
    } else {
        try_plan(
            text,
            book,
            allow,
            exclusions,
            chapter_index,
            chapter,
            analysis,
            true,
            toc_locked,
        )
        .or_else(|| {
            try_plan(
                text,
                book,
                allow,
                exclusions,
                chapter_index,
                chapter,
                analysis,
                false,
                toc_locked,
            )
        })
    };
    let Some((cuts, segments)) = plan else {
        return SplitPlan {
            batch_valid: false,
            reason: format!(
                "{}（未能自动生成可校验的批量切点，请在正文中手动选行或确认保留。）",
                analysis.reason
            ),
            ..base
        };
    };
    let natural_cuts = cuts.iter().filter(|cut| cut.natural).count();
    let paragraph_cuts = cuts.len().saturating_sub(natural_cuts);
    SplitPlan {
        mode: analysis.mode.to_owned(),
        reason: analysis.reason.clone(),
        cuts,
        segments,
        natural_candidates: analysis.natural.len(),
        natural_residual_over_20k: analysis.structural_residual,
        natural_cuts,
        paragraph_cuts,
        batch_valid: true,
    }
}

pub(super) fn oversized_summary_lines(
    lines: &[&str],
    chapter: &Chapter,
    is_last: bool,
) -> (String, String) {
    let analysis = analyse_lines(lines, chapter, is_last);
    (analysis.mode.to_owned(), analysis.reason)
}

pub(super) fn plan(
    path: &Path,
    expected: &str,
    allow: &[String],
    chapter_index: usize,
) -> Result<SplitPlan, EngineError> {
    with_document(path, |text, _, _, _, info| {
        checked(text, Some(expected))?;
        let exclusions = cleanup::exclusions(allow).map_err(EngineError::cleanup)?;
        let book = super::source_book(text, info.outline.as_ref(), &exclusions);
        let toc_locked = info.outline.is_some() && book.chapter_count() > 0;
        let chapters: Vec<_> = book
            .volumes
            .iter()
            .flat_map(|volume| volume.chapters.iter())
            .collect();
        let chapter = chapters
            .get(chapter_index)
            .ok_or("章节序号超出当前目录范围。")?;
        if chapter.body_units <= OVERSIZED_BODY_UNITS {
            return Err("只有超过 2 万字的章节需要人工切分。".into());
        }
        let lines: Vec<_> = logical_lines(text).collect();
        let analysis = analyse_lines(&lines, chapter, chapter_index + 1 == chapters.len());
        Ok(effective_plan(
            text,
            &book,
            allow,
            &exclusions,
            chapter_index,
            chapter,
            &analysis,
            toc_locked,
        ))
    })
}
