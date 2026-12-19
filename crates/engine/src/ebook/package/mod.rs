//! EPUB 3 package builder. One visible copy of each source line, in reading order.

use crate::api::DesktopPlan;
use crate::structure::{BookStructure, SourceSpan};
use crate::txt_inspection::logical_lines;

use super::MAX_TEXT;

mod builder;
mod metadata;
mod presentation;

use builder::Package;
use metadata::{edition_metadata, label, publication_id, valid_xml};

pub(super) use presentation::valid_png;

const INVALID_SPAN: &str = "分章范围与书稿不一致，请重新解析后导出。";

fn ending(rest: &str) -> (&'static str, usize) {
    if rest.starts_with("\r\n") {
        ("rn", 2)
    } else if rest.starts_with('\r') {
        ("r", 1)
    } else if rest.starts_with('\n') {
        ("n", 1)
    } else {
        ("end", 0)
    }
}

struct Source<'a> {
    raw: &'a str,
    byte: usize,
    line: usize,
}

impl<'a> Source<'a> {
    fn take(&mut self, span: &SourceSpan) -> Result<&'a str, String> {
        let end = span.end_byte_exclusive;
        let chunk = self.raw.get(self.byte..end).ok_or(INVALID_SPAN)?;
        if span.start_byte != self.byte
            || span.start_line != self.line
            || (!chunk.is_empty()
                && end < self.raw.len()
                && (!chunk.ends_with(['\r', '\n'])
                    || (chunk.ends_with('\r') && self.raw[end..].starts_with('\n'))))
        {
            return Err(INVALID_SPAN.into());
        }
        self.byte = end;
        self.line += logical_lines(chunk).count();
        if self.line != span.end_line_exclusive {
            return Err(INVALID_SPAN.into());
        }
        Ok(chunk)
    }
}

/// Create a text-only EPUB 3 with XHTML and NCX navigation in memory.
///
/// # Errors
/// Rejects invalid XML characters, empty books, inconsistent source ranges,
/// resource-limit violations and ZIP errors. No destination file is opened.
pub fn epub(text: &str, book: &BookStructure, title: &str) -> Result<Vec<u8>, String> {
    epub_with_progress(text, book, title, None, &mut |_| Ok(()))
}

pub(crate) fn epub_with_progress(
    text: &str,
    book: &BookStructure,
    title: &str,
    plan: Option<&DesktopPlan>,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<Vec<u8>, String> {
    epub_with_progress_mode(
        text,
        book,
        title,
        plan,
        progress,
        false,
        &crate::workflow::Edition::default(),
    )
}

fn metadata_only(text: &str) -> bool {
    logical_lines(text).all(|line| {
        let line = line.trim();
        line.is_empty()
            || line.split_once(['：', ':']).is_some_and(|(key, value)| {
                matches!(
                    key.trim(),
                    "书名" | "作者" | "原名" | "译者" | "出版社" | "分类" | "ISBN"
                ) && value.trim().chars().count() <= 200
            })
    })
}

fn write_chapters(
    source: &mut Source<'_>,
    out: &mut Package<'_>,
    volume: &crate::structure::Volume,
    nested: bool,
    size: usize,
) -> Result<(), String> {
    for (j, c) in volume.chapters.iter().enumerate() {
        let body = source.take(&c.source)?;
        let mut name = label(&c.title)?;
        if name.trim().is_empty() {
            name = format!("第{}章", c.number.map_or(j + 1, |n| n as usize));
        } else if let Some(n) = c.number {
            name = format!("{n}　{name}");
        }
        let subgroups = size > 0 && size < volume.chapters.len();
        if subgroups && j.is_multiple_of(size) {
            if nested {
                out.depth = 3;
            }
            let end = (j + size).min(volume.chapters.len());
            let group = if j + 1 == end {
                format!("第 {end} 章")
            } else {
                format!("第 {}–{end} 章", j + 1)
            };
            out.open_link(&group, true, true)?;
        }
        out.open_link(&name, true, false)?;
        out.section(body, &name, true, false)?;
        out.close_link(false);
        if subgroups && ((j + 1).is_multiple_of(size) || j + 1 == volume.chapters.len()) {
            out.close_link(true);
        }
    }
    Ok(())
}

pub(crate) fn epub_with_progress_mode(
    text: &str,
    book: &BookStructure,
    title: &str,
    plan: Option<&DesktopPlan>,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
    element_anchors: bool,
    edition: &crate::workflow::Edition,
) -> Result<Vec<u8>, String> {
    if text.trim().is_empty() || title.trim().is_empty() {
        return Err("书名和书稿正文不能为空。".into());
    }
    if text.len() > MAX_TEXT {
        return Err("电子书正文超过 128 MiB。".into());
    }
    if text.len() != book.decoded_utf8_bytes {
        return Err(INVALID_SPAN.into());
    }
    crate::structure::check_line_budget(text).map_err(|_| "电子书正文超过 4,194,304 行。")?;
    valid_xml(text)?;
    let title = label(title)?;
    let mut source = Source {
        raw: text,
        byte: 0,
        line: 1,
    };
    let mut out = Package::new(progress, plan, element_anchors)?;
    out.metadata_after_language
        .push_str(&edition_metadata(edition)?);
    out.chapter_links = edition.chapter_links;
    for (i, volume) in book.volumes.iter().enumerate() {
        let mut lead = source.take(&volume.lead)?;
        if !(volume.lead.start_line..=volume.lead.end_line_exclusive).contains(&volume.start_line) {
            return Err(INVALID_SPAN.into());
        }
        // A named first volume may start after the book's front matter.
        // Keep those lines accessible without redirecting the volume link.
        let prefix = volume.start_line - volume.lead.start_line;
        if prefix > 0 {
            if i != 0 {
                return Err(INVALID_SPAN.into());
            }
            let mut offset = 0;
            for line in logical_lines(lead).take(prefix) {
                offset += line.len();
                offset += ending(&lead[offset..]).1;
            }
            let visible = !metadata_only(&lead[..offset]);
            if visible {
                out.open_link("卷前内容", false, false)?;
            }
            out.section(&lead[..offset], "卷前内容", false, false)?;
            if visible {
                out.close_link(false);
            }
            lead = &lead[offset..];
        }
        let grouped = book.volumes.len() > 1 || !volume.name.is_empty();
        let nested = grouped && !volume.chapters.is_empty();
        let modern = out.reader_layout.modern();
        let name = if !volume.name.is_empty() {
            label(&volume.name)?
        } else if grouped {
            format!("第{}卷", i + 1)
        } else if volume.chapters.is_empty() {
            "正文".into()
        } else {
            "卷前内容".into()
        };
        if grouped {
            out.open_link(&name, false, nested)?;
            if !lead.is_empty() {
                out.section(lead, &name, false, modern)?;
            } else if volume.chapters.is_empty() {
                return Err(INVALID_SPAN.into());
            } else if modern {
                out.part_title(&name)?;
            }
            if !nested {
                out.close_link(false);
            }
        } else if !lead.is_empty() {
            let visible = volume.chapters.is_empty() || !metadata_only(lead);
            if visible {
                out.open_link(&name, false, false)?;
            }
            out.section(lead, &name, false, false)?;
            if visible {
                out.close_link(false);
            }
        }
        write_chapters(&mut source, &mut out, volume, nested, edition.group_size)?;
        if nested {
            out.close_link(true);
        }
    }
    if source.byte != text.len() || source.line - 1 != book.total_lines {
        return Err(INVALID_SPAN.into());
    }
    out.finish(&title, &publication_id(text, plan, edition)?)
}
