//! OPF metadata validation, XML escaping and stable identifiers.

use std::collections::HashSet;
use std::fmt::Write as _;
use std::time::{SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};

use crate::api::{BookMetadata, DesktopPlan};

pub(crate) const TRANSLATOR_LIMIT: usize = 1024;
pub(crate) const PUBLISHER_LIMIT: usize = 1024;
pub(crate) const DESCRIPTION_LIMIT: usize = 8 * 1024;
pub(crate) const SUBJECT_LIMIT: usize = 256;
pub(crate) const MAX_SUBJECTS: usize = 64;

fn invalid_xml_char(text: &str) -> Option<char> {
    text.chars().find(|&c| {
        (!matches!(c, '\t' | '\n' | '\r') && c < ' ') || matches!(c, '\u{fffe}' | '\u{ffff}')
    })
}

pub(super) fn valid_xml(text: &str) -> Result<(), String> {
    if let Some(c) = invalid_xml_char(text) {
        return Err(format!(
            "书稿或标题含 XML 无法表示的字符 U+{:04X}，请复核后再导出。",
            u32::from(c)
        ));
    }
    Ok(())
}

pub(super) fn escape_into(xml: &mut String, text: &str) {
    for c in text.chars() {
        match c {
            '&' => xml.push_str("&amp;"),
            '<' => xml.push_str("&lt;"),
            '>' => xml.push_str("&gt;"),
            '"' => xml.push_str("&quot;"),
            '\'' => xml.push_str("&apos;"),
            _ => xml.push(c),
        }
    }
}

pub(super) fn label(text: &str) -> Result<String, String> {
    valid_xml(text)?;
    if text.len() > 4096 {
        return Err("书名、卷名或章名超过 4096 个 UTF-8 字节。".into());
    }
    let mut value = String::new();
    escape_into(&mut value, text);
    Ok(value)
}

/// Trim, bound, validate and escape one metadata value for the OPF.
fn metadata_text(name: &str, value: &str, limit: usize) -> Result<Option<String>, String> {
    let value = value.trim();
    if value.is_empty() {
        return Ok(None);
    }
    if value.len() > limit {
        return Err(format!("{name}超过 {limit} 个 UTF-8 字节。"));
    }
    if let Some(c) = invalid_xml_char(value) {
        return Err(format!(
            "{name}含 XML 无法表示的字符 U+{:04X}，请修改后再导出。",
            u32::from(c)
        ));
    }
    let mut escaped = String::new();
    escape_into(&mut escaped, value);
    Ok(Some(escaped))
}

pub(crate) fn metadata_language(value: &str) -> Result<String, String> {
    const LANGUAGE_LIMIT: usize = 35;
    const BAD: &str = "语言代码需为 BCP 47 格式（例如 zh 或 zh-CN），且不超过 35 个字节。";
    let value = value.trim();
    if value.is_empty() {
        return Ok("zh".to_owned());
    }
    if value.len() > LANGUAGE_LIMIT {
        return Err(BAD.into());
    }
    let mut parts = value.split('-');
    let primary = parts.next().unwrap_or_default();
    let primary_ok =
        (2..=8).contains(&primary.len()) && primary.bytes().all(|b| b.is_ascii_alphabetic());
    let rest_ok = parts.all(|part| {
        (1..=8).contains(&part.len()) && part.bytes().all(|b| b.is_ascii_alphanumeric())
    });
    if primary_ok && rest_ok {
        Ok(value.to_owned())
    } else {
        Err(BAD.into())
    }
}

/// Validate an ISBN-10 or ISBN-13, allowing spaces and hyphens, and return it
/// without separators. The URN prefix is added when it is written to the OPF.
pub(crate) fn metadata_isbn(value: &str) -> Result<Option<String>, String> {
    let value = value.trim();
    if value.is_empty() {
        return Ok(None);
    }
    if value.len() > 64 {
        return Err("ISBN 不能超过 64 个字节。".into());
    }
    let mut cleaned = String::new();
    for c in value.chars() {
        match c {
            '-' | ' ' | '\u{3000}' => {}
            'X' | 'x' => cleaned.push('X'),
            c if c.is_ascii_digit() => cleaned.push(c),
            _ => return Err("ISBN 只能包含数字、X 和连字符。".into()),
        }
    }
    let valid = match cleaned.len() {
        10 => {
            let bytes = cleaned.as_bytes();
            bytes[..9].iter().all(u8::is_ascii_digit)
                && (bytes[9].is_ascii_digit() || bytes[9] == b'X')
                && bytes
                    .iter()
                    .zip((1u32..=10).rev())
                    .map(|(&b, weight)| {
                        let digit = if b == b'X' { 10 } else { u32::from(b - b'0') };
                        digit * weight
                    })
                    .sum::<u32>()
                    % 11
                    == 0
        }
        13 => {
            cleaned.bytes().all(|b| b.is_ascii_digit())
                && (cleaned.starts_with("978") || cleaned.starts_with("979"))
                && cleaned
                    .bytes()
                    .enumerate()
                    .map(|(index, b)| {
                        let digit = u32::from(b - b'0');
                        if index.is_multiple_of(2) {
                            digit
                        } else {
                            digit * 3
                        }
                    })
                    .sum::<u32>()
                    % 10
                    == 0
        }
        _ => false,
    };
    if valid {
        Ok(Some(cleaned))
    } else {
        Err("ISBN 校验失败，请检查 10 位或 13 位 ISBN 是否正确。".into())
    }
}

fn metadata_subjects(subjects: &[String]) -> Result<String, String> {
    let mut output = String::new();
    let mut seen = HashSet::new();
    for raw in subjects {
        let value = raw.trim();
        if value.is_empty() || seen.contains(value) {
            continue;
        }
        if seen.len() >= MAX_SUBJECTS {
            return Err(format!("分类数量超过 {MAX_SUBJECTS} 个。"));
        }
        seen.insert(value);
        let Some(escaped) = metadata_text("分类", value, SUBJECT_LIMIT)? else {
            continue;
        };
        write!(output, "<dc:subject>{escaped}</dc:subject>").unwrap();
    }
    Ok(output)
}

pub(super) fn metadata_before_language(metadata: &BookMetadata) -> Result<String, String> {
    let mut output = String::new();
    if let Some(translator) = metadata_text("译者信息", &metadata.translator, TRANSLATOR_LIMIT)?
    {
        write!(
            output,
            r##"<dc:contributor id="translator">{translator}</dc:contributor><meta refines="#translator" property="role" scheme="marc:relators">trl</meta>"##
        )
        .unwrap();
    }
    if let Some(publisher) = metadata_text("出版社信息", &metadata.publisher, PUBLISHER_LIMIT)?
    {
        write!(output, "<dc:publisher>{publisher}</dc:publisher>").unwrap();
    }
    Ok(output)
}

pub(super) fn metadata_after_language(metadata: &BookMetadata) -> Result<String, String> {
    let mut output = metadata_subjects(&metadata.subjects)?;
    if let Some(description) = metadata_text("简介", &metadata.description, DESCRIPTION_LIMIT)? {
        write!(output, "<dc:description>{description}</dc:description>").unwrap();
    }
    if let Some(isbn) = metadata_isbn(&metadata.isbn)? {
        write!(
            output,
            r#"<dc:identifier id="isbn">urn:isbn:{isbn}</dc:identifier>"#
        )
        .unwrap();
    }
    Ok(output)
}

// EPUB requires an unambiguous UTC dcterms:modified value, at second precision.
pub(super) fn timestamp(seconds: u64) -> String {
    let mut days = seconds / 86_400;
    let mut year = 1970_u64;
    let leap = |y: u64| y.is_multiple_of(4) && (!y.is_multiple_of(100) || y.is_multiple_of(400));
    while days >= 365 + u64::from(leap(year)) {
        days -= 365 + u64::from(leap(year));
        year += 1;
    }
    let mut month = 1;
    for size in [
        31,
        28 + u64::from(leap(year)),
        31,
        30,
        31,
        30,
        31,
        31,
        30,
        31,
        30,
        31,
    ] {
        if days < size {
            break;
        }
        days -= size;
        month += 1;
    }
    format!(
        "{year:04}-{month:02}-{:02}T{:02}:{:02}:{:02}Z",
        days + 1,
        seconds / 3600 % 24,
        seconds / 60 % 60,
        seconds % 60
    )
}

pub(super) fn edition_metadata(edition: &crate::workflow::Edition) -> Result<String, String> {
    let mut tags = String::new();
    if let Some(date) = metadata_text("出版日期", &edition.date, 10)? {
        let valid = || -> Option<()> {
            let mut fields = date.split('-');
            let year = fields.next()?.parse::<u32>().ok()?;
            let month = fields.next()?.parse::<usize>().ok()?;
            let day = fields.next()?.parse::<usize>().ok()?;
            let leap =
                year.is_multiple_of(4) && (!year.is_multiple_of(100) || year.is_multiple_of(400));
            let max = [
                0,
                31,
                28 + usize::from(leap),
                31,
                30,
                31,
                30,
                31,
                31,
                30,
                31,
                30,
                31,
            ]
            .get(month)
            .copied()?;
            (year > 0 && day > 0 && day <= max && date == format!("{year:04}-{month:02}-{day:02}"))
                .then_some(())
        };
        valid().ok_or("出版日期应为有效的 YYYY-MM-DD 日期。")?;
        write!(tags, "<dc:date>{date}</dc:date>").unwrap();
    }
    if let Some(series) = metadata_text("系列", &edition.series, 512)? {
        write!(tags,r##"<meta property="belongs-to-collection" id="series">{series}</meta><meta refines="#series" property="collection-type">series</meta><meta name="calibre:series" content="{series}"/>"##).unwrap();
        if let Some(index) = edition.series_index {
            write!(tags,r##"<meta refines="#series" property="group-position">{index}</meta><meta name="calibre:series_index" content="{index}"/>"##).unwrap();
        }
    } else if edition.series_index.is_some() {
        return Err("系列序号需要系列名。".into());
    }
    Ok(tags)
}

pub(super) fn publication_id(
    text: &str,
    plan: Option<&DesktopPlan>,
    edition: &crate::workflow::Edition,
) -> Result<String, String> {
    let identifier = if plan.is_some_and(|plan| plan.layout.refresh_identifier) {
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |duration| duration.as_nanos());
        let mut hasher = Sha256::new();
        hasher.update(text.as_bytes());
        hasher.update(b"\0");
        hasher.update(stamp.to_le_bytes());
        format!("urn:sha256:{:x}", hasher.finalize())
    } else if let Some(id) = metadata_text("书籍标识符", &edition.identifier, 512)? {
        if id.contains(char::is_whitespace) {
            return Err("标识符不能含空白。".into());
        }
        id
    } else {
        format!("urn:sha256:{:x}", Sha256::digest(text.as_bytes()))
    };
    Ok(identifier)
}
