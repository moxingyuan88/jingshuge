/* ============================================================================
 * rules_test.mjs —— 自定义清理规则验收（新增）
 *
 *   node 验收脚本/rules_test.mjs
 *
 * 覆盖：模块层（普通/正则/顺序/跨段/禁用/坏规则/导入导出）+ 命令行层
 * （--rules 生效、正文真的被改写、坏文件给中文、退出码）。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const R = (await import('../源码/src/rules.js')).default;
const Reader = (await import('../源码/src/epub-in.js')).default;

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};

const build = (list) => R.normalizeRules(list);
const chap = (paras) => ({ name: '', chapters: [{ paras: paras.slice(), chars: 0 }] });

console.log('\n【1】普通替换 / 正则替换');
{
  const n = build([
    { name: '去网址', type: 'plain', find: 'www.', replace: '' },
    { name: '括号数字', type: 'regex', find: '（\\d+）', replace: '' },
  ]);
  ok(n.errors.length === 0, '两条规则都合法', n.errors.join('；'));
  const v = [chap(['看 www.abc.com 吧', '第（123）章'])];
  const st = R.applyToVols(v, n.rules);
  ok(v[0].chapters[0].paras[0] === '看 abc.com 吧', '普通替换生效', v[0].chapters[0].paras[0]);
  ok(v[0].chapters[0].paras[1] === '第章', '正则替换生效', v[0].chapters[0].paras[1]);
  ok(st.命中 === 2 && st.影响章 === 1, '统计：命中 2 / 影响 1 章', JSON.stringify(st));
  ok(R.normalizeRules([{ find: '。', type: 'regex', flags: '' }]).rules[0].flags.includes('g'), '正则没写 g 也会补上');
}

console.log('\n【2】顺序 / 禁用 / 捕获组');
{
  const n = build([
    { name: '一', type: 'plain', find: '甲', replace: '乙' },
    { name: '二', type: 'plain', find: '乙', replace: '丙' },
  ]);
  const v = [chap(['甲'])];
  R.applyToVols(v, n.rules);
  ok(v[0].chapters[0].paras[0] === '丙', '按数组顺序依次执行（甲→乙→丙）', v[0].chapters[0].paras[0]);

  const off = build([{ name: '停用', type: 'plain', find: '甲', replace: 'X', enabled: false }]);
  const v2 = [chap(['甲'])];
  const st2 = R.applyToVols(v2, off.rules);
  ok(v2[0].chapters[0].paras[0] === '甲' && st2.命中 === 0, 'enabled=false 的规则不执行');

  const cap = build([{ name: '捕获', type: 'regex', find: '第(\\d+)章', replace: '第$1节' }]);
  const v3 = [chap(['第12章 开端'])];
  R.applyToVols(v3, cap.rules);
  ok(v3[0].chapters[0].paras[0] === '第12节 开端', '捕获组 $1 可用', v3[0].chapters[0].paras[0]);
}

console.log('\n【3】跨段匹配');
{
  const n = build([{ name: '跨段广告', type: 'regex', find: '广告一\\n广告二', replace: '', crossPara: true }]);
  const v = [chap(['正文A', '广告一', '广告二', '正文B'])];
  R.applyToVols(v, n.rules);
  ok(JSON.stringify(v[0].chapters[0].paras) === JSON.stringify(['正文A', '正文B']), '两段一起被删掉', JSON.stringify(v[0].chapters[0].paras));

  const n2 = build([{ name: '不跨段', type: 'regex', find: '广告一\\n广告二', replace: '', crossPara: false }]);
  const v2 = [chap(['正文A', '广告一', '广告二'])];
  R.applyToVols(v2, n2.rules);
  ok(JSON.stringify(v2[0].chapters[0].paras) === JSON.stringify(['正文A', '广告一', '广告二']), '不勾跨段时匹配不到（这是预期）');
}

console.log('\n【4】坏规则要被拦住');
{
  ok(build([{ find: '' }]).errors.length === 1, '空查找报错');
  ok(build([{ find: '(', type: 'regex' }]).errors.some((e) => /正则写错/.test(e)), '正则语法错报错');
  ok(build([{ find: 'x'.repeat(R.MAX_FIND + 1) }]).errors.some((e) => /超过/.test(e)), '超长查找报错');
  const good = build([{ find: 'a' }]).rules;
  ok(good.length === 1 && good[0].name === '规则 1', '没写名字自动补「规则 N」');
}

console.log('\n【5】导入导出');
{
  const src = [
    { name: '去网址', type: 'plain', find: 'www.', replace: '' },
    { name: '跨段', type: 'regex', find: 'a\\nb', replace: 'c', crossPara: true, enabled: false },
  ];
  const n = build(src);
  const txt = R.serializeRules(n.rules);
  const back = R.parseRules(txt);
  ok(back.errors.length === 0, '导出的 JSON 能读回来');
  ok(back.rules.length === 2, '条数一致', String(back.rules.length));
  ok(back.rules[1].crossPara === true && back.rules[1].enabled === false, '跨段/停用标记保留');

  ok(R.parseRules(JSON.stringify(src)).rules.length === 2, '裸数组也能读');
  ok(R.parseRules(JSON.stringify({ find: 'x', replace: 'y' })).rules.length === 1, '单条对象也能读');
  ok(R.parseRules('{不是 json').errors.some((e) => /不是合法 JSON/.test(e)), '坏 JSON 给中文错误');
  ok(R.parseRules('{"rules":[]}').rules.length === 0, '空 rules 数组不报错');
}

console.log('\n【6】命令行 --rules');
{
  const book = need(CORPUS_BOOK2 || CORPUS_BOOK, '一本 200~400 章的中文小说 TXT（book2）');
  if (!fs.existsSync(book)) {
    console.log(' · 跳过（没找到测试书）');
  } else {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_rules_'));
    const home = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_rules_home_'));
    const env = Object.assign({}, process.env, { JINGSHUGE_HOME: home });
    const cli = path.join(ROOT, '源码', 'tools', 'cli.mjs');
    const run = (args) => spawnSync(process.execPath, [cli, ...args], { encoding: 'utf8', env });

    const rulesPath = path.join(tmp, 'r.json');
    fs.writeFileSync(rulesPath, JSON.stringify({
      rules: [{ name: '的→之', type: 'plain', find: '的', replace: '之' }],
    }), 'utf8');

    const r1 = run([book, '--out', tmp, '--rules', rulesPath, '--json', '--quiet', '--no-history']);
    let j1 = {};
    try { j1 = JSON.parse(r1.stdout); } catch (e) { /* 按失败算 */ }
    ok(r1.status === 0 && j1.ok, '带 --rules 转换成功', '退出码 ' + r1.status);
    ok(j1.规则 && j1.规则.条数 === 1 && j1.规则.命中 > 100, 'JSON 有规则统计且命中合理',
      j1.规则 && `${j1.规则.命中} 处 / ${j1.规则.影响章} 章`);

    // 成品正文里「的」应该基本消失（这本书本来很多「的」）
    let changed = null;
    if (j1.输出 && fs.existsSync(j1.输出)) {
      const rd = await Reader.readEpub(new Uint8Array(fs.readFileSync(j1.输出)));
      const t = rd.vols[0].chapters[0].paras.join('');
      changed = !t.includes('的') && t.includes('之');
      ok(changed, '成品正文真的被改写（的→之）', t.slice(0, 24) + '…');
    } else {
      ok(false, '成品 epub 存在');
    }

    // 对照组：不带 --rules
    const out2 = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_rules_plain_'));
    const r2 = run([book, '--out', out2, '--json', '--quiet', '--no-history']);
    let j2 = {};
    try { j2 = JSON.parse(r2.stdout); } catch (e) { /* 忽略 */ }
    ok(!j2.规则, '不带 --rules 时 JSON 没有规则块');
    if (j2.输出 && fs.existsSync(j2.输出)) {
      const rd2 = await Reader.readEpub(new Uint8Array(fs.readFileSync(j2.输出)));
      ok(rd2.vols[0].chapters[0].paras.join('').includes('的'), '不带 --rules 时正文保持原样');
    }

    const r3 = run([book, '--out', tmp, '--rules', path.join(tmp, '不存在.json'), '--json', '--quiet']);
    let j3 = {};
    try { j3 = JSON.parse(r3.stdout); } catch (e) { /* 忽略 */ }
    ok(r3.status === 2 && /找不到规则文件/.test(j3.错误 || ''), '规则文件不存在：退出码 2 + 中文', (j3.错误 || '').slice(0, 30));

    const badPath = path.join(tmp, 'bad.json');
    fs.writeFileSync(badPath, '{不是 json', 'utf8');
    const r4 = run([book, '--out', tmp, '--rules', badPath, '--json', '--quiet']);
    let j4 = {};
    try { j4 = JSON.parse(r4.stdout); } catch (e) { /* 忽略 */ }
    ok(r4.status === 1, '规则文件坏 JSON：退出码 1（用法错）', '实际 ' + r4.status);

    try { fs.rmSync(tmp, { recursive: true, force: true }); fs.rmSync(home, { recursive: true, force: true }); fs.rmSync(out2, { recursive: true, force: true }); } catch (e) { /* 忽略 */ }
  }
}

console.log('\n【7】灾难性回溯的正则先拦下来');
{
  // (a+)+$ 这类嵌套量词在 JS 里没法中断，只能在写规则时拒绝
  const bad = build([{ name: '危险', type: 'regex', find: '(a+)+$', replace: '' }]);
  ok(bad.rules.length === 0 && bad.errors.some((e) => /灾难性回溯|卡死/.test(e)), '嵌套量词 (a+)+$ 被拒绝', bad.errors.join(''));
  const good = build([
    { name: '正常', type: 'regex', find: '(\\d+)章', replace: '' },
    { name: '正常二', type: 'regex', find: '(个|介|分)', replace: '' },
    { name: '字符类', type: 'regex', find: '([*+]+)', replace: '' },
  ]);
  ok(good.errors.length === 0 && good.rules.length === 3, '正常分组 / 字符类里的符号不受影响', good.errors.join(''));

  // 嵌套分组里的前缀重叠交替：外层带量词时同样指数回溯，32 个字符就能卡 1.4 秒。
  // 只看外层会漏 —— 外层体里没有量词字符，外层自己的分支也不互为前缀。
  for (const find of ['((a|aa))+', '(?:(a|aa))+', '(((a|aa)))+', '((a+))+']) {
    const r = build([{ name: '嵌套', type: 'regex', find, replace: '' }]);
    ok(r.rules.length === 0 && r.errors.length === 1, `嵌套风险 ${find} 被拒绝`, r.errors.join(''));
  }
  const nestedOk = build([
    { name: '嵌套正常', type: 'regex', find: '((a|b))+', replace: '' },
    { name: '嵌套正常二', type: 'regex', find: '((个|介|分))+', replace: '' },
  ]);
  ok(nestedOk.errors.length === 0 && nestedOk.rules.length === 2, '嵌套但分支不互为前缀的照常放行', nestedOk.errors.join(''));

  // 外部评估：相同分支与「每轮都能匹配空串」的分组同样会指数回溯
  for (const find of ['(a|a)+$', '(a?)+$', '(?:a?)+$', '(a?){10,}$', '(\\w?\\d?)+$', '(a??)+$', '(\\w??\\d??)+$']) {
    const r = build([{ name: '可空', type: 'regex', find, replace: '' }]);
    ok(r.rules.length === 0 && r.errors.length === 1, `可空 / 相同分支 ${find} 被拒绝`, r.errors.join(''));
  }
  const nullableOk = build([
    { name: '可空但每轮必须吃到字', type: 'regex', find: '(a?b)+', replace: '' },
    { name: '可空分组外面没量词', type: 'regex', find: '(a?)b', replace: '' },
  ]);
  ok(nullableOk.errors.length === 0 && nullableOk.rules.length === 2, '「可空」判定不误伤：每轮有必吃字符 / 外层没量词', nullableOk.errors.join(''));
}

console.log('\n' + '='.repeat(60));
console.log(`自定义规则验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
