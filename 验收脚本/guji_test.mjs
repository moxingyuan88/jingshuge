/* ============================================================================
 * guji_test.mjs —— 古籍体例「篇名+第N」验收（新增）
 *
 *   node 验收脚本/guji_test.mjs
 *
 * 两件事：
 *   ① 引擎认「始計第一 / 學而第一 / 高帝紀第一」，且不误伤现代正文
 *   ② 读 EPUB 时遇到「目录没用、正文里才有标题」的 Gutenberg 书，能按正文标题兜底切章
 * 不依赖 F 盘语料，全部用合成数据，换机器也能跑。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const E = (await import('../源码/src/engine.js')).default;
const R = (await import('../源码/src/epub-in.js')).default;
const B = (await import('../源码/src/epub.js')).default;

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const U8 = (s) => new TextEncoder().encode(s);

console.log('\n【1】引擎：篇名 + 第N');
{
  const lines = [];
  ['始計第一', '作戰第二', '謀攻第三', '軍形第四', '兵勢第五', '虛實第六', '軍爭第七', '九變第八']
    .forEach((t) => { lines.push(t); lines.push('孫子曰：凡用兵之法，將受命於君，合軍聚合，這段正文寫長一點。'); });
  const r = E.parse(lines, null, null, {});
  ok(r.vols[0].chapters.length === 8, '切出 8 章', String(r.vols[0].chapters.length));
  ok(r.vols[0].chapters[0].text === '始計第一', '章名保留原样', r.vols[0].chapters[0].text);

  // 只有 1 行不算（避免单行巧合）
  const one = E.parse(['始計第一', '正文写长一点，避免被当成空段。'], null, null, {});
  ok(!one.vols.length || one.vols[0].chapters.length <= 1, '只有一行时不硬切');

  // 现代正文里的「他回到第一」不能成章
  const modern = ['第1章 开端', '他回到第一，想了想，又走了出去，这段写得足够长。', '第2章 承接', '正文二，也足够长。'];
  const rm = E.parse(modern, null, null, {});
  ok(rm.vols[0].chapters.length === 2, '含「回到第一」的正文不误切', String(rm.vols[0].chapters.length));
}

// ---------------------------------------------------------------- 造一个最小 EPUB
const container = '<?xml version="1.0" encoding="utf-8"?><container version="1.0" ' +
  'xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>' +
  '<rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>' +
  '</rootfiles></container>';

async function rawEpub({ bodyHtml, navLinks }) {
  const opf = '<?xml version="1.0" encoding="utf-8"?>' +
    '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">' +
    '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">' +
    '<dc:identifier id="bookid">urn:test</dc:identifier><dc:title>古籍</dc:title>' +
    '<dc:language>zh-CN</dc:language></metadata>' +
    '<manifest>' +
    '<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>' +
    '<item id="c1" href="text/all.xhtml" media-type="application/xhtml+xml"/>' +
    '</manifest><spine><itemref idref="c1"/></spine></package>';
  const nav = '<?xml version="1.0" encoding="utf-8"?>' +
    '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">' +
    '<head><title>目录</title></head><body><nav epub:type="toc"><ol>' + navLinks + '</ol></nav></body></html>';
  const doc = '<?xml version="1.0" encoding="utf-8"?>' +
    '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>古籍</title></head><body>' + bodyHtml + '</body></html>';
  return B.makeZip([
    { name: 'mimetype', data: U8('application/epub+zip'), store: true },
    { name: 'META-INF/container.xml', data: U8(container) },
    { name: 'OEBPS/content.opf', data: U8(opf) },
    { name: 'OEBPS/nav.xhtml', data: U8(nav) },
    { name: 'OEBPS/text/all.xhtml', data: U8(doc) },
  ]);
}

console.log('\n【2】读 EPUB：目录只有一行 License，正文里才有标题');
{
  const parts = [];
  ['始計第一', '作戰第二', '謀攻第三', '軍形第四', '兵勢第五', '虛實第六', '軍爭第七', '九變第八', '行軍第九']
    .forEach((t) => { parts.push('<p>' + t + '</p>'); parts.push('<p>孫子曰：凡用兵之法，將受命於君，合軍聚合，這段正文寫長一點，避免被判成標題。</p>'); });
  const bytes = await rawEpub({
    bodyHtml: parts.join('\n'),
    navLinks: '<li><a href="text/all.xhtml">THE FULL PROJECT GUTENBERG™ LICENSE</a></li>',
  });
  const r = await R.readEpub(bytes);
  ok(r.meta.chapters >= 8, '按正文标题切出多章', String(r.meta.chapters));
  ok(r.vols[0].chapters[0].text === '始計第一', '首章名正确', r.vols[0].chapters[0].text);
  ok(r.warnings.some((w) => w.indexOf('按正文标题') >= 0), '告警说明用了兜底', (r.warnings[0] || '').slice(0, 40));
}

console.log('\n【3】读 EPUB：正文用 <h2> 标章节，目录同样没用');
{
  const parts = [];
  ['一 逍遥游', '二 齐物论', '三 养生主', '四 人间世', '五 德充符', '六 大宗师', '七 应帝王', '八 骈拇']
    .forEach((t) => { parts.push('<h2>' + t + '</h2>'); parts.push('<p>庄子曰：这段正文写得长一点，避免被当成标题行处理掉。</p>'); });
  const bytes = await rawEpub({
    bodyHtml: parts.join('\n'),
    navLinks: '<li><a href="text/all.xhtml">Cover</a></li>',
  });
  const r = await R.readEpub(bytes);
  ok(r.meta.chapters >= 8, '按 h2 切出多章', String(r.meta.chapters));
  ok(r.vols[0].chapters[0].text.indexOf('逍遥游') >= 0, '首章名取自 h2', r.vols[0].chapters[0].text);
  ok(r.vols[0].chapters[0].paras.join('').indexOf('庄子曰') >= 0, '正文跟着章节走');
}

console.log('\n【4】正常目录的书不能被兜底抢走');
{
  const bytes = await rawEpub({
    bodyHtml: '<h2>第一章 甲</h2><p>正文一，写得足够长。</p><h2>第二章 乙</h2><p>正文二，写得足够长。</p>',
    navLinks: '<li><a href="text/all.xhtml">第一章 甲</a></li><li><a href="text/all.xhtml">第二章 乙</a></li>',
  });
  const r = await R.readEpub(bytes);
  ok(r.meta.chapters === 1, '同一文件两条目录 = 1 章（未被兜底改写）', String(r.meta.chapters));
}

console.log('\n' + '='.repeat(60));
console.log(`古籍体例验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
