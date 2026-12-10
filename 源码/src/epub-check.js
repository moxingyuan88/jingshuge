/* ============================================================================
 * epub-check.js —— 成品 EPUB 结构验收（浏览器 / Node 通用，零依赖）
 *
 * 和 epub-in.js 的区别：
 *   epub-in.js  是「读进来重排」，关心正文与目录层级；
 *   本文件是「转完检查成品合不合格」，关心 mimetype / OPF / spine / 坏链 /
 *   XHTML 合法 / 图片字体魔数 —— 出问题只会让阅读器打不开，不会报错。
 *
 * 检查项（每项都进报告，pass / warn / fail）：
 *   1 压缩包   2 mimetype   3 container   4 OPF 元数据   5 manifest 坏链
 *   6 spine    7 nav 目录    8 NCX 目录    9 正文 XHTML   10 CSS
 *   11 图片    12 字体       13 封面        14 目录数目一致性
 *
 * 用法：
 *   const r = await EpubChecker.verifyEpub(bytes, { chapters: 1464 });
 *   r.ok / r.统计 / r.检查[] / r.问题[]
 *   EpubChecker.reportText(r, { file, time })   → 可直接落盘的纯文本报告
 * ========================================================================== */
(function (root) {
  'use strict';

  const TD = new TextDecoder('utf-8', { fatal: false });
  const dec = (u8) => TD.decode(u8);
  const XML_BAD = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/;

  function unesc(s) {
    return String(s == null ? '' : s)
      .replace(/&lt;/g, '<').replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"').replace(/&apos;/g, "'")
      .replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&');
  }
  function attrOf(tag, name) {
    const re = new RegExp(name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\s*=\\s*("([^"]*)"|\'([^\']*)\')', 'i');
    const m = re.exec(tag);
    return m ? unesc(m[2] != null ? m[2] : m[3]) : '';
  }
  function u16(b, i) { return b[i] | (b[i + 1] << 8); }
  function u32(b, i) { return (b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24)) >>> 0; }
  function dirOf(p) { const i = p.lastIndexOf('/'); return i < 0 ? '' : p.slice(0, i); }

  /** 相对 OPF 的 href 归一成包内路径（去掉 #frag、解码 %xx、折叠 ../） */
  function resolveHref(baseDir, href) {
    let p = String(href || '').split('#')[0];
    try { p = decodeURIComponent(p); } catch (e) { /* 保持原样 */ }
    const out = [];
    for (const seg of ((p.charAt(0) === '/' ? p.slice(1) : (baseDir ? baseDir + '/' : '') + p)).split('/')) {
      if (!seg || seg === '.') continue;
      if (seg === '..') out.pop(); else out.push(seg);
    }
    return out.join('/');
  }

  /** 极简 XML 合法性：标签成对、属性带引号、没有裸 &（够查自家产物） */
  function xmlOk(src) {
    const body = String(src)
      .replace(/<\?[\s\S]*?\?>/g, '')
      .replace(/<!--[\s\S]*?-->/g, '')
      .replace(/<!\[CDATA\[[\s\S]*?\]\]>/g, '')
      .replace(/<!DOCTYPE[^>]*>/g, '');
    const stack = [];
    const re = /<(\/?)([A-Za-z_][\w.:-]*)((?:[^<>"']|"[^"]*"|'[^']*')*?)(\/?)>/g;
    let m, consumed = 0;
    while ((m = re.exec(body))) {
      const between = body.slice(consumed, m.index);
      if (/&(?!(?:[a-zA-Z]+|#\d+|#x[0-9a-fA-F]+);)/.test(between)) {
        return '裸 & 未转义（' + between.trim().slice(0, 30) + '）';
      }
      consumed = m.index + m[0].length;
      const [, close, tag, , self] = m;
      if (close) {
        if (stack.pop() !== tag) return '标签不配对：</' + tag + '>';
      } else if (!self) stack.push(tag);
    }
    if (/&(?!(?:[a-zA-Z]+|#\d+|#x[0-9a-fA-F]+);)/.test(body.slice(consumed))) return '裸 & 未转义';
    if (stack.length) return '未闭合：<' + stack.join('>, <') + '>';
    return null;
  }

  function imgMime(b) {
    if (!b || b.length < 4) return '';
    if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return 'image/png';
    if (b[0] === 0xff && b[1] === 0xd8) return 'image/jpeg';
    if (b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46) return 'image/gif';
    if (b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46) return 'image/webp';
    return '';
  }
  function fontMagic(b) {
    if (!b || b.length < 4) return '';
    const tag = String.fromCharCode(b[0], b[1], b[2], b[3]);
    if ((b[0] === 0 && b[1] === 1 && b[2] === 0 && b[3] === 0) || tag === 'OTTO' || tag === 'true' || tag === 'ttcf') return 'font/ttf';
    if (tag === 'wOFF') return 'font/woff';
    if (tag === 'wOF2') return 'font/woff2';
    return '';
  }

  /** 读第一个本地文件头（mimetype 必须是它，而且要 STORE） */
  function firstEntry(buf) {
    if (buf.length < 30 || u32(buf, 0) !== 0x04034b50) return null;
    const method = u16(buf, 8);
    const csize = u32(buf, 18);
    const nlen = u16(buf, 26);
    const elen = u16(buf, 28);
    const name = dec(buf.subarray(30, 30 + nlen));
    const start = 30 + nlen + elen;
    return { name, method, data: buf.subarray(start, start + csize) };
  }

  // ---------------------------------------------------------------- 主流程

  async function verifyEpub(bytes, opt) {
    opt = opt || {};
    const buf = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    const R = (typeof require === 'function') ? require('./epub-in.js') : root.EpubReader;
    const res = { ok: true, 统计: {}, 检查: [], 问题: [], 警告数: 0, 失败数: 0 };
    const pass = (项, 说明) => res.检查.push({ 项, 结果: 'pass', 说明: 说明 || '' });
    const warn = (项, 类, 说明, 位置) => {
      res.检查.push({ 项, 结果: 'warn', 说明 });
      res.问题.push({ 级: 'warn', 类, 说明, 位置: 位置 || '' });
      res.警告数++;
    };
    const fail = (项, 类, 说明, 位置) => {
      res.检查.push({ 项, 结果: 'fail', 说明 });
      res.问题.push({ 级: 'fail', 类, 说明, 位置: 位置 || '' });
      res.失败数++;
      res.ok = false;
    };

    res.统计.大小MB = +(buf.length / 1048576).toFixed(3);

    // 1) 压缩包
    let files;
    try {
      if (!R || !R.unzip) throw new Error('缺少 epub-in.js（读不了 ZIP）');
      files = await R.unzip(buf);
      res.统计.条目 = files.size;
      pass('压缩包', files.size + ' 个条目');
    } catch (e) {
      fail('压缩包', '结构', '解不开这个 EPUB：' + e.message);
      return finish(res);
    }

    // 2) mimetype（规范硬要求：第一个条目、不压缩、内容固定）
    const first = firstEntry(buf);
    if (!first) fail('mimetype', '结构', 'ZIP 第一个本地文件头不合法');
    else if (first.name !== 'mimetype') fail('mimetype', '结构', `mimetype 不是第一个条目（第一个是 ${first.name}）`);
    else if (first.method !== 0) fail('mimetype', '结构', `mimetype 被压缩了（method=${first.method}，必须是 0）`);
    else if (dec(first.data) !== 'application/epub+zip') fail('mimetype', '结构', 'mimetype 内容不是 application/epub+zip');
    else pass('mimetype', '首项、未压缩、内容正确');

    const has = (p) => files.has(p);
    const get = (p) => files.get(p);

    // 3) container.xml → OPF
    let opfPath = '';
    const cont = get('META-INF/container.xml');
    if (!cont) fail('container', '结构', '缺 META-INF/container.xml');
    else {
      const cm = /<rootfile\b[^>]*>/i.exec(dec(cont));
      if (!cm) fail('container', '结构', 'container.xml 里没有 rootfile');
      else {
        opfPath = attrOf(cm[0], 'full-path');
        if (!opfPath) fail('container', '结构', 'rootfile 缺 full-path');
        else if (!has(opfPath)) fail('container', '结构', 'OPF 文件不存在：' + opfPath);
        else pass('container', 'OPF = ' + opfPath);
      }
    }
    if (!opfPath || !has(opfPath)) return finish(res);

    const opfDir = dirOf(opfPath);
    const opf = dec(get(opfPath));

    // 4) OPF 元数据
    const title = (/<dc:title\b[^>]*>([\s\S]*?)<\/dc:title>/i.exec(opf) || [])[1];
    const lang = (/<dc:language\b[^>]*>([\s\S]*?)<\/dc:language>/i.exec(opf) || [])[1];
    const ident = /<dc:identifier\b/i.test(opf);
    const version = (/<package\b[^>]*\bversion\s*=\s*"([^"]+)"/i.exec(opf) || [])[1] || '';
    const metaMiss = [];
    if (!title) metaMiss.push('dc:title');
    if (!lang) metaMiss.push('dc:language');
    if (!ident) metaMiss.push('dc:identifier');
    const opfXmlErr = xmlOk(opf);
    if (opfXmlErr) fail('OPF', '结构', 'OPF 不是合法 XML：' + opfXmlErr);
    else if (metaMiss.length) warn('OPF', '元数据', '缺 ' + metaMiss.join(' / '));
    else pass('OPF', `EPUB ${version || '?'} · ${unesc(title || '').slice(0, 30)}`);

    // 5) manifest
    const items = new Map();      // id → {href, mediaType, properties, path}
    const byPath = new Map();     // path → item
    let dupId = 0;
    for (const m of opf.matchAll(/<item\b[^>]*>/gi)) {
      const tag = m[0];
      const id = attrOf(tag, 'id');
      const href = attrOf(tag, 'href');
      if (!id || !href) { fail('manifest', '结构', 'manifest 条目缺 id/href：' + tag.slice(0, 60)); continue; }
      if (items.has(id)) dupId++;
      const it = {
        id, href,
        mediaType: attrOf(tag, 'media-type').toLowerCase(),
        properties: attrOf(tag, 'properties').toLowerCase(),
        path: resolveHref(opfDir, href),
      };
      items.set(id, it);
      byPath.set(it.path, it);
    }
    if (dupId) fail('manifest', '结构', `有 ${dupId} 个重复的 manifest id`);
    const badLinks = [...items.values()].filter((it) => !/^https?:/i.test(it.href) && !has(it.path));
    if (badLinks.length) {
      for (const it of badLinks.slice(0, 5)) fail('manifest', '坏链', `manifest 指向的文件不存在：${it.href}`, it.path);
      if (badLinks.length > 5) fail('manifest', '坏链', `另有 ${badLinks.length - 5} 个 manifest 坏链`);
    } else pass('manifest', items.size + ' 项，无坏链');

    // 6) spine
    const spine = [];
    for (const m of opf.matchAll(/<itemref\b[^>]*>/gi)) {
      const idref = attrOf(m[0], 'idref');
      const linear = (attrOf(m[0], 'linear') || 'yes').toLowerCase();
      if (!idref) { fail('spine', '结构', 'itemref 缺 idref'); continue; }
      if (!items.has(idref)) { fail('spine', '结构', 'spine 引用了不存在的 id：' + idref); continue; }
      spine.push({ item: items.get(idref), linear });
    }
    res.统计.spine = spine.length;
    if (!spine.length) fail('spine', '结构', 'spine 是空的');
    else pass('spine', `${spine.length} 项（正文 ${spine.filter((s) => s.linear !== 'no').length} 项）`);

    // 7) nav（EPUB3）
    const navItem = [...items.values()].find((it) => it.properties.split(/\s+/).includes('nav'));
    let navLinks = 0;
    if (!navItem) fail('nav', '目录', '缺 nav 目录（EPUB3 必需，properties="nav"）');
    else {
      const nb = get(navItem.path);
      if (!nb) fail('nav', '目录', 'nav 文件不存在：' + navItem.href);
      else {
        const html = dec(nb);
        const x = xmlOk(html);
        if (x) fail('nav', '目录', 'nav.xhtml 不是合法 XML：' + x);
        const toc = html.split(/<nav\b[^>]*epub:type\s*=\s*"toc"[^>]*>/i)[1];
        const seg = toc ? toc.split('</nav>')[0] : html;
        navLinks = (seg.match(/<a\b/gi) || []).length;
        const hrefs = [...seg.matchAll(/<a\b[^>]*href\s*=\s*"([^"]+)"/gi)].map((m) => m[1]);
        const broken = hrefs.filter((h) => !has(resolveHref(dirOf(navItem.path), h)));
        if (!navLinks) fail('nav', '目录', 'nav 里一条目录都没有');
        else if (broken.length) fail('nav', '坏链', `${broken.length} 条 nav 链接指向不存在的文件（如 ${broken[0]}）`);
        else pass('nav', navLinks + ' 条目录，链接全通');
      }
    }
    res.统计.目录项 = navLinks;

    // 8) NCX（EPUB2 兼容）
    const ncxItem = [...items.values()].find((it) => it.mediaType === 'application/x-dtbncx+xml' || /\.ncx$/i.test(it.href));
    let ncxPoints = 0;
    if (!ncxItem) warn('NCX', '目录', '缺 NCX（EPUB2 老阅读器会没有目录）');
    else {
      const nb = get(ncxItem.path);
      if (!nb) fail('NCX', '目录', 'NCX 文件不存在：' + ncxItem.href);
      else {
        const s = dec(nb);
        const x = xmlOk(s);
        if (x) fail('NCX', '目录', 'toc.ncx 不是合法 XML：' + x);
        ncxPoints = (s.match(/<navPoint\b/gi) || []).length;
        const broken = [...s.matchAll(/<content\b[^>]*src\s*=\s*"([^"#]+)/gi)]
          .map((m) => m[1]).filter((h) => !has(resolveHref(dirOf(ncxItem.path), h)));
        if (broken.length) fail('NCX', '坏链', `${broken.length} 条 NCX 链接指向不存在的文件（如 ${broken[0]}）`);
        else if (!ncxPoints) fail('NCX', '目录', 'NCX 里一个 navPoint 都没有');
        else pass('NCX', ncxPoints + ' 个节点');
      }
    }
    res.统计.ncx项 = ncxPoints;
    if (navLinks && ncxPoints && navLinks !== ncxPoints) {
      warn('目录一致性', '目录', `nav ${navLinks} 条 / NCX ${ncxPoints} 个，两套目录数目不一致`);
    }

    // 9) 正文 XHTML：合法性 + 非法控制字符 + 空文件
    let checked = 0, badXml = 0, badChar = 0, empty = 0;
    for (const s of spine) {
      if (!/x?html/i.test(s.item.mediaType) && !/\.x?html?$/i.test(s.item.path)) continue;
      if (s.item.properties.includes('nav')) continue;
      const b = get(s.item.path);
      if (!b) continue;
      checked++;
      const txt = dec(b);
      if (!txt.trim()) { empty++; continue; }
      if (XML_BAD.test(txt)) {
        badChar++;
        if (badChar <= 3) fail('正文 XHTML', 'XHTML', '含 XML 非法控制字符：' + s.item.href, s.item.path);
      }
      const x = xmlOk(txt);
      if (x) {
        badXml++;
        if (badXml <= 3) fail('正文 XHTML', 'XHTML', `标签不合法（${s.item.href}）：${x}`, s.item.path);
      }
    }
    if (empty) warn('正文 XHTML', 'XHTML', `有 ${empty} 个正文文件是空的`);
    if (!badXml && !badChar) pass('正文 XHTML', `${checked} 个文件，标签与控制字符都正常`);
    if (badXml > 3) fail('正文 XHTML', 'XHTML', `另有 ${badXml - 3} 个文件标签不合法`);
    if (badChar > 3) fail('正文 XHTML', 'XHTML', `另有 ${badChar - 3} 个文件含非法控制字符`);

    // 10) CSS
    const cssItems = [...items.values()].filter((it) => it.mediaType === 'text/css');
    if (!cssItems.length) warn('CSS', '样式', '没有样式表（阅读器会用默认排版）');
    else {
      const missing = cssItems.filter((it) => !has(it.path));
      if (missing.length) fail('CSS', '坏链', '样式表文件不存在：' + missing[0].href);
      else {
        // @font-face 指向的字体必须存在
        let ffBad = 0;
        for (const it of cssItems) {
          const css = dec(get(it.path));
          for (const m of css.matchAll(/url\(\s*["']?([^"')]+)["']?\s*\)/gi)) {
            const target = resolveHref(dirOf(it.path), m[1]);
            if (!has(target)) {
              ffBad++;
              if (ffBad <= 3) fail('CSS', '坏链', `CSS 引用的文件不存在：${m[1]}（${it.href}）`, target);
            }
          }
        }
        if (!ffBad) pass('CSS', cssItems.length + ' 个样式表，引用全通');
      }
    }

    // 11) 图片 / 12) 字体：魔数要和 media-type 对得上
    const imgs = [...items.values()].filter((it) => /^image\//.test(it.mediaType));
    const fonts = [...items.values()].filter((it) => /^font\/|font-/.test(it.mediaType) || /\.(ttf|otf|woff2?)$/i.test(it.path));
    res.统计.图片 = imgs.length;
    res.统计.字体 = fonts.length;
    let imgBad = 0, fontBad = 0;
    for (const it of imgs) {
      const b = get(it.path);
      if (!b) continue;
      const real = imgMime(b);
      if (!real) { imgBad++; if (imgBad <= 3) fail('图片', '图片', `不是有效图片（${it.href}）`, it.path); }
      else if (real !== it.mediaType && !(real === 'image/jpeg' && it.mediaType === 'image/jpg')) {
        imgBad++;
        if (imgBad <= 3) fail('图片', '图片', `实际是 ${real}，manifest 写的是 ${it.mediaType}（${it.href}）`, it.path);
      }
    }
    if (imgs.length && !imgBad) pass('图片', imgs.length + ' 张，格式与声明一致');
    for (const it of fonts) {
      const b = get(it.path);
      if (!b) continue;
      const real = fontMagic(b);
      const want = /woff2/i.test(it.mediaType + it.path) ? 'font/woff2'
        : /woff/i.test(it.mediaType + it.path) ? 'font/woff' : 'font/ttf';
      if (!real || real !== want) {
        fontBad++;
        if (fontBad <= 3) fail('字体', '字体', `字体文件头不对（${it.href}，声明 ${it.mediaType || want}）`, it.path);
      }
    }
    if (fonts.length && !fontBad) pass('字体', fonts.length + ' 个，文件头正常');

    // 13) 封面
    const coverImg = [...items.values()].find((it) => it.properties.includes('cover-image'));
    const coverMeta = /<meta\b[^>]*name\s*=\s*"cover"[^>]*>/i.test(opf);
    if (!coverImg) warn('封面', '封面', '没有 cover-image（书架里会显示默认样式）');
    else if (!coverMeta) warn('封面', '封面', '有 cover-image 但缺 <meta name="cover">（老阅读器可能认不出）');
    else pass('封面', coverImg.href);

    // 14) 章节数：优先按净书阁的命名数，再和调用方给的期望值对一下
    const chapterFiles = [...files.keys()].filter((n) => /(^|\/)text\/c\d{4}\.xhtml$/i.test(n));
    const volFiles = [...files.keys()].filter((n) => /(^|\/)text\/vol\d+\.xhtml$/i.test(n));
    res.统计.章节 = chapterFiles.length || Math.max(0, navLinks - volFiles.length);
    res.统计.卷 = volFiles.length;
    if (opt.chapters != null && res.统计.章节 !== opt.chapters) {
      warn('章节数', '目录', `成品里数到 ${res.统计.章节} 章，转换结果是 ${opt.chapters} 章`);
    }

    return finish(res);
  }

  function finish(res) {
    const 失败 = res.失败数 || 0;
    const 警告 = res.警告数 || 0;
    res.摘要 = 失败
      ? `发现 ${失败} 个问题${警告 ? `、${警告} 条提醒` : ''}`
      : (警告 ? `通过（${警告} 条提醒）` : '通过');
    return res;
  }

  /** 纯文本报告（落盘用，给人看而不是给程序看） */
  function reportText(res, meta) {
    meta = meta || {};
    const L = [];
    const line = (s) => L.push(s);
    line('净书阁 · 成品结构验收');
    line('='.repeat(46));
    if (meta.file) line('文件　' + meta.file);
    if (meta.time) line('时间　' + meta.time);
    const st = res.统计 || {};
    line(`大小　${st.大小MB || 0} MB　条目 ${st.条目 || 0}`);
    line(`结论　${res.ok ? '✓ ' : '✗ '}${res.摘要}`);
    const bits = [];
    if (st.章节 != null) bits.push('章节 ' + st.章节);
    if (st.卷) bits.push('卷 ' + st.卷);
    if (st.目录项) bits.push('目录项 ' + st.目录项);
    if (st.图片) bits.push('图片 ' + st.图片);
    if (st.字体) bits.push('字体 ' + st.字体);
    if (bits.length) line('统计　' + bits.join(' · '));
    line('');
    line('检查项');
    for (const c of res.检查 || []) {
      const mark = c.结果 === 'pass' ? '✓' : c.结果 === 'warn' ? '!' : '✗';
      line(`  ${mark} ${c.项}${c.说明 ? '　' + c.说明 : ''}`);
    }
    if ((res.问题 || []).length) {
      line('');
      line('问题清单');
      for (const p of res.问题) {
        const tag = p.级 === 'fail' ? '错误' : '提醒';
        line(`  [${tag}] ${p.类}　${p.说明}${p.位置 ? '　（' + p.位置 + '）' : ''}`);
      }
    }
    line('');
    line('— 由净书阁自动生成；验收只读成品，不改动文件。');
    return L.join('\n');
  }

  const api = { verifyEpub, reportText, xmlOk, firstEntry };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.EpubChecker = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
