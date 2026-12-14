use std::env;
use std::ffi::{OsStr, OsString};
use std::io::{self, Write};
use std::path::PathBuf;
use std::process::ExitCode;

use jingshuge_engine::txt_inspection::{
    InspectionStage, IoFailureKind, MAX_PREVIEW, PreviewMode, ReadOperation,
    TXT_INSPECTION_SCHEMA_VERSION, TxtEncoding, TxtInspection, TxtInspectionError, inspect_txt,
};
use jingshuge_engine::{ENGINE_API_VERSION, engine_version};
use serde::Serialize;

const USAGE: &str = "净书阁命令行工具\n\
用法\n  jingshuge --help\n  jingshuge --version\n  jingshuge inspect [--json] [--preview N] [--] <file>...\n\
inspect 只读检查 TXT 编码与章节候选，不修改原文件。\n\
--json 输出结构化 JSON。\n\
--preview N 显示至多 N 个候选标题，默认 0，上限 2000。\n\
-- 后的参数均作为文件路径，可用于以连字符开头的文件名。\n\
宽松候选包含严格候选，当前结果仅供诊断，最终分章与书稿导出尚未开放。\n\
退出码 0 表示全部成功，1 表示文件或输出失败，2 表示参数错误。";

#[derive(Debug, Eq, PartialEq)]
enum Command {
    Help,
    Version,
    Inspect(InspectOptions),
}

#[derive(Debug, Eq, PartialEq)]
struct InspectOptions {
    json: bool,
    max_preview: usize,
    files: Vec<PathBuf>,
}

#[derive(Serialize)]
struct InspectionBatch {
    schema_version: u32,
    stage: InspectionStage,
    results: Vec<FileInspection>,
}

#[derive(Serialize)]
struct FileInspection {
    path: String,
    #[serde(flatten)]
    outcome: FileOutcome,
}

#[derive(Serialize)]
#[serde(untagged)]
enum FileOutcome {
    Success { result: TxtInspection },
    Failure { error: TxtInspectionError },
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
    if command != "inspect" {
        return Err("未知命令，请查看用法。");
    }
    let arguments: Vec<OsString> = arguments.collect();
    if arguments.len() == 1 && matches!(arguments[0].to_str(), Some("--help" | "-h")) {
        return Ok(Command::Help);
    }
    parse_inspect(arguments.into_iter()).map(Command::Inspect)
}

fn parse_inspect(
    mut arguments: impl Iterator<Item = OsString>,
) -> Result<InspectOptions, &'static str> {
    let mut options = InspectOptions {
        json: false,
        max_preview: 0,
        files: Vec::new(),
    };
    let mut preview_seen = false;
    let mut paths_only = false;
    while let Some(argument) = arguments.next() {
        if argument == OsStr::new("") {
            return Err("文件路径不能为空。");
        } else if paths_only {
            options.files.push(PathBuf::from(argument));
        } else if argument == "--" {
            paths_only = true;
        } else if argument == "--json" {
            if options.json {
                return Err("--json 不能重复指定。");
            }
            options.json = true;
        } else if argument == "--preview" {
            if preview_seen {
                return Err("--preview 不能重复指定。");
            }
            preview_seen = true;
            let value = arguments.next().ok_or("--preview 后需要预览数量。")?;
            let value = value.to_str().ok_or("预览数量必须是 0 到 2000 的整数。")?;
            if value.is_empty() || !value.bytes().all(|byte| byte.is_ascii_digit()) {
                return Err("预览数量必须是 0 到 2000 的整数。");
            }
            options.max_preview = value
                .parse()
                .map_err(|_| "预览数量必须是 0 到 2000 的整数。")?;
            if options.max_preview > MAX_PREVIEW {
                return Err("预览数量不能超过 2000。");
            }
        } else if argument.to_string_lossy().starts_with('-') {
            return Err("未知选项，以连字符开头的文件名请放在 -- 后。");
        } else {
            options.files.push(PathBuf::from(argument));
        }
    }
    if options.files.is_empty() {
        return Err("inspect 至少需要一个 TXT 文件。");
    }
    Ok(options)
}

fn run(
    arguments: impl IntoIterator<Item = OsString>,
    stdout: &mut impl Write,
    stderr: &mut impl Write,
) -> u8 {
    let command = match parse_arguments(arguments) {
        Ok(command) => command,
        Err(message) => {
            return if writeln!(stderr, "参数错误。{message}\n{USAGE}")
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
    if let Ok(exit_code) = result {
        exit_code
    } else {
        let _ = writeln!(stderr, "输出写入失败。");
        1
    }
}

fn execute(command: &Command, stdout: &mut impl Write) -> io::Result<u8> {
    match command {
        Command::Help => {
            writeln!(stdout, "{USAGE}")?;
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
            FileInspection {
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
    writeln!(stdout, "TXT 只读候选诊断，最终分章与书稿导出尚未开放。")?;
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
            assert_eq!(parse(&["inspect", argument]), Ok(Command::Help));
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
