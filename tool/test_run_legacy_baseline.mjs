import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { parseArguments } from './run_legacy_baseline.mjs';

const TOOL = fileURLToPath(new URL('./run_legacy_baseline.mjs', import.meta.url));
const PRIVATE = 'SYNTHETIC_PRIVATE_VALUE_DO_NOT_REPORT';
const CONTENT = `Synthetic heading ${PRIVATE}\nSynthetic body ${PRIVATE}\n`;
const digest = value => crypto.createHash('sha256').update(value).digest('hex');
const ENGINE = `
const assert = require('node:assert/strict');
const privateValue = ${JSON.stringify(PRIVATE)};
module.exports = {
  decodeBuffer(bytes) { return { encoding: 'UTF-8', text: Buffer.from(bytes).toString('utf8') }; },
  stripInvisibles(text) { return text; },
  detectSegments(lines, options) {
    assert.equal(options.minChapters, 3);
    return [{ startLine: 0, name: privateValue }];
  },
  parse(lines, bounds, progress, options) {
    assert.deepEqual(bounds, [{ line: 0, name: '' }]);
    for (const key of ['keepLines', 'dropLines', 'joinLines']) {
      assert.ok(options[key] instanceof Set);
      assert.equal(options[key].size, 0);
    }
    /*HOOK*/
    return {
      loose: false,
      vols: [{ name: privateValue, chars: 3, chapters: [{ text: privateValue, raw: privateValue, paras: [privateValue] }] }],
      stats: { bodyChars: 3, ads: 0, seps: 0, titles: 1, typo: [privateValue], notes: { chapters: 0, items: 0, marks: 0 }, dup: { chapters: 0, lines: 0, chars: 0 }, verse: { chapters: 0, lines: 0 } },
    };
  },
  splitSpecial(volumes) { assert.equal(volumes.length, 1); },
};
`;

function fixture(t, count = 1) {
  const tempParent = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(tempParent, 'jsg-legacy-baseline-test-'));
  t.after(() => {
    const absolute = path.resolve(root);
    assert.equal(path.dirname(absolute), tempParent);
    assert.ok(path.basename(absolute).startsWith('jsg-legacy-baseline-test-'));
    fs.rmSync(absolute, { recursive: true, force: true });
  });
  const legacyRepo = path.join(root, 'old');
  const dataset = path.join(root, 'dataset');
  const output = path.join(root, 'statistics');
  const engine = path.join(legacyRepo, '源码', 'src', 'engine.js');
  const manifestFile = path.join(dataset, '清单与对照', '选书清单.json');
  fs.mkdirSync(path.dirname(engine), { recursive: true });
  fs.mkdirSync(path.dirname(manifestFile), { recursive: true });
  fs.writeFileSync(engine, ENGINE);
  const books = [];
  for (let i = 1; i <= count; i++) {
    const id = String(i).padStart(3, '0');
    const local_file = `${id}_synthetic.txt`;
    fs.writeFileSync(path.join(dataset, local_file), CONTENT);
    books.push({
      id, title: PRIVATE, author: PRIVATE, category: PRIVATE, local_file,
      bytes: Buffer.byteLength(CONTENT), sha256: digest(CONTENT),
      local: {
        encoding: 'UTF-8', total_lines: 3, total_chars: 3, loose: false,
        volumes: 1, chapters: 1, ads: 0, seps: 0,
        volume_details: [{ name: PRIVATE, chapters: 1, chars: 3, first_title: PRIVATE }],
      },
    });
  }
  const manifest = { total: count, books };
  const saveManifest = () => fs.writeFileSync(manifestFile, JSON.stringify(manifest));
  saveManifest();
  return { root, legacyRepo, dataset, output, engine, manifestFile, manifest, saveManifest };
}
function run(f, extra = []) {
  const result = spawnSync(process.execPath, [TOOL, '--legacy-repo', f.legacyRepo, '--dataset', f.dataset, '--output', f.output, ...extra], { encoding: 'utf8' });
  assert.ifError(result.error);
  assert.equal(result.signal, null);
  assert.ok(!result.stdout.includes(PRIVATE));
  assert.ok(!result.stderr.includes(PRIVATE));
  return result;
}
function results(f) { return JSON.parse(fs.readFileSync(path.join(f.output, 'results.json'), 'utf8')); }
function setupError(result, code) {
  assert.equal(result.status, 2);
  assert.equal(JSON.parse(result.stderr.trim()).errorCode, code);
}

test('help and argument validation have no input or output side effects', () => {
  const help = spawnSync(process.execPath, [TOOL, '--help'], { encoding: 'utf8' });
  assert.equal(help.status, 0);
  assert.match(help.stdout, /--legacy-repo/);
  assert.match(help.stdout, /--dataset/);
  assert.match(help.stdout, /--output/);
  assert.equal(help.stderr, '');
  assert.throws(() => parseArguments([]), /MISSING_REQUIRED_ARGUMENTS/);
  assert.throws(() => parseArguments(['--unknown', 'value']), /INVALID_ARGUMENTS/);
  assert.throws(() => parseArguments(['toString', 'value']), /INVALID_ARGUMENTS/);
  assert.throws(() => parseArguments(['--dataset']), /INVALID_ARGUMENTS/);
  assert.throws(() => parseArguments(['--legacy-repo', 'old', '--dataset', 'data', '--dataset', 'again']), /INVALID_ARGUMENTS/);
  const parsed = parseArguments(['--legacy-repo=old', '--dataset=data']);
  assert.equal(parsed.legacyRepo, 'old');
  assert.equal(parsed.dataset, 'data');
  assert.ok(parsed.output.endsWith(path.join('target', 'local-baseline', 'legacy-rerun')));
});

test('100 synthetic inputs match all statistics and pre/post-run hashes', t => {
  const f = fixture(t, 100);
  const beforeEngine = digest(fs.readFileSync(f.engine));
  const beforeManifest = digest(fs.readFileSync(f.manifestFile));
  assert.equal(run(f).status, 0);
  const { summary, records } = results(f);
  assert.equal(summary.total, 100);
  assert.equal(summary.succeeded, 100);
  assert.equal(summary.failed, 0);
  for (const key of ['hashMatched', 'bytesMatched', 'postRunHashMatched', 'statisticsMatched', 'perVolumeCountsMatched']) assert.equal(summary[key], 100);
  assert.equal(summary.unchangedDuringRun, true);
  assert.deepEqual(summary.totals, { total_lines: 300, total_chars: 300, volumes: 100, chapters: 100, ads: 0, seps: 0 });
  assert.equal(summary.engineSha256, beforeEngine);
  assert.equal(summary.manifestSha256, beforeManifest);
  assert.equal(digest(fs.readFileSync(f.engine)), beforeEngine);
  assert.equal(digest(fs.readFileSync(f.manifestFile)), beforeManifest);
  assert.equal(records.length, 100);
  assert.deepEqual(summary.differences, []);
  for (const name of ['summary.json', 'results.json', 'progress.json']) assert.ok(!fs.readFileSync(path.join(f.output, name), 'utf8').includes(PRIVATE));
  for (const book of f.manifest.books) assert.equal(digest(fs.readFileSync(path.join(f.dataset, book.local_file))), book.sha256);
});

test('own output can be replaced on repeated runs', t => {
  const f = fixture(t);
  assert.equal(run(f).status, 0);
  fs.writeFileSync(path.join(f.output, 'unrelated.txt'), 'leave this file alone');
  fs.writeFileSync(path.join(f.output, 'summary.json'), 'previous summary');
  assert.equal(run(f).status, 0);
  assert.equal(results(f).summary.statisticsMatched, 1);
  assert.equal(fs.readFileSync(path.join(f.output, 'unrelated.txt'), 'utf8'), 'leave this file alone');
  assert.equal(fs.readdirSync(f.output).filter(name => name.endsWith('.tmp')).length, 0);
});

test('legacy BOM and spaced encoding labels are accepted', t => {
  const f = fixture(t);
  for (const encoding of ['UTF-8 (BOM)', 'UTF-16 LE', 'GB18030']) {
    f.manifest.books[0].local.encoding = encoding;
    f.saveManifest();
    fs.writeFileSync(f.engine, ENGINE.replace("encoding: 'UTF-8'", `encoding: ${JSON.stringify(encoding)}`));
    assert.equal(run(f).status, 0);
    assert.equal(results(f).records[0].actual.encoding, encoding);
  }
});

test('statistics and per-volume differences produce exit code 1', t => {
  const f = fixture(t);
  f.manifest.books[0].local.chapters = 2;
  f.manifest.books[0].local.volume_details[0].chapters = 2;
  f.saveManifest();
  assert.equal(run(f).status, 1);
  const { summary, records } = results(f);
  assert.equal(summary.succeeded, 1);
  assert.equal(summary.statisticsMatched, 0);
  assert.equal(summary.perVolumeCountsMatched, 0);
  assert.deepEqual(records[0].fieldDifferences, [{ field: 'chapters', expected: 2, actual: 1 }]);
});

test('input hash and byte differences are retained', t => {
  const f = fixture(t);
  f.manifest.books[0].sha256 = '0'.repeat(64);
  f.manifest.books[0].bytes++;
  f.saveManifest();
  assert.equal(run(f).status, 1);
  const { summary } = results(f);
  assert.equal(summary.hashMatched, 0);
  assert.equal(summary.bytesMatched, 0);
  assert.equal(summary.postRunHashMatched, 0);
  assert.equal(summary.unchangedDuringRun, true);
});

test('final hash check detects an input changed by a synthetic engine', t => {
  const f = fixture(t);
  const input = path.join(f.dataset, f.manifest.books[0].local_file);
  fs.writeFileSync(f.engine, ENGINE.replace('/*HOOK*/', `require('node:fs').appendFileSync(${JSON.stringify(input)}, '\\nsynthetic mutation');`));
  assert.equal(run(f).status, 1);
  const { summary } = results(f);
  assert.equal(summary.hashMatched, 1);
  assert.equal(summary.postRunHashMatched, 0);
  assert.equal(summary.unchangedDuringRun, false);
});

test('missing book is reported without stopping independent books', t => {
  const f = fixture(t, 2);
  fs.unlinkSync(path.join(f.dataset, f.manifest.books[0].local_file));
  assert.equal(run(f).status, 1);
  const { summary, records } = results(f);
  assert.equal(summary.succeeded, 1);
  assert.equal(summary.failed, 1);
  assert.equal(records[0].step, 'read');
  assert.equal(records[0].errorCode, 'ENOENT');
  assert.equal(records[1].ok, true);
});

test('runtime engine errors omit exception messages and book content', t => {
  const f = fixture(t);
  fs.writeFileSync(f.engine, ENGINE.replace('/*HOOK*/', `throw new Error(privateValue);`));
  assert.equal(run(f).status, 1);
  assert.equal(results(f).records[0].errorCode, 'OPERATION_FAILED');
  assert.equal(results(f).records[0].step, 'parse');
});

test('invalid engine API fails before creating the output directory', t => {
  const f = fixture(t);
  fs.writeFileSync(f.engine, 'module.exports = {};');
  setupError(run(f), 'INVALID_ENGINE_API');
  assert.equal(fs.existsSync(f.output), false);
});

test('invalid engine statistics become a per-book failure', t => {
  const f = fixture(t);
  fs.writeFileSync(f.engine, ENGINE.replace('bodyChars: 3', 'bodyChars: -1'));
  assert.equal(run(f).status, 1);
  assert.equal(results(f).records[0].errorCode, 'INVALID_ENGINE_OUTPUT');
});

test('malformed JSON does not echo its contents', t => {
  const f = fixture(t);
  fs.writeFileSync(f.manifestFile, PRIVATE);
  setupError(run(f), 'INVALID_MANIFEST_JSON');
  assert.equal(fs.existsSync(f.output), false);
});

test('invalid expected statistics are rejected before output', t => {
  const f = fixture(t);
  f.manifest.books[0].local.ads = PRIVATE;
  f.saveManifest();
  setupError(run(f), 'INVALID_EXPECTED_STATISTICS');
  assert.equal(fs.existsSync(f.output), false);
});

test('duplicate IDs are rejected before output', t => {
  const f = fixture(t, 2);
  f.manifest.books[1].id = f.manifest.books[0].id;
  f.saveManifest();
  setupError(run(f), 'DUPLICATE_BOOK_ID');
  assert.equal(fs.existsSync(f.output), false);
});

test('traversing input paths are rejected before output', t => {
  const f = fixture(t);
  f.manifest.books[0].local_file = '../outside.txt';
  f.saveManifest();
  setupError(run(f), 'INPUT_OUTSIDE_DATASET');
  assert.equal(fs.existsSync(f.output), false);
});

test('absolute input paths are rejected before output', t => {
  const f = fixture(t);
  f.manifest.books[0].local_file = path.join(f.dataset, f.manifest.books[0].local_file);
  f.saveManifest();
  setupError(run(f), 'INVALID_INPUT_PATH');
  assert.equal(fs.existsSync(f.output), false);
});

test('output cannot be the dataset or a descendant of either input root', t => {
  const f = fixture(t);
  for (const output of [f.dataset, f.legacyRepo, path.join(f.dataset, 'new-statistics'), path.join(f.legacyRepo, 'new-statistics')]) {
    setupError(run({ ...f, output }), 'OUTPUT_OVERLAPS_INPUT');
    assert.equal(fs.existsSync(path.join(output, 'summary.json')), false);
  }
});

test('output directory links into an input root are rejected', t => {
  const f = fixture(t);
  const alias = path.join(f.root, 'dataset-alias');
  fs.symlinkSync(f.dataset, alias, process.platform === 'win32' ? 'junction' : 'dir');
  setupError(run({ ...f, output: path.join(alias, 'new-statistics') }), 'OUTPUT_OVERLAPS_INPUT');
  assert.equal(fs.existsSync(path.join(f.dataset, 'new-statistics')), false);
});

test('linked input outside the dataset is reported without reading it', t => {
  const f = fixture(t);
  const outside = path.join(f.root, 'outside');
  fs.mkdirSync(outside);
  fs.writeFileSync(path.join(outside, 'input.txt'), CONTENT);
  const alias = path.join(f.dataset, 'outside-alias');
  fs.symlinkSync(outside, alias, process.platform === 'win32' ? 'junction' : 'dir');
  f.manifest.books[0].local_file = path.join('outside-alias', 'input.txt');
  f.saveManifest();
  assert.equal(run(f).status, 1);
  assert.equal(results(f).records[0].errorCode, 'INPUT_OUTSIDE_DATASET');
  assert.equal(fs.readFileSync(path.join(outside, 'input.txt'), 'utf8'), CONTENT);
});

test('replacing a pre-existing output hard link leaves its input unchanged', t => {
  const f = fixture(t);
  fs.mkdirSync(f.output);
  const input = path.join(f.dataset, f.manifest.books[0].local_file);
  fs.linkSync(input, path.join(f.output, 'summary.json'));
  assert.equal(run(f).status, 0);
  assert.equal(fs.readFileSync(input, 'utf8'), CONTENT);
  assert.equal(JSON.parse(fs.readFileSync(path.join(f.output, 'summary.json'), 'utf8')).total, 1);
});
