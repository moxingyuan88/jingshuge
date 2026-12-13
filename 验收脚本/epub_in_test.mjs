/* ============================================================================
 * epub_in_test.mjs —— EPUB 输入验收（新增）
 *
 *   node 验收脚本/epub_in_test.mjs
 *
 * 三层验证，全部不依赖浏览器：
 *   ① 真实成品：一本由净书阁转出的 EPUB（4 卷 1464 章）
 *   ② 往返：读 → 重新打包 → 再读，章数/字数必须一字不差
 *   ③ 合成：扁平目录 / 只有 ncx / 完全没目录 / 一篇文件多章（锚点） / 标题自带编号
 * 另外跑几条命令行契约（--inspect --json 字段、--volume 被忽略、退出码）。
 *
 * 素材路径：`JSH_REF_EPUB` 环境变量，或把参考成品放到仓库根 `参考资料\` 下（不进仓库）；
 * 找不到就跳过 ①②（不算失败）。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const R = (await import('../源码/src/epub-in.js')).default;
const B = (await import('../源码/src/epub.js')).default;

const U8 = (s) => new TextEncoder().encode(s);
let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_epubin_'));
const HOME = path.join(TMP, 'home');
fs.mkdirSync(HOME, { recursive: true });

// ---------------------------------------------------------------- 造合成 EPUB
function container() {
  return '<?xml version="1.0" encoding="utf-8"?>\n' +
    '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n' +
    '  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>\n' +
    '</container>\n';
}

/** 手搓一个最小 EPUB：docs=[{name, html}]，nav/ncx 可选 */
async function rawEpub({ title = '测试书', author = '测试作者', docs, navHtml, ncxXml, navProps = true }) {
  const items = docs.map((d, i) =>
    `<item id="d${i + 1}" href="${d.name}" media-type="application/xhtml+xml"/>`);
  const spine = docs.map((d, i) => `<itemref idref="d${i + 1}"/>`);
  if (navHtml) {
    items.push(`<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml"${navProps ? ' properties="nav"' : ''}/>`);
  }
  if (ncxXml) items.push('<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>');
  const opf = '<?xml version="1.0" encoding="utf-8"?>\n' +
    '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid">\n' +
    '  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">\n' +
    '    <dc:identifier id="bookid">urn:uuid:test</dc:identifier>\n' +
    `    <dc:title>${title}</dc:title>\n    <dc:creator>${author}</dc:creator>\n    <dc:language>zh-CN</dc:language>\n` +
    '  </metadata>\n  <manifest>\n    ' + items.join('\n    ') + '\n  </manifest>\n' +
    `  <spine${ncxXml ? ' toc="ncx"' : ''}>\n    ${spine.join('\n    ')}\n  </spine>\n</package>\n`;
  const entries = [
    { name: 'mimetype', data: U8('application/epub+zip'), store: true },
    { name: 'META-INF/container.xml', data: U8(container()) },
    { name: 'OEBPS/content.opf', data: U8(opf) },
    ...docs.map((d) => ({ name: 'OEBPS/' + d.name, data: U8(d.html) })),
  ];
  if (navHtml) entries.push({ name: 'OEBPS/nav.xhtml', data: U8(navHtml) });
  if (ncxXml) entries.push({ name: 'OEBPS/toc.ncx', data: U8(ncxXml) });
  return B.makeZip(entries);
}

function docXhtml(body, title = '') {
  return '<?xml version="1.0" encoding="utf-8"?>\n<html xmlns="http://www.w3.org/1999/xhtml">' +
    `<head><title>${title}</title></head><body>${body}</body></html>`;
}
function navXhtml(inner) {
  return '<?xml version="1.0" encoding="utf-8"?>\n<html xmlns="http://www.w3.org/1999/xhtml" ' +
    'xmlns:epub="http://www.idpf.org/2007/ops"><head><title>目录</title></head>' +
    `<body><nav epub:type="toc"><h1>目录</h1>${inner}</nav></body></html>`;
}

// ================================================================ ① 真书
console.log('\n【1】真书：参考成品（净书阁自己的成品）');
const REF = process.env.JSH_REF_EPUB
  || path.join(ROOT, '参考资料', '参考成品-重塑千禧年代_封面重编号版.epub');
let ref = null;
if (!fs.existsSync(REF)) {
  console.log(' · 跳过（没找到参考成品；设 JSH_REF_EPUB 或放到 参考资料\\ 下）');
} else {
  const t0 = Date.now();
  ref = await R.readEpub(new Uint8Array(fs.readFileSync(REF)));
  const chars = ref.vols.reduce((a, v) => a + v.chars, 0);
  ok(ref.title === '重塑千禧年代', '书名取自 OPF', ref.title);
  ok(ref.author === '渔雪', '作者取自 OPF', ref.author);
  ok(ref.vols.length === 4, '还原 4 卷', String(ref.vols.length));
  ok(ref.meta.chapters === 1464, '还原 1464 章', String(ref.meta.chapters));
  ok(ref.meta.tocSource === 'nav', '目录来源是 nav（EPUB3）', ref.meta.tocSource);
  ok(!!ref.cover && ref.cover.bytes.length > 1000, '封面已带出', ref.cover ? ref.cover.mime + ' ' + ref.cover.bytes.length + ' 字节' : '无');
  const c0 = ref.vols[0].chapters[0];
  ok(c0.text === '财富隐藏在报纸里', '章名剥掉了自带的 001 编号', c0.text);
  ok(!/^0\d\d\s/.test(c0.paras[0]), '正文首段不是重复的标题行', c0.paras[0].slice(0, 18) + '…');
  ok(chars > 5000000, '总字数合理', chars.toLocaleString() + ' 字');
  ok(Date.now() - t0 < 8000, '读取耗时 < 8 秒', (Date.now() - t0) + ' ms');

  console.log('\n【2】往返：读 → 重新打包 → 再读（字数必须一字不差）');
  const built = await B.buildEpub(
    { title: ref.title, author: ref.author, cover: ref.cover, volumes: ref.vols },
    { renumber: true, withCoverPage: true, withTitlePage: true },
  );
  const back = await R.readEpub(built.bytes);
  const c1 = ref.vols.reduce((a, v) => a + v.chars, 0);
  const c2 = back.vols.reduce((a, v) => a + v.chars, 0);
  ok(back.meta.chapters === ref.meta.chapters, '章数一致', `${ref.meta.chapters} → ${back.meta.chapters}`);
  ok(back.vols.length === ref.vols.length, '卷数一致', `${ref.vols.length} → ${back.vols.length}`);
  ok(c1 === c2, '字数零差异', `${c1} → ${c2}`);
  const t1 = ref.vols[0].chapters.slice(0, 3).map((c) => c.text);
  const t2 = back.vols[0].chapters.slice(0, 3).map((c) => c.text);
  ok(JSON.stringify(t1) === JSON.stringify(t2), '前 3 章标题一致', t2.join(' / '));
}

console.log('\n【封面告警】已识别的封面不算正文插图丢失');
{
  const cover = {
    name: 'cover.png', mime: 'image/png',
    bytes: new Uint8Array(Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/cS8AAAAASUVORK5CYII=', 'base64')),
  };
  const built = await B.buildEpub({
    title: '封面告警回归', author: '测试', cover,
    volumes: [{ name: '', chapters: [{ text: '测试章', paras: ['测试正文。'] }] }],
  }, { withCoverPage: true, withTitlePage: false });
  const r = await R.readEpub(built.bytes);
  ok(!!r.cover && r.images.length === 0 && !r.warnings.some((warning) => warning.includes('图片没搬过来')),
    '封面由封面资源单独保留，不触发正文漏图告警', JSON.stringify(r.warnings));
}

// ================================================================ ③ 合成用例
console.log('\n【3】扁平目录（nav 一层，没有卷）');
{
  const doc = (n) => docXhtml(`<h1>第${n}章 标题${n}</h1><p>正文${n}第一段。</p><p>正文${n}第二段。</p>`);
  const nav = navXhtml('<ol>' +
    '<li><a href="c1.xhtml">第1章 标题1</a></li>' +
    '<li><a href="c2.xhtml">第2章 标题2</a></li>' +
    '<li><a href="c3.xhtml">第3章 标题3</a></li></ol>');
  const bytes = await rawEpub({
    docs: [{ name: 'c1.xhtml', html: doc(1) }, { name: 'c2.xhtml', html: doc(2) }, { name: 'c3.xhtml', html: doc(3) }],
    navHtml: nav,
  });
  const r = await R.readEpub(bytes);
  ok(r.vols.length === 1, '压成 1 卷（原书就没有卷）', String(r.vols.length));
  ok(r.vols[0].chapters.length === 3, '3 章');
  ok(r.vols[0].chapters[0].text === '标题1', '章名剥掉「第1章」前缀', r.vols[0].chapters[0].text);
  ok(r.vols[0].chapters[0].paras.length === 2, '每章 2 段', String(r.vols[0].chapters[0].paras.length));
}

console.log('\n【4】只有 toc.ncx（EPUB2 老包）');
{
  const ncx = '<?xml version="1.0" encoding="utf-8"?>\n' +
    '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><navMap>' +
    '<navPoint id="n1" playOrder="1"><navLabel><text>一 开端</text></navLabel><content src="c1.xhtml"/></navPoint>' +
    '<navPoint id="n2" playOrder="2"><navLabel><text>二 转折</text></navLabel><content src="c2.xhtml"/></navPoint>' +
    '</navMap></ncx>';
  const bytes = await rawEpub({
    docs: [
      { name: 'c1.xhtml', html: docXhtml('<p>甲段。</p>') },
      { name: 'c2.xhtml', html: docXhtml('<p>乙段。</p>') },
    ],
    ncxXml: ncx,
  });
  const r = await R.readEpub(bytes);
  ok(r.meta.tocSource === 'ncx', '目录来源是 ncx', r.meta.tocSource);
  ok(r.vols[0].chapters.length === 2, '按 ncx 切 2 章');
  ok(r.vols[0].chapters[0].text === '一 开端', '章名来自 ncx', r.vols[0].chapters[0].text);
}

console.log('\n【5】完全没有目录（nav / ncx 都没有）');
{
  const bytes = await rawEpub({
    docs: [
      { name: 'c1.xhtml', html: docXhtml('<h1>无目录第一章</h1><p>正文甲。</p>') },
      { name: 'c2.xhtml', html: docXhtml('<h2>无目录第二章</h2><p>正文乙。</p>') },
    ],
  });
  const r = await R.readEpub(bytes);
  ok(r.meta.tocSource === 'none', '目录来源 = none');
  ok(r.vols[0].chapters.length === 2, '按正文文件切成 2 章');
  ok(r.vols[0].chapters[0].text === '无目录第一章', '章名取 h1', r.vols[0].chapters[0].text);
  ok(r.warnings.some((w) => w.indexOf('没有目录') >= 0), '有「没有目录」告警');
}

console.log('\n【6】一篇文件里多章（目录带锚点）');
{
  const one = docXhtml(
    '<h1>合集</h1>' +
    '<h2 id="s1">第一节</h2><p>第一节正文。</p><p>第一节再一段。</p>' +
    '<h2 id="s2">第二节</h2><p>第二节正文。</p>');
  const nav = navXhtml('<ol>' +
    '<li><a href="all.xhtml#s1">第一节</a></li>' +
    '<li><a href="all.xhtml#s2">第二节</a></li></ol>');
  const bytes = await rawEpub({ docs: [{ name: 'all.xhtml', html: one }], navHtml: nav });
  const r = await R.readEpub(bytes);
  ok(r.vols[0].chapters.length === 2, '按锚点切成 2 章', String(r.vols[0].chapters.length));
  ok(r.vols[0].chapters[0].paras.join('') === '第一节正文。第一节再一段。', '第一章只含锚点范围内的段落',
    r.vols[0].chapters[0].paras.join(''));
  ok(r.vols[0].chapters[1].paras.join('') === '第二节正文。', '第二章从锚点开始', r.vols[0].chapters[1].paras.join(''));
}

console.log('\n【7】带卷的目录：卷页不算章');
{
  const nav = navXhtml('<ol>' +
    '<li><a href="v1.xhtml">第一卷 风起</a><ol>' +
    '<li><a href="c1.xhtml">001 开端</a></li>' +
    '<li><a href="c2.xhtml">002 承接</a></li></ol></li></ol>');
  const bytes = await rawEpub({
    docs: [
      { name: 'v1.xhtml', html: docXhtml('<div class="vol-page"><p>第一卷</p><h1>风起</h1></div>') },
      { name: 'c1.xhtml', html: docXhtml('<h1>001 开端</h1><p>正文一。</p>') },
      { name: 'c2.xhtml', html: docXhtml('<h1>002 承接</h1><p>正文二。</p>') },
    ],
    navHtml: nav,
  });
  const r = await R.readEpub(bytes);
  ok(r.vols.length === 1, '1 卷');
  ok(r.vols[0].name === '第一卷 风起', '卷名来自目录', r.vols[0].name);
  ok(r.vols[0].chapters.length === 2, '卷页不占章，只剩 2 章', String(r.vols[0].chapters.length));
  ok(r.vols[0].chapters[0].text === '开端', '章名剥掉 001 编号', r.vols[0].chapters[0].text);
}

console.log('\n【7b】三层 EPUB 目录：无链接分组节点');
{
  const nav = navXhtml('<ol><li><a href="v.xhtml">第一卷</a><ol>' +
    '<li>上部<ol><li><a href="c1.xhtml">第一章</a></li><li><a href="c2.xhtml">第二章</a></li></ol></li>' +
    '<li>下部<ol><li><a href="c3.xhtml">第三章</a></li></ol></li></ol></li></ol>');
  const bytes = await rawEpub({
    docs: [
      { name: 'v.xhtml', html: docXhtml('<p>卷首</p>') },
      { name: 'c1.xhtml', html: docXhtml('<h1>第一章</h1><p>甲正文。</p>') },
      { name: 'c2.xhtml', html: docXhtml('<h1>第二章</h1><p>乙正文。</p>') },
      { name: 'c3.xhtml', html: docXhtml('<h1>第三章</h1><p>丙正文。</p>') },
    ], navHtml: nav,
  });
  const r = await R.readEpub(bytes);
  const titles = r.vols.flatMap((volume) => volume.chapters.map((chapter) => chapter.text));
  ok(r.vols.length === 1 && r.vols[0].name === '第一卷', '外层卷名保留');
  ok(titles.length === 3, '跨两层无链接分组找到全部章节', JSON.stringify(titles));
  ok(new Set(titles).size === 3, '深层目录没有重复章节');
  ok(r.vols.reduce((sum, volume) => sum + volume.chars, 0) > 0, '深层目录正文未丢失');
}

// ================================================================ ④ 命令行
console.log('\n【8】命令行契约');
if (!fs.existsSync(REF)) {
  console.log(' · 跳过（没有参考成品）');
} else {
  const cli = path.join(ROOT, '源码', 'tools', 'cli.mjs');
  const env = Object.assign({}, process.env, { JINGSHUGE_HOME: HOME });
  const run = (args) => spawnSync(process.execPath, [cli, ...args], { encoding: 'utf8', env, cwd: ROOT });

  const ins = run([REF, '--inspect', '--json', '--quiet', '--chapters']);
  ok(ins.status === 0, '--inspect 退出码 0', '实际 ' + ins.status);
  let j = {};
  try { j = JSON.parse(ins.stdout); } catch (e) { /* 下面按失败算 */ }
  ok(j.源类型 === 'epub', 'JSON 标了 源类型=epub');
  ok(j.章数 === 1464 && j.卷数 === 4, 'JSON 章数卷数正确', `${j.卷数} 卷 ${j.章数} 章`);
  ok(!!j.元数据 && j.元数据.目录来源 === 'nav', 'JSON 带元数据.目录来源', j.元数据 && j.元数据.目录来源);
  ok(Array.isArray(j.卷) && Array.isArray(j.卷[0].章) && j.卷[0].章.length > 0, '--chapters 给出全量章标题');

  const out = path.join(TMP, 'out');
  fs.mkdirSync(out, { recursive: true });
  const conv = run([REF, '--fmt', 'epub', '--out', out, '--json', '--quiet', '--no-history',
    '--volume', '1=乱给的卷']);
  ok(conv.status === 0, '带 --volume 也能转（对 EPUB 忽略，不报错）', '实际 ' + conv.status);
  let cj = {};
  try { cj = JSON.parse(conv.stdout); } catch (e) { /* 忽略 */ }
  ok(cj.ok === true && cj.章数 === 1464, '成品章数 1464', String(cj.章数));
  ok(cj.卷数 === 4, '卷数没被 --volume 改坏', String(cj.卷数));
  ok((cj.告警 || []).some((w) => w.indexOf('--volume') >= 0), '告警里说明 --volume 被忽略');
  ok(!!cj.输出 && fs.existsSync(cj.输出) && fs.statSync(cj.输出).size > 1000000, '成品落盘且大小合理');
}

// ================================================================ 收尾
try { fs.rmSync(TMP, { recursive: true, force: true }); } catch (e) { /* 临时目录删不掉不影响结论 */ }
console.log('\n' + '='.repeat(60));
console.log(`EPUB 输入验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
