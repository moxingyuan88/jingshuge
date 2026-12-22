//! Line-local chapter heading candidates migrated from the legacy `engine.js`.
//!
//! This module recognizes a heading's shape. It does not decide whether the
//! candidate should split a chapter. Number continuity, line position, volume
//! restarts, and whole-book fallback thresholds belong to later modules.
//!
//! The covered forms and deliberately deferred rules are listed in
//! `ENGINE_RULE_COVERAGE.md` beside this crate.

use std::sync::LazyLock;

use regex::Regex;

static RE_AD_CHAPTER_TITLE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话]\s*(\S.{0,39})免费阅读\s*[：:][，,。．.!！?？~～]*$")
        .expect("valid ad-title expression")
});
static RE_LABEL: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:正文|VIP|vip|Vip|公众章节?|免费章节?)[\s　:：]+")
        .expect("valid chapter-label expression")
});
static RE_DECOR: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^[☆★◆◇●○■□▲△▽※◎▍▎▏·•~～\-—_=+＊*]{1,3}\s*[、.．:：]?\s*")
        .expect("valid chapter-decoration expression")
});
static RE_DECOR_MARKER: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[章回节话集幕夜]|0*[0-9]{1,4}\s*章?[\s　])")
        .expect("valid decorated chapter marker expression")
});
static RE_BRACKET_PREFIX: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^【\s*(第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话])\s*】\s*")
        .expect("valid bracketed chapter expression")
});
static RE_BARE_RIGHT_BRACKET: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话])\s*】\s*")
        .expect("valid recovered chapter expression")
});
static RE_WHOLE_BRACKET: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^【\s*(第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话]([^】]{0,34}))\s*】$",
    )
    .expect("valid whole-line chapter expression")
});
static RE_BRACKET_NUMBER: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^【\s*([一二三四五六七八九十百千零〇两]{1,6}|[0-9０-９]{3,4})\s*】\s*(.{0,30})$")
        .expect("valid numbered-bracket expression")
});
static RE_SQUARE_NUMBER: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^〔\s*([0-9０-９一二三四五六七八九十百千零〇两]{1,9})\s*〕\s*([^。！？]{1,30})$")
        .expect("valid square-number expression")
});
static RE_CN_HEAD: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^第\s*([0-9０-９一二三四五六七八九十百千零〇两]{1,9})\s*([章回节话])\s*(.*)$")
        .expect("valid Chinese chapter expression")
});
static RE_ANCIENT_INLINE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^([^\s，。！？；：、]{1,10})第([一二三四五六七八九十百零〇]{1,4})$")
        .expect("valid ancient-style heading expression")
});
static RE_CN_RARE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^第\s*([0-9０-９一二三四五六七八九十百千零〇两]{1,9})\s*([夜幕折讲课萌])([\s　:：、]+)(\S.*)$")
        .expect("valid rare-unit chapter expression")
});
static RE_JI_HEAD: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^第\s*([0-9０-９一二三四五六七八九十百千零〇两]{1,9})\s*集\s*[:：、.，,]?\s*(.*)$")
        .expect("valid episode chapter expression")
});
static RE_BARE_NUMBER: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^0*([0-9]{1,4})\s*章?\s*(\S.*)$").expect("valid bare-number chapter expression")
});
static RE_ENGLISH: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"(?i)^(?:chapter|chap\.?)\s*([0-9]{1,4})\s*[:.\-—]?\s*(.*)$")
        .expect("valid English chapter expression")
});
static RE_SPECIAL: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(楔\s*子|序\s*章|序\s*幕|序\s*言|引\s*子|前\s*言|自\s*序|代\s*序|译者序|编者序|后\s*记|尾\s*声|终\s*章|最\s*终\s*章|收\s*官\s*章[一二三四五六七八九十0-9]{0,2}|大\s*结\s*局|卷首诗|番外[一二三四五六七八九十0-9]*|附录[一二三四五六七八九十0-9]*|完本感言|作者的话|内容简介|跋|序)\s*[:：]?\s*(.*)$")
        .expect("valid special chapter expression")
});
static RE_FINAL_SPECIAL: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(收官章[一二三四五六七八九十0-9]{0,2}|最终章)\s*[:：]?\s*(.{0,24})$")
        .expect("valid final-special expression")
});
static RE_SPECIAL_SEQUENCE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^([^\s　（(0-9０-９：:，。、]{1,12})\s*[（(]([一二三四五六七八九十]{1,3})[）)]$")
        .expect("valid numbered-special expression")
});
static RE_SECTION_SEQUENCE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^第[一二三四五六七八九十0-9]{1,3}次\s+\S.{1,30}?\s*[（(][0-9一二三四五六七八九十]{1,3}[）)]$")
        .expect("valid section-sequence expression")
});
static RE_LOOSE_ZHANG: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^([章回节话])\s*([一二三四五六七八九十百千零〇两廿卅卌壹贰叁肆伍陆柒捌玖拾佰仟]{1,4}|[0-9０-９]{1,4})\s*(\S.*)$")
        .expect("valid loose unit-first expression")
});
static RE_LOOSE_DUN: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:第\s*)?([0-9０-９]{1,4}|[一二三四五六七八九十百千零〇两廿卅卌壹贰叁肆伍陆柒捌玖拾佰仟]{1,9})\s*[、.．]\s*(\S.*)$")
        .expect("valid loose Chinese-number expression")
});
static RE_LOOSE_DAXIE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^([壹贰叁肆伍陆柒捌玖拾佰仟]{1,9})\s+(\S.*)$")
        .expect("valid loose financial-number expression")
});
static RE_LOOSE_CN_SPACE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^([一二三四五六七八九十]{1,3})\s+(\S.{0,23})$")
        .expect("valid loose Chinese-space expression")
});
static RE_DAY_HEAD: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"^第\s*([一二三四五六七八九十]{1,3}|[0-9]{1,2})\s*([天夜日])(?:[\s　:：、]+(\S.*))?$",
    )
    .expect("valid loose day-unit expression")
});
static RE_LOOSE_BARE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^([一二三四五六七八九十百千零〇两廿卅卌壹贰叁肆伍陆柒捌玖拾佰仟]{1,4})$")
        .expect("valid loose bare-number expression")
});
static RE_LOOSE_PART: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"(?i)^(?:part|book|volume|vol)\.?\s*([0-9]{1,3}|[ivxlcdm]{1,6})\s*[:：.\-—]?\s*(.*)$",
    )
    .expect("valid loose English-part expression")
});
static RE_LOOSE_PIAN: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^([^\s·]{1,12})·第\s*([一二三四五六七八九十百]{1,4})篇·(\S{1,24})$")
        .expect("valid loose interpunct-part expression")
});
static RE_ROMAN: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"(?i)^[ivxlcdm]+$").expect("valid Roman numeral expression"));
static RE_TITLE_BAD_START: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r#"^[、，。；：！？)）】」’”"'·\-+…％%]"#)
        .expect("valid rejected-title-prefix expression")
});
static RE_QUANTITY_ONLY: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:[0-9０-９]+(?:\.[0-9]+)?\s*)?[万亿千百十]*(?:个月|公里|元|块|倍|岁|吨|斤|克|号|个|天|年|月|日|米)$")
        .expect("valid quantity-only expression")
});
static RE_CJK_START: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^[\u4e00-\u9fff]").expect("valid CJK expression"));
static RE_SENTENCE_PUNCT: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"[！？；]").expect("valid sentence punctuation expression"));
static RE_NUMERIC_ONLY: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^[0-9０-９]+$").expect("valid numeric expression"));
static RE_SPECIAL_NUMBERED_TAIL: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^[一二三四五六七八九十百千零〇0-9]{1,8}\s*[·、.．:：\-—]\s*\S")
        .expect("valid numbered special-tail expression")
});
static RE_DATE_LIKE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:年|月|日|号|时|点|分|秒|周|天|个|元|块)[的，,：:]")
        .expect("valid date-like expression")
});
static RE_DATE_ONLY: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"^(?:19|20)[0-9]{2}\s*[.．/\-]\s*[0-9]{1,2}(?:\s*[.．/\-]\s*[0-9]{1,2})?[。.]?$")
        .expect("valid date-only expression")
});

/// Which legacy recognition mode is requested by the caller.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum RecognitionMode {
    /// Strict headings plus special headings.
    #[default]
    Strict,
    /// Strict headings and the legacy fallback forms.
    Loose,
}

/// The interpretation used later by the chapter-sequence state machine.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CandidateKind {
    /// Bare Arabic number. Acceptance depends strongly on book context.
    BareNumber,
    /// A number explicitly marked as a chapter or chapter-like unit.
    Numbered,
    /// A non-numbered heading such as `序章` or `番外`.
    Special,
    /// A compact classical form such as `始计第一`.
    Ancient,
}

/// Stable identifiers for migrated recognition rules.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RuleId {
    BareArabic,
    ChineseChapterUnit,
    AncientClassicalInline,
    RareChapterUnit,
    EpisodeUnitLoose,
    EnglishChapter,
    SpecialTitle,
    FinalSpecialTitle,
    BracketedChapter,
    BracketedNumber,
    SquareBracketNumber,
    SpecialNumberSuffix,
    LooseUnitFirst,
    LooseChineseSeparator,
    LooseFinancialNumber,
    LooseChineseSpace,
    LooseBareChineseNumber,
    LooseDayUnit,
    LooseInterpunctPart,
    LooseEnglishPart,
}

/// A line-local heading candidate. This value alone does not authorize a split.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ChapterCandidate {
    pub number: Option<u32>,
    pub title: String,
    /// The caller's original, untrimmed line. This is deliberately consistent
    /// across rules even though the legacy engine returned cleaned text for
    /// some candidate types.
    pub raw: String,
    pub kind: CandidateKind,
    pub rule: RuleId,
}

/// Recognize a line using old-engine candidate rules.
///
/// This mirrors `headCandidate` where practical. The returned candidate still
/// needs contextual validation by the book segmenter.
#[must_use]
pub fn recognize(line: &str, mode: RecognitionMode) -> Option<ChapterCandidate> {
    if matches_ad_chapter_title(line.trim()) {
        return None;
    }

    // Ordinary prose is overwhelmingly more common than headings. Borrow
    // it through normalization, including when it is a whole unwrapped book.
    let mut text = line.trim();
    if let Some(label) = RE_LABEL.find(text) {
        text = &text[label.end()..];
    }
    if let Some(decor) = RE_DECOR.find(text) {
        let rest = &text[decor.end()..];
        if RE_DECOR_MARKER.is_match(rest) {
            text = rest;
        }
    }
    let bracketed = RE_BRACKET_PREFIX.replace(text, "$1 ");
    let repaired = RE_BARE_RIGHT_BRACKET.replace(&bracketed, "$1 ");
    let mut text = repaired.as_ref();
    if let Some(captures) = RE_WHOLE_BRACKET.captures(text)
        && let Some(inner) = captures.get(1)
        && captures
            .get(2)
            .is_some_and(|tail| utf16_len(tail.as_str().trim_end()) <= 34)
    {
        text = inner.as_str().trim();
    }

    // A bare publication date such as `2011.11` is not a chapter heading.
    // Loose numeric forms would otherwise split it as "chapter 2011, title 11".
    if RE_DATE_ONLY.is_match(text) {
        return None;
    }

    if text.is_empty() || text.len() > 42 * 3 || utf16_len(text) > 42 {
        return None;
    }

    let dot = text.find('。');
    let dot_ok = dot.is_none_or(|index| index + '。'.len_utf8() == text.len());
    if !dot_ok && !valid_internal_period_title(text) {
        return None;
    }

    if let Some(candidate) = parse_ancient_inline(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_bare_arabic(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_chinese_unit(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_rare_unit(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_bracket_number(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_square_number(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_final_special(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_special(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_special_sequence(text, line) {
        return Some(candidate);
    }
    if let Some(candidate) = parse_english(text, line) {
        return Some(candidate);
    }

    if mode == RecognitionMode::Loose {
        return parse_loose(text, line);
    }
    None
}

pub(crate) fn matches_ad_chapter_title(text: &str) -> bool {
    RE_AD_CHAPTER_TITLE
        .captures(text)
        .and_then(|captures| captures.get(1))
        .is_some_and(|title| utf16_len(title.as_str()) <= 40)
}

fn parse_bracket_number(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_BRACKET_NUMBER.captures(text)?;
    let number = parse_number(captures.get(1)?.as_str())?;
    let title = captures.get(2)?.as_str().trim();
    if number == 0 || number > 9999 || utf16_len(title) > 30 || contains_terminal_punctuation(title)
    {
        return None;
    }
    Some(candidate(
        Some(number),
        if title.is_empty() { text } else { title },
        raw,
        CandidateKind::Numbered,
        RuleId::BracketedChapter,
    ))
}

fn parse_square_number(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_SQUARE_NUMBER.captures(text)?;
    let number = parse_number(captures.get(1)?.as_str())?;
    let title = captures.get(2)?.as_str().trim();
    if number == 0 || number > 9999 || utf16_len(title) < 2 || utf16_len(title) > 30 {
        return None;
    }
    Some(candidate(
        Some(number),
        title,
        raw,
        CandidateKind::Numbered,
        RuleId::SquareBracketNumber,
    ))
}

fn parse_final_special(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_FINAL_SPECIAL.captures(text)?;
    (utf16_len(captures.get(2)?.as_str()) <= 24).then(|| {
        candidate(
            None,
            text,
            raw,
            CandidateKind::Special,
            RuleId::FinalSpecialTitle,
        )
    })
}

fn parse_ancient_inline(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_ANCIENT_INLINE.captures(text)?;
    if utf16_len(captures.get(1)?.as_str()) > 10 {
        return None;
    }
    let number = parse_number(captures.get(2)?.as_str())?;
    (number > 0).then(|| {
        candidate(
            Some(number),
            text,
            raw,
            CandidateKind::Ancient,
            RuleId::AncientClassicalInline,
        )
    })
}

fn parse_special(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_SPECIAL.captures(text)?;
    let prefix_match = captures.get(1)?;
    let prefix = prefix_match.as_str().trim();
    let tail = captures.get(2).map_or("", |value| value.as_str()).trim();
    let numbered_tail = RE_SPECIAL_NUMBERED_TAIL.is_match(tail);
    if utf16_len(tail) > if numbered_tail { 26 } else { 12 }
        || contains_chapter_title_punctuation(tail)
    {
        return None;
    }
    // 单字“序”“跋”只有独立成行或后接空白/冒号时才是标题，避免正文
    // “序来?”这类普通句子被当成特殊章。
    if matches!(prefix, "序" | "跋") {
        let rest = &text[prefix_match.end()..];
        if !rest.is_empty()
            && !rest.starts_with(char::is_whitespace)
            && !rest.starts_with([':', '：'])
        {
            return None;
        }
    }
    let title = if tail.is_empty() {
        prefix.to_owned()
    } else {
        format!("{prefix} {tail}")
    };
    Some(candidate(
        None,
        &title,
        raw,
        CandidateKind::Special,
        RuleId::SpecialTitle,
    ))
}

fn parse_special_sequence(text: &str, raw: &str) -> Option<ChapterCandidate> {
    if let Some(captures) = RE_SPECIAL_SEQUENCE.captures(text) {
        if utf16_len(captures.get(1)?.as_str()) > 12 {
            return None;
        }
        let title = captures.get(0)?.as_str();
        return Some(candidate(
            None,
            title,
            raw,
            CandidateKind::Special,
            RuleId::SpecialNumberSuffix,
        ));
    }
    RE_SECTION_SEQUENCE.captures(text)?;
    Some(candidate(
        None,
        text,
        raw,
        CandidateKind::Special,
        RuleId::SpecialNumberSuffix,
    ))
}

/// 量词排除表：量词后面紧跟这些字时，这一行是正文里的数量短语，不是章节标题。
/// 表结构便于后续由用户规则追加同类排除项。
pub(crate) const UNIT_COLLISIONS: &[(char, &[char])] = &[
    ('节', &['课']),
    ('回', &['合']),
    (
        '集',
        &[
            '合', '和', '体', '团', '中', '会', '市', '贸', '邮', '结', '训', '散', '资', '聚',
        ],
    ),
    (
        '部',
        &['分', '门', '队', '长', '落', '署', '位', '属', '下'],
    ),
    ('篇', &['目', '幅']),
    (
        '本',
        &[
            '人', '身', '书', '子', '事', '命', '领', '来', '就', '是', '在', '有', '没', '的',
            '月', '年', '期',
        ],
    ),
];

/// 量词后面紧跟常用词的下一字时（第一节课、第一回合、第三集中营），
/// 这一行是正文里的数量短语，不是章节标题。
pub(crate) fn unit_word_collision(unit: char, rest: &str) -> bool {
    let Some(next) = rest.chars().next() else {
        return false;
    };
    UNIT_COLLISIONS
        .iter()
        .find(|(known, _)| *known == unit)
        .is_some_and(|(_, blocked)| blocked.contains(&next))
}

fn parse_chinese_unit(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_CN_HEAD.captures(text)?;
    let number_text = captures.get(1)?.as_str();
    let unit_match = captures.get(2)?;
    let unit = unit_match.as_str();
    if unit_word_collision(unit.chars().next()?, &text[unit_match.end()..]) {
        return None;
    }
    let number = parse_number(number_text)?;
    if number == 0 {
        return Some(candidate(
            None,
            text,
            raw,
            CandidateKind::Special,
            RuleId::ChineseChapterUnit,
        ));
    }
    if number > 99_999 {
        return None;
    }
    let mut title = captures.get(3)?.as_str().trim().to_owned();
    title = title
        .trim_start_matches([':', '：', '、', '.', '．', ',', '，', ' '])
        .to_owned();
    if title.is_empty() {
        title = format!("第{number_text}{unit}");
    }
    if utf16_len(&title) > 34 {
        return None;
    }

    let separator = text
        .find(unit)
        .map(|index| index + unit.chars().next().map_or(0, char::len_utf8))
        .map(|index| &text[index..]);
    let glued = separator.is_some_and(|tail| !tail.is_empty() && !starts_heading_separator(tail));
    if glued
        && ((title.contains(['，', ',']) && utf16_len(&title) > 20)
            || (title.contains(['，', ',']) && (text.ends_with(['。', '？'])))
            || text.ends_with('。'))
    {
        return None;
    }
    Some(candidate(
        Some(number),
        &title,
        raw,
        CandidateKind::Numbered,
        RuleId::ChineseChapterUnit,
    ))
}

/// Recognize a glued numbered heading that the strict prose guard rejects
/// because its title is long and/or contains sentence punctuation, for example
/// `第12章某标题，某副标题！`. Only callers that can check number continuity
/// should use this: ordinary prose lines starting with `第X章` are usually
/// short, so the segmenter accepts these only when the number follows the
/// previous chapter.
pub(crate) fn recognize_glued_chapter(line: &str) -> Option<ChapterCandidate> {
    let text = line.trim();
    if text.len() > 42 * 3 || utf16_len(text) > 42 {
        return None;
    }
    let captures = RE_CN_HEAD.captures(text)?;
    let number = parse_number(captures.get(1)?.as_str())?;
    if number == 0 || number > 99_999 {
        return None;
    }
    let unit = captures.get(2)?.as_str();
    let unit_end = text.find(unit)? + unit.len();
    let tail = &text[unit_end..];
    if tail.is_empty() || starts_heading_separator(tail) {
        return None;
    }
    let mut title = captures.get(3)?.as_str().trim().to_owned();
    title = title
        .trim_start_matches([':', '：', '、', '.', '．', ',', '，', ' '])
        .to_owned();
    let length = utf16_len(&title);
    if !(15..=34).contains(&length) || !title.contains(['，', ',']) {
        return None;
    }
    Some(candidate(
        Some(number),
        &title,
        line,
        CandidateKind::Numbered,
        RuleId::ChineseChapterUnit,
    ))
}

fn parse_rare_unit(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_CN_RARE.captures(text)?;
    let number = parse_number(captures.get(1)?.as_str())?;
    let title = captures.get(4)?.as_str().trim();
    if number == 0 || number > 9999 || title.is_empty() || utf16_len(title) > 34 {
        return None;
    }
    Some(candidate(
        Some(number),
        title,
        raw,
        CandidateKind::Numbered,
        RuleId::RareChapterUnit,
    ))
}

/// Keep the same capture semantics even for lines rejected as candidates.
pub(crate) fn possible_bare_number(text: &str) -> Option<u32> {
    RE_BARE_NUMBER.captures(text)?.get(1)?.as_str().parse().ok()
}

fn parse_bare_arabic(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_BARE_NUMBER.captures(text)?;
    let number = captures.get(1)?.as_str().parse::<u32>().ok()?;
    let title = captures.get(2)?.as_str().trim();
    if number == 0 || number > 9999 || title.is_empty() || utf16_len(title) > 34 {
        return None;
    }
    let looks_like_year = (1900..=2100).contains(&number) && title.starts_with('年');
    let date_like = RE_DATE_LIKE.is_match(title);
    if looks_like_year
        || date_like
        || RE_TITLE_BAD_START.is_match(title)
        || RE_QUANTITY_ONLY.is_match(title)
    {
        return None;
    }
    let between = &text[..text.find(title)?];
    let bracketed = title
        .strip_prefix('【')
        .and_then(|tail| tail.split_once('】'))
        .is_some_and(|(inner, _)| !inner.is_empty() && utf16_len(inner) <= 34);
    if !(between.contains(|character: char| character.is_whitespace() || character == '章')
        || RE_CJK_START.is_match(title)
        || bracketed)
    {
        return None;
    }
    Some(candidate(
        Some(number),
        title,
        raw,
        CandidateKind::BareNumber,
        RuleId::BareArabic,
    ))
}

fn parse_english(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_ENGLISH.captures(text)?;
    let number = captures.get(1)?.as_str().parse::<u32>().ok()?;
    let title = captures.get(2).map_or("", |value| value.as_str()).trim();
    if number == 0 || number > 9999 || utf16_len(title) > 34 || contains_terminal_punctuation(title)
    {
        return None;
    }
    let title = if title.is_empty() {
        format!("Chapter {number}")
    } else {
        title.to_owned()
    };
    Some(candidate(
        Some(number),
        &title,
        raw,
        CandidateKind::Numbered,
        RuleId::EnglishChapter,
    ))
}

fn parse_loose(text: &str, raw: &str) -> Option<ChapterCandidate> {
    if RE_JI_HEAD.is_match(text) {
        return parse_loose_episode(text, raw);
    }
    if RE_LOOSE_ZHANG.is_match(text) {
        return parse_loose_unit_first(text, raw);
    }
    if RE_LOOSE_DUN.is_match(text) {
        return parse_loose_separator(text, raw);
    }
    if RE_LOOSE_DAXIE.is_match(text) {
        return parse_loose_financial(text, raw);
    }
    if RE_LOOSE_CN_SPACE.is_match(text) {
        return parse_loose_chinese_space(text, raw);
    }
    if RE_DAY_HEAD.is_match(text) {
        return parse_loose_day(text, raw);
    }
    if RE_LOOSE_BARE.is_match(text) {
        return parse_loose_bare(text, raw);
    }
    if RE_LOOSE_PIAN.is_match(text) {
        return parse_loose_interpunct_part(text, raw);
    }
    if RE_LOOSE_PART.is_match(text) {
        return parse_loose_part(text, raw);
    }
    None
}

fn parse_loose_episode(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_JI_HEAD.captures(text)?;
    let number_text = captures.get(1)?.as_str();
    if let Some(unit_end) = text.find('集')
        && unit_word_collision('集', &text[unit_end + '集'.len_utf8()..])
    {
        return None;
    }
    let number = parse_number(number_text)?;
    let tail = captures.get(2).map_or("", |value| value.as_str()).trim();
    if !(1..=9999).contains(&number) || !loose_title_ok(tail, true) {
        return None;
    }
    let title = if tail.is_empty() {
        format!("第{number_text}集")
    } else {
        tail.to_owned()
    };
    Some(candidate(
        Some(number),
        &title,
        raw,
        CandidateKind::Numbered,
        RuleId::EpisodeUnitLoose,
    ))
}

fn parse_loose_unit_first(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_LOOSE_ZHANG.captures(text)?;
    let number = parse_number(captures.get(2)?.as_str())?;
    let title = captures.get(3)?.as_str().trim();
    ((1..=9999).contains(&number) && loose_title_ok(title, false)).then(|| {
        candidate(
            Some(number),
            title,
            raw,
            CandidateKind::Numbered,
            RuleId::LooseUnitFirst,
        )
    })
}

fn parse_loose_separator(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_LOOSE_DUN.captures(text)?;
    let number = parse_number(captures.get(1)?.as_str())?;
    let title = captures.get(2)?.as_str().trim();
    ((1..=9999).contains(&number) && loose_title_ok(title, false)).then(|| {
        candidate(
            Some(number),
            title,
            raw,
            CandidateKind::Numbered,
            RuleId::LooseChineseSeparator,
        )
    })
}

fn parse_loose_financial(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_LOOSE_DAXIE.captures(text)?;
    let number = parse_number(captures.get(1)?.as_str())?;
    let title = captures.get(2)?.as_str().trim();
    ((1..=9999).contains(&number) && loose_title_ok(title, false)).then(|| {
        candidate(
            Some(number),
            title,
            raw,
            CandidateKind::Numbered,
            RuleId::LooseFinancialNumber,
        )
    })
}

fn parse_loose_chinese_space(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_LOOSE_CN_SPACE.captures(text)?;
    let number = parse_number(captures.get(1)?.as_str())?;
    let title = captures.get(2)?.as_str().trim();
    ((1..=30).contains(&number) && utf16_len(title) >= 2 && loose_title_ok(title, false)).then(
        || {
            candidate(
                Some(number),
                title,
                raw,
                CandidateKind::Numbered,
                RuleId::LooseChineseSpace,
            )
        },
    )
}

fn parse_loose_day(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_DAY_HEAD.captures(text)?;
    let number_text = captures.get(1)?.as_str();
    let number = parse_number(number_text)?;
    let unit = captures.get(2)?.as_str();
    let tail = captures.get(3).map_or("", |value| value.as_str()).trim();
    if !(1..=99).contains(&number) || !(tail.is_empty() || loose_title_ok(tail, false)) {
        return None;
    }
    let title = if tail.is_empty() {
        format!("第{number_text}{unit}")
    } else {
        tail.to_owned()
    };
    Some(candidate(
        Some(number),
        &title,
        raw,
        CandidateKind::Numbered,
        RuleId::LooseDayUnit,
    ))
}

fn parse_loose_bare(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_LOOSE_BARE.captures(text)?;
    let number = parse_number(captures.get(1)?.as_str())?;
    (1..=9999).contains(&number).then(|| {
        candidate(
            Some(number),
            text,
            raw,
            CandidateKind::Numbered,
            RuleId::LooseBareChineseNumber,
        )
    })
}

fn parse_loose_part(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_LOOSE_PART.captures(text)?;
    let number_text = captures.get(1)?.as_str();
    let number = if RE_ROMAN.is_match(number_text) {
        roman_to_number(number_text)?
    } else {
        number_text.parse::<u32>().ok()?
    };
    let tail = captures.get(2).map_or("", |value| value.as_str()).trim();
    if !(1..=9999).contains(&number) || !(tail.is_empty() || loose_title_ok(tail, false)) {
        return None;
    }
    let title = if tail.is_empty() {
        text.to_owned()
    } else {
        tail.to_owned()
    };
    Some(candidate(
        Some(number),
        &title,
        raw,
        CandidateKind::Numbered,
        RuleId::LooseEnglishPart,
    ))
}

fn parse_loose_interpunct_part(text: &str, raw: &str) -> Option<ChapterCandidate> {
    let captures = RE_LOOSE_PIAN.captures(text)?;
    if utf16_len(captures.get(1)?.as_str()) > 12 {
        return None;
    }
    let number = parse_number(captures.get(2)?.as_str())?;
    let chapter_title = captures.get(3)?.as_str();
    if !(1..=9999).contains(&number) || !loose_title_ok(chapter_title, false) {
        return None;
    }
    Some(candidate(
        Some(number),
        text,
        raw,
        CandidateKind::Numbered,
        RuleId::LooseInterpunctPart,
    ))
}

fn valid_internal_period_title(text: &str) -> bool {
    let Some(captures) = RE_CN_HEAD.captures(text) else {
        return false;
    };
    let separator = captures.get(2).is_some_and(|unit| {
        let tail = &text[unit.end()..];
        starts_heading_separator(tail)
    });
    let title = captures.get(3).map_or("", |value| value.as_str()).trim();
    separator && !title.is_empty() && utf16_len(title) <= 24 && !RE_SENTENCE_PUNCT.is_match(title)
}

fn loose_title_ok(title: &str, empty_allowed: bool) -> bool {
    if title.is_empty() {
        return empty_allowed;
    }
    utf16_len(title) <= 24
        && !title.contains(['。', '！', '？', '；'])
        && !title.starts_with(['的', '，', ',', '、', '。', '：', ':'])
}

fn starts_heading_separator(text: &str) -> bool {
    text.chars().next().is_some_and(|character| {
        character.is_whitespace() || matches!(character, ':' | '：' | '、' | '.' | '．')
    })
}

fn contains_terminal_punctuation(text: &str) -> bool {
    text.contains(['。', '！', '？'])
}

fn contains_chapter_title_punctuation(text: &str) -> bool {
    text.contains(['。', '，', '！', '？', '；', '.', ',', '!', '?', ';'])
}

fn candidate(
    number: Option<u32>,
    title: &str,
    raw: &str,
    kind: CandidateKind,
    rule: RuleId,
) -> ChapterCandidate {
    ChapterCandidate {
        number,
        title: title.trim().to_owned(),
        raw: raw.to_owned(),
        kind,
        rule,
    }
}

pub(crate) fn parse_number(value: &str) -> Option<u32> {
    if RE_NUMERIC_ONLY.is_match(value) {
        return value.chars().try_fold(0_u32, |number, character| {
            let digit = match character {
                '０'..='９' => u32::from(character) - u32::from('０'),
                '0'..='9' => character.to_digit(10)?,
                _ => return None,
            };
            number.checked_mul(10)?.checked_add(digit)
        });
    }

    // A sequence made only from Chinese digit characters is a decimal
    // numeral.  Treating each character as the current digit would turn
    // `二〇一` into `一`.  Unit based forms such as `二百零一` continue
    // through the place value parser below.
    let digits = value
        .chars()
        .map(|character| match character {
            '０'..='９' => Some(u32::from(character) - u32::from('０')),
            '0'..='9' => character.to_digit(10),
            '零' | '〇' => Some(0),
            '一' | '壹' => Some(1),
            '二' | '两' | '兩' | '贰' | '貳' => Some(2),
            '三' | '叁' | '參' | '叄' => Some(3),
            '四' | '肆' => Some(4),
            '五' | '伍' => Some(5),
            '六' | '陆' | '陸' => Some(6),
            '七' | '柒' => Some(7),
            '八' | '捌' => Some(8),
            '九' | '玖' => Some(9),
            _ => None,
        })
        .collect::<Option<Vec<_>>>();
    if let Some(digits) = digits {
        if digits.is_empty() {
            return None;
        }
        return digits.into_iter().try_fold(0_u32, |number, digit| {
            number.checked_mul(10)?.checked_add(digit)
        });
    }

    let roman = match value {
        "Ⅰ" => Some(1),
        "Ⅱ" => Some(2),
        "Ⅲ" => Some(3),
        "Ⅳ" => Some(4),
        "Ⅴ" => Some(5),
        "Ⅵ" => Some(6),
        "Ⅶ" => Some(7),
        "Ⅷ" => Some(8),
        "Ⅸ" => Some(9),
        "Ⅹ" => Some(10),
        "Ⅺ" => Some(11),
        "Ⅻ" => Some(12),
        _ => None,
    };
    if roman.is_some() {
        return roman;
    }

    let mut characters = value.chars();
    let first = characters.next()?;
    let tens = match first {
        '廿' => Some(20),
        '卅' => Some(30),
        '卌' => Some(40),
        _ => None,
    };
    if let Some(tens) = tens {
        let rest: String = characters.collect();
        return if rest.is_empty() {
            Some(tens)
        } else {
            Some(tens.checked_add(parse_number(&rest)?)?)
        };
    }

    let mut total = 0_u32;
    let mut current = 0_u32;
    for character in value.chars() {
        let digit = match character {
            '零' | '〇' => Some(0),
            '一' | '壹' => Some(1),
            '二' | '两' | '贰' => Some(2),
            '三' | '叁' => Some(3),
            '四' | '肆' => Some(4),
            '五' | '伍' => Some(5),
            '六' | '陆' => Some(6),
            '七' | '柒' => Some(7),
            '八' | '捌' => Some(8),
            '九' | '玖' => Some(9),
            _ => None,
        };
        if let Some(digit) = digit {
            current = digit;
            continue;
        }
        let unit = match character {
            '十' | '拾' => Some(10),
            '百' | '佰' => Some(100),
            '千' | '仟' => Some(1000),
            _ => None,
        }?;
        total = total.checked_add(current.max(1).checked_mul(unit)?)?;
        current = 0;
    }
    total.checked_add(current)
}

fn roman_to_number(value: &str) -> Option<u32> {
    let mut total = 0_i64;
    let upper = value.to_ascii_uppercase();
    let values: Vec<i64> = upper
        .chars()
        .map(|character| match character {
            'I' => 1,
            'V' => 5,
            'X' => 10,
            'L' => 50,
            'C' => 100,
            'D' => 500,
            'M' => 1000,
            _ => 0,
        })
        .collect();
    for (index, value) in values.iter().enumerate() {
        let next = values.get(index + 1).copied().unwrap_or(0);
        total = if *value < next {
            total.checked_sub(*value)?
        } else {
            total.checked_add(*value)?
        };
    }
    u32::try_from(total).ok().filter(|number| *number > 0)
}

pub(crate) fn utf16_len(text: &str) -> usize {
    text.encode_utf16().count()
}

#[cfg(test)]
mod tests {
    use super::{CandidateKind, RecognitionMode, RuleId, parse_number, recognize};

    fn strict(line: &str) -> Option<super::ChapterCandidate> {
        recognize(line, RecognitionMode::Strict)
    }

    fn loose(line: &str) -> Option<super::ChapterCandidate> {
        recognize(line, RecognitionMode::Loose)
    }

    #[test]
    fn long_prose_and_padded_labels_keep_the_original_heading_contract() {
        let long = "正文段落。".repeat(50_000);
        assert!(loose(&long).is_none());
        let padded = format!(" 正文：{}【第七章】 远行  ", "　".repeat(512));
        let found = strict(&padded).unwrap();
        assert_eq!(found.raw, padded);
        assert_eq!(found.number, Some(7));
        assert_eq!(found.title, "远行");
    }

    #[test]
    fn migrates_legacy_strict_numbered_forms() {
        let cases = [
            ("001 开局", 1, "开局", RuleId::BareArabic),
            ("第１２章 出发", 12, "出发", RuleId::ChineseChapterUnit),
            ("第九十九回 夜雨", 99, "夜雨", RuleId::ChineseChapterUnit),
            (
                "第10130章 新的一章",
                10_130,
                "新的一章",
                RuleId::ChineseChapterUnit,
            ),
            ("第1夜 人面疮", 1, "人面疮", RuleId::RareChapterUnit),
            ("第12萌 边界试验", 12, "边界试验", RuleId::RareChapterUnit),
            ("Chapter 7: Arrival", 7, "Arrival", RuleId::EnglishChapter),
            ("Chap. 8", 8, "Chapter 8", RuleId::EnglishChapter),
            (
                "第一章 歧照。书信和写作",
                1,
                "歧照。书信和写作",
                RuleId::ChineseChapterUnit,
            ),
            (
                "第八十章【巨蛋生死进行时】（八）",
                80,
                "【巨蛋生死进行时】（八）",
                RuleId::ChineseChapterUnit,
            ),
        ];
        for (line, number, title, rule) in cases {
            let result = strict(line).unwrap_or_else(|| panic!("expected candidate for {line}"));
            assert_eq!(result.number, Some(number), "{line}");
            assert_eq!(result.title, title, "{line}");
            assert_eq!(result.rule, rule, "{line}");
        }
        let ancient = strict("始计第一").expect("ancient inline form is a strict candidate");
        assert_eq!(ancient.number, Some(1));
        assert_eq!(ancient.title, "始计第一");
        assert_eq!(ancient.kind, CandidateKind::Ancient);
        assert_eq!(ancient.rule, RuleId::AncientClassicalInline);
        let second_ancient = strict("曲礼上第十二").expect("multi-character ancient number");
        assert_eq!(second_ancient.number, Some(12));
        assert_eq!(second_ancient.kind, CandidateKind::Ancient);
    }

    #[test]
    fn parses_chinese_digit_sequences_as_decimal_numbers() {
        for (raw, expected) in [
            ("二〇一", 201),
            ("二〇二", 202),
            ("貳〇壹", 201),
            ("２０３", 203),
            ("二百零一", 201),
            ("廿一", 21),
        ] {
            assert_eq!(parse_number(raw), Some(expected), "{raw}");
        }
    }

    #[test]
    fn migrates_legacy_special_headings() {
        for line in ["序章 相约", "楔子", "番外十二 后记", "后记：今日说明"] {
            let result =
                strict(line).unwrap_or_else(|| panic!("expected special heading for {line}"));
            assert_eq!(result.kind, CandidateKind::Special, "{line}");
            assert_eq!(result.number, None, "{line}");
        }
        let zero = strict("第零章").expect("legacy zero chapter is special");
        assert_eq!(zero.kind, CandidateKind::Special);
        assert_eq!(zero.title, "第零章");
    }

    #[test]
    fn migrates_legacy_bracket_and_decoration_forms() {
        let cases = [
            (
                "【第001章】 女人是恶魔",
                Some(1),
                "女人是恶魔",
                RuleId::ChineseChapterUnit,
            ),
            (
                "第003章】 破石毅纪录",
                Some(3),
                "破石毅纪录",
                RuleId::ChineseChapterUnit,
            ),
            (
                "【第三章 重生之北大生】",
                Some(3),
                "重生之北大生",
                RuleId::ChineseChapterUnit,
            ),
            (
                "☆、第九十三章 破石毅纪录",
                Some(93),
                "破石毅纪录",
                RuleId::ChineseChapterUnit,
            ),
            (
                "〔一〕桃花带杀",
                Some(1),
                "桃花带杀",
                RuleId::SquareBracketNumber,
            ),
            ("【八】昆神", Some(8), "昆神", RuleId::BracketedChapter),
            ("【001】昆神", Some(1), "昆神", RuleId::BracketedChapter),
            ("0001【父子俩】", Some(1), "【父子俩】", RuleId::BareArabic),
        ];
        for (line, number, title, rule) in cases {
            let result = strict(line).unwrap_or_else(|| panic!("expected candidate for {line}"));
            assert_eq!(result.number, number, "{line}");
            assert_eq!(result.title, title, "{line}");
            assert_eq!(result.rule, rule, "{line}");
        }
        let no_title =
            strict("【第003章 】").expect("empty title falls back to legacy chapter label");
        assert_eq!(no_title.title, "第003章");
    }

    #[test]
    fn loose_candidates_match_legacy_fallback_synthetics() {
        let cases = [
            ("一、灯市", 1, "灯市", RuleId::LooseChineseSeparator),
            (
                "壹、顺天丁酉科场案",
                1,
                "顺天丁酉科场案",
                RuleId::LooseChineseSeparator,
            ),
            ("章一 断肠", 1, "断肠", RuleId::LooseUnitFirst),
            ("Part.2 可怕变身", 2, "可怕变身", RuleId::LooseEnglishPart),
            ("BOOK I", 1, "BOOK I", RuleId::LooseEnglishPart),
            ("一", 1, "一", RuleId::LooseBareChineseNumber),
            (
                "壹　想当清官不容易",
                1,
                "想当清官不容易",
                RuleId::LooseFinancialNumber,
            ),
            (
                "一 两个警察三十年",
                1,
                "两个警察三十年",
                RuleId::LooseChineseSpace,
            ),
            ("第一天", 1, "第一天", RuleId::LooseDayUnit),
            ("第2集：出发", 2, "出发", RuleId::EpisodeUnitLoose),
            (
                "白骨恸·第一篇·及笄",
                1,
                "白骨恸·第一篇·及笄",
                RuleId::LooseInterpunctPart,
            ),
        ];
        for (line, number, title, rule) in cases {
            let result =
                loose(line).unwrap_or_else(|| panic!("expected loose candidate for {line}"));
            assert_eq!(result.number, Some(number), "{line}");
            assert_eq!(result.title, title, "{line}");
            assert_eq!(result.rule, rule, "{line}");
        }
        assert!(
            strict("一、灯市").is_none(),
            "loose-only form must stay gated in strict mode"
        );
        assert!(
            strict("白骨恸·第一篇·及笄").is_none(),
            "interpunct part is loose-only"
        );
        for line in [
            "白骨恸·第1篇·及笄",
            "白骨恸·第一篇·",
            "白骨恸·第千篇·及笄",
            "白骨恸·第一篇·及笄。",
            "白骨恸·第一篇·，及笄",
        ] {
            assert!(loose(line).is_none(), "invalid interpunct part {line}");
        }
    }

    #[test]
    fn migrates_legacy_false_positive_gates() {
        for line in [
            "第2章 正文内容免费阅读：",
            "最终章甲。乙",
            "2019 年 3 月",
            "11 月的第二周，公司开会",
            "500万元",
            "第二节比赛开始，篮网队先攻。",
            "第三节比赛依旧打得难分难解。",
            "第一夜，他睡不着",
            "第12萌界限试验",
            "第一章写完，他就走了。",
            "始计第一。正文",
            "1 - foo",
            "1 'foo",
            "1【】foo",
            "【1】列表项",
            "【12】列表项",
            "第1夜人面疮",
        ] {
            assert!(strict(line).is_none(), "legacy gate should reject {line}");
        }
        assert!(
            loose("一 两个警察三十年。正文").is_none(),
            "loose title rejects sentence punctuation"
        );
        assert!(
            loose("第七天").is_some(),
            "legacy day-unit fallback permits a standalone heading"
        );
        assert!(
            strict("第七天").is_none(),
            "day-unit fallback is loose-only"
        );
    }

    #[test]
    fn glued_long_comma_titles_need_sequence_checked_promotion() {
        let heading = "第12章某标题，某副标题加长版继续加长直到超过二十字！";
        assert!(
            strict(heading).is_none(),
            "strict guard still rejects glued prose-like titles"
        );
        let promoted = super::recognize_glued_chapter(heading).expect("glued heading");
        assert_eq!(promoted.number, Some(12));
        assert_eq!(
            promoted.title,
            "某标题，某副标题加长版继续加长直到超过二十字！"
        );
        assert_eq!(promoted.rule, RuleId::ChineseChapterUnit);
        for prose in [
            "第12章写完了，他就走了。",
            "第12章，他走了。",
            "第12章 标题，副标题加长版！",
            "第12章某标题某副标题某副标题",
        ] {
            assert!(
                super::recognize_glued_chapter(prose).is_none(),
                "not a glued long comma title: {prose}"
            );
        }
    }

    #[test]
    fn bare_special_words_require_a_separator_before_a_tail() {
        assert!(
            strict("序来?\"").is_none(),
            "prose starting with 序 is not a heading"
        );
        assert!(strict("跋涉，继续前行。").is_none());
        assert_eq!(strict("序").expect("bare 序").title, "序");
        assert_eq!(strict("跋").expect("bare 跋").title, "跋");
        assert_eq!(strict("序 远行").expect("spaced 序").title, "序 远行");
        assert_eq!(strict("跋：后记").expect("colon 跋").title, "跋 后记");
        assert!(
            strict("后记? 不").is_none(),
            "ASCII punctuation is rejected in special tails"
        );
    }

    #[test]
    fn bare_dates_never_become_chapter_headings() {
        for line in [
            "2011.11",
            "2011-11",
            "2011/11",
            "2011.11.11",
            "2011-11-11",
            "2026/1/2",
            "1900.2.12",
            "1898-7-3",
            "1999.12。",
        ] {
            assert!(strict(line).is_none(), "strict date line {line}");
            assert!(loose(line).is_none(), "loose date line {line}");
        }
        assert!(
            loose("2011.11 后记").is_some(),
            "a dated title with real trailing text is not a bare date"
        );
    }

    #[test]
    fn recognizes_episode_sequence_section_headings() {
        let found = strict("第一次 冒险·迷失之城（1）").expect("section sequence heading");
        assert_eq!(found.kind, CandidateKind::Special);
        assert_eq!(found.number, None);
        assert_eq!(found.title, "第一次 冒险·迷失之城（1）");
        assert_eq!(found.rule, RuleId::SpecialNumberSuffix);
        assert!(strict("第一次 冒险·迷失之城（1）后续").is_none());
        assert!(strict("第一次 冒险·迷失之城").is_none());
    }

    #[test]
    fn makes_candidate_only_and_preserves_legacy_unit_classification() {
        let result = strict("第1节 小节").expect("legacy treats 第X节 as a top-level candidate");
        assert_eq!(result.kind, CandidateKind::Numbered);
        assert_eq!(result.rule, RuleId::ChineseChapterUnit);
        assert_eq!(result.raw, "第1节 小节");

        let padded = strict("  序章  ").expect("special candidate after trimming");
        assert_eq!(padded.title, "序章");
        assert_eq!(padded.raw, "  序章  ");
    }

    #[test]
    fn enforces_legacy_utf16_heading_limits() {
        for count in [6, 7] {
            let prefix = "😀".repeat(count);
            let heading = format!("{prefix}（一）");
            assert_eq!(strict(&heading).is_some(), count == 6, "{heading}");
        }
        for count in [12, 13] {
            let tail = "😀".repeat(count);
            let heading = format!("最终章{tail}");
            assert_eq!(strict(&heading).is_some(), count == 12, "{heading}");
        }
        for count in [5, 6] {
            let prefix = "𠀀".repeat(count);
            let heading = format!("{prefix}第一");
            assert_eq!(strict(&heading).is_some(), count == 5, "{heading}");
        }
        for count in [6, 7] {
            let prefix = "𠀀".repeat(count);
            let heading = format!("{prefix}·第一篇·甲");
            assert_eq!(loose(&heading).is_some(), count == 6, "{heading}");
        }
        for count in [12, 13] {
            let tail = "😀".repeat(count);
            let heading = format!("甲·第一篇·{tail}");
            assert_eq!(loose(&heading).is_some(), count == 12, "{heading}");
        }
        for count in [16, 17] {
            let tail = "😀".repeat(count);
            let heading = format!("【第1章 {tail}】");
            assert_eq!(strict(&heading).is_some(), count == 16, "{heading}");
        }
    }

    #[test]
    fn ad_title_limit_counts_utf16_code_units() {
        for count in [20, 21] {
            let title = "😀".repeat(count);
            let heading = format!("第1章{title}免费阅读：");
            assert_eq!(super::matches_ad_chapter_title(&heading), count == 20);
        }
        assert!(strict("最终章甲。").is_some());
    }

    #[test]
    fn unicode_whitespace_is_a_heading_separator() {
        for separator in ["\u{00a0}", "\u{000b}", "\u{202f}"] {
            let chinese = format!("第1章{separator}尾声，全文。");
            assert!(strict(&chinese).is_some(), "{chinese}");
            let arabic = format!("1{separator}Arrival");
            assert!(strict(&arabic).is_some(), "{arabic}");
        }
    }

    #[test]
    fn roman_parts_follow_legacy_next_character_subtraction() {
        let cases = [
            ("IV", 4),
            ("IX", 9),
            ("XL", 40),
            ("XC", 90),
            ("CD", 400),
            ("CM", 900),
            ("IIII", 4),
            ("IIV", 5),
            ("IC", 99),
            ("IIX", 10),
            ("VIV", 9),
        ];
        for (roman, number) in cases {
            let heading = format!("BOOK {roman}");
            let result = loose(&heading).expect("legacy Roman candidate");
            assert_eq!(result.number, Some(number), "{heading}");
            assert_eq!(result.title, heading);
            assert_eq!(result.rule, RuleId::LooseEnglishPart);
        }
        let overflow_tail =
            loose("BOOK VIIIIII").expect("legacy captures at most six numeral letters");
        assert_eq!(overflow_tail.number, Some(10));
        assert_eq!(overflow_tail.title, "I");
    }

    #[test]
    fn unit_plus_common_word_stays_a_quantity_phrase() {
        for line in ["第一节课开始", "第一回合 开始"] {
            assert!(strict(line).is_none(), "{line}");
        }
        // 「章」不参与量词消歧：标题常直接接「程序」「承诺」等词。
        assert_eq!(strict("第一章程序").expect("chapter title").number, Some(1));
        for line in ["第三集合", "第二集中营", "第一节课 开始"] {
            assert!(loose(line).is_none(), "{line}");
        }
        // 带分隔符的正常章节标题不受影响。
        assert_eq!(
            strict("第一节 风起").expect("plain section").number,
            Some(1)
        );
        assert_eq!(strict("第一回 归来").expect("plain round").number, Some(1));
        assert_eq!(loose("第2集 出发").expect("episode").number, Some(2));
    }
}
