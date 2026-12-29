//! Optional CLI edition data. Kept independent of the desktop bridge ABI.
use super::{BookStructure, logical_lines};
use crate::structure::{Chapter, SourceSpan, Volume};

#[derive(Default)]
pub struct Edition {
    pub chapters: Vec<Heading>,
    pub series: String,
    pub series_index: Option<u32>,
    pub identifier: String,
    pub date: String,
    pub chapter_links: bool,
    pub group_size: usize,
}

#[derive(serde::Deserialize, Clone)]
#[serde(deny_unknown_fields)]
pub struct Heading {
    pub line: usize,
    pub title: String,
}

/// Rebuild a lossless partition using one-based source lines, including CRLF.
pub(super) fn locked(text: &str, headings: &[Heading]) -> Result<BookStructure, String> {
    if headings.len() > 20_000 || headings.windows(2).any(|p| p[0].line >= p[1].line) {
        return Err("章节行号必须递增且章节数不得超过 20000。".into());
    }
    let mut spans = vec![(1, 0)];
    let mut offset = 0;
    let mut lines = 0;
    let mut pending = headings.iter().peekable();
    for raw in logical_lines(text) {
        lines += 1;
        if let Some(h) = pending.next_if(|h| h.line == lines) {
            if h.title.trim().is_empty() || raw.trim() != h.title.trim() || h.title.len() > 4096 {
                return Err(format!("第 {lines} 行与确认的章节标题不符。"));
            }
            spans.push((lines, offset));
        }
        offset += raw.len();
        offset += if text[offset..].starts_with("\r\n") {
            2
        } else {
            usize::from(offset < text.len())
        };
    }
    if pending.next().is_some() {
        return Err("章节行号超出书稿。".into());
    }
    spans.push((lines + 1, text.len()));
    let span = |i: usize| SourceSpan {
        start_line: spans[i].0,
        start_byte: spans[i].1,
        end_line_exclusive: spans[i + 1].0,
        end_byte_exclusive: spans[i + 1].1,
    };
    let chapters = headings
        .iter()
        .enumerate()
        .map(|(i, h)| {
            let source = span(i + 1);
            let body_units = text[source.start_byte..source.end_byte_exclusive]
                .encode_utf16()
                .count();
            Chapter {
                title: h.title.trim().into(),
                number: None,
                context_rule: None,
                source,
                body_units,
            }
        })
        .collect();
    Ok(BookStructure {
        total_lines: lines,
        decoded_utf8_bytes: text.len(),
        nul_character_count: crate::ebook::nul_character_count(text),
        strict_count: headings.len(),
        segment_loose: false,
        loose: false,
        decisions: crate::structure::Decisions::default(),
        volumes: vec![Volume {
            name: String::new(),
            start_line: 1,
            lead: span(0),
            chapters,
        }],
    })
}
