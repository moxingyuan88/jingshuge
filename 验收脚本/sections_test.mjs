/* ============================================================================
 * sections_test.mjs —— 三级目录（卷/章/节）+ 自适应 验收（新增）
 *
 *   node 验收脚本/sections_test.mjs
 *
 * 三层验证：
 *   ① 引擎：认不认「第X节 / 一、xxx / （一）xxx」，短下一段要拒收
 *   ② 打包：自适应什么时候切三级、什么时候老实两级；nav 与 NCX 都要嵌一层
 *   ③ 命令行：--toc-level auto|2|3 与 JSON 的「目录层级」
 * 注意：三级只加目录层级，**章节数不变**（节是章内部的锚点，不单独成文件）。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const E = (await import('../源码/src/engine.js')).default;
const B = (await import('../源码/src/epub.js')).default;
const C = (await import('../源码/src/epub-check.js')).default;

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};

const linesOf = (book) => {
  const out = [];
  book.forEach((ch) => {
    out.push(`第${ch.n}章 ${ch.t}`);
    out.push('这是开头正文，写得长一点，用来通过段落长度检查。');
    (ch.s || []).forEach(([title, body]) => { out.push(title); out.push(body); });
  });
  return out;
};
const volsOf = (n, secs) => [{
  name: '',
  chapters: Array.from({ length: n }, (_, i) => ({
    num: i + 1, text: '章' + (i + 1), paras: ['正文一。'],
    ...(secs ? { sections: secs.map((t) => ({ text: t, paras: ['小节正文，写长一点。'] })) } : {}),
  })),
}];
const fileOf = (built, name) => {
  const e = built.entries.find((x) => x.name === name);
  return e ? new TextDecoder().decode(e.data) : '';
};

console.log('\n【1】引擎：认哪些小节写法');
{
  const lines = linesOf([
    { n: 1, t: '开端', s: [['一、小节甲', '甲的正文写得足够长，不会被当成列表。'], ['二、小节乙', '乙的正文也写得足够长。']] },
    { n: 2, t: '承接', s: [['（一）小节丙', '丙的正文写得足够长。'], ['（二）小节丁', '丁的正文写得足够长。']] },
  ]);
  const r = E.parse(lines, null, null, {});
  const chs = r.vols[0].chapters;
  ok(r.stats.sections === 4, '认出 4 个小节', String(r.stats.sections));
  ok((chs[0].sections || []).length === 2 && chs[0].sections[0].text === '一、小节甲', '一、xxx 收下');
  ok((chs[0].lead || []).length === 1, '章首前言单独留着', String((chs[0].lead || []).length));
  ok((chs[1].sections || []).length === 2, '（一）（二） 都收下');

  // 已知边界：第X节 在顶层仍会被当成「章」（引擎一直这么分，改它风险大）
  const jie = E.parse(['第1章 开端', '开头正文，写长一点通过检查。', '第1节 小节', '正文写得足够长。', '第2节 小节', '正文也足够长。'], null, null, {});
  ok(jie.vols[0].chapters.length >= 2, '第X节 仍按章处理（已知边界）', jie.vols[0].chapters.length + ' 章');

  // 下一段太短 → 不当小节
  const shortNext = ['第1章 开端', '开头正文，写长一点通过检查。', '一、不像小节', '短。', '二、也不像', '短。'];
  const r2 = E.parse(shortNext, null, null, {});
  ok(!r2.vols[0].chapters[0].sections, '下一段太短的「一、xxx」不收（避免误伤列表）');

  // 只有一个小节 → 不收（切了也没意义）
  const oneSec = ['第1章 开端', '开头正文，写长一点通过检查。', '一、只有一节', '这一节的正文写得足够长，能通过检查。'];
  const r3 = E.parse(oneSec, null, null, {});
  ok(!r3.vols[0].chapters[0].sections, '只有一个小节时不切');
}

console.log('\n【2】打包：自适应 / 强制 / 关闭');
{
  const many = volsOf(3, ['一、甲', '二、乙']);
  const a = await B.buildEpub({ title: 'x', volumes: many }, { sections: 'auto' });
  const navA = fileOf(a, 'OEBPS/nav.xhtml');
  ok((navA.match(/<ol>/g) || []).length === 4, 'auto：3 章都带小节 → 切三级（4 个 ol）', String((navA.match(/<ol>/g) || []).length));
  ok((fileOf(a, 'OEBPS/text/c0001.xhtml').match(/<h2 class="section"/g) || []).length === 2, '章内出现 2 个 h2 锚点');
  ok(a.report.sections === 6, '报告小节 6 个', String(a.report.sections));
  ok(navA.includes('c0001.xhtml#s1'), 'nav 链接带 #s1');

  const off = await B.buildEpub({ title: 'x', volumes: many }, { sections: 'off' });
  const navOff = fileOf(off, 'OEBPS/nav.xhtml');
  ok((navOff.match(/<ol>/g) || []).length === 1 && !fileOf(off, 'OEBPS/text/c0001.xhtml').includes('class="section"'), 'off：老老实实两级');

  const one = await B.buildEpub({ title: 'x', volumes: volsOf(3, null) }, { sections: 'auto' });
  ok((fileOf(one, 'OEBPS/nav.xhtml').match(/<ol>/g) || []).length === 1, 'auto：没有小节的书写两级');

  const forced = await B.buildEpub({ title: 'x', volumes: volsOf(3, null) }, { sections: 'on' });
  ok((fileOf(forced, 'OEBPS/nav.xhtml').match(/<ol>/g) || []).length === 1, 'on：没有小节也变不出三级（只是不排斥）');

  // 少数章有小节 → 自适应应该保持两级
  const few = volsOf(10, null);
  few[0].chapters[0].sections = [{ text: '一、甲', paras: ['正文。'] }, { text: '二、乙', paras: ['正文。'] }];
  const fewBuilt = await B.buildEpub({ title: 'x', volumes: few }, { sections: 'auto' });
  ok((fileOf(fewBuilt, 'OEBPS/nav.xhtml').match(/<ol>/g) || []).length === 1, 'auto：10 章里只有 1 章带小节 → 不切三级');
}

console.log('\n【3】目录与 NCX 都要嵌一层，且成品结构合格');
{
  const built = await B.buildEpub({ title: '三级', volumes: volsOf(3, ['一、甲', '二、乙']) }, { sections: 'on' });
  const ncx = fileOf(built, 'OEBPS/toc.ncx');
  ok((ncx.match(/<navPoint/g) || []).length === 9, 'NCX 9 个节点（3 章 + 6 节）', String((ncx.match(/<navPoint/g) || []).length));
  ok(ncx.includes('c0001.xhtml#s1'), 'NCX 的 src 带 #s1');
  const r = await C.verifyEpub(built.bytes, { chapters: 3 });
  ok(r.ok, '三级目录成品结构合格', r.摘要);
  ok(r.统计.目录项 === 9, '目录项数 = 3 + 6', String(r.统计.目录项));
  ok(r.统计.章节 === 3, '章节数仍是 3（节不单独成文件）', String(r.统计.章节));
}

console.log('\n【3b】读回来自动保留三级（不再压平）');
{
  const E = (await import('../源码/src/engine.js')).default;
  const R = (await import('../源码/src/epub-in.js')).default;
  const lines = [];
  for (let ch = 1; ch <= 3; ch++) {
    lines.push(`第${ch}章 标题${ch}`, `第${ch}章的开头正文，写得长一点，用来通过长度检查。`);
    ['一', '二'].forEach((cn, k) => lines.push(`${cn}、小节${k + 1}`, `这是小节${k + 1}的正文内容，写得比较长，确保不被当成列表项。`));
  }
  const r = E.parse(lines, null, null, {});
  const built = await B.buildEpub({ title: '往返', volumes: r.vols }, { sections: 'on' });
  const back = await R.readEpub(built.bytes);
  const secs = back.vols[0].chapters.reduce((a, c) => a + ((c.sections || []).length), 0);
  ok(back.meta.chapters === 3, '章数一致', String(back.meta.chapters));
  ok(secs === 6, '节数一致（6 节）', String(secs));
  ok((back.vols[0].chapters[0].sections || []).map((x) => x.text).join('/') === '一、小节1/二、小节2',
    '节名原样读回', (back.vols[0].chapters[0].sections || []).map((x) => x.text).join('/'));
  const sum = (vs) => vs.reduce((a, v) => a + v.chapters.reduce((x, c) =>
    x + c.paras.reduce((y, p) => y + p.length, 0) + ((c.sections || []).length ? 0 : 0), 0), 0);
  const withTitles = (vs) => vs.reduce((a, v) => a + v.chapters.reduce((x, c) =>
    x + c.paras.reduce((y, p) => y + p.length, 0) + (c.sections || []).reduce((z, s2) => z + s2.text.length, 0), 0), 0);
  ok(withTitles(back.vols) === sum(r.vols), '正文 + 节标题总长与原文一致', `${withTitles(back.vols)} / ${sum(r.vols)}`);
}

console.log('\n【4】命令行 --toc-level');
{
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_sec_'));
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_sec_home_'));
  const env = Object.assign({}, process.env, { JINGSHUGE_HOME: home });
  const cli = path.join(ROOT, '源码', 'tools', 'cli.mjs');
  const txt = path.join(tmp, '带小节.txt');
  fs.writeFileSync(txt, linesOf([
    { n: 1, t: '开端', s: [['一、甲', '甲的正文写得足够长。'], ['二、乙', '乙的正文写得足够长。']] },
    { n: 2, t: '承接', s: [['（一）丙', '丙的正文写得足够长。'], ['（二）丁', '丁的正文写得足够长。']] },
    { n: 3, t: '收束', s: [['一、戊', '戊的正文写得足够长。'], ['二、己', '己的正文写得足够长。']] },
  ]).join('\r\n'), 'utf8');

  const run = (args) => spawnSync(process.execPath, [cli, ...args], { encoding: 'utf8', env });
  const j = (r) => { try { return JSON.parse(r.stdout); } catch (e) { return {}; } };

  const r1 = run([txt, '--out', tmp, '--toc-level', 'auto', '--json', '--quiet', '--no-history']);
  const j1 = j(r1);
  ok(r1.status === 0 && j1.目录层级 === '自适应', 'auto：JSON 标「自适应」', j1.目录层级);
  ok(j1.验收 && j1.验收.统计.目录项 === 9, 'auto：目录项 9（3 章 + 6 节）', String(j1.验收 && j1.验收.统计.目录项));

  const out2 = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_sec2_'));
  const r2 = run([txt, '--out', out2, '--toc-level', '2', '--json', '--quiet', '--no-history']);
  const j2 = j(r2);
  ok(r2.status === 0 && j2.目录层级 === '两级', '--toc-level 2：JSON 标「两级」');
  ok(j2.验收 && j2.验收.统计.目录项 === 3, '两级目录项 3', String(j2.验收 && j2.验收.统计.目录项));

  const r3 = run([txt, '--out', tmp, '--toc-level', '9', '--json', '--quiet']);
  ok(r3.status === 1, '--toc-level 乱写：退出码 1', '实际 ' + r3.status);

  try { fs.rmSync(tmp, { recursive: true, force: true }); fs.rmSync(home, { recursive: true, force: true }); fs.rmSync(out2, { recursive: true, force: true }); } catch (e) { /* 忽略 */ }
}

console.log('\n【4】标点字符类：`，` 与 `（）` 必须留在判据里（42567ca 误删过一次）');
{
  // 42567ca 在「逻辑一行未动」的提交里删掉了 15 处字符类中的 ，和 （），
  // 实测后果之一：`序章，（一）` 会被当成章标题，凭空多切一章。
  const body = ['书名', '', '序章，（一）', '他推开门，屋里没人。', '', '又一段正文，写得长一些，够长了。'];
  for (const loose of [false, true]) {
    const r = E.parse(body, null, null, { loose });
    const vols = r.vols || r.volumes || [];
    const n = vols.reduce((a, v) => a + (v.chapters || []).length, 0);
    ok(n === 0, `「序章，（一）」不当章标题（loose=${loose}）`, `${n} 章`);
  }
  // 全角括号留在「有标点」判据里：否则 `（一）` 这种小节标记会被当成无标点短标题。
  // （`委托（一）` 本身就是 RE_SPECIAL_SEQ 要认的小节标题，不在此列。）
  const r2 = E.parse(['书名', '', '开端（一） 正文', '正文，够长了够长了。'], null, null, { loose: true });
  const v2 = r2.vols || r2.volumes || [];
  ok(v2.every((v) => (v.chapters || []).every((c) => c.text.indexOf('正文') < 0)), '带（）的行不因「无标点」被当成短标题');
}

console.log('\n' + '='.repeat(60));
console.log(`三级目录验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
