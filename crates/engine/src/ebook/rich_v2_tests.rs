//! 第二批 EPUB 富样式、结构、脚注与跨章链接、原书 CSS 开关的合成样书测试。
use std::collections::HashMap;
use std::fs;
use std::io::{Cursor, Read as _, Write as _};
use std::path::{Path, PathBuf};

use zip::ZipArchive;

use super::rich::{BlockStyle, InlineSpan, LineStyle, TABLE_CELL_SEP, map_rich_lines};
use super::{IMAGE_TOKEN, import_checked};
use crate::api::{DesktopPlan, LayoutPlan, analyze_txt_book};
use crate::workflow::{Edition, ExportOptions, Revision, Selection, export_edition};

const CONTAINER: &str = r#"<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="OEBPS/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;

fn png_bytes() -> Vec<u8> {
    b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x01\0\0\0\x01\x08\x04\0\0\0\xb5\x1c\x0c\x02\0\0\0\x0bIDATx\xdac\x64\xf8\x0f\0\x01\x05\x01\x01\x27\x18\xe3\x66\0\0\0\0IEND\xaeB\x60\x82".to_vec()
}

fn make_zip(entries: &[(&str, &[u8])]) -> Vec<u8> {
    let mut writer = zip::ZipWriter::new(Cursor::new(Vec::new()));
    for (name, bytes) in entries {
        writer
            .start_file(
                *name,
                zip::write::SimpleFileOptions::default()
                    .compression_method(zip::CompressionMethod::Deflated),
            )
            .unwrap();
        writer.write_all(bytes).unwrap();
    }
    writer.finish().unwrap().into_inner()
}

struct SampleBook {
    _guard: tempfile::TempDir,
    dir_path: PathBuf,
    source: PathBuf,
}

fn write_sample(with_nav: bool, with_sep: bool) -> SampleBook {
    let opf = if with_nav {
        r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
    <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>合成富样式集</dc:title><dc:creator>样例作者</dc:creator><dc:language>zh-CN</dc:language></metadata>
    <manifest>
      <item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
      <item id="css1" href="styles/book.css" media-type="text/css"/>
      <item id="p1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
      <item id="p2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
      <item id="p3" href="text/end.xhtml" media-type="application/xhtml+xml"/>
      <item id="im1" href="images/a.png" media-type="image/png"/>
    </manifest><spine><itemref idref="p1"/><itemref idref="p2"/><itemref idref="p3"/></spine></package>"#
    } else {
        r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
    <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>合成无目录集</dc:title><dc:language>zh-CN</dc:language></metadata>
    <manifest>
      <item id="css1" href="styles/book.css" media-type="text/css"/>
      <item id="p1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
      <item id="p2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
      <item id="p3" href="text/end.xhtml" media-type="application/xhtml+xml"/>
      <item id="im1" href="images/a.png" media-type="image/png"/>
    </manifest><spine><itemref idref="p1"/><itemref idref="p2"/><itemref idref="p3"/></spine></package>"#
    };
    let nav = r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
    <nav epub:type="toc"><ol><li><a href="text/ch1.xhtml#c1">第一章 风起</a></li><li><a href="text/ch2.xhtml#c2">第二章 雨歇</a></li></ol></nav>
    </body></html>"#;
    let ch1 = r##"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>一</title>
    <link rel="stylesheet" type="text/css" href="../styles/book.css"/><style>.inline-box { letter-spacing: 0.05em; }</style></head><body>
    <h1 id="c1">第一章 风起</h1>
    <p class="lead">普通开头，<strong>粗体甲</strong>中间<em>斜体乙</em>混合，<b><i>粗斜一体</i></b>收尾。</p>
    <p>样式粗体<span style="font-weight:700">七百字重</span>与<span style="font-style:italic">斜体样式</span>。</p>
    <p align="center">居中的题献文字</p>
    <p style="text-align: center;">CSS 居中第二行</p>
    <center>旧式居中标签</center>
    <blockquote><p>引文第一段</p><p>引文第二段<strong>含粗体</strong></p></blockquote>
    <ul><li>无序一项</li><li>无序二项<ol><li>有序子项甲</li><li>有序子项乙</li></ol></li><li>无序三项</li></ul>
    <table><thead><tr><th>名称</th><th>数量</th></tr></thead><tbody><tr><td>青竹</td><td><strong>十二</strong>根</td></tr><tr><td>空二</td><td></td></tr></tbody></table>
    <p id="p-link">跨章链接到<a href="ch2.xhtml#sec2">第二章第二节</a>与页内<a href="../text/end.xhtml#fn1" epub:type="noteref">注一</a>和<a href="../text/end.xhtml#fn2">注二</a>，坏锚点<a href="ch2.xhtml#missing-frag">死锚文本</a>，缺页<a href="missing.xhtml#x">缺页文本</a>，外链<a href="https://example.invalid/page">外部网址文字</a>。</p>
    <p>---</p>
    <p id="target-after-sep">分隔线后的目标段。</p>
    <p><a href="#target-after-sep">跳到分隔线后目标</a>。</p>
    <p>含图行<strong>图前粗体</strong><img src="../images/a.png" alt="配图"/>图后斜体<em>尾巴</em></p>
    <p><a id="fn-back"/>回指锚点段。</p>
    </body></html>"##;
    let ch2 = r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
    <h2 id="c2">第二章 雨歇</h2>
    <p id="sec2">第二章第二节正文，可跳回<a href="ch1.xhtml#p-link">首章链接段</a>。</p>
    <p>普通收束句。</p>
    </body></html>"#;
    let end = r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
    <h2>尾注说明</h2>
    <aside epub:type="footnote" id="fn1" class="fn-box"><p>这是第一条脚注正文。</p></aside>
    <ol epub:type="endnotes"><li id="fn2"><p>第二条尾注正文在列表里。</p></li></ol>
    </body></html>"#;
    let css = r#"@import url("https://evil.invalid/import.css");
    .lead { color: #333; font-variant: small-caps; }
    .box { border-left: 2px solid #999; }
    .bg { background-image: url('https://evil.invalid/bg.png'); }
    .local { background: url('../images/a.png'); }
    p.lead { text-indent: 4em !important; font-size: 30pt !important; }
    "#;
    let ch1_owned = if with_sep {
        ch1.to_owned()
    } else {
        ch1.replace("    <p>---</p>\n", "")
    };
    let png = png_bytes();
    let zip = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/package.opf", opf.as_bytes()),
        ("OEBPS/nav.xhtml", nav.as_bytes()),
        ("OEBPS/styles/book.css", css.as_bytes()),
        ("OEBPS/text/ch1.xhtml", ch1_owned.as_bytes()),
        ("OEBPS/text/ch2.xhtml", ch2.as_bytes()),
        ("OEBPS/text/end.xhtml", end.as_bytes()),
        ("OEBPS/images/a.png", &png),
    ]);
    let guard = tempfile::tempdir().unwrap();
    let source = guard.path().join("source.epub");
    fs::write(&source, &zip).unwrap();
    let dir_path = guard.path().to_path_buf();
    SampleBook {
        _guard: guard,
        dir_path,
        source,
    }
}

fn read_zip_text(zip: &mut ZipArchive<Cursor<&[u8]>>, name: &str) -> String {
    let mut s = String::new();
    zip.by_name(name)
        .unwrap_or_else(|e| panic!("缺少条目 {name}: {e}"))
        .read_to_string(&mut s)
        .unwrap();
    s
}

#[allow(clippy::case_sensitive_file_extension_comparisons)]
fn body_pages(zip: &ZipArchive<Cursor<&[u8]>>) -> Vec<String> {
    let mut names: Vec<String> = zip
        .file_names()
        .filter_map(Result::ok)
        .filter(|n| {
            n.starts_with("EPUB/p")
                && Path::new(n.as_ref())
                    .extension()
                    .is_some_and(|e| e == "xhtml")
        })
        .map(std::borrow::Cow::into_owned)
        .collect();
    names.sort();
    names
}

/// 校验全部 XHTML 页面内所有 <a href> 内部链接均有真实目标文件与锚点 id，无残留占位符、无外链跳转。
#[allow(clippy::case_sensitive_file_extension_comparisons)]
fn assert_all_links_and_xml_valid(bytes: &[u8]) -> usize {
    let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
    assert_eq!(read_zip_text(&mut zip, "mimetype"), "application/epub+zip");
    let names: Vec<String> = zip
        .file_names()
        .filter_map(Result::ok)
        .filter(|n| n.ends_with(".xhtml") || n.ends_with(".opf") || n.ends_with(".ncx"))
        .map(std::borrow::Cow::into_owned)
        .collect();
    let mut docs: HashMap<String, String> = HashMap::new();
    for name in &names {
        docs.insert(name.clone(), read_zip_text(&mut zip, name));
    }
    let mut link_count = 0usize;
    for name in names.iter().filter(|n| n.ends_with(".xhtml")) {
        let text = &docs[name];
        let doc =
            roxmltree::Document::parse(text).unwrap_or_else(|e| panic!("{name} XML 无效: {e}"));
        for a in doc.descendants().filter(|n| n.has_tag_name("a")) {
            let Some(href) = a.attribute("href") else {
                continue;
            };
            assert!(
                !href.starts_with("http:") && !href.starts_with("https:"),
                "不得输出外部链接 href: {href}"
            );
            assert!(!href.contains("jsg-target:"), "占位符未重写: {href}");
            link_count += 1;
            let (file_part, frag) = href.split_once('#').unwrap_or((href, ""));
            let target_path = if file_part.is_empty() {
                name.clone()
            } else {
                let base = name.rsplit_once('/').map_or("", |p| p.0);
                format!("EPUB/{base}/{file_part}")
                    .replace("EPUB/EPUB/", "EPUB/")
                    .replace("/./", "/")
            };
            let target_text = docs.get(&target_path).unwrap_or_else(|| {
                panic!("链接目标文件不存在: {href} (in {name}, resolved {target_path})")
            });
            let target_doc = roxmltree::Document::parse(target_text).unwrap();
            if !frag.is_empty() {
                assert!(
                    target_doc
                        .descendants()
                        .any(|n| n.attribute("id") == Some(frag)),
                    "链接锚点不存在（死链）: {href} (in {name})"
                );
            }
        }
        // XML id 唯一性
        let mut ids = HashMap::new();
        for el in doc.descendants().filter(|n| n.has_attribute("id")) {
            let id = el.attribute("id").unwrap();
            *ids.entry(id).or_insert(0usize) += 1;
            assert!(ids[id] == 1, "页面 {name} 出现重复 id: {id}");
        }
    }
    link_count
}

fn plan_for(merge_lines: bool, reader_layout: &str, preserve_css: bool) -> DesktopPlan {
    DesktopPlan {
        layout: LayoutPlan {
            reader_layout: reader_layout.to_owned(),
            merge_lines,
            preserve_source_css: preserve_css,
            ..LayoutPlan::default()
        },
        ..DesktopPlan::default()
    }
}

fn run_export(source: &Path, out: &Path, fp: &str, revisions: &[Revision], plan: &DesktopPlan) {
    export_edition(
        source,
        out,
        &ExportOptions {
            expected: Some(fp),
            allow: &[],
            selection: Selection::Desktop(&[], revisions, plan),
            title: "合成富样式集",
        },
        &Edition::default(),
        |_| Ok(()),
    )
    .unwrap();
}

fn all_body_xml(bytes: &[u8]) -> String {
    let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
    let mut all = String::new();
    for name in body_pages(&zip) {
        all.push_str(&read_zip_text(&mut zip, &name));
        all.push('\n');
    }
    all
}

fn count_tag_in_epub(bytes: &[u8], tag: &str) -> usize {
    let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
    let mut total = 0;
    for name in body_pages(&zip) {
        let x = read_zip_text(&mut zip, &name);
        let doc = roxmltree::Document::parse(&x).unwrap();
        total += doc.descendants().filter(|n| n.has_tag_name(tag)).count();
    }
    total
}

fn has_nested_ol_in_ul(bytes: &[u8]) -> bool {
    let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
    for name in body_pages(&zip) {
        let x = read_zip_text(&mut zip, &name);
        let doc = roxmltree::Document::parse(&x).unwrap();
        if doc
            .descendants()
            .filter(|n| n.has_tag_name("ol"))
            .any(|ol| ol.ancestors().any(|a| a.has_tag_name("ul")))
        {
            return true;
        }
    }
    false
}

#[test]
#[allow(clippy::too_many_lines)]
fn rich_v2_blocks_inline_footnotes_links_roundtrip_lines_and_merge() {
    let book = write_sample(true, false);
    let ws = analyze_txt_book(book.source.to_string_lossy().into_owned()).unwrap();
    let (text, _, info) = import_checked(&book.source).unwrap();
    assert!(info.outline.is_some());
    assert_eq!(
        info.line_styles.len(),
        crate::txt_inspection::logical_lines(&text).count()
    );

    // 验证导入侧旁表结构识别
    let find_style = |needle: &str| -> &LineStyle {
        let line_no = crate::txt_inspection::logical_lines(&text)
            .position(|l| l.contains(needle))
            .unwrap_or_else(|| panic!("找不到行 {needle}"));
        &info.line_styles[line_no]
    };
    assert_eq!(find_style("居中的题献文字").block, BlockStyle::Center);
    assert_eq!(find_style("CSS 居中第二行").block, BlockStyle::Center);
    assert_eq!(find_style("旧式居中标签").block, BlockStyle::Center);
    assert_eq!(find_style("引文第一段").block, BlockStyle::Quote);
    assert_eq!(
        find_style("无序二项").block,
        BlockStyle::List {
            ordered: false,
            depth: 1
        }
    );
    assert_eq!(
        find_style("有序子项甲").block,
        BlockStyle::List {
            ordered: true,
            depth: 2
        }
    );
    let row_line = format!("名称{TABLE_CELL_SEP}数量");
    assert!(
        text.contains(&row_line),
        "表格行应使用单元格分隔符: {text:?}"
    );
    assert_eq!(
        find_style(&row_line).block,
        BlockStyle::TableRow { header: true }
    );
    assert!(find_style("这是第一条脚注正文。").footnote);
    assert!(find_style("第二条尾注正文在列表里。").footnote);
    assert!(find_style("含图行").spans.iter().any(|s| s.bold));
    assert!(find_style("含图行").spans.iter().any(|s| s.italic));
    assert!(text.contains(IMAGE_TOKEN));

    // 导入样式源里的坏链接/缺页链接/外链不得产生 link_line
    let bad_line_style = find_style("跨章链接到");
    let bad_spans: Vec<&InlineSpan> = bad_line_style
        .spans
        .iter()
        .filter(|sp| sp.link_line.is_some())
        .collect();
    assert_eq!(bad_spans.len(), 3, "只有三个有效内部链接应被识别");

    for (merge, layout_mode) in [
        (false, "no-indent"),
        (true, "no-indent"),
        (false, "preserve"),
        (false, "standard"),
    ] {
        let out = book
            .dir_path
            .join(format!("out_{merge}_{layout_mode}.epub"));
        run_export(
            &book.source,
            &out,
            &ws.fingerprint,
            &[],
            &plan_for(merge, layout_mode, false),
        );
        let bytes = fs::read(&out).unwrap();
        let links = assert_all_links_and_xml_valid(&bytes);
        assert!(links >= 6, "目录与正文内部链接均应存在: {links}");
        let body = all_body_xml(&bytes);
        assert!(
            count_tag_in_epub(&bytes, "table") >= 1,
            "{layout_mode} 应有 <table>"
        );
        assert!(
            count_tag_in_epub(&bytes, "tr") >= 3,
            "{layout_mode} 应有 <tr>"
        );
        assert!(
            count_tag_in_epub(&bytes, "ul") >= 1
                && count_tag_in_epub(&bytes, "ol") >= 1
                && has_nested_ol_in_ul(&bytes),
            "{layout_mode} merge={merge} 应保留 ul/ol 及嵌套有序列表"
        );
        assert!(count_tag_in_epub(&bytes, "blockquote") >= 1);
        assert!(
            count_tag_in_epub(&bytes, "aside") >= 1,
            "脚注应输出 <aside>"
        );
        assert!(body.contains(r#"epub:type="footnote""#));
        assert!(body.contains(r#"epub:type="noteref""#));
        assert!(
            count_tag_in_epub(&bytes, "strong") >= 3 && count_tag_in_epub(&bytes, "em") >= 2,
            "{layout_mode} merge={merge} 粗斜体标签数量异常"
        );
        assert!(
            body.contains("死锚文本") && body.contains("缺页文本") && body.contains("外部网址文字")
        );
        // 死锚/缺页/外链文本保留但不应出现在 <a> 中
        let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
        for name in body_pages(&zip) {
            let x = read_zip_text(&mut zip, &name);
            let doc = roxmltree::Document::parse(&x).unwrap();
            for a in doc.descendants().filter(|n| n.has_tag_name("a")) {
                let link_text: String = a
                    .descendants()
                    .filter(roxmltree::Node::is_text)
                    .filter_map(|t| t.text())
                    .collect();
                assert!(
                    !link_text.contains("死锚文本")
                        && !link_text.contains("缺页文本")
                        && !link_text.contains("外部网址")
                );
            }
        }

        let (text_back, _, info_back) = import_checked(&out).unwrap();
        assert_eq!(info_back.images.len(), 1, "插图数量保持");
        if layout_mode != "standard" {
            assert_eq!(
                text_back, text,
                "{layout_mode} merge={merge} 往返后文本与图片/表格分隔位置必须一致"
            );
            assert_eq!(info_back.line_styles.len(), info.line_styles.len());
            assert_eq!(
                find_style_in(&info_back.line_styles, &text_back, "引文第一段").block,
                BlockStyle::Quote
            );
            assert_eq!(
                find_style_in(&info_back.line_styles, &text_back, "有序子项甲").block,
                BlockStyle::List {
                    ordered: true,
                    depth: 2
                }
            );
            assert_eq!(
                find_style_in(&info_back.line_styles, &text_back, "居中的题献文字").block,
                BlockStyle::Center
            );
            assert!(
                find_style_in(&info_back.line_styles, &text_back, "这是第一条脚注正文").footnote
            );
            assert!(
                find_style_in(&info_back.line_styles, &text_back, "粗体甲")
                    .spans
                    .iter()
                    .any(|s| s.bold)
            );
            assert!(
                find_style_in(&info_back.line_styles, &text_back, "第二章第二节")
                    .spans
                    .iter()
                    .any(|s| s.link_line.is_some()),
                "重导入后跨章链接仍映射到目标行"
            );
        }
    }
}

fn find_style_in<'a>(styles: &'a [LineStyle], text: &str, needle: &str) -> &'a LineStyle {
    let line_no = crate::txt_inspection::logical_lines(text)
        .position(|l| l.contains(needle))
        .unwrap_or_else(|| panic!("找不到行 {needle}"));
    &styles[line_no]
}

#[test]
fn rich_v2_cleanup_deletion_and_missing_target_never_create_dead_links() {
    let book = write_sample(true, true);
    let ws = analyze_txt_book(book.source.to_string_lossy().into_owned()).unwrap();
    let (orig_text, _, _) = import_checked(&book.source).unwrap();
    let orig_lines: Vec<&str> = crate::txt_inspection::logical_lines(&orig_text).collect();
    assert!(orig_lines.contains(&"---"));

    let out = book.dir_path.join("cleaned.epub");
    export_edition(
        &book.source,
        &out,
        &ExportOptions {
            expected: Some(&ws.fingerprint),
            allow: &[],
            selection: Selection::Desktop(&[], &[], &plan_for(false, "no-indent", false)),
            title: "合成富样式集",
        },
        &Edition::default(),
        |_| Ok(()),
    )
    .unwrap();
    assert_all_links_and_xml_valid(&fs::read(&out).unwrap());
    let (cleaned_text, _, info_clean) = import_checked(&out).unwrap();
    let cleaned_lines: Vec<&str> = crate::txt_inspection::logical_lines(&cleaned_text).collect();
    assert!(!cleaned_lines.contains(&"---"), "清理导出应删除独立分隔线");
    assert_eq!(cleaned_text.matches(IMAGE_TOKEN).count(), 1);
    // 重新导入后链接仍指向目标行而非死链
    assert!(
        find_style_in(&info_clean.line_styles, &cleaned_text, "跳到分隔线后目标")
            .spans
            .iter()
            .any(|s| s.link_line.is_some())
    );

    // 直接验证目标行被整行删除时 map_rich_lines 去掉链接目标
    let source_text = "第一行\n目标行正文\n第三行带链接\n";
    let mut styles = vec![LineStyle::default(); 3];
    styles[1].footnote = true;
    styles[2].spans.push(InlineSpan {
        start: 0,
        end: 9,
        bold: false,
        italic: false,
        link_line: Some(2),
        noteref: true,
        classes: String::new(),
    });
    let orig_to_new = vec![Some(1), None, Some(2)];
    let content = "第一行\n第三行带链接";
    let mapped = map_rich_lines(source_text, &styles, &orig_to_new, content, false);
    assert_eq!(mapped.len(), 2);
    assert!(mapped[1].spans.iter().all(|s| s.link_line.is_none()));
    assert!(!mapped.iter().any(|s| s.footnote));

    // 手工改写非目标行（替换）后粗斜体保留且位置正确
    let revisions = [Revision::Replace(
        2,
        "普通开头已改写，仍带新内容。".to_owned(),
    )];
    let out_rev = book.dir_path.join("manual_rev.epub");
    export_edition(
        &book.source,
        &out_rev,
        &ExportOptions {
            expected: Some(&ws.fingerprint),
            allow: &[],
            selection: Selection::Desktop(&[], &revisions, &plan_for(false, "no-indent", false)),
            title: "合成富样式集",
        },
        &Edition::default(),
        |_| Ok(()),
    )
    .unwrap();
    assert_all_links_and_xml_valid(&fs::read(&out_rev).unwrap());
    let (rev_text, _, info_rev) = import_checked(&out_rev).unwrap();
    assert!(rev_text.contains("普通开头已改写，仍带新内容。"));
    assert!(
        !find_style_in(&info_rev.line_styles, &rev_text, "普通开头已改写")
            .spans
            .iter()
            .any(|s| s.bold),
        "被整体替换的行不应残留旧粗体范围"
    );
    assert!(
        find_style_in(&info_rev.line_styles, &rev_text, "七百字重")
            .spans
            .iter()
            .any(|s| s.bold),
        "未改写的粗体行平移后粗体保留"
    );
}

#[test]
fn rich_v2_source_css_switch_default_off_and_sanitized() {
    let book = write_sample(true, false);
    let ws = analyze_txt_book(book.source.to_string_lossy().into_owned()).unwrap();

    let out_off = book.dir_path.join("css_off.epub");
    run_export(
        &book.source,
        &out_off,
        &ws.fingerprint,
        &[],
        &plan_for(false, "no-indent", false),
    );
    let bytes_off = fs::read(&out_off).unwrap();
    let mut zip_off = ZipArchive::new(Cursor::new(bytes_off.as_slice())).unwrap();
    let css_off = read_zip_text(&mut zip_off, "EPUB/style.css");
    assert!(!css_off.contains(".lead"), "默认关闭时不得带入原书 CSS");
    assert!(!all_body_xml(&bytes_off).contains("class=\"lead\""));
    assert!(!all_body_xml(&bytes_off).contains(r#"class="lead""#));

    let out_on = book.dir_path.join("css_on.epub");
    run_export(
        &book.source,
        &out_on,
        &ws.fingerprint,
        &[],
        &plan_for(false, "no-indent", true),
    );
    let bytes_on = fs::read(&out_on).unwrap();
    assert_all_links_and_xml_valid(&bytes_on);
    let mut zip_on = ZipArchive::new(Cursor::new(bytes_on.as_slice())).unwrap();
    let css_on = read_zip_text(&mut zip_on, "EPUB/style.css");
    assert!(css_on.contains(".lead"), "开启后应带入清洗后的 .lead 规则");
    assert!(css_on.contains(".inline-box"), "内嵌 <style> 规则也应带入");
    assert!(
        !css_on.to_ascii_lowercase().contains("@import"),
        "@import 必须剔除"
    );
    assert!(!css_on.contains("evil.invalid"), "外部 URL 必须剔除");
    assert!(
        !css_on.to_ascii_lowercase().contains("!important"),
        "!important 必须剔除"
    );
    assert!(
        !css_on.contains("../images/a.png"),
        "未随包复制的本地资源 url 必须中和"
    );
    // 净书阁基础样式仍在原书 CSS 之前
    let base_pos = css_on.find("body{line-height").unwrap();
    let lead_pos = css_on.find(".lead").unwrap();
    assert!(base_pos < lead_pos, "净书阁基础样式在前，原书 CSS 在后");

    let body_on = all_body_xml(&bytes_on);
    assert!(
        body_on.contains(r#"class="lead""#),
        "开启后元素 class 属性保留"
    );
    assert!(body_on.contains(r#"class="fn-box""#));
    // 开启 CSS 后往返行文本仍保持一致
    let (text, _, _) = import_checked(&book.source).unwrap();
    let (text_on, _, _) = import_checked(&out_on).unwrap();
    assert_eq!(text_on, text);
}

#[test]
fn rich_v2_without_nav_and_docx_unaffected() {
    let book = write_sample(false, false);
    let ws = analyze_txt_book(book.source.to_string_lossy().into_owned()).unwrap();
    assert!(!ws.volumes.is_empty());
    let (text, _, info) = import_checked(&book.source).unwrap();
    assert!(info.outline.is_none());

    let out = book.dir_path.join("nonav_out.epub");
    run_export(
        &book.source,
        &out,
        &ws.fingerprint,
        &[],
        &plan_for(false, "no-indent", false),
    );
    let bytes = fs::read(&out).unwrap();
    assert_all_links_and_xml_valid(&bytes);
    let (back, _, _) = import_checked(&out).unwrap();
    assert_eq!(back, text, "无自定义目录的原书导出后内部链接与文本仍闭环");

    // 纯文本排版路径保持 preserve_lines（无图片/富样式时字节级自导）
    let plain_epub = crate::ebook::epub(
        "第一章 起\n普通正文。\n",
        &crate::structure::parse_book("第一章 起\n普通正文。\n"),
        "测试",
    )
    .unwrap();
    let plain_path = book.dir_path.join("plain.epub");
    fs::write(&plain_path, plain_epub).unwrap();
    let (p_text, _, p_info) = import_checked(&plain_path).unwrap();
    assert_eq!(p_text.trim_end(), "第一章 起\n普通正文。");
    assert!(p_info.line_styles.iter().all(|s| s.is_plain(true)) || p_info.line_styles.is_empty());
}

#[test]
fn rich_v2_css_sanitizer_handles_obfuscated_import_and_limits() {
    let obfuscated = r"@\69mport url('https://evil.invalid/a.css'); .ok { color: blue; } .evil { background: u\72l(https://evil.invalid/b.png); }";
    let cleaned = super::package::sanitize_source_css(obfuscated);
    assert!(!cleaned.to_ascii_lowercase().contains("@import"));
    assert!(!cleaned.contains("evil.invalid"));
    assert!(cleaned.contains(".ok"));

    let long_rule = format!(
        ".a {{ color: red; }}{}",
        ".b { color: blue; }".repeat(20_000)
    );
    let limited = super::package::sanitize_source_css(&long_rule);
    assert!(limited.len() <= 256 * 1024);
    assert_eq!(limited.matches('{').count(), limited.matches('}').count());
}

#[test]
fn rich_v2_css_sanitizer_respects_quotes_boundaries_and_rule_end() {
    let css = r#".a { content: "!important"; } .b { content: "important"; } .c { font-family: myurl(sans); } .d { background: URL( https://evil.invalid/a.png ); } .e { background: dataurl(x); }"#;
    let cleaned = super::package::sanitize_source_css(css);
    assert!(
        cleaned.contains(r#".a { content: "!important"; }"#),
        "{cleaned}"
    );
    assert!(cleaned.contains("myurl(sans)"), "{cleaned}");
    assert!(cleaned.contains("dataurl(x)"), "{cleaned}");
    assert!(!cleaned.contains("evil.invalid"), "{cleaned}");
    assert!(cleaned.contains(".d { background: none; }"), "{cleaned}");

    let pad = format!("{} }} {}", "x".repeat(256 * 1024 - 40), "x".repeat(64));
    let long = format!(".keep{{color:red}}.s{{content:\"{pad}\"}}.tail{{color:blue}}");
    let truncated = super::package::sanitize_source_css(&long);
    assert_eq!(
        truncated, ".keep{color:red}",
        "字符串内的 }} 不应被当作规则边界"
    );
}

#[test]
fn rich_v2_css_sanitizer_handles_image_functions() {
    let css = r#".a { background: image("https://evil.invalid/pic.png"); }
.b { background: image-set("https://evil.invalid/1x.png" 1x, url(https://evil.invalid/2x.png) 2x, linear-gradient(red, blue) 3x); }
.c { background: IMAGE( url(data:image/png;base64,AAAA) ); }
.d { background: -webkit-image-set("data:image/png;base64,AAAA" 1x, "local.png" 2x); }
.e { content: "https://keep.example/page"; }
.f { background: myimage("https://evil.invalid/keep.png"); }
.g { background: image(cross-fade("https://evil.invalid/a.png", #fff, 50%)); }"#;
    let cleaned = super::package::sanitize_source_css(css);
    let expected = [
        ".a { background: image(none); }",
        ".b { background: image-set(none 1x, none 2x, linear-gradient(red, blue) 3x); }",
        ".c { background: IMAGE( url(data:image/png;base64,AAAA) ); }",
        r#".d { background: -webkit-image-set("data:image/png;base64,AAAA" 1x, none 2x); }"#,
        r#".e { content: "https://keep.example/page"; }"#,
        r#".f { background: myimage("https://evil.invalid/keep.png"); }"#,
        ".g { background: image(cross-fade(none, #fff, 50%)); }",
    ];
    assert_eq!(cleaned.lines().collect::<Vec<_>>(), expected);

    let mut nested = String::from("image(");
    nested.push_str(&"image(".repeat(200));
    nested.push_str("\"https://evil.invalid/deep.png\"");
    nested.push_str(&")".repeat(201));
    let bounded = super::package::sanitize_source_css(&format!(".n {{ background: {nested}; }}"));
    assert!(!bounded.contains("evil.invalid"), "{bounded}");
    assert!(bounded.contains("none"), "{bounded}");
    assert_eq!(bounded.matches('(').count(), bounded.matches(')').count());
}

#[test]
fn custom_nav_ncx_no_shared_src_with_different_play_order() {
    let opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>合成同落点目录集</dc:title><dc:language>zh-CN</dc:language></metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
    <item id="a" href="text/a.xhtml" media-type="application/xhtml+xml"/>
    <item id="b" href="text/b.xhtml" media-type="application/xhtml+xml"/>
  </manifest><spine><itemref idref="a"/><itemref idref="b"/></spine></package>"#;
    let nav = r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
  <nav epub:type="toc"><ol>
    <li><span>总纲分组</span><ol>
      <li><a href="text/a.xhtml#s1">第一章 甲</a></li>
      <li><a href="text/a.xhtml#s1">第一章甲的别名入口</a></li>
    </ol></li>
    <li><a href="text/b.xhtml">第二章 乙</a></li>
  </ol></nav></body></html>"#;
    let ca = r#"<html xmlns="http://www.w3.org/1999/xhtml"><body><h1 id="s1">第一章 甲</h1><p>甲章正文首段。</p></body></html>"#;
    let cb = r#"<html xmlns="http://www.w3.org/1999/xhtml"><body><h1 id="s2">第二章 乙</h1><p>乙章正文首段。</p></body></html>"#;
    let tmp = tempfile::tempdir().unwrap();
    let src = tmp.path().join("src.epub");
    fs::write(
        &src,
        make_zip(&[
            ("mimetype", b"application/epub+zip"),
            ("META-INF/container.xml", CONTAINER.as_bytes()),
            ("OEBPS/package.opf", opf.as_bytes()),
            ("OEBPS/nav.xhtml", nav.as_bytes()),
            ("OEBPS/text/a.xhtml", ca.as_bytes()),
            ("OEBPS/text/b.xhtml", cb.as_bytes()),
        ]),
    )
    .unwrap();
    let ws = analyze_txt_book(src.to_string_lossy().into_owned()).unwrap();

    for toc_page in [false, true] {
        let mut plan = plan_for(false, "no-indent", false);
        plan.layout.toc_page = toc_page;
        let out = tmp.path().join(format!("out_{toc_page}.epub"));
        run_export(&src, &out, &ws.fingerprint, &[], &plan);
        let bytes = fs::read(&out).unwrap();
        assert_all_links_and_xml_valid(&bytes);
        let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
        let ncx_text = read_zip_text(&mut zip, "EPUB/toc.ncx");
        let ncx = roxmltree::Document::parse(&ncx_text).unwrap();
        let mut seen_src = std::collections::HashSet::new();
        let mut last_order = 0usize;
        for np in ncx.descendants().filter(|n| n.has_tag_name("navPoint")) {
            let order: usize = np.attribute("playOrder").unwrap().parse().unwrap();
            assert!(order > last_order, "NCX playOrder 应严格递增");
            last_order = order;
            let src_attr = np
                .children()
                .find(|n| n.has_tag_name("content"))
                .unwrap()
                .attribute("src")
                .unwrap();
            assert!(
                seen_src.insert(src_attr),
                "不同 playOrder 的目录项不得复用同一 NCX content src: {src_attr}"
            );
        }
        assert_eq!(seen_src.len(), 4, "分组、两个子项与第二章共 4 个目录项");
    }
}
