/* ============================================================================
 * epub-in.js —— 零依赖 EPUB 读取器（浏览器 / Node 通用）
 *
 * 净书阁原本只会读 TXT。这个模块负责把「已经排好版的 EPUB」拆回来：
 *   解压 → 读 container.xml 找 OPF → 读元数据 / manifest / spine
 *        → 读 nav.xhtml（EPUB3）或 toc.ncx（EPUB2）拿目录层级
 *        → 每个正文 XHTML 抽成段落数组
 *        → 还原成引擎/打包器认的 { vols:[{name, chapters:[{num,text,paras}]}] }
 *
 * 关键决定：**不重新跑章节识别**。EPUB 自带目录，重跑引擎只会把结构搞乱
 * （正文里像标题的行会被误切）。只有目录彻底读不出来时才退回「按文件切」。
 *
 * 解压只用 DecompressionStream（Chromium / Node 18+ 都有），不引第三方库。
 * ========================================================================== */
(function (root) {
  'use strict';

  // 图片格式的唯一口径：与写出 / 自检共用 imgfmt.js
  const IF = (typeof require === 'function' && typeof module !== 'undefined')
    ? require('./imgfmt.js') : root.JshImgFmt;

  const TD_UTF8 = new TextDecoder('utf-8', { fatal: false });
  const dec = (u8) => TD_UTF8.decode(u8);

  // ---------------------------------------------------------------- XML 小工具

  function unesc(s) {
    return String(s == null ? '' : s)
      .replace(/&#x([0-9a-fA-F]+);/g, (m, h) => safeChar(parseInt(h, 16)))
      .replace(/&#(\d+);/g, (m, d) => safeChar(parseInt(d, 10)))
      .replace(/&lt;/g, '<').replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"').replace(/&apos;/g, "'")
      .replace(/&nbsp;/g, ' ')
      .replace(/&amp;/g, '&');
  }
  function safeChar(n) {
    try { return Number.isFinite(n) ? String.fromCodePoint(n) : ''; } catch (e) { return ''; }
  }
  // 统一空白：全角空格、换行、制表都算空白，压成一个空格
  function tidy(s) {
    return String(s == null ? '' : s).replace(/[\s\u00a0\u3000]+/g, ' ').trim();
  }
  function attrOf(tag, name) {
    const re = new RegExp(name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '\\s*=\\s*("([^"]*)"|\'([^\']*)\')', 'i');
    const m = re.exec(tag);
    return m ? unesc(m[2] != null ? m[2] : m[3]) : '';
  }
  function firstTagText(xml, tag) {
    const m = new RegExp('<' + tag + '\\b[^>]*>([\\s\\S]*?)</' + tag + '>', 'i').exec(xml);
    return m ? tidy(unesc(m[1].replace(/<[^>]*>/g, ''))) : '';
  }
  function stripTags(s) {
    return unesc(String(s).replace(/<[^>]*>/g, ''));
  }
  function dirOf(p) {
    const i = p.lastIndexOf('/');
    return i < 0 ? '' : p.slice(0, i);
  }
  // 相对路径归一：base 是目录（'' 表示根），p 可带 ../ 和 ./ 和 #frag
  function joinPath(base, p) {
    let frag = '';
    const hash = p.indexOf('#');
    if (hash >= 0) { frag = p.slice(hash + 1); p = p.slice(0, hash); }
    let q = '';
    try { q = decodeURIComponent(p); } catch (e) { q = p; }
    q = q.replace(/\\/g, '/');
    const out = [];
    const all = (q.charAt(0) === '/' ? q.slice(1) : (base ? base + '/' : '') + q).split('/');
    for (const seg of all) {
      if (!seg || seg === '.') continue;
      if (seg === '..') out.pop();
      else out.push(seg);
    }
    return { path: out.join('/'), frag };
  }

  // ---------------------------------------------------------------- ZIP 解压

  // 解压上限：来源不明的 EPUB / DOCX 可以是构造出来的「压缩炸弹」——
  // 几百 KB 的包解出来几 GB，直接把 WebView 撑爆（页面卡死 / 崩溃）。
  // 正常书远到不了这些数：单条最大的是正文 XHTML 或插图，几十 MB 已经离谱。
  // 条目数上限按「分章文件」算：一章一个 xhtml 的长篇（几千章）+ 插图 + 样式，
  // 7135 条是真实见过的合法包，4000 会误伤；上限放到 2 万，真正的炸弹靠字节数拦。
  const LIMIT = {
    entry: 64 * 1024 * 1024,    // 单条解压后 ≤ 64 MB
    total: 256 * 1024 * 1024,   // 全书解压总量 ≤ 256 MB
    count: 20000,               // 条目数 ≤ 20000（ZIP 上限 65535，正常书用不到一半）
    ratio: 1000,                // 压缩比 > 1000:1 当异常
  };

  /**
   * 解压一条，**按实际输出字节数**限流。
   *
   * 为什么不能只看中央目录的 usize：那个数是包自己写的，可以谎报成 100 字节，
   * 实际 DEFLATE 流解出几百 MB —— 旧实现只在解压前比声明值，等于没有闸。
   * 这里边解边累计，一超上限立刻停流并抛错，调用方跳过这一条。
   */
  async function inflateRaw(bytes, cap) {
    if (typeof DecompressionStream === 'undefined') {
      throw new Error('当前环境不支持解压（缺 DecompressionStream），没法读 EPUB');
    }
    const limit = cap > 0 ? cap : LIMIT.entry;
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
    const reader = stream.getReader();
    const parts = [];
    let n = 0;
    try {
      for (;;) {
        const r = await reader.read();
        if (r.done) break;
        const chunk = r.value;
        n += chunk.length;
        if (n > limit) {
          try { await reader.cancel(); } catch (e) { /* 已经断了 */ }
          throw new Error(`实际解压超过 ${mb(limit)}（声明值不可信）`);
        }
        parts.push(chunk);
      }
    } finally {
      try { reader.releaseLock(); } catch (e) { /* 忽略 */ }
    }
    if (parts.length === 1) return parts[0];
    const out = new Uint8Array(n);
    let at = 0;
    for (const p of parts) { out.set(p, at); at += p.length; }
    return out;
  }

  function u16(buf, at) { return buf[at] | (buf[at + 1] << 8); }
  function u32(buf, at) {
    return (buf[at] | (buf[at + 1] << 8) | (buf[at + 2] << 16) | (buf[at + 3] << 24)) >>> 0;
  }
  function mb(n) {
    if (n >= 1048576) return (n / 1048576).toFixed(1) + ' MB';
    if (n >= 1024) return (n / 1024).toFixed(1) + ' KB';
    return n + ' 字节';
  }

  function decodeName(bytes, utf8Flag) {
    if (utf8Flag) return dec(bytes);
    // 老工具写的包可能没打 UTF-8 标记，文件名是 GBK。先试严格 UTF-8，失败再退 GB18030。
    try {
      return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
    } catch (e) {
      try { return new TextDecoder('gb18030').decode(bytes); } catch (e2) { return dec(bytes); }
    }
  }

  /**
   * 解压整个包 → Map(路径 → Uint8Array)。只读中央目录，不依赖命令行工具。
   * @param {Uint8Array} bytes
   * @param {(msg:string)=>void} [warn] 收集「跳过 / 超限」的说明（会进导入告警）
   */
  async function unzip(bytes, warn) {
    const buf = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    if (buf.length < 22 || buf[0] !== 0x50 || buf[1] !== 0x4b) throw new Error('这不是 ZIP/EPUB 文件（文件头不是 PK）');

    // 从尾部往前找 End of Central Directory（注释最多 64K，往回找 70K 足够）
    let eocd = -1;
    const from = Math.max(0, buf.length - 70000);
    for (let i = buf.length - 22; i >= from; i--) {
      if (u32(buf, i) === 0x06054b50) { eocd = i; break; }
    }
    if (eocd < 0) throw new Error('ZIP 结构损坏：找不到中央目录结尾（EOCD）');

    const count = u16(buf, eocd + 10);
    let off = u32(buf, eocd + 16);
    if (count === 0xffff || off === 0xffffffff) {
      throw new Error('这个 EPUB 用了 ZIP64 结构，暂时读不了（可以先解压再重新打包）');
    }
    if (count > LIMIT.count) {
      throw new Error(`压缩包里有 ${count} 个条目，超过上限 ${LIMIT.count} —— 这个包不读（可能是构造出来的压缩炸弹）`);
    }

    const say = (m) => { if (warn) warn(m); };
    const files = new Map();
    let total = 0;
    for (let k = 0; k < count; k++) {
      if (u32(buf, off) !== 0x02014b50) throw new Error('ZIP 中央目录损坏');
      const flag = u16(buf, off + 8);
      const method = u16(buf, off + 10);
      const csize = u32(buf, off + 20);
      const usize = u32(buf, off + 24);
      const nlen = u16(buf, off + 28);
      const elen = u16(buf, off + 30);
      const clen = u16(buf, off + 32);
      const lho = u32(buf, off + 42);
      const name = decodeName(buf.subarray(off + 46, off + 46 + nlen), !!(flag & 0x0800));
      off += 46 + nlen + elen + clen;

      // ZIP64 的单条声明（0xffffffff）：我们本来就不支持，跳过并说明
      if (usize === 0xffffffff || csize === 0xffffffff) {
        say(`${name}：用了 ZIP64 的单条结构，跳过`);
        continue;
      }
      // 下面这些只看「声明值」的判断都只是粗筛：真正的闸在解压时按实际字节数拦。
      if (usize > LIMIT.entry) {
        say(`${name}：声明解压后 ${mb(usize)}，超过单条上限 64 MB，跳过`);
        continue;
      }
      // 压缩包本身就不能比单条上限还大（csize 是实际存在的字节数，不能撒谎）
      if (csize > LIMIT.entry) {
        say(`${name}：压缩数据本身有 ${mb(csize)}，超过单条上限 64 MB，跳过`);
        continue;
      }
      if (csize > 0 && usize / csize > LIMIT.ratio) {
        say(`${name}：压缩比 ${Math.round(usize / csize)}:1（${mb(csize)} → ${mb(usize)}），当异常跳过`);
        continue;
      }
      if (total >= LIMIT.total || (usize > 0 && total + usize > LIMIT.total)) {
        say(`解压总量超过 ${mb(LIMIT.total)}，后面的条目不再解（已解 ${mb(total)}）`);
        break;
      }
      // 这一条最多还能占多少：单条上限与剩余总额度取小，边解边计数
      const cap = Math.min(LIMIT.entry, LIMIT.total - total);

      if (u32(buf, lho) !== 0x04034b50) throw new Error('ZIP 本地文件头损坏：' + name);
      const lnlen = u16(buf, lho + 26);
      const lelen = u16(buf, lho + 28);
      const start = lho + 30 + lnlen + lelen;
      const raw = buf.subarray(start, start + csize);

      try {
        let data;
        if (method === 0) {
          // stored：实际长度就是 csize，与声明的 usize 无关
          if (raw.length > cap) throw new Error(`实际 ${mb(raw.length)}，超过上限 ${mb(cap)}`);
          data = raw;
        } else if (method === 8) {
          data = await inflateRaw(raw, cap);
        } else {
          // 其它压缩方法（bzip2 等）在 EPUB 里不合法，直接跳过
          say(`${name}：用了不认识的压缩方式（method=${method}），跳过`);
          continue;
        }
        files.set(name, data);
        total += data.length;             // 按实际输出计总量，不信声明值
      } catch (e) {
        // 单条坏掉只跳过这一条：整本读失败太狠了，用户至少还能拿到其余章节
        say(`${name}：解压失败，跳过（${e && e.message ? e.message : '数据损坏'}）`);
      }
    }
    return files;
  }

  // ---------------------------------------------------------------- HTML → 段落

  const ANCHOR_A = '\uE000';
  const HEAD_A = '\uE002';
  const HEAD_B = '\uE003';   // 锚点标记的起止（私用区字符，正文里不会出现）
  const ANCHOR_B = '\uE001';
  // 图片标记：先在这个模块里用 E004/E005 临时括起来，收集完字节后换成
  // 「\uE100 + 序号 + \uE101」的占位段（见 makeImageParas）。正文里不会有私用区字符。
  const IMG_A = '\uE004';
  const IMG_B = '\uE005';

  /** 一段文字是不是「图片占位段」。打包器（epub.js）用的是同一个格式。 */
  function isImagePara(s) { return /^\uE100\d+\uE101$/.test(String(s == null ? '' : s)); }

  /**
   * 把一个正文 XHTML 拆成块级段落。
   *
   * 做法：先把 <head>/<script>/<style>/注释 去掉 → 在有 id 的标签后面插锚点标记
   * → <img> 换成独占一行的图片标记 → 块级闭合标签和 <br> 换成换行
   * → 去标签、解实体 → 按行切。
   * 这样既拿到了段落，也记住了「某个 id 落在第几段之前」，章节按锚点切才有依据。
   *
   * baseDir 是这个 XHTML 在包内的目录（用于把 img 的相对路径折算成包内绝对路径）。
   * 不传也不会报错，只是图片块拿不到路径、等于不认图（老调用点仍然可用）。
   */
  function htmlBlocks(html, baseDir) {
    let s = String(html);
    s = s.replace(/<!--[\s\S]*?-->/g, ' ')
      .replace(/<head\b[^>]*>[\s\S]*?<\/head>/gi, ' ')
      .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, ' ')
      .replace(/<style\b[^>]*>[\s\S]*?<\/style>/gi, ' ');

    // 标题文字（第一个 h1/h2/h3），章节名优先用它
    let heading = '';
    const hm = /<h([1-3])\b[^>]*>([\s\S]*?)<\/h\1>/i.exec(s);
    if (hm) heading = tidy(stripTags(hm[2]));

    // 封面页 / 卷页 / 书名页这些「非正文」特征（净书阁自己生成的成品就有）
    const declClass = (/<body\b[^>]*class\s*=\s*"([^"]*)"/i.exec(s) || [])[1] || '';
    const hasImg = /<img\b/i.test(s);

    // 在带 id 的标签后插锚点；同时给 h1–h6 打个「这是标题」的标记（兜底切章要用）
    s = s.replace(/<([a-zA-Z][\w:-]*)\b([^>]*?)>/g, (m, tag, attrs) => {
      const id = attrOf('<' + tag + ' ' + attrs + '>', 'id') || attrOf('<' + tag + ' ' + attrs + '>', 'name');
      const lv = /^h([1-6])$/i.exec(tag);
      return m + (id ? ANCHOR_A + id + ANCHOR_B : '') + (lv ? HEAD_A + lv[1] + HEAD_B : '');
    });

    // 正文插图（T7）：<img> 换成独占一行的标记，之后按标记切出「图片块」。
    // 以前这里什么都不做，stripTags 把 <img> 连字带标签一起吃掉 —— 带图的书转完就是
    // 只剩文字的「洁本」，用户看不出图去哪儿了。标记里只放路径，字节等读完文档再取。
    s = s.replace(/<img\b[^>]*>/gi, (tag) => {
      const src = attrOf(tag, 'src') || attrOf(tag, 'xlink:href') || attrOf(tag, 'data-src') || '';
      return src ? '\n' + IMG_A + src + IMG_B + '\n' : '';
    });

    s = s.replace(/<br\s*\/?>/gi, '\n')
      .replace(/<\/(p|div|h[1-6]|li|tr|blockquote|section|article|dd|dt|pre|figcaption)\s*>/gi, '\n')
      .replace(/<(hr)\b[^>]*>/gi, '\n');

    s = stripTags(s).replace(/\u0000/g, '');
    s = s.replace(/\r\n?/g, '\n');

    const blocks = [];
    let pendingAnchors = [];
    const IMG_RE = new RegExp(IMG_A + '([\\s\\S]*?)' + IMG_B, 'g');
    for (const rawLine of s.split('\n')) {
      // 行内可能夹着锚点 / 标题标记，抽出来
      const anchors = [];
      let level = 0;
      const line = rawLine.replace(/\uE000([^\uE001]*)\uE001/g, (m, id) => { anchors.push(id); return ''; })
        .replace(/\uE002([1-6])\uE003/g, (m, lv) => { level = Number(lv); return ''; });
      if (anchors.length) pendingAnchors = pendingAnchors.concat(anchors);

      // 一行里可能同时有文字和图片（<p>看这张<img/></p>）：按出现顺序交替切，别打乱位置
      const segs = line.split(IMG_RE);
      if (segs.length === 1) {
        const t = tidy(line);
        if (!t) continue;
        blocks.push({ text: t, anchors: pendingAnchors, headingLevel: level || 0 });
        pendingAnchors = [];
        continue;
      }
      for (let k = 0; k < segs.length; k++) {
        if (k % 2 === 1) {
          const src = String(segs[k] || '').trim();     // 路径不能走 tidy：文件名里的空格要留住
          if (!src) continue;
          const j = joinPath(baseDir || '', src);
          blocks.push({ text: '', img: j.path, anchors: pendingAnchors, headingLevel: 0 });
          pendingAnchors = [];
        } else {
          const t = tidy(segs[k]);
          if (!t) continue;
          blocks.push({ text: t, anchors: pendingAnchors, headingLevel: level || 0 });
          pendingAnchors = [];
        }
      }
    }
    // 文档末尾的孤立锚点（后面没有文字）也要能被定位到
    if (pendingAnchors.length) blocks.push({ text: '', anchors: pendingAnchors });

    return { blocks, heading, declClass, hasImg };
  }

  // ---------------------------------------------------------------- 目录解析

  /** EPUB3 nav.xhtml：<nav epub:type="toc"> 里的嵌套 ol/li/a */
  function parseNavHtml(html) {
    let nav = '';
    const re = /<nav\b[^>]*>/gi;
    let m;
    while ((m = re.exec(html))) {
      const tag = m[0];
      const type = attrOf(tag, 'epub:type') || attrOf(tag, 'type') || attrOf(tag, 'role');
      const end = html.indexOf('</nav>', m.index);
      if (end < 0) break;
      if (/toc|doc-toc/i.test(type)) { nav = html.slice(m.index + tag.length, end); break; }
    }
    if (!nav) return [];
    return parseList(nav);
  }

  // 迷你列表解析器：只认 ol/ul/li/a，够用且不依赖 DOM
  function parseList(html) {
    const rootList = [];
    const stack = [{ list: rootList, entry: null }];
    let outer = null;          // 最外层那个 <ol> 的内容才是目录本体
    const re = /<(\/?)(ol|ul|li|a)\b([^>]*)>|([^<]+)/gi;
    let m;
    while ((m = re.exec(html))) {
      const close = m[1] === '/';
      const tag = (m[2] || '').toLowerCase();
      const attrs = m[3] || '';
      const text = m[4];
      const top = stack[stack.length - 1];

      if (!tag) {
        if (text && top.entry && !top.entry.title) top.entry.title = tidy(unesc(text));
        continue;
      }
      if (tag === 'ol' || tag === 'ul') {
        if (!close) stack.push({ list: [], entry: null });
        else if (stack.length > 1) {
          const done = stack.pop();
          // 弹出最外层时，这个列表就是目录本身；不记下来会被根节点吞掉（曾经一条目录都读不出）
          if (stack.length === 1 && !outer) outer = done.list;
          const parent = stack[stack.length - 1];
          if (parent.entry) parent.entry.children = done.list;
        }
        continue;
      }
      if (tag === 'li') {
        if (!close) {
          const e = { title: '', href: '', frag: '', children: [] };
          top.list.push(e);
          top.entry = e;
        }
        continue;
      }
      if (tag === 'a') {
        if (!close) {
          const href = attrOf('<a ' + attrs + '>', 'href');
          if (href && top.entry && !top.entry.href) top.entry.href = href;
        }
        continue;
      }
    }
    return outer || rootList;
  }

  /** EPUB2 toc.ncx：递归 navPoint，取 navLabel/text + content@src */
  function parseNcx(xml) {
    const starts = [];
    const re = /<navPoint\b[^>]*>|<\/navPoint>/gi;
    let m;
    while ((m = re.exec(xml))) starts.push({ at: m.index, end: m.index + m[0].length, close: m[0][1] === '/' });
    if (!starts.length) return [];

    // 配对成树
    const made = [];
    const stack = [];
    for (const s of starts) {
      if (!s.close) {
        const node = { title: '', href: '', frag: '', children: [], inner: [] };
        stack.push({ node, start: s.end });
        made.push(node);
      } else {
        const open = stack.pop();
        if (!open) continue;
        const inner = xml.slice(open.start, s.at);
        const label = /<navLabel\b[^>]*>([\s\S]*?)<\/navLabel>/i.exec(inner);
        open.node.title = label ? tidy(stripTags(label[1])) : '';
        const src = /<content\b[^>]*>/i.exec(inner);
        open.node.href = src ? attrOf(src[0], 'src') : '';
        open.node.inner = inner;
        if (stack.length) stack[stack.length - 1].node.children.push(open.node);
      }
    }
    // 上面的 inner 会包含子 navPoint，标题解析取的是第一个 navLabel，天然是父级自己的
    return made.filter((n) => !isChildOfMade(n, made));
  }

  // parseNcx 里把子节点也 push 进 made 了，这里只留最外层
  function isChildOfMade(node, made) {
    for (const p of made) {
      if (p === node) continue;
      if (p.children.indexOf(node) >= 0) return true;
    }
    return false;
  }

  // ---------------------------------------------------------------- 主流程

  /**
   * readEpub(bytes) → {
   *   title, author, language,
   *   cover: {name, bytes, mime} | null,
   *   vols: [{name, chapters:[{num,text,paras,unnumbered}], chars}],
   *   meta: {opf, spineCount, docs, tocSource, chapters, volumes},
   *   warnings: string[]
   * }
   */
  async function readEpub(bytes, opt) {
    opt = opt || {};
    const warnings = [];
    // 解压阶段被跳过 / 超限的条目也要让用户看见
    const files = await unzip(bytes, (m) => warnings.push(m));
    const byLower = new Map();
    for (const k of files.keys()) byLower.set(k.toLowerCase(), k);
    const get = (p) => {
      if (!p) return null;
      const k = files.has(p) ? p : byLower.get(String(p).toLowerCase());
      return k ? files.get(k) : null;
    };

    // 1) container.xml → OPF 路径
    let opfPath = '';
    const cont = get('META-INF/container.xml');
    if (cont) {
      const cm = /<rootfile\b[^>]*>/i.exec(dec(cont));
      if (cm) opfPath = attrOf(cm[0], 'full-path');
    }
    if (!opfPath) {
      for (const k of files.keys()) { if (/\.opf$/i.test(k)) { opfPath = k; break; } }
      if (opfPath) warnings.push('container.xml 里没写 OPF 路径，按扩展名找到了 ' + opfPath);
    }
    if (!opfPath) throw new Error('这个 EPUB 里找不到 content.opf，可能不是标准 EPUB 文件');
    const opfBytes = get(opfPath);
    if (!opfBytes) throw new Error('EPUB 里缺 OPF 文件：' + opfPath);
    const opf = dec(opfBytes);
    const opfDir = dirOf(opfPath);

    // 2) 元数据
    const title = firstTagText(opf, 'dc:title') || firstTagText(opf, 'title');
    const author = firstTagText(opf, 'dc:creator') || firstTagText(opf, 'creator');
    const language = firstTagText(opf, 'dc:language');

    // 3) manifest
    const manifest = new Map();
    for (const m of opf.matchAll(/<item\b[^>]*>/gi)) {
      const tag = m[0];
      const id = attrOf(tag, 'id');
      const href = attrOf(tag, 'href');
      if (!id || !href) continue;
      const j = joinPath(opfDir, href);
      manifest.set(id, {
        href: j.path, frag: j.frag,
        mediaType: attrOf(tag, 'media-type').toLowerCase(),
        properties: attrOf(tag, 'properties').toLowerCase(),
      });
    }

    // 4) spine（linear="no" 的跳过，通常是封面/目录页）
    const spine = [];
    for (const m of opf.matchAll(/<itemref\b[^>]*>/gi)) {
      const tag = m[0];
      if ((attrOf(tag, 'linear') || '').toLowerCase() === 'no') continue;
      const idref = attrOf(tag, 'idref');
      const item = manifest.get(idref);
      if (item) spine.push(item);
    }
    if (!spine.length) throw new Error('这个 EPUB 的 spine 是空的，读不出正文顺序');

    // 5) 封面：先看 <meta name="cover">，再看 properties="cover-image"，最后按文件名猜
    let cover = null;
    let coverHref = '';
    const coverMeta = /<meta\b[^>]*name\s*=\s*"cover"[^>]*>/i.exec(opf);
    const coverId = coverMeta ? attrOf(coverMeta[0], 'content') : '';
    const coverCands = [];
    if (coverId && manifest.get(coverId)) coverCands.push(manifest.get(coverId));
    for (const it of manifest.values()) if (it.properties.includes('cover-image')) coverCands.push(it);
    for (const it of manifest.values()) if (/^image\//.test(it.mediaType) && /(^|\/)cover[^/]*\.(jpe?g|png|gif)$/i.test(it.href)) coverCands.push(it);
    for (const it of coverCands) {
      const b = get(it.href);
      if (!b || !b.length) continue;
      const mime = imgMime(b, it.mediaType);
      if (!mime) continue;
      cover = { name: 'cover.' + mime.split('/')[1].replace('jpeg', 'jpg'), bytes: b, mime };
      coverHref = it.href;
      break;
    }

    // 6) 目录：EPUB3 nav 优先，EPUB2 ncx 兜底
    let toc = [];
    let tocSource = 'none';
    const navItem = [...manifest.values()].find((it) => it.properties.split(/\s+/).includes('nav'));
    if (navItem) {
      const nb = get(navItem.href);
      if (nb) { toc = parseNavHtml(dec(nb)); if (toc.length) tocSource = 'nav'; }
    }
    if (!toc.length) {
      const ncxItem = [...manifest.values()].find((it) => it.mediaType === 'application/x-dtbncx+xml')
        || [...manifest.values()].find((it) => /\.ncx$/i.test(it.href));
      if (ncxItem) {
        const nb = get(ncxItem.href);
        if (nb) { toc = parseNcx(dec(nb)); if (toc.length) tocSource = 'ncx'; }
      }
    }
    // 目录里的 href 是相对 nav/ncx 自己所在目录的，统一折算成包内绝对路径
    const navBase = tocSource === 'ncx'
      ? dirOf(([...manifest.values()].find((it) => /\.ncx$/i.test(it.href)) || {}).href || '')
      : dirOf((navItem || {}).href || '');
    const fix = (e) => {
      if (!e) return e;
      if (e.href) {
        const j = joinPath(navBase, e.href);
        e.href = j.path;
        if (j.frag) e.frag = e.frag || j.frag;
      }
      for (const c of e.children || []) fix(c);
      return e;
    };
    toc.forEach(fix);

    // 7) 正文：逐个 spine 文档抽段落
    const skipHrefs = new Set();
    if (navItem) skipHrefs.add(navItem.href.toLowerCase());
    for (const it of manifest.values()) {
      if (/application\/x-dtbncx\+xml/.test(it.mediaType) || /\.ncx$/i.test(it.href)) skipHrefs.add(it.href.toLowerCase());
    }

    const docs = [];
    for (const it of spine) {
      if (!/x?html/i.test(it.mediaType) && !/\.x?html?$/i.test(it.href) && !/\.xml$/i.test(it.href)) continue;
      if (skipHrefs.has(it.href.toLowerCase())) continue;
      const b = get(it.href);
      if (!b) { warnings.push('spine 里的文件缺失：' + it.href); continue; }
      const doc = htmlBlocks(dec(b), dirOf(it.href));
      docs.push(Object.assign({ href: it.href }, doc));
    }
    if (!docs.length) throw new Error('EPUB 里没找到可读的正文（spine 里没有 XHTML）');

    // 7b) 正文插图（T7）：把图片块换成占位段，字节收进 images[]。
    // 占位段是普通段落（一串私用区字符），所以章节切分、规则、简繁转换都不必改一行代码。
    const byHref = new Map();
    for (const it of manifest.values()) byHref.set(it.href.toLowerCase(), it);
    const images = collectImages(docs, get, byHref, coverHref, warnings);

    // 8) 组装章节
    const built = toc.length
      ? chaptersFromToc(toc, docs, warnings)
      : chaptersFromDocs(docs, warnings);

    let vols = built.vols.filter((v) => v.chapters.length);
    let chapters = 0;
    for (const v of vols) chapters += v.chapters.length;

    // 8b) 目录不可用时的兜底：目录只给出几章，但正文里同一级标题很多
    //     （Gutenberg 的古籍 EPUB 就是这样：nav 只有一行 License，正文全在一个文件里）
    if (chapters < 5) {
      const alt = chaptersFromHeadings(docs);
      if (alt && alt.length > chapters) {
        vols = [{ name: '', chapters: alt, chars: 0 }];
        chapters = alt.length;
        warnings.push(`目录只给出 ${built.vols.reduce((a, v) => a + v.chapters.length, 0)} 章，` +
          `已按正文标题切出 ${alt.length} 章`);
      }
    }
    if (!chapters) throw new Error('EPUB 读到了文件，但一个章节都没还原出来（目录和正文都是空的？）');

    // 8c) 独立插图页（整页只有一张图、没有文字）不会成为章节，但图不能丢：
    //     挂到它在书里位置最近的前一章末尾。必须在编号之前做 —— 卷字数在下面重算。
    harvestImages(docs, vols, warnings);

    // 编号：默认按顺序 001…；序/楔子/番外这类标记为不编号
    let n = 0;
    for (const v of vols) {
      for (const c of v.chapters) {
        if (isSpecialTitle(c.text)) { c.unnumbered = true; c.num = 0; }
        else c.num = ++n;
        delete c._doc;                 // 只是搬运图片时用的临时线索，不留给外面
      }
      v.chars = v.chapters.reduce((a, c) => a + (c.paras || [])
        .reduce((b, p) => b + (isImagePara(p) ? 0 : p.length), 0), 0);
    }

    const result = {
      title: title || '', author: author || '', language: language || '',
      cover: cover || null,
      images,
      vols,
      meta: {
        opf: opfPath, spineCount: spine.length, docs: docs.length,
        tocSource, chapters, volumes: vols.length, images: images.length,
      },
      warnings,
    };
    if (opt.withToc) result.toc = toc;
    return result;
  }

  function imgMime(b, declared) {
    // SVG / AVIF 也按内容认（以前只信 OPF 声明，等于给「改名的文本」留了口子）。
    // 魔数认不出的一律拒绝；declared 只用来给调用方补充说明，不参与判定。
    void declared;
    return IF.sniff(b);
  }

  /**
   * 正文图片收集（T7）。把 blocks 上的 img 路径换成「图片占位段」，返回去重后的图片表。
   *
   * 占位段格式 \uE100<序号>\uE101，序号指向返回的 images 数组。
   * 用占位段而不是「章 + 段号」的旁挂表，是因为正文段落后面还要过规则、简繁转换、
   * 章节下标切片 —— 只要还是一个普通段落，顺序就自动跟着走，不用维护任何下标。
   */
  function collectImages(docs, get, byHref, coverHref, warnings) {
    const images = [];
    const index = new Map();       // 包内路径（小写）→ images 下标
    let skipped = 0;
    for (const d of docs) {
      for (const b of d.blocks || []) {
        if (!b.img) continue;
        const p = b.img;
        delete b.img;
        if (coverHref && p.toLowerCase() === coverHref.toLowerCase()) { skipped++; continue; }
        let at = index.get(p.toLowerCase());
        if (at == null) {
          const bytes = get(p);
          const declared = (byHref.get(p.toLowerCase()) || {}).mediaType || '';
          const mime = imgMime(bytes, declared);
          if (!mime) { skipped++; continue; }
          at = images.length;
          images.push({ src: p, mime, bytes });
          index.set(p.toLowerCase(), at);
        }
        b.text = '\uE100' + at + '\uE101';
      }
    }
    if (skipped) {
      warnings.push(`正文里有 ${skipped} 处图片没搬过来（文件缺失、格式不认识，或者就是封面）`);
    }
    return images;
  }

  /**
   * 独立插图页兜底（T7）。整页只有图、没有文字的文档按老规矩不单独成章；
   * 但图不能跟着一起消失，所以把它们挂到位置最近的前一章末尾（前面没有章就挂第一章）。
   */
  function harvestImages(docs, vols, warnings) {
    const used = new Set();
    for (const v of vols) {
      for (const c of v.chapters || []) {
        for (const p of c.paras || []) {
          const m = /^\uE100(\d+)\uE101$/.exec(String(p));
          if (m) used.add(Number(m[1]));
        }
      }
    }
    const docAt = new Map();
    docs.forEach((d, i) => docAt.set(String(d.href).toLowerCase(), i));

    // 还没落地的占位段，按文档归堆
    const pending = [];
    docs.forEach((d, di) => {
      const miss = [];
      for (const b of d.blocks || []) {
        const t = String(b.text || '');
        const m = /^\uE100(\d+)\uE101$/.exec(t);
        if (m && !used.has(Number(m[1]))) miss.push(t);
      }
      if (miss.length) pending.push({ di, paras: miss });
    });
    if (!pending.length) return 0;

    const placed = [];
    for (const v of vols) {
      for (const c of v.chapters || []) {
        const di = docAt.get(String(c._doc || '').toLowerCase());
        if (di != null) placed.push({ di, ch: c });
      }
    }
    if (!placed.length) return 0;
    placed.sort((a, b) => a.di - b.di);

    let n = 0;
    for (const p of pending) {
      let target = null;
      for (const it of placed) if (it.di <= p.di) target = it;    // 最近的前一章
      if (!target) target = placed[0];
      target.ch.paras = (target.ch.paras || []).concat(p.paras);
      n += p.paras.length;
    }
    if (n) warnings.push(`${n} 张独立插图页（整页只有图）不单独成章，已并到相邻章节`);
    return n;
  }

  const SPECIAL_RE = /^(?:序|序章|序言|楔子|引子|前言|后记|尾声|番外|完本感言|作者的话|内容简介|作品简介|简介)/;
  function isSpecialTitle(t) { return SPECIAL_RE.test(String(t || '').trim()); }

  /**
   * 章名在正文里通常也是一行（<h1>/<h2> 或被我们压成块的标题行）。
   * 不剥掉的话，重排出来会「标题 + 又一行标题」，Net 书就多一行重复。
   */
  function dropHeadingBlock(paras, rawTitle, heading, cleanTitle) {
    if (!paras.length) return;
    const p0 = paras[0];
    const same = (a, b) => a && b && a.replace(/\s+/g, '') === b.replace(/\s+/g, '');
    if (same(p0, heading) || same(p0, rawTitle) || same(cleanChapterTitle(p0), cleanTitle) ||
        same(cleanChapterTitle(p0), rawTitle)) {
      paras.shift();
    }
  }

  /**
   * 目录里的章名常常自带编号（「001 财富隐藏在报纸里」「第12章 风起」「第十二回 夜奔」）。
   * 净书阁输出时会自己补 001 编号，不剥掉就会变成「001 001 …」或「001 第12章 …」。
   */
  function cleanChapterTitle(t) {
    let s = tidy(t);
    const orig = s;
    s = s.replace(/^\d{1,5}\s*[.、·]?\s+/, '');                                  // 001 标题 / 001. 标题
    s = s.replace(/^第\s*[0-9０-９零〇一二三四五六七八九十百千两]{1,9}\s*[章回节话]\s*[·．.、:：\-—]*\s*/, ''); // 第12章 xxx
    s = s.replace(/^(?:正文|VIP)\s*[:：]?\s*/, '');
    return s.trim() || orig.trim();
  }

  /** 目录可用时的组装：按目录顺序排章，一级带子项当卷 */
  /**
   * 目录不可用时的兜底：正文里同一级标题出现 ≥8 次，就按它切章。
   * 典型场景：Gutenberg 的 EPUB，nav 里只有一行 License，正文全在一个 xhtml 里。
   */
  function chaptersFromHeadings(docs) {
    let best = null;
    for (const d of docs) {
      const counts = new Map();
      for (const b of d.blocks || []) {
        if (!b.headingLevel) continue;
        counts.set(b.headingLevel, (counts.get(b.headingLevel) || 0) + 1);
      }
      for (const [lv, n] of counts) {
        if (n >= 8 && (!best || n > best.n)) best = { doc: d, level: lv, n };
      }
    }
    // 没有标题标记的 Gutenberg 古籍：正文里整行「篇名+第N」（始計第一）
    if (!best) {
      const RE_ANC = /^([^\s。！？；：、]{1,10})第([一二三四五六七八九十百零〇]{1,4})$/;
      for (const d of docs) {
        const marks = [];
        (d.blocks || []).forEach((b, i) => {
          const t = String(b.text || '').trim();
          if (t.length <= 14 && RE_ANC.test(t)) marks.push({ i, text: t });
        });
        if (marks.length < 8) continue;
        const out = [];
        for (let k = 0; k < marks.length; k++) {
          const from = marks[k].i;
          const to = k + 1 < marks.length ? marks[k + 1].i : d.blocks.length;
          const paras = [];
          for (let i = from + 1; i < to; i++) if (d.blocks[i].text) paras.push(d.blocks[i].text);
          if (!paras.length) continue;
          out.push({ num: 0, text: marks[k].text, paras, unnumbered: false });
        }
        if (out.length >= 8) return out;
      }
      return null;
    }
    const all = best.doc.blocks;
    const marks = [];
    all.forEach((b, i) => {
      if (b.headingLevel === best.level && b.text && b.text.length <= 40) marks.push({ i, text: b.text });
    });
    const out = [];
    for (let k = 0; k < marks.length; k++) {
      const from = marks[k].i;
      const to = k + 1 < marks.length ? marks[k + 1].i : all.length;
      const paras = [];
      for (let i = from + 1; i < to; i++) if (all[i].text) paras.push(all[i].text);
      if (!paras.length) continue;
      out.push({ num: 0, text: cleanChapterTitle(marks[k].text) || marks[k].text, paras, unnumbered: false });
    }
    return out.length >= 8 ? out : null;
  }

  function chaptersFromToc(toc, docs, warnings) {
    const docIndex = new Map();
    docs.forEach((d, i) => docIndex.set(d.href.toLowerCase(), i));

    const vols = [];
    const pushVol = (name) => { const v = { name: name || '', chapters: [], chars: 0 }; vols.push(v); return v; };
    let flat = null;   // 没有卷的散章都归这里

    // 没有卷的散章：单独用一个无名卷装，**不进 vols**（进了再 unshift 会变成两卷同一份）。
    const ensureFlat = () => (flat || (flat = { name: '', chapters: [], chars: 0 }));

    // 一条目录项 → 章节。asVolPage=true 表示这条是「卷」本身，卷页不算章。
    const mkChapter = (entry, fallbackTitle, asVolPage) => {
      const rawTitle = tidy(entry.title) || tidy(fallbackTitle) || '';
      const idx = docIndex.get((entry.href || '').toLowerCase());
      if (idx == null) return null;
      const d = docs[idx];
      const paras = sliceDoc(d, entry.frag);
      // 纯图片页 / 空白页：不占章。判据看「有没有真文字」—— 插图占位段不算文字，
      // 否则「插图」这类目录项会凭空多出一章（图片本身由 harvestImages 兜底，不会丢）。
      if (!paras.some((p) => !isImagePara(p))) return null;
      const body = paras.filter((p) => !isImagePara(p)).join('').replace(/\s+/g, '');
      if (asVolPage) {
        // 卷页正文就是「第一卷 安得广厦千万间」这种卷号+卷名，收成章会多出一堆空章
        // （参考成品实测：4 卷多出 4 章）。只有明显带卷首语（> 60 字且不是卷名）才留。
        const t = rawTitle.replace(/\s+/g, '');
        if (body.length < 60 || (t && (body === t || t.indexOf(body) >= 0 || body.indexOf(t) >= 0))) return null;
      }
      const title = cleanChapterTitle(rawTitle) || paras.find((p) => !isImagePara(p)).slice(0, 30);
      dropHeadingBlock(paras, rawTitle, d.heading, title);
      if (!paras.some((p) => !isImagePara(p))) return null;
      return { num: 0, text: title, paras, unnumbered: false, _doc: d.href };
    };

    // 三级目录：章下面再挂一层「节」。节用 #锚点定位，正文仍拼成扁平 paras（字数不变）。
    const attachSectioned = (ch, entry, doc) => {
      const kids = (entry.children || []).filter((c) => c.href);
      if (!kids.length || !doc) return false;
      const all = doc.blocks;
      const marks = kids.map((c) => {
        const frag = c.frag || '';
        const i = frag ? all.findIndex((b) => (b.anchors || []).indexOf(frag) >= 0) : -1;
        return { i, title: tidy(c.title), frag };
      }).filter((m) => m.i >= 0).sort((a, b) => a.i - b.i);
      if (marks.length < 2) return false;

      const startIdx = entry.frag
        ? Math.max(0, all.findIndex((b) => (b.anchors || []).indexOf(entry.frag) >= 0))
        : 0;
      const lead = [];
      for (let i = startIdx; i < marks[0].i; i++) {
        const t = all[i].text;
        if (t) lead.push(t);
      }
      // 块 0 通常是章标题 h1（「001 开端」），别把它当正文留着
      while (lead.length && (lead[0] === ch.text || lead[0] === doc.heading ||
        (ch.text && (lead[0] === String(ch.text).trim() || String(lead[0]).trim() === String(ch.text).trim())))) {
        lead.shift();
      }
      if (lead.length && doc.heading && lead[0] === doc.heading) lead.shift();
      const secs = [];
      marks.forEach((m, k) => {
        const end = k + 1 < marks.length ? marks[k + 1].i : all.length;
        const ps = [];
        for (let i = m.i; i < end; i++) {
          const t = all[i].text;
          if (t) ps.push(t);
        }
        // 第一段就是节标题本身（h2），挪到 sections.text 里，别再算一遍正文
        if (ps.length && (ps[0] === m.title || m.title.indexOf(ps[0]) >= 0 || ps[0].indexOf(m.title) >= 0)) ps.shift();
        if (!ps.length) return;
        secs.push({ text: cleanChapterTitle(m.title) || m.title || ps[0].slice(0, 20), paras: ps });
      });
      if (secs.length < 2) return false;

      ch.sections = secs;
      if (lead.length) ch.lead = lead;
      ch.paras = lead.concat(...secs.map((x) => x.paras));
      ch.chars = ch.paras.reduce((a, x) => a + x.length, 0);
      return true;
    };

    const childrenOf = (entry) => (entry.children || []).filter((child) => child.href || (child.children || []).length);
    const appendEntry = (entry, volume, asVolumePage) => {
      const kids = childrenOf(entry);
      const selfHref = String(entry.href || '').toLowerCase();
      const sectionLike = !!selfHref && kids.length > 0 &&
        kids.every((child) => child.frag && String(child.href || '').toLowerCase() === selfHref);
      const chapter = entry.href ? mkChapter(entry, entry.title, asVolumePage) : null;
      if (chapter) {
        if (kids.length && sectionLike) {
          const idx = docIndex.get(selfHref);
          if (idx != null) attachSectioned(chapter, entry, docs[idx]);
        }
        if (asVolumePage) chapter.unnumbered = true;
        volume.chapters.push(chapter);
      }
      if (sectionLike || (chapter && kids.length && !asVolumePage)) return;
      for (const child of kids) appendEntry(child, volume, false);
    };

    for (const top of toc) {
      const kids = childrenOf(top);
      const selfHref = String(top.href || '').toLowerCase();
      const sectionLike = !!selfHref && kids.length > 0 &&
        kids.every((child) => child.frag && String(child.href || '').toLowerCase() === selfHref);
      if (kids.length && !sectionLike) {
        const volume = pushVol(tidy(top.title));
        appendEntry(top, volume, true);
        if (!volume.chapters.length) vols.pop();
      } else {
        const volume = ensureFlat();
        appendEntry(top, volume, false);
      }
    }

    // 目录里没提到、但正文确实有内容的文档：补在最后一卷末尾，别丢字
    const inToc = new Set();
    const mark = (e) => { if (e.href) inToc.add(e.href.toLowerCase()); (e.children || []).forEach(mark); };
    toc.forEach(mark);
    let orphan = 0;
    for (const d of docs) {
      if (inToc.has(d.href.toLowerCase())) continue;
      const paras = d.blocks.map((b) => b.text).filter(Boolean);
      if (!paras.some((p) => !isImagePara(p))) continue;
      if (paras.filter((p) => !isImagePara(p)).join('').length < 60) continue;      // 封面/书名页碎片，不算
      const v = vols.length ? vols[vols.length - 1] : ensureFlat();
      const head = paras.find((p) => !isImagePara(p)) || '';
      v.chapters.push({ num: 0, text: d.heading || head.slice(0, 30), paras, unnumbered: true, _doc: d.href });
      orphan++;
    }
    if (orphan) warnings.push(`目录里没列出、但正文里有内容的 ${orphan} 个文件，已补在最后（按不编号章处理）`);

    // 有散章时把它放最前面（多数书的「序/前言」在目录第一层且没有卷）
    const out = vols.filter((v) => v.chapters.length);
    if (flat && flat.chapters.length) out.unshift(flat);
    return { vols: dedupe(out) };
  }

  /** 目录读不出来时的组装：一个正文文件 = 一章，标题取 h1/h2/h3 或首行短句 */
  function chaptersFromDocs(docs, warnings) {
    const v = { name: '', chapters: [], chars: 0 };
    for (const d of docs) {
      const paras = d.blocks.map((b) => b.text).filter(Boolean);
      // 整页只有插图（没有文字）的文件不成章，图片由 harvestImages 兜底
      if (!paras.some((p) => !isImagePara(p))) continue;
      const textParas = paras.filter((p) => !isImagePara(p));
      let title = d.heading;
      if (!title && textParas[0] && textParas[0].length <= 40 && !/[。！？，,；;]/.test(textParas[0])) {
        title = textParas[0];
        paras.splice(paras.indexOf(textParas[0]), 1);   // 首行当标题就不要再重复进正文
      }
      if (!title) title = '';
      v.chapters.push({ num: 0, text: title, paras, unnumbered: !title, _doc: d.href });
    }
    if (docs.length > 1) warnings.push('这个 EPUB 没有目录（nav / ncx），已按正文文件顺序切成 ' + v.chapters.length + ' 章');
    return { vols: [v].filter((x) => x.chapters.length) };
  }

  /** 按锚点从文档里切出这一章的段落：从 frag 所在块开始，到下一个锚点为止 */
  function sliceDoc(doc, frag) {
    const all = doc.blocks;
    if (!all.length) return [];
    let start = 0;
    if (frag) {
      const i = all.findIndex((b) => (b.anchors || []).indexOf(frag) >= 0);
      if (i >= 0) start = i;
    }
    let end = all.length;
    for (let i = start + 1; i < all.length; i++) {
      if (all[i].anchors && all[i].anchors.length) { end = i; break; }
    }
    const out = [];
    for (let i = start; i < end; i++) {
      const t = all[i].text;
      if (t) out.push(t);
    }
    return out;
  }

  /** 同一篇文档被目录拆成多章时，sliceDoc 已经分好；这里去掉完全重复的相邻章 */
  function dedupe(vols) {
    for (const v of vols) {
      for (let i = 1; i < v.chapters.length; i++) {
        const a = v.chapters[i - 1], b = v.chapters[i];
        if (a.paras.join('\n') === b.paras.join('\n')) b.paras = [];
      }
      v.chapters = v.chapters.filter((c) => c.paras.length);
    }
    return vols.filter((v) => v.chapters.length);
  }

  const api = { readEpub, unzip, htmlBlocks, parseNavHtml, parseNcx, joinPath, isImagePara, imgMime, LIMIT };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.EpubReader = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
