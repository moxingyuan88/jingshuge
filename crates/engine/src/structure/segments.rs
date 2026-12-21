//! Estimate volume boundaries before applying the stricter per-volume parser.
//! Keep sparse events so candidate recognition is not repeated on every pass.

use std::collections::HashMap;
use std::sync::LazyLock;

use regex::Regex;

use super::{Book, ContextHit, ContextRule, is_heading_ad};
use crate::book_context::{is_separator, loose_hits};
use crate::chapter_candidate::{
    CandidateKind, RecognitionMode, recognize, recognize_glued_chapter,
};
use crate::volume::{volume_heading, volume_key};

pub(super) fn should_try_loose(strict: usize, lines: usize) -> bool {
    strict < 5 || lines > strict * 120
}

pub(super) fn prefer_loose(strict: usize, loose: usize, lines: usize) -> bool {
    loose > strict && (strict < 5 || loose * 2 >= strict * 3) && loose <= 12.max(lines / 3)
}

fn tidy_title(raw: &str) -> String {
    static NOTES: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"[（(][^）)]*(?:二合一|三合一|四合一|感谢[^）)]*|求[^）)]*)\s*[）)]").unwrap()
    });
    static LENGTH: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"[\s（(]*[0-9]+(?:\.[0-9]+)?\s*[kK千]\s*[）)]?$").unwrap());
    static NUMBER: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"^[0-9]+章\s*").unwrap());
    static SPACES: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\s{2,}").unwrap());
    let s = NOTES.replace_all(raw.trim(), "");
    let s = LENGTH.replace(&s, "");
    let s = NUMBER.replace(&s, "");
    let s = SPACES.replace_all(&s, " ");
    let s = s.trim_matches(|c: char| c.is_whitespace() || "-—·".contains(c));
    if s.is_empty() { raw.trim() } else { s }.to_owned()
}

pub(super) struct Heading {
    pub kind: CandidateKind,
    pub number: Option<u32>,
    pub title: String,
    pub context: Option<ContextRule>,
}

impl Heading {
    fn from_line(s: &str, mode: RecognitionMode, hit: Option<ContextHit>) -> Option<Self> {
        let (kind, number, title, context) = if let Some(hit) = hit {
            let kind = if hit.number.is_some() {
                CandidateKind::Numbered
            } else {
                CandidateKind::Special
            };
            (kind, hit.number, hit.title, Some(hit.rule))
        } else {
            let c = recognize(s, mode)?;
            (c.kind, c.number, c.title, None)
        };
        let title = if number.is_some() {
            tidy_title(&title)
        } else {
            title
        };
        Some(Self {
            kind,
            number,
            title,
            context,
        })
    }
}

pub(super) struct Mark {
    pub at: usize,
    pub head: Option<Heading>,
    pub inline: bool,
}

#[derive(Default)]
pub(super) struct Segment {
    pub start: usize,
    pub name: String,
    count: usize,
}

#[derive(Default)]
struct Estimate {
    segments: Vec<Segment>,
    cur: u32,
    previous_number: u32,
    title: String,
    last_key: String,
    separated: bool,
    started: bool,
}

impl Estimate {
    fn start(&mut self, at: usize, name: String, inline: bool) {
        // After the two segments eligible for the unnamed-intro merge,
        // any completed empty segment would fold into its predecessor.
        if self.segments.len() > 2 && self.segments.last().is_some_and(|s| s.count == 0) {
            self.segments.pop();
        }
        self.segments.push(Segment {
            start: at,
            name,
            count: 0,
        });
        self.cur = 0;
        self.previous_number = 0;
        self.title.clear();
        self.started = false;
        self.separated = inline;
    }

    fn heading(&mut self, at: usize, h: &Heading, trusted: bool) {
        let n = h.number.unwrap_or(0);
        let restart = h.number.is_some()
            && self.started
            && n <= 3
            && self.previous_number >= 10
            && (h.kind == CandidateKind::Numbered || self.separated);
        let duplicate = n == self.cur && h.title == self.title;
        let accepted = restart
            || !self.started
            || h.number.is_none()
            || ((self.separated || (h.kind == CandidateKind::BareNumber && trusted)) && !duplicate)
            || (n > self.cur && n <= self.cur + 5);
        if !accepted {
            return;
        }
        if restart || self.segments.is_empty() {
            // A restart does not erase the last explicit inline prefix.
            self.start(at, String::new(), false);
        }
        if let Some(seg) = self.segments.last_mut() {
            seg.count += 1;
        }
        self.title.clone_from(&h.title);
        self.started = true;
        if let Some(n) = h.number {
            self.cur = n;
            self.previous_number = n;
        } else {
            // Only the first pass counts a special heading towards sequence position.
            self.cur += 1;
        }
    }
}

pub(super) struct Scan {
    pub loose: bool,
    pub marks: Vec<Mark>,
    segments: Vec<Segment>,
}

impl Scan {
    pub(super) fn new<E>(
        book: &Book<'_>,
        mode: RecognitionMode,
        progress: &mut super::Progress<'_, E>,
    ) -> Result<Self, E> {
        let loose = mode == RecognitionMode::Loose;
        let mut hits = if loose {
            loose_hits(&book.lines)
        } else {
            HashMap::new()
        };
        let mut state = Estimate::default();
        let mut marks = Vec::new();
        for (at, line) in book.lines.iter().enumerate() {
            if at.is_multiple_of(4096) {
                progress(if loose {
                    "宽松扫描"
                } else {
                    "严格扫描"
                })?;
            }
            let s = line.trim();
            if s.is_empty() {
                continue;
            }
            if is_separator(s) {
                state.separated = true;
                continue;
            }
            let ad = is_heading_ad(s);
            let name = volume_heading(s, mode);
            let standalone = name.is_some();
            let pair = if standalone {
                None
            } else {
                book.prefixes.split(s, mode)
            };
            let head = if let Some((_, chap)) = &pair {
                Heading::from_line(chap, mode, None)
            } else {
                match Heading::from_line(s, mode, hits.remove(&at)) {
                    Some(heading) => Some(heading),
                    None => recognize_glued_chapter(s).and_then(|promoted| {
                        // 粘连长标题只在编号承接上一章（或全书开头前几章）时
                        // 才算章首，避免正文里“第X章……”的普通句子被拆成章。
                        let number = promoted.number?;
                        let continues = if state.started {
                            number == state.cur + 1
                        } else {
                            number <= 3
                        };
                        continues.then(|| Heading {
                            kind: promoted.kind,
                            number: promoted.number,
                            title: tidy_title(&promoted.title),
                            context: None,
                        })
                    }),
                }
            };
            let inline = pair.is_some();
            if !ad {
                if let Some(name) = name {
                    state.last_key = volume_key(&name);
                    state.start(at, name, false);
                } else {
                    if let Some((name, _)) = pair {
                        let key = volume_key(&name);
                        if key != state.last_key {
                            state.last_key = key;
                            state.start(at, name, true);
                        }
                    }
                    if let Some(h) = &head {
                        state.heading(at, h, book.trust.contains(&at));
                    }
                }
                state.separated = false;
            }
            if !ad && (inline || head.is_some()) {
                marks.push(Mark { at, head, inline });
            }
        }
        Ok(Self {
            loose,
            marks,
            segments: state.segments,
        })
    }

    pub(super) fn count(&self) -> usize {
        self.segments.iter().map(|s| s.count).sum()
    }

    pub(super) fn take_bounds(&mut self) -> Vec<Segment> {
        let mut segs = std::mem::take(&mut self.segments);
        if segs.len() > 1 && segs[0].name.is_empty() && segs[0].count < 10 {
            let lead = segs.remove(0);
            segs[0].start = lead.start;
            segs[0].count += lead.count;
        }
        let mut out = Vec::<Segment>::new();
        for seg in segs {
            if seg.count < 3
                && let Some(last) = out.last_mut()
            {
                last.count += seg.count;
            } else {
                out.push(seg);
            }
        }
        // The desktop passes one unnamed volume from line 0 for zero or one segment.
        if out.len() <= 1 {
            vec![Segment::default()]
        } else {
            out
        }
    }
}
