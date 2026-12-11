/* ============================================================================
 * zh_test.mjs —— 简繁转换验收（新增）
 *
 *   node 验收脚本/zh_test.mjs
 *
 * 三件事：字要对（含常见歧义词）、结构别动（卷名/章名/正文都转、章数不变）、
 * 入口要通（off 不转、命令行参数、坏参数退出码）。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const Z = (await import('../源码/src/zh-convert.js')).default;
const Reader = (await import('../源码/src/epub-in.js')).default;

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const s2t = (s) => Z.convertText(s, 's2t');
const t2s = (s) => Z.convertText(s, 't2s');

console.log('\n【1】简 → 繁：常用字与歧义词');
{
  ok(s2t('汉字转换') === '漢字轉換', '基本字形', s2t('汉字转换'));
  ok(s2t('头发很长') === '頭髮很長', '头发 → 頭髮（词表）', s2t('头发很长'));
  ok(s2t('干活的树干很干净') === '幹活的樹幹很乾淨', '干：幹 / 幹 / 乾淨 三种写法都分得开', s2t('干活的树干很干净'));
  ok(s2t('里面只有一个人') === '裡面只有一個人', '里 → 裡（词表）', s2t('里面只有一个人'));
  ok(s2t('一只小猫吃面条') === '一隻小貓吃麵條', '只→隻、面→麵', s2t('一只小猫吃面条'));
  ok(s2t('皇后在后面') === '皇后在後面', '皇后不转、后面转', s2t('皇后在后面'));
  ok(s2t('云松轻松地说') === '雲松輕鬆地說', '云/松 的字形', s2t('云松轻松地说'));
  ok(s2t('他计划去台湾') === '他計劃去臺灣', '计划→計劃', s2t('他计划去台湾'));
  ok(s2t('ABC 123。') === 'ABC 123。', '非中文原样');
  ok(s2t('') === '', '空串');
}

console.log('\n【2】繁 → 简');
{
  ok(t2s('頭髮與乾淨的裡面') === '头发与干净的里面', '词级回退', t2s('頭髮與乾淨的裡面'));
  ok(t2s('一隻小貓吃麵條') === '一只小猫吃面条', '繁→简', t2s('一隻小貓吃麵條'));
  ok(t2s('漢字轉換') === '汉字转换', '基本字形');
  ok(t2s('ABC') === 'ABC', '无中文不变');
}

console.log('\n【3】整本：卷名 / 章名 / 正文都转，结构不动');
{
  const vols = [
    { name: '第一卷 风起', chapters: [
      { text: '第一章 开端', paras: ['他说：这里很好。'], chars: 0 },
      { text: '第二章 承接', paras: ['头发乱了。'], chars: 0 },
    ] },
  ];
  const st = Z.convertVols(vols, 's2t');
  ok(vols[0].name === '第一卷 風起', '卷名转了', vols[0].name);
  ok(vols[0].chapters[0].text === '第一章 開端', '章名转了', vols[0].chapters[0].text);
  ok(vols[0].chapters[0].paras[0] === '他說：這裡很好。', '正文转了', vols[0].chapters[0].paras[0]);
  ok(vols[0].chapters.length === 2, '章数没变');
  ok(vols[0].chapters[0].chars > 0 && vols[0].chars > 0, '字数重算过', `${vols[0].chapters[0].chars} / ${vols[0].chars}`);
  ok(st.模式 === 's2t' && st.字 + st.词 > 0, '统计有数', JSON.stringify(st));
}

console.log('\n【4】off 与非法模式');
{
  const vols = [{ name: '第一卷', chapters: [{ text: '开端', paras: ['汉字'], chars: 0 }] }];
  const st = Z.convertVols(vols, 'off');
  ok(vols[0].chapters[0].paras[0] === '汉字' && st.模式 === 'off', 'off 不转换');
  const st2 = Z.convertVols(vols, '乱写');
  ok(vols[0].chapters[0].paras[0] === '汉字' && st2.模式 === '乱写', '非法模式按 off 处理');
}

console.log('\n【5】命令行 --zh');
{
  const book = need(CORPUS_BOOK2 || CORPUS_BOOK, '一本 200~400 章的中文小说 TXT（book2）');
  if (!fs.existsSync(book)) {
    console.log(' · 跳过（没找到测试书）');
  } else {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_zh_'));
    const home = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_zh_home_'));
    const env = Object.assign({}, process.env, { JINGSHUGE_HOME: home });
    const cli = path.join(ROOT, '源码', 'tools', 'cli.mjs');
    const run = (args) => spawnSync(process.execPath, [cli, ...args], { encoding: 'utf8', env });

    const r1 = run([book, '--out', tmp, '--zh', 's2t', '--json', '--quiet', '--no-history']);
    let j1 = {};
    try { j1 = JSON.parse(r1.stdout); } catch (e) { /* 按失败算 */ }
    ok(r1.status === 0 && j1.ok, '带 --zh s2t 转换成功');
    ok(j1.简繁 && j1.简繁.模式 === '简→繁' && j1.简繁.转换字 > 1000, 'JSON 有简繁统计', j1.简繁 && `${j1.简繁.转换字} 处`);

    let title = '', para = '';
    if (j1.输出 && fs.existsSync(j1.输出)) {
      const rd = await Reader.readEpub(new Uint8Array(fs.readFileSync(j1.输出)));
      title = rd.vols[0].chapters[0].text;
      para = rd.vols[0].chapters[0].paras.join('');
      ok(/[漢語與個們這裹裡發後]/.test(title + para), '成品里确实是繁体', title.slice(0, 12) + ' | ' + para.slice(0, 12));
      ok(j1.章数 === rd.meta.chapters, '章数没变', String(rd.meta.chapters));
    }

    const out2 = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_zh_off_'));
    const r2 = run([book, '--out', out2, '--json', '--quiet', '--no-history']);
    let j2 = {};
    try { j2 = JSON.parse(r2.stdout); } catch (e) { /* 忽略 */ }
    ok(!j2.简繁, '不带 --zh 时 JSON 没有简繁块');

    const r3 = run([book, '--out', tmp, '--zh', '乱写', '--json', '--quiet']);
    ok(r3.status === 1, '--zh 乱写：退出码 1', '实际 ' + r3.status);

    try { fs.rmSync(tmp, { recursive: true, force: true }); fs.rmSync(home, { recursive: true, force: true }); fs.rmSync(out2, { recursive: true, force: true }); } catch (e) { /* 忽略 */ }
  }
}

console.log('\n' + '='.repeat(60));
console.log(`简繁转换验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
