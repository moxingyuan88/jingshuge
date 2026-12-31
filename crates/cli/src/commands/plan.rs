// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 JingShuGe contributors

use std::fs;
use std::path::{Path, PathBuf};

use jingshuge_engine::api::{BookMetadata, DesktopPlan, LayoutPlan, VolumeStart};
use serde::Deserialize;

use super::reader::{ReaderProfile, compose_css};

const PLAN_LIMIT: u64 = 2 * 1024 * 1024;
const COVER_LIMIT: u64 = 16 * 1024 * 1024;
const FONT_LIMIT: u64 = 32 * 1024 * 1024;

#[derive(Deserialize, Default)]
#[serde(default, deny_unknown_fields)]
struct PlanFile {
    schema_version: u32,
    title: String,
    keep_lines: Vec<u64>,
    author: String,
    cover: String,
    volume_starts: Vec<VolumeStartFile>,
    chapters: Vec<jingshuge_engine::workflow::Heading>,
    metadata: MetadataFile,
    layout: LayoutFile,
}

#[derive(Deserialize, Default)]
#[serde(default, deny_unknown_fields)]
struct MetadataFile {
    translator: String,
    publisher: String,
    isbn: String,
    language: Option<String>,
    subjects: Vec<String>,
    description: String,
    date: String,
    identifier: String,
    series: String,
    series_index: Option<u32>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct VolumeStartFile {
    chapter_index: usize,
    name: String,
}

#[derive(Deserialize)]
#[serde(default, deny_unknown_fields)]
#[allow(clippy::struct_excessive_bools)] // Independent JSON layout switches.
struct LayoutFile {
    font_size_percent: u32,
    line_height_percent: u32,
    page_margin_tenths: u32,
    first_line_indent_tenths: u32,
    font_name: String,
    font_file: String,
    toc_page: bool,
    custom_css: String,
    reader_profile: String,
    #[serde(default = "default_reader_layout")]
    reader_layout: String,
    merge_lines: bool,
    refresh_identifier: bool,
    chapter_links: bool,
    group_size: usize,
    preserve_source_css: bool,
}

impl Default for LayoutFile {
    fn default() -> Self {
        Self {
            font_size_percent: 0,
            line_height_percent: 0,
            page_margin_tenths: 0,
            first_line_indent_tenths: 0,
            font_name: String::new(),
            font_file: String::new(),
            toc_page: false,
            custom_css: String::new(),
            reader_profile: String::new(),
            reader_layout: default_reader_layout(),
            merge_lines: false,
            refresh_identifier: false,
            chapter_links: false,
            group_size: 0,
            preserve_source_css: false,
        }
    }
}

fn default_language() -> String {
    "zh-CN".into()
}

/// Standard JSON Schema (Draft 2020-12) matching `PlanFile` deserialization
/// and the engine's `LayoutPlan` validation rules.
#[allow(clippy::too_many_lines)]
pub(crate) fn json_schema() -> serde_json::Value {
    serde_json::json!({
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "title": "JingShuGe export plan",
        "type": "object",
        "additionalProperties": false,
        "required": ["schema_version"],
        "properties": {
            "schema_version": { "type": "integer", "const": 1 },
            "title": { "type": "string", "description": "书名；省略时 TXT 取输入文件主名，EPUB/DOCX 优先取原书书名。" },
            "author": { "type": "string", "description": "作者；省略或为空且输入为 EPUB/DOCX 时继承原作者。" },
            "keep_lines": {
                "type": "array",
                "items": { "type": "integer", "minimum": 1 },
                "description": "在默认采纳建议时保留的 1 起行号；--no-cleanup 时自动保留全部建议行。"
            },
            "cover": {
                "type": "string",
                "description": "封面路径（相对 --plan 文件所在目录解析）；支持 PNG/JPEG/WebP，不超过 16 MiB。"
            },
            "volume_starts": {
                "type": "array",
                "items": {
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["chapter_index", "name"],
                    "properties": {
                        "chapter_index": { "type": "integer", "minimum": 0 },
                        "name": { "type": "string", "description": "卷名；空串或纯空白时沿用自动命名（第N卷）。" }
                    }
                }
            },
            "chapters": {
                "type": "array",
                "maxItems": 20000,
                "description": "锁定章节清单；行号须递增，使用后导出须带 --fingerprint。",
                "items": {
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["line", "title"],
                    "properties": {
                        "line": { "type": "integer", "minimum": 1 },
                        "title": { "type": "string" }
                    }
                }
            },
            "metadata": {
                "type": "object",
                "additionalProperties": false,
                "properties": {
                    "translator": { "type": "string" },
                    "publisher": { "type": "string" },
                    "isbn": {
                        "type": "string",
                        "maxLength": 64,
                        "pattern": "^(?:\\s*|(?:[-\\s]*[0-9]){9}[-\\s]*[0-9Xx][-\\s]*|(?:[-\\s]*[0-9]){13}[-\\s]*)$",
                        "description": "ISBN-10 或 ISBN-13，允许空格、连字符与全角空格；仅校验位数形态，校验和以 CLI 运行时为准。"
                    },
                    "language": { "type": ["string", "null"], "description": "省略或为 null 时继承原书语言，TXT 默认 zh-CN。" },
                    "subjects": { "type": "array", "items": { "type": "string" } },
                    "description": { "type": "string" },
                    "date": {
                        "type": "string",
                        "pattern": "^(?:\\s*|\\s*\\d{4}-\\d{2}-\\d{2}\\s*)$",
                        "description": "出版日期，格式 YYYY-MM-DD（忽略首尾空白）；真实日历日期与闰年由 CLI 运行时校验。"
                    },
                    "identifier": { "type": "string" },
                    "series": { "type": "string" },
                    "series_index": { "type": ["integer", "null"], "minimum": 0 }
                }
            },
            "layout": {
                "type": "object",
                "additionalProperties": false,
                "properties": {
                    "font_size_percent": { "anyOf": [{ "type": "integer", "const": 0 }, { "type": "integer", "minimum": 50, "maximum": 300 }], "description": "0 表示默认字号，或 50–300。" },
                    "line_height_percent": { "anyOf": [{ "type": "integer", "const": 0 }, { "type": "integer", "minimum": 100, "maximum": 300 }], "description": "0 表示默认行距，或 100–300。" },
                    "page_margin_tenths": { "type": "integer", "minimum": 0, "maximum": 200 },
                    "first_line_indent_tenths": { "type": "integer", "minimum": 0, "maximum": 100 },
                    "font_name": { "type": "string", "description": "指定 font_file 时须填写对应字体名。" },
                    "font_file": { "type": "string", "description": "TTF/OTF 字体路径，相对 --plan 文件目录解析，不超过 32 MiB。" },
                    "toc_page": { "type": "boolean" },
                    "custom_css": { "type": "string", "description": "自定义 CSS，上限 64 KiB。" },
                    "reader_profile": { "type": "string", "enum": ["", "generic", "wechat", "zhangyue", "qqreader", "duokan", "migu", "readest", "kobo"] },
                    "reader_layout": { "type": "string", "enum": ["standard", "indent-css", "no-indent", "preserve"], "default": "standard" },
                    "merge_lines": { "type": "boolean" },
                    "refresh_identifier": { "type": "boolean" },
                    "chapter_links": { "type": "boolean" },
                    "group_size": { "type": "integer", "minimum": 0 },
                    "preserve_source_css": { "type": "boolean", "default": false }
                },
                "if": {
                    "required": ["font_file"],
                    "properties": { "font_file": { "type": "string", "pattern": "\\S" } }
                },
                "then": {
                    "required": ["font_name"],
                    "properties": { "font_name": { "type": "string", "pattern": "\\S" } }
                },
                "description": "reader_profile 为 generic（或空串）时保留显式排版字段；其他预设覆盖 reader_layout、merge_lines、toc_page 并追加推荐 CSS（原则：阅读器自带首行缩进的用 no-indent，不给缩进的预设给全角空格缩进——wechat、zhangyue、duokan、migu、readest 用 no-indent；qqreader、kobo 用 standard 全角空格缩进，kobo 另以 body inherit 规则中和显式字号/行高）。custom_css 始终放在最后。写入非空 font_file 时必须同时填写非空 font_name；封面/字体文件是否存在、大小与内容由 CLI 运行时校验。"
            }
        },
        "description": "未知字段与类型错误会被拒绝。Schema 校验结构、类型、范围与基本格式；ISBN 校验和、真实日历日期、封面/字体文件读取与 font_file 内容匹配等语义校验以 CLI 运行时为准。未传 --no-cleanup 时 --plan 默认采纳未列入 keep_lines 的清理建议。"
    })
}

fn default_reader_layout() -> String {
    "standard".into()
}

pub(crate) struct LoadedPlan {
    pub(crate) title: String,
    pub(crate) plan: DesktopPlan,
    pub(crate) edition: jingshuge_engine::workflow::Edition,
    pub(crate) inherit_source_language: bool,
}

fn resolve(base: &Path, value: &str) -> PathBuf {
    let path = Path::new(value);
    let candidate = if path.is_absolute() {
        path.to_path_buf()
    } else {
        base.parent()
            .filter(|parent| !parent.as_os_str().is_empty())
            .unwrap_or(Path::new("."))
            .join(path)
    };
    std::path::absolute(&candidate).unwrap_or(candidate)
}

fn read_bounded(path: &Path, limit: u64, label: &str) -> Result<Vec<u8>, String> {
    let metadata = fs::metadata(path).map_err(|error| {
        format!(
            "无法读取计划中的{label}文件（路径：{}）：{error}。",
            path.display()
        )
    })?;
    if !metadata.is_file() {
        return Err(format!(
            "计划中的{label}文件不是普通文件（路径：{}）。",
            path.display()
        ));
    }
    if metadata.len() > limit {
        return Err(format!(
            "计划中的{label}文件超过大小上限 {limit} 字节（实际 {} 字节，路径：{}）。",
            metadata.len(),
            path.display()
        ));
    }
    fs::read(path).map_err(|error| {
        format!(
            "无法读取计划中的{label}文件（路径：{}）：{error}。",
            path.display()
        )
    })
}

fn cover_as_png(bytes: Vec<u8>, path: &Path) -> Result<Vec<u8>, String> {
    if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        return Ok(bytes);
    }
    let mut reader = image::ImageReader::new(std::io::Cursor::new(&bytes))
        .with_guessed_format()
        .map_err(|error| {
            format!(
                "无法识别封面图片格式（仅支持 PNG、JPEG、WebP；路径：{}）：{error}。",
                path.display()
            )
        })?;
    let format = reader.format().ok_or_else(|| {
        format!(
            "无法识别封面图片格式（仅支持 PNG、JPEG、WebP；路径：{}）。",
            path.display()
        )
    })?;
    if !matches!(
        format,
        image::ImageFormat::Png | image::ImageFormat::Jpeg | image::ImageFormat::WebP
    ) {
        return Err(format!(
            "封面图片格式不支持（仅支持 PNG、JPEG、WebP，检测到 {format:?}；路径：{}）。",
            path.display()
        ));
    }
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(16384);
    limits.max_image_height = Some(16384);
    reader.limits(limits);
    let image = reader.decode().map_err(|error| {
        format!(
            "封面图片解码失败（支持 PNG、JPEG、WebP；路径：{}）：{error}。",
            path.display()
        )
    })?;
    let mut cursor = std::io::Cursor::new(Vec::new());
    image
        .write_to(&mut cursor, image::ImageFormat::Png)
        .map_err(|error| format!("封面转码为 PNG 失败（路径：{}）：{error}。", path.display()))?;
    let png = cursor.into_inner();
    if png.len() as u64 > COVER_LIMIT {
        return Err(format!(
            "封面转码为 PNG 后超过大小上限 {COVER_LIMIT} 字节（实际 {} 字节，路径：{}）。",
            png.len(),
            path.display()
        ));
    }
    Ok(png)
}

pub(crate) fn load(path: &Path) -> Result<LoadedPlan, String> {
    let raw = read_bounded(path, PLAN_LIMIT, "导出计划")?;
    let file: PlanFile =
        serde_json::from_slice(&raw).map_err(|error| format!("导出计划无效：{error}"))?;
    if file.schema_version != 1 {
        return Err("导出计划仅支持 schema_version: 1。".into());
    }
    let cover_png = if file.cover.trim().is_empty() {
        Vec::new()
    } else {
        let cover_path = resolve(path, file.cover.trim());
        let bytes = read_bounded(&cover_path, COVER_LIMIT, "封面")?;
        cover_as_png(bytes, &cover_path)?
    };
    let (font_bytes, font_extension) = if file.layout.font_file.trim().is_empty() {
        (Vec::new(), String::new())
    } else {
        let font_path = resolve(path, file.layout.font_file.trim());
        let extension = font_path
            .extension()
            .and_then(|value| value.to_str())
            .unwrap_or_default()
            .to_ascii_lowercase();
        (read_bounded(&font_path, FONT_LIMIT, "字体")?, extension)
    };
    let inherit_source_language = file.metadata.language.is_none();
    let language = file
        .metadata
        .language
        .clone()
        .unwrap_or_else(default_language);
    let profile = ReaderProfile::parse(&file.layout.reader_profile)?;
    let mut layout = LayoutPlan {
        font_size_percent: file.layout.font_size_percent,
        line_height_percent: file.layout.line_height_percent,
        page_margin_tenths: file.layout.page_margin_tenths,
        first_line_indent_tenths: file.layout.first_line_indent_tenths,
        font_name: file.layout.font_name,
        font_bytes,
        font_extension,
        toc_page: file.layout.toc_page,
        custom_css: file.layout.custom_css,
        reader_layout: file.layout.reader_layout,
        merge_lines: file.layout.merge_lines,
        refresh_identifier: file.layout.refresh_identifier,
        preserve_source_css: file.layout.preserve_source_css,
    };
    // A preset supplies recommended structure and CSS; explicit plan values
    // are intentionally overridden so the CLI matches the desktop one-tap
    // behaviour. The plan's custom CSS still comes last and can override it.
    if let Some(recommendation) = profile.recommendation() {
        recommendation
            .reader_layout
            .clone_into(&mut layout.reader_layout);
        layout.merge_lines = recommendation.merge_lines;
        layout.toc_page = recommendation.toc_page;
        layout.custom_css = compose_css(recommendation.css, &layout.custom_css);
    }
    let plan = DesktopPlan {
        keep_lines: file.keep_lines,
        author: file.author,
        cover_png,
        volume_starts: file
            .volume_starts
            .into_iter()
            .map(|start| VolumeStart {
                chapter_index: start.chapter_index,
                name: start.name,
            })
            .collect(),
        metadata: BookMetadata {
            translator: file.metadata.translator,
            publisher: file.metadata.publisher,
            isbn: file.metadata.isbn,
            language,
            subjects: file.metadata.subjects,
            description: file.metadata.description,
        },
        layout,
    };
    Ok(LoadedPlan {
        edition: jingshuge_engine::workflow::Edition {
            chapters: file.chapters,
            identifier: file.metadata.identifier,
            series: file.metadata.series,
            series_index: file.metadata.series_index,
            date: file.metadata.date,
            chapter_links: file.layout.chapter_links,
            group_size: file.layout.group_size,
        },
        title: file.title,
        plan,
        inherit_source_language,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU64, Ordering};

    static NEXT: AtomicU64 = AtomicU64::new(0);

    fn temp_dir(tag: &str) -> PathBuf {
        let sequence = NEXT.fetch_add(1, Ordering::Relaxed);
        let dir = std::env::temp_dir().join(format!(
            "jingshuge-plan-{tag}-{}-{sequence}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn rejects_missing_or_unknown_schema_and_fields() {
        let dir = temp_dir("schema");
        let path = dir.join("plan.json");
        for (body, expected) in [
            ("{}", "schema_version"),
            (r#"{"schema_version":2}"#, "schema_version"),
            (
                r#"{"schema_version":1,"unknown":true}"#,
                "unknown field `unknown`",
            ),
            ("not json", "导出计划无效"),
        ] {
            fs::write(&path, body).unwrap();
            let error = load(&path).err().unwrap();
            assert!(error.contains(expected), "{error}");
        }
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn applies_reader_profile_before_custom_css() {
        let dir = temp_dir("reader");
        let path = dir.join("plan.json");
        fs::write(
            &path,
            r#"{
                "schema_version": 1,
                "layout": {
                    "reader_profile": "wechat",
                    "reader_layout": "preserve",
                    "merge_lines": false,
                    "custom_css": "p{color:#333}"
                }
            }"#,
        )
        .unwrap();
        let loaded = load(&path).unwrap();
        assert_eq!(loaded.plan.layout.reader_layout, "no-indent");
        assert!(loaded.plan.layout.merge_lines);
        assert!(!loaded.plan.layout.toc_page);
        assert!(
            loaded
                .plan
                .layout
                .custom_css
                .starts_with("body{margin:0;padding:0}")
        );
        assert!(loaded.plan.layout.custom_css.ends_with("p{color:#333}"));

        fs::write(
            &path,
            r#"{
                "schema_version": 1,
                "layout": {
                    "reader_profile": "kobo",
                    "reader_layout": "preserve",
                    "merge_lines": false,
                    "toc_page": true,
                    "font_size_percent": 100,
                    "line_height_percent": 180,
                    "first_line_indent_tenths": 20,
                    "custom_css": "p{color:#333}"
                }
            }"#,
        )
        .unwrap();
        let kobo = load(&path).unwrap();
        assert_eq!(kobo.plan.layout.reader_layout, "standard");
        assert!(kobo.plan.layout.merge_lines);
        assert!(!kobo.plan.layout.toc_page);
        assert_eq!(kobo.plan.layout.font_size_percent, 100);
        assert_eq!(kobo.plan.layout.line_height_percent, 180);
        assert_eq!(kobo.plan.layout.first_line_indent_tenths, 20);
        assert!(
            kobo.plan
                .layout
                .custom_css
                .starts_with("body{font-size:inherit;line-height:inherit;margin:0;padding:0}")
        );
        assert!(kobo.plan.layout.custom_css.ends_with("p{color:#333}"));

        for id in ["zhangyue", "duokan", "migu", "readest"] {
            fs::write(
                &path,
                format!(
                    r#"{{"schema_version":1,"layout":{{"reader_profile":"{id}","reader_layout":"preserve","toc_page":true,"custom_css":""}}}}"#
                ),
            )
            .unwrap();
            let loaded = load(&path).unwrap();
            assert_eq!(loaded.plan.layout.reader_layout, "no-indent", "{id}");
            assert!(loaded.plan.layout.merge_lines, "{id}");
            assert!(!loaded.plan.layout.toc_page, "{id}");
            assert_eq!(
                loaded.plan.layout.custom_css, "body{margin:0;padding:0}",
                "{id}"
            );
        }

        fs::write(
            &path,
            r#"{"schema_version":1,"layout":{"reader_profile":"qqreader","reader_layout":"no-indent","merge_lines":false,"toc_page":true}}"#,
        )
        .unwrap();
        let qq = load(&path).unwrap();
        assert_eq!(qq.plan.layout.reader_layout, "standard");
        assert!(qq.plan.layout.merge_lines);
        assert!(!qq.plan.layout.toc_page);
        assert_eq!(qq.plan.layout.custom_css, "body{margin:0;padding:0}");

        fs::write(
            &path,
            r#"{"schema_version":1,"layout":{"reader_profile":"kindle"}}"#,
        )
        .unwrap();
        let error = load(&path).err().unwrap();
        assert!(error.contains("reader_profile"), "{error}");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn maps_metadata_layout_and_relative_cover() {
        let dir = temp_dir("map");
        let plan_path = dir.join("book-plan.json");
        let png = b"\x89PNG\r\n\x1a\nsynthetic";
        fs::write(dir.join("cover.png"), png).unwrap();
        fs::write(
            &plan_path,
            r#"{
                "schema_version": 1,
                "title": "计划书名",
                "author": "作者",
                "cover": "cover.png",
                "volume_starts": [{"chapter_index": 0, "name": "上卷"}],
                "metadata": {"subjects": ["小说"], "description": "简介"},
                "layout": {"reader_layout": "no-indent", "merge_lines": true, "refresh_identifier": true}
            }"#,
        )
        .unwrap();
        let loaded = load(&plan_path).unwrap();
        assert_eq!(loaded.title, "计划书名");
        assert_eq!(loaded.plan.author, "作者");
        assert_eq!(loaded.plan.cover_png, png);
        assert_eq!(loaded.plan.volume_starts[0].name, "上卷");
        assert_eq!(loaded.plan.metadata.language, "zh-CN");
        assert_eq!(loaded.plan.metadata.subjects, ["小说"]);
        assert_eq!(loaded.plan.layout.reader_layout, "no-indent");
        assert!(loaded.plan.layout.merge_lines);
        assert!(loaded.plan.layout.refresh_identifier);
        assert_eq!(loaded.plan.layout.font_bytes, Vec::<u8>::new());
        assert!(!loaded.plan.layout.preserve_source_css);
        assert!(loaded.inherit_source_language);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn source_css_switch_and_explicit_language_are_mapped() {
        let dir = temp_dir("source-css");
        let plan_path = dir.join("plan.json");
        fs::write(
            &plan_path,
            r#"{"schema_version":1,"metadata":{"language":"zh-TW"},"layout":{"preserve_source_css":true}}"#,
        )
        .unwrap();
        let loaded = load(&plan_path).unwrap();
        assert!(loaded.plan.layout.preserve_source_css);
        assert_eq!(loaded.plan.metadata.language, "zh-TW");
        assert!(!loaded.inherit_source_language);
        fs::remove_dir_all(dir).unwrap();
    }
}
