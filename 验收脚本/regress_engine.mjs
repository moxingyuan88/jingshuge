/* 引擎回归：20 本真书，章数卷数必须与基线表一致（语料位置见 `_corpus.mjs`）。
 * 改过 源码/src/engine.js 之后必须跑这个。
 *
 *   node 验收脚本/regress_engine.mjs
 *
 * 复刻的是界面（app-load/app-vol）的载入流程：解码 → 去隐形字符 → detectSegments → parse → splitSpecial。
 * 两种模式都跑：不带行号集合（老行为）、带三个空集合（界面实际走的路径）。
 */
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { BASELINE_DIR as CORPUS_BASELINE_DIR, needDir } from './_corpus.mjs';

const require = createRequire(import.meta.url);
const E = require('../源码/src/engine.js');

const DIR = needDir(CORPUS_BASELINE_DIR, '20 本引擎基线的目录（JSH_BASELINE_DIR / baselineDir）');

// 交付基线表：[书名关键词, 卷, 章]
const BASE = [
  ['一世之尊', 8, 1410],
  ['亏成首富从游戏开始', 2, 1677],
  ['信息全知者', 1, 1033],
  ['剑徒之路', 1, 2339],
  ['剑道独尊', 1, 1486],
  ['大道争锋', 9, 2352],
  ['完美世界', 1, 2018],
  ['希灵帝国', 2, 1660],
  ['我加载了恋爱游戏', 1, 360],
  ['文艺时代', 1, 828],
  ['神国之上', 6, 483],
  ['突然成仙了怎么办', 3, 889],
  ['苍青之剑', 8, 868],
  ['遮天', 1, 1821],
  ['重燃', 5, 755],
  ['重生之大涅槃', 7, 735],
  ['重生之官路商途', 1, 1209],
  ['重生野性时代', 3, 735],
  ['问道红尘', 13, 1172],
  ['黎明之剑', 4, 1596],
];

function run(file, opts) {
  const u8 = new Uint8Array(fs.readFileSync(file));
  const dec = E.decodeBuffer(u8);
  const text = E.stripInvisibles(dec.text);
  const lines = text.split('\n');
  const segs = E.detectSegments(lines, { minChapters: 3 });
  const bounds = segs.length > 1
    ? segs.map((s) => ({ line: s.startLine, name: s.name }))
    : [{ line: 0, name: '' }];
  const r = E.parse(lines, bounds, null, opts);
  E.splitSpecial(r.vols);
  let chs = 0;
  for (const v of r.vols) chs += v.chapters.length;
  return { vols: r.vols.length, chs };
}

const files = fs.readdirSync(DIR).filter((f) => /\.txt$/i.test(f));
let pass = 0, fail = 0;

console.log('书名'.padEnd(22) + '期望(卷/章)'.padEnd(16) + '不带集合'.padEnd(16) + '带空集合');
console.log('─'.repeat(78));

for (const [kw, ev, ec] of BASE) {
  const f = files.find((x) => x.includes(kw));
  if (!f) { console.log(`✗ 找不到文件：${kw}`); fail++; continue; }
  const p = path.join(DIR, f);
  const a = run(p, undefined);
  const b = run(p, { keepLines: new Set(), dropLines: new Set(), joinLines: new Set() });
  const okA = a.vols === ev && a.chs === ec;
  const okB = b.vols === ev && b.chs === ec;
  const mark = okA && okB ? '✓' : '✗';
  if (okA && okB) pass++; else fail++;
  console.log(
    mark + ' ' + kw.padEnd(20) +
    `${ev}/${ec}`.padEnd(16) +
    `${a.vols}/${a.chs}${okA ? '' : ' ✗'}`.padEnd(16) +
    `${b.vols}/${b.chs}${okB ? '' : ' ✗'}`,
  );
}

// ---------------------------------------------------------------- 兜底识别（合成用例）
// 实体书 / 出版稿的四种写法：中文数字顿号、Part.N、上卷+一、廿X。
// 另有一条「正常书不许走宽松」的反向断言 —— 宽松规则一旦误开会把正文切碎。
function runLines(lines, opts) {
  const segs = E.detectSegments(lines, { minChapters: 3 });
  const bounds = segs.length > 1
    ? segs.map((s) => ({ line: s.startLine, name: s.name }))
    : [{ line: 0, name: '' }];
  const r = E.parse(lines, bounds, null, opts || {});
  return { vols: r.vols.length, chs: r.vols.reduce((a, v) => a + v.chapters.length, 0), loose: !!r.loose };
}
function book(heads) {
  const out = [];
  for (const h of heads) { out.push(h); out.push('　　正文内容，普通的一段话。'); out.push(''); }
  return out;
}
// D-19 形态A：标题不缩进 + 多段缩进正文（把全书缩进率抬到 60% 以上）
function d19a(heads) {
  const out = [];
  for (const h of heads) {
    out.push(h);
    out.push('　　正文第一段，普通的一段话，稍微长一点。');
    out.push('　　正文第二段，普通的一段话，稍微长一点。');
    out.push('　　正文第三段，普通的一段话，稍微长一点。');
    out.push('');
  }
  return out;
}
// D-19 形态A + 纯符号场景分隔（※※※）：分隔符不缩进、前后空行、后接缩进正文，
// 形似短标题，但无汉字，不许成章（实测《冬日最灿烂的阳光》曾误切 35 个 ※※※ 章）。
function d19aSep(heads) {
  const out = [];
  for (const h of heads) {
    out.push(h);
    out.push('　　正文第一段，普通的一段话，稍微长一点。');
    out.push('');
    out.push('※※※');
    out.push('');
    out.push('　　正文第二段，普通的一段话，稍微长一点。');
    out.push('　　正文第三段，普通的一段话，稍微长一点。');
    out.push('　　正文第四段，普通的一段话，稍微长一点。');
    out.push('　　正文第五段，普通的一段话，稍微长一点。');
    out.push('');
  }
  return out;
}
// D-19 形态B：标题与正文同缩进（缩进率 ≥ 90%）
function d19b(heads) {
  const out = [];
  for (const h of heads) {
    out.push('　　' + h);
    out.push('　　正文第一段，普通的一段话，稍微长一点。');
    out.push('　　正文第二段，普通的一段话，稍微长一点。');
    out.push('　　正文第三段，普通的一段话，稍微长一点。');
    out.push('');
  }
  return out;
}
// 末世爱情型：书首缩进目录 + 正文不缩进，正文标题与目录逐字相同
function tocBook(titles) {
  const out = ['书名 - 作者'];
  for (const t of titles) out.push('　' + t);          // 缩进目录块
  out.push('');
  for (const t of titles) {
    out.push(t);                                        // 不缩进正文标题
    for (let k = 0; k < 20; k++) out.push('正文段落，普通的一句话，稍微长一点内容。');
    out.push('');
  }
  return out;
}
const SYN = [
  ['中文数字+顿号', book(['一、灯市', '二、谪仙', '三、规划', '四、春耕', '五、秋收', '六、冬藏']), 6, 1, true],
  ['大写数字+顿号', book(['壹、顺天丁酉科场案', '贰、江南丁酉科场案', '叁、江南辛卯科场案', '肆、顺天戊午科场案']), 4, 1, true],
  ['Part.N', book(['Part.1 冷面总监', 'Part.2 可怕变身', 'Part.3 郁闷同居', 'Part.4 我当总监']), 4, 1, true],
  // 每卷至少 3 章，否则会被 detectSegments 的 minChapters 并进上一卷（这是既有逻辑，不是 bug）
  ['上卷 + 一、', book(['上卷 一、少年心事', '上卷 二、胡骑凭陵', '上卷 三、曾留巫山', '上卷 四、豺狼在邑',
    '中卷 五、老僧举着', '中卷 六、身骑飞龙', '中卷 七、丁香暗结', '中卷 八、匣里金刀',
    '下卷 九、璎珞艳色', '下卷 十、婉转蛾眉', '下卷 十一、东海酒樽', '下卷 十二、元宵鸣棋']), 12, 3, true],
  ['廿X 编号', book(['一、起', '廿一、我有迷魂', '廿二、人生快意', '三十、伤心灞陵']), 4, 1, true],
  ['裸编号独占一行', book(['一', '二', '三', '四', '五', '六']), 6, 1, true],
  ['正常 001 标题不走宽松', book(['001 开局', '002 出发', '003 抵达', '004 交手', '005 收尾', '006 归来']), 6, 1, false],
  // 2026-12-06 补：编号字在前的写法。实测《尘缘》（17,883 行 / 121 万字）整本如此，
  // 严格规则只切出 2 章。只在宽松模式生效，所以不会碰正常书。
  ['章X 编号字在前', book(['序章 相约', '章一 断肠', '章二 逆缘', '章三 道途', '章四 初悟', '章五 纷乱']), 6, 1, true],
  // 2026-12-06 补：卷名后带冒号 + 章名同行。实测《蹉跎》整本如此，16,985 行只切出 2 章。
  ['卷名冒号 + 章名同行', book(['第一卷：挣脱桎梏 第一章 虫灾', '第一卷：挣脱桎梏 第二章 地宫',
    '第一卷：挣脱桎梏 第三章 回家', '第二卷：步履蹒跚 第一章 报信', '第二卷：步履蹒跚 第二章 汇合',
    '第二卷：步履蹒跚 第三章 开拔']), 6, 2, false],
  // 2026-12-07 补：古籍 / 无编号短标题兜底（全部只挂 loose）。
  // 史书体例：纪/传/志/表 + 中文数字，标题不缩进、目录缩进（实测汉书/晋书/魏书等 11 本）。
  // 加了「篇名+第N」的正式规则后，这组在 strict 模式就认出来了，不再需要 loose 兜底
  ['史书体例 纪传志表', book(['高帝纪第一', '惠帝纪第二', '高后纪第三', '文帝纪第四', '景帝纪第五', '武帝纪第六']), 6, 1, false],
  ['史书体例 上中下+无第', book(['太祖纪一', '太祖纪二', '太祖纪三', '末帝纪上', '末帝纪中', '末帝纪下']), 6, 1, true],
  ['史书体例 志+后缀', book(['志八 食货志', '志九 刑法志', '志十 选举志', '志十一 职官志', '志十二 郡县志', '志十三 舆服志']), 6, 1, true],
  // 太平广记：类目+编号反复出现才认；人名（张元一/封抱一）只出现一次，不许成章。
  ['太平广记 类目编号', book(['神仙一', '神仙二', '神仙三', '文章一', '文章二', '文章三']), 6, 1, true],
  ['太平广记 人名排除', book(['神仙一', '神仙二', '神仙三', '张元一', '封抱一']), 3, 1, true],
  // D-19 无编号短标题：形态A（标题不缩进）/ 形态B（标题与正文同缩进）。
  ['D-19 形态A 不缩进', d19a(['高速路修进秦岭', '樱镇', '皮虱飞来', '英雄宴', '松云寺', '萤']), 6, 1, true],
  ['D-19 纯符号分隔排除', d19aSep(['高速路修进秦岭', '樱镇', '皮虱飞来', '英雄宴', '松云寺', '萤']), 6, 1, true],
  ['D-19 形态B 同缩进', d19b(['归去来', '女儿心', '北国有佳人', '凤求凰', '珍珠衫', '蝶恋花']), 6, 1, true],
  // 反向：缩进率居中（50%）的书不启用 D-19 —— 原书真没标题的（匆匆那年/北京教父）不许误伤。
  ['D-19 缩进率居中不启用', book(['甲', '乙', '丙', '丁', '戊', '己']), 0, 1, false],
  // 末世爱情型：正文不缩进，靠书首缩进目录逐字匹配定位标题。
  ['末世爱情 目录匹配', tocBook(['恩师', '地图', '星河', '侵蚀', '求索', '树洞']), 6, 1, true],
  // 2026-12-07 补：全量测试修掉的 5 种此前完全不认的写法。
  // E1 罗马数字卷号 + 章名同行（《星海猎人》984 章，原来整本 0 章）。严格规则。
  ['罗马卷号+章同行', book(['第Ⅰ卷 梦开始的地方 第001章 降临', '第Ⅰ卷 梦开始的地方 第002章 觉醒',
    '第Ⅰ卷 梦开始的地方 第003章 征途', '第Ⅱ卷 迷路的死神 第001章 遭遇', '第Ⅱ卷 迷路的死神 第002章 突围',
    '第Ⅱ卷 迷路的死神 第003章 反击']), 6, 2, false],
  // E2 【第X章】包裹的章标题（《合租情人》1540 章）。严格规则。
  ['【第X章】包裹', book(['【第001章】 女人是恶魔', '【第002章】 来而不往非礼也', '【第003章】 急找房',
    '【第004章】 波霸第一号', '【第005章】 冤家路窄', '【第006章】 合租十大戒律']), 6, 1, false],
  // E2 变体：缺左括号的残行 `第X章】` + 无标题 `【第X章 】`，也要收。
  ['残括号/无标题章', book(['第001章】 平静往往比咆哮还要可怕', '【第002章】 好了伤疤忘了痛',
    '【第003章 】', '第004章】 独闯首相府', '【第005章】 龙抬头', '【第006章】 超大的惊喜']), 6, 1, false],
  // E3 【卷名】包裹 + 裸章号（无标题）同行（《坏蛋是怎样炼成的Ⅰ》346 章，每卷重编号）。
  ['【卷名】+裸章号', book(['【第一卷 少年热血】 第1章', '【第一卷 少年热血】 第2章', '【第一卷 少年热血】 第3章',
    '【第二卷 少年激战】 第1章', '【第二卷 少年激战】 第2章', '【第二卷 少年激战】 第3章']), 6, 2, false],
  // L18：整行只有一对【】、里面正好是卷标题 → 卷名要回收、章数一个不少。
  ['【卷名】单独成行', book(['【第一部 小丑】', '第一章 甲', '第二章 乙', '第三章 丙',
    '【第二部 无面人】', '第四章 丁', '第五章 戊', '第六章 己']), 6, 2, false],
  // 反向：方括号后面还挂着正文 —— 那是正文里引用卷名，不许当卷标题（否则整段被切成卷）。
  ['【卷名】后带正文', book(['【第一卷 我们的故事】他在其中，事情从这里开始。', '第一章 甲', '第二章 乙',
    '第三章 丙', '第四章 丁', '第五章 戊', '第六章 己']), 6, 1, false],
  // E5 间隔点分段 `卷名·第X篇·章名`（《江山策》56 章）。只挂 loose。
  ['间隔点·第X篇·', book(['白骨恸·第一篇·及笄', '白骨恸·第二篇·待字', '白骨恸·第三篇·出阁',
    '白骨恸·第四篇·归宁', '白骨恸·第五篇·相夫', '白骨恸·第六篇·教子']), 6, 1, true],
  // E6 卷号+卷标题+汉字序号章名同行（《越京四时歌》24 章）。只挂 loose。
  ['卷标题+汉字章同行', book(['第一卷  春之甦醒 一  清越', '第一卷  春之甦醒 二  李允', '第一卷  春之甦醒 三  李况',
    '第二卷  夏之酷烈 一  玄咨', '第二卷  夏之酷烈 二  飞桥', '第二卷  夏之酷烈 三  太素']), 6, 2, true],
];

// ---------------------------------------------------------------- 编码判定
// 合法 UTF-8 里嵌着字面 U+FFFD（脏 TXT 广告残字）仍须判 UTF-8，不能误判 GB18030 整本乱码。
{
  const s = '第一章 测试\n正文内容。\uFFFD\uFFFD 广告残字 doosho.com\n第二章 继续\n';
  const buf = Buffer.from(s, 'utf8');
  const d = E.decodeBuffer(buf);
  const ok = d.encoding === 'UTF-8' && d.text.indexOf('第一章') >= 0;
  if (ok) pass++; else fail++;
  console.log(`${ok ? '✓' : '✗'} 字面FFFD仍判UTF-8        实得 ${d.encoding}`);
}

console.log('');
console.log('兜底识别（实体书 / 出版稿写法）');
console.log('─'.repeat(78));
for (const [name, lines, ec, ev, eloose] of SYN) {
  const g = runLines(lines, {});
  const ok = g.chs === ec && g.vols === ev && g.loose === eloose;
  if (ok) pass++; else fail++;
  console.log(`${ok ? '✓' : '✗'} ${name.padEnd(22)} 期望 ${ev}卷/${ec}章 loose=${eloose}　实得 ${g.vols}卷/${g.chs}章 loose=${g.loose}`);
}

console.log('─'.repeat(78));
console.log(`通过 ${pass} / 失败 ${fail}（共 ${BASE.length} 本真书 + ${SYN.length} 条合成用例）`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
