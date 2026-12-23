//! Read-only helpers for the desktop's manual oversized-chapter split flow.
//!
//! A manual split is represented as a normal manual revision: the chosen body
//! line is replaced by a new chapter heading followed by the original line.
//! Export applies the same revision through the regular manual-edit path, so
//! the outline guard must explicitly recognize lines inserted this way.
use std::collections::HashSet;
use std::path::Path;

use crate::api::{BodyRange, EngineError, SplitPreview, SplitSuggestion};
use crate::chapter_candidate::utf16_len;
use crate::cleanup;
use crate::txt_inspection::logical_lines;

use super::outline_guard;
use super::{Revision, checked, manual, with_document};

pub(super) fn preview_large_lines(
    path: &Path,
    expected: &str,
    start_line: usize,
    count: usize,
) -> Result<BodyRange, EngineError> {
    if start_line == 0 {
        return Err("行号从 1 开始。".into());
    }
    if !(1..=200).contains(&count) {
        return Err("每次最多读取 200 行正文。".into());
    }
    with_document(path, |text, _, _, _, _| {
        checked(text, Some(expected))?;
        let mut lines = Vec::new();
        let mut bytes = 0usize;
        for (index, raw) in logical_lines(text).enumerate() {
            if index + 1 < start_line {
                continue;
            }
            if lines.len() >= count {
                break;
            }
            bytes += raw.len();
            if bytes > 2 * 1024 * 1024 {
                return Err("所选行范围过大，请缩小范围。".into());
            }
            lines.push(raw.replace(crate::ebook::IMAGE_TOKEN, "[插图]"));
        }
        if lines.is_empty() {
            return Err("行号超出书稿范围。".into());
        }
        Ok(BodyRange { start_line, lines })
    })
}

#[allow(clippy::too_many_arguments)]
pub(super) fn preview_chapter_split(
    path: &Path,
    expected: &str,
    allow: &[String],
    chapter_index: usize,
    line: usize,
    heading: &str,
) -> Result<SplitPreview, EngineError> {
    let heading = heading.trim();
    if heading.is_empty() {
        return Err("请填写新章节标题行。".into());
    }
    if heading.contains(['\r', '\n', '\0']) || utf16_len(heading) > 120 {
        return Err("新章节标题行必须为单行，且不超过 120 个字符。".into());
    }
    with_document(path, |text, _, _, _, info| {
        checked(text, Some(expected))?;
        crate::cleanup::validate_custom(allow).map_err(EngineError::cleanup)?;
        let book = super::source_book(
            text,
            info.outline.as_ref(),
            &crate::structure::Exclusions::default(),
        );
        let toc_locked = info.outline.is_some() && book.chapter_count() > 0;
        let chapters: Vec<_> = book
            .volumes
            .iter()
            .flat_map(|volume| volume.chapters.iter())
            .collect();
        let chapter = chapters
            .get(chapter_index)
            .ok_or("章节序号超出当前目录范围。")?;
        if chapter.body_units <= crate::structure::OVERSIZED_BODY_UNITS {
            return Err("只有超过 2 万字的章节需要人工切分。".into());
        }
        if line <= chapter.source.start_line || line >= chapter.source.end_line_exclusive {
            return Err("切分行必须位于该章正文内部（不能是章节标题行）。".into());
        }
        let raw = logical_lines(text)
            .nth(line - 1)
            .ok_or("切分行号超出书稿范围。")?;
        if raw.contains('\0') {
            return Err("不能从插图行切分，请选择相邻的正文段落行。".into());
        }
        let replacement = format!("{heading}\n{raw}");
        let revisions = [Revision::Replace(line, replacement.clone())];
        let changes = manual::plan(text, &book, allow, &revisions, true)
            .map_err(|error| format!("切分点不可用：{error}"))?;
        let selected: HashSet<usize> = HashSet::from([line]);
        let revised = cleanup::apply_edits(text, &changes, &selected, true);
        let after = if toc_locked {
            let manual_lines: HashSet<usize> = HashSet::from([line]);
            crate::source_outline::after_edits(&revised, &book, &changes, &selected, &manual_lines)
        } else {
            crate::structure::parse_book(&revised)
        };
        let manual_lines: HashSet<usize> = HashSet::from([line]);
        let inserted = outline_guard::inserted_line_starts(&changes, &selected, &manual_lines);
        let mapping = outline_guard::map_outline(&book, &after, &changes, &selected, &inserted)
            .ok_or(
                "切分后的目录未能保持原卷章顺序；请选择正文中的普通段落行，或调整新章节标题行。",
            )?;
        let after_chapters: Vec<_> = after
            .volumes
            .iter()
            .flat_map(|volume| volume.chapters.iter())
            .collect();
        let mapped: HashSet<usize> = mapping.iter().copied().collect();
        let extras: Vec<usize> = (0..after_chapters.len())
            .filter(|index| !mapped.contains(index))
            .collect();
        if extras.is_empty() {
            return Err(
                "新章节标题行未被识别为章节标题，请改用“第X章 标题”等本书可识别的格式。".into(),
            );
        }
        if extras.len() != 1 {
            return Err("该切分点会新增多个章节，请换一行或调整新章节标题行。".into());
        }
        let extra = &after_chapters[extras[0]];
        if extra.source.start_line != line {
            return Err("新章节标题未能稳定落在所选行之前，请换一行或调整标题。".into());
        }
        let first = mapping
            .get(chapter_index)
            .and_then(|index| after_chapters.get(*index))
            .ok_or("切分后未能找到原章节。")?;
        if first.body_units == 0 || extra.body_units == 0 {
            return Err("切分后出现空章节，请换一行。".into());
        }
        Ok(SplitPreview {
            line,
            heading: heading.to_owned(),
            replacement,
            first_units: first.body_units,
            second_units: extra.body_units,
        })
    })
}

#[allow(
    clippy::cast_precision_loss,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss
)]
pub(super) fn large_chapter_suggestions(
    path: &Path,
    expected: &str,
    chapter_index: usize,
) -> Result<Vec<SplitSuggestion>, EngineError> {
    with_document(path, |text, _, _, _, info| {
        checked(text, Some(expected))?;
        let book = super::source_book(
            text,
            info.outline.as_ref(),
            &crate::structure::Exclusions::default(),
        );
        let chapters: Vec<_> = book
            .volumes
            .iter()
            .flat_map(|volume| volume.chapters.iter())
            .collect();
        let chapter = chapters
            .get(chapter_index)
            .ok_or("章节序号超出当前目录范围。")?;
        if chapter.body_units <= crate::structure::OVERSIZED_BODY_UNITS {
            return Err("只有超过 2 万字的章节需要人工切分。".into());
        }
        let lines: Vec<&str> = logical_lines(text).collect();
        let start = chapter.source.start_line;
        // The last chapter's exclusive end can be `total_lines + 1`, while
        // `logical_lines` does not yield a phantom line for a trailing newline.
        let end = chapter.source.end_line_exclusive.min(lines.len() + 1);
        if end == 0 || start == 0 || start >= end {
            return Err("章节行范围超出书稿范围。".into());
        }
        let heading_units = utf16_len(lines[start - 1].trim());
        let mut candidates: Vec<(usize, usize, bool)> = Vec::new();
        let mut cumulative = heading_units;
        for line in start + 1..end {
            let raw = lines[line - 1];
            let trimmed = raw.trim();
            let boundary = line == start + 1 || lines[line - 2].trim().is_empty();
            if !trimmed.is_empty()
                && !raw.contains('\0')
                && !crate::book_context::is_separator(trimmed)
            {
                candidates.push((line, cumulative, boundary));
            }
            cumulative += utf16_len(raw);
        }
        let approx_total = cumulative;
        let scale = if approx_total == 0 {
            1.0
        } else {
            chapter.body_units as f64 / approx_total as f64
        };
        let fractions: Vec<f64> = if chapter.body_units > 140_000 {
            vec![1.0 / 6.0, 1.0 / 3.0, 0.5, 2.0 / 3.0, 5.0 / 6.0]
        } else if chapter.body_units > 80_000 {
            vec![0.25, 0.5, 0.75]
        } else if chapter.body_units > 40_000 {
            vec![1.0 / 3.0, 2.0 / 3.0]
        } else {
            vec![0.5]
        };
        let mut chosen: Vec<(usize, usize, usize, String)> = Vec::new();
        for fraction in fractions {
            let target = (approx_total as f64 * fraction) as usize;
            let Some((line, before, _)) = candidates
                .iter()
                .filter(|(_, before, _)| *before >= 200 && approx_total - *before >= 200)
                .min_by_key(|(line, before, boundary)| {
                    (before.abs_diff(target), usize::from(!boundary), *line)
                })
                .copied()
            else {
                continue;
            };
            if chosen.iter().any(|(existing, _, _, _)| *existing == line) {
                continue;
            }
            let before_units = ((before as f64) * scale)
                .round()
                .clamp(0.0, chapter.body_units as f64) as usize;
            let after_units = chapter.body_units.saturating_sub(before_units);
            let preview: String = lines[line - 1].trim().chars().take(40).collect();
            chosen.push((line, before_units, after_units, preview));
        }
        chosen.sort_unstable_by_key(|(line, _, _, _)| *line);
        Ok(chosen
            .into_iter()
            .map(
                |(line, before_units, after_units, preview)| SplitSuggestion {
                    line,
                    before_units,
                    after_units,
                    preview,
                },
            )
            .collect())
    })
}
