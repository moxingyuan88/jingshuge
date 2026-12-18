// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

use std::env;
use std::ffi::{OsStr, OsString};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use jingshuge_engine::heading_review::{HeadingKind, HeadingSuggestion, review_txt};
use jingshuge_engine::structure::{TxtStructure, structure_txt};
use jingshuge_engine::txt_inspection::{
    InspectionStage, IoFailureKind, MAX_PREVIEW, PreviewMode, ReadOperation,
    TXT_INSPECTION_SCHEMA_VERSION, TxtEncoding, TxtInspection, TxtInspectionError, inspect_txt,
};
use jingshuge_engine::{ENGINE_API_VERSION, engine_version};
use serde::Serialize;

mod commands;

const USAGE: &str = "净书阁命令行工具
用法
  jingshuge --help
  jingshuge --version
  jingshuge inspect [--json] [--preview N] [--] <file>...
  jingshuge structure [--json] [--titles] [--] <file>...
  jingshuge headings [--json] [--] <file>...
  jingshuge review [--json] [--text] [--protect 关键词]... [--ad-word 词组]... [--allow-line 整行]... [--cleanup-rule 规则]... [--] <file>...
  jingshuge export [--json] [--apply-all | --accept 1,3] [--protect 关键词]... [--ad-word 词组]... [--allow-line 整行]... [--cleanup-rule 规则]...
[--fingerprint 哈希] [--title 书名] [--plan 计划.json] (--out 输出文件 | --out-dir 已有目录 --format txt|epub|azw3|kfx) [--] <file>...
inspect 检查 TXT 编码与行级章节候选，宽松候选包含严格候选。
structure 按整本上下文对 TXT 分章和分卷。
headings 只读列出两类非标准章首复核候选；不改变默认分章和分卷。
review 复核 TXT、EPUB 或 DOCX 清理建议，默认隐藏正文，--text 显示建议涉及的原文和替换内容。
export 将上述书稿另存为 TXT、EPUB、AZW3 或 KFX，默认不清理，不覆盖已有文件。--title 指定电子书书名。
--protect 可重复，保护含指定关键词的整行。--apply-all 接受全部建议，--accept 按原稿行号接受建议。
--ad-word 可重复，添加 2–30 字的自定义广告词（整行或行首水印形态）；--allow-line 可重复，整行白名单（去首尾空白精确匹配）；--cleanup-rule 可重复，逐行自定义规则，格式“查找 => 替换”或“/正则/标志 => 替换”，正则支持 g/i/m/s/u/x，替换可留空，整行清空则删除该行。
--accept 须搭配 review 返回的 --fingerprint。--accept、--fingerprint 和 --out 仅适用于单文件。
export 可用 --replace 行号 文字 或 --join 行号 手动改行或接下一行，需 --fingerprint。
export 可用 --progress 显示阶段，--cancel-file 路径 在标记出现时停止，取消退出码 130。
多文件 export 可用 --state-file 路径保存批次状态，重启时加 --resume。
--out-dir 按原文件名加 -整理 后缀导出，须同时指定 --format。
AZW3/KFX 由随包 boko 0.6.0 转换，输出未加密文件；boko.exe 须与程序同目录，或通过 JINGSHUGE_BOKO 指定。
--json 输出结构化 JSON。
--preview N 仅用于 inspect，显示至多 N 个候选标题，默认 0，上限 2000。
--titles 仅用于 structure，显示默认隐藏的卷名和章节标题。
-- 后的参数均作为文件路径，可用于以连字符开头的文件名。
退出码 0 表示全部成功，1 表示文件或输出失败，2 表示参数错误。";

#[derive(Debug, Eq, PartialEq)]
enum Command {
    Help,
    Version,
    Inspect(InspectOptions),
    Structure(StructureOptions),
    Headings(HeadingOptions),
    Workflow(Box<commands::Options>),
}

#[derive(Debug, Eq, PartialEq)]
struct InspectOptions {
    json: bool,
    max_preview: usize,
    files: Vec<PathBuf>,
}

#[derive(Debug, Eq, PartialEq)]
struct StructureOptions {
    json: bool,
    titles: bool,
    files: Vec<PathBuf>,
}

#[derive(Debug, Eq, PartialEq)]
struct HeadingOptions {
    json: bool,
    files: Vec<PathBuf>,
}

#[derive(Serialize)]
struct InspectionBatch {
    schema_version: u32,
    stage: InspectionStage,
    results: Vec<FileReport<TxtInspection>>,
}

#[derive(Serialize)]
struct FileReport<T, E = TxtInspectionError> {
    path: String,
    #[serde(flatten)]
    outcome: FileOutcome<T, E>,
}

#[derive(Serialize)]
struct HeadingBatch {
    schema_version: u8,
    stage: &'static str,
    results: Vec<FileReport<Vec<HeadingSuggestion>>>,
}

#[derive(Serialize)]
#[serde(untagged)]
enum FileOutcome<T, E = TxtInspectionError> {
    Success { result: T },
    Failure { error: E },
}

fn main() -> ExitCode {
    let stdout = io::stdout();
    let stderr = io::stderr();
    ExitCode::from(run(
        env::args_os().skip(1),
        &mut stdout.lock(),
        &mut stderr.lock(),
    ))
}

fn parse_arguments(arguments: impl IntoIterator<Item = OsString>) -> Result<Command, &'static str> {
    let mut arguments = arguments.into_iter();
    let Some(command) = arguments.next() else {
        return Ok(Command::Help);
    };
    if command == "--help" || command == "-h" {
        return if arguments.next().is_none() {
            Ok(Command::Help)
        } else {
            Err("帮助参数必须单独使用。")
        };
    }
    if command == "--version" || command == "-V" {
        return if arguments.next().is_none() {
            Ok(Command::Version)
        } else {
            Err("版本参数必须单独使用。")
        };
    }
    if !matches!(
        command.to_str(),
        Some("inspect" | "structure" | "headings" | "review" | "export")
    ) {
        return Err("未知命令，请查看用法。");
    }
    let arguments: Vec<OsString> = arguments.collect();
    if arguments.len() == 1 && matches!(arguments[0].to_str(), Some("--help" | "-h")) {
        return Ok(Command::Help);
    }
    if command == "review" || command == "export" {
        commands::parse(command == "export", arguments.into_iter())
            .map(|options| Command::Workflow(Box::new(options)))
    } else {
        parse_files(&command, arguments.into_iter())
    }
}

fn parse_files(
    command: &OsStr,
    mut arguments: impl Iterator<Item = OsString>,
) -> Result<Command, &'static str> {
    let mut files = Vec::new();
    let mut json = false;
    let mut titles = false;
    let mut preview = None;
    let mut paths_only = false;
    while let Some(argument) = arguments.next() {
        if argument == OsStr::new("") {
            return Err("文件路径不能为空。");
        } else if paths_only {
            files.push(PathBuf::from(argument));
        } else if argument == "--" {
            paths_only = true;
        } else if argument == "--json" {
            if json {
                return Err("--json 不能重复指定。");
            }
            json = true;
        } else if command == "structure" && argument == "--titles" {
            if titles {
                return Err("--titles 不能重复指定。");
            }
            titles = true;
        } else if command == "inspect" && argument == "--preview" {
            if preview.is_some() {
                return Err("--preview 不能重复指定。");
            }
            let value = arguments.next().ok_or("--preview 后需要预览数量。")?;
            let value = value.to_str().ok_or("预览数量必须是 0 到 2000 的整数。")?;
            if value.is_empty() || !value.bytes().all(|byte| byte.is_ascii_digit()) {
                return Err("预览数量必须是 0 到 2000 的整数。");
            }
            let limit = value
                .parse()
                .map_err(|_| "预览数量必须是 0 到 2000 的整数。")?;
            if limit > MAX_PREVIEW {
                return Err("预览数量不能超过 2000。");
            }
            preview = Some(limit);
        } else if argument.to_string_lossy().starts_with('-') {
            return Err("未知选项，以连字符开头的文件名请放在 -- 后。");
        } else {
            files.push(PathBuf::from(argument));
        }
    }
    if files.is_empty() {
        return Err(if command == "structure" {
            "structure 至少需要一个 TXT 文件。"
        } else if command == "headings" {
            "headings 至少需要一个 TXT 文件。"
        } else {
            "inspect 至少需要一个 TXT 文件。"
        });
    }
    if command == "structure" {
        Ok(Command::Structure(StructureOptions {
            json,
            titles,
            files,
        }))
    } else if command == "headings" {
        Ok(Command::Headings(HeadingOptions { json, files }))
    } else {
        Ok(Command::Inspect(InspectOptions {
            json,
            max_preview: preview.unwrap_or(0),
            files,
        }))
    }
}

fn usage() -> std::borrow::Cow<'static, str> {
    if std::env::current_exe()
        .ok()
        .as_deref()
        .and_then(std::path::Path::file_stem)
        == Some(std::ffi::OsStr::new("jingshuge-cli"))
    {
        USAGE.replace("  jingshuge ", "  jingshuge-cli ").into()
    } else {
        USAGE.into()
    }
}

fn run(
    arguments: impl IntoIterator<Item = OsString>,
    stdout: &mut impl Write,
    stderr: &mut impl Write,
) -> u8 {
    let command = match parse_arguments(arguments) {
        Ok(command) => command,
        Err(message) => {
            return if writeln!(stderr, "参数错误。{message}\n{}", usage())
                .and_then(|()| stderr.flush())
                .is_ok()
            {
                2
            } else {
                1
            };
        }
    };
    let result = execute(&command, stdout).and_then(|exit_code| stdout.flush().map(|()| exit_code));
    match result {
        Ok(exit_code) => exit_code,
        Err(error) => {
            let message = if matches!(
                error.kind(),
                io::ErrorKind::BrokenPipe | io::ErrorKind::WriteZero
            ) {
                "输出写入失败。".to_owned()
            } else {
                error.to_string()
            };
            let _ = writeln!(stderr, "{message}");
            1
        }
    }
}

fn execute(command: &Command, stdout: &mut impl Write) -> io::Result<u8> {
    match command {
        Command::Help => {
            writeln!(stdout, "{}", usage())?;
            Ok(0)
        }
        Command::Version => {
            writeln!(
                stdout,
                "净书阁 CLI {}\nRust 引擎 {}（API v{ENGINE_API_VERSION}）",
                env!("CARGO_PKG_VERSION"),
                engine_version(),
            )?;
            Ok(0)
        }
        Command::Inspect(options) => inspect_files(options, stdout),
        Command::Structure(options) => structure_files(options, stdout),
        Command::Headings(options) => heading_files(options, stdout),
        Command::Workflow(options) => commands::execute(options, stdout),
    }
}

fn inspect_files(options: &InspectOptions, stdout: &mut impl Write) -> io::Result<u8> {
    let mut failed = false;
    let results = options
        .files
        .iter()
        .map(|path| {
            let outcome = match inspect_txt(path, Some(options.max_preview)) {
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
        serde_json::to_writer_pretty(&mut *stdout, &batch)?;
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

fn structure_file(path: &Path, titles: bool) -> FileReport<TxtStructure> {
    let outcome = match structure_txt(path) {
        Ok(mut result) => {
            // Redact before either output path sees the outline. Empty strings
            // are skipped by the engine's name/title serialization attributes.
            if !titles {
                for volume in &mut result.book.volumes {
                    volume.name.clear();
                    for chapter in &mut volume.chapters {
                        chapter.title.clear();
                    }
                }
            }
            FileOutcome::Success { result }
        }
        Err(error) => FileOutcome::Failure { error },
    };
    FileReport {
        path: path.to_string_lossy().into_owned(),
        outcome,
    }
}

fn structure_files(options: &StructureOptions, stdout: &mut impl Write) -> io::Result<u8> {
    // A batch may include thousands of chapters per book. Keep only the
    // current outline in memory and serialize each dynamic value with serde.
    let mut out = io::BufWriter::new(stdout);
    if options.json {
        out.write_all(br#"{"schema_version":1,"stage":"book_structure","results":["#)?;
    } else {
        writeln!(out, "TXT 只读分章和分卷，原文件保持不变。")?;
        if !options.titles {
            writeln!(out, "卷名和章节标题已隐藏，可使用 --titles 显示。")?;
        }
    }
    let mut failed = false;
    for (index, path) in options.files.iter().enumerate() {
        let report = structure_file(path, options.titles);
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
                FileOutcome::Success { result } => {
                    write_structure(result, options.titles, &mut out)?;
                }
            }
        }
    }
    if options.json {
        out.write_all(b"]}\n")?;
    }
    out.flush()?;
    Ok(u8::from(failed))
}

fn heading_files(options: &HeadingOptions, stdout: &mut impl Write) -> io::Result<u8> {
    let mut results = Vec::with_capacity(options.files.len());
    let mut failed = false;
    for path in &options.files {
        let outcome = match review_txt(path) {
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
        serde_json::to_writer_pretty(&mut *stdout, &batch)?;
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

fn write_human_error(error: &TxtInspectionError, stdout: &mut impl Write) -> io::Result<()> {
    match error {
        TxtInspectionError::UnsupportedExtension => writeln!(stdout, "失败　仅支持 .txt 文件。"),
        TxtInspectionError::NotARegularFile => writeln!(stdout, "失败　路径必须指向普通文件。"),
        TxtInspectionError::TooManyLines { limit_lines } => writeln!(
            stdout,
            "失败　整本分章的索引上限为 {limit_lines} 行，可使用 inspect 查看行级候选。"
        ),
        TxtInspectionError::FileTooLarge {
            limit_bytes,
            observed_bytes,
        } => writeln!(
            stdout,
            "失败　文件为 {observed_bytes} 字节，超过当前诊断的资源保护限额 {limit_bytes} 字节。"
        ),
        TxtInspectionError::ReadFailed { operation, kind } => {
            let operation = match operation {
                ReadOperation::Open => "打开文件",
                ReadOperation::Metadata => "读取文件信息",
                ReadOperation::Read => "读取文件内容",
            };
            let kind = match kind {
                IoFailureKind::NotFound => "文件不存在",
                IoFailureKind::PermissionDenied => "没有访问权限",
                IoFailureKind::InvalidInput => "路径或输入无效",
                IoFailureKind::Interrupted => "读取被中断",
                IoFailureKind::UnexpectedEof => "文件意外结束",
                IoFailureKind::OutOfMemory => "内存不足",
                IoFailureKind::Other => "系统读取错误",
            };
            writeln!(stdout, "失败　{operation}时发生错误，{kind}。")
        }
        TxtInspectionError::DecodeFailed { encoding } => writeln!(
            stdout,
            "失败　无法按 {} 完整解码，请检查文件编码。",
            encoding_label(*encoding)
        ),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(arguments: &[&str]) -> Result<Command, &'static str> {
        parse_arguments(arguments.iter().map(OsString::from))
    }

    fn options(arguments: &[&str]) -> InspectOptions {
        match parse(arguments).expect("valid inspection arguments") {
            Command::Inspect(options) => options,
            _ => panic!("expected inspect command"),
        }
    }

    #[test]
    fn empty_help_and_version_commands_are_supported() {
        assert_eq!(parse(&[]), Ok(Command::Help));
        for argument in ["--help", "-h"] {
            assert_eq!(parse(&[argument]), Ok(Command::Help));
            for name in ["inspect", "structure", "review", "export"] {
                assert_eq!(parse(&[name, argument]), Ok(Command::Help));
            }
        }
        for argument in ["--version", "-V"] {
            assert_eq!(parse(&[argument]), Ok(Command::Version));
        }
    }

    #[test]
    fn defaults_hide_titles_and_preserve_chinese_space_paths() {
        let parsed = options(&["inspect", "中文 书稿.txt", "另一本.txt"]);
        assert!(!parsed.json);
        assert_eq!(parsed.max_preview, 0);
        assert_eq!(
            parsed.files,
            [PathBuf::from("中文 书稿.txt"), PathBuf::from("另一本.txt")]
        );
    }

    #[test]
    fn options_may_be_interleaved_with_files() {
        for limit in ["0", "2000"] {
            let parsed = options(&[
                "inspect",
                "one.txt",
                "--json",
                "two.txt",
                "--preview",
                limit,
            ]);
            assert!(parsed.json);
            assert_eq!(parsed.max_preview.to_string(), limit);
            assert_eq!(parsed.files.len(), 2);
        }
    }

    #[test]
    fn separator_preserves_all_following_file_arguments() {
        let parsed = options(&["inspect", "--", "-中文.txt", "--json", "--preview"]);
        assert!(!parsed.json);
        assert_eq!(
            parsed.files,
            [
                PathBuf::from("-中文.txt"),
                PathBuf::from("--json"),
                PathBuf::from("--preview")
            ]
        );
    }

    #[test]
    fn structure_options_are_not_reinterpreted_after_separator() {
        assert_eq!(
            parse(&[
                "structure",
                "一本.txt",
                "--json",
                "--",
                "--titles",
                "-二.txt"
            ]),
            Ok(Command::Structure(StructureOptions {
                json: true,
                titles: false,
                files: vec!["一本.txt".into(), "--titles".into(), "-二.txt".into()],
            }))
        );
    }

    #[test]
    fn invalid_arguments_are_rejected_before_file_access() {
        let cases: &[&[&str]] = &[
            &["unknown"],
            &["--help", "extra"],
            &["--version", "extra"],
            &["inspect"],
            &["inspect", "--"],
            &["inspect", "--json"],
            &["inspect", "--unknown", "book.txt"],
            &["inspect", "--preview"],
            &["inspect", "--preview", "-1", "book.txt"],
            &["inspect", "--preview", "+1", "book.txt"],
            &["inspect", "--preview", "1.5", "book.txt"],
            &["inspect", "--preview", "text", "book.txt"],
            &["inspect", "--preview", "2001", "book.txt"],
            &[
                "inspect",
                "--preview",
                "99999999999999999999999999999999",
                "book.txt",
            ],
            &["inspect", "--preview", "", "book.txt"],
            &["inspect", "--preview", "--", "book.txt"],
            &["inspect", "--preview", "1", "--preview", "2", "book.txt"],
            &["inspect", "--json", "--json", "book.txt"],
            &["inspect", "book.txt", "--help"],
            &["inspect", ""],
            &["inspect", "--", ""],
        ];
        for arguments in cases {
            assert!(
                parse(arguments).is_err(),
                "unexpectedly accepted {arguments:?}"
            );
        }
    }

    #[test]
    fn parameter_errors_use_stderr_and_exit_two() {
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        assert_eq!(
            run([OsString::from("unknown")], &mut stdout, &mut stderr),
            2
        );
        assert_eq!(stdout.as_slice(), b"");
        assert!(
            String::from_utf8(stderr)
                .expect("UTF-8 message")
                .contains("参数错误")
        );
    }

    struct FailingWriter;

    impl Write for FailingWriter {
        fn write(&mut self, _: &[u8]) -> io::Result<usize> {
            Err(io::Error::new(io::ErrorKind::BrokenPipe, "test writer"))
        }

        fn flush(&mut self) -> io::Result<()> {
            Err(io::Error::new(io::ErrorKind::BrokenPipe, "test writer"))
        }
    }

    struct FlushFailingWriter;

    impl Write for FlushFailingWriter {
        fn write(&mut self, buffer: &[u8]) -> io::Result<usize> {
            Ok(buffer.len())
        }

        fn flush(&mut self) -> io::Result<()> {
            Err(io::Error::new(io::ErrorKind::BrokenPipe, "test flush"))
        }
    }

    #[test]
    fn output_errors_return_one_without_panicking() {
        assert_eq!(
            run(
                [OsString::from("--help")],
                &mut FailingWriter,
                &mut Vec::new()
            ),
            1
        );
        assert_eq!(
            run(
                [OsString::from("unknown")],
                &mut Vec::new(),
                &mut FailingWriter
            ),
            1
        );
    }

    #[test]
    fn buffered_output_errors_reach_the_caller() {
        for args in [
            vec!["structure", "不支持.epub"],
            vec!["structure", "--json", "不支持.epub"],
            vec!["review", "--json", "不支持.xxx"],
            vec!["export", "--out", "输出.txt", "不支持.xxx"],
        ] {
            let mut stderr = Vec::new();
            assert_eq!(
                run(
                    args.into_iter().map(OsString::from),
                    &mut FailingWriter,
                    &mut stderr
                ),
                1
            );
            assert!(String::from_utf8(stderr).unwrap().contains("输出写入失败"));
        }
    }

    #[test]
    fn output_flush_errors_return_one_for_help_version_and_parameter_errors() {
        for argument in ["--help", "--version"] {
            assert_eq!(
                run(
                    [OsString::from(argument)],
                    &mut FlushFailingWriter,
                    &mut Vec::new()
                ),
                1
            );
        }
        assert_eq!(
            run(
                [OsString::from("unknown")],
                &mut Vec::new(),
                &mut FlushFailingWriter
            ),
            1
        );
    }

    #[cfg(windows)]
    #[test]
    fn non_unicode_os_arguments_are_preserved_or_rejected_without_panicking() {
        use std::os::windows::ffi::OsStringExt;

        let path = OsString::from_wide(&[0xd800, 0x002e, 0x0074, 0x0078, 0x0074]);
        let parsed = parse_arguments([OsString::from("inspect"), path.clone()]).expect("OS path");
        assert_eq!(
            parsed,
            Command::Inspect(InspectOptions {
                json: false,
                max_preview: 0,
                files: vec![PathBuf::from(path.clone())]
            })
        );
        assert!(parse_arguments([path.clone()]).is_err());
        assert!(
            parse_arguments([OsString::from("inspect"), OsString::from("--preview"), path])
                .is_err()
        );
    }
}
