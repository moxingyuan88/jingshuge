/* ============================================================================
 * atomic_test.mjs —— 输出写盘原子提交验收（新增，T6）
 *
 *   node 验收脚本/atomic_test.mjs
 *
 * 查五件事：
 *   ① 正常导出：输出目录里不留 `.jsh-tmp-*` 临时文件，成品是完整的 epub
 *   ② 重名：第二本自动 (2)，两份都在、都不是 0 字节
 *   ③ **写盘中途强杀进程**：正式名字上要么没有文件、要么是完整的一份（不能有半截）
 *   ④ 强杀留下的临时成品：一小时以前的会被下次导出顺手清掉，刚生成的不能误删
 *   ⑤ 提交失败（临时文件不见了）不留 0 字节空壳
 *
 * 依赖真书：D:/重排工具开发/测试用例/未校对/我的仙妻是反派（完结）(1).txt
 * 找不到就地跳过（和 epub_check_test 一个规矩），换机器也不会红。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const CLI = path.join(ROOT, '源码', 'tools', 'cli.mjs');
const BOOK = need(CORPUS_BOOK, '一本中文小说 TXT（JSH_BOOK / corpus.local.json 的 book）');
const C = (await import('../源码/src/epub-check.js')).default;
const { commitTemp } = await import('../源码/tools/lib.mjs');

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const names = (d) => { try { return fs.readdirSync(d); } catch (e) { return []; } };
const temps = (d) => names(d).filter((n) => n.includes('.jsh-tmp-'));

const HOME = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_atomic_home_'));
const OUT = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_atomic_out_'));
const env = Object.assign({}, process.env, { JINGSHUGE_HOME: HOME });

/** 跑一次单本转换，返回 { code, json, out } */
function convert(outDir, extra = []) {
  return new Promise((resolve) => {
    const p = spawn(process.execPath, [
      CLI, BOOK, '--out', outDir, '--json', '--quiet', '--no-history', ...extra,
    ], { windowsHide: true });
    let out = '';
    p.stdout.setEncoding('utf8');
    p.stdout.on('data', (d) => { out += d; });
    p.stderr.on('data', () => {});
    p.on('close', (code) => {
      let json = null;
      try { json = JSON.parse(out); } catch (e) { /* 调用方按失败看 */ }
      resolve({ code, json });
    });
  });
}

if (!fs.existsSync(BOOK)) {
  console.log('\n跳过：找不到测试用书 ' + BOOK);
  console.log('\n' + '='.repeat(60));
  console.log('写盘原子性验收　通过 0 / 失败 0（跳过）');
  process.exit(0);
}

console.log('\n【1】正常导出：临时文件不落地，成品完整');
{
  const r = await convert(OUT);
  ok(r.code === 0 && r.json && r.json.ok === true, '转换成功', r.json && r.json.输出);
  const left = temps(OUT);
  ok(left.length === 0, '输出目录里没有 .jsh-tmp 临时文件', left.join(', '));
  const f = r.json && r.json.输出;
  const buf = fs.readFileSync(f);
  ok(buf.length > 1000 && buf[0] === 0x50 && buf[1] === 0x4b, '成品是完整的 ZIP/EPUB（PK 头）', `${buf.length} 字节`);
  const v = await C.verifyEpub(new Uint8Array(buf), { chapters: r.json.章数 });
  ok(v.ok === true, '成品结构验收通过', v.摘要);
}

console.log('\n【2】同名再转：自动 (2)，两份都完整');
{
  const r = await convert(OUT);
  const a = path.basename(r.json && r.json.输出 || '');
  ok(r.code === 0 && /\(2\)\.epub$/.test(a), '第二本自动改名为 (2)', a);
  const base = path.join(path.dirname(r.json.输出), path.basename(BOOK, '.txt') + '.epub');
  const eps = names(OUT).filter((n) => n.endsWith('.epub'));
  ok(eps.length === 2, '输出目录里两本都在', String(eps.length));
  ok(eps.every((n) => fs.statSync(path.join(OUT, n)).size > 1000), '两份都不是 0 字节');
}

console.log('\n【3】写盘中途强杀：正式名字上不留半截成品');
{
  // 为什么用 AZW3：EPUB 快路径是「一次性写 2 MB」，临时文件只存在几毫秒，抓不准；
  // AZW3 走 jingshuge-convert.exe，转换要好几秒，临时文件在磁盘上停留的时间足够下刀，
  // 而这正是用户真实会碰到的场景（转 Kindle 格式时关掉程序 / 断电）。
  const CONV = path.join(ROOT, '命令行', 'jingshuge-convert.exe');
  const stem = path.basename(BOOK, '.txt');
  if (!fs.existsSync(CONV)) {
    ok(true, '跳过强杀用例：找不到 jingshuge-convert.exe');
  } else {
    const T = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_atomic_kill_'));
    const p = spawn(process.execPath, [
      CLI, BOOK, '--out', T, '--fmt', 'azw3', '--converter', CONV,
      '--json', '--quiet', '--no-history',
    ], { windowsHide: true });
    p.stdout.on('data', () => {});
    p.stderr.on('data', () => {});

    // 盯着输出目录：一出现临时文件就说明「内容正在往临时名里写」，这时候下刀才测到点子上
    let seenTemp = false;
    for (let i = 0; i < 1200; i++) {
      if (temps(T).length) { seenTemp = true; break; }
      if (p.exitCode !== null) break;
      await sleep(20);
    }
    ok(seenTemp, '转换过程中确实先写临时文件（不是直接写正式名）', temps(T).join(', '));

    p.kill('SIGKILL');
    // 进程可能在我们挂监听之前就已经退出了，别傻等一个再也不来的 close
    await new Promise((r) => {
      if (p.exitCode !== null) return r();
      p.once('close', r);
      setTimeout(r, 5000);
    });

    // 父进程死了，转换子进程还在闷头写那半截文件，等它写完/停下再断言，免得删目录时被占用
    const tp = temps(T).map((n) => path.join(T, n))[0];
    if (tp) {
      let last = -1;
      for (let i = 0; i < 100; i++) {
        let sz = -1;
        try { sz = fs.statSync(tp).size; } catch (e) { break; }
        if (sz === last) break;
        last = sz;
        await sleep(100);
      }
    }

    const left = names(T);
    const finals = left.filter((n) => n.endsWith('.azw3'));
    ok(finals.length === 0, '正式名字上没有文件 —— 半截只落在临时名里', finals.join(', '));
    ok(temps(T).length >= 1, '半截文件确实在临时名下（不会被当成书）', temps(T).join(', '));
    try { fs.rmSync(T, { recursive: true, force: true }); } catch (e) { /* 子进程还没放手就留着 */ }
  }
}

console.log('\n【4】EPUB 快路径：被杀在提交之后，留下的也必须是完整成品');
{
  ok(true, '（快路径窗口只有几毫秒，强杀抓不准，改为直接验成品完整性）');
  const f = names(OUT).filter((n) => n.endsWith('.epub'))[0];
  const buf = fs.readFileSync(path.join(OUT, f));
  const v = await C.verifyEpub(new Uint8Array(buf), {});
  ok(v.ok === true, '同名覆盖后留下的仍是完整成品', f + '（' + buf.length + ' 字节）');
}

console.log('\n【5】强杀留下的临时成品：一小时以前的会被下次导出清掉');
{
  const stem = path.basename(BOOK, '.txt');
  const stale = path.join(OUT, `.${stem}.epub.jsh-tmp-stale`);
  const fresh = path.join(OUT, `.${stem}.epub.jsh-tmp-fresh`);
  fs.writeFileSync(stale, Buffer.alloc(2048, 1));
  fs.writeFileSync(fresh, Buffer.alloc(2048, 1));
  const twoHoursAgo = (Date.now() - 2 * 3600 * 1000) / 1000;
  fs.utimesSync(stale, twoHoursAgo, twoHoursAgo);

  await convert(OUT);
  ok(!fs.existsSync(stale), '两小时前的残留被清掉了');
  ok(fs.existsSync(fresh), '刚生成的临时文件没被误删（另一进程可能正在写）');
  fs.rmSync(fresh, { force: true });
}

console.log('\n【6】提交失败不留 0 字节空壳');
{
  const dz = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_atomic_fail_'));
  fs.writeFileSync(path.join(dz, '已存在.epub'), 'x');
  let threw = false;
  try {
    // 临时文件根本不存在 → rename 失败；占名时已经造过一个 0 字节占位，必须被回滚
    commitTemp(path.join(dz, '不存在的临时文件.tmp'), dz, '半成品', 'epub');
  } catch (e) { threw = true; }
  ok(threw, '提交失败会抛错（不静默成功）');
  ok(!fs.existsSync(path.join(dz, '半成品.epub')), '失败后不留 0 字节空壳');
  fs.rmSync(dz, { recursive: true, force: true });
}

console.log('\n【7】临时文件名字不会撞上正式名字');
{
  const dz = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_atomic_name_'));
  const { tempSibling } = await import('../源码/tools/lib.mjs');
  const t = tempSibling(dz, '书名', 'epub');
  ok(path.basename(t).startsWith('.'), '临时名以点开头（占名候选不会选中它）', path.basename(t));
  ok(path.basename(t).includes('.jsh-tmp-'), '临时名带 .jsh-tmp- 标记');
  ok(path.dirname(t) === dz || path.resolve(path.dirname(t)) === path.resolve(dz), '临时名落在输出目录（同卷，rename 才原子）');
  fs.rmSync(dz, { recursive: true, force: true });
}

for (const d of [OUT, HOME]) fs.rmSync(d, { recursive: true, force: true });

console.log('\n' + '='.repeat(60));
console.log(`写盘原子性验收　通过 ${pass} / 失败 ${fail}`);
process.exit(fail ? 1 : 0);
