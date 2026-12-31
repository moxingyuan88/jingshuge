//! Reader-specific typography presets for CLI export plans.
//!
//! Keep the CSS and recommendations in sync with the desktop and Android
//! package `packages/reader_profile`. Presets only remove presentation that
//! the reader app already controls (page margins, paragraph spacing and
//! first-line indent); they never force fonts or sizes.

/// A reader app whose layout recommendations an export plan can apply.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum ReaderProfile {
    Generic,
    Wechat,
    Zhangyue,
    QqReader,
    Duokan,
    Migu,
    Readest,
    Kobo,
}

pub(super) struct Recommendation {
    pub(super) reader_layout: &'static str,
    pub(super) merge_lines: bool,
    pub(super) toc_page: bool,
    pub(super) css: &'static str,
}

impl ReaderProfile {
    /// Empty means `generic`; unknown names are rejected instead of ignored.
    pub(super) fn parse(value: &str) -> Result<Self, String> {
        match value.trim().to_ascii_lowercase().as_str() {
            "" | "generic" => Ok(Self::Generic),
            "wechat" => Ok(Self::Wechat),
            "zhangyue" => Ok(Self::Zhangyue),
            "qqreader" => Ok(Self::QqReader),
            "duokan" => Ok(Self::Duokan),
            "migu" => Ok(Self::Migu),
            "readest" => Ok(Self::Readest),
            "kobo" => Ok(Self::Kobo),
            _ => Err(
                "layout.reader_profile 仅支持 generic、wechat、zhangyue、qqreader、duokan、migu、readest 或 kobo。"
                    .into(),
            ),
        }
    }

    pub(super) fn recommendation(self) -> Option<Recommendation> {
        Some(match self {
            Self::Generic => return None,
            // WeChat overrides inline text-indent with its own "首行缩进 / 首行顶格"
            // toggle, and zhangyue/duokan/migu/readest apply their own default indent;
            // leave first-line indent to the reader for all of them.
            Self::Wechat | Self::Zhangyue | Self::Duokan | Self::Migu | Self::Readest => {
                Recommendation {
                    reader_layout: "no-indent",
                    merge_lines: true,
                    toc_page: false,
                    css: "body{margin:0;padding:0}",
                }
            }
            // QQ Reader does not apply a first-line indent by default, so write
            // two full-width spaces in text where CSS sanitizers cannot strip it.
            Self::QqReader => Recommendation {
                reader_layout: "standard",
                merge_lines: true,
                toc_page: false,
                css: "body{margin:0;padding:0}",
            },
            // Kobo has no first-line-indent or paragraph-spacing slider, so the
            // export keeps full-width-space indentation (`standard`). The CSS
            // neutralises the desktop snapshot's body font-size/line-height so
            // Kobo's own size and spacing sliders stay effective.
            Self::Kobo => Recommendation {
                reader_layout: "standard",
                merge_lines: true,
                toc_page: false,
                css: "body{font-size:inherit;line-height:inherit;margin:0;padding:0}",
            },
        })
    }
}

/// Preset rules come first so the plan's own CSS can override them.
pub(super) fn compose_css(preset: &str, custom: &str) -> String {
    let custom = custom.trim();
    if preset.is_empty() {
        return custom.to_owned();
    }
    if custom.is_empty() {
        return preset.to_owned();
    }
    format!("{preset}\n{custom}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_known_profiles_and_rejects_unknown_names() {
        assert_eq!(ReaderProfile::parse("").unwrap(), ReaderProfile::Generic);
        assert_eq!(
            ReaderProfile::parse(" WeChat ").unwrap(),
            ReaderProfile::Wechat
        );
        assert_eq!(
            ReaderProfile::parse("zhangyue").unwrap(),
            ReaderProfile::Zhangyue
        );
        assert_eq!(
            ReaderProfile::parse(" QQReader ").unwrap(),
            ReaderProfile::QqReader
        );
        assert_eq!(
            ReaderProfile::parse("duokan").unwrap(),
            ReaderProfile::Duokan
        );
        assert_eq!(ReaderProfile::parse("migu").unwrap(), ReaderProfile::Migu);
        assert_eq!(
            ReaderProfile::parse("readest").unwrap(),
            ReaderProfile::Readest
        );
        assert_eq!(ReaderProfile::parse("kobo").unwrap(), ReaderProfile::Kobo);
        let error = ReaderProfile::parse("kindle").unwrap_err();
        assert!(error.contains("reader_profile"), "{error}");
        for id in [
            "wechat", "zhangyue", "qqreader", "duokan", "migu", "readest", "kobo",
        ] {
            assert!(error.contains(id), "{error}");
        }
    }

    #[test]
    fn wechat_resets_margins_before_the_custom_css() {
        let recommendation = ReaderProfile::Wechat.recommendation().unwrap();
        assert_eq!(recommendation.reader_layout, "no-indent");
        assert!(recommendation.merge_lines);
        assert!(!recommendation.toc_page);

        let css = compose_css(recommendation.css, "p{color:red}");
        assert!(css.starts_with("body{margin:0;padding:0}"));
        assert!(css.ends_with("p{color:red}"));
        assert!(ReaderProfile::Generic.recommendation().is_none());
        for profile in [
            ReaderProfile::Zhangyue,
            ReaderProfile::Duokan,
            ReaderProfile::Migu,
            ReaderProfile::Readest,
        ] {
            let rec = profile.recommendation().unwrap();
            assert_eq!(rec.reader_layout, "no-indent");
            assert!(rec.merge_lines);
            assert!(!rec.toc_page);
            assert_eq!(rec.css, "body{margin:0;padding:0}");
            assert!(!rec.css.contains("text-indent"));
        }
    }

    #[test]
    fn qqreader_writes_full_width_indent_and_leaves_spacing_to_reader() {
        let rec = ReaderProfile::QqReader.recommendation().unwrap();
        assert_eq!(rec.reader_layout, "standard");
        assert!(rec.merge_lines);
        assert!(!rec.toc_page);
        assert_eq!(rec.css, "body{margin:0;padding:0}");
        assert!(!rec.css.contains("text-indent"));
    }

    #[test]
    fn kobo_keeps_standard_indent_and_neutralises_desktop_metrics() {
        let recommendation = ReaderProfile::Kobo.recommendation().unwrap();
        assert_eq!(recommendation.reader_layout, "standard");
        assert!(recommendation.merge_lines);
        assert!(!recommendation.toc_page);
        assert_eq!(
            recommendation.css,
            "body{font-size:inherit;line-height:inherit;margin:0;padding:0}"
        );
        assert!(!recommendation.css.contains("text-indent"));
        assert!(!recommendation.css.contains("!important"));

        let css = compose_css(recommendation.css, "p{margin:0}");
        assert!(css.starts_with("body{font-size:inherit;"));
        assert!(css.ends_with("p{margin:0}"));
    }
}
