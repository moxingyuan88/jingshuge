//! Read-only EPUB quality verification.

use std::fs::File;
use std::io::{self, Read, Write};
use std::path::Path;
use std::time::Instant;

use roxmltree::Document;
use serde::Serialize;
use zip::{CompressionMethod, ZipArchive};

use super::VerifyOptions;

#[derive(Debug, Serialize)]
struct VerifyReport {
    checks: std::collections::BTreeMap<&'static str, &'static str>,
    path: String,
    format: &'static str,
    valid: bool,
    chapters: usize,
    volumes: usize,
    leftovers: usize,
    /// 目录里跳过的章号合计，只作提示，不影响 valid。
    numbering_missing: usize,
    /// 同一卷内重复出现的章号次数，只作提示，不影响 valid。
    numbering_duplicates: usize,
    elapsed_ms: u128,
    warnings: Vec<String>,
    errors: Vec<String>,
}

#[derive(Debug, Serialize)]
struct VerifyBatch {
    schema_version: u8,
    stage: &'static str,
    results: Vec<VerifyReport>,
}

/// Compact EPUB self-check attached to a successful export report.
#[derive(Debug, Serialize)]
pub(crate) struct EpubCheck {
    pub(crate) valid: bool,
    pub(crate) errors: Vec<String>,
}

/// Re-run the level checks that `verify` performs on a freshly exported EPUB.
pub(crate) fn check_epub(path: &Path) -> EpubCheck {
    let report = verify_file(path);
    EpubCheck {
        valid: report.valid,
        errors: report.errors,
    }
}

pub(crate) fn verify_files(options: &VerifyOptions, stdout: &mut impl Write) -> io::Result<u8> {
    let reports: Vec<_> = options.files.iter().map(|path| verify_file(path)).collect();
    let failed = reports.iter().any(|report| !report.valid);
    if options.json {
        serde_json::to_writer(
            &mut *stdout,
            &VerifyBatch {
                schema_version: 1,
                stage: "book_verify",
                results: reports,
            },
        )?;
        writeln!(stdout)?;
    } else {
        writeln!(stdout, "EPUB 只读质量检查，原文件保持不变。")?;
        for report in &reports {
            writeln!(stdout, "\n文件　{}", report.path)?;
            writeln!(
                stdout,
                "结果　{}",
                if report.valid { "通过" } else { "失败" }
            )?;
            writeln!(
                stdout,
                "结构　{} 卷，{} 章，残留提示 {} 条",
                report.volumes, report.chapters, report.leftovers
            )?;
            for (check, status) in &report.checks {
                writeln!(stdout, "  {check}　{status}")?;
            }
            for warning in &report.warnings {
                writeln!(stdout, "警告　{warning}")?;
            }
            for error in &report.errors {
                writeln!(stdout, "错误　{error}")?;
            }
        }
    }
    Ok(u8::from(failed))
}

#[allow(clippy::too_many_lines)]
fn verify_file(path: &Path) -> VerifyReport {
    let mut report = VerifyReport {
        checks: [
            "输入",
            "压缩包",
            "mimetype",
            "容器",
            "包文档",
            "资源清单",
            "导航",
            "NCX",
            "书目",
            "阅读顺序",
            "正文",
            "封面",
            "章号",
            "残留",
        ]
        .into_iter()
        .map(|name| (name, "未检查"))
        .collect(),
        path: path.to_string_lossy().into_owned(),
        format: "epub",
        valid: true,
        chapters: 0,
        volumes: 0,
        leftovers: 0,
        numbering_missing: 0,
        numbering_duplicates: 0,
        elapsed_ms: 0,
        warnings: Vec::new(),
        errors: Vec::new(),
    };
    let fail = |report: &mut VerifyReport, check: &'static str, message: &str| {
        report.checks.insert(check, "失败");
        report.valid = false;
        report.errors.push(message.to_owned());
    };
    let started = Instant::now();
    let finish = |report: &mut VerifyReport| {
        report.elapsed_ms = started.elapsed().as_millis();
    };
    report.checks.insert("输入", "通过");
    if !path
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("epub"))
    {
        fail(&mut report, "输入", "verify 目前只接受 EPUB 文件。");
        finish(&mut report);
        return report;
    }
    let Ok(file) = File::open(path) else {
        fail(&mut report, "输入", "文件不可读取。");
        finish(&mut report);
        return report;
    };
    report.checks.insert("压缩包", "通过");
    let Ok(mut zip) = ZipArchive::new(file) else {
        fail(&mut report, "压缩包", "文件不是有效的 ZIP/EPUB。");
        finish(&mut report);
        return report;
    };
    if zip.len() > 20_000
        || zip.has_duplicate_names()
        || zip
            .decompressed_size()
            .is_none_or(|n| n > 256 * 1024 * 1024)
    {
        fail(&mut report, "压缩包", "EPUB 解压预算超限或存在重名条目。");
        finish(&mut report);
        return report;
    }
    report.checks.insert("mimetype", "通过");
    match zip.by_index(0) {
        Ok(mut entry) => {
            let mut mime = Vec::new();
            if entry.name().ok().as_deref() != Some("mimetype")
                || entry.compression() != CompressionMethod::Stored
                || entry.size() != 20
                || entry.by_ref().take(21).read_to_end(&mut mime).is_err()
                || mime != b"application/epub+zip"
            {
                fail(
                    &mut report,
                    "mimetype",
                    "mimetype 必须是第一个未压缩的 application/epub+zip 文件。",
                );
            }
        }
        Err(_) => fail(&mut report, "mimetype", "EPUB 缺少 ZIP 第一个条目。"),
    }
    report.checks.insert("容器", "通过");
    let container = match read_zip_text(&mut zip, "META-INF/container.xml") {
        Ok(text) => text,
        Err(error) => {
            fail(&mut report, "容器", &error);
            finish(&mut report);
            return report;
        }
    };
    let Ok(container_doc) = Document::parse(&container) else {
        fail(&mut report, "容器", "container.xml 不是合法 XML。");
        finish(&mut report);
        return report;
    };
    let Some(rootfile) = container_doc
        .descendants()
        .filter(|node| node.has_tag_name("rootfile"))
        .find(|node| node.attribute("media-type") == Some("application/oebps-package+xml"))
    else {
        fail(
            &mut report,
            "容器",
            "container.xml 缺少 EPUB package rootfile。",
        );
        finish(&mut report);
        return report;
    };
    let Some(opf_path) = rootfile.attribute("full-path") else {
        fail(&mut report, "容器", "EPUB rootfile 缺少 full-path。");
        finish(&mut report);
        return report;
    };
    report.checks.insert("包文档", "通过");
    let opf = match read_zip_text(&mut zip, opf_path) {
        Ok(text) => text,
        Err(error) => {
            fail(&mut report, "包文档", &error);
            finish(&mut report);
            return report;
        }
    };
    let Ok(opf_doc) = Document::parse(&opf) else {
        fail(&mut report, "包文档", "package.opf 不是合法 XML。");
        finish(&mut report);
        return report;
    };
    let opf_dir = opf_path.rsplit_once('/').map_or("", |part| part.0);
    report.checks.insert("资源清单", "通过");
    let mut manifest = std::collections::HashMap::new();
    let mut nav_path = None;
    let mut ncx = None;
    let mut cover_path = None;
    for item in opf_doc
        .descendants()
        .filter(|node| node.has_tag_name("item"))
    {
        let Some(id) = item.attribute("id").filter(|id| !id.is_empty()) else {
            fail(&mut report, "资源清单", "OPF 资源缺少 id。");
            continue;
        };
        let Some(href) = item.attribute("href") else {
            fail(&mut report, "资源清单", "OPF manifest item 缺少 href。");
            continue;
        };
        let path = join_zip_path(opf_dir, href);
        let media = item.attribute("media-type").unwrap_or_default().to_owned();
        let properties = item.attribute("properties").unwrap_or_default();
        if properties
            .split_ascii_whitespace()
            .any(|value| value == "nav")
        {
            nav_path = Some(path.clone());
        }
        if media == "application/x-dtbncx+xml" {
            ncx = Some(path.clone());
        }
        if properties
            .split_ascii_whitespace()
            .any(|value| value == "cover-image")
        {
            cover_path = Some(path.clone());
        }
        if media.is_empty() || manifest.contains_key(id) || !zip_has(&mut zip, &path) {
            fail(
                &mut report,
                "资源清单",
                "OPF 资源缺失、类型为空或 id 重复。",
            );
        }
        manifest.insert(id.to_owned(), (path, media));
    }
    report.checks.insert("导航", "通过");
    if nav_path.is_none() {
        fail(&mut report, "导航", "OPF manifest 缺少 EPUB 3 nav。");
    }
    report
        .checks
        .insert("NCX", if ncx.is_some() { "通过" } else { "提示" });
    if ncx.is_none() {
        report.warnings.push("OPF 未声明 NCX 导航。".into());
    }
    for (path, tag, key, check) in [
        (nav_path, "a", "href", "导航"),
        (ncx, "content", "src", "NCX"),
    ] {
        if let Some(resource) = path
            && !navigation_valid(&mut zip, &resource, tag, key)
        {
            fail(
                &mut report,
                check,
                "导航 XML 无效、无条目或目标资源及锚点缺失。",
            );
        }
    }
    report.checks.insert("书目", "通过");
    for tag in ["title", "identifier", "language"] {
        if !opf_doc
            .descendants()
            .any(|n| n.has_tag_name(tag) && n.text().is_some_and(|v| !v.trim().is_empty()))
        {
            fail(&mut report, "书目", "OPF 缺少书名、标识符或语言。");
        }
    }
    report.checks.insert("阅读顺序", "通过");
    let Some(spine) = opf_doc
        .descendants()
        .find(|node| node.has_tag_name("spine"))
    else {
        fail(&mut report, "阅读顺序", "OPF 缺少 spine。");
        finish(&mut report);
        return report;
    };
    if !spine.children().any(|n| n.has_tag_name("itemref")) {
        fail(&mut report, "阅读顺序", "spine 不能为空。");
    }
    let mut visited = std::collections::HashSet::new();
    // 按卷收集目录章号：遇到 part 页就开一卷，用来发现跳号与重复号。
    let mut numbered: Vec<Vec<u32>> = vec![Vec::new()];
    for itemref in spine.children().filter(|node| node.has_tag_name("itemref")) {
        let Some(idref) = itemref.attribute("idref") else {
            fail(&mut report, "阅读顺序", "spine itemref 缺少 idref。");
            continue;
        };
        let Some((path, media)) = manifest.get(idref) else {
            fail(
                &mut report,
                "阅读顺序",
                "spine 引用了不存在的 manifest item。",
            );
            continue;
        };
        if !visited.insert(path) {
            continue;
        }
        if !media.ends_with("xhtml+xml") && media != "text/html" {
            continue;
        }
        if report.checks["正文"] == "未检查" {
            report.checks.insert("正文", "通过");
            report.checks.insert("残留", "通过");
        }
        let source = match read_zip_text(&mut zip, path) {
            Ok(source) => source,
            Err(error) => {
                fail(&mut report, "正文", &error);
                continue;
            }
        };
        let Ok(document) = Document::parse(&source) else {
            fail(&mut report, "正文", "spine XHTML 不是合法 XML。");
            continue;
        };
        report.chapters += document
            .descendants()
            .filter(|node| {
                node.has_tag_name("h1")
                    && !node.ancestors().any(|n| {
                        n.has_tag_name("nav")
                            || n.attribute(("http://www.idpf.org/2007/ops", "type")) == Some("part")
                    })
            })
            .map(|node| {
                for text in node.descendants().filter_map(|n| n.text()) {
                    if let Some(number) = jingshuge_engine::structure::heading_number(text) {
                        if let Some(volume) = numbered.last_mut() {
                            volume.push(number);
                        }
                        break;
                    }
                }
            })
            .count();
        let part = document.descendants().any(|node| {
            node.attribute(("http://www.idpf.org/2007/ops", "type"))
                .is_some_and(|types| types.split_whitespace().any(|v| v == "part"))
        });
        if part {
            report.volumes += 1;
            if !numbered.last().is_some_and(Vec::is_empty) {
                numbered.push(Vec::new());
            }
        }
        for needle in [
            "请退出转码页面",
            "最快更新请浏览器输入",
            "首发更新@",
            "本章未完",
        ] {
            report.leftovers += source.matches(needle).count();
        }
    }
    if report.checks["正文"] == "未检查" {
        fail(&mut report, "正文", "阅读顺序中没有可读取的正文页面。");
    }
    if report.leftovers > 0 {
        report.checks.insert("残留", "提示");
        report
            .warnings
            .push("正文仍含常见推广或分页残留提示，请人工复核。".into());
    }
    for volume in &numbered {
        let mut seen = std::collections::HashSet::new();
        let mut previous: Option<u32> = None;
        for &number in volume {
            if !seen.insert(number) {
                report.numbering_duplicates += 1;
            }
            if let Some(prev) = previous
                && number > prev + 1
            {
                report.numbering_missing +=
                    usize::try_from(number - prev - 1).unwrap_or(usize::MAX);
            }
            previous = Some(number);
        }
    }
    report.checks.insert(
        "章号",
        if report.numbering_missing == 0 && report.numbering_duplicates == 0 {
            "通过"
        } else {
            "提示"
        },
    );
    if report.numbering_missing > 0 {
        report.warnings.push(format!(
            "目录章号跳过了 {} 个编号，可能缺章，请对照原稿复核。",
            report.numbering_missing
        ));
    }
    if report.numbering_duplicates > 0 {
        report.warnings.push(format!(
            "同一卷内有 {} 个重复章号，可能是重复章或卷内重新编号。",
            report.numbering_duplicates
        ));
    }
    report.checks.insert(
        "封面",
        if cover_path.is_some() {
            "通过"
        } else {
            "未声明"
        },
    );
    if let Some(cover_path) = cover_path
        && !zip_has(&mut zip, &cover_path)
    {
        fail(
            &mut report,
            "封面",
            "OPF 声明 cover-image，但封面文件不存在。",
        );
    }
    finish(&mut report);
    report
}

fn navigation_valid<R: Read + io::Seek>(
    zip: &mut ZipArchive<R>,
    path: &str,
    tag: &str,
    key: &str,
) -> bool {
    let Ok(text) = read_zip_text(zip, path) else {
        return false;
    };
    let Ok(doc) = Document::parse(&text) else {
        return false;
    };
    let dir = path.rsplit_once('/').map_or("", |p| p.0);
    let mut targets = std::collections::HashMap::<String, std::collections::HashSet<&str>>::new();
    for node in doc.descendants().filter(|n| n.has_tag_name(tag)) {
        let Some(href) = node.attribute(key) else {
            return false;
        };
        let (file, anchor) = href.split_once('#').unwrap_or((href, ""));
        if href.is_empty() || href.ends_with('#') {
            return false;
        }
        let target = if file.is_empty() {
            path.to_owned()
        } else {
            join_zip_path(dir, file)
        };
        let anchors = targets.entry(target).or_default();
        if !anchor.is_empty() {
            anchors.insert(anchor);
        }
    }
    !targets.is_empty()
        && targets.into_iter().all(|(resource, mut ids)| {
            if ids.is_empty() {
                return zip_has(zip, &resource);
            }
            let Ok(source) = read_zip_text(zip, &resource) else {
                return false;
            };
            let Ok(page) = Document::parse(&source) else {
                return false;
            };
            for id in page.descendants().filter_map(|node| node.attribute("id")) {
                ids.remove(id);
            }
            ids.is_empty()
        })
}

fn read_zip_text<R: Read + io::Seek>(
    zip: &mut ZipArchive<R>,
    path: &str,
) -> Result<String, String> {
    let mut entry = zip
        .by_name(path)
        .map_err(|_| format!("EPUB 缺少资源 {path}。"))?;
    let mut bytes = Vec::new();
    let size = entry.size();
    if size > 64 * 1024 * 1024 {
        return Err("EPUB 单个资源超过 64 MiB。".into());
    }
    entry
        .by_ref()
        .take(size + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| format!("无法读取 EPUB 资源 {path}。"))?;
    if bytes.len() as u64 != size {
        return Err("EPUB 资源长度不匹配。".into());
    }
    String::from_utf8(bytes).map_err(|_| format!("EPUB 资源 {path} 不是 UTF-8。"))
}

fn zip_has<R: Read + io::Seek>(zip: &mut ZipArchive<R>, path: &str) -> bool {
    zip.by_name(path).is_ok()
}

fn join_zip_path(dir: &str, href: &str) -> String {
    let mut parts = Vec::new();
    for part in dir.split('/').chain(href.split('/')) {
        match part {
            "" | "." => {}
            ".." => {
                parts.pop();
            }
            value => parts.push(value),
        }
    }
    parts.join("/")
}
