//! Multi-book review and opt-in export. Keep at most one book's report in memory.
use sha2::{Digest, Sha256};
use std::fmt::Write as _;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

use jingshuge_engine::api::{DesktopPlan, ExportReceipt, ReviewEdit, VolumeStart};
use jingshuge_engine::workflow::{
    self, ExportOptions, ExportTuning, Review, Revision, Selection, XmlSanitizeMode,
    XmlSanitizeStats,
};
use serde::Serialize;

use crate::reports::{FileOutcome, FileReport};
use crate::verify::EpubCheck;

mod args;
mod plan;
mod reader;
pub(crate) use args::{parse, parse_cleanup_option, rules_pack_json_schema};
pub(crate) use plan::json_schema as plan_json_schema;

#[derive(Debug, Eq, PartialEq)]
pub(crate) struct Options {
    files: Vec<PathBuf>,
    json: bool,
    protect: Vec<String>,
    action: Action,
}

#[derive(Debug, Eq, PartialEq)]
enum Action {
    Review { text: bool },
    Export(Box<Export>),
}

#[derive(Debug, Clone, Eq, PartialEq)]
struct VolumeStartArg {
    chapter_index: usize,
    name: String,
}

#[derive(Debug, Clone, Eq, PartialEq)]
struct SplitArg {
    chapter_index: usize,
    line: usize,
    heading: String,
}

#[derive(Debug, Clone, Eq, PartialEq)]
struct InsertArg {
    line: usize,
    text: String,
}

#[derive(Debug, Eq, PartialEq)]
struct Export {
    progress: bool,
    cancel_file: Option<PathBuf>,
    destination: Destination,
    title: Option<String>,
    plan: Option<PathBuf>,
    fingerprint: Option<String>,
    mode: Mode,
    revisions: Vec<Revision>,
    keep: Vec<u64>,
    volume_starts: Vec<VolumeStartArg>,
    splits: Vec<SplitArg>,
    inserts: Vec<InsertArg>,
    state_file: Option<PathBuf>,
    resume: bool,
    no_cleanup: bool,
    xml_sanitize: Option<XmlSanitizeMode>,
}

#[derive(Debug, Default, Eq, PartialEq)]
enum Mode {
    #[default]
    None,
    All,
    Lines(Vec<usize>),
}

#[derive(Debug, Eq, PartialEq)]
enum Destination {
    File(PathBuf),
    Directory { dir: PathBuf, format: String },
}

#[derive(Serialize)]
#[serde(untagged)]
enum Report {
    Review(Review),
    Export {
        output: String,
        #[serde(flatten)]
        receipt: ExportReceipt,
        cleanup_applied: usize,
        manual_applied: usize,
        oversized_chapter_count: usize,
        source_oversized_chapter_count: usize,
        #[serde(skip_serializing_if = "Option::is_none")]
        xml_sanitization: Option<XmlSanitizeStats>,
        #[serde(skip_serializing_if = "Vec::is_empty")]
        warnings: Vec<String>,
        #[serde(skip_serializing_if = "Option::is_none")]
        epub_check: Option<EpubCheck>,
    },
}

#[derive(Serialize)]
struct Error {
    code: &'static str,
    message: String,
}

fn oversized_warnings(count: usize) -> Vec<String> {
    if count == 0 {
        return Vec::new();
    }
    vec![format!(
        "存在 {} 个超过 {} 个 UTF-16 单元的章节；可用 structure --json 查看，或 split-plan --fingerprint <指纹> --chapter <章节序号> 获取切分建议。",
        count,
        jingshuge_engine::structure::OVERSIZED_BODY_UNITS
    )]
}

fn abs_path(path: &Path) -> PathBuf {
    std::path::absolute(path).unwrap_or_else(|_| path.to_path_buf())
}

fn path_key(path: &Path) -> String {
    path.to_string_lossy().to_lowercase()
}

fn directory_outputs(files: &[PathBuf], dir: &Path, format: &str) -> Vec<PathBuf> {
    let default_name = |input: &Path| -> std::ffi::OsString {
        let mut name = input.file_stem().unwrap_or_default().to_os_string();
        name.push(format!("-整理.{format}"));
        name
    };
    let mut targets: Vec<PathBuf> = files.iter().map(|f| dir.join(default_name(f))).collect();
    let mut groups: std::collections::HashMap<String, Vec<usize>> =
        std::collections::HashMap::new();
    for (index, target) in targets.iter().enumerate() {
        groups.entry(path_key(target)).or_default().push(index);
    }
    for group in groups.values().filter(|group| group.len() > 1) {
        let mut parents: Vec<PathBuf> = group
            .iter()
            .map(|&index| abs_path(&files[index]))
            .map(|abs| abs.parent().unwrap_or_else(|| Path::new(".")).to_path_buf())
            .collect();
        parents.sort();
        parents.dedup();
        let mut common = parents
            .first()
            .cloned()
            .unwrap_or_else(|| dir.to_path_buf());
        for parent in &parents[1..] {
            while !parent.starts_with(&common) {
                if !common.pop() {
                    break;
                }
            }
        }
        let mut by_input: Vec<(String, PathBuf)> = Vec::new();
        for &index in group {
            let abs = abs_path(&files[index]);
            let input_key = path_key(&abs);
            if let Some((_, existing)) = by_input.iter().find(|(k, _)| k == &input_key) {
                targets[index].clone_from(existing);
                continue;
            }
            let parent = abs.parent().unwrap_or_else(|| Path::new("."));
            let rel = parent
                .strip_prefix(&common)
                .unwrap_or_else(|_| Path::new(""));
            let mut candidate = if rel.as_os_str().is_empty() {
                dir.join(default_name(&files[index]))
            } else {
                dir.join(rel).join(default_name(&files[index]))
            };
            if by_input
                .iter()
                .any(|(_, used)| path_key(used) == path_key(&candidate))
            {
                let hash = format!("{:x}", Sha256::digest(input_key.as_bytes()));
                let stem = files[index]
                    .file_stem()
                    .unwrap_or_default()
                    .to_string_lossy();
                candidate = candidate
                    .parent()
                    .unwrap_or(dir)
                    .join(format!("{stem}-整理-{}.{format}", &hash[..8]));
            }
            by_input.push((input_key, candidate.clone()));
            targets[index] = candidate;
        }
    }
    let mut seen: std::collections::HashMap<String, String> = std::collections::HashMap::new();
    for index in 0..targets.len() {
        let input_key = path_key(&abs_path(&files[index]));
        let mut target_key = path_key(&targets[index]);
        if let Some(first_input) = seen.get(&target_key)
            && first_input != &input_key
        {
            let hash = format!("{:x}", Sha256::digest(input_key.as_bytes()));
            let stem = targets[index]
                .file_stem()
                .unwrap_or_default()
                .to_string_lossy()
                .into_owned();
            let ext = targets[index]
                .extension()
                .map_or_default(|value| format!(".{}", value.to_string_lossy()));
            targets[index] = targets[index].with_file_name(format!("{stem}-{hash}{ext}"));
            target_key = path_key(&targets[index]);
        }
        seen.entry(target_key).or_insert(input_key);
    }
    targets
}

impl Export {
    fn resolved_revisions(&self, path: &Path, protect: &[String]) -> Result<Vec<Revision>, String> {
        let mut revisions: Vec<Revision> = Vec::new();
        for edit in &self.revisions {
            revisions.push(match edit {
                Revision::Replace(line, text) => Revision::Replace(*line, text.clone()),
                Revision::JoinNext(line) => Revision::JoinNext(*line),
                Revision::RenameHeading(line, text) => Revision::RenameHeading(*line, text.clone()),
            });
        }
        for insert in &self.inserts {
            let hash = self
                .fingerprint
                .as_deref()
                .ok_or("--insert-before 需要先用 review 复核，并提供 --fingerprint。")?;
            let body = jingshuge_engine::api::preview_body_line(
                path.to_string_lossy().into_owned(),
                hash.to_owned(),
                protect.to_vec(),
                insert.line,
            )
            .map_err(|error| format!("--insert-before 第 {} 行：{}", insert.line, error.message))?;
            revisions.push(Revision::Replace(
                insert.line,
                format!("{}\n{}", insert.text, body.original),
            ));
        }
        for split in &self.splits {
            let hash = self
                .fingerprint
                .as_deref()
                .ok_or("--split 需要先用 review 复核，并提供 --fingerprint。")?;
            let preview = jingshuge_engine::api::preview_chapter_split(
                path.to_string_lossy().into_owned(),
                hash.to_owned(),
                protect.to_vec(),
                split.chapter_index,
                split.line,
                split.heading.clone(),
            )
            .map_err(|error| {
                format!(
                    "--split 第 {} 章第 {} 行：{}",
                    split.chapter_index, split.line, error.message
                )
            })?;
            revisions.push(Revision::Replace(preview.line, preview.replacement));
        }
        Ok(revisions)
    }

    /// Suggestion line numbers of the current manuscript, in the same order the
    /// engine's default plan presents them.
    fn suggestion_lines(&self, path: &Path, protect: &[String]) -> Result<Vec<u64>, String> {
        let review = workflow::review(
            path,
            self.fingerprint.as_deref(),
            protect,
            false,
            0,
            usize::MAX,
        )?;
        Ok(review.rows.iter().map(|row| row.line as u64).collect())
    }

    #[allow(clippy::too_many_lines)]
    fn run(&self, path: &Path, output: &Path, protect: &[String]) -> Result<Report, String> {
        let stem = path.file_stem().ok_or("输入文件名无效。")?;
        if let Destination::Directory { dir, .. } = &self.destination
            && dir.is_dir()
            && let Some(parent) = output.parent()
            && parent != dir.as_path()
            && !parent.as_os_str().is_empty()
            && !parent.is_dir()
        {
            fs::create_dir_all(parent).map_err(|error| {
                format!("无法创建批量输出子目录（{}）：{error}。", parent.display())
            })?;
        }
        let output = output.to_path_buf();
        let loaded_plan = self.plan.as_deref().map(plan::load).transpose()?;
        let revisions = self.resolved_revisions(path, protect)?;
        if let Some(loaded) = &loaded_plan
            && !loaded.edition.chapters.is_empty()
            && !revisions.is_empty()
        {
            return Err(
                "计划含 chapters 章节清单时不能与 --replace、--insert-before、--join、--rename-heading 或 --split 同用。"
                    .into(),
            );
        }
        let mut plan_value: Option<DesktopPlan> =
            loaded_plan.as_ref().map(|loaded| loaded.plan.clone());
        let is_ebook_source = path
            .extension()
            .and_then(|ext| ext.to_str())
            .is_some_and(|ext| {
                ext.eq_ignore_ascii_case("epub") || ext.eq_ignore_ascii_case("docx")
            });
        if is_ebook_source
            && loaded_plan
                .as_ref()
                .is_some_and(|loaded| loaded.inherit_source_language)
            && let Some(plan) = plan_value.as_mut()
        {
            plan.metadata.language.clear();
        }
        // `--volume-start` overrides a plan entry with the same chapter index.
        if !self.volume_starts.is_empty() {
            let plan = plan_value.get_or_insert_with(DesktopPlan::default);
            for start in &self.volume_starts {
                plan.volume_starts
                    .retain(|existing| existing.chapter_index != start.chapter_index);
                plan.volume_starts.push(VolumeStart {
                    chapter_index: start.chapter_index,
                    name: start.name.clone(),
                });
            }
            plan.volume_starts.sort_by_key(|start| start.chapter_index);
        }
        if !self.keep.is_empty() {
            let plan = plan_value.get_or_insert_with(DesktopPlan::default);
            plan.keep_lines.extend(self.keep.iter().copied());
        }
        let needs_desktop = plan_value.is_some();
        if needs_desktop {
            let plan = plan_value.as_mut().expect("plan");
            if loaded_plan.is_none() {
                // A desktop plan accepts every suggestion unless the line is listed in
                // keep_lines. Without --plan the CLI default must stay "preserve every
                // line", so translate the cleanup choice into keep_lines.
                match &self.mode {
                    Mode::All => {}
                    Mode::Lines(lines) => {
                        let suggestions = self.suggestion_lines(path, protect)?;
                        let accepted: std::collections::HashSet<u64> =
                            lines.iter().map(|&line| line as u64).collect();
                        if accepted.iter().any(|line| !suggestions.contains(line)) {
                            return Err("所选行已受保护或不在本次建议中，请重新复核。".into());
                        }
                        plan.keep_lines.extend(
                            suggestions
                                .iter()
                                .filter(|line| !accepted.contains(line))
                                .copied(),
                        );
                    }
                    Mode::None => {
                        let suggestions = self.suggestion_lines(path, protect)?;
                        plan.keep_lines.extend(suggestions);
                    }
                }
            } else if self.no_cleanup && matches!(self.mode, Mode::None) {
                let suggestions = self.suggestion_lines(path, protect)?;
                plan.keep_lines.extend(suggestions);
            }
            plan.keep_lines.sort_unstable();
            plan.keep_lines.dedup();
        }
        // Without a desktop plan, accepted suggestions plus manual revisions are
        // expressed as explicit `ReviewEdit`s so both kinds apply together.
        let mut edits: Vec<ReviewEdit> = Vec::new();
        if !needs_desktop
            && !revisions.is_empty()
            && matches!(self.mode, Mode::All | Mode::Lines(_))
        {
            let review = workflow::review(
                path,
                self.fingerprint.as_deref(),
                protect,
                true,
                0,
                usize::MAX,
            )?;
            match &self.mode {
                Mode::All => {
                    edits.extend(review.rows.iter().map(|row| ReviewEdit {
                        line: row.line,
                        replacement: row.replacement.clone(),
                    }));
                }
                Mode::Lines(lines) => {
                    let rows: std::collections::HashMap<usize, &str> = review
                        .rows
                        .iter()
                        .map(|row| (row.line, row.replacement.as_str()))
                        .collect();
                    for &line in lines {
                        let replacement = rows
                            .get(&line)
                            .ok_or("所选行已受保护或不在本次建议中，请重新复核。")?;
                        edits.push(ReviewEdit {
                            line,
                            replacement: (*replacement).to_owned(),
                        });
                    }
                }
                Mode::None => {}
            }
        }
        let selection = if let Some(plan) = &plan_value {
            Selection::Desktop(&[], &revisions, plan)
        } else {
            match &self.mode {
                Mode::None if revisions.is_empty() => Selection::None,
                Mode::All if revisions.is_empty() => Selection::All,
                Mode::Lines(lines) if revisions.is_empty() => Selection::Lines(lines),
                Mode::None | Mode::All | Mode::Lines(_) => Selection::Combined(&edits, &revisions),
            }
        };
        let default_title = stem.to_string_lossy();
        let plan_title = loaded_plan
            .as_ref()
            .map(|loaded| loaded.title.trim())
            .filter(|title| !title.is_empty());
        let title = self
            .title
            .as_deref()
            .or(plan_title)
            .unwrap_or(if is_ebook_source {
                ""
            } else {
                default_title.as_ref()
            });
        let options = ExportOptions {
            expected: self.fingerprint.as_deref(),
            allow: protect,
            selection,
            title,
        };
        let mut previous = String::new();
        let default_edition = workflow::Edition::default();
        let edition = loaded_plan
            .as_ref()
            .map_or(&default_edition, |p| &p.edition);
        let (receipt, details) = workflow::export_edition_with(
            path,
            &output,
            &options,
            edition,
            ExportTuning {
                xml_sanitize: self.xml_sanitize,
            },
            |stage| {
                if let Some(flag) = &self.cancel_file
                    && flag.try_exists().map_err(|_| "取消标记不可访问。")?
                {
                    return Err(CANCELLED.into());
                }
                if self.progress && previous != stage {
                    let _ = writeln!(io::stderr(), "{stage}");
                    stage.clone_into(&mut previous);
                }
                Ok(())
            },
        )
        .map_err(|e| e.message)?;
        let epub_check = if output
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("epub"))
        {
            Some(crate::verify::check_epub(&output))
        } else {
            None
        };
        let warnings = oversized_warnings(details.oversized_chapter_count);
        Ok(Report::Export {
            output: output.to_string_lossy().into_owned(),
            receipt,
            cleanup_applied: details.cleanup_applied,
            manual_applied: details.manual_applied,
            oversized_chapter_count: details.oversized_chapter_count,
            source_oversized_chapter_count: details.source_oversized_chapter_count,
            xml_sanitization: details.xml_sanitization,
            warnings,
            epub_check,
        })
    }
}

#[derive(serde::Serialize, serde::Deserialize)]
struct BatchState {
    schema_version: u32,
    stage: String,
    cwd: String,
    parameters: String,
    inputs: Vec<(String, Option<String>)>,
    results: Vec<serde_json::Value>,
}

fn digest(path: &Path) -> Result<String, String> {
    let bytes = fs::read(path).map_err(|_| "批次输入不可读取。")?;
    Ok(format!("{:x}", Sha256::digest(bytes)))
}

#[derive(Debug)]
struct StateFailure {
    code: &'static str,
    message: String,
}

impl StateFailure {
    fn new(code: &'static str, message: impl Into<String>) -> Self {
        Self {
            code,
            message: message.into(),
        }
    }
}

fn io_failure_reason(error: &io::Error) -> &'static str {
    match error.kind() {
        io::ErrorKind::NotFound => "文件或目录不存在",
        io::ErrorKind::PermissionDenied => "没有访问权限",
        io::ErrorKind::AlreadyExists => "文件已存在",
        io::ErrorKind::InvalidInput => "路径或输入无效",
        io::ErrorKind::InvalidData => "状态文件内容无效",
        io::ErrorKind::UnexpectedEof => "内容不完整",
        io::ErrorKind::WriteZero => "写入失败",
        _ => "系统文件读写错误",
    }
}

fn state_io_message(action: &str, path: &Path, error: &io::Error) -> String {
    format!(
        "{action}（路径：{}）：{}。",
        path.display(),
        io_failure_reason(error)
    )
}

fn state_json_reason(error: &serde_json::Error) -> String {
    let reason = match error.classify() {
        serde_json::error::Category::Io => "读取失败",
        serde_json::error::Category::Syntax => "JSON 语法错误",
        serde_json::error::Category::Data => "字段或类型不符合状态格式",
        serde_json::error::Category::Eof => "内容不完整或 JSON 被截断",
    };
    format!("{reason}，第 {} 行第 {} 列", error.line(), error.column())
}

fn verify_recorded_outputs(cwd: &Path, results: &[serde_json::Value]) -> Result<(), StateFailure> {
    let invalid = || StateFailure::new("state_corrupt", "批次状态记录无效，无法恢复批次。");
    for record in results {
        if record.get("error").is_some() {
            continue;
        }
        let result = record.get("result").ok_or_else(invalid)?;
        let output = result
            .get("output")
            .and_then(serde_json::Value::as_str)
            .ok_or_else(invalid)?;
        let expected = result
            .get("output_hash")
            .and_then(serde_json::Value::as_str)
            .ok_or_else(invalid)?;
        let path = Path::new(output);
        let path = if path.is_absolute() {
            path.to_path_buf()
        } else {
            cwd.join(path)
        };
        let bytes = fs::read(&path).map_err(|_| {
            StateFailure::new("state_mismatch", "状态记录的输出文件缺失，无法恢复批次。")
        })?;
        if format!("{:x}", Sha256::digest(&bytes)) != expected {
            return Err(StateFailure::new(
                "state_mismatch",
                "状态记录的输出文件已变化，无法恢复批次。",
            ));
        }
    }
    Ok(())
}

fn persist(path: &Path, state: &BatchState) -> io::Result<()> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    let temp = parent.join(format!(".{name}.{}.tmp", std::process::id()));
    let mut file = fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&temp)?;
    serde_json::to_writer(&mut file, state)?;
    file.sync_all()?;
    drop(file);
    if path.exists() {
        fs::remove_file(&temp)?;
        return Err(io::Error::new(
            io::ErrorKind::AlreadyExists,
            "state file exists",
        ));
    }
    fs::rename(temp, path)
}

fn update_state(path: &Path, state: &BatchState) -> io::Result<()> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    let temp = parent.join(format!(".{name}.{}.tmp", std::process::id()));
    let result = (|| {
        let mut file = fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&temp)?;
        serde_json::to_writer(&mut file, state)?;
        file.sync_all()?;
        drop(file);
        fs::rename(&temp, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(temp);
    }
    result
}

impl Action {
    fn run(&self, path: &Path, output: &Path, protect: &[String]) -> FileOutcome<Report, Error> {
        let (code, outcome) = match self {
            Self::Review { text } => (
                "review_failed",
                workflow::review(path, None, protect, *text, 0, usize::MAX).map(Report::Review),
            ),
            Self::Export(export) => ("export_failed", export.run(path, output, protect)),
        };
        match outcome {
            Ok(result) => FileOutcome::Success { result },
            Err(message) => FileOutcome::Failure {
                error: Error {
                    code: if message == CANCELLED {
                        "cancelled"
                    } else {
                        code
                    },
                    message,
                },
            },
        }
    }
}

fn human(report: &FileReport<Report, Error>, out: &mut impl Write) -> io::Result<()> {
    writeln!(out, "\n文件　{}", report.path)?;
    match &report.outcome {
        FileOutcome::Failure { error } => writeln!(out, "失败　{}", error.message),
        FileOutcome::Success {
            result: Report::Review(review),
        } => {
            writeln!(
                out,
                "结构　{} 卷，{} 章，清理建议 {} 条",
                review.volumes, review.chapters, review.total
            )?;
            writeln!(out, "指纹　{}", review.fingerprint)?;
            for row in &review.rows {
                let action = if row.delete_line {
                    "删除整行"
                } else {
                    "修改行内内容"
                };
                writeln!(out, "第 {} 行　{}　{action}", row.line, row.reason)?;
                if !row.original.is_empty() {
                    writeln!(out, "  原文　{}", row.original)?;
                }
                if !row.replacement.is_empty() {
                    writeln!(out, "  修改　{}", row.replacement)?;
                }
            }
            Ok(())
        }
        FileOutcome::Success {
            result:
                Report::Export {
                    output,
                    receipt,
                    cleanup_applied,
                    manual_applied,
                    warnings,
                    epub_check,
                    ..
                },
        } => {
            writeln!(out, "已另存　{output}（{} 字节）", receipt.output_bytes)?;
            writeln!(
                out,
                "结果　{} 卷，{} 章，已应用 {} 条清理建议",
                receipt.volumes, receipt.chapters, cleanup_applied
            )?;
            if *manual_applied > 0 {
                writeln!(out, "手动修订　已应用 {manual_applied} 处")?;
            }
            writeln!(out, "输出 SHA-256　{}", receipt.output_hash)?;
            for warning in warnings {
                writeln!(out, "提示　{warning}")?;
            }
            if let Some(check) = epub_check {
                if check.valid {
                    writeln!(out, "自检　EPUB 结构校验通过")?;
                } else {
                    writeln!(
                        out,
                        "自检　EPUB 结构校验未通过　{}",
                        check.errors.join("；")
                    )?;
                }
            }
            Ok(())
        }
    }
}

const CANCELLED: &str = "已取消导出。";

fn report_state_failure(
    options: &Options,
    failure: &StateFailure,
    stdout: &mut impl Write,
) -> io::Result<u8> {
    if options.json {
        let body = serde_json::json!({
            "schema_version": 1,
            "stage": "book_export",
            "results": [],
            "error": {
                "code": failure.code,
                "message": failure.message
            }
        })
        .to_string();
        writeln!(stdout, "{body}")?;
        stdout.flush()?;
        Ok(1)
    } else {
        Err(io::Error::other(failure.message.clone()))
    }
}

#[allow(clippy::too_many_lines)]
pub(crate) fn execute(options: &Options, stdout: &mut impl Write) -> io::Result<u8> {
    let state_path = match &options.action {
        Action::Export(export) => export.state_file.as_deref(),
        Action::Review { .. } => None,
    };
    let state_result: Result<Option<BatchState>, StateFailure> = (|| {
        let Some(path) = state_path else {
            if matches!(&options.action, Action::Export(export) if export.resume) {
                return Err(StateFailure::new(
                    "state_io",
                    "--resume 需要 --state-file。",
                ));
            }
            return Ok(None);
        };
        let cwd = std::env::current_dir().map_err(|error| {
            StateFailure::new(
                "state_io",
                format!("无法读取当前工作目录：{}。", io_failure_reason(&error)),
            )
        })?;
        let cwd_text = cwd.to_string_lossy().into_owned();
        let Action::Export(export) = &options.action else {
            return Ok(None);
        };
        let mut text = serde_json::to_string(&(
            &options.protect,
            format!("{:?}", export.destination),
            &export.title,
            &export.fingerprint,
            format!("{:?}", export.mode),
        ))
        .map_err(|_| StateFailure::new("state_io", "无法序列化批次参数，批次状态未建立。"))?;
        // Keep the historical five-field form when the newer options are
        // unused so older state files stay resumable.
        if export.plan.is_some()
            || !export.revisions.is_empty()
            || !export.keep.is_empty()
            || !export.volume_starts.is_empty()
            || !export.splits.is_empty()
            || !export.inserts.is_empty()
        {
            let _ = write!(
                text,
                "|{:?}|{:?}|{:?}|{:?}|{:?}|{:?}",
                export.plan,
                export.revisions,
                export.keep,
                export.volume_starts,
                export.splits,
                export.inserts
            );
        }
        if export.no_cleanup || export.xml_sanitize.is_some() {
            let mode = export.xml_sanitize.map_or("none", XmlSanitizeMode::label);
            let _ = write!(text, "|no_cleanup={}|xml={mode}", export.no_cleanup);
        }
        let parameters = text;
        let inputs = options
            .files
            .iter()
            .map(|path| (path.to_string_lossy().into_owned(), digest(path).ok()))
            .collect::<Vec<_>>();
        if export.resume {
            let raw = fs::read(path).map_err(|error| {
                if error.kind() == io::ErrorKind::NotFound {
                    StateFailure::new(
                        "state_io",
                        format!(
                            "批次状态文件缺失（路径：{}），无法恢复批次。",
                            path.display()
                        ),
                    )
                } else {
                    StateFailure::new(
                        "state_io",
                        state_io_message("无法读取批次状态文件", path, &error),
                    )
                }
            })?;
            let loaded: BatchState = serde_json::from_slice(&raw).map_err(|error| {
                StateFailure::new(
                    "state_corrupt",
                    format!(
                        "批次状态文件内容无效（{}），无法恢复批次。",
                        state_json_reason(&error)
                    ),
                )
            })?;
            let mismatch = if loaded.schema_version != 2 || loaded.stage != "book_export" {
                Some("批次状态版本或阶段不受支持，无法恢复。")
            } else if loaded.cwd != cwd_text {
                Some("批次状态与本次调用的工作目录不匹配，无法恢复。")
            } else if loaded.parameters != parameters {
                Some("批次状态与本次调用的导出参数不匹配（选项、顺序或计划文件有变化），无法恢复。")
            } else if loaded.inputs != inputs {
                Some("批次状态与本次调用的输入文件清单或内容哈希不匹配，无法恢复。")
            } else if loaded.results.len() > inputs.len() {
                Some("批次状态记录的结果数量与输入文件数不匹配，无法恢复。")
            } else {
                None
            };
            if let Some(message) = mismatch {
                return Err(StateFailure::new("state_mismatch", message));
            }
            verify_recorded_outputs(&cwd, &loaded.results)?;
            Ok(Some(loaded))
        } else {
            if path.exists() {
                return Err(StateFailure::new("state_exists", "状态文件已存在。"));
            }
            let state = BatchState {
                schema_version: 2,
                stage: "book_export".into(),
                cwd: cwd_text,
                parameters,
                inputs,
                results: Vec::new(),
            };
            persist(path, &state).map_err(|error| {
                if error.kind() == io::ErrorKind::AlreadyExists {
                    StateFailure::new("state_exists", "状态文件已存在。")
                } else {
                    StateFailure::new(
                        "state_io",
                        state_io_message("无法创建批次状态文件", path, &error),
                    )
                }
            })?;
            Ok(Some(state))
        }
    })();
    let mut state = match state_result {
        Ok(state) => state,
        Err(failure) => return report_state_failure(options, &failure, stdout),
    };
    let mut buffered = Vec::new();
    let mut out = io::BufWriter::new(&mut buffered);
    let completed = state.as_ref().map_or(0, |s| s.results.len());
    if options.json && state.is_none() {
        let report_stage = match options.action {
            Action::Review { .. } => "cleanup_review",
            Action::Export(_) => "book_export",
        };
        write!(
            out,
            r#"{{"schema_version":1,"stage":"{report_stage}","results":["#
        )?;
    } else if matches!(options.action, Action::Review { text: false }) {
        writeln!(out, "复核建议仅供参考。原文已隐藏，可使用 --text 显示。")?;
    }
    let mut failed = state.as_ref().is_some_and(|state| {
        state
            .results
            .iter()
            .any(|result| result.get("error").is_some())
    });
    // Take this snapshot before writing the first file. Otherwise a missing
    // later input can silently become the previous book's newly created output.
    let available: Vec<_> = options
        .files
        .iter()
        .map(|path| {
            !matches!(options.action, Action::Export(_))
                || options.files.len() == 1
                || path.is_file()
        })
        .collect();
    let output_paths: Vec<PathBuf> = match &options.action {
        Action::Export(export) => match &export.destination {
            Destination::Directory { dir, format } => {
                directory_outputs(&options.files, dir, format)
            }
            Destination::File(file) => options.files.iter().map(|_| file.clone()).collect(),
        },
        Action::Review { .. } => options.files.clone(),
    };
    let mut cancelled = false;
    for (index, path) in options.files.iter().enumerate().skip(completed) {
        if matches!(&options.action,Action::Export(e) if e.progress) {
            let _ = writeln!(io::stderr(), "{}/{}", index + 1, options.files.len());
        }
        let report = FileReport {
            path: path.to_string_lossy().into_owned(),
            outcome: if available[index] {
                options
                    .action
                    .run(path, &output_paths[index], &options.protect)
            } else {
                FileOutcome::Failure {
                    error: Error {
                        code: "export_failed",
                        message: "批次开始时输入文件不存在或不可访问。".into(),
                    },
                }
            },
        };
        failed |= matches!(report.outcome, FileOutcome::Failure { .. });
        cancelled =
            matches!(&report.outcome,FileOutcome::Failure{error} if error.code=="cancelled");
        if let Some(state) = &mut state
            && !cancelled
        {
            let Ok(value) = serde_json::to_value(&report) else {
                let failure = StateFailure::new("state_io", "无法序列化批次结果，批次状态未更新。");
                return report_state_failure(options, &failure, stdout);
            };
            state.results.push(value);
            // Replace atomically after every completed input; resume never republishes a recorded item.
            let state_file = state_path.expect("state path");
            if let Err(error) = update_state(state_file, state) {
                let failure = StateFailure::new(
                    "state_io",
                    state_io_message("无法写入批次状态文件", state_file, &error),
                );
                return report_state_failure(options, &failure, stdout);
            }
        }
        if options.json && state.is_none() {
            if index != completed {
                out.write_all(b",")?;
            }
            serde_json::to_writer(&mut out, &report)?;
        } else if !options.json && state.is_none() {
            human(&report, &mut out)?;
        }
        if cancelled {
            break;
        }
    }
    if options.json && state.is_none() {
        out.write_all(b"]}\n")?;
    } else if options.json
        && !cancelled
        && let Some(state) = &state
    {
        let mut rendered = Vec::new();
        serde_json::to_writer(
            &mut rendered,
            &serde_json::json!({"schema_version":1,"stage":"book_export","results":state.results}),
        )?;
        rendered.push(b'\n');
        // Existing partial prefix was emitted before the state was loaded; replace it in the buffer.
        out.get_mut().clear();
        out.write_all(&rendered)?;
    }
    out.flush()?;
    drop(out);
    stdout.write_all(&buffered)?;
    Ok(if cancelled { 130 } else { u8::from(failed) })
}
