//! Source-bound cleanup and no-overwrite export for both front ends.
use std::collections::{HashMap, HashSet};
use std::io::Write;
use std::path::Path;

use serde::Serialize;
use sha2::{Digest, Sha256};
use tempfile::NamedTempFile;

use crate::api::{ExportReceipt, ReviewEdit, ReviewPage, ReviewRow, read_error};
use crate::cleanup::{self, Suggestion};
use crate::structure::{self, BookStructure};
use crate::txt_inspection::{self, TxtEncoding, logical_lines};

pub(crate) fn with_document<T>(
    path: &Path,
    consume: impl FnOnce(&str, TxtEncoding, u64, &str) -> Result<T, String>,
) -> Result<T, String> {
    let ext = path
        .extension()
        .and_then(|x| x.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    if ext == "txt" {
        txt_inspection::with_decoded(path, |text, enc, size| {
            structure::check_line_budget(text).map_err(|e| read_error(&e))?;
            consume(text, enc, size, "txt")
        })
        .map_err(|e| read_error(&e))?
    } else if matches!(ext.as_str(), "epub" | "docx") {
        let text = crate::ebook::import(path)?;
        structure::check_line_budget(&text).map_err(|e| read_error(&e))?;
        let size = path.metadata().map_err(|_| "读取电子书信息失败。")?.len();
        consume(&text, TxtEncoding::Utf8, size, &ext)
    } else {
        Err("请选择 TXT、EPUB 或 DOCX 书稿。".into())
    }
}

pub(crate) fn fingerprint(text: &str) -> String {
    format!("{:x}", Sha256::digest(text.as_bytes()))
}

fn checked(text: &str, expected: Option<&str>) -> Result<String, String> {
    let hash = fingerprint(text);
    if expected.is_some_and(|s| s != hash) {
        return Err("书稿内容已变化，请重新导入并复核后再导出。".into());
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

mod manual;
mod outline_guard;
pub use manual::Revision;

pub(crate) fn preview_line(
    path: &Path,
    expected: &str,
    allow: &[String],
    line: usize,
) -> Result<crate::api::BodyLine, String> {
    with_document(path, |text, _, _, _| {
        checked(text, Some(expected))?;
        let book = structure::parse_with_progress(text, &mut |_| Ok::<_, String>(()))?;
        manual::preview(text, &book, allow, line)
    })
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
    with_document(path, |text, _, _, _| {
        let fingerprint = checked(text, expected)?;
        let book = structure::parse_book(text);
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
) -> Result<ReviewPage, String> {
    let data = review(path, Some(hash), allow, true, offset, 128)?;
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
}

pub struct ExportOptions<'a> {
    pub expected: Option<&'a str>,
    pub allow: &'a [String],
    pub selection: Selection<'a>,
    pub title: &'a str,
}

fn select(changes: &mut [Suggestion], selection: &Selection<'_>) -> Result<HashSet<usize>, String> {
    let mut selected = HashSet::new();
    let mut overrides = HashMap::new();
    match selection {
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
    publish(output, data, &mut |_| Ok(()))
}

fn publish(
    output: &Path,
    data: &[u8],
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<(), String> {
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
            "目标文件已存在，请另选文件名。"
        } else {
            "无法保存新文件，请检查文件名与目标文件夹权限。"
        }
    })?;
    Ok(())
}

fn render(
    text: &str,
    book: &BookStructure,
    title: &str,
    as_epub: bool,
    progress: &mut impl FnMut(&str) -> Result<(), String>,
) -> Result<Vec<u8>, String> {
    if text.trim().is_empty() {
        return Err("没有可导出的正文，请检查书稿和已选建议。".into());
    }
    if as_epub {
        crate::ebook::epub_with_progress(text, book, title, progress)
    } else {
        Ok(text.as_bytes().to_vec())
    }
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
    mut progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<ExportReceipt, String> {
    progress("读取书稿")?;
    let ext = output
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    if !matches!(ext.as_str(), "txt" | "epub") {
        return Err("请选择扩展名为 .txt 或 .epub 的新文件。".into());
    }
    if output.symlink_metadata().is_ok() {
        return Err("目标文件已存在，请另选文件名。".into());
    }
    with_document(path, |text, _, _, _| {
        progress("核对指纹")?;
        let source_hash = checked(text, options.expected)?;
        progress("解析卷章")?;
        let mut book = structure::parse_with_progress(text, &mut progress)?;
        progress("检查修订")?;
        let mut changes = match options.selection {
            Selection::None | Selection::Combined([], _) => Vec::new(),
            Selection::Manual(edits) => {
                options.expected.ok_or("手动编辑需要书稿指纹。")?;
                manual::plan(text, &book, options.allow, edits)?
            }
            _ => outline_guard::plan(text, &book, options.allow),
        };
        let mut selected = select(&mut changes, &options.selection)?;
        if let Selection::Combined(_, revisions) = options.selection {
            options.expected.ok_or("手动编辑需要书稿指纹。")?;
            changes.retain(|change| selected.contains(&change.line));
            for change in manual::plan(text, &book, options.allow, revisions)? {
                if !selected.insert(change.line) {
                    return Err(format!(
                        "第 {} 行同时有清理建议和手动修订，请撤销其中一项。",
                        change.line
                    ));
                }
                changes.push(change);
            }
            changes.sort_unstable_by_key(|change| change.line);
        }
        progress("应用修订")?;
        let revised;
        let content = if selected.is_empty() {
            text
        } else {
            revised = cleanup::apply(text, &changes, &selected);
            progress("复查卷章")?;
            let after = structure::parse_with_progress(&revised, &mut progress)?;
            if !outline_guard::preserved(&book, &after, &changes, &selected) {
                return Err("所选修订会改变卷章目录，已停止导出。请保留分隔线或撤回影响标题和章内正文的修订。".into());
            }
            book = after;
            &revised
        };
        progress("生成文件")?;
        let data = render(content, &book, options.title, ext == "epub", &mut progress)?;
        progress("核对输出")?;
        let receipt = ExportReceipt {
            output_bytes: data.len(),
            applied: selected.len(),
            volumes: book.volumes.len(),
            chapters: book.chapter_count(),
            source_hash,
            output_hash: format!("{:x}", Sha256::digest(&data)),
        };
        publish(output, &data, &mut progress)?;
        Ok(receipt)
    })
}

#[cfg(test)]
mod tests;
