# Engine rule migration coverage

The M1 TXT pipeline in `2.0.x` follows the automatic desktop workflow of
the legacy `engine.js`. It produces a read-only outline and source ranges.
The review and export stages consume this outline without changing the input.

## What the counts mean

| Value | Stage | What gets counted |
| --- | --- | --- |
| `strict_candidate_count`, `loose_candidate_count` | `txt_inspection::inspect_txt` | Independent line matches. Loose includes strict. The preview limit affects neither count. |
| `book.strict_count` | `structure::segments::Scan` | Strict first-pass estimate after applying position, sequence and volume evidence. Used to decide whether to try loose detection. |
| `book.chapter_count()` | `structure::parse_book` | The sum of the final chapter lists after per-volume acceptance, folding, optional retry and closing sections. |

`structure::structure_txt` reads a file and returns `TxtStructure` with its
encoding, input byte count and `BookStructure`. The desktop calls
`api::analyze_txt_book` for both candidate statistics and a bounded outline
from one decoded snapshot. CLI `inspect` and `structure` keep distinct JSON
stages, `line_candidates_only` and `book_structure`. Both schemas are version 1.
The Rust/Flutter API version is 8. Fallible bridge calls return a structured error code and message. The desktop also accepts extracted EPUB and DOCX text.

## Line-local forms

`chapter_candidate::recognize` handles the following groups. An isolated
match provides a candidate kind and rule ID. The context pass may supply a
different heading or split a volume prefix before recognizing a chapter.

| Family | Migrated behavior |
| --- | --- |
| Arabic and explicit numbers | Bare Arabic number with a short title, `第N章/回/节/话`, `Chapter N` and `Chap. N`. Chapter zero is unnumbered. |
| Less common units | `第N夜/幕/折/讲/课/萌` with a separator and title. |
| Classical forms | Standalone `篇名第N` keeps its `Ancient` kind. |
| Specials | Prologues, endings, appendices, extras and suffixes such as `委托（一）`. |
| Wrappers | Decorative prefixes, `正文` or `VIP` labels, wrapped markers, `〔一〕标题` and `【001】标题`. |
| Loose extensions | Chinese number plus separator or space, unit-first, financial and bare Chinese numbers, day units, episodes, English parts and `卷名·第N篇·标题`. The last form keeps its entire title. |
| Rejections | Date-like and quantity-only strings, selected punctuation, short list-like brackets and the known free-reading ad suffix. A unit followed directly by the next character of a common word (`第一节课`, `第一回合`, `第三集中营`, `第一部长`) is a quantity phrase, not a heading; `章` is exempt because titles often continue with `程序`, `承诺` and the like. The pairs live in `chapter_candidate::UNIT_COLLISIONS`. |
| User exclusions | `structure::Exclusions` adds line-level regexes. A hit line keeps its place in the body but never opens a chapter or a volume. Empty by default, so the default outline is unchanged. Rules arrive through the existing protect channel (`cleanup::encode_exclusion_rule`, `--rules-file` JSON pack `exclude`), never overriding built-ins. |

`ChapterCandidate.raw` preserves the exact string passed to the recognizer.
For diagnostics that is the original logical line. Whole-book parsing can
supply trimmed or normalized text, or only the chapter suffix. Use the source
ranges below to recover the decoded original.

## Whole-book context and volume detection

| Legacy behavior | Rust implementation and acceptance conditions |
| --- | --- |
| Invisible characters | `structure::recognition_view` removes U+200B–200F, U+202A–202E, U+2060 and U+FEFF and maps U+00A0 to a space. Each physical line keeps its index. |
| Bare-number trust | `book_context::trusted_numbers` requires at least 20 physical lines. A short plausible title needs both neighboring numbers somewhere in the book, a heading position and a body longer than 20 units within the next three lines. Fewer than eight trusted positions disables the fallback. |
| Historical headings | `book_context::loose_hits` checks unindented history forms, their suffixes and the following nonblank line. A history hit disables the category-sequence fallback. |
| Category sequence | A short unindented category prefix needs two distinct numbers. The last nonblank line may supply evidence but cannot head a body. |
| D-19 short headings | Above 60% indentation, a heading follows a blank line or starts the book and precedes indented text. The limit is 12 units, or eight for indented headings when at least 90% of nonblank lines are indented. Existing loose candidates take precedence in this rule. |
| Opening table of contents | Below 10% indentation, inspect the first 40 physical lines for a run of at least five indented short titles, with at least five distinct entries and at most 5% of nonblank lines. Match unindented occurrences in heading position followed by more than 15 units of text. |
| Standalone volumes | `volume::volume_heading` recognizes numbered, Roman-numeral, wrapped and printed-book forms, including explicit `第N集/篇` volume names in strict mode. Booklet units `第N册`, `第N本` and `上/下册` count as volumes too; a bare `第一本` needs a subtitle, and a quantity phrase such as `第N集合` or `第N部长` is rejected. It filters author notes, prose, sentence fragments, chapter residue and valid inline splits. Loose mode treats ordinary `第N集` as a chapter. An explicit `第N集/篇 第M章` line is split into a volume prefix and a chapter. |
| Inline volumes | `VolumeContext::split` handles prefix, colon, bracketed, attached and loose printed-book forms. A bare CJK prefix needs a run of three consecutive numbers among its first 60 markers and passes stop-word and punctuation checks. `volume_key` coalesces repeated inline prefixes. |
| Number restarts | A return to 1–3 after at least 10 can start a segment. Numbered headings qualify directly. Other numbered forms require a preceding separator. A run of eight or more blank lines counts as separator evidence in both the scan and the per-volume pass, without creating a boundary by itself. |
| Short segments | `Scan::take_bounds` merges an unnamed opening segment of fewer than ten estimates into the next segment. Later segments of fewer than three merge backward. Zero or one remaining segment uses a single unnamed volume starting at line 1. |

The first loose attempt runs when the strict estimate is below five, the book
has more than 120 nonblank lines per strict estimate, or the strict outline
leaves a chapter above 20,000 working units. Both outlines are kept and
compared instead of trusting the heading count alone. Loose must keep every
strict chapter and stay at or below `max(12, floor(nonblank / 3))`. When the
strict outline has an oversized chapter it is adopted if it leaves no more
oversized chapters than strict, adds at least one chapter and adds no more than
one short fragment per four chapters plus four; when the strict outline has no
oversized chapter the original growth rule applies: more headings, 1.5 times as
many once the strict side has five. `segment_loose` records which scan supplied
the volume boundaries.

This strict/loose comparison plus the quality gate is our equivalent of the
rule-set competition used by other local TXT tools: two rule families are run on
the same file and the outline with better evidence wins. A third automatic
family is deliberately not added yet. A 1,200-book measurement shows the
dominant error is missed chapters (37% of books have number gaps, 7% of chapters
sit in a gap), not spurious ones, so extra families would mainly add fragments.
The user-switchable part is covered by `Exclusions` instead.

## 章号体检

`BookStructure::numbering` reports `duplicates`, `missing`,
`volumes_with_duplicates`, `volumes_with_missing` and
`volumes_starting_after_one`. It reads the parsed outline only and never moves
a chapter. The same measurement over the corpus is the reason a user-facing
"缺章" report is worth having: numbers are cheap to check and users notice them
long before they notice a wrong volume name.

## Chapter acceptance and end matter

- `structure::accept` resets chapter state at each volume. Explicit numbered
  headings may jump and record anomalies. Bare and classical forms use the
  opening position, a separator, continuity, skipped-number evidence or a
  trusted position. Special headings consume no running chapter number in
  this pass. A rejected line stays in its original source range.
- A malformed possible next bare number can admit either of the next two
  numbers after it. This recovers continuity without manufacturing a chapter
  for the malformed line.
- A normalized title repeated within four lines before any body is a duplicate
  heading. Repeated page headers are tracked separately. A repeated block
  requires matching adjacent non-inline numbered headings and equal filtered
  bodies with at least two paragraphs. `ParagraphPlan` records skipped ranges
  and continuations for the final volume's paragraph checks.
- A heading with no working body is folded out of the chapter list. Its
  trimmed raw length contributes to the preceding chapter, or to the next
  nonempty chapter for leading titles. The latter remains in the volume
  lead physically but counts as preceding text for a closing marker.
- A chapter under 120 working units is also folded, but only when it is
  demonstrably a directory leftover and the preceding chapter has at least 800
  units. Leftover means the title or every body line is boilerplate (`本章完`,
  `未完待续`, `求票`, `请假`, `感谢`, `上架` and similar) or a body line is itself
  another heading. Short but real chapters, short-story collections and poetry
  keep every entry.
  `structure::extras` groups a consecutive tail of extras in the final volume
  only if the tail reaches 10,000 UTF-16 units and at least one chapter has
  three qualifying subheadings. An introduction keeps its heading. Adjacent
  subheadings can form empty sections, following the legacy implementation.
- A strict result with 1–59 chapters and a working chapter length of at least
  10,000 units gets one loose retry using the same volume bounds. It needs five
  additional chapters and at most 10% poor titles. Titles outside 3–34 units,
  leading brackets and numeric list prefixes count against it. `loose` records
  the final choice and can differ from `segment_loose`.
- A chapter still above 20,000 working units after that choice is re-parsed
  alone, over its own line range, with the loose markers. The replacement is
  kept only when it yields at least two chapters and the largest of them is at
  most 70% of the original body. Other volumes and chapters keep the chosen
  result, so one broken chapter cannot loosen the whole book.
- A book that ends with no chapter at all, or with a single chapter above
  20,000 working units, is split by length so the converted book stays
  navigable. Sections aim at 6,000 units and cut on a blank line, or at 1.5
  times that when the file has none. A trailing section below 3,000 units folds
  back into its predecessor, and a volume range below 3,000 units is left as it
  is. Synthetic sections are titled `第N节` and continue the original chapter
  number when the first section keeps a real heading. This step runs in both
  recognition modes.
- After that choice, `split_special` can extract the first standalone
  `完本感言`, `作者的话`, `后记`, `尾声` or `感言` from the last chapter if body
  text precedes it. `extra_splits` counts net additions from both operations.

## Source contract and remaining work

Each `Volume.lead` followed by every `Chapter.source` in book order partitions
the decoded input. Lines start at 1, UTF-8 byte offsets at 0, and both end
fields are exclusive. A lead may be empty. The first lead also covers any
preamble before the first detected volume. Chapter ranges include headings,
line endings, skipped headers, folded lines and rejected candidates.
A book with no usable chapters retains the full text in its lead. Offsets
refer to decoded text after removing the encoding BOM. Recovering the original
file bytes requires the original file, particularly for GB18030 and UTF-16.

`body_units` is a working UTF-16 length for structural decisions. Only narrow
structural exclusions, including known ad headings, update stamps and selected
short watermarks, are active during structure detection. The separate
`cleanup` stage suggests edits to complete lines or fragments and protects
recognized headings and literal allow-list matches. `workflow` verifies the
text fingerprint and selected edits, then reparses the revised text before
publishing a new TXT or EPUB file. See [review rules](../../docs/CLEANUP_RULES.md)
and [format limits](../../docs/EBOOK_FORMATS.md). Full legacy paragraph cleanup,
manual volume boundaries, style hints, notes, verse and nested sections remain pending. JavaScript and Rust regex semantics can still
differ for whitespace such as NEL and FEFF, for U+2028/U+2029 inside a title
and for some supplementary-character quantifiers. Mixed Arabic and Chinese
number tokens can be rejected where the legacy engine guessed a number.
The Rust recognizer also strips an initial full-width period after the chapter
unit when deriving a title. These differences are outside the matched corpus.

## Evidence and limits

Synthetic tests cover line rules, context, both loose decisions, restarts,
repeated headers, block suppression, end matter and exact reconstruction from
source ranges. The local 100-book alpha.2 and alpha.3 runs matched the legacy source starts,
volume-name hashes, per-volume counts, title hashes, chapter numbers and mode
choices across 408 volumes and 91,314 chapters. The four compared decision
counts also agreed. Independent decoding verified range coverage and all 100
input hashes stayed unchanged.

One book yielded no chapters in either engine. The corpus recorded zero
`trusted_numbers` acceptances and zero `extra_splits`, so those branches rely
on synthetic tests here. The comparison excludes cleaned bodies. An independent
catalog check found 705 unique whole-line title matches outside recognized
chapter starts. These require review before making any accuracy claim.
See [the regression guide](../../docs/REGRESSION_GUIDE.md) for the local workflow.
Book text, titles, source paths and per-book reports stay outside Git.
