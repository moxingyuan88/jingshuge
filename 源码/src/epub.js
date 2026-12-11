/* ============================================================================
 * epub.js —— 零依赖 EPUB 3 打包器（浏览器 / Node 通用）
 * 结构照 build_book.py：OPF 3.0 + nav.xhtml + toc.ncx 双目录，手工拼装。
 * mimetype 必须第一个写入且不压缩；其余条目用 deflate-raw 压。
 * ========================================================================== */
(function (root) {
  'use strict';

  // 图片格式的唯一口径：写出 / 读入 / 自检共用 imgfmt.js
  const IF = (typeof require === 'function' && typeof module !== 'undefined')
    ? require('./imgfmt.js') : root.JshImgFmt;

  // ------------------------------------------------------------------ CRC32
  const CRC_TABLE = (() => {
    const t = new Uint32Array(256);
    for (let i = 0; i < 256; i++) {
      let c = i;
      for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      t[i] = c >>> 0;
    }
    return t;
  })();

  function crc32(buf) {
    let c = 0xffffffff;
    for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  }

  async function deflateRaw(bytes) {
    if (typeof CompressionStream === 'undefined') return null;
    try {
      const cs = new CompressionStream('deflate-raw');
      const stream = new Blob([bytes]).stream().pipeThrough(cs);
      const buf = await new Response(stream).arrayBuffer();
      return new Uint8Array(buf);
    } catch (e) {
      return null;
    }
  }

  const enc = new TextEncoder();
  const U8 = (s) => enc.encode(s);

  // ------------------------------------------------------------------- ZIP
  function dosTime(d) {
    const time = ((d.getHours() & 31) << 11) | ((d.getMinutes() & 63) << 5) | ((d.getSeconds() / 2) & 31);
    const date = (((d.getFullYear() - 1980) & 127) << 9) | (((d.getMonth() + 1) & 15) << 5) | (d.getDate() & 31);
    return { time, date };
  }

  async function makeZip(entries) {
    // 手写 ZIP 没有 ZIP64 分支：EOCD 的条目数是 16 位、大小/偏移是 32 位。
    // 超限时宁可明确报错，也不能生成一个「能写出、打不开」的坏 EPUB。
    if (!entries || !entries.length) throw new Error('没有要写入的内容');
    if (entries.length > 0xffff) {
      throw new Error('这本书的文件条目太多（' + entries.length + ' 个，上限 65,535 个），暂不支持导出');
    }
    const now = new Date();
    const { time, date } = dosTime(now);
    const locals = [];
    const central = [];
    let offset = 0;

    for (const e of entries) {
      const nameBytes = U8(e.name);
      const raw = e.data;
      const crc = crc32(raw);
      let method = 0;
      let payload = raw;
      if (!e.store) {
        const def = await deflateRaw(raw);
        if (def && def.length < raw.length) { method = 8; payload = def; }
      }

      const lh = new Uint8Array(30 + nameBytes.length);
      const dv = new DataView(lh.buffer);
      dv.setUint32(0, 0x04034b50, true);
      dv.setUint16(4, 20, true);
      dv.setUint16(6, 0x0800, true);          // 文件名 UTF-8
      dv.setUint16(8, method, true);
      dv.setUint16(10, time, true);
      dv.setUint16(12, date, true);
      dv.setUint32(14, crc, true);
      dv.setUint32(18, payload.length, true);
      dv.setUint32(22, raw.length, true);
      dv.setUint16(26, nameBytes.length, true);
      dv.setUint16(28, 0, true);
      lh.set(nameBytes, 30);

      locals.push(lh, payload);

      if (raw.length > 0xfffffffe || payload.length > 0xfffffffe) {
        throw new Error('单个文件超过 4 GB（' + e.name + '），暂不支持导出');
      }

      const ch = new Uint8Array(46 + nameBytes.length);
      const cv = new DataView(ch.buffer);
      cv.setUint32(0, 0x02014b50, true);
      cv.setUint16(4, 20, true);
      cv.setUint16(6, 20, true);
      cv.setUint16(8, 0x0800, true);
      cv.setUint16(10, method, true);
      cv.setUint16(12, time, true);
      cv.setUint16(14, date, true);
      cv.setUint32(16, crc, true);
      cv.setUint32(20, payload.length, true);
      cv.setUint32(24, raw.length, true);
      cv.setUint16(28, nameBytes.length, true);
      cv.setUint32(42, offset, true);
      ch.set(nameBytes, 46);
      central.push(ch);

      offset += lh.length + payload.length;
    }

    const cdSize = central.reduce((a, c) => a + c.length, 0);
    if (offset + cdSize + 22 > 0xfffffffe) {
      throw new Error('整本体积超过 4 GB，暂不支持导出');
    }
    const eocd = new Uint8Array(22);
    const ev = new DataView(eocd.buffer);
    ev.setUint32(0, 0x06054b50, true);
    ev.setUint16(8, entries.length, true);
    ev.setUint16(10, entries.length, true);
    ev.setUint32(12, cdSize, true);
    ev.setUint32(16, offset, true);

    const total = offset + cdSize + 22;
    const out = new Uint8Array(total);
    let p = 0;
    for (const part of locals) { out.set(part, p); p += part.length; }
    for (const c of central) { out.set(c, p); p += c.length; }
    out.set(eocd, p);
    return out;
  }

  // ------------------------------------------------------------------ HTML
  // XML 1.0 不允许的控制字符（GB18030 解码残字、源文件尾部混入的二进制垃圾里都有）
  // 必须在落盘前滤掉，否则整章 XHTML 不合法，严格的阅读器会拒绝打开。
  const XML_BAD = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g;
  function esc(s) {
    return String(s == null ? '' : s)
      .replace(XML_BAD, '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  const XHTML = (title, body, css) =>
    '<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n' +
    '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" ' +
    'xml:lang="zh-CN" lang="zh-CN">\n<head><meta charset="utf-8"/><title>' + esc(title) + '</title>' +
    '<link rel="stylesheet" type="text/css" href="' + css + '"/></head>\n<body>\n' + body + '\n</body>\n</html>\n';

  // 排版参数：字号(%) / 行高 / 左右边距(em) / 首行缩进(em)。
  // 默认值与旧版写死的 CSS 完全一致 —— 不传参时成品逐字不变（零回退）。
  function tnum(v, d) { const n = parseFloat(v); return Number.isFinite(n) ? n : d; }
  function tclamp(v, lo, hi) { return Math.min(hi, Math.max(lo, v)); }
  const TYPO_DEFAULT = { fontSize: 100, lineHeight: 1.8, margin: 1.1, indent: 2 };
  const TYPO_PRESETS = {
    '标准': { fontSize: 100, lineHeight: 1.8, margin: 1.1, indent: 2 },
    '舒朗': { fontSize: 105, lineHeight: 1.65, margin: 1.3, indent: 2 },
    '紧凑': { fontSize: 100, lineHeight: 1.5, margin: 0.8, indent: 2 },
  };
  function buildCSS(t) {
    t = t || {};
    const fontSize = tclamp(tnum(t.fontSize, 100), 60, 200);
    const lineHeight = tclamp(tnum(t.lineHeight, 1.8), 1, 3);
    const margin = tclamp(tnum(t.margin, 1.1), 0, 4);
    const indent = tclamp(tnum(t.indent, 2), 0, 4);
    // 嵌入字体：family 名去掉会破坏 CSS 的字符；fontSrc 是相对 style.css 的路径
    const fam = t.fontFamily ? String(t.fontFamily).replace(/["'\\;{}]/g, '').trim() : '';
    const fontFace = (fam && t.fontSrc)
      ? '@font-face { font-family: "' + fam + '"; src: url("' + t.fontSrc + '"); }\n' : '';
    const familyList = (fam ? '"' + fam + '", ' : '') +
      '"Songti SC", "SimSun", "Source Han Serif SC", "Noto Serif CJK SC", serif';
    const custom = t.css ? String(t.css).replace(XML_BAD, '') : '';
    return `@charset "utf-8";
` + fontFace + `html, body { margin: 0; padding: 0; }
body {
  font-family: ${familyList};
  font-size: ${fontSize}%;
  line-height: ${lineHeight}; margin: 0 ${margin}em; text-align: justify;
}
h1.chapter {
  font-size: 1.3em; font-weight: bold; text-align: center;
  margin: 1.8em 0 1.5em; text-indent: 0; line-height: 1.5;
  page-break-before: always; break-before: page;
}
p { text-indent: ${indent}em; margin: 0 0 0.42em 0; }
p.end { text-indent: 0; text-align: center; color: #666; margin: 1.6em 0; }
p.verse { text-indent: 0; text-align: left; line-height: 2; margin: 0 0 .1em 0; letter-spacing: .04em; }
/* 诗块：整体居中、行内左对齐。
   只用「每行各自 text-align:center」时，长短行会各居各的 —— 带前引号的首行、带后引号的末行
   宽度差半个字到两个字，视觉上就是歪的（实测 2026-12-08 截图指出）。
   display:table 收缩到最长那行，auto margin 把整块摆到中间，行与行左边缘自然对齐。
   注意 boko（AZW3/KFX）的 display 枚举里没有 table，转档后这条会丢、div 退化成普通块；
   所以块上带 padding-left:2em 兜底 —— 退化时是「缩进两字的左对齐块」，仍然整齐，只是不居中。 */
.verse-block { display: table; margin: .35em auto .35em auto; padding-left: 2em; }
.notes { margin-top: 1.6em; border-top: 1px solid #ccc; padding-top: .7em; font-size: .86em; color: #444; }
.notes p { text-indent: 0; margin: 0 0 .34em 0; text-align: left; }
.vol-page { text-align: center; margin-top: 34%; page-break-before: always; }
.vol-page .no { font-size: .95em; letter-spacing: .4em; color: #888; text-indent: 0; }
.vol-page h1 { font-size: 1.9em; letter-spacing: .08em; margin: .5em 0 0; text-indent: 0; }
.rule { width: 3em; height: 1px; background: #999; margin: 1.6em auto; }
.title-page { text-align: center; margin-top: 32%; }
.title-page h1 { font-size: 2.1em; letter-spacing: .06em; text-indent: 0; margin: 0; }
.title-page .author { text-indent: 0; color: #666; margin-top: 1em; }
.title-page .tip { text-indent: 0; color: #999; font-size: .82em; margin-top: 3em; }
.cover { display: flex; align-items: center; justify-content: center; height: 100vh; margin: 0; padding: 0; }
.cover img { max-width: 100%; max-height: 100%; }
nav#toc ol { list-style: none; margin: 0; padding-left: 0; }
nav#toc ol ol { padding-left: 1.1em; }
nav#toc > ol > li { margin: 1.1em 0 .35em; }
nav#toc > ol > li > a { font-weight: bold; font-size: 1.05em; }
nav#toc li { margin: .16em 0; }
nav#toc a { text-decoration: none; color: inherit; }
` + (custom ? '\n' + custom + '\n' : '');
  }
  const CSS = buildCSS();

  // 目录页 / 章顶导航的样式：**只在开启时追加**，关着的时候成品与旧版逐字一致。
  const NAV_CSS = `.toc-page { margin: 0; }
.toc-page .toc-h { font-size: 1.6em; text-align: center; margin: 1.2em 0 1.4em; text-indent: 0; }
.toc-page .vol { font-weight: bold; margin: 1.4em 0 .4em; text-indent: 0; }
.toc-page ol { list-style: none; margin: 0; padding-left: 0; }
.toc-page li { margin: .22em 0; text-indent: 0; }
.toc-page a { text-decoration: none; color: inherit; }
.chap-nav { text-align: center; font-size: .82em; color: #777; margin: -.2em 0 1.4em; text-indent: 0; }
.chap-nav a { color: #777; text-decoration: none; }
.chap-nav .sep { color: #ccc; margin: 0 .5em; }`;

  const SECTION_CSS = `.section { font-size: 1.12em; margin: 1.6em 0 .5em; text-indent: 0; }`;

  // 正文插图（T7）：只在书里真有图时追加，没图的书成品与旧版逐字一致。
  // boko（AZW3/KFX）的 CSS 支持是子集，所以只用最常见的 margin / text-align / max-width。
  const ILLUS_CSS = `.illus { margin: 1.1em 0; text-align: center; text-indent: 0; }
.illus img { max-width: 100%; height: auto; }`;

  // 正文插图占位段：epub-in.js 用「\uE100 + 序号 + \uE101」表示「这里有一张图」。
  // 两个模块共用这个格式；序号指向 book.images 的下标。
  const IMG_PARA = /^\uE100(\d+)\uE101$/;

  // 嵌入字体的扩展名 / EPUB3 media-type。
  // 2026-12-07：改用 W3C/EPUB3 现行注册的 font/ttf、font/otf、font/woff、font/woff2。
  // 旧的 application/font-sfnt、application/font-woff 是已废弃的别名，部分阅读器不认。
  function fontExt(f) {
    const n = String(f.name || '').toLowerCase();
    const m = String(f.mime || '').toLowerCase();
    if (/\.woff2$/.test(n) || m.includes('woff2')) return 'woff2';
    if (/\.woff$/.test(n) || m.includes('woff')) return 'woff';
    if (/\.otf$/.test(n) || m.includes('opentype') || m.includes('font/otf')) return 'otf';
    return 'ttf';
  }
  function fontMime(ext) {
    return ext === 'woff2' ? 'font/woff2'
      : ext === 'woff' ? 'font/woff'
      : ext === 'otf' ? 'font/otf' : 'font/ttf';
  }

  // 字体文件头校验：光看扩展名会把「改名叫 .ttf 的文本/图片」也嵌进去，成品在阅读器里
  // 要么乱码要么整本打不开。这里按真实文件头（magic）判定，且要求与扩展名同类。
  //   ttf/otf 都是 sfnt 容器：0x00010000（TrueType）/ 'OTTO'（OpenType/CFF）/ 'true' / 'ttcf'（集合）
  //   woff → 'wOFF'，woff2 → 'wOF2'
  // 返回 null 表示通过；否则返回一句中文错误原因（供 CLI/界面直接展示）。
  function fontMagicError(bytes, ext) {
    if (!bytes || bytes.length < 4) return '字体文件为空或过小（不足 4 字节），不是有效字体';
    const b = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    const tag = String.fromCharCode(b[0], b[1], b[2], b[3]);
    const isSfnt = (b[0] === 0 && b[1] === 1 && b[2] === 0 && b[3] === 0) ||
      tag === 'OTTO' || tag === 'true' || tag === 'ttcf';
    if (ext === 'woff2') return tag === 'wOF2' ? null : '文件头不是 WOFF2（wOF2），与 .woff2 扩展名不符';
    if (ext === 'woff') return tag === 'wOFF' ? null : '文件头不是 WOFF（wOFF），与 .woff 扩展名不符';
    // ttf / otf
    return isSfnt ? null : '文件头不是 TrueType/OpenType 字体（0x00010000 / OTTO / ttcf），可能只是改了扩展名的普通文件';
  }

  // 卷页上的小字「第一卷」…「第九十九卷」。以前只列到「十」，第 11 卷起回退成
  // 阿拉伯数字（第11卷），同一本书两种风格。这里补成 1–99 的完整中文写法。
  function cnNum(n) {
    const d = ['零', '一', '二', '三', '四', '五', '六', '七', '八', '九'];
    if (n <= 0) return String(n);
    if (n < 10) return d[n];
    if (n === 10) return '十';
    if (n < 20) return '十' + d[n - 10];
    if (n < 100) return d[Math.floor(n / 10)] + '十' + (n % 10 ? d[n % 10] : '');
    return String(n);          // 一百卷以上极少，直接用数字，不硬造
  }

  /**
   * book: { title, author, cover:{name, bytes}|null, volumes:[{name, chapters:[{num,text,paras,unnumbered}]}] }
   * opts: { renumber, volumePrefix, withCoverPage, withTitlePage, lang }
   * 返回 { bytes, report }
   */
  async function buildEpub(book, opts) {
    opts = Object.assign({ renumber: true, volumePrefix: false, withCoverPage: true, withTitlePage: true, withTocPage: false, withChapterNav: false, sections: 'auto' }, opts || {});
    const entries = [];
    const manifest = [];
    const spine = [];
    const navVols = [];
    const ncxVols = [];
    let chapNo = 0;          // 已编号章节计数（用于重编号）
    let fileNo = 0;          // 章节文件计数
    let playOrder = 0;
    const report = { files: 0, chapters: 0, unnumbered: 0, volumes: 0, lastTitle: '', firstTitle: '', chars: 0 };

    // 三级目录：按「有多少章真的带小节」自动决定，还是绝大多数的书只有两级
    const allCh = book.volumes.reduce((a, v) => a + ((v.chapters && v.chapters.length) || 0), 0);
    const withSec = book.volumes.reduce((a, v) => a +
      (v.chapters || []).filter((c) => c.sections && c.sections.length >= 2).length, 0);
    const secMode = String(opts.sections || 'auto');
    const useSections = secMode === 'off' ? false
      : secMode === 'on' ? withSec > 0
      : (withSec >= 3 && allCh >= 3 && withSec / allCh >= 0.15);

    // 目录页 / 章顶导航：先把总章数算出来，上一章/下一章才知道边界在哪
    const totalChapters = book.volumes.reduce((a, v) => a + ((v.chapters && v.chapters.length) || 0), 0);
    const tocGroups = [];      // [{vol: 卷名|null, items:[{href,label}]}]
    let tocSpineAt = -1;       // 正文目录页在 spine 里的插入位置（标题页之后）

    entries.push({ name: 'mimetype', data: U8('application/epub+zip'), store: true });
    entries.push({
      name: 'META-INF/container.xml',
      data: U8('<?xml version="1.0" encoding="utf-8"?>\n' +
        '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">\n' +
        '  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>\n' +
        '</container>\n'),
    });

    // 嵌入字体（可选）：字体文件进 zip + OPF manifest + CSS @font-face。不传则成品逐字不变。
    const font = (opts.font && opts.font.bytes && opts.font.bytes.length) ? opts.font : null;
    let fontFamily = '', fontSrc = '';
    if (font) {
      const ext = fontExt(font);
      const fe = fontMagicError(font.bytes, ext);
      if (fe) throw new Error('嵌入字体无效：' + fe);
      fontFamily = String(opts.fontFamily || 'Book Font').replace(/["'\\;{}]/g, '').trim() || 'Book Font';
      fontSrc = 'fonts/embed.' + ext;
      entries.push({ name: 'OEBPS/' + fontSrc, data: font.bytes, store: true });
      manifest.push('<item id="embed-font" href="' + fontSrc + '" media-type="' + fontMime(ext) + '"/>');
    }

    // 正文插图（T7）：源书里的图片原样搬进 OEBPS/images/i####.ext，并在 manifest 登记。
    // 图不重新编码（重编码会掉质量、还会让无图的书也变字节），所以按 MIME 定扩展名。
    const imgs = (Array.isArray(book.images) ? book.images : [])
      .filter((im) => im && im.bytes && im.bytes.length);
    const imgHref = [];            // 下标 → 包内路径（相对 OEBPS）
    imgs.forEach((im, i) => {
      // 扩展名与 media-type 都从共享表来：不再把 AVIF 冒充成 JPEG。
      // 只信魔数，不信调用方声明 —— 否则「改名的文本 + 假 media-type」也会被写进成品。
      const mime = IF.sniff(im.bytes);
      const ext = IF.extOf(mime);
      if (!ext) {
        throw new Error('图片格式不支持（' + (im.src || '第 ' + (i + 1) + ' 张') + '）：只认 PNG / JPEG / GIF / WebP / SVG / AVIF');
      }
      const type = mime;
      const href = 'images/i' + String(i + 1).padStart(4, '0') + '.' + ext;
      entries.push({ name: 'OEBPS/' + href, data: im.bytes, store: true });
      manifest.push('<item id="img' + (i + 1) + '" href="' + href + '" media-type="' + type + '"/>');
      imgHref.push(href);
    });
    const featureCss = [
      (opts.withTocPage || opts.withChapterNav) ? NAV_CSS : '',
      useSections ? SECTION_CSS : '',
      imgs.length ? ILLUS_CSS : '',
    ].filter(Boolean).join('\n');
    const userCss = opts.css ? String(opts.css) : '';
    const mergedCss = featureCss ? (featureCss + (userCss ? '\n' + userCss : '')) : userCss;
    const cssOpts = Object.assign({}, opts, { fontFamily, fontSrc, css: mergedCss });
    entries.push({ name: 'OEBPS/style.css', data: U8(buildCSS(cssOpts)) });
    manifest.push('<item id="css" href="style.css" media-type="text/css"/>');

    const hasCover = !!(book.cover && book.cover.bytes && opts.withCoverPage);
    if (hasCover) {
      // 封面和正文插图同一口径：只信实际字节的魔数，写出真实的扩展名 + media-type。
      // 旧写法是「PNG 否则 JPEG」，GIF / AVIF / WebP 封面会被标成 image/jpeg，
      // 自带校验随即判「实际是 image/gif，manifest 写的是 image/jpeg」。
      const cm = IF.sniff(book.cover.bytes);
      const ext = IF.extOf(cm);
      if (!ext) {
        throw new Error('封面图片格式不支持：只认 PNG / JPEG / GIF / WebP / SVG / AVIF（转成 PNG 再用）');
      }
      const mime = cm;
      entries.push({ name: 'OEBPS/images/cover.' + ext, data: book.cover.bytes, store: true });
      manifest.push('<item id="cover-img" href="images/cover.' + ext + '" media-type="' + mime + '" properties="cover-image"/>');
      entries.push({
        name: 'OEBPS/text/cover.xhtml',
        data: U8(XHTML('封面',
          '<div class="cover"><img src="../images/cover.' + ext + '" alt="封面"/></div>', '../style.css')),
      });
      manifest.push('<item id="cov" href="text/cover.xhtml" media-type="application/xhtml+xml"/>');
      spine.push('<itemref idref="cov" linear="yes"/>');
      playOrder++;
    }

    if (opts.withTitlePage) {
      const total = book.volumes.reduce((a, v) => a + v.chapters.length, 0);
      const liveVols = book.volumes.filter((v) => v.chapters && v.chapters.length).length;
      const body =
        '<div class="title-page"><h1>' + esc(book.title) + '</h1>' +
        (book.author ? '<p class="author">' + esc(book.author) + ' 著</p>' : '') +
        '<div class="rule"></div>' +
        '<p class="tip">共 ' + liveVols + ' 卷 · ' + total + ' 章</p></div>';
      entries.push({ name: 'OEBPS/text/titlepage.xhtml', data: U8(XHTML(book.title, body, '../style.css')) });
      manifest.push('<item id="tp" href="text/titlepage.xhtml" media-type="application/xhtml+xml"/>');
      spine.push('<itemref idref="tp"/>');
      playOrder++;
    }

    // 正文目录页排在标题页之后、所有卷之前（可选）
    if (opts.withTocPage) tocSpineAt = spine.length;

    // 0 章的卷不出卷页、不进目录 —— 点进去什么都没有的空条目比少一卷更让人困惑。
    // （卷首给到书名/简介那几行时会出现这种空卷；lib.mjs 已经把行号吸到章首，这里是兜底。）
    const liveVols = book.volumes.filter((v) => v.chapters && v.chapters.length).length;
    for (let vi = 0; vi < book.volumes.length; vi++) {
      const v = book.volumes[vi];
      if (!v.chapters || !v.chapters.length) continue;
      report.volumes++;
      const vLabel = '第' + cnNum(vi + 1) + '卷';
      const vName = (v.name || '').trim();
      const isSingle = liveVols === 1;

      // 单卷且无卷名时不出卷页，扁平化目录
      const needVolPage = !(isSingle && !vName);
      let vHref = '';
      if (needVolPage) {
        vHref = 'text/vol' + (vi + 1) + '.xhtml';
        const body = '<div class="vol-page"><p class="no">' + vLabel + '</p><h1>' +
          esc(vName || vLabel) + '</h1><div class="rule"></div></div>';
        entries.push({ name: 'OEBPS/' + vHref, data: U8(XHTML(vName || vLabel, body, '../style.css')) });
        manifest.push('<item id="v' + (vi + 1) + '" href="' + vHref + '" media-type="application/xhtml+xml"/>');
        spine.push('<itemref idref="v' + (vi + 1) + '"/>');
        playOrder++;
      }

      const subs = [];
      const subsNcx = [];
      const tocGroup = { vol: needVolPage ? (vName || vLabel) : null, items: [] };
      tocGroups.push(tocGroup);
      const volOrder = needVolPage ? ++playOrder : 0;   // 卷排在其子章之前
      for (const ch of v.chapters) {
        fileNo++;
        const isUn = !!ch.unnumbered;
        let label = (ch.text || '').trim();
        if (!isUn) {
          if (opts.renumber) chapNo++;
          const n = opts.renumber ? chapNo : ch.num;
          label = String(n).padStart(3, '0') + (label ? ' ' + label : '');
          if (opts.volumePrefix && !isSingle) label = vLabel + ' ' + label;
          report.lastTitle = label;
          if (!report.firstTitle) report.firstTitle = label;
        } else {
          report.unnumbered++;
        }

        const cf = 'text/c' + String(fileNo).padStart(4, '0') + '.xhtml';
        const parts = [];
        const secLis = [];
        const secNcx = [];
        const pushParas = (arr, vs) => {
          const list = arr || [];
          // 连续的诗句段包进一个 .verse-block：块整体居中、行内左对齐。
          // 分开包（一组一个 div）而不是整章一个大 div —— 中间夹着叙述段时，
          // 两处诗的距离不该被拉成一个块。
          let inVerse = false;
          for (let i = 0; i < list.length; i++) {
            const p = list[i];
            const im = IMG_PARA.exec(p);
            const isV = !!(vs && vs.has(i)) && !im;     // 插图永远不进诗块，先进来也要先关块
            if (isV && !inVerse) { parts.push('<div class="verse-block">'); inVerse = true; }
            else if (!isV && inVerse) { parts.push('</div>'); inVerse = false; }
            if (im) {
              // 正文插图（T7）：占位段换成 figure 样的居中块。图不参与字数统计。
              const href = imgHref[Number(im[1])];
              if (href) parts.push('<div class="illus"><img src="../' + href + '" alt="插图"/></div>');
              continue;
            }
            report.chars += p.length;
            if (/^[（(].{0,10}[）)]$/.test(p)) parts.push('<p class="end">' + esc(p) + '</p>');
            else if (isV) parts.push('<p class="verse">' + esc(p) + '</p>');
            else parts.push('<p>' + esc(p) + '</p>');
          }
          if (inVerse) parts.push('</div>');
        };
        // 三级目录：本章有两个以上小节才切，锚点用 #s1 #s2
        const useSec = useSections && ch.sections && ch.sections.length >= 2;
        // 章末注（T2）：引擎在正文里删掉圈码后只留了 ch.noteCount，这里按段数切分。
        // 段数对不上（规则/简繁改过注文、或最后一段已经不是「①」开头）就整章按普通正文排
        // —— 宁可少一层样式，也不要把正文错排成注。章末注与小节同时成立时不切（少见）。
        const nc = ch.noteCount | 0;
        const noteFrom = (!useSec && nc > 0 && ch.paras && ch.paras.length > nc &&
          String(ch.paras[ch.paras.length - nc]).trim().charAt(0) === '①')
          ? ch.paras.length - nc : -1;
        // 诗词（T4）：引擎只给「哪几段是诗句」的下标，样式在这里套。
        // 与小节同时成立时不套（小节已经把 paras 切开，下标会对不上 —— 宁可少一层样式）。
        const vset = (!useSec && ch.verse && ch.verse.length) ? new Set(ch.verse) : null;
        if (useSec) {
          pushParas(ch.lead);
          ch.sections.forEach((sec, si) => {
            const id = 's' + (si + 1);
            parts.push('<h2 class="section" id="' + id + '">' + esc(sec.text) + '</h2>');
            pushParas(sec.paras);
            secLis.push('<li><a href="' + cf + '#' + id + '">' + esc(sec.text) + '</a></li>');
            secNcx.push('<navPoint id="n' + fileNo + '_' + (si + 1) + '" playOrder="' + (++playOrder) + '">' +
              '<navLabel><text>' + esc(sec.text) + '</text></navLabel>' +
              '<content src="' + cf + '#' + id + '"/></navPoint>');
            report.sections = (report.sections || 0) + 1;
          });
        } else {
          pushParas(noteFrom >= 0 ? ch.paras.slice(0, noteFrom) : ch.paras, vset);
        }
        if (noteFrom >= 0) {
          parts.push('<div class="notes">');
          for (const p of ch.paras.slice(noteFrom)) {
            report.chars += p.length;
            parts.push('<p>' + esc(p) + '</p>');
          }
          parts.push('</div>');
          report.notes = (report.notes || 0) + nc;
        }
        // 章顶导航：上一章 / 目录 / 下一章。链接指向整份文件而不是 #锚点 ——
        // 指向片段时部分 Kindle 固件会弹脚注气泡（EasyPub 的真机经验）。
        let navBar = '';
        if (opts.withChapterNav) {
          const prev = fileNo > 1 ? 'c' + String(fileNo - 1).padStart(4, '0') + '.xhtml' : '';
          const next = fileNo < totalChapters ? 'c' + String(fileNo + 1).padStart(4, '0') + '.xhtml' : '';
          const bits = [];
          if (prev) bits.push('<a href="' + prev + '">上一章</a>');
          if (opts.withTocPage) bits.push('<a href="tocpage.xhtml">目录</a>');
          if (next) bits.push('<a href="' + next + '">下一章</a>');
          if (bits.length) navBar = '<div class="chap-nav">' + bits.join('<span class="sep">·</span>') + '</div>\n';
        }
        tocGroup.items.push({ href: cf, label });
        const body = '<h1 class="chapter">' + esc(label) + '</h1>\n' + navBar + parts.join('\n');
        entries.push({ name: 'OEBPS/' + cf, data: U8(XHTML(label, body, '../style.css')) });
        manifest.push('<item id="c' + fileNo + '" href="' + cf + '" media-type="application/xhtml+xml"/>');
        spine.push('<itemref idref="c' + fileNo + '"/>');
        report.chapters++;

        subs.push(useSec
          ? '<li><a href="' + cf + '">' + esc(label) + '</a><ol>\n' + secLis.join('\n') + '\n</ol></li>'
          : '<li><a href="' + cf + '">' + esc(label) + '</a></li>');
        subsNcx.push('<navPoint id="n' + fileNo + '" playOrder="' + (++playOrder) + '">' +
          '<navLabel><text>' + esc(label) + '</text></navLabel><content src="' + cf + '"/>' +
          (useSec ? '\n' + secNcx.join('\n') + '\n' : '') + '</navPoint>');
      }

      if (needVolPage) {
        navVols.push('<li><a href="' + vHref + '">' + esc(vName || vLabel) + '</a><ol>\n' +
          subs.join('\n') + '\n</ol></li>');
        ncxVols.push('<navPoint id="nv' + (vi + 1) + '" playOrder="' + volOrder + '">' +
          '<navLabel><text>' + esc(vName || vLabel) + '</text></navLabel><content src="' + vHref + '"/>\n' +
          subsNcx.join('\n') + '\n</navPoint>');
      } else {
        navVols.push(subs.join('\n'));
        ncxVols.push(subsNcx.join('\n'));
      }
    }

    // 正文目录页（可选）：书前那一页能点的目录，排在标题页之后
    if (opts.withTocPage && tocSpineAt >= 0) {
      const rows = tocGroups.filter((g) => g.items.length).map((g) => {
        const lis = g.items.map((it) =>
          '<li><a href="' + it.href.replace(/^text\//, '') + '">' + esc(it.label) + '</a></li>').join('\n');
        return (g.vol ? '<p class="vol">' + esc(g.vol) + '</p>\n' : '') + '<ol>\n' + lis + '\n</ol>';
      }).join('\n');
      const body = '<div class="toc-page"><h1 class="toc-h">目录</h1>\n' + rows + '</div>';
      entries.push({ name: 'OEBPS/text/tocpage.xhtml', data: U8(XHTML('目录', body, '../style.css')) });
      manifest.push('<item id="tocpage" href="text/tocpage.xhtml" media-type="application/xhtml+xml"/>');
      spine.splice(tocSpineAt, 0, '<itemref idref="tocpage"/>');
    }

    const bid = 'urn:uuid:' + uuid();
    const now = new Date().toISOString().replace(/\.\d+Z$/, 'Z');

    // 扩展元数据（都可留空；留空就不写对应标签，成品与旧版一致）
    const lang = String(book.language || 'zh-CN').trim() || 'zh-CN';
    const isbn = String(book.isbn || '').replace(/[^0-9Xx]/g, '');
    const subjects = (Array.isArray(book.subjects) ? book.subjects : String(book.subjects || '').split(/[,，;；]/))
      .map((x) => String(x).trim()).filter(Boolean);

    // nav.xhtml（EPUB3）
    const nav = '<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n' +
      '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN" lang="zh-CN">\n' +
      '<head><meta charset="utf-8"/><title>目录</title><link rel="stylesheet" type="text/css" href="style.css"/></head>\n' +
      '<body><nav epub:type="toc" id="toc"><h1>目录</h1><ol>\n' + navVols.join('\n') + '\n</ol></nav></body></html>\n';
    entries.push({ name: 'OEBPS/nav.xhtml', data: U8(nav) });
    manifest.push('<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>');
    spine.unshift('<itemref idref="nav" linear="no"/>');

    // toc.ncx（兼容 EPUB2 阅读器）
    const ncx = '<?xml version="1.0" encoding="utf-8"?>\n' +
      '<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">\n' +
      '<head><meta name="dtb:uid" content="' + bid + '"/><meta name="dtb:depth" content="2"/>' +
      '<meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head>\n' +
      '<docTitle><text>' + esc(book.title) + '</text></docTitle>\n<navMap>\n' + ncxVols.join('\n') + '\n</navMap>\n</ncx>\n';
    entries.push({ name: 'OEBPS/toc.ncx', data: U8(ncx) });
    manifest.push('<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>');

    const opf = '<?xml version="1.0" encoding="utf-8"?>\n' +
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid" xml:lang="' + esc(lang) + '">\n' +
      '  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">\n' +
      '    <dc:identifier id="bookid">' + bid + '</dc:identifier>\n' +
      '    <dc:title>' + esc(book.title) + '</dc:title>\n' +
      '    <dc:language>' + esc(lang) + '</dc:language>\n' +
      '    <dc:creator>' + esc(book.author || '') + '</dc:creator>\n' +
      (isbn ? '    <dc:identifier>urn:isbn:' + esc(isbn) + '</dc:identifier>\n' : '') +
      (book.translator ? '    <dc:contributor id="translator">' + esc(book.translator) + '</dc:contributor>\n' +
        '    <meta refines="#translator" property="role" scheme="marc:relators">trl</meta>\n' : '') +
      (book.publisher ? '    <dc:publisher>' + esc(book.publisher) + '</dc:publisher>\n' : '') +
      subjects.map((x) => '    <dc:subject>' + esc(x) + '</dc:subject>\n').join('') +
      (book.description ? '    <dc:description>' + esc(book.description) + '</dc:description>\n' : '') +
      '    <meta property="dcterms:modified">' + now + '</meta>\n' +
      (hasCover ? '    <meta name="cover" content="cover-img"/>\n' : '') +
      '  </metadata>\n  <manifest>\n    ' + manifest.join('\n    ') + '\n  </manifest>\n' +
      '  <spine toc="ncx">\n    ' + spine.join('\n    ') + '\n  </spine>\n' +
      (hasCover ? '  <guide><reference type="cover" title="封面" href="text/cover.xhtml"/></guide>\n' : '') +
      '</package>\n';
    entries.push({ name: 'OEBPS/content.opf', data: U8(opf) });

    report.files = entries.length;
    if (imgs.length) report.images = imgs.length;
    const bytes = await makeZip(entries);
    return { bytes, report, entries };
  }

  function uuid() {
    if (typeof crypto !== 'undefined' && crypto.randomUUID) return crypto.randomUUID();
    return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => {
      const r = (Math.random() * 16) | 0;
      return (c === 'x' ? r : (r & 0x3) | 0x8).toString(16);
    });
  }

  const api = { buildEpub, makeZip, crc32, CSS, buildCSS, TYPO_PRESETS, TYPO_DEFAULT, cnNum, fontExt, fontMime, fontMagicError };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.EpubBuilder = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
