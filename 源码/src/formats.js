/* ============================================================================
 * formats.js —— 输入 / 输出格式登记表（T16 · 第四十一棒）
 *
 * 以后加一种格式，只动这里 + 新写一个适配器，主干（app.js / cli.mjs / lib.mjs）不用改：
 *
 *   输入：往 INPUTS 里加一项 { id, label, exts, sniff, read }
 *         · sniff(name, u8, flow) 认不认这本书
 *         · read(u8, ctx) 读出统一的书模型（见下）
 *         · 兜底项写 fallback:true（只能有一个，放在最后）
 *   输出：往 OUTPUTS 里加一项 { id, label, convert }
 *         · convert=true 表示「先出 EPUB，再交给 sidecar 转」
 *
 * 统一的书模型（read 的返回值）：
 *   TXT   { kind:'txt', encoding, text, lines }
 *   EPUB  { kind:'epub', title, author, vols, meta, warnings, images, cover }
 * 新格式只要能映射成这两种之一，界面与命令行就都能直接用。
 * ========================================================================== */
(function (root) {
  'use strict';

  const INPUTS = [
    {
      id: 'epub', label: 'EPUB', exts: ['.epub'],
      sniff: (name, u8, flow) => flow.isEpubBytes(name, u8),
      async read(u8, ctx) {
        if (!ctx.reader || !ctx.reader.readEpub) {
          throw new Error('缺少 epub-in.js，读不了 EPUB（程序没打包完整？）');
        }
        const r = await ctx.reader.readEpub(u8);
        return {
          kind: 'epub',
          title: r.title || '',
          author: r.author || '',
          vols: r.vols || [],
          meta: r.meta || {},
          warnings: r.warnings || [],
          images: r.images || [],
          cover: r.cover || null,
        };
      },
    },
    {
      // DOCX（Word 2007+）：zip 里找 word/document.xml。读入器在 docin.js，
      // 解压复用 epub-in.js 的 unzip，不引第三方库。
      id: 'docx', label: 'DOCX', exts: ['.docx'],
      sniff: (name, u8, flow, doc) => !!(doc && doc.looksDocx(u8)),
      async read(u8, ctx) {
        if (!ctx.doc) throw new Error('缺少 docin.js，读不了 DOCX（程序没打包完整？）');
        return ctx.doc.readDocx(u8, ctx.reader && ctx.reader.unzip);
      },
    },
    {
      // 老版 .doc（OLE 复合文档）：解析不划算，给一句能照做的中文提示
      id: 'doc', label: 'DOC', exts: ['.doc'],
      sniff: (name, u8, flow, doc) => !!(doc && doc.looksLegacyDoc(u8)),
      read() {
        throw new Error('这是旧版 .doc（Word 97-2003），读不了。请在 Word 里「另存为 .docx」再拖进来。');
      },
    },
    {
      // PDF：还没做（L15-b）。先拦住并说清楚，别当乱码 TXT 读进去
      id: 'pdf', label: 'PDF', exts: ['.pdf'],
      sniff: (name, u8, flow, doc) => !!(doc && doc.looksPdf(u8)),
      read() {
        throw new Error('PDF 输入还没做（计划在 L15-b）。可以先用别的工具转成 TXT 或 EPUB。');
      },
    },
    {
      // 兜底：认不出的一律按 TXT 读（与旧行为一致）。
      // 以后再加格式，在它前面插一项 sniff 就行。
      id: 'txt', label: 'TXT', exts: ['.txt', '.text'], fallback: true,
      sniff: () => true,
      read(u8, ctx) {
        const t = ctx.flow.readTxt(u8, ctx.engine);
        return { kind: 'txt', encoding: t.encoding, text: t.text, lines: t.lines };
      },
    },
  ];

  const OUTPUTS = [
    { id: 'epub', label: 'EPUB', convert: false },
    { id: 'azw3', label: 'AZW3', convert: true },
    { id: 'kfx', label: 'KFX', convert: true },
  ];

  const input = (id) => INPUTS.find((x) => x.id === id) || null;
  const output = (id) => OUTPUTS.find((x) => x.id === id) || null;
  const ids = (list) => list.map((x) => x.id);

  /** 认这本书该用哪个适配器：先按顺序问具体格式，最后落到兜底。
   *  doc = docin.js（DOCX / .doc / PDF 的文件头判据），由调用方传进来。 */
  function detect(name, u8, flow, doc) {
    for (const f of INPUTS) {
      if (f.fallback) continue;
      if (f.sniff(name, u8, flow, doc)) return f;
    }
    return INPUTS.find((f) => f.fallback) || INPUTS[INPUTS.length - 1];
  }

  const api = {
    INPUTS, OUTPUTS, input, output, detect,
    inputIds: () => ids(INPUTS),
    outputIds: () => ids(OUTPUTS),
    inputHint: () => ids(INPUTS).join(' / '),
    outputHint: () => ids(OUTPUTS).join(' / '),
    isInput: (id) => !!input(id),
    isOutput: (id) => !!output(id),
  };

  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  if (root) root.BookFormats = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
