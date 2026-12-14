//! The public Rust API exposed to Flutter and the command-line application.

use std::path::Path;

use crate::txt_inspection::{self, IoFailureKind, TxtInspection, TxtInspectionError};

/// Confirms that the Flutter desktop client can call the shared Rust engine.
#[must_use]
#[allow(clippy::needless_pass_by_value)] // flutter_rust_bridge needs an owned String.
pub fn greeting(name: String) -> String {
    format!("净书阁 Rust 引擎已就绪，{name}")
}

/// Runs a read-only TXT candidate diagnostic on the Rust worker pool.
///
/// # Errors
///
/// Returns a reader-facing message for unsupported, unreadable, oversized,
/// or undecodable input. No manuscript text is included in error messages.
#[allow(clippy::needless_pass_by_value)] // FFI needs an owned String.
pub fn inspect_txt_book(path: String, max_preview: Option<u32>) -> Result<TxtInspection, String> {
    let preview = max_preview.map(|limit| usize::try_from(limit).unwrap_or(usize::MAX));
    txt_inspection::inspect_txt(Path::new(&path), preview).map_err(|error| match error {
        TxtInspectionError::UnsupportedExtension => "当前只支持 TXT 候选诊断。".to_owned(),
        TxtInspectionError::NotARegularFile => "请选择一个可读取的 TXT 文件。".to_owned(),
        TxtInspectionError::FileTooLarge { .. } => {
            "书稿超过本阶段诊断的 256 MiB 资源保护限额。".to_owned()
        }
        TxtInspectionError::ReadFailed { kind, .. } => match kind {
            IoFailureKind::NotFound => "未找到书稿，请重新选择文件。".to_owned(),
            IoFailureKind::PermissionDenied => "没有权限读取书稿，请检查文件权限。".to_owned(),
            _ => "暂时无法读取书稿，请检查文件是否可用。".to_owned(),
        },
        TxtInspectionError::DecodeFailed { .. } => {
            "无法按 UTF-8、带 BOM 的 UTF-16 或 GB18030 完整解码，请检查书稿编码。".to_owned()
        }
    })
}

#[cfg(test)]
mod tests {
    use super::greeting;

    #[test]
    fn greeting_confirms_the_engine_is_reachable() {
        assert_eq!(greeting("书房".to_owned()), "净书阁 Rust 引擎已就绪，书房");
    }
}
