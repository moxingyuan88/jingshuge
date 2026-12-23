//! 第一批富结构 EPUB 导入与导出的合成样书测试。全部使用合成文本、临时目录与内存字节。
use std::collections::HashMap;
use std::fs;
use std::io::{Cursor, Read as _, Write as _};
use std::path::Path;

use zip::ZipArchive;

use super::{IMAGE_TOKEN, import_checked};
use crate::api::{
    BookMetadata, DesktopPlan, LayoutPlan, ReviewEdit, analyze_txt_book, preview_chapter_split,
    review_book,
};
use crate::workflow::{
    self, Edition, ExportOptions, Revision, Selection, export_edition, preview_line,
};

const CONTAINER: &str = r#"<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="OEBPS/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#;

fn png_bytes() -> Vec<u8> {
    b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\x01\0\0\0\x01\x08\x04\0\0\0\xb5\x1c\x0c\x02\0\0\0\x0bIDATx\xdac\x64\xf8\x0f\0\x01\x05\x01\x01\x27\x18\xe3\x66\0\0\0\0IEND\xaeB\x60\x82".to_vec()
}

fn jpeg_bytes(tag: u8) -> Vec<u8> {
    vec![
        0xFF,
        0xD8,
        0xFF,
        0xE0,
        0x00,
        0x10,
        b'J',
        b'F',
        b'I',
        b'F',
        0x00,
        0x01,
        tag,
        tag.wrapping_add(1),
        0xFF,
        0xD9,
    ]
}

fn gif_bytes() -> Vec<u8> {
    b"GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\x00\x00\x00".to_vec()
}

fn webp_bytes() -> Vec<u8> {
    b"RIFF\x24\x00\x00\x00WEBPVP8 \x10\x00\x00\x00".to_vec()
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

struct Fixture {
    zip: Vec<u8>,
    cover_jpg: Vec<u8>,
    body_jpg: Vec<u8>,
    png: Vec<u8>,
    gif: Vec<u8>,
    webp: Vec<u8>,
}

fn rich_fixture() -> Fixture {
    let opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
    <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
    <dc:title>合成<em>书稿</em></dc:title><dc:creator>甲作者</dc:creator>
    <dc:contributor id='tr'>乙译者</dc:contributor><meta refines='#tr' property="role" scheme="marc:relators">trl</meta>
    <dc:publisher>合成出版社</dc:publisher><dc:description>合成简介正文，描述原书内容。</dc:description>
    <dc:identifier id="isbn">urn:isbn:978-7-115-42802-8</dc:identifier>
    <dc:language>zh-CN</dc:language><dc:subject>合成分类甲</dc:subject><dc:subject>合成分类乙</dc:subject>
    <dc:subject>合成分类甲</dc:subject></metadata>
    <manifest>
    <item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
    <item id="cov" href="images/cover.jpg" media-type="image/jpeg" properties="cover-image"/>
    <item id="p1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="p2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
    <item id="im1" href="images/a.png" media-type="image/png"/>
    <item id="im2" href="images/b.jpg" media-type="image/jpeg"/>
    <item id="im3" href="images/g.gif" media-type="image/gif"/>
    <item id="im4" href="images/w.webp" media-type="image/webp"/>
    <item id="im5" href="images/vec.svg" media-type="image/svg+xml"/>
    </manifest><spine><itemref idref="p1"/><itemref idref="p2"/></spine></package>"#;
    let nav = r#"<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
    <nav epub:type="toc"><ol>
      <li><a href="text/ch1.xhtml#c1">第一辑 春雨集</a><ol>
        <li><a href="text/ch1.xhtml#c1">第1章 春雨</a><ol>
          <li><a href="text/ch1.xhtml#s1">第一节 雨前</a></li>
        </ol></li>
        <li><a href="text/ch2.xhtml#c2">第2章 雨后</a></li>
      </ol></li>
      <li><a href="https://example.invalid/outside">外部链接不导入</a></li>
    </ol></nav></body></html>"#;
    let ch1 = r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
    <h1 id="c1">第1章 春雨</h1>
    <p id="s1">雨前段落，第一行软换行<br/>第二行软换行。</p>
    <figure><img src="../images/a.png" alt="雨景插图"/><figcaption>图一 雨景</figcaption></figure>
    <p>段落中有行内小图<img src="../images/b.jpg" alt="小图"/>后面紧跟文字。</p>
    <div><img src="../images/b.jpg"/><img src="../images/g.gif"/></div>
    <p>普通宣传行供手工删除测试。</p>
    </body></html>"#;
    let ch2 = r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
    <h2 id="c2">第2章 雨后</h2>
    <p>雨后空气很清新，窗外有新绿。</p>
    <p><img src="../images/w.webp" alt="webp插图"/></p>
    <p><img src="../images/vec.svg" alt="矢量插画"/></p>
    </body></html>"#;
    let cover_jpg = jpeg_bytes(10);
    let body_jpg = jpeg_bytes(40);
    let png = png_bytes();
    let gif = gif_bytes();
    let webp = webp_bytes();
    let svg = br#"<svg xmlns="http://www.w3.org/2000/svg"><rect width="1" height="1"/></svg>"#;
    let zip = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/package.opf", opf.as_bytes()),
        ("OEBPS/nav.xhtml", nav.as_bytes()),
        ("OEBPS/text/ch1.xhtml", ch1.as_bytes()),
        ("OEBPS/text/ch2.xhtml", ch2.as_bytes()),
        ("OEBPS/images/cover.jpg", &cover_jpg),
        ("OEBPS/images/a.png", &png),
        ("OEBPS/images/b.jpg", &body_jpg),
        ("OEBPS/images/g.gif", &gif),
        ("OEBPS/images/w.webp", &webp),
        ("OEBPS/images/vec.svg", svg),
    ]);
    Fixture {
        zip,
        cover_jpg,
        body_jpg,
        png,
        gif,
        webp,
    }
}

fn read_zip_text(zip: &mut ZipArchive<Cursor<&[u8]>>, name: &str) -> String {
    let mut s = String::new();
    zip.by_name(name)
        .unwrap_or_else(|e| panic!("缺少压缩包条目 {name}: {e}"))
        .read_to_string(&mut s)
        .unwrap();
    s
}

fn read_zip_bytes(zip: &mut ZipArchive<Cursor<&[u8]>>, name: &str) -> Vec<u8> {
    let mut b = Vec::new();
    zip.by_name(name)
        .unwrap_or_else(|e| panic!("缺少压缩包条目 {name}: {e}"))
        .read_to_end(&mut b)
        .unwrap();
    b
}

fn max_tree_depth(doc: &roxmltree::Document<'_>, tag: &str) -> usize {
    doc.descendants()
        .filter(|n| n.has_tag_name(tag))
        .map(|n| n.ancestors().filter(|a| a.has_tag_name(tag)).count() + 1)
        .max()
        .unwrap_or(0)
}

fn body_page_names(zip: &ZipArchive<Cursor<&[u8]>>) -> Vec<String> {
    let mut names: Vec<String> = zip
        .file_names()
        .filter_map(Result::ok)
        .filter(|n| n.starts_with("EPUB/p") && n.ends_with(".xhtml"))
        .map(std::borrow::Cow::into_owned)
        .collect();
    names.sort();
    names
}

/// 核心 EPUB 结构完整性校验：XML 合法、manifest/spine/图片声明齐全、目录与 NCX 链接零死链、
/// NCX playOrder 严格递增。返回（nav 链接数，nav 最大 ol 层数，NCX 最大 navPoint 层数）。
#[allow(clippy::too_many_lines)]
fn assert_epub_integrity(bytes: &[u8]) -> (usize, usize, usize) {
    let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
    assert_eq!(read_zip_text(&mut zip, "mimetype"), "application/epub+zip");
    let opf_text = read_zip_text(&mut zip, "EPUB/package.opf");
    let opf = roxmltree::Document::parse(&opf_text).unwrap();
    let mut manifest: HashMap<String, (String, String)> = HashMap::new();
    for item in opf.descendants().filter(|n| n.has_tag_name("item")) {
        manifest.insert(
            item.attribute("id").unwrap().to_owned(),
            (
                item.attribute("href").unwrap().to_owned(),
                item.attribute("media-type").unwrap_or("").to_owned(),
            ),
        );
    }
    for (href, _) in manifest.values() {
        assert!(
            zip.index_for_name(&format!("EPUB/{href}")).is_some(),
            "manifest 目标不存在: {href}"
        );
    }
    for ir in opf.descendants().filter(|n| n.has_tag_name("itemref")) {
        assert!(manifest.contains_key(ir.attribute("idref").unwrap()));
    }

    let mut all_xhtml: Vec<String> = zip
        .file_names()
        .filter_map(Result::ok)
        .filter(|n| n.starts_with("EPUB/") && n.ends_with(".xhtml"))
        .map(std::borrow::Cow::into_owned)
        .collect();
    all_xhtml.sort();
    let mut checked_links = Vec::new();
    let mut max_nav_ol = 0;
    let mut nav_links = 0;
    for page_path in &all_xhtml {
        let page_text = read_zip_text(&mut zip, page_path);
        assert!(!page_text.contains('\0'), "{page_path} 正文页不得含 NUL");
        let doc = roxmltree::Document::parse(&page_text).unwrap();
        for img in doc.descendants().filter(|n| n.has_tag_name("img")) {
            let src = img.attribute("src").unwrap();
            assert!(
                !src.contains(':') && !src.starts_with('/'),
                "图片 src 必须为包内相对路径: {src}"
            );
            assert!(
                zip.index_for_name(&format!("EPUB/{src}")).is_some(),
                "图片文件不在包内: {src}"
            );
            assert!(
                manifest
                    .values()
                    .any(|(href, mime)| href == src && mime.starts_with("image/")),
                "图片未在 manifest 声明对应 media-type: {src}"
            );
        }
        if page_path.ends_with("nav.xhtml") {
            if let Some(nav_node) = doc.descendants().find(|n| n.has_tag_name("nav")) {
                let nav_anchors: Vec<_> = nav_node
                    .descendants()
                    .filter(|n| n.has_tag_name("a"))
                    .collect();
                nav_links = nav_anchors.len();
                for a in nav_anchors {
                    checked_links.push(a.attribute("href").unwrap().to_owned());
                }
            }
            max_nav_ol = max_tree_depth(&doc, "ol");
        }
    }

    let ncx_text = read_zip_text(&mut zip, "EPUB/toc.ncx");
    let ncx = roxmltree::Document::parse(&ncx_text).unwrap();
    let mut last_order = 0;
    for np in ncx.descendants().filter(|n| n.has_tag_name("navPoint")) {
        let order: usize = np.attribute("playOrder").unwrap().parse().unwrap();
        assert!(order > last_order, "NCX playOrder 必须严格递增");
        last_order = order;
        let label: String = np
            .children()
            .find(|n| n.has_tag_name("navLabel"))
            .into_iter()
            .flat_map(|l| l.descendants())
            .filter(roxmltree::Node::is_text)
            .map(|t| t.text().unwrap_or(""))
            .collect();
        assert!(!label.trim().is_empty(), "NCX navLabel 不能为空");
        checked_links.push(
            np.children()
                .find(|n| n.has_tag_name("content"))
                .unwrap()
                .attribute("src")
                .unwrap()
                .to_owned(),
        );
    }
    let max_ncx_depth = max_tree_depth(&ncx, "navPoint");

    for link in checked_links {
        let (file, frag) = link.split_once('#').unwrap_or((link.as_str(), ""));
        assert!(
            file.starts_with('p')
                && Path::new(file)
                    .extension()
                    .is_some_and(|ext| ext.eq_ignore_ascii_case("xhtml")),
            "目录链接应指向正文页: {link}"
        );
        let target_xml = read_zip_text(&mut zip, &format!("EPUB/{file}"));
        let target_doc = roxmltree::Document::parse(&target_xml).unwrap();
        assert!(
            target_doc
                .descendants()
                .any(|n| n.attribute("id") == Some(frag)),
            "目录链接锚点不存在（死链）: {link}"
        );
    }
    (nav_links, max_nav_ol, max_ncx_depth)
}

fn body_img_count(bytes: &[u8]) -> usize {
    let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
    let names = body_page_names(&zip);
    let mut total = 0;
    for name in names {
        let xml_text = read_zip_text(&mut zip, &name);
        let doc = roxmltree::Document::parse(&xml_text).unwrap();
        total += doc.descendants().filter(|n| n.has_tag_name("img")).count();
    }
    total
}

fn body_image_block_count(bytes: &[u8]) -> usize {
    let mut zip = ZipArchive::new(Cursor::new(bytes)).unwrap();
    let names = body_page_names(&zip);
    let mut total = 0;
    for name in names {
        let xml_text = read_zip_text(&mut zip, &name);
        let doc = roxmltree::Document::parse(&xml_text).unwrap();
        for p in doc
            .descendants()
            .filter(|n| n.has_tag_name("p") && n.attribute("class") == Some("jsg-image"))
        {
            let style = p.attribute("style").unwrap_or("");
            assert!(
                style.contains("text-indent:0"),
                "独立图片块必须关闭首行缩进"
            );
            assert!(
                p.descendants()
                    .filter(roxmltree::Node::is_text)
                    .all(|t| !t.text().unwrap_or("").contains('\u{3000}')),
                "独立图片块内不得插入全角缩进空格"
            );
            assert_eq!(p.descendants().filter(|d| d.has_tag_name("br")).count(), 0);
            assert_eq!(p.descendants().filter(|d| d.has_tag_name("img")).count(), 1);
            total += 1;
        }
    }
    total
}

fn do_export(
    path: &Path,
    out: &Path,
    fp: &str,
    edits: &[ReviewEdit],
    revisions: &[Revision],
    plan: &DesktopPlan,
) {
    export_edition(
        path,
        out,
        &ExportOptions {
            expected: Some(fp),
            allow: &[],
            selection: Selection::Desktop(edits, revisions, plan),
            title: "合成书稿",
        },
        &Edition::default(),
        |_| Ok(()),
    )
    .unwrap();
}

fn plan_with(merge_lines: bool) -> DesktopPlan {
    plan_with_layout(merge_lines, "no-indent")
}

fn plan_with_layout(merge_lines: bool, reader_layout: &str) -> DesktopPlan {
    DesktopPlan {
        layout: LayoutPlan {
            reader_layout: reader_layout.into(),
            merge_lines,
            ..LayoutPlan::default()
        },
        ..DesktopPlan::default()
    }
}

#[test]
#[allow(clippy::too_many_lines)]
fn rich_epub_preserves_images_metadata_cover_and_multilevel_toc_roundtrip() {
    let fx = rich_fixture();
    let dir = tempfile::tempdir().unwrap();
    let source = dir.path().join("source.epub");
    fs::write(&source, &fx.zip).unwrap();
    let src_str = source.to_string_lossy().into_owned();

    let ws = analyze_txt_book(src_str.clone()).unwrap();
    assert_eq!(ws.suggested_title.as_deref(), Some("合成书稿"));
    assert_eq!(ws.suggested_author.as_deref(), Some("甲作者"));
    assert_eq!(ws.metadata.translator, "乙译者");
    assert_eq!(ws.metadata.publisher, "合成出版社");
    assert_eq!(ws.metadata.isbn, "9787115428028");
    assert_eq!(ws.metadata.language, "zh-CN");
    assert_eq!(ws.metadata.subjects, vec!["合成分类甲", "合成分类乙"]);
    assert!(ws.metadata.description.contains("合成简介正文"));
    assert_eq!(ws.cover_bytes, fx.cover_jpg);
    assert_eq!(ws.volume_count, 1);
    assert_eq!(ws.chapter_count, 2);
    assert!(!ws.loose);
    assert_eq!(ws.volumes[0].name, "第一辑 春雨集");

    let (text, _, info) = import_checked(&source).unwrap();
    assert_eq!(info.images.len(), 5);
    let expected_text = format!(
        "第1章 春雨\n雨前段落，第一行软换行\u{2028}第二行软换行。\n{IMAGE_TOKEN}\n图一 雨景\n段落中有行内小图{IMAGE_TOKEN}后面紧跟文字。\n{IMAGE_TOKEN}\n{IMAGE_TOKEN}\n普通宣传行供手工删除测试。\n第2章 雨后\n雨后空气很清新，窗外有新绿。\n{IMAGE_TOKEN}\n矢量插画"
    );
    assert_eq!(text, expected_text);
    let outline = info.outline.as_ref().unwrap();
    assert_eq!(outline.toc.len(), 1, "外部链接不得进入原目录树");
    assert_eq!(outline.toc[0].label, "第一辑 春雨集");
    assert_eq!(outline.toc[0].children.len(), 2);
    assert_eq!(outline.toc[0].children[0].children[0].label, "第一节 雨前");
    assert_eq!(outline.toc[0].children[0].children[0].line, 2);

    let review = review_book(src_str.clone(), ws.fingerprint.clone(), vec![], 0).unwrap();
    for row in &review.rows {
        assert!(!row.original.contains('\0'));
        assert!(!matches!(row.line, 3 | 6 | 7 | 11));
    }
    for protected in [3, 6, 7, 11] {
        assert!(preview_line(&source, &ws.fingerprint, &[], protected).is_err());
    }

    let out_a = dir.path().join("out_a.epub");
    do_export(
        &source,
        &out_a,
        &ws.fingerprint,
        &[],
        &[],
        &plan_with(false),
    );
    let bytes_a = fs::read(&out_a).unwrap();
    let (nav_links, max_ol, max_ncx) = assert_epub_integrity(&bytes_a);
    assert_eq!(nav_links, 4, "原目录 4 个有效条目应全部保留");
    assert!(max_ol >= 3, "多级目录层级未保留: {max_ol}");
    assert!(max_ncx >= 3, "NCX 多级目录层级未保留: {max_ncx}");
    assert_eq!(body_img_count(&bytes_a), 5);
    assert_eq!(body_image_block_count(&bytes_a), 4);

    let mut zip_a = ZipArchive::new(Cursor::new(bytes_a.as_slice())).unwrap();
    assert_eq!(read_zip_bytes(&mut zip_a, "EPUB/cover.jpg"), fx.cover_jpg);
    assert!(zip_a.index_for_name("EPUB/cover.png").is_none());
    assert!(read_zip_text(&mut zip_a, "EPUB/cover.xhtml").contains(r#"src="cover.jpg""#));
    assert_eq!(read_zip_bytes(&mut zip_a, "EPUB/images/img1.png"), fx.png);
    assert_eq!(
        read_zip_bytes(&mut zip_a, "EPUB/images/img2.jpg"),
        fx.body_jpg
    );
    assert_eq!(read_zip_bytes(&mut zip_a, "EPUB/images/img3.gif"), fx.gif);
    assert_eq!(read_zip_bytes(&mut zip_a, "EPUB/images/img4.webp"), fx.webp);
    assert!(zip_a.index_for_name("EPUB/images/img5.webp").is_none());
    let opf_a = read_zip_text(&mut zip_a, "EPUB/package.opf");
    assert!(opf_a.contains(r#"href="cover.jpg" media-type="image/jpeg" properties="cover-image""#));
    assert!(opf_a.contains(r#"href="images/img4.webp" media-type="image/webp""#));
    assert!(opf_a.contains("urn:isbn:9787115428028"));
    assert!(
        opf_a.contains("合成出版社") && opf_a.contains("乙译者") && opf_a.contains("合成分类甲")
    );
    let nav_a = read_zip_text(&mut zip_a, "EPUB/nav.xhtml");
    assert!(
        nav_a.contains(">第1章 春雨</a>"),
        "目录标签保持原样不加合成序号前缀"
    );
    assert!(nav_a.contains(">第一节 雨前</a>"));
    drop(zip_a);

    let (text_back, _, info_back) = import_checked(&out_a).unwrap();
    assert_eq!(
        text_back, text,
        "富导出后重新导入必须字节级还原行与图片位置"
    );
    assert_eq!(info_back.images.len(), 5);

    let out_b = dir.path().join("out_b.epub");
    do_export(&source, &out_b, &ws.fingerprint, &[], &[], &plan_with(true));
    let bytes_b = fs::read(&out_b).unwrap();
    assert_epub_integrity(&bytes_b);
    assert_eq!(body_image_block_count(&bytes_b), 4);
    let (text_back_b, _, _) = import_checked(&out_b).unwrap();
    assert_eq!(
        text_back_b, text,
        "Merge 模式下图片与 <br/> 行仍保持原行位置"
    );

    let out_txt = dir.path().join("out_txt.txt");
    workflow::export_checked(
        &source,
        &out_txt,
        &ExportOptions {
            expected: Some(&ws.fingerprint),
            allow: &[],
            selection: Selection::None,
            title: "合成书稿",
        },
        |_| Ok(()),
    )
    .unwrap();
    let exported_txt_body = fs::read_to_string(&out_txt).unwrap();
    assert!(!exported_txt_body.contains('\0'));
    assert_eq!(exported_txt_body.matches("[插图]").count(), 5);
    assert!(exported_txt_body.contains("雨前段落，第一行软换行\n第二行软换行。"));
}

#[test]
fn rich_epub_manual_split_and_user_cover_override_stay_consistent() {
    let fx = rich_fixture();
    let dir = tempfile::tempdir().unwrap();
    let source = dir.path().join("source.epub");
    fs::write(&source, &fx.zip).unwrap();
    let src_str = source.to_string_lossy().into_owned();
    let ws = analyze_txt_book(src_str.clone()).unwrap();

    let revisions = [
        Revision::RenameHeading(1, "第1章 改后的春题".to_owned()),
        Revision::Replace(8, "手工改写后的说明正文。".to_owned()),
    ];

    let mut custom_plan = plan_with(false);
    custom_plan.cover_png = fx.png.clone();
    custom_plan.metadata = BookMetadata {
        publisher: "用户指定出版社".into(),
        language: "zh-CN".into(),
        ..BookMetadata::default()
    };
    let out = dir.path().join("out_rev.epub");
    do_export(
        &source,
        &out,
        &ws.fingerprint,
        &[],
        &revisions,
        &custom_plan,
    );
    let bytes = fs::read(&out).unwrap();
    assert_epub_integrity(&bytes);
    assert_eq!(body_img_count(&bytes), 5, "修订后所有插图仍全部保留");

    let mut zip = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert_eq!(read_zip_bytes(&mut zip, "EPUB/cover.png"), fx.png);
    assert!(zip.index_for_name("EPUB/cover.jpg").is_none());
    let opf = read_zip_text(&mut zip, "EPUB/package.opf");
    assert!(opf.contains("用户指定出版社"));
    assert!(!opf.contains("<dc:publisher>合成出版社</dc:publisher>"));
    assert!(opf.contains("乙译者") && opf.contains("urn:isbn:9787115428028"));
    drop(zip);

    let (rev_text, _, _) = import_checked(&out).unwrap();
    assert_eq!(rev_text.matches(IMAGE_TOKEN).count(), 5);
    assert!(rev_text.contains("第1章 改后的春题\n雨前段落"));
    assert!(rev_text.contains("手工改写后的说明正文。\n第2章 雨后"));
    let pos_img = rev_text.find(IMAGE_TOKEN).unwrap();
    let pos_cap = rev_text.find("图一 雨景").unwrap();
    assert!(pos_img < pos_cap, "插图仍位于图注之前，未发生位移");
}

#[test]
fn pure_image_and_fixed_layout_epub_rejected_with_clear_message() {
    let opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><manifest>
    <item id="p" href="p1.xhtml" media-type="application/xhtml+xml"/>
    <item id="im" href="a.png" media-type="image/png"/></manifest>
    <spine><itemref idref="p"/></spine></package>"#;
    let page = r#"<html><body><p><img src="a.png"/></p><p><img src="a.png"/></p></body></html>"#;
    let png = png_bytes();
    let zip = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/package.opf", opf.as_bytes()),
        ("OEBPS/p1.xhtml", page.as_bytes()),
        ("OEBPS/a.png", &png),
    ]);
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("pure_images.epub");
    fs::write(&path, zip).unwrap();
    let err = analyze_txt_book(path.to_string_lossy().into_owned())
        .err()
        .expect("纯图片书必须被拒绝");
    assert!(
        err.message.contains("纯图片") && err.message.contains("不支持"),
        "错误提示应明确纯图片不支持: {}",
        err.message
    );
}

#[test]
fn epub2_ncx_multilevel_tree_and_legacy_cover_are_preserved() {
    let opf = r#"<package version="2.0">
    <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>旧版合成书</dc:title><dc:creator>旧版作者</dc:creator><dc:contributor>旧版译者</dc:contributor><dc:language>zh-CN</dc:language></metadata>
    <manifest>
    <meta name="cover" content="coverimg"/>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="coverimg" href="cover.png" media-type="image/png"/>
    <item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/>
    <item id="p2" href="p2.xhtml" media-type="application/xhtml+xml"/>
    </manifest><spine toc="ncx"><itemref idref="p1"/><itemref idref="p2"/></spine></package>"#;
    let ncx = r#"<ncx><navMap>
      <navPoint id="n1" playOrder="1"><navLabel><text>上篇</text></navLabel><content src="p1.xhtml"/>
        <navPoint id="n2" playOrder="2"><navLabel><text>起始章</text></navLabel><content src="p1.xhtml#s1"/>
          <navPoint id="n3" playOrder="3"><navLabel><text>细目一</text></navLabel><content src="p1.xhtml#s2"/></navPoint>
        </navPoint>
      </navPoint>
      <navPoint id="n4" playOrder="4"><navLabel><text>收尾章</text></navLabel><content src="p2.xhtml"/></navPoint>
    </navMap></ncx>"#;
    let p1 = r#"<html><body><h1 id="s1">起始章</h1><p>起始段落。</p><h3 id="s2">细目一</h3><p>细目正文。</p></body></html>"#;
    let p2 = r#"<html><body><h1 id="top">收尾章</h1><p>收尾段落。</p></body></html>"#;
    let png = png_bytes();
    let zip_bytes = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/package.opf", opf.as_bytes()),
        ("OEBPS/toc.ncx", ncx.as_bytes()),
        ("OEBPS/cover.png", &png),
        ("OEBPS/p1.xhtml", p1.as_bytes()),
        ("OEBPS/p2.xhtml", p2.as_bytes()),
    ]);

    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("epub2_ncx.epub");
    fs::write(&path, zip_bytes).unwrap();
    let ws = analyze_txt_book(path.to_string_lossy().into_owned()).unwrap();
    assert_eq!(ws.suggested_title.as_deref(), Some("旧版合成书"));
    assert_eq!(ws.metadata.translator, "旧版译者");
    assert_eq!(ws.cover_bytes, png);
    let out = dir.path().join("epub2_out.epub");
    do_export(&path, &out, &ws.fingerprint, &[], &[], &plan_with(false));
    let bytes = fs::read(&out).unwrap();
    let (_, max_ol, max_ncx) = assert_epub_integrity(&bytes);
    assert!(max_ol >= 3, "NCX 多层 navPoint 应还原为多层 nav: {max_ol}");
    assert!(max_ncx >= 3, "NCX 多层 navPoint 应原样保留: {max_ncx}");
    let mut z = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
    assert_eq!(read_zip_bytes(&mut z, "EPUB/cover.png"), png);
    let nav = read_zip_text(&mut z, "EPUB/nav.xhtml");
    for label in ["上篇", "起始章", "细目一", "收尾章"] {
        assert!(
            nav.contains(&format!(">{label}</a>")),
            "缺少目录标签 {label}"
        );
    }
}

#[test]
fn rich_epub_oversized_chapter_split_protects_image_lines_and_keeps_structure() {
    let long_prose = "这是一段用于验证超长章节切分边界的合成正文内容。".repeat(1200);
    let opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><manifest>
    <item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
    <item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/>
    <item id="p2" href="p2.xhtml" media-type="application/xhtml+xml"/>
    <item id="im" href="a.png" media-type="image/png"/></manifest>
    <spine><itemref idref="p1"/><itemref idref="p2"/></spine></package>"#;
    let nav = r#"<html xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol>
      <li><a href="p1.xhtml">第1章 开头</a></li><li><a href="p2.xhtml">第2章 结尾</a></li>
    </ol></nav></body></html>"#;
    let p1 = format!(
        "<html><body><h1 id=\"h1\">第1章 开头</h1><p>{long_prose}</p><p><img src=\"a.png\" alt=\"插图\"/></p><p>插图下方的普通正文段落供切分。</p></body></html>"
    );
    let p2 = r#"<html><body><h1 id="h2">第2章 结尾</h1><p>结尾正文。</p></body></html>"#;
    let png = png_bytes();
    let zip = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/package.opf", opf.as_bytes()),
        ("OEBPS/nav.xhtml", nav.as_bytes()),
        ("OEBPS/p1.xhtml", p1.as_bytes()),
        ("OEBPS/p2.xhtml", p2.as_bytes()),
        ("OEBPS/a.png", &png),
    ]);
    let dir = tempfile::tempdir().unwrap();
    let source = dir.path().join("oversized.epub");
    fs::write(&source, zip).unwrap();
    let src_str = source.to_string_lossy().into_owned();
    let ws = analyze_txt_book(src_str.clone()).unwrap();
    assert_eq!(ws.chapter_count, 2);

    let image_err = preview_chapter_split(
        src_str.clone(),
        ws.fingerprint.clone(),
        vec![],
        0,
        3,
        "第1章 新切章节".into(),
    )
    .expect_err("插图所在行必须拒绝作为切分点");
    assert!(
        image_err.message.contains("插图"),
        "错误应明确指向插图行: {}",
        image_err.message
    );

    let preview = preview_chapter_split(
        src_str.clone(),
        ws.fingerprint.clone(),
        vec![],
        0,
        4,
        "第1章 新切章节".into(),
    )
    .expect("相邻正文段落行应允许切分");
    assert_eq!(preview.line, 4);
    assert_eq!(preview.heading, "第1章 新切章节");

    let revisions = [Revision::Replace(
        4,
        "第1章 新切章节\n插图下方的普通正文段落供切分。".to_owned(),
    )];
    let out = dir.path().join("oversized_out.epub");
    do_export(
        &source,
        &out,
        &ws.fingerprint,
        &[],
        &revisions,
        &plan_with(false),
    );
    let bytes = fs::read(&out).unwrap();
    let (nav_links, _, _) = assert_epub_integrity(&bytes);
    assert_eq!(nav_links, 2, "原目录条目应保留且零死链");
    assert_eq!(body_img_count(&bytes), 1);
    let (re_text, _, _) = import_checked(&out).unwrap();
    assert_eq!(
        re_text,
        format!(
            "第1章 开头\n{long_prose}\n{IMAGE_TOKEN}\n第1章 新切章节\n插图下方的普通正文段落供切分。\n第2章 结尾\n结尾正文。"
        )
    );
}

#[test]
#[allow(clippy::too_many_lines)]
fn rich_epub_multi_volume_tree_and_standard_indent_rules() {
    let opf = r#"<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><manifest>
    <item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
    <item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/>
    <item id="p2" href="p2.xhtml" media-type="application/xhtml+xml"/>
    <item id="p3" href="p3.xhtml" media-type="application/xhtml+xml"/>
    <item id="im" href="a.png" media-type="image/png"/></manifest>
    <spine><itemref idref="p1"/><itemref idref="p2"/><itemref idref="p3"/></spine></package>"#;
    let nav = r#"<html xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol>
      <li><span>上卷</span><ol>
        <li><a href="p1.xhtml#c1">第一回 风起</a></li>
        <li><a href="p2.xhtml#c2">第二回 云涌</a></li>
      </ol></li>
      <li><span>下卷</span><ol>
        <li><a href="p3.xhtml#c3">第三回 雨歇</a></li>
      </ol></li>
    </ol></nav></body></html>"#;
    let p1 = r#"<html><body><h1 id="c1">第一回 风起</h1><p>风起段落一。</p><div><img src="a.png"/></div><p>风起段落二。</p></body></html>"#;
    let p2 = r#"<html><body><h1 id="c2">第二回 云涌</h1><p>云涌段落。</p></body></html>"#;
    let p3 = r#"<html><body><h1 id="c3">第三回 雨歇</h1><p>雨歇段落。</p></body></html>"#;
    let zip = make_zip(&[
        ("META-INF/container.xml", CONTAINER.as_bytes()),
        ("OEBPS/package.opf", opf.as_bytes()),
        ("OEBPS/nav.xhtml", nav.as_bytes()),
        ("OEBPS/p1.xhtml", p1.as_bytes()),
        ("OEBPS/p2.xhtml", p2.as_bytes()),
        ("OEBPS/p3.xhtml", p3.as_bytes()),
        ("OEBPS/a.png", &png_bytes()),
    ]);
    let dir = tempfile::tempdir().unwrap();
    let source = dir.path().join("multi_vol.epub");
    fs::write(&source, zip).unwrap();
    let ws = analyze_txt_book(source.to_string_lossy().into_owned()).unwrap();
    assert_eq!(ws.volume_count, 2);
    assert_eq!(ws.chapter_count, 3);
    assert_eq!(ws.volumes[0].name, "上卷");
    assert_eq!(ws.volumes[1].name, "下卷");

    let original = format!(
        "第一回 风起\n风起段落一。\n{IMAGE_TOKEN}\n风起段落二。\n第二回 云涌\n云涌段落。\n第三回 雨歇\n雨歇段落。"
    );

    for merge in [false, true] {
        let out = dir.path().join(format!("mv_noindent_{merge}.epub"));
        do_export(
            &source,
            &out,
            &ws.fingerprint,
            &[],
            &[],
            &plan_with_layout(merge, "no-indent"),
        );
        let bytes = fs::read(&out).unwrap();
        let (links, max_ol, _) = assert_epub_integrity(&bytes);
        assert_eq!(links, 5, "2 个卷组标签链接与 3 个章链接全部保留且零死链");
        assert!(max_ol >= 2);
        let mut z = ZipArchive::new(Cursor::new(bytes.as_slice())).unwrap();
        let nav_xml = read_zip_text(&mut z, "EPUB/nav.xhtml");
        assert!(nav_xml.contains(">上卷</a>") && nav_xml.contains(">下卷</a>"));
        drop(z);
        assert_eq!(body_img_count(&bytes), 1);
        let (re_text, _, _) = import_checked(&out).unwrap();
        assert_eq!(
            re_text, original,
            "no-indent 下多卷与多行换行必须字节级还原"
        );
    }

    let out_std = dir.path().join("mv_standard.epub");
    do_export(
        &source,
        &out_std,
        &ws.fingerprint,
        &[],
        &[],
        &plan_with_layout(false, "standard"),
    );
    let bytes_std = fs::read(&out_std).unwrap();
    assert_epub_integrity(&bytes_std);
    assert_eq!(body_image_block_count(&bytes_std), 1);
    let (std_text, _, _) = import_checked(&out_std).unwrap();
    assert!(
        std_text.contains(&format!(
            "\n\u{3000}\u{3000}风起段落一。\n{IMAGE_TOKEN}\n\u{3000}\u{3000}风起段落二。"
        )),
        "正文缩进由净书阁设置决定，图片行不带缩进: {std_text:?}"
    );
    assert!(std_text.contains(&format!("\n{IMAGE_TOKEN}\n")));
}
