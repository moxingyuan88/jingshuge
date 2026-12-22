// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

use std::env;
use std::ffi::{OsStr, OsString};
use std::io::{self, Write};
use std::path::PathBuf;
use std::process::ExitCode;

use jingshuge_engine::txt_inspection::MAX_PREVIEW;
use jingshuge_engine::{ENGINE_API_VERSION, engine_version};

mod ai_setup;
mod commands;
mod reports;
mod verify;

const USAGE: &str = "净书阁命令行工具
用法
  jingshuge --help
  jingshuge --version
  jingshuge capabilities [--json]
  jingshuge ai-setup [--remove]
  jingshuge inspect [--json] [--preview N] [--] <file>...
  jingshuge structure [--json] [--titles] [--] <file>...
  jingshuge headings [--json] [--] <file>...
  jingshuge verify [--json] [--] <file>...
  jingshuge audit [--json] [--] <file>...
  jingshuge review [--json] [--text] [--protect 关键词]... [--ad-word 词组]... [--allow-line 整行]... [--cleanup-rule 规则]... [--rules-file 文件] [--watermarks] [--] <file>...
  jingshuge export [--json] [--apply-all | --accept 1,3] [--protect 关键词]... [--ad-word 词组]... [--allow-line 整行]... [--cleanup-rule 规则]... [--rules-file 文件] [--watermarks]
[--fingerprint 哈希] [--title 书名] [--plan 计划.json] (--out 输出文件 | --out-dir 已有目录 --format txt|epub|azw3|kfx) [--] <file>...
inspect 检查 TXT 编码与行级章节候选，宽松候选包含严格候选。
capabilities 输出能力清单，供 AI 助手快速了解命令、格式、示例与退出码。
ai-setup 仅用于 Windows：把命令行程序所在目录加入当前用户 PATH 并注册 App Paths；--remove 撤回这些设置。
structure 按整本上下文对 TXT 分章和分卷。
headings 只读列出两类非标准章首复核候选；不改变默认分章和分卷。
verify 检查 EPUB 的 ZIP、mimetype、OPF、导航、正文 XHTML、封面、目录章号连续性和常见残留提示；章号缺口与重复只作提示，不影响通过与否。
audit 是 verify 的同义命令。
review 复核 TXT、EPUB 或 DOCX 清理建议，默认隐藏正文，--text 显示建议涉及的原文和替换内容。
export 将上述书稿另存为 TXT、EPUB、AZW3 或 KFX，默认不清理，不覆盖已有文件。--title 指定电子书书名。
--protect 可重复，保护含指定关键词的整行。--apply-all 接受全部建议，--accept 按原稿行号接受建议。
--ad-word 可重复，添加 2–30 字的自定义广告词（整行或行首水印形态）；--allow-line 可重复，整行白名单（去首尾空白精确匹配）；--cleanup-rule 可重复，逐行自定义规则，格式“查找 => 替换”或“/正则/标志 => 替换”，正则支持 g/i/m/s/u/x，替换可留空，整行清空则删除该行；--rules-file 从 UTF-8 文件读取规则：逐行文本按 --cleanup-rule 解析，空行和 # 注释会跳过；以 { 开头则按 JSON 规则包解析，可选字段 cleanup、allowLines、adWords、exclude（exclude 为行级排除正则，命中整行不作章首、卷首），version 须为 1，全部只追加不覆盖内置规则。
--accept 须搭配 review 返回的 --fingerprint。--accept、--fingerprint 和 --out 仅适用于单文件。
export 可用 --replace 行号 文字、--join 行号 或 --rename-heading 行号 新标题，需 --fingerprint；标题修订只作用于已识别的卷章标题。
export 可用 --progress 显示阶段，--cancel-file 路径 在标记出现时停止，取消退出码 130。
多文件 export 可用 --state-file 路径保存批次状态，重启时加 --resume。
--out-dir 按原文件名加 -整理 后缀导出，须同时指定 --format。
--plan 计划.json 的 layout.reader_profile 可选 generic|wechat|duokan|readest：套用该阅读器的段落、合段与目录页建议，并把推荐 CSS 追加在自定义 CSS 之前。
AZW3/KFX 由引擎内置的 boko 0.6.0 转换，输出未加密文件，无需外部程序。
--json 输出结构化 JSON。
安装包内含 txt2epub.cmd 别名，参数与命令行程序相同。
--preview N 仅用于 inspect，显示至多 N 个候选标题，默认 0，上限 2000。
--titles 仅用于 structure，显示默认隐藏的卷名和章节标题。
-- 后的参数均作为文件路径，可用于以连字符开头的文件名。
退出码 0 表示全部成功，1 表示文件或输出失败，2 表示参数错误。";

#[derive(Debug, Eq, PartialEq)]
enum Command {
    Help,
    Version,
    Capabilities { json: bool },
    AiSetup { remove: bool },
    Inspect(InspectOptions),
    Structure(StructureOptions),
    Headings(HeadingOptions),
    Verify(VerifyOptions),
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

#[derive(Debug, Eq, PartialEq)]
struct VerifyOptions {
    json: bool,
    files: Vec<PathBuf>,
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
    if command == "capabilities" || command == "--capabilities" {
        let mut json = false;
        for argument in arguments {
            if argument == "--json" && !json {
                json = true;
            } else {
                return Err("capabilities 仅支持可选的 --json。");
            }
        }
        return Ok(Command::Capabilities { json });
    }
    if command == "ai-setup" {
        let mut remove = false;
        for argument in arguments {
            if argument == "--remove" && !remove {
                remove = true;
            } else {
                return Err("ai-setup 仅支持可选的 --remove。");
            }
        }
        return Ok(Command::AiSetup { remove });
    }
    if !matches!(
        command.to_str(),
        Some("inspect" | "structure" | "headings" | "verify" | "audit" | "review" | "export")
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
        } else if command == "verify" || command == "audit" {
            "verify/audit 至少需要一个 EPUB 文件。"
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
    } else if command == "verify" || command == "audit" {
        Ok(Command::Verify(VerifyOptions { json, files }))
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

/// Machine-readable tool card. AI assistants that found the binary consume
/// this instead of guessing flags from the long help text.
fn capabilities_json() -> String {
    serde_json::json!({
        "tool": "净书阁",
        "binary": "jingshuge-cli.exe",
        "aliases": ["jingshuge-cli", "txt2epub"],
        "version": env!("CARGO_PKG_VERSION"),
        "summary": "本机书稿整理与格式转换：TXT、EPUB、DOCX 转为 EPUB 3、AZW3、KFX 或 UTF-8 TXT。",
        "input_formats": ["txt", "epub", "docx"],
        "output_formats": ["epub", "azw3", "kfx", "txt"],
        "json_flag": "--json",
        "exit_codes": {
            "0": "全部成功",
            "1": "文件或输出失败",
            "2": "参数错误",
            "130": "用户取消"
        },
        "reader_profiles": ["generic", "wechat", "duokan", "readest"],
        "commands": [
            {
                "name": "inspect",
                "usage": "jingshuge inspect --json \"书稿.txt\"",
                "purpose": "检查编码、行数与章节候选"
            },
            {
                "name": "review",
                "usage": "jingshuge review --json --text \"书稿.txt\"",
                "purpose": "生成正文清理建议与文本指纹"
            },
            {
                "name": "export",
                "usage": "jingshuge export --json --apply-all --out-dir out --format epub \"书稿.txt\"",
                "purpose": "清理并转换为 EPUB、AZW3、KFX 或 TXT"
            },
            {
                "name": "export_plan",
                "usage": "jingshuge export --json --plan plan.json --out \"成品.epub\" \"书稿.txt\"",
                "purpose": "按计划设置书目、封面、字体与排版；layout.reader_profile 可选 generic|wechat|duokan|readest"
            },
            {
                "name": "verify",
                "usage": "jingshuge verify --json \"成品.epub\"",
                "purpose": "检查 EPUB 结构、导航与封面"
            }
        ],
        "notes": [
            "导出默认不覆盖已有文件。",
            "路径可包含中文，PowerShell 中请加引号。",
            "完整文字说明见 docs/CLI.md。"
        ],
        "help": "jingshuge --help"
    })
    .to_string()
}

fn capabilities_text() -> String {
    format!(
        "净书阁 CLI {} · 能力清单\n\
         输入：TXT、EPUB、DOCX\n\
         输出：EPUB 3、AZW3、KFX、UTF-8 TXT\n\
         常用命令\n\
         \x20 jingshuge export --json --apply-all --out-dir out --format epub \"书稿.txt\"\n\
         \x20 jingshuge export --json --plan plan.json --out \"成品.epub\" \"书稿.txt\"\n\
         \x20 jingshuge review --json --text \"书稿.txt\"\n\
         阅读器预设：generic、wechat、duokan、readest（计划中的 layout.reader_profile）\n\
         退出码：0 成功，1 文件或输出失败，2 参数错误，130 取消\n\
         完整用法：jingshuge --help\n\
         机器可读：jingshuge capabilities --json",
        env!("CARGO_PKG_VERSION")
    )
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
        Command::Capabilities { json } => {
            if *json {
                writeln!(stdout, "{}", capabilities_json())?;
            } else {
                writeln!(stdout, "{}", capabilities_text())?;
            }
            Ok(0)
        }
        Command::AiSetup { remove } => ai_setup::run(*remove, stdout),
        Command::Inspect(options) => reports::inspect_files(options, stdout),
        Command::Structure(options) => reports::structure_files(options, stdout),
        Command::Headings(options) => reports::heading_files(options, stdout),
        Command::Verify(options) => verify::verify_files(options, stdout),
        Command::Workflow(options) => commands::execute(options, stdout),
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
    fn capabilities_accepts_only_an_optional_json_flag() {
        for arguments in [&["capabilities"][..], &["--capabilities"][..]] {
            assert_eq!(parse(arguments), Ok(Command::Capabilities { json: false }));
        }
        for arguments in [
            &["capabilities", "--json"][..],
            &["--capabilities", "--json"][..],
        ] {
            assert_eq!(
                parse(arguments).unwrap(),
                Command::Capabilities { json: true }
            );
        }
        for arguments in [
            &["capabilities", "book.txt"][..],
            &["capabilities", "--json", "--json"][..],
            &["capabilities", "--help"][..],
        ] {
            assert!(parse(arguments).is_err());
        }
    }

    #[test]
    fn ai_setup_accepts_only_an_optional_remove_flag() {
        assert_eq!(parse(&["ai-setup"]), Ok(Command::AiSetup { remove: false }));
        assert_eq!(
            parse(&["ai-setup", "--remove"]),
            Ok(Command::AiSetup { remove: true })
        );
        for arguments in [
            &["ai-setup", "book.txt"][..],
            &["ai-setup", "--json"][..],
            &["ai-setup", "--remove", "--remove"][..],
            &["--ai-setup"][..],
        ] {
            assert!(parse(arguments).is_err());
        }
    }

    #[test]
    fn capabilities_json_lists_formats_and_reader_profiles() {
        let mut stdout = Vec::new();
        let mut stderr = Vec::new();
        let code = run(
            [OsString::from("capabilities"), OsString::from("--json")],
            &mut stdout,
            &mut stderr,
        );
        assert_eq!(code, 0);
        assert_eq!(stderr, Vec::<u8>::new());
        let value: serde_json::Value =
            serde_json::from_slice(&stdout).expect("valid capabilities JSON");
        assert_eq!(
            value["aliases"],
            serde_json::json!(["jingshuge-cli", "txt2epub"])
        );
        assert_eq!(
            value["output_formats"],
            serde_json::json!(["epub", "azw3", "kfx", "txt"])
        );
        assert_eq!(
            value["reader_profiles"],
            serde_json::json!(["generic", "wechat", "duokan", "readest"])
        );
        assert!(
            value["commands"]
                .as_array()
                .is_some_and(|rows| rows.len() >= 4)
        );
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
