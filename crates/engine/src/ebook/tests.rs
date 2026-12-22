use std::fs;
use std::io::{BufReader, Cursor, Read, Write};

use super::{Archive, epub, epub_with_progress, import, part, xml};
use crate::api::{BookMetadata, DesktopPlan, LayoutPlan};
use crate::structure::parse_book;
use zip::{CompressionMethod, ZipArchive, ZipWriter, write::SimpleFileOptions};

const CONTAINER: &str = r#"<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
    <rootfiles><rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;

const BASE_CSS: &str = r"body{line-height:1.75;margin:5%;font-family:serif}
h1{font-size:1.35em;margin:1.5em 0;text-align:center}
p,h1{white-space:pre-wrap;overflow-wrap:anywhere}p{margin:.2em 0}
.verse{text-align:center;font-style:italic}.note{font-size:.9em;margin-left:1em}
nav li{margin:.4em 0}nav a{text-decoration:none}";

const TTF_BYTES: &[u8] = b"\x00\x01\x00\x00\x00\x01\x00\x00\x00\x00\x00\x00synthetic-truetype-font";
const OTF_BYTES: &[u8] = b"OTTO\x00\x01\x00\x00\x00\x00\x00\x00synthetic-opentype-font";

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

fn read_bytes(archive: &mut ZipArchive<Cursor<&[u8]>>, path: &str) -> Vec<u8> {
    let mut bytes = Vec::new();
    archive
        .by_name(path)
        .unwrap()
        .read_to_end(&mut bytes)
        .unwrap();
    bytes
}

fn zip_names(bytes: &[u8]) -> Vec<String> {
    let zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
    zip.file_names()
        .map(|name| name.unwrap().into_owned())
        .collect()
}

fn with_plan(text: &str, plan: &DesktopPlan) -> Result<Vec<u8>, String> {
    epub_with_progress(
        text,
        &parse_book(text),
        "版式测试",
        Some(plan),
        &mut |_| Ok(()),
    )
}

fn links(text: &str, tag: &str, attribute: &str) -> Vec<String> {
    let doc = xml(text).unwrap();
    doc.descendants()
        .filter(|node| node.has_tag_name(tag))
        .filter_map(|node| node.attribute(attribute))
        .map(str::to_owned)
        .collect()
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
    assert_eq!(text, "第一章 初遇\n甲乙&丙\n丁\u{a0}戊\n&nbsp;\n图注");
    assert_eq!(parse_book(&text).chapter_count(), 1);
}

#[test]
fn epub_html4_named_entities_are_decoded_without_external_dtd() {
    let opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
        <manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/></manifest>
        <spine><itemref idref="a"/></spine></package>"#;
    let page_text = r#"<?xml version="1.0" encoding="utf-8"?>
        <!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://example.invalid/xhtml11.dtd">
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>实体</title></head>
        <body><p>A&thinsp;B &alpha; &sup2; &times; &mdash; &nbsp; &apos; &#169;</p></body></html>"#;
    let bytes = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/book.opf", opf.as_bytes()),
        ("OEBPS/a.xhtml", page_text.as_bytes()),
    ]);
    let text = imported("实体.epub", &bytes).unwrap();
    assert_eq!(text, "A\u{2009}B α ² × — \u{a0} ' ©");

    let unknown = page_text.replace("&thinsp;", "&not-a-real-entity;");
    let bytes = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/book.opf", opf.as_bytes()),
        ("OEBPS/a.xhtml", unknown.as_bytes()),
    ]);
    assert!(
        imported("未知实体.epub", &bytes)
            .unwrap_err()
            .contains("XML")
    );
}

#[test]
fn epub_styles_verified_endnotes_and_regular_verse_without_changing_text() {
    let source = concat!(
        "第一章 旧书\n正文有标记①和②。\n",
        "　　春风吹绿柳，\n　　细雨润新芽。\n",
        "　　远山含暮色，\n　　归鸟入云霞。\n",
        "①第一条注文内容说明文字\n②第二条注文内容说明文字\n",
    );
    let book = parse_book(source);
    let bytes = epub(source, &book, "版式测试").unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let page = read(&mut zip, "EPUB/p1.xhtml");
    let dom = xml(&page).unwrap();
    let verse = dom
        .descendants()
        .filter(|n| n.attribute("class") == Some("verse"))
        .count();
    let notes = dom
        .descendants()
        .filter(|n| n.attribute("class") == Some("note"))
        .count();
    assert_eq!(verse, 4);
    assert_eq!(notes, 2);
    assert!(page.contains("正文有标记①和②。"));
    assert!(page.contains("①第一条注文内容说明文字"));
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

#[test]
fn default_plan_keeps_builtin_css_entries_and_metadata() {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    let book = parse_book(text);
    let plain = epub(text, &book, "默认").unwrap();
    let explicit = with_plan(text, &DesktopPlan::default()).unwrap();
    assert_eq!(zip_names(&plain), zip_names(&explicit));
    let mut zip = ZipArchive::new(Cursor::new(explicit.as_slice())).unwrap();
    assert_eq!(read(&mut zip, "EPUB/style.css"), BASE_CSS);
    let opf = read(&mut zip, "EPUB/package.opf");
    for absent in [
        "<dc:contributor",
        "<dc:publisher",
        "<dc:subject",
        "<dc:description",
        "urn:isbn:",
    ] {
        assert!(!opf.contains(absent), "{absent}");
    }
    assert!(opf.contains("<dc:language>zh</dc:language>"));
    assert!(opf.contains("xml:lang=\"zh\""));
    assert!(!opf.contains("id=\"isbn\""));
    assert_eq!(imported("默认.epub", &explicit).unwrap(), text);
}

#[test]
fn metadata_is_escaped_and_written_in_epub3_opf() {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    let plan = DesktopPlan {
        metadata: BookMetadata {
            translator: "李 & <译>".into(),
            publisher: "出版社 \"甲\"".into(),
            isbn: "978-0-306-40615-7".into(),
            language: "zh-Hans".into(),
            subjects: vec![
                "小说 & 武侠".into(),
                "  历史  ".into(),
                String::new(),
                "小说 & 武侠".into(),
            ],
            description: "简介 <b>不解析</b> & 引号 \"。".into(),
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let opf = read(&mut zip, "EPUB/package.opf");
    let doc = xml(&opf).unwrap();
    assert_eq!(doc.root_element().attribute("version"), Some("3.0"));
    assert!(opf.contains("xml:lang=\"zh-Hans\""));
    assert!(opf.contains("李 &amp; &lt;译&gt;"));
    assert!(opf.contains("出版社 &quot;甲&quot;"));
    assert!(opf.contains("简介 &lt;b&gt;不解析&lt;/b&gt; &amp; 引号 &quot;。"));
    let values = |name: &str| -> Vec<String> {
        doc.descendants()
            .filter(|node| node.has_tag_name(name))
            .filter_map(|node| node.text().map(str::to_owned))
            .collect()
    };
    assert_eq!(values("contributor"), ["李 & <译>"]);
    assert_eq!(values("publisher"), ["出版社 \"甲\""]);
    assert_eq!(values("subject"), ["小说 & 武侠", "历史"]);
    assert_eq!(values("description"), ["简介 <b>不解析</b> & 引号 \"。"]);
    assert_eq!(values("language"), ["zh-Hans"]);
    let isbn = doc
        .descendants()
        .find(|node| node.has_tag_name("identifier") && node.attribute("id") == Some("isbn"))
        .unwrap();
    assert_eq!(isbn.text(), Some("urn:isbn:9780306406157"));
    let uid = doc
        .descendants()
        .find(|node| node.has_tag_name("identifier") && node.attribute("id") == Some("uid"))
        .unwrap();
    assert!(
        uid.text()
            .is_some_and(|value| value.starts_with("urn:sha256:"))
    );
    let role = doc
        .descendants()
        .find(|node| node.has_tag_name("meta") && node.attribute("property") == Some("role"))
        .unwrap();
    assert_eq!(role.attribute("refines"), Some("#translator"));
    assert_eq!(role.attribute("scheme"), Some("marc:relators"));
    assert_eq!(role.text(), Some("trl"));
    for page in ["EPUB/p1.xhtml", "EPUB/p2.xhtml", "EPUB/nav.xhtml"] {
        assert!(
            read(&mut zip, page).contains("xml:lang=\"zh-Hans\" lang=\"zh-Hans\""),
            "{page}"
        );
    }
    assert!(read(&mut zip, "EPUB/toc.ncx").contains("xml:lang=\"zh-Hans\""));
    assert_eq!(imported("元数据.epub", &bytes).unwrap(), text);
}

#[test]
fn isbn_10_and_13_checksums_are_accepted_and_normalized() {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    for (isbn, expected) in [
        ("0-306-40615-2", "urn:isbn:0306406152"),
        ("978 0 306 40615 7", "urn:isbn:9780306406157"),
    ] {
        let plan = DesktopPlan {
            metadata: BookMetadata {
                isbn: isbn.into(),
                ..Default::default()
            },
            ..Default::default()
        };
        let bytes = with_plan(text, &plan).unwrap();
        let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
        let opf = read(&mut zip, "EPUB/package.opf");
        assert!(opf.contains(&format!(
            "<dc:identifier id=\"isbn\">{expected}</dc:identifier>"
        )));
    }
}

#[test]
fn layout_options_append_overrides_after_the_builtin_css() {
    let text = "第一章 甲\n正文段落。\n第二章 乙\n下文。";
    let plan = DesktopPlan {
        layout: LayoutPlan {
            font_size_percent: 120,
            line_height_percent: 175,
            page_margin_tenths: 80,
            first_line_indent_tenths: 20,
            custom_css: "p{color:#222}".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert_eq!(
        read(&mut zip, "EPUB/style.css"),
        format!(
            "{BASE_CSS}\nbody{{font-size:120%;line-height:1.75;margin:8em}}\np{{text-indent:2em}}\np{{color:#222}}"
        )
    );
    assert_eq!(imported("版式.epub", &bytes).unwrap(), text);
}

#[test]
fn layout_values_accept_partial_settings_and_format_units() {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    let cases = [
        (
            LayoutPlan {
                font_size_percent: 90,
                ..Default::default()
            },
            "body{font-size:90%}",
        ),
        (
            LayoutPlan {
                line_height_percent: 200,
                ..Default::default()
            },
            "body{line-height:2}",
        ),
        (
            LayoutPlan {
                line_height_percent: 125,
                ..Default::default()
            },
            "body{line-height:1.25}",
        ),
        (
            LayoutPlan {
                page_margin_tenths: 5,
                ..Default::default()
            },
            "body{margin:0.5em}",
        ),
        (
            LayoutPlan {
                first_line_indent_tenths: 25,
                ..Default::default()
            },
            "p{text-indent:2.5em}",
        ),
        (
            LayoutPlan {
                custom_css: "p{background:url(data:image/png;base64,AA==)}".into(),
                ..Default::default()
            },
            "p{background:url(data:image/png;base64,AA==)}",
        ),
    ];
    for (layout, expected) in cases {
        let plan = DesktopPlan {
            layout,
            ..Default::default()
        };
        let bytes = with_plan(text, &plan).unwrap();
        let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
        assert_eq!(
            read(&mut zip, "EPUB/style.css"),
            format!("{BASE_CSS}\n{expected}")
        );
    }
    let bounds = DesktopPlan {
        layout: LayoutPlan {
            font_size_percent: 300,
            line_height_percent: 100,
            page_margin_tenths: 200,
            first_line_indent_tenths: 100,
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &bounds).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert_eq!(
        read(&mut zip, "EPUB/style.css"),
        format!(
            "{BASE_CSS}\nbody{{font-size:300%;line-height:1;margin:20em}}\np{{text-indent:10em}}"
        )
    );
}

#[test]
fn embedded_fonts_are_checked_embedded_and_referenced_from_css() {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    for (name, input_extension, file_extension, bytes, media, format) in [
        (
            "净书阁黑体",
            "TTF",
            "ttf",
            TTF_BYTES,
            "font/ttf",
            "truetype",
        ),
        (
            "净书阁宋体",
            ".otf",
            "otf",
            OTF_BYTES,
            "font/otf",
            "opentype",
        ),
    ] {
        let plan = DesktopPlan {
            layout: LayoutPlan {
                font_name: name.into(),
                font_bytes: bytes.to_vec(),
                font_extension: input_extension.into(),
                ..Default::default()
            },
            ..Default::default()
        };
        let epub_bytes = with_plan(text, &plan).unwrap();
        let mut zip = ZipArchive::new(Cursor::new(epub_bytes.as_slice())).unwrap();
        assert_eq!(
            read(&mut zip, "EPUB/style.css"),
            format!(
                "{BASE_CSS}\n@font-face{{font-family:\"{name}\";src:url(\"fonts/font.{file_extension}\") format(\"{format}\");font-weight:normal;font-style:normal}}\nbody{{font-family:\"{name}\",serif}}"
            )
        );
        let opf = read(&mut zip, "EPUB/package.opf");
        assert!(opf.contains(&format!(
            "<item id=\"font\" href=\"fonts/font.{file_extension}\" media-type=\"{media}\"/>"
        )));
        assert!(
            opf.contains(
                r#"<item id="font-license" href="fonts/OFL.txt" media-type="text/plain"/>"#
            )
        );
        assert_eq!(
            read_bytes(&mut zip, &format!("EPUB/fonts/font.{file_extension}")),
            bytes
        );
        let ofl = read(&mut zip, "EPUB/fonts/OFL.txt");
        assert!(ofl.contains("SIL OPEN FONT LICENSE Version 1.1"));
        assert!(ofl.contains("净书阁宋体"));
        assert!(ofl.contains("净书阁黑体"));
        assert!(!ofl.contains("沿用原字体名"));
        assert_eq!(imported("字体.epub", &epub_bytes).unwrap(), text);
    }
}

#[test]
fn font_name_without_bytes_only_selects_a_family() {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    let plan = DesktopPlan {
        layout: LayoutPlan {
            font_name: "Microsoft YaHei UI".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert_eq!(
        read(&mut zip, "EPUB/style.css"),
        format!("{BASE_CSS}\nbody{{font-family:\"Microsoft YaHei UI\",serif}}")
    );
    assert!(zip.index_for_name("EPUB/fonts/font.ttf").is_none());
    assert!(zip.index_for_name("EPUB/fonts/font.otf").is_none());
    assert!(zip.index_for_name("EPUB/fonts/OFL.txt").is_none());
    assert!(!read(&mut zip, "EPUB/package.opf").contains("id=\"font\""));
}

#[test]
fn toc_page_leads_the_spine_and_keeps_nav_and_roundtrip_intact() {
    let text = "卷前资料。\n第一卷 初开\n第一章 甲\n文甲。\n第二章 乙\n文乙。\n第三章 丙\n文丙。\n第二卷 再始\n第一章 丁\n文丁。\n第二章 戊\n文戊。\n第三章 己\n文己。";
    let plan = DesktopPlan {
        layout: LayoutPlan {
            toc_page: true,
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert_eq!(read(&mut zip, "EPUB/style.css"), BASE_CSS);
    let toc = read(&mut zip, "EPUB/p1.xhtml");
    assert!(toc.contains("<h1>目录</h1>"));
    assert!(toc.contains("<nav class=\"toc-page\">"));
    assert!(toc.contains("第一卷 初开"));
    assert!(toc.contains("第二卷 再始"));
    assert!(toc.contains("1　甲"));
    let toc_links = links(&toc, "a", "href");
    let nav = read(&mut zip, "EPUB/nav.xhtml");
    let nav_links = links(&nav, "a", "href");
    let ncx = read(&mut zip, "EPUB/toc.ncx");
    let ncx_links = links(&ncx, "content", "src");
    assert_eq!(toc_links, nav_links);
    assert_eq!(toc_links, ncx_links);
    assert_eq!(
        toc_links.first().map(String::as_str),
        Some("p2.xhtml#start")
    );
    assert!(
        toc_links.iter().all(|link| !link.starts_with("p1.xhtml")),
        "the body table of contents is not one of its own targets"
    );
    for link in &toc_links {
        let (page, id) = link.split_once('#').unwrap();
        let body = read(&mut zip, &format!("EPUB/{page}"));
        assert!(
            xml(&body)
                .unwrap()
                .descendants()
                .any(|node| node.attribute("id") == Some(id)),
            "{link}"
        );
    }
    let opf = read(&mut zip, "EPUB/package.opf");
    let opf_doc = xml(&opf).unwrap();
    let spine: Vec<String> = opf_doc
        .descendants()
        .filter(|node| node.has_tag_name("itemref"))
        .filter_map(|node| node.attribute("idref"))
        .map(str::to_owned)
        .collect();
    let manifest: Vec<(String, String)> = opf_doc
        .descendants()
        .filter(|node| node.has_tag_name("item"))
        .filter_map(|node| {
            Some((
                node.attribute("id")?.to_owned(),
                node.attribute("href")?.to_owned(),
            ))
        })
        .collect();
    assert_eq!(spine.first().map(String::as_str), Some("p1"));
    assert!(spine.len() > 1);
    assert!(
        manifest
            .iter()
            .any(|(id, href)| id == "p1" && href == "p1.xhtml")
    );
    for idref in &spine {
        assert!(
            manifest.iter().any(|(id, _)| id == idref),
            "spine idref {idref}"
        );
    }
    for (_, href) in &manifest {
        assert!(
            zip.index_for_name(&format!("EPUB/{href}")).is_some(),
            "missing manifest item {href}"
        );
    }
}

#[test]
fn toc_page_keeps_body_roundtrip_and_stays_opt_in() {
    let text = "卷前资料。\n第一卷 初开\n第一章 甲\n文甲。\n第二章 乙\n文乙。\n第三章 丙\n文丙。\n第二卷 再始\n第一章 丁\n文丁。\n第二章 戊\n文戊。\n第三章 己\n文己。";
    let plan = DesktopPlan {
        layout: LayoutPlan {
            toc_page: true,
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    // The importer skips navigation markup, so the readable TOC page does not
    // change the extracted body text on reimport.
    assert_eq!(imported("目录页.epub", &bytes).unwrap(), text);
    let default_bytes = with_plan(text, &DesktopPlan::default()).unwrap();
    let mut default_zip = ZipArchive::new(Cursor::new(default_bytes.as_slice())).unwrap();
    assert!(!read(&mut default_zip, "EPUB/p1.xhtml").contains("目录"));
}

fn plan_error(plan: &DesktopPlan) -> String {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    let error = with_plan(text, plan).unwrap_err();
    assert!(
        !error.contains("正文。") && !error.contains("第一章"),
        "manuscript text leaked into error: {error}"
    );
    error
}

#[test]
fn invalid_metadata_is_rejected_with_clear_errors() {
    let with = |metadata: BookMetadata| DesktopPlan {
        metadata,
        ..Default::default()
    };
    assert!(
        plan_error(&with(BookMetadata {
            translator: "甲\u{1}乙".into(),
            ..Default::default()
        }))
        .contains("XML")
    );
    assert!(
        plan_error(&with(BookMetadata {
            publisher: "a".repeat(1025),
            ..Default::default()
        }))
        .contains("1024")
    );
    assert!(
        plan_error(&with(BookMetadata {
            description: "字".repeat(2731),
            ..Default::default()
        }))
        .contains("8192")
    );
    assert!(
        plan_error(&with(BookMetadata {
            subjects: vec!["a".repeat(257)],
            ..Default::default()
        }))
        .contains("256")
    );
    assert!(
        plan_error(&with(BookMetadata {
            subjects: (0..65).map(|i| format!("分类{i}")).collect(),
            ..Default::default()
        }))
        .contains("64")
    );
    for language in ["zh_CN", "中文", "a", "zh-cn-"] {
        assert!(
            plan_error(&with(BookMetadata {
                language: language.into(),
                ..Default::default()
            }))
            .contains("BCP 47"),
            "{language}"
        );
    }
    for isbn in ["9780306406158", "0306406153", "12345", "978-0-306-40615-7X"] {
        assert!(
            plan_error(&with(BookMetadata {
                isbn: isbn.into(),
                ..Default::default()
            }))
            .contains("ISBN"),
            "{isbn}"
        );
    }
    assert!(
        plan_error(&with(BookMetadata {
            isbn: "978O306406157".into(),
            ..Default::default()
        }))
        .contains("ISBN")
    );
}

#[test]
#[allow(clippy::too_many_lines)]
fn invalid_layout_css_and_fonts_are_rejected() {
    let with = |layout: LayoutPlan| DesktopPlan {
        layout,
        ..Default::default()
    };
    for (layout, needle) in [
        (
            LayoutPlan {
                font_size_percent: 49,
                ..Default::default()
            },
            "字号",
        ),
        (
            LayoutPlan {
                font_size_percent: 301,
                ..Default::default()
            },
            "字号",
        ),
        (
            LayoutPlan {
                line_height_percent: 99,
                ..Default::default()
            },
            "行高",
        ),
        (
            LayoutPlan {
                line_height_percent: 301,
                ..Default::default()
            },
            "行高",
        ),
        (
            LayoutPlan {
                page_margin_tenths: 201,
                ..Default::default()
            },
            "页边距",
        ),
        (
            LayoutPlan {
                first_line_indent_tenths: 101,
                ..Default::default()
            },
            "首行缩进",
        ),
        (
            LayoutPlan {
                custom_css: "a".repeat(64 * 1024 + 1),
                ..Default::default()
            },
            "64 KiB",
        ),
        (
            LayoutPlan {
                custom_css: "p{color:red}\u{0}".into(),
                ..Default::default()
            },
            "自定义 CSS",
        ),
        (
            LayoutPlan {
                custom_css: "@import url(theme.css);".into(),
                ..Default::default()
            },
            "@import",
        ),
        (
            LayoutPlan {
                custom_css: "p{background:url(https://example.invalid/x.png)}".into(),
                ..Default::default()
            },
            "外部链接",
        ),
        (
            LayoutPlan {
                custom_css: "p{background:url('//example.invalid/x.png')}".into(),
                ..Default::default()
            },
            "外部链接",
        ),
        (
            LayoutPlan {
                custom_css: r"@\69mport url(theme.css);".into(),
                ..Default::default()
            },
            "@import",
        ),
        (
            LayoutPlan {
                custom_css: r"p{background:u\72l(\68 ttps://example.invalid/x.png)}".into(),
                ..Default::default()
            },
            "外部链接",
        ),
        (
            LayoutPlan {
                custom_css: r"p{background:url(\2f \2f example.invalid/x.png)}".into(),
                ..Default::default()
            },
            "外部链接",
        ),
    ] {
        let error = plan_error(&with(layout));
        assert!(error.contains(needle), "{error}");
    }
}

#[test]
fn long_trailing_note_runs_do_not_overflow_the_note_mask() {
    let text = format!("第一章 注释\n{}", "① 注释内容超过八个字。\n".repeat(63));
    let bytes = with_plan(&text, &DesktopPlan::default()).unwrap();
    assert!(bytes.len() > 100);
}

#[test]
fn invalid_png_cover_bytes_are_rejected() {
    let with = |bytes: Vec<u8>| DesktopPlan {
        cover_png: bytes,
        ..Default::default()
    };
    assert!(plan_error(&with(b"\x89PNG\r\n\x1a\n".to_vec())).contains("PNG"));
    let valid = b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x01\0\0\0\x01\x08\x04\0\0\0\xb5\x1c\x0c\x02\0\0\0\x0bIDATx\xdac\x64\xf8\x0f\0\x01\x05\x01\x01\x27\x18\xe3\x66\0\0\0\0IEND\xaeB\x60\x82".to_vec();
    let mut broken_crc = valid.clone();
    broken_crc[30] ^= 0xff;
    assert!(plan_error(&with(broken_crc)).contains("PNG"));
    let mut truncated = valid.clone();
    truncated.truncate(valid.len() - 5);
    assert!(plan_error(&with(truncated)).contains("PNG"));
    let mut huge_header = valid.clone();
    huge_header[16..20].copy_from_slice(&20_000_u32.to_be_bytes());
    // Recompute the IHDR CRC is not needed if it is rejected as invalid anyway.
    assert!(plan_error(&with(huge_header)).contains("PNG"));
}

#[test]
fn reader_layout_modes_emit_inline_markup_and_modern_css() {
    let text = "第一章 甲\n　　正文一。\n\n第二章 乙\n文乙。";
    let standard = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "standard".into(),
            first_line_indent_tenths: 20,
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &standard).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let css = read(&mut zip, "EPUB/style.css");
    assert!(css.contains(
        "p{white-space:normal;overflow-wrap:break-word;word-break:normal;line-break:strict"
    ));
    assert!(!css.contains("pre-wrap"));
    assert!(!css.contains("text-indent"));
    let page = read(&mut zip, "EPUB/p1.xhtml");
    assert!(page.contains(
        r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops""#
    ));
    assert!(page.contains(r#"<body id="start" data-jsg-lines="1" style="text-align:justify">"#));
    assert!(page.contains(
        r#"<h1 id="chapter" style="text-align:center;white-space:normal" data-eol="n">第一章 甲</h1>"#
    ));
    assert!(page.contains(
        r#"<p style="text-align:justify;text-justify:inter-ideograph;white-space:normal;word-break:normal;line-break:strict" data-eol="n">　　正文一。</p>"#
    ));
    assert!(page.contains(
        r#"<p style="text-align:justify;text-justify:inter-ideograph;white-space:normal;word-break:normal;line-break:strict" data-eol="n"><br/></p>"#
    ));

    let no_indent = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "no-indent".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &no_indent).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let page = read(&mut zip, "EPUB/p1.xhtml");
    assert!(page.contains(">正文一。</p>"));
    assert!(!page.contains(">　　正文一。</p>"));

    let preserve = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "preserve".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &preserve).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert_eq!(read(&mut zip, "EPUB/style.css"), BASE_CSS);
    assert!(read(&mut zip, "EPUB/p1.xhtml").contains(r#"<p data-eol="n">"#));

    let bad = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "unknown".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    assert!(plan_error(&bad).contains("阅读排版"));
}

#[test]
fn indent_css_layout_writes_inline_text_indent_without_full_width_spaces() {
    let text = "第一章 甲\n正文一。\n正文二。";
    let plan = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "indent-css".into(),
            merge_lines: true,
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert!(read(&mut zip, "EPUB/style.css").contains("p{text-indent:2em}"));
    let page = read(&mut zip, "EPUB/p1.xhtml");
    assert!(page.contains(r#"style="text-indent:2em;text-align:justify;"#));
    assert!(page.contains(">正文一。</p>"));
    assert!(page.contains(">正文二。</p>"));
    assert!(!page.contains(">　　正文一。</p>"));
}

#[test]
fn modern_layout_writes_dedicated_part_pages_and_roundtrips() {
    let text = "卷前资料。\n第一卷 初开\n第一章 甲\n文甲。\n第二章 乙\n文乙。\n第三章 丙\n文丙。\n第二卷 再始\n第一章 丁\n文丁。\n第二章 戊\n文戊。\n第三章 己\n文己。";
    let plan = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "standard".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let names: Vec<String> = zip
        .file_names()
        .map(|name| name.unwrap().into_owned())
        .filter(|name| {
            name.starts_with("EPUB/p")
                && std::path::Path::new(name)
                    .extension()
                    .is_some_and(|ext| ext.eq_ignore_ascii_case("xhtml"))
        })
        .collect();
    let mut part_pages = 0;
    let mut part_titles = 0;
    let mut part_body_pages = 0;
    for name in &names {
        let page = read(&mut zip, name);
        if page.contains(r#"epub:type="part""#) {
            part_pages += 1;
        }
        if page.contains(r#"data-jsg-skip="1""#) && page.contains(r#"epub:type="part""#) {
            part_titles += 1;
        }
        if page.contains(r#"data-jsg-lines="1""#) && page.contains(r#"epub:type="part""#) {
            part_body_pages += 1;
        }
    }
    assert_eq!(part_pages, 2);
    assert_eq!(part_body_pages + part_titles, 2);
    let nav = read(&mut zip, "EPUB/nav.xhtml");
    for href in links(&nav, "a", "href") {
        let (page, id) = href.split_once('#').unwrap();
        let body = read(&mut zip, &format!("EPUB/{page}"));
        let doc = xml(&body).unwrap();
        assert!(
            doc.descendants()
                .any(|node| node.attribute("id") == Some(id)),
            "{href}"
        );
    }
    assert!(
        imported("现代.epub", &bytes)
            .unwrap()
            .contains("第一卷 初开")
    );
    let no_indent = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "no-indent".into(),
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &no_indent).unwrap();
    assert_eq!(imported("现代无缩进.epub", &bytes).unwrap(), text);
}

#[test]
fn merged_lines_join_soft_wraps_and_split_at_blank_lines() {
    let text = "第一章 甲\n第一行\n第二行\n\n第三行 English\nwords here\n第二章 乙\n文乙。";
    let plan = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "standard".into(),
            merge_lines: true,
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let page = read(&mut zip, "EPUB/p1.xhtml");
    assert!(page.contains(">　　第一行第二行</p>"));
    assert!(page.contains(">　　第三行 English words here</p>"));
    assert!(!page.contains("<br/>"));
}

#[test]
fn merged_lines_keep_paragraphs_when_source_has_no_blank_lines() {
    let text = "第一章 甲\n第一段。\n第二段！\n第三段”\n第二章 乙\n文乙。";
    let plan = DesktopPlan {
        layout: LayoutPlan {
            reader_layout: "standard".into(),
            merge_lines: true,
            ..Default::default()
        },
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let page = read(&mut zip, "EPUB/p1.xhtml");
    assert!(page.contains(">　　第一段。</p>"));
    assert!(page.contains(">　　第二段！</p>"));
    assert!(page.contains(">　　第三段”</p>"));
    assert!(!page.contains("第一段。第二段"));
}

#[test]
fn refresh_identifier_changes_uid_between_exports() {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    let uid = |bytes: &[u8]| {
        let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
        let opf = read(&mut zip, "EPUB/package.opf");
        let doc = xml(&opf).unwrap();
        doc.descendants()
            .find(|node| node.has_tag_name("identifier") && node.attribute("id") == Some("uid"))
            .and_then(|node| node.text())
            .unwrap()
            .to_owned()
    };
    let plain = with_plan(text, &DesktopPlan::default()).unwrap();
    let plain_uid = uid(&plain);
    assert!(plain_uid.starts_with("urn:sha256:"));
    let refresh = DesktopPlan {
        layout: LayoutPlan {
            refresh_identifier: true,
            ..Default::default()
        },
        ..Default::default()
    };
    let first = with_plan(text, &refresh).unwrap();
    let second = with_plan(text, &refresh).unwrap();
    let a = uid(&first);
    let b = uid(&second);
    assert!(a.starts_with("urn:sha256:"));
    assert_ne!(a, b);
    assert_ne!(a, plain_uid);
    assert_ne!(b, plain_uid);
}

#[test]
fn cover_page_and_meta_are_written_without_affecting_roundtrip() {
    let text = "第一章 甲\n正文。\n第二章 乙\n下文。";
    let png = b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x01\0\0\0\x01\x08\x04\0\0\0\xb5\x1c\x0c\x02\0\0\0\x0bIDATx\xdac\x64\xf8\x0f\0\x01\x05\x01\x01\x27\x18\xe3\x66\0\0\0\0IEND\xaeB\x60\x82";
    let plan = DesktopPlan {
        cover_png: png.to_vec(),
        ..Default::default()
    };
    let bytes = with_plan(text, &plan).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    let opf = read(&mut zip, "EPUB/package.opf");
    assert!(opf.contains(r#"<meta name="cover" content="cover-image"/>"#));
    assert!(opf.contains(
        r#"<item id="cover-page" href="cover.xhtml" media-type="application/xhtml+xml"/>"#
    ));
    assert!(opf.contains(r#"<spine toc="ncx"><itemref idref="cover-page"/>"#));
    let cover = read(&mut zip, "EPUB/cover.xhtml");
    assert!(cover.contains(r#"data-jsg-skip="1""#));
    assert!(cover.contains(r#"<img src="cover.png""#));
    assert_eq!(imported("封面.epub", &bytes).unwrap(), text);
}

#[test]
fn invalid_fonts_are_rejected() {
    let with = |name: &str, bytes: Vec<u8>, extension: &str| DesktopPlan {
        layout: LayoutPlan {
            font_name: name.into(),
            font_bytes: bytes,
            font_extension: extension.into(),
            ..Default::default()
        },
        ..Default::default()
    };
    assert!(plan_error(&with("坏字体", b"not a font file".to_vec(), "ttf")).contains("TTF"));
    assert!(plan_error(&with("坏字体", OTF_BYTES.to_vec(), "ttf")).contains("TTF"));
    assert!(plan_error(&with("坏字体", TTF_BYTES.to_vec(), "woff")).contains("ttf"));
    assert!(plan_error(&with("坏字体", TTF_BYTES.to_vec(), "ttf/../../x")).contains("ttf"));
    assert!(plan_error(&with("", TTF_BYTES.to_vec(), "ttf")).contains("字体名称"));
    assert!(
        plan_error(&with("x\"};body{color:red", TTF_BYTES.to_vec(), "ttf")).contains("字体名称")
    );
    assert!(plan_error(&with(&"a".repeat(129), TTF_BYTES.to_vec(), "ttf")).contains("128"));
    assert!(plan_error(&with("坏字体", TTF_BYTES.to_vec(), "")).contains("扩展名"));
    assert!(plan_error(&with("坏字体", b"\x00\x01".to_vec(), "ttf")).contains("过短"));
    assert!(
        plan_error(&with(
            "坏字体",
            b"\x00\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00".to_vec(),
            "ttf"
        ))
        .contains("文件头")
    );
    let mut huge = vec![0u8; 32 * 1024 * 1024 + 1];
    huge[..12].copy_from_slice(&[0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    assert!(plan_error(&with("大字体", huge, "ttf")).contains("32 MiB"));
}

#[test]
fn docx_imports_properties_heading_levels_images_and_notes() {
    let doc = r#"<w:document xmlns:w="urn:word"><w:body>
    <w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>初春</w:t></w:r></w:p>
    <w:p><w:r><w:t>风吹过。</w:t><w:drawing><w:blip/></w:drawing><w:footnoteReference w:id="1"/></w:r></w:p>
    <w:p><w:pPr><w:outlineLvl w:val="1"/></w:pPr><w:r><w:t>秋日</w:t></w:r></w:p>
    </w:body></w:document>"#;
    let core = "<properties><title>合成样书</title><creator>合成作者</creator></properties>";
    let notes = r#"<w:footnotes xmlns:w="urn:word"><w:footnote w:id="1"><w:p><w:r><w:t>注释文字。</w:t></w:r></w:p></w:footnote></w:footnotes>"#;
    let bytes = make_zip(&[
        ("docProps/core.xml", core.as_bytes()),
        ("word/document.xml", doc.as_bytes()),
        ("word/footnotes.xml", notes.as_bytes()),
    ]);
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("synthetic.docx");
    fs::write(&path, bytes).unwrap();
    let (text, _, info) = super::import_checked(&path).unwrap();
    assert_eq!(info.title.as_deref(), Some("合成样书"));
    assert_eq!(info.author.as_deref(), Some("合成作者"));
    assert_eq!(
        text,
        "第1章 初春\n风吹过。〔插图〕〔注1〕\n第2章 秋日\n〔注1〕注释文字。"
    );
}

#[test]
fn epub_navigation_supplies_a_missing_heading_and_ignores_non_text_spine() {
    let container = r#"<container><rootfiles><rootfile full-path="other.xml"/><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;
    let opf = r#"<package><manifest><item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
    <item id="pic" href="pic.png" media-type="image/png"/><item id="page" href="page.xhtml" media-type="application/xhtml+xml"/></manifest>
    <spine><itemref idref="pic"/><itemref idref="page"/></spine></package>"#;
    let nav =
        r#"<html><body><nav><ol><li><a href="page.xhtml">春雨</a></li></ol></nav></body></html>"#;
    let page = "<html><body><p>雨后初晴。</p><img src=\"pic.png\"/></body></html>";
    let bytes = make_zip(&[
        ("META-INF/container.xml", container.as_bytes()),
        ("book.opf", opf.as_bytes()),
        ("nav.xhtml", nav.as_bytes()),
        ("page.xhtml", page.as_bytes()),
    ]);
    assert_eq!(
        imported("test.epub", &bytes).unwrap(),
        "第1章 春雨\n雨后初晴。\n〔插图〕"
    );
}

#[test]
fn imported_nav_resolves_several_targets_in_one_spine_item() {
    let opf = r#"<package><manifest><item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
    <item id="page" href="page.xhtml" media-type="application/xhtml+xml"/></manifest>
    <spine><itemref idref="page"/></spine></package>"#;
    let nav = r#"<html><body><nav><ol><li><a href="page.xhtml#a">春雨</a></li><li><a href="page.xhtml#b">夏日</a></li></ol></nav></body></html>"#;
    let page = r#"<html><body><h2 id="a">春雨</h2><p>合成段落一。</p><h2 id="b">夏日</h2><p>合成段落二。</p></body></html>"#;
    let bytes = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/book.opf", opf.as_bytes()),
        ("OEBPS/nav.xhtml", nav.as_bytes()),
        ("OEBPS/page.xhtml", page.as_bytes()),
    ]);
    assert_eq!(
        imported("test.epub", &bytes).unwrap(),
        "第1章 春雨\n合成段落一。\n第2章 夏日\n合成段落二。"
    );
}
