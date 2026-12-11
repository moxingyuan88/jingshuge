/* ============================================================================
 * notes_test.mjs —— 章末注（圈码批注）专项验收（T2 新增）
 *
 *   node 验收脚本/notes_test.mjs
 *
 * 这套的密度和 ad_test 一样：**反例比正例多**。
 * 丢字是静默的 —— 漏做一条注只是没排版，错判一条就是把正文里的字删了，
 * 所以每一条「该不动」的情形都单独列一条用例。
 *
 * 分组：
 *   A 注文块识别（该认的 / 不该认的）
 *   B 正文圈码处理（该删的 / 绝不能删的）
 *   C 两个条件必须同时成立（真书里最常见的两种误判来源）
 *   D 端到端 parse（stats / noteCount / 字数变化）
 *   E 成品排版（epub.js：注文块、正文标记、字数不变）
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

// 一章正文（paras）跑一遍 attachNotes，返回改动后的副本
function runNotes(paras, opts) {
  const ch = [{ num: 1, text: 't', paras: paras.slice() }];
  const stat = E.attachNotes(ch, opts);
  return { paras: ch[0].paras, noteCount: ch[0].noteCount, stat };
}

// 造一本书：每章 = 标题 + 若干正文行
function bookText(chapters) {
  const out = [];
  for (const [i, body] of chapters.entries()) {
    out.push('第' + (i + 1) + '章 测试');
    for (const l of body) out.push(l);
    out.push('');
  }
  return out.join('\n');
}
function parseBook(chapters, opts) {
  const lines = bookText(chapters).split('\n');
  const r = E.parse(lines, [{ line: 0, name: '' }], null, opts || {});
  return r;
}

// ---------------------------------------------------------------- A 注文块识别
group('A 注文块识别（findNoteBlock）');
{
  const p = ['他走了进来①。', '她笑了笑②。', '①据《史记》卷二。', '②同上。'];
  const nb = E.findNoteBlock(p);
  ok(!!nb && nb.from === 2 && nb.items.length === 2, '两条注：认出块位与条数', nb && `from=${nb.from} items=${nb.items.length}`);
  ok(nb && nb.items[0].n === 1 && nb.items[1].n === 2, '注号解析成 1 / 2');

  const p3 = ['正文①。', '正文②。', '正文③。', '①甲注。', '②乙注。', '③丙注。'];
  ok(E.findNoteBlock(p3).items.length === 3, '三条注：条数 3');

  ok(E.findNoteBlock(['正文。', '①甲注。', '③丙注。']) === null, '注号跳号（①③）不认');
  ok(E.findNoteBlock(['正文。', '②乙注。', '③丙注。']) === null, '不从①起不认');
  ok(E.findNoteBlock(['正文。', '①甲注。']) === null, '只有一条注不认（太像列表项）');
  ok(E.findNoteBlock(['正文。', '①甲注。', '②乙注。', '后面又有正文了。']) === null, '注文块后面还有正文 → 不是章末注');
  ok(E.findNoteBlock(['正文。', '①.列表一', '②.列表二']) === null, '「①.」列举写法不认');
  ok(E.findNoteBlock(['正文。', '①、列表一', '②、列表二']) === null, '「①、」列举写法不认');
  ok(E.findNoteBlock(['正文。', '①：说明', '②：说明']) === null, '「①：」列举写法不认');
  ok(E.findNoteBlock(['正文。', '①', '②']) === null, '只有圈码没有注文不认');
  ok(E.findNoteBlock(['正文。', '①甲', '②乙']) === null, '注文只有 1 个字不认');
  const sp = E.findNoteBlock(['正文①。', '① 见前注。', '② 同前。']);
  ok(!!sp && sp.items.length === 2, '「① 注文」半角空格也算');
  ok(E.findNoteBlock(['正文。', '⑳甲注。', '㉑乙注。']) === null, '⑳㉑ 不从①起，不认');
  ok(!!E.findNoteBlock(['正文①。', '①甲注。', '②乙注。', '③丙注。', '④丁注。', '⑤戊注。']), '五条注认得');
}
// 注文块识别：注号连续到⑳以上（扩展圈码）
{
  const long = ['正文①。'];
  const marks = '①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳';
  for (const c of marks) long.push(c + '注文内容。');
  const nb = E.findNoteBlock(long);
  ok(!!nb && nb.items.length === 20, '连到⑳共 20 条认得', nb && `items=${nb.items.length}`);
}

// ---------------------------------------------------------------- B 正文圈码
group('B 正文圈码：该删的 / 绝不能删的');
{
  const r1 = runNotes(['他走了进来①。', '①据《史记》卷二。', '②同上。']);
  ok(r1.paras[0] === '他走了进来。', '句末标记删掉', JSON.stringify(r1.paras[0]));
  ok(r1.noteCount === 2, 'noteCount = 2');
  ok(r1.stat.marks === 1, 'marks = 1');

  const r2 = runNotes(['⑦级战士的战斗力③。', '①甲注。', '②乙注。', '③丙注。']);
  ok(r2.noteCount === undefined, '正文里有注号之外的圈码（⑦）→ 整章不动');
  ok(r2.paras[0] === '⑦级战士的战斗力③。', '原文一字不改', JSON.stringify(r2.paras[0]));

  const r3 = runNotes(['他拿出三样东西①钱②枪③刀。', '①甲注。', '②乙注。', '③丙注。']);
  ok(r3.noteCount === undefined, '一段里两个以上圈码（列举）→ 不动');
  ok(r3.paras[0].indexOf('①') >= 0 && r3.paras[0].indexOf('③') >= 0, '列举内容原样保留');

  const r4 = runNotes(['①他先开口。', '①甲注。', '②乙注。']);
  ok(r4.noteCount === undefined, '行首圈码当列表项，不当标记 → 不动');
  ok(r4.paras[0] === '①他先开口。', '行首圈码不删');

  const r5 = runNotes(['正文没有标记。', '①甲注。', '②乙注。']);
  ok(r5.noteCount === undefined, '正文没有圈码 → 不当注文排版');
  ok(r5.paras.length === 3, '段落数不变');

  const r6 = runNotes(['正文①。', '正文①。', '①甲注。', '②乙注。']);
  ok(r6.stat.marks === 2, '同一个注号被引用两次，两处都删');
  ok(r6.noteCount === 2, 'noteCount 仍是注文条数 2');

  const r7 = runNotes(['这句写得好⑨。', '下一段也⑨。']);
  ok(r7.noteCount === undefined && r7.paras[0] === '这句写得好⑨。', '⑨ 当梗用（没有注文块）→ 不动');
}

// ---------------------------------------------------------------- C 两个条件同时成立
group('C 真书里最常见的两种误判来源');
{
  // 《我的细胞监狱》形态：章末整块「①.xxx」系统提示，正文里没有圈码
  const sys = [
    '宿主当前状态如下。',
    '①.【无面者的头颅】升级后，会增加负重需求。',
    '②.请不要尝试收容状态良好的生物。',
    '③.在特殊环境下将无法传送。',
  ];
  const r = runNotes(sys);
  ok(r.noteCount === undefined, '系统提示列表（①. 形式 + 正文无标记）→ 不动');
  ok(r.paras.length === 4, '段落一条不少');

  // 《希灵帝国》形态：正文里 ⑨ 是梗，章末没有注文块
  const meme = ['这个笨蛋果然智商只有⑨。', '所有人都笑了。'];
  const r2 = runNotes(meme);
  ok(r2.paras[0].indexOf('⑨') >= 0, '正文 ⑨ 梗原样保留');

  // 两种形态混在一起：正文 ⑨ 梗 + 章末 ①② 列表
  const mixed = ['这个笨蛋果然智商只有⑨。', '①.提示一', '②.提示二'];
  const r3 = runNotes(mixed);
  ok(r3.noteCount === undefined && r3.paras[0].indexOf('⑨') >= 0, '梗 + 列表混排 → 不动');

  // 「注：」体例本轮不做（没有正文标记可以配对）
  const zh = ['正文。', '注：参见卷一。', '注：同前。'];
  const r4 = runNotes(zh);
  ok(r4.noteCount === undefined, '「注：」体例本轮不做（留 L 清单）');
}

// ---------------------------------------------------------------- D 端到端 parse
group('D 端到端 parse（stats / noteCount / 字数）');
{
  const chapters = [
    ['　　他走了进来①。', '　　她笑了笑②。', '①据《史记》卷二。', '②同上。'],
    ['　　普通的一章，没有任何标记。', '　　第二段。'],
    ['　　第三处引文③。', '①甲注。', '②乙注。', '③丙注。'],
  ];
  const r = parseBook(chapters);
  const chs = r.vols[0].chapters;
  ok(r.stats.notes.chapters === 2, 'stats.notes.chapters = 2', `实得 ${r.stats.notes.chapters}`);
  ok(r.stats.notes.items === 5, 'stats.notes.items = 5', `实得 ${r.stats.notes.items}`);
  ok(r.stats.notes.marks === 3, 'stats.notes.marks = 3', `实得 ${r.stats.notes.marks}`);
  ok(chs[0].noteCount === 2, '第 1 章 noteCount = 2');
  ok(chs[1].noteCount === undefined, '第 2 章无注 → 无 noteCount');
  ok(chs[2].noteCount === 3, '第 3 章 noteCount = 3');
  ok(chs[0].paras[0] === '他走了进来。', '章 1 正文标记已删', JSON.stringify(chs[0].paras[0]));
  ok(chs[0].paras[2] === '①据《史记》卷二。', '注文原样保留在段尾');

  // 关掉开关 = 与旧版逐字一致
  const off = parseBook(chapters, { notes: false });
  ok(off.stats.notes.chapters === 0 && off.vols[0].chapters[0].paras[0] === '他走了进来①。',
    'notes:false 时一个字不动（老行为）');

  // 字数口径：只少了被删的圈码
  const base = parseBook(chapters, { notes: false });
  const sum = (res) => res.vols.reduce((a, v) => a + v.chapters.reduce((x, c) => x + c.paras.reduce((y, p) => y + p.length, 0), 0), 0);
  ok(sum(base) - sum(r) === 3, '字数只少 3（三个圈码）', `实得 ${sum(base) - sum(r)}`);
  ok(base.stats.bodyChars - r.stats.bodyChars === 3, 'stats.bodyChars 同步减 3', `实得 ${base.stats.bodyChars - r.stats.bodyChars}`);
}

// ---------------------------------------------------------------- E 成品排版
group('E 成品排版（epub.js）');
{
  const chapters = [
    ['　　他走了进来①。', '　　她笑了笑②。', '①据《史记》卷二。', '②同上。'],
    ['　　普通的一章，没有任何标记。', '　　第二段。'],
  ];
  const r = parseBook(chapters);
  const book = {
    title: '章末注测试', author: '测试',
    cover: null,
    volumes: r.vols,
  };
  const { entries, report } = await B.buildEpub(book, { renumber: true, withTitlePage: false });

  const read = (name) => {
    const e = entries.find((x) => x.name === 'OEBPS/' + name);
    return e ? new TextDecoder().decode(e.data) : '';
  };
  const c1 = read('text/c0001.xhtml');
  const c2 = read('text/c0002.xhtml');
  ok(c1.indexOf('<div class="notes">') >= 0, '第 1 章出现注文块 div.notes');
  ok(c1.indexOf('①据《史记》卷二。') >= 0, '注文进了注文块');
  ok(c1.indexOf('他走了进来。') >= 0 && c1.indexOf('他走了进来①') < 0, '正文里的标记已不在成品里');
  ok(c2.indexOf('class="notes"') < 0, '没有注的章不出现注文块');
  ok(read('style.css').indexOf('.notes {') >= 0, 'style.css 带了 .notes 样式');
  ok(report.chars === r.vols[0].chapters.reduce((a, c) => a + c.paras.reduce((y, p) => y + p.length, 0), 0),
    '成品字数 = 正文 + 注文（不丢字）', `${report.chars}`);
  ok(report.chapters === 2, '章数不受影响');

  // 段数对不上时不许错排：手工把 noteCount 改大
  const bad = JSON.parse(JSON.stringify(r.vols));
  bad[0].chapters[1].noteCount = 9;
  const r2 = await B.buildEpub({ title: 'x', author: '', cover: null, volumes: bad }, { withTitlePage: false });
  const x2 = new TextDecoder().decode(r2.entries.find((x) => x.name === 'OEBPS/text/c0002.xhtml').data);
  ok(x2.indexOf('class="notes"') < 0, 'noteCount 与段数对不上 → 整章按普通正文排');
  // 最后一段不是①开头也不许切
  const bad2 = JSON.parse(JSON.stringify(r.vols));
  bad2[0].chapters[1].noteCount = 1;
  const r3 = await B.buildEpub({ title: 'x', author: '', cover: null, volumes: bad2 }, { withTitlePage: false });
  const x3 = new TextDecoder().decode(r3.entries.find((x) => x.name === 'OEBPS/text/c0002.xhtml').data);
  ok(x3.indexOf('class="notes"') < 0, '最后一段不是「①」开头 → 不切');
}

console.log('\n' + '─'.repeat(60));
console.log(`通过 ${pass} / 失败 ${fail}（共 ${pass + fail} 项）`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
