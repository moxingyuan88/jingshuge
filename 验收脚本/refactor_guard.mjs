/* ============================================================================
 * refactor_guard.mjs —— 重构安全网（T16 ·）
 *
 *   先存基线：node 验收脚本/refactor_guard.mjs --save
 *   改完再比：node 验收脚本/refactor_guard.mjs
 *
 * 做什么：拿一组固定的书跑真转换，把成品 EPUB **拆成条目逐个取哈希**，
 *        再对比「报告里的数字」（卷/章/字数/问题项/验收结论）。
 *
 * 为什么不是直接比文件哈希：EPUB 里有两个每次都会变的字段 ——
 *   · OPF 的 `urn:uuid:…`（随机生成）
 *   · `dcterms:modified`（生成时间）
 * 所以比对前把这两处抹平，其余**一个字节都不许差**。这就是 T16 的硬指标。
 *
 * 基线存在 `验收脚本/refactor-baseline.json`。测试全程隔离：
 * JINGSHUGE_HOME 指临时目录、成品写临时目录，不碰用户的书库与历史。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import zlib from 'node:zlib';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const CLI = path.join(ROOT, '源码', 'tools', 'cli.mjs');
const BASE = path.join(HERE, 'refactor-baseline.json');

const U8 = needDir(CORPUS_BOOKS_DIR, '放着一批 txt 的目录（成品哈希基线用）');
const CASES = [
  // 普通 TXT：UTF-8 BOM、单卷、395 章
  { id: 'txt-basic', book: `${U8}/我的仙妻是反派（完结）(1).txt`, args: [] },
  // 广告与分隔线多的一本
  { id: 'txt-ads', book: `${U8}/道诡异仙.txt`, args: [] },
  // 诗词命中过的书（T4 的 verse-block 会进 CSS）
  { id: 'txt-verse', book: `${U8}/蜀山镇世地仙.txt`, args: [] },
  // 内置字体嵌入（OPF manifest + @font-face + 字体字节）
  { id: 'txt-font', book: `${U8}/深海余烬.txt`, args: ['--font-preset', 'kai'] },
  // 元数据全带（OPF 里的六项 + 顺序）
  {
    id: 'txt-meta',
    book: `${U8}/我的仙妻是反派（完结）(1).txt`,
    args: ['--author', '某作者', '--publisher', '某出版社', '--isbn', '978-7-0000-0000-0',
      '--subject', '玄幻,小说', '--language', 'zh-CN', '--description', '一句话简介，用来比 OPF。'],
  },
  // EPUB 输入：按原书目录还原 + 封面继承 + 图片搬运
  { id: 'epub-in', book: path.join(ROOT, '参考资料', '参考成品-重塑千禧年代_封面重编号版.epub'), args: [] },
];

const ONLY = (() => {
  const i = process.argv.indexOf('--case');
  return i > 0 ? process.argv[i + 1] : '';
})();

/** 极简 zip 读取：中央目录 → 本地头 → inflateRaw。成品都是普通 zip，不用管 zip64。 */
function zipEntries(buf) {
  let eocd = -1;
  const stop = Math.max(0, buf.length - 22 - 65535);
  for (let i = buf.length - 22; i >= stop; i--) {
    if (buf.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
  }
  if (eocd < 0) throw new Error('不是 zip（找不到 EOCD）');
  const count = buf.readUInt16LE(eocd + 10);
  let off = buf.readUInt32LE(eocd + 16);
  const out = new Map();
  for (let i = 0; i < count; i++) {
    if (buf.readUInt32LE(off) !== 0x02014b50) throw new Error('中央目录损坏');
    const method = buf.readUInt16LE(off + 10);
    const csize = buf.readUInt32LE(off + 20);
    const nameLen = buf.readUInt16LE(off + 28);
    const extraLen = buf.readUInt16LE(off + 30);
    const commentLen = buf.readUInt16LE(off + 32);
    const lho = buf.readUInt32LE(off + 42);
    const name = buf.toString('utf8', off + 46, off + 46 + nameLen);
    const lnameLen = buf.readUInt16LE(lho + 26);
    const lextraLen = buf.readUInt16LE(lho + 28);
    const start = lho + 30 + lnameLen + lextraLen;
    const raw = buf.subarray(start, start + csize);
    out.set(name, method === 0 ? raw : zlib.inflateRawSync(raw));
    off += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}

/** 抹平必然变化的字段，其余原样：
 *  OPF 的 urn:uuid / dcterms:modified，NCX 的 dtb:uid（都来自同一个随机 uuid） */
function normText(text) {
  return text
    .replace(/urn:uuid:[0-9a-fA-F-]{36}/g, 'urn:uuid:00000000-0000-0000-0000-000000000000')
    .replace(/(<meta property="dcterms:modified">)[^<]*(<\/meta>)/g, '$1 2000-01-01T00:00:00Z$2');
}

function sha(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

/** 成品 → {entries:{名字:哈希}, report:{…}} */
function fingerprint(file) {
  const buf = fs.readFileSync(file);
  const entries = {};
  for (const [name, data] of zipEntries(buf)) {
    const body = /\.(opf|ncx)$/i.test(name) ? Buffer.from(normText(data.toString('utf8')), 'utf8') : data;
    entries[name] = sha(body);
  }
  return entries;
}

/** 报告里的数字：去掉路径与耗时，其余全留（章数/字数/问题项/验收统计） */
function normReport(j) {
  if (!j || typeof j !== 'object') return j;
  const drop = new Set(['输出', '明细', '耗时ms', '源大小MB']);
  const walk = (v) => {
    if (Array.isArray(v)) return v.map(walk);
    if (!v || typeof v !== 'object') return v;
    const o = {};
    for (const k of Object.keys(v)) {
      if (drop.has(k)) continue;
      o[k] = walk(v[k]);
    }
    return o;
  };
  return walk(j);
}

const tmpHome = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-guard-home-'));
const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-guard-out-'));
const env = Object.assign({}, process.env, { JINGSHUGE_HOME: tmpHome });

function runCase(c) {
  const outDir = path.join(tmpOut, c.id);
  fs.mkdirSync(outDir, { recursive: true });
  const t0 = Date.now();
  const r = spawnSync(process.execPath,
    [CLI, c.book, '--fmt', 'epub', '--out', outDir, '--no-history', '--json', '--quiet', ...c.args],
    { env, encoding: 'utf8', maxBuffer: 128 << 20 });
  const out = (r.stdout || '').trim();
  let j = null;
  try { j = JSON.parse(out); } catch (e) { /* 下面统一报错 */ }
  if (r.status !== 0 || !j || !j.ok) {
    return { ok: false, err: (j && j.错误) || out.slice(0, 400) || (r.stderr || '').slice(0, 400) };
  }
  const file = j.输出;
  if (!file || !fs.existsSync(file)) return { ok: false, err: '成品没落盘：' + file };
  return {
    ok: true,
    ms: Date.now() - t0,
    report: normReport(j),
    entries: fingerprint(file),
    size: fs.statSync(file).size,
  };
}

function diffEntries(a, b) {
  const names = new Set([...Object.keys(a), ...Object.keys(b)]);
  const add = [], del = [], chg = [];
  for (const n of names) {
    if (!(n in a)) add.push(n);
    else if (!(n in b)) del.push(n);
    else if (a[n] !== b[n]) chg.push(n);
  }
  return { add, del, chg };
}

const save = process.argv.includes('--save');
const results = {};
for (const c of CASES) {
  if (ONLY && c.id !== ONLY) continue;
  process.stdout.write(`… ${c.id.padEnd(10)} `);
  const r = runCase(c);
  results[c.id] = r;
  if (!r.ok) console.log('✗ ' + r.err);
  else console.log(`✓ ${Object.keys(r.entries).length} 个条目　${r.size} 字节　${r.ms} ms`);
}

if (save) {
  const payload = { createdAt: new Date().toISOString(), cases: results };
  fs.writeFileSync(BASE, JSON.stringify(payload, null, 1) + '\n', 'utf8');
  console.log(`\n已存基线：${path.relative(ROOT, BASE)}（${Object.keys(results).length} 本）`);
  process.exit(0);
}

if (!fs.existsSync(BASE)) {
  console.log('\n✗ 没有基线，先跑一次 --save');
  process.exit(2);
}
const base = JSON.parse(fs.readFileSync(BASE, 'utf8')).cases;
let bad = 0, total = 0;
for (const id of Object.keys(results)) {
  total++;
  const a = base[id], b = results[id];
  if (!a) { console.log(`\n? ${id}：基线里没有这一本（新增用例？）`); continue; }
  if (!b.ok) { console.log(`\n✗ ${id}：转换失败　${b.err}`); bad++; continue; }
  const d = diffEntries(a.entries, b.entries);
  const repSame = JSON.stringify(a.report) === JSON.stringify(b.report);
  const sizeSame = a.size === b.size;   // 仅供参考：uuid 随机，压缩后体积会差几个字节
  if (!d.add.length && !d.del.length && !d.chg.length && repSame) {
    console.log(`✓ ${id}　逐字一致（${Object.keys(b.entries).length} 条，${b.size} 字节）`);
    continue;
  }
  bad++;
  console.log(`\n✗ ${id}　不一致`);
  if (!sizeSame) console.log(`   体积：${a.size} → ${b.size}（差 ${b.size - a.size}，仅供参考）`);
  if (d.add.length) console.log('   新增条目：' + d.add.slice(0, 10).join(', ') + (d.add.length > 10 ? ` …共 ${d.add.length}` : ''));
  if (d.del.length) console.log('   少了条目：' + d.del.slice(0, 10).join(', ') + (d.del.length > 10 ? ` …共 ${d.del.length}` : ''));
  if (d.chg.length) console.log('   内容变了：' + d.chg.slice(0, 10).join(', ') + (d.chg.length > 10 ? ` …共 ${d.chg.length}` : ''));
  if (!repSame) {
    const ka = JSON.stringify(a.report, null, 1).split('\n');
    const kb = JSON.stringify(b.report, null, 1).split('\n');
    for (let i = 0; i < Math.max(ka.length, kb.length); i++) {
      if (ka[i] !== kb[i]) { console.log(`   报告第一处不同（第 ${i + 1} 行）：\n     - ${ka[i]}\n     + ${kb[i]}`); break; }
    }
  }
}

console.log(`\n${bad ? '✗' : '✓'} 逐字比对 ${total - bad} / ${total} 一致`);
process.exit(bad ? 1 : 0);
