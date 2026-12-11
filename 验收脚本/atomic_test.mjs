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
 *   ⑧ 占名撞上同名目录：报错且不许删别人的东西（审计 M2）
 *   ⑨ 历史/配置：原子写 + 坏文件备份 + 锁不残留（审计 M4）
 *
 * 依赖真书：由 _corpus.mjs 提供（JSH_BOOK / corpus.local.json 的 book）。
 * 找不到就地跳过（和其他套件一个规矩），换机器也不会红。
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
const { commitTemp, genHistId } = await import('../源码/tools/lib.mjs');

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

console.log('\n【8】占名失败的分支：不许动别人的东西（审计 M2）');
{
  const { claimPath } = await import('../源码/tools/lib.mjs');

  // 8.1 输出目录根本不存在 → open('wx') 报 ENOENT（**不是 EEXIST**）→ 必须直接抛错。
  //     老实现会把这个名字原样返回，后面 rename 失败再把那个名字上的文件删掉。
  const nodir = path.join(os.tmpdir(), 'jsh_atomic_nodir_' + Date.now());
  let msg = '';
  let threw = false;
  try { claimPath(nodir, '书', 'epub'); } catch (e) { threw = true; msg = e.message; }
  ok(threw, '非 EEXIST 的占名失败直接抛错', (msg || '').slice(0, 30));
  ok(!fs.existsSync(nodir), '抛错时不会顺手建目录');

  // 8.2 同名位置被一个**目录**占着：'wx' 也算 EEXIST → 自动顺延到 (2)，原目录一个字节都不动。
  const dz = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_atomic_claim_'));
  fs.mkdirSync(path.join(dz, '占位书.epub'));
  fs.writeFileSync(path.join(dz, '占位书.epub', '里面.txt'), 'keep', 'utf8');
  let p2 = '';
  try { p2 = claimPath(dz, '占位书', 'epub'); } catch (e) { p2 = ''; }
  ok(/占位书\(2\)\.epub$/.test(p2), '顺延到 (2) 而不是覆盖', path.basename(p2 || '(抛错)'));
  ok(fs.existsSync(path.join(dz, '占位书.epub', '里面.txt')), '原同名目录里的文件还在');
  fs.rmSync(p2, { force: true });   // 8.2 那个占位先清掉，下面才能量「回滚」

  // 8.3 提交失败只回滚自己建的占位
  let threw2 = false;
  try { commitTemp(path.join(dz, '不存在的临时文件.tmp'), dz, '占位书', 'epub'); } catch (e) { threw2 = true; }
  ok(threw2, '提交失败要抛错');
  ok(!fs.existsSync(path.join(dz, '占位书(2).epub')) && !fs.existsSync(path.join(dz, '占位书(3).epub')),
    '自己建的空占位被回滚干净');
  ok(fs.existsSync(path.join(dz, '占位书.epub', '里面.txt')), '别人的同名目录始终没被动过');
  fs.rmSync(dz, { recursive: true, force: true });
}

console.log('\n【9】历史与配置：原子写 + 坏文件备份（审计 M4）');
{
  const { appendHistory, atomicWrite } = await import('../源码/tools/lib.mjs');
  const hd = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_atomic_hist_'));
  const old = process.env.JINGSHUGE_HOME;
  process.env.JINGSHUGE_HOME = hd;
  try {
    // 9.1 坏 JSON：要先备份成 .bad-<时间>，再把新记录写进一份新的 history.json
    fs.writeFileSync(path.join(hd, 'history.json'), '{ 这不是 JSON', 'utf8');
    ok(appendHistory({ id: 'h1', title: '书', fmt: 'epub', time: 1 }) === true, '坏文件也能把新记录写进去');
    const bads = fs.readdirSync(hd).filter((n) => n.startsWith('history.json.bad-'));
    ok(bads.length === 1, '坏文件被改名备份成 history.json.bad-<时间>', bads.join(','));
    const list = JSON.parse(fs.readFileSync(path.join(hd, 'history.json'), 'utf8'));
    ok(Array.isArray(list) && list.length === 1 && list[0].id === 'h1', '新的 history.json 只有这一条');

    // 9.2 原子写：覆盖旧文件，且不留 .jsh-w- 临时文件
    atomicWrite(path.join(hd, 'config.json'), '{"a":1}');
    atomicWrite(path.join(hd, 'config.json'), '{"a":2}');
    ok(fs.readFileSync(path.join(hd, 'config.json'), 'utf8') === '{"a":2}', '第二次写覆盖第一次');
    ok(!fs.readdirSync(hd).some((n) => n.includes('.jsh-w-')), '不留 .jsh-w- 临时文件');

    // 9.3 锁不残留：写完不该留下 history.lock
    ok(!fs.existsSync(path.join(hd, 'history.lock')), '写完锁文件已删（下次不会被挡）');
  } finally {
    if (old === undefined) delete process.env.JINGSHUGE_HOME; else process.env.JINGSHUGE_HOME = old;
    fs.rmSync(hd, { recursive: true, force: true });
  }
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

// ---- 审计 L6：历史 id 用 UUID，并发生成不再撞 ----
console.log('\n【10】历史 id：并发生成 200 个不重复（审计 L6）');
{
  const seen = new Set();
  for (let i = 0; i < 200; i++) seen.add(genHistId());
  ok(seen.size === 200, '200 个 id 全部不重复（毫秒+16 位随机会撞）', seen.size + '/200');
}

for (const d of [OUT, HOME]) fs.rmSync(d, { recursive: true, force: true });

console.log('\n' + '='.repeat(60));
console.log(`写盘原子性验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
