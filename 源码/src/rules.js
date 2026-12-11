/* ============================================================================
 * rules.js —— 自定义清理规则（浏览器 / Node 通用，零依赖）
 *
 * 和「固定清理项」（去广告 / 分隔线 / 页眉）的关系：
 *   固定项是引擎在切章时顺手做的，有行号、能逐条回退；
 *   这里是自己写的规则，作用在**已经切好的正文段落**上，不碰行号，
 *   所以不会打乱第 3 步的逐行回退。想改标题请等后续版本。
 *
 * 规则：{ name, type:'plain'|'regex', find, replace, flags, crossPara, enabled }
 *   plain  按字面量替换（find 里的正则符号不当特殊字符）
 *   regex  正则替换，flags 里没写 g 也会自动补 g（替换全部）
 *   crossPara 把整章段落用 \n 连起来匹配，再拆回段落（处理跨段广告/分隔线）
 *
 * 顺序：数组顺序即执行顺序，前一条的输出是后一条的输入。
 * ========================================================================== */
(function (root) {
  'use strict';

  const MAX_FIND = 2000;       // 单条 find 上限，防止误贴整章进去
  let seq = 0;

  function uid() {
    seq++;
    return 'r' + Date.now().toString(36) + seq.toString(36);
  }

  /**
   * 粗查「灾难性回溯」骨架（审计 L12）：分组体本身带量词、分组外又套了一个量词，
   * 如 `(a+)+` / `(\w*)*`。JS 正则没法中断执行，只能写之前把它拦下来。
   * 保守起见只认这一种（最典型）结构，`(个|介|分)+` 这类正常写法不受影响。
   */
  function regexRisk(src) {
    const s = String(src);
    const stack = [];
    const bodyOf = (a, b) => {
      let out = '';
      for (let k = a + 1; k < b; k++) {
        const d = s[k];
        if (d === '\\') { k++; continue; }
        if (d === '[') {                       // 字符类整段跳过（里面的 + * 不算量词）
          let m = k + 1;
          while (m < b && s[m] !== ']') { if (s[m] === '\\') m++; m++; }
          k = m;
          continue;
        }
        out += d;
      }
      return out;
    };
    for (let i = 0; i < s.length; i++) {
      const c = s[i];
      if (c === '\\') { i++; continue; }
      if (c === '[') {                         // 顶层字符类整段跳过
        let m = i + 1;
        while (m < s.length && s[m] !== ']') { if (s[m] === '\\') m++; m++; }
        i = m;
        continue;
      }
      if (c === '(') { stack.push(i); continue; }
      if (c !== ')') continue;
      const start = stack.pop();
      if (start == null) continue;
      let j = i + 1;
      while (j < s.length && /\s/.test(s[j])) j++;
      let quant = s[j] === '*' || s[j] === '+';
      if (!quant && s[j] === '{') {
        const m = /^\{\s*\d+\s*,/.exec(s.slice(j));   // {n,} 或 {n,m} 都算量词
        quant = !!m;
      }
      if (!quant) continue;
      if (/[*+]|\{\s*\d+\s*,/.test(bodyOf(start, i))) return true;
    }
    return false;
  }

  /** 把外部来的规则整理成可执行的形式；返回 { rules, errors } */
  function normalizeRules(list) {
    const rules = [];
    const errors = [];
    const arr = Array.isArray(list) ? list : [];
    arr.forEach((raw, i) => {
      const at = `第 ${i + 1} 条`;
      if (!raw || typeof raw !== 'object') { errors.push(`${at}：不是对象`); return; }
      const find = String(raw.find == null ? '' : raw.find);
      if (!find) { errors.push(`${at}：查找内容为空`); return; }
      if (find.length > MAX_FIND) { errors.push(`${at}：查找内容超过 ${MAX_FIND} 字`); return; }
      const type = raw.type === 'regex' ? 'regex' : 'plain';
      let re = null;
      if (type === 'regex') {
        if (regexRisk(find)) {
          errors.push(`${at}：这个正则可能卡死界面（分组里套了 + 或 *，外面又重复），已拒绝 —— 改成分开写两条规则试试`);
          return;
        }
        let flags = String(raw.flags == null ? 'g' : raw.flags).replace(/[^gimsuy]/g, '');
        if (flags.indexOf('g') < 0) flags += 'g';
        try { re = new RegExp(find, flags); }
        catch (e) { errors.push(`${at}：正则写错了 —— ${e.message}`); return; }
      }
      rules.push({
        id: String(raw.id || uid()),
        name: String(raw.name || '').trim() || `规则 ${i + 1}`,
        type,
        find,
        replace: String(raw.replace == null ? '' : raw.replace),
        flags: type === 'regex' ? re.flags : '',
        crossPara: !!raw.crossPara,
        enabled: raw.enabled !== false,
        re,
      });
    });
    return { rules, errors };
  }

  function applyToText(text, rule) {
    const before = text;
    if (rule.type === 'regex') {
      rule.re.lastIndex = 0;
      text = text.replace(rule.re, rule.replace);
    } else {
      // 字面量替换：split/join 比 replaceAll 兼容性好，也不会把 $& 当捕获组
      text = text.split(rule.find).join(rule.replace);
    }
    return { text, hit: text !== before };
  }

  /**
   * 对一章的段落应用规则。
   * 返回 { paras, hits }，hits 是「这条规则改动了多少段/多少次」的粗略计数。
   */
  function applyToParas(paras, rules) {
    const list = (rules || []).filter((r) => r && r.enabled !== false);
    if (!list.length || !paras || !paras.length) return { paras, hits: 0, per: {} };
    let hits = 0;
    const per = {};
    let out = paras.slice();

    for (const rule of list) {
      if (rule.crossPara) {
        // 整章连起来处理：段落用 \n 连接，处理完再拆回（空段丢弃，别留幽灵行）
        const joined = out.join('\n');
        const r = applyToText(joined, rule);
        if (!r.hit) continue;
        const next = r.text.split('\n');
        hits += Math.max(1, next.length ? 1 : 0);
        per[rule.id] = (per[rule.id] || 0) + 1;
        out = next;
      } else {
        let n = 0;
        out = out.map((p) => {
          const r = applyToText(p, rule);
          if (r.hit) n++;
          return r.text;
        });
        if (n) { hits += n; per[rule.id] = (per[rule.id] || 0) + n; }
      }
    }
    // 规则可能把某段整段清空：去掉空段，但保留全空章节的空数组
    out = out.filter((p) => String(p).length > 0);
    return { paras: out, hits, per };
  }

  /** 对整本（vols）应用规则，就地改段落实体，返回统计 */
  function applyToVols(vols, rules) {
    const list = (rules || []).filter((r) => r && r.enabled !== false);
    if (!list.length) return { 条数: 0, 命中: 0, 影响章: 0, per: {} };
    let hits = 0, chapters = 0;
    const per = {};
    for (const v of vols || []) {
      for (const c of v.chapters || []) {
        const r = applyToParas(c.paras || [], list);
        if (r.hits) { chapters++; hits += r.hits; }
        for (const k of Object.keys(r.per)) per[k] = (per[k] || 0) + r.per[k];
        c.paras = r.paras;
        let chars = 0;
        for (const p of c.paras) chars += p.length;
        c.chars = chars;
      }
      v.chars = (v.chapters || []).reduce((a, c) => a + (c.chars || 0), 0);
    }
    return { 条数: list.length, 命中: hits, 影响章: chapters, per };
  }

  // ---------------------------------------------------------------- 导入导出

  const FORMAT = 'jingshuge-rules';
  const VERSION = 1;

  function serializeRules(rules) {
    return JSON.stringify({
      format: FORMAT,
      version: VERSION,
      说明: '净书阁自定义清理规则。type=plain 按字面量替换，regex 按正则；crossPara=true 时整章连起来匹配。',
      rules: (rules || []).map((r) => ({
        name: r.name, type: r.type, find: r.find, replace: r.replace,
        flags: r.flags || '', crossPara: !!r.crossPara, enabled: r.enabled !== false,
      })),
    }, null, 2) + '\n';
  }

  /** 读规则文件：认 {rules:[…]}、裸数组、以及单条对象 */
  function parseRules(text) {
    let data;
    try { data = JSON.parse(String(text).replace(/^\uFEFF/, '')); }
    catch (e) { return { rules: [], errors: ['规则文件不是合法 JSON：' + e.message] }; }
    let list = null;
    if (Array.isArray(data)) list = data;
    else if (data && Array.isArray(data.rules)) list = data.rules;
    else if (data && (data.find != null)) list = [data];
    if (!list) return { rules: [], errors: ['规则文件里没有 rules 数组'] };
    const n = normalizeRules(list);
    if (data && data.format && data.format !== FORMAT) {
      n.errors.push(`规则文件格式是 ${data.format}，不是 ${FORMAT}（仍尝试按通用结构读取）`);
    }
    return n;
  }

  const api = { normalizeRules, applyToParas, applyToVols, serializeRules, parseRules, uid, regexRisk, MAX_FIND };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.JshRules = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
