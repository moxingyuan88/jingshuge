#!/usr/bin/env node
// Only aggregate counts and hashes are written. Source books and the old repo are read-only.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { createRequire } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';

const require = createRequire(import.meta.url);
const DEFAULT_OUTPUT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../target/local-baseline/legacy-rerun');
const FIELDS = ['encoding', 'total_lines', 'total_chars', 'loose', 'volumes', 'chapters', 'ads', 'seps'];
const TOTAL_FIELDS = ['total_lines', 'total_chars', 'volumes', 'chapters', 'ads', 'seps'];
const hash = bytes => crypto.createHash('sha256').update(bytes).digest('hex');
const integer = n => Number.isSafeInteger(n) && n >= 0;
const HELP = `Run the legacy engine against a local selection manifest.

Usage
  node tool/run_legacy_baseline.mjs --legacy-repo <directory> --dataset <directory> [--output <directory>]

Options
  --legacy-repo  Old repository containing 源码/src/engine.js
  --dataset      Dataset containing 清单与对照/选书清单.json
  --output       Statistics directory, default target/local-baseline/legacy-rerun
  --help         Show this help without reading inputs or writing files

Existing statistics in the output directory may be replaced on subsequent runs.
Output must be outside the dataset and old repository, including linked paths.
Exit codes are 0 for a matching baseline, 1 for book failures or differences,
and 2 for invalid arguments, setup, manifest, or output errors.
Novel text, book names, authors, volume names, and chapter titles are omitted.
`;

class BaselineError extends Error {
  constructor(code) { super(code); this.code = code; }
}
function demand(condition, code) { if (!condition) throw new BaselineError(code); }
function inside(root, candidate) {
  const rel = path.relative(root, candidate);
  return rel === '' || (rel !== '..' && !rel.startsWith(`..${path.sep}`) && !path.isAbsolute(rel));
}
function actualDirectory(value, code) {
  try {
    const real = fs.realpathSync(path.resolve(value));
    demand(fs.statSync(real).isDirectory(), code);
    return real;
  } catch { throw new BaselineError(code); }
}
function prospectiveRealPath(value) {
  let ancestor = path.resolve(value);
  const missing = [];
  for (;;) {
    try {
      fs.lstatSync(ancestor);
      return path.resolve(fs.realpathSync(ancestor), ...missing.reverse());
    } catch (error) {
      if (error.code !== 'ENOENT') throw new BaselineError('INVALID_OUTPUT_PATH');
      const parent = path.dirname(ancestor);
      demand(parent !== ancestor, 'INVALID_OUTPUT_PATH');
      missing.push(path.basename(ancestor));
      ancestor = parent;
    }
  }
}
function inputFile(root, relative) {
  demand(typeof relative === 'string' && relative.length > 0 && !relative.includes('\0') && !path.isAbsolute(relative), 'INVALID_INPUT_PATH');
  const lexical = path.resolve(root, relative);
  demand(inside(root, lexical) && lexical !== root, 'INPUT_OUTSIDE_DATASET');
  const real = fs.realpathSync(lexical);
  demand(inside(root, real), 'INPUT_OUTSIDE_DATASET');
  demand(fs.statSync(real).isFile(), 'INPUT_NOT_FILE');
  return real;
}
function validEncoding(value) {
  return typeof value === 'string' && /^[A-Za-z0-9][A-Za-z0-9 ()._-]{0,31}$/.test(value);
}
function validateManifest(manifest) {
  demand(manifest && Array.isArray(manifest.books) && manifest.books.length > 0, 'INVALID_MANIFEST');
  if (manifest.total !== undefined) demand(manifest.total === manifest.books.length, 'INVALID_MANIFEST_TOTAL');
  const ids = new Set();
  for (const book of manifest.books) {
    demand(book && typeof book.id === 'string' && /^[A-Za-z0-9_-]+$/.test(book.id), 'INVALID_BOOK_ID');
    demand(!ids.has(book.id), 'DUPLICATE_BOOK_ID');
    ids.add(book.id);
    demand(typeof book.local_file === 'string' && book.local_file.length > 0 && !book.local_file.includes('\0') && !path.isAbsolute(book.local_file), 'INVALID_INPUT_PATH');
    demand(integer(book.bytes) && typeof book.sha256 === 'string' && /^[a-fA-F0-9]{64}$/.test(book.sha256), 'INVALID_INPUT_DIGEST');
    const local = book.local;
    demand(local && validEncoding(local.encoding) && typeof local.loose === 'boolean', 'INVALID_EXPECTED_STATISTICS');
    demand(TOTAL_FIELDS.every(key => integer(local[key])), 'INVALID_EXPECTED_STATISTICS');
    demand(Array.isArray(local.volume_details) && local.volume_details.every(v => v && integer(v.chapters) && integer(v.chars)), 'INVALID_EXPECTED_VOLUMES');
  }
}
function writeJson(output, name, value) {
  const temporary = path.join(output, `.${name}.${crypto.randomUUID()}.tmp`);
  try {
    fs.writeFileSync(temporary, JSON.stringify(value, null, 2) + '\n', { flag: 'wx' });
    // Replacing the directory entry also avoids following a pre-existing file link.
    fs.renameSync(temporary, path.join(output, name));
  } finally {
    fs.rmSync(temporary, { force: true });
  }
}
function safeCode(error) {
  return typeof error?.code === 'string' && /^[A-Z][A-Z0-9_]{0,63}$/.test(error.code) ? error.code : 'OPERATION_FAILED';
}
function extraCounts(stats) {
  const result = {};
  for (const key of ['headers', 'joins', 'titles', 'bodyChars', 'folded', 'sections']) {
    if (integer(stats[key])) result[key] = stats[key];
  }
  for (const [group, keys] of Object.entries({ notes: ['chapters', 'items', 'marks'], dup: ['chapters', 'lines', 'chars'], verse: ['chapters', 'lines'] })) {
    if (stats[group]) result[group] = Object.fromEntries(keys.filter(k => integer(stats[group][k])).map(k => [k, stats[group][k]]));
  }
  return result;
}

export function parseArguments(args, defaultOutput = DEFAULT_OUTPUT) {
  if (args.includes('--help')) return { help: true };
  const values = {};
  const names = { '--legacy-repo': 'legacyRepo', '--dataset': 'dataset', '--output': 'output' };
  for (let i = 0; i < args.length; i++) {
    const [flag, ...inline] = args[i].split('=');
    const key = Object.hasOwn(names, flag) ? names[flag] : undefined;
    demand(key && values[key] === undefined, 'INVALID_ARGUMENTS');
    const value = inline.length ? inline.join('=') : args[++i];
    demand(typeof value === 'string' && value.trim().length > 0 && !value.startsWith('--'), 'INVALID_ARGUMENTS');
    values[key] = value;
  }
  demand(values.legacyRepo && values.dataset, 'MISSING_REQUIRED_ARGUMENTS');
  values.output ??= defaultOutput;
  return values;
}

// A local reporting profile can project additional anonymous fields from the
// same parse. Input validation, legacy options and hash checks stay identical.
export function runBaseline(options, onProgress = () => {}, profile = undefined) {
  const startedAt = new Date().toISOString();
  const started = Date.now();
  const legacyRepo = actualDirectory(options.legacyRepo, 'INVALID_LEGACY_REPOSITORY');
  const dataset = actualDirectory(options.dataset, 'INVALID_DATASET');
  const output = path.resolve(options.output ?? profile?.defaultOutput ?? DEFAULT_OUTPUT);
  const outputReal = prospectiveRealPath(output);
  for (const root of [legacyRepo, dataset, path.resolve(options.legacyRepo), path.resolve(options.dataset)]) {
    demand(!inside(root, output) && !inside(root, outputReal), 'OUTPUT_OVERLAPS_INPUT');
  }
  const engine = inputFile(legacyRepo, path.join('源码', 'src', 'engine.js'));
  const manifestFile = inputFile(dataset, path.join('清单与对照', '选书清单.json'));
  const engineBytes = fs.readFileSync(engine);
  const manifestBytes = fs.readFileSync(manifestFile);
  let manifest;
  try { manifest = JSON.parse(manifestBytes.toString('utf8').replace(/^\uFEFF/, '')); }
  catch { throw new BaselineError('INVALID_MANIFEST_JSON'); }
  validateManifest(manifest);
  for (const book of manifest.books) demand(inside(dataset, path.resolve(dataset, book.local_file)), 'INPUT_OUTSIDE_DATASET');
  let E;
  try { E = require(engine); }
  catch { throw new BaselineError('ENGINE_LOAD_FAILED'); }
  demand(['decodeBuffer', 'stripInvisibles', 'detectSegments', 'parse', 'splitSpecial'].every(k => typeof E[k] === 'function'), 'INVALID_ENGINE_API');
  fs.mkdirSync(output, { recursive: true });
  demand(fs.statSync(output).isDirectory() && fs.realpathSync(output) === outputReal, 'INVALID_OUTPUT_PATH');
  const records = [];
  for (const book of manifest.books) {
    const tick = Date.now();
    const record = { id: book.id, ok: false };
    let step = 'read';
    try {
      const bytes = fs.readFileSync(inputFile(dataset, book.local_file));
      record.inputBytes = bytes.length;
      record.inputSha256 = hash(bytes);
      record.inputHashMatch = record.inputSha256 === book.sha256.toLowerCase();
      record.inputBytesMatch = bytes.length === book.bytes;
      step = 'decode';
      const decoded = E.decodeBuffer(new Uint8Array(bytes));
      demand(decoded && validEncoding(decoded.encoding) && typeof decoded.text === 'string', 'INVALID_ENGINE_OUTPUT');
      const text = E.stripInvisibles(decoded.text);
      demand(typeof text === 'string', 'INVALID_ENGINE_OUTPUT');
      const lines = text.split('\n');
      step = 'segments';
      const segments = E.detectSegments(lines, { minChapters: 3 });
      demand(Array.isArray(segments), 'INVALID_ENGINE_OUTPUT');
      const bounds = segments.length > 1 ? segments.map(s => ({ line: s.startLine, name: s.name })) : [{ line: 0, name: '' }];
      step = 'parse';
      const parsed = E.parse(lines, bounds, null, { keepLines: new Set(), dropLines: new Set(), joinLines: new Set() });
      demand(parsed && Array.isArray(parsed.vols) && parsed.stats, 'INVALID_ENGINE_OUTPUT');
      const lastChapter = parsed.vols.at(-1)?.chapters?.at(-1);
      const splitSpecial = E.splitSpecial(parsed.vols);
      demand(parsed.vols.every(v => v && Array.isArray(v.chapters) && integer(v.chars)), 'INVALID_ENGINE_OUTPUT');
      const actual = {
        encoding: decoded.encoding, total_lines: lines.length, total_chars: parsed.stats.bodyChars,
        loose: !!parsed.loose, volumes: parsed.vols.length,
        chapters: parsed.vols.reduce((sum, v) => sum + v.chapters.length, 0),
        ads: parsed.stats.ads, seps: parsed.stats.seps,
      };
      demand(TOTAL_FIELDS.every(key => integer(actual[key])), 'INVALID_ENGINE_OUTPUT');
      const expected = Object.fromEntries(FIELDS.map(k => [k, book.local[k]]));
      const volumeCounts = parsed.vols.map(v => ({ chapters: v.chapters.length, chars: v.chars }));
      const expectedVolumeCounts = book.local.volume_details.map(v => ({ chapters: v.chapters, chars: v.chars }));
      Object.assign(record, {
        ok: true, actual, expected,
        fieldDifferences: FIELDS.filter(k => actual[k] !== expected[k]).map(k => ({ field: k, expected: expected[k], actual: actual[k] })),
        volumeCounts, expectedVolumeCounts,
        volumeCountsMatch: JSON.stringify(volumeCounts) === JSON.stringify(expectedVolumeCounts),
        extraCounts: extraCounts(parsed.stats),
      }, profile?.capture({ lines, segments, bounds, parsed, lastChapter, splitSpecial }));
    } catch (error) { Object.assign(record, { step, errorCode: safeCode(error) }); }
    record.elapsedMs = Date.now() - tick;
    records.push(record);
    if (records.length % 10 === 0 || records.length === manifest.books.length) {
      const progress = { completed: records.length, total: manifest.books.length, failed: records.filter(r => !r.ok).length, statisticsDiffer: records.filter(r => r.ok && (r.fieldDifferences.length || !r.volumeCountsMatch)).length, elapsedMs: Date.now() - started };
      // The per-chapter profile can be much larger than the baseline. Only
      // serialize it once, after input verification.
      writeJson(output, 'progress.json', { startedAt, ...progress, records: profile ? undefined : records });
      onProgress(progress);
    }
  }
  // Reopen every input after all parsing to catch modifications during the run.
  for (let i = 0; i < records.length; i++) {
    const record = records[i];
    try {
      const bytes = fs.readFileSync(inputFile(dataset, manifest.books[i].local_file));
      record.postRunSha256 = hash(bytes);
      record.unchangedDuringRun = record.postRunSha256 === record.inputSha256;
      record.postRunHashMatch = record.postRunSha256 === manifest.books[i].sha256.toLowerCase();
    } catch (error) {
      record.unchangedDuringRun = false;
      record.postRunHashMatch = false;
      record.postRunErrorCode = safeCode(error);
    }
  }
  const successful = records.filter(r => r.ok);
  const differs = r => !r.ok || !r.inputHashMatch || !r.inputBytesMatch || !r.postRunHashMatch || !r.unchangedDuringRun || r.fieldDifferences.length > 0 || !r.volumeCountsMatch;
  const summary = {
    schemaVersion: 2, startedAt, finishedAt: new Date().toISOString(), elapsedMs: Date.now() - started,
    nodeVersion: process.version, engineSha256: hash(engineBytes), manifestSha256: hash(manifestBytes),
    inputReadOnly: true, outputContainsTextOrTitles: false,
    pipeline: 'decodeBuffer → stripInvisibles → LF split → detectSegments(minChapters=3) → parse(empty keep/drop/join sets, other defaults) → splitSpecial',
    comparableFields: FIELDS, total: records.length, succeeded: successful.length, failed: records.length - successful.length,
    hashMatched: records.filter(r => r.inputHashMatch).length, bytesMatched: records.filter(r => r.inputBytesMatch).length,
    postRunHashMatched: records.filter(r => r.postRunHashMatch).length, unchangedDuringRun: records.every(r => r.unchangedDuringRun),
    statisticsMatched: successful.filter(r => !r.fieldDifferences.length).length,
    perVolumeCountsMatched: successful.filter(r => r.volumeCountsMatch).length,
    totals: Object.fromEntries(TOTAL_FIELDS.map(k => [k, successful.reduce((sum, r) => sum + r.actual[k], 0)])),
    differences: records.filter(differs).map(r => ({ id: r.id, ok: r.ok, fieldDifferences: r.fieldDifferences, volumeCountsMatch: r.volumeCountsMatch, inputHashMatch: r.inputHashMatch, inputBytesMatch: r.inputBytesMatch, postRunHashMatch: r.postRunHashMatch, unchangedDuringRun: r.unchangedDuringRun, step: r.step, errorCode: r.errorCode })),
    notCompared: ['raw_webmark_lines (selection-script heuristic unavailable)', 'volume names and chapter titles (omitted)', 'official counts (edition and platform grouping differ)'],
  };
  if (profile) Object.assign(summary, profile.summarize(successful));
  writeJson(output, 'results.json', { summary, records });
  writeJson(output, 'summary.json', summary);
  return { summary, exitCode: records.some(differs) ? 1 : 0 };
}

export function runBaselineCli(profile = undefined) {
  try {
    const options = parseArguments(process.argv.slice(2), profile?.defaultOutput);
    if (options.help) process.stdout.write(profile?.help ?? HELP);
    else {
      const result = runBaseline(options, progress => console.log(JSON.stringify(progress)), profile);
      console.log(JSON.stringify(result.summary, null, 2));
      process.exitCode = result.exitCode;
    }
  } catch (error) {
    console.error(JSON.stringify({ ok: false, errorCode: safeCode(error) }));
    process.exitCode = 2;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) runBaselineCli();
