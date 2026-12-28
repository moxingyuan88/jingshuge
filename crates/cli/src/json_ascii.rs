// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

//! Escape non-ASCII characters in UTF-8 JSON output as `\uXXXX` so standard
//! output stays pure ASCII and never depends on the caller's console code page.

use std::fmt::Write as FmtWrite;
use std::io::{self, Write};

pub(crate) fn escape_text(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for ch in text.chars() {
        if ch.is_ascii() {
            out.push(ch);
        } else {
            push_escaped_char(&mut out, ch);
        }
    }
    out
}

fn push_escaped_char(out: &mut String, ch: char) {
    let mut units = [0u16; 2];
    for unit in ch.encode_utf16(&mut units) {
        let _ = write!(out, "\\u{unit:04x}");
    }
}

const fn utf8_width(lead: u8) -> usize {
    match lead {
        0xC2..=0xDF => 2,
        0xE0..=0xEF => 3,
        0xF0..=0xF4 => 4,
        _ => 0,
    }
}

fn invalid_utf8(message: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, message.to_owned())
}

/// Streaming wrapper that escapes non-ASCII UTF-8 characters on the fly and
/// buffers at most one split multi-byte sequence between `write` calls.
pub(crate) struct AsciiWriter<W: Write> {
    inner: W,
    pending: Vec<u8>,
}

impl<W: Write> AsciiWriter<W> {
    pub(crate) fn new(inner: W) -> Self {
        Self {
            inner,
            pending: Vec::with_capacity(8),
        }
    }

    pub(crate) fn finish(mut self) -> io::Result<()> {
        if !self.pending.is_empty() {
            return Err(invalid_utf8("输出包含不完整的 UTF-8 字符。"));
        }
        self.inner.flush()
    }

    fn convert_chunk(data: &[u8]) -> io::Result<(Vec<u8>, usize)> {
        let mut out = Vec::with_capacity(data.len());
        let mut scratch = String::with_capacity(16);
        let mut index = 0;
        while index < data.len() {
            let byte = data[index];
            if byte.is_ascii() {
                out.push(byte);
                index += 1;
                continue;
            }
            let width = utf8_width(byte);
            if width == 0 {
                return Err(invalid_utf8("输出包含无效的 UTF-8 字节。"));
            }
            if index + width > data.len() {
                break;
            }
            let text = std::str::from_utf8(&data[index..index + width])
                .map_err(|_| invalid_utf8("输出包含无效的 UTF-8 字节。"))?;
            if let Some(ch) = text.chars().next() {
                scratch.clear();
                push_escaped_char(&mut scratch, ch);
                out.extend_from_slice(scratch.as_bytes());
            }
            index += width;
        }
        Ok((out, index))
    }
}

impl<W: Write> Write for AsciiWriter<W> {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        let mut data = std::mem::take(&mut self.pending);
        data.extend_from_slice(buf);
        let (out, consumed) = Self::convert_chunk(&data)?;
        if consumed < data.len() {
            self.pending.extend_from_slice(&data[consumed..]);
        }
        self.inner.write_all(&out)?;
        Ok(buf.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        self.inner.flush()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn escapes_chinese_and_supplementary_characters() {
        let source = r#"{"text":"中文“引号”😀","n":1}"#;
        let escaped = escape_text(source);
        assert!(escaped.is_ascii(), "{escaped}");
        assert!(escaped.contains(r"\u4e2d\u6587"));
        assert!(escaped.contains(r"\ud83d\ude00"));
        let round_trip: serde_json::Value = serde_json::from_str(&escaped).unwrap();
        let original: serde_json::Value = serde_json::from_str(source).unwrap();
        assert_eq!(round_trip, original);
    }

    #[test]
    fn streaming_writer_handles_utf8_split_across_writes() {
        let mut bytes = Vec::new();
        {
            let mut writer = AsciiWriter::new(&mut bytes);
            let raw = r#"{"k":"净书阁😀"}"#;
            for chunk in raw.as_bytes().chunks(2) {
                writer.write_all(chunk).unwrap();
            }
            writer.finish().unwrap();
        }
        assert!(bytes.is_ascii());
        let value: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(value["k"], "净书阁😀");
    }

    #[test]
    fn incomplete_trailing_utf8_is_rejected() {
        let mut writer = AsciiWriter::new(Vec::new());
        writer.write_all(&[0xe4, 0xb8]).unwrap();
        assert!(writer.finish().is_err());
    }
}
