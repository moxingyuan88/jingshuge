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
    Duokan,
    Readest,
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
            "duokan" => Ok(Self::Duokan),
            "readest" => Ok(Self::Readest),
            _ => Err("layout.reader_profile 仅支持 generic、wechat、duokan 或 readest。".into()),
        }
    }

    pub(super) fn recommendation(self) -> Option<Recommendation> {
        Some(match self {
            Self::Generic => return None,
            Self::Wechat => Recommendation {
                reader_layout: "indent-css",
                merge_lines: true,
                toc_page: false,
                css: "body{margin:0;padding:0}\np{margin:0;text-align:justify}",
            },
            Self::Duokan | Self::Readest => Recommendation {
                reader_layout: "no-indent",
                merge_lines: true,
                toc_page: false,
                css: "body{margin:0;padding:0}",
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
            ReaderProfile::parse("duokan").unwrap(),
            ReaderProfile::Duokan
        );
        assert_eq!(
            ReaderProfile::parse("readest").unwrap(),
            ReaderProfile::Readest
        );
        assert!(
            ReaderProfile::parse("kindle")
                .unwrap_err()
                .contains("reader_profile")
        );
    }

    #[test]
    fn wechat_resets_margins_before_the_custom_css() {
        let recommendation = ReaderProfile::Wechat.recommendation().unwrap();
        assert_eq!(recommendation.reader_layout, "indent-css");
        assert!(recommendation.merge_lines);
        assert!(!recommendation.toc_page);

        let css = compose_css(recommendation.css, "p{color:red}");
        assert!(css.starts_with("body{margin:0;padding:0}"));
        assert!(css.ends_with("p{color:red}"));
        assert!(ReaderProfile::Generic.recommendation().is_none());
        for profile in [ReaderProfile::Duokan, ReaderProfile::Readest] {
            let rec = profile.recommendation().unwrap();
            assert_eq!(rec.reader_layout, "no-indent");
            assert!(rec.merge_lines);
            assert!(!rec.toc_page);
            assert!(!rec.css.contains("text-indent"));
        }
    }
}
