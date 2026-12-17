//! Conservative presentation hints for EPUB. Source text is never changed.
use crate::txt_inspection::logical_lines;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Style {
    Plain,
    Note,
    Verse,
}

fn note_number(line: &str) -> Option<usize> {
    let mut chars = line.trim().chars();
    let marker = chars.next()?;
    let number = match marker {
        '①'..='⑳' => marker as usize - '①' as usize + 1,
        '㉑'..='㉟' => marker as usize - '㉑' as usize + 21,
        _ => return None,
    };
    let body = chars.as_str().trim_start();
    (!body.is_empty()
        && (body.chars().count() > 8
            || !body.starts_with(['.', '．', '、', ':', '：', '。', ')', '）'])))
    .then_some(number)
}

fn verse(line: &str) -> Option<(usize, bool)> {
    if line.len() > 96
        || line
            .chars()
            .take(2)
            .filter(|c| matches!(c, ' ' | '　'))
            .count()
            != 2
    {
        return None;
    }
    let trimmed = line.trim();
    let mut chars = trimmed.chars();
    let end = match chars.next_back()? {
        '，' | '、' | '；' => false,
        '。' | '！' | '？' | '…' => true,
        _ => return None,
    };
    let width = chars
        .clone()
        .filter(|c| !"，、；。！？…· ".contains(*c))
        .count();
    (matches!(width, 5 | 7)
        && chars.all(|c| matches!(c, '㐀'..='鿿') || "，、；。！？…· ".contains(c)))
    .then_some((width, end))
}

pub(super) fn styles(
    text: &str,
    progress: &mut (impl FnMut(&str) -> Result<(), String> + ?Sized),
) -> Result<Vec<Style>, String> {
    let lines: Vec<_> = logical_lines(text).collect();
    let mut result = vec![Style::Plain; lines.len()];
    let mut references = 0u64;
    for (i, line) in lines.iter().enumerate().skip(1) {
        if i.is_multiple_of(4096) {
            progress("打包 EPUB")?;
        }
        for c in line.chars() {
            let number = match c {
                '①'..='⑳' => c as usize - '①' as usize + 1,
                '㉑'..='㉟' => c as usize - '㉑' as usize + 21,
                _ => continue,
            };
            references |= 1u64 << number;
        }
    }

    // Only style a consecutive numbered note block at the very end of the chapter.
    let mut first_note = lines.len();
    let mut expected = 0;
    for i in (0..lines.len()).rev() {
        let Some(_) = note_number(lines[i]) else {
            break;
        };
        first_note = i;
        expected += 1;
    }
    let numbers: Vec<_> = (first_note..lines.len())
        .filter_map(|i| note_number(lines[i]))
        .collect();
    let consecutive = numbers.iter().copied().eq(1..=expected);
    if first_note < lines.len() && consecutive && expected <= 35 {
        let note_mask = (1u64 << (expected + 1)) - 2;
        if references & note_mask == note_mask {
            for style in &mut result[first_note..] {
                *style = Style::Note;
            }
        }
    }

    let limit = if first_note < lines.len() {
        first_note
    } else {
        lines.len()
    };
    let mut run: Vec<(usize, bool)> = Vec::new();
    for (i, line) in lines.iter().enumerate().take(limit).skip(1) {
        let candidate = verse(line);
        if candidate.is_none_or(|(width, end)| {
            run.last().is_some_and(|&(previous, previous_end)| {
                let old_width = verse(lines[previous]).map(|x| x.0);
                old_width != Some(width) || previous_end == end
            })
        }) {
            if run.len() >= 4 && run.last().is_some_and(|entry| entry.1) {
                for &(line, _) in &run {
                    result[line] = Style::Verse;
                }
            }
            run.clear();
        }
        if let Some(candidate) = candidate {
            run.push((i, candidate.1));
        }
    }
    if run.len() >= 4 && run.last().is_some_and(|entry| entry.1) {
        for &(line, _) in &run {
            result[line] = Style::Verse;
        }
    }
    Ok(result)
}
