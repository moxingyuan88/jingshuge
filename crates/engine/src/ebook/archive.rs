//! Index every central-directory record: `ZipArchive` collapses equal names
//! before exposing even its by-index interface. Never extract paths to disk.
use super::{EngineError, MAX_DOCX_ENTRIES, MAX_ENTRIES, MAX_EXPANDED, MAX_PART};
use std::collections::HashMap;
use std::fs::File;
use std::io::{BufReader, Read};
use std::path::Path;
use zip::read::{OwnedZipFileEntry, ZipFile};
use zip::unstable::read::ZipIterable;

const MISSING: &str = "电子书缺少必需的文件，或文件已加密、压缩格式不受支持。";
const CONFLICT: &str =
    "EPUB 引用的重名文件内容不同，无法确定应使用哪一份。请修复重名文件后再导入。";
const BUDGET: &str = "电子书单个文件超过 64 MiB，或累计解压超过 256 MiB。";
const CORRUPT: &str = "电子书解压或校验失败。";

pub(super) struct Archive {
    reader: BufReader<File>,
    entries: HashMap<Vec<u8>, Vec<OwnedZipFileEntry>>,
    pub(super) remaining: u64,
    // Cover, TOC and CSS parsing normally tolerates absent optional parts.
    // Never let that fallback hide ambiguity in a part we actually consumed.
    duplicate_error: Option<String>,
}

fn invalid(_: zip::result::ZipError) -> EngineError {
    EngineError::new(
        "input.invalid_archive",
        "无法打开电子书压缩包，文件可能已损坏。",
    )
}

impl Archive {
    pub(super) fn open(file: File, path: &Path) -> Result<Self, EngineError> {
        let epub = path
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("epub"));
        let limit = if epub { MAX_ENTRIES } else { MAX_DOCX_ENTRIES };
        let mut reader = BufReader::new(file);
        let mut zip =
            ZipIterable::try_new(&mut reader, zip::read::Config::default()).map_err(invalid)?;
        if zip.len() > limit {
            return Err(EngineError::new(
                "input.limit_exceeded",
                format!("电子书压缩包条目超过 {limit} 个。"),
            ));
        }
        let mut entries = HashMap::with_capacity(zip.len());
        for item in zip.files().map_err(invalid)? {
            let entry = item.map_err(invalid)?;
            // Match UTF-8 bytes first, with the ZIP library's CP437 decoding
            // for legacy names which cannot be UTF-8.
            let key = if std::str::from_utf8(entry.name_raw()).is_ok() {
                entry.name_raw().to_vec()
            } else {
                entry.name().map_or_else(
                    |_| entry.name_raw().to_vec(),
                    |s| s.into_owned().into_bytes(),
                )
            };
            let copies: &mut Vec<_> = entries.entry(key).or_default();
            if !epub && !copies.is_empty() {
                return Err(EngineError::new(
                    "input.invalid_archive",
                    "电子书压缩包中有重名文件。",
                ));
            }
            copies.push(OwnedZipFileEntry::from(entry));
        }
        Ok(Self {
            reader,
            entries,
            remaining: MAX_EXPANDED,
            duplicate_error: None,
        })
    }

    pub(super) fn contains(&self, name: &str) -> bool {
        self.entries.contains_key(name.as_bytes())
    }

    pub(super) fn entry(
        &mut self,
        name: &str,
    ) -> Result<ZipFile<'_, BufReader<File>>, &'static str> {
        let entry = self.entries.get(name.as_bytes()).ok_or(MISSING)?;
        entry[0]
            .as_ref()
            .with_reader(&mut self.reader, zip::ZipReadOptions::default())
            .map_err(|_| MISSING)
    }

    pub(super) fn has_copies(&self, name: &str) -> bool {
        self.entries
            .get(name.as_bytes())
            .is_some_and(|copies| copies.len() > 1)
    }

    pub(super) fn check_duplicates(&self) -> Result<(), EngineError> {
        if let Some(msg) = &self.duplicate_error {
            return Err(EngineError::new(
                if msg == BUDGET {
                    "input.limit_exceeded"
                } else {
                    "input.invalid_archive"
                },
                msg.clone(),
            ));
        }
        Ok(())
    }

    pub(super) fn bytes(&mut self, name: &str) -> Result<Vec<u8>, String> {
        let copies = self.entries.get_mut(name.as_bytes()).ok_or(MISSING)?;
        let result = read_copies(&mut self.reader, copies, &mut self.remaining);
        if copies.len() > 1 {
            match &result {
                Ok(_) => copies.truncate(1),
                Err(msg) => self.duplicate_error = Some(msg.clone()),
            }
        }
        result
    }
}

fn read_copies(
    reader: &mut BufReader<File>,
    copies: &[OwnedZipFileEntry],
    remaining: &mut u64,
) -> Result<Vec<u8>, String> {
    let mut bytes = Vec::new();
    let mut buffer = [0; 8192];
    for (index, entry) in copies.iter().enumerate() {
        let entry = entry.as_ref();
        if !entry.is_file() || entry.is_symlink() || entry.encrypted() {
            return Err("电子书正文必须是未加密的普通文件。".into());
        }
        let limit = MAX_PART.min(*remaining);
        if entry.size() > limit {
            return Err(BUDGET.into());
        }
        if index > 0 && entry.size() != bytes.len() as u64 {
            return Err(CONFLICT.into());
        }
        let declared = entry.size();
        let mut file = entry
            .with_reader(reader, zip::ZipReadOptions::default())
            .map_err(|_| MISSING)?
            .take(limit + 1);
        let mut size = 0;
        loop {
            let n = file.read(&mut buffer).map_err(|_| CORRUPT)?;
            if n == 0 {
                break;
            }
            *remaining = remaining.saturating_sub(n as u64);
            if (size + n) as u64 > limit {
                return Err(BUDGET.into());
            }
            if index == 0 {
                bytes.extend_from_slice(&buffer[..n]);
            } else if bytes.get(size..size + n) != Some(&buffer[..n]) {
                return Err(CONFLICT.into());
            }
            size += n;
        }
        if size as u64 != declared {
            return Err("电子书解压大小异常或超过限制。".into());
        }
    }
    Ok(bytes)
}
