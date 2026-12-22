//! User-supplied cleanup entries transported through the existing allow-list
//! channel. The desktop bridge keeps its old `allowlist: Vec<String>` shape;
//! entries beginning with U+001F carry one custom item:
//!
//! - `\u{1f}ad:<literal phrase>`: conservative whole-line/leading ad phrase;
//! - `\u{1f}allow:<exact trimmed line>`: no suggestion may touch that line;
//! - `\u{1f}rule:<find => replace>`: per-line literal or `/regex/flags` replacement.
//!
//! Custom regex rules are line-scoped and must not match the empty string.
//! They run only after the built-in cleanup for a line and never touch
//! headings, separators, protected lines or exact-whitelisted lines.

use std::collections::HashSet;

use regex::{Regex, RegexBuilder, RegexSet};

use super::rules;

pub(super) const ENTRY_PREFIX: char = '\u{1f}';
pub(super) const AD_TAG: &str = "ad:";
pub(super) const ALLOW_TAG: &str = "allow:";
pub(super) const RULE_TAG: &str = "rule:";
pub(super) const EXCLUDE_TAG: &str = "exclude:";
pub(super) const AD_REASON: &str = "自定义广告词";
pub(super) const RULE_REASON: &str = "自定义规则";

const MAX_AD_WORDS: usize = 500;
const MAX_ALLOW_LINES: usize = 2000;
const MAX_RULES: usize = 200;
const MAX_EXCLUDES: usize = 200;
const MAX_FIND_CHARS: usize = 2000;
const MAX_REPLACE_CHARS: usize = 4096;

#[derive(Default)]
pub(super) struct CustomConfig {
    allow_lines: Vec<String>,
    allow_set: HashSet<String>,
    ad_words: Vec<String>,
    ad_any: Option<Regex>,
    rules: Vec<Rule>,
    rule_any: Option<RegexSet>,
    /// 行级排除规则：命中整行的行不参与章首、卷首判定。
    pub(super) excludes: Vec<String>,
}

enum RuleKind {
    Plain(String),
    Regex(Regex),
}

struct Rule {
    inline_only: bool,
    kind: RuleKind,
    replacement: String,
}

fn push_limited(out: &mut String, text: &str, limit: usize) -> bool {
    if out.len().saturating_add(text.len()) > limit {
        return false;
    }
    out.push_str(text);
    true
}

fn append_capture(caps: &regex::Captures<'_>, name: &str, out: &mut String, limit: usize) -> bool {
    let text = if let Ok(index) = name.parse::<usize>() {
        caps.get(index).map(|matched| matched.as_str())
    } else {
        caps.name(name).map(|matched| matched.as_str())
    };
    text.is_none_or(|value| push_limited(out, value, limit))
}

/// Expand the regex replacement syntax accepted by the `regex` crate while
/// enforcing a hard output limit before any large string is allocated.
fn expand_limited(
    caps: &regex::Captures<'_>,
    replacement: &str,
    out: &mut String,
    limit: usize,
) -> bool {
    let bytes = replacement.as_bytes();
    let mut at = 0;
    while at < bytes.len() {
        if bytes[at] != b'$' {
            let ch = replacement[at..].chars().next().unwrap_or('\u{fffd}');
            if !push_limited(out, &replacement[at..at + ch.len_utf8()], limit) {
                return false;
            }
            at += ch.len_utf8();
            continue;
        }
        if at + 1 >= bytes.len() {
            return push_limited(out, "$", limit);
        }
        if bytes[at + 1] == b'$' {
            if !push_limited(out, "$", limit) {
                return false;
            }
            at += 2;
            continue;
        }
        if bytes[at + 1] == b'{' {
            if let Some(close) = replacement[at + 2..].find('}') {
                let name = &replacement[at + 2..at + 2 + close];
                if !append_capture(caps, name, out, limit) {
                    return false;
                }
                at += 2 + close + 1;
                continue;
            }
            if !push_limited(out, "$", limit) {
                return false;
            }
            at += 1;
            continue;
        }
        let mut end = at + 1;
        while end < bytes.len() && (bytes[end].is_ascii_alphanumeric() || bytes[end] == b'_') {
            end += 1;
        }
        if end == at + 1 {
            if !push_limited(out, "$", limit) {
                return false;
            }
            at += 1;
            continue;
        }
        if !append_capture(caps, &replacement[at + 1..end], out, limit) {
            return false;
        }
        at = end;
    }
    true
}

impl Rule {
    /// Returns `Err(())` as soon as this rule would grow the line past `limit`.
    fn apply(&self, text: &str, limit: usize) -> Result<Option<String>, ()> {
        match &self.kind {
            RuleKind::Plain(find) => {
                if !text.contains(find) {
                    return Ok(None);
                }
                let mut out = String::new();
                let mut last = 0;
                for (position, _) in text.match_indices(find) {
                    if !push_limited(&mut out, &text[last..position], limit)
                        || !push_limited(&mut out, &self.replacement, limit)
                    {
                        return Err(());
                    }
                    last = position + find.len();
                }
                if !push_limited(&mut out, &text[last..], limit) {
                    return Err(());
                }
                Ok((out != text).then_some(out))
            }
            RuleKind::Regex(regex) => {
                if !regex.is_match(text) {
                    return Ok(None);
                }
                let mut out = String::new();
                let mut last = 0;
                for caps in regex.captures_iter(text) {
                    let Some(matched) = caps.get(0) else {
                        return Err(());
                    };
                    if !push_limited(&mut out, &text[last..matched.start()], limit)
                        || !expand_limited(&caps, &self.replacement, &mut out, limit)
                    {
                        return Err(());
                    }
                    last = matched.end();
                }
                if !push_limited(&mut out, &text[last..], limit) {
                    return Err(());
                }
                Ok((out != text).then_some(out))
            }
        }
    }
}

impl CustomConfig {
    pub(super) fn exact_allowed(&self, raw: &str) -> bool {
        !self.allow_set.is_empty() && self.allow_set.contains(raw.trim())
    }

    pub(super) fn ad_word_hit(&self, raw: &str) -> bool {
        if self.ad_words.is_empty() {
            return false;
        }
        if self.ad_any.as_ref().is_some_and(|any| !any.is_match(raw)) {
            return false;
        }
        rules::custom_ad_word(raw, &self.ad_words)
    }

    /// Apply custom rules in order to the trimmed line while preserving its
    /// original leading whitespace. Returns `Some("")` when the line becomes
    /// empty (whole-line deletion) and `None` when no rule changes it.
    pub(super) fn apply_rules(&self, raw: &str) -> Option<String> {
        if self.rules.is_empty() {
            return None;
        }
        let trimmed = raw.trim();
        if !self
            .rule_any
            .as_ref()
            .is_some_and(|set| set.is_match(trimmed))
        {
            return None;
        }
        let leading_len = raw.len() - raw.trim_start().len();
        let leading = &raw[..leading_len];
        let limit = super::MAX_REVIEW_LINE_BYTES.saturating_sub(leading_len);
        if trimmed.len() > limit {
            return None;
        }
        let mut text = trimmed.to_owned();
        let mut changed = false;
        for rule in &self.rules {
            match rule.apply(&text, limit) {
                Ok(Some(next)) if rule.inline_only && next.trim().is_empty() => {}
                Ok(Some(next)) => {
                    text = next;
                    changed = true;
                }
                Ok(None) => {}
                // Never keep expanding a line past the review-line limit.
                Err(()) => return None,
            }
        }
        if !changed {
            return None;
        }
        let result = text.trim();
        Some(if result.is_empty() {
            String::new()
        } else {
            format!("{leading}{result}")
        })
    }
}

pub(super) fn encode(tag: &str, value: &str) -> String {
    format!("{ENTRY_PREFIX}{tag}{value}")
}

pub(super) fn parse(allowlist: &[String]) -> Result<(Vec<String>, CustomConfig), String> {
    let mut plain = Vec::new();
    let mut config = CustomConfig::default();
    let mut seen_ad = HashSet::new();
    let mut seen_allow = HashSet::new();
    let mut set_patterns = Vec::new();
    for entry in allowlist {
        let Some(rest) = entry.strip_prefix(ENTRY_PREFIX) else {
            plain.push(entry.clone());
            continue;
        };
        if let Some(word) = rest.strip_prefix(AD_TAG) {
            let word = word.trim();
            let length = word.chars().count();
            if !(2..=30).contains(&length) || word.contains(['\r', '\n', '\0']) {
                return Err("自定义广告词需为 2–30 个字符。".into());
            }
            if config.ad_words.len() >= MAX_AD_WORDS && !seen_ad.contains(word) {
                return Err(format!("自定义广告词最多 {MAX_AD_WORDS} 条。"));
            }
            if seen_ad.insert(word.to_owned()) {
                config.ad_words.push(word.to_owned());
            }
        } else if let Some(line) = rest.strip_prefix(ALLOW_TAG) {
            let line = line.trim();
            if line.is_empty() || line.chars().count() > 200 || line.contains(['\r', '\n', '\0']) {
                return Err("整行白名单每条需为 1–200 个字符的单行文本。".into());
            }
            if config.allow_lines.len() >= MAX_ALLOW_LINES && !seen_allow.contains(line) {
                return Err(format!("整行白名单最多 {MAX_ALLOW_LINES} 条。"));
            }
            if seen_allow.insert(line.to_owned()) {
                config.allow_lines.push(line.to_owned());
            }
        } else if let Some(rule) = rest.strip_prefix(RULE_TAG) {
            let rule = rule.trim();
            if rule.is_empty() {
                continue;
            }
            if config.rules.len() >= MAX_RULES {
                return Err(format!("自定义规则最多 {MAX_RULES} 条。"));
            }
            let index = config.rules.len() + 1;
            let (parsed, set_pattern) = parse_rule(index, rule)?;
            config.rules.push(parsed);
            set_patterns.push(set_pattern);
        } else if let Some(pattern) = rest.strip_prefix(EXCLUDE_TAG) {
            let pattern = pattern.trim();
            if pattern.is_empty() {
                continue;
            }
            if pattern.chars().count() > MAX_FIND_CHARS {
                return Err(format!("排除规则每条最多 {MAX_FIND_CHARS} 个字符。"));
            }
            if config.excludes.len() >= MAX_EXCLUDES {
                return Err(format!("排除规则最多 {MAX_EXCLUDES} 条。"));
            }
            Regex::new(pattern).map_err(|error| {
                format!("第 {} 条排除规则无效：{error}", config.excludes.len() + 1)
            })?;
            if !config.excludes.iter().any(|known| known == pattern) {
                config.excludes.push(pattern.to_owned());
            }
        } else {
            return Err("自定义清理条目格式无效。".into());
        }
    }
    if !config.ad_words.is_empty() {
        let alternation = config
            .ad_words
            .iter()
            .map(|word| regex::escape(word))
            .collect::<Vec<_>>()
            .join("|");
        config.ad_any = Some(
            RegexBuilder::new(&alternation)
                .case_insensitive(true)
                .build()
                .map_err(|_| "自定义广告词无法建立匹配。".to_owned())?,
        );
    }
    if !set_patterns.is_empty() {
        config.rule_any = Some(
            RegexSet::new(&set_patterns)
                .map_err(|error| format!("自定义规则无法建立匹配：{error}"))?,
        );
    }
    config.allow_set = config.allow_lines.iter().cloned().collect();
    Ok((plain, config))
}

fn closing_slash(pattern: &str) -> Option<usize> {
    let mut escaped = false;
    for (index, ch) in pattern.char_indices().skip(1) {
        if escaped {
            escaped = false;
            continue;
        }
        if ch == '\\' {
            escaped = true;
            continue;
        }
        if ch == '/' {
            return Some(index);
        }
    }
    None
}

fn parse_rule(index: usize, raw: &str) -> Result<(Rule, String), String> {
    let inline_only = raw.starts_with("@inline ");
    let raw = raw.strip_prefix("@inline ").unwrap_or(raw);
    let Some((pattern, replacement)) = raw.split_once("=>") else {
        return Err(format!("自定义规则第 {index} 条缺少“=>”。"));
    };
    let pattern = pattern.trim();
    let replacement = replacement.trim();
    if pattern.is_empty() {
        return Err(format!("自定义规则第 {index} 条缺少查找内容。"));
    }
    if replacement.chars().count() > MAX_REPLACE_CHARS || replacement.contains(['\r', '\n', '\0']) {
        return Err(format!(
            "自定义规则第 {index} 条替换文本不能含换行或空字符，且不超过 {MAX_REPLACE_CHARS} 个字符。"
        ));
    }
    let (kind, set_pattern) = if pattern.starts_with('/') {
        let Some(close) = closing_slash(pattern) else {
            return Err(format!("自定义规则第 {index} 条缺少结束斜杠“/”。"));
        };
        let inner = &pattern[1..close];
        let flags = &pattern[close + 1..];
        if inner.is_empty() {
            return Err(format!("自定义规则第 {index} 条缺少查找内容。"));
        }
        if inner.chars().count() > MAX_FIND_CHARS {
            return Err(format!(
                "自定义规则第 {index} 条查找内容不能超过 {MAX_FIND_CHARS} 个字符。"
            ));
        }
        let (mut ci, mut multi, mut dot, mut ignore, mut unicode) =
            (false, false, false, false, true);
        for flag in flags.chars() {
            match flag {
                'g' => {}
                'i' => ci = true,
                'm' => multi = true,
                's' => dot = true,
                'x' => ignore = true,
                'u' => unicode = true,
                _ => {
                    return Err(format!(
                        "自定义规则第 {index} 条包含不支持的正则标志“{flag}”；支持 g、i、m、s、u、x。"
                    ));
                }
            }
        }
        let regex = RegexBuilder::new(inner)
            .case_insensitive(ci)
            .multi_line(multi)
            .dot_matches_new_line(dot)
            .ignore_whitespace(ignore)
            .unicode(unicode)
            .build()
            .map_err(|error| format!("自定义规则第 {index} 条正则无效：{error}"))?;
        if regex.is_match("") {
            return Err(format!(
                "自定义规则第 {index} 条能匹配空文本，已拒绝；请加上必要的边界。"
            ));
        }
        let mut set_pattern = String::new();
        let mut flags = String::new();
        if ci {
            flags.push('i');
        }
        if multi {
            flags.push('m');
        }
        if dot {
            flags.push('s');
        }
        if ignore {
            flags.push('x');
        }
        if !flags.is_empty() {
            set_pattern.push_str("(?");
            set_pattern.push_str(&flags);
            set_pattern.push(')');
        }
        set_pattern.push_str(inner);
        (RuleKind::Regex(regex), set_pattern)
    } else {
        if pattern.chars().count() > MAX_FIND_CHARS {
            return Err(format!(
                "自定义规则第 {index} 条查找内容不能超过 {MAX_FIND_CHARS} 个字符。"
            ));
        }
        (RuleKind::Plain(pattern.to_owned()), regex::escape(pattern))
    };
    Ok((
        Rule {
            inline_only,
            kind,
            replacement: replacement.to_owned(),
        },
        set_pattern,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entries(items: &[&str]) -> Vec<String> {
        items.iter().map(|item| (*item).to_owned()).collect()
    }

    #[test]
    fn parses_entries_and_rejects_invalid_rules() {
        let (plain, config) = parse(&entries(&[
            "保护词",
            "\u{1f}ad:示例广告词",
            "\u{1f}allow:示例整行",
            "\u{1f}rule:旧词 => 新词",
            "\u{1f}rule:/广告\\d+/i =>",
        ]))
        .unwrap();
        assert_eq!(plain, ["保护词"]);
        assert_eq!(config.ad_words, ["示例广告词"]);
        assert!(config.exact_allowed("  示例整行  "));

        for (raw, expected) in [
            ("\u{1f}ad:x", "自定义广告词"),
            ("\u{1f}rule:没有箭头", "缺少“=>”"),
            ("\u{1f}rule:/[/ =>", "正则无效"),
            ("\u{1f}rule:/.*/ =>", "空文本"),
            ("\u{1f}rule:/广告/y =>", "正则标志"),
            ("\u{1f}rule:/a/b/i =>", "正则标志"),
            ("\u{1f}rule: => 替换", "查找内容"),
            ("\u{1f}unknown:内容", "格式无效"),
        ] {
            let Err(error) = parse(&entries(&[raw])) else {
                panic!("invalid custom entry accepted: {raw}");
            };
            assert!(error.contains(expected), "{error} <- {raw}");
        }
    }

    #[test]
    fn chained_rule_expansion_stops_at_the_line_limit() {
        let line = "a".repeat(100);
        let allowed = 100 * 100; // 10,000 bytes with one rule: still reviewable.
        let first = format!("\u{1f}rule:/^(.+)$/ => {}", "${1}".repeat(100));
        let (_, config) = parse(&entries(&[first.as_str()])).unwrap();
        let applied = config.apply_rules(&line).unwrap();
        assert_eq!(applied.len(), allowed);

        let twice = format!("\u{1f}rule:/^(.+)$/ => {}", "${1}".repeat(200));
        let (_, config) = parse(&entries(&[twice.as_str(), twice.as_str()])).unwrap();
        assert_eq!(config.apply_rules(&line), None);

        let plain = format!("\u{1f}rule:aa => {}", "b".repeat(4096));
        let (_, config) = parse(&entries(&[plain.as_str()])).unwrap();
        assert_eq!(config.apply_rules(&"aa".repeat(10)), None);
    }
}
