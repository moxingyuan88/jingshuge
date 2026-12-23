// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

//! Read-only body-line excerpts and oversized-chapter split proposals, the CLI
//! counterpart of the desktop split dialog. Both commands never modify files.

use std::ffi::OsString;
use std::io::{self, Write};
use std::path::PathBuf;

use serde::Serialize;

use crate::commands::parse_cleanup_option;
use crate::reports::{FileOutcome, FileReport};

#[derive(Debug, Eq, PartialEq)]
pub(crate) struct LinesOptions {
    pub json: bool,
    pub fingerprint: String,
    pub start: usize,
    pub count: usize,
    pub file: PathBuf,
}

#[derive(Debug, Eq, PartialEq)]
pub(crate) struct SplitPlanOptions {
    pub json: bool,
    pub fingerprint: String,
    pub chapter: usize,
    pub protect: Vec<String>,
    pub file: PathBuf,
}

#[derive(Serialize)]
struct ApiError {
    code: String,
    message: String,
}

impl From<jingshuge_engine::api::EngineError> for ApiError {
    fn from(error: jingshuge_engine::api::EngineError) -> Self {
        Self {
            code: error.code,
            message: error.message,
        }
    }
}

#[derive(Serialize)]
struct LinesResult {
    start_line: usize,
    lines: Vec<String>,
}

#[derive(Serialize)]
struct SplitCutView {
    line: usize,
    heading: String,
    preview: String,
    natural: bool,
    units: usize,
}

#[derive(Serialize)]
struct SplitPlanResult {
    chapter_index: usize,
    mode: String,
    reason: String,
    cuts: Vec<SplitCutView>,
    segments: Vec<usize>,
    natural_candidates: usize,
    natural_residual_over_20k: usize,
    natural_cuts: usize,
    paragraph_cuts: usize,
    batch_valid: bool,
}

#[derive(Serialize)]
struct SingleBatch<T, E> {
    schema_version: u8,
    stage: &'static str,
    results: Vec<FileReport<T, E>>,
}

fn fingerprint(value: &str) -> Result<String, String> {
    if value.len() != 64 || !value.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err("--fingerprint 需要 review 给出的 64 位十六进制指纹。".into());
    }
    Ok(value.to_ascii_lowercase())
}

fn option_value(args: &mut impl Iterator<Item = OsString>, flag: &str) -> Result<String, String> {
    let value = args.next().ok_or_else(|| format!("{flag} 缺少值。"))?;
    let value = value
        .into_string()
        .map_err(|_| format!("{flag} 的值必须是有效文本。"))?;
    if value.trim().is_empty() {
        return Err(format!("{flag} 的值不能为空。"));
    }
    Ok(value)
}

fn number(value: &str, flag: &str) -> Result<usize, String> {
    if value.is_empty() || !value.bytes().all(|byte| byte.is_ascii_digit()) {
        return Err(format!("{flag} 需要非负整数，收到：{value}。"));
    }
    value
        .parse()
        .map_err(|_| format!("{flag} 的数值过大：{value}。"))
}

pub(crate) fn parse_lines(
    mut args: impl Iterator<Item = OsString>,
) -> Result<LinesOptions, String> {
    let mut json = false;
    let mut fingerprint_hash: Option<String> = None;
    let mut start: Option<usize> = None;
    let mut count: Option<usize> = None;
    let mut files: Vec<PathBuf> = Vec::new();
    let mut paths_only = false;
    while let Some(arg) = args.next() {
        if paths_only {
            files.push(PathBuf::from(arg));
            continue;
        }
        match arg.to_str() {
            Some("--") => paths_only = true,
            Some("--json") if !json => json = true,
            Some("--fingerprint") if fingerprint_hash.is_none() => {
                fingerprint_hash = Some(fingerprint(&option_value(&mut args, "--fingerprint")?)?);
            }
            Some("--start") if start.is_none() => {
                let value = option_value(&mut args, "--start")?;
                let parsed = number(&value, "--start")?;
                if parsed == 0 {
                    return Err("--start 行号从 1 开始。".into());
                }
                start = Some(parsed);
            }
            Some("--count") if count.is_none() => {
                let value = option_value(&mut args, "--count")?;
                let parsed = number(&value, "--count")?;
                if !(1..=200).contains(&parsed) {
                    return Err("--count 范围是 1 到 200。".into());
                }
                count = Some(parsed);
            }
            Some(text) if text.starts_with('-') => {
                return Err(format!("lines 不支持选项：{text}，或该选项重复指定。"));
            }
            _ => files.push(PathBuf::from(arg)),
        }
    }
    if files.len() != 1 {
        return Err("lines 只接受一个文件。".into());
    }
    let fingerprint =
        fingerprint_hash.ok_or("lines 需要 --fingerprint 哈希（review 返回的文本指纹）。")?;
    let start = start.ok_or("lines 需要 --start 起始行号（从 1 开始）。")?;
    Ok(LinesOptions {
        json,
        fingerprint,
        start,
        count: count.unwrap_or(50),
        file: files.remove(0),
    })
}

pub(crate) fn parse_split_plan(
    mut args: impl Iterator<Item = OsString>,
) -> Result<SplitPlanOptions, String> {
    let mut json = false;
    let mut fingerprint_hash: Option<String> = None;
    let mut chapter: Option<usize> = None;
    let mut protect: Vec<String> = Vec::new();
    let mut files: Vec<PathBuf> = Vec::new();
    let mut paths_only = false;
    while let Some(arg) = args.next() {
        if paths_only {
            files.push(PathBuf::from(arg));
            continue;
        }
        let Some(flag) = arg.to_str() else {
            files.push(PathBuf::from(arg));
            continue;
        };
        match flag {
            "--" => paths_only = true,
            "--json" if !json => json = true,
            "--fingerprint" if fingerprint_hash.is_none() => {
                fingerprint_hash = Some(fingerprint(&option_value(&mut args, "--fingerprint")?)?);
            }
            "--chapter" if chapter.is_none() => {
                let value = option_value(&mut args, "--chapter")?;
                chapter = Some(number(&value, "--chapter")?);
            }
            other if other.starts_with('-') => {
                if parse_cleanup_option(other, &mut args, &mut protect)? {
                    continue;
                }
                return Err(format!(
                    "split-plan 不支持选项：{other}，或该选项重复/冲突。",
                ));
            }
            _ => files.push(PathBuf::from(arg)),
        }
    }
    if files.len() != 1 {
        return Err("split-plan 只接受一个文件。".into());
    }
    let fingerprint =
        fingerprint_hash.ok_or("split-plan 需要 --fingerprint 哈希（review 返回的文本指纹）。")?;
    let chapter = chapter.ok_or("split-plan 需要 --chapter 章节序号（从 0 起）。")?;
    Ok(SplitPlanOptions {
        json,
        fingerprint,
        chapter,
        protect,
        file: files.remove(0),
    })
}

#[allow(clippy::too_many_lines)]
pub(crate) fn run_lines(options: &LinesOptions, stdout: &mut impl Write) -> io::Result<u8> {
    let path = options.file.to_string_lossy().into_owned();
    let outcome = match jingshuge_engine::api::preview_large_lines(
        path.clone(),
        options.fingerprint.clone(),
        options.start,
        options.count,
    ) {
        Ok(range) => FileOutcome::Success {
            result: LinesResult {
                start_line: range.start_line,
                lines: range.lines,
            },
        },
        Err(error) => FileOutcome::Failure {
            error: ApiError::from(error),
        },
    };
    let failed = matches!(outcome, FileOutcome::Failure { .. });
    let report = FileReport {
        path: path.clone(),
        outcome,
    };
    if options.json {
        let batch = SingleBatch {
            schema_version: 1,
            stage: "body_lines",
            results: vec![report],
        };
        serde_json::to_writer(&mut *stdout, &batch)?;
        writeln!(stdout)?;
    } else {
        writeln!(stdout, "正文片段（只读），原文件保持不变。")?;
        writeln!(stdout, "\n文件　{path}")?;
        match &report.outcome {
            FileOutcome::Failure { error } => writeln!(stdout, "失败　{}", error.message)?,
            FileOutcome::Success { result } => {
                for (offset, line) in result.lines.iter().enumerate() {
                    writeln!(stdout, "第 {} 行　{line}", result.start_line + offset)?;
                }
            }
        }
    }
    Ok(u8::from(failed))
}

#[allow(clippy::too_many_lines)]
pub(crate) fn run_split_plan(
    options: &SplitPlanOptions,
    stdout: &mut impl Write,
) -> io::Result<u8> {
    let path = options.file.to_string_lossy().into_owned();
    let outcome = match jingshuge_engine::api::large_chapter_split_plan(
        path.clone(),
        options.fingerprint.clone(),
        options.protect.clone(),
        options.chapter,
    ) {
        Ok(plan) => FileOutcome::Success {
            result: SplitPlanResult {
                chapter_index: options.chapter,
                mode: plan.mode,
                reason: plan.reason,
                cuts: plan
                    .cuts
                    .into_iter()
                    .map(|cut| SplitCutView {
                        line: cut.line,
                        heading: cut.heading,
                        preview: cut.preview,
                        natural: cut.natural,
                        units: cut.units,
                    })
                    .collect(),
                segments: plan.segments,
                natural_candidates: plan.natural_candidates,
                natural_residual_over_20k: plan.natural_residual_over_20k,
                natural_cuts: plan.natural_cuts,
                paragraph_cuts: plan.paragraph_cuts,
                batch_valid: plan.batch_valid,
            },
        },
        Err(error) => FileOutcome::Failure {
            error: ApiError::from(error),
        },
    };
    let failed = matches!(outcome, FileOutcome::Failure { .. });
    let report = FileReport {
        path: path.clone(),
        outcome,
    };
    if options.json {
        let batch = SingleBatch {
            schema_version: 1,
            stage: "split_plan",
            results: vec![report],
        };
        serde_json::to_writer(&mut *stdout, &batch)?;
        writeln!(stdout)?;
    } else {
        writeln!(stdout, "超大章切分建议（只读），原文件保持不变。")?;
        writeln!(stdout, "\n文件　{path}")?;
        match &report.outcome {
            FileOutcome::Failure { error } => writeln!(stdout, "失败　{}", error.message)?,
            FileOutcome::Success { result } => {
                writeln!(
                    stdout,
                    "章节　第 {} 章（章节序号 {}）　建议　{}",
                    result.chapter_index, result.chapter_index, result.mode
                )?;
                writeln!(stdout, "说明　{}", result.reason)?;
                if result.cuts.is_empty() {
                    writeln!(
                        stdout,
                        "切分点　无（可在 lines 查看正文后自行选择行号与标题）"
                    )?;
                }
                for cut in &result.cuts {
                    let kind = if cut.natural {
                        "自然边界"
                    } else {
                        "段落补齐"
                    };
                    writeln!(
                        stdout,
                        "第 {} 行前　「{}」　{kind}，新章约 {} 单元",
                        cut.line, cut.heading, cut.units
                    )?;
                    writeln!(stdout, "  预览　{}", cut.preview)?;
                }
                for cut in &result.cuts {
                    writeln!(
                        stdout,
                        "采纳命令片段　--split {} {} \"{}\"",
                        result.chapter_index, cut.line, cut.heading
                    )?;
                }
            }
        }
    }
    Ok(u8::from(failed))
}
