//! Stable categories for review clients. Display reasons remain readable prose.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Category {
    Advertising,
    Website,
    Separator,
    Repeated,
    ChapterEnd,
    Anomaly,
    Custom,
    Other,
}
impl Category {
    pub(crate) fn for_reason(reason: &str) -> Self {
        match reason {
            "独立分隔线" => Self::Separator,
            "推广语与网址"
            | "阅读应用推广"
            | "社群或推广账号"
            | "拆字水印"
            | "秒记住水印"
            | "方括号水印块"
            | "多条水印拼行"
            | "多条话术拼行"
            | "话术 + 水印特征"
            | "免费阅读广告标题"
            | "广告标题"
            | "网页推广残片"
            | "浏览器推广提示"
            | "段尾推广与分页残片"
            | "段尾推广水印"
            | "自定义广告词" => Self::Advertising,
            "整行网址" | "站名与网址" | "独立站点提示" | "站点记忆提示" | "行首站名"
            | "独立阅读站名" | "段尾站点网址" => Self::Website,
            "同书重复水印" => Self::Repeated,
            "翻页提示"
            | "整理上传声明"
            | "整行话术"
            | "整行弱话术"
            | "更新时间与字数记录"
            | "分页残片"
            | "段内分页残片" => Self::ChapterEnd,
            "乱码与异常字符" | "疑似符号乱码段" => Self::Anomaly,
            "自定义规则" => Self::Custom,
            _ => Self::Other,
        }
    }
    pub(crate) fn code(self) -> &'static str {
        match self {
            Self::Advertising => "advertising",
            Self::Website => "website",
            Self::Separator => "separator",
            Self::Repeated => "repeated_watermark",
            Self::ChapterEnd => "chapter_end",
            Self::Anomaly => "anomaly",
            Self::Custom => "custom",
            Self::Other => "other",
        }
    }
    pub(crate) fn label(self) -> &'static str {
        match self {
            Self::Advertising => "广告推广",
            Self::Website => "网址与站点",
            Self::Separator => "分隔线",
            Self::Repeated => "重复水印",
            Self::ChapterEnd => "章尾与网页提示",
            Self::Anomaly => "乱码与异常字符",
            Self::Custom => "自定义规则",
            Self::Other => "其他规则（逐条查看原因）",
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn all_builtin_reasons_have_stable_categories() {
        let sources = [
            include_str!("rules.rs"),
            include_str!("inline.rs"),
            include_str!("tail.rs"),
            include_str!("custom.rs"),
        ];
        let pattern = regex::Regex::new(r#"(?:Some\(|=> |REASON: &str = )"([^"\n]+)""#).unwrap();
        for source in sources {
            for found in pattern.captures_iter(source) {
                let reason = &found[1];
                assert_ne!(Category::for_reason(reason), Category::Other, "{reason}");
            }
        }
        assert_eq!(Category::for_reason("推广语与网址"), Category::Advertising);
        assert_eq!(Category::for_reason("未来的未知规则"), Category::Other);
    }
}
