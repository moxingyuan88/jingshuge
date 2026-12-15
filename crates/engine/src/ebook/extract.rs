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
struct Text(String);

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

pub(super) fn epub_text(archive: &mut Archive) -> Result<String, String> {
    let container = archive.read("META-INF/container.xml")?;
    let container = xml(&container)?;
    let root = child(child(container.root_element(), "rootfiles")?, "rootfile")?;
    let opf = part("", attr(root, "full-path")?)?;
    let dir = opf.rsplit_once('/').map_or("", |p| p.0);
    let package = archive.read(&opf)?;
    let package = xml(&package)?;
    let manifest = child(package.root_element(), "manifest")?;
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
        .filter(|n| n.has_tag_name("itemref"))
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
            return Err("EPUB 阅读顺序中含暂不支持的正文格式。".into());
        }
        let href = part(dir, attr(item, "href")?)?;
        let source = archive.read(&href)?;
        exact = page(&source, &mut out, exact)?;
    }
    if !exact && out.0.ends_with('\n') {
        out.0.pop();
    }
    Ok(out.0)
}

fn page(source: &str, out: &mut Text, previous_exact: bool) -> Result<bool, String> {
    // XHTML 1.x often declares the public HTML DTD. Discard the declaration,
    // never fetch it and never accept an internal subset or custom entities.
    static HTML_DOCTYPE: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?is)\A(\s*(?:<\?xml[^>]*\?>\s*)?)<!DOCTYPE\s+html(?:\s+[^<>\[\]]*)?>")
            .unwrap()
    });
    // A small, fixed XHTML 1.x entity vocabulary. CDATA and comments remain
    // literal, and replacement never depends on a DTD or a network request.
    static ENTITIES: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?s)<!\[CDATA\[.*?\]\]>|<!--.*?-->|&(?:nbsp|emsp|ensp|hellip|mdash|ndash|ldquo|rdquo|lsquo|rsquo|copy|middot);").unwrap()
    });
    let clean = HTML_DOCTYPE.replace(source, "$1");
    let clean = ENTITIES.replace_all(&clean, |c: &regex::Captures<'_>| {
        match &c[0] {
            "&nbsp;" => "&#160;",
            "&emsp;" => "&#8195;",
            "&ensp;" => "&#8194;",
            "&hellip;" => "…",
            "&mdash;" => "—",
            "&ndash;" => "–",
            "&ldquo;" => "“",
            "&rdquo;" => "”",
            "&lsquo;" => "‘",
            "&rsquo;" => "’",
            "&copy;" => "©",
            "&middot;" => "·",
            _ => &c[0],
        }
        .to_string()
    });
    let xhtml = xml(&clean)?;
    let root = xhtml.root_element();
    let body = if root.has_tag_name("svg") {
        root
    } else {
        child(root, "body")?
    };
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
    html_node(body, out, 0, false, &mut pending_space)?;
    out.boundary()?;
    Ok(false)
}

fn original_lines(body: Element<'_>, out: &mut Text) -> Result<(), String> {
    const BAD: &str = "电子书的原文行标记已损坏。";
    for line in body.children() {
        if line.is_text() && line.text().is_some_and(|t| t.trim().is_empty()) {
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
            n.attribute("alt").unwrap_or_default(),
            pre,
            pending_space,
        );
    }
    let block = matches!(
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
        html_node(c, out, depth + 1, pre || name == "pre", pending_space)?;
    }
    if block {
        *pending_space = false;
    }
    if name == "p" && out.0.len() == before {
        out.push("\n")?;
    } else if block {
        out.boundary()?;
    }
    Ok(())
}

pub(super) fn docx_text(archive: &mut Archive) -> Result<String, String> {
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
    let word = n.tag_name().namespace() == ns;
    if word {
        match name {
            // Paragraph tab stops are formatting, unlike a tab in a text run.
            "pPr" | "rPr" | "sdtPr" | "tblPr" | "trPr" | "tcPr" | "sectPr" | "rt" | "del"
            | "moveFrom" | "instrText" | "delText" => return Ok(()),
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
    if word && name == "p" {
        out.push("\n")?;
    }
    Ok(())
}
