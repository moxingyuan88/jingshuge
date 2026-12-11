/* ============================================================================
 * docin.js —— DOCX 读入（T16 之后加的第一个新输入格式，）
 *
 * DOCX 本质是个 zip：正文在 word/document.xml，元数据在 docProps/core.xml。
 * 解压直接复用 epub-in.js 的 unzip（零依赖、零第三方库），这里只做 XML → 段落的翻译。
 *
 * 输出的是「TXT 模型」：{ kind:'txt', text, lines, hints }
 *   · lines 就是引擎要的段落数组（一个 `<w:p>` 一行；段内硬换行再拆）
 *   · hints 是「这些行是 Word 标题样式」的行号集合（0 基）——
 *     引擎收到它就直接当章标题，不靠正则猜。TXT / EPUB 不传，行为不变。
 *
 * 明确不做（与 L15-a 的范围一致）：
 *   · `.doc`（老二进制）→ 只在 formats.js 里给一句中文提示
 *   · 图片 / 批注 / 修订 / 脚注：跳过并计数，在告警里说清楚，不静默吞
 *   · 表格：按段落顺序并入正文（不丢字），计数后告警
 * ========================================================================== */
(function (root) {
  'use strict';

  const MAIN = 'word/document.xml';
  const CORE = 'docProps/core.xml';

  function hasAscii(u8, s) {
    const n = s.length;
    const first = s.charCodeAt(0);
    outer:
    for (let i = 0; i + n <= u8.length; i++) {
      if (u8[i] !== first) continue;
      for (let j = 1; j < n; j++) if (u8[i + j] !== s.charCodeAt(j)) continue outer;
      return true;
    }
    return false;
  }

  /** 认 DOCX：PK 开头 + 包里有 word/document.xml（EPUB 里不会有这个路径） */
  function looksDocx(u8) {
    if (!u8 || u8.length < 4) return false;
    if (!(u8[0] === 0x50 && u8[1] === 0x4b)) return false;
    return hasAscii(u8, MAIN);
  }

  /** 老版 .doc：OLE 复合文档（D0 CF 11 E0） */
  function looksLegacyDoc(u8) {
    return !!u8 && u8.length > 8 && u8[0] === 0xd0 && u8[1] === 0xcf && u8[2] === 0x11 && u8[3] === 0xe0;
  }

  function looksPdf(u8) {
    return !!u8 && u8.length > 4 && u8[0] === 0x25 && u8[1] === 0x50 && u8[2] === 0x44 && u8[3] === 0x46;
  }

  function decodeXml(s) {
    return String(s)
      .replace(/&lt;/g, '<').replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"').replace(/&apos;/g, "'")
      .replace(/&#x([0-9a-fA-F]+);/g, (_, h) => String.fromCodePoint(parseInt(h, 16)))
      .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(Number(d)))
      .replace(/&amp;/g, '&');
  }

  const RE_P = /<w:p(?:\s[^>]*)?\/>|<w:p(?:\s[^>]*)?>([\s\S]*?)<\/w:p>/g;
  const RE_T = /<w:t(?:\s[^>]*)?>([\s\S]*?)<\/w:t>|<w:br\s*\/>|<w:cr\s*\/>|<w:tab\s*\/>/g;
  const RE_STYLE = /<w:pStyle\s+w:val="([^"]*)"/;
  const RE_OUTLINE = /<w:outlineLvl\s+w:val="(\d+)"/;

  /** 这一段是不是标题：Word 的标题样式 / 大纲级别（1、2 级） */
  function isHeading(body) {
    const ms = RE_STYLE.exec(body);
    if (ms) {
      const v = ms[1];
      if (/^Heading\s*[1-6]$/i.test(v)) return true;
      if (/^(标题|Titre|Título|Ttulo)?\s*[1-6]$/i.test(v)) return true;
    }
    const mo = RE_OUTLINE.exec(body);
    if (mo) {
      const lv = Number(mo[1]);
      if (lv >= 0 && lv <= 1) return true;
    }
    return false;
  }

  /** 一段里的文字：`<w:t>` 取文本，`<w:br/>` 当硬换行，`<w:tab/>` 当一个空格 */
  function paraText(body) {
    let out = '';
    RE_T.lastIndex = 0;
    let m;
    while ((m = RE_T.exec(body))) {
      if (m[1] != null) out += decodeXml(m[1]);
      else if (/^<w:tab/.test(m[0])) out += ' ';
      else out += '\n';
    }
    return out;
  }

  function coreMeta(xml) {
    const pick = (tag) => {
      const m = new RegExp('<' + tag + '(?:\\s[^>]*)?>([\\s\\S]*?)<\\/' + tag + '>').exec(xml || '');
      return m ? decodeXml(m[1]).trim() : '';
    };
    return { title: pick('dc:title'), author: pick('dc:creator') };
  }

  /**
   * 读 DOCX。
   * @param {Uint8Array} u8
   * @param {(bytes:Uint8Array)=>Promise<Map<string,Uint8Array>>} unzip  epub-in.js 的解压器
   */
  async function readDocx(u8, unzip) {
    if (!unzip) throw new Error('缺少解压器（epub-in.js），读不了 DOCX');
    // DOCX 和解压器共用同一套上限（审计 M3）：超大 / 可疑条目跳过，但要告诉用户跳了什么
    const skipped = [];
    const files = await unzip(u8, (m) => skipped.push(m));
    if (skipped.length) warnings.push(`解包时跳过 ${skipped.length} 个条目：` + skipped.slice(0, 3).join('；'));
    const main = files.get(MAIN);
    if (!main) throw new Error('这个 .docx 里没有 word/document.xml（可能不是 Word 文档）');

    const xml = new TextDecoder('utf-8').decode(main)
      // 文本框在 mc:Fallback 里有一份重复的，先整块删掉，免得正文出现两遍
      .replace(/<mc:Fallback>[\s\S]*?<\/mc:Fallback>/g, '');

    const lines = [];
    const hints = new Set();
    let paras = 0, headings = 0, tables = 0, images = 0;

    tables = (xml.match(/<w:tbl(?:\s|>)/g) || []).length;
    images = (xml.match(/<w:drawing\b|<w:pict\b/g) || []).length;

    RE_P.lastIndex = 0;
    let m;
    while ((m = RE_P.exec(xml))) {
      paras++;
      const body = m[1] == null ? '' : m[1];
      const head = isHeading(body);
      const text = paraText(body);
      if (!text) {
        // 空段落保留成空行（场景分隔），不参与标题提示
        lines.push('');
        continue;
      }
      const parts = text.split('\n');
      const at = lines.length;
      for (const p of parts) lines.push(p);
      if (head && parts[0].trim()) {
        hints.add(at);
        headings++;
      }
    }

    // 去掉末尾多余空行（Word 文档结尾常见一堆空段）
    while (lines.length && !lines[lines.length - 1].trim()) lines.pop();
    if (hints.has(lines.length)) hints.delete(lines.length);

    if (!lines.length) throw new Error('DOCX 里没有可读的文字（可能整本都是图片或文本框）');

    const warnings = [];
    if (tables) warnings.push(`含 ${tables} 个表格：已按段落顺序并入正文（不丢字，但不保留表格样式）`);
    if (images) warnings.push(`含 ${images} 张图片：暂不搬运，成品里不会出现`);
    let notes = 0;
    const fn = files.get('word/footnotes.xml');
    if (fn) {
      const t = new TextDecoder('utf-8').decode(fn);
      // id = -1 / 0 是分隔符，不是真脚注
      notes = (t.match(/<w:footnote\s+w:id="(?!-1|-0)[^"]*"/g) || []).length;
      if (notes) warnings.push(`含 ${notes} 条脚注：暂不搬运`);
    }

    const core = files.get(CORE) ? coreMeta(new TextDecoder('utf-8').decode(files.get(CORE))) : { title: '', author: '' };

    return {
      kind: 'txt',
      srcType: 'docx',
      encoding: 'DOCX',
      title: core.title,
      author: core.author,
      text: lines.join('\n'),
      lines,
      hints,
      warnings,
      stats: { paras, headings, tables, images, notes },
    };
  }

  const api = { looksDocx, looksLegacyDoc, looksPdf, readDocx };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  if (root) root.DocInput = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
