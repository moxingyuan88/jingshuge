/* ============================================================================
 * run_all.mjs —— 一条命令跑完源码级验收，并且**不许污染真实配置目录**
 *
 *   node 验收脚本/run_all.mjs              # 25 套（不含界面 e2e）
 *   node 验收脚本/run_all.mjs --with-e2e   # 连 e2e 一起（会自己起原型服务）
 *
 * 做三件事：
 *   1. **本进程与子进程都**把 `JINGSHUGE_HOME` 指到临时目录（子进程继承环境变量）；
 *   2. 跑前跑后各拍一张真实配置目录的快照，**多出来就红**并列出文件名 —— 这是硬门禁；
 *   3. **校验实际条数**：每套脚本收尾会打印 `__JSH_COUNT__=通过/总数`。
 *      · 套件文件缺失 → 红
 *      · 套件以退出码 2 声明「缺素材」→ 显式 SKIP，不计入总数
 *      · **部分依赖素材/构建产物**的套件（epub_in 缺参考成品、batch 缺转换器）在清单里
 *        写了「缺料时的最低条数」：跑到最低条数算**部分通过**，跑不到才算红。
 *        这样「干净克隆」不会因为缺素材假红，也不会因为少跑一半用例而假绿。
 *   汇总行里的总数是**实际跑过的条数**，不再写死一个对不上的数字。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REAL_HOME = path.join(os.homedir(), '.jingshuge');
const TMP_HOME = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-runall-'));
process.once('exit', () => {
  fs.rmSync(TMP_HOME, { recursive: true, force: true, maxRetries: 5 });
});
const WITH_E2E = process.argv.includes('--with-e2e');
let e2eCount = 0;   // 由 e2e 自己报的「总计通过 N」填，不再写死
let e2eSkipped = 0;

/** 真实配置目录里会变的两个地方：历史条数与明细文件清单 */
function snapshot() {
  const hist = path.join(REAL_HOME, 'history.json');
  const rep = path.join(REAL_HOME, 'reports');
  let n = 0;
  try { n = JSON.parse(fs.readFileSync(hist, 'utf8')).length; } catch (e) { n = 0; }
  let files = [];
  try { files = fs.readdirSync(rep).filter((f) => f.endsWith('.json')).sort(); } catch (e) { files = []; }
  return { n, files };
}

// [套件, 全素材条数, 缺素材/构建产物时的最低条数（不写=必须全过）]
const SUITES = [
  ['version_test.mjs', 58],
  ['check_tools.mjs', 29],
  ['regress_engine.mjs', 48],
  ['ad_test.mjs', 192],
  ['notes_test.mjs', 55],
  ['dup_test.mjs', 26],
  ['verse_test.mjs', 72],
  // 缺参考成品时只跑合成用例（23 条）；有参考成品是全 47 条
  ['epub_in_test.mjs', 47, 23],
  ['docx_test.mjs', 34],
  ['img_test.mjs', 45],
  ['font_test.mjs', 32],
  // 缺参考成品 / 转换器（构建产物）时只跑合成用例 26 条；有参考成品是全 29 条
  ['epub_check_test.mjs', 29, 26],
  ['epub_toc_test.mjs', 30],
  ['rules_test.mjs', 43],
  ['metadata_test.mjs', 29],
  ['zh_test.mjs', 28],
  ['sections_test.mjs', 32],
  ['guji_test.mjs', 11],
  // 缺 jingshuge-convert（构建产物）时强杀用例跑不了 31 条
  ['atomic_test.mjs', 33, 31],
  ['unzip_guard_test.mjs', 19],
  ['proc_guard_test.mjs', 12],
  ['zip_guard_test.mjs', 4],
  // 缺 jingshuge-convert（构建产物）时 AZW3/KFX 3 条过不了，其余 59 条照跑
  ['batch_test.mjs', 62, 59],
  ['update_test.mjs', 72],
  ['proto_auth_test.mjs', 8],
];

const before = snapshot();
console.log('净书阁 · 源码级验收全跑');
console.log('临时配置目录：' + TMP_HOME);
console.log('真实配置目录：' + REAL_HOME + `（跑前：历史 ${before.n} 条、明细 ${before.files.length} 个）`);
console.log('');

const env = { ...process.env, JINGSHUGE_HOME: TMP_HOME, JSH_DEV: '1',
  TEMP: TMP_HOME, TMP: TMP_HOME, TMPDIR: TMP_HOME, SHOT_OUT: '' };
const failed = [];
const skipped = [];
const partial = [];   // 缺素材/构建产物、只跑到最低条数的套件
let expectTotal = 0;

for (const [file, expect, expectMin] of SUITES) {
  const fp = path.join(HERE, file);
  if (!fs.existsSync(fp)) {
    // 缺套件是失败，不是「跳过」—— 否则删掉一个套件反而全绿
    failed.push({ file, out: '套件文件不存在' });
    console.log(`✗ ${file.padEnd(22)} 套件文件不存在（按失败处理）`);
    continue;
  }
  const t0 = Date.now();
  const r = spawnSync(process.execPath, [fp], { env, encoding: 'utf8', maxBuffer: 64 << 20 });
  const out = (r.stdout || '') + (r.stderr || '');
  const last = out.trim().split('\n').filter(Boolean).pop() || '';
  const ms = Date.now() - t0;
  if (r.status === 2) {
    // 套件自己声明缺素材（_corpus.mjs 的约定）：显式 SKIP，不算期望条数
    skipped.push(file);
    console.log(`⏭ ${file.padEnd(22)} 缺素材，显式跳过（SKIP）`);
    continue;
  }
  const m = out.match(/__JSH_COUNT__=(\d+)\/(\d+)/);
  const actualPass = m ? Number(m[1]) : -1;
  const actualTotal = m ? Number(m[2]) : -1;
  const min = expectMin == null ? expect : expectMin;
  if (r.status === 0 && m && actualPass === actualTotal && actualPass === expect) {
    expectTotal += actualPass;
    console.log(`✓ ${file.padEnd(22)} ${String(actualPass).padStart(3)} 项　${ms} ms　${last.replace(/__JSH_COUNT__=.*/, '').slice(0, 50)}`);
  } else if (r.status === 0 && m && actualPass === actualTotal && actualPass === min) {
    // 缺素材 / 缺构建产物：按最低条数算部分通过，并在汇总里注明，别当成全绿
    expectTotal += actualPass;
    partial.push(`${file}（${actualPass}/${expect}）`);
    console.log(`✓ ${file.padEnd(22)} ${String(actualPass).padStart(3)}/${expect} 项　${ms} ms　缺素材，部分通过`);
  } else {
    failed.push({ file, out });
    if (r.status !== 0) {
      console.log(`✗ ${file.padEnd(22)} 失败（退出码 ${r.status}）　${ms} ms`);
      const bad = out.split('\n').filter((l) => /✗|❌|失败|Error|throw/.test(l)).slice(0, 8);
      for (const b of bad) console.log('    ' + b.trim());
    } else if (!m) {
      console.log(`✗ ${file.padEnd(22)} 没有报告实际条数（缺 __JSH_COUNT__ 标记）`);
    } else if (actualPass !== actualTotal) {
      console.log(`✗ ${file.padEnd(22)} 有失败项：${actualPass}/${actualTotal}，期望 ${expect}`);
    } else {
      console.log(`✗ ${file.padEnd(22)} 条数对不上：实际 ${actualPass}/${actualTotal}，期望 ${expect}` +
        (expectMin == null ? '' : `（缺素材时最低 ${expectMin}）`));
    }
  }
}

// 界面 e2e：自己起原型服务、跑完关掉，同样隔离配置目录
if (WITH_E2E) {
  const { spawn } = await import('node:child_process');
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  // 探活用页面本身（静态文件不需要 token），别只探一个 API 接口 —— 页面 404 时接口照样能通
  const probe = async () => {
    try { const r = await fetch('http://127.0.0.1:8777/'); return r.ok; } catch (e) { return false; }
  };
  let e2eErr = '';
  if (await probe()) {
    // 端口被占时新服务会静默起不来，e2e 就连到旧服务、把明细写进旧服务的目录 —— 必须先拦住
    e2eErr = '8777 端口已经被别的服务占着（不是本次验收起的），先关掉它再跑';
  } else {
    const srv = spawn(process.execPath, [path.join(HERE, '..', '原型服务', 'server.js')], { env, stdio: 'ignore' });
    const stopServer = () => { if (srv.exitCode === null && !srv.killed) srv.kill(); };
    process.once('exit', stopServer);
    let up = false;
    for (let i = 0; i < 40; i++) {
      if (await probe()) { up = true; break; }
      await sleep(300);
    }
    if (!up) {
      e2eErr = '原型服务起不来';
    } else {
      // 认子进程：服务启动时把一次性 token 写进本次的临时配置目录；拿它调一次 /api/env，
      // 对得上、且子进程还活着，才是「自己人」。对不上说明响应的另有其人，不能往下跑。
      let mine = false;
      try {
        const tok = fs.readFileSync(path.join(TMP_HOME, 'proto-token'), 'utf8').trim();
        const r = await fetch('http://127.0.0.1:8777/api/env', { headers: { 'X-JSH-Token': tok } });
        mine = r.ok && srv.exitCode === null;
      } catch (e) { mine = false; }
      if (!mine) {
        e2eErr = '8777 上响应的不是本次起的原型服务（token 对不上或子进程已退出）';
      } else {
        const r = spawnSync(process.execPath, [path.join(HERE, 'e2e_suite.mjs')],
          { env, cwd: path.join(HERE, '..'), encoding: 'utf8', maxBuffer: 128 << 20 });
        const out = (r.stdout || '') + (r.stderr || '');
        const last = out.trim().split('\n').filter(Boolean).pop() || '';
        // 从「═══ 总计 通过 419 / 失败 0 ═══」里取真实条数，别再把数字写死在脚本里
        const m = out.match(/总计 通过 (\d+)/);
        if (m) e2eCount = Number(m[1]);
        const sm = out.match(/跳过 (\d+) 组/);
        if (sm) e2eSkipped = Number(sm[1]);
        if (r.status === 0) console.log(`✓ ${'e2e_suite.mjs'.padEnd(22)} ${e2eCount} 项${e2eSkipped ? `，跳过 ${e2eSkipped} 组` : ''}　${last.slice(0, 50)}`);
        else { failed.push({ file: 'e2e_suite.mjs', out }); console.log(`✗ e2e_suite.mjs　${last}`); }
      }
    }
    stopServer();
    process.off('exit', stopServer);
    for (let i = 0; i < 20; i++) { if (!(await probe())) break; await sleep(150); }
    if (await probe()) console.log('✗ 原型服务没关干净：8777 仍在响应（可能有别的服务占着）');
  }
  if (e2eErr) {
    console.log('✗ e2e_suite.mjs　' + e2eErr);
    failed.push({ file: 'e2e_suite.mjs', out: e2eErr });
  }
}

// ---- 污染门禁 ----
const after = snapshot();
const newFiles = after.files.filter((f) => before.files.indexOf(f) < 0);
console.log('');
if (after.n !== before.n || newFiles.length) {
  console.log('✗ 真实配置目录被写脏了：历史 ' + before.n + ' → ' + after.n +
    ' 条，多出明细 ' + newFiles.length + ' 个');
  for (const f of newFiles.slice(0, 10)) console.log('    ' + path.join(REAL_HOME, 'reports', f));
  failed.push({ file: '(污染门禁)', out: '真实配置目录被写脏' });
} else {
  console.log('✓ 真实配置目录没被动过（历史 ' + after.n + ' 条、明细 ' + after.files.length + ' 个，与跑前一致）');
}

if (skipped.length) console.log('⏭ 缺素材显式跳过：' + skipped.join('、'));
if (partial.length) console.log('◐ 部分通过（缺素材/构建产物，跑满最低条数）：' + partial.join('、'));
console.log('');
if (failed.length) {
  for (const failure of failed) {
    const errors = failure.out.split('\n').filter(line => /❌|验收中断/.test(line));
    if (errors.length) console.log(errors.join('\n'));
  }
  console.log('✗ 有 ' + failed.length + ' 套没过：' + failed.map((x) => x.file).join('、'));
  process.exit(1);
}
console.log('✓ 全部通过（源码级 ' + expectTotal + ' 项' +
  (WITH_E2E ? ' + e2e ' + e2eCount + ' 项' + (e2eSkipped ? '（跳过 ' + e2eSkipped + ' 组）' : '') : '；e2e 加 --with-e2e') +
  (skipped.length ? '；另有 ' + skipped.length + ' 套缺素材跳过' : '') + '）');
