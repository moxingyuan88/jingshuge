# Engine rule migration coverage

The first Rust engine slice recognizes line-local chapter heading candidates.
It follows the old implementation in `engine.js` where the table says
“migrated”. A candidate is not yet an accepted chapter boundary.

| Legacy behavior | Status | Rust entry point |
| --- | --- | --- |
| Bare Arabic number plus a short title | Migrated | `chapter_candidate::recognize` |
| `第N章`, `第N回`, `第N节`, and `第N话` | Migrated | `chapter_candidate::recognize` |
| Rare chapter units `第N夜`, `第N幕`, `第N折`, `第N讲`, `第N课`, and `第N萌` with an explicit separator | Migrated | `chapter_candidate::recognize` |
| Strict classical inline headings such as `始计第一` and `曲礼上第十二`, preserving their separate ancient kind | Migrated | `chapter_candidate::recognize` |
| Zero chapter represented as a special, unnumbered heading | Migrated | `chapter_candidate::recognize` |
| `Chapter N` and `Chap. N` | Migrated | `chapter_candidate::recognize` |
| Sequence headings such as 序章, 楔子, 番外, 后记, 尾声, and 附录 | Migrated | `chapter_candidate::recognize` |
| Decorative prefixes and `正文` or `VIP` labels on valid markers | Migrated | `chapter_candidate::recognize` |
| Bracket-wrapped chapter markers, `〔一〕标题`, and padded `【001】标题` | Migrated | `chapter_candidate::recognize` |
| Numbered suffix headings such as `委托（一）` | Migrated | `chapter_candidate::recognize` |
| Loose Chinese-number punctuation, unit-first number, financial number, bare number, day unit, `第N集`, interpunct part (`卷名·第N篇·标题`), and English part | Migrated | `chapter_candidate::recognize` with `Loose` |
| Candidate rejection for known dates, quantities, ad-title suffix, punctuation, and list-like short bracket numbers | Partially migrated | candidate-local checks |
| User allow-list exception to the ad-title gate, external heading hints, and `lctx` candidate hits | Not migrated | planned context-aware recognition API |
| Chapter acceptance by heading position, number continuity, duplicate header handling, and skipped-number recovery | Not migrated | planned context and segmenter modules |
| Volume title parsing, inline volume/chapter splitting, and restart-based volume boundaries | Not migrated | planned volume and segmenter modules |
| Whole-book strict-to-loose trigger and anti-oversegmentation limits | Not migrated | planned segmenter module |
| Context-dependent ancient-history forms, `太平广记` category sequences, D-19 unnumbered short headings, and TOC matching | Not migrated | planned whole-book context module |
| Read-only TXT decoding, statistics, NUL warnings, and bounded candidate previews | Implemented | `txt_inspection::inspect_txt` |
| Invisible-character removal, chapter-body parsing, ads, and cleanup | Not migrated | planned input and parse modules |

The Rust tests currently port candidate-level synthetic examples from
`验收脚本/regress_engine.mjs`, with additional safe positives and negatives
from comments in the old `headCandidate`. The original 20-book fixture counts
are not copied because they depend on machine-local source material and do not
provide per-title expected values. Local diagnostics also run on the 100-book
dataset. They report candidates and do not measure chapter-boundary accuracy.
Book text is excluded from Git.

Known compatibility differences remain. Rust's regex engine and JavaScript's
regular-expression engine can differ at Unicode whitespace and edge cases.
Candidate title length explicitly uses UTF-16 code units to follow JavaScript
length behavior, including ending headings, numbered special suffixes,
bracket-wrapped headings, classical prefixes, interpunct part prefixes, and
ad-title detection. Unicode whitespace separators are accepted, while exact
JavaScript `\s` compatibility for FEFF and NEL remains unimplemented.

The Rust `raw` field deliberately preserves the caller's original, untrimmed
line for every rule. The legacy engine returned `raw0` for some branches and
cleaned `s` for others. The Rust API makes this field consistent for traceability.
Titles retain each migrated rule's legacy semantics, including the complete
`卷名·第N篇·标题` string for interpunct parts.

This table distinguishes candidate-local forms from context-dependent
recognition and later processing. Allow-list exceptions, hints, `lctx`,
inline volume/chapter handling, and the whole-book strict-to-loose trigger
are planned in later layers. The standalone `篇名第N` classical rule does not
require whole-book context and is already implemented here.
