//! Multi-book review and opt-in export. Keep at most one book's report in memory.
use sha2::{Digest, Sha256};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

use jingshuge_engine::api::ExportReceipt;
use jingshuge_engine::workflow::{self, ExportOptions, Review, Revision, Selection};
use serde::Serialize;

use crate::reports::{FileOutcome, FileReport};

mod args;
mod plan;
mod reader;
pub(crate) use args::parse;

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

#[derive(Debug, Eq, PartialEq)]
struct Export {
    progress: bool,
    cancel_file: Option<PathBuf>,
    destination: Destination,
    title: Option<String>,
    plan: Option<PathBuf>,
    fingerprint: Option<String>,
    mode: Mode,
    state_file: Option<PathBuf>,
    resume: bool,
}

#[derive(Debug, Default, Eq, PartialEq)]
enum Mode {
    #[default]
    None,
    All,
    Lines(Vec<usize>),
    Manual(Vec<Revision>),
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
    },
}

#[derive(Serialize)]
struct Error {
    code: &'static str,
    message: String,
}

impl Export {
    fn run(&self, path: &Path, protect: &[String]) -> Result<Report, String> {
        let stem = path.file_stem().ok_or("输入文件名无效。")?;
        let output = match &self.destination {
            Destination::File(file) => file.clone(),
            Destination::Directory { dir, format } => {
                let mut name = stem.to_owned();
                name.push("-整理.");
                name.push(format);
                dir.join(name)
            }
        };
        let loaded_plan = self.plan.as_deref().map(plan::load).transpose()?;
        let selection = if let Some(loaded) = &loaded_plan {
            // A plan carries desktop presentation fields; like the desktop
            // default it applies cleanup suggestions unless keep_lines holds them.
            Selection::Desktop(&[], &[], &loaded.plan)
        } else {
            match &self.mode {
                Mode::None => Selection::None,
                Mode::All => Selection::All,
                Mode::Lines(lines) => Selection::Lines(lines),
                Mode::Manual(edits) => Selection::Manual(edits),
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
            .unwrap_or(&default_title);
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
        let receipt = workflow::export_edition(path, &output, &options, edition, |stage| {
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
        })
        .map_err(|e| e.message)?;
        Ok(Report::Export {
            output: output.to_string_lossy().into_owned(),
            receipt,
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

fn verify_recorded_outputs(cwd: &Path, results: &[serde_json::Value]) -> Result<(), String> {
    for record in results {
        if record.get("error").is_some() {
            continue;
        }
        let result = record.get("result").ok_or("批次状态记录无效。")?;
        let output = result
            .get("output")
            .and_then(serde_json::Value::as_str)
            .ok_or("批次状态记录无效。")?;
        let expected = result
            .get("output_hash")
            .and_then(serde_json::Value::as_str)
            .ok_or("批次状态记录无效。")?;
        let path = Path::new(output);
        let path = if path.is_absolute() {
            path.to_path_buf()
        } else {
            cwd.join(path)
        };
        let bytes = fs::read(&path).map_err(|_| "状态记录的输出文件缺失，无法恢复批次。")?;
        if format!("{:x}", Sha256::digest(&bytes)) != expected {
            return Err("状态记录的输出文件已变化，无法恢复批次。".into());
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
    fn run(&self, path: &Path, protect: &[String]) -> FileOutcome<Report, Error> {
        let (code, outcome) = match self {
            Self::Review { text } => (
                "review_failed",
                workflow::review(path, None, protect, *text, 0, usize::MAX).map(Report::Review),
            ),
            Self::Export(export) => ("export_failed", export.run(path, protect)),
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
            result: Report::Export { output, receipt },
        } => {
            writeln!(out, "已另存　{output}（{} 字节）", receipt.output_bytes)?;
            writeln!(
                out,
                "结果　{} 卷，{} 章，已应用 {} 条清理建议",
                receipt.volumes, receipt.chapters, receipt.applied
            )?;
            writeln!(out, "输出 SHA-256　{}", receipt.output_hash)
        }
    }
}

const CANCELLED: &str = "已取消导出。";
#[allow(clippy::too_many_lines)]
pub(crate) fn execute(options: &Options, stdout: &mut impl Write) -> io::Result<u8> {
    let state_path = match &options.action {
        Action::Export(export) => export.state_file.as_deref(),
        Action::Review { .. } => None,
    };
    let mut state = if let Some(path) = state_path {
        let cwd = std::env::current_dir()
            .map_err(|_| io::Error::other("无法读取当前工作目录，批次状态未建立。"))?;
        let cwd_text = cwd.to_string_lossy().into_owned();
        let parameters = match &options.action {
            Action::Export(e) => serde_json::to_string(&(
                &options.protect,
                format!("{:?}", e.destination),
                &e.title,
                &e.fingerprint,
                format!("{:?}", e.mode),
            ))
            .map_err(io::Error::other)?,
            Action::Review { .. } => String::new(),
        };
        let inputs = options
            .files
            .iter()
            .map(|path| (path.to_string_lossy().into_owned(), digest(path).ok()))
            .collect::<Vec<_>>();
        if let Action::Export(export) = &options.action {
            if export.resume {
                let loaded: BatchState =
                    serde_json::from_slice(&fs::read(path).map_err(io::Error::other)?)
                        .map_err(io::Error::other)?;
                if loaded.schema_version != 2
                    || loaded.stage != "book_export"
                    || loaded.cwd != cwd_text
                    || loaded.parameters != parameters
                    || loaded.inputs != inputs
                    || loaded.results.len() > inputs.len()
                {
                    return Err(io::Error::new(
                        io::ErrorKind::InvalidData,
                        "批次状态、参数、工作目录或输入指纹不匹配。",
                    ));
                }
                verify_recorded_outputs(&cwd, &loaded.results)
                    .map_err(|message| io::Error::new(io::ErrorKind::InvalidData, message))?;
                Some(loaded)
            } else {
                if path.exists() {
                    return Err(io::Error::new(
                        io::ErrorKind::AlreadyExists,
                        "状态文件已存在。",
                    ));
                }
                let state = BatchState {
                    schema_version: 2,
                    stage: "book_export".into(),
                    cwd: cwd_text,
                    parameters,
                    inputs,
                    results: Vec::new(),
                };
                persist(path, &state)?;
                Some(state)
            }
        } else {
            None
        }
    } else {
        if matches!(&options.action, Action::Export(export) if export.resume) {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "--resume 需要 --state-file。",
            ));
        }
        None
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
    let mut cancelled = false;
    for (index, path) in options.files.iter().enumerate().skip(completed) {
        if matches!(&options.action,Action::Export(e) if e.progress) {
            let _ = writeln!(io::stderr(), "{}/{}", index + 1, options.files.len());
        }
        let report = FileReport {
            path: path.to_string_lossy().into_owned(),
            outcome: if available[index] {
                options.action.run(path, &options.protect)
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
            let value = serde_json::to_value(&report).map_err(io::Error::other)?;
            state.results.push(value);
            // Replace atomically after every completed input; resume never republishes a recorded item.
            let path = state_path.expect("state path");
            update_state(path, state)?;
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
