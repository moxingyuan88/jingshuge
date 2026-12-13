/* ============================================================================
 * bookflow.js —— 界面与命令行共用的「载入胶水」
 *
 * 为什么有这个文件：
 *   以前同一套规则在两个地方各写一遍 ——
 *   · 源码/src/app.js（界面）
 *   · 源码/tools/lib.mjs（命令行）
 *   名字都一样（autoBounds / guessVolName / isEpubBytes / 解码三行），
 *   改一处忘一处，界面和命令行的行为就会悄悄不一致。
 *   这里收成一份，两边都调这里。**只放纯函数，不碰 DOM、不读写文件。**
 *
 * 加新规则时改这里，不用再去两边同步。
 * ========================================================================== */
(function (root) {
  'use strict';

  /**
   * 认 EPUB：先看扩展名，再看文件头（PK + 前 400 字节里有 epub+zip）。
   * 有些书的扩展名被改成 .txt，只看名字会把一本 EPUB 当乱码 TXT 读。
   * （原 app.js / lib.mjs 各一份，判据完全一样，只是取字符串的方式不同。）
   */
  function isEpubBytes(name, u8) {
    // 扩展名只是提示，**不能拿来免检**：改名成 .epub 的 TXT 会一路走到解包阶段才炸，
    // 报出来的错还看不懂。现在必须先过 ZIP 魔数；`epub+zip` 在头 4 KB 里找不到时，
    // 才退回「是 ZIP + 名字叫 .epub」—— 这种包交给读入器去报「找不到 container.xml」，
    // 比在解包器里抛一个 ENOENT 清楚得多。
    if (!u8 || u8.length < 8) return false;
    if (!(u8[0] === 0x50 && u8[1] === 0x4b)) return false;
    let head = '';
    const n = Math.min(4096, u8.length);
    for (let i = 0; i < n; i++) head += String.fromCharCode(u8[i]);
    if (head.indexOf('epub+zip') >= 0) return true;
    return /\.epub$/i.test(name || '');
  }

  /**
   * TXT 载入三件套：认编码 → 去隐形字符 → 切行。
   * 界面和命令行必须走同一套，否则同一本书两边切出来的行数可能不同。
   * @returns {{encoding:string, text:string, lines:string[]}}
   */
  function readTxt(u8, E) {
    if (!E || !E.decodeBuffer) throw new Error('bookflow.readTxt 需要传入引擎（TxtEngine）');
    const dec = E.decodeBuffer(u8);
    const text = E.stripInvisibles(dec.text);
    return { encoding: dec.encoding, text, lines: text.split('\n') };
  }

  function inferMetadata(fileName, lines, metadata) {
    const header = (lines || []).slice(0, 80).map((line) => String(line || '').trim()).filter(Boolean);
    const field = (names) => {
      const re = new RegExp('^(?:' + names + ')\\s*[:：]\\s*(.+)$', 'i');
      const line = header.find((item) => re.test(item));
      return line ? line.replace(re, '$1').replace(/[《》]/g, '').trim() : '';
    };
    const base = String(fileName || '').replace(/\.(?:txt|epub|docx|doc)$/i, '').trim();
    const authorMatch = /(?:作者|著者|作者名)\s*[:：]\s*([^（）()【】\[\]]+?)(?:\s*[【\[（(].*)?$/.exec(base);
    const wrapped = /[《〈「『【]([^《》〈〉「」『』【】]{1,120})[》〉」』】]/.exec(base);
    const baseTitle = (wrapped ? wrapped[1] : base.replace(/(?:作者|著者|作者名)\s*[:：].*$/, ''))
      .replace(/\s*[（(【\[][^）)】\]]*(?:校对|精校|校订|全本|完本|完整版|完结|更新至|修订版|实体版|校正版)[^）)】\]]*[）)】\]]\s*/gi, ' ')
      .replace(/\s+(?:校对版|精校版|校订版|全本|完本|完整版|完结版|修订版|实体版)$/i, '')
      .replace(/\s+/g, ' ').trim();
    const title = String(metadata && metadata.title || field('书名|书籍名称|作品名称') || baseTitle).trim();
    const author = String(metadata && metadata.author || field('作者|著者|作者名') || (authorMatch && authorMatch[1]) || '').trim();
    return { title: title || base, author };
  }

  function groupEpubChapters(chapters, bounds) {
    const list = Array.isArray(chapters) ? chapters : [];
    const starts = (Array.isArray(bounds) ? bounds : [])
      .filter((bound) => bound && Number.isInteger(bound.line) && bound.line >= 0 && bound.line < list.length)
      .sort((a, b) => a.line - b.line)
      .filter((bound, index, all) => index === 0 || bound.line !== all[index - 1].line);
    if (!starts.length || starts[0].line !== 0) starts.unshift({ line: 0, name: '' });
    return starts.map((bound, index) => {
      const end = index + 1 < starts.length ? starts[index + 1].line : list.length;
      const group = list.slice(bound.line, end);
      const chars = group.reduce((total, chapter) => total + (chapter.chars == null
        ? (chapter.paras || []).reduce((count, para) => count + String(para).length, 0)
        : chapter.chars), 0);
      return { name: String(bound.name || ''), chapters: group, chars };
    }).filter((volume) => volume.chapters.length);
  }

  /**
   * 自动分卷：引擎按章节分布给几段，只有一段就当单卷（卷名留空）。
   * 返回的数组上挂 loose —— 手动卷首要按同一套宽松判定找关键词，
   * 否则宽松书（中文数字顿号那类）一个卷首都设不上。
   */
  function autoBounds(lines, E) {
    const segs = E.detectSegments(lines, { minChapters: 3 });
    const list = segs.length > 1
      ? segs.map((s) => ({ line: s.startLine, name: s.name }))
      : [{ line: 0, name: '' }];
    list.loose = !!segs.loose;
    return list;
  }

  /**
   * 从卷首行往前找独立的卷名行。找不到返回 ''。
   * 实测《重塑千禧年代》只有第 1 卷有（「安得广厦千万间」），其余卷源文件里没有卷名行。
   * 每一道否定都对应过一本真书，别随手放宽。
   */
  function guessVolName(lines, line, E) {
    let seen = 0;
    for (let i = line - 1; i >= 0 && seen < 8; i--) {
      const s = (lines[i] || '').trim();
      if (!s) continue;
      seen++;
      if (E.isSep(s)) continue;
      if (/^[-=_*~·—]{3,}$/.test(s)) continue;
      if (/卷\s*终|卷\s*完|本卷完/.test(s)) continue;              // 卷终标记不是卷名
      if (E.headCandidate(s)) continue;                            // 章节标题不是卷名
      // 上一卷的卷标题 / 作者随笔不是本卷的名字（否则每卷都叫「第X部总结兼请假」）
      if (E.isBogusVolName(s)) continue;
      if (/^第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[卷部篇集]/.test(s)) continue;
      if (/[。！？…]$/.test(s)) continue;                           // 整句正文不是卷名
      if (/^（.*）$|^\(.*\)$/.test(s)) continue;                    // 括号注释
      // 对话、引语不是卷名：「方卓收着劲，斥责道：“你慢点，慢点！”」
      if (/[“”「」『』"]/.test(s)) continue;
      // 书籍元信息不是卷名：单卷书往前找一行，正好会抓到「作者：辰东」
      if (/^(?:作者|著者|译者|编者|校对|书名|原名|来源|字数|总字数|更新|状态|分类|标签|类型|首发|连载|出版|版权|声明)\s*[:：]/.test(s)) continue;
      if (/^(?:内容简介|作品简介|内容概述|作者简介|书籍简介|简介)$/.test(s)) continue;
      // 带逗号的多半是正文句子，不是标题
      if (/[，,]/.test(s)) continue;
      if (s.length <= 24) return s;
    }
    return '';
  }

  /**
   * 把「界面/命令行传来的选项对象」翻译成引擎认的 parse 选项。
   * 三个开关默认开，只有显式传 false 才关 ——
   * 以前 lib.mjs 没转发这三个键，开关写在文档上、实际不生效（v0.6.6 才发现）。
   */
  function parseOpts(opt) {
    opt = opt || {};
    const o = {
      removeAds: opt.removeAds !== false,
      removeSeps: opt.removeSeps !== false,
      joinHeaders: opt.joinHeaders !== false,
    };
    if (opt.notes === false) o.notes = false;
    if (opt.dedupe === false) o.dedupe = false;
    if (opt.verse === false) o.verse = false;
    // DOCX 的 Word 标题样式：传了就交给引擎当章标题；不传则行为与旧版一致
    if (opt.hints && opt.hints.size) o.hints = opt.hints;
    if (opt.keepLines && opt.keepLines.length) o.keepLines = new Set(opt.keepLines);
    if (opt.dropLines && opt.dropLines.length) o.dropLines = new Set(opt.dropLines);
    if (opt.joinLines && opt.joinLines.length) o.joinLines = new Set(opt.joinLines);
    return o;
  }

  const api = { isEpubBytes, readTxt, autoBounds, guessVolName, inferMetadata, groupEpubChapters, parseOpts };

  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  if (root) root.BookFlow = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
