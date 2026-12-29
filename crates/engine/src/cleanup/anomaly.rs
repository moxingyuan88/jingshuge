//! Conservative review suggestions, never an attempt to guess missing letters.
use regex::Regex;
use std::sync::LazyLock;

const MIN_NOISE_CHARS: usize = 48;
const MIN_NOISE_SYMBOL_PERCENT: usize = 25;
const MIN_NOISE_DIGIT_PERCENT: usize = 10;
const MAX_NOISE_SPACE_PERCENT: usize = 5;

fn private_use(c: char) -> bool {
    matches!(c as u32, 0xe000..=0xf8ff | 0xf0000..=0xffffd | 0x0010_0000..=0x0010_fffd)
}
fn invalid_xml(c: char) -> bool {
    matches!(c as u32, 0..=8 | 11..=12 | 14..=31 | 0xfffe | 0xffff)
}

/// Require mixed case, digits and dense punctuation without natural words.
/// URLs, code, formulas and ordinary foreign scripts are excluded. Ambiguous
/// strings remain untouched; even detected noise still requires user review.
fn noise(raw: &str) -> bool {
    static URL: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?i)(?:https?://|www\.|[a-z0-9-]+\.(?:com|org|net|cn|io|dev|edu|gov)(?:/|\b))")
            .unwrap()
    });
    let text = raw.trim();
    if text.contains(['=', '{', '}', '[', ']', '<', '>', '\0', '\u{1}'])
        || text.contains('\u{60}')
        || text.contains('\\')
        || text.contains("//")
        || URL.is_match(text)
    {
        return false;
    }
    let n = text.chars().count();
    if n < MIN_NOISE_CHARS || !text.is_ascii() {
        return false;
    }
    let mut lower = 0;
    let mut upper = 0;
    let mut digits = 0;
    let mut symbols = 0;
    let mut spaces = 0;
    let mut word_run = 0;
    for c in text.chars() {
        lower += usize::from(c.is_ascii_lowercase());
        upper += usize::from(c.is_ascii_uppercase());
        digits += usize::from(c.is_ascii_digit());
        symbols += usize::from(c.is_ascii_punctuation());
        spaces += usize::from(c.is_whitespace());
        word_run = if c.is_ascii_alphabetic() {
            word_run + 1
        } else {
            0
        };
        if word_run >= 4 {
            return false;
        }
    }
    lower >= 4
        && upper >= 4
        && digits * 100 >= n * MIN_NOISE_DIGIT_PERCENT
        && symbols * 100 >= n * MIN_NOISE_SYMBOL_PERCENT
        && spaces * 100 <= n * MAX_NOISE_SPACE_PERCENT
}

pub(super) fn replacement(raw: &str) -> Option<(&'static str, String)> {
    static MOJIBAKE: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"(?:锟斤拷){2,}").unwrap());
    if noise(raw) {
        return Some(("疑似符号乱码段", String::new()));
    }
    let chars: Vec<char> = raw.chars().collect();
    let mut cleaned = String::with_capacity(raw.len());
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if c == '\u{fffd}' || invalid_xml(c) {
            i += 1;
            continue;
        }
        if private_use(c) {
            let start = i;
            while i < chars.len() && private_use(chars[i]) {
                i += 1;
            }
            if i - start == 1 {
                cleaned.push(c);
            }
            continue;
        }
        cleaned.push(c);
        i += 1;
    }
    let cleaned = MOJIBAKE.replace_all(&cleaned, "").into_owned();
    if cleaned == raw {
        None
    } else {
        Some((
            "乱码与异常字符",
            if cleaned.trim().is_empty() {
                String::new()
            } else {
                cleaned
            },
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn cleans_only_explicit_bad_characters() {
        assert_eq!(
            replacement("  晨风\u{fffd}拂过\u{e001}\u{e002}窗台\u{7}。  ")
                .unwrap()
                .1,
            "  晨风拂过窗台。  "
        );
        assert_eq!(replacement("正文锟斤拷锟斤拷仍在").unwrap().1, "正文仍在");
        assert_eq!(replacement("\u{fffd}\u{fffe}\0").unwrap().1, "");
        for text in [
            "龘靐齉𠮷与锟斤拷这个术语",
            "孤立私用字\u{e001}暂不猜测",
            "日本語・한국어・Français・Русский",
            "Symbols: @#$%^&*() 123, price $8.00",
        ] {
            assert!(replacement(text).is_none(), "{text}");
        }
    }
    #[test]
    fn mixed_noise_vs_english_urls_code() {
        let garbage = "q7#Z2!m9@R4%t8&K1*p6?V3+q7#Z2!m9@R4%t8&K1*p6?V3+q7#Z2!";
        assert_eq!(replacement(garbage).unwrap().1, "");
        for text in [
            "This is a normal English paragraph with 42 numbers and punctuation!",
            "https://example.com/q7#Z2!m9@R4%t8&K1*p6?V3+q7#Z2!m9@R4%t8&K1*p6?V3+",
            "let x = q7 + Z2; // a code sample with symbols, uppercase and digits",
            "a[0] = (b[1] + 2) * (c[3] - 4);",
            "q7#Z2!混有正常正文m9@R4%t8&K1*p6?V3+q7#Z2!m9@R4%t8&K1*p6?V3+",
        ] {
            assert!(replacement(text).is_none(), "{text}");
        }
    }
}
