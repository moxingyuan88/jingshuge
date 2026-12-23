//! Read-only TXT structure. Recognition uses a normalized view, but every
//! source span refers to the original decoded UTF-8 text, including line ends.
//! The volume lead and its chapter spans form a lossless partition of the book.
//! No chapter body is copied into the returned outline.

use std::borrow::Cow;
use std::collections::HashSet;
use std::path::Path;
use std::sync::LazyLock;

use regex::Regex;
use serde::Serialize;

use crate::book_context::{is_separator, trusted_numbers};
use crate::chapter_candidate::{RecognitionMode, matches_ad_chapter_title, utf16_len};
use crate::txt_inspection::{TxtEncoding, TxtInspectionError, logical_lines, with_decoded};
use crate::volume::VolumeContext;

mod accept;
mod extras;
mod segments;

use accept::ParagraphPlan;
use segments::{Scan, Segment};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ContextRule {
    ClassicHistory,
    CategorySequence,
    ShortHeading,
    TableOfContents,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub(crate) struct ContextHit {
    pub number: Option<u32>,
    pub title: String,
    pub rule: ContextRule,
}

/// Lines are one-based. Bytes are zero-based offsets in the decoded, BOM-free
/// UTF-8 string, irrespective of the file encoding. Both ends are exclusive.
#[derive(Clone, Debug, Default, Eq, PartialEq, Serialize)]
pub struct SourceSpan {
    pub start_line: usize,
    pub end_line_exclusive: usize,
    pub start_byte: usize,
    pub end_byte_exclusive: usize,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct Chapter {
    #[serde(skip_serializing_if = "String::is_empty")]
    pub title: String,
    pub number: Option<u32>,
    pub context_rule: Option<ContextRule>,
    /// Includes the original heading, rejected lines and any repeated headers.
    pub source: SourceSpan,
    /// Working length for the loose retry. This precedes full body cleanup.
    pub body_units: usize,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct Volume {
    #[serde(skip_serializing_if = "String::is_empty")]
    pub name: String,
    /// Detected boundary. A preamble before the first volume stays in its lead.
    pub start_line: usize,
    pub lead: SourceSpan,
    pub chapters: Vec<Chapter>,
}

#[derive(Clone, Debug, Default, Eq, PartialEq, Serialize)]
pub struct Decisions {
    pub repeated_headers: usize,
    pub joined_headers: usize,
    pub duplicate_headings: usize,
    pub repeated_blocks: usize,
    pub recovered_numbers: usize,
    pub rejected_candidates: usize,
    pub folded_empty: usize,
    pub numbering_anomalies: usize,
    pub trusted_numbers: usize,
    pub extra_splits: usize,
}

/// 章号体检：只统计带编号的章，按卷分别计算，不做任何目录修正。
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct NumberingReport {
    /// 同一卷内重复出现的章号次数（第二次及以后）。
    pub duplicates: usize,
    /// 章号跳过的合计数量，例如第 3 章之后直接第 7 章记 3。
    pub missing: usize,
    /// 含重复章号的卷数。
    pub volumes_with_duplicates: usize,
    /// 含跳号的卷数。
    pub volumes_with_missing: usize,
    /// 首章编号大于 1 的卷数，分卷重新编号时常见。
    pub volumes_starting_after_one: usize,
}

impl BookStructure {
    /// 统计重复章号与缺章号。只读，不改变已解析的卷章。
    #[must_use]
    pub fn numbering(&self) -> NumberingReport {
        let mut report = NumberingReport::default();
        for volume in &self.volumes {
            let mut seen = HashSet::new();
            let mut previous: Option<u32> = None;
            let (mut duplicates, mut missing) = (0_usize, 0_usize);
            for chapter in &volume.chapters {
                let Some(number) = chapter.number else {
                    continue;
                };
                if !seen.insert(number) {
                    duplicates += 1;
                }
                match previous {
                    Some(prev) if number > prev + 1 => {
                        missing += usize::try_from(number - prev - 1).unwrap_or(usize::MAX);
                    }
                    None if number > 1 => report.volumes_starting_after_one += 1,
                    _ => {}
                }
                previous = Some(number);
            }
            report.duplicates += duplicates;
            report.missing += missing;
            report.volumes_with_duplicates += usize::from(duplicates > 0);
            report.volumes_with_missing += usize::from(missing > 0);
        }
        report
    }
}

/// 从标题文本里取严格意义上的章节编号，只认「第N章/回/节/话」等常见形式。
/// 用于核对成品目录的章号连续性，不参与分章。
#[must_use]
pub fn heading_number(title: &str) -> Option<u32> {
    crate::chapter_candidate::recognize(
        title.trim(),
        crate::chapter_candidate::RecognitionMode::Strict,
    )
    .and_then(|candidate| candidate.number)
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct BookStructure {
    pub total_lines: usize,
    pub decoded_utf8_bytes: usize,
    pub nul_character_count: usize,
    pub strict_count: usize,
    pub segment_loose: bool,
    pub loose: bool,
    pub decisions: Decisions,
    pub volumes: Vec<Volume>,
}

/// A chapter whose working body exceeds the user-facing large-chapter
/// threshold. This is diagnostic metadata only: it never changes the parsed
/// outline or chapter boundaries.
pub const OVERSIZED_BODY_UNITS: usize = 20_000;

#[derive(Clone, Debug, Eq, PartialEq, Serialize)]
pub struct OversizedChapter {
    /// One-based volume index.
    pub volume: usize,
    /// One-based chapter index within its volume.
    pub chapter: usize,
    pub number: Option<u32>,
    pub start_line: usize,
    pub end_line_exclusive: usize,
    pub body_units: usize,
}

/// List chapters whose working body is strictly above `threshold` UTF-16
/// units. The comparison preserves the existing strict `>` boundary used by
/// the 20,000-unit audit.
#[must_use]
pub fn oversized_chapters(book: &BookStructure, threshold: usize) -> Vec<OversizedChapter> {
    let mut found = Vec::new();
    for (volume_index, volume) in book.volumes.iter().enumerate() {
        for (chapter_index, chapter) in volume.chapters.iter().enumerate() {
            if chapter.body_units > threshold {
                found.push(OversizedChapter {
                    volume: volume_index + 1,
                    chapter: chapter_index + 1,
                    number: chapter.number,
                    start_line: chapter.source.start_line,
                    end_line_exclusive: chapter.source.end_line_exclusive,
                    body_units: chapter.body_units,
                });
            }
        }
    }
    found
}

impl BookStructure {
    #[must_use]
    pub fn chapter_count(&self) -> usize {
        self.volumes.iter().map(|v| v.chapters.len()).sum()
    }

    pub(crate) fn set_spans(&mut self, text: &str) {
        // A single cursor covers every source byte, including CRLF, NULs,
        // invisible characters, trailing line endings and header-only files.
        let mut lines = logical_lines(text);
        let (mut line, mut byte) = (1, 0);
        let mut span_until = |end: usize| {
            let mut span = SourceSpan {
                start_line: line,
                start_byte: byte,
                end_line_exclusive: end,
                end_byte_exclusive: 0,
            };
            for raw in lines.by_ref().take(end - line) {
                byte += raw.len();
                byte += if text[byte..].starts_with("\r\n") {
                    2
                } else {
                    usize::from(byte < text.len())
                };
            }
            line = end;
            span.end_byte_exclusive = byte;
            span
        };
        for i in 0..self.volumes.len() {
            let end = self
                .volumes
                .get(i + 1)
                .map_or(self.total_lines + 1, |v| v.start_line);
            let v = &mut self.volumes[i];
            v.lead = span_until(v.chapters.first().map_or(end, |c| c.source.start_line));
            for k in 0..v.chapters.len() {
                let next = v.chapters.get(k + 1).map_or(end, |c| c.source.start_line);
                v.chapters[k].source = span_until(next);
            }
        }
        debug_assert_eq!((line, byte), (self.total_lines + 1, text.len()));
    }
}

#[derive(Debug, Serialize)]
pub struct TxtStructure {
    pub input_bytes: u64,
    pub encoding: TxtEncoding,
    pub book: BookStructure,
    pub oversized_threshold: usize,
    pub oversized_chapters: Vec<OversizedChapter>,
}

/// Bound the per-line index before allocating it. At the 256 MiB input
/// ceiling an all-LF file alone would otherwise need 4 GiB of slice pointers.
pub const MAX_STRUCTURE_LINES: usize = 4 * 1024 * 1024;

pub(crate) fn check_line_budget(text: &str) -> Result<(), TxtInspectionError> {
    if text.len() > MAX_STRUCTURE_LINES && logical_lines(text).nth(MAX_STRUCTURE_LINES).is_some() {
        return Err(TxtInspectionError::TooManyLines {
            limit_lines: MAX_STRUCTURE_LINES,
        });
    }
    Ok(())
}

/// Read a TXT with the same decoder and byte limit as candidate inspection.
///
/// # Errors
/// Returns the diagnostic reader's structured error on invalid input or I/O.
pub fn structure_txt(path: &Path) -> Result<TxtStructure, TxtInspectionError> {
    structure_txt_with(path, &Exclusions::default())
}

/// [`structure_txt`] 的带排除规则版本。
///
/// # Errors
/// 与 [`structure_txt`] 相同：输入非法或读取失败时返回结构化错误。
pub fn structure_txt_with(
    path: &Path,
    exclusions: &Exclusions,
) -> Result<TxtStructure, TxtInspectionError> {
    with_decoded(path, |text, encoding, input_bytes| {
        check_line_budget(text)?;
        let book = parse_book_with(text, exclusions);
        let oversized = oversized_chapters(&book, OVERSIZED_BODY_UNITS);
        Ok(TxtStructure {
            input_bytes,
            encoding,
            book,
            oversized_threshold: OVERSIZED_BODY_UNITS,
            oversized_chapters: oversized,
        })
    })?
}

static INVISIBLE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"[\u200b-\u200f\u202a-\u202e\u2060\ufeff\u00a0]").unwrap());

fn recognition_view(text: &str) -> Cow<'_, str> {
    INVISIBLE.replace_all(
        text,
        |m: &regex::Captures<'_>| {
            if &m[0] == "\u{a0}" { " " } else { "" }
        },
    )
}

/// Narrow structural exclusions only. Ad suggestions, allow-lists and edits
/// belong to the later cleanup pass. These lines remain in the source spans.
pub(crate) fn is_heading_ad(s: &str) -> bool {
    static STAMP: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"^更新时间\s*[:：]?\s*[0-9]{4}[-/.][0-9]{1,2}[-/.][0-9]{1,2}.{0,20}?字数\s*[:：]\s*[0-9]+\s*$").unwrap()
    });
    (s.starts_with('第') && matches_ad_chapter_title(s))
        || (s.starts_with("更新时间") && STAMP.is_match(s))
        || ((s.contains("请退出转码页面") || s.contains("最快更新请浏览器输入"))
            && utf16_len(s) <= 60)
}

struct Book<'a> {
    lines: Vec<&'a str>,
    trust: HashSet<usize>,
    prefixes: VolumeContext,
    non_blank: usize,
    exclusions: &'a Exclusions,
}

impl Book<'_> {
    /// 命中用户排除规则的行按正文处理，不再当作章首或卷首。
    fn excluded(&self, line: &str) -> bool {
        !self.exclusions.is_empty() && self.exclusions.hits(line)
    }
}

impl Book<'_> {
    fn parse<E>(
        &self,
        scan: &Scan,
        bounds: &[Segment],
        progress: &mut Progress<'_, E>,
    ) -> Result<(Vec<Volume>, Decisions, ParagraphPlan), E> {
        let mut stats = Decisions::default();
        let mut volumes = Vec::with_capacity(bounds.len());
        let mut tail = ParagraphPlan::default();
        for (i, bound) in bounds.iter().enumerate() {
            let end = bounds.get(i + 1).map_or(self.lines.len(), |b| b.start);
            volumes.push(accept::volume(
                self, scan, bound, end, &mut stats, &mut tail, progress,
            )?);
        }
        extras::regroup(&self.lines, &mut volumes, &mut stats, &tail);
        Ok((volumes, stats, tail))
    }
}

/// 严格切分留下的超大章只在自己的行范围内用宽松标记重切，其余章节保持不变。
/// 只有拆成多章、且最大的一章不超过原章的七成时才替换，避免宽松规则污染整本书。
/// 局部重切的统计只用于判定，不并入全书诊断计数。
fn subdivide_oversized<E>(
    book: &Book<'_>,
    scan: &Scan,
    volumes: &mut [Volume],
    tail: &mut ParagraphPlan,
    progress: &mut Progress<'_, E>,
) -> Result<bool, E> {
    let last_volume = volumes.len().saturating_sub(1);
    let mut split = false;
    for (volume_index, volume) in volumes.iter_mut().enumerate() {
        if !volume
            .chapters
            .iter()
            .any(|c| c.body_units > OVERSIZED_BODY_UNITS)
        {
            continue;
        }
        let chapters = std::mem::take(&mut volume.chapters);
        let last_chapter = chapters.len().saturating_sub(1);
        let mut rebuilt = Vec::with_capacity(chapters.len());
        for (index, chapter) in chapters.into_iter().enumerate() {
            if chapter.body_units <= OVERSIZED_BODY_UNITS {
                rebuilt.push(chapter);
                continue;
            }
            let start = chapter.source.start_line - 1;
            let end = chapter.source.end_line_exclusive - 1;
            let mut stats = Decisions::default();
            let mut plan = ParagraphPlan::default();
            let bound = Segment::at(start, &chapter.title);
            let part = accept::volume(book, scan, &bound, end, &mut stats, &mut plan, progress)?;
            let largest = part
                .chapters
                .iter()
                .map(|c| c.body_units)
                .max()
                .unwrap_or(0);
            if part.chapters.len() < 2 || largest * 10 > chapter.body_units * 7 {
                rebuilt.push(chapter);
                continue;
            }
            if volume_index == last_volume && index == last_chapter {
                *tail = plan;
            }
            rebuilt.extend(part.chapters);
            split = true;
        }
        volume.chapters = rebuilt;
    }
    Ok(split)
}

/// 兜底切分的目标体量。没有标题的整块正文按空行就近切开，避免出现无法翻页的巨章。
const FALLBACK_SECTION_UNITS: usize = 6_000;
/// 兜底切分的最小体量，过短的范围保持原样。
const FALLBACK_MIN_UNITS: usize = 3_000;

fn line_units(line: &str) -> usize {
    let text = line.trim();
    if text.is_empty() || is_separator(text) {
        0
    } else {
        utf16_len(text)
    }
}

/// 在 `start..end` 内按体量给出连续且不重叠的切点，优先落在空行处。
fn fallback_bounds(lines: &[&str], start: usize, end: usize) -> Vec<(usize, usize)> {
    let mut bounds = Vec::new();
    let mut section_start = start;
    let mut units = 0_usize;
    for (at, line) in lines.iter().enumerate().take(end).skip(start) {
        let text = line.trim();
        let soft = text.is_empty() || is_separator(text);
        if !soft {
            units += utf16_len(text);
        }
        // 到了目标体量就在空行处切；没有空行的文件也要在 1.5 倍处强制切。
        if units >= FALLBACK_SECTION_UNITS && (soft || units >= FALLBACK_SECTION_UNITS * 3 / 2) {
            bounds.push((section_start, at + 1));
            section_start = at + 1;
            units = 0;
        }
    }
    if section_start < end {
        bounds.push((section_start, end));
    }
    if bounds.len() > 1 {
        let (tail_start, tail_end) = *bounds.last().expect("non-empty");
        let tail: usize = lines[tail_start..tail_end]
            .iter()
            .map(|l| line_units(l))
            .sum();
        if tail < FALLBACK_MIN_UNITS {
            let previous = bounds.len() - 2;
            bounds[previous].1 = tail_end;
            bounds.pop();
        }
    }
    bounds
}

fn fallback_sections(
    lines: &[&str],
    start: usize,
    end: usize,
    first_number: usize,
) -> Vec<Chapter> {
    fallback_bounds(lines, start, end)
        .into_iter()
        .enumerate()
        .map(|(index, (section_start, section_end))| {
            let number = first_number + index;
            Chapter {
                title: format!("第{number}节"),
                number: u32::try_from(number).ok(),
                context_rule: None,
                source: SourceSpan {
                    start_line: section_start + 1,
                    end_line_exclusive: section_end + 1,
                    ..SourceSpan::default()
                },
                body_units: lines[section_start..section_end]
                    .iter()
                    .map(|line| line_units(line))
                    .sum(),
            }
        })
        .collect()
}

/// 整本没有可识别标题，或只剩一章且超大时，按字数兜底切分。
/// 两种识别模式共用这一步，保证一键转换出来的书至少能翻页。
fn length_fallback(lines: &[&str], volumes: &mut [Volume]) {
    let total: usize = volumes.iter().map(|v| v.chapters.len()).sum();
    if total == 0 {
        let mut ends = Vec::with_capacity(volumes.len());
        for (index, _) in volumes.iter().enumerate() {
            ends.push(
                volumes
                    .get(index + 1)
                    .map_or(lines.len(), |next| next.start_line - 1),
            );
        }
        for (volume, end) in volumes.iter_mut().zip(ends) {
            let start = (volume.start_line - 1).min(end);
            let units: usize = lines[start..end].iter().map(|l| line_units(l)).sum();
            if units >= FALLBACK_MIN_UNITS {
                volume.chapters = fallback_sections(lines, start, end, 1);
            }
        }
        return;
    }
    if total > 1 {
        return;
    }
    for volume in volumes.iter_mut() {
        if volume.chapters.len() != 1 {
            continue;
        }
        let chapter = volume.chapters.remove(0);
        if chapter.body_units <= OVERSIZED_BODY_UNITS {
            volume.chapters.push(chapter);
            continue;
        }
        let start = chapter.source.start_line - 1;
        let end = chapter.source.end_line_exclusive - 1;
        // 后续小节接着原章编号往下排，避免目录里出现 12、2、3 这种顺序。
        let first = chapter.number.map_or(1, |n| n as usize);
        let mut sections = fallback_sections(lines, start, end, first);
        if let Some(first) = sections.first_mut() {
            // 保留原有的章名和编号，只把后面的正文拆成若干节。
            first.title.clone_from(&chapter.title);
            first.number = chapter.number;
            first.context_rule = chapter.context_rule;
        }
        volume.chapters = if sections.len() > 1 {
            sections
        } else {
            vec![chapter]
        };
    }
}

/// 用户行级排除规则：命中整行的行不参与章首、卷首判定，仍按正文保留在原章里。
/// 只做减法，不改变默认识别结果，因此默认集合为空时行为与内置规则完全一致。
#[derive(Debug, Default)]
pub struct Exclusions {
    rules: Vec<Regex>,
}

impl Exclusions {
    /// 按用户给定顺序编译排除规则。
    ///
    /// # Errors
    /// 任何一条正则无效时返回带序号的中文错误，避免静默跳过规则。
    pub fn new(patterns: &[String]) -> Result<Self, String> {
        let mut rules = Vec::with_capacity(patterns.len());
        for (index, pattern) in patterns.iter().enumerate() {
            let rule = Regex::new(pattern)
                .map_err(|error| format!("第 {} 条排除规则无效：{error}", index + 1))?;
            rules.push(rule);
        }
        Ok(Self { rules })
    }

    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.rules.is_empty()
    }

    fn hits(&self, line: &str) -> bool {
        self.rules.iter().any(|rule| rule.is_match(line))
    }
}

/// Recognize whole-book structure in decoded text. The default follows the
/// legacy desktop workflow with a three-chapter minimum for subsequent volumes.
/// This in-memory entry point expects caller-bounded text. Use [`structure_txt`]
/// for files to enforce both the input byte and line-index budgets.
#[must_use]
pub fn parse_book(text: &str) -> BookStructure {
    parse_book_with(text, &Exclusions::default())
}

/// [`parse_book`] 的带排除规则版本；排除规则只影响章首、卷首判定。
#[must_use]
pub fn parse_book_with(text: &str, exclusions: &Exclusions) -> BookStructure {
    let Ok(book) =
        parse_with_progress::<std::convert::Infallible>(text, exclusions, &mut |_| Ok(()));
    book
}

type Progress<'a, E> = dyn FnMut(&str) -> Result<(), E> + 'a;

pub(crate) fn parse_with_progress<E>(
    text: &str,
    exclusions: &Exclusions,
    progress: &mut Progress<'_, E>,
) -> Result<BookStructure, E> {
    // Split before normalization so a line of only invisible characters
    // remains a physical line, even at EOF or between CR and LF.
    let normalized;
    let lines: Vec<_> = if INVISIBLE.is_match(text) {
        normalized = logical_lines(text)
            .map(recognition_view)
            .collect::<Vec<_>>();
        normalized.iter().map(AsRef::as_ref).collect()
    } else {
        logical_lines(text).collect()
    };
    let book = Book {
        non_blank: lines.iter().filter(|l| !l.trim().is_empty()).count(),
        prefixes: VolumeContext::new(&lines),
        trust: trusted_numbers(&lines),
        lines,
        exclusions,
    };
    let mut strict = Scan::new(&book, RecognitionMode::Strict, progress)?;
    let strict_count = strict.count();
    let strict_bounds = strict.take_bounds();
    let (mut volumes, mut decisions, mut tail) = book.parse(&strict, &strict_bounds, progress)?;
    let strict_quality = segments::Quality::of(&volumes);
    let mut segment_loose = false;
    let mut relaxed = None;
    if segments::needs_loose(strict_quality, strict_count, book.non_blank) {
        let mut other = Scan::new(&book, RecognitionMode::Loose, progress)?;
        let other_bounds = other.take_bounds();
        let (loose_volumes, loose_decisions, loose_tail) =
            book.parse(&other, &other_bounds, progress)?;
        if segments::prefer_loose_quality(
            strict_quality,
            segments::Quality::of(&loose_volumes),
            book.non_blank,
        ) {
            volumes = loose_volumes;
            decisions = loose_decisions;
            tail = loose_tail;
            segment_loose = true;
        }
        relaxed = Some(other);
    }
    let mut loose = segment_loose;
    if !loose && extras::needs_retry(&volumes) {
        let other = match relaxed.take() {
            Some(existing) => existing,
            None => Scan::new(&book, RecognitionMode::Loose, progress)?,
        };
        // The legacy UI supplies explicit bounds. Keep them on this second pass.
        let expanded = book.parse(&other, &strict_bounds, progress)?;
        if extras::prefer_retry(&volumes, &expanded.0) {
            (volumes, decisions, tail) = expanded;
            loose = true;
        }
        relaxed = Some(other);
    }
    // 仍然按严格标记切分的超大章，只在它自己的行范围内用宽松标记重切。
    if !loose
        && let Some(other) = &relaxed
        && subdivide_oversized(&book, other, &mut volumes, &mut tail, progress)?
    {
        loose = true;
    }
    // 两种模式共用：没有标题的整本书至少要有可翻页的章节。
    length_fallback(&book.lines, &mut volumes);
    extras::split_special(&book.lines, &mut volumes, &mut decisions, &tail);
    let mut result = BookStructure {
        total_lines: book.lines.len(),
        decoded_utf8_bytes: text.len(),
        nul_character_count: text.bytes().filter(|&b| b == 0).count(),
        strict_count,
        segment_loose,
        loose,
        decisions,
        volumes,
    };
    result.set_spans(text);
    Ok(result)
}

#[cfg(test)]
mod tests;
