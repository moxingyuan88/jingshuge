//! EPUB 3 package builder. One visible copy of each source line, in reading order.
use std::fmt::Write as _;
use std::io::{Cursor, Write as _};
use std::time::{SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};
use zip::{CompressionMethod, ZipWriter, write::SimpleFileOptions};

use super::{LIMIT, MAX_ARCHIVE, MAX_ENTRIES, MAX_EXPANDED, MAX_PART, MAX_TEXT};
use crate::structure::{BookStructure, SourceSpan};
use crate::txt_inspection::logical_lines;

const CONTAINER: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
<rootfiles><rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;
const CSS: &str = r"body{line-height:1.75;margin:5%;font-family:serif}
h1{font-size:1.35em;margin:1.5em 0;text-align:center}
p,h1{white-space:pre-wrap;overflow-wrap:anywhere}p{margin:.2em 0}
nav li{margin:.4em 0}nav a{text-decoration:none}";
const ZIP_ERROR: &str = "无法创建 EPUB 压缩包。";
const INVALID_SPAN: &str = "分章范围与书稿不一致，请重新解析后导出。";

fn valid_xml(text: &str) -> Result<(), String> {
    if let Some(c) = text.chars().find(|&c| {
        (!matches!(c, '\t' | '\n' | '\r') && c < ' ') || matches!(c, '\u{fffe}' | '\u{ffff}')
    }) {
        return Err(format!(
            "书稿或标题含 XML 无法表示的字符 U+{:04X}，请复核后再导出。",
            u32::from(c)
        ));
    }
    Ok(())
}

fn escape_into(xml: &mut String, text: &str) {
    for c in text.chars() {
        match c {
            '&' => xml.push_str("&amp;"),
            '<' => xml.push_str("&lt;"),
            '>' => xml.push_str("&gt;"),
            '"' => xml.push_str("&quot;"),
            '\'' => xml.push_str("&apos;"),
            _ => xml.push(c),
        }
    }
}

fn label(text: &str) -> Result<String, String> {
    valid_xml(text)?;
    if text.len() > 4096 {
        return Err("书名、卷名或章名超过 4096 个 UTF-8 字节。".into());
    }
    let mut value = String::new();
    escape_into(&mut value, text);
    Ok(value)
}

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

// EPUB requires an unambiguous UTC dcterms:modified value, at second precision.
fn timestamp(seconds: u64) -> String {
    let mut days = seconds / 86_400;
    let mut year = 1970_u64;
    let leap = |y: u64| y.is_multiple_of(4) && (!y.is_multiple_of(100) || y.is_multiple_of(400));
    while days >= 365 + u64::from(leap(year)) {
        days -= 365 + u64::from(leap(year));
        year += 1;
    }
    let mut month = 1;
    for size in [
        31,
        28 + u64::from(leap(year)),
        31,
        30,
        31,
        30,
        31,
        31,
        30,
        31,
        30,
        31,
    ] {
        if days < size {
            break;
        }
        days -= size;
        month += 1;
    }
    format!(
        "{year:04}-{month:02}-{:02}T{:02}:{:02}:{:02}Z",
        days + 1,
        seconds / 3600 % 24,
        seconds / 60 % 60,
        seconds % 60
    )
}

type Progress<'a> = dyn FnMut(&str) -> Result<(), String> + 'a;
struct Package<'a> {
    progress: &'a mut Progress<'a>,
    zip: ZipWriter<Cursor<Vec<u8>>>,
    bytes: u64,
    pages: usize,
    items: String,
    spine: String,
    nav: String,
    points: String,
    order: usize,
    nested: bool,
}

impl<'a> Package<'a> {
    fn new(progress: &'a mut Progress<'a>) -> Result<Self, String> {
        let mut output = Self {
            progress,
            zip: ZipWriter::new(Cursor::new(Vec::new())),
            bytes: 0,
            pages: 0,
            items: String::new(),
            spine: String::new(),
            nav: String::new(),
            points: String::new(),
            order: 0,
            nested: false,
        };
        output.add("mimetype", "application/epub+zip")?;
        output.add("META-INF/container.xml", CONTAINER)?;
        output.add("EPUB/style.css", CSS)?;
        Ok(output)
    }

    fn add(&mut self, path: &str, text: &str) -> Result<(), String> {
        let size = text.len() as u64;
        self.bytes += size;
        if size > MAX_PART || self.bytes > MAX_EXPANDED {
            return Err("EPUB 单个文件超过 64 MiB，或累计内容超过 256 MiB。".into());
        }
        let method = if path == "mimetype" {
            CompressionMethod::Stored
        } else {
            CompressionMethod::Deflated
        };
        self.zip
            .start_file(
                path,
                SimpleFileOptions::default().compression_method(method),
            )
            .map_err(|_| ZIP_ERROR)?;
        for chunk in text.as_bytes().chunks(256 * 1024) {
            (self.progress)("打包 EPUB")?;
            self.zip.write_all(chunk).map_err(|_| ZIP_ERROR)?;
        }
        Ok(())
    }

    fn open_link(&mut self, title: &str, chapter: bool, children: bool) -> Result<(), String> {
        let id = self.pages + 1;
        let anchor = if chapter { "chapter" } else { "start" };
        self.order += 1;
        let k = self.order;
        write!(
            self.nav,
            r#"<li><a href="p{id}.xhtml#{anchor}">{title}</a>"#
        )
        .unwrap();
        write!(self.points, r#"<navPoint id="n{k}" playOrder="{k}"><navLabel><text>{title}</text></navLabel><content src="p{id}.xhtml#{anchor}"/>"#).unwrap();
        if children {
            self.nested = true;
            self.nav.push_str("<ol>");
        }
        if self.nav.len() + self.points.len() > 32 * 1024 * 1024 {
            return Err("EPUB 导航目录过大。".into());
        }
        Ok(())
    }

    fn close_link(&mut self, children: bool) {
        if children {
            self.nav.push_str("</ol>");
        }
        self.nav.push_str("</li>");
        self.points.push_str("</navPoint>");
    }

    fn page(&mut self, title: &str, content: &str) -> Result<(), String> {
        if self.pages + 6 >= MAX_ENTRIES {
            return Err("EPUB 文件数超过 20,000 个。".into());
        }
        self.pages += 1;
        let id = self.pages;
        let html = format!(
            r#"<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh" lang="zh">
<head><title>{title}</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body id="start" data-jsg-lines="1">{content}</body></html>"#
        );
        self.add(&format!("EPUB/p{id}.xhtml"), &html)?;
        write!(
            self.items,
            r#"<item id="p{id}" href="p{id}.xhtml" media-type="application/xhtml+xml"/>"#
        )
        .unwrap();
        write!(self.spine, r#"<itemref idref="p{id}"/>"#).unwrap();
        Ok(())
    }

    fn section(&mut self, text: &str, title: &str, heading: bool) -> Result<(), String> {
        if text.is_empty() {
            return Err(INVALID_SPAN.into());
        }
        let mut html = String::new();
        let mut offset = 0;
        for (i, line) in logical_lines(text).enumerate() {
            if i > 0 && i.is_multiple_of(4096) {
                (self.progress)("打包 EPUB")?;
            }
            if line.len() > 8 * 1024 * 1024 {
                return Err("正文单行超过 8 MiB，请分段后再导出。".into());
            }
            if html.len() >= 1024 * 1024 {
                self.page(title, &html)?;
                html.clear();
            }
            offset += line.len();
            let (eol, bytes) = ending(&text[offset..]);
            offset += bytes;
            let header = i == 0 && heading;
            let tag = if header { r#"<h1 id="chapter""# } else { "<p" };
            write!(html, r#"{tag} data-eol="{eol}">"#).unwrap();
            if line.is_empty() {
                html.push_str("<br/>");
            } else {
                escape_into(&mut html, line);
            }
            html.push_str(if header { "</h1>" } else { "</p>" });
        }
        self.page(title, &html)
    }

    fn finish(mut self, title: &str, identifier: &str) -> Result<Vec<u8>, String> {
        let utc = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| "请检查系统日期。")?;
        let modified = timestamp(utc.as_secs());
        let depth = if self.nested { 2 } else { 1 };
        let nav = format!(
            r#"<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh" lang="zh">
<head><title>目录</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body><nav epub:type="toc" id="toc"><h1>目录</h1><ol>{}</ol></nav></body></html>"#,
            self.nav
        );
        self.add("EPUB/nav.xhtml", &nav)?;
        let ncx = format!(
            r#"<?xml version="1.0" encoding="utf-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="zh">
<head><meta name="dtb:uid" content="{identifier}"/><meta name="dtb:depth" content="{depth}"/>
<meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head>
<docTitle><text>{title}</text></docTitle><navMap>{}</navMap></ncx>"#,
            self.points
        );
        self.add("EPUB/toc.ncx", &ncx)?;
        let opf = format!(
            r#"<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="uid" version="3.0" xml:lang="zh">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:identifier id="uid">{identifier}</dc:identifier><dc:title>{title}</dc:title><dc:language>zh</dc:language>
<meta property="dcterms:modified">{modified}</meta></metadata>
<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
<item id="style" href="style.css" media-type="text/css"/>{}</manifest>
<spine toc="ncx">{}</spine></package>"#,
            self.items, self.spine
        );
        self.add("EPUB/package.opf", &opf)?;
        let bytes = self.zip.finish().map_err(|_| ZIP_ERROR)?.into_inner();
        if bytes.len() as u64 > MAX_ARCHIVE {
            return Err(LIMIT.into());
        }
        Ok(bytes)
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
    epub_with_progress(text, book, title, &mut |_| Ok(()))
}

pub(crate) fn epub_with_progress(
    text: &str,
    book: &BookStructure,
    title: &str,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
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
    let mut out = Package::new(progress)?;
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
            out.open_link("卷前内容", false, false)?;
            out.section(&lead[..offset], "卷前内容", false)?;
            out.close_link(false);
            lead = &lead[offset..];
        }
        let grouped = book.volumes.len() > 1 || !volume.name.is_empty();
        let nested = grouped && !volume.chapters.is_empty();
        let name = if !volume.name.is_empty() {
            label(&volume.name)?
        } else if grouped {
            format!("第{}卷", i + 1)
        } else if volume.chapters.is_empty() {
            "正文".into()
        } else {
            "卷前内容".into()
        };
        if grouped || !lead.is_empty() {
            out.open_link(&name, false, nested)?;
            if !lead.is_empty() {
                out.section(lead, &name, false)?;
            } else if volume.chapters.is_empty() {
                return Err(INVALID_SPAN.into());
            }
            if !nested {
                out.close_link(false);
            }
        }
        for (j, c) in volume.chapters.iter().enumerate() {
            let body = source.take(&c.source)?;
            let mut name = label(&c.title)?;
            if name.trim().is_empty() {
                name = format!("第{}章", c.number.map_or(j + 1, |n| n as usize));
            } else if let Some(n) = c.number {
                name = format!("{n}　{name}");
            }
            out.open_link(&name, true, false)?;
            out.section(body, &name, true)?;
            out.close_link(false);
        }
        if nested {
            out.close_link(true);
        }
    }
    if source.byte != text.len() || source.line - 1 != book.total_lines {
        return Err(INVALID_SPAN.into());
    }
    let identifier = format!("urn:sha256:{:x}", Sha256::digest(text.as_bytes()));
    out.finish(&title, &identifier)
}
