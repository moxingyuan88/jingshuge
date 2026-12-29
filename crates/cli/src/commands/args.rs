use std::collections::HashSet;
use std::ffi::OsString;
use std::fs;
use std::path::{Path, PathBuf};

use jingshuge_engine::cleanup::{
    encode_custom_ad_word, encode_custom_allow_line, encode_custom_rule, encode_exclusion_rule,
};

use super::{
    Action, Destination, Export, InsertArg, Mode, Options, Revision, SplitArg, VolumeStartArg,
};

type Parsed<T> = Result<T, String>;

const WATERMARK_RULE: &str = r"@inline /(?:\[(?:最新网址[：:]?)?https?:\/\/[A-Za-z0-9._~:?&=%#\/-]+\]|【(?:最新网址[：:]?)?https?:\/\/[A-Za-z0-9._~:?&=%#\/-]+】|首发更新[@＠][A-Za-z0-9.]{2,40})/i =>";

const OPTION_NAMES: &[&str] = &[
    "--",
    "--json",
    "--text",
    "--protect",
    "--ad-word",
    "--allow-line",
    "--cleanup-rule",
    "--rules-file",
    "--watermarks",
    "--out",
    "--out-dir",
    "--format",
    "--apply-all",
    "--accept",
    "--keep",
    "--replace",
    "--insert-before",
    "--rename-heading",
    "--join",
    "--split",
    "--volume-start",
    "--volume-start-file",
    "--no-cleanup",
    "--metadata-only",
    "--sanitize-xml-controls",
    "--progress",
    "--cancel-file",
    "--fingerprint",
    "--title",
    "--plan",
    "--state-file",
    "--resume",
    "--help",
    "-h",
];

#[derive(Default)]
struct ExportArgs {
    progress: bool,
    cancel_file: Option<PathBuf>,
    output: Option<PathBuf>,
    directory: Option<PathBuf>,
    format: Option<String>,
    title: Option<String>,
    plan: Option<PathBuf>,
    fingerprint: Option<String>,
    mode: Mode,
    revisions: Vec<Revision>,
    keep: Vec<u64>,
    volume_starts: Vec<VolumeStartArg>,
    volume_start_files: Vec<VolumeStartArg>,
    splits: Vec<SplitArg>,
    inserts: Vec<InsertArg>,
    state_file: Option<PathBuf>,
    resume: bool,
    no_cleanup: bool,
    xml_sanitize: Option<jingshuge_engine::workflow::XmlSanitizeMode>,
}

impl ExportArgs {
    #[allow(clippy::too_many_lines)]
    fn finish(self, inputs: usize) -> Parsed<Box<Export>> {
        if self.fingerprint.is_some() && inputs != 1 {
            return Err("--fingerprint 只能用于单个输入文件。".into());
        }
        if self.plan.is_some() && inputs != 1 {
            return Err("--plan 只能用于单个输入文件。".into());
        }
        if !self.keep.is_empty() && inputs != 1 {
            return Err("--keep 只能用于单个输入文件。".into());
        }
        if (!self.volume_starts.is_empty() || !self.volume_start_files.is_empty()) && inputs != 1 {
            return Err("--volume-start 与 --volume-start-file 只能用于单个输入文件。".into());
        }
        if self.no_cleanup && !matches!(self.mode, Mode::None) {
            return Err(
                "--no-cleanup（或 --metadata-only）不能与 --apply-all 或 --accept 同用。".into(),
            );
        }
        if self.plan.is_some() && matches!(self.mode, Mode::Lines(_)) {
            return Err("--plan 不能与 --accept 同用。".into());
        }
        if (matches!(self.mode, Mode::Lines(_)) || !self.revisions.is_empty())
            && self.fingerprint.is_none()
        {
            return Err("--accept 或手动编辑需要先用 review 复核，并提供 --fingerprint。".into());
        }
        if (!self.splits.is_empty() || !self.inserts.is_empty())
            && self.fingerprint.is_none()
            && self.revisions.is_empty()
            && !matches!(self.mode, Mode::Lines(_))
        {
            let flag = if self.splits.is_empty() {
                "--insert-before"
            } else {
                "--split"
            };
            return Err(format!(
                "{flag} 需要先用 review 复核，并提供 --fingerprint。"
            ));
        }
        if !self.keep.is_empty() && self.plan.is_none() && !matches!(self.mode, Mode::All) {
            return Err("--keep 需要与 --apply-all 或 --plan 同用。".into());
        }
        if (self.resume || self.state_file.is_some()) && (inputs < 2 || self.state_file.is_none()) {
            return Err("批次状态需要多文件批次，并提供 --state-file。".into());
        }
        let destination = match (self.output, self.directory, self.format) {
            (Some(_), None, None) if inputs != 1 => {
                return Err("--out 只能用于单个输入文件。".into());
            }
            (Some(file), None, None) => {
                if !file.extension().is_some_and(|ext| {
                    ["txt", "epub", "azw3", "kfx"]
                        .iter()
                        .any(|allowed| ext.eq_ignore_ascii_case(allowed))
                }) {
                    return Err("--out 需要扩展名为 .txt、.epub、.azw3 或 .kfx 的输出文件。".into());
                }
                Destination::File(file)
            }
            (None, Some(dir), Some(format))
                if matches!(format.as_str(), "txt" | "epub" | "azw3" | "kfx") =>
            {
                Destination::Directory { dir, format }
            }
            _ => {
                return Err(
                    "请指定 --out 输出文件，或 --out-dir 已有目录和 --format txt|epub|azw3|kfx。"
                        .into(),
                );
            }
        };
        let mut volume_starts = std::collections::BTreeMap::new();
        for entry in self.volume_start_files {
            volume_starts.insert(entry.chapter_index, entry.name);
        }
        for entry in self.volume_starts {
            volume_starts.insert(entry.chapter_index, entry.name);
        }
        Ok(Box::new(Export {
            progress: self.progress,
            cancel_file: self.cancel_file,
            destination,
            title: self.title,
            plan: self.plan,
            fingerprint: self.fingerprint,
            mode: self.mode,
            revisions: self.revisions,
            keep: self.keep,
            volume_starts: volume_starts
                .into_iter()
                .map(|(chapter_index, name)| VolumeStartArg {
                    chapter_index,
                    name,
                })
                .collect(),
            splits: self.splits,
            inserts: self.inserts,
            state_file: self.state_file,
            resume: self.resume,
            no_cleanup: self.no_cleanup,
            xml_sanitize: self.xml_sanitize,
        }))
    }
}

/// A 1-based line number: digits only, greater than zero.
fn number(value: &str, flag: &str) -> Parsed<usize> {
    value
        .parse::<usize>()
        .ok()
        .filter(|&number| number > 0 && value.bytes().all(|b| b.is_ascii_digit()))
        .ok_or_else(|| format!("{flag} 需要从 1 开始的行号或序号（收到：{value}）。"))
}

/// A 0-based chapter index, matching `chapter_index` in `structure --json`.
fn index(value: &str, flag: &str) -> Parsed<usize> {
    if value.is_empty() || !value.bytes().all(|b| b.is_ascii_digit()) {
        return Err(format!("{flag} 需要从 0 开始的章节序号（收到：{value}）。"));
    }
    value
        .parse::<usize>()
        .map_err(|_| format!("{flag} 的章节序号过大：{value}。"))
}

fn lines(value: &str, flag: &str) -> Parsed<Vec<usize>> {
    let mut seen = HashSet::new();
    value
        .split(',')
        .map(|part| {
            let line = part
                .parse::<usize>()
                .ok()
                .filter(|&line| line > 0 && part.bytes().all(|b| b.is_ascii_digit()))
                .ok_or_else(|| {
                    format!("{flag} 需要以英文逗号分隔的正整数行号（收到：{value}）。")
                })?;
            if !seen.insert(line) {
                return Err(format!("{flag} 行号不能重复。"));
            }
            Ok(line)
        })
        .collect()
}

fn value(args: &mut impl Iterator<Item = OsString>, flag: &str) -> Parsed<OsString> {
    let value = args.next().ok_or_else(|| format!("{flag} 缺少值。"))?;
    if value.to_string_lossy().trim().is_empty()
        || value
            .to_str()
            .is_some_and(|text| OPTION_NAMES.contains(&text))
    {
        return Err(format!("{flag} 后缺少有效值（不能为空或另一个选项）。"));
    }
    Ok(value)
}

fn string(args: &mut impl Iterator<Item = OsString>, flag: &str) -> Parsed<String> {
    value(args, flag)?
        .into_string()
        .map_err(|_| format!("{flag} 的值必须是有效文本。"))
}

/// Let shell users insert line breaks without embedding a raw newline in an
/// argument: `\n` becomes a newline and `\\` a single backslash.
fn unescape_newlines(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.peek() {
                Some('n') => {
                    out.push('\n');
                    chars.next();
                }
                Some('\\') => {
                    out.push('\\');
                    chars.next();
                }
                _ => out.push('\\'),
            }
        } else {
            out.push(c);
        }
    }
    out
}

/// Rule pack version. Rules only append and never replace built-in rules.
const PACK_VERSION: u32 = 1;

/// JSON rule pack: all four arrays are optional and appended in file order.
#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct RulesPack {
    #[serde(default)]
    version: Option<u32>,
    #[serde(default)]
    name: Option<String>,
    #[serde(default)]
    cleanup: Vec<String>,
    #[serde(default, rename = "allowLines")]
    allow_lines: Vec<String>,
    #[serde(default, rename = "adWords")]
    ad_words: Vec<String>,
    #[serde(default)]
    exclude: Vec<String>,
}

/// Standard JSON Schema (Draft 2020-12) for `--rules-file` JSON rule packs.
pub(crate) fn rules_pack_json_schema() -> serde_json::Value {
    serde_json::json!({
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "title": "JingShuGe rules pack",
        "type": "object",
        "additionalProperties": false,
        "properties": {
            "version": { "type": "integer", "const": 1 },
            "name": {
                "type": "string",
                "minLength": 1,
                "maxLength": 60,
                "pattern": "^[^\\r\\n\\x00]*$",
                "description": "1–60 个字符的单行识别名称，不含换行或 NUL。"
            },
            "cleanup": { "type": "array", "items": { "type": "string" }, "description": "追加的逐行规则。" },
            "allowLines": { "type": "array", "items": { "type": "string" }, "description": "追加的整行白名单。" },
            "adWords": { "type": "array", "items": { "type": "string" }, "description": "追加的自定义广告词。" },
            "exclude": { "type": "array", "items": { "type": "string" }, "description": "追加的行级排除正则（命中的行不作章首、卷首）。" }
        },
        "description": "全部字段可选，规则只追加不替换内置规则；出现 version 时必须为 1。"
    })
}

fn add_pack(content: &str, protect: &mut Vec<String>) -> Parsed<()> {
    let pack: RulesPack =
        serde_json::from_str(content).map_err(|error| format!("规则包格式无效：{error}"))?;
    if pack.version.is_some_and(|version| version != PACK_VERSION) {
        return Err("规则包版本不支持，只支持 version: 1。".into());
    }
    if pack.name.as_deref().is_some_and(|name| {
        name.is_empty() || name.chars().count() > 60 || name.contains(['\r', '\n', '\0'])
    }) {
        return Err("规则包名称需为 1–60 个字符的单行文本。".into());
    }
    for rule in &pack.cleanup {
        protect.push(encode_custom_rule(rule));
    }
    for line in &pack.allow_lines {
        protect.push(encode_custom_allow_line(line));
    }
    for word in &pack.ad_words {
        protect.push(encode_custom_ad_word(word));
    }
    for pattern in &pack.exclude {
        protect.push(encode_exclusion_rule(pattern));
    }
    Ok(())
}

fn add_rules(path: PathBuf, protect: &mut Vec<String>) -> Parsed<()> {
    if fs::metadata(&path)
        .map_err(|_| "规则文件不可读取。".to_string())?
        .len()
        > 2 * 1024 * 1024
    {
        return Err("规则文件过大（上限 2 MiB）。".into());
    }
    let content = fs::read_to_string(path).map_err(|_| "规则文件不可读取。".to_string())?;
    let content = content.trim_start_matches('\u{feff}');
    if content.trim_start().starts_with('{') {
        return add_pack(content, protect);
    }
    for line in content
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty())
    {
        if line.starts_with('#') {
            continue;
        }
        protect.push(encode_custom_rule(line));
    }
    Ok(())
}

/// Parse one shared cleanup option (`--protect`, `--ad-word`, `--allow-line`,
/// `--cleanup-rule`, `--rules-file`, `--watermarks`) for any command that
/// accepts the common cleanup options. Returns `Ok(false)` when `flag` is not
/// one of them.
pub(crate) fn parse_cleanup_option(
    flag: &str,
    args: &mut impl Iterator<Item = OsString>,
    protect: &mut Vec<String>,
) -> Parsed<bool> {
    match flag {
        "--protect" => protect.push(string(args, "--protect")?),
        "--ad-word" => protect.push(encode_custom_ad_word(&string(args, "--ad-word")?)),
        "--allow-line" => protect.push(encode_custom_allow_line(&string(args, "--allow-line")?)),
        "--cleanup-rule" => protect.push(encode_custom_rule(&string(args, "--cleanup-rule")?)),
        "--watermarks" => protect.push(encode_custom_rule(WATERMARK_RULE)),
        "--rules-file" => add_rules(value(args, "--rules-file")?.into(), protect)?,
        _ => return Ok(false),
    }
    Ok(true)
}

#[derive(serde::Deserialize)]
#[serde(untagged)]
enum VolumeStartEntry {
    Named(VolumeStartObject),
    Pair(usize, String),
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct VolumeStartObject {
    #[serde(alias = "index")]
    chapter_index: usize,
    name: String,
}

fn read_volume_starts(path: &Path) -> Parsed<Vec<VolumeStartArg>> {
    let limit = 4 * 1024 * 1024;
    let metadata = fs::metadata(path).map_err(|error| {
        format!(
            "无法读取卷首清单文件（路径：{}）：{error}。",
            path.display()
        )
    })?;
    if !metadata.is_file() || metadata.len() > limit {
        return Err(format!(
            "卷首清单文件无效或超过 {limit} 字节上限（路径：{}）。",
            path.display()
        ));
    }
    let raw = fs::read_to_string(path).map_err(|error| {
        format!(
            "卷首清单文件不是有效 UTF-8 文本（路径：{}）：{error}。",
            path.display()
        )
    })?;
    let entries: Vec<VolumeStartEntry> = serde_json::from_str(raw.trim_start_matches('\u{feff}'))
        .map_err(|error| {
            format!(
                "卷首清单须为 JSON 数组，元素如 {{\"chapter_index\":0,\"name\":\"卷名\"}}、{{\"index\":0,\"name\":\"卷名\"}} 或 [0,\"卷名\"]（{error}）。"
            )
        })?;
    let mut seen = HashSet::new();
    let mut out = Vec::with_capacity(entries.len());
    for entry in entries {
        let (chapter_index, name) = match entry {
            VolumeStartEntry::Named(obj) => (obj.chapter_index, obj.name),
            VolumeStartEntry::Pair(index, name) => (index, name),
        };
        if name.trim().is_empty() || name.contains(['\r', '\n', '\0']) {
            return Err(format!(
                "卷首清单中第 {} 项卷名须为非空单行文本。",
                out.len() + 1
            ));
        }
        if !seen.insert(chapter_index) {
            return Err(format!("卷首清单的章节序号不能重复：{chapter_index}。"));
        }
        out.push(VolumeStartArg {
            chapter_index,
            name,
        });
    }
    Ok(out)
}

fn xml_sanitize_mode(value: &str) -> Parsed<jingshuge_engine::workflow::XmlSanitizeMode> {
    use jingshuge_engine::workflow::XmlSanitizeMode;
    match value {
        "remove" => Ok(XmlSanitizeMode::Remove),
        "replace" => Ok(XmlSanitizeMode::Replace),
        "report" => Ok(XmlSanitizeMode::Report),
        other => Err(format!(
            "--sanitize-xml-controls 仅支持 remove、replace 或 report（收到：{other}）。"
        )),
    }
}

#[allow(clippy::too_many_lines)]
pub(crate) fn parse(export: bool, args: impl Iterator<Item = OsString>) -> Parsed<Options> {
    let mut args = args.peekable();
    let mut files = Vec::new();
    let mut json = false;
    let mut text = false;
    let mut protect = Vec::new();
    let mut config = ExportArgs::default();
    let mut paths_only = false;
    while let Some(arg) = args.next() {
        if arg.is_empty() {
            return Err("文件路径不能为空。".into());
        }
        if paths_only || !arg.to_string_lossy().starts_with('-') {
            files.push(PathBuf::from(arg));
            continue;
        }
        match arg.to_str() {
            Some("--") => paths_only = true,
            Some("--json") if !json => json = true,
            Some("--text") if !export && !text => text = true,
            Some(
                flag @ ("--protect" | "--ad-word" | "--allow-line" | "--cleanup-rule"
                | "--rules-file" | "--watermarks"),
            ) => {
                let _ = parse_cleanup_option(flag, &mut args, &mut protect)?;
            }
            Some("--progress") if export && !config.progress => config.progress = true,
            Some("--cancel-file") if export && config.cancel_file.is_none() => {
                config.cancel_file = Some(value(&mut args, "--cancel-file")?.into());
            }
            Some("--state-file") if export && config.state_file.is_none() => {
                config.state_file = Some(value(&mut args, "--state-file")?.into());
            }
            Some("--resume") if export && !config.resume => config.resume = true,
            Some("--resume") if export => return Err("--resume 不能重复指定。".into()),
            Some(flag @ ("--replace" | "--join" | "--rename-heading")) if export => {
                let n = string(&mut args, flag)?;
                let line = n
                    .parse::<usize>()
                    .ok()
                    .filter(|&v| v > 0 && n.bytes().all(|b| b.is_ascii_digit()))
                    .ok_or_else(|| format!("{flag} 需要从 1 开始的行号（收到：{n}）。"))?;
                let edit = if flag == "--join" {
                    Revision::JoinNext(line)
                } else if flag == "--rename-heading" {
                    Revision::RenameHeading(line, string(&mut args, "--rename-heading")?)
                } else {
                    Revision::Replace(line, unescape_newlines(&string(&mut args, "--replace")?))
                };
                config.revisions.push(edit);
            }
            Some("--insert-before") if export => {
                let n = string(&mut args, "--insert-before")?;
                let line = number(&n, "--insert-before")?;
                let text = unescape_newlines(&string(&mut args, "--insert-before")?);
                if text.trim().is_empty() {
                    return Err("--insert-before 需要要插入的非空文字。".into());
                }
                config.inserts.push(InsertArg { line, text });
            }
            Some("--split") if export => {
                let chapter_index = index(&string(&mut args, "--split")?, "--split 章节序号")?;
                let line = number(&string(&mut args, "--split")?, "--split 切分行号")?;
                let heading = string(&mut args, "--split")?;
                if heading.trim().is_empty() {
                    return Err("--split 的新章节标题不能为空。".into());
                }
                if heading.contains(['\r', '\n', '\0']) {
                    return Err("--split 的新章节标题必须是单行文本。".into());
                }
                config.splits.push(SplitArg {
                    chapter_index,
                    line,
                    heading,
                });
            }
            Some("--volume-start") if export => {
                let chapter_index = index(
                    &string(&mut args, "--volume-start")?,
                    "--volume-start 章节序号",
                )?;
                let name = string(&mut args, "--volume-start")?;
                if name.trim().is_empty() {
                    return Err("--volume-start 的卷名不能为空。".into());
                }
                if name.contains(['\r', '\n', '\0']) {
                    return Err("--volume-start 的卷名必须是单行文本。".into());
                }
                if config
                    .volume_starts
                    .iter()
                    .any(|start| start.chapter_index == chapter_index)
                {
                    return Err(format!(
                        "--volume-start 的章节序号不能重复：{chapter_index}。"
                    ));
                }
                config.volume_starts.push(VolumeStartArg {
                    chapter_index,
                    name,
                });
            }
            Some("--volume-start-file") if export => {
                let path: PathBuf = value(&mut args, "--volume-start-file")?.into();
                config.volume_start_files.extend(read_volume_starts(&path)?);
            }
            Some("--no-cleanup" | "--metadata-only") if export && !config.no_cleanup => {
                config.no_cleanup = true;
            }
            Some("--sanitize-xml-controls") if export && config.xml_sanitize.is_none() => {
                use jingshuge_engine::workflow::XmlSanitizeMode;
                let mode = match args.peek().and_then(|next| next.to_str()) {
                    Some("remove") => {
                        args.next();
                        XmlSanitizeMode::Remove
                    }
                    Some("replace") => {
                        args.next();
                        XmlSanitizeMode::Replace
                    }
                    Some("report") => {
                        args.next();
                        XmlSanitizeMode::Report
                    }
                    _ => XmlSanitizeMode::Remove,
                };
                config.xml_sanitize = Some(mode);
            }
            Some(flag) if export && flag.starts_with("--sanitize-xml-controls=") => {
                if config.xml_sanitize.is_some() {
                    return Err("--sanitize-xml-controls 不能重复指定。".into());
                }
                config.xml_sanitize = Some(xml_sanitize_mode(
                    &flag["--sanitize-xml-controls=".len()..],
                )?);
            }
            Some("--out") if export && config.output.is_none() => {
                config.output = Some(value(&mut args, "--out")?.into());
            }
            Some("--out-dir") if export && config.directory.is_none() => {
                config.directory = Some(value(&mut args, "--out-dir")?.into());
            }
            Some("--format") if export && config.format.is_none() => {
                config.format = Some(string(&mut args, "--format")?.to_ascii_lowercase());
            }
            Some("--title") if export && config.title.is_none() => {
                config.title = Some(string(&mut args, "--title")?);
            }
            Some("--plan") if export && config.plan.is_none() => {
                config.plan = Some(value(&mut args, "--plan")?.into());
            }
            Some("--fingerprint") if export && config.fingerprint.is_none() => {
                let hash = string(&mut args, "--fingerprint")?;
                if hash.len() != 64 || !hash.bytes().all(|b| b.is_ascii_hexdigit()) {
                    return Err("--fingerprint 需要 review 给出的 64 位十六进制指纹。".into());
                }
                config.fingerprint = Some(hash.to_ascii_lowercase());
            }
            Some("--apply-all") if export && config.mode == Mode::None => config.mode = Mode::All,
            Some("--accept") if export && config.mode == Mode::None => {
                config.mode = Mode::Lines(lines(&string(&mut args, "--accept")?, "--accept")?);
            }
            Some("--keep") if export && config.keep.is_empty() => {
                config.keep = lines(&string(&mut args, "--keep")?, "--keep")?
                    .into_iter()
                    .map(|line| u64::try_from(line).unwrap_or(u64::MAX))
                    .collect();
            }
            _ => {
                return Err(format!(
                    "选项无效、重复或冲突：{}。以连字符开头的文件名请放在 -- 后。",
                    arg.to_string_lossy()
                ));
            }
        }
    }
    if files.is_empty() {
        return Err("至少需要一个 TXT、EPUB 或 DOCX 文件。".into());
    }
    if export && !json && config.state_file.is_some() {
        return Err("--state-file 需要同时使用 --json，以便显示批次报告。".into());
    }
    let action = if export {
        Action::Export(config.finish(files.len())?)
    } else {
        Action::Review { text }
    };
    Ok(Options {
        files,
        json,
        protect,
        action,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_file(name: &str, content: &str) -> PathBuf {
        let path =
            std::env::temp_dir().join(format!("jingshuge-{name}-{}.json", std::process::id()));
        fs::write(&path, content).expect("write rule file");
        path
    }

    #[test]
    fn json_pack_appends_all_four_kinds_in_order() {
        let path = temp_file(
            "pack",
            r#"{"version":1,"name":"示例包","cleanup":["某词 => 某替换"],"allowLines":["某允许行"],"adWords":["某站点"],"exclude":["^第\\d+章 他说"]}"#,
        );
        let mut protect = Vec::new();
        assert_eq!(add_rules(path.clone(), &mut protect), Ok(()));
        fs::remove_file(path).ok();
        assert_eq!(protect.len(), 4);
        assert!(protect[0].contains("rule:某词 => 某替换"));
        assert!(protect[1].contains("allow:某允许行"));
        assert!(protect[2].contains("ad:某站点"));
        assert!(protect[3].contains(r"exclude:^第\d+章 他说"));
    }

    #[test]
    fn json_pack_rejects_unknown_fields_and_bad_version() {
        let unknown = temp_file("pack-unknown", r#"{"excludes":["^第1章"]}"#);
        let error = add_rules(unknown.clone(), &mut Vec::new()).unwrap_err();
        assert!(error.contains("excludes"), "{error}");
        fs::remove_file(unknown).ok();

        let version = temp_file("pack-version", r#"{"version":2,"exclude":["^第1章"]}"#);
        let error = add_rules(version.clone(), &mut Vec::new()).unwrap_err();
        assert!(error.contains("version"), "{error}");
        fs::remove_file(version).ok();
    }

    #[test]
    fn json_pack_rejects_empty_or_overlong_name() {
        let empty = temp_file("pack-empty-name", r#"{"name":""}"#);
        assert_eq!(
            add_rules(empty.clone(), &mut Vec::new()).unwrap_err(),
            "规则包名称需为 1–60 个字符的单行文本。"
        );
        fs::remove_file(empty).ok();

        let long_name = "甲".repeat(61);
        let overlong = temp_file("pack-long-name", &format!("{{\"name\":\"{long_name}\"}}"));
        assert_eq!(
            add_rules(overlong.clone(), &mut Vec::new()).unwrap_err(),
            "规则包名称需为 1–60 个字符的单行文本。"
        );
        fs::remove_file(overlong).ok();

        let max_name = "甲".repeat(60);
        let boundary = temp_file("pack-max-name", &format!("{{\"name\":\"{max_name}\"}}"));
        assert_eq!(add_rules(boundary.clone(), &mut Vec::new()), Ok(()));
        fs::remove_file(boundary).ok();

        let unnamed = temp_file("pack-no-name", r#"{"cleanup":[]}"#);
        assert_eq!(add_rules(unnamed.clone(), &mut Vec::new()), Ok(()));
        fs::remove_file(unnamed).ok();
    }

    #[test]
    fn text_rule_file_still_reads_line_by_line() {
        let path = temp_file("pack-text", "# 注释\n某词 => 某替换\n");
        let mut protect = Vec::new();
        assert_eq!(add_rules(path.clone(), &mut protect), Ok(()));
        fs::remove_file(path).ok();
        assert_eq!(protect, [encode_custom_rule("某词 => 某替换")]);
    }

    #[test]
    fn newline_escapes_expand_but_other_backslashes_stay() {
        assert_eq!(unescape_newlines(r"甲\n乙"), "甲\n乙");
        assert_eq!(unescape_newlines(r"甲\\n乙"), r"甲\n乙");
        assert_eq!(unescape_newlines(r"普通\反斜杠"), r"普通\反斜杠");
    }
}
