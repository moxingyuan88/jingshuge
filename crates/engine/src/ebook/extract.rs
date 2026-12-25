//! Read only package parts named by the spine or the main Word relationship.
use std::collections::{HashMap, HashSet};
use std::io::Read;
use std::sync::LazyLock;

use regex::Regex;
use roxmltree::Node;

use super::rich::{BlockStyle, InlineSpan, LineStyle, TABLE_CELL_SEP};
use super::{
    Archive, IMAGE_TOKEN, ImageKind, MAX_DEPTH, MAX_ENTRIES, MAX_PART, MAX_TEXT, part, xml,
};
use crate::source_outline::{OutlineChapter, OutlineVolume, SourceOutline, TocNode};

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

struct Text(String, usize, usize, usize, bool);

impl Default for Text {
    fn default() -> Self {
        Self(String::new(), 0, 0, 1, false)
    }
}

impl Text {
    fn push(&mut self, s: &str) -> Result<(), String> {
        if self.0.len().saturating_add(s.len()) > MAX_TEXT {
            return Err("电子书提取文字超过 128 MiB。".into());
        }
        for &b in s.as_bytes() {
            if b == b'\r' {
                self.3 += 1;
                self.4 = true;
            } else if b == b'\n' {
                if !self.4 {
                    self.3 += 1;
                }
                self.4 = false;
            } else {
                self.4 = false;
            }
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

fn full_text(n: Element<'_>) -> String {
    n.descendants()
        .filter(Node::is_text)
        .filter_map(|t| t.text())
        .collect::<Vec<_>>()
        .join("")
}

fn clean_label(text: &str) -> Option<String> {
    super::clean_meta_value(text, 384)
}

fn meta_content<'a>(root: Element<'a>, name: &str) -> Option<&'a str> {
    root.children()
        .filter(|n| n.has_tag_name("meta"))
        .find(|n| {
            n.attribute("name")
                .is_some_and(|v| v.eq_ignore_ascii_case(name))
        })
        .and_then(|n| n.attribute("content"))
}

#[allow(clippy::too_many_lines)]
fn metadata(root: Element<'_>, info: &mut super::SourceInfo) {
    let mut roles = HashMap::new();
    let mut id_types = HashMap::new();
    for m in root.children().filter(|n| n.has_tag_name("meta")) {
        let Some(id) = m.attribute("refines").and_then(|s| s.strip_prefix('#')) else {
            continue;
        };
        let value = m
            .attribute("content")
            .unwrap_or_else(|| m.text().unwrap_or(""));
        match m.attribute("property") {
            Some("role") => {
                roles.insert(id.to_owned(), value.trim().to_ascii_lowercase());
            }
            Some("identifier-type") => {
                id_types.insert(id.to_owned(), value.trim().to_owned());
            }
            _ => {}
        }
    }

    let field = |name: &str, limit: usize| {
        root.children()
            .filter(|n| n.has_tag_name(name))
            .find_map(|n| super::clean_meta_value(&full_text(n), limit))
    };
    info.title = field("title", 384);
    info.author = field("creator", 384)
        .or_else(|| meta_content(root, "author").and_then(|v| super::clean_meta_value(v, 384)));
    info.publisher = field("publisher", 1024)
        .or_else(|| meta_content(root, "publisher").and_then(|v| super::clean_meta_value(v, 1024)));
    info.description = field("description", 8 * 1024).or_else(|| {
        meta_content(root, "description").and_then(|v| super::clean_meta_value(v, 8 * 1024))
    });

    let mut translators: Vec<String> = Vec::new();
    let mut untyped_contributors: Vec<String> = Vec::new();
    for n in root.children().filter(|n| n.has_tag_name("contributor")) {
        let role_attr = n
            .attributes()
            .find(|a| a.name() == "role")
            .map_or("", |a| a.value());
        let refined = n
            .attribute("id")
            .and_then(|id| roles.get(id))
            .map_or("", String::as_str);
        let is_trl =
            role_attr.eq_ignore_ascii_case("trl") || refined == "trl" || refined == "translator";
        if is_trl {
            if let Some(name) = super::clean_meta_value(&full_text(n), 1024)
                && !translators.contains(&name)
            {
                translators.push(name);
            }
        } else if role_attr.trim().is_empty()
            && refined.trim().is_empty()
            && let Some(name) = super::clean_meta_value(&full_text(n), 1024)
            && !untyped_contributors.contains(&name)
        {
            untyped_contributors.push(name);
        }
    }
    if translators.is_empty()
        && let Some(fallback) = meta_content(root, "translator").and_then(clean_label)
    {
        translators.push(fallback);
    }
    if translators.is_empty() {
        translators.extend(untyped_contributors);
    }
    let joined = translators.join(" / ");
    info.translator = super::clean_meta_value(&joined, 1024);

    for n in root.children().filter(|n| n.has_tag_name("identifier")) {
        let raw = full_text(n);
        let trimmed = raw.trim();
        if trimmed.is_empty() || trimmed.len() > 128 {
            continue;
        }
        let lower = trimmed.to_ascii_lowercase();
        let scheme_hint = lower.contains("isbn")
            || n.attributes()
                .filter(|a| a.name() == "scheme")
                .any(|a| a.value().to_ascii_lowercase().contains("isbn"))
            || n.attribute("id")
                .and_then(|id| id_types.get(id))
                .is_some_and(|t| matches!(t.as_str(), "15" | "02" | "06"));
        let candidate = if let Some((_, rest)) = lower.split_once("isbn:") {
            &trimmed[trimmed.len() - rest.len()..]
        } else {
            trimmed
        };
        let candidate = if candidate
            .get(..4)
            .is_some_and(|p| p.eq_ignore_ascii_case("isbn"))
        {
            &candidate[4..]
        } else {
            candidate
        };
        let found = super::package::metadata_isbn(candidate)
            .ok()
            .flatten()
            .or_else(|| {
                if scheme_hint {
                    None
                } else {
                    super::package::metadata_isbn(trimmed).ok().flatten()
                }
            });
        if let Some(cleaned) = found {
            info.isbn = Some(cleaned);
            break;
        }
    }

    if let Some(lang) = root
        .children()
        .filter(|n| n.has_tag_name("language"))
        .map(|n| full_text(n).trim().to_owned())
        .find(|s| !s.is_empty() && super::package::metadata_language(s).is_ok())
    {
        info.language = Some(lang);
    }

    let mut subjects = Vec::new();
    for raw in root
        .children()
        .filter(|n| n.has_tag_name("subject"))
        .filter_map(|n| super::clean_meta_value(&full_text(n), 256))
    {
        if subjects.len() >= 64 {
            break;
        }
        if !subjects.contains(&raw) {
            subjects.push(raw);
        }
    }
    if subjects.is_empty()
        && let Some(tags) = meta_content(root, "calibre:tags")
    {
        for raw in tags.split([',', '，']) {
            if subjects.len() >= 64 {
                break;
            }
            if let Some(s) = super::clean_meta_value(raw, 256)
                && !subjects.contains(&s)
            {
                subjects.push(s);
            }
        }
    }
    info.subjects = subjects;
}

fn read_cover(archive: &mut Archive, root: Element<'_>, dir: &str, info: &mut super::SourceInfo) {
    let legacy = root
        .descendants()
        .find(|n| n.has_tag_name("meta") && n.attribute("name") == Some("cover"))
        .and_then(|n| n.attribute("content"));
    let by_role = root.descendants().find(|n| {
        n.has_tag_name("item")
            && (n
                .attribute("properties")
                .is_some_and(|p| p.split_whitespace().any(|v| v == "cover-image"))
                || (legacy.is_some() && n.attribute("id") == legacy))
    });
    let fallback = root.descendants().find(|n| {
        n.has_tag_name("item")
            && n.attribute("id").is_some_and(|id| {
                id.eq_ignore_ascii_case("cover") || id.eq_ignore_ascii_case("cover-image")
            })
            && n.attribute("media-type")
                .is_some_and(|m| m.starts_with("image/"))
    });
    let item = by_role.or(fallback);
    let path = item
        .and_then(|n| n.attribute("href"))
        .and_then(|href| part(dir, href).ok());
    if let Some(path) = path {
        let ok = archive.entry(&path).is_ok_and(|f| {
            f.is_file() && !f.is_symlink() && !f.encrypted() && f.size() <= 16 * 1024 * 1024
        });
        if ok
            && let Ok(bytes) = archive.bytes(&path)
            && let Some(kind) = ImageKind::from_header(&bytes)
            && (kind != ImageKind::Png || super::package::valid_png(&bytes))
        {
            info.cover = bytes;
            info.cover_kind = Some(kind);
        }
    }
}

#[derive(Debug)]
struct RawTocNode {
    label: String,
    target: Option<String>,
    fragment: String,
    children: Vec<RawTocNode>,
    external: bool,
}

fn decode_fragment(raw: &str) -> String {
    let mut bytes = raw.bytes();
    let mut out = Vec::with_capacity(raw.len());
    while let Some(c) = bytes.next() {
        if c == b'%' {
            let mut probe = bytes.clone();
            let hi = probe.next().and_then(|b| char::from(b).to_digit(16));
            let lo = probe.next().and_then(|b| char::from(b).to_digit(16));
            if let (Some(hi), Some(lo)) = (hi, lo) {
                out.push(u8::try_from(hi * 16 + lo).unwrap_or_default());
                bytes.next();
                bytes.next();
                continue;
            }
        }
        out.push(c);
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn resolve_href(
    doc_dir: &str,
    doc_path: &str,
    href: &str,
) -> Option<(Option<String>, String, bool)> {
    let href = href.trim();
    if href.is_empty() {
        return None;
    }
    let (file_part, frag) = href.split_once('#').unwrap_or((href, ""));
    let fragment = decode_fragment(frag);
    if file_part.trim().is_empty() {
        return Some((Some(doc_path.to_owned()), fragment, false));
    }
    match part(doc_dir, file_part) {
        Ok(target) => Some((Some(target), fragment, false)),
        Err(_) => Some((None, fragment, true)),
    }
}

fn parse_nav_li(
    li: Element<'_>,
    doc_dir: &str,
    doc_path: &str,
    depth: usize,
    count: &mut usize,
) -> Option<RawTocNode> {
    if depth > MAX_DEPTH || *count >= MAX_ENTRIES {
        return None;
    }
    *count += 1;
    let link = li
        .children()
        .find(|c| c.has_tag_name("a") || c.has_tag_name("span"));
    let label = link
        .and_then(|l| clean_label(&full_text(l)))
        .unwrap_or_default();
    let mut children = Vec::new();
    for ol in li.children().filter(|c| c.has_tag_name("ol")) {
        for sub in ol.children().filter(|c| c.has_tag_name("li")) {
            if let Some(n) = parse_nav_li(sub, doc_dir, doc_path, depth + 1, count) {
                children.push(n);
            }
        }
    }
    let href = link
        .filter(|l| l.has_tag_name("a"))
        .and_then(|l| l.attribute("href"));
    let (target, fragment, external) = match href {
        Some(h) => resolve_href(doc_dir, doc_path, h).unwrap_or((None, String::new(), false)),
        None => (None, String::new(), false),
    };
    if label.is_empty() && children.is_empty() {
        return None;
    }
    Some(RawTocNode {
        label,
        target,
        fragment,
        children,
        external,
    })
}

fn parse_ncx_point(
    np: Element<'_>,
    doc_dir: &str,
    doc_path: &str,
    depth: usize,
    count: &mut usize,
) -> Option<RawTocNode> {
    if depth > MAX_DEPTH || *count >= MAX_ENTRIES {
        return None;
    }
    *count += 1;
    let label = child(np, "navLabel")
        .ok()
        .and_then(|l| clean_label(&full_text(l)))
        .unwrap_or_default();
    let mut children = Vec::new();
    for sub in np.children().filter(|c| c.has_tag_name("navPoint")) {
        if let Some(n) = parse_ncx_point(sub, doc_dir, doc_path, depth + 1, count) {
            children.push(n);
        }
    }
    let src = np
        .children()
        .find(|c| c.has_tag_name("content"))
        .and_then(|c| c.attribute("src"));
    let (target, fragment, external) = match src {
        Some(s) => resolve_href(doc_dir, doc_path, s).unwrap_or((None, String::new(), false)),
        None => (None, String::new(), false),
    };
    if label.is_empty() && children.is_empty() {
        return None;
    }
    Some(RawTocNode {
        label,
        target,
        fragment,
        children,
        external,
    })
}

fn read_toc(archive: &mut Archive, manifest: Element<'_>, dir: &str) -> Vec<RawTocNode> {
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
        let mut count = 0;
        let mut nodes = Vec::new();
        if ncx {
            if let Some(nav_map) = doc.descendants().find(|n| n.has_tag_name("navMap")) {
                for np in nav_map.children().filter(|c| c.has_tag_name("navPoint")) {
                    if let Some(n) = parse_ncx_point(np, base, &path, 1, &mut count) {
                        nodes.push(n);
                    }
                }
            }
        } else {
            let nav = doc.descendants().find(|n| {
                n.has_tag_name("nav")
                    && n.attribute(("http://www.idpf.org/2007/ops", "type"))
                        .or_else(|| {
                            n.attributes()
                                .find(|a| a.name() == "type")
                                .map(|a| a.value())
                        })
                        .is_none_or(|ty| ty.split_whitespace().any(|t| t == "toc"))
            });
            if let Some(nav) = nav {
                for ol in nav.children().filter(|c| c.has_tag_name("ol")) {
                    for li in ol.children().filter(|c| c.has_tag_name("li")) {
                        if let Some(n) = parse_nav_li(li, base, &path, 1, &mut count) {
                            nodes.push(n);
                        }
                    }
                }
            }
        }
        if !nodes.is_empty() {
            return nodes;
        }
    }
    Vec::new()
}

struct ResolvedNode {
    label: String,
    line: Option<usize>,
    children: Vec<ResolvedNode>,
}

fn resolve_nodes(
    raw: &[RawTocNode],
    lines: &[&str],
    anchors: &HashMap<(String, String), usize>,
    ranges: &HashMap<String, (usize, usize)>,
    depth: usize,
) -> Vec<ResolvedNode> {
    if depth > MAX_DEPTH {
        return Vec::new();
    }
    let mut out = Vec::new();
    for node in raw {
        if node.external {
            out.extend(resolve_nodes(
                &node.children,
                lines,
                anchors,
                ranges,
                depth + 1,
            ));
            continue;
        }
        let children = resolve_nodes(&node.children, lines, anchors, ranges, depth + 1);
        let mut line = node.target.as_ref().and_then(|target| {
            let range = ranges.get(target)?;
            let direct = if node.fragment.is_empty() {
                None
            } else {
                anchors
                    .get(&(target.clone(), node.fragment.clone()))
                    .copied()
            };
            let raw_line = direct
                .or_else(|| anchors.get(&(target.clone(), String::new())).copied())
                .unwrap_or(range.0);
            let lo = raw_line.max(range.0).max(1).min(lines.len().max(1));
            let hi = range.1.max(lo).min(lines.len().max(1)).max(lo);
            for idx in lo - 1..hi {
                if lines.get(idx).is_some_and(|l| !l.trim().is_empty()) {
                    return Some(idx + 1);
                }
            }
            Some(lo)
        });
        if line.is_none() && !node.label.is_empty() && !children.is_empty() {
            line = children.iter().find_map(|c| c.line);
        }
        out.push(ResolvedNode {
            label: node.label.clone(),
            line,
            children,
        });
    }
    out
}

fn collect_toc(items: &[ResolvedNode], out: &mut Vec<TocNode>) {
    for item in items {
        let mut children = Vec::new();
        collect_toc(&item.children, &mut children);
        match item.line {
            Some(line) if !item.label.is_empty() => out.push(TocNode {
                label: item.label.clone(),
                line,
                children,
            }),
            _ => out.extend(children),
        }
    }
}

#[allow(clippy::too_many_lines)]
fn build_outline(
    raw: &[RawTocNode],
    text: &str,
    anchors: &HashMap<(String, String), usize>,
    ranges: &HashMap<String, (usize, usize)>,
) -> Option<SourceOutline> {
    use crate::chapter_candidate::{RecognitionMode, recognize};
    fn chapter_from(line: usize, fallback: &str, lines: &[&str]) -> OutlineChapter {
        let raw = lines
            .get(line.saturating_sub(1))
            .map(|s| s.trim())
            .filter(|s| !s.is_empty() && !s.contains('\0') && s.len() <= 384)
            .unwrap_or(fallback);
        if let Some(cand) = recognize(raw, RecognitionMode::Strict)
            .or_else(|| recognize(raw, RecognitionMode::Loose))
        {
            return OutlineChapter {
                title: cand.title,
                number: cand.number,
                line,
            };
        }
        let title = super::clean_meta_value(raw, 384).unwrap_or_else(|| fallback.to_owned());
        OutlineChapter {
            title,
            number: None,
            line,
        }
    }

    fn is_lead_wrapper(n: &ResolvedNode) -> bool {
        n.children.is_empty() && n.label.trim() == "卷前内容"
    }

    fn chapter_candidates(nodes: &[ResolvedNode]) -> Vec<&ResolvedNode> {
        let mut out = Vec::new();
        for n in nodes {
            if is_lead_wrapper(n) {
                continue;
            }
            if n.line.is_some() {
                out.push(n);
            } else {
                out.extend(chapter_candidates(&n.children));
            }
        }
        out
    }

    fn leaf_chapters(nodes: &[&ResolvedNode], lines: &[&str]) -> Vec<OutlineChapter> {
        let mut chapters = Vec::new();
        let mut last = 0;
        for n in nodes {
            if is_lead_wrapper(n) {
                continue;
            }
            let Some(l) = n.line else {
                continue;
            };
            if l <= last {
                continue;
            }
            last = l;
            let fallback = if n.label.is_empty() {
                lines
                    .get(l.saturating_sub(1))
                    .copied()
                    .unwrap_or("")
                    .to_owned()
            } else {
                n.label.clone()
            };
            chapters.push(chapter_from(l, &fallback, lines));
        }
        chapters
    }

    if raw.is_empty() || text.is_empty() {
        return None;
    }
    let lines: Vec<&str> = crate::txt_inspection::logical_lines(text).collect();
    let resolved = resolve_nodes(raw, &lines, anchors, ranges, 1);
    let mut toc = Vec::new();
    collect_toc(&resolved, &mut toc);
    if toc.is_empty() {
        return None;
    }
    let mut volumes: Vec<OutlineVolume> = Vec::new();
    let mut leaf_buffer: Vec<&ResolvedNode> = Vec::new();
    for node in &resolved {
        if is_lead_wrapper(node) {
            continue;
        }
        if node.children.is_empty() {
            leaf_buffer.push(node);
            continue;
        }
        if !leaf_buffer.is_empty() {
            let chapters = leaf_chapters(&leaf_buffer, &lines);
            if !chapters.is_empty() {
                volumes.push(OutlineVolume {
                    name: String::new(),
                    chapters,
                });
            }
            leaf_buffer.clear();
        }
        let candidates = chapter_candidates(&node.children);
        let chapters = leaf_chapters(&candidates, &lines);
        if chapters.is_empty() {
            leaf_buffer.push(node);
            continue;
        }
        volumes.push(OutlineVolume {
            name: super::clean_meta_value(&node.label, 384).unwrap_or_default(),
            chapters,
        });
    }
    if !leaf_buffer.is_empty() {
        let chapters = leaf_chapters(&leaf_buffer, &lines);
        if !chapters.is_empty() {
            volumes.push(OutlineVolume {
                name: String::new(),
                chapters,
            });
        }
    }

    let mut clean_volumes: Vec<OutlineVolume> = Vec::new();
    let mut last_global = 0;
    for mut v in volumes {
        v.chapters.retain(|c| c.line > last_global);
        if let Some(last) = v.chapters.last() {
            last_global = last.line;
            clean_volumes.push(v);
        }
    }
    if clean_volumes.is_empty() {
        return None;
    }
    Some(SourceOutline {
        volumes: clean_volumes,
        toc,
    })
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

#[allow(clippy::too_many_lines)]
pub(super) fn epub_text(
    archive: &mut Archive,
    info: &mut super::SourceInfo,
) -> Result<String, String> {
    let container = archive.read("META-INF/container.xml")?;
    let container = xml(&container)?;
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
    let toc = read_toc(archive, manifest, dir);
    let mut ids = HashMap::new();
    for item in manifest.children().filter(|n| n.has_tag_name("item")) {
        if ids.insert(attr(item, "id")?, item).is_some() {
            return Err("EPUB 资源清单中有重复的编号。".into());
        }
    }

    let spine = child(package.root_element(), "spine")?;
    let mut out = Text::default();
    let mut exact = false;
    let mut images = Vec::new();
    let mut image_kinds = HashMap::new();
    let mut anchors = HashMap::new();
    let mut ranges: HashMap<String, (usize, usize)> = HashMap::new();
    let mut raw_spans = Vec::new();
    let mut raw_blocks = Vec::new();
    let mut raw_notes = Vec::new();
    let mut css_text = String::new();
    for item in manifest
        .children()
        .filter(|n| n.has_tag_name("item") && n.attribute("media-type") == Some("text/css"))
    {
        if css_text.len() >= 512 * 1024 {
            break;
        }
        let Ok(path) = part(dir, item.attribute("href").unwrap_or("")) else {
            continue;
        };
        let ok = archive.entry(&path).is_ok_and(|f| {
            f.is_file() && !f.is_symlink() && !f.encrypted() && f.size() <= 1024 * 1024
        });
        if ok && let Ok(css) = archive.read(&path) {
            css_text.push_str(&css);
            css_text.push('\n');
        }
    }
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
            continue;
        }
        let href = part(dir, attr(item, "href")?)?;
        let source = archive.read(&href)?;
        let pdir = href.rsplit_once('/').map_or("", |p| p.0);
        let mut ctx = PageContext {
            archive,
            out: &mut out,
            file: &href,
            dir: pdir,
            anchors: &mut anchors,
            images: &mut images,
            image_kinds: &mut image_kinds,
            raw_spans: &mut raw_spans,
            raw_blocks: &mut raw_blocks,
            raw_notes: &mut raw_notes,
            css_text: &mut css_text,
            table_cell_depth: 0,
        };
        let (page_exact, start, end) = page(&source, &mut ctx, exact)?;
        exact = page_exact;
        ranges.entry(href).or_insert((start, end));
    }
    if !exact && out.0.ends_with('\n') {
        out.0.pop();
    }
    info.images = images;
    info.outline = build_outline(&toc, &out.0, &anchors, &ranges);
    info.source_css = super::package::sanitize_source_css(&css_text);
    let byte_ranges = line_byte_ranges(&out.0);
    info.line_styles = build_line_styles(
        &byte_ranges,
        out.0.len(),
        &raw_blocks,
        &raw_notes,
        &raw_spans,
        &anchors,
        &ranges,
    );
    Ok(out.0)
}

#[derive(Clone, Debug)]
enum RawSpanKind {
    Bold,
    Italic,
    Class(String),
    Link {
        target: Option<String>,
        fragment: String,
        noteref: bool,
    },
}

struct PageContext<'a> {
    archive: &'a mut Archive,
    out: &'a mut Text,
    file: &'a str,
    dir: &'a str,
    anchors: &'a mut HashMap<(String, String), usize>,
    images: &'a mut Vec<super::ImageAsset>,
    image_kinds: &'a mut HashMap<String, Option<ImageKind>>,
    raw_spans: &'a mut Vec<(usize, usize, RawSpanKind)>,
    raw_blocks: &'a mut Vec<(usize, usize, BlockStyle)>,
    raw_notes: &'a mut Vec<(usize, usize)>,
    css_text: &'a mut String,
    table_cell_depth: usize,
}

impl PageContext<'_> {
    fn boundary(&mut self) -> Result<(), String> {
        if self.table_cell_depth == 0 {
            self.out.boundary()?;
        } else if !self.out.0.is_empty() && !self.out.0.ends_with(' ') {
            self.out.push(" ")?;
        }
        Ok(())
    }
}

fn epub_type(n: Element<'_>) -> &str {
    n.attribute(("http://www.idpf.org/2007/ops", "type"))
        .or_else(|| {
            n.attributes()
                .find(|a| a.name() == "type" && a.namespace().is_none())
                .map(|a| a.value())
        })
        .unwrap_or("")
}

fn has_type_token(n: Element<'_>, tokens: &[&str]) -> bool {
    epub_type(n).split_whitespace().any(|t| tokens.contains(&t))
}

fn clean_classes(n: Element<'_>) -> String {
    let Some(raw) = n.attribute("class") else {
        return String::new();
    };
    let mut out = String::new();
    for token in raw.split_whitespace() {
        if token.len() > 64
            || !token
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_'))
        {
            continue;
        }
        if out.split_whitespace().any(|t| t == token) {
            continue;
        }
        let extra = token.len() + usize::from(!out.is_empty());
        if out.len() + extra > 128 {
            break;
        }
        if !out.is_empty() {
            out.push(' ');
        }
        out.push_str(token);
    }
    out
}

fn css_decl(n: Element<'_>, prop: &str) -> Option<String> {
    let style = n.attribute("style")?;
    for decl in style.split(';') {
        if let Some((k, v)) = decl.split_once(':')
            && k.trim().eq_ignore_ascii_case(prop)
        {
            let value = v.trim().to_ascii_lowercase();
            if !value.is_empty() {
                return Some(value);
            }
        }
    }
    None
}

fn text_align(n: Element<'_>) -> Option<String> {
    if let Some(value) = css_decl(n, "text-align") {
        return Some(value);
    }
    n.attribute("align")
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase)
}

fn css_bold(n: Element<'_>) -> bool {
    css_decl(n, "font-weight").is_some_and(|v| {
        matches!(v.as_str(), "bold" | "bolder") || v.parse::<u32>().is_ok_and(|w| w >= 600)
    })
}

fn css_italic(n: Element<'_>) -> bool {
    css_decl(n, "font-style").is_some_and(|v| matches!(v.as_str(), "italic" | "oblique"))
}

fn line_end_before_break(out: &Text) -> usize {
    if out.0.ends_with(['\n', '\r']) {
        out.3.saturating_sub(1).max(1)
    } else {
        out.3.max(1)
    }
}

fn line_byte_ranges(text: &str) -> Vec<(usize, usize)> {
    let mut ranges = Vec::new();
    let mut start = 0usize;
    while start < text.len() {
        let rest = &text[start..];
        let rel_end = rest.find(['\r', '\n']).unwrap_or(rest.len());
        let end = start + rel_end;
        ranges.push((start, end));
        let eol = if rest[rel_end..].starts_with("\r\n") {
            2
        } else {
            1
        };
        start = end + eol;
    }
    ranges
}

fn resolve_internal_link(
    target: Option<&str>,
    fragment: &str,
    anchors: &HashMap<(String, String), usize>,
    file_ranges: &HashMap<String, (usize, usize)>,
    total_lines: usize,
) -> Option<usize> {
    let tf = target?;
    if !file_ranges.contains_key(tf) {
        return None;
    }
    let line = if fragment.is_empty() {
        file_ranges.get(tf).map(|r| r.0)
    } else {
        anchors.get(&(tf.to_owned(), fragment.to_owned())).copied()
    }?;
    (line >= 1 && line <= total_lines).then_some(line)
}

fn build_line_styles(
    byte_ranges: &[(usize, usize)],
    text_len: usize,
    raw_blocks: &[(usize, usize, BlockStyle)],
    raw_notes: &[(usize, usize)],
    raw_spans: &[(usize, usize, RawSpanKind)],
    anchors: &HashMap<(String, String), usize>,
    file_ranges: &HashMap<String, (usize, usize)>,
) -> Vec<LineStyle> {
    let total = byte_ranges.len();
    let mut styles = vec![LineStyle::default(); total];
    let mut ordered_blocks: Vec<(usize, usize, BlockStyle)> = raw_blocks.to_vec();
    ordered_blocks.sort_by_key(|(s, e, _)| std::cmp::Reverse(e.saturating_sub(*s)));
    for (s, e, block) in ordered_blocks {
        if s == 0 || s > e || s > total {
            continue;
        }
        let hi = e.min(total);
        for l in s..=hi {
            styles[l - 1].block = block.clone();
        }
    }
    for &(s, e) in raw_notes {
        if s == 0 || s > e || s > total {
            continue;
        }
        for l in s..=e.min(total) {
            styles[l - 1].footnote = true;
        }
    }

    let mut link_cache: HashMap<(String, String), Option<usize>> = HashMap::new();
    for (start, end, kind) in raw_spans {
        let start = (*start).min(text_len);
        let end = (*end).min(text_len);
        if start >= end {
            continue;
        }
        let (bold, italic, link_line, noteref, classes) = match kind {
            RawSpanKind::Bold => (true, false, None, false, String::new()),
            RawSpanKind::Italic => (false, true, None, false, String::new()),
            RawSpanKind::Class(c) => {
                if c.is_empty() {
                    continue;
                }
                (false, false, None, false, c.clone())
            }
            RawSpanKind::Link {
                target,
                fragment,
                noteref,
            } => {
                let key = (target.clone().unwrap_or_default(), fragment.clone());
                let resolved = *link_cache.entry(key).or_insert_with(|| {
                    resolve_internal_link(target.as_deref(), fragment, anchors, file_ranges, total)
                });
                let Some(tl) = resolved else {
                    continue;
                };
                let mut is_noteref = *noteref;
                if *noteref && tl >= 1 && tl <= total {
                    styles[tl - 1].footnote = true;
                    is_noteref = true;
                }
                (false, false, Some(tl), is_noteref, String::new())
            }
        };
        let mut i = byte_ranges.partition_point(|r| r.1 <= start);
        while i < total && byte_ranges[i].0 < end {
            let (l0, l1) = byte_ranges[i];
            let s = start.max(l0);
            let e = end.min(l1);
            if s < e {
                styles[i].spans.push(InlineSpan {
                    start: s - l0,
                    end: e - l0,
                    bold,
                    italic,
                    link_line,
                    noteref,
                    classes: classes.clone(),
                });
            }
            i += 1;
        }
    }
    styles
}

fn page(
    source: &str,
    ctx: &mut PageContext<'_>,
    previous_exact: bool,
) -> Result<(bool, usize, usize), String> {
    static HTML_DOCTYPE: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?is)\A(\s*(?:<\?xml[^>]*\?>\s*)?)<!DOCTYPE\s+html(?:\s+[^<>\[\]]*)?>")
            .unwrap()
    });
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
    if ctx.css_text.len() < 512 * 1024 {
        for st in xhtml.descendants().filter(|n| n.has_tag_name("style")) {
            let remain = 512 * 1024 - ctx.css_text.len();
            if remain == 0 {
                break;
            }
            let chunk = full_text(st);
            let mut take = chunk.len().min(remain);
            while take > 0 && !chunk.is_char_boundary(take) {
                take -= 1;
            }
            ctx.css_text.push_str(&chunk[..take]);
            ctx.css_text.push('\n');
        }
    }
    let root = xhtml.root_element();
    let body = if root.has_tag_name("svg") {
        root
    } else {
        child(root, "body")?
    };
    if body.attribute("data-jsg-skip") == Some("1") {
        return Ok((previous_exact, ctx.out.3, ctx.out.3.saturating_sub(1)));
    }
    if body.attribute("data-jsg-lines") == Some("1") {
        let start = ctx.out.3;
        ctx.anchors
            .entry((ctx.file.to_owned(), String::new()))
            .or_insert(start);
        let count = original_lines(body, ctx.out, ctx.file, ctx.anchors)?;
        return Ok((true, start, start + count.saturating_sub(1)));
    }
    if previous_exact {
        ctx.out.boundary()?;
    }
    let start = ctx.out.3;
    ctx.anchors
        .entry((ctx.file.to_owned(), String::new()))
        .or_insert(start);
    let mut pending_space = false;
    html_node(body, ctx, 0, false, &mut pending_space, false)?;
    ctx.out.boundary()?;
    let end = ctx.out.3.saturating_sub(1).max(start);
    Ok((false, start, end))
}

fn original_lines(
    body: Element<'_>,
    out: &mut Text,
    file: &str,
    anchors: &mut HashMap<(String, String), usize>,
) -> Result<usize, String> {
    const BAD: &str = "电子书的原文行标记已损坏。";
    let mut count = 0usize;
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
        if let Some(id) = line.attribute("id").filter(|s| !s.is_empty()) {
            anchors
                .entry((file.to_owned(), id.to_owned()))
                .or_insert(out.3);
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
        count += 1;
    }
    Ok(count)
}

fn html_text(out: &mut Text, s: &str, pre: bool, pending_space: &mut bool) -> Result<(), String> {
    if pre || s.is_empty() {
        return out.push(s);
    }
    let space = |c: char| c.is_ascii_whitespace();
    *pending_space |= s.starts_with(space);
    for token in s.split_ascii_whitespace() {
        if *pending_space
            && !out.0.is_empty()
            && !out.0.ends_with('\n')
            && !out.0.ends_with('\u{2028}')
        {
            out.push(" ")?;
        }
        out.push(token)?;
        *pending_space = true;
    }
    *pending_space = s.ends_with(space);
    Ok(())
}

fn probe_image(ctx: &mut PageContext<'_>, src: &str) -> Option<(String, ImageKind)> {
    let path = part(ctx.dir, src).ok()?;
    if let Some(cached) = ctx.image_kinds.get(&path) {
        return cached.map(|k| (path.clone(), k));
    }
    let mut found = None;
    if ctx.archive.has_copies(&path) {
        found = ctx
            .archive
            .bytes(&path)
            .ok()
            .and_then(|bytes| ImageKind::from_header(&bytes));
    } else if let Ok(entry) = ctx.archive.entry(&path)
        && entry.is_file()
        && !entry.is_symlink()
        && !entry.encrypted()
        && entry.size() >= 4
        && entry.size() <= MAX_PART
    {
        let mut buf = [0_u8; 32];
        let mut limited = entry.take(32);
        if let Ok(n) = limited.read(&mut buf) {
            found = ImageKind::from_header(&buf[..n]);
        }
    }
    ctx.image_kinds.insert(path.clone(), found);
    found.map(|k| (path, k))
}

fn is_block_image(n: Element<'_>) -> bool {
    let container = n.ancestors().skip(1).find(|a| {
        a.is_element()
            && matches!(
                a.tag_name().name(),
                "p" | "div" | "figure" | "section" | "li" | "blockquote" | "td" | "th" | "body"
            )
    });
    let Some(b) = container else {
        return false;
    };
    !b.descendants().any(|d| {
        d.is_text()
            && !d.text().unwrap_or("").trim().is_empty()
            && !d
                .ancestors()
                .any(|a| a.has_tag_name("figcaption") || a.has_tag_name("nav"))
    })
}

#[allow(clippy::too_many_arguments, clippy::too_many_lines)]
fn html_node(
    n: Element<'_>,
    ctx: &mut PageContext<'_>,
    depth: usize,
    pre: bool,
    pending_space: &mut bool,
    suppress_br: bool,
) -> Result<(), String> {
    if depth > MAX_DEPTH {
        return Err("电子书 XHTML 嵌套层级过深。".into());
    }
    if n.is_text() {
        return html_text(ctx.out, n.text().unwrap_or_default(), pre, pending_space);
    }
    if !n.is_element() {
        return Ok(());
    }
    let name = n.tag_name().name();
    if matches!(
        name,
        "script" | "style" | "template" | "nav" | "head" | "rt" | "rp"
    ) || n.attribute("data-jsg-nav") == Some("1")
        || n.attribute("data-jsg-skip") == Some("1")
    {
        return Ok(());
    }
    if name == "br" {
        if !suppress_br {
            *pending_space = false;
            return ctx.out.push("\u{2028}");
        }
        return Ok(());
    }
    if name == "img" || name == "image" {
        let src = n.attribute("src").or_else(|| {
            n.attributes()
                .find(|a| a.name() == "href")
                .map(|a| a.value())
        });
        if name == "image" && src.is_none() {
            // 非图片用途的 SVG 容器按普通元素递归。
        } else {
            if let Some((path, kind)) = src.and_then(|s| probe_image(ctx, s)) {
                let alt = n
                    .attribute("alt")
                    .and_then(|a| super::clean_meta_value(a, 1024))
                    .unwrap_or_default();
                ctx.images.push(super::ImageAsset { path, alt, kind });
                *pending_space = false;
                if is_block_image(n) {
                    ctx.boundary()?;
                    ctx.out.push(IMAGE_TOKEN)?;
                    if ctx.table_cell_depth == 0 {
                        ctx.out.push("\n")?;
                    }
                } else {
                    ctx.out.push(IMAGE_TOKEN)?;
                }
                return Ok(());
            }
            let alt = n
                .attribute("alt")
                .filter(|s| !s.is_empty())
                .unwrap_or("〔插图〕");
            return html_text(ctx.out, alt, pre, pending_space);
        }
    }
    if name == "a"
        && let Some(href) = n.attribute("href").map(str::trim).filter(|h| !h.is_empty())
    {
        if let Some(id) = n.attribute("id").filter(|s| !s.is_empty()) {
            ctx.anchors
                .entry((ctx.file.to_owned(), id.to_owned()))
                .or_insert(ctx.out.3);
        }
        let classes = clean_classes(n);
        let file_dir = ctx.file.rsplit_once('/').map_or(ctx.dir, |(d, _)| d);
        let resolved = resolve_href(file_dir, ctx.file, href);
        let noteref = has_type_token(n, &["noteref"]);
        let start_abs = ctx.out.0.len();
        for c in n.children() {
            html_node(c, ctx, depth + 1, pre, pending_space, suppress_br)?;
        }
        let end_abs = ctx.out.0.len();
        if end_abs > start_abs {
            if !classes.is_empty() {
                ctx.raw_spans
                    .push((start_abs, end_abs, RawSpanKind::Class(classes)));
            }
            if let Some((target, fragment, false)) = resolved {
                ctx.raw_spans.push((
                    start_abs,
                    end_abs,
                    RawSpanKind::Link {
                        target,
                        fragment,
                        noteref,
                    },
                ));
            }
        }
        return Ok(());
    }
    if name == "tr" {
        return table_row(n, ctx, depth, pre, pending_space);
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
            | "ul"
            | "ol"
            | "table"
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
        ctx.boundary()?;
    }
    if let Some(id) = n.attribute("id").filter(|s| !s.is_empty()) {
        ctx.anchors
            .entry((ctx.file.to_owned(), id.to_owned()))
            .or_insert(ctx.out.3);
    }
    let before = ctx.out.0.len();
    let mut br_count = 0usize;
    let mut only_breaks_or_ws = true;
    if name == "p" {
        for c in n.children() {
            if c.is_text() {
                if c.text().is_some_and(|t| !t.trim().is_empty()) {
                    only_breaks_or_ws = false;
                }
            } else if c.has_tag_name("br") {
                br_count += 1;
            } else if c.is_element() {
                only_breaks_or_ws = false;
            }
        }
    }
    let bold = name == "b" || name == "strong" || css_bold(n);
    let italic = name == "i" || name == "em" || css_italic(n);
    let classes = clean_classes(n);
    let block_style: Option<BlockStyle> = if ctx.table_cell_depth > 0 {
        None
    } else if name == "li" {
        let ordered = n
            .parent()
            .filter(|p| p.has_tag_name("ul") || p.has_tag_name("ol"))
            .or_else(|| {
                n.ancestors()
                    .skip(1)
                    .find(|p| p.has_tag_name("ul") || p.has_tag_name("ol"))
            })
            .is_some_and(|p| p.has_tag_name("ol"));
        let list_depth = n
            .ancestors()
            .filter(|a| a.has_tag_name("ul") || a.has_tag_name("ol"))
            .count()
            .clamp(1, 16);
        Some(BlockStyle::List {
            ordered,
            depth: list_depth,
        })
    } else if name == "blockquote" {
        Some(BlockStyle::Quote)
    } else if name == "center" || (block && text_align(n).as_deref() == Some("center")) {
        Some(BlockStyle::Center)
    } else {
        None
    };
    let footnote_kind = ctx.table_cell_depth == 0
        && has_type_token(n, &["footnote", "endnote", "footnotes", "endnotes"]);
    let block_start_line = ctx.out.3.max(1);
    let span_start = ctx.out.0.len();
    let child_suppress = suppress_br || (name == "p" && br_count == 1 && only_breaks_or_ws);
    for c in n.children() {
        html_node(
            c,
            ctx,
            depth + 1,
            pre || name == "pre",
            pending_space,
            child_suppress,
        )?;
    }
    let span_end = ctx.out.0.len();
    if span_end > span_start {
        if bold {
            ctx.raw_spans
                .push((span_start, span_end, RawSpanKind::Bold));
        }
        if italic {
            ctx.raw_spans
                .push((span_start, span_end, RawSpanKind::Italic));
        }
        if !classes.is_empty() {
            ctx.raw_spans
                .push((span_start, span_end, RawSpanKind::Class(classes)));
        }
    }
    if block_style.is_some() || footnote_kind {
        let block_end_line = line_end_before_break(ctx.out);
        if block_end_line >= block_start_line {
            if let Some(bs) = block_style {
                ctx.raw_blocks.push((block_start_line, block_end_line, bs));
            }
            if footnote_kind {
                ctx.raw_notes.push((block_start_line, block_end_line));
            }
        }
    }
    if block {
        *pending_space = false;
    }
    if name == "p" && ctx.out.0.len() == before {
        if ctx.table_cell_depth == 0 {
            ctx.out.push("\n")?;
        }
    } else if block {
        ctx.boundary()?;
    }
    Ok(())
}

#[allow(clippy::too_many_lines)]
fn table_row(
    n: Element<'_>,
    ctx: &mut PageContext<'_>,
    depth: usize,
    pre: bool,
    pending_space: &mut bool,
) -> Result<(), String> {
    *pending_space = false;
    ctx.boundary()?;
    if let Some(id) = n.attribute("id").filter(|s| !s.is_empty()) {
        ctx.anchors
            .entry((ctx.file.to_owned(), id.to_owned()))
            .or_insert(ctx.out.3);
    }
    let row_start_byte = ctx.out.0.len();
    let row_line = ctx.out.3;
    let cells: Vec<Element<'_>> = n
        .children()
        .filter(|c| c.has_tag_name("td") || c.has_tag_name("th"))
        .take(1024)
        .collect();
    let mut row_text = String::new();
    let mut all_th = !cells.is_empty();
    for (ci, cell) in cells.iter().enumerate() {
        if !cell.has_tag_name("th") {
            all_th = false;
        }
        if ci > 0 {
            row_text.push_str(TABLE_CELL_SEP);
        }
        let base_in_row = row_text.len();
        let mut cell_store = Text(String::new(), 0, 0, row_line, false);
        std::mem::swap(ctx.out, &mut cell_store);
        ctx.table_cell_depth += 1;
        let raw_span_base = ctx.raw_spans.len();
        let mut cell_space = false;
        let mut render_err = None;
        for child in cell.children() {
            if let Err(e) = html_node(child, ctx, depth + 1, pre, &mut cell_space, false) {
                render_err = Some(e);
                break;
            }
        }
        ctx.table_cell_depth -= 1;
        std::mem::swap(ctx.out, &mut cell_store);
        if let Some(e) = render_err {
            return Err(e);
        }
        let mut cell_str = std::mem::take(&mut cell_store.0);
        let keep = cell_str.trim_end_matches(' ').len();
        cell_str.truncate(keep);
        // ␟ 与空格字节长度处理：先按 1 字节换行替换为 1 字节空格，再把 3 字节 ␟ 换成 3 字节空格，保持偏移不变。
        cell_str = cell_str
            .replace(['\r', '\n'], " ")
            .replace(TABLE_CELL_SEP, "   ");
        let local_spans: Vec<(usize, usize, RawSpanKind)> =
            ctx.raw_spans.drain(raw_span_base..).collect();
        for (s, e, kind) in local_spans {
            let s = s.min(keep);
            let e = e.min(keep);
            if s < e {
                ctx.raw_spans.push((
                    row_start_byte + base_in_row + s,
                    row_start_byte + base_in_row + e,
                    kind,
                ));
            }
        }
        row_text.push_str(&cell_str);
    }
    ctx.out.push(&row_text)?;
    ctx.boundary()?;
    *pending_space = false;
    if ctx.table_cell_depth == 0 {
        ctx.raw_blocks.push((
            row_line.max(1),
            row_line.max(1),
            BlockStyle::TableRow { header: all_th },
        ));
    }
    Ok(())
}

struct WordRel {
    zip_target: Option<String>,
    external: bool,
    is_image: bool,
}

struct WordContext<'a> {
    archive: &'a mut Archive,
    out: Text,
    ns: Option<String>,
    dir: String,
    doc_key: String,
    rels: HashMap<String, WordRel>,
    num_map: HashMap<u32, u32>,
    abs_fmt: HashMap<(u32, usize), String>,
    footnote_ids: HashSet<u32>,
    endnote_ids: HashSet<u32>,
    images: Vec<super::ImageAsset>,
    image_kinds: HashMap<String, Option<ImageKind>>,
    raw_spans: Vec<(usize, usize, RawSpanKind)>,
    raw_blocks: Vec<(usize, usize, BlockStyle)>,
    raw_notes: Vec<(usize, usize)>,
    anchors: HashMap<(String, String), usize>,
    anchor_order: Vec<(String, String)>,
    table_cell_depth: usize,
    p_block_images: bool,
    para_bold: Option<bool>,
    para_italic: Option<bool>,
}

impl WordContext<'_> {
    fn boundary(&mut self) -> Result<(), String> {
        if self.table_cell_depth == 0 {
            self.out.boundary()?;
        } else if !self.out.0.is_empty() && !self.out.0.ends_with(' ') {
            self.out.push(" ")?;
        }
        Ok(())
    }

    fn add_anchor(&mut self, fragment: &str, line: usize) {
        let key = (self.doc_key.clone(), fragment.to_owned());
        if !self.anchors.contains_key(&key) {
            self.anchors.insert(key.clone(), line.max(1));
            self.anchor_order.push(key);
        }
    }

    fn probe(&mut self, path: &str) -> Option<ImageKind> {
        if let Some(cached) = self.image_kinds.get(path) {
            return *cached;
        }
        let mut found = None;
        if let Ok(entry) = self.archive.entry(path)
            && entry.is_file()
            && !entry.is_symlink()
            && !entry.encrypted()
            && entry.size() >= 4
            && entry.size() <= MAX_PART
        {
            let mut buf = [0_u8; 32];
            let mut limited = entry.take(32);
            if let Ok(n) = limited.read(&mut buf) {
                found = ImageKind::from_header(&buf[..n]);
            }
        }
        self.image_kinds.insert(path.to_owned(), found);
        found
    }
}

fn attr_local<'a>(n: Element<'a>, name: &str) -> Option<&'a str> {
    n.attributes().find(|a| a.name() == name).map(|a| a.value())
}

fn attr_rel<'a>(n: Element<'a>, names: &[&str]) -> Option<&'a str> {
    names.iter().find_map(|name| {
        n.attributes()
            .find(|a| {
                a.name() == *name && a.namespace().is_none_or(|ns| ns.contains("relationships"))
            })
            .map(|a| a.value())
    })
}

fn word_on_off(n: Element<'_>) -> bool {
    attr_local(n, "val")
        .is_none_or(|v| !matches!(v.to_ascii_lowercase().as_str(), "0" | "false" | "off"))
}

fn word_props_flag(props: Option<Element<'_>>, names: &[&str]) -> Option<bool> {
    let props = props?;
    names.iter().find_map(|name| {
        props
            .children()
            .find(|c| c.has_tag_name(*name))
            .map(word_on_off)
    })
}

fn read_word_rels(
    archive: &mut Archive,
    doc_path: &str,
) -> Result<HashMap<String, WordRel>, String> {
    let rels_name = match doc_path.rsplit_once('/') {
        Some((dir, file)) => format!("{dir}/_rels/{file}.rels"),
        None => format!("_rels/{doc_path}.rels"),
    };
    let mut rels = HashMap::new();
    if !archive.contains(&rels_name) {
        return Ok(rels);
    }
    let raw = archive.read(&rels_name)?;
    let doc = xml(&raw)?;
    let dir = doc_path.rsplit_once('/').map_or("", |p| p.0);
    for n in doc
        .root_element()
        .children()
        .filter(|n| n.has_tag_name("Relationship"))
    {
        let Some(id) = n.attribute("Id") else {
            continue;
        };
        let external = n
            .attribute("TargetMode")
            .is_some_and(|m| m.eq_ignore_ascii_case("External"));
        let is_image = n.attribute("Type").is_some_and(|t| t.ends_with("/image"));
        let zip_target = if external {
            None
        } else {
            n.attribute("Target").and_then(|t| part(dir, t).ok())
        };
        rels.insert(
            id.to_owned(),
            WordRel {
                zip_target,
                external,
                is_image,
            },
        );
    }
    Ok(rels)
}

type WordNumbering = (HashMap<u32, u32>, HashMap<(u32, usize), String>);

fn read_word_numbering(archive: &mut Archive, dir: &str) -> Result<WordNumbering, String> {
    let mut num_map = HashMap::new();
    let mut abs_fmt = HashMap::new();
    let numbering_path = part(dir, "numbering.xml")?;
    if !archive.contains(&numbering_path) {
        return Ok((num_map, abs_fmt));
    }
    let raw = archive.read(&numbering_path)?;
    let doc = xml(&raw)?;
    for num in doc
        .root_element()
        .children()
        .filter(|n| n.has_tag_name("num"))
    {
        let Some(num_id) = attr_local(num, "numId").and_then(|v| v.parse::<u32>().ok()) else {
            continue;
        };
        if let Some(abs_id) = num
            .children()
            .find(|c| c.has_tag_name("abstractNumId"))
            .and_then(|c| attr_local(c, "val"))
            .and_then(|v| v.parse::<u32>().ok())
        {
            num_map.insert(num_id, abs_id);
        }
    }
    for abs in doc
        .root_element()
        .children()
        .filter(|n| n.has_tag_name("abstractNum"))
    {
        let Some(abs_id) = attr_local(abs, "abstractNumId").and_then(|v| v.parse::<u32>().ok())
        else {
            continue;
        };
        for lvl in abs.children().filter(|c| c.has_tag_name("lvl")) {
            let ilvl = attr_local(lvl, "ilvl")
                .and_then(|v| v.parse::<usize>().ok())
                .unwrap_or(0);
            if let Some(fmt) = lvl
                .children()
                .find(|c| c.has_tag_name("numFmt"))
                .and_then(|c| attr_local(c, "val"))
            {
                abs_fmt.insert((abs_id, ilvl), fmt.to_ascii_lowercase());
            }
        }
    }
    Ok((num_map, abs_fmt))
}

fn read_word_note_ids(
    archive: &mut Archive,
    dir: &str,
    kind: &str,
) -> Result<HashSet<u32>, String> {
    let mut ids = HashSet::new();
    let notes_path = part(dir, &format!("{kind}s.xml"))?;
    if !archive.contains(&notes_path) {
        return Ok(ids);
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
        if let Some(id) = attr_local(note, "id").and_then(|v| v.parse::<u32>().ok()) {
            ids.insert(id);
        }
    }
    Ok(ids)
}

#[allow(clippy::too_many_lines)]
pub(super) fn docx_text(
    archive: &mut Archive,
    info: &mut super::SourceInfo,
) -> Result<String, String> {
    if let Ok(raw) = archive.read("docProps/core.xml")
        && let Ok(doc) = xml(&raw)
    {
        metadata(doc.root_element(), info);
    }
    let path = if archive.contains("_rels/.rels") {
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
    let dir = path.rsplit_once('/').map_or("", |p| p.0).to_owned();
    let rels = read_word_rels(archive, &path)?;
    let (num_map, abs_fmt) = read_word_numbering(archive, &dir)?;
    let footnote_ids = read_word_note_ids(archive, &dir, "footnote")?;
    let endnote_ids = read_word_note_ids(archive, &dir, "endnote")?;

    let mut ctx = WordContext {
        archive,
        out: Text::default(),
        ns: root.tag_name().namespace().map(str::to_owned),
        dir,
        doc_key: path,
        rels,
        num_map,
        abs_fmt,
        footnote_ids,
        endnote_ids,
        images: Vec::new(),
        image_kinds: HashMap::new(),
        raw_spans: Vec::new(),
        raw_blocks: Vec::new(),
        raw_notes: Vec::new(),
        anchors: HashMap::new(),
        anchor_order: Vec::new(),
        table_cell_depth: 0,
        p_block_images: false,
        para_bold: None,
        para_italic: None,
    };
    word_node(child(root, "body")?, &mut ctx, 0)?;

    for kind in ["footnote", "endnote"] {
        let notes_path = part(&ctx.dir, &format!("{kind}s.xml"))?;
        if !ctx.archive.contains(&notes_path) {
            continue;
        }
        let notes = ctx.archive.read(&notes_path)?;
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
            let Some(id) = attr_local(note, "id").and_then(|v| v.parse::<u32>().ok()) else {
                continue;
            };
            ctx.out.boundary()?;
            let note_start = ctx.out.3.max(1);
            ctx.add_anchor(&format!("{kind}-{id}"), note_start);
            ctx.out.push(&format!("〔注{id}〕"))?;
            for c in note.children().filter(Node::is_element) {
                word_node(c, &mut ctx, 1)?;
            }
            let note_end = line_end_before_break(&ctx.out).max(note_start);
            ctx.raw_notes.push((note_start, note_end));
            ctx.out.boundary()?;
        }
    }
    if ctx.out.0.ends_with('\n') {
        ctx.out.0.pop();
    }
    info.images = ctx.images;
    let byte_ranges = line_byte_ranges(&ctx.out.0);
    let mut file_ranges = HashMap::new();
    if !byte_ranges.is_empty() {
        file_ranges.insert(ctx.doc_key.clone(), (1, byte_ranges.len()));
    }
    info.line_styles = build_line_styles(
        &byte_ranges,
        ctx.out.0.len(),
        &ctx.raw_blocks,
        &ctx.raw_notes,
        &ctx.raw_spans,
        &ctx.anchors,
        &file_ranges,
    );
    Ok(ctx.out.0)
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

fn word_row_cells(row: Element<'_>) -> Vec<Element<'_>> {
    let mut cells = Vec::new();
    for c in row.children().filter(Node::is_element) {
        if c.has_tag_name("tc") {
            cells.push(c);
        } else if c.has_tag_name("sdt")
            && let Some(content) = c.children().find(|n| n.has_tag_name("sdtContent"))
        {
            cells.extend(content.children().filter(|n| n.has_tag_name("tc")));
        }
    }
    cells
}

fn word_table_rows(n: Element<'_>) -> Vec<Element<'_>> {
    let mut rows = Vec::new();
    for c in n.children().filter(Node::is_element) {
        if c.has_tag_name("tr") {
            rows.push(c);
        } else if c.has_tag_name("sdt")
            && let Some(content) = c.children().find(|n| n.has_tag_name("sdtContent"))
        {
            rows.extend(content.children().filter(|n| n.has_tag_name("tr")));
        }
    }
    rows
}

fn word_table(n: Element<'_>, ctx: &mut WordContext<'_>, depth: usize) -> Result<(), String> {
    ctx.boundary()?;
    for row in word_table_rows(n) {
        word_table_row(row, ctx, depth + 1)?;
    }
    ctx.boundary()?;
    Ok(())
}

#[allow(clippy::too_many_lines)]
fn word_table_row(n: Element<'_>, ctx: &mut WordContext<'_>, depth: usize) -> Result<(), String> {
    ctx.boundary()?;
    let row_start_byte = ctx.out.0.len();
    let row_line = ctx.out.3.max(1);
    let header = n
        .children()
        .find(|c| c.has_tag_name("trPr"))
        .is_some_and(|p| {
            p.children()
                .any(|c| c.has_tag_name("tblHeader") && word_on_off(c))
        });
    let cells = word_row_cells(n);
    let mut row_text = String::new();
    for (ci, cell) in cells.iter().enumerate() {
        if ci > 0 {
            row_text.push_str(TABLE_CELL_SEP);
        }
        let base_in_row = row_text.len();
        let mut cell_store = Text(String::new(), 0, 0, row_line, false);
        std::mem::swap(&mut ctx.out, &mut cell_store);
        ctx.table_cell_depth += 1;
        let raw_span_base = ctx.raw_spans.len();
        let mut render_err = None;
        for child in cell.children().filter(Node::is_element) {
            if let Err(e) = word_node(child, ctx, depth + 1) {
                render_err = Some(e);
                break;
            }
        }
        ctx.table_cell_depth -= 1;
        std::mem::swap(&mut ctx.out, &mut cell_store);
        if let Some(e) = render_err {
            return Err(e);
        }
        let mut cell_str = std::mem::take(&mut cell_store.0);
        let keep = cell_str.trim_end_matches(' ').len();
        cell_str.truncate(keep);
        // 所有替换保持字节长度不变：U+2028 与 ␟ 均为 3 字节，换成 3 个空格，CR/LF 换成 1 个空格。
        cell_str = cell_str
            .replace('\u{2028}', "   ")
            .replace(['\r', '\n'], " ")
            .replace(TABLE_CELL_SEP, "   ");
        let local_spans: Vec<(usize, usize, RawSpanKind)> =
            ctx.raw_spans.drain(raw_span_base..).collect();
        for (s, e, kind) in local_spans {
            let s = s.min(keep);
            let e = e.min(keep);
            if s < e {
                ctx.raw_spans.push((
                    row_start_byte + base_in_row + s,
                    row_start_byte + base_in_row + e,
                    kind,
                ));
            }
        }
        row_text.push_str(&cell_str);
    }
    ctx.out.push(&row_text)?;
    ctx.boundary()?;
    if ctx.table_cell_depth == 0 {
        ctx.raw_blocks
            .push((row_line, row_line, BlockStyle::TableRow { header }));
    }
    Ok(())
}

fn word_drawing(n: Element<'_>, ctx: &mut WordContext<'_>) -> Result<(), String> {
    let blip = n.descendants().find(|d| d.has_tag_name("blip"));
    let imagedata = n.descendants().find(|d| d.has_tag_name("imagedata"));
    if blip.is_none() && imagedata.is_none() {
        return Ok(());
    }
    let r_id = blip
        .and_then(|b| attr_rel(b, &["embed", "link"]))
        .or_else(|| imagedata.and_then(|d| attr_rel(d, &["id", "relid"])));

    let doc_pr = n.descendants().find(|d| d.has_tag_name("docPr"));
    let raw_alt = doc_pr
        .and_then(|d| attr_local(d, "descr"))
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            doc_pr
                .and_then(|d| attr_local(d, "title"))
                .filter(|s| !s.trim().is_empty())
        })
        .or_else(|| {
            imagedata
                .and_then(|d| attr_local(d, "title"))
                .filter(|s| !s.trim().is_empty())
        })
        .or_else(|| {
            doc_pr
                .and_then(|d| attr_local(d, "name"))
                .filter(|s| !s.trim().is_empty())
        })
        .unwrap_or("");
    let alt = super::clean_meta_value(raw_alt, 1024).unwrap_or_default();

    let target = r_id.and_then(|rid| {
        let rel = ctx.rels.get(rid)?;
        if rel.external || !rel.is_image {
            return None;
        }
        rel.zip_target.clone()
    });
    let found = target.and_then(|path| {
        let kind = ctx.probe(&path)?;
        Some((path, kind))
    });
    if let Some((path, kind)) = found {
        ctx.images.push(super::ImageAsset { path, alt, kind });
        if ctx.p_block_images && ctx.table_cell_depth == 0 {
            ctx.out.boundary()?;
            ctx.out.push(IMAGE_TOKEN)?;
            ctx.out.push("\n")?;
        } else {
            ctx.out.push(IMAGE_TOKEN)?;
        }
        return Ok(());
    }
    if alt.is_empty() {
        ctx.out.push("〔插图〕")
    } else {
        ctx.out.push(&alt)
    }
}

fn word_para_has_non_image_content(n: Element<'_>, ns: Option<&str>) -> bool {
    n.descendants().any(|d| {
        if !d.is_element() {
            return false;
        }
        let dname = d.tag_name().name();
        if d.tag_name().namespace() == ns {
            match dname {
                "t" => return full_text(d).chars().any(|c| !c.is_whitespace()),
                "tab" | "br" | "cr" | "noBreakHyphen" | "softHyphen" | "footnoteReference"
                | "endnoteReference" => return true,
                _ => {}
            }
        }
        matches!(dname, "oMath" | "oMathPara") && d.tag_name().namespace() != ns
    })
}

fn word_is_heading(props: Element<'_>, byte_len: usize) -> bool {
    if byte_len > 384 {
        return false;
    }
    props.children().any(|prop| {
        let Some(value) = attr_local(prop, "val") else {
            return false;
        };
        (prop.has_tag_name("outlineLvl") && matches!(value, "0" | "1" | "2"))
            || (prop.has_tag_name("pStyle")
                && matches!(
                    value.to_ascii_lowercase().replace(' ', "").as_str(),
                    "heading1" | "heading2" | "heading3" | "标题1" | "标题2" | "标题3"
                ))
    })
}

fn word_list_style(props: Option<Element<'_>>, ctx: &WordContext<'_>) -> Option<BlockStyle> {
    let props = props?;
    let num_pr = props.children().find(|c| c.has_tag_name("numPr"))?;
    let num_id = num_pr
        .children()
        .find(|c| c.has_tag_name("numId"))
        .and_then(|c| attr_local(c, "val"))
        .and_then(|v| v.parse::<u32>().ok())?;
    if num_id == 0 {
        return None;
    }
    let ilvl = num_pr
        .children()
        .find(|c| c.has_tag_name("ilvl"))
        .and_then(|c| attr_local(c, "val"))
        .and_then(|v| v.parse::<usize>().ok())
        .unwrap_or(0);
    let fmt = ctx
        .num_map
        .get(&num_id)
        .and_then(|abs| ctx.abs_fmt.get(&(*abs, ilvl)))
        .map(String::as_str);
    if fmt == Some("none") {
        return None;
    }
    Some(BlockStyle::List {
        ordered: fmt.is_some_and(|f| f != "bullet"),
        depth: (ilvl + 1).clamp(1, 16),
    })
}

fn word_block_style(
    props: Option<Element<'_>>,
    ctx: &WordContext<'_>,
    heading: bool,
) -> Option<BlockStyle> {
    if !heading && let Some(list) = word_list_style(props, ctx) {
        return Some(list);
    }
    if let Some(style) = props.and_then(|p| {
        p.children()
            .find(|c| c.has_tag_name("pStyle"))
            .and_then(|c| attr_local(c, "val"))
    }) {
        let normalized = style.to_ascii_lowercase().replace(' ', "");
        if matches!(
            normalized.as_str(),
            "quote" | "blockquote" | "blocktext" | "intensequote" | "引用" | "引文"
        ) {
            return Some(BlockStyle::Quote);
        }
    }
    let jc = props.and_then(|p| {
        p.children()
            .find(|c| c.has_tag_name("jc"))
            .and_then(|c| attr_local(c, "val"))
    });
    if jc.is_some_and(|v| v.eq_ignore_ascii_case("center")) {
        return Some(BlockStyle::Center);
    }
    None
}

fn has_visible_text(s: &str) -> bool {
    s.chars()
        .any(|c| !c.is_whitespace() && c != '\0' && c != '\u{FFFC}')
}

#[allow(clippy::too_many_lines)]
fn word_node(n: Element<'_>, ctx: &mut WordContext<'_>, depth: usize) -> Result<(), String> {
    if depth > MAX_DEPTH {
        return Err("DOCX 嵌套层级过深。".into());
    }
    let name = n.tag_name().name();
    if name == "AlternateContent" {
        // A drawing-only Choice can have a readable text Fallback. Discard
        // empty trial paragraphs and roll back partial rich side data.
        let start = ctx.out.0.len();
        let saved_h = ctx.out.1;
        let saved_v = ctx.out.2;
        let saved_line = ctx.out.3;
        let saved_cr = ctx.out.4;
        let saved_images = ctx.images.len();
        let saved_spans = ctx.raw_spans.len();
        let saved_blocks = ctx.raw_blocks.len();
        let saved_notes = ctx.raw_notes.len();
        let saved_anchors = ctx.anchor_order.len();
        for choice in n
            .children()
            .filter(|c| c.has_tag_name("Choice") || c.has_tag_name("Fallback"))
        {
            word_node(choice, ctx, depth + 1)?;
            if !ctx.out.0[start..].trim().is_empty() {
                break;
            }
            ctx.out.0.truncate(start);
            ctx.out.1 = saved_h;
            ctx.out.2 = saved_v;
            ctx.out.3 = saved_line;
            ctx.out.4 = saved_cr;
            ctx.images.truncate(saved_images);
            ctx.raw_spans.truncate(saved_spans);
            ctx.raw_blocks.truncate(saved_blocks);
            ctx.raw_notes.truncate(saved_notes);
            for key in ctx.anchor_order.drain(saved_anchors..) {
                ctx.anchors.remove(&key);
            }
        }
        return Ok(());
    }
    if matches!(name, "oMath" | "oMathPara") {
        return word_math(n, &mut ctx.out, ctx.ns.as_deref());
    }
    let word = n.tag_name().namespace() == ctx.ns.as_deref();
    if word {
        match name {
            // Paragraph tab stops are formatting, unlike a tab in a text run.
            "pPr" | "rPr" | "sdtPr" | "tblPr" | "trPr" | "tcPr" | "sectPr" | "rt" | "del"
            | "moveFrom" | "instrText" | "delText" => return Ok(()),
            "drawing" | "pict" => return word_drawing(n, ctx),
            "tbl" => return word_table(n, ctx, depth + 1),
            "tr" => return word_table_row(n, ctx, depth + 1),
            "bookmarkStart" => {
                if let Some(id) = attr_local(n, "name").filter(|s| !s.is_empty() && *s != "_GoBack")
                {
                    let line = ctx.out.3.max(1);
                    ctx.add_anchor(id, line);
                }
                return Ok(());
            }
            "hyperlink" => {
                let anchor = attr_local(n, "anchor")
                    .filter(|s| !s.is_empty())
                    .map(str::to_owned);
                let start = ctx.out.0.len();
                for c in n.children().filter(Node::is_element) {
                    word_node(c, ctx, depth + 1)?;
                }
                let end = ctx.out.0.len();
                if let Some(fragment) = anchor
                    && end > start
                    && has_visible_text(&ctx.out.0[start..end])
                {
                    ctx.raw_spans.push((
                        start,
                        end,
                        RawSpanKind::Link {
                            target: Some(ctx.doc_key.clone()),
                            fragment,
                            noteref: false,
                        },
                    ));
                }
                return Ok(());
            }
            "footnoteReference" | "endnoteReference" => {
                if let Some(id) = attr_local(n, "id").and_then(|v| v.parse::<u32>().ok()) {
                    let kind = if name == "footnoteReference" {
                        "footnote"
                    } else {
                        "endnote"
                    };
                    let exists = if kind == "footnote" {
                        ctx.footnote_ids.contains(&id)
                    } else {
                        ctx.endnote_ids.contains(&id)
                    };
                    let start = ctx.out.0.len();
                    ctx.out.push(&format!("〔注{id}〕"))?;
                    if exists {
                        ctx.raw_spans.push((
                            start,
                            ctx.out.0.len(),
                            RawSpanKind::Link {
                                target: Some(ctx.doc_key.clone()),
                                fragment: format!("{kind}-{id}"),
                                noteref: true,
                            },
                        ));
                    }
                }
                return Ok(());
            }
            "altChunk" => {
                return Err("DOCX 含外部或嵌入式文档，请先在 Word 中将其合并为正文。".into());
            }
            "t" => {
                for c in n.children().filter(Node::is_text) {
                    ctx.out.push(c.text().unwrap_or_default())?;
                }
                return Ok(());
            }
            "br" | "cr" => {
                let page_break =
                    attr_local(n, "type").is_some_and(|t| matches!(t, "page" | "column"));
                return ctx.out.push(if page_break { "\n" } else { "\u{2028}" });
            }
            "tab" => return ctx.out.push("\t"),
            "noBreakHyphen" => return ctx.out.push("\u{2011}"),
            "softHyphen" => return ctx.out.push("\u{00ad}"),
            "r" => {
                let props = n.children().find(|c| c.has_tag_name("rPr"));
                let bold = word_props_flag(props, &["b", "bCs"])
                    .or(ctx.para_bold)
                    .unwrap_or(false);
                let italic = word_props_flag(props, &["i", "iCs"])
                    .or(ctx.para_italic)
                    .unwrap_or(false);
                let start = ctx.out.0.len();
                for c in n.children().filter(Node::is_element) {
                    word_node(c, ctx, depth + 1)?;
                }
                let end = ctx.out.0.len();
                if end > start && has_visible_text(&ctx.out.0[start..end]) {
                    if bold {
                        ctx.raw_spans.push((start, end, RawSpanKind::Bold));
                    }
                    if italic {
                        ctx.raw_spans.push((start, end, RawSpanKind::Italic));
                    }
                }
                return Ok(());
            }
            "p" => {
                let start = ctx.out.0.len();
                let block_start_line = ctx.out.3.max(1);
                let span_base = ctx.raw_spans.len();
                let block_base = ctx.raw_blocks.len();
                let note_base = ctx.raw_notes.len();
                let anchor_base = ctx.anchor_order.len();
                let props = n.children().find(|c| c.has_tag_name("pPr"));
                let run_props = props.and_then(|p| p.children().find(|c| c.has_tag_name("rPr")));

                let prev_bold = ctx.para_bold;
                let prev_italic = ctx.para_italic;
                let prev_block_images = ctx.p_block_images;
                ctx.para_bold = word_props_flag(run_props, &["b", "bCs"]);
                ctx.para_italic = word_props_flag(run_props, &["i", "iCs"]);
                ctx.p_block_images = ctx.table_cell_depth == 0
                    && !word_para_has_non_image_content(n, ctx.ns.as_deref());

                let mut render_err = None;
                for c in n.children().filter(Node::is_element) {
                    if let Err(e) = word_node(c, ctx, depth + 1) {
                        render_err = Some(e);
                        break;
                    }
                }
                ctx.para_bold = prev_bold;
                ctx.para_italic = prev_italic;
                ctx.p_block_images = prev_block_images;
                if let Some(e) = render_err {
                    return Err(e);
                }

                if ctx.table_cell_depth == 0 {
                    let heading =
                        props.is_some_and(|p| word_is_heading(p, ctx.out.0.len() - start));
                    if heading {
                        let title = ctx.out.0[start..].trim().to_owned();
                        let before_len = ctx.out.0.len();
                        apply_heading(&mut ctx.out, start, &title, false)?;
                        let delta_bytes = ctx.out.0.len() - before_len;
                        if delta_bytes > 0 {
                            let delta_lines =
                                ctx.out.0[start..start + delta_bytes].matches('\n').count();
                            ctx.out.3 += delta_lines;
                            ctx.out.4 = false;
                            for (s, e, _) in &mut ctx.raw_spans[span_base..] {
                                *s += delta_bytes;
                                *e += delta_bytes;
                            }
                            for (l0, l1, _) in &mut ctx.raw_blocks[block_base..] {
                                *l0 += delta_lines;
                                *l1 += delta_lines;
                            }
                            for (l0, l1) in &mut ctx.raw_notes[note_base..] {
                                *l0 += delta_lines;
                                *l1 += delta_lines;
                            }
                            for key in &ctx.anchor_order[anchor_base..] {
                                if let Some(line) = ctx.anchors.get_mut(key) {
                                    *line += delta_lines;
                                }
                            }
                        }
                    }
                    let block_end_line = line_end_before_break(&ctx.out);
                    if block_end_line >= block_start_line
                        && let Some(style) = word_block_style(props, ctx, heading)
                    {
                        ctx.raw_blocks
                            .push((block_start_line, block_end_line, style));
                    }
                    if ctx.out.0.len() == start {
                        ctx.out.push("\n")?;
                    } else {
                        ctx.boundary()?;
                    }
                } else if ctx.out.0.len() > start {
                    ctx.out.push(" ")?;
                }
                return Ok(());
            }
            _ => (),
        }
    }
    for c in n.children().filter(Node::is_element) {
        word_node(c, ctx, depth + 1)?;
    }
    Ok(())
}
