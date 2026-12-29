//! Read-only TXT decoding and line-local chapter-candidate diagnostics.
//!
//! This diagnostic does not segment a book, remove text, or export a book.
//! Its bounded preview contains heading candidates only. The original lines
//! and non-candidate body text are never included in the result.

use std::fmt;
use std::fs::File;
use std::io::{self, Read};
use std::path::Path;

use encoding_rs::{GBK, UTF_16BE, UTF_16LE};
use serde::{Deserialize, Serialize};

use crate::chapter_candidate::{self, CandidateKind, RecognitionMode, RuleId};

/// Version of the serialized TXT diagnostic result.
pub const TXT_INSPECTION_SCHEMA_VERSION: u32 = 1;

/// Temporary input limit used to protect resources during this diagnostic stage.
/// This is not a permanent product limit for the future conversion engine.
pub const MAX_TXT_DIAGNOSTIC_BYTES: u64 = 256 * 1024 * 1024;

/// The default number of heading candidates returned to the caller.
pub const DEFAULT_MAX_PREVIEW: usize = 200;

/// The largest total heading preview accepted by this diagnostic.
pub const MAX_PREVIEW: usize = 2000;

/// The encoding that successfully decoded the input without replacement.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum TxtEncoding {
    Utf8,
    Utf8Bom,
    Utf16LeBom,
    Utf16BeBom,
    /// The GB18030-compatible decoder exposed by `encoding_rs::GBK`.
    Gb18030,
}

/// Makes the diagnostic's deliberately limited scope machine-readable.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum InspectionStage {
    /// Line shapes have been recognized without accepting chapter boundaries.
    LineCandidatesOnly,
}

/// Whether a line is recognized in strict mode or only in loose mode.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum PreviewMode {
    Strict,
    LooseOnly,
}

/// Serializable interpretation of a heading candidate.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum TxtCandidateKind {
    BareNumber,
    Numbered,
    Special,
    Ancient,
}

impl From<CandidateKind> for TxtCandidateKind {
    fn from(value: CandidateKind) -> Self {
        match value {
            CandidateKind::BareNumber => Self::BareNumber,
            CandidateKind::Numbered => Self::Numbered,
            CandidateKind::Special => Self::Special,
            CandidateKind::Ancient => Self::Ancient,
        }
    }
}

/// Serializable identifiers of the candidate rules available to this diagnostic.
/// The exhaustive conversion keeps this list synchronized with the recognizer.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum TxtCandidateRule {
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

impl From<RuleId> for TxtCandidateRule {
    fn from(value: RuleId) -> Self {
        match value {
            RuleId::BareArabic => Self::BareArabic,
            RuleId::ChineseChapterUnit => Self::ChineseChapterUnit,
            RuleId::AncientClassicalInline => Self::AncientClassicalInline,
            RuleId::RareChapterUnit => Self::RareChapterUnit,
            RuleId::EpisodeUnitLoose => Self::EpisodeUnitLoose,
            RuleId::EnglishChapter => Self::EnglishChapter,
            RuleId::SpecialTitle => Self::SpecialTitle,
            RuleId::FinalSpecialTitle => Self::FinalSpecialTitle,
            RuleId::BracketedChapter => Self::BracketedChapter,
            RuleId::BracketedNumber => Self::BracketedNumber,
            RuleId::SquareBracketNumber => Self::SquareBracketNumber,
            RuleId::SpecialNumberSuffix => Self::SpecialNumberSuffix,
            RuleId::LooseUnitFirst => Self::LooseUnitFirst,
            RuleId::LooseChineseSeparator => Self::LooseChineseSeparator,
            RuleId::LooseFinancialNumber => Self::LooseFinancialNumber,
            RuleId::LooseChineseSpace => Self::LooseChineseSpace,
            RuleId::LooseBareChineseNumber => Self::LooseBareChineseNumber,
            RuleId::LooseDayUnit => Self::LooseDayUnit,
            RuleId::LooseInterpunctPart => Self::LooseInterpunctPart,
            RuleId::LooseEnglishPart => Self::LooseEnglishPart,
        }
    }
}

/// A title-only preview. No raw line or chapter body is retained.
#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct CandidatePreview {
    /// Original, one-based logical line number in the decoded file.
    pub line_number: u64,
    pub number: Option<u32>,
    pub title: String,
    pub rule: TxtCandidateRule,
    pub kind: TxtCandidateKind,
    pub mode: PreviewMode,
}

/// Aggregate diagnostics and a bounded, file-ordered heading preview.
#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct TxtInspection {
    pub schema_version: u32,
    pub stage: InspectionStage,
    pub encoding: TxtEncoding,
    /// Original byte count, including any byte-order mark.
    pub input_bytes: u64,
    /// Unicode scalar count after removal of the leading BOM, including newlines.
    pub decoded_characters: u64,
    /// Decoded NUL characters are counted and preserved for this diagnostic.
    /// Callers should warn the reader so encoding or control data can be reviewed.
    pub nul_character_count: u64,
    /// LF, CRLF, and CR are line endings. A trailing ending adds no extra line.
    /// An empty file has zero lines.
    pub total_lines: u64,
    pub strict_candidate_count: u64,
    /// All lines recognized in loose mode, including strict-mode candidates.
    pub loose_candidate_count: u64,
    pub loose_only_candidate_count: u64,
    /// The applied total preview limit after clamping to `MAX_PREVIEW`.
    pub preview_limit: usize,
    /// Counts continue across the whole input after this preview is full.
    pub preview_truncated: bool,
    pub preview: Vec<CandidatePreview>,
}

/// The filesystem operation that failed, without returning OS message contents.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ReadOperation {
    Open,
    Metadata,
    Read,
}

/// Stable categories for filesystem failures.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum IoFailureKind {
    NotFound,
    PermissionDenied,
    InvalidInput,
    Interrupted,
    UnexpectedEof,
    OutOfMemory,
    Other,
}

impl From<io::ErrorKind> for IoFailureKind {
    fn from(value: io::ErrorKind) -> Self {
        match value {
            io::ErrorKind::NotFound => Self::NotFound,
            io::ErrorKind::PermissionDenied => Self::PermissionDenied,
            io::ErrorKind::InvalidInput => Self::InvalidInput,
            io::ErrorKind::Interrupted => Self::Interrupted,
            io::ErrorKind::UnexpectedEof => Self::UnexpectedEof,
            io::ErrorKind::OutOfMemory => Self::OutOfMemory,
            _ => Self::Other,
        }
    }
}

/// Structured errors contain no input text and never cause a write to the file.
#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(tag = "code", rename_all = "snake_case")]
pub enum TxtInspectionError {
    UnsupportedExtension,
    NotARegularFile,
    /// Only whole-book parsing builds a line index.
    TooManyLines {
        limit_lines: usize,
    },
    /// The temporary diagnostic cap protects resources in this implementation.
    FileTooLarge {
        limit_bytes: u64,
        /// Size observed from metadata or from the bounded read.
        observed_bytes: u64,
    },
    ReadFailed {
        operation: ReadOperation,
        kind: IoFailureKind,
    },
    DecodeFailed {
        encoding: TxtEncoding,
    },
}

impl fmt::Display for TxtInspectionError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::UnsupportedExtension => {
                formatter.write_str("TXT diagnostics require a .txt file")
            }
            Self::NotARegularFile => formatter.write_str("TXT diagnostics require a regular file"),
            Self::TooManyLines { limit_lines } => write!(
                formatter,
                "TXT structure exceeds the {limit_lines}-line index limit"
            ),
            Self::FileTooLarge {
                limit_bytes,
                observed_bytes,
            } => write!(
                formatter,
                "TXT input exceeds the temporary diagnostic limit used to protect resources ({observed_bytes} bytes observed, {limit_bytes} bytes allowed)"
            ),
            Self::ReadFailed { operation, kind } => {
                write!(
                    formatter,
                    "TXT input could not be read ({operation:?}, {kind:?})"
                )
            }
            Self::DecodeFailed { encoding } => write!(
                formatter,
                "TXT input could not be decoded without replacement ({encoding:?})"
            ),
        }
    }
}

impl std::error::Error for TxtInspectionError {}

/// Reads a TXT file without modifying it and diagnoses heading candidates.
///
/// BOM-marked files use their declared encoding without a fallback. Other files
/// are tried as strict UTF-8 followed by strict GB18030 through the GBK decoder.
/// A syntactically valid encoding does not establish that text is semantically
/// free of mojibake. No replacement characters are inserted by the decoder.
/// Decoded NUL characters remain in the input and character totals, with their
/// count returned as a warning. This read-only diagnostic performs no cleanup.
///
/// `None` selects 200 preview items, larger requests are clamped to 2000, and
/// `Some(0)` returns counts only. The cap applies to the combined strict and
/// loose-only preview. Both recognizer modes run on every logical line.
///
/// # Errors
///
/// Returns a structured error for a non-TXT path, a non-regular file, a file
/// exceeding the temporary 256 MiB diagnostic limit, an I/O failure, invalid
/// encoded bytes. No partial report is returned.
pub fn inspect_txt(
    path: &Path,
    max_preview: Option<usize>,
) -> Result<TxtInspection, TxtInspectionError> {
    with_decoded(path, |text, encoding, bytes| {
        inspect_decoded(text, encoding, bytes, max_preview)
    })
}

/// Keep file validation, the bounded read and strict decoding identical for both paths.
pub(crate) fn with_decoded<T>(
    path: &Path,
    consume: impl FnOnce(&str, TxtEncoding, u64) -> T,
) -> Result<T, TxtInspectionError> {
    if !path
        .extension()
        .and_then(|extension| extension.to_str())
        .is_some_and(|extension| extension.eq_ignore_ascii_case("txt"))
    {
        return Err(TxtInspectionError::UnsupportedExtension);
    }

    let file = File::open(path).map_err(|error| io_failure(ReadOperation::Open, &error))?;
    let metadata = file
        .metadata()
        .map_err(|error| io_failure(ReadOperation::Metadata, &error))?;
    if !metadata.is_file() {
        return Err(TxtInspectionError::NotARegularFile);
    }
    if metadata.len() > MAX_TXT_DIAGNOSTIC_BYTES {
        return Err(TxtInspectionError::FileTooLarge {
            limit_bytes: MAX_TXT_DIAGNOSTIC_BYTES,
            observed_bytes: metadata.len(),
        });
    }
    let bytes = read_bounded(file, MAX_TXT_DIAGNOSTIC_BYTES)?;
    let input_bytes = u64::try_from(bytes.len()).map_err(|_| TxtInspectionError::FileTooLarge {
        limit_bytes: MAX_TXT_DIAGNOSTIC_BYTES,
        observed_bytes: u64::MAX,
    })?;
    let (text, encoding) = decode_strict(&bytes)?;
    Ok(consume(&text, encoding, input_bytes))
}

fn io_failure(operation: ReadOperation, error: &io::Error) -> TxtInspectionError {
    TxtInspectionError::ReadFailed {
        operation,
        kind: error.kind().into(),
    }
}

fn read_bounded(reader: impl Read, limit: u64) -> Result<Vec<u8>, TxtInspectionError> {
    // One extra byte detects growth after metadata without reading an unbounded file.
    let mut bytes = Vec::new();
    reader
        .take(limit + 1)
        .read_to_end(&mut bytes)
        .map_err(|error| io_failure(ReadOperation::Read, &error))?;
    let observed_bytes = u64::try_from(bytes.len()).unwrap_or(u64::MAX);
    if observed_bytes > limit {
        return Err(TxtInspectionError::FileTooLarge {
            limit_bytes: limit,
            observed_bytes,
        });
    }
    Ok(bytes)
}

fn decode_strict(
    bytes: &[u8],
) -> Result<(std::borrow::Cow<'_, str>, TxtEncoding), TxtInspectionError> {
    if let Some(payload) = bytes.strip_prefix(&[0xef, 0xbb, 0xbf]) {
        return std::str::from_utf8(payload)
            .map(|text| (std::borrow::Cow::Borrowed(text), TxtEncoding::Utf8Bom))
            .map_err(|_| TxtInspectionError::DecodeFailed {
                encoding: TxtEncoding::Utf8Bom,
            });
    }
    for (bom, decoder, encoding) in [
        (&[0xff, 0xfe][..], UTF_16LE, TxtEncoding::Utf16LeBom),
        (&[0xfe, 0xff][..], UTF_16BE, TxtEncoding::Utf16BeBom),
    ] {
        if let Some(payload) = bytes.strip_prefix(bom) {
            return decoder
                .decode_without_bom_handling_and_without_replacement(payload)
                .map(|text| (text, encoding))
                .ok_or(TxtInspectionError::DecodeFailed { encoding });
        }
    }
    if let Ok(text) = std::str::from_utf8(bytes) {
        return Ok((std::borrow::Cow::Borrowed(text), TxtEncoding::Utf8));
    }
    GBK.decode_without_bom_handling_and_without_replacement(bytes)
        .map(|text| (text, TxtEncoding::Gb18030))
        .ok_or(TxtInspectionError::DecodeFailed {
            encoding: TxtEncoding::Gb18030,
        })
}

pub(crate) fn inspect_decoded(
    text: &str,
    encoding: TxtEncoding,
    input_bytes: u64,
    max_preview: Option<usize>,
) -> TxtInspection {
    let preview_limit = max_preview.unwrap_or(DEFAULT_MAX_PREVIEW).min(MAX_PREVIEW);
    let mut report = TxtInspection {
        schema_version: TXT_INSPECTION_SCHEMA_VERSION,
        stage: InspectionStage::LineCandidatesOnly,
        encoding,
        input_bytes,
        decoded_characters: u64::try_from(text.chars().count()).unwrap_or(u64::MAX),
        nul_character_count: u64::try_from(crate::ebook::nul_character_count(text))
            .unwrap_or(u64::MAX),
        total_lines: 0,
        strict_candidate_count: 0,
        loose_candidate_count: 0,
        loose_only_candidate_count: 0,
        preview_limit,
        preview_truncated: false,
        preview: Vec::with_capacity(preview_limit),
    };
    for line in logical_lines(text) {
        report.total_lines += 1;
        let strict = chapter_candidate::recognize(line, RecognitionMode::Strict);
        let loose = chapter_candidate::recognize(line, RecognitionMode::Loose);
        report.strict_candidate_count += u64::from(strict.is_some());
        report.loose_candidate_count += u64::from(loose.is_some());
        let (candidate, mode) = if let Some(candidate) = strict {
            (candidate, PreviewMode::Strict)
        } else if let Some(candidate) = loose {
            report.loose_only_candidate_count += 1;
            (candidate, PreviewMode::LooseOnly)
        } else {
            continue;
        };
        if report.preview.len() < preview_limit {
            report.preview.push(CandidatePreview {
                line_number: report.total_lines,
                number: candidate.number,
                title: candidate.title,
                rule: candidate.rule.into(),
                kind: candidate.kind.into(),
                mode,
            });
        } else {
            report.preview_truncated = true;
        }
    }
    report
}

pub(crate) fn logical_lines(mut text: &str) -> impl Iterator<Item = &str> {
    std::iter::from_fn(move || {
        if text.is_empty() {
            return None;
        }
        let end = text.find(['\r', '\n']).unwrap_or(text.len());
        let line = &text[..end];
        let ending_bytes = if text[end..].starts_with("\r\n") {
            2
        } else {
            usize::from(end < text.len())
        };
        text = &text[end + ending_bytes..];
        Some(line)
    })
}

#[cfg(test)]
mod tests {
    use std::fmt::Write as _;
    use std::fs;
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicU64, Ordering};

    use super::*;

    static NEXT_TEMP_ID: AtomicU64 = AtomicU64::new(0);

    struct Fixture {
        directory: PathBuf,
        path: PathBuf,
    }

    impl Fixture {
        fn new(bytes: &[u8], extension: &str) -> Self {
            let directory = std::env::temp_dir().join(format!(
                "jingshuge-txt-inspection-{}-{}",
                std::process::id(),
                NEXT_TEMP_ID.fetch_add(1, Ordering::Relaxed)
            ));
            fs::create_dir(&directory).expect("create isolated synthetic fixture directory");
            let path = directory.join(format!("synthetic.{extension}"));
            fs::write(&path, bytes).expect("write synthetic fixture");
            Self { directory, path }
        }

        fn path(&self) -> &Path {
            &self.path
        }
    }

    impl Drop for Fixture {
        fn drop(&mut self) {
            // Only these exact, test-created paths are removed. No recursion.
            let _ = fs::remove_file(&self.path);
            let _ = fs::remove_dir(&self.path);
            let _ = fs::remove_dir(&self.directory);
        }
    }

    fn utf16_bytes(text: &str, little_endian: bool) -> Vec<u8> {
        let mut bytes = if little_endian {
            vec![0xff, 0xfe]
        } else {
            vec![0xfe, 0xff]
        };
        for unit in text.encode_utf16() {
            bytes.extend(if little_endian {
                unit.to_le_bytes()
            } else {
                unit.to_be_bytes()
            });
        }
        bytes
    }

    #[test]
    fn decodes_all_supported_encodings_without_replacement() {
        let text = "第1章 测试标题\n合成正文😀";
        let mut utf8_bom = vec![0xef, 0xbb, 0xbf];
        utf8_bom.extend(text.as_bytes());
        for (bytes, encoding) in [
            (text.as_bytes().to_vec(), TxtEncoding::Utf8),
            (utf8_bom, TxtEncoding::Utf8Bom),
            (utf16_bytes(text, true), TxtEncoding::Utf16LeBom),
            (utf16_bytes(text, false), TxtEncoding::Utf16BeBom),
        ] {
            let fixture = Fixture::new(&bytes, "TXT");
            let result = inspect_txt(fixture.path(), None).expect("valid synthetic text");
            assert_eq!(result.encoding, encoding);
            assert_eq!(result.input_bytes, u64::try_from(bytes.len()).unwrap());
            assert_eq!(result.decoded_characters, 14);
            assert_eq!(result.strict_candidate_count, 1);
            assert_eq!(
                fs::read(fixture.path()).unwrap(),
                bytes,
                "input stays intact"
            );
        }
        let (bytes, _, had_errors) = GBK.encode("第1章 测试标题\n合成正文");
        assert!(!had_errors);
        let fixture = Fixture::new(&bytes, "txt");
        let result = inspect_txt(fixture.path(), None).expect("valid GB18030 text");
        assert_eq!(result.encoding, TxtEncoding::Gb18030);
        assert_eq!(result.preview[0].title, "测试标题");
        // This four-byte GB18030 sequence encodes U+10000. The requested GBK
        // decoder accepts it, even though a GBK encoder cannot produce it.
        let fixture = Fixture::new(&[0x90, 0x30, 0x81, 0x30], "txt");
        let result = inspect_txt(fixture.path(), None).expect("valid four-byte GB18030");
        assert_eq!(result.encoding, TxtEncoding::Gb18030);
        assert_eq!(result.decoded_characters, 1);
    }

    #[test]
    fn counts_mixed_line_endings_and_preserves_one_based_positions() {
        let fixture = Fixture::new(
            "合成正文\r\n第1章 测试开篇\r\n\r\n一、测试续篇\rChapter 2 Ending\n".as_bytes(),
            "txt",
        );
        let result = inspect_txt(fixture.path(), None).unwrap();
        assert_eq!(result.total_lines, 5);
        assert_eq!(result.strict_candidate_count, 2);
        assert_eq!(result.loose_candidate_count, 3);
        assert_eq!(result.loose_only_candidate_count, 1);
        assert_eq!(
            result
                .preview
                .iter()
                .map(|item| item.line_number)
                .collect::<Vec<_>>(),
            [2, 4, 5]
        );
        assert_eq!(result.preview[0].mode, PreviewMode::Strict);
        assert_eq!(result.preview[0].number, Some(1));
        assert_eq!(result.preview[0].kind, TxtCandidateKind::Numbered);
        assert_eq!(result.preview[0].rule, TxtCandidateRule::ChineseChapterUnit);
        assert_eq!(result.preview[1].mode, PreviewMode::LooseOnly);
        assert_eq!(
            result.preview[1].rule,
            TxtCandidateRule::LooseChineseSeparator
        );
        assert!(!result.preview_truncated);
    }

    #[test]
    fn limits_combined_preview_but_keeps_full_counts() {
        let mut text = String::new();
        for number in 1..=2003 {
            writeln!(text, "第{number}章 合成标题").unwrap();
        }
        let fixture = Fixture::new(text.as_bytes(), "txt");
        for (requested, expected) in [(None, 200), (Some(usize::MAX), 2000), (Some(0), 0)] {
            let result = inspect_txt(fixture.path(), requested).unwrap();
            assert_eq!(result.strict_candidate_count, 2003);
            assert_eq!(result.loose_candidate_count, 2003);
            assert_eq!(result.preview_limit, expected);
            assert_eq!(result.preview.len(), expected);
            assert!(result.preview_truncated);
        }
        let fixture = Fixture::new("一、合成篇名\n第1章 合成章名\n".as_bytes(), "txt");
        let result = inspect_txt(fixture.path(), Some(1)).unwrap();
        assert_eq!(result.strict_candidate_count, 1);
        assert_eq!(result.loose_only_candidate_count, 1);
        assert_eq!(result.preview.len(), 1);
        assert_eq!(result.preview[0].mode, PreviewMode::LooseOnly);
        assert!(result.preview_truncated);
    }

    #[test]
    fn empty_and_bom_only_files_have_no_lines_or_candidates() {
        for bytes in [
            vec![],
            vec![0xef, 0xbb, 0xbf],
            vec![0xff, 0xfe],
            vec![0xfe, 0xff],
        ] {
            let fixture = Fixture::new(&bytes, "txt");
            let result = inspect_txt(fixture.path(), None).unwrap();
            assert_eq!(result.total_lines, 0);
            assert_eq!(result.decoded_characters, 0);
            assert_eq!(result.strict_candidate_count, 0);
            assert_eq!(result.loose_candidate_count, 0);
            assert_eq!(result.preview.len(), 0);
            assert!(!result.preview_truncated);
        }
        assert_eq!(logical_lines("\n").collect::<Vec<_>>(), [""]);
        assert_eq!(logical_lines("\r\n\r").collect::<Vec<_>>(), ["", ""]);
        assert_eq!(logical_lines("最后一行").collect::<Vec<_>>(), ["最后一行"]);
    }

    #[test]
    fn rejects_invalid_bytes_and_never_falls_back_after_a_bom() {
        for (bytes, encoding) in [
            (vec![0xff], TxtEncoding::Gb18030),
            (vec![0xef, 0xbb, 0xbf, 0xff], TxtEncoding::Utf8Bom),
            (vec![0xff, 0xfe, 0x41], TxtEncoding::Utf16LeBom),
            (vec![0xfe, 0xff, 0xd8, 0x00], TxtEncoding::Utf16BeBom),
        ] {
            let fixture = Fixture::new(&bytes, "txt");
            assert_eq!(
                inspect_txt(fixture.path(), None),
                Err(TxtInspectionError::DecodeFailed { encoding })
            );
        }
    }

    #[test]
    fn counts_and_preserves_decoded_nul_without_blocking_read_only_diagnostics() {
        let contents = "第一章 合成标题\n合成\0\0正文\n";
        let fixture = Fixture::new(contents.as_bytes(), "txt");
        let result = inspect_txt(fixture.path(), None).unwrap();
        assert_eq!(result.nul_character_count, 2);
        assert_eq!(result.decoded_characters, contents.chars().count() as u64);
        assert_eq!(result.total_lines, 2);
        assert_eq!(result.strict_candidate_count, 1);
        assert_eq!(fs::read(fixture.path()).unwrap(), contents.as_bytes());
        assert!(!serde_json::to_string(&result).unwrap().contains("正文"));
    }

    #[test]
    fn rejects_non_txt_missing_files_and_non_regular_inputs() {
        let fixture = Fixture::new(b"synthetic", "epub");
        assert_eq!(
            inspect_txt(fixture.path(), None),
            Err(TxtInspectionError::UnsupportedExtension)
        );
        let fixture = Fixture::new(b"synthetic", "txt");
        fs::remove_file(fixture.path()).unwrap();
        assert_eq!(
            inspect_txt(fixture.path(), None),
            Err(TxtInspectionError::ReadFailed {
                operation: ReadOperation::Open,
                kind: IoFailureKind::NotFound
            })
        );
        fs::create_dir(fixture.path()).unwrap();
        // Windows may refuse to open a directory before metadata can be read.
        assert!(matches!(
            inspect_txt(fixture.path(), None),
            Err(TxtInspectionError::NotARegularFile
                | TxtInspectionError::ReadFailed {
                    operation: ReadOperation::Open,
                    ..
                })
        ));
    }

    #[test]
    fn rejects_oversized_files_before_reading_and_bounds_growth() {
        let fixture = Fixture::new(b"", "txt");
        File::options()
            .write(true)
            .open(fixture.path())
            .unwrap()
            .set_len(MAX_TXT_DIAGNOSTIC_BYTES + 1)
            .unwrap();
        assert_eq!(
            inspect_txt(fixture.path(), None),
            Err(TxtInspectionError::FileTooLarge {
                limit_bytes: MAX_TXT_DIAGNOSTIC_BYTES,
                observed_bytes: MAX_TXT_DIAGNOSTIC_BYTES + 1
            })
        );
        assert_eq!(
            read_bounded(&b"12345"[..], 3),
            Err(TxtInspectionError::FileTooLarge {
                limit_bytes: 3,
                observed_bytes: 4
            })
        );
        assert_eq!(read_bounded(&b"123"[..], 3).unwrap(), b"123");
    }

    #[test]
    fn reports_read_failures_without_exposing_reader_messages() {
        struct BrokenReader;
        impl Read for BrokenReader {
            fn read(&mut self, _: &mut [u8]) -> io::Result<usize> {
                Err(io::Error::other("synthetic internal reader message"))
            }
        }
        let error = read_bounded(BrokenReader, 10).unwrap_err();
        assert_eq!(
            error,
            TxtInspectionError::ReadFailed {
                operation: ReadOperation::Read,
                kind: IoFailureKind::Other
            }
        );
        let json = serde_json::to_string(&error).unwrap();
        assert!(!json.contains("synthetic internal reader message"));
        assert!(json.contains("read_failed"));
    }

    #[test]
    fn serializes_only_statistics_and_heading_previews_without_body_or_raw() {
        let body = "此段为唯一的合成正文哨兵，用于确认诊断结果不包含正文或原始行。";
        let text = format!("第1章 合成篇名\n{body}\n");
        let fixture = Fixture::new(text.as_bytes(), "txt");
        let result = inspect_txt(fixture.path(), None).unwrap();
        let json = serde_json::to_string(&result).unwrap();
        assert!(!json.contains(body));
        assert!(!json.contains("raw"));
        assert!(!json.contains("第1章"));
        assert!(json.contains("合成篇名"));
        assert!(json.contains("line_candidates_only"));
        assert_eq!(
            serde_json::from_str::<TxtInspection>(&json).unwrap(),
            result
        );
        let counts_only = inspect_txt(fixture.path(), Some(0)).unwrap();
        assert!(
            !serde_json::to_string(&counts_only)
                .unwrap()
                .contains("合成篇名")
        );
        assert_eq!(fs::read(fixture.path()).unwrap(), text.as_bytes());
    }
}
