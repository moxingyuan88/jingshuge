use std::collections::HashSet;
use std::ffi::OsString;
use std::fs;
use std::path::PathBuf;

use jingshuge_engine::cleanup::{
    encode_custom_ad_word, encode_custom_allow_line, encode_custom_rule, encode_exclusion_rule,
};

use super::{Action, Destination, Export, Mode, Options, Revision};

type Parsed<T> = Result<T, &'static str>;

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
    state_file: Option<PathBuf>,
    resume: bool,
}

impl ExportArgs {
    fn finish(self, inputs: usize) -> Parsed<Box<Export>> {
        if self.fingerprint.is_some() && inputs != 1 {
            return Err("--fingerprint 只能用于单个输入文件。");
        }
        if self.plan.is_some() && inputs != 1 {
            return Err("--plan 只能用于单个输入文件。");
        }
        if self.plan.is_some() && matches!(self.mode, Mode::Lines(_) | Mode::Manual(_)) {
            return Err("--plan 不能与 --accept、--replace 或 --join 同用。");
        }
        if matches!(self.mode, Mode::Lines(_) | Mode::Manual(_)) && self.fingerprint.is_none() {
            return Err("--accept 或手动编辑需要先用 review 复核，并提供 --fingerprint。");
        }
        if (self.resume || self.state_file.is_some()) && (inputs < 2 || self.state_file.is_none()) {
            return Err("批次状态需要多文件批次，并提供 --state-file。");
        }
        let destination = match (self.output, self.directory, self.format) {
            (Some(_), None, None) if inputs != 1 => return Err("--out 只能用于单个输入文件。"),
            (Some(file), None, None) => {
                if !file.extension().is_some_and(|ext| {
                    ["txt", "epub", "azw3", "kfx"]
                        .iter()
                        .any(|allowed| ext.eq_ignore_ascii_case(allowed))
                }) {
                    return Err("--out 需要扩展名为 .txt、.epub、.azw3 或 .kfx 的输出文件。");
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
                    "请指定 --out 输出文件，或 --out-dir 已有目录和 --format txt|epub|azw3|kfx。",
                );
            }
        };
        Ok(Box::new(Export {
            progress: self.progress,
            cancel_file: self.cancel_file,
            destination,
            title: self.title,
            plan: self.plan,
            fingerprint: self.fingerprint,
            mode: self.mode,
            state_file: self.state_file,
            resume: self.resume,
        }))
    }
}

fn lines(value: &str) -> Parsed<Vec<usize>> {
    let mut seen = HashSet::new();
    value
        .split(',')
        .map(|part| {
            let line = part
                .parse::<usize>()
                .ok()
                .filter(|&line| line > 0 && part.bytes().all(|b| b.is_ascii_digit()))
                .ok_or("--accept 需要以英文逗号分隔的正整数行号。")?;
            if !seen.insert(line) {
                return Err("--accept 行号不能重复。");
            }
            Ok(line)
        })
        .collect()
}

fn value(args: &mut impl Iterator<Item = OsString>) -> Parsed<OsString> {
    let value = args.next().ok_or("选项缺少值。")?;
    if value.to_string_lossy().trim().is_empty()
        || matches!(
            value.to_str(),
            Some(
                "--" | "--json"
                    | "--text"
                    | "--protect"
                    | "--ad-word"
                    | "--allow-line"
                    | "--cleanup-rule"
                    | "--rules-file"
                    | "--watermarks"
                    | "--out"
                    | "--out-dir"
                    | "--format"
                    | "--apply-all"
                    | "--accept"
                    | "--replace"
                    | "--rename-heading"
                    | "--join"
                    | "--progress"
                    | "--cancel-file"
                    | "--fingerprint"
                    | "--title"
                    | "--plan"
                    | "--state-file"
                    | "--resume"
                    | "--help"
                    | "-h"
            )
        )
    {
        return Err("请在选项后提供有效值。");
    }
    Ok(value)
}

fn string(args: &mut impl Iterator<Item = OsString>) -> Parsed<String> {
    value(args)?
        .into_string()
        .map_err(|_| "选项值必须是有效文本。")
}

/// 规则包版本。只做追加，不覆盖内置规则。
const PACK_VERSION: u32 = 1;

/// JSON 规则包：四个数组都是可选，按文件里的顺序追加。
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

fn add_pack(content: &str, protect: &mut Vec<String>) -> Parsed<()> {
    let pack: RulesPack = serde_json::from_str(content).map_err(|_| "规则包格式无效。")?;
    if pack.version.is_some_and(|version| version != PACK_VERSION) {
        return Err("规则包版本不支持。");
    }
    if pack
        .name
        .as_deref()
        .is_some_and(|name| name.chars().count() > 60 || name.contains(['\r', '\n', '\0']))
    {
        return Err("规则包名称需为 1–60 个字符的单行文本。");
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
    if fs::metadata(&path).map_err(|_| "规则文件不可读取。")?.len() > 2 * 1024 * 1024 {
        return Err("规则文件过大。");
    }
    let content = fs::read_to_string(path).map_err(|_| "规则文件不可读取。")?;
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

pub(crate) fn parse(export: bool, mut args: impl Iterator<Item = OsString>) -> Parsed<Options> {
    let mut files = Vec::new();
    let mut json = false;
    let mut text = false;
    let mut protect = Vec::new();
    let mut config = ExportArgs::default();
    let mut paths_only = false;
    while let Some(arg) = args.next() {
        if arg.is_empty() {
            return Err("文件路径不能为空。");
        }
        if paths_only || !arg.to_string_lossy().starts_with('-') {
            files.push(PathBuf::from(arg));
            continue;
        }
        match arg.to_str() {
            Some("--") => paths_only = true,
            Some("--json") if !json => json = true,
            Some("--text") if !export && !text => text = true,
            Some("--protect") => protect.push(string(&mut args)?),
            Some("--ad-word") => protect.push(encode_custom_ad_word(&string(&mut args)?)),
            Some("--allow-line") => protect.push(encode_custom_allow_line(&string(&mut args)?)),
            Some("--cleanup-rule") => protect.push(encode_custom_rule(&string(&mut args)?)),
            Some("--watermarks") => protect.push(encode_custom_rule(r"@inline /(?:\[(?:最新网址[：:]?)?https?:\/\/[A-Za-z0-9._~:?&=%#\/-]+\]|【(?:最新网址[：:]?)?https?:\/\/[A-Za-z0-9._~:?&=%#\/-]+】|首发更新[@＠][A-Za-z0-9.]{2,40})/i =>")),
            Some("--rules-file") => add_rules(value(&mut args)?.into(), &mut protect)?,
            Some("--progress") if export && !config.progress => config.progress = true,
            Some("--cancel-file") if export && config.cancel_file.is_none() => {
                config.cancel_file = Some(value(&mut args)?.into());
            }
            Some("--state-file") if export && config.state_file.is_none() => {
                config.state_file = Some(value(&mut args)?.into());
            }
            Some("--resume") if export && !config.resume => config.resume = true,
            Some("--resume") if export && config.resume => return Err("--resume 不能重复指定。"),
            Some("--replace" | "--join" | "--rename-heading") if export => {
                let n = string(&mut args)?;
                let line = n
                    .parse::<usize>()
                    .ok()
                    .filter(|&v| v > 0 && n.bytes().all(|b| b.is_ascii_digit()))
                    .ok_or("请输入有效行号。")?;
                let edit = if arg == "--join" {
                    Revision::JoinNext(line)
                } else if arg == "--rename-heading" {
                    Revision::RenameHeading(line, string(&mut args)?)
                } else {
                    Revision::Replace(line, string(&mut args)?)
                };
                match &mut config.mode {
                    Mode::None => config.mode = Mode::Manual(vec![edit]),
                    Mode::Manual(edits) => edits.push(edit),
                    _ => return Err("手动编辑不能与自动采纳混用。"),
                }
            }
            Some("--out") if export && config.output.is_none() => {
                config.output = Some(value(&mut args)?.into());
            }
            Some("--out-dir") if export && config.directory.is_none() => {
                config.directory = Some(value(&mut args)?.into());
            }
            Some("--format") if export && config.format.is_none() => {
                config.format = Some(string(&mut args)?.to_ascii_lowercase());
            }
            Some("--title") if export && config.title.is_none() => {
                config.title = Some(string(&mut args)?);
            }
            Some("--plan") if export && config.plan.is_none() => {
                config.plan = Some(value(&mut args)?.into());
            }
            Some("--fingerprint") if export && config.fingerprint.is_none() => {
                let hash = string(&mut args)?;
                if hash.len() != 64 || !hash.bytes().all(|b| b.is_ascii_hexdigit()) {
                    return Err("--fingerprint 需要 review 给出的 64 位十六进制指纹。");
                }
                config.fingerprint = Some(hash.to_ascii_lowercase());
            }
            Some("--apply-all") if export && config.mode == Mode::None => config.mode = Mode::All,
            Some("--accept") if export && config.mode == Mode::None => {
                config.mode = Mode::Lines(lines(&string(&mut args)?)?);
            }
            _ => return Err("选项无效、重复或冲突。以连字符开头的文件名请放在 -- 后。"),
        }
    }
    if files.is_empty() {
        return Err("至少需要一个 TXT、EPUB 或 DOCX 文件。");
    }
    if export && !json && config.state_file.is_some() {
        return Err("--state-file 需要同时使用 --json，以便显示批次报告。");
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
        assert!(add_rules(unknown.clone(), &mut Vec::new()).is_err());
        fs::remove_file(unknown).ok();

        let version = temp_file("pack-version", r#"{"version":2,"exclude":["^第1章"]}"#);
        assert!(add_rules(version.clone(), &mut Vec::new()).is_err());
        fs::remove_file(version).ok();
    }

    #[test]
    fn text_rule_file_still_reads_line_by_line() {
        let path = temp_file("pack-text", "# 注释\n某词 => 某替换\n");
        let mut protect = Vec::new();
        assert_eq!(add_rules(path.clone(), &mut protect), Ok(()));
        fs::remove_file(path).ok();
        assert_eq!(protect, [encode_custom_rule("某词 => 某替换")]);
    }
}
