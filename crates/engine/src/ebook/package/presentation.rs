//! EPUB stylesheet, typography, font and presentation options.

use std::fmt::Write as _;

use super::super::layout::Style;
use super::metadata::{metadata_after_language, metadata_before_language, metadata_language};
use crate::api::{DesktopPlan, LayoutPlan};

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
pub(super) enum ParagraphMode {
    Lines,
    Merge,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum ReaderLayout {
    Preserve,
    Standard,
    NoIndent,
    /// `WeChat` Reading drops leading full-width spaces and mostly ignores the
    /// external stylesheet, so this layout writes an inline `text-indent`.
    IndentCss,
}

impl ReaderLayout {
    fn parse(value: &str) -> Result<Self, String> {
        match value.trim() {
            "" | "preserve" | "classic" => Ok(Self::Preserve),
            "standard" => Ok(Self::Standard),
            "no-indent" | "no_indent" => Ok(Self::NoIndent),
            "indent-css" | "indent_css" => Ok(Self::IndentCss),
            _ => Err("阅读排版仅支持 standard、no-indent、indent-css 或 preserve。".into()),
        }
    }

    pub(super) fn modern(self) -> bool {
        !matches!(self, Self::Preserve)
    }

    /// First-line indent written into the paragraph's inline style.
    pub(super) fn inline_indent(self) -> bool {
        self == Self::IndentCss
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
pub(super) enum PageKind {
    Body,
    Part,
    PartTitle,
}

pub(super) fn heading_open(modern: bool, eol: &str) -> String {
    if modern {
        format!(
            r#"<h1 id="chapter" style="text-align:center;white-space:normal" data-eol="{eol}">"#
        )
    } else {
        format!(r#"<h1 id="chapter" data-eol="{eol}">"#)
    }
}

pub(super) fn paragraph_open(
    modern: bool,
    anchored: bool,
    style: Style,
    eol: &str,
    inline_indent: bool,
) -> String {
    let id = if anchored { r#" id="chapter""# } else { "" };
    if !modern {
        let class = match style {
            Style::Plain => "",
            Style::Note => r#" class="note""#,
            Style::Verse => r#" class="verse""#,
        };
        return format!(r#"<p{id}{class} data-eol="{eol}">"#);
    }
    let indent = if inline_indent {
        "text-indent:2em;"
    } else {
        ""
    };
    match style {
        Style::Plain => format!(
            r#"<p{id} style="{indent}text-align:justify;text-justify:inter-ideograph;white-space:normal;word-break:normal;line-break:strict" data-eol="{eol}">"#
        ),
        Style::Note => format!(
            r#"<p{id} class="note" style="font-size:.9em;margin-left:1em;white-space:normal;text-align:justify" data-eol="{eol}">"#
        ),
        Style::Verse => format!(
            r#"<p{id} class="verse" style="text-align:center;font-style:italic;white-space:normal" data-eol="{eol}">"#
        ),
    }
}

pub(super) fn trim_modern(line: &str) -> &str {
    line.trim_matches([' ', '\t', '\u{3000}'])
}

const COVER_LIMIT: usize = 16 * 1024 * 1024;
const FONT_LIMIT: usize = 32 * 1024 * 1024;
const CUSTOM_CSS_LIMIT: usize = 64 * 1024;

const FONT_NAME_LIMIT: usize = 128;
const FONT_SIZE_RANGE: std::ops::RangeInclusive<u32> = 50..=300;
const LINE_HEIGHT_RANGE: std::ops::RangeInclusive<u32> = 100..=300;
const PAGE_MARGIN_MAX: u32 = 200;
const FIRST_LINE_INDENT_MAX: u32 = 100;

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

pub(super) struct FontAsset {
    family: String,
    extension: &'static str,
    format: &'static str,
    pub(super) bytes: Vec<u8>,
}

impl FontAsset {
    fn href(&self) -> String {
        format!("fonts/font.{}", self.extension)
    }

    pub(super) fn path(&self) -> String {
        format!("EPUB/fonts/font.{}", self.extension)
    }

    fn media_type(&self) -> &'static str {
        if self.extension == "otf" {
            "font/otf"
        } else {
            "font/ttf"
        }
    }

    pub(super) fn manifest_item(&self) -> String {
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
pub(crate) const SOURCE_CSS_LIMIT: usize = 256 * 1024;

fn skip_quoted(bytes: &[u8], mut i: usize) -> usize {
    let quote = bytes[i];
    i += 1;
    while i < bytes.len() {
        if bytes[i] == b'\\' {
            i = (i + 2).min(bytes.len());
            continue;
        }
        i += 1;
        if bytes[i - 1] == quote {
            break;
        }
    }
    i
}

/// 去掉 @import ...;（先解码 CSS 转义并去注释后再调用，避免混淆绕过）。
fn strip_css_imports(css: &str) -> String {
    let bytes = css.as_bytes();
    let mut out = String::with_capacity(css.len());
    let mut i = 0;
    while i < bytes.len() {
        if matches!(bytes[i], b'\'' | b'"') {
            let next = skip_quoted(bytes, i);
            out.push_str(&css[i..next]);
            i = next;
            continue;
        }
        if bytes[i] == b'@'
            && css[i..]
                .get(..7)
                .is_some_and(|s| s.eq_ignore_ascii_case("@import"))
        {
            let after = i + 7;
            let next_ok = bytes
                .get(after)
                .is_none_or(|b| b.is_ascii_whitespace() || matches!(b, b'(' | b'\'' | b'"'));
            if next_ok {
                let mut j = after;
                while j < bytes.len() {
                    if matches!(bytes[j], b'\'' | b'"') {
                        j = skip_quoted(bytes, j);
                        continue;
                    }
                    if bytes[j] == b';' {
                        j += 1;
                        break;
                    }
                    if matches!(bytes[j], b'{' | b'}') {
                        break;
                    }
                    j += 1;
                }
                i = j;
                continue;
            }
        }
        let ch = css[i..].chars().next().unwrap_or('\u{fffd}');
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

fn is_css_ident_char(ch: char) -> bool {
    ch.is_alphanumeric() || ch == '-' || ch == '_' || !ch.is_ascii()
}

fn keep_css_resource(inner: &str) -> bool {
    inner.to_ascii_lowercase().starts_with("data:") || inner.starts_with('#')
}

fn matching_paren(bytes: &[u8], open: usize) -> Option<usize> {
    let mut depth = 1_usize;
    let mut p = open + 1;
    while p < bytes.len() {
        if matches!(bytes[p], b'\'' | b'"') {
            p = skip_quoted(bytes, p);
            continue;
        }
        if bytes[p] == b'(' {
            depth += 1;
        } else if bytes[p] == b')' {
            depth -= 1;
            if depth == 0 {
                return Some(p);
            }
        }
        p += 1;
    }
    None
}

/// `image()` 与 `image-set()` 中的字符串参数也是 URL，仅保留 `data:` 与 `#`。
fn neutralize_image_strings(css: &str) -> String {
    let bytes = css.as_bytes();
    let mut out = String::with_capacity(css.len());
    let mut i = 0;
    while i < bytes.len() {
        if matches!(bytes[i], b'\'' | b'"') {
            let next = skip_quoted(bytes, i);
            let end_quote = if next > i + 1 && bytes[next - 1] == bytes[i] {
                next - 1
            } else {
                next
            };
            let inner = &css[i + 1..end_quote];
            if keep_css_resource(inner.trim()) {
                out.push_str(&css[i..next]);
            } else {
                out.push_str("none");
            }
            i = next;
            continue;
        }
        let ch = css[i..].chars().next().unwrap_or('\u{fffd}');
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

/// 将非 `data:`/`#` 的 `url(...)` 与 `image()`/`image-set()` 外部字符串替换为 `none`，保证导出 EPUB 不请求外部或缺失本地资源。
fn neutralize_css_urls(css: &str) -> String {
    neutralize_css_functions(css, 0)
}

fn neutralize_css_functions(css: &str, depth: usize) -> String {
    const IMAGE_FUNCS: [&str; 3] = ["-webkit-image-set", "image-set", "image"];
    let bytes = css.as_bytes();
    let mut out = String::with_capacity(css.len());
    let mut i = 0;
    while i < bytes.len() {
        if matches!(bytes[i], b'\'' | b'"') {
            let next = skip_quoted(bytes, i);
            out.push_str(&css[i..next]);
            i = next;
            continue;
        }
        let ident_boundary = css[..i]
            .chars()
            .next_back()
            .is_none_or(|c| !is_css_ident_char(c));
        if ident_boundary
            && css[i..]
                .get(..3)
                .is_some_and(|s| s.eq_ignore_ascii_case("url"))
        {
            let mut k = i + 3;
            while k < bytes.len() && bytes[k].is_ascii_whitespace() {
                k += 1;
            }
            if bytes.get(k) == Some(&b'(') {
                let mut p = k + 1;
                while p < bytes.len() && bytes[p] != b')' {
                    if matches!(bytes[p], b'\'' | b'"') {
                        p = skip_quoted(bytes, p);
                    } else {
                        p += 1;
                    }
                }
                if p < bytes.len() {
                    if keep_css_resource(css[k + 1..p].trim()) {
                        out.push_str(&css[i..=p]);
                    } else {
                        out.push_str("none");
                    }
                    i = p + 1;
                    continue;
                }
            }
        }
        if ident_boundary
            && let Some(keyword) = IMAGE_FUNCS.iter().find(|kw| {
                css[i..]
                    .get(..kw.len())
                    .is_some_and(|s| s.eq_ignore_ascii_case(kw))
            })
        {
            let mut k = i + keyword.len();
            while k < bytes.len() && bytes[k].is_ascii_whitespace() {
                k += 1;
            }
            if bytes.get(k) == Some(&b'(')
                && let Some(close) = matching_paren(bytes, k)
            {
                if depth >= 32 {
                    out.push_str("none");
                } else {
                    let inner = neutralize_css_functions(&css[k + 1..close], depth + 1);
                    out.push_str(&css[i..=k]);
                    out.push_str(&neutralize_image_strings(&inner));
                    out.push(')');
                }
                i = close + 1;
                continue;
            }
        }
        let ch = css[i..].chars().next().unwrap_or('\u{fffd}');
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

fn strip_important(css: &str) -> String {
    let bytes = css.as_bytes();
    let mut out = String::with_capacity(css.len());
    let mut i = 0;
    while i < bytes.len() {
        if matches!(bytes[i], b'\'' | b'"') {
            let next = skip_quoted(bytes, i);
            out.push_str(&css[i..next]);
            i = next;
            continue;
        }
        if bytes[i] == b'!' {
            let mut j = i + 1;
            while j < bytes.len() && bytes[j].is_ascii_whitespace() {
                j += 1;
            }
            if css[j..]
                .get(..9)
                .is_some_and(|s| s.eq_ignore_ascii_case("important"))
                && bytes
                    .get(j + 9)
                    .is_none_or(|b| !b.is_ascii_alphanumeric() && !matches!(b, b'-' | b'_'))
            {
                i = j + 9;
                continue;
            }
        }
        let ch = css[i..].chars().next().unwrap_or('\u{fffd}');
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

/// 清洗原书 CSS：去注释与转义混淆后剔除 `@import`、非 `data:`/`#` 的 `url(...)` 与 `image()` 外部字符串、`!important`，
/// 并截断到最后一个完整规则边界，确保总大小不超过上限。
pub(crate) fn sanitize_source_css(css: &str) -> String {
    let normalized = strip_css_comments(&decode_css_escapes(css));
    let mut clean = String::with_capacity(normalized.len());
    for ch in normalized.chars() {
        if (ch < ' ' && !matches!(ch, '\t' | '\n' | '\r')) || matches!(ch, '\u{fffe}' | '\u{ffff}')
        {
            continue;
        }
        clean.push(ch);
    }
    let clean = strip_css_imports(&clean);
    let clean = neutralize_css_urls(&clean);
    let clean = strip_important(&clean);
    if clean.len() <= SOURCE_CSS_LIMIT {
        return clean;
    }
    let mut cut = SOURCE_CSS_LIMIT;
    while cut > 0 && !clean.is_char_boundary(cut) {
        cut -= 1;
    }
    clean[..last_rule_end(&clean[..cut])].to_owned()
}

/// 找到不超过字节上限的最后一个完整顶层规则末尾，忽略字符串内的括号与花括号。
fn last_rule_end(prefix: &str) -> usize {
    let bytes = prefix.as_bytes();
    let mut depth = 0_usize;
    let mut last_end = 0_usize;
    let mut i = 0_usize;
    while i < bytes.len() {
        if matches!(bytes[i], b'\'' | b'"') {
            i = skip_quoted(bytes, i);
            continue;
        }
        match bytes[i] {
            b'{' => depth += 1,
            b'}' => {
                depth = depth.saturating_sub(1);
                if depth == 0 {
                    last_end = i + 1;
                }
            }
            _ => {}
        }
        i += 1;
    }
    last_end
}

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
pub(crate) fn valid_png(bytes: &[u8]) -> bool {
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
    source_css: &str,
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
    if reader.inline_indent() {
        css.push_str("\np{text-indent:2em}");
    }
    if !source_css.trim().is_empty() {
        css.push('\n');
        css.push_str(source_css.trim());
        css.push('\n');
    }
    if !custom.is_empty() {
        css.push('\n');
        css.push_str(custom);
    }
    css
}

/// Everything the package builder derives from the desktop plan before any ZIP
/// entry is written.
pub(super) struct Presentation {
    pub(super) language: String,
    pub(super) author: Option<String>,
    pub(super) metadata_before_language: String,
    pub(super) metadata_after_language: String,
    pub(super) cover_png: Vec<u8>,
    pub(super) toc_page: bool,
    pub(super) css: String,
    pub(super) font: Option<FontAsset>,
    pub(super) reader_layout: ReaderLayout,
    pub(super) indent_spaces: usize,
    pub(super) inline_indent: bool,
    pub(super) merge_lines: bool,
}

impl Presentation {
    pub(super) fn from_plan(plan: Option<&DesktopPlan>, source_css: &str) -> Result<Self, String> {
        let fallback = DesktopPlan::default();
        let plan = plan.unwrap_or(&fallback);
        let author = plan.author.trim();
        let author = (!author.is_empty()).then(|| author.to_owned());
        let language = metadata_language(&plan.metadata.language)?;
        validate_layout(&plan.layout)?;
        let reader_layout = ReaderLayout::parse(&plan.layout.reader_layout)?;
        let (family, font) = layout_font(&plan.layout)?;
        let clean_source_css = if plan.layout.preserve_source_css && !source_css.is_empty() {
            sanitize_source_css(source_css)
        } else {
            String::new()
        };
        let css = build_css(
            &plan.layout,
            font.as_ref(),
            family.as_deref(),
            reader_layout,
            &clean_source_css,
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
            inline_indent: reader_layout.inline_indent(),
            merge_lines: plan.layout.merge_lines,
        })
    }
}
