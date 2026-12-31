mod common;

use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::io::{Cursor, Read, Write};
use std::path::{Path, PathBuf};

use common::{Fixture, json};
use serde_json::Value;
use zip::ZipArchive;

const RED_PNG: &[u8] = b"\x89\x50\x4e\x47\x0d\x0a\x1a\x0a\x00\x00\x00\x0d\x49\x48\x44\x52\x00\x00\x00\x02\x00\x00\x00\x02\x08\x02\x00\x00\x00\xfd\xd4\x9a\x73\x00\x00\x00\x10\x49\x44\x41\x54\x78\xda\x63\xb8\x23\x27\x07\x44\x0c\x10\x0a\x00\x21\xa6\x04\x61\xa7\x1b\xd3\x86\x00\x00\x00\x00\x49\x45\x4e\x44\xae\x42\x60\x82";
const BLUE_PNG: &[u8] = b"\x89\x50\x4e\x47\x0d\x0a\x1a\x0a\x00\x00\x00\x0d\x49\x48\x44\x52\x00\x00\x00\x02\x00\x00\x00\x02\x08\x02\x00\x00\x00\xfd\xd4\x9a\x73\x00\x00\x00\x10\x49\x44\x41\x54\x78\xda\x63\x90\xb3\xb9\x03\x44\x0c\x10\x0a\x00\x1e\xfe\x04\xd9\xaf\x6e\x1f\x6b\x00\x00\x00\x00\x49\x45\x4e\x44\xae\x42\x60\x82";
const REAL_JPG: &[u8] = b"\xFF\xD8\xFF\xE0\x00\x10\x4A\x46\x49\x46\x00\x01\x01\x01\x00\x60\x00\x60\x00\x00\xFF\xDB\x00\x43\x00\x03\x02\x02\x03\x02\x02\x03\x03\x03\x03\x04\x03\x03\x04\x05\x08\x05\x05\x04\x04\x05\x0A\x07\x07\x06\x08\x0C\x0A\x0C\x0C\x0B\x0A\x0B\x0B\x0D\x0E\x12\x10\x0D\x0E\x11\x0E\x0B\x0B\x10\x16\x10\x11\x13\x14\x15\x15\x15\x0C\x0F\x17\x18\x16\x14\x18\x12\x14\x15\x14\xFF\xDB\x00\x43\x01\x03\x04\x04\x05\x04\x05\x09\x05\x05\x09\x14\x0D\x0B\x0D\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\x14\xFF\xC0\x00\x11\x08\x00\x02\x00\x02\x03\x01\x22\x00\x02\x11\x01\x03\x11\x01\xFF\xC4\x00\x1F\x00\x00\x01\x05\x01\x01\x01\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0A\x0B\xFF\xC4\x00\xB5\x10\x00\x02\x01\x03\x03\x02\x04\x03\x05\x05\x04\x04\x00\x00\x01\x7D\x01\x02\x03\x00\x04\x11\x05\x12\x21\x31\x41\x06\x13\x51\x61\x07\x22\x71\x14\x32\x81\x91\xA1\x08\x23\x42\xB1\xC1\x15\x52\xD1\xF0\x24\x33\x62\x72\x82\x09\x0A\x16\x17\x18\x19\x1A\x25\x26\x27\x28\x29\x2A\x34\x35\x36\x37\x38\x39\x3A\x43\x44\x45\x46\x47\x48\x49\x4A\x53\x54\x55\x56\x57\x58\x59\x5A\x63\x64\x65\x66\x67\x68\x69\x6A\x73\x74\x75\x76\x77\x78\x79\x7A\x83\x84\x85\x86\x87\x88\x89\x8A\x92\x93\x94\x95\x96\x97\x98\x99\x9A\xA2\xA3\xA4\xA5\xA6\xA7\xA8\xA9\xAA\xB2\xB3\xB4\xB5\xB6\xB7\xB8\xB9\xBA\xC2\xC3\xC4\xC5\xC6\xC7\xC8\xC9\xCA\xD2\xD3\xD4\xD5\xD6\xD7\xD8\xD9\xDA\xE1\xE2\xE3\xE4\xE5\xE6\xE7\xE8\xE9\xEA\xF1\xF2\xF3\xF4\xF5\xF6\xF7\xF8\xF9\xFA\xFF\xC4\x00\x1F\x01\x00\x03\x01\x01\x01\x01\x01\x01\x01\x01\x01\x00\x00\x00\x00\x00\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0A\x0B\xFF\xC4\x00\xB5\x11\x00\x02\x01\x02\x04\x04\x03\x04\x07\x05\x04\x04\x00\x01\x02\x77\x00\x01\x02\x03\x11\x04\x05\x21\x31\x06\x12\x41\x51\x07\x61\x71\x13\x22\x32\x81\x08\x14\x42\x91\xA1\xB1\xC1\x09\x23\x33\x52\xF0\x15\x62\x72\xD1\x0A\x16\x24\x34\xE1\x25\xF1\x17\x18\x19\x1A\x26\x27\x28\x29\x2A\x35\x36\x37\x38\x39\x3A\x43\x44\x45\x46\x47\x48\x49\x4A\x53\x54\x55\x56\x57\x58\x59\x5A\x63\x64\x65\x66\x67\x68\x69\x6A\x73\x74\x75\x76\x77\x78\x79\x7A\x82\x83\x84\x85\x86\x87\x88\x89\x8A\x92\x93\x94\x95\x96\x97\x98\x99\x9A\xA2\xA3\xA4\xA5\xA6\xA7\xA8\xA9\xAA\xB2\xB3\xB4\xB5\xB6\xB7\xB8\xB9\xBA\xC2\xC3\xC4\xC5\xC6\xC7\xC8\xC9\xCA\xD2\xD3\xD4\xD5\xD6\xD7\xD8\xD9\xDA\xE2\xE3\xE4\xE5\xE6\xE7\xE8\xE9\xEA\xF2\xF3\xF4\xF5\xF6\xF7\xF8\xF9\xFA\xFF\xDA\x00\x0C\x03\x01\x00\x02\x11\x03\x11\x00\x3F\x00\xFC\xE8\xB4\xB4\x82\xF6\xD6\x1B\x8B\x88\x63\x9E\x79\x51\x64\x92\x59\x50\x33\x3B\x11\x92\xC4\x9E\x49\x27\x9C\xD1\x45\x15\xFD\x37\x80\xFF\x00\x74\xA3\xFE\x18\xFE\x48\xF3\xF1\xBF\xEF\x55\x7F\xC4\xFF\x00\x33\xFF\xD9";

fn has_ext(name: &str, ext: &str) -> bool {
    Path::new(name)
        .extension()
        .is_some_and(|value| value.eq_ignore_ascii_case(ext))
}

fn write_zip(entries: &[(&str, &[u8])]) -> Vec<u8> {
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

fn docx_zip(body_xml: &str, extra: &[(&str, &[u8])]) -> Vec<u8> {
    let doc = format!(
        r#"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math"><w:body>{body_xml}</w:body></w:document>"#
    );
    let mut entries: Vec<(&str, &[u8])> = vec![("word/document.xml", doc.as_bytes())];
    entries.extend_from_slice(extra);
    write_zip(&entries)
}

fn wp(inner: &str) -> String {
    format!("<w:p>{inner}</w:p>")
}

fn wr(text: &str) -> String {
    format!(r#"<w:r><w:t xml:space="preserve">{text}</w:t></w:r>"#)
}

fn pic(rid: &str, docpr: &str) -> String {
    format!(
        r#"<w:r><w:drawing><wp:inline><wp:docPr id="5" {docpr}/><a:graphic><a:graphicData><pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:blipFill><a:blip r:embed="{rid}"/></pic:blipFill></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>"#
    )
}

#[allow(clippy::too_many_lines)]
fn write_rich_docx(fixture: &mut Fixture, name: &str) -> PathBuf {
    let core = r#"<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/">
      <dc:title>合成 DOCX 书名</dc:title><dc:creator>合成 DOCX 作者</dc:creator><dc:publisher>合成出版社</dc:publisher>
      <dc:language>zh-TW</dc:language><dc:subject>合成主题</dc:subject><dc:description>合成简介正文。</dc:description>
      <dc:identifier>9787115428028</dc:identifier>
    </cp:coreProperties>"#;
    let rels = r#"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
      <Relationship Id="rIdPng" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/my pic.png"/>
      <Relationship Id="rIdJpg" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/pic.jpg"/>
      <Relationship Id="rExt" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="https://example.invalid/page" TargetMode="External"/>
    </Relationships>"#;
    let numbering = r#"<w:numbering xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
      <w:abstractNum w:abstractNumId="10"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/></w:lvl><w:lvl w:ilvl="1"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum>
      <w:abstractNum w:abstractNumId="20"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl></w:abstractNum>
      <w:num w:numId="1"><w:abstractNumId w:val="10"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="20"/></w:num>
    </w:numbering>"#;
    let footnotes = r#"<w:footnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
      <w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:t>分隔线忽略</w:t></w:r></w:p></w:footnote>
      <w:footnote w:id="7"><w:p><w:r><w:t>第一条脚注正文内容用于回跳测试。</w:t></w:r></w:p></w:footnote>
    </w:footnotes>"#;
    let endnotes = r#"<w:endnotes xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
      <w:endnote w:id="9"><w:p><w:r><w:t>第九条尾注正文内容用于回跳测试。</w:t></w:r></w:p></w:endnote>
    </w:endnotes>"#;

    let list_item = |num_id: u32, ilvl: u32, label: &str| {
        format!(
            r#"<w:p><w:pPr><w:numPr><w:ilvl w:val="{ilvl}"/><w:numId w:val="{num_id}"/></w:numPr></w:pPr>{}</w:p>"#,
            wr(label)
        )
    };
    let links_para = wp(
        &[
            r#"<w:hyperlink w:anchor="bm-end">"#.to_owned(),
            wr("跳到第二章书签"),
            r"</w:hyperlink>".to_owned(),
            wr("以及"),
            r#"<w:hyperlink w:anchor="missing-bookmark">"#.to_owned(),
            wr("失效书签文字"),
            r"</w:hyperlink>".to_owned(),
            wr("和"),
            r#"<w:hyperlink r:id="rExt">"#.to_owned(),
            wr("外部网址文字"),
            r"</w:hyperlink>".to_owned(),
            r#"<w:r><w:t>注号</w:t><w:footnoteReference w:id="7"/><w:endnoteReference w:id="9"/></w:r>"#
                .to_owned(),
        ]
        .concat(),
    );
    let table_xml = [
        r"<w:tbl><w:tr><w:trPr><w:tblHeader/></w:trPr><w:tc>",
        &wp(&wr("项目")),
        r"</w:tc><w:tc>",
        &wp(&wr("数值")),
        r"</w:tc></w:tr><w:tr><w:tc>",
        &wp(&wr("青竹")),
        r"</w:tc><w:tc>",
        &wp(&wr("十二")),
        r"</w:tc></w:tr></w:tbl>",
    ]
    .concat();

    let ch1 = [
        format!(
            r#"<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:bookmarkStart w:id="1" w:name="bm-top"/>{}</w:p>"#,
            wr("风起")
        ),
        wp(
            &[
                r"<w:r><w:rPr><w:b/></w:rPr><w:t>粗体词</w:t></w:r>".to_owned(),
                wr("与"),
                r"<w:r><w:rPr><w:i/></w:rPr><w:t>斜体词</w:t></w:r>".to_owned(),
                wr("混合正文第一段保持足够长度"),
                r"<w:r><w:br/></w:r>".to_owned(),
                wr("换行后继续保持长度与内容。"),
            ]
            .concat(),
        ),
        wp(
            &[
                r#"<w:pPr><w:jc w:val="center"/></w:pPr>"#.to_owned(),
                wr("居中题献文字保持一行"),
            ]
            .concat(),
        ),
        wp(
            &[
                r#"<w:pPr><w:pStyle w:val="Quote"/></w:pPr>"#.to_owned(),
                wr("引用段落正文保持一行长度用于样式测试。"),
            ]
            .concat(),
        ),
        list_item(1, 0, "无序列表第一项甲"),
        list_item(1, 1, "无序列表子项乙"),
        list_item(2, 0, "有序列表第一项"),
        table_xml,
        wp(&pic("rIdPng", r#"descr="正文插图""#)),
        wp(
            &[
                wr("段落有小图"),
                pic("rIdJpg", r#"descr="小图""#),
                wr("后续文字继续成段内容充实。"),
            ]
            .concat(),
        ),
        links_para,
        wp(&wr("笔趣阁")),
        wp(&wr("普通可编辑正文段落一，内容长度充足用于手工替换测试。")),
        wp(&wr("普通可编辑正文段落二，保留待查且不触发清理建议。")),
    ]
    .concat();
    let ch2 = [
        format!(
            r#"<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:bookmarkStart w:id="2" w:name="bm-end"/>{}</w:p>"#,
            wr("雨歇")
        ),
        wp(&pic("rIdPng", r#"descr="第二处同图""#)),
        wp(
            &[
                r#"<w:hyperlink w:anchor="bm-top">"#.to_owned(),
                wr("返回第一章"),
                r"</w:hyperlink>".to_owned(),
                wr("并继续阅读第二章正文内容。"),
            ]
            .concat(),
        ),
        wp(&wr("第二章普通正文一，雨后空气清朗适合散步与阅读。")),
        wp(&wr("第二章普通正文二，草木舒展远山如洗景色宜人。")),
        wp(&wr("本章正文收束段落，内容完整无残缺标记。")),
    ]
    .concat();

    let bytes = docx_zip(
        &(ch1 + &ch2),
        &[
            ("docProps/core.xml", core.as_bytes()),
            ("word/_rels/document.xml.rels", rels.as_bytes()),
            ("word/numbering.xml", numbering.as_bytes()),
            ("word/footnotes.xml", footnotes.as_bytes()),
            ("word/endnotes.xml", endnotes.as_bytes()),
            ("word/media/my pic.png", RED_PNG),
            ("word/media/pic.jpg", REAL_JPG),
        ],
    );
    fixture.file(name, bytes)
}

fn open_zip(path: &Path) -> ZipArchive<Cursor<Vec<u8>>> {
    ZipArchive::new(Cursor::new(fs::read(path).unwrap())).unwrap()
}

fn entry_text(zip: &mut ZipArchive<Cursor<Vec<u8>>>, name: &str) -> String {
    let mut s = String::new();
    zip.by_name(name)
        .unwrap_or_else(|e| panic!("缺少条目 {name}: {e}"))
        .read_to_string(&mut s)
        .unwrap();
    s
}

fn entry_bytes(zip: &mut ZipArchive<Cursor<Vec<u8>>>, name: &str) -> Vec<u8> {
    let mut b = Vec::new();
    zip.by_name(name)
        .unwrap_or_else(|e| panic!("缺少条目 {name}: {e}"))
        .read_to_end(&mut b)
        .unwrap();
    b
}

fn entry_names(zip: &ZipArchive<Cursor<Vec<u8>>>) -> Vec<String> {
    zip.file_names()
        .map(|name| name.unwrap().into_owned())
        .collect()
}

fn body_pages(zip: &ZipArchive<Cursor<Vec<u8>>>) -> Vec<String> {
    let mut names: Vec<String> = entry_names(zip)
        .into_iter()
        .filter(|n| n.starts_with("EPUB/p") && has_ext(n, "xhtml"))
        .collect();
    names.sort_by_key(|n| {
        Path::new(n)
            .file_stem()
            .and_then(|s| s.to_str())
            .and_then(|s| s.strip_prefix('p'))
            .and_then(|digits| digits.parse::<usize>().ok())
            .unwrap_or(usize::MAX)
    });
    names
}

fn body_xml(bytes: &[u8]) -> String {
    let mut zip = ZipArchive::new(Cursor::new(bytes.to_vec())).unwrap();
    let names = body_pages(&zip);
    let mut out = String::new();
    for name in names {
        out.push_str(&entry_text(&mut zip, &name));
        out.push('\n');
    }
    out
}

fn resolve_relative(from: &str, target: &str) -> String {
    let mut parts: Vec<&str> = Path::new(from)
        .parent()
        .map_or("", |p| p.to_str().unwrap_or(""))
        .split('/')
        .filter(|s| !s.is_empty())
        .collect();
    for seg in target.split('/') {
        match seg {
            "" | "." => {}
            ".." => {
                parts.pop();
            }
            other => parts.push(other),
        }
    }
    parts.join("/")
}

fn assert_internal_links_resolve(bytes: &[u8]) {
    let mut zip = ZipArchive::new(Cursor::new(bytes.to_vec())).unwrap();
    let xhtml_names: Vec<String> = entry_names(&zip)
        .into_iter()
        .filter(|n| has_ext(n, "xhtml"))
        .collect();
    let mut docs = BTreeMap::new();
    for name in &xhtml_names {
        docs.insert(name.clone(), entry_text(&mut zip, name));
    }
    for name in &xhtml_names {
        let doc = roxmltree::Document::parse(&docs[name]).unwrap();
        let mut ids = HashSet::new();
        for node in doc.descendants().filter(|n| n.has_attribute("id")) {
            assert!(ids.insert(node.attribute("id").unwrap()), "重复 id: {name}");
        }
        for a in doc.descendants().filter(|n| n.has_tag_name("a")) {
            let href = a.attribute("href").unwrap_or("");
            assert!(
                !href.starts_with("http://") && !href.starts_with("https://"),
                "不应残留外部链接 {href}"
            );
            if href.is_empty() {
                continue;
            }
            let (file_part, frag) = href.split_once('#').unwrap_or((href, ""));
            let target_name = if file_part.is_empty() {
                name.clone()
            } else {
                resolve_relative(name, file_part)
            };
            assert!(
                docs.contains_key(&target_name),
                "链接目标文件不存在：{href}"
            );
            if !frag.is_empty() {
                let target_doc = roxmltree::Document::parse(&docs[&target_name]).unwrap();
                assert!(
                    target_doc
                        .descendants()
                        .any(|n| n.attribute("id") == Some(frag)),
                    "链接锚点不存在：{href}（在 {name} 中）"
                );
            }
        }
    }
}

fn review_json(fixture: &Fixture, name: &str) -> Value {
    json(&fixture.run(["review", "--json", "--text", name]), 0)["results"][0]["result"].clone()
}

fn read_lines(fixture: &Fixture, name: &str, fp: &str) -> Vec<String> {
    json(
        &fixture.run([
            "lines",
            "--json",
            "--fingerprint",
            fp,
            "--start",
            "1",
            "--count",
            "200",
            name,
        ]),
        0,
    )["results"][0]["result"]["lines"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_owned())
        .collect()
}

fn find_line(lines: &[String], needle: &str) -> usize {
    match lines.iter().position(|line| line.contains(needle)) {
        Some(index) => index + 1,
        None => panic!("未找到行 {needle}：{lines:?}"),
    }
}

fn count_imgs_and_srcs(bytes: &[u8]) -> Vec<String> {
    let mut zip = ZipArchive::new(Cursor::new(bytes.to_vec())).unwrap();
    let mut srcs = Vec::new();
    for name in body_pages(&zip) {
        let page = entry_text(&mut zip, &name);
        let doc = roxmltree::Document::parse(&page).unwrap();
        for img in doc.descendants().filter(|n| n.has_tag_name("img")) {
            srcs.push(img.attribute("src").unwrap().to_owned());
        }
    }
    srcs
}

#[test]
fn capabilities_and_help_expose_docx_rich_contract() {
    let fixture = Fixture::new();
    let output = fixture.run(["capabilities", "--json"]);
    assert_eq!(output.status.code(), Some(0));
    let stdout = String::from_utf8(output.stdout).unwrap();
    assert_eq!(
        stdout.lines().count(),
        1,
        "capabilities --json 应为单行 JSON"
    );
    let value: Value = serde_json::from_str(&stdout).unwrap();
    for key in ["docx_preservation", "docx_defaults", "docx_limits"] {
        assert!(
            value["input_notes"][key]
                .as_str()
                .is_some_and(|s| s.len() > 40),
            "缺少 input_notes.{key}"
        );
    }
    assert!(
        value["input_notes"]["docx_defaults"]
            .as_str()
            .unwrap()
            .contains("不自动继承封面")
    );
    assert!(
        value["plan_schema"]["fields"]["cover"]
            .as_str()
            .unwrap()
            .contains("DOCX")
    );
    assert!(
        value["plan_schema"]["rules"]
            .as_str()
            .unwrap()
            .contains("DOCX 直接粗斜体")
    );

    let help = String::from_utf8(fixture.run(["--help"]).stdout).unwrap();
    assert!(help.contains("DOCX 输入") && help.contains("不继承原封面"));
    let export_help = String::from_utf8(fixture.run(["export", "--help"]).stdout).unwrap();
    assert!(export_help.contains("DOCX 输入") && export_help.contains("preserve_source_css"));
    let cap_text = String::from_utf8(fixture.run(["capabilities"]).stdout).unwrap();
    assert!(cap_text.contains("DOCX") && !cap_text.contains(" jingshuge "));
}

#[test]
#[allow(clippy::too_many_lines)]
fn read_only_commands_and_lines_support_rich_docx() {
    let mut fixture = Fixture::new();
    let source = write_rich_docx(&mut fixture, "原书.docx");
    let original_bytes = fs::read(&source).unwrap();

    let structure = json(
        &fixture.run(["structure", "--json", "--titles", "原书.docx"]),
        0,
    );
    let result = &structure["results"][0]["result"];
    assert_eq!(result["encoding"], "utf8");
    assert_eq!(
        result["book"]["nul_character_count"], 0,
        "DOCX 内部图片锚点不得计入 NUL 字符：{result}"
    );
    let volumes = result["volumes"].as_array().unwrap();
    assert_eq!(volumes.len(), 1, "{result}");
    let chapters = volumes[0]["chapters"].as_array().unwrap();
    assert_eq!(chapters.len(), 2, "{chapters:?}");
    let mut indices = Vec::new();
    for ch in chapters {
        indices.push(ch["chapter_index"].as_u64().unwrap());
    }
    assert_eq!(indices, vec![0, 1]);

    let summary = json(
        &fixture.run(["structure", "--json", "--summary", "--titles", "原书.docx"]),
        0,
    );
    assert!(summary["results"][0]["result"].get("book").is_none());

    let review = review_json(&fixture, "原书.docx");
    assert_eq!(review["chapters"], 2);
    assert_eq!(review["volumes"], 1);
    let fp = review["fingerprint"].as_str().unwrap().to_owned();
    assert_eq!(fp.len(), 64);
    let rows = review["rows"].as_array().unwrap();
    assert!(rows.iter().any(|r| r["original"] == "笔趣阁"));
    for row in rows {
        assert!(!row["original"].as_str().unwrap_or("").contains('\0'));
    }

    let lines = read_lines(&fixture, "原书.docx", &fp);
    assert!(lines.iter().any(|l| l == "[插图]"));
    assert!(
        lines
            .iter()
            .any(|l| l.starts_with("段落有小图[插图]后续文字"))
    );
    assert!(lines.iter().any(|l| l.contains("跳到第二章书签")));
    assert!(lines.iter().any(|l| l.contains("第一条脚注正文内容")));

    let stale = json(
        &fixture.run([
            "lines",
            "--json",
            "--fingerprint",
            &"0".repeat(64),
            "--start",
            "1",
            "原书.docx",
        ]),
        1,
    );
    assert!(stale["results"][0]["error"]["message"].is_string());

    let inspect = json(
        &fixture.run(["inspect", "--json", "--preview", "10", "原书.docx"]),
        0,
    );
    let inspect_result = &inspect["results"][0]["result"];
    assert_eq!(inspect_result["encoding"], "utf8");
    assert_eq!(inspect_result["nul_character_count"], 0);
    assert_eq!(
        inspect_result["input_bytes"].as_u64().unwrap(),
        original_bytes.len() as u64
    );
    assert!(inspect_result["total_lines"].as_u64().unwrap() >= 20);

    let human_inspect = fixture.run(["inspect", "原书.docx"]);
    assert_eq!(human_inspect.status.code(), Some(0));
    assert!(!String::from_utf8_lossy(&human_inspect.stdout).contains("NUL 字符"));
    let human_structure = fixture.run(["structure", "--titles", "原书.docx"]);
    assert_eq!(human_structure.status.code(), Some(0));
    assert!(!String::from_utf8_lossy(&human_structure.stdout).contains("NUL 字符"));

    let headings = json(&fixture.run(["headings", "--json", "原书.docx"]), 0);
    assert_eq!(headings["stage"], "heading_candidates");
    assert!(headings["results"][0].get("result").is_some());

    assert_eq!(
        fs::read(&source).unwrap(),
        original_bytes,
        "原 DOCX 只读不变"
    );
}

#[test]
#[allow(clippy::too_many_lines)]
fn default_docx_export_preserves_images_styles_notes_links_and_txt() {
    let mut fixture = Fixture::new();
    let source = write_rich_docx(&mut fixture, "原书.docx");
    let source_bytes = fs::read(&source).unwrap();
    fixture.output("默认成品.epub");

    let exported = json(
        &fixture.run(["export", "--json", "--out", "默认成品.epub", "原书.docx"]),
        0,
    );
    let result = &exported["results"][0]["result"];
    assert_eq!(result["epub_check"]["valid"], true, "{exported}");
    assert_eq!(result["chapters"], 2);

    let out_path = fixture.directory.join("默认成品.epub");
    let out_bytes = fs::read(&out_path).unwrap();
    assert_internal_links_resolve(&out_bytes);

    let mut zip = open_zip(&out_path);
    let opf = entry_text(&mut zip, "EPUB/package.opf");
    for expected in [
        "合成 DOCX 书名",
        "合成 DOCX 作者",
        "合成出版社",
        "合成主题",
        "zh-TW",
        "简介正文",
        "428028",
    ] {
        assert!(opf.contains(expected), "OPF 缺少 {expected}：{opf}");
    }
    assert!(!opf.contains("cover-image"), "DOCX 默认不继承封面");
    assert_eq!(entry_bytes(&mut zip, "EPUB/images/img1.png"), RED_PNG);
    assert_eq!(entry_bytes(&mut zip, "EPUB/images/img2.jpg"), REAL_JPG);
    assert!(zip.index_for_name("EPUB/images/img3.png").is_none());
    assert!(zip.index_for_name("EPUB/images/img3.jpg").is_none());
    let image_files: Vec<String> = entry_names(&zip)
        .into_iter()
        .filter(|n| n.starts_with("EPUB/images/"))
        .collect();
    assert_eq!(image_files.len(), 2, "三处引用两张原图去重为两个文件");

    let nav = entry_text(&mut zip, "EPUB/nav.xhtml");
    assert!(nav.contains("风起") && nav.contains("雨歇"));
    drop(zip);

    let srcs = count_imgs_and_srcs(&out_bytes);
    assert_eq!(srcs.len(), 3, "正文应有 3 张原位图片标签：{srcs:?}");
    assert_eq!(
        srcs.iter()
            .filter(|s| s.as_str() == "images/img1.png")
            .count(),
        2
    );
    assert_eq!(
        srcs.iter()
            .filter(|s| s.as_str() == "images/img2.jpg")
            .count(),
        1
    );

    let body = body_xml(&out_bytes);
    for needle in [
        "粗体词",
        "<strong>",
        "<em>",
        "<br/>",
        "<blockquote",
        "<ul",
        "<ol",
        "<table",
        "<th",
        "<td",
        "<aside",
        "noteref",
        "第一条脚注正文内容用于回跳测试。",
        "第九条尾注正文内容用于回跳测试。",
        "失效书签文字",
        "外部网址文字",
        "笔趣阁",
    ] {
        assert!(body.contains(needle), "正文缺少 {needle}：{body}");
    }
    assert!(body.contains("text-align:center") || body.contains("text-align: center"));
    assert!(!body.contains('\u{241f}') && !body.contains('\u{2028}') && !body.contains('\0'));

    let mut zip2 = open_zip(&out_path);
    for name in entry_names(&zip2) {
        if has_ext(&name, "xhtml") || has_ext(&name, "opf") {
            let content = entry_text(&mut zip2, &name);
            assert!(!content.contains("example.invalid"), "外链不得写入：{name}");
        }
        if has_ext(&name, "xhtml") {
            let page = entry_text(&mut zip2, &name);
            let doc = roxmltree::Document::parse(&page).unwrap();
            for a in doc.descendants().filter(|n| n.has_tag_name("a")) {
                let label: String = a
                    .descendants()
                    .filter(roxmltree::Node::is_text)
                    .filter_map(|t| t.text())
                    .collect();
                assert_ne!(label, "失效书签文字");
                assert_ne!(label, "外部网址文字");
            }
        }
    }

    let verified = json(&fixture.run(["verify", "--json", "默认成品.epub"]), 0);
    assert_eq!(verified["results"][0]["valid"], true, "{verified}");

    // 导出 TXT：图片转 [插图]，表格格间转 Tab，软换行转换行，且无控制符泄漏。
    fixture.output("纯文本.txt");
    let txt_export = json(
        &fixture.run(["export", "--json", "--out", "纯文本.txt", "原书.docx"]),
        0,
    );
    assert!(
        txt_export["results"][0]["result"]
            .get("epub_check")
            .is_none()
    );
    let exported_txt = fs::read_to_string(fixture.directory.join("纯文本.txt")).unwrap();
    assert_eq!(exported_txt.matches("[插图]").count(), 3);
    assert!(exported_txt.contains("段落有小图[插图]后续文字"));
    assert!(exported_txt.contains("项目\t数值") && exported_txt.contains("青竹\t十二"));
    assert!(exported_txt.contains("混合正文第一段保持足够长度\n换行后继续保持长度与内容。"));
    assert!(
        !exported_txt.contains('\0')
            && !exported_txt.contains('\u{241f}')
            && !exported_txt.contains('\u{2028}')
    );

    // 导出再回读再导出：图片、脚注与书签链接仍闭环。
    let second_review = review_json(&fixture, "默认成品.epub");
    assert_eq!(second_review["chapters"], 2);
    fixture.output("二次导出.epub");
    let second = json(
        &fixture.run([
            "export",
            "--json",
            "--out",
            "二次导出.epub",
            "默认成品.epub",
        ]),
        0,
    );
    assert_eq!(second["results"][0]["result"]["epub_check"]["valid"], true);
    let second_bytes = fs::read(fixture.directory.join("二次导出.epub")).unwrap();
    assert_eq!(count_imgs_and_srcs(&second_bytes).len(), 3);
    assert_internal_links_resolve(&second_bytes);
    assert!(body_xml(&second_bytes).contains("noteref"));

    assert_eq!(fs::read(&source).unwrap(), source_bytes);
}

#[test]
#[allow(clippy::too_many_lines)]
fn plan_cover_presets_metadata_revisions_and_protection_for_docx() {
    let mut fixture = Fixture::new();
    write_rich_docx(&mut fixture, "原书.docx");
    fixture.file("封面.png", BLUE_PNG);
    fixture.file(
        "计划-封面.json",
        r#"{"schema_version":1,"cover":"封面.png","metadata":{"publisher":"自选出版社","language":"zh-CN"},"layout":{"merge_lines":true,"preserve_source_css":true}}"#,
    );
    fixture.output("计划封面成品.epub");

    let with_plan = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "计划-封面.json",
            "--out",
            "计划封面成品.epub",
            "原书.docx",
        ]),
        0,
    );
    assert_eq!(
        with_plan["results"][0]["result"]["epub_check"]["valid"], true,
        "{with_plan}"
    );
    assert_eq!(with_plan["results"][0]["result"]["chapters"], 2);
    let plan_bytes = fs::read(fixture.directory.join("计划封面成品.epub")).unwrap();
    assert_internal_links_resolve(&plan_bytes);
    assert_eq!(count_imgs_and_srcs(&plan_bytes).len(), 3);
    let mut zip = open_zip(&fixture.directory.join("计划封面成品.epub"));
    assert_eq!(entry_bytes(&mut zip, "EPUB/cover.png"), BLUE_PNG);
    let opf = entry_text(&mut zip, "EPUB/package.opf");
    assert!(opf.contains("cover-image"));
    assert!(opf.contains("自选出版社") && !opf.contains("合成出版社"));
    assert!(opf.contains("zh-CN") && opf.contains("合成 DOCX 作者"));
    drop(zip);
    assert!(
        body_xml(&plan_bytes).contains("<strong>"),
        "preserve_source_css 不影响 DOCX 粗体"
    );
    let verified = json(&fixture.run(["verify", "--json", "计划封面成品.epub"]), 0);
    assert_eq!(verified["results"][0]["valid"], true);

    // reader_profile 预设与开启原书 CSS 开关均可用于 DOCX，且无封面时不生成封面项。
    fixture.file(
        "计划-预设.json",
        r#"{"schema_version":1,"layout":{"reader_profile":"wechat","preserve_source_css":true}}"#,
    );
    fixture.output("预设成品.epub");
    let preset = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "计划-预设.json",
            "--out",
            "预设成品.epub",
            "原书.docx",
        ]),
        0,
    );
    assert_eq!(preset["results"][0]["result"]["epub_check"]["valid"], true);
    let preset_bytes = fs::read(fixture.directory.join("预设成品.epub")).unwrap();
    assert_internal_links_resolve(&preset_bytes);
    assert!(body_xml(&preset_bytes).contains("<table"));
    {
        let mut z = open_zip(&fixture.directory.join("预设成品.epub"));
        assert!(!entry_text(&mut z, "EPUB/package.opf").contains("cover-image"));
    }

    // 手工修订、采纳清理、拆卷与保护行。
    let review = review_json(&fixture, "原书.docx");
    let fp = review["fingerprint"].as_str().unwrap().to_owned();
    let lines = read_lines(&fixture, "原书.docx", &fp);
    let edit_line = find_line(&lines, "普通可编辑正文段落一").to_string();
    let insert_after = (edit_line.parse::<usize>().unwrap() + 1).to_string();
    let heading_line = find_line(&lines, "第2章 雨歇").to_string();
    let ad_line = find_line(&lines, "笔趣阁").to_string();
    let image_line = find_line(&lines, "[插图]").to_string();
    let inline_image_line = find_line(&lines, "段落有小图").to_string();

    fixture.output("修订成品.epub");
    let edited = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            &fp,
            "--replace",
            &edit_line,
            "手工改写后的正文。",
            "--insert-before",
            &insert_after,
            "插入的一行说明。",
            "--rename-heading",
            &heading_line,
            "第2章 新雨歇",
            "--accept",
            &ad_line,
            "--volume-start",
            "1",
            "下卷",
            "--out",
            "修订成品.epub",
            "原书.docx",
        ]),
        0,
    );
    assert_eq!(
        edited["results"][0]["result"]["epub_check"]["valid"], true,
        "{edited}"
    );
    assert_eq!(edited["results"][0]["result"]["volumes"], 2);
    assert_eq!(edited["results"][0]["result"]["chapters"], 2);
    let edited_bytes = fs::read(fixture.directory.join("修订成品.epub")).unwrap();
    let edited_body = body_xml(&edited_bytes);
    assert!(edited_body.contains("手工改写后的正文。"));
    assert!(edited_body.contains("插入的一行说明。"));
    assert!(edited_body.contains("新雨歇"));
    assert!(!edited_body.contains("笔趣阁"));
    assert_eq!(count_imgs_and_srcs(&edited_bytes).len(), 3);
    assert!(edited_body.contains("noteref") && edited_body.contains("<aside"));
    assert_internal_links_resolve(&edited_bytes);
    let mut z = open_zip(&fixture.directory.join("修订成品.epub"));
    assert!(entry_text(&mut z, "EPUB/nav.xhtml").contains("下卷"));
    drop(z);

    for (bad_line, name) in [
        (&image_line, "图片行改坏.epub"),
        (&inline_image_line, "行内图改坏.epub"),
    ] {
        fixture.output(name);
        let failed = json(
            &fixture.run([
                "export",
                "--json",
                "--fingerprint",
                &fp,
                "--replace",
                bad_line,
                "试图覆盖图片",
                "--out",
                name,
                "原书.docx",
            ]),
            1,
        );
        assert!(
            failed["results"][0]["error"]["message"]
                .as_str()
                .unwrap()
                .contains("无法编辑"),
            "{failed}"
        );
        assert!(!fixture.directory.join(name).exists(), "失败不得落文件");
    }
}

#[test]
fn kobo_and_migu_presets_export_from_docx() {
    let mut fixture = Fixture::new();
    write_rich_docx(&mut fixture, "原书.docx");

    fixture.file(
        "kobo.json",
        r#"{"schema_version":1,"layout":{"reader_profile":"kobo","font_size_percent":100,"line_height_percent":180,"first_line_indent_tenths":20,"preserve_source_css":true}}"#,
    );
    fixture.output("kobo.epub");
    let kobo = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "kobo.json",
            "--out",
            "kobo.epub",
            "原书.docx",
        ]),
        0,
    );
    assert_eq!(kobo["results"][0]["result"]["epub_check"]["valid"], true);
    let kobo_bytes = fs::read(fixture.directory.join("kobo.epub")).unwrap();
    let page = body_xml(&kobo_bytes);
    assert!(page.contains("　　"), "Kobo 预设应保留全角空格缩进");
    assert!(!page.contains("text-indent:2em"), "{page}");
    let mut zip = open_zip(&fixture.directory.join("kobo.epub"));
    let css = entry_text(&mut zip, "EPUB/style.css");
    assert!(
        css.contains("body{font-size:inherit;line-height:inherit;margin:0;padding:0}"),
        "{css}"
    );

    fixture.file(
        "migu.json",
        r#"{"schema_version":1,"layout":{"reader_profile":"migu","preserve_source_css":true}}"#,
    );
    fixture.output("migu.epub");
    let migu = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "migu.json",
            "--out",
            "migu.epub",
            "原书.docx",
        ]),
        0,
    );
    assert_eq!(migu["results"][0]["result"]["epub_check"]["valid"], true);
    let migu_bytes = fs::read(fixture.directory.join("migu.epub")).unwrap();
    let migu_page = body_xml(&migu_bytes);
    assert!(!migu_page.contains("text-indent:2em"), "{migu_page}");
    assert!(!migu_page.contains("　　"), "{migu_page}");
    let mut migu_zip = open_zip(&fixture.directory.join("migu.epub"));
    let migu_css = entry_text(&mut migu_zip, "EPUB/style.css");
    assert!(migu_css.contains("body{margin:0;padding:0}"), "{migu_css}");
    assert!(!migu_css.contains("font-size:inherit"), "{migu_css}");
    assert!(!migu_css.contains("text-indent"), "{migu_css}");
}

#[test]
fn math_altchunk_and_missing_docx_fail_cleanly() {
    let mut fixture = Fixture::new();
    let frac_doc = wp(
        r"<m:oMath><m:f><m:num><m:r><m:t>1</m:t></m:r></m:num><m:den><m:r><m:t>2</m:t></m:r></m:den></m:f></m:oMath>",
    );
    fixture.file("含分式.docx", docx_zip(&frac_doc, &[]));
    let chunk_doc = wp(r#"<w:altChunk r:id="rChunk"/>"#);
    fixture.file("含外部嵌入.docx", docx_zip(&chunk_doc, &[]));

    for name in ["含分式.docx", "含外部嵌入.docx"] {
        let report = json(&fixture.run(["structure", "--json", name]), 1);
        assert!(
            report["results"][0]["error"]["message"]
                .as_str()
                .is_some_and(|m| !m.is_empty()),
            "{report}"
        );
        let out_name = format!("失败-{name}.epub");
        fixture.output(&out_name);
        let export = json(
            &fixture.run(["export", "--json", "--out", &out_name, name]),
            1,
        );
        assert_eq!(
            export["results"][0]["error"]["code"], "export_failed",
            "{export}"
        );
        assert!(!fixture.directory.join(&out_name).exists());
    }

    let missing = json(&fixture.run(["structure", "--json", "不存在.docx"]), 1);
    assert_eq!(missing["results"][0]["error"]["code"], "read_failed");
}
