/* ============================================================================
 * guimi_test.mjs —— 专项：《诡秘之主》卷名识别
 *
 *   node 验收脚本/guimi_test.mjs
 *
 * 这本书的体例很特殊：**正文里一行卷标题都没有**。七个部之间只隔着作者写的
 * 「第一部总结兼请假」「第二部总结兼请假」这类卷末感言（第八卷是番外），
 * 卷名（小丑 / 无面人 / 旅行家 / 不死者 / 红祭司 / 逐光者 / 愚者）只出现在感言的散文里，
 * 比如「第二部，“无面人”，尽请期待。」「第三部的名称是，“旅行家”。」
 *
 * 所以要回答的是两个问题，这个脚本分别测：
 *   【A】这本书现在的解析结果对不对（卷边界、章数、字数）—— 锁基线，防止以后改规则改坏
 *   【B】**如果**正文里那行标题在，现有正则可以回收吗 —— 在临时副本里把 7 行标题插进去再跑，
 *        一个字节都不动桌面上的原文件
 *   【C】各种写法变体认不认（：／阿拉伯数字／全角空格／括号／卷 vs 部）+ 两种已知缺口（【】、裸「番外」）
 *
 * 素材不在就明确说「缺素材」，不抛 ENOENT 堆栈。
 * **不进 run_all**：它依赖桌面上的真书，换台机器就跑不了（同 regress_engine 的 F:\zxcs）。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const CLI = path.join(ROOT, '源码', 'tools', 'cli.mjs');
const BOOK = CORPUS_GUIMI;   // 见 _corpus.mjs：环境变量 GUIMI_BOOK 或 corpus.local.json 的 guimi

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const eq = (a, b, msg) => ok(a === b, msg, a === b ? '' : JSON.stringify(a) + ' ≠ ' + JSON.stringify(b));

if (!fs.existsSync(BOOK)) {
  console.log(`缺素材：${BOOK}`);
  console.log('用 GUIMI_BOOK=<路径> 指定这本书的 TXT。');
  process.exit(2);
}

const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-guimi-'));
const HOME = path.join(TMP, 'home');
fs.mkdirSync(HOME, { recursive: true });
const ENV = { ...process.env, JINGSHUGE_HOME: HOME };

/** 跑一次 --inspect，返回 JSON（失败返回 null） */
function inspect(file) {
  const r = spawnSync(process.execPath, [CLI, file, '--inspect', '--json', '--quiet'], {
    encoding: 'utf8', env: ENV, timeout: 180000, maxBuffer: 32 << 20,
  });
  try { return JSON.parse(r.stdout); } catch (e) { return null; }
}

// ---------------------------------------------------------------- 【A】现状基线
const BASE = {
  卷数: 8, 章数: 1404, 总字数: 4515253,
  卷: [
    { 起行: 4, 章数: 211, 首章: '绯红', 末章: '再看一眼' },
    { 起行: 37439, 章数: 269, 首章: '希望之地', 末章: '辞旧迎新' },
    { 起行: 85746, 章数: 251, 首章: '新的身份', 末章: '终点' },
    { 起行: 128298, 章数: 214, 首章: '归来记', 末章: '一个恩赐，或者，一个诅咒' },
    { 起行: 162117, 章数: 204, 首章: '出诊', 末章: '狂奔' },
    { 起行: 195416, 章数: 116, 首章: '欺诈', 末章: '光' },
    { 起行: 215091, 章数: 87, 首章: '欢迎', 末章: '牺牲者' },
    { 起行: 230219, 章数: 52, 首章: '这一晚', 末章: '月1日《诡秘之主》新番外发布' },
  ],
};

console.log('\n【A】现状基线（卷边界 / 章数 / 字数）');
const base = inspect(BOOK);
ok(!!base, '引擎读得出这本书');
if (base) {
  eq(base.卷数, BASE.卷数, '卷数 8（七个部 + 番外）');
  eq(base.章数, BASE.章数, '章数 1404');
  eq(base.总字数, BASE.总字数, '总字数 4,515,253');
  BASE.卷.forEach((want, i) => {
    const g = base.卷[i] || {};
    const same = g.起行 === want.起行 && g.章数 === want.章数 && g.首章 === want.首章 && g.末章 === want.末章;
    ok(same, `卷 ${i + 1}：第 ${want.起行} 行起 / ${want.章数} 章 / ${want.首章} → ${want.末章}`,
      same ? '' : JSON.stringify({ 起行: g.起行, 章数: g.章数, 首章: g.首章, 末章: g.末章 }));
  });
  eq(base.卷.filter((v) => !v.卷名).length, 8, '当前 8 卷的卷名都是空的（正文里没有标题行，见【B】）');
}

// ---------------------------------------------------------------- 【B】补上标题行就能回收
console.log('\n【B】在临时副本里补 7 行卷标题 → 现有正则能不能回收');
const RAW = fs.readFileSync(BOOK, 'utf8').split('\n');   // 原文件一个字节不动
const HEADS = {
  4: '第一部 小丑',
  37439: '第二部 无面人',
  85746: '第三部 旅行家',
  128298: '第四部 不死者',
  162117: '第五部 红祭司',
  195416: '第六部 逐光者',
  215091: '第七部 愚者',
};
function withHeads(replacePart5) {
  const out = [];
  for (let i = 1; i <= RAW.length; i++) {
    let head = HEADS[i];
    if (i === 162117 && replacePart5 != null) head = replacePart5;
    if (head) out.push(head, '', '------------', '');
    out.push(RAW[i - 1]);
  }
  return out.join('\n');
}
function runVariant(tag, text) {
  const f = path.join(TMP, tag + '.txt');
  fs.writeFileSync(f, text, 'utf8');
  const j = inspect(f);
  fs.unlinkSync(f);
  return j;
}

{
  const j = runVariant('with7', withHeads());
  ok(!!j, '插入标题后的副本能跑');
  if (j) {
    eq(j.卷数, BASE.卷数, '卷数仍是 8（标题行没有多切出卷）');
    eq(j.章数, BASE.章数, '章数仍是 1404（一行字都没丢）');
    const want = ['第一部 小丑', '第二部 无面人', '第三部 旅行家', '第四部 不死者', '第五部 红祭司', '第六部 逐光者', '第七部 愚者'];
    want.forEach((name, i) => eq(j.卷[i] && j.卷[i].卷名, name, `卷 ${i + 1} 卷名回收：${name}`));
    BASE.卷.forEach((wantV, i) => {
      const g = j.卷[i] || {};
      eq(g.章数, wantV.章数, `卷 ${i + 1} 章数与原来一致（${wantV.章数}）`);
    });
  }
}

// ---------------------------------------------------------------- 【C】写法变体
console.log('\n【C】同一行卷标题的各种写法');
// 前 7 个必须认；后 2 个是**已知缺口**（现在不认，补了规则要回来改这两行）
const VARIANTS = [
  ['第五部 红祭司', true, '空格分隔（最常见）'],
  ['第五部：红祭司', true, '中文冒号'],
  ['第5部 红祭司', true, '阿拉伯数字'],
  ['第五部\u3000红祭司', true, '全角空格'],
  ['第五部（红祭司）', true, '半角括号'],
  ['第五卷 红祭司', true, '「卷」而不是「部」'],
  ['第五部 红祭司（上）', true, '带（上）'],
  ['【第五部 红祭司】', true, '整行方括号包裹'],
  ['番外', false, '裸「番外」← 已知缺口'],
];
for (const [head, shouldWork, why] of VARIANTS) {
  const j = runVariant('v', withHeads(head));
  const got = j && j.卷[4] ? (j.卷[4].卷名 || '') : '';
  const worked = !!got;
  ok(worked === shouldWork, `${JSON.stringify(head)}：${why}`, worked === shouldWork ? (worked ? '回收成 ' + JSON.stringify(got) : '按已知缺口不认') : `实际 ${JSON.stringify(got)}`);
  if (j) {
    eq(j.卷数, BASE.卷数, `　└ 卷数不变（${BASE.卷数}）`);
    eq(j.章数, BASE.章数, `　└ 章数不变（${BASE.章数}）`);
  }
}

// ---------------------------------------------------------------- 【D】卷末感言不能被当卷名
console.log('\n【D】7 条「第X部总结兼请假」只当分卷边界，不能变成卷名');
{
  const j = base;
  const bogus = (j ? j.卷 : []).filter((v) => /总结|请假|月票/.test(v.卷名 || ''));
  eq(bogus.length, 0, '没有任何卷名变成「…总结兼请假」这类句子');
  const msg = ['第一部总结兼请假', '第二部总结兼请假（求月票）', '第三部总结和请假',
    '第四部总结兼请假和求月票', '第五部总结兼请假兼求保底月票', '第六部总结兼请假兼求月票',
    '第七部总结兼请假兼求月票'];
  const raw = fs.readFileSync(BOOK, 'utf8');
  const hit = msg.filter((m) => raw.includes(m));
  eq(hit.length, 7, '7 条卷末感言在原文里都还在（是它们的位置在分卷）');
}

fs.rmSync(TMP, { recursive: true, force: true });
console.log(`\n═══ 诡秘之主 · 卷名专项 通过 ${pass} / 失败 ${fail} ═══`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
