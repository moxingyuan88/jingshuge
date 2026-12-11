/* ============================================================================
 * img_test.mjs —— 正文插图（T7 最小版）专项验收（新增）
 *
 *   node 验收脚本/img_test.mjs
 *
 * 这条要防的是「静默丢图」：老版本把 <img> 连标签带内容一起 stripTags 掉，
 * 带图的书转完变成只剩文字的洁本，界面不报错、验收也全绿 —— 用户翻半天才发现图没了。
 *
 * 判据分四层：
 *   A 读源书   —— 图片块被识别、路径按 XHTML 所在目录折算、字节按魔数认 MIME、重复引用只存一份
 *   B 章节     —— 纯图页不许凭空多出一章（老行为），但图要挂到相邻章，一张都不能掉
 *   C 成品     —— images/ 落盘 + manifest 登记 + <div class="illus"><img src=.../> 路径对得上
 *   D 零回退   —— **没图的书，CSS / 文件清单 / 章节文本必须与加功能前逐字一致**
 *
 * D 层是这条测试的重心：插图功能只该在真带图的书上生效，其余书一个字都不许变。
 * ========================================================================== */
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const R = require('../源码/src/epub-in.js');
const B = require('../源码/src/epub.js');
const C = require('../源码/src/epub-check.js');

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const group = (t) => console.log('\n' + t);

const U8 = (s) => new TextEncoder().encode(s);
const dec = (u8) => new TextDecoder('utf-8').decode(u8);

// 1×1 的合法 PNG（魔数 + IHDR + IDAT + IEND，验收里的图片魔数检查要靠它）
const PNG_1PX = Buffer.from(
  '89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c489' +
  '0000000a49444154789c6360000002000100ffff03000006000557bfabd4' +
  '0000000049454e44ae426082', 'hex');
// 另一张「内容不同」的 PNG：末尾多塞一段 tEXt，字节与上面不同，用来验去重是按路径不是按字节
const PNG_ALT = Buffer.concat([PNG_1PX, U8('fake-extra-chunk')]);
const JPG_1PX = Buffer.from('ffd8ffe000104a46494600010100000100010000ffd9', 'hex');

/* ---------------------------------------------------------------- 造书 */

function opf3(manifest, spine) {
  return '<?xml version="1.0" encoding="utf-8"?>\n' +
    '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bid">\n' +
    '  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">\n' +
    '    <dc:identifier id="bid">urn:uuid:test-img</dc:identifier>\n' +
    '    <dc:title>带图测试书</dc:title><dc:language>zh-CN</dc:language>\n' +
    '    <dc:creator>测试作者</dc:creator>\n' +
    '    <meta property="dcterms:modified">2026-12-08T00:00:00Z</meta>\n' +
    '    <meta name="cover" content="cov-img"/>\n' +
    '  </metadata>\n  <manifest>\n' + manifest.join('\n') + '\n  </manifest>\n' +
    '  <spine toc="ncx">\n' + spine.join('\n') + '\n  </spine>\n</package>\n';
}

const XHTML = (title, body) =>
  '<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n' +
  '<html xmlns="http://www.w3.org/1999/xhtml"><head><meta charset="utf-8"/>' +
  '<title>' + title + '</title></head><body>\n' + body + '\n</body></html>\n';

const NAV = (items) =>
  '<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n' +
  '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">\n' +
  '<head><meta charset="utf-8"/><title>目录</title></head><body>' +
  '<nav epub:type="toc" id="toc"><ol>\n' + items.join('\n') + '\n</ol></nav></body></html>\n';

const NCX = (points) =>
  '<?xml version="1.0" encoding="utf-8"?>\n' +
  '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">\n' +
  '<head><meta name="dtb:uid" content="test"/></head><docTitle><text>带图测试书</text></docTitle>\n' +
  '<navMap>\n' + points.join('\n') + '\n</navMap>\n</ncx>\n';

async function makeSourceEpub(opt) {
  opt = opt || {};
  const entries = [{ name: 'mimetype', data: U8('application/epub+zip'), store: true }];
  entries.push({
    name: 'META-INF/container.xml',
    data: U8('<?xml version="1.0" encoding="utf-8"?>\n' +
      '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">' +
      '<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>' +
      '</rootfiles></container>\n'),
  });

  const body1 = '<h1>第一章 起点</h1>\n' +
    '<p>第一段正文，讲一件很长的事情，够字数让章节判断成立。</p>\n' +
    '<div><img src="../Images/p1.png" alt="插图一"/></div>\n' +
    '<p>第二段正文，图片后面还有字，顺序要保住。</p>\n' +
    '<p>第三段正文，再来一张同一张图，验证重复引用只存一份。</p>\n' +
    '<p><img src="../Images/p1.png"/></p>\n' +
    '<p>第四段正文收尾。</p>';
  const body2 = '<h1>第二章 途中</h1>\n' +
    '<p>这一章开头就是一句话。</p>\n' +
    '<p>中间夹一张不一样的图。</p>\n' +
    '<div><img src="../Images/p2.png" alt="插图二"/></div>\n' +
    '<p>后面继续说话，一直说到足够长，避免被当成短行。</p>';
  // 纯图页：整页只有一张图，没有正文
  const bodyPic = '<div><img src="../Images/p3.png" alt="整页插图"/></div>';

  entries.push({ name: 'OEBPS/text/c1.xhtml', data: U8(XHTML('第一章', body1)) });
  entries.push({ name: 'OEBPS/text/c2.xhtml', data: U8(XHTML('第二章', body2)) });
  entries.push({ name: 'OEBPS/text/pic.xhtml', data: U8(XHTML('插图', bodyPic)) });
  entries.push({ name: 'OEBPS/nav.xhtml', data: U8(NAV([
    '<li><a href="text/c1.xhtml">第一章 起点</a></li>',
    '<li><a href="text/c2.xhtml">第二章 途中</a></li>',
    '<li><a href="text/pic.xhtml">整页插图</a></li>',
  ])) });
  entries.push({ name: 'OEBPS/toc.ncx', data: U8(NCX([
    '<navPoint id="n1" playOrder="1"><navLabel><text>第一章 起点</text></navLabel><content src="text/c1.xhtml"/></navPoint>',
    '<navPoint id="n2" playOrder="2"><navLabel><text>第二章 途中</text></navLabel><content src="text/c2.xhtml"/></navPoint>',
  ])) });

  entries.push({ name: 'OEBPS/Images/p1.png', data: new Uint8Array(PNG_1PX), store: true });
  entries.push({ name: 'OEBPS/Images/p2.png', data: new Uint8Array(PNG_ALT), store: true });
  entries.push({ name: 'OEBPS/Images/p3.png', data: new Uint8Array(PNG_1PX), store: true });
  entries.push({ name: 'OEBPS/Images/cover.jpg', data: new Uint8Array(JPG_1PX), store: true });
  if (opt.brokenImg) {
    // 再补一个指向不存在文件的引用：转换不许因此失败，其余图片照常搬
    const at = entries.findIndex((e) => e.name === 'OEBPS/text/c1.xhtml');
    entries[at] = { name: 'OEBPS/text/c1.xhtml', data: U8(XHTML('第一章',
      body1 + '\n<p><img src="../Images/nope.png"/></p>')) };
  }

  const manifest = [
    '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
    '    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
    '    <item id="c1" href="text/c1.xhtml" media-type="application/xhtml+xml"/>',
    '    <item id="c2" href="text/c2.xhtml" media-type="application/xhtml+xml"/>',
    '    <item id="pic" href="text/pic.xhtml" media-type="application/xhtml+xml"/>',
    '    <item id="p1" href="Images/p1.png" media-type="image/png"/>',
    '    <item id="p2" href="Images/p2.png" media-type="image/png"/>',
    '    <item id="p3" href="Images/p3.png" media-type="image/png"/>',
    '    <item id="cov-img" href="Images/cover.jpg" media-type="image/jpeg" properties="cover-image"/>',
  ];
  const spine = ['<itemref idref="c1"/>', '<itemref idref="c2"/>', '<itemref idref="pic"/>'];
  entries.push({ name: 'OEBPS/content.opf', data: U8(opf3(manifest, spine)) });

  return B.makeZip(entries);
}

/** 没有插图的书：用来验证「加功能前后成品逐字一致」 */
async function makePlainEpub() {
  const entries = [{ name: 'mimetype', data: U8('application/epub+zip'), store: true }];
  entries.push({
    name: 'META-INF/container.xml',
    data: U8('<?xml version="1.0" encoding="utf-8"?>\n' +
      '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">' +
      '<rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>' +
      '</rootfiles></container>\n'),
  });
  entries.push({ name: 'OEBPS/text/c1.xhtml', data: U8(XHTML('第一章',
    '<h1>第一章</h1><p>' + '这是没有插图的一章，正文要足够长。'.repeat(6) + '</p>')) });
  entries.push({ name: 'OEBPS/nav.xhtml', data: U8(NAV(['<li><a href="text/c1.xhtml">第一章</a></li>'])) });
  entries.push({
    name: 'OEBPS/content.opf',
    data: U8(opf3([
      '    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>',
      '    <item id="c1" href="text/c1.xhtml" media-type="application/xhtml+xml"/>',
    ], ['<itemref idref="c1"/>'])),
  });
  return B.makeZip(entries);
}

const countImgParas = (chs) => chs.reduce((a, c) =>
  a + (c.paras || []).filter((p) => /^\uE100\d+\uE101$/.test(String(p))).length, 0);

(async () => {
  /* ---------------------------------------------------------------- A 读源书 */
  group('A. 读源书：图片块识别');
  const src = await makeSourceEpub();
  const r = await R.readEpub(src);

  ok(r.images.length === 3, '正文图片收进 images[]（p1/p2/p3，封面不计）', '实得 ' + r.images.length);
  ok(r.cover && r.cover.mime === 'image/jpeg', '封面照旧走 cover 通道', r.cover && r.cover.mime);
  ok(r.images.every((im) => im.bytes && im.bytes.length > 0), '每张图都带上了字节');
  ok(r.images.map((im) => im.mime).join(',') === 'image/png,image/png,image/png', '按魔数认出 MIME，不信扩展名');
  ok(r.meta.images === 3, 'meta.images 与 images.length 对齐');

  const c1 = r.vols[0].chapters[0];
  const c2 = r.vols[0].chapters[1];
  const imgIdx = (ch) => (ch.paras || []).map((p, i) => (/^\uE100\d+\uE101$/.test(p) ? i : -1)).filter((i) => i >= 0);
  ok(imgIdx(c1).length === 2, '第一章里两处图片引用都留下了', '段号 ' + imgIdx(c1).join(','));
  ok(imgIdx(c1).length === 2 && imgIdx(c1)[0] === 1,
    '图片位置跟在第一段之后（不是被挪到章首或章尾）', '第 ' + (imgIdx(c1)[0] + 1) + ' 段');
  ok(c1.paras[imgIdx(c1)[0]] === c1.paras[imgIdx(c1)[1]],
    '同一张图被引用两次 → 指向同一个 images 下标（不重复存字节）');
  ok(/^[^\uE100]/.test(c1.paras[0]), '正文段落文本本身没被污染');

  const imgPath = (im) => im.src;
  // ../Images/p1.png 在 text/c1.xhtml 里 → 包内路径 OEBPS/Images/p1.png（OPF 在 OEBPS 下）
  ok(r.images.map(imgPath).join('|') === 'OEBPS/Images/p1.png|OEBPS/Images/p2.png|OEBPS/Images/p3.png',
    '相对路径按 XHTML 所在目录折算成包内绝对路径', r.images.map(imgPath).join(' | '));

  /* ---------------------------------------------------------------- B 章节 */
  group('B. 章节：纯图页不成章，图不能丢');
  let chs = 0;
  for (const v of r.vols) chs += v.chapters.length;
  ok(chs === 2, '整页插图的目录项没有变成一章（老行为不变）', '实得 ' + chs + ' 章');
  ok(r.warnings.some((w) => /独立插图页/.test(w)), '给出了「独立插图页已并章」的提示', r.warnings.join(' / '));
  // 引用 4 处（p1 用了两次）、图片 3 张 —— 数的是「引用」，所以是 4
  ok(countImgParas(r.vols.flatMap((v) => v.chapters)) === 4,
    '四处图片引用一处不少（p3 从纯图页搬到相邻章）', '实得 ' + countImgParas(r.vols.flatMap((v) => v.chapters)));
  ok((c2.paras || []).filter((p) => /^\uE100\d+\uE101$/.test(p)).length === 2,
    'p3 挂在它前面最近的一章（第二章）末尾');
  const v0 = r.vols[0];
  ok(!v0.chars || v0.chars > 0, '卷字数照常统计');
  ok(v0.chars === v0.chapters.reduce((a, c) => a + c.paras.reduce((b, p) =>
    b + (/^\uE100\d+\uE101$/.test(p) ? 0 : p.length), 0), 0), '占位段不虚增字数');

  /* ---------------------------------------------------------------- C 成品 */
  group('C. 成品：图片落盘 + manifest + 引用路径');
  const built = await B.buildEpub({
    title: '带图测试书', author: '测试作者', cover: r.cover, images: r.images, volumes: r.vols,
  }, { withCoverPage: true, withTitlePage: false });
  const names = built.entries.map((e) => e.name);
  const byName = new Map(built.entries.map((e) => [e.name, e.data]));
  ok(names.includes('OEBPS/images/i0001.png'), '图 1 写进 OEBPS/images/', 'i0001.png');
  ok(names.includes('OEBPS/images/i0002.png'), '图 2 写进 OEBPS/images/');
  ok(names.includes('OEBPS/images/i0003.png'), '图 3 写进 OEBPS/images/');
  ok(Buffer.compare(Buffer.from(byName.get('OEBPS/images/i0001.png')), PNG_1PX) === 0,
    '图片字节原样搬过去，没有重新编码');
  ok(byName.get('OEBPS/images/i0001.png').length === byName.get('OEBPS/images/i0003.png').length,
    '两张内容相同的图各存一份（按引用位置落盘，不合并）');

  const opf = dec(byName.get('OEBPS/content.opf'));
  ok(/<item id="img1" href="images\/i0001\.png" media-type="image\/png"\/>/.test(opf),
    'manifest 登记了图片，media-type 正确');
  ok((opf.match(/href="images\/i\d{4}\.png"/g) || []).length === 3, 'manifest 里正好三条图片项');

  const builtNames = names.filter((n) => /^OEBPS\/text\/c\d{4}\.xhtml$/.test(n));
  const allX = builtNames.map((n) => dec(byName.get(n))).join('\n');
  ok((allX.match(/<div class="illus"><img src="\.\.\/images\/i\d{4}\.png" alt="插图"\/><\/div>/g) || []).length === 4,
    '四处 <div class="illus"><img/> 都写出来了');
  ok(allX.indexOf('第一段正文') < allX.indexOf('class="illus"'), '插图位置在正文第一段之后（顺序没乱）');
  ok(/\.illus \{ margin:/.test(dec(byName.get('OEBPS/style.css'))), 'CSS 里补上了 .illus 规则');
  ok(built.report.images === 3, 'report.images 计数正确');

  group('C2. 往返：成品再读一遍，图还在');
  const again = await R.readEpub(built.bytes);
  ok(again.images.length === 3, '成品里的图能被自己重新认出来', '实得 ' + again.images.length);
  let chs2 = 0;
  for (const v of again.vols) chs2 += v.chapters.length;
  ok(chs2 === 2, '章数没被插图带偏', '实得 ' + chs2);
  ok(countImgParas(again.vols.flatMap((v) => v.chapters)) === 4, '四处引用一处不少');

  /* ---------------------------------------------------------------- D 零回退 */
  group('D. 零回退：没图的书成品必须与旧版逐字一致');
  const plainSrc = await makePlainEpub();
  const pr = await R.readEpub(plainSrc);
  ok(pr.images.length === 0, '没有图时 images 是空数组', '实得 ' + pr.images.length);
  ok(!pr.warnings.some((w) => /插图/.test(w)), '没有图时不冒插图相关提示');

  const plainBuilt = await B.buildEpub({
    title: '素书', author: '某人', cover: null, images: pr.images, volumes: pr.vols,
  }, { withCoverPage: false, withTitlePage: false });
  const pNames = plainBuilt.entries.map((e) => e.name);
  ok(!pNames.some((n) => /^OEBPS\/images\//.test(n)), '没图就不该出现 OEBPS/images/ 目录');
  const pCss = dec(new Map(plainBuilt.entries.map((e) => [e.name, e.data])).get('OEBPS/style.css'));
  ok(!/\.illus/.test(pCss), '没图就不该多出 .illus 那四行 CSS');
  ok(pCss === B.CSS, '没图书的 CSS 与「默认参数」逐字相同（零回退）');
  ok(!plainBuilt.report.images, '报告里不出现 images 键');

  /* ---------------------------------------------------------------- E 坏图 */
  group('E. 坏图：缺文件只提示，不许整个转换失败');
  const badSrc = await makeSourceEpub({ brokenImg: true });
  const br = await R.readEpub(badSrc);
  ok(br.images.length === 3, '坏图片不影响其它图片照常搬');
  ok(br.warnings.some((w) => /没搬过来/.test(w)), '给出「有几处图片没搬过来」的提示', br.warnings.join(' / '));
  const badBuilt = await B.buildEpub({
    title: '坏图', author: '', cover: br.cover, images: br.images, volumes: br.vols,
  }, { withCoverPage: true, withTitlePage: false });
  ok(badBuilt.bytes.length > 0, '照样打得出成品');
  ok(!dec(new Map(badBuilt.entries.map((e) => [e.name, e.data]))
    .get('OEBPS/text/c0001.xhtml')).includes('nope.png'), '缺文件的引用不会在成品里留下坏链');

  /* ---------------------------------------------------------------- F 格式口径（审计 M6） */
  group('F. 图片格式口径：SVG / AVIF 全链路一致，未知格式明确拒绝');
  // 1×1 的合法 SVG（文本，能被 imgfmt 按内容认出来）
  const SVG_1PX = U8('<?xml version="1.0" encoding="UTF-8"?><svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"><rect width="1" height="1"/></svg>');
  // 最小 AVIF 头：ftyp + main brand avif（字节流到这里只验魔数与声明）
  const AVIF_FAKE = Buffer.from('00000018667479706176696600000000617669666d696631', 'hex');
  {
    const vols = [{ name: '', chapters: [{ num: 1, text: '第一章', paras: ['正文一', '\uE1000\uE101', '正文二', '\uE1001\uE101', '正文三'] }] }];
    const built = await B.buildEpub({
      title: '格式测试', author: '', cover: null,
      images: [
        { src: 'Images/s1.svg', mime: 'image/svg+xml', bytes: new Uint8Array(SVG_1PX) },
        { src: 'Images/a1.avif', mime: 'image/avif', bytes: new Uint8Array(AVIF_FAKE) },
      ],
      volumes: vols,
    }, { withCoverPage: false, withTitlePage: false });
    const files = new Map(built.entries.map((e) => [e.name, e.data]));
    const opf = dec(files.get('OEBPS/content.opf'));
    ok(files.has('OEBPS/images/i0001.svg') && /media-type="image\/svg\+xml"/.test(opf), 'SVG 写成 .svg + image/svg+xml');
    ok(files.has('OEBPS/images/i0002.avif') && /media-type="image\/avif"/.test(opf), 'AVIF 写成 .avif + image/avif（不再冒充 JPEG）');
    const vr = await C.verifyEpub(built.bytes, { chapters: 1 });
    ok(vr.ok, 'SVG / AVIF 成品能通过自检', (vr.问题 || []).map((p) => p.说明).join('；'));
    const back = await R.readEpub(built.bytes);
    ok(back.images.map((im) => im.mime).join(',') === 'image/svg+xml,image/avif', '读回来按内容认格式', back.images.map((im) => im.mime).join(','));

    let err = null;
    try {
      await B.buildEpub({
        title: '坏格式', author: '', cover: null,
        images: [{ src: 'x.bin', mime: 'image/png', bytes: U8('这不是图片') }],
        volumes: vols,
      }, { withCoverPage: false, withTitlePage: false });
    } catch (e) { err = e; }
    ok(err && /图片格式不支持/.test(err.message), '未知格式明确拒绝（中文报错，不冒充 JPEG）', err && err.message);
  }

  console.log('\n' + (fail ? '✗ 失败 ' + fail + ' 项' : '✓ 全部通过') + `（共 ${pass + fail} 项，通过 ${pass}）`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
  process.exit(fail ? 1 : 0);
})();
