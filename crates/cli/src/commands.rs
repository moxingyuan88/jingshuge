//! Multi-book review and opt-in export. Keep at most one book's report in memory.
use std::io::{self, Write};
use std::path::{Path, PathBuf};

use jingshuge_engine::api::ExportReceipt;
use jingshuge_engine::workflow::{self, ExportOptions, Review, Revision, Selection};
use serde::Serialize;

use super::{FileOutcome, FileReport};

mod args;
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
    Export(Export),
}

#[derive(Debug, Eq, PartialEq)]
struct Export {
    progress: bool,
    cancel_file: Option<PathBuf>,
    destination: Destination,
    title: Option<String>,
    fingerprint: Option<String>,
    mode: Mode,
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
        let selection = match &self.mode {
            Mode::None => Selection::None,
            Mode::All => Selection::All,
            Mode::Lines(lines) => Selection::Lines(lines),
            Mode::Manual(edits) => Selection::Manual(edits),
        };
        let default_title = stem.to_string_lossy();
        let options = ExportOptions {
            expected: self.fingerprint.as_deref(),
            allow: protect,
            selection,
            title: self.title.as_deref().unwrap_or(&default_title),
        };
        let mut previous = String::new();
        let receipt = workflow::export_with_progress(path, &output, &options, |stage| {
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
        })?;
        Ok(Report::Export {
            output: output.to_string_lossy().into_owned(),
            receipt,
        })
    }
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
pub(crate) fn execute(options: &Options, stdout: &mut impl Write) -> io::Result<u8> {
    let mut out = io::BufWriter::new(stdout);
    if options.json {
        let stage = match options.action {
            Action::Review { .. } => "cleanup_review",
            Action::Export(_) => "book_export",
        };
        write!(out, r#"{{"schema_version":1,"stage":"{stage}","results":["#)?;
    } else if matches!(options.action, Action::Review { text: false }) {
        writeln!(out, "复核建议仅供参考。原文已隐藏，可使用 --text 显示。")?;
    }
    let mut failed = false;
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
    for (index, path) in options.files.iter().enumerate() {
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
        if options.json {
            if index != 0 {
                out.write_all(b",")?;
            }
            serde_json::to_writer(&mut out, &report)?;
        } else {
            human(&report, &mut out)?;
        }
        if cancelled {
            break;
        }
    }
    if options.json {
        out.write_all(b"]}\n")?;
    }
    out.flush()?;
    Ok(if cancelled { 130 } else { u8::from(failed) })
}
