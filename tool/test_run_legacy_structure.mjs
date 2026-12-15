import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import { captureStructure, structureProfile } from './run_legacy_structure.mjs';

const tool = fileURLToPath(new URL('./run_legacy_structure.mjs', import.meta.url));
const digest = s => createHash('sha256').update(s).digest('hex');
const secret = '匿名测试内容不得写出';
const chapter = (line, num = 1) => ({ line, text: secret, num, paras: ['甲😀', '乙'] });
function sample() {
  return {
    lines: Array(10).fill(secret), segments: Object.assign([], { loose: true }),
    bounds: [{ line: 1 }, { line: 6 }],
    parsed: {
      loose: false, stats: {},
      vols: [
        { name: secret, chapters: [chapter(2), chapter(4, 2)] },
        { chapters: [chapter(6, 0), chapter(8)] },
      ],
    },
  };
}

test('projects ordered starts, UTF-8 hashes, UTF-16 counts and distinct loose flags', () => {
  const record = captureStructure(sample());
  assert.equal(record.totalLines, 10);
  assert.equal(record.segmentLoose, true);
  assert.equal(record.loose, false);
  assert.deepEqual(record.segmentStarts, [1, 6]);
  assert.deepEqual(record.volumes.map(v => v.startLine), [1, 6]);
  assert.deepEqual(record.volumes.map(v => v.nameSha256), [digest(secret), digest('')]);
  assert.deepEqual(record.volumes[0].chapters[1], {
    startLine: 4, number: 2, titleSha256: digest(secret),
    bodyChars: 4, bodySha256: digest('甲😀\n乙'), paragraphs: 2,
  });
  assert.equal(record.volumes[1].chapters[0].number, null);
  assert.ok(!JSON.stringify(record).includes(secret));
});

test('splitSpecial restores the replaced chapter and leaves synthetic coordinates unknown', () => {
  const data = sample();
  const chapters = data.parsed.vols.at(-1).chapters;
  data.splitSpecial = true;
  data.lastChapter = chapters.pop();
  chapters.push(chapter(undefined), chapter(undefined, 0));
  const record = captureStructure(data);
  assert.deepEqual(record.volumes.at(-1).chapters.map(c => c.startLine), [6, 8, null]);
  const stats = structureProfile.summarize([record]);
  assert.equal(stats.chaptersWithoutSourceLine, 1);
  assert.equal(stats.splitSpecialBooks, 1);
});

test('regrouped extras never borrow the last normal volume start', () => {
  const data = sample();
  data.parsed.stats.extra = { split: 2 };
  data.parsed.vols.push({ name: secret, chapters: [chapter(undefined, null)] });
  const record = captureStructure(data);
  assert.deepEqual(record.volumes.map(v => v.startLine), [1, 6, null]);
  const stats = structureProfile.summarize([record]);
  assert.equal(stats.regroupedBooks, 1);
  assert.equal(stats.volumesWithoutSourceLine, 1);
});

test('missing, unsafe or out-of-volume engine coordinates and invalid paragraphs fail closed', () => {
  for (const change of [
    d => { d.bounds[1].line = 1; },
    d => { d.parsed.vols[0].chapters[1].line = 2; },
    d => { d.parsed.vols[0].chapters[1].line = 6; },
    d => { d.parsed.vols[1].chapters[1].line = 10; },
    d => { d.parsed.vols[0].chapters[0].line = undefined; },
    d => { d.parsed.vols[0].chapters[0].num = secret; },
    d => { d.parsed.vols[0].chapters[0].paras = [null]; },
    d => { d.parsed.vols.push({ name: secret, chapters: [] }); },
  ]) {
    const data = sample();
    change(data);
    assert.throws(() => captureStructure(data), { code: 'INVALID_LEGACY_STRUCTURE' });
  }
});

function fixture(t) {
  const parent = fs.realpathSync(os.tmpdir());
  const root = fs.mkdtempSync(path.join(parent, 'jsg-legacy-structure-'));
  t.after(() => {
    assert.equal(path.dirname(root), parent);
    assert.ok(path.basename(root).startsWith('jsg-legacy-structure-'));
    fs.rmSync(root, { recursive: true, force: true });
  });
  const legacy = path.join(root, 'legacy');
  const dataset = path.join(root, 'books');
  const output = path.join(root, 'out');
  const engine = path.join(legacy, '源码', 'src', 'engine.js');
  const manifest = path.join(dataset, '清单与对照', '选书清单.json');
  const localFile = secret + '.txt';
  const input = path.join(dataset, localFile);
  const content = secret + '\r\n正文\r\n';
  fs.mkdirSync(path.dirname(engine), { recursive: true });
  fs.mkdirSync(path.dirname(manifest), { recursive: true });
  fs.writeFileSync(input, content);
  fs.writeFileSync(manifest, JSON.stringify({ books: [{
    id: '001', title: secret, local_file: localFile, bytes: Buffer.byteLength(content), sha256: digest(content),
    local: {
      encoding: 'UTF-8', total_lines: 3, total_chars: 2, loose: false,
      volumes: 1, chapters: 1, ads: 0, seps: 0, volume_details: [{ chapters: 1, chars: 2 }],
    },
  }] }));
  fs.writeFileSync(engine, `
    const assert = require('node:assert/strict');
    module.exports = {
      decodeBuffer(bytes) { return { text: Buffer.from(bytes).toString(), encoding: 'UTF-8' }; },
      stripInvisibles(text) { return text; },
      detectSegments(lines, options) {
        assert.deepEqual(options, { minChapters: 3 });
        assert.equal(lines.length, 3);
        return [{ startLine: 1, name: lines[0] }];
      },
      parse(lines, bounds, progress, options) {
        assert.deepEqual(bounds, [{ line: 0, name: '' }]);
        assert.deepEqual(options, { keepLines: new Set(), dropLines: new Set(), joinLines: new Set() });
        const c = { line: 0, num: 1, text: lines[0].trim(), paras: [lines[1].trim()] };
        return { stats: { ads: 0, seps: 0, bodyChars: 2 }, vols: [{ chars: 2, chapters: [c] }] };
      },
      splitSpecial(vols) { vols[0].chapters[0].num = 2; return false; },
    };
  `);
  function run(dir = output) {
    const result = spawnSync(process.execPath, [tool, '--legacy-repo', legacy, '--dataset', dataset, '--output', dir], { encoding: 'utf8' });
    assert.ifError(result.error);
    assert.ok(!result.stdout.includes(secret) && !result.stderr.includes(secret));
    return result;
  }
  return { run, input, output, legacy, dataset, engine, content };
}

test('separate report directory and CLI help do not modify the aggregate baseline', () => {
  const help = spawnSync(process.execPath, [tool, '--help'], { encoding: 'utf8' });
  assert.equal(help.status, 0);
  assert.match(help.stdout, /legacy-structure/);
  assert.ok(structureProfile.defaultOutput.endsWith(path.join('target', 'local-baseline', 'legacy-structure')));
});

test('CLI emits only anonymous data after default parsing and splitSpecial', t => {
  const f = fixture(t);
  assert.equal(f.run().status, 0);
  const reports = ['summary.json', 'results.json', 'progress.json'].map(name => fs.readFileSync(path.join(f.output, name), 'utf8'));
  for (const report of reports) {
    for (const hidden of [secret, '正文', f.dataset, f.legacy]) assert.ok(!report.includes(hidden));
  }
  const { records: [record], summary } = JSON.parse(reports[1]);
  assert.deepEqual(JSON.parse(reports[0]), summary);
  assert.equal(summary.stage, 'legacy_structure');
  assert.equal(summary.chaptersWithoutSourceLine, 0);
  assert.equal(summary.unchangedDuringRun, true);
  assert.deepEqual(record.segmentStarts, [0]);
  assert.equal(record.volumes[0].chapters[0].number, 2);
  assert.equal(record.volumes[0].chapters[0].titleSha256, digest(secret));
  assert.equal(record.postRunSha256, digest(f.content));
});

test('CLI validates the manifest hashes and refuses output in either input', t => {
  const f = fixture(t);
  for (const dir of [f.dataset, f.legacy]) {
    assert.equal(f.run(dir).status, 2);
    assert.ok(!fs.existsSync(path.join(dir, 'results.json')));
  }
  fs.appendFileSync(f.input, secret);
  assert.equal(f.run().status, 1);
  const summary = JSON.parse(fs.readFileSync(path.join(f.output, 'summary.json'), 'utf8'));
  assert.equal(summary.hashMatched, 0);
});

test('CLI marks an invalid engine structure failed without leaking it', t => {
  const f = fixture(t);
  fs.writeFileSync(f.engine, fs.readFileSync(f.engine, 'utf8').replace('const c = { line: 0', 'const c = { line: 99'));
  assert.equal(f.run().status, 1);
  const { records: [record], summary } = JSON.parse(fs.readFileSync(path.join(f.output, 'results.json'), 'utf8'));
  assert.equal(summary.failed, 1);
  assert.equal(record.ok, false);
  assert.equal(record.errorCode, 'INVALID_LEGACY_STRUCTURE');
  assert.ok(!record.volumes);
});
