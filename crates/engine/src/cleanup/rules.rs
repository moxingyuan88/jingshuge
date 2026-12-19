//! Conservative full-line evidence. No free-text suffix follows a URL,
//! and merely mentioning a site or an app is insufficient.

use std::collections::HashSet;
use std::sync::LazyLock;

use regex::Regex;

use super::lexicon::{AMBIGUOUS, NAV_PHRASES, PHRASES, SITES, SUFFIXES, WEAK_PHRASES};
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

static DOMAIN_ANY: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(concat!(
        r"(?i)[a-z0-9-]{1,63}\.",
        r"(?:com|net|cc|la|info|org|cn|me|tv|xyz|co|so|io|top|club|vip|app|site|online|store|book|wang|xin|ren|icu|link|pro|mobi)\b"
    ))
    .expect("valid embedded domain")
});

fn contains_domain(text: &str) -> bool {
    DOMAIN_ANY.is_match(text)
}

static BRACKET_NOTE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"[【（(][^】）)]{0,16}[】）)]").expect("valid bracket note"));

static SITE_FORMS: LazyLock<Vec<String>> = LazyLock::new(|| {
    let mut forms = Vec::new();
    for site in SITES.iter().chain(AMBIGUOUS.iter()) {
        forms.push((*site).to_owned());
        for suffix in SUFFIXES {
            forms.push(format!("{site}{suffix}"));
        }
    }
    forms.sort_by_key(|form| std::cmp::Reverse(form.chars().count()));
    forms.dedup();
    forms
});

fn escaped_alternation<'a>(items: impl Iterator<Item = &'a str>) -> String {
    items.map(regex::escape).collect::<Vec<_>>().join("|")
}

static PHRASES_DESC: LazyLock<Vec<&'static str>> = LazyLock::new(|| {
    let mut phrases = PHRASES.to_vec();
    phrases.sort_by_key(|phrase| std::cmp::Reverse(utf16_len(phrase)));
    phrases
});

static ALL_PHRASES_DESC: LazyLock<Vec<&'static str>> = LazyLock::new(|| {
    let mut phrases = PHRASES
        .iter()
        .chain(WEAK_PHRASES.iter())
        .chain(NAV_PHRASES.iter())
        .copied()
        .collect::<Vec<_>>();
    phrases.sort_by_key(|phrase| std::cmp::Reverse(utf16_len(phrase)));
    phrases.dedup();
    phrases
});

static LEGACY_SIGNAL: LazyLock<Regex> = LazyLock::new(|| {
    let mut items = ALL_PHRASES_DESC.to_vec();
    items.extend(["秒记住", "换源", "网站即将关闭", "请重新刷新页面"]);
    Regex::new(&escaped_alternation(items.into_iter())).expect("valid legacy advertisement signal")
});

static REPEAT_HINT: LazyLock<Regex> = LazyLock::new(|| {
    let items = [
        "一秒记住",
        "秒记住",
        "请记住本书",
        "请记住本站",
        "记住本站",
        "本站域名",
        "本站网址",
        "本站地址",
        "首发域名",
        "手机版阅读",
        "手机用户请",
        "更新最快",
        "最快更新",
        "为您提供大神",
        "网站即将关闭",
        "下载爱阅",
        "转载作品",
        "请务必保存",
        "下次还能查看",
        "保存好书签",
        "请收藏本站",
        "收藏本站",
        "请牢记本站",
        "防止失联",
        "更多章节请",
        "最新章节请",
        "内容版权归",
        "点此举报",
        "正在手打中",
        "换源app",
        "换源 app",
        "更新不易",
        "记得分享",
        "请退出转码页面",
    ];
    Regex::new(&escaped_alternation(items.into_iter())).expect("valid repeated watermark hint")
});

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
    if text.len() > 180 {
        return None;
    }
    if text == "网站即将关闭" {
        return Some(2);
    }
    if utf16_len(text) > 60 {
        return None;
    }
    if AMBIGUOUS.contains(&unwrap(text)) || REPEATED.is_match(text) {
        return Some(3);
    }
    REPEAT_HINT.is_match(text).then_some(3)
}

fn domain_line(text: &str) -> Option<&'static str> {
    // Legacy ad collection also accepted a domain immediately followed by a
    // `txt小说` label, e.g. `www.example.comtxt小说-示例站`. Keep this narrow:
    // a normal URL match still owns every well-formed URL line.
    static GLUED_TXT_NOVEL: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
            r"(?i)^(?:https?://)?(?:[a-z0-9][a-z0-9-]*\.)+",
            r"(?:com|net|cc|la|info|org|cn|me|tv|xyz|co|so|io|top|club|vip|app|site|online|store|book|wang|xin|ren|icu|link|pro|mobi)",
            r"txt小说[-—：:]?[\u4e00-\u9fff]{1,12}$"
        ))
        .expect("valid glued txt-novel expression")
    });
    static PROMO: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(concat!(
            r"^(?:请记住本书首发(?:域名|网址)?|(?:天才)?一秒记住(?:本站(?:地址|网址|域名)?)?",
            r"|(?:请记住|请牢记|请收藏)?本站(?:地址|域名|网址)?|首发域名|最新地址|最新网址|最新域名|永久地址",
            r"|(?:顶点)?手机版(?:更新最快|阅读)?网址|手机阅读网址|手机用户请浏览",
            r"|(?:看)?(?:更多(?:精彩|精校|香艳)?(?:小说|内容|章节)|最新章节|全文阅读|全本小说|免费小说|无弹窗小说)",
            r"[，,]?\s*(?:尽在|请访问|就上|请上|请登录|请搜索|请认准)(?:(?:知轩|星舞)藏书下载)?)$"
        )).expect("valid promotion prefix")
    });
    if GLUED_TXT_NOVEL.is_match(text) {
        return Some("整行网址");
    }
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

const LEGACY_LEADING: &str = "@＠※★☆。.、,，『』「」【】［］";
const SENTENCE_END: &str = "。！？…”\"』」";

fn legacy_strip_leading(text: &str) -> &str {
    text.trim_start_matches(|c: char| c.is_whitespace() || LEGACY_LEADING.contains(c))
}

fn legacy_phrase_key(text: &str) -> &str {
    legacy_strip_leading(text.trim())
        .trim_end_matches(|c: char| c.is_whitespace() || "，,、。.！!？?：:；;…".contains(c))
}

fn phrase_equals(phrase: &str, key: &str) -> bool {
    phrase.trim_end_matches(['：', ':']) == key.trim_end_matches(['：', ':'])
}

fn phrase_hits(text: &str) -> usize {
    let mut count = 0;
    let mut cursor = 0;
    while cursor < text.len() {
        let rest = &text[cursor..];
        let mut best: Option<(usize, usize)> = None;
        for phrase in ALL_PHRASES_DESC.iter() {
            if let Some(pos) = rest.find(phrase)
                && best.is_none_or(|(current, _)| pos < current)
            {
                best = Some((pos, phrase.len()));
            }
        }
        let Some((pos, len)) = best else {
            break;
        };
        count += 1;
        cursor += pos + len;
    }
    count
}

fn first_strong_phrase(text: &str) -> Option<(usize, &'static str)> {
    let mut best: Option<(usize, &'static str)> = None;
    for phrase in PHRASES_DESC.iter() {
        if let Some(pos) = text.find(phrase)
            && best.is_none_or(|(current, _)| pos < current)
        {
            best = Some((pos, *phrase));
        }
    }
    best
}

fn has_sentence_end(text: &str) -> bool {
    text.contains(|c: char| SENTENCE_END.contains(c))
}

fn legacy_phrase_line(text: &str) -> Option<&'static str> {
    let key = legacy_phrase_key(text);
    if key.is_empty() {
        return None;
    }
    if PHRASES.iter().any(|phrase| phrase_equals(phrase, key)) || exact_prompt(key) {
        return Some("整行话术");
    }
    if WEAK_PHRASES.iter().any(|phrase| phrase_equals(phrase, key)) {
        return Some("整行弱话术");
    }
    None
}

fn multi_phrase_line(core: &str, core_no_end: &str) -> bool {
    (utf16_len(core) <= 24 || core.contains('|'))
        && !has_sentence_end(core_no_end)
        && phrase_hits(core) >= 2
}

fn multi_family_line(text: &str) -> bool {
    if utf16_len(text) > 60 || text.contains(['“', '”', '"', '「', '」', '『', '』']) {
        return false;
    }
    let mut families = 0;
    for word in ["下载爱阅", "为您提供大神", "网站即将关闭", "请退出转码页面"]
    {
        if text.contains(word) {
            families += 1;
        }
    }
    families >= 2
}

fn tiny_second_watermark(text: &str) -> bool {
    let trimmed = text.trim();
    if utf16_len(trimmed) > 12 {
        return false;
    }
    let Some(index) = trimmed.find("秒记住") else {
        return false;
    };
    let tail_raw = &trimmed[index + "秒记住".len()..];
    let digit_before = trimmed[..index]
        .chars()
        .next_back()
        .is_some_and(|c| c.is_ascii_digit());
    if !digit_before && !tail_raw.starts_with(['顶', '精', '笔']) {
        return false;
    }
    if tail_raw.is_empty() {
        return true;
    }
    let tail = tail_raw
        .trim_end_matches(|c: char| c.is_whitespace() || "：:。.，,；;！!？?、~～".contains(c));
    if tail.is_empty() {
        return false;
    }
    if site(tail, false) {
        return true;
    }
    let has_colon = tail_raw.contains(['：', ':']);
    let char_count = tail.chars().count();
    has_colon && (2..=6).contains(&char_count) && tail.chars().all(char::is_alphanumeric)
}

fn bracket_watermark_block(text: &str) -> bool {
    let trimmed = text.trim();
    if !trimmed.starts_with(['【', '（', '('])
        || !trimmed.ends_with(['】', '）', ')'])
        || !contains_domain(trimmed)
    {
        return false;
    }
    let char_count = trimmed.chars().count();
    if !(6..=60).contains(&char_count) {
        return false;
    }
    let lower = trimmed.to_lowercase();
    PHRASES.iter().any(|phrase| trimmed.contains(phrase))
        || WEAK_PHRASES.iter().any(|phrase| trimmed.contains(phrase))
        || lower.contains("换源app")
        || lower.contains("换源 app")
}

fn site_prefix_line(text: &str) -> bool {
    let trimmed = text.trim();
    // A bracketed dialogue line can also start with a site name and a colon,
    // e.g. `【站点名：角色台词，后面还有一整句话。】`. It is prose, not a
    // site banner. Require bracketed site-prefix matches to stay banner-like:
    // no sentence punctuation unless the line also carries a domain.
    if trimmed.starts_with(['【', '[', '［', '（', '('])
        && !contains_domain(trimmed)
        && unwrap(trimmed).contains(['，', ',', '；', ';', '。', '！', '？'])
    {
        return false;
    }
    let core = legacy_strip_leading(trimmed);
    if core.is_empty() || utf16_len(core) > 30 {
        return false;
    }
    if !core.contains(['：', ':', '·', '-', '—']) {
        return false;
    }
    SITE_FORMS.iter().any(|form| {
        core.strip_prefix(form.as_str())
            .is_some_and(|rest| rest.trim_start().starts_with(['：', ':', '·', '-', '—']))
    })
}

fn phrase_with_watermark(text: &str, core: &str, core_no_end: &str) -> bool {
    if has_sentence_end(core) {
        return false;
    }
    let Some((at, phrase)) = first_strong_phrase(core) else {
        return false;
    };
    if at != 0 && !(at == "天才".len() && core.starts_with("天才")) {
        return false;
    }
    let after = core_no_end.get(at + phrase.len()..).unwrap_or_default();
    if utf16_len(after) <= 4 {
        return true;
    }
    if core.contains(['，', ',', '；', ';']) {
        return false;
    }
    contains_domain(text) || BRACKET_NOTE.is_match(text)
}

fn legacy_extra(text: &str) -> Option<&'static str> {
    let trimmed = text.trim();
    if utf16_len(trimmed) > 60 {
        return None;
    }
    if trimmed.contains("秒记住") && tiny_second_watermark(trimmed) {
        return Some("秒记住水印");
    }
    if bracket_watermark_block(trimmed) {
        return Some("方括号水印块");
    }
    if site_prefix_line(trimmed) {
        return Some("行首站名");
    }
    if !LEGACY_SIGNAL.is_match(trimmed) {
        return None;
    }
    if multi_family_line(trimmed) {
        return Some("多条水印拼行");
    }
    let core = legacy_strip_leading(trimmed);
    let core_no_end = core.trim_end_matches(|c: char| c.is_whitespace() || "。！？…".contains(c));
    if let Some(reason) = legacy_phrase_line(trimmed) {
        return Some(reason);
    }
    if multi_phrase_line(core, core_no_end) {
        return Some("多条话术拼行");
    }
    if phrase_with_watermark(trimmed, core, core_no_end) {
        return Some("话术 + 水印特征");
    }
    None
}

pub(super) fn whole(text: &str) -> Option<&'static str> {
    // Standalone paging fragments are common after web captures. Keep the
    // match narrow so a sentence that discusses the phrase remains prose.
    static PAGING_FRAGMENT: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"^(?:（\s*本章未完\s*[!！]）|\(\s*本章未完\s*[!！]\)|【本章未完[!！]】|\[本章未完[!！]\]|本章未完[!！])$")
            .expect("valid paging fragment")
    });
    static RESIDUE: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(
        r"(?i)^(?:https?[:：]/{0,2}|首发更新[@＠]|请浏览器输入[：: ]*[a-z0-9./-]{1,60}(?:进行)?查看[。.]?)$"
    ).expect("standalone web fragments")
    });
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
    if text.starts_with('第') && is_heading_ad(text) {
        return Some("广告标题");
    }
    if text.starts_with("更新时间") && is_heading_ad(text) {
        return Some("更新时间与字数记录");
    }
    if RESIDUE.is_match(text) {
        return Some("网页推广残片");
    }
    if PAGING_FRAGMENT.is_match(text.trim()) {
        return Some("分页残片");
    }
    if text.contains("最快更新请浏览器输入") && (BROWSER.is_match(text) || utf16_len(text) <= 60)
    {
        return Some("浏览器推广提示");
    }
    let quoted = text.contains(['“', '”', '「', '」', '『', '』', '《', '》', '"', '‘', '’']);
    if !quoted {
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
        if let Some(reason) = whole_prompt(text) {
            return Some(reason);
        }
    }
    legacy_extra(text)
}

static CUSTOM_BRACKET_TAIL: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"[【（(][^】）)]{0,12}[】）)]\s*$").expect("valid custom bracket tail")
});

static CUSTOM_GLUE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(concat!(
        r"^(?:更多|最新|精彩|小说|章节|请|访问|尽在|就上|看|手机|电脑|用户|阅读|浏览|本站|地址|网址|域名|",
        r"温馨提示|提示|注意|支持|收藏|推荐|订阅|打赏|月票|谢谢|感谢|欢迎|大家|各位|读者|朋友|书友|喜欢|",
        r"记得|别忘|多多|认准|记住|登录|搜索|打开|输入|浏览器|的|在|上|和|与|或|\s)+$"
    ))
    .expect("valid custom glue")
});

fn custom_full_match(text: &str, word_lower: &str) -> bool {
    let mut candidate = text.trim();
    if let Some(tail) = CUSTOM_BRACKET_TAIL.find(candidate) {
        candidate = candidate[..tail.start()].trim_end();
    }
    candidate =
        candidate.trim_end_matches(['，', ',', '、', '。', '.', '！', '!', '：', ':', '；', ';']);
    candidate.trim().to_lowercase() == word_lower
}

fn custom_clause_ok(clause: &str, words_lower: &[String]) -> bool {
    let x = clause.trim();
    if x.is_empty() {
        return true;
    }
    let lower = x.to_lowercase();
    if words_lower.iter().any(|word| lower.contains(word.as_str())) {
        return true;
    }
    if contains_domain(x)
        || BRACKET_NOTE.is_match(x)
        || LEGACY_SIGNAL.is_match(x)
        || site(unwrap(x).trim(), contains_domain(x))
    {
        return true;
    }
    x.chars().count() <= 14 && CUSTOM_GLUE.is_match(x)
}

/// Old `extraHit`: a user-supplied literal ad phrase is accepted only as the
/// whole line (with optional punctuation/bracket note), or as a leading phrase
/// whose clauses are watermark-like. Ordinary prose that merely starts with the
/// phrase stays untouched.
pub(super) fn custom_ad_word(text: &str, words: &[String]) -> bool {
    if words.is_empty() || utf16_len(text) > 60 {
        return false;
    }
    let word_pairs: Vec<(String, String)> = words
        .iter()
        .filter_map(|word| {
            let original = word.trim();
            let lower = original.to_lowercase();
            (!lower.is_empty()).then_some((original.to_owned(), lower))
        })
        .collect();
    if word_pairs.is_empty() {
        return false;
    }
    let words_lower: Vec<String> = word_pairs.iter().map(|(_, lower)| lower.clone()).collect();
    let t = text.trim();
    if words_lower.iter().any(|word| custom_full_match(t, word)) {
        return true;
    }
    let core = legacy_strip_leading(t)
        .trim_end_matches(|c: char| c.is_whitespace() || "。！？…".contains(c));
    if has_sentence_end(core) {
        return false;
    }
    let lower_core = core.to_lowercase();
    let clauses_ok = t
        .split(['，', ',', '；', ';', '。', '！', '？'])
        .all(|clause| custom_clause_ok(clause, &words_lower));
    if !clauses_ok {
        return false;
    }
    for (original, word) in &word_pairs {
        if !lower_core.starts_with(word.as_str()) {
            continue;
        }
        let word_chars = original.trim().chars().count();
        let rest = core.chars().skip(word_chars).collect::<String>();
        let rest = rest.trim();
        if !rest.is_empty() && !custom_clause_ok(rest, &words_lower) {
            continue;
        }
        if contains_domain(t)
            || BRACKET_NOTE.is_match(t)
            || site(unwrap(t).trim(), contains_domain(t))
            || rest.is_empty()
        {
            return true;
        }
    }
    false
}
