use super::{Suggestion, apply, suggest};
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
fn inline_cleanup_preserves_all_other_text_indentation_and_punctuation() {
    for (original, expected) in [
        (
            "　　他转身就走。天才一秒记住本站地址：www.example.com  ",
            "　　他转身就走。  ",
        ),
        ("他转身就走。（本章未完！）", "他转身就走。"),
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
