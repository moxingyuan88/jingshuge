//! Read only package parts named by the spine or the main Word relationship.
use std::collections::HashMap;
use std::sync::LazyLock;

use regex::Regex;
use roxmltree::Node;

use super::{Archive, MAX_DEPTH, MAX_ENTRIES, MAX_TEXT, part, xml};

type Element<'a> = Node<'a, 'a>;

fn child<'a>(node: Element<'a>, name: &str) -> Result<Element<'a>, String> {
    node.children()
        .find(|n| n.has_tag_name(name))
        .ok_or_else(|| format!("电子书缺少 {name} 节点。"))
}

fn attr<'a>(node: Element<'a>, name: &str) -> Result<&'a str, String> {
    node.attribute(name)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| format!("电子书缺少 {name} 属性。"))
}

#[derive(Default)]
struct Text(String, usize, usize);

type PageLabels = HashMap<String, (String, bool)>;

impl Text {
    fn push(&mut self, s: &str) -> Result<(), String> {
        if self.0.len().saturating_add(s.len()) > MAX_TEXT {
            return Err("电子书提取文字超过 128 MiB。".into());
        }
        self.0.push_str(s);
        Ok(())
    }

    fn boundary(&mut self) -> Result<(), String> {
        if !self.0.is_empty() && !self.0.ends_with('\n') {
            self.push("\n")?;
        }
        Ok(())
    }
}

fn metadata(root: Element<'_>, info: &mut super::SourceInfo) {
    let field = |name: &str, limit: usize| {
        root.children()
            .find(|n| n.has_tag_name(name))
            .and_then(|n| n.text())
            .map(str::trim)
            .filter(|s| !s.is_empty() && s.len() <= limit)
            .map(str::to_owned)
    };
    info.title = field("title", 384);
    info.author = field("creator", 384);
    info.publisher = field("publisher", 256);
    info.description = field("description", 4096);
}

fn read_cover(archive: &mut Archive, root: Element<'_>, dir: &str, info: &mut super::SourceInfo) {
    let legacy = root
        .descendants()
        .find(|n| n.has_tag_name("meta") && n.attribute("name") == Some("cover"))
        .and_then(|n| n.attribute("content"));
    let item = root.descendants().find(|n| {
        n.has_tag_name("item")
            && (n
                .attribute("properties")
                .is_some_and(|p| p.split_whitespace().any(|v| v == "cover-image"))
                || (legacy.is_some() && n.attribute("id") == legacy))
    });
    if let Some(href) = item.and_then(|n| n.attribute("href"))
        && let Ok(path) = part(dir, href)
        && archive
            .zip
            .by_name(&path)
            .is_ok_and(|f| f.size() <= 16 * 1024 * 1024)
        && let Ok(bytes) = archive.bytes(&path)
        && super::package::valid_png(&bytes)
    {
        info.cover = bytes;
    }
}

fn navigation(
    archive: &mut Archive,
    manifest: Element<'_>,
    dir: &str,
) -> HashMap<String, PageLabels> {
    let mut labels = HashMap::<String, PageLabels>::new();
    let mut files: Vec<_> = manifest
        .children()
        .filter(|n| n.has_tag_name("item"))
        .collect();
    files.sort_by_key(|n| n.attribute("media-type") == Some("application/x-dtbncx+xml"));
    for item in files {
        let ncx = item.attribute("media-type") == Some("application/x-dtbncx+xml");
        if !ncx
            && !item
                .attribute("properties")
                .is_some_and(|p| p.split_whitespace().any(|v| v == "nav"))
        {
            continue;
        }
        let Ok(path) = part(dir, item.attribute("href").unwrap_or("")) else {
            continue;
        };
        let Ok(source) = archive.read(&path) else {
            continue;
        };
        let Ok(doc) = xml(&source) else {
            continue;
        };
        let base = path.rsplit_once('/').map_or("", |p| p.0);
        for n in doc
            .descendants()
            .filter(|n| n.has_tag_name(if ncx { "navPoint" } else { "li" }))
            .take(MAX_ENTRIES)
        {
            let Ok(link) = child(n, if ncx { "content" } else { "a" }) else {
                continue;
            };
            let Some(href) = link.attribute(if ncx { "src" } else { "href" }) else {
                continue;
            };
            let Ok(target) = part(base, href) else {
                continue;
            };
            if !ncx
                && !n.ancestors().any(|a| {
                    a.has_tag_name("nav")
                        && a.attribute(("http://www.idpf.org/2007/ops", "type"))
                            .is_none_or(|ty| ty.split_whitespace().any(|t| t == "toc"))
                })
            {
                continue;
            }
            let name = if ncx {
                child(n, "navLabel")
                    .and_then(|l| child(l, "text"))
                    .ok()
                    .and_then(|t| t.text())
            } else {
                link.text()
            };
            let Some(title) = name
                .map(str::trim)
                .filter(|v| !v.is_empty() && v.len() <= 384 && !v.contains(['\r', '\n']))
            else {
                continue;
            };
            let group = n
                .children()
                .any(|c| c.has_tag_name(if ncx { "navPoint" } else { "ol" }));
            let fragment = href.split_once('#').map_or("", |(_, id)| id);
            labels
                .entry(target)
                .or_default()
                .entry(fragment.to_owned())
                .or_insert_with(|| (title.to_owned(), group));
        }
        if !labels.is_empty() {
            break;
        }
    }
    labels
}

fn apply_heading(out: &mut Text, start: usize, title: &str, volume: bool) -> Result<(), String> {
    use crate::chapter_candidate::{RecognitionMode, recognize};
    let Some(first) = out.0[start..].lines().next() else {
        return Ok(());
    };
    if first.trim().is_empty() || title.is_empty() || title.len() > 384 {
        return Ok(());
    }
    let counter = if volume { &mut out.2 } else { &mut out.1 };
    *counter += 1;
    let number = *counter;
    if recognize(first, RecognitionMode::Strict).is_some()
        || crate::volume::volume_heading(first, RecognitionMode::Strict).is_some()
    {
        return Ok(());
    }
    let mut prefix = if volume {
        format!("第{number}卷 ")
    } else {
        format!("第{number}章 ")
    };
    if recognize(title, RecognitionMode::Strict).is_some()
        || crate::volume::volume_heading(title, RecognitionMode::Strict).is_some()
    {
        prefix.clear();
    }
    if first.trim() != title {
        prefix.push_str(title);
        prefix.push('\n');
    }
    if out.0.len() + prefix.len() > MAX_TEXT {
        return Err(super::LIMIT.into());
    }
    out.0.insert_str(start, &prefix);
    Ok(())
}

pub(super) fn epub_text(
    archive: &mut Archive,
    info: &mut super::SourceInfo,
) -> Result<String, String> {
    let container = archive.read("META-INF/container.xml")?;
    let container = xml(&container)?;
    // Prefer the declared OEBPS package. Some EPUBs place a preview or a
    // legacy package before the real package in container.xml.
    let root = child(child(container.root_element(), "rootfiles")?, "rootfile")?;
    let root = container
        .root_element()
        .children()
        .find(|node| node.has_tag_name("rootfiles"))
        .and_then(|rootfiles| {
            rootfiles.children().find(|node| {
                node.has_tag_name("rootfile")
                    && node.attribute("media-type") == Some("application/oebps-package+xml")
            })
        })
        .unwrap_or(root);
    let opf = part("", attr(root, "full-path")?)?;
    let dir = opf.rsplit_once('/').map_or("", |p| p.0);
    let package = archive.read(&opf)?;
    let package = xml(&package)?;
    let manifest = child(package.root_element(), "manifest")?;
    if let Ok(meta) = child(package.root_element(), "metadata") {
        metadata(meta, info);
    }
    read_cover(archive, package.root_element(), dir, info);
    let labels = navigation(archive, manifest, dir);
    let mut ids = HashMap::new();
    for item in manifest.children().filter(|n| n.has_tag_name("item")) {
        if ids.insert(attr(item, "id")?, item).is_some() {
            return Err("EPUB 资源清单中有重复的编号。".into());
        }
    }

    let spine = child(package.root_element(), "spine")?;
    let mut out = Text::default();
    let mut exact = false;
    for (i, entry) in spine
        .children()
        .filter(|n| n.has_tag_name("itemref") && n.attribute("linear") != Some("no"))
        .enumerate()
    {
        if i >= MAX_ENTRIES {
            return Err("EPUB 阅读顺序条目过多。".into());
        }
        let item = *ids
            .get(attr(entry, "idref")?)
            .ok_or("EPUB 阅读顺序引用了不存在的资源。")?;
        let media = attr(item, "media-type")?;
        if !matches!(
            media,
            "application/xhtml+xml" | "text/html" | "image/svg+xml"
        ) {
            // Non-linear image, audio and embedded document resources are
            // valid EPUB spine entries. They do not contribute text, so skip
            // them while retaining the readable document order.
            continue;
        }
        let href = part(dir, attr(item, "href")?)?;
        let source = archive.read(&href)?;
        let start = out.0.len();
        let targets = labels.get(&href);
        exact = page(&source, &mut out, exact, targets)?;
        if !exact && let Some((title, group)) = targets.and_then(|m| m.get("")) {
            apply_heading(&mut out, start, title, *group)?;
        }
    }
    if !exact && out.0.ends_with('\n') {
        out.0.pop();
    }
    Ok(out.0)
}

fn page(
    source: &str,
    out: &mut Text,
    previous_exact: bool,
    labels: Option<&PageLabels>,
) -> Result<bool, String> {
    // XHTML 1.x often declares the public HTML DTD. Discard the declaration,
    // never fetch it and never accept an internal subset or custom entities.
    static HTML_DOCTYPE: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?is)\A(\s*(?:<\?xml[^>]*\?>\s*)?)<!DOCTYPE\s+html(?:\s+[^<>\[\]]*)?>")
            .unwrap()
    });
    // Complete HTML 4.01 / XHTML 1.x named entity vocabulary kept in a local
    // table. CDATA and comments remain literal, and replacement never depends
    // on a DTD or a network request.
    static ENTITIES: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?s)<!\[CDATA\[.*?\]\]>|<!--.*?-->|&([A-Za-z][A-Za-z0-9]{0,31});").unwrap()
    });
    let clean = HTML_DOCTYPE.replace(source, "$1");
    let clean = ENTITIES.replace_all(&clean, |c: &regex::Captures<'_>| {
        if !c[0].starts_with('&') {
            return c[0].to_owned();
        }
        super::entities::decode_html_entity(&c[1]).map_or_else(|| c[0].to_owned(), str::to_owned)
    });
    let xhtml = xml(&clean)?;
    let root = xhtml.root_element();
    let body = if root.has_tag_name("svg") {
        root
    } else {
        child(root, "body")?
    };
    if body.attribute("data-jsg-skip") == Some("1") {
        return Ok(previous_exact);
    }
    if body.attribute("data-jsg-lines") == Some("1") {
        // Exported paragraphs record only their line terminator. The visible
        // XHTML itself is the sole source of body text on reimport.
        original_lines(body, out)?;
        return Ok(true);
    }
    if previous_exact {
        out.boundary()?;
    }
    let mut pending_space = false;
    html_node(body, out, 0, false, &mut pending_space, labels)?;
    out.boundary()?;
    Ok(false)
}

fn original_lines(body: Element<'_>, out: &mut Text) -> Result<(), String> {
    const BAD: &str = "电子书的原文行标记已损坏。";
    for line in body.children() {
        if line.is_text() && line.text().is_some_and(|t| t.trim().is_empty()) {
            continue;
        }
        if line.has_tag_name("div") && line.attribute("data-jsg-nav") == Some("1") {
            continue;
        }
        if !line.has_tag_name("p") && !line.has_tag_name("h1") {
            return Err(BAD.into());
        }
        for content in line.children() {
            if content.is_text() {
                out.push(content.text().ok_or(BAD)?)?;
            } else if !content.has_tag_name("br") || content.has_children() {
                return Err(BAD.into());
            }
        }
        out.push(match line.attribute("data-eol") {
            Some("n") => "\n",
            Some("r") => "\r",
            Some("rn") => "\r\n",
            Some("end") => "",
            _ => return Err(BAD.into()),
        })?;
    }
    Ok(())
}

// Keep collapsible whitespace pending across inline element boundaries. Only
// emit it between words, never for markup indentation around a block. NBSP and
// ideographic spaces are visible characters, including before the first span.
fn html_text(out: &mut Text, s: &str, pre: bool, pending_space: &mut bool) -> Result<(), String> {
    if pre || s.is_empty() {
        return out.push(s);
    }
    let space = |c: char| c.is_ascii_whitespace();
    *pending_space |= s.starts_with(space);
    for token in s.split_ascii_whitespace() {
        if *pending_space && !out.0.is_empty() && !out.0.ends_with('\n') {
            out.push(" ")?;
        }
        out.push(token)?;
        *pending_space = true;
    }
    *pending_space = s.ends_with(space);
    Ok(())
}

fn html_node(
    n: Element<'_>,
    out: &mut Text,
    depth: usize,
    pre: bool,
    pending_space: &mut bool,
    labels: Option<&PageLabels>,
) -> Result<(), String> {
    if depth > MAX_DEPTH {
        return Err("电子书 XHTML 嵌套层级过深。".into());
    }
    if n.is_text() {
        return html_text(out, n.text().unwrap_or_default(), pre, pending_space);
    }
    if !n.is_element() {
        return Ok(());
    }
    let name = n.tag_name().name();
    if matches!(
        name,
        "script" | "style" | "template" | "nav" | "head" | "rt" | "rp"
    ) {
        return Ok(());
    }
    if name == "br" {
        *pending_space = false;
        return out.push("\n");
    }
    if name == "img" {
        return html_text(
            out,
            n.attribute("alt")
                .filter(|s| !s.is_empty())
                .unwrap_or("〔插图〕"),
            pre,
            pending_space,
        );
    }
    let label = n.attribute("id").and_then(|id| labels?.get(id));
    let block = label.is_some()
        || matches!(
            name,
            "p" | "div"
                | "section"
                | "header"
                | "footer"
                | "article"
                | "aside"
                | "h1"
                | "h2"
                | "h3"
                | "h4"
                | "h5"
                | "h6"
                | "li"
                | "blockquote"
                | "pre"
                | "tr"
                | "td"
                | "th"
                | "dt"
                | "dd"
                | "figure"
                | "figcaption"
                | "text"
                | "hr"
        );
    if block {
        *pending_space = false;
        out.boundary()?;
    }
    let before = out.0.len();
    for c in n.children() {
        html_node(
            c,
            out,
            depth + 1,
            pre || name == "pre",
            pending_space,
            labels,
        )?;
    }
    if block {
        *pending_space = false;
    }
    if let Some((title, volume)) = label {
        if out.0.len() == before {
            out.push(title)?;
        }
        apply_heading(out, before, title, *volume)?;
    }
    if name == "p" && out.0.len() == before {
        out.push("\n")?;
    } else if block {
        out.boundary()?;
    }
    Ok(())
}

pub(super) fn docx_text(
    archive: &mut Archive,
    info: &mut super::SourceInfo,
) -> Result<String, String> {
    if let Ok(raw) = archive.read("docProps/core.xml")
        && let Ok(doc) = xml(&raw)
    {
        metadata(doc.root_element(), info);
    }
    let path = if archive.zip.index_for_name("_rels/.rels").is_some() {
        let relationships = archive.read("_rels/.rels")?;
        let relationships = xml(&relationships)?;
        let office = relationships
            .root_element()
            .children()
            .find(|n| {
                n.has_tag_name("Relationship")
                    && n.attribute("Type")
                        .is_some_and(|t| t.ends_with("/officeDocument"))
            })
            .ok_or("DOCX 未声明主文档。")?;
        if office
            .attribute("TargetMode")
            .is_some_and(|m| !m.eq_ignore_ascii_case("Internal"))
        {
            return Err("不读取 DOCX 的外部主文档。".into());
        }
        part("", attr(office, "Target")?)?
    } else {
        "word/document.xml".to_owned()
    };
    let source = archive.read(&path)?;
    let document = xml(&source)?;
    let root = document.root_element();
    if !root.has_tag_name("document") {
        return Err("无法识别 DOCX 主文档。".into());
    }
    let mut out = Text::default();
    word_node(
        child(root, "body")?,
        &mut out,
        0,
        root.tag_name().namespace(),
    )?;
    let dir = path.rsplit_once('/').map_or("", |p| p.0);
    for kind in ["footnote", "endnote"] {
        let notes_path = part(dir, &format!("{kind}s.xml"))?;
        if archive.zip.index_for_name(&notes_path).is_none() {
            continue;
        }
        let notes = archive.read(&notes_path)?;
        let doc = xml(&notes)?;
        for note in doc
            .root_element()
            .children()
            .filter(|n| n.has_tag_name(kind))
        {
            if note
                .attributes()
                .any(|a| a.name() == "type" && a.value() != "normal")
            {
                continue;
            }
            if let Some(id) = note
                .attributes()
                .find(|a| a.name() == "id")
                .and_then(|a| a.value().parse::<u32>().ok())
            {
                out.push(&format!("〔注{id}〕"))?;
                word_node(note, &mut out, 0, note.tag_name().namespace())?;
                out.boundary()?;
            }
        }
    }
    if out.0.ends_with('\n') {
        out.0.pop();
    }
    Ok(out.0)
}

const MATH_ERROR: &str =
    "DOCX 含无法可靠转为纯文本的公式。请先在 Word 中将公式改写为普通文本，再重新导入。";

// Concatenating the runs of a fraction or a power would silently change its
// meaning. Only accept linear Office Math runs and their formatting metadata.
fn word_math(n: Element<'_>, out: &mut Text, ns: Option<&str>) -> Result<(), String> {
    let name = n.tag_name().name();
    let math = matches!(
        n.tag_name().namespace(),
        Some(
            "http://schemas.openxmlformats.org/officeDocument/2006/math"
                | "http://purl.oclc.org/ooxml/officeDocument/math"
        )
    );
    if !math && n.tag_name().namespace() != ns {
        return Err(MATH_ERROR.into());
    }
    let start = out.0.len();
    match name {
        "rPr" | "oMathParaPr" | "del" | "moveFrom" | "delText" => return Ok(()),
        "t" => {
            for c in n.children().filter(Node::is_text) {
                out.push(c.text().unwrap_or_default())?;
            }
            return Ok(());
        }
        "r" => (),
        "oMath" | "oMathPara" if math => (),
        _ => return Err(MATH_ERROR.into()),
    }
    for child in n.children().filter(Node::is_element) {
        if name == "oMathPara" && child.has_tag_name("oMath") && out.0.len() > start {
            out.boundary()?;
        }
        word_math(child, out, ns)?;
    }
    if matches!(name, "oMath" | "oMathPara") && out.0[start..].trim().is_empty() {
        return Err(MATH_ERROR.into());
    }
    Ok(())
}

fn word_node(n: Element<'_>, out: &mut Text, depth: usize, ns: Option<&str>) -> Result<(), String> {
    if depth > MAX_DEPTH {
        return Err("DOCX 嵌套层级过深。".into());
    }
    let name = n.tag_name().name();
    if name == "AlternateContent" {
        // A drawing-only Choice can have a readable text Fallback. Discard
        // empty trial paragraphs and use just the first readable rendition.
        let start = out.0.len();
        for choice in n
            .children()
            .filter(|c| c.has_tag_name("Choice") || c.has_tag_name("Fallback"))
        {
            word_node(choice, out, depth + 1, ns)?;
            if !out.0[start..].trim().is_empty() {
                break;
            }
            out.0.truncate(start);
        }
        return Ok(());
    }
    if matches!(name, "oMath" | "oMathPara") {
        return word_math(n, out, ns);
    }
    let start = out.0.len();
    let word = n.tag_name().namespace() == ns;
    if word {
        match name {
            // Paragraph tab stops are formatting, unlike a tab in a text run.
            "pPr" | "rPr" | "sdtPr" | "tblPr" | "trPr" | "tcPr" | "sectPr" | "rt" | "del"
            | "moveFrom" | "instrText" | "delText" => return Ok(()),
            "drawing" | "pict"
                if n.descendants()
                    .any(|node| node.has_tag_name("blip") || node.has_tag_name("imagedata")) =>
            {
                return out.push("〔插图〕");
            }
            "footnoteReference" | "endnoteReference" => {
                if let Some(id) = n
                    .attributes()
                    .find(|a| a.name() == "id")
                    .and_then(|a| a.value().parse::<u32>().ok())
                {
                    out.push(&format!("〔注{id}〕"))?;
                }
                return Ok(());
            }
            "altChunk" => {
                return Err("DOCX 含外部或嵌入式文档，请先在 Word 中将其合并为正文。".into());
            }
            "t" => {
                for c in n.children().filter(Node::is_text) {
                    out.push(c.text().unwrap_or_default())?;
                }
                return Ok(());
            }
            "br" | "cr" => return out.push("\n"),
            "tab" => return out.push("\t"),
            "noBreakHyphen" => return out.push("\u{2011}"),
            "softHyphen" => return out.push("\u{00ad}"),
            _ => (),
        }
    }
    for c in n.children().filter(Node::is_element) {
        word_node(c, out, depth + 1, ns)?;
    }
    if word
        && name == "p"
        && let Ok(props) = child(n, "pPr")
    {
        let heading = props.children().any(|prop| {
            let Some(value) = prop
                .attributes()
                .find(|a| a.name() == "val")
                .map(|a| a.value())
            else {
                return false;
            };
            (prop.has_tag_name("outlineLvl") && matches!(value, "0" | "1" | "2"))
                || (prop.has_tag_name("pStyle")
                    && matches!(
                        value.to_ascii_lowercase().replace(' ', "").as_str(),
                        "heading1" | "heading2" | "heading3" | "标题1" | "标题2" | "标题3"
                    ))
        });
        if heading && out.0.len() - start <= 384 {
            let title = out.0[start..].trim().to_owned();
            apply_heading(out, start, &title, false)?;
        }
    }
    if word && name == "p" {
        out.push("\n")?;
    }
    Ok(())
}
