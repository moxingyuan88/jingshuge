use super::{
    Suggestion, apply, encode_custom_ad_word, encode_custom_allow_line, encode_custom_rule,
    encode_exclusion_rule, exclusions, suggest, validate_custom,
};
use crate::structure::parse_book;
use std::collections::HashSet;

#[test]
fn mixed_endings_and_declined_suggestions_stay_byte_exact() {
    let text = "第一章 风起\r\n  第一段\r---\n\t---\r\n\0末尾";
    let plan = suggest(text, &parse_book(text), &[]);
    assert_eq!(plan.iter().map(|s| s.line).collect::<Vec<_>>(), [3, 4]);
    assert_eq!(apply(text, &plan, &HashSet::new()), text);
    assert_eq!(
        apply(text, &plan, &HashSet::from([3, 99])),
        "第一章 风起\r\n  第一段\r\t---\r\n\0末尾"
    );
}

#[test]
fn malformed_edits_do_not_move_or_inject_lines() {
    let edit = |line, replacement: &str| Suggestion {
        line,
        reason: "测试".into(),
        replacement: replacement.into(),
    };
    let plan = [
        edit(2, ""),
        edit(1, "甲\n乙"),
        edit(2, "新内容"),
        edit(3, "最终行"),
    ];
    assert_eq!(
        apply("首行\r\n中间\r结尾", &plan, &HashSet::from([1, 2, 3])),
        "首行\r\n中间\r最终行"
    );
}

#[test]
fn manual_edits_can_replace_a_line_with_multiple_lines_and_keep_endings() {
    let plan = [Suggestion {
        line: 2,
        reason: "手动".into(),
        replacement: "新甲\n新乙".into(),
    }];
    assert_eq!(
        super::apply_edits("首行\r\n旧行\r末行", &plan, &HashSet::from([2]), true),
        "首行\r\n新甲\n新乙\r末行"
    );
}

fn plans(text: &str) -> Vec<Suggestion> {
    suggest(text, &parse_book(text), &[])
}

#[test]
fn recognizes_standalone_sites_suffixes_and_urls_without_searching_prose() {
    use super::{lexicon, rules};
    let names: HashSet<_> = lexicon::SITES.iter().copied().collect();
    assert_eq!(names.len(), lexicon::SITES.len());
    assert!(names.len() >= 100);
    for site in names {
        assert!(rules::whole(site).is_some(), "{site}");
        assert!(rules::whole(&format!("这句话提到了{site}。")).is_none());
    }
    for sample in [
        "笔趣阁小说网",
        "顶点小说手机版",
        "@精华书阁",
        "※奇书网",
        "【笔趣阁】",
        "笔趣阁 www.example.co",
        "顶点小说网：m.example.net",
        "新笔趣阁 https://www.example.so/0_7/",
        "a.b.example.co",
        "example.club",
        "https://example.com/book?a=1&b=2",
        "掌阅小说网",
        "得书 www.example.com",
        "请记住本书首发域名：www.example.com",
        "更多精彩小说尽在www.example.top",
        "更多精校小说尽在知轩藏书下载：http://www.example.com/",
        "一秒记住【顶点小说】 www.example.net",
        "本站域名：www.example.com",
    ] {
        assert!(rules::whole(sample).is_some(), "{sample}");
    }
}

#[test]
fn identifies_structured_prompts_navigation_social_and_metadata() {
    use super::rules;
    for text in [
        "更新时间2013-8-16 10:53:21  字数：908",
        "第二章 春雨免费阅读：。",
        "（本章未完，请翻页）",
        "本章未完，点击下一页继续阅读",
        "加入书签，方便阅读",
        "一秒记住【顶点小说】",
        "手机版阅读网址",
        "最新网址：",
        "下载爱阅",
        "请退出转码页面，请下载爱阅app 阅读最新章节。",
        "换源 app",
        "换源app",
        "换源app, 同时查看本书在多个站点的最新章节。】",
        "网页版章节内容慢，请下载爱阅app阅读最新内容",
        "看《合成样例》最快更新请浏览器输入-M..COM-到进行查看。",
        "本作品由整理上传~~",
        "本书由网友上传",
        "内容版权归原作者所有",
        "一 秒 记 住",
        "最.新.小.说",
        "章节错误，点此举报",
        "返回目录",
        "加入书签|加入书架|推荐本书",
        "QQ：123456789",
        "公众号：测试样例",
        "书友群：1234567",
    ] {
        assert!(rules::whole(text).is_some(), "{text}");
    }
}

#[test]
fn preserves_endings_mentions_dialogue_and_author_notes() {
    let keep = [
        "本章完",
        "（本章完）",
        "(本章完).",
        "本章已完",
        "（本章未完）",
        "本章未完",
        "【全书完】",
        "（全书完）",
        "全书完",
        "全书终",
        "（大结局）",
        "（未完待续）",
        "未完待续",
        "顶点，一步就登顶。",
        "他说：最 新 小 说 都 是 骗 人 的",
        "网站即将关闭",
        "网站即将关闭，",
        "他打开电脑，输入 www.example.com 看了看。",
        "笔趣阁的网址是www.example.com",
        "请收藏这幅画。",
        "笔趣阁少年",
        "“一秒记住。”他说。",
        "《笔趣阁》",
        "「顶点小说」",
        "我在看书。",
        "他看了手机版阅读。",
        "注意：请勿把中奖票根分享至书友群。",
        "他说请退出转码页面之后还要等一会儿。",
        "书友群里很热闹",
        "本书由他整理",
        "本书由他一个人写成",
        "最新章节是这个网站即将关闭以后写完的",
        "“你下载爱阅app了吗？”他问。",
        "本章未完待续的剧情让他很难受。",
        "更新时间在明天",
        "他关注公众号：测试样例",
        "书友群：1234567，大家来聊天吧。",
        "3秒记住这个公式",
        "昨天的最新网址：www.example.com是错的",
        "作者的话",
        "求月票",
        "感谢打赏",
        "PS：今天暂时请假",
        "我的书架",
        "第一卷 第3章 风起",
        "请记住本书首发域名这事很重要",
        "请记住本站这个说法好奇怪",
        "本站域名是www.example.com，别忘了。",
        "更多精彩小说尽在www.example.com，他记下了。",
        "http://example.com/后面还有正文",
        "他转身就走。（本章完）",
        "他转身就走。（本章已完）",
        "（本章未完）他转身就走",
        "“（本章未完）”出现在书里。",
        "扉页上写着（本章未完）这几个字。",
        "他走。天才一秒记住本站地址：www.example.com",
        "那人说：请记住本书首发域名www.example.com",
        "这句话还有后文。最新网址：他家的",
        "正文---正文",
        "--",
        "··",
        "。。。",
        "----\0",
        "\0本站域名：www.example.com",
    ];
    for text in keep {
        assert!(super::rules::whole(text).is_none(), "{text}");
        assert!(super::inline::replacement(text).is_none(), "{text}");
    }
    assert_eq!(plans(&keep.join("\n")), []);
}

#[test]
fn repeated_watermarks_require_evidence_and_ordinary_repetition_never_qualifies() {
    for phrase in [
        "掌阅",
        "本站所有小说为转载作品",
        "天才一秒记住本站地址：.。手机版阅读网址：m.",
    ] {
        assert!(plans(&[phrase; 2].join("\n")).is_empty(), "{phrase}");
        let text = format!("{phrase}\n他停下了脚步。\n　{phrase}\r\n{phrase}\n");
        let result = plans(&text);
        assert_eq!(result.iter().map(|s| s.line).collect::<Vec<_>>(), [1, 3, 4]);
        assert!(result.iter().all(|s| s.reason == "同书重复水印"));
    }
    assert_eq!(plans("网站即将关闭\n网站即将关闭").len(), 2);
    for phrase in [
        "他停下了脚步。",
        "书友群里很热闹",
        "请收藏这幅画",
        "顶点小说是他的新书",
        "今天又加入书签了吗",
    ] {
        assert_eq!(plans(&[phrase; 4].join("\n")), []);
    }
}

#[test]
fn paging_keeps_ambiguous_fragments_and_short_prose_intact() {
    let cases = [
        "他转身（本章未完】就走了。",
        "他转身[本章未完）就走了。",
        "编辑批注：本章未完，请翻页",
        "走。（本章未完）最新网址：example.org",
        "走。（本章未完） 最新网址：example.org",
        "风起。（本章未完，请翻页） 7017k",
        "山风（本章未完）起。（本章未完） 最新网址：example.org",
    ];
    let hits: Vec<_> = cases
        .into_iter()
        .filter(|line| !plans(line).is_empty())
        .collect();
    assert!(hits.is_empty(), "unexpected edits: {hits:?}");
}

#[test]
fn inline_cleanup_preserves_all_other_text_indentation_and_punctuation() {
    for (original, expected) in [
        (
            "　　他转身就走。天才一秒记住本站地址：www.example.com  ",
            "　　他转身就走。  ",
        ),
        ("他转身就走。（本章未完！）", "他转身就走。"),
        ("他转身就走。本章未完，请翻页", "他转身就走。"),
        ("春风【本章未完】又起。", "春风又起。"),
        (
            "他转身就走。（本章未完）最新网址：example.org",
            "他转身就走。最新网址：example.org",
        ),
        ("他转身（本章未完，请翻页）就走了。", "他转身就走了。"),
        ("他转身（本章未完）就走了。（本章未完！）", "他转身就走了。"),
        ("　他转身就走。7017k", "　他转身就走。"),
        ("\t他转身就走。@精华书阁首发更新~~", "\t他转身就走。"),
        ("他转身就走。首次更新＠", "他转身就走。"),
        (
            "他转身（本章未完）就走了。最新网址：example.org",
            "他转身就走了。",
        ),
        (
            "他转身就走。请记住本书首发域名：example.net",
            "他转身就走。",
        ),
    ] {
        let result = plans(original);
        assert_eq!(result.len(), 1, "{original}");
        assert_eq!(result[0].replacement, expected);
        assert_eq!(apply(original, &result, &HashSet::from([1])), expected);
    }
}

#[test]
fn allowlist_is_a_literal_substring_of_raw_input_for_every_kind_of_edit() {
    let text =
        "笔趣阁\n    ---    \n他转身就走。最新网址：example.com\n掌阅\n掌阅\n掌阅\nwww.example.org";
    let book = parse_book(text);
    let list = ["趣阁", "  --- ", "example.com", "掌阅", "", "  ", ".*"].map(String::from);
    let result = suggest(text, &book, &list);
    assert_eq!(result.len(), 1);
    assert_eq!(result[0].line, 7);
    assert_eq!(
        apply(text, &result, &HashSet::from([1, 2, 3, 4, 5, 6])),
        text
    );
}

#[test]
fn title_positions_win_even_if_identical_to_standalone_watermarks() {
    let text = "第一卷 风声\n第一章 归来\n正文。\n第二章 远去\n正文。\n第三章 并肩\n正文。\n第二卷 水声\n第一章 云起\n正文。\n第二章 暮色\n正文。\n第三章 夜行\n正文。";
    let mut book = parse_book(text);
    assert_eq!(book.volumes.len(), 2);
    // Simulate an externally supplied heading whose text is a known site.
    let replacement = text
        .replace("第一卷 风声", "顶点小说　　")
        .replace("第一章 归来", "　　笔趣阁　");
    book.decoded_utf8_bytes = replacement.len();
    assert_eq!(suggest(&replacement, &book, &[]), []);
    let first = "笔趣阁\n第一章 开篇\n正文。";
    assert_eq!(plans(first)[0].line, 1);
}

#[test]
fn preserves_unspecified_lines_and_uses_source_indices_for_all_edits() {
    let text = "第一章 旅途\r\n笔趣阁\r　　他转身就走。（本章未完！）\n====\r\n\n下一段😀。\r---";
    let edits = plans(text);
    assert_eq!(
        edits.iter().map(|e| e.line).collect::<Vec<_>>(),
        [2, 3, 4, 7]
    );
    assert!(edits.iter().all(|e| !e.reason.is_empty()));
    assert_eq!(
        apply(text, &edits, &HashSet::from([2, 3, 7])),
        "第一章 旅途\r\n　　他转身就走。\n====\r\n\n下一段😀。\r"
    );
    assert_eq!(
        apply(text, &edits, &HashSet::from([2, 3, 4, 7])),
        "第一章 旅途\r\n　　他转身就走。\n\n下一段😀。\r"
    );
}

#[test]
fn plan_rejects_obvious_snapshot_mismatches_and_handles_empty_files() {
    let book = parse_book("笔趣阁");
    assert_eq!(suggest("笔趣阁\n", &book, &[]), []);
    assert_eq!(suggest("---\n----\n", &parse_book("123456789"), &[]), []);
    for text in ["", "\n", "\r\n", "\0", " \t　\r\n"] {
        let edits = plans(text);
        assert_eq!(edits, []);
        assert_eq!(apply(text, &edits, &HashSet::from([1])), text);
    }
}

#[test]
fn oversized_review_lines_are_preserved_in_full_without_losing_row_numbers() {
    let edge = "-".repeat(super::MAX_REVIEW_LINE_BYTES);
    let long = format!("{edge}-");
    let text = format!("{long}\r\n{edge}\n正文\n---\r{long}");
    let plan = plans(&text);
    assert_eq!(plan.iter().map(|s| s.line).collect::<Vec<_>>(), [2, 4]);
    let revised = apply(&text, &plan, &HashSet::from([1, 2, 4, 5]));
    assert_eq!(revised, format!("{long}\r\n正文\n{long}"));
}

#[test]
fn legacy_ad_rule_families_are_covered_without_obvious_prose_regressions() {
    use super::rules;
    for (text, reason) in [
        ("。手机版更新最快网址：", "整行话术"),
        ("『』，请记住本站！", "整行话术"),
        ("。手机版更新最快网址：m.", "话术 + 水印特征"),
        (
            "看《合成书名》最快更新请浏览器输入--到精华书阁进行查看",
            "浏览器推广提示",
        ),
        (
            "为您提供大神示例作者的《合成书名》最快更新，！",
            "多条话术拼行",
        ),
        (
            "上一章目录下一章先看到这段(加入书签)|加入书架|推荐本书|我的书架|错误报告",
            "多条话术拼行",
        ),
        (
            "实习合成作者。网站即将关闭，下载爱阅app为您提供大神合成作者的",
            "多条水印拼行",
        ),
        ("1秒记住顶点：。", "秒记住水印"),
        (
            "【稳定运行多年的小说app，媲美老版追书神器，老书虫都在用的换源App，huanyuanapp.com】",
            "方括号水印块",
        ),
        ("@精华书阁：。示例标题：", "行首站名"),
        ("【起点中文网：请记住本站】", "行首站名"),
        ("www.example.comtxt小说-示例站", "整行网址"),
    ] {
        assert_eq!(rules::whole(text), Some(reason), "{text}");
    }
    for keep in [
        "本站域名备案信息如下。",
        "请记住本书首发域名这事很重要。",
        "3秒记住这个公式",
        "10秒记住这段话",
        "3秒记住！",
        "换源 app 之后",
        "“你下载爱阅app了吗？”他问。",
        "他在应用商店下载爱阅app，准备看小说。",
        "本站域名是www.example.com，别忘了。",
        "他读到请记住本书首发域名www.example.com这句话。",
        "更多精彩小说尽在www.example.com，他记下了。",
        "他走。天才一秒记住本站地址：www.example.com",
        "“一秒记住。”他说。",
        "「顶点小说」",
        "《合成书名》",
        "【起点中文网：角色甲，这段剧情还没写完，下一章再更新吧。】",
        "www.example.com小说频道",
    ] {
        assert!(
            rules::whole(keep).is_none(),
            "unexpected whole-line edit: {keep}"
        );
        assert!(plans(keep).is_empty(), "unexpected suggestion: {keep}");
    }
}

#[test]
fn legacy_repeated_watermarks_are_flagged_but_copyright_notices_are_not() {
    for line in [
        "请记住本书首发域名：。示例手机版阅读网址：",
        "看更新最快的合成书名最新章节.",
        "先定个小目标，比如1秒记住：书客居",
        "更新不易，记得分享示例看书网",
        "看《合成书名》最快更新，为了您下次还能查看到本书的最快更新，请务必保存好书签！",
    ] {
        let text = format!("{line}\n正文段落。\n{line}\n正文段落。\n{line}\n");
        let result = plans(&text);
        assert_eq!(
            result.iter().map(|s| s.line).collect::<Vec<_>>(),
            [1, 3, 5],
            "{line}"
        );
        assert!(result.iter().all(|s| s.reason == "同书重复水印"), "{line}");
    }
    for line in [
        "他停下了脚步。",
        "书友群里很热闹",
        "请收藏这幅画",
        "顶点小说是他的新书",
        "今天又加入书签了吗",
        "转载请保留：本文为读写网（）独家作品试阅文章ww.example.com",
    ] {
        let text = format!("{line}\n正文。\n{line}\n正文。\n{line}\n{line}\n");
        assert_eq!(plans(&text), [], "{line}");
    }
}

#[test]
fn trailing_site_watermarks_need_a_boundary_repetition_and_keep_the_prose() {
    let lines = [
        "他合上书。www.example.com",
        "“我明天再来。”www.example.com",
        "他停下脚步。（本章完）www.example.com",
        "他合上书。ｗｗｗ．exa mple．ｃｏｍ",
        "他合上书。 www.example.com",
    ];
    let text = format!("{}\n", lines.join("\n"));
    let plan = plans(&text);
    assert_eq!(
        plan.iter().map(|s| s.line).collect::<Vec<_>>(),
        [1, 2, 3, 4, 5]
    );
    assert!(plan.iter().all(|s| s.reason == "段尾站点网址"));
    let revised = apply(&text, &plan, &HashSet::from([1, 2, 3, 4, 5]));
    assert_eq!(
        revised,
        "他合上书。\n“我明天再来。”\n他停下脚步。（本章完）\n他合上书。\n他合上书。\n"
    );

    let only_four = "他合上书。www.example.com\n".repeat(4);
    assert_eq!(plans(&only_four).len(), 0);
    let five_good = "他合上书。www.example.com\n".repeat(5);
    for bad in [
        "小心“他说。www.example.com",
        "他。www.example.com",
        "他打开电脑，输入www.example.com看了看。",
        "本书网址是www.example.com",
        "他记下了“www.example.com”这个地址。",
        "他走。天才一秒记住本站地址：www.example.com",
        "第一章 启程 www.example.com",
        "ｗｗｗ．．",
    ] {
        let text = format!("{bad}\n{five_good}");
        let plan = plans(&text);
        assert!(
            !plan.iter().any(|s| s.line == 1),
            "unexpected trailing-watermark suggestion for: {bad}"
        );
    }
}

#[test]
fn trailing_site_watermarks_respect_allowlist_and_existing_suggestions() {
    let text = "他合上书。www.example.com\n他合上书。www.example.com\n他合上书。www.example.com\n他合上书。www.example.com\n他合上书。www.example.com\n";
    let plan = suggest(text, &parse_book(text), &["不存在的保护词".to_owned()]);
    assert_eq!(
        plan.len(),
        5,
        "unrelated allowlist entries do not block the rule"
    );
    let plan = suggest(
        text,
        &parse_book(text),
        &["他合上书。www.example.com".to_owned()],
    );
    assert_eq!(plan.len(), 0);
    let inline = "他转身就走。（本章未完！）www.example.com\n".to_owned()
        + "他合上书。www.example.com\n".repeat(4).as_str();
    let plan = plans(&inline);
    let first = plan
        .iter()
        .find(|s| s.line == 1)
        .expect("existing inline rule wins");
    assert_ne!(first.reason, "段尾站点网址");
    assert!(!first.replacement.contains("本章未完"));
}

#[test]
fn trailing_site_watermark_threshold_ignores_protected_heading_and_whitelisted_lines() {
    let normal = "河流很长。www.example.com\n夜空很亮。www.example.com\n风声很轻。www.example.com\n湖面很静。www.example.com\n";
    let protected = format!("第一章 开篇\n请保留原文。www.example.com\n{normal}");
    let plan = suggest(
        &protected,
        &parse_book(&protected),
        &["请保留原文".to_owned()],
    );
    assert!(
        !plan.iter().any(|s| s.reason == "段尾站点网址"),
        "protected line must not supply the fifth occurrence"
    );
    let heading = format!("第一章 开篇 www.example.com\n{normal}");
    let plan = suggest(&heading, &parse_book(&heading), &[]);
    assert!(!plan.iter().any(|s| s.reason == "段尾站点网址"));
    let whitelisted = format!("请保留原文。www.example.com\n{normal}");
    let allow = [encode_custom_allow_line("请保留原文。www.example.com")];
    let plan = suggest(&whitelisted, &parse_book(&whitelisted), &allow);
    assert!(!plan.iter().any(|s| s.reason == "段尾站点网址"));
}

#[test]
fn custom_ad_words_use_whole_line_and_leading_watermark_guards() {
    let text = "\
示例书坊
示例书坊！
示例书坊【本站】
示例书坊，www.example.com
示例书坊今天很热闹
示例书坊——今天很热闹
正文里提到示例书坊。
示例书坊，请支持正版
示例书坊，看更多精彩
示例书坊 www.example.com
";
    let allow = [encode_custom_ad_word("示例书坊")];
    let plan = suggest(text, &parse_book(text), &allow);
    assert_eq!(
        plan.iter().map(|s| s.line).collect::<Vec<_>>(),
        [1, 2, 3, 4, 10]
    );
    assert!(plan.iter().all(|s| s.reason == "自定义广告词"));
    assert!(plan.iter().all(|s| s.replacement.is_empty()));
}

#[test]
fn custom_whitelist_and_rules_are_ordered_preserve_protocol_and_captures() {
    let text = "\
广告：今天更新
这是广告正文。
广告
保留行
章节广告123结束
ABC
第一章 广告
请记住本书首发域名：www.example.com
";
    let allow = [
        encode_custom_allow_line("这是广告正文。"),
        encode_custom_allow_line("请记住本书首发域名：www.example.com"),
        encode_custom_ad_word("广告"),
        encode_custom_rule("广告 => 推广"),
        encode_custom_rule(r"/推广(\d+)/ => 内容$1"),
        encode_custom_rule("/abc/i => 英文"),
        encode_custom_rule("/^第.*$/ =>"),
    ];
    let plan = suggest(text, &parse_book(text), &allow);
    assert_eq!(
        plan.iter().map(|s| s.line).collect::<Vec<_>>(),
        [1, 3, 5, 6]
    );
    assert_eq!(plan[0].reason, "自定义规则");
    assert_eq!(plan[0].replacement, "推广：今天更新");
    assert_eq!(plan[1].reason, "自定义广告词");
    assert_eq!(plan[1].replacement, "");
    assert_eq!(plan[2].reason, "自定义规则");
    assert_eq!(plan[2].replacement, "章节内容123结束");
    assert_eq!(plan[3].reason, "自定义规则");
    assert_eq!(plan[3].replacement, "英文");
}

#[test]
fn custom_rules_apply_after_standard_inline_cleanup() {
    let text = "他合上书。（本章未完！）提示\n";
    let allow = [encode_custom_rule("提示 =>")];
    let plan = suggest(text, &parse_book(text), &allow);
    assert_eq!(plan.len(), 1);
    assert_eq!(plan[0].reason, "自定义规则");
    assert_eq!(plan[0].replacement, "他合上书。");
}

#[test]
fn custom_whitelist_is_exact_and_invalid_custom_entries_are_reported() {
    let text = "保留广告\n";
    let allow = [
        encode_custom_allow_line("广告"),
        encode_custom_rule("广告 => 改写"),
    ];
    let plan = suggest(text, &parse_book(text), &allow);
    assert_eq!(plan.len(), 1);
    assert_eq!(plan[0].replacement, "保留改写");

    for (entry, expected) in [
        (encode_custom_ad_word("x"), "2–30"),
        (encode_custom_rule("没有箭头"), "缺少“=>”"),
        (encode_custom_rule("/.*/ =>"), "空文本"),
        (encode_custom_rule("/广告/y =>"), "正则标志"),
        (encode_custom_rule("/[/ =>"), "正则无效"),
    ] {
        let error = validate_custom(&[entry]).expect_err("invalid custom entry");
        assert!(error.contains(expected), "{error}");
    }
}

#[test]
fn exclusion_entries_are_collected_deduplicated_and_validated() {
    let entries = vec![
        encode_exclusion_rule(r"^第\d+章 他说"),
        encode_exclusion_rule(r"^第\d+章 他说"),
        encode_exclusion_rule(r"^第\d+章 他说"),
    ];
    let rules = exclusions(&entries).expect("valid exclusion entries");
    assert!(!rules.is_empty());
    assert!(validate_custom(&entries).is_ok(), "排除规则不阻断清理校验");

    let invalid = vec![encode_exclusion_rule("(")];
    assert!(exclusions(&invalid).is_err(), "无效正则必须报错");
    assert!(validate_custom(&invalid).is_err());
}

#[test]
fn exclusion_entries_do_not_disturb_other_custom_entries() {
    let entries = vec![
        encode_exclusion_rule(r"^第\d+章节列表$"),
        encode_custom_ad_word("某站点"),
        encode_custom_allow_line("某允许行"),
        encode_custom_rule("某词 =>"),
    ];
    let rules = exclusions(&entries).expect("valid mixed entries");
    assert!(!rules.is_empty());
    assert!(validate_custom(&entries).is_ok());
}

#[test]
fn anomaly_detection_keeps_headings_allowlists_and_picture_markers() {
    let text = "第一章 晨光\u{fffd}\n正常正文。\n保护这行\u{fffd}。\n\0\u{fffc}图片\u{fffd}\n普通正文\u{fffd}仍在。\n第二章 晚灯\n结尾正文。\n";
    let book = crate::structure::parse_book(text);
    let plan = suggest(text, &book, &["保护这行".into()]);
    assert_eq!(plan.iter().map(|s| s.line).collect::<Vec<_>>(), vec![5]);
    assert_eq!(plan[0].replacement, "普通正文仍在。");
}

#[test]
fn fenced_code_is_not_interpreted_as_symbol_noise() {
    let text = "第一章 引用\n正文保持不变。\n```text\nq7#Z2!m9@R4%t8&K1*p6?V3+q7#Z2!m9@R4%t8&K1*p6?V3+q7#Z2!\n```\n第二章 结尾\n后文仍在。\n";
    let book = crate::structure::parse_book(text);
    assert_eq!(suggest(text, &book, &[]), [] as [Suggestion; 0]);
}
