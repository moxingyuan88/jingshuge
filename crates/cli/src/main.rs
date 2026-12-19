// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

use std::env;
use std::ffi::{OsStr, OsString};
use std::fs::File;
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::Instant;

use jingshuge_engine::heading_review::{HeadingKind, HeadingSuggestion, review_txt};
use jingshuge_engine::structure::{TxtStructure, structure_txt};
use jingshuge_engine::txt_inspection::{
    InspectionStage, IoFailureKind, MAX_PREVIEW, PreviewMode, ReadOperation,
    TXT_INSPECTION_SCHEMA_VERSION, TxtEncoding, TxtInspection, TxtInspectionError, inspect_txt,
};
use jingshuge_engine::{ENGINE_API_VERSION, engine_version, volume_number};
use roxmltree::Document;
use serde::Serialize;
use zip::{CompressionMethod, ZipArchive};

mod commands;

const USAGE: &str = "净书阁命令行工具
用法
  jingshuge --help
  jingshuge --version
  jingshuge inspect [--json] [--preview N] [--] <file>...
  jingshuge structure [--json] [--titles] [--] <file>...
  jingshuge headings [--json] [--] <file>...
  jingshuge verify [--json] [--] <file>...
  jingshuge audit [--json] [--] <file>...
  jingshuge review [--json] [--text] [--protect 关键词]... [--ad-word 词组]... [--allow-line 整行]... [--cleanup-rule 规则]... [--rules-file 文件] [--watermarks] [--] <file>...
  jingshuge export [--json] [--apply-all | --accept 1,3] [--protect 关键词]... [--ad-word 词组]... [--allow-line 整行]... [--cleanup-rule 规则]... [--rules-file 文件] [--watermarks]
[--fingerprint 哈希] [--title 书名] [--plan 计划.json] (--out 输出文件 | --out-dir 已有目录 --format txt|epub|azw3|kfx) [--] <file>...
inspect 检查 TXT 编码与行级章节候选，宽松候选包含严格候选。
structure 按整本上下文对 TXT 分章和分卷。
headings 只读列出两类非标准章首复核候选；不改变默认分章和分卷。
verify 检查 EPUB 的 ZIP、mimetype、OPF、导航、正文 XHTML、封面和常见残留提示。
audit 是 verify 的同义命令。
review 复核 TXT、EPUB 或 DOCX 清理建议，默认隐藏正文，--text 显示建议涉及的原文和替换内容。
export 将上述书稿另存为 TXT、EPUB、AZW3 或 KFX，默认不清理，不覆盖已有文件。--title 指定电子书书名。
--protect 可重复，保护含指定关键词的整行。--apply-all 接受全部建议，--accept 按原稿行号接受建议。
--ad-word 可重复，添加 2–30 字的自定义广告词（整行或行首水印形态）；--allow-line 可重复，整行白名单（去首尾空白精确匹配）；--cleanup-rule 可重复，逐行自定义规则，格式“查找 => 替换”或“/正则/标志 => 替换”，正则支持 g/i/m/s/u/x，替换可留空，整行清空则删除该行；--rules-file 从 UTF-8 文件逐行读取同样的规则，空行和 # 开头的注释会跳过。
--accept 须搭配 review 返回的 --fingerprint。--accept、--fingerprint 和 --out 仅适用于单文件。
export 可用 --replace 行号 文字、--join 行号 或 --rename-heading 行号 新标题，需 --fingerprint；标题修订只作用于已识别的卷章标题。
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

#[derive(Debug, Serialize)]
struct VerifyReport {
    checks: std::collections::BTreeMap<&'static str, &'static str>,
    path: String,
    format: &'static str,
    valid: bool,
    chapters: usize,
    volumes: usize,
    leftovers: usize,
    elapsed_ms: u128,
    warnings: Vec<String>,
    errors: Vec<String>,
}

#[derive(Debug, Serialize)]
struct VerifyBatch {
    schema_version: u8,
    stage: &'static str,
    results: Vec<VerifyReport>,
}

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
    heading_line: usize,
}

#[derive(Clone, Debug, Serialize)]
struct NumberingJump {
    previous: u32,
    current: u32,
    volume_index: usize,
    chapter_index: usize,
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
        Command::Verify(options) => verify_files(options, stdout),
        Command::Workflow(options) => commands::execute(options, stdout),
    }
}

fn verify_files(options: &VerifyOptions, stdout: &mut impl Write) -> io::Result<u8> {
    let reports: Vec<_> = options.files.iter().map(|path| verify_file(path)).collect();
    let failed = reports.iter().any(|report| !report.valid);
    if options.json {
        serde_json::to_writer_pretty(
            &mut *stdout,
            &VerifyBatch {
                schema_version: 1,
                stage: "book_verify",
                results: reports,
            },
        )?;
        writeln!(stdout)?;
    } else {
        writeln!(stdout, "EPUB 只读质量检查，原文件保持不变。")?;
        for report in &reports {
            writeln!(stdout, "\n文件　{}", report.path)?;
            writeln!(
                stdout,
                "结果　{}",
                if report.valid { "通过" } else { "失败" }
            )?;
            writeln!(
                stdout,
                "结构　{} 卷，{} 章，残留提示 {} 条",
                report.volumes, report.chapters, report.leftovers
            )?;
            for (check, status) in &report.checks {
                writeln!(stdout, "  {check}　{status}")?;
            }
            for warning in &report.warnings {
                writeln!(stdout, "警告　{warning}")?;
            }
            for error in &report.errors {
                writeln!(stdout, "错误　{error}")?;
            }
        }
    }
    Ok(u8::from(failed))
}

#[allow(clippy::too_many_lines)]
fn verify_file(path: &Path) -> VerifyReport {
    let mut report = VerifyReport {
        checks: [
            "输入",
            "压缩包",
            "mimetype",
            "容器",
            "包文档",
            "资源清单",
            "导航",
            "NCX",
            "书目",
            "阅读顺序",
            "正文",
            "封面",
            "残留",
        ]
        .into_iter()
        .map(|name| (name, "未检查"))
        .collect(),
        path: path.to_string_lossy().into_owned(),
        format: "epub",
        valid: true,
        chapters: 0,
        volumes: 0,
        leftovers: 0,
        elapsed_ms: 0,
        warnings: Vec::new(),
        errors: Vec::new(),
    };
    let fail = |report: &mut VerifyReport, check: &'static str, message: &str| {
        report.checks.insert(check, "失败");
        report.valid = false;
        report.errors.push(message.to_owned());
    };
    let started = Instant::now();
    let finish = |report: &mut VerifyReport| {
        report.elapsed_ms = started.elapsed().as_millis();
    };
    report.checks.insert("输入", "通过");
    if !path
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("epub"))
    {
        fail(&mut report, "输入", "verify 目前只接受 EPUB 文件。");
        finish(&mut report);
        return report;
    }
    let Ok(file) = File::open(path) else {
        fail(&mut report, "输入", "文件不可读取。");
        finish(&mut report);
        return report;
    };
    report.checks.insert("压缩包", "通过");
    let Ok(mut zip) = ZipArchive::new(file) else {
        fail(&mut report, "压缩包", "文件不是有效的 ZIP/EPUB。");
        finish(&mut report);
        return report;
    };
    if zip.len() > 20_000
        || zip.has_duplicate_names()
        || zip
            .decompressed_size()
            .is_none_or(|n| n > 256 * 1024 * 1024)
    {
        fail(&mut report, "压缩包", "EPUB 解压预算超限或存在重名条目。");
        finish(&mut report);
        return report;
    }
    report.checks.insert("mimetype", "通过");
    match zip.by_index(0) {
        Ok(mut entry) => {
            let mut mime = Vec::new();
            if entry.name().ok().as_deref() != Some("mimetype")
                || entry.compression() != CompressionMethod::Stored
                || entry.size() != 20
                || entry.by_ref().take(21).read_to_end(&mut mime).is_err()
                || mime != b"application/epub+zip"
            {
                fail(
                    &mut report,
                    "mimetype",
                    "mimetype 必须是第一个未压缩的 application/epub+zip 文件。",
                );
            }
        }
        Err(_) => fail(&mut report, "mimetype", "EPUB 缺少 ZIP 第一个条目。"),
    }
    report.checks.insert("容器", "通过");
    let container = match read_zip_text(&mut zip, "META-INF/container.xml") {
        Ok(text) => text,
        Err(error) => {
            fail(&mut report, "容器", &error);
            finish(&mut report);
            return report;
        }
    };
    let Ok(container_doc) = Document::parse(&container) else {
        fail(&mut report, "容器", "container.xml 不是合法 XML。");
        finish(&mut report);
        return report;
    };
    let Some(rootfile) = container_doc
        .descendants()
        .filter(|node| node.has_tag_name("rootfile"))
        .find(|node| node.attribute("media-type") == Some("application/oebps-package+xml"))
    else {
        fail(
            &mut report,
            "容器",
            "container.xml 缺少 EPUB package rootfile。",
        );
        finish(&mut report);
        return report;
    };
    let Some(opf_path) = rootfile.attribute("full-path") else {
        fail(&mut report, "容器", "EPUB rootfile 缺少 full-path。");
        finish(&mut report);
        return report;
    };
    report.checks.insert("包文档", "通过");
    let opf = match read_zip_text(&mut zip, opf_path) {
        Ok(text) => text,
        Err(error) => {
            fail(&mut report, "包文档", &error);
            finish(&mut report);
            return report;
        }
    };
    let Ok(opf_doc) = Document::parse(&opf) else {
        fail(&mut report, "包文档", "package.opf 不是合法 XML。");
        finish(&mut report);
        return report;
    };
    let opf_dir = opf_path.rsplit_once('/').map_or("", |part| part.0);
    report.checks.insert("资源清单", "通过");
    let mut manifest = std::collections::HashMap::new();
    let mut nav_path = None;
    let mut ncx = None;
    let mut cover_path = None;
    for item in opf_doc
        .descendants()
        .filter(|node| node.has_tag_name("item"))
    {
        let Some(id) = item.attribute("id").filter(|id| !id.is_empty()) else {
            fail(&mut report, "资源清单", "OPF 资源缺少 id。");
            continue;
        };
        let Some(href) = item.attribute("href") else {
            fail(&mut report, "资源清单", "OPF manifest item 缺少 href。");
            continue;
        };
        let path = join_zip_path(opf_dir, href);
        let media = item.attribute("media-type").unwrap_or_default().to_owned();
        let properties = item.attribute("properties").unwrap_or_default();
        if properties
            .split_ascii_whitespace()
            .any(|value| value == "nav")
        {
            nav_path = Some(path.clone());
        }
        if media == "application/x-dtbncx+xml" {
            ncx = Some(path.clone());
        }
        if properties
            .split_ascii_whitespace()
            .any(|value| value == "cover-image")
        {
            cover_path = Some(path.clone());
        }
        if media.is_empty() || manifest.contains_key(id) || !zip_has(&mut zip, &path) {
            fail(
                &mut report,
                "资源清单",
                "OPF 资源缺失、类型为空或 id 重复。",
            );
        }
        manifest.insert(id.to_owned(), (path, media));
    }
    report.checks.insert("导航", "通过");
    if nav_path.is_none() {
        fail(&mut report, "导航", "OPF manifest 缺少 EPUB 3 nav。");
    }
    report
        .checks
        .insert("NCX", if ncx.is_some() { "通过" } else { "提示" });
    if ncx.is_none() {
        report.warnings.push("OPF 未声明 NCX 导航。".into());
    }
    for (path, tag, key, check) in [
        (nav_path, "a", "href", "导航"),
        (ncx, "content", "src", "NCX"),
    ] {
        if let Some(resource) = path
            && !navigation_valid(&mut zip, &resource, tag, key)
        {
            fail(
                &mut report,
                check,
                "导航 XML 无效、无条目或目标资源及锚点缺失。",
            );
        }
    }
    report.checks.insert("书目", "通过");
    for tag in ["title", "identifier", "language"] {
        if !opf_doc
            .descendants()
            .any(|n| n.has_tag_name(tag) && n.text().is_some_and(|v| !v.trim().is_empty()))
        {
            fail(&mut report, "书目", "OPF 缺少书名、标识符或语言。");
        }
    }
    report.checks.insert("阅读顺序", "通过");
    let Some(spine) = opf_doc
        .descendants()
        .find(|node| node.has_tag_name("spine"))
    else {
        fail(&mut report, "阅读顺序", "OPF 缺少 spine。");
        finish(&mut report);
        return report;
    };
    if !spine.children().any(|n| n.has_tag_name("itemref")) {
        fail(&mut report, "阅读顺序", "spine 不能为空。");
    }
    let mut visited = std::collections::HashSet::new();
    for itemref in spine.children().filter(|node| node.has_tag_name("itemref")) {
        let Some(idref) = itemref.attribute("idref") else {
            fail(&mut report, "阅读顺序", "spine itemref 缺少 idref。");
            continue;
        };
        let Some((path, media)) = manifest.get(idref) else {
            fail(
                &mut report,
                "阅读顺序",
                "spine 引用了不存在的 manifest item。",
            );
            continue;
        };
        if !visited.insert(path) {
            continue;
        }
        if !media.ends_with("xhtml+xml") && media != "text/html" {
            continue;
        }
        if report.checks["正文"] == "未检查" {
            report.checks.insert("正文", "通过");
            report.checks.insert("残留", "通过");
        }
        let source = match read_zip_text(&mut zip, path) {
            Ok(source) => source,
            Err(error) => {
                fail(&mut report, "正文", &error);
                continue;
            }
        };
        let Ok(document) = Document::parse(&source) else {
            fail(&mut report, "正文", "spine XHTML 不是合法 XML。");
            continue;
        };
        report.chapters += document
            .descendants()
            .filter(|node| {
                node.has_tag_name("h1")
                    && !node.ancestors().any(|n| {
                        n.has_tag_name("nav")
                            || n.attribute(("http://www.idpf.org/2007/ops", "type")) == Some("part")
                    })
            })
            .count();
        report.volumes += usize::from(document.descendants().any(|node| {
            node.attribute(("http://www.idpf.org/2007/ops", "type"))
                .is_some_and(|types| types.split_whitespace().any(|v| v == "part"))
        }));
        for needle in [
            "请退出转码页面",
            "最快更新请浏览器输入",
            "首发更新@",
            "本章未完",
        ] {
            report.leftovers += source.matches(needle).count();
        }
    }
    if report.checks["正文"] == "未检查" {
        fail(&mut report, "正文", "阅读顺序中没有可读取的正文页面。");
    }
    if report.leftovers > 0 {
        report.checks.insert("残留", "提示");
        report
            .warnings
            .push("正文仍含常见推广或分页残留提示，请人工复核。".into());
    }
    report.checks.insert(
        "封面",
        if cover_path.is_some() {
            "通过"
        } else {
            "未声明"
        },
    );
    if let Some(cover_path) = cover_path
        && !zip_has(&mut zip, &cover_path)
    {
        fail(
            &mut report,
            "封面",
            "OPF 声明 cover-image，但封面文件不存在。",
        );
    }
    finish(&mut report);
    report
}

fn navigation_valid<R: Read + io::Seek>(
    zip: &mut ZipArchive<R>,
    path: &str,
    tag: &str,
    key: &str,
) -> bool {
    let Ok(text) = read_zip_text(zip, path) else {
        return false;
    };
    let Ok(doc) = Document::parse(&text) else {
        return false;
    };
    let dir = path.rsplit_once('/').map_or("", |p| p.0);
    let mut targets = std::collections::HashMap::<String, std::collections::HashSet<&str>>::new();
    for node in doc.descendants().filter(|n| n.has_tag_name(tag)) {
        let Some(href) = node.attribute(key) else {
            return false;
        };
        let (file, anchor) = href.split_once('#').unwrap_or((href, ""));
        if href.is_empty() || href.ends_with('#') {
            return false;
        }
        let target = if file.is_empty() {
            path.to_owned()
        } else {
            join_zip_path(dir, file)
        };
        let anchors = targets.entry(target).or_default();
        if !anchor.is_empty() {
            anchors.insert(anchor);
        }
    }
    !targets.is_empty()
        && targets.into_iter().all(|(resource, mut ids)| {
            if ids.is_empty() {
                return zip_has(zip, &resource);
            }
            let Ok(source) = read_zip_text(zip, &resource) else {
                return false;
            };
            let Ok(page) = Document::parse(&source) else {
                return false;
            };
            for id in page.descendants().filter_map(|node| node.attribute("id")) {
                ids.remove(id);
            }
            ids.is_empty()
        })
}

fn read_zip_text<R: Read + io::Seek>(
    zip: &mut ZipArchive<R>,
    path: &str,
) -> Result<String, String> {
    let mut entry = zip
        .by_name(path)
        .map_err(|_| format!("EPUB 缺少资源 {path}。"))?;
    let mut bytes = Vec::new();
    let size = entry.size();
    if size > 64 * 1024 * 1024 {
        return Err("EPUB 单个资源超过 64 MiB。".into());
    }
    entry
        .by_ref()
        .take(size + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| format!("无法读取 EPUB 资源 {path}。"))?;
    if bytes.len() as u64 != size {
        return Err("EPUB 资源长度不匹配。".into());
    }
    String::from_utf8(bytes).map_err(|_| format!("EPUB 资源 {path} 不是 UTF-8。"))
}

fn zip_has<R: Read + io::Seek>(zip: &mut ZipArchive<R>, path: &str) -> bool {
    zip.by_name(path).is_ok()
}

fn join_zip_path(dir: &str, href: &str) -> String {
    let mut parts = Vec::new();
    for part in dir.split('/').chain(href.split('/')) {
        match part {
            "" | "." => {}
            ".." => {
                parts.pop();
            }
            value => parts.push(value),
        }
    }
    parts.join("/")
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

fn diagnose(result: &TxtStructure) -> StructureDiagnostics {
    let mut diagnostics = StructureDiagnostics::default();
    let mut seen = std::collections::HashMap::<(Option<u32>, String), ChapterReference>::new();
    let mut previous_volume: Option<u32> = None;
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
                    chapter_index: 0,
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
        for (chapter_index, chapter) in volume.chapters.iter().enumerate() {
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
                    heading_line: first.heading_line,
                });
                diagnostics.duplicate_chapters.push(ChapterReference {
                    volume_index,
                    chapter_index,
                    heading_line: chapter.source.start_line,
                });
            } else {
                seen.insert(
                    key,
                    ChapterReference {
                        volume_index,
                        chapter_index,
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

fn structure_file(path: &Path, titles: bool) -> FileReport<StructureResult> {
    let outcome = match structure_txt(path) {
        Ok(mut result) => {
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
                        .map(|(chapter_index, chapter)| StructureChapter {
                            volume_index,
                            chapter_index,
                            title: if titles {
                                chapter.title.clone()
                            } else {
                                String::new()
                            },
                            number: chapter.number,
                            heading_line: chapter.source.start_line,
                            start_line: chapter.source.start_line,
                            end_line_exclusive: chapter.source.end_line_exclusive,
                        })
                        .collect(),
                })
                .collect();
            let diagnostics = diagnose(&result);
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
                result: StructureResult {
                    structure: result,
                    volumes,
                    diagnostics,
                },
            }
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
        out.write_all(br#"{"schema_version":2,"stage":"book_structure","results":["#)?;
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
                    write_structure(&result.structure, options.titles, &mut out)?;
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
