#!/usr/bin/env node
// All text stays in memory. Read-only legacy runs share the manifest, path
// isolation, pre/post hashes and statistical checks of run_legacy_baseline.
import { createHash } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { runBaselineCli } from './run_legacy_baseline.mjs';

const HELP = `Capture zero-based legacy volume and chapter boundaries for local comparison.

  node tool/run_legacy_structure.mjs --legacy-repo <directory> --dataset <directory> [--output <directory>]

The default output is target/local-baseline/legacy-structure. Repeated runs
replace the report files. Output must be outside both inputs, including links.
Only counts, positions, anonymous IDs and hashes are saved. Exit codes are
0 for a matching baseline, 1 for book errors or differences, 2 for setup errors.
`;
const hash = text => createHash('sha256').update(text, 'utf8').digest('hex');

function check(value) {
  if (!value) throw Object.assign(new Error('Invalid structure'), { code: 'INVALID_LEGACY_STRUCTURE' });
}

// The legacy engine stores zero-based .line in each accepted chapter.
// regroupExtras and splitSpecial can synthesize chapters with no source
// coordinates. Never infer their origins from a possibly repeated heading.
export function captureStructure({ lines, segments, bounds, parsed, lastChapter, splitSpecial }) {
  const validLine = value => Number.isSafeInteger(value) && value >= 0 && value < lines.length;
  const segmentStarts = bounds.map(b => b.line);
  check(segmentStarts.every((line, i) => validLine(line) && (!i || line > segmentStarts[i - 1])));
  const regrouped = Boolean(parsed.stats.extra);
  check(parsed.vols.length === bounds.length || (regrouped && parsed.vols.length === bounds.length + 1));
  let previous = -1;
  const volumes = parsed.vols.map((v, vi) => {
    const lastVolume = vi === parsed.vols.length - 1;
    const extras = lastVolume && regrouped;
    check(typeof (v.name ?? '') === 'string');
    const chapters = v.chapters.map((c, ci) => {
      check(c && typeof c.text === 'string' && Array.isArray(c.paras) && c.paras.every(p => typeof p === 'string'));
      const tail = lastVolume && splitSpecial && ci === v.chapters.length - 1;
      const original = lastVolume && splitSpecial && ci === v.chapters.length - 2;
      if (original) check(lastChapter && c.text === lastChapter.text);
      const startLine = (original ? lastChapter.line : c.line) ?? null;
      if (startLine === null) check(extras || tail);
      else {
        check(validLine(startLine) && startLine > previous);
        check(startLine >= (extras ? segmentStarts.at(-1) : segmentStarts[vi]));
        check(extras || vi + 1 === segmentStarts.length || startLine < segmentStarts[vi + 1]);
        previous = startLine;
      }
      const number = c.unnumbered || c.special || c.num === 0 ? null : c.num;
      check(number === null || (Number.isSafeInteger(number) && number > 0));
      return {
        startLine, number, titleSha256: hash(c.text),
        bodyChars: c.paras.reduce((sum, p) => sum + p.length, 0),
        bodySha256: hash(c.paras.join('\n')), paragraphs: c.paras.length,
      };
    });
    return {
      startLine: extras ? (chapters[0]?.startLine ?? null) : segmentStarts[vi],
      nameSha256: hash(v.name ?? ''), chapters,
    };
  });
  return {
    totalLines: lines.length, segmentLoose: Boolean(segments.loose), loose: Boolean(parsed.loose),
    segmentStarts, regrouped, splitSpecial: Boolean(splitSpecial), volumes,
  };
}

export const structureProfile = {
  defaultOutput: fileURLToPath(new URL('../target/local-baseline/legacy-structure', import.meta.url)),
  help: HELP,
  capture: captureStructure,
  summarize(records) {
    const volumes = records.flatMap(record => record.volumes);
    return {
      schemaVersion: 1, stage: 'legacy_structure', lineBase: 0,
      lineUnit: 'LF split after stripInvisibles, including the final empty line',
      digest: 'SHA-256 of UTF-8 titles and volume names, and of LF-joined cleaned paragraphs',
      bodyCharsUnit: 'UTF-16 code units in cleaned paragraphs, excluding separators between paragraphs',
      volumesWithoutSourceLine: volumes.filter(v => v.startLine === null).length,
      chaptersWithoutSourceLine: volumes.reduce((sum, v) => sum + v.chapters.filter(c => c.startLine === null).length, 0),
      splitSpecialBooks: records.filter(r => r.splitSpecial).length,
      regroupedBooks: records.filter(r => r.regrouped).length,
    };
  },
};

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  runBaselineCli(structureProfile);
}
