//! EPUB archive writer and navigation builder.

use std::fmt::Write as _;
use std::io::{Cursor, Write as _};
use std::time::{SystemTime, UNIX_EPOCH};

use zip::{CompressionMethod, ZipWriter, write::SimpleFileOptions};

use super::super::layout::{self, Style};
use super::super::{LIMIT, MAX_ARCHIVE, MAX_ENTRIES, MAX_EXPANDED, MAX_PART};
use super::metadata::{escape_into, label, timestamp};
use super::presentation::{
    FontAsset, PageKind, ParagraphMode, Presentation, ReaderLayout, append_merged_paragraph,
    heading_open, paragraph_open, trim_modern,
};
use super::{INVALID_SPAN, ending};
use crate::api::DesktopPlan;
use crate::txt_inspection::logical_lines;

const CONTAINER: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
<rootfiles><rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;
/// OFL 1.1 requires the license text to travel with an embedded modified font.
const OFL_TEXT: &str = include_str!("../../../../../apps/desktop/assets/fonts/OFL.txt");
const ZIP_ERROR: &str = "无法创建 EPUB 压缩包。";
type Progress<'a> = dyn FnMut(&str) -> Result<(), String> + 'a;
#[allow(clippy::struct_excessive_bools)] // Independent EPUB packaging switches.
pub(super) struct Package<'a> {
    progress: &'a mut Progress<'a>,
    zip: ZipWriter<Cursor<Vec<u8>>>,
    bytes: u64,
    pages: usize,
    items: String,
    spine: String,
    nav: String,
    points: String,
    order: usize,
    play_order: usize,
    previous_target: Option<(usize, &'static str)>,
    pub(super) depth: u8,
    pub(super) chapter_links: bool,
    language: String,
    author: Option<String>,
    metadata_before_language: String,
    pub(super) metadata_after_language: String,
    cover_png: Vec<u8>,
    toc_page: bool,
    font: Option<FontAsset>,
    element_anchors: bool,
    pub(super) reader_layout: ReaderLayout,
    indent_spaces: usize,
    inline_indent: bool,
    paragraph_mode: ParagraphMode,
}

fn ends_paragraph(ch: char) -> bool {
    matches!(
        ch,
        '。' | '！'
            | '？'
            | '!'
            | '?'
            | '…'
            | '”'
            | '’'
            | '」'
            | '』'
            | '】'
            | '）'
            | ')'
            | '.'
    )
}

/// A hard-wrapped continuation rarely starts with paragraph indentation.
fn starts_paragraph(line: &str) -> bool {
    line.starts_with('\u{3000}') || line.starts_with("  ") || line.starts_with('\t')
}

impl<'a> Package<'a> {
    pub(super) fn new(
        progress: &'a mut Progress<'a>,
        plan: Option<&DesktopPlan>,
        element_anchors: bool,
    ) -> Result<Self, String> {
        let Presentation {
            language,
            author,
            metadata_before_language,
            metadata_after_language,
            cover_png,
            toc_page,
            css,
            font,
            reader_layout,
            indent_spaces,
            inline_indent,
            merge_lines,
        } = Presentation::from_plan(plan)?;
        let mut output = Self {
            progress,
            zip: ZipWriter::new(Cursor::new(Vec::new())),
            bytes: 0,
            // A body table of contents page takes page 1 so it precedes the
            // body in the spine; all section links then target page 2 onward.
            pages: usize::from(toc_page),
            items: if toc_page {
                r#"<item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/>"#.to_owned()
            } else {
                String::new()
            },
            spine: if toc_page {
                r#"<itemref idref="p1"/>"#.to_owned()
            } else {
                String::new()
            },
            nav: String::new(),
            points: String::new(),
            order: 0,
            play_order: 0,
            previous_target: None,
            depth: 1,
            chapter_links: false,
            language,
            author,
            metadata_before_language,
            metadata_after_language,
            cover_png,
            toc_page,
            font,
            element_anchors,
            reader_layout,
            indent_spaces,
            inline_indent,
            paragraph_mode: if merge_lines {
                ParagraphMode::Merge
            } else {
                ParagraphMode::Lines
            },
        };
        output.add("mimetype", "application/epub+zip")?;
        output.add("META-INF/container.xml", CONTAINER)?;
        output.add("EPUB/style.css", &css)?;
        Ok(output)
    }

    fn add(&mut self, path: &str, text: &str) -> Result<(), String> {
        self.add_bytes(path, text.as_bytes())
    }

    fn add_bytes(&mut self, path: &str, bytes: &[u8]) -> Result<(), String> {
        let size = bytes.len() as u64;
        self.bytes += size;
        if size > MAX_PART || self.bytes > MAX_EXPANDED {
            return Err("EPUB 单个文件超过 64 MiB，或累计内容超过 256 MiB。".into());
        }
        let method = if path == "mimetype" || path == "EPUB/cover.png" {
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
        for chunk in bytes.chunks(256 * 1024) {
            (self.progress)("打包 EPUB")?;
            self.zip.write_all(chunk).map_err(|_| ZIP_ERROR)?;
        }
        Ok(())
    }

    pub(super) fn open_link(
        &mut self,
        title: &str,
        chapter: bool,
        children: bool,
    ) -> Result<(), String> {
        let id = self.pages + 1;
        // boko 0.6.0 drops KFX navigation targets that resolve to `<body>`.
        // Conversion copies therefore anchor every target on the first body
        // element; ordinary EPUB output keeps its historical `#start` shape.
        let anchor = if chapter || self.element_anchors {
            "chapter"
        } else {
            "start"
        };
        self.order += 1;
        let k = self.order;
        // A group and its first chapter share one target and NCX play order.
        if self.previous_target != Some((id, anchor)) {
            self.play_order += 1;
            self.previous_target = Some((id, anchor));
        }
        let play = self.play_order;
        write!(
            self.nav,
            r#"<li><a href="p{id}.xhtml#{anchor}">{title}</a>"#
        )
        .unwrap();
        write!(self.points, r#"<navPoint id="n{k}" playOrder="{play}"><navLabel><text>{title}</text></navLabel><content src="p{id}.xhtml#{anchor}"/>"#).unwrap();
        if children {
            self.depth = self.depth.max(2);
            self.nav.push_str("<ol>");
        }
        if self.nav.len() + self.points.len() > 32 * 1024 * 1024 {
            return Err("EPUB 导航目录过大。".into());
        }
        Ok(())
    }

    pub(super) fn close_link(&mut self, children: bool) {
        if children {
            self.nav.push_str("</ol>");
        }
        self.nav.push_str("</li>");
        self.points.push_str("</navPoint>");
    }

    fn page(&mut self, title: &str, content: &str, kind: PageKind) -> Result<(), String> {
        let extras =
            6 + 2 * usize::from(!self.cover_png.is_empty()) + 2 * usize::from(self.font.is_some());
        if self.pages + extras >= MAX_ENTRIES {
            return Err("EPUB 文件数超过 20,000 个。".into());
        }
        self.pages += 1;
        let id = self.pages;
        let language = &self.language;
        let modern = self.reader_layout.modern();
        let namespace = if modern {
            r#" xmlns:epub="http://www.idpf.org/2007/ops""#
        } else {
            ""
        };
        let body = match kind {
            PageKind::Body => {
                if modern {
                    r#" id="start" data-jsg-lines="1" style="text-align:justify""#
                } else {
                    r#" id="start" data-jsg-lines="1""#
                }
            }
            PageKind::Part => {
                if modern {
                    r#" id="start" epub:type="part" data-jsg-lines="1" style="text-align:justify""#
                } else {
                    r#" id="start" data-jsg-lines="1""#
                }
            }
            PageKind::PartTitle => {
                if modern {
                    r#" id="start" epub:type="part" data-jsg-skip="1" style="text-align:justify""#
                } else {
                    r#" id="start" data-jsg-skip="1""#
                }
            }
        };
        let top = if self.chapter_links
            && content.starts_with("<h1")
            && matches!(kind, PageKind::Body)
        {
            if self.toc_page {
                r#"<div data-jsg-nav="1" style="text-align:right"><a href="p1.xhtml#toc">返回目录</a></div>"#
            } else {
                r#"<div data-jsg-nav="1" style="text-align:right"><a href="nav.xhtml#toc">返回目录</a></div>"#
            }
        } else {
            ""
        };
        let html = format!(
            r#"<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"{namespace} xml:lang="{language}" lang="{language}">
<head><title>{title}</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body{body}>{top}{content}</body></html>"#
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

    pub(super) fn section(
        &mut self,
        text: &str,
        title: &str,
        heading: bool,
        part: bool,
    ) -> Result<(), String> {
        if text.is_empty() {
            return Err(INVALID_SPAN.into());
        }
        if self.paragraph_mode == ParagraphMode::Merge {
            return self.section_merged(text, title, heading, part);
        }
        let modern = self.reader_layout.modern();
        let kind = if part { PageKind::Part } else { PageKind::Body };
        let mut html = String::new();
        let styles = layout::styles(text, self.progress)?;
        let mut offset = 0;
        for (i, line) in logical_lines(text).enumerate() {
            if i > 0 && i.is_multiple_of(4096) {
                (self.progress)("打包 EPUB")?;
            }
            if line.len() > 8 * 1024 * 1024 {
                return Err("正文单行超过 8 MiB，请分段后再导出。".into());
            }
            if html.len() >= 1024 * 1024 {
                self.page(title, &html, kind)?;
                html.clear();
            }
            offset += line.len();
            let (eol, bytes) = ending(&text[offset..]);
            offset += bytes;
            let header = i == 0 && heading;
            let anchored = i == 0 && !heading && self.element_anchors;
            let style = styles.get(i).copied().unwrap_or(Style::Plain);
            let content = if modern { trim_modern(line) } else { line };
            if header {
                html.push_str(&heading_open(modern, eol));
                if content.is_empty() {
                    html.push_str("<br/>");
                } else {
                    escape_into(&mut html, content);
                }
                html.push_str("</h1>");
                continue;
            }
            html.push_str(&paragraph_open(
                modern,
                anchored,
                style,
                eol,
                self.inline_indent,
            ));
            if content.is_empty() {
                html.push_str("<br/>");
            } else {
                if modern && style == Style::Plain && self.indent_spaces > 0 {
                    for _ in 0..self.indent_spaces {
                        html.push('\u{3000}');
                    }
                }
                escape_into(&mut html, content);
            }
            html.push_str("</p>");
        }
        self.page(title, &html, kind)
    }

    /// Flushes the paragraph being assembled with this package's indent settings.
    fn flush_merged(
        &mut self,
        html: &mut String,
        paragraph: &mut String,
        style: Style,
        modern: bool,
    ) {
        append_merged_paragraph(
            html,
            paragraph,
            style,
            modern,
            self.indent_spaces,
            self.inline_indent,
        );
    }

    fn section_merged(
        &mut self,
        text: &str,
        title: &str,
        heading: bool,
        part: bool,
    ) -> Result<(), String> {
        let modern = self.reader_layout.modern();
        let kind = if part { PageKind::Part } else { PageKind::Body };
        let mut html = String::new();
        let styles = layout::styles(text, self.progress)?;
        let mut paragraph = String::new();
        let mut paragraph_style = Style::Plain;
        let mut pages = 0usize;
        let mut offset = 0;
        for (i, line) in logical_lines(text).enumerate() {
            if i > 0 && i.is_multiple_of(4096) {
                (self.progress)("打包 EPUB")?;
            }
            if line.len() > 8 * 1024 * 1024 {
                return Err("正文单行超过 8 MiB，请分段后再导出。".into());
            }
            offset += line.len();
            let (eol, bytes) = ending(&text[offset..]);
            offset += bytes;
            let style = styles.get(i).copied().unwrap_or(Style::Plain);
            let content = if modern { trim_modern(line) } else { line };
            if i == 0 && heading {
                self.flush_merged(&mut html, &mut paragraph, paragraph_style, modern);
                html.push_str(&heading_open(modern, eol));
                if content.is_empty() {
                    html.push_str("<br/>");
                } else {
                    escape_into(&mut html, content);
                }
                html.push_str("</h1>");
                continue;
            }
            if content.is_empty() || style != Style::Plain {
                self.flush_merged(&mut html, &mut paragraph, paragraph_style, modern);
                if !content.is_empty() {
                    html.push_str(&paragraph_open(
                        modern,
                        false,
                        style,
                        eol,
                        self.inline_indent,
                    ));
                    escape_into(&mut html, content);
                    html.push_str("</p>");
                }
                if html.len() >= 1024 * 1024 {
                    self.page(title, &html, kind)?;
                    html.clear();
                    pages += 1;
                }
                continue;
            }
            if paragraph.is_empty() {
                paragraph_style = style;
                paragraph.push_str(content);
            } else if starts_paragraph(line)
                || ends_paragraph(paragraph.chars().last().unwrap_or(' '))
            {
                self.flush_merged(&mut html, &mut paragraph, paragraph_style, modern);
                paragraph_style = style;
                paragraph.push_str(content);
            } else {
                let previous = paragraph.chars().last().unwrap_or(' ');
                let next = content.chars().next().unwrap_or(' ');
                if previous.is_ascii_alphanumeric() && next.is_ascii_alphanumeric() {
                    paragraph.push(' ');
                }
                paragraph.push_str(content);
            }
            if html.len() + paragraph.len() >= 1024 * 1024 {
                self.flush_merged(&mut html, &mut paragraph, paragraph_style, modern);
                self.page(title, &html, kind)?;
                html.clear();
                pages += 1;
            }
        }
        self.flush_merged(&mut html, &mut paragraph, paragraph_style, modern);
        if !html.is_empty() || pages == 0 {
            self.page(title, &html, kind)?;
        }
        Ok(())
    }

    pub(super) fn part_title(&mut self, name: &str) -> Result<(), String> {
        // The `id="chapter"` target keeps boko's element-anchor conversion valid
        // if a grouped volume has no lead page of its own.
        let html = format!(
            r#"<section epub:type="part"><h1 id="chapter" style="text-align:center;white-space:normal">{name}</h1></section>"#
        );
        self.page(name, &html, PageKind::PartTitle)
    }

    pub(super) fn finish(mut self, title: &str, identifier: &str) -> Result<Vec<u8>, String> {
        let utc = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| "请检查系统日期。")?;
        let modified = timestamp(utc.as_secs());
        let language = self.language.clone();
        // The readable table of contents lives inside a plain `nav` element:
        // reading systems render it, and the EPUB importer skips navigation
        // markup so a reimported book keeps exactly its body text.
        if self.toc_page {
            let entries = &self.nav;
            let toc = format!(
                r#"<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="{language}" lang="{language}">
<head><title>目录</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body id="toc"><nav class="toc-page"><h1>目录</h1><ol>{entries}</ol></nav></body></html>"#
            );
            self.add("EPUB/p1.xhtml", &toc)?;
        }
        let depth = self.depth;
        let entries = &self.nav;
        let nav = format!(
            r#"<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="{language}" lang="{language}">
<head><title>目录</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body><nav epub:type="toc" id="toc"><h1>目录</h1><ol>{entries}</ol></nav></body></html>"#
        );
        self.add("EPUB/nav.xhtml", &nav)?;
        let points = &self.points;
        let ncx = format!(
            r#"<?xml version="1.0" encoding="utf-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="{language}">
<head><meta name="dtb:uid" content="{identifier}"/><meta name="dtb:depth" content="{depth}"/>
<meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head>
<docTitle><text>{title}</text></docTitle><navMap>{points}</navMap></ncx>"#
        );
        self.add("EPUB/toc.ncx", &ncx)?;
        let author = self
            .author
            .as_deref()
            .map(label)
            .transpose()?
            .map_or_else(String::new, |a| {
                format!(
                    r##"<dc:creator id="creator">{a}</dc:creator><meta refines="#creator" property="role" scheme="marc:relators">aut</meta>"##
                )
            });
        let (font_item, font_license_item) = if let Some(font) = self.font.take() {
            let path = font.path();
            self.add_bytes(&path, &font.bytes)?;
            self.add("EPUB/fonts/OFL.txt", OFL_TEXT)?;
            (
                font.manifest_item(),
                r#"<item id="font-license" href="fonts/OFL.txt" media-type="text/plain"/>"#
                    .to_owned(),
            )
        } else {
            (String::new(), String::new())
        };
        let (cover_item, cover_meta, cover_spine) = if self.cover_png.is_empty() {
            (String::new(), String::new(), String::new())
        } else {
            let cover_bytes = std::mem::take(&mut self.cover_png);
            self.add_bytes("EPUB/cover.png", &cover_bytes)?;
            let cover_html = format!(
                r#"<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="{language}" lang="{language}">
<head><title>封面</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body id="cover" data-jsg-skip="1" style="margin:0;text-align:center"><div style="text-align:center;margin:0;padding:0"><img src="cover.png" alt="封面" style="max-width:100%;max-height:100%"/></div></body></html>"#
            );
            self.add("EPUB/cover.xhtml", &cover_html)?;
            (
                r#"<item id="cover-image" href="cover.png" media-type="image/png" properties="cover-image"/><item id="cover-page" href="cover.xhtml" media-type="application/xhtml+xml"/>"#.to_owned(),
                r#"<meta name="cover" content="cover-image"/>"#.to_owned(),
                r#"<itemref idref="cover-page"/>"#.to_owned(),
            )
        };
        let before = &self.metadata_before_language;
        let after = &self.metadata_after_language;
        let items = &self.items;
        if self.chapter_links && !self.toc_page {
            self.spine.push_str(r#"<itemref idref="nav" linear="no"/>"#);
        }
        let spine = &self.spine;
        let opf = format!(
            r#"<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="uid" version="3.0" xml:lang="{language}">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:identifier id="uid">{identifier}</dc:identifier><dc:title>{title}</dc:title>{author}{before}<dc:language>{language}</dc:language>{after}
<meta property="dcterms:modified">{modified}</meta>{cover_meta}</metadata>
<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
<item id="style" href="style.css" media-type="text/css"/>{font_item}{font_license_item}{items}{cover_item}</manifest>
<spine toc="ncx">{cover_spine}{spine}</spine></package>"#
        );
        self.add("EPUB/package.opf", &opf)?;
        let bytes = self.zip.finish().map_err(|_| ZIP_ERROR)?.into_inner();
        if bytes.len() as u64 > MAX_ARCHIVE {
            return Err(LIMIT.into());
        }
        Ok(bytes)
    }
}
