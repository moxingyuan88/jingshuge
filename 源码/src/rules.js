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
   * 粗查「灾难性回溯」骨架。JS 正则没法中断执行，只能写之前把它拦下来。
   *
   * 认四种结构（外层分组都带量词时才看它的分组体）：
   *   ① 分组体自带量词 —— `(a+)+` / `(\w*)*`
   *   ② 分组里是**前缀重叠**的交替 —— `(a|aa)+` / `(第|第一)+`
   *      （`(个|介|分)+` 这种互不为前缀的正常写法不受影响）
   *   ③ 分组里是 `{n,}` 形式的量词（同 ①）
   *   ④ 分组体里**任意一层嵌套分组**是前缀重叠的交替 —— `((a|aa))+` / `(?:(a|aa))+`
   *      只看外层会漏掉：外层体里没有量词字符，外层自己的分支也不互为前缀。
   *   ⑤ 分组里有**相同分支** —— `(a|a)+`
   *   ⑥ 分组体**能匹配空串**（每轮都能空转）—— `(a?)+` / `(a?){10,}` / `(\w?\d?)+`
   *      （`(a?b)+` 这种每轮必须吃到 b 的不算）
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
    /** 按顶层 | 切开分组体（跳过转义与字符类），返回各分支原文 */
    const altsOf = (a, b) => {
      const out = [];
      let cur = '';
      for (let k = a + 1; k < b; k++) {
        const d = s[k];
        if (d === '\\' && k + 1 < b) { cur += d + s[k + 1]; k++; continue; }
        if (d === '[') {
          let m = k + 1;
          while (m < b && s[m] !== ']') { if (s[m] === '\\') m++; m++; }
          cur += s.slice(k, m + 1);
          k = m;
          continue;
        }
        if (d === '|') { out.push(cur); cur = ''; continue; }
        cur += d;
      }
      out.push(cur);
      return out;
    };
    /** [a, b] 分组体里（含任意层嵌套）所有分组的起止下标 */
    const groupsIn = (a, b) => {
      const out = [];
      for (let k = a + 1; k < b; k++) {
        const d = s[k];
        if (d === '\\') { k++; continue; }
        if (d === '[') {
          let m = k + 1;
          while (m < b && s[m] !== ']') { if (s[m] === '\\') m++; m++; }
          k = m;
          continue;
        }
        if (d !== '(') continue;
        let depth = 0;
        let m = k;
        for (; m < b; m++) {
          const e = s[m];
          if (e === '\\') { m++; continue; }
          if (e === '[') {
            let n = m + 1;
            while (n < b && s[n] !== ']') { if (s[n] === '\\') n++; n++; }
            m = n;
            continue;
          }
          if (e === '(') depth++;
          else if (e === ')') { depth--; if (depth === 0) break; }
        }
        if (m < b) out.push([k, m]);
      }
      return out;
    };
    /** 有没有「一个是另一个的前缀」的分支对 —— 这类交替再套 + 就会指数回溯 */
    const prefixPair = (alts) => {
      // 去掉分组修饰符（?: / ?= / ?! / ?<name>），否则 `(?:x|xy)+` 会被当成两个不相干分支
      const clean = (x) => x.replace(/^\?(?:[:=!]|<[^>]*>)/, '');
      const list = alts.map(clean).filter((x) => x.length);
      for (let i = 0; i < list.length; i++) {
        for (let j = 0; j < list.length; j++) {
          if (i === j) continue;
          if (list[i] === list[j]) return true;                 // 相同分支：(a|a)+ 同样指数回溯
          if (list[i].length < list[j].length && list[j].indexOf(list[i]) === 0) return true;
        }
      }
      return false;
    };
    /** 按顶层 | 切开一段文本（跳过转义、字符类与嵌套分组） */
    const splitTop = (txt) => {
      const out = [];
      let cur = '';
      let depth = 0;
      for (let k = 0; k < txt.length; k++) {
        const d = txt[k];
        if (d === '\\') { cur += d + (txt[k + 1] || ''); k++; continue; }
        if (d === '[') {
          let m = k + 1;
          while (m < txt.length && txt[m] !== ']') { if (txt[m] === '\\') m++; m++; }
          cur += txt.slice(k, m + 1);
          k = m;
          continue;
        }
        if (d === '(') depth++;
        if (d === ')') depth--;
        if (d === '|' && depth === 0) { out.push(cur); cur = ''; continue; }
        cur += d;
      }
      out.push(cur);
      return out;
    };
    /** 一段分支（不含顶层 |）能不能匹配空串：每个原子都「可以为空」才算 */
    const altNullable = (alt) => {
      let k = 0;
      while (k < alt.length) {
        const d = alt[k];
        let j;            // 原子结束后的下标
        let opt = false;  // 这个原子能不能为空
        if (d === '\\') { opt = alt[k + 1] === 'b' || alt[k + 1] === 'B'; j = k + 2; }
        else if (d === '[') {
          let m = k + 1;
          while (m < alt.length && alt[m] !== ']') { if (alt[m] === '\\') m++; m++; }
          j = m + 1;
        } else if (d === '^' || d === '$') { opt = true; j = k + 1; }
        else if (d === '(') {
          let depth = 0;
          let m = k;
          for (; m < alt.length; m++) {
            const e = alt[m];
            if (e === '\\') { m++; continue; }
            if (e === '[') {
              let n = m + 1;
              while (n < alt.length && alt[n] !== ']') { if (alt[n] === '\\') n++; n++; }
              m = n;
              continue;
            }
            if (e === '(') depth++;
            else if (e === ')') { depth--; if (!depth) break; }
          }
          const inner = alt.slice(k + 1, m);
          opt = /^\?(?:=|!|<=|<!)/.test(inner) ||                       // 零宽断言
            splitTop(inner.replace(/^\?(?::|<[^>]*>)/, '')).some(altNullable);
          j = m + 1;
        } else { j = k + 1; }
        const q = alt[j];
        if (q === '*' || q === '?') {
          opt = true;
          j++;
          if (q === '?' && alt[j] === '?') j++;
        }
        else if (q === '+') { j++; }
        else if (q === '{') {
          const mm = /^\{\s*(\d+)\s*(?:,\s*\d*\s*)?\}/.exec(alt.slice(j));
          if (mm) { if (parseInt(mm[1], 10) === 0) opt = true; j += mm[0].length; }
        }
        if (!opt) return false;
        k = j;
      }
      return true;
    };
    /** 分组体能不能匹配空串 —— 可空分组套在量词里 = 每轮都能空转，指数回溯（(a?)+ / (a?){10,}） */
    const nullable = (a, b) => {
      const raw = s.slice(a + 1, b).replace(/^\?(?::|=|!|<=|<!|<[^>]*>)/, '');
      return splitTop(raw).some(altNullable);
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
      if (nullable(start, i)) return true;
      if (/[*+]|\{\s*\d+\s*,/.test(bodyOf(start, i))) return true;
      if (prefixPair(altsOf(start, i))) return true;
      // 嵌套分组里的前缀重叠交替：外层带量词时同样会指数回溯
      for (const [gs, ge] of groupsIn(start, i)) {
        if (prefixPair(altsOf(gs, ge))) return true;
      }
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
          errors.push(`${at}：这个正则可能卡死界面（分组里重复、外面又重复，例如 (a+)+ 或 (a|aa)+；或每轮都能匹配空串，例如 (a?)+），已拒绝 —— 改成分开写两条规则试试`);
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
