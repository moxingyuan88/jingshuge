//! The public Rust API exposed to Flutter and the command-line application.

use std::path::Path;

use crate::structure::{self, BookStructure};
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
pub fn inspect_txt_book(path: String, max_preview: Option<u32>) -> Result<TxtInspection, String> {
    let preview = max_preview.map(|limit| usize::try_from(limit).unwrap_or(usize::MAX));
    txt_inspection::inspect_txt(Path::new(&path), preview).map_err(|e| read_error(&e))
}

pub(crate) fn read_error(error: &TxtInspectionError) -> String {
    match error {
        TxtInspectionError::UnsupportedExtension => "当前只支持 TXT 书稿。".to_owned(),
        TxtInspectionError::NotARegularFile => "请选择一个可读取的 TXT 文件。".to_owned(),
        TxtInspectionError::TooManyLines { limit_lines } => {
            format!("书稿行数超过当前整本解析的 {limit_lines} 行限额。")
        }
        TxtInspectionError::FileTooLarge { .. } => {
            "书稿超过本阶段诊断的 256 MiB 资源保护限额。".to_owned()
        }
        TxtInspectionError::ReadFailed { kind, .. } => match kind {
            IoFailureKind::NotFound => "未找到书稿，请重新选择文件。".to_owned(),
            IoFailureKind::PermissionDenied => "没有权限读取书稿，请检查文件权限。".to_owned(),
            _ => "暂时无法读取书稿，请检查文件是否可用。".to_owned(),
        },
        TxtInspectionError::DecodeFailed { .. } => {
            "无法按 UTF-8、带 BOM 的 UTF-16 或 GB18030 完整解码，请检查书稿编码。".to_owned()
        }
    }
}

/// Bounded projection for the desktop. Source text stays in Rust.
pub struct TxtWorkspace {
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
    pub number: Option<u32>,
    pub start_line: usize,
    pub end_line_inclusive: usize,
}

fn workspace(
    inspection: TxtInspection,
    book: BookStructure,
    max_volumes: usize,
    mut remaining: usize,
) -> TxtWorkspace {
    let volume_count = book.volumes.len();
    let chapter_count = book.chapter_count();
    let volumes = book
        .volumes
        .into_iter()
        .take(max_volumes)
        .map(|v| {
            let chapter_count = v.chapters.len();
            let chapters: Vec<_> = v
                .chapters
                .into_iter()
                .take(remaining)
                .map(|ch| ChapterPreview {
                    title: ch.title,
                    number: ch.number,
                    start_line: ch.source.start_line,
                    end_line_inclusive: ch.source.end_line_exclusive - 1,
                })
                .collect();
            remaining -= chapters.len();
            VolumePreview {
                name: v.name,
                start_line: v.start_line,
                chapter_count,
                chapters,
            }
        })
        .collect();
    TxtWorkspace {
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
pub fn analyze_txt_book(path: String) -> Result<TxtWorkspace, String> {
    crate::workflow::with_document(Path::new(&path), |text, encoding, bytes, format| {
        let inspection = txt_inspection::inspect_decoded(text, encoding, bytes, None);
        let mut result = workspace(inspection, structure::parse_book(text), 512, 10_000);
        result.fingerprint = crate::workflow::fingerprint(text);
        result.source_format = format.into();
        Ok(result)
    })
}

#[derive(Clone, Debug, serde::Serialize)]
pub struct ReviewRow {
    pub line: usize,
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

/// # Errors
/// Rejects stale manuscripts and lines excluded from manual editing.
#[allow(clippy::needless_pass_by_value)]
pub fn preview_body_line(
    path: String,
    fingerprint: String,
    allowlist: Vec<String>,
    line: usize,
) -> Result<BodyLine, String> {
    crate::workflow::preview_line(Path::new(&path), &fingerprint, &allowlist, line)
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
) -> Result<ReviewPage, String> {
    crate::workflow::page(Path::new(&path), &fingerprint, &allowlist, offset)
}

/// Apply only the approved edits and create a new TXT or EPUB.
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
) -> Result<ExportReceipt, String> {
    crate::workflow::export(
        Path::new(&path),
        Path::new(&output),
        &crate::workflow::ExportOptions {
            expected: Some(&fingerprint),
            title: &title,
            allow: &allowlist,
            selection: crate::workflow::Selection::Edits(&edits),
        },
    )
}

/// Per-export state shared by the UI and the worker. Never hold the lock over I/O.
#[flutter_rust_bridge::frb(opaque)]
pub struct ExportTask {
    state: std::sync::Mutex<ExportState>,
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
    ) -> Result<ExportReceipt, String> {
        use crate::workflow::Revision;
        {
            let mut state = self
                .state
                .lock()
                .unwrap_or_else(std::sync::PoisonError::into_inner);
            if state.started {
                return Err("此导出任务已启动。".into());
            }
            state.started = true;
        }
        let mut revisions: Vec<_> = manual_edits
            .into_iter()
            .map(|edit| Revision::Replace(edit.line, edit.replacement))
            .collect();
        for line in joins {
            revisions.push(Revision::JoinNext(
                usize::try_from(line).map_err(|_| "接句行号越界。")?,
            ));
        }
        crate::workflow::export_with_progress(
            Path::new(&path),
            Path::new(&output),
            &crate::workflow::ExportOptions {
                expected: Some(&fingerprint),
                title: &title,
                allow: &allowlist,
                selection: crate::workflow::Selection::Combined(&edits, &revisions),
            },
            |stage| {
                let mut state = self
                    .state
                    .lock()
                    .unwrap_or_else(std::sync::PoisonError::into_inner);
                if state.cancelled {
                    return Err("已取消另存，已采纳的修订仍保留在当前窗口。".into());
                }
                stage.clone_into(&mut state.stage);
                Ok(())
            },
        )
    }
}

#[cfg(test)]
mod tests {
    use super::{greeting, workspace};
    use crate::{
        structure::parse_book,
        txt_inspection::{TxtEncoding, inspect_decoded},
    };

    #[test]
    fn preview_limits_preserve_counts_and_apply_across_volumes() {
        let text = "第一卷 山\n第一章 东\n甲。\n第二章 西\n乙。\n第三章 南\n丙。\n第二卷 海\n第一章 风\n丁。\n第二章 雨\n戊。\n第三章 雷\n己。";
        let inspect = || inspect_decoded(text, TxtEncoding::Utf8, text.len() as u64, None);
        let record = workspace(inspect(), parse_book(text), 2, 4);
        assert_eq!((record.volume_count, record.chapter_count), (2, 6));
        assert_eq!(record.volumes[1].chapter_count, 3);
        assert_eq!(record.volumes[1].chapters.len(), 1);
        assert_eq!(record.volumes[1].chapters[0].end_line_inclusive, 10);
        let limited = workspace(inspect(), parse_book(text), 1, 0);
        assert_eq!(limited.volume_count, 2);
        assert_eq!(limited.volumes.len(), 1);
        assert!(limited.volumes[0].chapters.is_empty());
    }

    #[test]
    fn greeting_confirms_the_engine_is_reachable() {
        assert_eq!(greeting("书房".to_owned()), "净书阁 Rust 引擎已就绪，书房");
    }
}
