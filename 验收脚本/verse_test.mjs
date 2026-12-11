/* ============================================================================
 * verse_test.mjs —— 诗词韵文（小做）专项验收（T4 新增）
 *
 *   node 验收脚本/verse_test.mjs
 *
 * 这条是**只换样式、不动字**的功能，所以反例的判据是「不该被当成诗」：
 * 对话、清单、排比、单行短句都不许标成 verse。误判的代价只是多几行居中，
 * 但真书的误判率决定这个功能好不好用 —— 反例照样比正例多。
 *
 * 逐行判据（verseShape）：行首两个全角空格 + ≤24 字 + 无引号/冒号/括注 + 以标点收尾 + 核心字 4~14
 * 成段判据（markVerse）：连续 ≥3 行 + 各行字数相近（±1） + 至少两句以逗号收尾、
 *   整首以句号类收尾；整段都以逗号收尾（末句没抄全）时，四行以上、字数整齐也认。
 * 首尾引号可以剥（吟道：“…”），中间还有引号就是对话，不认。
 *
 * 抽 140 本真书后重写过一次：原来只认「逗号连排」，绝句律诗是「上句逗、下句句」
 * 交替，整首一行都认不出来（《大道争锋》就是 0 命中）；改完 76 行 → 162 行，反例一条没多。
 *
 * E 组（v0.6.6，用户看成品时指出）：诗句内嵌在叙述段里 ——
 * 「…做歌曰：“混沌辟生无贵贱，岂叫神人坐金殿，…”」整段一行、含冒号也含引号，逐行判据全否。
 * `splitInlinePoem` 把这段拆成「叙述 + 诗句两行」（标点不删、字符不改，只挪断行），
 * 判据收得很死：偶数个分句、全是五言或七言**且字数一字不差**、末句句号类收尾、
 * 分句末不带「了/的/吗/呢/吧/啊」、整段不许「你」「我」同时在（那是两人对话）。
 * 实测《大道争锋》：拆出 37 章 84 行，逐条看全是真诗；放行「±1」时那 106 章里有对白混进来。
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

const IND = '\u3000\u3000';
function book(list) {
  const out = [];
  for (const [head, body] of list) {
    out.push(head);
    for (const p of body) out.push(p ? IND + p : '');
    out.push('');
  }
  return out;
}
function parseBook(list, opts) {
  return E.parse(book(list), [{ line: 0, name: '' }], null, opts || {});
}
const flat = (r) => r.vols.reduce((a, v) => a + v.chapters.reduce((x, c) => x + c.paras.reduce((y, p) => y + p.length, 0), 0), 0);
const chapters = (r) => r.vols.reduce((a, v) => a + v.chapters.length, 0);

// ---------------------------------------------------------------- A 逐行判据
group('A 逐行判据（verseIndent / verseLine）');
{
  ok(E.verseLine(IND, '千山鸟飞绝，'), '缩进两格 + 逗号收尾 → 算诗句');
  ok(!E.verseLine('千山鸟飞绝，', '千山鸟飞绝，'), '行首没有缩进 → 不算');
  ok(!E.verseLine('\u3000千山鸟飞绝，', '千山鸟飞绝，'), '只缩进一格 → 不算');
  ok(E.verseLine('  ' + IND, '千山鸟飞绝，'), '半角空格 + 全角空格混着也算缩进');
  ok(!E.verseLine(IND, '这一行明显超过二十四个字了所以不算诗句因为太长了真的非常长'), '超过 24 字 → 不算');
  ok(!E.verseLine(IND, '“千山鸟飞绝，”'), '引号里的对话 → 不算');
  ok(!E.verseLine(IND, '他念道：'), '带冒号的引导句 → 不算');
  ok(!E.verseLine(IND, '算了，'), '核心字不到 4 个 → 不算');
  ok(E.verseIndent(IND, '独钓寒江雪。'), '句号收尾也进候选（等成段判据再定）');
  ok(E.verseTail('独钓寒江雪。') && !E.verseText('独钓寒江雪。'), 'verseTail 只认句号类收尾');
}

// ---------------------------------------------------------------- B 成段判据
group('B 成段判据（markVerse：连续 ≥2 行、字数相近）');
{
  const poem = ['第1章 江雪', ['他念道：', '千山鸟飞绝，', '万径人踪灭，', '孤舟蓑笠翁，', '独钓寒江雪。', '说完就走了。']];
  const r = parseBook([poem]);
  const c = r.vols[0].chapters[0];
  ok(c.verse && c.verse.length === 4, '四句五言 → 四段都标 verse', JSON.stringify(c.verse));
  ok(c.verse[0] === 1, '第一句诗在第 2 段（下标 1）');
  ok(!c.verse.includes(0) && !c.verse.includes(5), '引导句与后面的正文不标');
  ok(r.stats.verse.chapters === 1 && r.stats.verse.lines === 4, 'stats.verse = 1 章 4 行',
    JSON.stringify(r.stats.verse));

  const one = parseBook([['第1章 单句', ['只有一句短诗，', '下面不是诗。']]]);
  ok(!one.vols[0].chapters[0].verse, '只有一行 → 不标（连续 ≥2 行）');

  const diff = parseBook([['第1章 长短', ['一二三四五，', '一二三四五六七八九十，', '一二三四五。']]]);
  ok(!diff.vols[0].chapters[0].verse, '两行字数差太多 → 不标');

  const list = parseBook([['第1章 清单', ['高效工作，注重创新；', '服从领导，思想独立；', '劳逸结合，目标长远。']]]);
  ok(!list.vols[0].chapters[0].verse, '排比清单（都以分号收尾）→ 不标');

  const talk = parseBook([['第1章 对话', ['“你来了，”他说，', '“我等了很久，”她说，']]]);
  ok(!talk.vols[0].chapters[0].verse, '连续两行短对话 → 不标');

  const mid = parseBook([['第1章 章中', ['前面这句正文写得太长，一看就不是诗。', '千山鸟飞绝，', '万径人踪灭。', '孤舟蓑笠翁，', '独钓寒江雪。', '后面这句正文比诗长得多，明显不是诗。']]]);
  ok(JSON.stringify(mid.vols[0].chapters[0].verse) === '[1,2,3,4]', '诗在章中间也能认出来');

  // ---- 抽样后补的：绝句律诗是「上句逗、下句句」交替，只认逗号连排会整首漏掉
  const jueju = parseBook([['第1章 绝句', ['不堕轮回入大千，', '心传一道在人间。', '愿起一剑杀万劫，', '无情换作有情天！']]]);
  ok(JSON.stringify(jueju.vols[0].chapters[0].verse) === '[0,1,2,3]',
    '逗号/句号交替的四句（绝句体）→ 四行全认', JSON.stringify(jueju.vols[0].chapters[0].verse));

  const seven = parseBook([['第1章 七言两联', ['山外寻药磨道心，两洲界中悟真性，', '丹成琉璃金赤果，欲攀远峰参妙行。',
    '西方金鼓聚虎形，东来紫气跃龙吟，', '一朝踢翻金炉鼎，纵起十万八千云！']]]);
  ok(seven.vols[0].chapters[0].verse && seven.vols[0].chapters[0].verse.length === 4,
    '一句里含两个分句（14 字）也认');

  const quoted = parseBook([['第1章 吟道', ['他哈哈一笑，口中吟道：', '“山外寻药磨道心，', '丹成琉璃金赤果，', '西方金鼓聚虎形，', '一朝踢翻金炉鼎！”', '说完就走了很久很久。']]]);
  ok(quoted.vols[0].chapters[0].verse && quoted.vols[0].chapters[0].verse.length === 4,
    '整首被引号包着（吟道：“…”）也认', JSON.stringify(quoted.vols[0].chapters[0].verse));

  const cut = parseBook([['第1章 截断', ['尸山白骨满疆场，', '万死孤城未肯降，', '寄语路人休掩鼻，', '活人不及死人香，']]]);
  ok(cut.vols[0].chapters[0].verse && cut.vols[0].chapters[0].verse.length === 4,
    '整首都以逗号收尾（末句没抄全）→ 四行以上照样认');

  const after = parseBook([['第1章 诗后跟短句', ['千山鸟飞绝，', '万径人踪灭，', '孤舟蓑笠翁，', '独钓寒江雪。', '杀！']]]);
  ok(after.vols[0].chapters[0].verse && after.vols[0].chapters[0].verse.length === 4,
    '诗后面跟一句「杀！」→ 4 行诗不被带坏', JSON.stringify(after.vols[0].chapters[0].verse));

  const tail2 = parseBook([['第1章 尾句', ['千山鸟飞绝，', '万径人踪灭，', '孤舟蓑笠翁，', '独钓寒江雪。', '说完就走了。']]]);
  ok(!(tail2.vols[0].chapters[0].verse || []).includes(4),
    '连着两句都以句号收尾 → 后一句当正文（不标）', JSON.stringify(tail2.vols[0].chapters[0].verse));

  const num = parseBook([['第1章 名单', ['3项芷茗，', '4奚梦琰，', '5齐琪，', '6苏檀儿，']]]);
  ok(!num.vols[0].chapters[0].verse, '行首数字递增的人名名单 → 不标');

  const paren = parseBook([['第1章 境界', ['气田（气沉丹田），', '气脉（气灌经脉），', '气窍（气满全身穴窍），', '法力（法如云雾）。']]]);
  ok(!paren.vols[0].chapters[0].verse, '带括注的名词清单 → 不标');

  const off = parseBook([poem], { verse: false });
  ok(!off.vols[0].chapters[0].verse && off.stats.verse.lines === 0, 'verse:false 一个字不标（老行为）');
}

// ---------------------------------------------------------------- C 端到端
group('C 端到端（字数 / 章数不变）');
{
  const poem = ['第1章 江雪', ['他念道：', '千山鸟飞绝，', '万径人踪灭，', '孤舟蓑笠翁，', '独钓寒江雪。', '说完就走了。']];
  const on = parseBook([poem]);
  const offf = parseBook([poem], { verse: false });
  ok(flat(on) === flat(offf), '字数一字不变', `${flat(on)} vs ${flat(offf)}`);
  ok(chapters(on) === chapters(offf) && chapters(on) === 1, '章数不变');
  ok(JSON.stringify(on.vols[0].chapters[0].paras) === JSON.stringify(offf.vols[0].chapters[0].paras),
    '段落文本一字不差（只多一个 verse 下标数组）');
}

// ---------------------------------------------------------------- D 成品
group('D 成品排版（epub.js）');
{
  const poem = ['第1章 江雪', ['他念道：', '千山鸟飞绝，', '万径人踪灭，', '孤舟蓑笠翁，', '独钓寒江雪。', '说完就走了。']];
  const r = parseBook([poem]);
  const { entries } = await B.buildEpub({ title: '诗词测试', author: '', cover: null, volumes: r.vols },
    { withTitlePage: false });
  const read = (n) => {
    const e = entries.find((x) => x.name === 'OEBPS/' + n);
    return e ? new TextDecoder().decode(e.data) : '';
  };
  const c1 = read('text/c0001.xhtml');
  ok((c1.match(/<p class="verse">/g) || []).length === 4, '成品里有 4 个 p.verse');
  ok(c1.indexOf('<p class="verse">千山鸟飞绝，</p>') >= 0, '诗句段落套上 verse 类');
  // 四行诗（中间没有叙述打断）应该包成**一个**块，而不是四个各自居中的 p
  ok((c1.match(/<div class="verse-block">/g) || []).length === 1, '四行连续诗句包成 1 个 verse-block');
  ok(/<div class="verse-block">\s*<p class="verse">千山鸟飞绝，/.test(c1), '块从第一行诗句开始');
  ok(/独钓寒江雪。<\/p>\s*<\/div>/.test(c1), '块在最后一行诗句结束');
  ok(!/说完就走了。<\/p>\s*<\/div>/.test(c1), '叙述段不在诗块里');
  ok(/<p>他念道：<\/p>\s*<div class="verse-block">/.test(c1), '叙述段后面直接接诗块');
  ok(c1.indexOf('<p>说完就走了。</p>') >= 0, '普通段落还是 <p>');
  ok(read('style.css').indexOf('p.verse') >= 0, 'style.css 带了 p.verse 样式');
  // 对齐方式（实测 2026-12-08 指出引号把行推歪了）：
  // 每行各自居中 → 长短行各居各的，左边缘对不齐。现在改成「块整体居中 + 行内左对齐」。
  ok(/\.verse-block\s*\{[^}]*display:\s*table/.test(read('style.css')), '诗块用 display:table 收缩到最长行');
  ok(/\.verse-block\s*\{[^}]*margin:[^;}]*auto/.test(read('style.css')), '诗块靠 auto margin 整体居中');
  ok(/p\.verse\s*\{[^}]*text-align:\s*left/.test(read('style.css')), '行内左对齐（不再各自居中）');
  ok(/p\.verse\s*\{[^}]*text-align:\s*center/.test(read('style.css')) === false, 'p.verse 里不再留 text-align:center');

  // 关掉之后成品里不许出现 verse
  const r2 = parseBook([poem], { verse: false });
  const b2 = await B.buildEpub({ title: 'x', author: '', cover: null, volumes: r2.vols }, { withTitlePage: false });
  const x2 = new TextDecoder().decode(b2.entries.find((x) => x.name === 'OEBPS/text/c0001.xhtml').data);
  ok(x2.indexOf('class="verse"') < 0, 'verse:false 时成品里没有 verse 类');

  // 中间夹叙述的两处诗：各成一个块，不能串成一个。
  // 注意要配足够长的正文：markVerse 里有「整章短行占比 > 0.32 就当硬换行书、整章不标」的保护，
  // 光靠诗句本身（每行都短）会触发它 —— 真实章节几百行，这个比例不会被顶到。
  const filler = [];
  for (let i = 0; i < 20; i++) {
    filler.push('他沿着山道慢慢往上走，路边是密密匝匝的灌木丛，叶子被雨水打得发亮，脚下的碎石时不时滚落下去，惊起一两只不知名的鸟。');
  }
  const two = ['第1章 两首', [...filler, '他先念道：', '千山鸟飞绝，', '万径人踪灭，', '孤舟蓑笠翁，', '独钓寒江雪。',
    '停了一下。', '又念道：', '空山不见人，', '但闻人语响，', '返景入深林，', '复照青苔上。']];
  const r3 = parseBook([two]);
  const b3 = await B.buildEpub({ title: 'y', author: '', cover: null, volumes: r3.vols }, { withTitlePage: false });
  const x3 = new TextDecoder().decode(b3.entries.find((x) => x.name === 'OEBPS/text/c0001.xhtml').data);
  const n3 = (x3.match(/<div class="verse-block">/g) || []).length;
  ok(n3 === 2, '两处诗各成一个块（实际 ' + n3 + '）');
  ok(/独钓寒江雪。[\s\S]*?<\/div>[\s\S]*?停了一下。[\s\S]*?<div class="verse-block">/.test(x3.replace(/<p class="verse">/g, '')),
    '块之间被叙述段隔开');
  ok((x3.match(/<\/div>/g) || []).length === n3, '开合配对');
}

// ---------------------------------------------------------------- E 内嵌诗句
// 实测 2026-12-08 看成品时指出的漏判：诗句藏在叙述段里 ——
// 「他把袍袖一振，哈哈一笑，在空中向前踏步而走，做歌曰：“混沌辟生无贵贱，…！”」
// 整段一行，含冒号也含引号，逐行判据一律否掉。做法是把这段拆成「叙述 + 诗句几行」，
// 标点一个不删、字符一个不改，只把断行挪到标点后。
group('E 内嵌诗句（做歌曰：“…” 拆段）');
{
  const SEVEN = '混沌辟生无贵贱，岂叫神人坐金殿，若得一口仙灵气，敢上九天争日月！';
  ok((E.poemClauses(SEVEN) || []).length === 4, '四句七言 → 认', JSON.stringify(E.poemClauses(SEVEN)));

  const FIVE = '摩天弄云霭，食气吞仙斋，浩然朔罡风，决荡天门开！';
  ok((E.poemClauses(FIVE) || []).length === 4, '四句五言 → 认');

  ok(!E.poemClauses('却是我误言了，张君说得是，在下今日此来，却是另有一事。'),
    '字数差一个字（6/5/6/6）→ 不认（按 ±1 放行会整段对白被居中）');
  ok(!E.poemClauses('我听你方才言论，似论及栖霞仙子，观你们行途匆匆，又是要往哪里去？'),
    '齐言但「你」「我」都在 → 当对白，不认');
  ok(!E.poemClauses('今日天气真好，万里无云，正适合出门走走，咱们走吧。'),
    '以「了 / 吧」收尾的白话 → 不认');
  ok(!E.poemClauses('我不去，你走吧。'), '只有两个分句 → 不认');
  ok(!E.poemClauses('一二三四五六，七八九十甲乙，丙丁戊己庚辛，壬癸子丑寅卯。'),
    '六个字一句（既非五言也非七言）→ 不认');

  {
    // 省略号是「……」两个字符：早先分句正则只吃一个，拆完会掉一个 …（实测字数差 1）
    const ell = '金殿枯骨黄泥冢，浊酒半杯祭公侯，今朝一觉黄粱梦，只问仙人不问愁……';
    const parts = E.poemClauses(ell);
    ok(parts && parts.length === 4, '以「……」收尾的四句七言 → 认');
    ok(parts && parts.join('') === ell, '分句拼回去与原文一字不差（省略号不掉字）');

    const ch = { paras: ['他慢吞吞地念道：“' + ell + '”'], _v: [false] };
    const marks = E.splitInlinePoem(ch);
    ok(marks && ch.paras.join('') === '他慢吞吞地念道：“' + ell + '”', '拆段后拼回去仍一字不差');
    ok(ch.paras[0] === '他慢吞吞地念道：', '叙述段保留（空白不吞）', JSON.stringify(ch.paras[0]));
    const last = ch.paras[ch.paras.length - 1];
    ok(last.endsWith('……”'), '末行以「……」加收引号结尾', JSON.stringify(last));
  }

  {
    const ch = { paras: ['他把袍袖一振，哈哈一笑，在空中向前踏步而走，做歌曰：“混沌辟生无贵贱，岂叫神人坐金殿，若得一口仙灵气，敢上九天争日月！”'], _v: [false] };
    const marks = E.splitInlinePoem(ch);
    ok(JSON.stringify(marks) === '[1,2]', '拆出 2 行诗句（下标 1、2）', JSON.stringify(marks));
    ok(ch.paras.length === 3, '叙述一段 + 诗句两行 = 3 段', String(ch.paras.length));
    ok(ch.paras.join('') === '他把袍袖一振，哈哈一笑，在空中向前踏步而走，做歌曰：“混沌辟生无贵贱，岂叫神人坐金殿，若得一口仙灵气，敢上九天争日月！”',
      '拼回去与原文一字不差');
    ok(ch.paras[0].slice(-1) === '：', '叙述段以冒号收尾');
    ok(ch.paras[1][0] === '“', '开引号跟着第一行诗句走');
    ok(ch.paras[2].slice(-2) === '！”', '收引号与感叹号跟着末行');
  }

  {
    const talk = { paras: ['他说道：“我不去，你走吧。”'], _v: [false] };
    ok(E.splitInlinePoem(talk) === null && talk.paras.length === 1, '对白段不拆、段数不变');
  }

  // 端到端：整章走通
  const body = '他把袍袖一振，哈哈一笑，在空中向前踏步而走，做歌曰：“混沌辟生无贵贱，岂叫神人坐金殿，若得一口仙灵气，敢上九天争日月！”';
  const on = parseBook([['第1章 做歌', [body]]]);
  const offf = parseBook([['第1章 做歌', [body]]], { verse: false });
  const c = on.vols[0].chapters[0];
  ok(JSON.stringify(c.verse) === '[1,2]', '端到端：整段被拆开并标了 2 行诗', JSON.stringify(c.verse));
  ok(flat(on) === flat(offf), '端到端：字数一字不变', `${flat(on)} vs ${flat(offf)}`);
  ok(c.paras.join('').indexOf('做歌曰：“混沌辟生无贵贱') === 0 || c.paras.join('').includes('做歌曰：“混沌辟生无贵贱'),
    '端到端：拆完文字顺序没乱');

  const b = await B.buildEpub({ title: '内嵌诗', author: '', cover: null, volumes: on.vols }, { withTitlePage: false });
  const x = new TextDecoder().decode(b.entries.find((e) => e.name === 'OEBPS/text/c0001.xhtml').data);
  ok((x.match(/<p class="verse">/g) || []).length === 2, '成品里那两行诗是 p.verse');
  ok(x.indexOf('<p class="verse">“混沌辟生无贵贱') >= 0, '成品里第一行带开引号');
}

console.log('\n' + '─'.repeat(60));
console.log(`通过 ${pass} / 失败 ${fail}（共 ${pass + fail} 项）`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
