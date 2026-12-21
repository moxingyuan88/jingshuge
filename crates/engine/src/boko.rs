//! In-process conversion to AZW3/KFX through the bundled boko 0.6.0 library.
//!
//! Windows and Android share this single code path: the EPUB is handed to boko
//! in memory and the converted container is checked before the export workflow
//! publishes it. No helper executable or temporary file is involved.

use std::io::Cursor;

use boko::{Book, Format};

/// Upper bound for one converted book.
const MAX_OUTPUT_BYTES: usize = 512 * 1024 * 1024;

fn valid_container(format: &str, bytes: &[u8]) -> bool {
    match format {
        "azw3" => bytes.len() >= 68 && &bytes[60..68] == b"BOOKMOBI",
        "kfx" => bytes.starts_with(b"CONT"),
        _ => false,
    }
}

/// Convert EPUB bytes to an unencrypted AZW3 or KFX file.
///
/// boko exports synchronously, so the callback is only asked once before the
/// conversion starts; there is no mid-conversion progress. The returned bytes
/// are not published here.
pub(crate) fn convert(
    epub: &[u8],
    format: &str,
    mut progress: impl FnMut(&str) -> Result<(), String>,
) -> Result<Vec<u8>, String> {
    let target = match format {
        "azw3" => Format::Azw3,
        "kfx" => Format::Kfx,
        _ => return Err("不支持的 boko 输出格式。".into()),
    };
    let name = format.to_ascii_uppercase();
    progress(&format!("转换为 {name}"))?;

    let book = Book::from_bytes(epub, Format::Epub)
        .map_err(|_| "无法解析待转换的 EPUB 书稿。".to_owned())?;
    let mut output = Cursor::new(Vec::new());
    book.export(target, &mut output)
        .map_err(|_| format!("{name} 转换未完成。请检查书稿后重试。"))?;

    let bytes = output.into_inner();
    if bytes.is_empty() {
        return Err("转换结果为空，已停止导出。".into());
    }
    if bytes.len() > MAX_OUTPUT_BYTES {
        return Err("转换后的电子书超过 512 MiB 上限。".into());
    }
    if !valid_container(format, &bytes) {
        return Err("转换结果不是有效的 AZW3/KFX 容器，已停止导出。".into());
    }
    Ok(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unknown_formats_are_rejected_before_parsing() {
        let error = convert(b"", "mobi", |_| Ok(())).unwrap_err();
        assert!(error.contains("不支持的"), "{error}");
    }

    #[test]
    fn unreadable_epubs_report_a_conversion_error() {
        let mut stages = Vec::new();
        let error = convert(b"not an epub", "kfx", |stage| {
            stages.push(stage.to_owned());
            Ok(())
        })
        .unwrap_err();
        assert!(error.contains("无法解析"), "{error}");
        assert_eq!(stages, ["转换为 KFX"]);
    }

    #[test]
    fn cancellation_before_conversion_stops_the_export() {
        let error = convert(b"", "azw3", |_| Err("已取消".to_owned())).unwrap_err();
        assert_eq!(error, "已取消");
    }

    #[test]
    fn container_signatures_are_checked() {
        let mut azw3 = vec![0_u8; 68];
        azw3[60..68].copy_from_slice(b"BOOKMOBI");
        assert!(valid_container("azw3", &azw3));
        assert!(!valid_container("azw3", &azw3[..60]));
        assert!(valid_container("kfx", b"CONT\x00"));
        assert!(!valid_container("kfx", b"BOO"));
        assert!(!valid_container("mobi", &azw3));
    }
}
