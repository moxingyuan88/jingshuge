/* ============================================================================
 * epub_check_test.mjs —— 成品结构验收的验收（新增）
 *
 *   node 验收脚本/epub_check_test.mjs
 *
 * 思路：先让「好成品」全过，再人工造 9 种坏成品，确认每一种都能被点名抓出来。
 *   好成品：净书阁自己打的 EPUB（参考成品 + 现场 buildEpub 一份）
 *   坏成品：mimetype 顺序错 / mimetype 被压缩 / manifest 坏链 / spine 悬空 id /
 *           XHTML 不配平 / 非法控制字符 / 假字体 / 假图片 / 缺 nav / 缺 NCX（只提醒）
 * 报告文本也验一下：能落盘、关键字段都在。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import zlib from 'node:zlib';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const C = (await import('../源码/src/epub-check.js')).default;
const B = (await import('../源码/src/epub.js')).default;

const U8 = (s) => new TextEncoder().encode(s);
let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};

const container = '<?xml version="1.0" encoding="utf-8"?><container version="1.0" ' +
  'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>' +
  '<rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>' +
  '</rootfiles></container>';
const xhtml = (body, title = 't') => '<?xml version="1.0" encoding="utf-8"?>' +
  '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>' + title + '</title></head>' +
  '<body>' + body + '</body></html>';
const navHtml = (links) => '<?xml version="1.0" encoding="utf-8"?>' +
  '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">' +
  '<head><title>目录</title></head><body><nav epub:type="toc"><ol>' + links + '</ol></nav></body></html>';
const ncxXml = (points) => '<?xml version="1.0" encoding="utf-8"?>' +
  '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><navMap>' + points + '</navMap></ncx>';

/** 手搓 ZIP：可以强制某个条目用 deflate（B.makeZip 会挑更小的方式，测不到「mimetype 被压缩」） */
function rawZip(entries) {
  const parts = [], cds = [];
  let off = 0;
  for (const e of entries) {
    const name = Buffer.from(e.name, 'utf8');
    const raw = Buffer.from(e.data);
    const method = e.method || 0;
    const payload = method === 8 ? zlib.deflateRawSync(raw) : raw;
    const crc = B.crc32(new Uint8Array(raw));
    const lh = Buffer.alloc(30);
    lh.writeUInt32LE(0x04034b50, 0); lh.writeUInt16LE(20, 4); lh.writeUInt16LE(0x0800, 6);
    lh.writeUInt16LE(method, 8); lh.writeUInt16LE(0, 10); lh.writeUInt16LE(0, 12);
    lh.writeUInt32LE(crc, 14); lh.writeUInt32LE(payload.length, 18); lh.writeUInt32LE(raw.length, 22);
    lh.writeUInt16LE(name.length, 26); lh.writeUInt16LE(0, 28);
    parts.push(lh, name, payload);
    const cd = Buffer.alloc(46);
    cd.writeUInt32LE(0x02014b50, 0); cd.writeUInt16LE(20, 4); cd.writeUInt16LE(20, 6);
    cd.writeUInt16LE(0x0800, 8); cd.writeUInt16LE(method, 10); cd.writeUInt16LE(0, 12); cd.writeUInt16LE(0, 14);
    cd.writeUInt32LE(crc, 16); cd.writeUInt32LE(payload.length, 20); cd.writeUInt32LE(raw.length, 24);
    cd.writeUInt16LE(name.length, 28); cd.writeUInt16LE(0, 30); cd.writeUInt16LE(0, 32);
    cd.writeUInt16LE(0, 34); cd.writeUInt16LE(0, 36); cd.writeUInt32LE(0, 38); cd.writeUInt32LE(off, 42);
    cds.push(Buffer.concat([cd, name]));
    off += 30 + name.length + payload.length;
  }
  const cdBuf = Buffer.concat(cds);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0); eocd.writeUInt16LE(entries.length, 8); eocd.writeUInt16LE(entries.length, 10);
  eocd.writeUInt32LE(cdBuf.length, 12); eocd.writeUInt32LE(off, 16);
  return new Uint8Array(Buffer.concat([...parts, cdBuf, eocd]));
}

/** 造一份最小 EPUB；每个参数都能单独弄坏 */
async function pack(opt = {}) {
  const {
    items = [], spine = [], files = {},
    nav = true, ncx = true, mimetypeFirst = true, mimetypeStore = true,
  } = opt;
  const opf = '<?xml version="1.0" encoding="utf-8"?>' +
    '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">' +
    '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">' +
    '<dc:identifier id="bookid">urn:test</dc:identifier><dc:title>验收测试</dc:title>' +
    '<dc:language>zh-CN</dc:language></metadata>' +
    '<manifest>' + items.join('') + '</manifest>' +
    '<spine' + (ncx ? ' toc="ncx"' : '') + '>' + spine.join('') + '</spine></package>';
  const entries = [];
  if (mimetypeFirst) entries.push({ name: 'mimetype', data: U8('application/epub+zip'), store: mimetypeStore });
  entries.push({ name: 'META-INF/container.xml', data: U8(container) });
  entries.push({ name: 'OEBPS/content.opf', data: U8(opf) });
  for (const [n, d] of Object.entries(files)) entries.push({ name: 'OEBPS/' + n, data: d });
  if (nav) entries.push({ name: 'OEBPS/nav.xhtml', data: U8(navHtml(opt.navLinks || '<li><a href="text/c1.xhtml">一</a></li>')) });
  if (ncx) entries.push({ name: 'OEBPS/toc.ncx', data: U8(ncxXml(opt.ncxPoints || '<navPoint id="n1"><navLabel><text>一</text></navLabel><content src="text/c1.xhtml"/></navPoint>')) });
  if (!mimetypeFirst) entries.push({ name: 'mimetype', data: U8('application/epub+zip'), store: true });
  if (opt.mimetypeDeflate) {
    return rawZip(entries.map((e) => (e.name === 'mimetype' ? { ...e, method: 8 } : e)));
  }
  return B.makeZip(entries);
}

const ch1 = xhtml('<h1>第一章</h1><p>正文。</p>', '第一章');
const baseItems = [
  '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
  '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
  '<item id="c1" href="text/c1.xhtml" media-type="application/xhtml+xml"/>',
  '<item id="css" href="style.css" media-type="text/css"/>',
];
const baseSpine = ['<itemref idref="c1"/>'];
const baseFiles = { 'text/c1.xhtml': U8(ch1), 'style.css': U8('body{font-size:100%}') };

// ================================================================ 好成品
console.log('\n【1】好成品必须全过');
{
  const good = await pack({ items: baseItems, spine: baseSpine, files: baseFiles });
  const r = await C.verifyEpub(good, { chapters: 1 });
  ok(r.ok, '最小好成品通过', r.摘要);
  ok(r.统计.章节 === 1, '数到 1 章', String(r.统计.章节));
  ok(r.统计.目录项 === 1 && r.统计.ncx项 === 1, 'nav / NCX 各 1 条');

  const refPath = path.join(ROOT, '参考资料', '参考成品-重塑千禧年代_封面重编号版.epub');
  if (fs.existsSync(refPath)) {
    const t0 = Date.now();
    const rr = await C.verifyEpub(new Uint8Array(fs.readFileSync(refPath)), { chapters: 1464 });
    ok(rr.ok, '参考成品（1464 章 / 17 MB）通过', rr.摘要);
    ok(rr.统计.章节 === 1464, '数到 1464 章', String(rr.统计.章节));
    ok(Date.now() - t0 < 5000, '耗时 < 5 秒', (Date.now() - t0) + ' ms');
  } else {
    console.log(' · 跳过参考成品（没找到 参考资料\\…epub）');
  }

  const built = await B.buildEpub({
    title: '验收自检', author: '净书阁',
    volumes: [{ name: '', chapters: [{ num: 1, text: '开端', paras: ['第一段。'] }] }],
  }, {});
  const rb = await C.verifyEpub(built.bytes, { chapters: 1 });
  ok(rb.ok, 'buildEpub 现打的成品通过', rb.摘要);
}

// ================================================================ 坏成品
console.log('\n【2】mimetype 不对（阅读器直接拒收的那种）');
{
  const a = await pack({ items: baseItems, spine: baseSpine, files: baseFiles, mimetypeFirst: false });
  const ra = await C.verifyEpub(a);
  ok(!ra.ok && ra.问题.some((p) => /mimetype 不是第一个/.test(p.说明)), 'mimetype 不在第一项 → 抓出');

  const b = await pack({ items: baseItems, spine: baseSpine, files: baseFiles, mimetypeDeflate: true });
  const rb = await C.verifyEpub(b);
  ok(!rb.ok && rb.问题.some((p) => /mimetype 被压缩/.test(p.说明)), 'mimetype 被压缩 → 抓出');
}

console.log('\n【3】manifest 坏链 / spine 悬空');
{
  const badItems = baseItems.concat(['<item id="ghost" href="text/nope.xhtml" media-type="application/xhtml+xml"/>']);
  const a = await pack({ items: badItems, spine: baseSpine, files: baseFiles });
  const ra = await C.verifyEpub(a);
  ok(!ra.ok && ra.问题.some((p) => p.类 === '坏链' && /nope\.xhtml/.test(p.说明)), 'manifest 指向不存在的文件 → 抓出');

  const b = await pack({ items: baseItems, spine: ['<itemref idref="nobody"/>'], files: baseFiles });
  const rb = await C.verifyEpub(b);
  ok(!rb.ok && rb.问题.some((p) => /不存在的 id/.test(p.说明)), 'spine 引用不存在的 id → 抓出');
}

console.log('\n【4】正文 XHTML 不合法 / 含非法控制字符');
{
  const a = await pack({ items: baseItems, spine: baseSpine, files: { ...baseFiles, 'text/c1.xhtml': U8(xhtml('<p>没闭合')) } });
  const ra = await C.verifyEpub(a);
  ok(!ra.ok && ra.问题.some((p) => p.类 === 'XHTML' && /不配对|未闭合/.test(p.说明)), '标签不配平 → 抓出');

  const bad = xhtml('<p>正文\u0001带控制字符</p>');
  const b = await pack({ items: baseItems, spine: baseSpine, files: { ...baseFiles, 'text/c1.xhtml': U8(bad) } });
  const rb = await C.verifyEpub(b);
  ok(!rb.ok && rb.问题.some((p) => /控制字符/.test(p.说明)), '含 XML 非法控制字符 → 抓出');
}

console.log('\n【5】假字体 / 假图片 / 缺 nav / 缺 NCX');
{
  const fontItems = baseItems.concat(['<item id="f1" href="fonts/embed.ttf" media-type="font/ttf"/>']);
  const a = await pack({ items: fontItems, spine: baseSpine, files: { ...baseFiles, 'fonts/embed.ttf': U8('这不是字体，只是改了名字的文本') } });
  const ra = await C.verifyEpub(a);
  ok(!ra.ok && ra.问题.some((p) => p.类 === '字体'), '声明 font/ttf 但文件头不是字体 → 抓出');

  const imgItems = baseItems.concat(['<item id="i1" href="images/cover.jpg" media-type="image/jpeg"/>']);
  const b = await pack({ items: imgItems, spine: baseSpine, files: { ...baseFiles, 'images/cover.jpg': U8('PNG? 不，这是文本') } });
  const rb = await C.verifyEpub(b);
  ok(!rb.ok && rb.问题.some((p) => p.类 === '图片'), '声明 image/jpeg 但内容不是图片 → 抓出');

  const c = await pack({ items: baseItems.filter((i) => !/properties="nav"/.test(i)), spine: baseSpine, files: baseFiles, nav: false });
  const rc = await C.verifyEpub(c);
  ok(!rc.ok && rc.问题.some((p) => /缺 nav/.test(p.说明)), '缺 nav 目录 → 判失败（EPUB3 必需）');

  const d = await pack({ items: baseItems.filter((i) => !/dtbncx/.test(i)), spine: baseSpine, files: baseFiles, ncx: false });
  const rd = await C.verifyEpub(d);
  ok(rd.ok && rd.问题.some((p) => p.级 === 'warn' && /缺 NCX/.test(p.说明)), '缺 NCX → 只提醒，不判失败');
}

console.log('\n【6】目录数目不一致 → 提醒');
{
  const e = await pack({
    items: baseItems, spine: baseSpine, files: baseFiles,
    navLinks: '<li><a href="text/c1.xhtml">一</a></li><li><a href="text/c1.xhtml">二</a></li>',
  });
  const r = await C.verifyEpub(e);
  ok(r.ok && r.问题.some((p) => /数目不一致/.test(p.说明)), 'nav 2 条 / NCX 1 条 → 提醒但不判失败');
}

console.log('\n【7】报告文本与命令行');
{
  const good = await pack({ items: baseItems, spine: baseSpine, files: baseFiles });
  const r = await C.verifyEpub(good, { chapters: 1 });
  const txt = C.reportText(r, { file: 'D:/电子书/测试.epub', time: '2026-12-07 21:00:00' });
  ok(txt.includes('成品结构验收') && txt.includes('检查项') && txt.includes('结论'), '报告含标题/检查项/结论');
  ok(txt.includes('测试.epub'), '报告带文件名');

  // CLI：先转一本，验收结论应进历史（T5 起不再写 .验收.txt 侧车）；再单独 --verify
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_chk_'));
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_chk_home_'));
  const cli = path.join(ROOT, '源码', 'tools', 'cli.mjs');
  const env = Object.assign({}, process.env, { JINGSHUGE_HOME: home });
  const book = need(CORPUS_BOOK2 || CORPUS_BOOK, '一本 200~400 章的中文小说 TXT（book2）');
  if (fs.existsSync(book)) {
    // 预置一条 0.6.6 时代的老记录（没有 verify / meta 字段），检验新代码读旧文件不会坏
    const oldRec = {
      id: 'old0a1b2c', title: '老记录', author: '旧作者', fmt: 'epub',
      path: path.join(tmp, '老记录.epub'), size: 1024, time: 1700000000000,
      chapters: 3, volumes: 1, srcName: '老记录.txt', hasCover: false, renamed: false,
    };
    fs.mkdirSync(home, { recursive: true });
    fs.writeFileSync(path.join(home, 'history.json'), JSON.stringify([oldRec], null, 2), 'utf8');

    const r1 = spawnSync(process.execPath, [cli, book, '--out', tmp, '--json', '--quiet'], { encoding: 'utf8', env });
    let j = {};
    try { j = JSON.parse(r1.stdout); } catch (e) { /* 下面按失败算 */ }
    ok(r1.status === 0 && j.验收 && j.验收.通过 === true, '转换后自动验收通过', j.验收 && j.验收.摘要);
    ok(!!j.验收 && !!j.验收.明细 && fs.existsSync(j.验收.明细), '验收明细写进配置目录 reports\\', j.验收 && j.验收.明细);
    ok(!fs.readdirSync(tmp).some((n) => n.endsWith('.验收.txt')), '成品旁边不再有 .验收.txt 侧车');

    const hist = JSON.parse(fs.readFileSync(path.join(home, 'history.json'), 'utf8'));
    ok(Array.isArray(hist) && hist.length === 2, `history.json 两条记录（实际 ${hist.length}）`);
    ok(!!(hist[0] && hist[0].verify && hist[0].verify.ok === true), '历史记录带验收结论', hist[0] && hist[0].verify && hist[0].verify.summary);
    ok(!!(hist[0] && hist[0].verify && hist[0].verify.report) &&
      fs.existsSync(path.join(home, 'reports', hist[0].verify.report)), '历史只存明细引用，指向的文件能对上');
    ok(!!(hist[1] && hist[1].id === 'old0a1b2c' && !hist[1].verify), '0.6.6 的老记录原样保留（缺 verify 也能读）');

    const epub = j.输出;
    const r2 = spawnSync(process.execPath, [cli, epub, '--verify', '--json'], { encoding: 'utf8', env });
    let j2 = {};
    try { j2 = JSON.parse(r2.stdout); } catch (e) { /* 忽略 */ }
    ok(r2.status === 0 && j2.ok === true, '--verify 单独验成品：退出码 0', '实际 ' + r2.status);

    const badPath = path.join(tmp, '坏成品.epub');
    fs.writeFileSync(badPath, 'not a zip at all');
    const r3 = spawnSync(process.execPath, [cli, badPath, '--verify', '--json'], { encoding: 'utf8', env });
    let j3 = {};
    try { j3 = JSON.parse(r3.stdout); } catch (e) { /* 忽略 */ }
    ok(r3.status === 2 && j3.ok === false, '坏成品：退出码 2 且 ok=false', '实际 ' + r3.status);
  } else {
    console.log(' · 跳过命令行部分（没找到测试书）');
  }
  try { fs.rmSync(tmp, { recursive: true, force: true }); fs.rmSync(home, { recursive: true, force: true }); } catch (e) { /* 忽略 */ }
}

console.log('\n' + '='.repeat(60));
console.log(`成品验收的验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
