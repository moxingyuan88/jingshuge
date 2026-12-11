/* ============================================================================
 * dup_test.mjs —— 内容级重复章合并专项验收（T3 新增）
 *
 *   node 验收脚本/dup_test.mjs
 *
 * 这套的口径只有一条：**同卷、相邻、同号、同题、逐段清理后一字不差**。
 * 不做相似度。所以反例几乎全是「差一点点」的情形 —— 差一个字、差一段、跨卷、只有一段。
 *
 * 旧版行为（要记住，别再退回）：源文件把同一章印两遍时，第二遍的标题被当成「页眉」，
 * 正文接进上一章最后一段，成品里出现一长串拼起来的怪段落（既不丢字也不报错）。
 * 现在整块认出来跳过；joins 计数不该再涨。
 * ========================================================================== */
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const E = require('../源码/src/engine.js');
const B = require('../源码/src/epub.js');

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const group = (t) => console.log('\n' + t);

// 造书：[['第1章 开始', ['正文A。','正文B。']], ...]
function lines(list) {
  const out = [];
  for (const [head, body] of list) {
    out.push(head);
    for (const p of body) out.push(p ? '\u3000\u3000' + p : '');
    if (body.length) out.push('');
  }
  return out;
}
function parseList(list, opts) {
  const ls = lines(list);
  const r = E.parse(ls, [{ line: 0, name: '' }], null, opts || {});
  return { r, lines: ls };
}
const chapterCount = (r) => r.vols.reduce((a, v) => a + v.chapters.length, 0);
const charCount = (r) => r.vols.reduce((a, v) => a + v.chapters.reduce((x, c) => x + c.paras.reduce((y, p) => y + p.length, 0), 0), 0);

// ---------------------------------------------------------------- A 判据
group('A 判据（findDupBlocks，只认「一模一样」）');
{
  const A = ['第1章 开始', ['甲段。', '乙段。']];
  const same = ['第1章 开始', ['甲段。', '乙段。']];
  const p = (list) => E.findDupBlocks(lines(list), [{ start: 0, end: lines(list).length }], false, null, null);

  const r1 = p([A, same, ['第2章 下一步', ['丙段。']]]);
  ok(r1.hits.length === 1, '真重复（同号同题同文）→ 命中 1 处', `实得 ${r1.hits.length}`);
  ok(r1.hits[0].num === 1 && r1.hits[0].paras === 2, '命中处记下章号与段数');

  const r2 = p([A, same, same]);
  ok(r2.hits.length === 2, '同一章印三遍 → 命中 2 处', `实得 ${r2.hits.length}`);

  const r3 = p([A, ['第1章 开始', ['甲段。', '丙段。']]]);
  ok(r3.hits.length === 0, '同号同题但正文不同 → 不合并');

  const r4 = p([A, ['第1章 另一个标题', ['甲段。', '乙段。']]]);
  ok(r4.hits.length === 0, '同号同文但标题不同 → 不合并');

  const r5 = p([A, ['第2章 开始', ['甲段。', '乙段。']]]);
  ok(r5.hits.length === 0, '同题同文但章号不同 → 不合并');

  const r6 = p([['第1章 开始', ['只有一段。']], ['第1章 开始', ['只有一段。']]]);
  ok(r6.hits.length === 0, '只有一段正文的「重复」不做（太容易撞）');

  const r7 = p([A, ['楔子', ['甲段。', '乙段。']]]);
  ok(r7.hits.length === 0, '无编号小节（楔子）不参与合并');

  // 中间夹广告 / 分隔线 / 空行：清理后一样 → 仍算重复
  const adBlock = ['第1章 开始', ['甲段。', '乙段。']];
  const ls = lines([A, adBlock]);
  ls.splice(ls.length - 1, 0, '\u3000\u3000请记住本书首发域名：www.example.com', '', '----------');
  const r8 = E.findDupBlocks(ls, [{ start: 0, end: ls.length }], false, null, E.buildAdFreq(ls));
  ok(r8.hits.length === 1, '重复块里夹了广告行/分隔线 → 清理后仍判重复');

  // 跨卷：卷边界内才比
  const ls2 = lines([A, same]);
  const cut = ls2.indexOf('第1章 开始', 1);
  const r9 = E.findDupBlocks(ls2, [{ start: 0, end: cut, name: '卷一' }, { start: cut, end: ls2.length, name: '卷二' }], false, null, null);
  ok(r9.hits.length === 0, '跨卷的两章同号同文 → 不合并（只在卷内比）');
}

// ---------------------------------------------------------------- B 端到端
group('B 端到端 parse（章数 / joins / 字数 / stats）');
{
  const good = ['第1章 开始', ['甲段。', '乙段。']];
  const dup = [good, good, ['第2章 下一步', ['丙段。']]];
  const { r } = parseList(dup);
  ok(chapterCount(r) === 2, '章数 = 2（重复的那一份不出第二个同章）', `实得 ${chapterCount(r)}`);
  ok(r.stats.dup.chapters === 1, 'stats.dup.chapters = 1', `实得 ${r.stats.dup.chapters}`);
  ok(r.stats.dup.chars > 0, 'stats.dup.chars 记下删掉的字数', `实得 ${r.stats.dup.chars}`);
  ok(r.stats.joins === 0, '不再把重复章当页眉接句（joins = 0）', `实得 ${r.stats.joins}`);
  ok(r.vols[0].chapters[0].paras.length === 2, '第 1 章还是两段，没被拼成长段落',
    JSON.stringify(r.vols[0].chapters[0].paras));

  const off = parseList(dup, { dedupe: false }).r;
  ok(chapterCount(off) === 2, 'dedupe:false 章数同样 2（旧版也只有一个编号）');
  ok(off.stats.joins === 1, 'dedupe:false 时退回旧行为：重复章被接句（joins = 1）',
    `实得 ${off.stats.joins}`);
  ok(charCount(off) > charCount(r), '关掉开关会多出重复的字', `${charCount(off)} > ${charCount(r)}`);

  // 页眉（同题但正文继续）绝不能被当重复章吞掉
  const hdr = ['第1章 开始', ['甲段。', '乙段。', '第1章 开始', '承接的正文。']];
  const rh = parseList([hdr]).r;
  ok(rh.stats.dup.chapters === 0, '页码式重复标题（下面接的是新正文）→ 不算重复章');
  ok(rh.stats.joins === 1, '这种情形仍然按页眉接句（joins = 1）', `实得 ${rh.stats.joins}`);

  // 后面的章不受影响
  const { r: r3 } = parseList([good, good, ['第2章 下一步', ['丙段。']], ['第3章 收尾', ['丁段。']]]);
  ok(chapterCount(r3) === 3, '重复块后面的章节照常收下', `实得 ${chapterCount(r3)}`);
  ok(r3.vols[0].chapters[2].text === '收尾', '第 3 章标题正确');
}

// ---------------------------------------------------------------- C 成品
group('C 成品（epub.js）');
{
  const good = ['第1章 开始', ['甲段。', '乙段。']];
  const { r } = parseList([good, good, ['第2章 下一步', ['丙段。']]]);
  const { entries, report } = await B.buildEpub({ title: '重复章测试', author: '', cover: null, volumes: r.vols },
    { renumber: true, withTitlePage: false });
  const read = (n) => {
    const e = entries.find((x) => x.name === 'OEBPS/' + n);
    return e ? new TextDecoder().decode(e.data) : '';
  };
  ok(report.chapters === 2, '成品章数 2', `实得 ${report.chapters}`);
  const c1 = read('text/c0001.xhtml');
  ok((c1.match(/乙段。/g) || []).length === 1, '第 1 章里「乙段。」只出现一次');
  ok(c1.indexOf('乙段。甲段。') < 0, '没有把重复章的正文拼在上一段后面');
  const all = entries.filter((e) => /^OEBPS\/text\/c\d+\.xhtml$/.test(e.name))
    .map((e) => new TextDecoder().decode(e.data)).join('');
  ok((all.match(/甲段。/g) || []).length === 1, '整本成品里「甲段。」只出现一次');
}

console.log('\n' + '─'.repeat(60));
console.log(`通过 ${pass} / 失败 ${fail}（共 ${pass + fail} 项）`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
