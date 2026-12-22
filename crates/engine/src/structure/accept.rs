//! Per-volume chapter acceptance. Rejected candidates stay in the source.
//! Empty directory runs fold into the adjacent source range, with no text edits.

use std::ops::Range;
use std::sync::LazyLock;

use regex::Regex;

use super::segments::{BLANK_RUN_BREAK, Heading, Mark, Scan, Segment};
use super::{Book, Chapter, Decisions, SourceSpan, Volume, is_heading_ad};
use crate::book_context::is_separator;
use crate::chapter_candidate::{
    CandidateKind, RecognitionMode, possible_bare_number, recognize, utf16_len,
};
use crate::volume::volume_heading;

/// 正文不足约三行的章才可能是目录噪音。
const TINY_CHAPTER_UNITS: usize = 120;
/// 只有前一章明显更长时才吞并短章，避免把整本短篇并成一章。
const TINY_CHAPTER_NEIGHBOR_UNITS: usize = 400;

/// 标题或正文只剩这类字样时，这一行是重排标题、请假条或求票，不是真章节。
static BOILERPLATE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"(本章完|未完待续|求票|月票|推荐票|推荐|收藏|打赏|订阅|感谢|请假|公告|通知|说明|感言|上架|码字|字数|更新|错别字|捉虫|加更|断更|首发|转载|防盗|支持正版)",
    )
    .unwrap()
});

/// 极短章里只有套话，或者正文还夹着下一章的标题时，才算目录噪音。
fn tiny_noise(ch: &Chapter, lines: &[&str], end: usize) -> bool {
    if ch.body_units >= TINY_CHAPTER_UNITS {
        return false;
    }
    if BOILERPLATE.is_match(&ch.title) {
        return true;
    }
    let start = ch.source.start_line.min(end);
    let body: Vec<&str> = lines[start..end]
        .iter()
        .map(|line| line.trim())
        .filter(|line| !line.is_empty() && !is_separator(line))
        .collect();
    if body.is_empty() {
        return false;
    }
    body.iter().all(|line| BOILERPLATE.is_match(line))
        || body
            .iter()
            .any(|line| recognize(line, RecognitionMode::Loose).is_some())
}

fn normalized_title(title: &str) -> String {
    static UNIT: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"^第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话]\s*").unwrap()
    });
    static NUMBER: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"^0*[0-9]{1,4}\s*章?\s*").unwrap());
    let title = UNIT.replace(title, "");
    let title = NUMBER.replace(&title, "");
    title
        .chars()
        .filter(|c| {
            !c.is_whitespace() && !"【】[]（）()「」『』〈〉《》·・:：、.。,，!！?？".contains(*c)
        })
        .collect()
}

fn same_body(lines: &[&str], a: Range<usize>, b: Range<usize>) -> bool {
    let body = |range: Range<usize>| {
        lines[range]
            .iter()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty() && !is_separator(s) && !is_heading_ad(s))
    };
    body(a.clone()).nth(1).is_some() && body(a).eq(body(b))
}

/// Suppress only exact adjacent repetitions. The original source spans still
/// include both copies. Inline volume markers are not independent page headers.
fn repeated_blocks(lines: &[&str], marks: &[Mark], end: usize) -> Vec<Range<usize>> {
    let heads: Vec<_> = marks
        .iter()
        .filter_map(|m| {
            let h = m.head.as_ref()?;
            (!m.inline && h.number.is_some()).then_some((m.at, h))
        })
        .collect();
    let mut result = Vec::new();
    for i in 1..heads.len() {
        let (a, left) = heads[i - 1];
        let (b, right) = heads[i];
        if left.number != right.number || left.title != right.title {
            continue;
        }
        let until = heads.get(i + 1).map_or(end, |h| h.0);
        if same_body(lines, a + 1..b, b + 1..until) {
            result.push(b..until);
        }
    }
    result
}

/// Sparse, zero-based edits for the last volume's paragraph-level checks.
/// No original text is changed or copied into the outline.
#[derive(Default)]
pub(super) struct ParagraphPlan {
    pub skipped: Vec<Range<usize>>,
    pub continuations: Vec<usize>,
    // Initial empty titles are logical paragraphs of the first real
    // chapter. Their physical lines remain in the lossless volume lead.
    pub carry: Option<(usize, usize)>,
}

#[derive(Default)]
struct State {
    plan: ParagraphPlan,
    join: bool,
    current: u32,
    lost: Option<u32>,
    separated: bool,
    chapter: Option<Chapter>,
    kept: Vec<Chapter>,
    leading_units: usize,
    longest_kept: usize,
}

enum Action {
    Accept,
    Header,
    Duplicate,
    Reject,
}

impl State {
    fn decide(&mut self, h: &Heading, i: usize, trusted: bool, stats: &mut Decisions) -> Action {
        let Some(n) = h.number else {
            return Action::Accept;
        };
        let cur = self.current;
        let same = self.chapter.as_ref().is_some_and(|c| h.title == c.title);
        if let Some(c) = &self.chapter
            && c.body_units == 0
            && i + 1 - c.source.start_line <= 4
        {
            let key = normalized_title(&h.title);
            if !key.is_empty() && key == normalized_title(&c.title) {
                return Action::Duplicate;
            }
        }
        let repeated = n == cur && same;
        if h.kind == CandidateKind::Numbered {
            if repeated {
                return Action::Header;
            }
            stats.numbering_anomalies += usize::from(cur != 0 && n > cur + 5);
        } else if self.chapter.is_none() {
            return Action::Accept;
        } else if self.separated && !repeated {
            stats.numbering_anomalies += usize::from(n > cur + 5);
        } else if n == cur + 1 {
            return Action::Accept;
        } else if self.lost.is_some_and(|lost| n > lost && n <= lost + 2) {
            self.lost = None;
            stats.recovered_numbers += 1;
            stats.numbering_anomalies += usize::from(n > cur + 1);
        } else if trusted && !repeated {
            stats.trusted_numbers += 1;
            stats.numbering_anomalies += usize::from(cur != 0 && (n > cur + 5 || n < cur));
        } else if n == cur || same {
            return Action::Header;
        } else {
            return Action::Reject;
        }
        Action::Accept
    }

    fn flush(&mut self, lines: &[&str], end: usize, stats: &mut Decisions) {
        if let Some(mut ch) = self.chapter.take() {
            // 空章无条件折进上一章；极短章只有在整卷确有长章、且确认是目录噪音时才折。
            let foldable = ch.body_units == 0
                || (tiny_noise(&ch, lines, end)
                    && self.longest_kept >= TINY_CHAPTER_NEIGHBOR_UNITS);
            if foldable {
                stats.folded_empty += 1;
                let units = utf16_len(lines[ch.source.start_line - 1].trim()) + ch.body_units;
                if let Some(prev) = self.kept.last_mut() {
                    prev.body_units += units;
                } else {
                    self.leading_units += units;
                }
            } else {
                if self.leading_units > 0 {
                    self.plan.carry = Some((ch.source.start_line, self.leading_units));
                    ch.body_units += std::mem::take(&mut self.leading_units);
                }
                self.longest_kept = self.longest_kept.max(ch.body_units);
                self.kept.push(ch);
            }
        }
    }

    fn consume(&mut self, h: &Heading, i: usize, book: &Book<'_>, stats: &mut Decisions) -> bool {
        match self.decide(h, i, book.trust.contains(&i), stats) {
            Action::Accept => {
                self.flush(&book.lines, i, stats);
                self.join = false;
                if let Some(n) = h.number {
                    self.current = n;
                }
                self.chapter = Some(Chapter {
                    source: SourceSpan {
                        start_line: i + 1,
                        ..SourceSpan::default()
                    },
                    title: h.title.clone(),
                    number: h.number,
                    context_rule: h.context,
                    body_units: 0,
                });
            }
            Action::Header => {
                self.plan.skipped.push(i..i + 1);
                self.join = true;
                stats.repeated_headers += 1;
            }
            Action::Duplicate => {
                self.plan.skipped.push(i..i + 1);
                stats.duplicate_headings += 1;
            }
            Action::Reject => {
                stats.rejected_candidates += 1;
                return false;
            }
        }
        true
    }

    fn body(&mut self, i: usize, text: &str, may_recover: bool) {
        if is_heading_ad(text) {
            return;
        }
        if may_recover
            && text.as_bytes().first().is_some_and(u8::is_ascii_digit)
            && let Some(n) = possible_bare_number(text)
            && n == self.current + 1
            && n <= 9999
        {
            self.lost = Some(n);
        }
        if let Some(ch) = &mut self.chapter {
            if self.join {
                if ch.body_units > 0 {
                    self.plan.continuations.push(i);
                }
                self.join = false;
            }
            ch.body_units += utf16_len(text);
        }
    }
}

pub(super) fn volume<E>(
    book: &Book<'_>,
    scan: &Scan,
    bound: &Segment,
    end: usize,
    stats: &mut Decisions,
    tail: &mut ParagraphPlan,
    progress: &mut super::Progress<'_, E>,
) -> Result<Volume, E> {
    let start = bound.start;
    let first = scan.marks.partition_point(|m| m.at < start);
    let last = scan.marks.partition_point(|m| m.at < end);
    let marks = &scan.marks[first..last];
    let duplicate = repeated_blocks(&book.lines, marks, end);
    stats.repeated_blocks += duplicate.len();
    let mut repeated = duplicate.into_iter().peekable();
    let mut events = marks.iter().peekable();
    let mut parser = State::default();
    let mut blanks = 0_usize;
    for i in start..end {
        if i.is_multiple_of(4096) {
            progress("确认章界")?;
        }
        let mark = events.next_if(|m| m.at == i);
        let s = book.lines[i].trim();
        while repeated.next_if(|r| r.end <= i).is_some() {}
        if let Some(range) = repeated.peek().filter(|r| r.contains(&i)) {
            if range.start == i {
                parser.plan.skipped.push(range.clone());
            }
            // Dropped duplicate blocks may still contain structural separators.
            // Keep their parser side effect so later chapters are not rejected.
            if is_separator(s) {
                parser.separated = true;
            }
            continue;
        }
        // Standalone volume labels only need special treatment at a boundary.
        // Do not allocate a chapter event for each one in a dense contents list.
        if i == start {
            let mode = if scan.loose {
                RecognitionMode::Loose
            } else {
                RecognitionMode::Strict
            };
            if volume_heading(s, mode).is_some() {
                continue;
            }
        }
        if s.is_empty() {
            blanks += 1;
            continue;
        }
        if std::mem::take(&mut blanks) >= BLANK_RUN_BREAK {
            parser.separated = true;
        }
        if is_separator(s) {
            parser.separated = true;
            continue;
        }
        let candidate = mark.and_then(|m| m.head.as_ref());
        let taken = candidate.is_some_and(|h| parser.consume(h, i, book, stats));
        if !taken {
            parser.body(i, s, candidate.is_none() && !mark.is_some_and(|m| m.inline));
        }
        parser.separated = false;
    }
    parser.flush(&book.lines, end, stats);
    stats.joined_headers += parser.plan.continuations.len();
    *tail = parser.plan;
    let mut until = end + 1;
    for chapter in parser.kept.iter_mut().rev() {
        chapter.source.end_line_exclusive = until;
        until = chapter.source.start_line;
    }
    Ok(Volume {
        name: bound.name.clone(),
        start_line: start + 1,
        lead: SourceSpan::default(),
        chapters: parser.kept,
    })
}
