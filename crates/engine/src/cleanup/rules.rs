//! Conservative full-line evidence. No free-text suffix follows a URL,
//! and merely mentioning a site or an app is insufficient.

use std::collections::HashSet;
use std::sync::LazyLock;

use regex::Regex;

use super::lexicon::{AMBIGUOUS, SITES, SUFFIXES};
use crate::chapter_candidate::{matches_ad_chapter_title, utf16_len};
use crate::structure::is_heading_ad;

static SITE_SET: LazyLock<HashSet<&str>> = LazyLock::new(|| SITES.iter().copied().collect());
static URL: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(concat!(
        r"(?i)(?:https?://)?(?:[a-z0-9][a-z0-9-]*\.)+",
        r"(?:com|net|cc|la|info|org|cn|me|tv|xyz|co|so|io|top|club|vip|app|site|online|store|book|wang|xin|ren|icu|link|pro|mobi)",
        r"(?::[0-9]{1,5})?(?:[/#?][a-z0-9%./?=&_:#@+~-]*)?[。.]?$"
    )).expect("valid URL suffix")
});

pub(super) fn url_start(text: &str) -> Option<usize> {
    URL.find(text).map(|m| m.start())
}

fn unwrap(text: &str) -> &str {
    let text = text.trim_start_matches(['@', '＠', '※', '★', '☆']).trim();
    for (open, close) in [
        ('【', '】'),
        ('[', ']'),
        ('［', '］'),
        ('（', '）'),
        ('(', ')'),
    ] {
        if let Some(inner) = text.strip_prefix(open).and_then(|s| s.strip_suffix(close)) {
            return inner.trim();
        }
    }
    text
}

fn site(text: &str, has_domain: bool) -> bool {
    SITE_SET.contains(text)
        || (has_domain && AMBIGUOUS.contains(&text))
        || SUFFIXES.iter().any(|suffix| {
            text.strip_suffix(suffix)
                .is_some_and(|name| SITE_SET.contains(name) || AMBIGUOUS.contains(&name))
        })
}

pub(super) fn repeat_threshold(text: &str) -> Option<u8> {
    static REPEATED: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
            r"^(?:本站(?:所有|发布的|所载|提供的)?(?:小说|作品|内容)(?:均为|皆为|为|均系)转载作品",
            r"|(?:天才)?一秒记住本站(?:地址|网址|域名)?[：:a-zA-Z0-9.。-]*(?:手机版阅读网址[：:a-zA-Z0-9.。-]*)?",
            r"|本站(?:网址|域名|地址)[：:a-zA-Z0-9.。-]+)$"
        )).expect("valid repeated watermark form")
    });
    if text.len() > 180
        || !text.starts_with([
            '本', '天', '一', '网', '掌', '得', '书', '大', '【', '[', '＠', '@',
        ])
    {
        return None;
    }
    if text == "网站即将关闭" {
        return Some(2);
    }
    (utf16_len(text) <= 60 && (AMBIGUOUS.contains(&unwrap(text)) || REPEATED.is_match(text)))
        .then_some(3)
}

fn domain_line(text: &str) -> Option<&'static str> {
    static PROMO: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
            r"^(?:请记住本书首发(?:域名|网址)?|(?:天才)?一秒记住(?:本站(?:地址|网址|域名)?)?",
            r"|(?:请记住|请牢记|请收藏)?本站(?:地址|域名|网址)?|首发域名|最新地址|最新网址|最新域名|永久地址",
            r"|(?:顶点)?手机版(?:更新最快|阅读)?网址|手机阅读网址|手机用户请浏览",
            r"|(?:看)?(?:更多(?:精彩|精校|香艳)?(?:小说|内容|章节)|最新章节|全文阅读|全本小说|免费小说|无弹窗小说)",
            r"[，,]?\s*(?:尽在|请访问|就上|请上|请登录|请搜索|请认准)(?:(?:知轩|星舞)藏书下载)?)$"
        )).expect("valid promotion prefix")
    });
    let start = url_start(text)?;
    if start == 0 {
        return Some("整行网址");
    }
    let prefix =
        text[..start].trim_end_matches(|c: char| c.is_whitespace() || "：:,，·—-".contains(c));
    if site(unwrap(prefix), true) {
        return Some("站名与网址");
    }
    if PROMO.is_match(prefix) {
        return Some("推广语与网址");
    }
    let name = prefix.strip_prefix("一秒记住")?;
    site(unwrap(name), false).then_some("站名与网址")
}

fn whole_prompt(text: &str) -> Option<&'static str> {
    static PAGING: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
        r"^本章(?:未完|已完|完)\s*[，,、！!。.]?\s*(?:请翻页|请?点击下一页(?:继续阅读)?)[！!。.]?$"
    ).expect("valid paging prompt")
    });
    static APP: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
        r"(?i)^(?:(?:网页版章节内容慢[，,]?\s*)?(?:请退出转码页面[，,。!！]?\s*)?(?:请)?下载爱阅",
        r"(?:\s*(?:app|小说|客户端|电子书))?(?:\s*(?:阅读|查看|畅读)?(?:最新章节|最新内容|全文|全书))?",
        r"|请退出转码页面|为您提供大神|网站即将关闭[，,]请记住本站(?:网址|域名)?",
        r"|换源\s*app(?:[，,]?\s*同时查看(?:本书在)?多个站点(?:的最新章节)?)?)[。！!.]?[】]?$"
    )).expect("valid app watermark")
    });
    static SOCIAL: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
        r"^(?:(?:[Qq]{2}|客服QQ|微信|客服微信|书友群|读者群|交流群|[Qq]{2}群)\s*[:：]\s*[a-zA-Z0-9_-]{4,20}",
        r"|(?:微信)?公众号\s*[:：]\s*(?:[a-zA-Z0-9_-]{4,20}|[一-龥]{2,8})",
        r"|关注公众号\s*[:：]\s*(?:[a-zA-Z0-9_-]{4,20}|[一-龥]{2,8})|(?:书友群|[Qq]{2}群)\s*[0-9]{5,15})$"
    )).expect("valid contact line")
    });
    static SOURCE: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
        r"^(?:本书|本作品|本文|此文|该书|全集|全本)由[^，。！？他她我你您它]{0,10}(?:整理上传|整理|制作|上传|提供|收集|扫校)[~～。.]*$"
    ).expect("valid attribution")
    });
    static LOOSE: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
        r"^(?:最[\s.·]{1,2}新[\s.·]{1,2}小[\s.·]{1,2}说|一[\s.·]{1,2}秒[\s.·]{1,2}记[\s.·]{1,2}住",
        r"|笔[\s.·]{1,2}趣[\s.·]{1,2}阁|顶[\s.·]{1,2}点[\s.·]{1,2}小[\s.·]{1,2}说|加入\s+书签)$"
    )).expect("valid spaced watermark")
    });
    let plain = unwrap(text.trim_end_matches(['。', '.', '！', '!']));
    if PAGING.is_match(plain) {
        return Some("翻页提示");
    }
    if APP.is_match(text) {
        return Some("阅读应用推广");
    }
    if SOCIAL.is_match(text) {
        return Some("社群或推广账号");
    }
    if SOURCE.is_match(text) {
        return Some("整理上传声明");
    }
    if LOOSE.is_match(text) {
        return Some("拆字水印");
    }
    if exact_prompt(plain) {
        return Some("独立站点提示");
    }
    if let Some(rest) = plain.strip_prefix("一秒记住")
        && site(unwrap(rest), false)
    {
        return Some("站点记忆提示");
    }
    navigation(text).then_some("站点导航栏")
}

fn exact_prompt(plain: &str) -> bool {
    matches!(
        plain.trim_end_matches(['：', ':']),
        "请记住本书首发"
            | "请记住本书首发域名"
            | "请记住本站"
            | "请牢记本站"
            | "请收藏本站"
            | "收藏本站"
            | "一秒记住"
            | "天才一秒记住"
            | "本站域名"
            | "本站网址"
            | "本站地址"
            | "首发域名"
            | "最新网址"
            | "最新地址"
            | "最新域名"
            | "手机版阅读"
            | "手机版阅读网址"
            | "手机版网址"
            | "手机阅读网址"
            | "手机用户请浏览"
            | "最快更新最新章节"
            | "加入书签"
            | "加入书签，方便阅读"
            | "加入书签方便阅读"
            | "加入书签，方便下次阅读"
            | "章节错误，点此举报"
            | "点此举报"
            | "返回目录"
            | "点击下一页"
            | "点击下一页继续阅读"
            | "请翻页"
            | "翻页继续"
            | "请翻页继续"
            | "请点击下一页"
            | "请重新刷新页面"
            | "内容更新后，请重新刷新页面"
            | "正在手打中"
            | "内容版权归原作者所有"
    )
}

fn navigation(text: &str) -> bool {
    let mut count = 0;
    for item in text
        .split(|c: char| c.is_whitespace() || "|｜、，,".contains(c))
        .filter(|s| !s.is_empty())
    {
        if !matches!(
            item,
            "加入书签"
                | "加入书架"
                | "推荐本书"
                | "我的书架"
                | "错误报告"
                | "章节报错"
                | "返回书页"
                | "返回目录"
                | "上一章"
                | "下一章"
                | "章节目录"
        ) {
            return false;
        }
        count += 1;
    }
    count >= 2
}

pub(super) fn whole(text: &str) -> Option<&'static str> {
    static BROWSER: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
        r"^(?:看《[^《》]{1,24}》)?最快更新请浏览器输入[-a-zA-Z0-9./:： ]+(?:到进行查看|进行查看|查看)?[。.]?$"
    ).expect("valid browser prompt")
    });
    if text.len() > 270 || utf16_len(text) > 90 {
        return None;
    }
    if text.starts_with('第') && matches_ad_chapter_title(text) {
        return Some("免费阅读广告标题");
    }
    if text.starts_with("更新时间") && is_heading_ad(text) {
        return Some("更新时间与字数记录");
    }
    if text.contains("最快更新请浏览器输入") && BROWSER.is_match(text) {
        return Some("浏览器推广提示");
    }
    if text.contains(['“', '”', '「', '」', '『', '』', '《', '》', '"', '‘', '’']) {
        return None;
    }
    let core = unwrap(text);
    if core.contains('.')
        && let Some(reason) = domain_line(core)
    {
        return Some(reason);
    }
    if utf16_len(text) > 60 {
        return None;
    }
    if core.len() <= 64 && site(core, false) {
        return Some("独立阅读站名");
    }
    whole_prompt(text)
}
