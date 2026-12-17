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

use crate::book_context::trusted_numbers;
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

    fn set_spans(&mut self, text: &str) {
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
    with_decoded(path, |text, encoding, input_bytes| {
        check_line_budget(text)?;
        let book = parse_book(text);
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

/// Recognize whole-book structure in decoded text. The default follows the
/// legacy desktop workflow with a three-chapter minimum for subsequent volumes.
/// This in-memory entry point expects caller-bounded text. Use [`structure_txt`]
/// for files to enforce both the input byte and line-index budgets.
#[must_use]
pub fn parse_book(text: &str) -> BookStructure {
    let Ok(book) = parse_with_progress::<std::convert::Infallible>(text, &mut |_| Ok(()));
    book
}

type Progress<'a, E> = dyn FnMut(&str) -> Result<(), E> + 'a;

pub(crate) fn parse_with_progress<E>(
    text: &str,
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
    };
    let mut strict = Scan::new(&book, RecognitionMode::Strict, progress)?;
    let strict_count = strict.count();
    let mut relaxed = None;
    let mut scan = &mut strict;
    if segments::should_try_loose(strict_count, book.non_blank) {
        let other = relaxed.insert(Scan::new(&book, RecognitionMode::Loose, progress)?);
        if segments::prefer_loose(strict_count, other.count(), book.non_blank) {
            scan = other;
        }
    }
    let bounds = scan.take_bounds();
    let (mut volumes, mut decisions, mut tail) = book.parse(scan, &bounds, progress)?;
    let segment_loose = scan.loose;
    let mut loose = segment_loose;
    if !loose && extras::needs_retry(&volumes) {
        let other = match &relaxed {
            Some(existing) => existing,
            None => &Scan::new(&book, RecognitionMode::Loose, progress)?,
        };
        // The legacy UI supplies explicit bounds. Keep them on this second pass.
        let expanded = book.parse(other, &bounds, progress)?;
        if extras::prefer_retry(&volumes, &expanded.0) {
            (volumes, decisions, tail) = expanded;
            loose = true;
        }
    }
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
