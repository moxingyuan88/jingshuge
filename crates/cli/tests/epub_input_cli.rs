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

const CONTAINER: &str = r#"<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="OEBPS/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;

fn write_zip(entries: &[(&str, &[u8])], stored_mimetype: bool) -> Vec<u8> {
    let mut writer = zip::ZipWriter::new(Cursor::new(Vec::new()));
    if stored_mimetype {
        writer
            .start_file(
                "mimetype",
                zip::write::SimpleFileOptions::default()
                    .compression_method(zip::CompressionMethod::Stored),
            )
            .unwrap();
        writer.write_all(b"application/epub+zip").unwrap();
    }
    for (name, bytes) in entries {
        if stored_mimetype && *name == "mimetype" {
            continue;
        }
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

fn page(body: &str) -> String {
    format!(
        r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>合成页</title><link rel="stylesheet" type="text/css" href="../styles/book.css"/></head><body>{body}</body></html>"#
    )
}

fn rich_epub_entries() -> Vec<(String, Vec<u8>)> {
    let opf = r##"<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub-id">
    <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
      <dc:title>合成原书名</dc:title>
      <dc:creator id="aut">合成原作者</dc:creator>
      <dc:contributor id="tr">合成译者</dc:contributor><meta refines="#tr" property="role" scheme="marc:relators">trl</meta>
      <dc:publisher>合成出版社</dc:publisher>
      <dc:identifier id="pub-id">urn:isbn:978-7-115-42802-8</dc:identifier>
      <dc:language>zh-TW</dc:language>
      <dc:subject>合成主题甲</dc:subject><dc:subject>合成主题乙</dc:subject>
      <dc:description>合成简介正文。</dc:description>
      <meta property="dcterms:modified">2026-01-02T03:04:05Z</meta>
    </metadata>
    <manifest>
      <item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
      <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
      <item id="css" href="styles/book.css" media-type="text/css"/>
      <item id="cov" href="images/cover.png" properties="cover-image" media-type="image/png"/>
      <item id="fig" href="images/fig.png" media-type="image/png"/>
      <item id="p1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
      <item id="p2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
      <item id="p3" href="text/ch3.xhtml" media-type="application/xhtml+xml"/>
      <item id="p4" href="text/ch4.xhtml" media-type="application/xhtml+xml"/>
      <item id="p5" href="sub/ch5.xhtml" media-type="application/xhtml+xml"/>
    </manifest>
    <spine toc="ncx"><itemref idref="p1"/><itemref idref="p2"/><itemref idref="p3"/><itemref idref="p4"/><itemref idref="p5"/></spine>
    </package>"##;
    let ncx = r#"<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head/><docTitle><text>合成原书名</text></docTitle><navMap>
      <navPoint id="v1" playOrder="1"><navLabel><text>第一辑</text></navLabel><content src="text/ch1.xhtml"/><navPoint id="n1" playOrder="2"><navLabel><text>第1章 风起</text></navLabel><content src="text/ch1.xhtml#c1"/></navPoint><navPoint id="n2" playOrder="3"><navLabel><text>第2章 雨歇</text></navLabel><content src="text/ch2.xhtml#c2"/></navPoint><navPoint id="n3" playOrder="4"><navLabel><text>第3章 林间</text></navLabel><content src="text/ch3.xhtml#c3"/></navPoint></navPoint>
      <navPoint id="v2" playOrder="5"><navLabel><text>第二辑</text></navLabel><content src="text/ch4.xhtml"/><navPoint id="n4" playOrder="6"><navLabel><text>第4章 远行</text></navLabel><content src="text/ch4.xhtml#c4"/></navPoint><navPoint id="n5" playOrder="7"><navLabel><text>第5章 归途</text></navLabel><content src="sub/ch5.xhtml#c5"/></navPoint></navPoint>
    </navMap></ncx>"#;
    let nav = r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
    <nav epub:type="toc"><h1>目录</h1><ol>
      <li><span>第一辑</span><ol>
        <li><a href="text/ch1.xhtml#c1">第1章 风起</a><ol><li><a href="text/ch1.xhtml#s1">雨前小节</a></li></ol></li>
        <li><a href="text/ch2.xhtml#c2">第2章 雨歇</a></li>
        <li><a href="text/ch3.xhtml#c3">第3章 林间</a></li>
      </ol></li>
      <li><span>第二辑</span><ol>
        <li><a href="text/ch4.xhtml#c4">第4章 远行</a></li>
        <li><a href="sub/ch5.xhtml#c5">第5章 归途</a></li>
      </ol></li>
    </ol></nav></body></html>"#;
    let ch1 = page(
        r#"<h1 id="c1">第1章 风起</h1>
        <p id="s1" class="source-only">雨前段落<strong>粗体词</strong>与<em>斜体词</em>混合，<br/>换行保留。</p>
        <p align="center">居中题献文字</p>
        <blockquote><p>引用段落正文</p></blockquote>
        <ul><li>列表第一项</li><li>列表第二项<ol><li>嵌套子项甲</li></ol></li></ul>
        <table><tr><th>项目</th><th>数值</th></tr><tr><td>青竹</td><td>十二</td></tr></table>
        <p><img src="../images/fig.png" alt="正文插图"/></p>
        <p>普通正文段落一，可以修订。</p>
        <p>普通正文段落二，保留待查。</p>
        <p><a href="../sub/ch5.xhtml#c5">跨目录跳第五章</a>与<a href="ch2.xhtml#fn1" epub:type="noteref">注一</a>，外链<a href="https://example.invalid/page">外部网址文字</a>。</p>
        <p>笔趣阁</p>
        <p>合成内容（本章未完）仍在。</p>
        <p>普通正文段落三，留在后段。</p>"#,
    );
    let ch2 = page(
        r#"<h1 id="c2">第2章 雨歇</h1>
        <p>第二章正文，可跳回<a href="ch1.xhtml#c1">第一章</a>。</p>
        <aside epub:type="footnote" id="fn1"><p>第一条脚注正文。</p></aside>"#,
    );
    let ch3 = page(r#"<h1 id="c3">第3章 林间</h1><p>第三章正文。</p>"#);
    let ch4 = page(r#"<h1 id="c4">第4章 远行</h1><p>第四章正文。</p>"#);
    let ch5 = page(
        r#"<h1 id="c5">第5章 归途</h1><p>第五章正文，链接回<a href="../text/ch1.xhtml#c1">上级目录第一章</a>。</p>"#,
    );
    let css = r#"@import url("https://evil.invalid/import.css");
        .source-only { color: #345678; }
        .evil { background: url("https://evil.invalid/bg.png") !important; }
    "#;

    let files: Vec<(&str, &[u8])> = vec![
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/package.opf", opf.as_bytes()),
        ("OEBPS/toc.ncx", ncx.as_bytes()),
        ("OEBPS/nav.xhtml", nav.as_bytes()),
        ("OEBPS/styles/book.css", css.as_bytes()),
        ("OEBPS/images/cover.png", RED_PNG),
        ("OEBPS/images/fig.png", BLUE_PNG),
        ("OEBPS/text/ch1.xhtml", ch1.as_bytes()),
        ("OEBPS/text/ch2.xhtml", ch2.as_bytes()),
        ("OEBPS/text/ch3.xhtml", ch3.as_bytes()),
        ("OEBPS/text/ch4.xhtml", ch4.as_bytes()),
        ("OEBPS/sub/ch5.xhtml", ch5.as_bytes()),
    ];
    files
        .into_iter()
        .map(|(name, bytes)| (name.to_owned(), bytes.to_vec()))
        .collect()
}

fn has_extension(name: &str, ext: &str) -> bool {
    Path::new(name)
        .extension()
        .is_some_and(|value| value.eq_ignore_ascii_case(ext))
}

fn write_rich_epub(fixture: &mut Fixture, name: &str) -> PathBuf {
    let entries = rich_epub_entries();
    let refs: Vec<(&str, &[u8])> = entries
        .iter()
        .map(|(name, bytes)| (name.as_str(), bytes.as_slice()))
        .collect();
    fixture.file(name, write_zip(&refs, true))
}

fn open_zip(path: &Path) -> ZipArchive<Cursor<Vec<u8>>> {
    let bytes = fs::read(path).unwrap();
    ZipArchive::new(Cursor::new(bytes)).unwrap()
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
        .filter(|n| {
            n.starts_with("EPUB/p") && Path::new(n).extension().is_some_and(|e| e == "xhtml")
        })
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

fn assert_internal_links_resolve(bytes: &[u8]) {
    let mut zip = ZipArchive::new(Cursor::new(bytes.to_vec())).unwrap();
    let names = entry_names(&zip);
    let xhtml_names: Vec<String> = names
        .iter()
        .filter(|n| has_extension(n, "xhtml"))
        .cloned()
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
            let Some(href) = a.attribute("href") else {
                continue;
            };
            assert!(
                !href.starts_with("http://") && !href.starts_with("https://"),
                "不应残留外部链接 {href}"
            );
            let (file_part, frag) = href.split_once('#').unwrap_or((href, ""));
            let target_name = if file_part.is_empty() {
                name.clone()
            } else {
                resolve_relative(name, file_part)
            };
            assert!(
                docs.contains_key(&target_name),
                "链接目标文件不存在：{href}（在 {name} 中）"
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

fn review_json(fixture: &Fixture, file: &str) -> Value {
    json(&fixture.run(["review", "--json", "--text", file]), 0)["results"][0]["result"].clone()
}

fn fingerprint_of(fixture: &Fixture, file: &str) -> String {
    review_json(fixture, file)["fingerprint"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn find_line(lines: &[String], needle: &str) -> usize {
    match lines.iter().position(|line| line.contains(needle)) {
        Some(index) => index + 1,
        None => panic!("未在正文片段中找到 {needle}：{lines:?}"),
    }
}

#[test]
fn capabilities_and_help_expose_epub_input_contract() {
    let fixture = Fixture::new();
    let output = fixture.run(["capabilities", "--json"]);
    assert_eq!(output.status.code(), Some(0));
    let stdout = String::from_utf8(output.stdout).unwrap();
    assert_eq!(stdout.lines().count(), 1, "capabilities --json 应为单行");
    let value: Value = serde_json::from_str(&stdout).unwrap();
    assert!(
        value["input_formats"]
            .as_array()
            .unwrap()
            .contains(&"epub".into())
    );
    assert!(value["input_notes"]["epub_preservation"].is_string());
    let layout = value["plan_schema"]["fields"]["layout"].as_str().unwrap();
    assert!(layout.contains("preserve_source_css"));
    for row in value["commands"].as_array().unwrap() {
        let name = row["name"].as_str().unwrap();
        if [
            "inspect",
            "structure",
            "headings",
            "lines",
            "review",
            "split-plan",
            "export",
        ]
        .contains(&name)
        {
            assert!(
                row["input_formats"]
                    .as_array()
                    .unwrap()
                    .contains(&"epub".into()),
                "{name} 未声明支持 epub"
            );
        }
    }

    let help = fixture.run(["--help"]);
    let help_text = String::from_utf8(help.stdout).unwrap();
    assert!(help_text.contains("EPUB 输入"));
    assert!(help_text.contains("preserve_source_css"));
    let help_epub = fixture.run(["export", "--help"]);
    assert!(
        String::from_utf8(help_epub.stdout)
            .unwrap()
            .contains("EPUB 输入")
    );
}

#[test]
#[allow(clippy::too_many_lines)]
fn structure_review_inspect_headings_lines_all_accept_epub() {
    let mut fixture = Fixture::new();
    write_rich_epub(&mut fixture, "原书.epub");

    let structure = json(
        &fixture.run(["structure", "--json", "--titles", "原书.epub"]),
        0,
    );
    assert_eq!(structure["schema_version"], 2);
    let result = &structure["results"][0]["result"];
    assert_eq!(result["encoding"], "utf8");
    assert_eq!(
        result["book"]["nul_character_count"], 0,
        "EPUB 内部图片锚点不得计入 NUL 字符：{result}"
    );
    let volumes = result["volumes"].as_array().unwrap();
    assert_eq!(volumes.len(), 2, "{result}");
    assert_eq!(volumes[0]["name"], "第一辑");
    assert_eq!(volumes[1]["name"], "第二辑");
    let mut indices = Vec::new();
    let mut locals = Vec::new();
    for v in volumes {
        for ch in v["chapters"].as_array().unwrap() {
            indices.push(ch["chapter_index"].as_u64().unwrap());
            locals.push(ch["chapter_index_in_volume"].as_u64().unwrap());
        }
    }
    assert_eq!(indices, vec![0, 1, 2, 3, 4]);
    assert_eq!(locals, vec![0, 1, 2, 0, 1]);

    let summary = json(
        &fixture.run(["structure", "--json", "--summary", "--titles", "原书.epub"]),
        0,
    );
    assert!(summary["results"][0]["result"].get("book").is_none());

    let review = review_json(&fixture, "原书.epub");
    assert_eq!(review["volumes"], 2);
    assert_eq!(review["chapters"], 5);
    let fingerprint = review["fingerprint"].as_str().unwrap();
    assert_eq!(fingerprint.len(), 64);
    assert!(review["total"].as_u64().unwrap() >= 2);

    let lines_report = json(
        &fixture.run([
            "lines",
            "--json",
            "--fingerprint",
            fingerprint,
            "--start",
            "1",
            "--count",
            "60",
            "原书.epub",
        ]),
        0,
    );
    let lines: Vec<String> = lines_report["results"][0]["result"]["lines"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_owned())
        .collect();
    assert!(lines.iter().any(|l| l.contains("第1章 风起")));
    assert!(lines.iter().any(|l| l == "[插图]"));

    let stale = json(
        &fixture.run([
            "lines",
            "--json",
            "--fingerprint",
            &"0".repeat(64),
            "--start",
            "1",
            "原书.epub",
        ]),
        1,
    );
    assert!(stale["results"][0]["error"]["message"].is_string());

    let inspect = json(
        &fixture.run(["inspect", "--json", "--preview", "10", "原书.epub"]),
        0,
    );
    let inspect_result = &inspect["results"][0]["result"];
    assert_eq!(inspect_result["encoding"], "utf8");
    assert_eq!(inspect_result["nul_character_count"], 0);
    assert_eq!(
        inspect_result["input_bytes"].as_u64().unwrap(),
        fs::metadata(fixture.directory.join("原书.epub"))
            .unwrap()
            .len()
    );
    assert!(inspect_result["total_lines"].as_u64().unwrap() >= 20);

    let headings = json(&fixture.run(["headings", "--json", "原书.epub"]), 0);
    assert_eq!(headings["stage"], "heading_candidates");
    assert!(headings["results"][0].get("result").is_some());

    let human = fixture.run(["structure", "--titles", "原书.epub"]);
    assert_eq!(human.status.code(), Some(0));
    let text = String::from_utf8(human.stdout).unwrap();
    assert!(text.contains("第一辑"));
    assert!(text.contains("5 章"));
    assert!(
        !text.contains("NUL 字符"),
        "带插图的 EPUB 不应触发 NUL 警告：{text}"
    );
    let human_inspect = fixture.run(["inspect", "原书.epub"]);
    assert_eq!(human_inspect.status.code(), Some(0));
    assert!(!String::from_utf8_lossy(&human_inspect.stdout).contains("NUL 字符"));
}

#[test]
#[allow(clippy::too_many_lines)]
fn default_epub_export_preserves_cover_outline_images_styles_footnotes_links_and_metadata() {
    let mut fixture = Fixture::new();
    let source = write_rich_epub(&mut fixture, "原书.epub");
    fixture.output("默认成品.epub");

    let exported = json(
        &fixture.run(["export", "--json", "--out", "默认成品.epub", "原书.epub"]),
        0,
    );
    let result = &exported["results"][0]["result"];
    assert_eq!(result["epub_check"]["valid"], true, "{exported}");
    assert_eq!(result["volumes"], 2);
    assert_eq!(result["chapters"], 5);

    let out_path = fixture.directory.join("默认成品.epub");
    let mut zip = open_zip(&out_path);
    let opf_name = entry_names(&zip)
        .into_iter()
        .find(|n| has_extension(n, "opf"))
        .unwrap();
    let opf = entry_text(&mut zip, &opf_name);
    assert!(opf.contains("合成原书名"), "{opf}");
    assert!(opf.contains("合成原作者"), "{opf}");
    assert!(opf.contains("合成译者"), "{opf}");
    assert!(opf.contains("合成出版社"), "{opf}");
    assert!(opf.contains("zh-TW"), "{opf}");
    assert!(opf.contains("合成主题甲") && opf.contains("合成主题乙"));
    assert!(opf.contains("合成简介正文。"));
    assert!(opf.contains("42802-8") || opf.contains("428028"));

    let cover_name = format!(
        "{}/cover.png",
        Path::new(&opf_name).parent().unwrap().to_str().unwrap()
    );
    assert_eq!(entry_bytes(&mut zip, &cover_name), RED_PNG);

    let nav_name = format!(
        "{}/nav.xhtml",
        Path::new(&opf_name).parent().unwrap().to_str().unwrap()
    );
    let nav = entry_text(&mut zip, &nav_name);
    assert!(nav.contains("第一辑") && nav.contains("第二辑"));
    assert!(nav.contains("雨前小节"));
    let nav_doc = roxmltree::Document::parse(&nav).unwrap();
    assert!(
        nav_doc
            .descendants()
            .filter(|n| n.has_tag_name("ol"))
            .count()
            >= 4
    );

    let out_bytes = fs::read(&out_path).unwrap();
    let body = body_xml(&out_bytes);
    assert!(body.contains("<strong>") && body.contains("<em>"), "{body}");
    assert!(body.contains("粗体词") && body.contains("斜体词"));
    assert!(body.contains("<br"), "软换行 <br/> 应保留");
    assert!(body.contains("text-align: center") || body.contains("text-align:center"));
    assert!(body.contains("<blockquote"), "引用块应保留");
    assert!(body.contains("<ul") && body.contains("<ol"));
    assert!(body.contains("<table") && body.contains("<th"));
    assert!(!body.contains('\u{241f}'), "表格分隔符不应直接泄漏到 XHTML");
    assert!(body.contains("<img"), "插图标签应保留");
    assert!(
        body.contains("<aside") && body.contains("footnote"),
        "脚注 aside 应保留"
    );
    assert!(body.contains("第一条脚注正文。"));
    assert!(body.contains("笔趣阁"), "默认 export 不应自动清理建议");
    assert_internal_links_resolve(&out_bytes);

    let mut zip_check = open_zip(&out_path);
    for name in entry_names(&zip_check) {
        if has_extension(&name, "xhtml") || has_extension(&name, "opf") {
            let text = entry_text(&mut zip_check, &name);
            assert!(
                !text.contains("https://example.invalid"),
                "外链不应输出为跳转：{text}"
            );
            assert!(!text.contains("evil.invalid"));
        }
    }

    let verified = json(&fixture.run(["verify", "--json", "默认成品.epub"]), 0);
    assert_eq!(verified["results"][0]["valid"], true, "{verified}");

    fixture.output("纯文本.txt");
    let txt_export = json(
        &fixture.run(["export", "--json", "--out", "纯文本.txt", "原书.epub"]),
        0,
    );
    assert!(
        txt_export["results"][0]["result"]
            .get("epub_check")
            .is_none()
    );
    let plain = fs::read_to_string(fixture.directory.join("纯文本.txt")).unwrap();
    assert!(plain.contains("[插图]"), "TXT 导出插图写 [插图]：{plain}");
    assert!(
        plain.contains("项目\t数值"),
        "TXT 表格单元格转制表符：{plain}"
    );
    assert!(plain.contains("混合，\n换行保留。"));
    assert!(!plain.contains('\u{2028}') && !plain.contains('\0'));

    assert!(source.exists(), "原 EPUB 文件必须保持只读不变");
}

#[test]
#[allow(clippy::too_many_lines)]
fn plan_preserve_source_css_metadata_language_and_cover_override_work_for_epub() {
    let mut fixture = Fixture::new();
    write_rich_epub(&mut fixture, "原书.epub");

    fixture.file("minimal-plan.json", r#"{"schema_version":1}"#);
    fixture.output("计划默认.epub");
    let minimal = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "minimal-plan.json",
            "--out",
            "计划默认.epub",
            "原书.epub",
        ]),
        0,
    );
    assert_eq!(minimal["results"][0]["result"]["epub_check"]["valid"], true);
    let minimal_bytes = fs::read(fixture.directory.join("计划默认.epub")).unwrap();
    let mut zip = ZipArchive::new(Cursor::new(minimal_bytes)).unwrap();
    let opf_name = entry_names(&zip)
        .into_iter()
        .find(|n| has_extension(n, "opf"))
        .unwrap();
    let opf = entry_text(&mut zip, &opf_name);
    assert!(
        opf.contains("合成原书名"),
        "计划省略 title 应继承原书书名：{opf}"
    );
    assert!(opf.contains("合成原作者"));
    assert!(
        opf.contains("zh-TW"),
        "计划省略 language 应继承原书语言：{opf}"
    );
    assert_eq!(
        entry_bytes(&mut zip, "EPUB/cover.png"),
        RED_PNG,
        "计划省略 cover 应继承原封面"
    );
    let style_name = entry_names(&zip)
        .into_iter()
        .find(|n| n == "EPUB/style.css")
        .unwrap();
    let css = entry_text(&mut zip, &style_name);
    assert!(
        !css.contains("#345678"),
        "默认 preserve_source_css=false 不应写入原书 CSS"
    );

    fixture.file(
        "css-plan.json",
        r#"{"schema_version":1,"layout":{"preserve_source_css":true}}"#,
    );
    fixture.output("带CSS.epub");
    let with_css = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "css-plan.json",
            "--out",
            "带CSS.epub",
            "原书.epub",
        ]),
        0,
    );
    assert_eq!(
        with_css["results"][0]["result"]["epub_check"]["valid"],
        true
    );
    let css_bytes = fs::read(fixture.directory.join("带CSS.epub")).unwrap();
    let body = body_xml(&css_bytes);
    assert!(
        body.contains("source-only"),
        "开启保留原书 CSS 时应保留安全 class"
    );
    assert_internal_links_resolve(&css_bytes);
    let mut css_zip = ZipArchive::new(Cursor::new(css_bytes)).unwrap();
    let css_text = entry_text(&mut css_zip, &style_name);
    assert!(css_text.contains("#345678"), "{css_text}");
    assert!(!css_text.contains("@import") && !css_text.contains("evil.invalid"));
    assert!(!css_text.contains("!important"));

    fixture.file("custom-cover.png", BLUE_PNG);
    fixture.file(
        "override-plan.json",
        r#"{"schema_version":1,"title":"计划指定书名","author":"计划指定作者","cover":"custom-cover.png","metadata":{"language":"zh-CN"},"layout":{"reader_profile":"wechat"}}"#,
    );
    fixture.output("覆盖版.epub");
    let overridden = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "override-plan.json",
            "--out",
            "覆盖版.epub",
            "原书.epub",
        ]),
        0,
    );
    assert_eq!(
        overridden["results"][0]["result"]["epub_check"]["valid"],
        true
    );
    let over_bytes = fs::read(fixture.directory.join("覆盖版.epub")).unwrap();
    assert_internal_links_resolve(&over_bytes);
    let mut over_zip = ZipArchive::new(Cursor::new(over_bytes)).unwrap();
    assert_eq!(entry_bytes(&mut over_zip, "EPUB/cover.png"), BLUE_PNG);
    let over_opf = entry_text(&mut over_zip, &opf_name);
    assert!(over_opf.contains("计划指定书名") && over_opf.contains("计划指定作者"));
    assert!(over_opf.contains("zh-CN") && !over_opf.contains("zh-TW"));
}

#[test]
fn reader_profiles_export_new_presets_end_to_end() {
    let mut fixture = Fixture::new();
    fixture.file("预设样书.txt", "第1章 风起\n　　正文一。\n正文二。\n");

    fixture.file(
        "kobo.json",
        r#"{"schema_version":1,"layout":{"reader_profile":"kobo","font_size_percent":100,"line_height_percent":180,"first_line_indent_tenths":20}}"#,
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
            "预设样书.txt",
        ]),
        0,
    );
    assert_eq!(kobo["results"][0]["result"]["epub_check"]["valid"], true);
    let kobo_bytes = fs::read(fixture.directory.join("kobo.epub")).unwrap();
    let kobo_page = body_xml(&kobo_bytes);
    assert!(kobo_page.contains(">　　正文一。</p>"), "{kobo_page}");
    assert!(kobo_page.contains(">　　正文二。</p>"), "{kobo_page}");
    assert!(!kobo_page.contains("text-indent"), "{kobo_page}");
    let mut kobo_zip = ZipArchive::new(Cursor::new(kobo_bytes)).unwrap();
    let kobo_css = entry_text(&mut kobo_zip, "EPUB/style.css");
    assert!(
        kobo_css.contains("body{font-size:inherit;line-height:inherit;margin:0;padding:0}"),
        "{kobo_css}"
    );
    assert!(!kobo_css.contains("text-indent"), "{kobo_css}");

    for profile in ["wechat", "zhangyue", "duokan", "migu", "readest"] {
        fixture.file(
            "no-indent.json",
            format!(r#"{{"schema_version":1,"layout":{{"reader_profile":"{profile}"}}}}"#),
        );
        fixture.output("无缩进.epub");
        let exported = json(
            &fixture.run([
                "export",
                "--json",
                "--plan",
                "no-indent.json",
                "--out",
                "无缩进.epub",
                "预设样书.txt",
            ]),
            0,
        );
        assert_eq!(
            exported["results"][0]["result"]["epub_check"]["valid"], true,
            "{profile}"
        );
        let bytes = fs::read(fixture.directory.join("无缩进.epub")).unwrap();
        let page = body_xml(&bytes);
        assert!(page.contains(">正文一。</p>"), "{profile}: {page}");
        assert!(!page.contains(">　　正文一。</p>"), "{profile}: {page}");
        assert!(!page.contains("text-indent"), "{profile}: {page}");
        let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
        let css = entry_text(&mut zip, "EPUB/style.css");
        assert!(css.contains("body{margin:0;padding:0}"), "{profile}: {css}");
        assert!(!css.contains("p{margin:0"), "{profile}: {css}");
        assert!(!css.contains("font-size:inherit"), "{profile}: {css}");
        assert!(!css.contains("text-indent"), "{profile}: {css}");
        fs::remove_file(fixture.directory.join("无缩进.epub")).unwrap();
    }

    fixture.file(
        "qqreader.json",
        r#"{"schema_version":1,"layout":{"reader_profile":"qqreader"}}"#,
    );
    fixture.output("qqreader.epub");
    let qq = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "qqreader.json",
            "--out",
            "qqreader.epub",
            "预设样书.txt",
        ]),
        0,
    );
    assert_eq!(qq["results"][0]["result"]["epub_check"]["valid"], true);
    let qq_bytes = fs::read(fixture.directory.join("qqreader.epub")).unwrap();
    let qq_page = body_xml(&qq_bytes);
    assert!(qq_page.contains(">　　正文一。</p>"), "{qq_page}");
    assert!(qq_page.contains(">　　正文二。</p>"), "{qq_page}");
    assert!(!qq_page.contains("text-indent"), "{qq_page}");
    let mut qq_zip = ZipArchive::new(Cursor::new(qq_bytes)).unwrap();
    let qq_css = entry_text(&mut qq_zip, "EPUB/style.css");
    assert!(qq_css.contains("body{margin:0;padding:0}"), "{qq_css}");
    assert!(!qq_css.contains("text-indent"), "{qq_css}");
    assert!(!qq_css.contains("font-size:inherit"), "{qq_css}");
}

#[test]
#[allow(clippy::too_many_lines)]
fn epub_revisions_accept_keep_insert_and_rename_heading_combine() {
    let mut fixture = Fixture::new();
    write_rich_epub(&mut fixture, "原书.epub");
    let review = review_json(&fixture, "原书.epub");
    let fp = review["fingerprint"].as_str().unwrap().to_owned();
    let rows = review["rows"].as_array().unwrap();

    let ad_row = rows
        .iter()
        .find(|r| r["original"].as_str().unwrap_or("").contains("笔趣阁"))
        .expect("合成站名应产生清理建议");
    let ad_line = ad_row["line"].as_u64().unwrap().to_string();

    let lines: Vec<String> = json(
        &fixture.run([
            "lines",
            "--json",
            "--fingerprint",
            &fp,
            "--start",
            "1",
            "--count",
            "60",
            "原书.epub",
        ]),
        0,
    )["results"][0]["result"]["lines"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_owned())
        .collect();

    let edit_line = find_line(&lines, "普通正文段落一");
    let heading_line = find_line(&lines, "第2章 雨歇");
    let image_line = find_line(&lines, "[插图]");

    fixture.output("修订成品.epub");
    let edited = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            &fp,
            "--apply-all",
            "--replace",
            &edit_line.to_string(),
            "手工改写后的正文。",
            "--insert-before",
            &(edit_line + 1).to_string(),
            "插入的一行说明。",
            "--rename-heading",
            &heading_line.to_string(),
            "第2章 新雨歇",
            "--out",
            "修订成品.epub",
            "原书.epub",
        ]),
        0,
    );
    assert_eq!(edited["results"][0]["result"]["epub_check"]["valid"], true);
    let body = body_xml(&fs::read(fixture.directory.join("修订成品.epub")).unwrap());
    assert!(body.contains("手工改写后的正文。"), "{body}");
    assert!(body.contains("插入的一行说明。"));
    assert!(body.contains("新雨歇"));
    let edited_nav = {
        let mut z = ZipArchive::new(Cursor::new(
            fs::read(fixture.directory.join("修订成品.epub")).unwrap(),
        ))
        .unwrap();
        entry_text(&mut z, "EPUB/nav.xhtml")
    };
    assert!(
        edited_nav.contains("新雨歇"),
        "重命名后的章名也应更新到目录：{edited_nav}"
    );
    assert!(!body.contains("笔趣阁"), "--apply-all 应清理广告行");
    assert!(body.contains("<img"), "清理与修订后插图仍保留");
    assert_internal_links_resolve(&fs::read(fixture.directory.join("修订成品.epub")).unwrap());

    // 只采纳指定建议行，其余建议行保留。
    fixture.output("部分采纳.txt");
    let partial = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            &fp,
            "--accept",
            &ad_line,
            "--out",
            "部分采纳.txt",
            "原书.epub",
        ]),
        0,
    );
    assert_eq!(partial["results"][0]["result"]["applied"], 1);
    let partial_txt = fs::read_to_string(fixture.directory.join("部分采纳.txt")).unwrap();
    assert!(!partial_txt.contains("笔趣阁"));
    assert!(partial_txt.contains("合成内容（本章未完）仍在。"));

    // 同一建议行既有 --accept 又有 --replace 时拒绝导出且不生成文件。
    fixture.output("冲突输出.txt");
    let conflict = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            &fp,
            "--accept",
            &ad_line,
            "--replace",
            &ad_line,
            "冲突修改",
            "--out",
            "冲突输出.txt",
            "原书.epub",
        ]),
        1,
    );
    assert!(!fixture.directory.join("冲突输出.txt").exists());
    let message = conflict["results"][0]["error"]["message"].as_str().unwrap();
    assert!(
        message.contains("明确选择") || message.contains("冲突"),
        "{message}"
    );

    // 含图片锚点的受保护行拒绝手工替换。
    fixture.output("图片行输出.txt");
    let image_edit = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            &fp,
            "--replace",
            &image_line.to_string(),
            "试图改图",
            "--out",
            "图片行输出.txt",
            "原书.epub",
        ]),
        1,
    );
    assert!(!fixture.directory.join("图片行输出.txt").exists());
    assert!(
        image_edit["results"][0]["error"]["message"]
            .as_str()
            .unwrap()
            .contains("无法编辑")
    );
}

#[test]
fn volume_start_uses_whole_book_chapter_index_from_structure() {
    let mut fixture = Fixture::new();
    write_rich_epub(&mut fixture, "多卷.epub");
    let structure = json(
        &fixture.run(["structure", "--json", "--titles", "多卷.epub"]),
        0,
    );
    let chapters: Vec<&Value> = structure["results"][0]["result"]["volumes"]
        .as_array()
        .unwrap()
        .iter()
        .flat_map(|v| v["chapters"].as_array().unwrap().iter())
        .collect();
    let target = chapters
        .iter()
        .find(|c| c["number"].as_u64() == Some(5))
        .unwrap();
    let whole_index = target["chapter_index"].as_u64().unwrap();
    assert_eq!(whole_index, 4);
    assert_eq!(target["chapter_index_in_volume"], 1);
    let fp = fingerprint_of(&fixture, "多卷.epub");

    fixture.output("拆卷.epub");
    let exported = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            &fp,
            "--volume-start",
            &whole_index.to_string(),
            "归途下卷",
            "--out",
            "拆卷.epub",
            "多卷.epub",
        ]),
        0,
    );
    assert_eq!(
        exported["results"][0]["result"]["epub_check"]["valid"],
        true
    );
    assert_eq!(exported["results"][0]["result"]["volumes"], 3);

    // 重导入导出的 EPUB，核对「归途下卷」下面第一章就是第5章，而不是错切到第2章。
    let reimported = json(
        &fixture.run(["structure", "--json", "--titles", "拆卷.epub"]),
        0,
    );
    let vols = reimported["results"][0]["result"]["volumes"]
        .as_array()
        .unwrap();
    let named = vols
        .iter()
        .find(|v| v["name"].as_str() == Some("归途下卷"))
        .expect("应存在新拆出的归途下卷");
    assert!(
        named["chapters"][0]["number"].as_u64() == Some(5)
            || named["chapters"][0]["title"]
                .as_str()
                .unwrap_or("")
                .contains("归途"),
        "{named}"
    );
}

#[test]
#[allow(clippy::too_many_lines)]
fn oversized_epub_emits_warning_and_supports_split_plan_and_split() {
    let mut fixture = Fixture::new();
    let long_para = format!("<p>{}</p>", "合成段落文字甲乙丙丁戊己庚辛。".repeat(28));
    let mut long_chapter = String::from("<h1 id=\"big\">第1章 长章</h1>");
    for _ in 0..60 {
        long_chapter.push_str(&long_para);
    }
    let opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>合成超长章EPUB</dc:title><dc:language>zh-CN</dc:language><dc:identifier>urn:uuid:00000000-0000-0000-0000-000000000001</dc:identifier></metadata>
    <manifest><item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/><item id="b" href="b.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="a"/><itemref idref="b"/></spine></package>"#;
    let nav = r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol><li><a href="a.xhtml#big">第1章 长章</a></li><li><a href="b.xhtml#tail">第2章 短章</a></li></ol></nav></body></html>"#;
    let a = page(&long_chapter);
    let b = page(r#"<h1 id="tail">第2章 短章</h1><p>短章正文。</p>"#);
    fixture.file(
        "长书.epub",
        write_zip(
            &[
                ("mimetype", b"application/epub+zip"),
                ("META-INF/container.xml", CONTAINER.as_bytes()),
                ("OEBPS/package.opf", opf.as_bytes()),
                ("OEBPS/nav.xhtml", nav.as_bytes()),
                ("OEBPS/a.xhtml", a.as_bytes()),
                ("OEBPS/b.xhtml", b.as_bytes()),
            ],
            true,
        ),
    );

    let fp = fingerprint_of(&fixture, "长书.epub");
    let structure = json(
        &fixture.run(["structure", "--json", "--summary", "长书.epub"]),
        0,
    );
    assert_eq!(
        structure["results"][0]["result"]["oversized_chapters"]
            .as_array()
            .unwrap()
            .len(),
        1
    );

    fixture.output("长书默认.epub");
    let exported = json(
        &fixture.run(["export", "--json", "--out", "长书默认.epub", "长书.epub"]),
        0,
    );
    assert!(
        exported["results"][0]["result"]["warnings"]
            .as_array()
            .is_some_and(|w| !w.is_empty()),
        "EPUB 输入超大章也应给出 warnings：{exported}"
    );

    let plan = json(
        &fixture.run([
            "split-plan",
            "--json",
            "--fingerprint",
            &fp,
            "--chapter",
            "0",
            "长书.epub",
        ]),
        0,
    );
    let plan_result = &plan["results"][0]["result"];
    let cuts = plan_result["cuts"].as_array().unwrap();
    assert!(!cuts.is_empty(), "{plan}");

    let mut args = vec![
        "export".to_owned(),
        "--json".to_owned(),
        "--fingerprint".to_owned(),
        fp.clone(),
    ];
    for cut in cuts {
        args.push("--split".to_owned());
        args.push("0".to_owned());
        args.push(cut["line"].as_u64().unwrap().to_string());
        args.push(cut["heading"].as_str().unwrap().to_owned());
    }
    args.push("--out".to_owned());
    args.push("切分后.epub".to_owned());
    args.push("长书.epub".to_owned());
    fixture.output("切分后.epub");
    let split = json(&fixture.run(&args), 0);
    let result = &split["results"][0]["result"];
    assert_eq!(result["epub_check"]["valid"], true, "{split}");
    assert_eq!(result["chapters"].as_u64().unwrap(), 2 + cuts.len() as u64);
    let split_bytes = fs::read(fixture.directory.join("切分后.epub")).unwrap();
    let split_body = body_xml(&split_bytes);
    for cut in cuts {
        assert!(
            split_body.contains(cut["heading"].as_str().unwrap()),
            "切分出的新章标题应在正文中成章：{split_body}"
        );
    }
    assert_internal_links_resolve(&split_bytes);
    let mut split_zip = open_zip(&fixture.directory.join("切分后.epub"));
    let split_nav = entry_text(&mut split_zip, "EPUB/nav.xhtml");
    assert!(
        split_nav.contains("第1章 长章") && split_nav.contains("第2章 短章"),
        "原多级目录条目保留：{split_nav}"
    );

    // 不带指纹强行 --split 在参数阶段拒绝并点名 --fingerprint。
    let missing_fp = fixture.run([
        "export",
        "--json",
        "--split",
        "0",
        "10",
        "第9章 新章",
        "--out",
        "未生成.epub",
        "长书.epub",
    ]);
    assert_eq!(missing_fp.status.code(), Some(2));
    assert!(
        String::from_utf8(missing_fp.stdout)
            .unwrap()
            .contains("--fingerprint")
    );
}

#[test]
fn batch_state_file_with_epub_inputs_saves_and_resumes() {
    let mut fixture = Fixture::new();
    write_rich_epub(&mut fixture, "甲.epub");
    write_rich_epub(&mut fixture, "乙.epub");
    fixture.output("甲-整理.epub");
    fixture.output("乙-整理.epub");

    let marker = fixture.file("stop.flag", b"stop");
    let cancelled = fixture.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--cancel-file",
        "stop.flag",
        "--out-dir",
        ".",
        "--format",
        "epub",
        "甲.epub",
        "乙.epub",
    ]);
    assert_eq!(cancelled.status.code(), Some(130));

    fs::remove_file(&marker).unwrap();
    let resumed = json(
        &fixture.run([
            "export",
            "--json",
            "--state-file",
            "batch.json",
            "--resume",
            "--cancel-file",
            "stop.flag",
            "--out-dir",
            ".",
            "--format",
            "epub",
            "甲.epub",
            "乙.epub",
        ]),
        0,
    );
    assert_eq!(resumed["results"].as_array().unwrap().len(), 2);
    assert!(fixture.directory.join("甲-整理.epub").is_file());
    assert!(fixture.directory.join("乙-整理.epub").is_file());

    let mismatch_run = fixture.run([
        "export",
        "--json",
        "--state-file",
        "batch.json",
        "--resume",
        "--apply-all",
        "--out-dir",
        ".",
        "--format",
        "epub",
        "甲.epub",
        "乙.epub",
    ]);
    assert_eq!(String::from_utf8_lossy(&mismatch_run.stderr), "");
    let mismatch = json(&mismatch_run, 1);
    assert_eq!(mismatch["error"]["code"], "state_mismatch", "{mismatch}");
    assert!(
        mismatch["error"]["message"]
            .as_str()
            .unwrap()
            .contains("导出参数不匹配"),
        "{mismatch}"
    );
    assert_eq!(mismatch["results"].as_array().unwrap().len(), 0);
}

#[test]
fn epub_error_paths_are_structured_and_write_no_partial_files() {
    let mut fixture = Fixture::new();
    fixture.file("坏档.epub", b"this is not a zip archive");
    let pure_opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>纯图片样书</dc:title><dc:language>zh-CN</dc:language></metadata><manifest><item id="p" href="p.xhtml" media-type="application/xhtml+xml"/><item id="i" href="pic.png" media-type="image/png"/></manifest><spine><itemref idref="p"/></spine></package>"#;
    let pure_page = r#"<html xmlns="http://www.w3.org/1999/xhtml"><body><p><img src="pic.png"/></p></body></html>"#;
    fixture.file(
        "纯图.epub",
        write_zip(
            &[
                ("mimetype", b"application/epub+zip"),
                ("META-INF/container.xml", CONTAINER.as_bytes()),
                ("OEBPS/package.opf", pure_opf.as_bytes()),
                ("OEBPS/p.xhtml", pure_page.as_bytes()),
                ("OEBPS/pic.png", RED_PNG),
            ],
            true,
        ),
    );
    fixture.file("小说.mobi", b"not supported");

    let missing = json(&fixture.run(["structure", "--json", "缺失.epub"]), 1);
    assert_eq!(missing["results"][0]["error"]["code"], "read_failed");
    assert_eq!(missing["results"][0]["error"]["kind"], "not_found");
    assert!(missing["results"][0]["error"]["message"].is_string());

    for file in ["坏档.epub", "纯图.epub", "小说.mobi"] {
        for command in ["inspect", "structure", "headings"] {
            let report = json(&fixture.run([command, "--json", file]), 1);
            let error = &report["results"][0]["error"];
            assert!(error["code"].is_string(), "{command} {file}: {report}");
            assert!(error["message"].as_str().is_some_and(|s| !s.is_empty()));
            if file == "小说.mobi" {
                assert_eq!(error["code"], "unsupported_extension");
            }
        }
    }

    fixture.output("坏档输出.epub");
    let bad_export = json(
        &fixture.run(["export", "--json", "--out", "坏档输出.epub", "坏档.epub"]),
        1,
    );
    assert_eq!(bad_export["results"][0]["error"]["code"], "export_failed");
    assert!(!fixture.directory.join("坏档输出.epub").exists());

    fixture.output("纯图输出.epub");
    let pure_export = json(
        &fixture.run(["export", "--json", "--out", "纯图输出.epub", "纯图.epub"]),
        1,
    );
    let message = pure_export["results"][0]["error"]["message"]
        .as_str()
        .unwrap();
    assert!(
        message.contains("纯图片") || message.contains("没有可提取的文字"),
        "{message}"
    );
    assert!(!fixture.directory.join("纯图输出.epub").exists());

    // 坏计划字段仍给出点名报错。
    fixture.output("计划失败.epub");
    fixture.file(
        "bad-plan.json",
        r#"{"schema_version":1,"layout":{"preserve_source_css_typo":true}}"#,
    );
    let bad_plan = json(
        &fixture.run([
            "export",
            "--json",
            "--plan",
            "bad-plan.json",
            "--out",
            "计划失败.epub",
            "坏档.epub",
        ]),
        1,
    );
    assert!(!fixture.directory.join("计划失败.epub").exists());
    let plan_msg = bad_plan["results"][0]["error"]["message"].as_str().unwrap();
    assert!(
        plan_msg.contains("preserve_source_css_typo") || plan_msg.contains("unknown field"),
        "{plan_msg}"
    );
}

#[test]
#[cfg(windows)]
fn epub_exports_to_azw3_and_kfx_via_cli() {
    let mut fixture = Fixture::new();
    write_rich_epub(&mut fixture, "原书.epub");
    fixture.output("转出.azw3");
    fixture.output("转出.kfx");
    let azw3 = json(
        &fixture.run(["export", "--json", "--out", "转出.azw3", "原书.epub"]),
        0,
    );
    assert_eq!(azw3["results"][0]["result"]["epub_check"], Value::Null);
    assert_eq!(
        &fs::read(fixture.directory.join("转出.azw3")).unwrap()[60..68],
        b"BOOKMOBI"
    );
    let kfx = json(
        &fixture.run(["export", "--json", "--out", "转出.kfx", "原书.epub"]),
        0,
    );
    assert_eq!(kfx["results"][0]["result"]["chapters"], 5);
    assert!(
        fs::read(fixture.directory.join("转出.kfx"))
            .unwrap()
            .starts_with(b"CONT")
    );
}

#[test]
fn exported_epub_reimports_into_cli_review_and_export_with_fingerprint() {
    let mut fixture = Fixture::new();
    write_rich_epub(&mut fixture, "初稿.epub");
    fixture.output("一次.epub");
    fixture.output("二次.epub");
    json(
        &fixture.run(["export", "--json", "--out", "一次.epub", "初稿.epub"]),
        0,
    );
    let fp = fingerprint_of(&fixture, "一次.epub");
    let exported = json(
        &fixture.run([
            "export",
            "--json",
            "--fingerprint",
            &fp,
            "--out",
            "二次.epub",
            "一次.epub",
        ]),
        0,
    );
    assert_eq!(exported["results"][0]["result"]["source_hash"], fp);
    assert_eq!(
        exported["results"][0]["result"]["epub_check"]["valid"],
        true
    );
    assert_internal_links_resolve(&fs::read(fixture.directory.join("二次.epub")).unwrap());
}
