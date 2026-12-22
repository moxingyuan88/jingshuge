//! Whole-book volume prefixes and line-local volume/chapter splitting.
//!
//! A repeated bare prefix is trusted only after three consecutive chapter
//! numbers. Explicit volume markers do not need any other lines in the book.

use std::collections::{HashMap, HashSet};
use std::sync::LazyLock;

use regex::Regex;

use crate::chapter_candidate::{
    CandidateKind, RecognitionMode, RuleId, parse_number, recognize, unit_word_collision, utf16_len,
};

const VOL_NUM: &str = r"[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}";
const CHAP_NUM: &str = r"[0-9０-９一二三四五六七八九十百千零〇两]{1,9}";
const PLAIN: &str = r"[上中下终续外][卷部篇册]";
static PREFIX: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(&format!(
        r"^(?:第\s*{VOL_NUM}\s*[卷部篇集册本]|卷\s*{VOL_NUM}|{VOL_NUM}(\S{{0,6}})之卷)"
    ))
    .expect("valid volume prefix")
});
static NUMBERED_VOLUME: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(&format!(
        r"^(?:第\s*)?({VOL_NUM})\s*[卷部篇集册本]|^卷\s*({VOL_NUM})"
    ))
    .expect("valid numbered volume expression")
});
static PLAIN_PREFIX: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(&format!(
        r"^{PLAIN}(?:\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{{1,3}})?"
    ))
    .expect("valid plain volume prefix")
});
static META: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:总结|小结|请假|感言|单章|公告|通知|说明|汇报|盘点|感谢|答读者|求票|求月票|月票|加更|停更|更新|完本|结束|暂更|休更|上架|推荐|打赏|订阅|新书|本书|剧情|写作|聊聊|随便说)")
        .expect("valid author note prefix")
});
static RESIDUE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(&format!(r"第\s*{CHAP_NUM}\s*[章回节话集]")).expect("valid chapter residue")
});
static EPISODE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(&format!(r"^第\s*{CHAP_NUM}\s*集")).expect("valid episode marker"));
static CHAPTER_START: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(&format!(
        r"第\s*{CHAP_NUM}\s*[章回节话]\s*\S|0*[0-9]{{1,4}}\s*章?\s*\S"
    ))
    .expect("valid chapter start")
});
static MARKER: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(&format!(r"第\s*({VOL_NUM})\s*[章回节话幕]")).expect("valid embedded marker")
});
static WRAPPED_PREFIX: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"【[^】]+】").expect("valid bracketed volume prefix"));
static LEADING_DECORATION: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^[☆★◆◇●○■□▲△▽※◎▍▎▏·•~～\-—_=+＊*]{1,3}\s*[、.．:：]?\s*")
        .expect("valid leading decoration expression")
});
static TITLED_LOOSE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(&format!(r"^第\s*{VOL_NUM}\s*[卷部]\s+(\S.{{0,17}}?)\s+([一二三四五六七八九十]{{1,3}}\s+(\S.{{0,23}})|卷首诗)$"))
        .expect("valid loose inline title")
});
// The final unit applies to every alternative in the original RE_VOL_ANY.
static ANY_LOOSE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(&format!(r"^(?:第\s*{VOL_NUM}\s*[卷部篇集册]|卷\s*{VOL_NUM}|{VOL_NUM}(\S{{0,6}})之卷|[上中下终续外])[卷部篇]\s+(\S.*)$"))
        .expect("valid loose volume prefix")
});

fn normalize(s: &str) -> String {
    s.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn volume_prefix(s: &str) -> Option<regex::Match<'_>> {
    let captures = PREFIX.captures(s)?;
    // In 五元素之卷, the modifier between the number and 之卷 has a
    // six-unit budget even when it contains supplementary characters.
    if captures.get(1).is_some_and(|m| utf16_len(m.as_str()) > 6) {
        return None;
    }
    captures.get(0)
}

/// Coalesce repeated inline prefixes even if the subtitle varies per chapter.
pub(crate) fn volume_key(name: &str) -> String {
    let key = volume_prefix(name).map_or(name, |m| m.as_str());
    key.chars().filter(|c| !c.is_whitespace()).collect()
}

/// Return the explicit ordinal from a named volume when its prefix carries
/// one.  A missing ordinal means that the volume is implicit or uses a plain
/// name such as `上卷`.
#[must_use]
pub fn volume_number(name: &str) -> Option<u32> {
    let captures = NUMBERED_VOLUME.captures(name.trim())?;
    let raw = captures.get(1).or_else(|| captures.get(2))?.as_str();
    parse_number(raw)
}

fn volume_tail(name: &str) -> &str {
    let tail = volume_prefix(name).map_or(name, |m| &name[m.end()..]);
    tail.trim_start_matches(|c: char| c.is_whitespace() || ":：,，.、·—-".contains(c))
        .trim()
}

fn bogus(name: &str) -> bool {
    let tail = volume_tail(name);
    if tail.is_empty() {
        return name
            .trim()
            .ends_with(['。', '！', '？', '，', '；', '、', '：']);
    }
    META.is_match(tail)
        || tail.contains(['《', '》', '「', '」', '『', '』'])
        || (utf16_len(tail) > 8 && tail.contains(['是', '为', '乃', '的', '了', '着', '在']))
        || tail
            .chars()
            .all(|c| c.is_whitespace() || "。！？，；、：·—…".contains(c))
        || tail.ends_with(['。', '；', '：', '，', '、'])
}

fn pure_shape(s: &str) -> bool {
    let tail = if let Some(prefix) = volume_prefix(s) {
        let after = &s[prefix.end()..];
        if s.starts_with('第') {
            // The original negative lookahead rejects e.g. 第三部分.
            if after.starts_with('分') {
                return false;
            }
            // “第一本”单独成行通常是正文里的数量短语，只有带副标题才算卷。
            if prefix.as_str().ends_with('本') && after.trim().is_empty() {
                return false;
            }
        } else if !after.starts_with(char::is_whitespace) || after.trim().is_empty() {
            return false;
        }
        after
    } else if let Some(prefix) = PLAIN_PREFIX.find(s) {
        &s[prefix.end()..]
    } else {
        return false;
    };
    // 第三集合 / 第一部长 / 第五部分 之类的数量短语不是卷标题。
    if let Some(unit) = s[..s.len() - tail.len()].chars().last()
        && unit_word_collision(unit, tail)
    {
        return false;
    }
    let tail = tail.trim_start();
    // The original VOL_TAIL accepts any non-space first character, then up to
    // 18 UTF-16 units without strong punctuation.
    utf16_len(tail) <= 19 && !tail.chars().skip(1).any(|c| "。！？—…".contains(c))
}

/// Only standalone names are eligible. A valid inline chapter takes priority.
pub(crate) fn volume_heading(s: &str, mode: RecognitionMode) -> Option<String> {
    let s = s.trim();
    let s = if let Some(inner) = s.strip_prefix('【') {
        let inner = inner.strip_suffix('】')?.trim();
        if inner.contains(['【', '】']) || utf16_len(inner) > 26 {
            return None;
        }
        inner
    } else {
        s
    };
    if s.len() > 90
        || !s.contains(['卷', '部', '篇', '集', '册', '本'])
        || utf16_len(s) > 30
        || !pure_shape(s)
        || (mode == RecognitionMode::Loose && EPISODE.is_match(s))
        || bogus(s)
        || RESIDUE.is_match(volume_tail(s))
        || split_line(s, mode, None).is_some()
    {
        return None;
    }
    Some(normalize(s))
}

fn is_cjk(c: char) -> bool {
    ('\u{4e00}'..='\u{9fff}').contains(&c)
}

fn eligible_bare_prefix(prefix: &str) -> bool {
    const STOP: &[&str] = &[
        "下午", "上午", "晚上", "今天", "明天", "昨天", "前天", "次日", "当时", "此时", "此刻",
        "现在", "后来", "然后", "于是", "因为", "所以", "但是", "可是", "如果", "虽然", "这时",
        "那时", "同时", "另外", "其中", "这个", "那个", "他们", "我们", "你们", "她们", "自己",
        "这", "那", "他", "她",
    ];
    !prefix.is_empty()
        && utf16_len(prefix) <= 6
        && prefix.chars().all(is_cjk)
        && !STOP.contains(&prefix)
        && !prefix.ends_with(|c: char| "的了是在有和与就都也又很把被让给对从向".contains(c))
}

#[derive(Default)]
struct Sequence {
    observed: u8,
    streak: u8,
    last: Option<u32>,
}

impl Sequence {
    fn record(&mut self, number: u32) {
        if self.observed == 60 || self.streak >= 3 {
            return;
        }
        self.observed += 1;
        self.streak = if self.last.is_some_and(|last| last + 1 == number) {
            self.streak + 1
        } else {
            1
        };
        self.last = Some(number);
    }
}

/// Built once per book, shared by the strict and loose scans and final parsing.
pub(crate) struct VolumeContext {
    trusted: HashSet<String>,
}

impl VolumeContext {
    pub(crate) fn new(lines: &[&str]) -> Self {
        let mut sequences: HashMap<&str, Sequence> = HashMap::new();
        for line in lines {
            let s = line.trim();
            if s.len() > 180 || !s.contains('第') || utf16_len(s) > 60 {
                continue;
            }
            let Some(marker) = MARKER.captures(s) else {
                continue;
            };
            let prefix = s[..marker.get(0).expect("matched marker").start()].trim();
            // Explicit, long and punctuated names never consult the frequency
            // table. Keep only prefixes that can actually use this fallback.
            if eligible_bare_prefix(prefix)
                && let Some(number) = parse_number(&marker[1])
            {
                sequences.entry(prefix).or_default().record(number);
            }
        }
        let trusted = sequences
            .into_iter()
            .filter(|(_, sequence)| sequence.streak >= 3)
            .map(|(prefix, _)| prefix.to_owned())
            .collect();
        Self { trusted }
    }

    pub(crate) fn split(&self, s: &str, mode: RecognitionMode) -> Option<(String, String)> {
        let s = s.trim();
        if s.len() > 180 || !s.contains(['第', '卷', '部', '篇', '集']) || utf16_len(s) > 60 {
            return None;
        }
        split_line(s, mode, Some(self))
    }
}

fn split_line(
    s: &str,
    mode: RecognitionMode,
    context: Option<&VolumeContext>,
) -> Option<(String, String)> {
    if s.starts_with('【')
        && let Some(parts) = wrapped_inline(s, mode)
    {
        return Some(parts);
    }
    if let Some(prefix) = volume_prefix(s)
        && let Some(parts) = after_prefix(s, prefix.end(), mode)
    {
        return Some(parts);
    }
    if let Some(parts) = embedded_marker(s, mode, context) {
        return Some(parts);
    }
    if mode == RecognitionMode::Loose {
        return loose_inline(s);
    }
    None
}

fn wrapped_inline(s: &str, mode: RecognitionMode) -> Option<(String, String)> {
    let (name, chapter) = s.strip_prefix('【')?.split_once('】')?;
    let name = name.trim();
    let chapter = chapter.trim();
    let prefix = volume_prefix(name)?;
    if !name.starts_with(['第', '卷']) || utf16_len(&name[prefix.end()..]) > 20 || bogus(name) {
        return None;
    }
    recognize(chapter, mode)?;
    Some((normalize(name), chapter.to_owned()))
}

fn after_prefix(s: &str, end: usize, mode: RecognitionMode) -> Option<(String, String)> {
    let tail = &s[end..];
    let original = tail.trim_start_matches(|c: char| c.is_whitespace() || matches!(c, ':' | '：'));
    if tail == original || original.is_empty() {
        return None;
    }
    // Try 【001】标题 as a chapter number before treating 【…】 as a subtitle.
    let mut rest = original;
    let mut candidate = recognize(rest, mode);
    if candidate.is_none()
        && let Some((label, after)) = original.strip_prefix('【').and_then(|v| v.split_once('】'))
        && (1..=30).contains(&utf16_len(label))
        && !after.trim().is_empty()
    {
        rest = after.trim();
        candidate = recognize(rest, mode);
    }
    // 第六卷 尾声 is a volume called 尾声.
    if candidate.is_some_and(|c| c.kind != CandidateKind::Special) {
        return Some((normalize(&s[..s.len() - original.len()]), rest.to_owned()));
    }
    // A non-empty subtitle precedes the chapter marker. Like the legacy
    // RE_CHAP_FIND + RE_CHAP_TAIL pair, this detects the shape only. The
    // chapter state machine validates the extracted suffix independently.
    let marker = CHAPTER_START.find(rest)?;
    if marker.start() == 0 {
        return None;
    }
    let chapter = &rest[marker.start()..];
    let name = normalize(&s[..s.len() - chapter.len()]);
    (!bogus(&name)).then(|| (name, chapter.to_owned()))
}

fn explicit_prefix(prefix: &str) -> bool {
    (prefix.starts_with(['第', '卷']) && PREFIX.is_match(prefix))
        || (prefix.ends_with('卷') && utf16_len(prefix) <= 10 && prefix.chars().any(is_cjk))
        || WRAPPED_PREFIX.is_match(prefix)
}

fn embedded_marker(
    s: &str,
    mode: RecognitionMode,
    context: Option<&VolumeContext>,
) -> Option<(String, String)> {
    // Decorated chapter lines such as `☆、第二十七篇 第二十一章 …` keep the
    // decorative mark outside the volume prefix. Strip it before looking for
    // the inline volume/chapter split; the candidate recognizer does the same
    // for chapter-only forms.
    let s = LEADING_DECORATION.find(s).map_or(s, |m| &s[m.end()..]);
    let marker = MARKER.find(s)?;
    let prefix = s[..marker.start()].trim();
    let explicit = explicit_prefix(prefix);
    // Explicit volume/episode prefixes (for example
    // `第一篇|系列：第四集 标题（终集）`) can be longer than the bare-prefix
    // budget while still remaining a real volume context. Keep a generous
    // ceiling for them, and the strict 20-unit budget for implicit prefixes.
    // Only a prefix that actually starts as a volume/episode marker qualifies
    // for the longer budget; a long prose prefix merely containing `【…】` must
    // not turn into an inline volume.
    if prefix.is_empty() || utf16_len(prefix) > 80 {
        return None;
    }
    if utf16_len(prefix) > 20 && !(prefix.starts_with(['第', '卷']) && PREFIX.is_match(prefix)) {
        return None;
    }
    if !explicit && !context.is_some_and(|ctx| ctx.trusted.contains(prefix)) {
        return None;
    }
    let chapter = &s[marker.start()..];
    let candidate = recognize(chapter, mode)?;
    if candidate.kind == CandidateKind::Special
        || (!explicit
            && candidate.rule != RuleId::RareChapterUnit
            && candidate
                .title
                .contains(['，', '。', '！', '？', '；', '…']))
    {
        return None;
    }
    let name = prefix
        .strip_prefix('【')
        .and_then(|v| v.strip_suffix('】'))
        .filter(|v| !v.contains('】'))
        .unwrap_or(prefix);
    Some((normalize(name), chapter.to_owned()))
}

fn loose_inline(s: &str) -> Option<(String, String)> {
    if let Some(parts) = TITLED_LOOSE.captures(s)
        && utf16_len(&parts[1]) <= 18
        && parts.get(3).is_none_or(|m| utf16_len(m.as_str()) <= 24)
        && let Some(result) = loose_parts(s, &parts[2])
    {
        return Some(result);
    }
    let parts = ANY_LOOSE.captures(s)?;
    if parts.get(1).is_some_and(|m| utf16_len(m.as_str()) > 6) {
        return None;
    }
    loose_parts(s, &parts[2])
}

fn loose_parts(s: &str, chapter: &str) -> Option<(String, String)> {
    let name = normalize(&s[..s.len() - chapter.len()]);
    if bogus(&name) {
        return None;
    }
    recognize(chapter, RecognitionMode::Loose)?;
    Some((name, chapter.to_owned()))
}

#[cfg(test)]
mod tests {
    use super::{VolumeContext, volume_heading, volume_key, volume_number};
    use crate::chapter_candidate::RecognitionMode::{Loose, Strict};

    #[test]
    fn normalizes_standalone_volume_forms_and_repeated_keys() {
        for (line, expected, key) in [
            ("第一卷", "第一卷", "第一卷"),
            ("　【 第 ５ 部　 春风 】　", "第 ５ 部 春风", "第５部"),
            ("第Ⅲ卷 春风　风落", "第Ⅲ卷 春风 风落", "第Ⅲ卷"),
            ("卷二  夜雨", "卷二 夜雨", "卷二"),
            ("五方之卷 时节", "五方之卷 时节", "五方之卷"),
            ("第五卷 春风，雨落", "第五卷 春风，雨落", "第五卷"),
            ("上卷 一 北风", "上卷 一 北风", "上卷一北风"),
            ("终篇", "终篇", "终篇"),
            ("第六卷 尾声", "第六卷 尾声", "第六卷"),
            ("卷一 楔子", "卷一 楔子", "卷一"),
        ] {
            let heading = volume_heading(line, Strict).expect(line);
            assert_eq!(heading, expected);
            assert_eq!(volume_key(&heading), key);
        }
        assert_eq!(volume_key("第二卷 山河"), volume_key("第二卷：再会"));
        assert_ne!(volume_key("上卷"), volume_key("下卷"));
        assert_eq!(volume_number("第一篇 初雪"), Some(1));
        assert_eq!(volume_number("卷二 夜雨"), Some(2));
        assert_eq!(volume_number("上卷"), None);
    }

    #[test]
    fn rejects_prose_author_notes_and_chapter_residue() {
        for line in [
            "",
            "卷一",
            "第三部分",
            "第三部分，便只有一个",
            "第一部总结兼请假",
            "第一卷：求月票",
            "第三篇乃是《山中杂记》",
            "第一卷 他们是我们这边的人",
            "【第一卷 风起】他在其中，事情从这里开始。",
            "【【第一卷】】",
            "第二集。",
            "第五卷，",
            "第五部？",
            "第六部　……",
            "上卷。",
            "第二集，素，蔬菜；",
            "第一卷：风起 第四十二集 观战",
            "第一卷 第一章 归来",
            "卷一 第1回 风雪",
        ] {
            assert_eq!(volume_heading(line, Strict), None, "{line}");
        }
    }

    #[test]
    fn honors_utf16_limits_for_standalone_and_inline_titles() {
        let within = "😀".repeat(9) + "春";
        let beyond = "😀".repeat(10);
        assert!(volume_heading(&format!("第一卷 {within}"), Strict).is_some());
        assert!(volume_heading(&format!("第一卷 {beyond}"), Strict).is_none());
        let ctx = VolumeContext::new(&[]);
        let line = format!("第一卷{}第一章 暮色", " ".repeat(51));
        assert!(ctx.split(&line, Strict).is_some());
        assert!(ctx.split(&format!("{line}春"), Strict).is_none());
        assert_eq!(volume_key("五😀😀😀之卷 春"), "五😀😀😀之卷");
        assert_eq!(volume_key("五😀😀😀😀之卷 春"), "五😀😀😀😀之卷春");
    }

    #[test]
    fn splits_direct_titled_wrapped_and_attached_chapters() {
        let ctx = VolumeContext::new(&[]);
        for (line, name, chapter) in [
            ("卷一 第1回 风雪", "卷一", "第1回 风雪"),
            ("五方之卷 第一章 远行", "五方之卷", "第一章 远行"),
            ("第一卷：第一章 流水", "第一卷：", "第一章 流水"),
            ("第一卷：云起 第一章 风来", "第一卷：云起", "第一章 风来"),
            ("第Ⅰ卷  归途　第001章 城门", "第Ⅰ卷 归途", "第001章 城门"),
            ("第5卷 名称 001 云起", "第5卷 名称", "001 云起"),
            ("第3卷　【月光】 第102章 长路", "第3卷", "第102章 长路"),
            ("第一卷 【001】峡谷", "第一卷", "【001】峡谷"),
            ("【第二卷 初雪】 第4章", "第二卷 初雪", "第4章"),
            ("【关内篇】第四章 远行", "关内篇", "第四章 远行"),
            ("上卷　第二章 海边", "上卷", "第二章 海边"),
            ("卷一文集 第221章", "卷一文集", "第221章"),
            ("天明之卷第一章 城门", "天明之卷", "第一章 城门"),
            ("第一集 第一章 开端", "第一集", "第一章 开端"),
            ("第二篇 第三章 远行", "第二篇", "第三章 远行"),
        ] {
            assert_eq!(
                ctx.split(line, Strict),
                Some((name.into(), chapter.into())),
                "{line}"
            );
            assert_eq!(volume_heading(line, Strict), None, "{line}");
        }
        assert_eq!(ctx.split("第六卷 尾声", Strict), None);
        assert_eq!(ctx.split("他翻开第二章，看到一行字", Strict), None);
    }

    #[test]
    fn loose_mode_disambiguates_episodes_and_printed_volume_forms() {
        let ctx = VolumeContext::new(&[]);
        assert_eq!(
            volume_heading("第一集 初雪", Strict).as_deref(),
            Some("第一集 初雪")
        );
        assert_eq!(volume_heading("第一集 初雪", Loose), None);
        for (line, name, chapter) in [
            ("上卷 一、山河", "上卷", "一、山河"),
            ("中部 十一、晴空", "中部", "十一、晴空"),
            ("第一卷  春来 一  山花", "第一卷 春来", "一  山花"),
            ("第一卷  春来 卷首诗", "第一卷 春来", "卷首诗"),
            ("第二卷 二、雨落", "第二卷", "二、雨落"),
        ] {
            assert_eq!(ctx.split(line, Strict), None, "{line}");
            assert_eq!(
                ctx.split(line, Loose),
                Some((name.into(), chapter.into())),
                "{line}"
            );
            assert_eq!(volume_heading(line, Loose), None, "{line}");
        }
    }

    #[test]
    fn explicit_episode_prefix_may_exceed_the_implicit_prefix_budget() {
        let ctx = VolumeContext::new(&[]);
        let line = "第一篇|示例系列作品：第四集 终章（终集） 第一章 开端";
        assert_eq!(
            ctx.split(line, Strict),
            Some((
                "第一篇|示例系列作品：第四集 终章（终集）".into(),
                "第一章 开端".into()
            ))
        );
        assert!(
            "第一篇|示例系列作品：第四集 终章（终集）"
                .encode_utf16()
                .count()
                > 20
        );
        assert_eq!(
            ctx.split("示例系列作品名称很长很长很长 第1章 开端", Strict),
            None,
            "an implicit long prefix still stays outside the inline-volume contract"
        );
        assert_eq!(
            ctx.split("这场【示例装置】与【示例生命】的战争还在继续第二回", Strict),
            None,
            "a long prose prefix containing brackets is not an inline volume"
        );
        assert_eq!(
            ctx.split(
                "☆、第一篇|示例系列作品：第四集 终章（终集） 第一章 开端",
                Strict
            ),
            Some((
                "第一篇|示例系列作品：第四集 终章（终集）".into(),
                "第一章 开端".into()
            ))
        );
    }

    #[test]
    fn requires_ordered_consecutive_evidence_for_bare_prefixes() {
        let rows = [
            "北风第四章 归去",
            "北风第１２章 城门",
            "北风第十三章 深夜",
            "北风第14章 风雪",
        ];
        let ctx = VolumeContext::new(&rows);
        assert_eq!(
            ctx.split(rows[0], Strict),
            Some(("北风".into(), "第四章 归去".into()))
        );
        assert_eq!(VolumeContext::new(&rows[..3]).split(rows[0], Strict), None);
        assert_eq!(
            VolumeContext::new(&[rows[1], rows[3], rows[2]]).split(rows[0], Strict),
            None
        );
        assert_eq!(ctx.split("北风第十五章 雨落，天晴", Strict), None);
        assert!(ctx.split("北风第一幕：灯灭……开场！", Strict).is_some());
        assert!(ctx.split("天明之卷第四章 雨落，天晴", Strict).is_some());
        assert_eq!(ctx.split("北风第零章 开幕", Strict), None);
    }

    #[test]
    fn ignores_incidental_prefixes_even_with_a_sequence() {
        for prefix in ["下午", "他们", "这边的", "风·雪", "山河无尽又一年", "Text"]
        {
            let lines = [1, 2, 3].map(|n| format!("{prefix}第{n}节 名称"));
            let ctx = VolumeContext::new(&lines.each_ref().map(String::as_str));
            assert_eq!(ctx.split(&lines[0], Strict), None, "{prefix}");
        }
    }

    #[test]
    fn considers_only_the_first_sixty_markers_per_prefix() {
        let mut rows = vec!["北风第七章 旧事"; 58];
        rows.extend(["北风第一章 初见", "北风第二章 偶遇", "北风第三章 离去"]);
        assert_eq!(VolumeContext::new(&rows).split(rows[0], Strict), None);
        assert!(
            VolumeContext::new(&rows[1..])
                .split(rows[0], Strict)
                .is_some()
        );
    }

    #[test]
    fn booklet_units_are_volumes_only_with_a_real_title() {
        for (line, expected) in [
            ("第三册", "第三册"),
            ("第三册 风起", "第三册 风起"),
            ("第一本 风起", "第一本 风起"),
            ("上册", "上册"),
            ("下册 归途", "下册 归途"),
            ("第2册：再会", "第2册：再会"),
        ] {
            assert_eq!(
                volume_heading(line, Strict).as_deref(),
                Some(expected),
                "{line}"
            );
        }
        for line in ["第一本", "第一本书", "第三集合", "第一部长", "第二篇目录"]
        {
            assert_eq!(volume_heading(line, Strict), None, "{line}");
        }
        assert_eq!(volume_number("第三册"), Some(3));
        assert_eq!(
            VolumeContext::new(&[]).split("第三册 第5章 风起", Strict),
            Some(("第三册".into(), "第5章 风起".into()))
        );
    }
}
