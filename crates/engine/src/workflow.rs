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
    consume: impl FnOnce(&str, TxtEncoding, u64, &str) -> Result<T, EngineError>,
) -> Result<T, EngineError> {
    with_source(path, |text, enc, size, format, _| {
        consume(text, enc, size, format)
    })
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
mod outline_guard;
mod split;
mod split_plan;
pub use manual::Revision;

pub(crate) fn preview_line(
    path: &Path,
    expected: &str,
    allow: &[String],
    line: usize,
) -> Result<crate::api::BodyLine, EngineError> {
    with_document(path, |text, _, _, _| {
        checked(text, Some(expected))?;
        let exclusions = crate::cleanup::exclusions(allow).map_err(EngineError::cleanup)?;
        let book = structure::parse_with_progress(text, &exclusions, &mut |_| Ok::<_, String>(()))?;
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
    with_document(path, |text, _, _, _| {
        let fingerprint = checked(text, expected)?;
        crate::cleanup::validate_custom(allow).map_err(EngineError::cleanup)?;
        let exclusions = crate::cleanup::exclusions(allow).map_err(EngineError::cleanup)?;
        let book = structure::parse_book_with(text, &exclusions);
        let changes = outline_guard::plan(text, &book, allow);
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

fn render_text(text: &str) -> Result<Vec<u8>, String> {
    if text.trim().is_empty() {
        return Err("没有可导出的正文，请检查书稿和已选建议。".into());
    }
    Ok(text.as_bytes().to_vec())
}

fn render_book(
    text: &str,
    book: &BookStructure,
    title: &str,
    format: &str,
    plan: Option<&crate::api::DesktopPlan>,
    edition: &Edition,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<Vec<u8>, String> {
    if format == "txt" {
        return render_text(text);
    }
    if format == "epub" {
        return crate::ebook::epub_with_progress_mode(
            text, book, title, plan, progress, false, edition,
        );
    }
    if format == "azw3" || format == "kfx" {
        // boko's KFX navigation needs element anchors instead of `<body id="start">`.
        let epub = crate::ebook::epub_with_progress_mode(
            text, book, title, plan, progress, true, edition,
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

/// Export with an optional externally confirmed outline and publication metadata.
/// # Errors
/// Rejects invalid plans, mismatched manuscripts and existing destinations.
pub fn export_edition(
    path: &Path,
    output: &Path,
    options: &ExportOptions<'_>,
    edition: &Edition,
    mut progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<ExportReceipt, EngineError> {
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
        let mut inherited = None;
        if format != "txt" && ext != "txt" {
            let mut plan = match options.selection {
                Selection::Desktop(_, _, plan) => plan.clone(),
                _ => crate::api::DesktopPlan::default(),
            };
            if plan.cover_png.is_empty() {
                plan.cover_png = info.cover;
            }
            if plan.author.trim().is_empty() {
                plan.author = info.author.unwrap_or_default();
            }
            if plan.metadata.publisher.is_empty() {
                plan.metadata.publisher = info.publisher.unwrap_or_default();
            }
            if plan.metadata.description.is_empty() {
                plan.metadata.description = info.description.unwrap_or_default();
            }
            inherited = Some(plan);
        }
        export_document(
            text,
            output,
            options,
            &ext,
            edition,
            inherited.as_ref(),
            &mut progress,
        )
    })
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
) -> Result<RevisionPlan, String> {
    let multiline = options.selection.permits_multiline();
    let mut changes = match options.selection {
        Selection::None | Selection::Combined([], _) => Vec::new(),
        Selection::Manual(edits) => {
            options.expected.ok_or("手动编辑需要书稿指纹。")?;
            manual::plan(text, book, options.allow, edits, false)?
        }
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
    exclusions: &structure::Exclusions,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<(String, Option<Vec<usize>>), String> {
    progress("应用修订")?;
    if plan.selected.is_empty() {
        return Ok((text.to_owned(), None));
    }
    let revised = cleanup::apply_edits(text, &plan.changes, &plan.selected, multiline);
    progress("复查卷章")?;
    let after = structure::parse_with_progress(&revised, exclusions, progress)?;
    let inserted =
        outline_guard::inserted_line_starts(&plan.changes, &plan.selected, &plan.manual_lines);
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

fn export_document(
    text: &str,
    output: &Path,
    options: &ExportOptions<'_>,
    ext: &str,
    edition: &Edition,
    inherited: Option<&crate::api::DesktopPlan>,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<ExportReceipt, EngineError> {
    progress("核对指纹")?;
    let source_hash = checked(text, options.expected)?;
    crate::cleanup::validate_custom(options.allow).map_err(EngineError::cleanup)?;
    let exclusions = cleanup::exclusions(options.allow).map_err(EngineError::cleanup)?;
    progress("解析卷章")?;
    let (mut book, content, split_mapping, applied) = if edition.chapters.is_empty() {
        let mut book = structure::parse_with_progress(text, &exclusions, progress)?;
        progress("检查修订")?;
        let plan = plan_revisions(text, &book, options)?;
        let (content, mapping) = apply_revisions(
            text,
            &mut book,
            &plan,
            options.selection.permits_multiline(),
            &exclusions,
            progress,
        )?;
        (book, content, mapping, plan.selected.len())
    } else {
        if options.expected.is_none() || !matches!(options.selection, Selection::Desktop([], [], _))
        {
            return Err("确认章节清单需要 --fingerprint 与导出计划。".into());
        }
        let book = edition::locked(text, &edition.chapters)?;
        let mut changes = cleanup::suggest(text, &book, options.allow);
        let selected = select(&mut changes, &options.selection)?;
        let content = cleanup::apply(text, &changes, &selected);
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
        (after, content, None, selected.len())
    };
    progress("生成文件")?;
    let desktop_plan =
        desktop_export_plan(&mut book, &options.selection, split_mapping.as_deref(), ext)?;
    let data = render_book(
        &content,
        &book,
        options.title,
        ext,
        inherited.or(desktop_plan),
        edition,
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
    Ok(receipt)
}

#[cfg(test)]
mod tests;
