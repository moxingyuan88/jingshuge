/* ============================================================================
 * batch_test.mjs —— 命令行批量（--batch）验收
 *
 *   node 验收脚本/batch_test.mjs
 *
 * 全程隔离 JINGSHUGE_HOME 到临时目录，不碰用户真实历史/配置。
 * 覆盖：并发跑多本 / 每本卷名+封面 / 体检-only / 错误隔离 /
 *       同名不覆盖 / 历史串行合并 / 清单用法错退出码。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { spawnSync, spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { fileHash } from '../源码/tools/lib.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const CLI = path.resolve(here, '..', '源码', 'tools', 'cli.mjs');
const NODE = process.execPath;
// JSH_EXE 指到成品 exe 时，测 SEA 子进程路径；否则测源码。
const EXE = process.env.JSH_EXE || null;
// 源码模式下 process.execPath 是 node.exe，findConverter 找不到旁边的转换器，
// 显式指到 convert-rs 成品；exe 模式本就自动找得到，指了也无妨。
const CONV = path.resolve(here, '..', '源码', 'tools', 'convert-rs', 'target', 'release', 'jingshuge-convert.exe');
function cliPrefix() { return EXE ? [EXE] : [NODE, CLI]; }
function runCli(args, env) {
  const [cmd, ...pre] = cliPrefix();
  const e = { ...process.env, ...env };
  if (fs.existsSync(CONV)) e.JINGSHUGE_CONVERT = CONV;
  return spawnSync(cmd, [...pre, ...args], { encoding: 'utf8', env: e });
}

let pass = 0, fail = 0;
function ok(cond, msg) {
  if (cond) { pass++; console.log('  ✓ ' + msg); }
  else { fail++; console.log('  ✗ ' + msg); }
}

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_batch_test_'));
const home = path.join(tmp, 'home');
const out = path.join(tmp, 'out');
fs.mkdirSync(home, { recursive: true });
fs.mkdirSync(out, { recursive: true });

function book(name, title) {
  const L = [title, '作者：测试', ''];
  const names = ['开端', '发展', '转折', '高潮', '回落', '结局'];
  for (let i = 1; i <= 6; i++) {
    L.push(`第${i}章 ${names[i - 1]}`);
    L.push('　　这是第一段正文，写得稍微长一点，免得被当成标题。');
    L.push('　　这是第二段正文，普通的一段话。');
    L.push('　　这是第三段正文，再补一句凑够长度。');
    L.push('');
  }
  const p = path.join(tmp, name);
  fs.writeFileSync(p, L.join('\n'), 'utf8');
  return p;
}

const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==', 'base64');
const cover = path.join(tmp, 'cover.png');
fs.writeFileSync(cover, PNG);

const A = book('a.txt', '甲书');
const B = book('b.txt', '乙书');
const C = book('c.txt', '丙书');
const D1 = book('d1.txt', '同名书原始甲');
const D2 = book('d2.txt', '同名书原始乙');

function runBatch(manifest, extra = []) {
  const mp = path.join(tmp, 'manifest.json');
  fs.writeFileSync(mp, JSON.stringify(manifest), 'utf8');
  const r = runCli(['--batch', mp, ...extra], { JINGSHUGE_HOME: home });
  let json = null;
  try { json = JSON.parse(r.stdout); } catch (e) {}
  return { code: r.status, stdout: r.stdout, stderr: r.stderr, json };
}

// 从成品 epub 里取出 OEBPS/style.css（epub.js 的 local header 带尺寸，无 data descriptor）
function epubEntry(file, want) {
  const buf = fs.readFileSync(file);
  let off = 0;
  while (off + 30 <= buf.length && buf.readUInt32LE(off) === 0x04034b50) {
    const method = buf.readUInt16LE(off + 8);
    const csize = buf.readUInt32LE(off + 18);
    const nlen = buf.readUInt16LE(off + 26);
    const elen = buf.readUInt16LE(off + 28);
    const name = buf.toString('utf8', off + 30, off + 30 + nlen);
    const ds = off + 30 + nlen + elen;
    if (name === want) {
      const data = buf.subarray(ds, ds + csize);
      return method === 8 ? zlib.inflateRawSync(data) : Buffer.from(data);
    }
    off = ds + csize;
  }
  return null;
}
function epubNames(file) {
  const buf = fs.readFileSync(file);
  const names = [];
  let off = 0;
  while (off + 30 <= buf.length && buf.readUInt32LE(off) === 0x04034b50) {
    const csize = buf.readUInt32LE(off + 18);
    const nlen = buf.readUInt16LE(off + 26);
    const elen = buf.readUInt16LE(off + 28);
    names.push(buf.toString('utf8', off + 30, off + 30 + nlen));
    off = off + 30 + nlen + elen + csize;
  }
  return names;
}
function epubCss(file) {
  const b = epubEntry(file, 'OEBPS/style.css');
  return b ? b.toString('utf8') : null;
}

console.log('【1】全成功批量：并发 + 每本卷名/封面 + 体检 + 同名不覆盖');
const good = runBatch({
  jobs: 3, out, fmt: 'epub', history: true,
  books: [
    { file: A, title: '甲书', cover, volume: ['高潮=下半部'] },
    { file: B, title: '乙书', author: '乙作者' },
    { file: C, inspect: true, chapters: true },
    { file: D1, title: '同名书' },
    { file: D2, title: '同名书' },
  ],
}, ['--json']);

ok(good.code === 0, '全成功退出码 0（实际 ' + good.code + '）');
ok(good.json && good.json.批量 === true, '汇总报告标记 批量=true');
ok(good.json && good.json.总数 === 5 && good.json.成功 === 5 && good.json.失败 === 0, '总数5/成功5/失败0');
ok(good.json && good.json.并发 === 3, '并发=3');

const byFile = {};
for (const x of (good.json?.书 || [])) byFile[x.文件] = x;
const ra = byFile[A], rb = byFile[B], rc = byFile[C], rd1 = byFile[D1], rd2 = byFile[D2];

ok(ra && ra.ok && ra.卷数 === 2, '甲书加卷首后 2 卷（实际 ' + (ra && ra.卷数) + '）');
ok(ra && ra.有封面 === true, '甲书封面已嵌入');
ok(ra && ra.章数 === 6, '甲书 6 章');
ok(ra && fs.existsSync(ra.输出), '甲书成品落盘存在');
ok(rb && rb.ok && rb.作者 === '乙作者', '乙书作者写入');
ok(rc && rc.ok && rc.体检 === true && !rc.输出, '丙书体检-only：ok 且无成品');
ok(rc && Array.isArray(rc.卷) && rc.卷[0] && Array.isArray(rc.卷[0].章), '丙书 --chapters 全量章标题');
ok(rd1 && rd2 && rd1.ok && rd2.ok, '两本同名书都成功');
ok(rd1 && rd2 && rd1.输出 !== rd2.输出, '同名书输出路径不同（未互相覆盖）');
ok(rd1 && rd2 && fs.existsSync(rd1.输出) && fs.existsSync(rd2.输出), '同名书两份成品都在');
ok(rd1 && rd2 && fs.statSync(rd1.输出).size > 0 && fs.statSync(rd2.输出).size > 0, '同名书两份成品都非空');

console.log('【2】历史串行合并：4 本转换写入，体检不写，JSON 不损坏');
const hist = JSON.parse(fs.readFileSync(path.join(home, 'history.json'), 'utf8'));
ok(Array.isArray(hist), 'history.json 是合法数组');
ok(hist.length === 4, '历史 4 条（4 本转换，体检不写；实际 ' + hist.length + '）');
ok(hist.every((h) => h.title && h.path && typeof h.chapters === 'number'), '每条历史字段完整');
ok(good.json.写入历史 === 4, '汇总报告 写入历史=4');
// 内容指纹：批量历史必须和单本导出、Rust 端一样带 hash，
// 否则「重新关联」只能按同名 + 大小认领，换过版本但同名同大小的书会认错。
ok(hist.every((h) => typeof h.hash === 'string' && /^[0-9a-f]{16}$/.test(h.hash)), '批量历史每条都带 16 位内容指纹');
ok(hist.every((h) => fs.existsSync(h.path) && fileHash(h.path) === h.hash), '指纹与成品实际内容一致');

console.log('【3】错误隔离：一本找不到，其余照常成功，退出码 2');
const bad = runBatch({
  jobs: 3, out, fmt: 'epub',
  books: [
    { file: A, title: '甲书再转' },
    { file: path.join(tmp, '不存在.txt') },
    { file: B, title: '乙书再转' },
  ],
}, ['--json']);
ok(bad.code === 2, '有失败退出码 2（实际 ' + bad.code + '）');
ok(bad.json && bad.json.成功 === 2 && bad.json.失败 === 1, '成功2/失败1');
const failed = (bad.json?.书 || []).find((x) => !x.ok);
ok(failed && /找不到|不存在/.test(failed.错误), '失败原因中文可读：' + (failed && failed.错误));
ok((bad.json?.书 || []).filter((x) => x.ok).every((x) => fs.existsSync(x.输出)), '失败不影响其余成品落盘');

console.log('【4】清单/参数用法错 → 退出码 1');
const badJson = path.join(tmp, 'bad.json');
fs.writeFileSync(badJson, '{ 这不是 JSON', 'utf8');
const r1 = runCli(['--batch', badJson, '--json'], { JINGSHUGE_HOME: home });
ok(r1.status === 1, '坏 JSON 退出码 1');
// M3：--json 时清单用法错也要在 stdout 给 {ok:false,错误}，不能只往 stderr 写。
let r1j = null; try { r1j = JSON.parse(r1.stdout); } catch (e) {}
ok(r1j && r1j.ok === false && /JSON/.test(r1j.错误 || ''), '坏 JSON 时 stdout 有 {ok:false,错误}（M3）');
const r2 = runBatch({ books: [] }, ['--json']);
ok(r2.code === 1, '空 books 退出码 1');
ok(r2.json && r2.json.ok === false && /books/.test(r2.json.错误 || ''), '空 books 时 stdout 有 {ok:false,错误}（M3）');
const r3 = runBatch({ books: [A] }, ['--json', '--jobs', '0']);
ok(r3.code === 1, '--jobs 0 退出码 1');
const r4 = runCli([A, '--batch', path.join(tmp, 'manifest.json')], { JINGSHUGE_HOME: home });
ok(r4.status === 1, '--batch 与单本路径混用 退出码 1');
const r5 = runCli([A, '--jobs', '4'], { JINGSHUGE_HOME: home });
ok(r5.status === 1, '--jobs 不配 --batch 退出码 1');

console.log('【5】裸数组清单 + 字符串条目（全局默认）');
const arr = runBatch([A, B], ['--json', '--out', out]);
ok(arr.code === 0 && arr.json && arr.json.成功 === 2, '裸数组清单两本成功');

console.log('【6】批量三格式：EPUB / AZW3 / KFX 经暂存搬移都落盘');
const fmtOut = path.join(tmp, 'fmtout');
// AZW3 / KFX 要靠 Rust 转换器（构建产物 jingshuge-convert.exe）。
// 干净克隆里没有它：这 3 条按「缺构建产物」跳过，别把缺工具算成功能坏了。
const HAS_CONV = !!EXE || fs.existsSync(CONV);
let convSkip = 0;
const okOrSkip = (cond, msg) => {
  if (cond) ok(true, msg);
  else if (!HAS_CONV) { convSkip++; console.log('  ⏭ ' + msg + '（缺 jingshuge-convert）'); }
  else ok(false, msg);
};
if (!HAS_CONV) console.log(' · 缺 jingshuge-convert.exe（node 源码/tools/convert-rs 构建），AZW3/KFX 3 条跳过');
const fm = runBatch({
  jobs: 3, out: fmtOut,
  books: [
    { file: A, title: '格式甲', fmt: 'epub' },
    { file: B, title: '格式乙', fmt: 'azw3' },
    { file: C, title: '格式丙', fmt: 'kfx' },
  ],
}, ['--json']);
okOrSkip(fm.code === 0 && fm.json && fm.json.成功 === 3, '三格式批量全成功（实际 ' + (fm.json && fm.json.成功) + '）');
const fBy = {};
for (const x of (fm.json?.书 || [])) fBy[x.书名] = x;
for (const [name, ext] of [['格式甲', 'epub'], ['格式乙', 'azw3'], ['格式丙', 'kfx']]) {
  const x = fBy[name];
  okOrSkip(x && x.ok && x.格式 === ext && fs.existsSync(x.输出) && fs.statSync(x.输出).size > 0,
    name + ' → ' + ext + ' 成品存在且非空');
}
const leftovers = fs.readdirSync(fmtOut).filter((n) => n.startsWith('.jsh-batch-'));
ok(leftovers.length === 0, '输出目录无 .jsh-batch 暂存残留');

console.log('【7】排版：预设 + 单项覆盖 + 全局默认，落进成品 CSS');
const typoOut = path.join(tmp, 'typoout');
const tm = runBatch({
  jobs: 3, out: typoOut, fmt: 'epub',
  books: [
    { file: A, title: '排版舒朗', preset: '舒朗' },
    { file: B, title: '排版自定义', preset: '紧凑', fontSize: 130, indent: 3 },
    { file: C, title: '排版默认' },
  ],
}, ['--json']);
ok(tm.code === 0 && tm.json && tm.json.成功 === 3, '排版三本全成功（实际 ' + (tm.json && tm.json.成功) + '）');
const tBy = {};
for (const x of (tm.json?.书 || [])) tBy[x.书名] = x;
const cssS = tBy['排版舒朗'] && epubCss(tBy['排版舒朗'].输出);
ok(cssS && cssS.includes('font-size: 105%;') && cssS.includes('line-height: 1.65; margin: 0 1.3em;'), '舒朗预设 CSS 生效');
const cssC = tBy['排版自定义'] && epubCss(tBy['排版自定义'].输出);
ok(cssC && cssC.includes('font-size: 130%;') && cssC.includes('text-indent: 3em;'), '单项覆盖预设（字号130/缩进3）');
ok(cssC && cssC.includes('line-height: 1.5;'), '紧凑预设未被覆盖项保留（行高1.5）');
const cssD = tBy['排版默认'] && epubCss(tBy['排版默认'].输出);
ok(cssD && cssD.includes('font-size: 100%;') && cssD.includes('line-height: 1.8; margin: 0 1.1em;') && cssD.includes('text-indent: 2em;'), '默认=标准，与旧版一致');
const tg = runBatch({ jobs: 1, out: typoOut, fmt: 'epub', preset: '舒朗', books: [{ file: A, title: '全局舒朗' }] }, ['--json']);
const cssG = tg.json && tg.json.书[0] && epubCss(tg.json.书[0].输出);
ok(cssG && cssG.includes('font-size: 105%;'), '清单全局 preset 生效');

console.log('【8】嵌入字体 / 自定义 CSS：进 zip + manifest + @font-face，默认不嵌');
// 字体来源：JSH_FONT > Windows 自带 marlett.ttf > 仓库自带的一款 .ttf（Linux / 无 Windows 字体时也能跑）
const FB_FONT = (() => {
  const bundled = path.resolve(here, '..', '源码', 'fonts');
  const cands = [process.env.JSH_FONT, 'C:/Windows/Fonts/marlett.ttf'];
  for (const n of ['lxgw-wenkai.ttf', 'zhuque-fangsong.ttf', '975maru-sc.ttf']) cands.push(path.join(bundled, n));
  return cands.find((p) => p && fs.existsSync(p)) || cands[1];
})();
const fbCssFile = path.join(tmp, 'custom.css');
fs.writeFileSync(fbCssFile, 'p { color: #333; }');
const fbOut = path.join(tmp, 'fontout');
const fb = runBatch({
  jobs: 2, out: fbOut, fmt: 'epub',
  books: [
    { file: A, title: '嵌字书', font: FB_FONT, css: fbCssFile },
    { file: B, title: '无嵌字书' },
  ],
}, ['--json']);
ok(fb.code === 0 && fb.json && fb.json.成功 === 2, '嵌字/无嵌字两本全成功');
const fbBy = {};
for (const x of (fb.json?.书 || [])) fbBy[x.书名] = x;
const fbEmb = fbBy['嵌字书'] && fbBy['嵌字书'].输出;
ok(fbEmb && epubNames(fbEmb).includes('OEBPS/fonts/embed.ttf'), '字体文件打进 epub（fonts/embed.ttf）');
const fbCss = fbEmb && epubCss(fbEmb);
ok(fbCss && fbCss.includes('@font-face') && fbCss.includes('src: url("fonts/embed.ttf")'), 'CSS 有 @font-face 指向嵌入字体');
ok(fbCss && fbCss.includes('font-family: "Book Font", "Songti SC"'), '正文 font-family 前置嵌入字体');
const fbOpf = fbEmb && epubEntry(fbEmb, 'OEBPS/content.opf');
ok(fbOpf && fbOpf.toString('utf8').includes('href="fonts/embed.ttf" media-type="font/ttf"'), 'OPF manifest 登记字体（font/ttf）');
ok(fbCss && fbCss.includes('p { color: #333; }'), '自定义 CSS 追加进成品');
const fbPlain = fbBy['无嵌字书'] && fbBy['无嵌字书'].输出;
const fbPlainCss = fbPlain && epubCss(fbPlain);
ok(fbPlain && !epubNames(fbPlain).some((n) => n.startsWith('OEBPS/fonts/')) && fbPlainCss && !fbPlainCss.includes('@font-face'), '不传字体则不嵌、无 @font-face（零回退）');
const fbBad = runBatch({ jobs: 1, out: fbOut, fmt: 'epub', books: [{ file: C, title: '坏字体', font: A }] }, ['--json']);
ok(fbBad.code === 2 && fbBad.json && fbBad.json.失败 === 1 && /字体格式不支持/.test(fbBad.json.书[0].错误 || ''), '非 ttf/otf/woff 给中文错误且隔离');

console.log('【9】清单带 UTF-8 BOM 也能解析（M1）');
const bomMp = path.join(tmp, 'bom.json');
const bomOut = path.join(tmp, 'bomout');
fs.writeFileSync(bomMp, '﻿' + JSON.stringify({ jobs: 1, out: bomOut, fmt: 'epub', books: [{ file: A, title: 'BOM书' }] }), 'utf8');
const bomR = runCli(['--batch', bomMp, '--json'], { JINGSHUGE_HOME: home });
let bomJ = null; try { bomJ = JSON.parse(bomR.stdout); } catch (e) {}
ok(bomR.status === 0 && bomJ && bomJ.成功 === 1, '带 BOM 的清单正常批量成功（M1）');

console.log('【10】假字体（改名 .ttf 的文本）按文件头拒绝（M4）');
const fakeFont = path.join(tmp, 'fake.ttf');
fs.writeFileSync(fakeFont, '这只是文本，不是字体文件', 'utf8');
const fakeOut = path.join(tmp, 'fakefontout');
const ff = runBatch({ jobs: 1, out: fakeOut, fmt: 'epub', books: [{ file: A, title: '假字体书', font: fakeFont }] }, ['--json']);
ok(ff.code === 2 && ff.json && ff.json.失败 === 1 && /字体文件无效|文件头/.test(ff.json.书[0].错误 || ''), '改名 .ttf 的文本被文件头校验拒绝（M4）');

console.log('【11】跨进程同名并发：5 进程同输出同书名 → 5 份不覆盖（M2）');
const concOut = path.join(tmp, 'concout');
fs.mkdirSync(concOut, { recursive: true });
function runProc(args) {
  return new Promise((resolve) => {
    const [cmd, ...pre] = cliPrefix();
    const e = { ...process.env, JINGSHUGE_HOME: home };
    if (fs.existsSync(CONV)) e.JINGSHUGE_CONVERT = CONV;
    const p = spawn(cmd, [...pre, ...args], { env: e, windowsHide: true });
    let out = '';
    p.stdout.on('data', (d) => { out += d; });
    p.stderr.on('data', () => {});
    p.on('close', (code) => resolve({ code, out }));
    p.on('error', () => resolve({ code: -1, out }));
  });
}
const concArgs = [A, '--title', '并发书', '--out', concOut, '--fmt', 'epub', '--json', '--no-history'];
const concRes = await Promise.all(Array.from({ length: 5 }, () => runProc(concArgs)));
const concFiles = fs.readdirSync(concOut).filter((n) => n.endsWith('.epub'));
ok(concRes.every((r) => r.code === 0), '5 个并发进程都成功');
ok(concFiles.length === 5, '同名并发产出 5 份成品（实际 ' + concFiles.length + '）');
ok(concFiles.every((n) => fs.statSync(path.join(concOut, n)).size > 0), '5 份成品都非空（无互相覆盖）');
ok(!fs.readdirSync(concOut).some((n) => n.includes('.jsh-tmp-')), '并发跑完不留 .jsh-tmp 临时文件');

console.log('【12】暂存目录：上次被强杀留下的 .jsh-batch-* 会被清掉，刚建的不能动');
{
  const so = path.join(tmp, 'sweepout');
  const stale = path.join(so, '.jsh-batch-99999-0');
  const fresh = path.join(so, '.jsh-batch-88888-0');
  fs.mkdirSync(stale, { recursive: true });
  fs.mkdirSync(fresh, { recursive: true });
  fs.writeFileSync(path.join(stale, '半截.epub'), 'half', 'utf8');
  // 两小时前 = 上次被强杀留下的；刚建的那个模拟「另一个进程正在跑」，不许删
  const twoHoursAgo = (Date.now() - 2 * 3600 * 1000) / 1000;
  fs.utimesSync(stale, twoHoursAgo, twoHoursAgo);

  const r = runBatch({ jobs: 1, out: so, fmt: 'epub', history: false, books: [{ file: A, title: '清扫书' }] }, ['--json']);
  ok(r.code === 0, '批量照常成功', String(r.code));
  ok(!fs.existsSync(stale), '两小时前的暂存目录被清掉（连同里面的半截成品）');
  ok(fs.existsSync(fresh), '刚建的暂存目录没被误删');
  ok(fs.readdirSync(so).filter((n) => n.endsWith('.epub')).length === 1, '书库里只多了一本成品');
}

fs.rmSync(tmp, { recursive: true, force: true });
console.log('');
if (convSkip) console.log(`（另 ${convSkip} 条因缺 jingshuge-convert 跳过，不计入条数）`);
console.log(`批量验收　${pass} 通过 / ${fail} 失败`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);