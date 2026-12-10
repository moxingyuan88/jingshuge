/* ============================================================================
 * zh-convert.js —— 简繁转换（浏览器 / Node 通用）
 *
 * 做法：单字表打底 + 「逐字转换会出错」的歧义词优先匹配。
 *   - 字表覆盖 2,843 个常用简化字 / 3,602 个繁体字
 *   - 词表是 OpenCC 里跟逐字结果不一致的部分（头发→頭髮、干活→幹活、里面→裡面…）
 *   - 匹配按最长优先，所以「一出门」不会被「一出」抢走
 *
 * 只改文字，不改结构：卷名、章名、正文段落都转，行号/目录/链接不动。
 * 数据来源 OpenCC（Apache-2.0），见 zh-data.js 头部与 NOTICE。
 * ========================================================================== */
(function (root) {
  'use strict';

  const D = (typeof require === 'function') ? require('./zh-data.js') : root.ZhData;
  const TABLES = {};

  function build(dir) {
    const src = D[dir];
    const map = new Map();
    for (let i = 0; i < src.from.length; i++) map.set(src.from[i], src.to[i]);
    const buckets = new Map();
    for (const line of src.phrases.split('\n')) {
      if (!line) continue;
      const at = line.indexOf('=');
      if (at <= 0) continue;
      const k = line.slice(0, at);
      const v = line.slice(at + 1);
      const head = k[0];
      let arr = buckets.get(head);
      if (!arr) { arr = []; buckets.set(head, arr); }
      arr.push([k, v]);
    }
    // 长词优先：先匹配「一出门」再谈「一出」
    for (const arr of buckets.values()) arr.sort((a, b) => b[0].length - a[0].length);
    return { map, buckets };
  }

  function table(dir) {
    if (!TABLES[dir]) TABLES[dir] = build(dir);
    return TABLES[dir];
  }

  // OpenCC 字表偏「古」，几个常见字换回现代繁体写法（台湾/香港日常都用右边这个）
  const FIX_S2T = { '喫': '吃', '麪': '麵', '裏': '裡', '祇': '只' };
  const RE_FIX = /[喫麪裏祇]/g;

  function convertText(text, dir, stat) {
    if (!text) return text;
    const s = String(text);
    if (dir !== 's2t' && dir !== 't2s') return s;
    const { map, buckets } = table(dir);
    let out = '';
    let i = 0;
    while (i < s.length) {
      const c = s[i];
      const arr = buckets.get(c);
      let matched = false;
      if (arr) {
        for (const [k, v] of arr) {
          if (s.startsWith(k, i)) {
            out += v;
            i += k.length;
            matched = true;
            if (stat) stat.词++;
            break;
          }
        }
      }
      if (matched) continue;
      const m = map.get(c);
      if (m) { out += m; if (stat) stat.字++; } else out += c;
      i++;
    }
    if (dir === 's2t') out = out.replace(RE_FIX, (c) => FIX_S2T[c]);
    return out;
  }

  /**
   * 对整本应用：卷名 / 章名 / 正文段落都转。
   * 返回 { 模式, 字, 词, 影响章 }，模式是 's2t' | 't2s' | 'off'
   */
  function convertVols(vols, mode) {
    if (mode !== 's2t' && mode !== 't2s') return { 模式: mode || 'off', 字: 0, 词: 0, 影响章: 0 };
    const stat = { 字: 0, 词: 0 };
    let chapters = 0;
    for (const v of vols || []) {
      if (v.name) v.name = convertText(v.name, mode, stat);
      for (const c of v.chapters || []) {
        const before = (c.paras || []).join('');
        c.text = convertText(c.text || '', mode, stat);
        c.paras = (c.paras || []).map((p) => convertText(p, mode, stat));
        const after = c.paras.join('');
        if (after !== before || c.text) chapters++;
        let chars = 0;
        for (const p of c.paras) chars += p.length;
        c.chars = chars;
      }
      v.chars = (v.chapters || []).reduce((a, c) => a + (c.chars || 0), 0);
    }
    return { 模式: mode, 字: stat.字, 词: stat.词, 影响章: chapters };
  }

  const api = { convertText, convertVols };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.ZhConvert = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
