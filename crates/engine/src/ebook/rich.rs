//! 富样式旁表：按 1-based 行号记录内联粗斜体/链接、块级结构与脚注标记。
//! 正文文本本身不混入标签，清理规则、字数统计与目录识别不受影响。

use std::collections::{BTreeSet, HashMap, HashSet};

use crate::cleanup::Suggestion;
use crate::txt_inspection::logical_lines;

/// 表格行在纯文本旁表中的单元格分隔符（有效 XML 字符、非空白、不被 trim 或折叠）。
pub(crate) const TABLE_CELL_SEP: &str = "\u{241f}";

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) enum BlockStyle {
    #[default]
    Normal,
    Center,
    Quote,
    List {
        ordered: bool,
        depth: usize,
    },
    TableRow {
        header: bool,
    },
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct InlineSpan {
    pub start: usize,
    pub end: usize,
    pub bold: bool,
    pub italic: bool,
    /// 导入/修订前为原书 1-based 目标行号；导出前统一映射为导出正文 content 的 1-based 行号。
    pub link_line: Option<usize>,
    pub noteref: bool,
    pub classes: String,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct LineStyle {
    pub block: BlockStyle,
    pub spans: Vec<InlineSpan>,
    pub classes: String,
    pub footnote: bool,
}

impl LineStyle {
    pub(crate) fn is_plain(&self, include_classes: bool) -> bool {
        self.block == BlockStyle::Normal
            && self.spans.is_empty()
            && !self.footnote
            && (!include_classes || self.classes.is_empty())
    }
}

/// 修订后导出正文中实际渲染用的非重叠片段（覆盖整段 text）。
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct FlatSpan {
    pub start: usize,
    pub end: usize,
    pub bold: bool,
    pub italic: bool,
    pub link_line: Option<usize>,
    pub noteref: bool,
    pub classes: String,
}

impl FlatSpan {
    fn same_style(&self, other: &Self) -> bool {
        self.bold == other.bold
            && self.italic == other.italic
            && self.link_line == other.link_line
            && (self.link_line.is_none() || self.noteref == other.noteref)
            && self.classes == other.classes
    }
}

fn floor_char(s: &str, mut pos: usize) -> usize {
    pos = pos.min(s.len());
    while pos > 0 && !s.is_char_boundary(pos) {
        pos -= 1;
    }
    pos
}

fn ceil_char(s: &str, mut pos: usize) -> usize {
    pos = pos.min(s.len());
    while pos < s.len() && !s.is_char_boundary(pos) {
        pos += 1;
    }
    pos
}

fn merge_classes(parts: impl Iterator<Item = String>) -> String {
    let mut out = String::new();
    for part in parts {
        for token in part.split_whitespace() {
            if out.split_whitespace().any(|t| t == token) {
                continue;
            }
            let extra = token.len() + usize::from(!out.is_empty());
            if out.len() + extra > 128 {
                break;
            }
            if !out.is_empty() {
                out.push(' ');
            }
            out.push_str(token);
        }
    }
    out
}

/// 将一行的重叠 span 展平成互不交叉的连续片段；偏移相对 `text`（`text` 在行内的起点为 `base_offset`）。
pub(crate) fn flatten_line_spans(
    style: Option<&LineStyle>,
    text: &str,
    base_offset: usize,
    preserve_css: bool,
) -> Vec<FlatSpan> {
    let mut result = Vec::new();
    if text.is_empty() {
        return result;
    }
    let window_start = base_offset;
    let window_end = base_offset.saturating_add(text.len());
    let mut normalized: Vec<(usize, usize, &InlineSpan)> = Vec::new();
    if let Some(style) = style {
        for sp in &style.spans {
            let lo = sp.start.max(window_start);
            let hi = sp.end.min(window_end);
            if lo >= hi {
                continue;
            }
            let s = floor_char(text, lo - window_start);
            let e = ceil_char(text, hi - window_start);
            if s < e {
                normalized.push((s, e, sp));
            }
        }
    }
    if normalized.is_empty() {
        return vec![FlatSpan {
            start: 0,
            end: text.len(),
            bold: false,
            italic: false,
            link_line: None,
            noteref: false,
            classes: String::new(),
        }];
    }
    let mut cuts = BTreeSet::new();
    cuts.insert(0);
    cuts.insert(text.len());
    for &(s, e, _) in &normalized {
        cuts.insert(s);
        cuts.insert(e);
    }
    let cuts: Vec<usize> = cuts.into_iter().collect();
    for pair in cuts.windows(2) {
        let (w0, w1) = (pair[0], pair[1]);
        if w0 >= w1 {
            continue;
        }
        let active: Vec<&InlineSpan> = normalized
            .iter()
            .filter(|(s, e, _)| *s <= w0 && *e >= w1)
            .map(|(_, _, sp)| *sp)
            .collect();
        let bold = active.iter().any(|sp| sp.bold);
        let italic = active.iter().any(|sp| sp.italic);
        let link_line = active.iter().find_map(|sp| sp.link_line);
        let noteref = link_line.is_some()
            && active
                .iter()
                .any(|sp| sp.link_line == link_line && sp.noteref);
        let classes = if preserve_css {
            merge_classes(active.iter().map(|sp| sp.classes.clone()))
        } else {
            String::new()
        };
        let seg = FlatSpan {
            start: w0,
            end: w1,
            bold,
            italic,
            link_line,
            noteref,
            classes,
        };
        if let Some(last) = result.last_mut()
            && last.end == seg.start
            && last.same_style(&seg)
        {
            last.end = seg.end;
        } else {
            result.push(seg);
        }
    }
    result
}

fn count_line_endings(s: &str) -> usize {
    let mut count = 0;
    let mut bytes = s.bytes().peekable();
    while let Some(b) = bytes.next() {
        if b == b'\r' {
            if bytes.peek() == Some(&b'\n') {
                bytes.next();
            }
            count += 1;
        } else if b == b'\n' {
            count += 1;
        }
    }
    count
}

/// 与 `cleanup::apply_edits` 逐行替换规则保持一致的原行 -> 新行映射；被整行删除的原行映射为 None。
pub(crate) fn map_original_lines(
    text: &str,
    changes: &[Suggestion],
    selected: &HashSet<usize>,
    multiline: bool,
) -> Vec<Option<usize>> {
    let mut edits: HashMap<usize, Option<&str>> = HashMap::new();
    for edit in changes {
        if selected.contains(&edit.line) {
            let valid = multiline || !edit.replacement.contains(['\r', '\n']);
            let replacement = valid.then_some(edit.replacement.as_str());
            edits
                .entry(edit.line)
                .and_modify(|entry| *entry = None)
                .or_insert(replacement);
        }
    }
    let mut out = Vec::with_capacity(logical_lines(text).count());
    let mut next_line = 1usize;
    for (index, _) in logical_lines(text).enumerate() {
        let line_no = index + 1;
        match edits.get(&line_no).copied().flatten() {
            Some("") => out.push(None),
            Some(rep) => {
                out.push(Some(next_line));
                next_line += count_line_endings(rep) + 1;
            }
            None => {
                out.push(Some(next_line));
                next_line += 1;
            }
        }
    }
    out
}

/// 把按原书行号记录的富样式映射到修订后 `content` 的绝对行号，并把链接目标行号一并换算为新行号。
/// 被编辑行按原片段文字定位新位置（找不到的片段不强行猜位置）；链接目标行被整行删除时去掉链接目标。
pub(crate) fn map_rich_lines(
    source_text: &str,
    source_styles: &[LineStyle],
    orig_to_new: &[Option<usize>],
    content: &str,
    preserve_css: bool,
) -> Vec<LineStyle> {
    let src_lines: Vec<&str> = logical_lines(source_text).collect();
    let dst_lines: Vec<&str> = logical_lines(content).collect();
    let mut out = vec![LineStyle::default(); dst_lines.len()];

    for (i, src_style) in source_styles.iter().enumerate() {
        let Some(new_line) = orig_to_new.get(i).copied().flatten() else {
            continue;
        };
        if new_line == 0 || new_line > dst_lines.len() {
            continue;
        }
        let dst = &mut out[new_line - 1];
        dst.block = src_style.block.clone();
        dst.footnote = src_style.footnote;
        if preserve_css {
            dst.classes.clone_from(&src_style.classes);
        }
        let src_line = src_lines.get(i).copied().unwrap_or("");
        let dst_line = dst_lines[new_line - 1];
        for sp in &src_style.spans {
            let mapped = if src_line == dst_line {
                Some((sp.start, sp.end))
            } else {
                let mut found = None;
                if sp.start <= sp.end
                    && let Some(sub) = src_line.get(sp.start..sp.end)
                    && !sub.is_empty()
                    && let Some(pos) = dst_line.find(sub)
                {
                    found = Some((pos, pos + sub.len()));
                }
                found
            };
            let Some((mut s, mut e)) = mapped else {
                continue;
            };
            s = floor_char(dst_line, s.min(dst_line.len()));
            e = ceil_char(dst_line, e.min(dst_line.len()));
            if s >= e {
                continue;
            }
            let link_line = sp.link_line.and_then(|target| {
                orig_to_new
                    .get(target.saturating_sub(1))
                    .copied()
                    .flatten()
                    .filter(|&nl| nl >= 1 && nl <= dst_lines.len())
            });
            if !sp.bold
                && !sp.italic
                && link_line.is_none()
                && (!preserve_css || sp.classes.trim().is_empty())
            {
                continue;
            }
            dst.spans.push(InlineSpan {
                start: s,
                end: e,
                bold: sp.bold,
                italic: sp.italic,
                link_line,
                noteref: sp.noteref && link_line.is_some(),
                classes: if preserve_css {
                    sp.classes.clone()
                } else {
                    String::new()
                },
            });
        }
    }

    for (idx, style) in out.iter_mut().enumerate() {
        let line = dst_lines[idx];
        style
            .spans
            .sort_by_key(|sp| (sp.start, sp.end, sp.link_line.is_none()));
        style.spans.dedup();
        style
            .spans
            .retain(|sp| sp.start < sp.end && sp.end <= line.len());
    }
    out
}
