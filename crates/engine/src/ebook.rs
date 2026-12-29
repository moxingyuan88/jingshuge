//! EPUB and DOCX import with supported rich content, and EPUB 3 creation in memory.
//! The caller owns file selection, output collision checks and atomic writes.

use std::fs::File;
use std::path::Path;

use crate::api::EngineError;
use archive::Archive;
use roxmltree::{Document, ParsingOptions};

mod archive;
mod entities;
mod extract;
mod layout;
mod package;
pub(crate) mod rich;
#[cfg(test)]
mod rich_tests;
#[cfg(test)]
mod rich_v2_tests;
#[cfg(test)]
mod tests;

pub use package::epub;
#[cfg(test)]
pub(crate) use package::epub_with_progress;
pub(crate) use package::epub_with_progress_mode;
pub(crate) use package::{ExportImageFile, ExportImageToken, RichExtras};
pub(crate) use rich::LineStyle;

const MAX_ARCHIVE: u64 = 256 * 1024 * 1024;
// Leave headroom below the classic ZIP entry-count sentinel (65,535).
const MAX_ENTRIES: usize = 60_000;
const MAX_DOCX_ENTRIES: usize = 20_000;
const MAX_PART: u64 = 64 * 1024 * 1024;
const MAX_EXPANDED: u64 = 256 * 1024 * 1024;
const MAX_TEXT: usize = 128 * 1024 * 1024;
const MAX_DEPTH: usize = 32;
const LIMIT: &str = "电子书内容过大，超过当前处理上限。";

impl Archive {
    fn read(&mut self, name: &str) -> Result<String, String> {
        let mut bytes = self.bytes(name)?;
        if bytes.starts_with(&[0xff, 0xfe]) || bytes.starts_with(&[0xfe, 0xff]) {
            let decoder = if bytes[0] == 0xff {
                encoding_rs::UTF_16LE
            } else {
                encoding_rs::UTF_16BE
            };
            return decoder
                .decode_without_bom_handling_and_without_replacement(&bytes[2..])
                .map(std::borrow::Cow::into_owned)
                .ok_or_else(|| "电子书中的 UTF-16 文本损坏。".into());
        }
        if bytes.starts_with(b"\xef\xbb\xbf") {
            bytes.drain(..3);
        }
        String::from_utf8(bytes).map_err(|_| "电子书文本须采用 UTF-8 或带 BOM 的 UTF-16。".into())
    }
}

/// Extract plain text from the EPUB spine or the Word main document.
///
/// # Errors
/// Returns a Chinese error for malformed, unsupported or oversized inputs.
/// ZIP entries are read in memory. No embedded links are opened.
pub fn import(path: &Path) -> Result<String, String> {
    import_checked(path)
        .map(|(text, _, _)| text)
        .map_err(|e| e.message)
}

/// 正文或封面中的行内/独立插图锚点。含 NUL，自动受清理与手动改行保护。
pub(crate) const IMAGE_TOKEN: &str = "\0\u{FFFC}";

/// 统计书稿文本中的 NUL 字符数。内部图片锚点 `IMAGE_TOKEN` 自带一个 NUL，
/// 它不是书稿里的非法控制字符，因此先从统计中剔除。
pub(crate) fn nul_character_count(text: &str) -> usize {
    if text.contains(IMAGE_TOKEN) {
        text.replace(IMAGE_TOKEN, "")
            .bytes()
            .filter(|&byte| byte == 0)
            .count()
    } else {
        text.bytes().filter(|&byte| byte == 0).count()
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum ImageKind {
    Png,
    Jpeg,
    Gif,
    WebP,
}

impl ImageKind {
    pub(crate) fn from_header(head: &[u8]) -> Option<Self> {
        if head.starts_with(b"\x89PNG\r\n\x1a\n") {
            Some(Self::Png)
        } else if head.starts_with(&[0xFF, 0xD8, 0xFF]) {
            Some(Self::Jpeg)
        } else if head.starts_with(b"GIF87a") || head.starts_with(b"GIF89a") {
            Some(Self::Gif)
        } else if head.len() >= 12 && head.starts_with(b"RIFF") && &head[8..12] == b"WEBP" {
            Some(Self::WebP)
        } else {
            None
        }
    }

    pub(crate) fn extension(self) -> &'static str {
        match self {
            Self::Png => "png",
            Self::Jpeg => "jpg",
            Self::Gif => "gif",
            Self::WebP => "webp",
        }
    }

    pub(crate) fn mime_type(self) -> &'static str {
        match self {
            Self::Png => "image/png",
            Self::Jpeg => "image/jpeg",
            Self::Gif => "image/gif",
            Self::WebP => "image/webp",
        }
    }
}

#[derive(Clone, Debug)]
pub(crate) struct ImageAsset {
    pub path: String,
    pub alt: String,
    pub kind: ImageKind,
}

#[derive(Default)]
pub(crate) struct SourceInfo {
    pub title: Option<String>,
    pub author: Option<String>,
    pub publisher: Option<String>,
    pub description: Option<String>,
    pub translator: Option<String>,
    pub isbn: Option<String>,
    pub language: Option<String>,
    pub subjects: Vec<String>,
    pub cover: Vec<u8>,
    pub cover_kind: Option<ImageKind>,
    pub images: Vec<ImageAsset>,
    pub outline: Option<crate::source_outline::SourceOutline>,
    /// 按导入文本 1-based 行号对应的富样式旁表（纯文本或全默认样式时不产生特殊样式）。
    pub line_styles: Vec<LineStyle>,
    /// 清洗后的原书本地 CSS（默认不启用，仅在导出开关打开时带入）。
    pub source_css: String,
}

pub(crate) fn clean_meta_value(value: &str, max_bytes: usize) -> Option<String> {
    let joined = value.split_whitespace().collect::<Vec<_>>().join(" ");
    let mut out = String::new();
    for c in joined.chars() {
        if !matches!(c, '\t' | '\n' | '\r') && (c < ' ' || matches!(c, '\u{fffe}' | '\u{ffff}')) {
            continue;
        }
        if out.len() + c.len_utf8() > max_bytes {
            break;
        }
        out.push(c);
    }
    let trimmed = out.trim();
    (!trimmed.is_empty()).then(|| trimmed.to_owned())
}

impl SourceInfo {
    pub(crate) fn metadata(&self) -> crate::api::BookMetadata {
        let mut subjects: Vec<String> = Vec::new();
        for raw in &self.subjects {
            if subjects.len() >= package::metadata_limits().2 {
                break;
            }
            if let Some(s) = clean_meta_value(raw, package::metadata_limits().1)
                && !subjects.contains(&s)
            {
                subjects.push(s);
            }
        }
        crate::api::BookMetadata {
            translator: self
                .translator
                .as_deref()
                .and_then(|v| clean_meta_value(v, package::metadata_limits().0))
                .unwrap_or_default(),
            publisher: self
                .publisher
                .as_deref()
                .and_then(|v| clean_meta_value(v, package::metadata_limits().3))
                .unwrap_or_default(),
            isbn: self.isbn.clone().unwrap_or_default(),
            language: self.language.clone().unwrap_or_default(),
            subjects,
            description: self.description.as_deref().map_or_else(String::new, |v| {
                let mut out = String::new();
                for c in v.chars() {
                    if !matches!(c, '\t' | '\n' | '\r')
                        && (c < ' ' || matches!(c, '\u{fffe}' | '\u{ffff}'))
                    {
                        continue;
                    }
                    if out.len() + c.len_utf8() > 8 * 1024 {
                        break;
                    }
                    out.push(c);
                }
                out.trim().to_owned()
            }),
        }
    }
}

/// 导出时从源 EPUB 或 DOCX 压缩包读取去重后的插图字节，返回（实际格式, 字节）列表。
pub(crate) fn read_epub_images(
    source: &Path,
    wanted: &[(String, ImageKind)],
) -> Result<Vec<(ImageKind, Vec<u8>)>, EngineError> {
    let file = File::open(source)
        .map_err(|_| EngineError::new("input.read_failed", "无法重新读取原电子书以提取插图。"))?;
    let meta = file.metadata().map_err(|_| "无法读取电子书大小。")?;
    if !meta.is_file() || meta.len() > MAX_ARCHIVE {
        return Err(EngineError::new("input.limit_exceeded", "电子书文件过大。"));
    }
    let mut archive = Archive::open(file, source)?;
    let mut out = Vec::with_capacity(wanted.len());
    for (path, kind) in wanted {
        let bytes = archive.bytes(path).map_err(|msg| {
            EngineError::new(
                "input.read_failed",
                format!("原电子书中的插图无法读取，请重新导入。{msg}"),
            )
        })?;
        let detected = ImageKind::from_header(&bytes).unwrap_or(*kind);
        out.push((detected, bytes));
    }
    Ok(out)
}

pub(crate) fn import_checked(path: &Path) -> Result<(String, u64, SourceInfo), EngineError> {
    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or_default();
    if !ext.eq_ignore_ascii_case("epub") && !ext.eq_ignore_ascii_case("docx") {
        return Err("请选择 EPUB 或 DOCX 文件。".into());
    }
    let file = File::open(path).map_err(|error| {
        let code = match error.kind() {
            std::io::ErrorKind::NotFound => "input.not_found",
            std::io::ErrorKind::PermissionDenied => "input.permission_denied",
            _ => "input.read_failed",
        };
        EngineError::new(code, "无法打开电子书，请检查文件和读取权限。")
    })?;
    let meta = file.metadata().map_err(|_| "无法读取电子书大小。")?;
    if !meta.is_file() || meta.len() > MAX_ARCHIVE {
        let code = if meta.is_file() {
            "input.limit_exceeded"
        } else {
            "input.not_file"
        };
        return Err(EngineError::new(
            code,
            "请选择不超过 256 MiB 的普通电子书文件。",
        ));
    }
    let mut archive = Archive::open(file, path)?;
    let mut info = SourceInfo::default();
    let text = if ext.eq_ignore_ascii_case("epub") {
        let text = extract::epub_text(&mut archive, &mut info)?;
        archive.check_duplicates()?;
        text
    } else {
        extract::docx_text(&mut archive, &mut info)?
    };
    if text.replace(IMAGE_TOKEN, "").trim().is_empty() {
        return Err("电子书中没有可提取的文字，纯图片或固定版式电子书暂不支持整理导入。".into());
    }
    crate::structure::check_line_budget(&text)
        .map_err(|_| EngineError::new("input.limit_exceeded", "电子书正文超过 4,194,304 行。"))?;
    Ok((text, meta.len(), info))
}

// roxmltree descends recursively before a caller can inspect its tree.
// Check nesting iteratively before parsing, ignoring markup in quoted
// attributes, character data, comments and processing instructions.
fn check_xml_depth(mut text: &str) -> Result<(), String> {
    const BAD: &str = "电子书 XML 标记不完整。";
    let mut depth = 0_usize;
    while let Some((_, tag)) = text.split_once('<') {
        let end = if tag.starts_with("!--") {
            Some("-->")
        } else if tag.starts_with("![CDATA[") {
            Some("]]>")
        } else if tag.starts_with('?') {
            Some("?>")
        } else if tag.starts_with('!') {
            return Err("暂不支持含 DTD 声明或自定义实体的电子书。".into());
        } else {
            None
        };
        if let Some(marker) = end {
            text = tag.split_once(marker).ok_or(BAD)?.1;
            continue;
        }
        let mut quote = None;
        let position = tag
            .bytes()
            .position(|c| {
                if let Some(q) = quote {
                    if q == c {
                        quote = None;
                    }
                } else if c == b'>' {
                    return true;
                } else if c == b'\'' || c == b'"' {
                    quote = Some(c);
                }
                false
            })
            .ok_or(BAD)?;
        if tag.starts_with('/') {
            depth = depth.checked_sub(1).ok_or(BAD)?;
        } else if !tag[..position].ends_with('/') {
            depth += 1;
            if depth > MAX_DEPTH {
                return Err("电子书 XML 嵌套超过 32 层。".into());
            }
        }
        text = &tag[position + 1..];
    }
    Ok(())
}

fn xml(text: &str) -> Result<Document<'_>, String> {
    check_xml_depth(text)?;
    let options = ParsingOptions {
        allow_dtd: false,
        nodes_limit: 1_500_000,
        entity_resolver: None,
    };
    Document::parse_with_options(text, options).map_err(|err| match err {
        roxmltree::Error::NodesLimitReached => "电子书 XML 的节点数量超过限制。".into(),
        roxmltree::Error::DtdDetected => "暂不支持含 DTD 声明或自定义实体的电子书。".into(),
        _ => format!("电子书 XML 格式有误，位置在第 {} 行。", err.pos().row),
    })
}

// Resolve an archive URI without ever turning it into an operating-system path.
fn part(base: &str, href: &str) -> Result<String, String> {
    const BAD: &str = "电子书正文引用必须指向压缩包内的有效文件。";
    let raw = href.split(['#', '?']).next().unwrap_or_default();
    let mut bytes = raw.bytes();
    let mut out = Vec::with_capacity(raw.len());
    while let Some(c) = bytes.next() {
        if c == b'%' {
            let mut digit = || {
                bytes
                    .next()
                    .and_then(|b| char::from(b).to_digit(16))
                    .ok_or(BAD)
            };
            out.push(u8::try_from(digit()? * 16 + digit()?).map_err(|_| BAD)?);
        } else {
            out.push(c);
        }
    }
    let path = String::from_utf8(out).map_err(|_| BAD)?;
    let has_scheme_prefix = !path.starts_with('/')
        && path
            .split('/')
            .next()
            .and_then(|seg| seg.split_once(':'))
            .is_some_and(|(scheme, _)| {
                let mut bytes = scheme.bytes();
                matches!(bytes.next(), Some(b) if b.is_ascii_alphabetic())
                    && bytes.all(|b| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'-' | b'.'))
            });
    if path.is_empty() || path.starts_with("//") || path.contains(['\\', '\0']) || has_scheme_prefix
    {
        return Err(BAD.into());
    }
    let mut parts = Vec::new();
    if !path.starts_with('/') {
        parts.extend(base.split('/').filter(|s| !s.is_empty()));
    }
    for piece in path.split('/') {
        match piece {
            "" | "." => (),
            ".." => {
                parts.pop().ok_or(BAD)?;
            }
            _ => parts.push(piece),
        }
    }
    if parts.is_empty() {
        return Err(BAD.into());
    }
    Ok(parts.join("/"))
}
