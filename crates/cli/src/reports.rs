//! Human-readable and JSON reports for inspect, structure and headings.

use std::io::{self, Write};
use std::path::Path;

use jingshuge_engine::heading_review::{HeadingKind, HeadingSuggestion};
use jingshuge_engine::structure::{OversizedChapter, TxtStructure};
use jingshuge_engine::txt_inspection::{
    InspectionStage, PreviewMode, TXT_INSPECTION_SCHEMA_VERSION, TxtEncoding, TxtInspection,
};
use jingshuge_engine::volume_number;
use jingshuge_engine::workflow::{self, SourceError};
use serde::Serialize;

use super::{HeadingOptions, InspectOptions, StructureOptions};

#[derive(Debug, Serialize)]
struct StructureResult {
    #[serde(flatten)]
    structure: TxtStructure,
    /// A flat, script friendly outline. `book.volumes` remains for backwards
    /// compatibility, while this view makes ownership and heading locations
    /// explicit for callers consuming `structure --json`.
    volumes: Vec<StructureVolume>,
    diagnostics: StructureDiagnostics,
}

/// Compact view for `structure --json --summary`: the same outline, chapter
/// diagnostics and oversized warnings without the verbose `book` mirror.
#[derive(Debug, Serialize)]
struct StructureSummary {
    volumes: Vec<StructureVolume>,
    oversized_threshold: usize,
    oversized_chapters: Vec<OversizedChapter>,
    diagnostics: StructureDiagnostics,
}

#[derive(Debug, Serialize)]
#[serde(untagged)]
enum StructureReport {
    Full(StructureResult),
    Summary(StructureSummary),
}

#[derive(Debug, Serialize, Default)]
struct StructureDiagnostics {
    duplicate_chapters: Vec<ChapterReference>,
    numbering_jumps: Vec<NumberingJump>,
    numbering_gaps: Vec<NumberingJump>,
    duplicate_numbering: Vec<NumberingJump>,
    numbering_resets: Vec<NumberingJump>,
    volume_numbering_gaps: Vec<NumberingJump>,
    duplicate_volume_numbering: Vec<NumberingJump>,
    volume_numbering_resets: Vec<NumberingJump>,
}

#[derive(Debug, Serialize)]
struct ChapterReference {
    volume_index: usize,
    chapter_index: usize,
    chapter_index_in_volume: usize,
    heading_line: usize,
}

#[derive(Clone, Debug, Serialize)]
struct NumberingJump {
    previous: u32,
    current: u32,
    volume_index: usize,
    chapter_index: usize,
    chapter_index_in_volume: usize,
    heading_line: usize,
}

#[derive(Debug, Serialize)]
struct StructureVolume {
    volume_index: usize,
    name: String,
    start_line: usize,
    chapters: Vec<StructureChapter>,
}

#[derive(Debug, Serialize)]
struct StructureChapter {
    volume_index: usize,
    chapter_index: usize,
    chapter_index_in_volume: usize,
    title: String,
    number: Option<u32>,
    heading_line: usize,
    start_line: usize,
    end_line_exclusive: usize,
}

#[derive(Serialize)]
struct InspectionBatch {
    schema_version: u32,
    stage: InspectionStage,
    results: Vec<FileReport<TxtInspection, SourceError>>,
}

#[derive(Serialize)]
pub(crate) struct FileReport<T, E = SourceError> {
    pub(crate) path: String,
    #[serde(flatten)]
    pub(crate) outcome: FileOutcome<T, E>,
}

#[derive(Serialize)]
struct HeadingBatch {
    schema_version: u8,
    stage: &'static str,
    results: Vec<FileReport<Vec<HeadingSuggestion>, SourceError>>,
}

#[derive(Serialize)]
#[serde(untagged)]
pub(crate) enum FileOutcome<T, E = SourceError> {
    Success { result: T },
    Failure { error: E },
}

pub(crate) fn inspect_files(options: &InspectOptions, stdout: &mut impl Write) -> io::Result<u8> {
    let mut failed = false;
    let results = options
        .files
        .iter()
        .map(|path| {
            let outcome = match workflow::inspect_source(path, Some(options.max_preview)) {
                Ok(result) => FileOutcome::Success { result },
                Err(error) => {
                    failed = true;
                    FileOutcome::Failure { error }
                }
            };
            FileReport {
                path: path.to_string_lossy().into_owned(),
                outcome,
            }
        })
        .collect();
    let batch = InspectionBatch {
        schema_version: TXT_INSPECTION_SCHEMA_VERSION,
        stage: InspectionStage::LineCandidatesOnly,
        results,
    };
    if options.json {
        serde_json::to_writer(&mut *stdout, &batch)?;
        writeln!(stdout)?;
    } else {
        write_human_report(&batch, options.max_preview, stdout)?;
    }
    Ok(u8::from(failed))
}

fn write_human_report(
    batch: &InspectionBatch,
    max_preview: usize,
    stdout: &mut impl Write,
) -> io::Result<()> {
    writeln!(
        stdout,
        "TXT 只读候选诊断。候选数量仅供参考，另存书稿请使用 export 命令。"
    )?;
    writeln!(stdout, "查看整本分章和分卷，请使用 structure 命令。")?;
    writeln!(
        stdout,
        "EPUB/DOCX 也可输入：此时针对提取文本统计行级候选，原书目录请以 structure 为准。"
    )?;
    writeln!(stdout, "宽松候选包含严格候选，原文件保持不变。")?;
    if max_preview == 0 {
        writeln!(stdout, "候选标题预览已关闭，可使用 --preview N 开启。")?;
    }
    for file in &batch.results {
        writeln!(stdout, "\n文件　{}", file.path)?;
        match &file.outcome {
            FileOutcome::Failure { error } => write_human_error(error, stdout)?,
            FileOutcome::Success { result } => {
                writeln!(stdout, "编码　{}", encoding_label(result.encoding))?;
                writeln!(
                    stdout,
                    "输入　{} 字节，{} 个 Unicode 字符，{} 行",
                    result.input_bytes, result.decoded_characters, result.total_lines
                )?;
                writeln!(
                    stdout,
                    "候选　严格 {}，宽松 {}，仅宽松 {}",
                    result.strict_candidate_count,
                    result.loose_candidate_count,
                    result.loose_only_candidate_count
                )?;
                if result.nul_character_count > 0 {
                    writeln!(
                        stdout,
                        "警告　检测到 {} 个 NUL 字符，已计入字符统计，原文件保持不变。",
                        result.nul_character_count
                    )?;
                }
                for candidate in &result.preview {
                    let mode = match candidate.mode {
                        PreviewMode::Strict => "严格",
                        PreviewMode::LooseOnly => "仅宽松",
                    };
                    writeln!(
                        stdout,
                        "第 {} 行　{mode}候选　{}",
                        candidate.line_number, candidate.title
                    )?;
                }
                if max_preview > 0 && result.preview_truncated {
                    writeln!(stdout, "候选标题预览已达上限，统计覆盖整个文件。")?;
                }
            }
        }
    }
    Ok(())
}

fn diagnose(result: &TxtStructure) -> StructureDiagnostics {
    let mut diagnostics = StructureDiagnostics::default();
    let mut seen = std::collections::HashMap::<(Option<u32>, String), ChapterReference>::new();
    let mut previous_volume: Option<u32> = None;
    let mut global_chapter = 0usize;
    for (volume_index, volume) in result.book.volumes.iter().enumerate() {
        if let Some(current) = volume_number(&volume.name) {
            let heading_line = volume
                .chapters
                .first()
                .map_or(volume.start_line, |chapter| chapter.source.start_line);
            if let Some(previous) = previous_volume {
                let issue = NumberingJump {
                    previous,
                    current,
                    volume_index,
                    chapter_index: global_chapter,
                    chapter_index_in_volume: 0,
                    heading_line,
                };
                if current > previous.saturating_add(1) {
                    diagnostics.volume_numbering_gaps.push(issue);
                } else if current == previous {
                    diagnostics.duplicate_volume_numbering.push(issue);
                } else if current < previous {
                    diagnostics.volume_numbering_resets.push(issue);
                }
            }
            previous_volume = Some(current);
        }
        seen.clear();
        let mut previous_number: Option<u32> = None;
        for (local_index, chapter) in volume.chapters.iter().enumerate() {
            let chapter_index = global_chapter;
            global_chapter += 1;
            let key = (
                chapter.number,
                chapter
                    .title
                    .split_whitespace()
                    .collect::<String>()
                    .to_lowercase(),
            );
            if let Some(first) = seen.get(&key) {
                diagnostics.duplicate_chapters.push(ChapterReference {
                    volume_index: first.volume_index,
                    chapter_index: first.chapter_index,
                    chapter_index_in_volume: first.chapter_index_in_volume,
                    heading_line: first.heading_line,
                });
                diagnostics.duplicate_chapters.push(ChapterReference {
                    volume_index,
                    chapter_index,
                    chapter_index_in_volume: local_index,
                    heading_line: chapter.source.start_line,
                });
            } else {
                seen.insert(
                    key,
                    ChapterReference {
                        volume_index,
                        chapter_index,
                        chapter_index_in_volume: local_index,
                        heading_line: chapter.source.start_line,
                    },
                );
            }
            if let (Some(previous), Some(current)) = (previous_number, chapter.number)
                && current != previous.saturating_add(1)
            {
                let issue = NumberingJump {
                    previous,
                    current,
                    volume_index,
                    chapter_index,
                    chapter_index_in_volume: local_index,
                    heading_line: chapter.source.start_line,
                };
                diagnostics.numbering_jumps.push(issue.clone());
                if current > previous.saturating_add(1) {
                    diagnostics.numbering_gaps.push(issue);
                } else if current == previous {
                    diagnostics.duplicate_numbering.push(issue);
                } else {
                    diagnostics.numbering_resets.push(issue);
                }
            }
            previous_number = chapter.number.or(previous_number);
        }
    }
    diagnostics
}

fn structure_file(
    path: &Path,
    titles: bool,
    summary: bool,
    protect: &[String],
) -> FileReport<StructureReport, SourceError> {
    let outcome = match workflow::structure_source_with(path, protect) {
        Ok(mut result) => {
            let mut global_chapter = 0usize;
            let volumes = result
                .book
                .volumes
                .iter()
                .enumerate()
                .map(|(volume_index, volume)| StructureVolume {
                    volume_index,
                    name: if titles {
                        volume.name.clone()
                    } else {
                        String::new()
                    },
                    start_line: volume.start_line,
                    chapters: volume
                        .chapters
                        .iter()
                        .enumerate()
                        .map(|(local_index, chapter)| {
                            let chapter_index = global_chapter;
                            global_chapter += 1;
                            StructureChapter {
                                volume_index,
                                chapter_index,
                                chapter_index_in_volume: local_index,
                                title: if titles {
                                    chapter.title.clone()
                                } else {
                                    String::new()
                                },
                                number: chapter.number,
                                heading_line: chapter.source.start_line,
                                start_line: chapter.source.start_line,
                                end_line_exclusive: chapter.source.end_line_exclusive,
                            }
                        })
                        .collect(),
                })
                .collect();
            let diagnostics = diagnose(&result);
            if summary {
                return FileReport {
                    path: path.to_string_lossy().into_owned(),
                    outcome: FileOutcome::Success {
                        result: StructureReport::Summary(StructureSummary {
                            volumes,
                            oversized_threshold: result.oversized_threshold,
                            oversized_chapters: result.oversized_chapters,
                            diagnostics,
                        }),
                    },
                };
            }
            // Redact titles after diagnostics have been computed so the
            // default JSON remains safe to share without losing indices.
            if !titles {
                for volume in &mut result.book.volumes {
                    volume.name.clear();
                    for chapter in &mut volume.chapters {
                        chapter.title.clear();
                    }
                }
            }
            FileOutcome::Success {
                result: StructureReport::Full(StructureResult {
                    structure: result,
                    volumes,
                    diagnostics,
                }),
            }
        }
        Err(error) => FileOutcome::Failure { error },
    };
    FileReport {
        path: path.to_string_lossy().into_owned(),
        outcome,
    }
}

pub(crate) fn structure_files(
    options: &StructureOptions,
    stdout: &mut impl Write,
) -> io::Result<u8> {
    // A batch may include thousands of chapters per book. Keep only the
    // current outline in memory and serialize each dynamic value with serde.
    let mut out = io::BufWriter::new(stdout);
    if options.json {
        out.write_all(br#"{"schema_version":2,"stage":"book_structure","results":["#)?;
    } else {
        writeln!(
            out,
            "只读分章和分卷（TXT/EPUB/DOCX；EPUB 优先沿用原书目录），原文件保持不变。"
        )?;
        if !options.titles {
            writeln!(out, "卷名和章节标题已隐藏，可使用 --titles 显示。")?;
        }
        if options.summary {
            writeln!(out, "提示　--summary 只影响 --json 输出，文字报告不变。")?;
        }
    }
    let mut failed = false;
    for (index, path) in options.files.iter().enumerate() {
        let report = structure_file(
            path,
            options.titles,
            options.summary && options.json,
            &options.protect,
        );
        failed |= matches!(report.outcome, FileOutcome::Failure { .. });
        if options.json {
            if index > 0 {
                out.write_all(b",")?;
            }
            serde_json::to_writer(&mut out, &report)?;
        } else {
            writeln!(out, "\n文件　{}", report.path)?;
            match &report.outcome {
                FileOutcome::Failure { error } => write_human_error(error, &mut out)?,
                FileOutcome::Success {
                    result: StructureReport::Full(full),
                } => {
                    write_structure(&full.structure, options.titles, &mut out)?;
                }
                FileOutcome::Success {
                    result: StructureReport::Summary(_),
                } => {}
            }
        }
    }
    if options.json {
        out.write_all(b"]}\n")?;
    }
    out.flush()?;
    Ok(u8::from(failed))
}

pub(crate) fn heading_files(options: &HeadingOptions, stdout: &mut impl Write) -> io::Result<u8> {
    let mut results = Vec::with_capacity(options.files.len());
    let mut failed = false;
    for path in &options.files {
        let outcome = match workflow::heading_review_source_with(path, &options.protect) {
            Ok(suggestions) => FileOutcome::Success {
                result: suggestions,
            },
            Err(error) => {
                failed = true;
                FileOutcome::Failure { error }
            }
        };
        results.push(FileReport {
            path: path.to_string_lossy().into_owned(),
            outcome,
        });
    }
    let batch = HeadingBatch {
        schema_version: 1,
        stage: "heading_candidates",
        results,
    };
    if options.json {
        serde_json::to_writer(&mut *stdout, &batch)?;
        writeln!(stdout)?;
    } else {
        writeln!(stdout, "非标准章首只读复核候选；不改变默认分章和分卷。")?;
        for file in &batch.results {
            writeln!(stdout, "\n文件　{}", file.path)?;
            match &file.outcome {
                FileOutcome::Failure { error } => write_human_error(error, stdout)?,
                FileOutcome::Success { result } => {
                    writeln!(stdout, "候选　{} 条", result.len())?;
                    for suggestion in result {
                        let kind = match suggestion.kind {
                            HeadingKind::A => "A · 固定前后缀中的中文序号",
                            HeadingKind::B => "B · 固定题干后的括号分节号",
                            HeadingKind::GapCandidate => "C · 缺号区间中的疑似章首",
                        };
                        writeln!(
                            stdout,
                            "第 {} 行　{}　编号 {}",
                            suggestion.line, kind, suggestion.number
                        )?;
                    }
                }
            }
        }
    }
    Ok(u8::from(failed))
}

fn write_structure(result: &TxtStructure, titles: bool, out: &mut impl Write) -> io::Result<()> {
    let book = &result.book;
    writeln!(out, "编码　{}", encoding_label(result.encoding))?;
    writeln!(
        out,
        "输入　{} 字节，{} 行",
        result.input_bytes, book.total_lines
    )?;
    let mode = if book.loose { "宽松" } else { "严格" };
    writeln!(
        out,
        "结构　{} 卷，{} 章，{mode}识别",
        book.volumes.len(),
        book.chapter_count()
    )?;
    if book.total_lines > 0 && book.chapter_count() == 0 {
        writeln!(out, "提示　未识别出可用章节，全文已保留，请复核标题格式。")?;
    }
    if book.nul_character_count > 0 {
        writeln!(
            out,
            "警告　检测到 {} 个 NUL 字符，原文已保留，请复核编码和对应内容。",
            book.nul_character_count
        )?;
    }
    if !result.oversized_chapters.is_empty() {
        writeln!(
            out,
            "警告　存在 {} 个超过 {} 个 UTF-16 单元的章节（约 {} 字），建议复核分章：",
            result.oversized_chapters.len(),
            result.oversized_threshold,
            result.oversized_threshold
        )?;
        for chapter in &result.oversized_chapters {
            writeln!(
                out,
                "　卷 {} 第 {} 章　第 {}-{} 行　约 {} 单元",
                chapter.volume,
                chapter.chapter,
                chapter.start_line,
                chapter.end_line_exclusive - 1,
                chapter.body_units
            )?;
        }
    }
    if titles {
        for (i, volume) in book.volumes.iter().enumerate() {
            let label = if volume.name.is_empty() {
                "未命名卷"
            } else {
                &volume.name
            };
            writeln!(out, "卷 {}　{label}（{} 章）", i + 1, volume.chapters.len())?;
            for chapter in &volume.chapters {
                writeln!(
                    out,
                    "第 {} 行　{}",
                    chapter.source.start_line, chapter.title
                )?;
            }
        }
    }
    Ok(())
}

fn encoding_label(encoding: TxtEncoding) -> &'static str {
    match encoding {
        TxtEncoding::Utf8 => "UTF-8",
        TxtEncoding::Utf8Bom => "UTF-8（BOM）",
        TxtEncoding::Utf16LeBom => "UTF-16 LE（BOM）",
        TxtEncoding::Utf16BeBom => "UTF-16 BE（BOM）",
        TxtEncoding::Gb18030 => "GB18030",
    }
}

fn write_human_error(error: &SourceError, stdout: &mut impl Write) -> io::Result<()> {
    writeln!(stdout, "失败　{error}")
}
