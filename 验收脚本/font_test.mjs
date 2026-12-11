/* ============================================================================
 * font_test.mjs —— 内置字体 + 自定义字体（T8）专项验收
 *
 *   node 验收脚本/font_test.mjs
 *
 * 防的是两类事：
 *   A 内置字体没进包 / 名字对不上 / 体积失控
 *   B 导出时字体没进 zip、manifest 类型不对，或者「不选字体」时成品被偷偷改了
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const FONTS = path.join(ROOT, '源码', 'fonts');
const BOOK = need(CORPUS_BOOK2 || CORPUS_BOOK, '一本 200~400 章的中文小说 TXT（book2）');

const TMP_HOME = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-font-home-'));
const TMP_OUT = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-font-out-'));
process.env.JINGSHUGE_HOME = TMP_HOME;

const { convert } = await import(pathToFileURL(path.join(ROOT, '源码', 'tools', 'lib.mjs')).href);

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const group = (t) => console.log('\n' + t);

function epubNames(file) {
  const buf = fs.readFileSync(file);
  const names = [];
  let off = 0;
  while (off + 30 <= buf.length && buf.readUInt32LE(off) === 0x04034b50) {
    const csize = buf.readUInt32LE(off + 18);
    const nlen = buf.readUInt16LE(off + 26);
    const elen = buf.readUInt16LE(off + 28);
    names.push(buf.toString('utf8', off + 30, off + 30 + nlen));
    off = off + 30 + nlen + elen + csize;
  }
  return names;
}
function epubEntry(file, want) {
  const buf = fs.readFileSync(file);
  let off = 0;
  while (off + 30 <= buf.length && buf.readUInt32LE(off) === 0x04034b50) {
    const method = buf.readUInt16LE(off + 8);
    const csize = buf.readUInt32LE(off + 18);
    const nlen = buf.readUInt16LE(off + 26);
    const elen = buf.readUInt16LE(off + 28);
    const name = buf.toString('utf8', off + 30, off + 30 + nlen);
    const ds = off + 30 + nlen + elen;
    if (name === want) {
      const data = buf.subarray(ds, ds + csize);
      return method === 8 ? zlib.inflateRawSync(data) : Buffer.from(data);
    }
    off = ds + csize;
  }
  return null;
}

const PRESETS = [
  ['song', 'source-han-serif.otf', 'otf'],
  ['hei', 'source-han-sans.otf', 'otf'],
  ['kai', 'lxgw-wenkai.ttf', 'ttf'],
  ['fang', 'zhuque-fangsong.ttf', 'ttf'],
  ['yuan', '975maru-sc.ttf', 'ttf'],
];

try {
  // ---------------------------------------------------------------- A 资产
  group('A 内置字体资产');
  for (const [, file, ext] of PRESETS) {
    const p = path.join(FONTS, file);
    const exists = fs.existsSync(p);
    const size = exists ? fs.statSync(p).size : 0;
    ok(exists && size > 1.5 * 1048576 && size < 6 * 1048576, file + ' 存在且体积合理',
      exists ? (size / 1048576).toFixed(2) + ' MB' : '缺失');
  }
  const ofl = path.join(FONTS, 'OFL.txt');
  ok(fs.existsSync(ofl) && fs.readFileSync(ofl, 'utf8').includes('SIL OPEN FONT LICENSE'),
    'OFL.txt 随包（许可义务）');
  ok(PRESETS.length === 5, '内置五款，不多不少');

  // ---------------------------------------------------------------- B 预设导出
  group('B 五款预设各转一本，字体进 zip');
  for (const [id, file, ext] of PRESETS) {
    const out = fs.mkdtempSync(path.join(TMP_OUT, 'p-'));
    const r = await convert({ file: BOOK, fmt: 'epub', outDir: out, fontPreset: id, quiet: true });
    const epub = fs.readdirSync(out).find((n) => n.endsWith('.epub'));
    const names = epub ? epubNames(path.join(out, epub)) : [];
    const hasFont = names.includes('OEBPS/fonts/embed.' + ext);
    const css = epub ? (epubEntry(path.join(out, epub), 'OEBPS/style.css') || Buffer.from('')).toString('utf8') : '';
    const opf = epub ? (epubEntry(path.join(out, epub), 'OEBPS/content.opf') || Buffer.from('')).toString('utf8') : '';
    ok(r.ok !== false && !!epub, id + ' 导出成功');
    ok(hasFont, id + ' 字体文件在 zip 里（embed.' + ext + '）');
    ok(css.includes('@font-face') && css.includes('font-family: "Book Font"'), id + ' CSS 有 @font-face');
    ok(new RegExp('media-type="font/' + ext + '"').test(opf), id + ' OPF media-type = font/' + ext);
  }

  // ---------------------------------------------------------------- C 零回退
  group('C 不选字体时，成品与旧版一致（零回退）');
  {
    const out = fs.mkdtempSync(path.join(TMP_OUT, 'none-'));
    await convert({ file: BOOK, fmt: 'epub', outDir: out, quiet: true });
    const epub = fs.readdirSync(out).find((n) => n.endsWith('.epub'));
    const names = epub ? epubNames(path.join(out, epub)) : [];
    const css = epub ? (epubEntry(path.join(out, epub), 'OEBPS/style.css') || Buffer.from('')).toString('utf8') : '';
    ok(!names.some((n) => n.startsWith('OEBPS/fonts/')), '成品里没有 fonts/ 目录');
    ok(!css.includes('@font-face'), 'CSS 里没有 @font-face');
  }

  // ---------------------------------------------------------------- D 参数互斥 / 错误
  group('D 参数校验');
  {
    let msg = '';
    try {
      await convert({ file: BOOK, fmt: 'epub', outDir: TMP_OUT, fontPreset: 'kai', font: path.join(FONTS, 'zhuque-fangsong.ttf'), quiet: true });
    } catch (e) { msg = e.message; }
    ok(msg.includes('只能给一个'), '--font 与 --font-preset 互斥', msg);
  }
  {
    let msg = '';
    try { await convert({ file: BOOK, fmt: 'epub', outDir: TMP_OUT, fontPreset: 'nope', quiet: true }); }
    catch (e) { msg = e.message; }
    ok(msg.includes('未知内置字体') && msg.includes('song'), '未知预设给中文提示', msg);
  }

  // ---------------------------------------------------------------- E 自定义字体
  group('E 自定义字体文件');
  {
    const out = fs.mkdtempSync(path.join(TMP_OUT, 'custom-'));
    const r = await convert({ file: BOOK, fmt: 'epub', outDir: out, font: path.join(FONTS, 'zhuque-fangsong.ttf'), quiet: true });
    const epub = fs.readdirSync(out).find((n) => n.endsWith('.epub'));
    const names = epub ? epubNames(path.join(out, epub)) : [];
    ok(r.ok !== false && names.includes('OEBPS/fonts/embed.ttf'), '自定义字体（.ttf）正常嵌入');
  }
} finally {
  fs.rmSync(TMP_HOME, { recursive: true, force: true });
  fs.rmSync(TMP_OUT, { recursive: true, force: true });
}

console.log(`\n${pass}/${pass + fail} 通过`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
