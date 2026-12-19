//! EPUB 3 package builder. One visible copy of each source line, in reading order.
use std::collections::HashSet;
use std::fmt::Write as _;
use std::io::{Cursor, Write as _};
use std::time::{SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};
use zip::{CompressionMethod, ZipWriter, write::SimpleFileOptions};

use super::layout::{self, Style};
use super::{LIMIT, MAX_ARCHIVE, MAX_ENTRIES, MAX_EXPANDED, MAX_PART, MAX_TEXT};
use crate::api::{BookMetadata, DesktopPlan, LayoutPlan};
use crate::structure::{BookStructure, SourceSpan};
use crate::txt_inspection::logical_lines;

const CONTAINER: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
<rootfiles><rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;
/// OFL 1.1 requires the license text to travel with an embedded modified font.
const OFL_TEXT: &str = include_str!("../../../../apps/desktop/assets/fonts/OFL.txt");
const CSS: &str = r"body{line-height:1.75;margin:5%;font-family:serif}
h1{font-size:1.35em;margin:1.5em 0;text-align:center}
p,h1{white-space:pre-wrap;overflow-wrap:anywhere}p{margin:.2em 0}
.verse{text-align:center;font-style:italic}.note{font-size:.9em;margin-left:1em}
nav li{margin:.4em 0}nav a{text-decoration:none}";
/// Reader-friendly base rules used by `standard` and `no-indent` layouts:
/// normal white-space allows justification and CJK line breaking, while every
/// paragraph and heading also carries inline styles for readers that ignore CSS.
const READER_CSS: &str = r"body{line-height:1.75;margin:5%;font-family:serif;text-align:justify}
h1{font-size:1.35em;margin:1.5em 0;text-align:center}
p{white-space:normal;overflow-wrap:break-word;word-break:normal;line-break:strict;margin:.2em 0;text-align:justify;text-justify:inter-ideograph}
.verse{text-align:center;font-style:italic}.note{font-size:.9em;margin-left:1em}
nav li{margin:.4em 0}nav a{text-decoration:none}";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum ParagraphMode {
    Lines,
    Merge,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum ReaderLayout {
    Preserve,
    Standard,
    NoIndent,
}

impl ReaderLayout {
    fn parse(value: &str) -> Result<Self, String> {
        match value.trim() {
            "" | "preserve" | "classic" => Ok(Self::Preserve),
            "standard" => Ok(Self::Standard),
            "no-indent" | "no_indent" => Ok(Self::NoIndent),
            _ => Err("阅读排版仅支持 standard、no-indent 或 preserve。".into()),
        }
    }

    fn modern(self) -> bool {
        !matches!(self, Self::Preserve)
    }

    /// Full-width indentation count used by `standard`; 0 means no extra
    /// leading spaces. The engine default (0 tenths) means the classic two
    /// full-width spaces when `standard` is explicitly requested.
    fn indent_spaces(self, tenths: u32) -> usize {
        if self != Self::Standard {
            return 0;
        }
        if tenths == 0 {
            2
        } else {
            usize::try_from(tenths.div_ceil(10).max(1)).unwrap_or(1)
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum PageKind {
    Body,
    Part,
    PartTitle,
}

fn heading_open(modern: bool, eol: &str) -> String {
    if modern {
        format!(
            r#"<h1 id="chapter" style="text-align:center;white-space:normal" data-eol="{eol}">"#
        )
    } else {
        format!(r#"<h1 id="chapter" data-eol="{eol}">"#)
    }
}

fn paragraph_open(modern: bool, anchored: bool, style: Style, eol: &str) -> String {
    let id = if anchored { r#" id="chapter""# } else { "" };
    if !modern {
        let class = match style {
            Style::Plain => "",
            Style::Note => r#" class="note""#,
            Style::Verse => r#" class="verse""#,
        };
        return format!(r#"<p{id}{class} data-eol="{eol}">"#);
    }
    match style {
        Style::Plain => format!(
            r#"<p{id} style="text-align:justify;text-justify:inter-ideograph;white-space:normal;word-break:normal;line-break:strict" data-eol="{eol}">"#
        ),
        Style::Note => format!(
            r#"<p{id} class="note" style="font-size:.9em;margin-left:1em;white-space:normal;text-align:justify" data-eol="{eol}">"#
        ),
        Style::Verse => format!(
            r#"<p{id} class="verse" style="text-align:center;font-style:italic;white-space:normal" data-eol="{eol}">"#
        ),
    }
}

fn trim_modern(line: &str) -> &str {
    line.trim_matches([' ', '\t', '\u{3000}'])
}

fn append_merged_paragraph(
    html: &mut String,
    paragraph: &mut String,
    style: Style,
    modern: bool,
    indent: usize,
) {
    if paragraph.is_empty() {
        return;
    }
    html.push_str(&paragraph_open(modern, false, style, "n"));
    if modern && style == Style::Plain && indent > 0 {
        for _ in 0..indent {
            html.push('\u{3000}');
        }
    }
    escape_into(html, paragraph);
    html.push_str("</p>");
    paragraph.clear();
}
const ZIP_ERROR: &str = "无法创建 EPUB 压缩包。";
const INVALID_SPAN: &str = "分章范围与书稿不一致，请重新解析后导出。";
const COVER_LIMIT: usize = 16 * 1024 * 1024;
const FONT_LIMIT: usize = 32 * 1024 * 1024;
const CUSTOM_CSS_LIMIT: usize = 64 * 1024;
const TRANSLATOR_LIMIT: usize = 1024;
const PUBLISHER_LIMIT: usize = 1024;
const DESCRIPTION_LIMIT: usize = 8 * 1024;
const SUBJECT_LIMIT: usize = 256;
const MAX_SUBJECTS: usize = 64;
const LANGUAGE_LIMIT: usize = 35;
const FONT_NAME_LIMIT: usize = 128;
const FONT_SIZE_RANGE: std::ops::RangeInclusive<u32> = 50..=300;
const LINE_HEIGHT_RANGE: std::ops::RangeInclusive<u32> = 100..=300;
const PAGE_MARGIN_MAX: u32 = 200;
const FIRST_LINE_INDENT_MAX: u32 = 100;

fn invalid_xml_char(text: &str) -> Option<char> {
    text.chars().find(|&c| {
        (!matches!(c, '\t' | '\n' | '\r') && c < ' ') || matches!(c, '\u{fffe}' | '\u{ffff}')
    })
}

fn valid_xml(text: &str) -> Result<(), String> {
    if let Some(c) = invalid_xml_char(text) {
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

/// Trim, bound, validate and escape one metadata value for the OPF.
fn metadata_text(name: &str, value: &str, limit: usize) -> Result<Option<String>, String> {
    let value = value.trim();
    if value.is_empty() {
        return Ok(None);
    }
    if value.len() > limit {
        return Err(format!("{name}超过 {limit} 个 UTF-8 字节。"));
    }
    if let Some(c) = invalid_xml_char(value) {
        return Err(format!(
            "{name}含 XML 无法表示的字符 U+{:04X}，请修改后再导出。",
            u32::from(c)
        ));
    }
    let mut escaped = String::new();
    escape_into(&mut escaped, value);
    Ok(Some(escaped))
}

fn metadata_language(value: &str) -> Result<String, String> {
    const BAD: &str = "语言代码需为 BCP 47 格式（例如 zh 或 zh-CN），且不超过 35 个字节。";
    let value = value.trim();
    if value.is_empty() {
        return Ok("zh".to_owned());
    }
    if value.len() > LANGUAGE_LIMIT {
        return Err(BAD.into());
    }
    let mut parts = value.split('-');
    let primary = parts.next().unwrap_or_default();
    let primary_ok =
        (2..=8).contains(&primary.len()) && primary.bytes().all(|b| b.is_ascii_alphabetic());
    let rest_ok = parts.all(|part| {
        (1..=8).contains(&part.len()) && part.bytes().all(|b| b.is_ascii_alphanumeric())
    });
    if primary_ok && rest_ok {
        Ok(value.to_owned())
    } else {
        Err(BAD.into())
    }
}

/// Validate an ISBN-10 or ISBN-13, allowing spaces and hyphens, and return it
/// without separators. The URN prefix is added when it is written to the OPF.
fn metadata_isbn(value: &str) -> Result<Option<String>, String> {
    let value = value.trim();
    if value.is_empty() {
        return Ok(None);
    }
    if value.len() > 64 {
        return Err("ISBN 不能超过 64 个字节。".into());
    }
    let mut cleaned = String::new();
    for c in value.chars() {
        match c {
            '-' | ' ' | '\u{3000}' => {}
            'X' | 'x' => cleaned.push('X'),
            c if c.is_ascii_digit() => cleaned.push(c),
            _ => return Err("ISBN 只能包含数字、X 和连字符。".into()),
        }
    }
    let valid = match cleaned.len() {
        10 => {
            let bytes = cleaned.as_bytes();
            bytes[..9].iter().all(u8::is_ascii_digit)
                && (bytes[9].is_ascii_digit() || bytes[9] == b'X')
                && bytes
                    .iter()
                    .zip((1u32..=10).rev())
                    .map(|(&b, weight)| {
                        let digit = if b == b'X' { 10 } else { u32::from(b - b'0') };
                        digit * weight
                    })
                    .sum::<u32>()
                    % 11
                    == 0
        }
        13 => {
            cleaned.bytes().all(|b| b.is_ascii_digit())
                && (cleaned.starts_with("978") || cleaned.starts_with("979"))
                && cleaned
                    .bytes()
                    .enumerate()
                    .map(|(index, b)| {
                        let digit = u32::from(b - b'0');
                        if index.is_multiple_of(2) {
                            digit
                        } else {
                            digit * 3
                        }
                    })
                    .sum::<u32>()
                    % 10
                    == 0
        }
        _ => false,
    };
    if valid {
        Ok(Some(cleaned))
    } else {
        Err("ISBN 校验失败，请检查 10 位或 13 位 ISBN 是否正确。".into())
    }
}

fn metadata_subjects(subjects: &[String]) -> Result<String, String> {
    let mut output = String::new();
    let mut seen = HashSet::new();
    for raw in subjects {
        let value = raw.trim();
        if value.is_empty() || seen.contains(value) {
            continue;
        }
        if seen.len() >= MAX_SUBJECTS {
            return Err(format!("分类数量超过 {MAX_SUBJECTS} 个。"));
        }
        seen.insert(value);
        let Some(escaped) = metadata_text("分类", value, SUBJECT_LIMIT)? else {
            continue;
        };
        write!(output, "<dc:subject>{escaped}</dc:subject>").unwrap();
    }
    Ok(output)
}

fn metadata_before_language(metadata: &BookMetadata) -> Result<String, String> {
    let mut output = String::new();
    if let Some(translator) = metadata_text("译者信息", &metadata.translator, TRANSLATOR_LIMIT)?
    {
        write!(
            output,
            r##"<dc:contributor id="translator">{translator}</dc:contributor><meta refines="#translator" property="role" scheme="marc:relators">trl</meta>"##
        )
        .unwrap();
    }
    if let Some(publisher) = metadata_text("出版社信息", &metadata.publisher, PUBLISHER_LIMIT)?
    {
        write!(output, "<dc:publisher>{publisher}</dc:publisher>").unwrap();
    }
    Ok(output)
}

fn metadata_after_language(metadata: &BookMetadata) -> Result<String, String> {
    let mut output = metadata_subjects(&metadata.subjects)?;
    if let Some(description) = metadata_text("简介", &metadata.description, DESCRIPTION_LIMIT)? {
        write!(output, "<dc:description>{description}</dc:description>").unwrap();
    }
    if let Some(isbn) = metadata_isbn(&metadata.isbn)? {
        write!(
            output,
            r#"<dc:identifier id="isbn">urn:isbn:{isbn}</dc:identifier>"#
        )
        .unwrap();
    }
    Ok(output)
}

/// A font name is written inside a quoted CSS string and a CSS declaration, so
/// only characters that cannot break out of either are accepted.
fn font_family_name(value: &str) -> Result<Option<String>, String> {
    let name = value.trim();
    if name.is_empty() {
        return Ok(None);
    }
    if name.len() > FONT_NAME_LIMIT {
        return Err(format!("字体名称超过 {FONT_NAME_LIMIT} 个 UTF-8 字节。"));
    }
    let allowed = |c: char| c.is_alphanumeric() || matches!(c, ' ' | '-' | '_' | '.' | '·');
    if !name.chars().all(allowed) {
        return Err("字体名称只能包含文字、数字、空格、连字符、下划线、点和间隔号。".into());
    }
    Ok(Some(name.to_owned()))
}

fn font_extension(value: &str) -> Result<Option<&'static str>, String> {
    let extension = value.trim().trim_start_matches('.').to_ascii_lowercase();
    if extension.is_empty() {
        return Ok(None);
    }
    match extension.as_str() {
        "ttf" => Ok(Some("ttf")),
        "otf" => Ok(Some("otf")),
        _ => Err("嵌入字体仅支持扩展名为 .ttf 或 .otf 的文件。".into()),
    }
}

/// Check the sfnt header and require the signature to match the extension.
/// TTC collections are rejected because they are not a single TTF/OTF font.
fn font_format(extension: &str, bytes: &[u8]) -> Result<&'static str, String> {
    const SHORT: &str = "嵌入字体文件过短或已损坏。";
    if bytes.len() < 12 {
        return Err(SHORT.into());
    }
    let signature = &bytes[..4];
    if signature == b"ttcf".as_slice() {
        return Err("暂不支持 TTC 字体集合，请提供单个 TTF 或 OTF 文件。".into());
    }
    let tables = u16::from_be_bytes([bytes[4], bytes[5]]);
    let true_type = signature == b"\x00\x01\x00\x00".as_slice() || signature == b"true".as_slice();
    let open_type = signature == b"OTTO".as_slice();
    let format = match extension {
        "ttf" if true_type => "truetype",
        "otf" if open_type => "opentype",
        "ttf" => return Err("嵌入字体不是有效的 TTF 文件，或扩展名与内容不匹配。".into()),
        "otf" => return Err("嵌入字体不是有效的 OTF 文件，或扩展名与内容不匹配。".into()),
        _ => return Err("嵌入字体仅支持 TTF 或 OTF 文件。".into()),
    };
    if tables == 0 {
        return Err("嵌入字体文件头无效。".into());
    }
    Ok(format)
}

struct FontAsset {
    family: String,
    extension: &'static str,
    format: &'static str,
    bytes: Vec<u8>,
}

impl FontAsset {
    fn href(&self) -> String {
        format!("fonts/font.{}", self.extension)
    }

    fn path(&self) -> String {
        format!("EPUB/fonts/font.{}", self.extension)
    }

    fn media_type(&self) -> &'static str {
        if self.extension == "otf" {
            "font/otf"
        } else {
            "font/ttf"
        }
    }

    fn manifest_item(&self) -> String {
        let href = self.href();
        let media_type = self.media_type();
        format!(r#"<item id="font" href="{href}" media-type="{media_type}"/>"#)
    }

    fn face(&self) -> String {
        let family = &self.family;
        let href = self.href();
        let format = self.format;
        format!(
            r#"@font-face{{font-family:"{family}";src:url("{href}") format("{format}");font-weight:normal;font-style:normal}}"#
        )
    }
}

/// Resolve the CSS font family and the optional embedded font file.
fn layout_font(layout: &LayoutPlan) -> Result<(Option<String>, Option<FontAsset>), String> {
    let family = font_family_name(&layout.font_name)?;
    if layout.font_bytes.is_empty() {
        // A name without bytes only selects an installed font by name.
        return Ok((family, None));
    }
    let family = family.ok_or("嵌入字体需要填写字体名称。")?;
    let extension =
        font_extension(&layout.font_extension)?.ok_or("嵌入字体需要提供扩展名（ttf 或 otf）。")?;
    if layout.font_bytes.len() > FONT_LIMIT {
        return Err("嵌入字体文件超过 32 MiB。".into());
    }
    let format = font_format(extension, &layout.font_bytes)?;
    Ok((
        Some(family.clone()),
        Some(FontAsset {
            family,
            extension,
            format,
            bytes: layout.font_bytes.clone(),
        }),
    ))
}

/// Decode CSS backslash escapes so obfuscated `@import` or `url(...)` spellings
/// cannot bypass the offline/self-contained check.
fn decode_css_escapes(css: &str) -> String {
    let mut out = String::with_capacity(css.len());
    let mut chars = css.chars().peekable();
    while let Some(ch) = chars.next() {
        if ch != '\\' {
            out.push(ch);
            continue;
        }
        let Some(&next) = chars.peek() else {
            break;
        };
        if next == '\r' || next == '\n' || next == '\u{c}' {
            chars.next();
            if next == '\r' && chars.peek() == Some(&'\n') {
                chars.next();
            }
            continue;
        }
        let mut hex = String::new();
        while hex.len() < 6
            && let Some(&c) = chars.peek()
            && c.is_ascii_hexdigit()
        {
            hex.push(c);
            chars.next();
        }
        if hex.is_empty() {
            out.push(next);
            chars.next();
        } else {
            if matches!(chars.peek(), Some(' ' | '\t' | '\n' | '\r' | '\u{c}')) {
                let white = chars.next();
                if white == Some('\r') && chars.peek() == Some(&'\n') {
                    chars.next();
                }
            }
            let code = u32::from_str_radix(&hex, 16).unwrap_or(0);
            out.push(
                char::from_u32(code)
                    .filter(|&c| c != '\0')
                    .unwrap_or('\u{fffd}'),
            );
        }
    }
    out
}

fn strip_css_comments(css: &str) -> String {
    let bytes = css.as_bytes();
    let mut out = String::with_capacity(css.len());
    let mut at = 0;
    while at < bytes.len() {
        if bytes[at] == b'/' && bytes.get(at + 1) == Some(&b'*') {
            at += 2;
            while at + 1 < bytes.len() && !(bytes[at] == b'*' && bytes[at + 1] == b'/') {
                at += 1;
            }
            at = (at + 2).min(bytes.len());
            out.push(' ');
        } else {
            let ch = css[at..].chars().next().unwrap_or('\u{fffd}');
            out.push(ch);
            at += ch.len_utf8();
        }
    }
    out
}

fn external_css_url(target: &str) -> bool {
    let target = target
        .trim_start()
        .trim_start_matches(['"', '\''])
        .trim_start();
    if target.starts_with("data:") || target.starts_with('#') {
        return false;
    }
    if target.starts_with("//") {
        return true;
    }
    let mut chars = target.chars();
    if let Some(first) = chars.next()
        && first.is_ascii_alphabetic()
    {
        for c in chars {
            if c == ':' {
                return true;
            }
            if !(c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.')) {
                return false;
            }
        }
    }
    false
}

/// The generated EPUB is offline and self-contained: custom CSS may not import
/// or link external resources.
fn validate_custom_css(css: &str) -> Result<(), String> {
    if css.len() > CUSTOM_CSS_LIMIT {
        return Err("自定义 CSS 超过 64 KiB。".into());
    }
    if let Some(c) = css.chars().find(|&c| {
        (c < ' ' && !matches!(c, '\t' | '\n' | '\r')) || matches!(c, '\u{fffe}' | '\u{ffff}')
    }) {
        return Err(format!(
            "自定义 CSS 含无法表示的字符 U+{:04X}。",
            u32::from(c)
        ));
    }
    let normalized = strip_css_comments(&decode_css_escapes(css)).to_ascii_lowercase();
    if normalized.contains("@import") {
        return Err("自定义 CSS 不支持 @import，请使用嵌入字体或本地样式。".into());
    }
    let mut rest = normalized.as_str();
    while let Some(position) = rest.find("url(") {
        let after = &rest[position + 4..];
        if external_css_url(after) {
            return Err("自定义 CSS 不能引用外部链接。".into());
        }
        rest = after;
    }
    Ok(())
}

fn crc32(bytes: &[u8]) -> u32 {
    let mut crc = 0xffff_ffff_u32;
    for &byte in bytes {
        crc ^= u32::from(byte);
        for _ in 0..8 {
            crc = if crc & 1 == 0 {
                crc >> 1
            } else {
                (crc >> 1) ^ 0xedb8_8320
            };
        }
    }
    !crc
}

/// Validate PNG signature, chunk layout, CRCs, IHDR fields and pixel bounds.
pub(super) fn valid_png(bytes: &[u8]) -> bool {
    if bytes.len() < 8 + 25 + 12 || !bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        return false;
    }
    let mut offset = 8usize;
    let mut first = true;
    let mut saw_idat = false;
    let mut saw_iend = false;
    while offset + 12 <= bytes.len() {
        let Some(length_bytes) = bytes.get(offset..offset + 4) else {
            return false;
        };
        let Ok(length) = <[u8; 4]>::try_from(length_bytes) else {
            return false;
        };
        let length = u32::from_be_bytes(length) as usize;
        let Some(chunk_end) = offset
            .checked_add(12)
            .and_then(|base| base.checked_add(length))
        else {
            return false;
        };
        if chunk_end > bytes.len() {
            return false;
        }
        let kind = &bytes[offset + 4..offset + 8];
        let data = &bytes[offset + 8..offset + 8 + length];
        let stored =
            u32::from_be_bytes(bytes[chunk_end - 4..chunk_end].try_into().unwrap_or([0; 4]));
        if crc32(&bytes[offset + 4..chunk_end - 4]) != stored {
            return false;
        }
        if first {
            if kind != b"IHDR" || length != 13 {
                return false;
            }
            let width = u32::from_be_bytes(data[0..4].try_into().unwrap_or([0; 4]));
            let height = u32::from_be_bytes(data[4..8].try_into().unwrap_or([0; 4]));
            let depth = data[8];
            let color = data[9];
            if width == 0
                || height == 0
                || width > 16_384
                || height > 16_384
                || u64::from(width) * u64::from(height) > 64_000_000
                || !matches!(depth, 1 | 2 | 4 | 8 | 16)
                || !matches!(color, 0 | 2 | 3 | 4 | 6)
                || data[10] != 0
                || data[11] != 0
                || !matches!(data[12], 0 | 1)
            {
                return false;
            }
            first = false;
        } else if kind == b"IHDR" {
            return false;
        } else if kind == b"IDAT" {
            saw_idat = true;
        } else if kind == b"IEND" {
            if length != 0 {
                return false;
            }
            saw_iend = true;
            offset = chunk_end;
            break;
        }
        offset = chunk_end;
    }
    !first && saw_idat && saw_iend && offset == bytes.len()
}

fn validate_layout(layout: &LayoutPlan) -> Result<(), String> {
    if layout.font_size_percent != 0 && !FONT_SIZE_RANGE.contains(&layout.font_size_percent) {
        return Err("字号百分比需为 50% 到 300%，或设为 0 使用默认字号。".into());
    }
    if layout.line_height_percent != 0 && !LINE_HEIGHT_RANGE.contains(&layout.line_height_percent) {
        return Err("行高百分比需为 100% 到 300%，或设为 0 使用默认行高。".into());
    }
    if layout.page_margin_tenths > PAGE_MARGIN_MAX {
        return Err("页边距需为 0 到 200（十分之一 em），0 表示默认页边距。".into());
    }
    if layout.first_line_indent_tenths > FIRST_LINE_INDENT_MAX {
        return Err("首行缩进需为 0 到 100（十分之一 em），0 表示不额外缩进。".into());
    }
    ReaderLayout::parse(&layout.reader_layout)?;
    validate_custom_css(&layout.custom_css)
}

fn em_value(tenths: u32) -> String {
    let whole = tenths / 10;
    let fraction = tenths % 10;
    if fraction == 0 {
        whole.to_string()
    } else {
        format!("{whole}.{fraction}")
    }
}

fn ratio_value(percent: u32) -> String {
    let whole = percent / 100;
    let fraction = percent % 100;
    if fraction == 0 {
        whole.to_string()
    } else if fraction.is_multiple_of(10) {
        let tail = fraction / 10;
        format!("{whole}.{tail}")
    } else {
        format!("{whole}.{fraction:02}")
    }
}

/// Keep the built-in rules byte-for-byte when every option is unset; otherwise
/// append overrides so the original layout remains the base.
fn build_css(
    layout: &LayoutPlan,
    font: Option<&FontAsset>,
    family: Option<&str>,
    reader: ReaderLayout,
) -> String {
    let mut body: Vec<String> = Vec::new();
    if layout.font_size_percent != 0 {
        let size = layout.font_size_percent;
        body.push(format!("font-size:{size}%"));
    }
    if layout.line_height_percent != 0 {
        body.push(format!(
            "line-height:{}",
            ratio_value(layout.line_height_percent)
        ));
    }
    if layout.page_margin_tenths != 0 {
        body.push(format!("margin:{}em", em_value(layout.page_margin_tenths)));
    }
    if let Some(name) = family {
        body.push(format!("font-family:\"{name}\",serif"));
    }
    let custom = layout.custom_css.trim();
    let mut css = if reader.modern() {
        READER_CSS.to_owned()
    } else {
        CSS.to_owned()
    };
    if let Some(font) = font {
        css.push('\n');
        css.push_str(&font.face());
    }
    if !body.is_empty() {
        write!(css, "\nbody{{{}}}", body.join(";")).unwrap();
    }
    // Modern layouts use full-width spaces for indentation so readers that
    // reset CSS text-indent still show it; only legacy layouts append CSS.
    if !reader.modern() && layout.first_line_indent_tenths != 0 {
        let indent = em_value(layout.first_line_indent_tenths);
        write!(css, "\np{{text-indent:{indent}em}}").unwrap();
    }
    if !custom.is_empty() {
        css.push('\n');
        css.push_str(custom);
    }
    css
}

/// Everything the package builder derives from the desktop plan before any ZIP
/// entry is written.
struct Presentation {
    language: String,
    author: Option<String>,
    metadata_before_language: String,
    metadata_after_language: String,
    cover_png: Vec<u8>,
    toc_page: bool,
    css: String,
    font: Option<FontAsset>,
    reader_layout: ReaderLayout,
    indent_spaces: usize,
    merge_lines: bool,
}

impl Presentation {
    fn from_plan(plan: Option<&DesktopPlan>) -> Result<Self, String> {
        let fallback = DesktopPlan::default();
        let plan = plan.unwrap_or(&fallback);
        let author = plan.author.trim();
        let author = (!author.is_empty()).then(|| author.to_owned());
        let language = metadata_language(&plan.metadata.language)?;
        validate_layout(&plan.layout)?;
        let reader_layout = ReaderLayout::parse(&plan.layout.reader_layout)?;
        let (family, font) = layout_font(&plan.layout)?;
        let css = build_css(
            &plan.layout,
            font.as_ref(),
            family.as_deref(),
            reader_layout,
        );
        let cover_png = if plan.cover_png.is_empty() {
            Vec::new()
        } else {
            if plan.cover_png.len() > COVER_LIMIT || !valid_png(&plan.cover_png) {
                return Err("封面必须是有效 PNG，且不超过 16 MiB。".into());
            }
            plan.cover_png.clone()
        };
        Ok(Self {
            language,
            author,
            metadata_before_language: metadata_before_language(&plan.metadata)?,
            metadata_after_language: metadata_after_language(&plan.metadata)?,
            cover_png,
            toc_page: plan.layout.toc_page,
            css,
            font,
            reader_layout,
            indent_spaces: reader_layout.indent_spaces(plan.layout.first_line_indent_tenths),
            merge_lines: plan.layout.merge_lines,
        })
    }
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
    play_order: usize,
    previous_target: Option<(usize, &'static str)>,
    depth: u8,
    chapter_links: bool,
    language: String,
    author: Option<String>,
    metadata_before_language: String,
    metadata_after_language: String,
    cover_png: Vec<u8>,
    toc_page: bool,
    font: Option<FontAsset>,
    element_anchors: bool,
    reader_layout: ReaderLayout,
    indent_spaces: usize,
    paragraph_mode: ParagraphMode,
}

impl<'a> Package<'a> {
    fn new(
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

    fn open_link(&mut self, title: &str, chapter: bool, children: bool) -> Result<(), String> {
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

    fn close_link(&mut self, children: bool) {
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

    fn section(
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
            html.push_str(&paragraph_open(modern, anchored, style, eol));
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
                append_merged_paragraph(
                    &mut html,
                    &mut paragraph,
                    paragraph_style,
                    modern,
                    self.indent_spaces,
                );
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
                append_merged_paragraph(
                    &mut html,
                    &mut paragraph,
                    paragraph_style,
                    modern,
                    self.indent_spaces,
                );
                if !content.is_empty() {
                    html.push_str(&paragraph_open(modern, false, style, eol));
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
            } else {
                let previous = paragraph.chars().last().unwrap_or(' ');
                let next = content.chars().next().unwrap_or(' ');
                if previous.is_ascii_alphanumeric() && next.is_ascii_alphanumeric() {
                    paragraph.push(' ');
                }
                paragraph.push_str(content);
            }
            if html.len() + paragraph.len() >= 1024 * 1024 {
                append_merged_paragraph(
                    &mut html,
                    &mut paragraph,
                    paragraph_style,
                    modern,
                    self.indent_spaces,
                );
                self.page(title, &html, kind)?;
                html.clear();
                pages += 1;
            }
        }
        append_merged_paragraph(
            &mut html,
            &mut paragraph,
            paragraph_style,
            modern,
            self.indent_spaces,
        );
        if !html.is_empty() || pages == 0 {
            self.page(title, &html, kind)?;
        }
        Ok(())
    }

    fn part_title(&mut self, name: &str) -> Result<(), String> {
        // The `id="chapter"` target keeps boko's element-anchor conversion valid
        // if a grouped volume has no lead page of its own.
        let html = format!(
            r#"<section epub:type="part"><h1 id="chapter" style="text-align:center;white-space:normal">{name}</h1></section>"#
        );
        self.page(name, &html, PageKind::PartTitle)
    }

    fn finish(mut self, title: &str, identifier: &str) -> Result<Vec<u8>, String> {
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

fn edition_metadata(edition: &crate::workflow::Edition) -> Result<String, String> {
    let mut tags = String::new();
    if let Some(date) = metadata_text("出版日期", &edition.date, 10)? {
        let valid = || -> Option<()> {
            let mut fields = date.split('-');
            let year = fields.next()?.parse::<u32>().ok()?;
            let month = fields.next()?.parse::<usize>().ok()?;
            let day = fields.next()?.parse::<usize>().ok()?;
            let leap =
                year.is_multiple_of(4) && (!year.is_multiple_of(100) || year.is_multiple_of(400));
            let max = [
                0,
                31,
                28 + usize::from(leap),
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
            ]
            .get(month)
            .copied()?;
            (year > 0 && day > 0 && day <= max && date == format!("{year:04}-{month:02}-{day:02}"))
                .then_some(())
        };
        valid().ok_or("出版日期应为有效的 YYYY-MM-DD 日期。")?;
        write!(tags, "<dc:date>{date}</dc:date>").unwrap();
    }
    if let Some(series) = metadata_text("系列", &edition.series, 512)? {
        write!(tags,r##"<meta property="belongs-to-collection" id="series">{series}</meta><meta refines="#series" property="collection-type">series</meta><meta name="calibre:series" content="{series}"/>"##).unwrap();
        if let Some(index) = edition.series_index {
            write!(tags,r##"<meta refines="#series" property="group-position">{index}</meta><meta name="calibre:series_index" content="{index}"/>"##).unwrap();
        }
    } else if edition.series_index.is_some() {
        return Err("系列序号需要系列名。".into());
    }
    Ok(tags)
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

fn publication_id(
    text: &str,
    plan: Option<&DesktopPlan>,
    edition: &crate::workflow::Edition,
) -> Result<String, String> {
    let identifier = if plan.is_some_and(|plan| plan.layout.refresh_identifier) {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |duration| duration.as_nanos());
        let mut hasher = Sha256::new();
        hasher.update(text.as_bytes());
        hasher.update(b"\0");
        hasher.update(stamp.to_le_bytes());
        format!("urn:sha256:{:x}", hasher.finalize())
    } else if let Some(id) = metadata_text("书籍标识符", &edition.identifier, 512)? {
        if id.contains(char::is_whitespace) {
            return Err("标识符不能含空白。".into());
        }
        id
    } else {
        format!("urn:sha256:{:x}", Sha256::digest(text.as_bytes()))
    };
    Ok(identifier)
}
