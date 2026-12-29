//! The public Rust API exposed to Flutter and the command-line application.

use std::path::Path;

use crate::structure::{self, BookStructure, SourceSpan};
use crate::txt_inspection::{self, IoFailureKind, TxtInspection, TxtInspectionError};

/// Confirms that the Flutter desktop client can call the shared Rust engine.
#[must_use]
#[allow(clippy::needless_pass_by_value)] // flutter_rust_bridge needs an owned String.
pub fn greeting(name: String) -> String {
    format!("净书阁 Rust 引擎已就绪，{name}")
}

/// Runs a read-only TXT candidate diagnostic on the Rust worker pool.
///
/// # Errors
///
/// Returns a reader-facing message for unsupported, unreadable, oversized,
/// or undecodable input. No manuscript text is included in error messages.
#[allow(clippy::needless_pass_by_value)] // FFI needs an owned String.
pub fn inspect_txt_book(
    path: String,
    max_preview: Option<u32>,
) -> Result<TxtInspection, EngineError> {
    let preview = max_preview.map(|limit| usize::try_from(limit).unwrap_or(usize::MAX));
    txt_inspection::inspect_txt(Path::new(&path), preview).map_err(|e| read_error(&e))
}

/// Stable decision key plus a reader-facing message. Never include source paths.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct EngineError {
    pub code: String,
    pub message: String,
}

impl EngineError {
    pub(crate) fn new(code: &str, message: impl Into<String>) -> Self {
        Self {
            code: code.into(),
            message: message.into(),
        }
    }

    pub(crate) fn cleanup(message: String) -> Self {
        Self::new("cleanup.invalid", message)
    }
}

impl std::fmt::Display for EngineError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str(&self.message)
    }
}

impl std::error::Error for EngineError {}

// Older internal validation helpers supply a safe message but no decision key.
impl From<String> for EngineError {
    fn from(message: String) -> Self {
        Self::new("engine.failed", message)
    }
}

impl From<&str> for EngineError {
    fn from(message: &str) -> Self {
        Self::new("engine.failed", message)
    }
}

pub(crate) fn read_error(error: &TxtInspectionError) -> EngineError {
    match error {
        TxtInspectionError::UnsupportedExtension => {
            EngineError::new("input.unsupported", "当前只支持 TXT 书稿。")
        }
        TxtInspectionError::NotARegularFile => {
            EngineError::new("input.not_file", "请选择一个可读取的 TXT 文件。")
        }
        TxtInspectionError::TooManyLines { limit_lines } => EngineError::new(
            "input.limit_exceeded",
            format!("书稿行数超过当前整本解析的 {limit_lines} 行限额。"),
        ),
        TxtInspectionError::FileTooLarge { .. } => EngineError::new(
            "input.limit_exceeded",
            "书稿超过本阶段诊断的 256 MiB 资源保护限额。",
        ),
        TxtInspectionError::ReadFailed { kind, .. } => match kind {
            IoFailureKind::NotFound => {
                EngineError::new("input.not_found", "未找到书稿，请重新选择文件。")
            }
            IoFailureKind::PermissionDenied => EngineError::new(
                "input.permission_denied",
                "没有权限读取书稿，请检查文件权限。",
            ),
            _ => EngineError::new(
                "input.read_failed",
                "暂时无法读取书稿，请检查文件是否可用。",
            ),
        },
        TxtInspectionError::DecodeFailed { .. } => EngineError::new(
            "input.decode_failed",
            "无法按 UTF-8、带 BOM 的 UTF-16 或 GB18030 完整解码，请检查书稿编码。",
        ),
    }
}

/// Bounded projection for the desktop. Source text stays in Rust.
pub struct TxtWorkspace {
    pub suggested_title: Option<String>,
    pub suggested_author: Option<String>,
    /// EPUB 等来源自带的书目信息（译者、出版社、ISBN、语言、分类、简介）。
    pub metadata: BookMetadata,
    /// 原书封面图片字节（PNG 或 JPEG 等），无封面时为空。
    pub cover_bytes: Vec<u8>,
    pub fingerprint: String,
    pub source_format: String,
    pub inspection: TxtInspection,
    pub volume_count: usize,
    pub chapter_count: usize,
    pub loose: bool,
    pub repeated_headers: usize,
    pub recovered_numbers: usize,
    pub volumes: Vec<VolumePreview>,
}

pub struct VolumePreview {
    pub name: String,
    pub start_line: usize,
    pub chapter_count: usize,
    pub chapters: Vec<ChapterPreview>,
}

pub struct ChapterPreview {
    pub title: String,
    /// Original heading line trimmed as written in the source.
    pub heading: String,
    pub number: Option<u32>,
    pub start_line: usize,
    pub end_line_inclusive: usize,
    /// Non-whitespace characters inside the chapter's source byte range.
    pub character_count: usize,
    /// Working body length used by the oversized-chapter warning (UTF-16 units).
    pub body_units: usize,
    /// Advisory handling for oversized chapters: suggest / both / keep.
    pub oversized_mode: String,
    /// Short reader-facing reason for `oversized_mode`.
    pub oversized_reason: String,
}

fn character_count(text: &str, span: &SourceSpan) -> usize {
    text.get(span.start_byte..span.end_byte_exclusive)
        .map_or(0, |source| {
            source
                .chars()
                .filter(|c| !c.is_whitespace() && *c != '\0' && *c != '\u{FFFC}')
                .count()
        })
}

fn workspace(
    text: &str,
    inspection: TxtInspection,
    book: BookStructure,
    max_volumes: usize,
    mut remaining: usize,
) -> TxtWorkspace {
    let volume_count = book.volumes.len();
    let chapter_count = book.chapter_count();
    let lines: Vec<&str> = txt_inspection::logical_lines(text).collect();
    let mut chapter_index = 0usize;
    let volumes = book
        .volumes
        .into_iter()
        .take(max_volumes)
        .map(|v| {
            let volume_chapter_count = v.chapters.len();
            let chapters: Vec<_> = v
                .chapters
                .into_iter()
                .take(remaining)
                .map(|ch| {
                    let (oversized_mode, oversized_reason) =
                        if ch.body_units > crate::structure::OVERSIZED_BODY_UNITS {
                            crate::workflow::oversized_summary_lines(
                                &lines,
                                &ch,
                                chapter_index + 1 == chapter_count,
                            )
                        } else {
                            (String::new(), String::new())
                        };
                    chapter_index += 1;
                    let heading = ch
                        .source
                        .start_line
                        .checked_sub(1)
                        .and_then(|index| lines.get(index))
                        .map_or_else(String::new, |line| line.trim().to_owned());
                    ChapterPreview {
                        title: ch.title,
                        heading,
                        number: ch.number,
                        start_line: ch.source.start_line,
                        end_line_inclusive: ch.source.end_line_exclusive - 1,
                        character_count: character_count(text, &ch.source),
                        body_units: ch.body_units,
                        oversized_mode,
                        oversized_reason,
                    }
                })
                .collect();
            remaining -= chapters.len();
            VolumePreview {
                name: v.name,
                start_line: v.start_line,
                chapter_count: volume_chapter_count,
                chapters,
            }
        })
        .collect();
    TxtWorkspace {
        suggested_title: None,
        suggested_author: None,
        metadata: BookMetadata::default(),
        cover_bytes: Vec::new(),
        fingerprint: String::new(),
        source_format: "txt".into(),
        inspection,
        volume_count,
        chapter_count,
        loose: book.loose,
        volumes,
        repeated_headers: book.decisions.repeated_headers,
        recovered_numbers: book.decisions.recovered_numbers,
    }
}

/// Analyze the same decoded snapshot for line candidates and accepted chapters.
///
/// # Errors
/// Returns a reader-facing message for invalid or oversized inputs and I/O.
#[allow(clippy::needless_pass_by_value)] // FFI needs an owned String.
pub fn analyze_txt_book(path: String) -> Result<TxtWorkspace, EngineError> {
    crate::workflow::with_source(Path::new(&path), |text, encoding, bytes, format, info| {
        let inspection = txt_inspection::inspect_decoded(text, encoding, bytes, None);
        let exclusions = structure::Exclusions::default();
        let book = crate::workflow::source_book(text, info.outline.as_ref(), &exclusions);
        let mut result = workspace(text, inspection, book, 512, 10_000);
        result.fingerprint = crate::workflow::fingerprint(text);
        result.source_format = format.into();
        result.suggested_title.clone_from(&info.title);
        result.suggested_author.clone_from(&info.author);
        result.metadata = info.metadata();
        result.cover_bytes.clone_from(&info.cover);
        for raw in txt_inspection::logical_lines(text).take(40) {
            let line = raw.trim();
            if line.starts_with('第') {
                break;
            }
            if let Some((key, value)) = line.split_once(['：', ':']) {
                let value = value.trim();
                if value.is_empty() || value.len() > 384 {
                    continue;
                }
                match key.trim() {
                    "书名" => {
                        result
                            .suggested_title
                            .get_or_insert_with(|| value.to_owned());
                    }
                    "作者" => {
                        result
                            .suggested_author
                            .get_or_insert_with(|| value.to_owned());
                    }
                    _ => {}
                }
            }
        }
        Ok(result)
    })
}

#[derive(Clone, Debug, serde::Serialize)]
pub struct ReviewRow {
    pub line: usize,
    /// Stable category code; clients must not infer policy from display prose.
    pub category_code: String,
    pub category_label: String,
    pub reason: String,
    pub delete_line: bool,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub original: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub replacement: String,
}

pub struct ReviewPage {
    pub total: usize,
    pub offset: usize,
    pub rows: Vec<ReviewRow>,
}

pub struct ReviewEdit {
    pub line: usize,
    pub replacement: String,
}

pub struct BodyLine {
    pub original: String,
    pub next: Option<String>,
}

/// A bounded, read-only page of body lines for the manual-split viewer.
#[derive(Debug)]
pub struct BodyRange {
    pub start_line: usize,
    pub lines: Vec<String>,
}

/// Result of validating one manual chapter split against the current snapshot.
#[derive(Debug)]
pub struct SplitPreview {
    pub line: usize,
    pub heading: String,
    pub replacement: String,
    pub first_units: usize,
    pub second_units: usize,
}

/// A suggested balanced split point inside an oversized chapter.
#[derive(Debug)]
pub struct SplitSuggestion {
    pub line: usize,
    pub before_units: usize,
    pub after_units: usize,
    pub preview: String,
}

/// One validated cut of a batch manual-split proposal.
#[derive(Debug)]
pub struct SplitCut {
    pub line: usize,
    pub heading: String,
    pub replacement: String,
    pub preview: String,
    pub natural: bool,
    pub units: usize,
}

/// Minimal balanced batch split proposal for an oversized chapter.
#[derive(Debug)]
pub struct SplitPlan {
    /// `suggest`, `both`, or `keep`.
    pub mode: String,
    pub reason: String,
    pub cuts: Vec<SplitCut>,
    /// Predicted sizes of the resulting segments (original first, then new).
    pub segments: Vec<usize>,
    pub natural_candidates: usize,
    pub natural_residual_over_20k: usize,
    pub natural_cuts: usize,
    pub paragraph_cuts: usize,
    pub batch_valid: bool,
}

/// # Errors
/// Rejects stale manuscripts and lines excluded from manual editing.
#[allow(clippy::needless_pass_by_value)]
pub fn preview_body_line(
    path: String,
    fingerprint: String,
    allowlist: Vec<String>,
    line: usize,
) -> Result<BodyLine, EngineError> {
    crate::workflow::preview_line(Path::new(&path), &fingerprint, &allowlist, line)
}

/// Read at most 200 raw lines for the manual oversized-chapter split viewer.
///
/// # Errors
/// Rejects stale manuscripts and out-of-range or oversized requests.
#[allow(clippy::needless_pass_by_value)]
pub fn preview_large_lines(
    path: String,
    fingerprint: String,
    start_line: usize,
    count: usize,
) -> Result<BodyRange, EngineError> {
    crate::workflow::preview_large_lines(Path::new(&path), &fingerprint, start_line, count)
}

/// Validate a heading line that a manual split would insert before `line`.
///
/// # Errors
/// Rejects stale manuscripts, invalid lines or headings, and splits that would
/// change the original volume/chapter order beyond one inserted chapter.
#[allow(clippy::needless_pass_by_value)]
pub fn preview_chapter_split(
    path: String,
    fingerprint: String,
    allowlist: Vec<String>,
    chapter_index: usize,
    line: usize,
    heading: String,
) -> Result<SplitPreview, EngineError> {
    crate::workflow::preview_chapter_split(
        Path::new(&path),
        &fingerprint,
        &allowlist,
        chapter_index,
        line,
        &heading,
    )
}

/// Suggest a few balanced paragraph-boundary split lines for an oversized chapter.
///
/// # Errors
/// Rejects stale manuscripts, unknown chapters and chapters that are not oversized.
#[allow(clippy::needless_pass_by_value)]
pub fn large_chapter_suggestions(
    path: String,
    fingerprint: String,
    chapter_index: usize,
) -> Result<Vec<SplitSuggestion>, EngineError> {
    crate::workflow::large_chapter_suggestions(Path::new(&path), &fingerprint, chapter_index)
}

/// Build a minimal balanced split plan, preferring natural boundaries and
/// avoiding internal bracket/list subsection splits.
///
/// # Errors
/// Rejects stale manuscripts, unknown chapters and non-oversized chapters.
#[allow(clippy::needless_pass_by_value)]
pub fn large_chapter_split_plan(
    path: String,
    fingerprint: String,
    allowlist: Vec<String>,
    chapter_index: usize,
) -> Result<SplitPlan, EngineError> {
    crate::workflow::large_chapter_split_plan(
        Path::new(&path),
        &fingerprint,
        &allowlist,
        chapter_index,
    )
}

#[derive(Debug, serde::Serialize)]
pub struct ExportReceipt {
    pub output_bytes: usize,
    pub applied: usize,
    pub volumes: usize,
    pub chapters: usize,
    pub source_hash: String,
    pub output_hash: String,
}

/// Validate custom cleanup entries before the desktop saves them.
///
/// # Errors
/// Returns the same reader-facing message used by review and export.
#[allow(clippy::needless_pass_by_value)]
pub fn validate_custom_cleanup(entries: Vec<String>) -> Result<bool, EngineError> {
    crate::cleanup::validate_custom(&entries)
        .map_err(EngineError::cleanup)
        .map(|()| true)
}

/// Return at most 128 suggestions against the current source snapshot.
///
/// # Errors
/// Fails if the book changed or cannot be parsed.
#[allow(clippy::needless_pass_by_value)]
pub fn review_book(
    path: String,
    fingerprint: String,
    allowlist: Vec<String>,
    offset: usize,
) -> Result<ReviewPage, EngineError> {
    crate::workflow::page(Path::new(&path), &fingerprint, &allowlist, offset)
}

/// Apply only the approved edits and create a new TXT, EPUB, AZW3 or KFX.
///
/// # Errors
/// Rejects stale or invalid edits and never replaces an existing file.
#[allow(clippy::needless_pass_by_value)]
pub fn export_book(
    path: String,
    fingerprint: String,
    output: String,
    title: String,
    allowlist: Vec<String>,
    edits: Vec<ReviewEdit>,
) -> Result<ExportReceipt, EngineError> {
    crate::workflow::export_checked(
        Path::new(&path),
        Path::new(&output),
        &crate::workflow::ExportOptions {
            expected: Some(&fingerprint),
            title: &title,
            allow: &allowlist,
            selection: crate::workflow::Selection::Edits(&edits),
        },
        |_| Ok(()),
    )
}

/// Per-export state shared by the UI and the worker. Never hold the lock over I/O.
#[flutter_rust_bridge::frb(opaque)]
pub struct ExportTask {
    state: std::sync::Mutex<ExportState>,
}

/// Owns all cross-thread inputs after the generated bridge call returns.
#[flutter_rust_bridge::frb(ignore)]
struct ExportTaskRequest {
    path: String,
    fingerprint: String,
    output: String,
    title: String,
    allowlist: Vec<String>,
    edits: Vec<ReviewEdit>,
    manual_edits: Vec<ReviewEdit>,
    joins: Vec<u64>,
    plan: Option<DesktopPlan>,
}

#[flutter_rust_bridge::frb(ignore)]
struct ExportState {
    stage: String,
    cancelled: bool,
    started: bool,
}

#[flutter_rust_bridge::frb(sync)]
#[must_use]
pub fn create_export_task() -> ExportTask {
    ExportTask {
        state: std::sync::Mutex::new(ExportState {
            stage: String::new(),
            cancelled: false,
            started: false,
        }),
    }
}

/// Bibliographic metadata supplied by the desktop export step.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct BookMetadata {
    pub translator: String,
    pub publisher: String,
    pub isbn: String,
    pub language: String,
    pub subjects: Vec<String>,
    pub description: String,
}

/// Optional presentation settings for EPUB and the AZW3/KFX exports generated
/// from it. Zero values and empty strings keep the built-in layout and metadata
/// behaviour.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
#[allow(clippy::struct_excessive_bools)] // Independent EPUB layout switches bridged to Dart.
pub struct LayoutPlan {
    /// Body font size in percent; 0 keeps the default. Allowed: 50-300.
    pub font_size_percent: u32,
    /// Line height in percent; 0 keeps the default. Allowed: 100-300.
    pub line_height_percent: u32,
    /// Page margin in tenths of an em; 0 keeps the default. Allowed: 0-200.
    pub page_margin_tenths: u32,
    /// First-line indent in tenths of an em; 0 keeps the default. Allowed: 0-100.
    pub first_line_indent_tenths: u32,
    /// CSS font-family name, optionally paired with embedded font bytes.
    pub font_name: String,
    /// TTF or OTF font bytes to embed; at most 32 MiB.
    pub font_bytes: Vec<u8>,
    /// Font file extension: `ttf` or `otf` (required with `font_bytes`).
    pub font_extension: String,
    /// Add a readable table of contents page at the front of the spine.
    pub toc_page: bool,
    /// CSS appended after the built-in rules; at most 64 KiB.
    pub custom_css: String,
    /// Reader-facing layout mode: empty/`preserve` keeps the legacy pre-wrap
    /// markup; `standard` emits inline justified paragraphs with full-width
    /// indentation and centered headings; `no-indent` does the same without
    /// added indentation. Modern modes also write dedicated part pages.
    pub reader_layout: String,
    /// Merge consecutive non-empty source lines into paragraphs separated by
    /// blank lines. Off keeps the original one-line-per-paragraph markup.
    pub merge_lines: bool,
    /// Mix the export time into the EPUB identifier so reading apps refresh
    /// cached copies after a re-export.
    pub refresh_identifier: bool,
    /// Append sanitized local stylesheets from the source EPUB and keep element
    /// `class` attributes. Off by default so 净书阁 layout stays primary.
    pub preserve_source_css: bool,
}

#[derive(Default, Clone)]
pub struct DesktopPlan {
    pub keep_lines: Vec<u64>,
    pub author: String,
    pub cover_png: Vec<u8>,
    pub volume_starts: Vec<VolumeStart>,
    pub metadata: BookMetadata,
    pub layout: LayoutPlan,
}

#[derive(Clone)]
pub struct VolumeStart {
    pub chapter_index: usize,
    pub name: String,
}

impl DesktopPlan {
    #[flutter_rust_bridge::frb(sync)]
    pub fn default() -> Self {
        <Self as Default>::default()
    }
}

impl ExportTask {
    #[flutter_rust_bridge::frb(sync)]
    pub fn cancel(&self) {
        self.state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .cancelled = true;
    }

    #[flutter_rust_bridge::frb(sync)]
    #[must_use]
    pub fn stage(&self) -> String {
        self.state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .stage
            .clone()
    }

    /// # Errors
    /// Returns cancellation, duplicate start or a normal export error.
    // The bridge schema is intentionally flat for backwards-compatible Dart callers.
    #[allow(clippy::needless_pass_by_value, clippy::too_many_arguments)]
    pub fn run(
        &self,
        path: String,
        fingerprint: String,
        output: String,
        title: String,
        allowlist: Vec<String>,
        edits: Vec<ReviewEdit>,
        manual_edits: Vec<ReviewEdit>,
        joins: Vec<u64>,
        plan: Option<DesktopPlan>,
    ) -> Result<ExportReceipt, EngineError> {
        self.run_request(ExportTaskRequest {
            path,
            fingerprint,
            output,
            title,
            allowlist,
            edits,
            manual_edits,
            joins,
            plan,
        })
    }

    fn run_request(&self, request: ExportTaskRequest) -> Result<ExportReceipt, EngineError> {
        use crate::workflow::Revision;
        {
            let mut state = self
                .state
                .lock()
                .unwrap_or_else(std::sync::PoisonError::into_inner);
            if state.started {
                return Err(EngineError::new("operation.started", "此导出任务已启动。"));
            }
            state.started = true;
        }
        let mut revisions: Vec<_> = request
            .manual_edits
            .into_iter()
            .map(|edit| Revision::Replace(edit.line, edit.replacement))
            .collect();
        for line in request.joins {
            revisions.push(Revision::JoinNext(
                usize::try_from(line).map_err(|_| "接句行号越界。")?,
            ));
        }
        let mut cancelled = false;
        crate::workflow::export_checked(
            Path::new(&request.path),
            Path::new(&request.output),
            &crate::workflow::ExportOptions {
                expected: Some(&request.fingerprint),
                title: &request.title,
                allow: &request.allowlist,
                selection: match request.plan.as_ref() {
                    Some(settings) => {
                        crate::workflow::Selection::Desktop(&request.edits, &revisions, settings)
                    }
                    None => crate::workflow::Selection::Combined(&request.edits, &revisions),
                },
            },
            |stage| {
                let mut state = self
                    .state
                    .lock()
                    .unwrap_or_else(std::sync::PoisonError::into_inner);
                if state.cancelled {
                    cancelled = true;
                    return Err("已取消另存，已采纳的修订仍保留在当前窗口。".into());
                }
                stage.clone_into(&mut state.stage);
                Ok(())
            },
        )
        .map_err(|mut error| {
            if cancelled {
                error.code = "operation.cancelled".into();
            }
            error
        })
    }
}

#[cfg(test)]
mod tests {
    use super::{ExportTaskRequest, create_export_task, greeting, workspace};
    use crate::{
        structure::parse_book,
        txt_inspection::{TxtEncoding, inspect_decoded},
    };

    #[test]
    fn poisoned_export_task_lock_recovers_and_reports_cancellation() {
        let task = create_export_task();
        std::thread::scope(|scope| {
            let _ = scope
                .spawn(|| {
                    let _state = task.state.lock().expect("new task lock is not poisoned");
                    panic!("synthetic panic while holding task lock");
                })
                .join();
        });

        task.cancel();
        assert_eq!(task.stage(), "");
        let error = task
            .run_request(ExportTaskRequest {
                path: String::new(),
                fingerprint: String::new(),
                output: String::new(),
                title: String::new(),
                allowlist: Vec::new(),
                edits: Vec::new(),
                manual_edits: Vec::new(),
                joins: Vec::new(),
                plan: None,
            })
            .expect_err("cancellation wins over invalid input");
        assert_eq!(error.code, "operation.cancelled");
    }

    #[test]
    fn preview_limits_preserve_counts_and_apply_across_volumes() {
        let text = "第一卷 山\n第一章 东\n甲。\n第二章 西\n乙。\n第三章 南\n丙。\n第二卷 海\n第一章 风\n丁。\n第二章 雨\n戊。\n第三章 雷\n己。";
        let inspect = || inspect_decoded(text, TxtEncoding::Utf8, text.len() as u64, None);
        let record = workspace(text, inspect(), parse_book(text), 2, 4);
        assert_eq!((record.volume_count, record.chapter_count), (2, 6));
        assert_eq!(record.volumes[1].chapter_count, 3);
        assert_eq!(record.volumes[1].chapters.len(), 1);
        assert_eq!(record.volumes[1].chapters[0].end_line_inclusive, 10);
        assert_eq!(record.volumes[1].chapters[0].character_count, 6);
        let limited = workspace(text, inspect(), parse_book(text), 1, 0);
        assert_eq!(limited.volume_count, 2);
        assert_eq!(limited.volumes.len(), 1);
        assert!(limited.volumes[0].chapters.is_empty());
    }

    #[test]
    fn chapter_character_count_excludes_whitespace_in_the_source_span() {
        let text = "第一卷 海\n第一章 东\n甲 　乙\t丙。\r\n第二章 西\n丁\u{a0}戊。\n";
        let inspect = inspect_decoded(text, TxtEncoding::Utf8, text.len() as u64, None);
        let record = workspace(text, inspect, parse_book(text), 512, 10_000);
        let chapters = &record.volumes[0].chapters;
        assert_eq!(chapters.len(), 2);
        assert_eq!(chapters[0].character_count, 8);
        assert_eq!(chapters[1].character_count, 7);
        let truncated = workspace(
            text,
            inspect_decoded(text, TxtEncoding::Utf8, text.len() as u64, None),
            parse_book(text),
            512,
            1,
        );
        assert_eq!(truncated.volumes[0].chapters.len(), 1);
        assert_eq!(truncated.volumes[0].chapters[0].character_count, 8);
    }

    #[test]
    fn chapter_preview_keeps_the_original_heading_line() {
        let text = "第一卷 海\n第一章 东\n甲。\n第二章 西\n乙。\n";
        let inspect = inspect_decoded(text, TxtEncoding::Utf8, text.len() as u64, None);
        let record = workspace(text, inspect, parse_book(text), 512, 10_000);
        let chapters = &record.volumes[0].chapters;
        assert_eq!(chapters.len(), 2);
        assert_eq!(chapters[0].heading, "第一章 东");
        assert_eq!(chapters[0].title, "东");
        assert_eq!(chapters[1].heading, "第二章 西");
        assert_eq!(chapters[1].title, "西");
    }

    #[test]
    fn default_metadata_and_layout_keep_empty_values() {
        use super::{BookMetadata, DesktopPlan, LayoutPlan};
        let plan = DesktopPlan::default();
        assert_eq!(plan.metadata, BookMetadata::default());
        assert_eq!(plan.layout, LayoutPlan::default());
        assert_eq!(plan.keep_lines, Vec::<u64>::new());
        assert_eq!(plan.author, "");
        assert_eq!(plan.cover_png, Vec::<u8>::new());
    }

    #[test]
    fn greeting_confirms_the_engine_is_reachable() {
        assert_eq!(greeting("书房".to_owned()), "净书阁 Rust 引擎已就绪，书房");
    }
}
