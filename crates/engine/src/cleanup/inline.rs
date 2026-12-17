//! Remove only identified fragments. Untouched whitespace, punctuation and
//! line endings are not normalized as a side effect of editing a paragraph.

use std::borrow::Cow;
use std::sync::LazyLock;

use regex::Regex;

use super::rules::url_start;
use crate::chapter_candidate::{RecognitionMode, recognize};
use crate::volume::volume_heading;

fn enough_text(text: &str) -> bool {
    text.chars().filter(|c| c.is_alphanumeric()).take(4).count() == 4
}

fn suffix(text: &str) -> Option<usize> {
    static STAMP: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
        r"(?:[@＠]精华(?:\\?[/／])?书阁[A-Za-z0-9·.*＊_-]{0,32}首发更新[~～]*(?:[（(]本章未完[!！]?[）)])?|(?:首发|首次)更新[@＠]|7017k)$"
    ).expect("valid terminal site stamp")
    });
    static PROMO: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
            r"(?:请记住本书首发域名|(?:天才)?一秒记住(?:本站地址)?|最新网址",
            r"|更多(?:精彩)?(?:小说|章节|内容)[，,]?\s*请(?:访问|关注|收藏)?)\s*[:：]?\s*$"
        ))
        .expect("valid terminal site promotion")
    });
    let start = if let Some(stamp) = STAMP.find(text) {
        stamp.start()
    } else {
        let domain = url_start(text)?;
        PROMO.find(&text[..domain])?.start()
    };
    let prefix = &text[..start];
    prefix
        .ends_with(|c: char| c.is_whitespace() || "。！？.!?、".contains(c))
        .then_some(start)
}

fn remove_paging(text: &str) -> Option<Cow<'_, str>> {
    static PAGE: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
        r"[（(【\[]\s*本章未完\s*[，,、！!。.]?\s*(?:请翻页|请?点击下一页(?:继续阅读)?)?\s*[）)】\]]",
        r"|本章未完[，,]?\s*(?:请翻页|请?点击下一页(?:继续阅读)?)$"
    )).expect("valid inline paging marker")
    });
    if !text.contains("本章未完") {
        return Some(Cow::Borrowed(text));
    }
    for marker in PAGE.find_iter(text) {
        let token = marker.as_str();
        let valid = match token.chars().next()? {
            '（' => token.ends_with('）'),
            '(' => token.ends_with(')'),
            '【' => token.ends_with('】'),
            '[' => token.ends_with(']'),
            '本' => text[..marker.start()].ends_with(['。', '！', '？', '.', '!', '?']),
            _ => false,
        };
        if marker.start() == 0 || !valid {
            return None;
        }
    }
    Some(PAGE.replace_all(text, ""))
}

pub(super) fn replacement(raw: &str) -> Option<(&'static str, String)> {
    let text = raw.trim();
    if !text.contains("本章未完")
        && !text.contains("首发更新")
        && !text.contains("首次更新")
        && !text.ends_with("7017k")
        && !(text.contains('.')
            && (text.contains("记住") || text.contains("最新网址") || text.contains("更多")))
    {
        return None;
    }
    if text.contains(['“', '”', '「', '」', '『', '』', '《', '》', '"', '‘', '’'])
        || text.contains("字样")
        || text.contains("写着")
        || recognize(text, RecognitionMode::Loose).is_some()
        || volume_heading(text, RecognitionMode::Strict).is_some()
    {
        return None;
    }
    let start = raw.len() - raw.trim_start().len();
    let end = start + text.len();
    let stop = suffix(text);
    let body = &text[..stop.unwrap_or(text.len())];
    let cleaned = remove_paging(body)?;
    // Removing a marker can expose a promotion immediately after punctuation.
    // Keep it for review, but do not count it as retained prose.
    let retained = if cleaned == body {
        &cleaned
    } else {
        &cleaned[..suffix(&cleaned).unwrap_or(cleaned.len())]
    };
    let reason = match (stop, cleaned != body) {
        (Some(_), true) => "段尾推广与分页残片",
        (Some(_), false) => "段尾推广水印",
        (None, true) => "段内分页残片",
        (None, false) => return None,
    };
    // Paging markers must not count toward the minimum retained prose.
    enough_text(retained).then(|| (reason, format!("{}{cleaned}{}", &raw[..start], &raw[end..])))
}
