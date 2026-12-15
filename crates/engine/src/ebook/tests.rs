use std::fs;
use std::io::{BufReader, Cursor, Read, Write};

use super::{Archive, epub, import, part, xml};
use crate::structure::parse_book;
use zip::{CompressionMethod, ZipArchive, ZipWriter, write::SimpleFileOptions};

const CONTAINER: &str = r#"<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
    <rootfiles><rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;

fn make_zip(entries: &[(&str, &[u8])]) -> Vec<u8> {
    let mut z = ZipWriter::new(Cursor::new(Vec::new()));
    for &(name, bytes) in entries {
        z.start_file(
            name,
            SimpleFileOptions::default().compression_method(CompressionMethod::Deflated),
        )
        .unwrap();
        z.write_all(bytes).unwrap();
    }
    z.finish().unwrap().into_inner()
}

fn imported(name: &str, bytes: &[u8]) -> Result<String, String> {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join(name);
    fs::write(&path, bytes).unwrap();
    let result = import(&path);
    assert_eq!(fs::read(&path).unwrap(), bytes);
    assert_eq!(fs::read_dir(dir.path()).unwrap().count(), 1);
    result
}

fn read(archive: &mut ZipArchive<Cursor<&[u8]>>, path: &str) -> String {
    let mut s = String::new();
    archive
        .by_name(path)
        .unwrap()
        .read_to_string(&mut s)
        .unwrap();
    s
}

#[test]
fn epub_uses_spine_instead_of_zip_or_manifest_order() {
    let opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
        <manifest><item id="b" href="../b.xhtml" media-type="application/xhtml+xml"/>
        <item id="a" href="text/%E7%94%B2.xhtml#top" media-type="application/xhtml+xml"/>
        <item id="other" href="unused.xhtml" media-type="application/xhtml+xml"/></manifest>
        <spine><itemref idref="a"/><itemref idref="b" linear="no"/></spine></package>"#;
    let a = r#"<?xml version="1.0"?>
        <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://example.invalid/xhtml11.dtd">
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>忽略元数据</title></head>
        <body><nav>不重复引入目录</nav><h1 id="top">第一章 初遇</h1>
        <p>甲<em>乙</em>&amp;丙<br/>丁&nbsp;戊</p><p><![CDATA[&nbsp;]]></p>
        <script>忽略脚本</script><img src="https://example.invalid/p.png" alt="图注"/></body></html>"#;
    let b = "<html><body><h2>第二章 重逢</h2><p>末段。</p></body></html>";
    let bytes = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/book.opf", opf.as_bytes()),
        ("b.xhtml", b.as_bytes()),
        ("OEBPS/text/甲.xhtml", a.as_bytes()),
    ]);
    let text = imported("书 稿.EPUB", &bytes).unwrap();
    assert_eq!(
        text,
        "第一章 初遇\n甲乙&丙\n丁\u{a0}戊\n&nbsp;\n图注\n第二章 重逢\n末段。"
    );
    assert_eq!(parse_book(&text).chapter_count(), 2);
}

#[test]
fn external_epub_collapses_only_ascii_whitespace_across_inline_tags() {
    let opf = r#"<package><manifest><item id="p" href="p.xhtml" media-type="application/xhtml+xml"/>
        </manifest><spine><itemref idref="p"/></spine></package>"#;
    let page = r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
        <p><em>North</em>
            <span>Wind</span></p>
        <p>At the
            <em>gate</em>, we   wait.</p>
        <p>　　<span>远山如黛</span>，月升。</p>
        <p>&nbsp;<span>甲</span> <img alt="图注"/> <span>乙</span> <br/> 丙</p>
        <pre>  a  <b>b</b>
  c</pre>
        <p>合<em>并</em>文字</p>
    </body></html>"#;
    let bytes = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/book.opf", opf.as_bytes()),
        ("OEBPS/p.xhtml", page.as_bytes()),
    ]);
    assert_eq!(
        imported("外部.epub", &bytes).unwrap(),
        "North Wind\nAt the gate, we wait.\n　　远山如黛，月升。\n\u{a0}甲 图注 乙\n丙\n  a  b\n  c\n合并文字"
    );
}

#[test]
fn exported_epub_never_collapses_source_whitespace() {
    let source = "   甲   乙\t\t。\r\n　　丙\u{a0}丁  \n\t  \r词   尾。  ";
    let bytes = epub(source, &parse_book(source), "原始空白").unwrap();
    assert_eq!(imported("回读.epub", &bytes).unwrap(), source);
}

#[test]
fn docx_preserves_run_order_table_cells_tabs_and_breaks() {
    let rels = r#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument"
        Target="/content/word%20main.xml"/></Relationships>"#;
    let doc = r#"<x:document xmlns:x="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <x:body><x:p><x:r><x:t>第一</x:t></x:r><x:r><x:t>章 旅途</x:t></x:r></x:p>
        <x:p><x:r><x:t xml:space="preserve">  甲</x:t><x:tab/><x:t>乙</x:t><x:br/><x:t>丙</x:t></x:r>
        <x:del><x:r><x:t>删除稿</x:t></x:r></x:del><x:hyperlink><x:r><x:t>&amp;丁</x:t></x:r></x:hyperlink></x:p>
        <x:p/><x:tbl><x:tr><x:tc><x:p><x:r><x:t>左栏</x:t></x:r></x:p></x:tc>
        <x:tc><x:p><x:r><x:t>右栏</x:t></x:r></x:p></x:tc></x:tr></x:tbl></x:body></x:document>"#;
    let bytes = make_zip(&[
        ("_rels/.rels", rels.as_bytes()),
        ("content/word main.xml", doc.as_bytes()),
    ]);
    assert_eq!(
        imported("中文 稿件.Docx", &bytes).unwrap(),
        "第一章 旅途\n  甲\t乙\n丙&丁\n\n左栏\n右栏"
    );
}

#[test]
fn docx_utf16_bom_alternate_content_and_default_part() {
    let document = r#"<w:document xmlns:w="urn:test" xmlns:mc="urn:compat"><w:body><w:p><mc:AlternateContent>
        <mc:Choice><w:r><w:t>正文🌿</w:t></w:r></mc:Choice>
        <mc:Fallback><w:r><w:t>重复</w:t></w:r></mc:Fallback>
        </mc:AlternateContent></w:p></w:body></w:document>"#;
    let mut bytes = vec![0xff, 0xfe];
    bytes.extend(document.encode_utf16().flat_map(u16::to_le_bytes));
    let zip = make_zip(&[("word/document.xml", &bytes)]);
    assert_eq!(imported("正文.docx", &zip).unwrap(), "正文🌿");
}

#[test]
fn docx_falls_back_from_empty_choices_and_ignores_formatting_tabs_and_ruby_readings() {
    let doc = r#"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006"
        xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml"><w:body>
        <w:p><w:pPr><w:tabs><w:tab w:val="left" w:pos="480"/></w:tabs></w:pPr>
        <w:r><w:t>山色</w:t><w:tab/><w:t>月明</w:t></w:r></w:p>
        <mc:AlternateContent>
          <mc:Choice Requires="w14"><w:p><w:r><w:drawing/></w:r></w:p></mc:Choice>
          <mc:Fallback><w:p><w:r><w:t>山色如墨</w:t></w:r></w:p></mc:Fallback>
        </mc:AlternateContent>
        <w:p><w:r><w:ruby><w:rt><w:r><w:t>shān</w:t></w:r></w:rt>
        <w:rubyBase><w:r><w:t>山</w:t></w:r></w:rubyBase></w:ruby></w:r></w:p>
        </w:body></w:document>"#;
    let bytes = make_zip(&[("word/document.xml", doc.as_bytes())]);
    assert_eq!(
        imported("替代内容.docx", &bytes).unwrap(),
        "山色\t月明\n山色如墨\n山"
    );
}

fn math_docx(namespace: &str, formula: &str) -> Result<String, String> {
    let doc = format!(
        r#"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        xmlns:m="{namespace}"><w:body><w:p><w:r><w:t>算式：</w:t></w:r>{formula}
        <w:r><w:t>。</w:t></w:r></w:p></w:body></w:document>"#
    );
    imported(
        "算式.docx",
        &make_zip(&[("word/document.xml", doc.as_bytes())]),
    )
}

#[test]
fn docx_keeps_linear_equations_from_both_office_math_namespaces() {
    let formula = r"<m:oMath><m:r><m:rPr/><w:rPr/><m:t>2+</m:t></m:r>
        <m:r><m:t>3=5</m:t></m:r></m:oMath>";
    for ns in [
        "http://schemas.openxmlformats.org/officeDocument/2006/math",
        "http://purl.oclc.org/ooxml/officeDocument/math",
    ] {
        assert_eq!(math_docx(ns, formula).unwrap(), "算式：2+3=5。");
        let display = format!("<m:oMathPara><m:oMathParaPr/>{formula}{formula}</m:oMathPara>");
        assert_eq!(math_docx(ns, &display).unwrap(), "算式：2+3=5\n2+3=5。");
    }
}

#[test]
fn docx_refuses_equations_that_would_lose_structure_or_disappear() {
    let ns = "http://schemas.openxmlformats.org/officeDocument/2006/math";
    for formula in [
        "<m:oMath><m:f><m:num><m:r><m:t>1</m:t></m:r></m:num><m:den><m:r><m:t>2</m:t></m:r></m:den></m:f></m:oMath>",
        "<m:oMath><m:sSup><m:e/><m:sup/></m:sSup></m:oMath>",
        "<m:oMath/>",
    ] {
        let error = math_docx(ns, formula).unwrap_err();
        assert!(error.contains("公式") && error.contains("普通文本"));
    }
    assert!(math_docx("urn:unknown", "<m:oMath><m:r><m:t>2</m:t></m:r></m:oMath>").is_err());
}

#[test]
fn never_read_external_or_escaping_parts() {
    for value in [
        "../../x",
        "%2e%2e/%2e%2e/x",
        "https://example.invalid/a",
        "//server/book",
        r"C:\data",
        "data%3Atext",
        "%5Cfoo",
        "%00",
        "%ff",
        "%Z0",
        "",
    ] {
        assert!(part("OEBPS", value).is_err(), "{value}");
    }
    assert_eq!(
        part("OEBPS/Text", "../%E4%B9%A6.xml?no#id").unwrap(),
        "OEBPS/书.xml"
    );
    let rels = r#"<Relationships><Relationship Type="foo/officeDocument"
        Target="word/document.xml" TargetMode="External"/></Relationships>"#;
    let zip = make_zip(&[("_rels/.rels", rels.as_bytes())]);
    assert!(imported("错误.docx", &zip).unwrap_err().contains("外部"));
}

#[test]
fn bad_xml_empty_zip_unsupported_content_and_depth_have_errors() {
    assert!(imported("损坏.epub", b"not a zip").is_err());
    assert!(imported("损坏.txt", b"not a zip").is_err());
    for source in [
        "<document><body/></document>".to_owned(),
        "<document><body><p><altChunk/></p></body></document>".to_owned(),
        "<document><body></document>".to_owned(),
        r#"<!DOCTYPE document [<!ENTITY unsafe SYSTEM "file:///not-read">]><document><body><p><t>&unsafe;</t></p></body></document>"#.to_owned(),
        format!("<document><body>{}<t>正文</t>{}</body></document>", "<p>".repeat(135), "</p>".repeat(135)),
    ] {
        assert!(imported("损坏.docx", &make_zip(&[("word/document.xml",source.as_bytes())])).is_err());
    }
    let zip = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        (
            "OEBPS/book.opf",
            br#"<package><manifest/><spine><itemref idref="missing"/></spine></package>"#,
        ),
    ]);
    assert!(imported("残缺.epub", &zip).unwrap_err().contains("不存在"));
}

#[test]
fn decompression_budget_counts_repeated_reads() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("limited.epub");
    fs::write(&path, make_zip(&[("page", b"123456")])).unwrap();
    let zip = ZipArchive::new(BufReader::new(fs::File::open(path).unwrap())).unwrap();
    let mut archive = Archive { zip, remaining: 10 };
    assert_eq!(archive.read("page").unwrap(), "123456");
    assert!(archive.read("page").unwrap_err().contains("解压"));
}

#[test]
fn epub3_roundtrip_keeps_lead_all_line_endings_escaping_and_zero_chapters() {
    for text in [
        "只有普通正文。\n没有章名。\r\n",
        "卷前页🌿\r\n\r\n第一章 风起\r　甲\u{a0}乙\t <&> \"'\n\n第二章 云开\n末行",
        "第一章 起点\n尾部。\r\n\r\n",
        "\n序章\n正文一。\n第1章 到来\n正文二。\r\n番外\n最后一段。",
    ] {
        let book = parse_book(text);
        let bytes = epub(text, &book, "书名 ＆ <甲> & \"乙\"").unwrap();
        let roundtrip = imported("回读.epub", &bytes).unwrap();
        assert_eq!(roundtrip, text);
        assert_eq!(parse_book(&roundtrip), book);
    }
}

#[test]
fn epub3_metadata_nav_ncx_and_spine_targets_are_real() {
    let text = "卷前资料。\n第一卷 初开\n第一章 甲\n文甲。\n第二章 乙\n文乙。\n第三章 丙\n文丙。\n第二卷 再始\n第一章 丁\n文丁。\n第二章 戊\n文戊。\n第三章 己\n文己。";
    let mut book = parse_book(text);
    assert_eq!(book.volumes.len(), 2);
    book.volumes[0].name = "甲 & 乙 <引>".into();
    book.volumes[1].chapters[0].title = "引号 \" ' 与 &".into();
    let bytes = epub(text, &book, "测试书 & <示例>").unwrap();
    assert_eq!(&bytes[0..4], b"PK\x03\x04");
    assert_eq!(&bytes[28..30], &[0, 0]); // mimetype has no local extra field
    assert_eq!(&bytes[30..38], b"mimetype");
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert_eq!(
        zip.by_index(0).unwrap().compression(),
        CompressionMethod::Stored
    );
    assert_eq!(read(&mut zip, "mimetype"), "application/epub+zip");
    let package = read(&mut zip, "EPUB/package.opf");
    let parsed = xml(&package).unwrap();
    assert_eq!(parsed.root_element().attribute("version"), Some("3.0"));
    assert!(
        parsed
            .descendants()
            .any(|n| n.has_tag_name("title") && n.text() == Some("测试书 & <示例>"))
    );
    assert!(
        parsed
            .descendants()
            .any(|n| n.attribute("property") == Some("dcterms:modified"))
    );
    for item in parsed.descendants().filter(|n| n.has_tag_name("item")) {
        assert!(
            zip.index_for_name(&format!("EPUB/{}", item.attribute("href").unwrap()))
                .is_some()
        );
    }
    assert_eq!(
        parsed
            .descendants()
            .filter(|n| n.has_tag_name("itemref"))
            .count(),
        9
    );
    for (path, tag, key) in [
        ("EPUB/nav.xhtml", "a", "href"),
        ("EPUB/toc.ncx", "content", "src"),
    ] {
        let nav = read(&mut zip, path);
        let nav = xml(&nav).unwrap();
        let links: Vec<_> = nav.descendants().filter(|n| n.has_tag_name(tag)).collect();
        assert_eq!(links.len(), 9);
        assert_eq!(links[0].attribute(key), Some("p1.xhtml#start"));
        assert_eq!(links[1].attribute(key), Some("p2.xhtml#start"));
        for link in links {
            let (page, id) = link.attribute(key).unwrap().split_once('#').unwrap();
            let body = read(&mut zip, &format!("EPUB/{page}"));
            assert!(
                xml(&body)
                    .unwrap()
                    .descendants()
                    .any(|n| n.attribute("id") == Some(id))
            );
        }
    }
    assert_eq!(imported("两卷.epub", &bytes).unwrap(), text);
}

#[test]
fn source_gaps_duplicate_ranges_invalid_xml_and_blank_input_are_rejected() {
    let text = "第一章 测试\n正文。\n第二章 末尾\n结束。";
    let mut book = parse_book(text);
    assert!(epub(text, &book, "").is_err());
    assert!(epub("", &parse_book(""), "书名").is_err());
    assert!(epub(text, &book, "名\u{ffff}").is_err());
    for c in ['\0', '\u{1f}', '\u{fffe}'] {
        let bad = format!("正文{c}结尾");
        assert!(
            epub(&bad, &parse_book(&bad), "标题")
                .unwrap_err()
                .contains("XML")
        );
    }
    book.volumes[0].chapters[0].source.start_byte += 1;
    assert!(epub(text, &book, "标题").is_err());
    let mut book = parse_book(text);
    book.volumes[0].chapters.pop();
    assert!(epub(text, &book, "标题").is_err());
}

#[test]
fn long_unsegmented_book_uses_multiple_readable_pages() {
    let text = "　普通正文与数字 123。\r\n".repeat(21_000);
    let book = parse_book(&text);
    let bytes = epub(&text, &book, "长篇测试").unwrap();
    let zip = ZipArchive::new(Cursor::new(&bytes)).unwrap();
    assert!(zip.index_for_name("EPUB/p2.xhtml").is_some());
    assert_eq!(imported("长篇.epub", &bytes).unwrap(), text);
}

#[test]
fn xml_depth_checked_before_recursion_even_with_quoted_angle_brackets() {
    let nested = |n: usize| {
        format!(
            "{}<!-- <x> --><![CDATA[</fake>]]>{}",
            "<p title='/> >'>".repeat(n),
            "</p>".repeat(n)
        )
    };
    assert!(xml(&nested(super::MAX_DEPTH)).is_ok());
    assert!(
        xml(&nested(super::MAX_DEPTH + 1))
            .unwrap_err()
            .contains("层")
    );
    assert!(xml(&nested(2000)).unwrap_err().contains("层"));
}

#[test]
fn epub_inline_volume_and_chapter_share_a_page_with_distinct_targets() {
    let text = "卷一 第一章 甲\n文甲。\n卷一 第二章 乙\n文乙。\n卷一 第三章 丙\n文丙。\n卷二 第一章 丁\n文丁。\n卷二 第二章 戊\n文戊。\n卷二 第三章 己\n文己。";
    let book = parse_book(text);
    assert_eq!(book.volumes.len(), 2);
    let bytes = epub(text, &book, "合成测试").unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let nav = read(&mut zip, "EPUB/nav.xhtml");
    let doc = xml(&nav).unwrap();
    let links: Vec<_> = doc
        .descendants()
        .filter_map(|n| n.attribute("href"))
        .collect();
    assert!(links.ends_with(&[
        "p4.xhtml#start",
        "p4.xhtml#chapter",
        "p5.xhtml#chapter",
        "p6.xhtml#chapter"
    ]));
    assert_eq!(imported("卷章同行.epub", &bytes).unwrap(), text);
}
