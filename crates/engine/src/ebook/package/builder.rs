//! EPUB archive writer and navigation builder.

use std::collections::{HashMap, HashSet};
use std::fmt::Write as _;
use std::io::{Cursor, Write as _};
use std::time::{SystemTime, UNIX_EPOCH};

use zip::{CompressionMethod, ZipWriter, write::SimpleFileOptions};

use super::super::layout::{self, Style};
use super::super::{
    IMAGE_TOKEN, ImageKind, LIMIT, MAX_ARCHIVE, MAX_ENTRIES, MAX_EXPANDED, MAX_PART,
};
use super::metadata::{escape_into, label, timestamp};
use super::presentation::{
    FontAsset, PageKind, ParagraphMode, Presentation, ReaderLayout, heading_open, paragraph_open,
    trim_modern,
};
use super::{ExportImageToken, INVALID_SPAN, RichExtras, ending};
use crate::api::DesktopPlan;
use crate::ebook::rich::{BlockStyle, LineStyle, TABLE_CELL_SEP, flatten_line_spans};
use crate::source_outline::NavItem;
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
    image_items: String,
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
    cover: Option<(Vec<u8>, ImageKind)>,
    toc_page: bool,
    font: Option<FontAsset>,
    element_anchors: bool,
    pub(super) reader_layout: ReaderLayout,
    indent_spaces: usize,
    inline_indent: bool,
    paragraph_mode: ParagraphMode,
    preserve_lines: bool,
    custom_nav: bool,
    nav_items: Vec<NavItem>,
    tokens: Vec<ExportImageToken>,
    token_cursor: usize,
    anchor_lines: HashSet<usize>,
    toc_anchors: HashMap<usize, Vec<usize>>,
    pending_lines: Vec<usize>,
    line_pages: HashMap<usize, usize>,
    image_count: usize,
    line_styles: &'a [LineStyle],
    preserve_source_css: bool,
    link_target_lines: HashSet<usize>,
    buffered_pages: Vec<(usize, String)>,
}

struct ListFrame {
    ordered: bool,
    li_open: bool,
}

#[derive(Default)]
struct RichBlockState {
    lists: Vec<ListFrame>,
    quote_open: bool,
    table_open: bool,
}

impl RichBlockState {
    fn close_lists(&mut self, html: &mut String) {
        while let Some(frame) = self.lists.pop() {
            if frame.li_open {
                html.push_str("</li>");
            }
            html.push_str(if frame.ordered { "</ol>" } else { "</ul>" });
        }
    }

    fn close_quote(&mut self, html: &mut String) {
        if self.quote_open {
            html.push_str("</blockquote>");
            self.quote_open = false;
        }
    }

    fn close_table(&mut self, html: &mut String) {
        if self.table_open {
            html.push_str("</table>");
            self.table_open = false;
        }
    }

    fn close_all(&mut self, html: &mut String) {
        self.close_lists(html);
        if self.quote_open {
            html.push_str("</blockquote>");
            self.quote_open = false;
        }
        if self.table_open {
            html.push_str("</table>");
            self.table_open = false;
        }
    }

    fn list_item(&mut self, html: &mut String, ordered: bool, depth: usize, li_class: &str) {
        self.close_quote(html);
        self.close_table(html);
        let target = depth.clamp(1, 16).min(self.lists.len() + 1).max(1);
        while self.lists.len() > target {
            if let Some(frame) = self.lists.pop() {
                if frame.li_open {
                    html.push_str("</li>");
                }
                html.push_str(if frame.ordered { "</ol>" } else { "</ul>" });
            }
        }
        if self.lists.len() == target
            && self.lists.last().is_some_and(|f| f.ordered != ordered)
            && let Some(frame) = self.lists.pop()
        {
            if frame.li_open {
                html.push_str("</li>");
            }
            html.push_str(if frame.ordered { "</ol>" } else { "</ul>" });
        }
        while self.lists.len() < target {
            html.push_str(if ordered { "<ol>" } else { "<ul>" });
            self.lists.push(ListFrame {
                ordered,
                li_open: false,
            });
        }
        if let Some(top) = self.lists.last_mut() {
            if top.li_open {
                html.push_str("</li>");
            }
            html.push_str("<li");
            html.push_str(li_class);
            html.push('>');
            top.li_open = true;
        }
    }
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

fn image_paragraph_open(modern: bool, id: &str, eol: &str) -> String {
    let _ = modern;
    format!(
        r#"<p{id} class="jsg-image" style="margin:.6em 0;text-align:center;text-indent:0;white-space:normal" data-eol="{eol}">"#
    )
}

fn collect_anchor_lines(
    items: &[NavItem],
    out: &mut HashSet<usize>,
    toc_anchors: &mut HashMap<usize, Vec<usize>>,
    counter: &mut usize,
) {
    for item in items {
        *counter += 1;
        out.insert(item.line);
        toc_anchors.entry(item.line).or_default().push(*counter);
        collect_anchor_lines(&item.children, out, toc_anchors, counter);
    }
}

impl<'a> Package<'a> {
    #[allow(clippy::too_many_arguments, clippy::too_many_lines)]
    pub(super) fn new(
        progress: &'a mut Progress<'a>,
        plan: Option<&DesktopPlan>,
        element_anchors: bool,
        rich: Option<&'a RichExtras>,
        preserve_lines: bool,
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
        } = Presentation::from_plan(plan, rich.map_or("", |r| r.source_css.as_str()))?;
        let cover = if cover_png.is_empty() {
            rich.and_then(|r| r.cover.clone())
        } else {
            Some((cover_png, ImageKind::Png))
        };
        let custom_nav = rich.is_some_and(|r| r.nav.is_some());
        let nav_items = rich.and_then(|r| r.nav.clone()).unwrap_or_default();
        let mut anchor_lines = HashSet::new();
        let mut toc_anchors = HashMap::new();
        let mut toc_counter = 0;
        collect_anchor_lines(
            &nav_items,
            &mut anchor_lines,
            &mut toc_anchors,
            &mut toc_counter,
        );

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
            image_items: String::new(),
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
            cover,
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
            preserve_lines,
            custom_nav,
            nav_items,
            tokens: rich.map_or_else(Vec::new, |r| {
                r.tokens
                    .iter()
                    .map(|t| ExportImageToken {
                        href: t.href.clone(),
                        alt: t.alt.clone(),
                    })
                    .collect()
            }),
            token_cursor: 0,
            anchor_lines,
            toc_anchors,
            pending_lines: Vec::new(),
            line_pages: HashMap::new(),
            image_count: 0,
            line_styles: rich.map_or(&[], |r| r.line_styles.as_slice()),
            preserve_source_css: rich.is_some_and(|r| r.preserve_source_css),
            link_target_lines: rich.map_or_else(HashSet::new, |r| {
                let total = r.line_styles.len();
                r.line_styles
                    .iter()
                    .flat_map(|s| s.spans.iter())
                    .filter_map(|sp| sp.link_line)
                    .filter(|&t| t >= 1 && t <= total)
                    .collect()
            }),
            buffered_pages: Vec::new(),
        };
        output.add("mimetype", "application/epub+zip")?;
        output.add("META-INF/container.xml", CONTAINER)?;
        output.add("EPUB/style.css", &css)?;
        if let Some(images) = rich.map(|r| r.images.as_slice()) {
            output.image_count = images.len();
            for (i, image) in images.iter().enumerate() {
                let path = format!("EPUB/images/{}", image.name);
                output.add_bytes(&path, &image.bytes)?;
                write!(
                    output.image_items,
                    r#"<item id="img{i}" href="images/{}" media-type="{}"/>"#,
                    image.name,
                    image.kind.mime_type()
                )
                .unwrap();
            }
        }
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
        let method = if path == "mimetype"
            || path.starts_with("EPUB/cover.")
            || path.starts_with("EPUB/images/")
        {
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
        if self.custom_nav {
            return Ok(());
        }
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
        if self.custom_nav {
            return;
        }
        if children {
            self.nav.push_str("</ol>");
        }
        self.nav.push_str("</li>");
        self.points.push_str("</navPoint>");
    }

    fn write_nav_tree(&mut self, items: &[NavItem], depth: u8) -> Result<(), String> {
        self.depth = self.depth.max(depth);
        for item in items {
            let title = label(&item.label)?;
            self.order += 1;
            let k = self.order;
            // 每个目录项使用独立锚点，避免分组项与子项同落点时 NCX 出现不同 playOrder 指向同一 src。
            let href = if let Some(&p) = self.line_pages.get(&item.line) {
                format!("p{p}.xhtml#jsg-toc-{k}")
            } else {
                // 锚点行若落在极特殊空页上，退到最近已记录页或正文首页的 `#start`。
                let fallback = self
                    .line_pages
                    .iter()
                    .min_by_key(|(line, _)| line.abs_diff(item.line))
                    .map_or(self.pages.max(1), |(_, &p)| p);
                format!("p{fallback}.xhtml#start")
            };
            self.play_order += 1;
            let play = self.play_order;
            write!(self.nav, r#"<li><a href="{href}">{title}</a>"#).unwrap();
            write!(
                self.points,
                r#"<navPoint id="n{k}" playOrder="{play}"><navLabel><text>{title}</text></navLabel><content src="{href}"/>"#
            )
            .unwrap();
            if !item.children.is_empty() {
                self.nav.push_str("<ol>");
                self.write_nav_tree(&item.children, depth + 1)?;
                self.nav.push_str("</ol>");
            }
            self.nav.push_str("</li>");
            self.points.push_str("</navPoint>");
        }
        if self.nav.len() + self.points.len() > 32 * 1024 * 1024 {
            return Err("EPUB 导航目录过大。".into());
        }
        Ok(())
    }

    fn line_anchors(&mut self, line_no: usize) -> String {
        let toc = self.anchor_lines.contains(&line_no);
        let link = self.link_target_lines.contains(&line_no);
        if !toc && !link {
            return String::new();
        }
        self.pending_lines.push(line_no);
        let mut out = String::new();
        if let Some(ids) = self.toc_anchors.get(&line_no) {
            for id in ids {
                write!(out, r#"<span id="jsg-toc-{id}"></span>"#).unwrap();
            }
        }
        if link {
            write!(out, r#"<span id="jsg-link-{line_no}"></span>"#).unwrap();
        }
        out
    }

    fn push_img(html: &mut String, token: &ExportImageToken) -> Result<(), String> {
        let alt = label(&token.alt)?;
        write!(
            html,
            r#"<img src="{}" alt="{alt}" style="max-width:100%;height:auto;"/>"#,
            token.href
        )
        .unwrap();
        Ok(())
    }

    fn render_inline(&mut self, html: &mut String, content: &str) -> Result<(), String> {
        let mut first = true;
        for segment in content.split(IMAGE_TOKEN) {
            if !first {
                if let Some(token) = self.tokens.get(self.token_cursor) {
                    self.token_cursor += 1;
                    Self::push_img(html, token)?;
                } else {
                    html.push_str("〔插图〕");
                }
            }
            first = false;
            let mut lines = segment.split('\u{2028}').peekable();
            while let Some(part) = lines.next() {
                escape_into(html, part);
                if lines.peek().is_some() {
                    html.push_str("<br/>");
                }
            }
        }
        Ok(())
    }

    fn render_inline_styled(
        &mut self,
        html: &mut String,
        content: &str,
        style: Option<&LineStyle>,
        base_offset: usize,
    ) -> Result<(), String> {
        let Some(style) = style else {
            return self.render_inline(html, content);
        };
        let flat = flatten_line_spans(Some(style), content, base_offset, self.preserve_source_css);
        if flat.is_empty() {
            return Ok(());
        }
        if flat.len() == 1
            && !flat[0].bold
            && !flat[0].italic
            && flat[0].link_line.is_none()
            && flat[0].classes.is_empty()
        {
            return self.render_inline(html, content);
        }
        for seg in &flat {
            let slice = content.get(seg.start..seg.end).unwrap_or("");
            let mut inner = String::new();
            self.render_inline(&mut inner, slice)?;
            let mut wrapped = String::with_capacity(inner.len() + 80);
            if let Some(target) = seg.link_line {
                if seg.noteref {
                    write!(
                        wrapped,
                        r#"<a href="jsg-target:{target}" epub:type="noteref">"#
                    )
                    .unwrap();
                } else {
                    write!(wrapped, r#"<a href="jsg-target:{target}">"#).unwrap();
                }
            }
            if !seg.classes.is_empty() {
                write!(wrapped, r#"<span class="{}">"#, seg.classes).unwrap();
            }
            if seg.bold {
                wrapped.push_str("<strong>");
            }
            if seg.italic {
                wrapped.push_str("<em>");
            }
            wrapped.push_str(&inner);
            if seg.italic {
                wrapped.push_str("</em>");
            }
            if seg.bold {
                wrapped.push_str("</strong>");
            }
            if !seg.classes.is_empty() {
                wrapped.push_str("</span>");
            }
            if seg.link_line.is_some() {
                wrapped.push_str("</a>");
            }
            html.push_str(&wrapped);
        }
        Ok(())
    }

    fn class_attr(&self, classes: &str) -> String {
        if !self.preserve_source_css || classes.is_empty() {
            return String::new();
        }
        format!(r#" class="{classes}""#)
    }

    fn rich_p_open(&self, modern: bool, eol: &str, center: bool, classes: &str) -> String {
        let cls = self.class_attr(classes);
        if center {
            if modern {
                format!(
                    r#"<p{cls} style="text-align:center;text-indent:0;white-space:normal;overflow-wrap:break-word" data-eol="{eol}">"#
                )
            } else {
                format!(r#"<p{cls} style="text-align:center;text-indent:0" data-eol="{eol}">"#)
            }
        } else if modern {
            format!(
                r#"<p{cls} style="text-align:justify;text-justify:inter-ideograph;white-space:normal;word-break:normal;line-break:strict" data-eol="{eol}">"#
            )
        } else {
            format!(r#"<p{cls} data-eol="{eol}">"#)
        }
    }

    #[allow(clippy::too_many_arguments, clippy::too_many_lines)]
    fn emit_rich_line(
        &mut self,
        html: &mut String,
        line: &str,
        content: &str,
        trim_offset: usize,
        line_style: Option<&LineStyle>,
        layout_style: Style,
        abs_line: usize,
        modern: bool,
        eol: &str,
        is_heading: bool,
        anchored: bool,
        blocks: &mut RichBlockState,
    ) -> Result<(), String> {
        if line == IMAGE_TOKEN {
            blocks.close_all(html);
            let id = if anchored { r#" id="chapter""# } else { "" };
            html.push_str(&image_paragraph_open(modern, id, eol));
            html.push_str(&self.line_anchors(abs_line));
            self.render_inline(html, line)?;
            html.push_str("</p>");
            return Ok(());
        }
        if is_heading {
            blocks.close_all(html);
            html.push_str(&heading_open(modern, eol));
            html.push_str(&self.line_anchors(abs_line));
            if content.is_empty() {
                if self.preserve_lines {
                    html.push_str("<br/>");
                }
            } else {
                self.render_inline_styled(html, content, line_style, trim_offset)?;
            }
            html.push_str("</h1>");
            return Ok(());
        }
        let default_style = LineStyle::default();
        let ls = line_style.unwrap_or(&default_style);
        if ls.footnote {
            blocks.close_all(html);
            let cls = self.class_attr(&ls.classes);
            write!(html, r#"<aside epub:type="footnote"{cls}>"#).unwrap();
            html.push_str(&self.rich_p_open(modern, eol, false, ""));
            html.push_str(&self.line_anchors(abs_line));
            self.render_inline_styled(html, content, line_style, trim_offset)?;
            html.push_str("</p></aside>");
            return Ok(());
        }
        match &ls.block {
            BlockStyle::TableRow { header } => {
                blocks.close_lists(html);
                blocks.close_quote(html);
                if !blocks.table_open {
                    html.push_str(
                        r#"<table style="width:100%;border-collapse:collapse;margin:.6em 0">"#,
                    );
                    blocks.table_open = true;
                }
                html.push_str("<tr>");
                let tag = if *header { "th" } else { "td" };
                let cell_style = r#" style="border:1px solid #888;padding:.3em .5em;vertical-align:top;white-space:normal;overflow-wrap:break-word""#;
                let mut cursor = 0usize;
                let parts: Vec<&str> = line.split(TABLE_CELL_SEP).collect();
                for (ci, cell) in parts.iter().enumerate() {
                    let cell_start = cursor;
                    cursor += cell.len() + TABLE_CELL_SEP.len();
                    write!(html, "<{tag}{cell_style}>").unwrap();
                    if ci == 0 {
                        html.push_str(&self.line_anchors(abs_line));
                    }
                    if !cell.is_empty() {
                        self.render_inline_styled(html, cell, line_style, cell_start)?;
                    }
                    write!(html, "</{tag}>").unwrap();
                }
                html.push_str("</tr>");
                Ok(())
            }
            BlockStyle::List { ordered, depth } => {
                let li_cls = self.class_attr(&ls.classes);
                blocks.list_item(html, *ordered, *depth, &li_cls);
                html.push_str(&self.line_anchors(abs_line));
                self.render_inline_styled(html, content, line_style, trim_offset)?;
                Ok(())
            }
            BlockStyle::Quote => {
                blocks.close_lists(html);
                blocks.close_table(html);
                if !blocks.quote_open {
                    html.push_str(r#"<blockquote style="margin:.5em 1.2em">"#);
                    blocks.quote_open = true;
                }
                html.push_str(&self.rich_p_open(modern, eol, false, &ls.classes));
                html.push_str(&self.line_anchors(abs_line));
                self.render_inline_styled(html, content, line_style, trim_offset)?;
                html.push_str("</p>");
                Ok(())
            }
            BlockStyle::Center => {
                blocks.close_all(html);
                html.push_str(&self.rich_p_open(modern, eol, true, &ls.classes));
                html.push_str(&self.line_anchors(abs_line));
                self.render_inline_styled(html, content, line_style, trim_offset)?;
                html.push_str("</p>");
                Ok(())
            }
            BlockStyle::Normal => {
                blocks.close_all(html);
                if ls.classes.is_empty() || !self.preserve_source_css {
                    html.push_str(&paragraph_open(
                        modern,
                        anchored,
                        layout_style,
                        eol,
                        self.inline_indent,
                    ));
                } else {
                    html.push_str(&self.rich_p_open(modern, eol, false, &ls.classes));
                }
                html.push_str(&self.line_anchors(abs_line));
                if content.is_empty() {
                    if self.preserve_lines {
                        html.push_str("<br/>");
                    }
                } else {
                    if modern && layout_style == Style::Plain && self.indent_spaces > 0 {
                        for _ in 0..self.indent_spaces {
                            html.push('\u{3000}');
                        }
                    }
                    self.render_inline_styled(html, content, line_style, trim_offset)?;
                }
                html.push_str("</p>");
                Ok(())
            }
        }
    }

    fn rewrite_page_links(&self, html: String) -> String {
        const PREFIX: &str = "href=\"jsg-target:";
        if !html.contains(PREFIX) {
            return html;
        }
        let mut out = String::with_capacity(html.len() + 256);
        let mut rest = html.as_str();
        while let Some(pos) = rest.find(PREFIX) {
            out.push_str(&rest[..pos]);
            let after = &rest[pos + PREFIX.len()..];
            let Some(end) = after.find('"') else {
                out.push_str(&rest[pos..]);
                return out;
            };
            let digits = &after[..end];
            let resolved = digits
                .parse::<usize>()
                .ok()
                .and_then(|line| self.line_pages.get(&line).copied());
            match resolved {
                Some(page) => write!(out, r#"href="p{page}.xhtml#jsg-link-{digits}""#).unwrap(),
                None => out.push_str("href=\"#start\""),
            }
            rest = &after[end + 1..];
        }
        out.push_str(rest);
        out
    }

    fn page(&mut self, title: &str, content: &str, kind: PageKind) -> Result<(), String> {
        let extras = 6
            + self.image_count
            + 2 * usize::from(self.cover.is_some())
            + 2 * usize::from(self.font.is_some());
        if self.pages + extras >= MAX_ENTRIES {
            return Err(format!("EPUB 文件数超过 {MAX_ENTRIES} 个。"));
        }
        self.pages += 1;
        let id = self.pages;
        for line in self.pending_lines.drain(..) {
            self.line_pages.entry(line).or_insert(id);
        }
        let language = &self.language;
        let modern = self.reader_layout.modern();
        let namespace = if modern || content.contains("epub:type=") {
            r#" xmlns:epub="http://www.idpf.org/2007/ops""#
        } else {
            ""
        };
        let mut body = String::from(r#" id="start""#);
        if kind != PageKind::Body && modern {
            body.push_str(r#" epub:type="part""#);
        }
        if kind == PageKind::PartTitle {
            body.push_str(r#" data-jsg-skip="1""#);
        } else if self.preserve_lines {
            body.push_str(r#" data-jsg-lines="1""#);
        }
        if modern {
            body.push_str(r#" style="text-align:justify""#);
        }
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
        self.buffered_pages.push((id, html));
        write!(
            self.items,
            r#"<item id="p{id}" href="p{id}.xhtml" media-type="application/xhtml+xml"/>"#
        )
        .unwrap();
        write!(self.spine, r#"<itemref idref="p{id}"/>"#).unwrap();
        Ok(())
    }

    #[allow(clippy::too_many_lines)]
    pub(super) fn section(
        &mut self,
        text: &str,
        title: &str,
        heading: bool,
        part: bool,
        start_line: usize,
    ) -> Result<(), String> {
        if text.is_empty() {
            return Err(INVALID_SPAN.into());
        }
        if self.paragraph_mode == ParagraphMode::Merge {
            return self.section_merged(text, title, heading, part, start_line);
        }
        let modern = self.reader_layout.modern();
        let kind = if part { PageKind::Part } else { PageKind::Body };
        let mut html = String::new();
        let styles = layout::styles(text, self.progress)?;
        let mut blocks = RichBlockState::default();
        let mut offset = 0;
        for (i, line) in logical_lines(text).enumerate() {
            if i > 0 && i.is_multiple_of(4096) {
                (self.progress)("打包 EPUB")?;
            }
            if line.len() > 8 * 1024 * 1024 {
                return Err("正文单行超过 8 MiB，请分段后再导出。".into());
            }
            if html.len() >= 1024 * 1024 {
                blocks.close_all(&mut html);
                self.page(title, &html, kind)?;
                html.clear();
            }
            offset += line.len();
            let (eol, bytes) = ending(&text[offset..]);
            offset += bytes;
            let header = i == 0 && heading;
            let anchored = header || (i == 0 && self.element_anchors);
            let abs_line = start_line + i;
            let style = styles.get(i).copied().unwrap_or(Style::Plain);
            let content = if modern { trim_modern(line) } else { line };
            let trim_offset = if modern {
                line.len() - line.trim_start_matches([' ', '\t', '\u{3000}']).len()
            } else {
                0
            };
            let line_style = self.line_style_at(abs_line).cloned();
            self.emit_rich_line(
                &mut html,
                line,
                content,
                trim_offset,
                line_style.as_ref(),
                style,
                abs_line,
                modern,
                eol,
                header,
                anchored,
                &mut blocks,
            )?;
        }
        blocks.close_all(&mut html);
        self.page(title, &html, kind)
    }

    fn line_style_at(&self, line_no: usize) -> Option<&LineStyle> {
        if line_no == 0 {
            None
        } else {
            self.line_styles.get(line_no - 1)
        }
    }

    fn flush_rich_paragraph(
        &mut self,
        html: &mut String,
        paragraph: &mut String,
        anchor_ids: &mut Vec<usize>,
        style: Style,
        modern: bool,
        eol: &str,
    ) {
        if paragraph.is_empty() {
            return;
        }
        html.push_str(&paragraph_open(
            modern,
            false,
            style,
            eol,
            self.inline_indent,
        ));
        for line_no in anchor_ids.drain(..) {
            html.push_str(&self.line_anchors(line_no));
        }
        if modern && style == Style::Plain && self.indent_spaces > 0 {
            for _ in 0..self.indent_spaces {
                html.push('\u{3000}');
            }
        }
        let pending = std::mem::take(paragraph);
        // paragraph 文本已经过转义，直接追加，避免重复转义标签或 <img>。
        html.push_str(&pending);
        html.push_str("</p>");
    }

    #[allow(clippy::too_many_lines)]
    fn section_merged(
        &mut self,
        text: &str,
        title: &str,
        heading: bool,
        part: bool,
        start_line: usize,
    ) -> Result<(), String> {
        let modern = self.reader_layout.modern();
        let kind = if part { PageKind::Part } else { PageKind::Body };
        let mut html = String::new();
        let styles = layout::styles(text, self.progress)?;
        let mut paragraph = String::new();
        let mut paragraph_ids: Vec<usize> = Vec::new();
        let mut paragraph_style = Style::Plain;
        let mut paragraph_eol = "n";
        let mut pages = 0usize;
        let mut blocks = RichBlockState::default();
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
            let abs_line = start_line + i;
            let content = if modern { trim_modern(line) } else { line };
            let trim_offset = if modern {
                line.len() - line.trim_start_matches([' ', '\t', '\u{3000}']).len()
            } else {
                0
            };
            let line_style = self.line_style_at(abs_line).cloned();
            let rich_style = line_style.as_ref().is_some_and(|s| {
                s.footnote
                    || s.block != BlockStyle::Normal
                    || !s.spans.is_empty()
                    || (self.preserve_source_css && !s.classes.is_empty())
            });
            // 图片、软换行、内联富样式与特殊块结构独立成段，绝不与普通行合并。
            let hard_line = line == IMAGE_TOKEN
                || line.contains(IMAGE_TOKEN)
                || line.contains('\u{2028}')
                || rich_style
                || (i == 0 && heading);
            if hard_line {
                self.flush_rich_paragraph(
                    &mut html,
                    &mut paragraph,
                    &mut paragraph_ids,
                    paragraph_style,
                    modern,
                    paragraph_eol,
                );
                let anchored = if line == IMAGE_TOKEN {
                    i == 0 && (heading || self.element_anchors)
                } else {
                    false
                };
                self.emit_rich_line(
                    &mut html,
                    line,
                    content,
                    trim_offset,
                    line_style.as_ref(),
                    style,
                    abs_line,
                    modern,
                    eol,
                    i == 0 && heading,
                    anchored,
                    &mut blocks,
                )?;
            } else if content.is_empty() || style != Style::Plain {
                self.flush_rich_paragraph(
                    &mut html,
                    &mut paragraph,
                    &mut paragraph_ids,
                    paragraph_style,
                    modern,
                    paragraph_eol,
                );
                blocks.close_all(&mut html);
                if !content.is_empty() {
                    html.push_str(&paragraph_open(
                        modern,
                        false,
                        style,
                        eol,
                        self.inline_indent,
                    ));
                    html.push_str(&self.line_anchors(abs_line));
                    self.render_inline(&mut html, content)?;
                    html.push_str("</p>");
                } else if self.anchor_lines.contains(&abs_line)
                    || self.link_target_lines.contains(&abs_line)
                {
                    html.push_str(&paragraph_open(
                        modern,
                        false,
                        style,
                        eol,
                        self.inline_indent,
                    ));
                    html.push_str(&self.line_anchors(abs_line));
                    html.push_str("</p>");
                }
            } else {
                blocks.close_all(&mut html);
                if paragraph.is_empty() {
                    paragraph_style = style;
                    paragraph_eol = eol;
                }
                let new_para = !paragraph.is_empty()
                    && (starts_paragraph(line)
                        || ends_paragraph(paragraph.chars().last().unwrap_or(' ')));
                if new_para {
                    self.flush_rich_paragraph(
                        &mut html,
                        &mut paragraph,
                        &mut paragraph_ids,
                        paragraph_style,
                        modern,
                        paragraph_eol,
                    );
                    paragraph_style = style;
                    paragraph_eol = eol;
                }
                if !paragraph.is_empty() {
                    let previous = paragraph.chars().last().unwrap_or(' ');
                    let next = content.chars().next().unwrap_or(' ');
                    if previous.is_ascii_alphanumeric() && next.is_ascii_alphanumeric() {
                        paragraph.push(' ');
                    }
                }
                escape_into(&mut paragraph, content);
                if self.anchor_lines.contains(&abs_line)
                    || self.link_target_lines.contains(&abs_line)
                {
                    paragraph_ids.push(abs_line);
                }
            }
            if html.len() >= 1024 * 1024 {
                self.flush_rich_paragraph(
                    &mut html,
                    &mut paragraph,
                    &mut paragraph_ids,
                    paragraph_style,
                    modern,
                    paragraph_eol,
                );
                blocks.close_all(&mut html);
                self.page(title, &html, kind)?;
                html.clear();
                pages += 1;
            }
        }
        self.flush_rich_paragraph(
            &mut html,
            &mut paragraph,
            &mut paragraph_ids,
            paragraph_style,
            modern,
            paragraph_eol,
        );
        blocks.close_all(&mut html);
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

    #[allow(clippy::too_many_lines)]
    pub(super) fn finish(mut self, title: &str, identifier: &str) -> Result<Vec<u8>, String> {
        let utc = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|_| "请检查系统日期。")?;
        let buffered = std::mem::take(&mut self.buffered_pages);
        for (id, page_html) in buffered {
            let rewritten = self.rewrite_page_links(page_html);
            self.add(&format!("EPUB/p{id}.xhtml"), &rewritten)?;
        }
        let modified = timestamp(utc.as_secs());
        let language = self.language.clone();
        if self.custom_nav {
            self.nav.clear();
            self.points.clear();
            self.order = 0;
            self.play_order = 0;
            self.depth = 1;
            let items = std::mem::take(&mut self.nav_items);
            self.write_nav_tree(&items, 1)?;
        }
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
        let (cover_item, cover_meta, cover_spine) = if let Some((cover_bytes, kind)) =
            self.cover.take()
        {
            let ext = kind.extension();
            let mime = kind.mime_type();
            let file_name = format!("cover.{ext}");
            let zip_path = format!("EPUB/{file_name}");
            self.add_bytes(&zip_path, &cover_bytes)?;
            let cover_html = format!(
                r#"<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="{language}" lang="{language}">
<head><title>封面</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body id="cover" data-jsg-skip="1" style="margin:0;text-align:center"><div style="text-align:center;margin:0;padding:0"><img src="{file_name}" alt="封面" style="max-width:100%;max-height:100%"/></div></body></html>"#
            );
            self.add("EPUB/cover.xhtml", &cover_html)?;
            (
                format!(
                    r#"<item id="cover-image" href="{file_name}" media-type="{mime}" properties="cover-image"/><item id="cover-page" href="cover.xhtml" media-type="application/xhtml+xml"/>"#
                ),
                r#"<meta name="cover" content="cover-image"/>"#.to_owned(),
                r#"<itemref idref="cover-page"/>"#.to_owned(),
            )
        } else {
            (String::new(), String::new(), String::new())
        };
        let before = &self.metadata_before_language;
        let after = &self.metadata_after_language;
        let items = format!("{}{}", self.items, self.image_items);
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
