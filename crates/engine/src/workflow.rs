//! Source-bound cleanup and no-overwrite export for both front ends.
use std::collections::{HashMap, HashSet};
use std::io::Write;
use std::path::Path;

use serde::Serialize;
use sha2::{Digest, Sha256};
use tempfile::NamedTempFile;

use crate::api::{EngineError, ExportReceipt, ReviewEdit, ReviewPage, ReviewRow, read_error};
use crate::cleanup::{self, Suggestion};
use crate::structure::{self, BookStructure};
use crate::txt_inspection::{self, TxtEncoding, logical_lines};

pub(crate) fn with_document<T>(
    path: &Path,
    consume: impl FnOnce(
        &str,
        TxtEncoding,
        u64,
        &str,
        &crate::ebook::SourceInfo,
    ) -> Result<T, EngineError>,
) -> Result<T, EngineError> {
    with_source(path, |text, enc, size, format, info| {
        consume(text, enc, size, format, &info)
    })
}

pub(crate) fn source_book(
    text: &str,
    outline: Option<&crate::source_outline::SourceOutline>,
    exclusions: &structure::Exclusions,
) -> BookStructure {
    if let Some(o) = outline {
        let book = crate::source_outline::from_outline(text, o);
        if book.chapter_count() > 0 {
            return book;
        }
    }
    structure::parse_book_with(text, exclusions)
}

pub(crate) fn with_source<T>(
    path: &Path,
    consume: impl FnOnce(
        &str,
        TxtEncoding,
        u64,
        &str,
        crate::ebook::SourceInfo,
    ) -> Result<T, EngineError>,
) -> Result<T, EngineError> {
    let ext = path
        .extension()
        .and_then(|x| x.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    if ext == "txt" {
        txt_inspection::with_decoded(path, |text, enc, size| {
            structure::check_line_budget(text).map_err(|e| read_error(&e))?;
            consume(text, enc, size, "txt", crate::ebook::SourceInfo::default())
        })
        .map_err(|e| read_error(&e))?
    } else if matches!(ext.as_str(), "epub" | "docx") {
        let (text, size, info) = crate::ebook::import_checked(path)?;
        consume(&text, TxtEncoding::Utf8, size, &ext, info)
    } else {
        Err(EngineError::new(
            "input.unsupported",
            "请选择 TXT、EPUB 或 DOCX 书稿。",
        ))
    }
}

/// Read-only diagnostic failure shared by CLI `inspect`, `structure` and
/// `headings`. TXT inputs keep the historical structured error codes and detail
/// fields (plus a human-readable `message`); EPUB/DOCX archive and content
/// failures report the engine's `code` and `message`.
#[derive(Debug)]
pub enum SourceError {
    Inspection(txt_inspection::TxtInspectionError),
    Import(EngineError),
}

impl SourceError {
    fn from_engine(error: EngineError) -> Self {
        use txt_inspection::{IoFailureKind, ReadOperation, TxtInspectionError};
        let mapped = match error.code.as_str() {
            "input.not_found" => Some(TxtInspectionError::ReadFailed {
                operation: ReadOperation::Open,
                kind: IoFailureKind::NotFound,
            }),
            "input.permission_denied" => Some(TxtInspectionError::ReadFailed {
                operation: ReadOperation::Open,
                kind: IoFailureKind::PermissionDenied,
            }),
            "input.not_file" => Some(TxtInspectionError::NotARegularFile),
            "input.read_failed" => Some(TxtInspectionError::ReadFailed {
                operation: ReadOperation::Read,
                kind: IoFailureKind::Other,
            }),
            "input.unsupported" => Some(TxtInspectionError::UnsupportedExtension),
            _ => None,
        };
        mapped.map_or(Self::Import(error), Self::Inspection)
    }
}

fn diagnostic_encoding_label(encoding: TxtEncoding) -> &'static str {
    match encoding {
        TxtEncoding::Utf8 => "UTF-8",
        TxtEncoding::Utf8Bom => "UTF-8（BOM）",
        TxtEncoding::Utf16LeBom => "UTF-16 LE（BOM）",
        TxtEncoding::Utf16BeBom => "UTF-16 BE（BOM）",
        TxtEncoding::Gb18030 => "GB18030",
    }
}

fn diagnostic_message(error: &txt_inspection::TxtInspectionError) -> String {
    use txt_inspection::{IoFailureKind, ReadOperation, TxtInspectionError};
    match error {
        TxtInspectionError::UnsupportedExtension => "仅支持 TXT、EPUB 或 DOCX 书稿。".into(),
        TxtInspectionError::NotARegularFile => "路径必须指向普通文件。".into(),
        TxtInspectionError::TooManyLines { limit_lines } => {
            format!("整本分章的索引上限为 {limit_lines} 行，可使用 inspect 查看行级候选。")
        }
        TxtInspectionError::FileTooLarge {
            limit_bytes,
            observed_bytes,
        } => {
            format!("文件为 {observed_bytes} 字节，超过当前诊断的资源保护限额 {limit_bytes} 字节。")
        }
        TxtInspectionError::ReadFailed { operation, kind } => {
            let operation = match operation {
                ReadOperation::Open => "打开文件",
                ReadOperation::Metadata => "读取文件信息",
                ReadOperation::Read => "读取文件内容",
            };
            let kind = match kind {
                IoFailureKind::NotFound => "文件不存在",
                IoFailureKind::PermissionDenied => "没有访问权限",
                IoFailureKind::InvalidInput => "路径或输入无效",
                IoFailureKind::Interrupted => "读取被中断",
                IoFailureKind::UnexpectedEof => "文件意外结束",
                IoFailureKind::OutOfMemory => "内存不足",
                IoFailureKind::Other => "系统读取错误",
            };
            format!("{operation}时发生错误，{kind}。")
        }
        TxtInspectionError::DecodeFailed { encoding } => format!(
            "无法按 {} 完整解码，请检查文件编码。",
            diagnostic_encoding_label(*encoding)
        ),
    }
}

impl Serialize for SourceError {
    fn serialize<S: serde::Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        use serde::ser::SerializeMap;
        match self {
            Self::Inspection(error) => {
                use txt_inspection::TxtInspectionError;
                let mut map = serializer.serialize_map(None)?;
                match error {
                    TxtInspectionError::UnsupportedExtension => {
                        map.serialize_entry("code", &"unsupported_extension")?;
                    }
                    TxtInspectionError::NotARegularFile => {
                        map.serialize_entry("code", &"not_a_regular_file")?;
                    }
                    TxtInspectionError::TooManyLines { limit_lines } => {
                        map.serialize_entry("code", &"too_many_lines")?;
                        map.serialize_entry("limit_lines", limit_lines)?;
                    }
                    TxtInspectionError::FileTooLarge {
                        limit_bytes,
                        observed_bytes,
                    } => {
                        map.serialize_entry("code", &"file_too_large")?;
                        map.serialize_entry("limit_bytes", limit_bytes)?;
                        map.serialize_entry("observed_bytes", observed_bytes)?;
                    }
                    TxtInspectionError::ReadFailed { operation, kind } => {
                        map.serialize_entry("code", &"read_failed")?;
                        map.serialize_entry("operation", operation)?;
                        map.serialize_entry("kind", kind)?;
                    }
                    TxtInspectionError::DecodeFailed { encoding } => {
                        map.serialize_entry("code", &"decode_failed")?;
                        map.serialize_entry("encoding", encoding)?;
                    }
                }
                map.serialize_entry("message", &diagnostic_message(error))?;
                map.end()
            }
            Self::Import(error) => {
                let mut map = serializer.serialize_map(Some(2))?;
                map.serialize_entry("code", &error.code)?;
                map.serialize_entry("message", &error.message)?;
                map.end()
            }
        }
    }
}

impl std::fmt::Display for SourceError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Inspection(error) => formatter.write_str(&diagnostic_message(error)),
            Self::Import(error) => formatter.write_str(&error.message),
        }
    }
}

fn supported_source_ext(path: &Path) -> bool {
    path.extension()
        .and_then(|ext| ext.to_str())
        .is_some_and(|ext| {
            ext.eq_ignore_ascii_case("txt")
                || ext.eq_ignore_ascii_case("epub")
                || ext.eq_ignore_ascii_case("docx")
        })
}

/// Candidate-line diagnostic for TXT, EPUB or DOCX. For EPUB/DOCX it inspects
/// the extracted UTF-8 text (`encoding` is `utf8`, `input_bytes` is the archive
/// size); line-shape candidates do not replace the EPUB navigation outline.
///
/// # Errors
/// Returns an unsupported-extension, unreadable, archive or limit error.
pub fn inspect_source(
    path: &Path,
    max_preview: Option<usize>,
) -> Result<txt_inspection::TxtInspection, SourceError> {
    if !supported_source_ext(path) {
        return Err(SourceError::Inspection(
            txt_inspection::TxtInspectionError::UnsupportedExtension,
        ));
    }
    let is_txt = path
        .extension()
        .and_then(|ext| ext.to_str())
        .is_some_and(|ext| ext.eq_ignore_ascii_case("txt"));
    if is_txt {
        return txt_inspection::inspect_txt(path, max_preview).map_err(SourceError::Inspection);
    }
    with_source(path, |text, encoding, bytes, _, _| {
        Ok(txt_inspection::inspect_decoded(
            text,
            encoding,
            bytes,
            max_preview,
        ))
    })
    .map_err(SourceError::from_engine)
}

fn cleanup_option_exclusions(allow: &[String]) -> Result<structure::Exclusions, SourceError> {
    if allow.is_empty() {
        return Ok(structure::Exclusions::default());
    }
    crate::cleanup::exclusions(allow)
        .map_err(|message| SourceError::Import(EngineError::cleanup(message)))
}

/// Whole-book structure for TXT, EPUB or DOCX. EPUB books with a usable
/// navigation outline use that outline's volumes and chapters, so chapter
/// order and indices match `review` and `export`.
///
/// # Errors
/// Returns an unsupported-extension, unreadable, archive or limit error.
pub fn structure_source(path: &Path) -> Result<structure::TxtStructure, SourceError> {
    structure_source_with(path, &[])
}

/// Same as [`structure_source`] but accepts the shared cleanup options.
/// Only line-level exclusion rules (`exclude` in JSON rule packs, or the
/// encoded exclusion entries) change chapter and volume detection; invalid
/// cleanup entries fail with `cleanup.invalid`.
///
/// # Errors
/// Returns the same errors as [`structure_source`] plus cleanup option errors.
pub fn structure_source_with(
    path: &Path,
    allow: &[String],
) -> Result<structure::TxtStructure, SourceError> {
    if !supported_source_ext(path) {
        return Err(SourceError::Inspection(
            txt_inspection::TxtInspectionError::UnsupportedExtension,
        ));
    }
    let exclusions = cleanup_option_exclusions(allow)?;
    let is_txt = path
        .extension()
        .and_then(|ext| ext.to_str())
        .is_some_and(|ext| ext.eq_ignore_ascii_case("txt"));
    if is_txt {
        return structure::structure_txt_with(path, &exclusions).map_err(SourceError::Inspection);
    }
    with_source(path, |text, encoding, input_bytes, _, info| {
        let book = source_book(text, info.outline.as_ref(), &exclusions);
        let oversized = structure::oversized_chapters(&book, structure::OVERSIZED_BODY_UNITS);
        Ok(structure::TxtStructure {
            input_bytes,
            encoding,
            book,
            oversized_threshold: structure::OVERSIZED_BODY_UNITS,
            oversized_chapters: oversized,
        })
    })
    .map_err(SourceError::from_engine)
}

/// Non-standard heading review for TXT, EPUB or DOCX. EPUB books use the
/// navigation outline when available so chapter boundaries match `structure`.
///
/// # Errors
/// Returns an unsupported-extension, unreadable, archive or limit error.
pub fn heading_review_source(
    path: &Path,
) -> Result<Vec<crate::heading_review::HeadingSuggestion>, SourceError> {
    heading_review_source_with(path, &[])
}

/// Same as [`heading_review_source`] but accepts the shared cleanup options
/// so exclusion rules produce the same chapter candidates as `structure`.
///
/// # Errors
/// Returns the same errors as [`heading_review_source`] plus cleanup option errors.
pub fn heading_review_source_with(
    path: &Path,
    allow: &[String],
) -> Result<Vec<crate::heading_review::HeadingSuggestion>, SourceError> {
    if !supported_source_ext(path) {
        return Err(SourceError::Inspection(
            txt_inspection::TxtInspectionError::UnsupportedExtension,
        ));
    }
    let exclusions = cleanup_option_exclusions(allow)?;
    let is_txt = path
        .extension()
        .and_then(|ext| ext.to_str())
        .is_some_and(|ext| ext.eq_ignore_ascii_case("txt"));
    if is_txt {
        return crate::heading_review::review_txt_with(path, &exclusions)
            .map_err(SourceError::Inspection);
    }
    with_source(path, |text, _, _, _, info| {
        let book = source_book(text, info.outline.as_ref(), &exclusions);
        Ok(crate::heading_review::scan(text, &book))
    })
    .map_err(SourceError::from_engine)
}

pub(crate) fn fingerprint(text: &str) -> String {
    format!("{:x}", Sha256::digest(text.as_bytes()))
}

fn checked(text: &str, expected: Option<&str>) -> Result<String, EngineError> {
    let hash = fingerprint(text);
    if expected.is_some_and(|s| s != hash) {
        return Err(EngineError::new(
            "input.changed",
            "书稿内容已变化，请重新导入并复核后再导出。",
        ));
    }
    Ok(hash)
}

/// A review contains only flagged lines. Existing front ends opt into showing their text.
#[derive(Serialize)]
pub struct Review {
    pub fingerprint: String,
    pub volumes: usize,
    pub chapters: usize,
    pub total: usize,
    pub rows: Vec<ReviewRow>,
}

mod edition;
pub use edition::{Edition, Heading};
mod manual;
pub(crate) mod outline_guard;
mod split;
mod split_plan;
pub use manual::Revision;

pub(crate) fn preview_line(
    path: &Path,
    expected: &str,
    allow: &[String],
    line: usize,
) -> Result<crate::api::BodyLine, EngineError> {
    with_document(path, |text, _, _, _, info| {
        checked(text, Some(expected))?;
        let exclusions = crate::cleanup::exclusions(allow).map_err(EngineError::cleanup)?;
        let book = source_book(text, info.outline.as_ref(), &exclusions);
        manual::preview(text, &book, allow, line).map_err(Into::into)
    })
}

pub(crate) fn preview_large_lines(
    path: &Path,
    expected: &str,
    start_line: usize,
    count: usize,
) -> Result<crate::api::BodyRange, EngineError> {
    split::preview_large_lines(path, expected, start_line, count)
}

pub(crate) fn preview_chapter_split(
    path: &Path,
    expected: &str,
    allow: &[String],
    chapter_index: usize,
    line: usize,
    heading: &str,
) -> Result<crate::api::SplitPreview, EngineError> {
    split::preview_chapter_split(path, expected, allow, chapter_index, line, heading)
}

pub(crate) fn large_chapter_suggestions(
    path: &Path,
    expected: &str,
    chapter_index: usize,
) -> Result<Vec<crate::api::SplitSuggestion>, EngineError> {
    split::large_chapter_suggestions(path, expected, chapter_index)
}

pub(crate) fn large_chapter_split_plan(
    path: &Path,
    expected: &str,
    allow: &[String],
    chapter_index: usize,
) -> Result<crate::api::SplitPlan, EngineError> {
    split_plan::plan(path, expected, allow, chapter_index)
}

pub(crate) fn oversized_summary_lines(
    lines: &[&str],
    chapter: &structure::Chapter,
    is_last: bool,
) -> (String, String) {
    split_plan::oversized_summary_lines(lines, chapter, is_last)
}

fn rows(text: &str, suggestions: &[Suggestion], include_text: bool) -> Vec<ReviewRow> {
    let mut source = logical_lines(text).enumerate();
    suggestions
        .iter()
        .map(|item| {
            let original = if include_text {
                source
                    .find(|(i, _)| *i + 1 == item.line)
                    .map_or("", |(_, line)| line)
            } else {
                ""
            };
            ReviewRow {
                line: item.line,
                category_code: item.category().code().to_owned(),
                category_label: item.category().label().to_owned(),
                reason: item.reason.clone(),
                delete_line: item.replacement.is_empty(),
                original: original.into(),
                replacement: if include_text {
                    item.replacement.clone()
                } else {
                    String::new()
                },
            }
        })
        .collect()
}

/// # Errors
/// Returns a reader-facing error if the book cannot be read or the fingerprint changed.
pub fn review(
    path: &Path,
    expected: Option<&str>,
    allow: &[String],
    include_text: bool,
    offset: usize,
    limit: usize,
) -> Result<Review, String> {
    review_checked(path, expected, allow, include_text, offset, limit).map_err(|e| e.message)
}

fn review_checked(
    path: &Path,
    expected: Option<&str>,
    allow: &[String],
    include_text: bool,
    offset: usize,
    limit: usize,
) -> Result<Review, EngineError> {
    with_document(path, |text, _, _, _, info| {
        let fingerprint = checked(text, expected)?;
        crate::cleanup::validate_custom(allow).map_err(EngineError::cleanup)?;
        let exclusions = crate::cleanup::exclusions(allow).map_err(EngineError::cleanup)?;
        let book = source_book(text, info.outline.as_ref(), &exclusions);
        let changes = outline_guard::plan_for_source(text, &book, allow, info.outline.is_some());
        let total = changes.len();
        let range = offset.min(total)..offset.saturating_add(limit).min(total);
        Ok(Review {
            fingerprint,
            volumes: book.volumes.len(),
            chapters: book.chapter_count(),
            total,
            rows: rows(text, &changes[range], include_text),
        })
    })
}

pub(crate) fn page(
    path: &Path,
    hash: &str,
    allow: &[String],
    offset: usize,
) -> Result<ReviewPage, EngineError> {
    let data = review_checked(path, Some(hash), allow, true, offset, 128)?;
    Ok(ReviewPage {
        total: data.total,
        offset,
        rows: data.rows,
    })
}

/// Unless explicitly requested, exports preserve every line.
#[derive(Default)]
pub enum Selection<'a> {
    #[default]
    None,
    All,
    Lines(&'a [usize]),
    Edits(&'a [ReviewEdit]),
    Manual(&'a [Revision]),
    Combined(&'a [ReviewEdit], &'a [Revision]),
    Desktop(
        &'a [ReviewEdit],
        &'a [Revision],
        &'a crate::api::DesktopPlan,
    ),
}

pub struct ExportOptions<'a> {
    pub expected: Option<&'a str>,
    pub allow: &'a [String],
    pub selection: Selection<'a>,
    pub title: &'a str,
}

impl Selection<'_> {
    fn permits_multiline(&self) -> bool {
        matches!(self, Self::Desktop(..) | Self::Combined(..))
    }
}

fn select(changes: &mut [Suggestion], selection: &Selection<'_>) -> Result<HashSet<usize>, String> {
    let mut selected = HashSet::new();
    let mut overrides = HashMap::new();
    match selection {
        Selection::Desktop(edits, _, plan) => {
            let explicit = select(changes, &Selection::Edits(edits))?;
            selected.extend(changes.iter().map(|s| s.line));
            for &line in &plan.keep_lines {
                let line = usize::try_from(line).map_err(|_| "保留行号越界。")?;
                if explicit.contains(&line) || !selected.remove(&line) {
                    return Err("保留行与本次清理不匹配，请重新检查。".into());
                }
            }
            return Ok(selected);
        }
        Selection::None => return Ok(selected),
        Selection::All | Selection::Manual(_) => selected.extend(changes.iter().map(|s| s.line)),
        Selection::Lines(lines) => selected.extend(lines.iter().copied()),
        Selection::Edits(edits) | Selection::Combined(edits, _) => {
            for edit in *edits {
                if edit.replacement.contains(['\r', '\n', '\0']) || !selected.insert(edit.line) {
                    return Err("修订内容含有换行、空字符或重复行号。".into());
                }
                overrides.insert(edit.line, &edit.replacement);
            }
        }
    }
    let mut found = 0;
    for change in changes {
        if selected.contains(&change.line) {
            found += 1;
            if let Some(replacement) = overrides.get(&change.line) {
                change.replacement.clone_from(replacement);
            }
        }
    }
    if found != selected.len() {
        return Err("所选行已受保护或不在本次建议中，请重新复核。".into());
    }
    Ok(selected)
}

#[cfg(test)]
fn save_new(output: &Path, data: &[u8]) -> Result<(), String> {
    publish(output, data, &mut |_| Ok(())).map_err(|e| e.message)
}

fn publish(
    output: &Path,
    data: &[u8],
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<(), EngineError> {
    let dir = output
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let mut staged =
        NamedTempFile::new_in(dir).map_err(|_| "无法在目标文件夹创建文件，请检查目录和权限。")?;
    for chunk in data.chunks(1024 * 1024) {
        progress("写入临时文件")?;
        staged
            .write_all(chunk)
            .map_err(|_| "写入失败，请检查磁盘空间和权限。")?;
    }
    staged
        .as_file()
        .sync_all()
        .map_err(|_| "写入失败，请检查磁盘空间和权限。")?;
    progress("发布前检查")?;
    staged.persist_noclobber(output).map_err(|e| {
        if e.error.kind() == std::io::ErrorKind::AlreadyExists {
            EngineError::new("output.exists", "目标文件已存在，请另选文件名。")
        } else {
            EngineError::new(
                "output.publish_failed",
                "无法保存新文件，请检查文件名与目标文件夹权限。",
            )
        }
    })?;
    Ok(())
}

// Bind adjustments to chapter order, which the outline guard checks after cleanup.
fn adjust_volumes(
    book: &mut BookStructure,
    starts: &[crate::api::VolumeStart],
) -> Result<(), String> {
    use crate::structure::{SourceSpan, Volume};
    if starts.is_empty() {
        return Ok(());
    }
    if starts
        .windows(2)
        .any(|pair| pair[0].chapter_index >= pair[1].chapter_index)
    {
        return Err("卷首必须按章节顺序填写，且不能重复。".into());
    }
    let chapter_count = book.chapter_count();
    if starts
        .iter()
        .any(|start| start.chapter_index >= chapter_count)
    {
        return Err("卷首与当前目录不匹配。".into());
    }
    let mut pending = starts.iter().peekable();
    let mut index = 0;
    for mut volume in std::mem::take(&mut book.volumes) {
        let chapters = std::mem::take(&mut volume.chapters);
        for (local, chapter) in chapters.into_iter().enumerate() {
            if let Some(start) = pending.next_if(|start| start.chapter_index == index) {
                if local > 0 {
                    book.volumes.push(volume);
                    let line = chapter.source.start_line;
                    let byte = chapter.source.start_byte;
                    volume = Volume {
                        name: String::new(),
                        start_line: line,
                        lead: SourceSpan {
                            start_line: line,
                            end_line_exclusive: line,
                            start_byte: byte,
                            end_byte_exclusive: byte,
                        },
                        chapters: Vec::new(),
                    };
                }
                start.name.trim().clone_into(&mut volume.name);
            }
            volume.chapters.push(chapter);
            index += 1;
        }
        book.volumes.push(volume);
    }
    if pending.next().is_some() {
        return Err("卷首与当前目录不匹配。".into());
    }
    Ok(())
}

fn render_text(text: &str, rich_tokens: bool) -> Result<Vec<u8>, String> {
    if text.trim().is_empty() {
        return Err("没有可导出的正文，请检查书稿和已选建议。".into());
    }
    if rich_tokens {
        let plain = text
            .replace(crate::ebook::IMAGE_TOKEN, "[插图]")
            .replace(crate::ebook::rich::TABLE_CELL_SEP, "\t")
            .replace('\u{2028}', "\n");
        return Ok(plain.into_bytes());
    }
    Ok(text.as_bytes().to_vec())
}

#[allow(clippy::too_many_arguments)]
fn render_book(
    text: &str,
    book: &BookStructure,
    title: &str,
    format: &str,
    plan: Option<&crate::api::DesktopPlan>,
    edition: &Edition,
    rich: Option<&crate::ebook::RichExtras>,
    rich_tokens: bool,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<Vec<u8>, String> {
    if format == "txt" {
        return render_text(text, rich_tokens);
    }
    if format == "epub" {
        return crate::ebook::epub_with_progress_mode(
            text, book, title, plan, progress, false, edition, rich,
        );
    }
    if format == "azw3" || format == "kfx" {
        // boko's KFX navigation needs element anchors instead of `<body id="start">`.
        let epub = crate::ebook::epub_with_progress_mode(
            text, book, title, plan, progress, true, edition, rich,
        )?;
        return crate::boko::convert(&epub, format, progress);
    }
    Err("请选择扩展名为 .txt、.epub、.azw3 或 .kfx 的新文件。".into())
}

/// Recheck the snapshot and selected lines, then publish only a complete new file.
///
/// # Errors
/// Refuses a changed text, invalid edits, unreadable book or existing destination.
pub fn export(
    path: &Path,
    output: &Path,
    options: &ExportOptions<'_>,
) -> Result<ExportReceipt, String> {
    export_with_progress(path, output, options, |_| Ok(()))
}

/// The callback may stop the export through the final pre-publication check.
/// # Errors
/// Propagates cancellation and all errors from [`export`].
pub fn export_with_progress(
    path: &Path,
    output: &Path,
    options: &ExportOptions<'_>,
    progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<ExportReceipt, String> {
    export_checked(path, output, options, progress).map_err(|e| e.message)
}

pub(crate) fn export_checked(
    path: &Path,
    output: &Path,
    options: &ExportOptions<'_>,
    progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<ExportReceipt, EngineError> {
    export_edition(path, output, options, &Edition::default(), progress)
}

/// How to handle XML 1.0 control characters decoded from the manuscript.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum XmlSanitizeMode {
    Remove,
    Replace,
    Report,
}

impl XmlSanitizeMode {
    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Remove => "remove",
            Self::Replace => "replace",
            Self::Report => "report",
        }
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct XmlSanitizeStats {
    pub mode: &'static str,
    pub total: usize,
    pub modified: usize,
    pub by_codepoint: std::collections::BTreeMap<String, usize>,
    pub sample_lines: Vec<usize>,
}

fn is_xml_invalid_char(c: char) -> bool {
    (!matches!(c, '\t' | '\n' | '\r') && c < '\u{20}') || matches!(c, '\u{fffe}' | '\u{ffff}')
}

/// Scan or sanitize XML 1.0 control characters. Removing or replacing never
/// touches line breaks, so 1-based source line numbers stay unchanged.
#[must_use]
pub fn sanitize_xml_controls(text: &str, mode: XmlSanitizeMode) -> (String, XmlSanitizeStats) {
    let mut by_codepoint = std::collections::BTreeMap::new();
    let mut sample_lines = Vec::new();
    let mut total = 0usize;
    let mut line = 1usize;
    for c in text.chars() {
        if c == '\n' {
            line += 1;
        }
        if is_xml_invalid_char(c) {
            total += 1;
            *by_codepoint
                .entry(format!("U+{:04X}", u32::from(c)))
                .or_insert(0) += 1;
            if sample_lines.len() < 20 && sample_lines.last() != Some(&line) {
                sample_lines.push(line);
            }
        }
    }
    let modified = if matches!(mode, XmlSanitizeMode::Report) {
        0
    } else {
        total
    };
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        if is_xml_invalid_char(c) {
            match mode {
                XmlSanitizeMode::Remove => {}
                XmlSanitizeMode::Replace => out.push('\u{fffd}'),
                XmlSanitizeMode::Report => out.push(c),
            }
        } else {
            out.push(c);
        }
    }
    (
        out,
        XmlSanitizeStats {
            mode: mode.label(),
            total,
            modified,
            by_codepoint,
            sample_lines,
        },
    )
}

#[derive(Debug, Clone, Copy, Default)]
pub struct ExportTuning {
    pub xml_sanitize: Option<XmlSanitizeMode>,
}

#[derive(Debug, Clone)]
pub struct ExportDetails {
    pub cleanup_applied: usize,
    pub manual_applied: usize,
    pub xml_sanitization: Option<XmlSanitizeStats>,
    /// 导出成品（应用清理与修订后）中仍超过阈值的超大章数量。
    pub oversized_chapter_count: usize,
    /// 清理与修订前源稿结构中的超大章数量。
    pub source_oversized_chapter_count: usize,
}

struct DocumentCounts {
    cleanup_applied: usize,
    manual_applied: usize,
    oversized_chapter_count: usize,
    source_oversized_chapter_count: usize,
}

/// Export with an optional externally confirmed outline and publication metadata.
/// # Errors
/// Rejects invalid plans, mismatched manuscripts and existing destinations.
pub fn export_edition(
    path: &Path,
    output: &Path,
    options: &ExportOptions<'_>,
    edition: &Edition,
    progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<ExportReceipt, EngineError> {
    export_edition_with(
        path,
        output,
        options,
        edition,
        ExportTuning::default(),
        progress,
    )
    .map(|(receipt, _)| receipt)
}

/// Same as [`export_edition`], with optional XML control sanitization and a
/// breakdown of cleanup versus manual changes.
/// # Errors
/// Rejects invalid plans, mismatched manuscripts and existing destinations.
#[allow(clippy::too_many_lines)]
pub fn export_edition_with(
    path: &Path,
    output: &Path,
    options: &ExportOptions<'_>,
    edition: &Edition,
    tuning: ExportTuning,
    mut progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<(ExportReceipt, ExportDetails), EngineError> {
    progress("读取书稿")?;
    let ext = output
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    if !matches!(ext.as_str(), "txt" | "epub" | "azw3" | "kfx") {
        return Err("请选择扩展名为 .txt、.epub、.azw3 或 .kfx 的新文件。".into());
    }
    validate_output_path(output, &ext)?;
    with_source(path, |text, _, _, format, info| {
        let source_hash = checked(text, options.expected)?;
        let (cleaned, xml_stats) = match tuning.xml_sanitize {
            Some(mode) => {
                let (out, stats) = sanitize_xml_controls(text, mode);
                (std::borrow::Cow::Owned(out), Some(stats))
            }
            None => (std::borrow::Cow::Borrowed(text), None),
        };
        let effective_text = cleaned.as_ref();
        let mut inherited = None;
        if format != "txt" && ext != "txt" {
            let mut plan = match options.selection {
                Selection::Desktop(_, _, plan) => plan.clone(),
                _ => crate::api::DesktopPlan::default(),
            };
            if plan.author.trim().is_empty() {
                plan.author = info.author.clone().unwrap_or_default();
            }
            let source_meta = info.metadata();
            if plan.metadata.translator.is_empty() {
                plan.metadata.translator = source_meta.translator;
            }
            if plan.metadata.publisher.is_empty() {
                plan.metadata.publisher = source_meta.publisher;
            }
            if plan.metadata.isbn.is_empty() {
                plan.metadata.isbn = source_meta.isbn;
            }
            if plan.metadata.subjects.is_empty() {
                plan.metadata.subjects = source_meta.subjects;
            }
            if plan.metadata.description.is_empty() {
                plan.metadata.description = source_meta.description;
            }
            if plan.metadata.language.trim().is_empty() {
                plan.metadata.language = source_meta.language;
            }
            inherited = Some(plan);
        }
        let fallback_title;
        let title = if options.title.trim().is_empty() {
            fallback_title = info
                .title
                .as_deref()
                .map(str::trim)
                .filter(|value| !value.is_empty())
                .map(str::to_owned)
                .or_else(|| {
                    path.file_stem()
                        .and_then(|value| value.to_str())
                        .map(str::to_owned)
                })
                .unwrap_or_else(|| "未命名".into());
            fallback_title.as_str()
        } else {
            options.title
        };
        let result = export_document(
            path,
            effective_text,
            format,
            &info,
            output,
            options,
            title,
            &ext,
            edition,
            inherited.as_ref(),
            source_hash,
            &mut progress,
        );
        match result {
            Ok((receipt, counts)) => {
                let details = ExportDetails {
                    cleanup_applied: counts.cleanup_applied,
                    manual_applied: counts.manual_applied,
                    xml_sanitization: xml_stats,
                    oversized_chapter_count: counts.oversized_chapter_count,
                    source_oversized_chapter_count: counts.source_oversized_chapter_count,
                };
                Ok((receipt, details))
            }
            Err(mut error) => {
                if let Some(stats) = xml_stats
                    && stats.total > 0
                {
                    error.message = format!(
                        "{}（XML 非法字符统计：共 {} 个，码点 {}，样例行号 {}；如需自动清除请用 --sanitize-xml-controls=remove，替换为 U+FFFD 用 =replace。）",
                        error.message,
                        stats.total,
                        stats
                            .by_codepoint
                            .iter()
                            .map(|(k, v)| format!("{k}×{v}"))
                            .collect::<Vec<_>>()
                            .join("、"),
                        stats
                            .sample_lines
                            .iter()
                            .map(usize::to_string)
                            .collect::<Vec<_>>()
                            .join(", ")
                    );
                }
                Err(error)
            }
        }
    })
}

fn desktop_plan_for_render(
    inherited: Option<&crate::api::DesktopPlan>,
    desktop: Option<&crate::api::DesktopPlan>,
) -> bool {
    inherited
        .or(desktop)
        .is_some_and(|plan| plan.layout.preserve_source_css)
}

fn validate_output_path(output: &Path, ext: &str) -> Result<(), EngineError> {
    if !matches!(ext, "txt" | "epub" | "azw3" | "kfx") {
        return Err("请选择扩展名为 .txt、.epub、.azw3 或 .kfx 的新文件。".into());
    }
    if output.symlink_metadata().is_ok() {
        return Err(EngineError::new(
            "output.exists",
            "目标文件已存在，请另选文件名。",
        ));
    }
    Ok(())
}

struct RevisionPlan {
    changes: Vec<Suggestion>,
    selected: HashSet<usize>,
    manual_lines: HashSet<usize>,
}

fn plan_revisions(
    text: &str,
    book: &BookStructure,
    options: &ExportOptions<'_>,
    toc_locked: bool,
) -> Result<RevisionPlan, String> {
    let multiline = options.selection.permits_multiline();
    let mut changes = match options.selection {
        Selection::None | Selection::Combined([], _) => Vec::new(),
        Selection::Manual(edits) => {
            options.expected.ok_or("手动编辑需要书稿指纹。")?;
            manual::plan(text, book, options.allow, edits, false)?
        }
        _ if toc_locked => outline_guard::plan_for_source(text, book, options.allow, true),
        _ => outline_guard::plan(text, book, options.allow),
    };
    let mut selected = select(&mut changes, &options.selection)?;
    let mut manual_lines = HashSet::new();
    if let Selection::Combined(edits, revisions) | Selection::Desktop(edits, revisions, _) =
        options.selection
    {
        if !edits.is_empty() || !revisions.is_empty() {
            options.expected.ok_or("手动编辑需要书稿指纹。")?;
        }
        let manual = manual::plan(text, book, options.allow, revisions, multiline)?;
        manual_lines.extend(manual.iter().map(|change| change.line));
        let mut explicit: HashSet<_> = edits.iter().map(|edit| edit.line).collect();
        if let Selection::Desktop(_, _, settings) = options.selection {
            explicit.extend(
                settings
                    .keep_lines
                    .iter()
                    .filter_map(|&line| usize::try_from(line).ok()),
            );
        }
        for change in &manual {
            if explicit.contains(&change.line) {
                return Err(format!(
                    "第 {} 行已有明确选择，请先撤销其中一项。",
                    change.line
                ));
            }
            selected.remove(&change.line);
        }
        changes.retain(|change| selected.contains(&change.line));
        selected.extend(manual.iter().map(|change| change.line));
        changes.extend(manual);
        changes.sort_unstable_by_key(|change| change.line);
    }
    Ok(RevisionPlan {
        changes,
        selected,
        manual_lines,
    })
}

fn apply_revisions(
    text: &str,
    book: &mut BookStructure,
    plan: &RevisionPlan,
    multiline: bool,
    toc_locked: bool,
    exclusions: &structure::Exclusions,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<(String, Option<Vec<usize>>), String> {
    progress("应用修订")?;
    if plan.selected.is_empty() {
        return Ok((text.to_owned(), None));
    }
    let revised = cleanup::apply_edits(text, &plan.changes, &plan.selected, multiline);
    progress("复查卷章")?;
    let inserted =
        outline_guard::inserted_line_starts(&plan.changes, &plan.selected, &plan.manual_lines);
    let after = if toc_locked {
        crate::source_outline::after_edits(&revised, book, &plan.changes, &plan.selected, &inserted)
    } else {
        structure::parse_with_progress(&revised, exclusions, progress)?
    };
    let Some(mapping) =
        outline_guard::map_outline(book, &after, &plan.changes, &plan.selected, &inserted)
    else {
        return Err("所选修订或人工切分会改变卷章目录，已停止导出。请保留分隔线、撤回影响标题的修订，或确认切分标题行可被识别。".into());
    };
    *book = after;
    Ok((revised, Some(mapping)))
}

fn desktop_export_plan<'a>(
    book: &mut BookStructure,
    selection: &Selection<'a>,
    split_mapping: Option<&[usize]>,
    ext: &str,
) -> Result<Option<&'a crate::api::DesktopPlan>, String> {
    let Selection::Desktop(_, _, plan) = selection else {
        return Ok(None);
    };
    if ext != "txt" {
        let starts = plan
            .volume_starts
            .iter()
            .map(|start| {
                let chapter_index = split_mapping
                    .and_then(|mapping| mapping.get(start.chapter_index).copied())
                    .unwrap_or(start.chapter_index);
                if split_mapping.is_some_and(|mapping| start.chapter_index >= mapping.len()) {
                    return Err("卷首与当前目录不匹配。");
                }
                Ok(crate::api::VolumeStart {
                    chapter_index,
                    name: start.name.clone(),
                })
            })
            .collect::<Result<Vec<_>, &str>>()?;
        adjust_volumes(book, &starts)?;
    }
    Ok(Some(plan))
}

#[allow(clippy::too_many_arguments, clippy::too_many_lines)]
fn export_document(
    source_path: &Path,
    text: &str,
    source_format: &str,
    info: &crate::ebook::SourceInfo,
    output: &Path,
    options: &ExportOptions<'_>,
    title: &str,
    ext: &str,
    edition: &Edition,
    inherited: Option<&crate::api::DesktopPlan>,
    source_hash: String,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<(ExportReceipt, DocumentCounts), EngineError> {
    progress("核对指纹")?;
    crate::cleanup::validate_custom(options.allow).map_err(EngineError::cleanup)?;
    let exclusions = cleanup::exclusions(options.allow).map_err(EngineError::cleanup)?;
    let toc_locked =
        source_format == "epub" && edition.chapters.is_empty() && info.outline.is_some();
    progress("解析卷章")?;
    let mut export_shifts: Vec<(usize, usize, usize)> = Vec::new();
    let line_origin_map: Vec<Option<usize>>;
    let mut effective_toc = false;
    let mut renamed_source_lines: Vec<usize> = Vec::new();
    let (
        mut book,
        content,
        split_mapping,
        applied,
        cleanup_applied,
        manual_applied,
        source_oversized_chapter_count,
    ) = if edition.chapters.is_empty() {
        let outline_book = if toc_locked {
            info.outline
                .as_ref()
                .map(|o| crate::source_outline::from_outline(text, o))
                .filter(|b| b.chapter_count() > 0)
        } else {
            None
        };
        effective_toc = outline_book.is_some();
        let mut book = match outline_book {
            Some(b) => b,
            None => structure::parse_with_progress(text, &exclusions, progress)?,
        };
        let source_oversized_chapter_count =
            structure::oversized_chapters(&book, structure::OVERSIZED_BODY_UNITS).len();
        progress("检查修订")?;
        let plan = plan_revisions(text, &book, options, effective_toc)?;
        renamed_source_lines = plan
            .changes
            .iter()
            .filter(|c| c.reason == "标题修订" && plan.selected.contains(&c.line))
            .map(|c| c.line)
            .collect();
        let (content, mapping) = apply_revisions(
            text,
            &mut book,
            &plan,
            options.selection.permits_multiline(),
            effective_toc,
            &exclusions,
            progress,
        )?;
        export_shifts = outline_guard::shifts(&plan.changes, &plan.selected);
        line_origin_map = crate::ebook::rich::map_original_lines(
            text,
            &plan.changes,
            &plan.selected,
            options.selection.permits_multiline(),
        );
        let manual_applied = plan.selected.intersection(&plan.manual_lines).count();
        let cleanup_applied = plan.selected.len() - manual_applied;
        (
            book,
            content,
            mapping,
            plan.selected.len(),
            cleanup_applied,
            manual_applied,
            source_oversized_chapter_count,
        )
    } else {
        if options.expected.is_none() || !matches!(options.selection, Selection::Desktop([], [], _))
        {
            return Err("确认章节清单需要 --fingerprint 与导出计划。".into());
        }
        let book = edition::locked(text, &edition.chapters)?;
        let source_oversized_chapter_count =
            structure::oversized_chapters(&book, structure::OVERSIZED_BODY_UNITS).len();
        let mut changes = cleanup::suggest(text, &book, options.allow);
        let selected = select(&mut changes, &options.selection)?;
        let content = cleanup::apply(text, &changes, &selected);
        line_origin_map = crate::ebook::rich::map_original_lines(text, &changes, &selected, false);
        let removed: Vec<_> = changes
            .iter()
            .filter(|c| c.replacement.is_empty() && selected.contains(&c.line))
            .map(|c| c.line)
            .collect();
        let mut headings = edition.chapters.clone();
        for h in &mut headings {
            h.line -= removed.partition_point(|&line| line < h.line);
        }
        let after = edition::locked(&content, &headings)?;
        let selected_count = selected.len();
        (
            after,
            content,
            None,
            selected_count,
            selected_count,
            0,
            source_oversized_chapter_count,
        )
    };
    progress("生成文件")?;
    let desktop_plan =
        desktop_export_plan(&mut book, &options.selection, split_mapping.as_deref(), ext)?;
    let oversized_chapter_count =
        structure::oversized_chapters(&book, structure::OVERSIZED_BODY_UNITS).len();
    let mut rich_storage = None;
    if matches!(source_format, "epub" | "docx") && ext != "txt" {
        let has_volume_starts = matches!(
            options.selection,
            Selection::Desktop(_, _, plan) if !plan.volume_starts.is_empty()
        );
        let toc_nav = info.outline.as_ref().and_then(|o| {
            if !effective_toc || has_volume_starts {
                return None;
            }
            let mut items =
                crate::source_outline::resolve_nav(&o.toc, &content, &book, &export_shifts);
            if !renamed_source_lines.is_empty() {
                let content_lines: Vec<&str> =
                    crate::txt_inspection::logical_lines(&content).collect();
                let mut renamed_labels = HashMap::new();
                for line in &renamed_source_lines {
                    let mapped = outline_guard::shifted(&export_shifts, *line);
                    if let Some(raw) = mapped.checked_sub(1).and_then(|i| content_lines.get(i)) {
                        let label = raw.trim();
                        if !label.is_empty() {
                            renamed_labels.insert(mapped, label.to_owned());
                        }
                    }
                }
                crate::source_outline::apply_nav_renames(&mut items, &renamed_labels);
            }
            Some(items)
        });
        let token_total = content.matches(crate::ebook::IMAGE_TOKEN).count();
        let used: Vec<_> = info.images.iter().take(token_total).collect();
        let mut unique_paths: Vec<(String, crate::ebook::ImageKind)> = Vec::new();
        let mut path_to_unique: HashMap<&str, usize> = HashMap::new();
        for img in &used {
            if !path_to_unique.contains_key(img.path.as_str()) {
                let index = unique_paths.len();
                path_to_unique.insert(img.path.as_str(), index);
                unique_paths.push((img.path.clone(), img.kind));
            }
        }
        let loaded = crate::ebook::read_epub_images(source_path, &unique_paths)?;
        let mut files = Vec::with_capacity(loaded.len());
        let mut hrefs = Vec::with_capacity(loaded.len());
        for (i, (kind, bytes)) in loaded.into_iter().enumerate() {
            let name = format!("img{}.{ext}", i + 1, ext = kind.extension());
            hrefs.push(format!("images/{name}"));
            files.push(crate::ebook::ExportImageFile { name, bytes, kind });
        }
        let tokens = used
            .iter()
            .filter_map(|img| {
                let index = *path_to_unique.get(img.path.as_str())?;
                Some(crate::ebook::ExportImageToken {
                    href: hrefs.get(index)?.clone(),
                    alt: img.alt.clone(),
                })
            })
            .collect();
        let preserve_css = desktop_plan_for_render(inherited, desktop_plan);
        let line_styles = if info.line_styles.is_empty() {
            Vec::new()
        } else {
            crate::ebook::rich::map_rich_lines(
                text,
                &info.line_styles,
                &line_origin_map,
                &content,
                preserve_css,
            )
        };
        let source_css = if preserve_css {
            info.source_css.clone()
        } else {
            String::new()
        };
        rich_storage = Some(crate::ebook::RichExtras {
            tokens,
            images: files,
            cover: info
                .cover_kind
                .filter(|_| !info.cover.is_empty())
                .map(|kind| (info.cover.clone(), kind)),
            nav: toc_nav,
            line_styles,
            source_css,
            preserve_source_css: preserve_css,
        });
    }
    let data = render_book(
        &content,
        &book,
        title,
        ext,
        inherited.or(desktop_plan),
        edition,
        rich_storage.as_ref(),
        matches!(source_format, "epub" | "docx"),
        progress,
    )?;
    progress("核对输出")?;
    let receipt = ExportReceipt {
        output_bytes: data.len(),
        applied,
        volumes: book.volumes.len(),
        chapters: book.chapter_count(),
        source_hash,
        output_hash: format!("{:x}", Sha256::digest(&data)),
    };
    publish(output, &data, progress)?;
    Ok((
        receipt,
        DocumentCounts {
            cleanup_applied,
            manual_applied,
            oversized_chapter_count,
            source_oversized_chapter_count,
        },
    ))
}

#[cfg(test)]
mod tests;
