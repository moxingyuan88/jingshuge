/* ============================================================================
 * run_all.mjs —— 一条命令跑完源码级验收，并且**不许污染真实配置目录**
 *
 *   node 验收脚本/run_all.mjs              # 25 套（不含界面 e2e），期望 926 项
 *   node 验收脚本/run_all.mjs --with-e2e   # 连 e2e 一起（会自己起原型服务）
 *
 * 做三件事：
 *   1. **本进程与子进程都**把 `JINGSHUGE_HOME` 指到临时目录（子进程继承环境变量）；
 *   2. 跑前跑后各拍一张真实配置目录的快照，**多出来就红**并列出文件名 —— 这是硬门禁；
 *   3. **校验实际条数**（审计 M8）：每套脚本收尾会打印 `__JSH_COUNT__=通过/总数`，
 *      实际与期望不一致就红；套件文件缺失直接红；只有套件自己以退出码 2
 *      明确声明「缺素材」（_corpus.mjs 的 SKIP 约定）才跳过，并在末尾汇总。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REAL_HOME = path.join(os.homedir(), '.jingshuge');
const TMP_HOME = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-runall-'));
const WITH_E2E = process.argv.includes('--with-e2e');
let e2eCount = 0;   // 由 e2e 自己报的「总计通过 N」填，不再写死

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

const SUITES = [
  ['version_test.mjs', 55],
  ['check_tools.mjs', 29],
  ['regress_engine.mjs', 48],
  ['ad_test.mjs', 107],
  ['notes_test.mjs', 55],
  ['dup_test.mjs', 26],
  ['verse_test.mjs', 72],
  ['epub_in_test.mjs', 42],
  ['docx_test.mjs', 34],
  ['img_test.mjs', 45],
  ['font_test.mjs', 32],
  ['epub_check_test.mjs', 29],
  ['epub_toc_test.mjs', 30],
  ['rules_test.mjs', 30],
  ['metadata_test.mjs', 22],
  ['zh_test.mjs', 28],
  ['sections_test.mjs', 29],
  ['guji_test.mjs', 11],
  ['atomic_test.mjs', 33],
  ['unzip_guard_test.mjs', 13],
  ['proc_guard_test.mjs', 12],
  ['zip_guard_test.mjs', 4],
  ['batch_test.mjs', 60],
  ['update_test.mjs', 72],
  ['proto_auth_test.mjs', 8],
];

const before = snapshot();
console.log('净书阁 · 源码级验收全跑');
console.log('临时配置目录：' + TMP_HOME);
console.log('真实配置目录：' + REAL_HOME + `（跑前：历史 ${before.n} 条、明细 ${before.files.length} 个）`);
console.log('');

const env = Object.assign({}, process.env, { JINGSHUGE_HOME: TMP_HOME, JSH_DEV: '1' });
const failed = [];
const skipped = [];
let expectTotal = 0;

for (const [file, expect] of SUITES) {
  const fp = path.join(HERE, file);
  if (!fs.existsSync(fp)) {
    // 审计 M8：缺套件是失败，不是「跳过」—— 否则删掉一个套件反而全绿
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
  expectTotal += expect;
  const m = out.match(/__JSH_COUNT__=(\d+)\/(\d+)/);
  const actualPass = m ? Number(m[1]) : -1;
  const actualTotal = m ? Number(m[2]) : -1;
  if (r.status === 0 && m && actualPass === expect && actualTotal === expect) {
    console.log(`✓ ${file.padEnd(22)} ${String(actualPass).padStart(3)} 项　${ms} ms　${last.replace(/__JSH_COUNT__=.*/, '').slice(0, 50)}`);
  } else {
    failed.push({ file, out });
    if (r.status !== 0) {
      console.log(`✗ ${file.padEnd(22)} 失败（退出码 ${r.status}）　${ms} ms`);
      const bad = out.split('\n').filter((l) => /✗|❌|失败|Error|throw/.test(l)).slice(0, 8);
      for (const b of bad) console.log('    ' + b.trim());
    } else if (!m) {
      console.log(`✗ ${file.padEnd(22)} 没有报告实际条数（缺 __JSH_COUNT__ 标记）`);
    } else {
      console.log(`✗ ${file.padEnd(22)} 条数对不上：实际 ${actualPass}/${actualTotal}，期望 ${expect}`);
    }
  }
}

// 界面 e2e：自己起原型服务、跑完关掉，同样隔离配置目录
if (WITH_E2E) {
  const { spawn } = await import('node:child_process');
  const srv = spawn(process.execPath, [path.join(HERE, '..', '原型服务', 'server.js')], { env, stdio: 'ignore' });
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  let up = false;
  // 探活用页面本身（静态文件不需要 token），别只探一个 API 接口 —— 页面 404 时接口照样能通
  for (let i = 0; i < 40; i++) {
    try { const r = await fetch('http://127.0.0.1:8777/'); if (r.ok) { up = true; break; } } catch (e) { await sleep(300); }
  }
  if (!up) {
    console.log('✗ e2e_suite.mjs　原型服务起不来');
    failed.push({ file: 'e2e_suite.mjs', out: '原型服务起不来' });
  } else {
    const r = spawnSync(process.execPath, [path.join(HERE, 'e2e_suite.mjs')],
      { env, cwd: path.join(HERE, '..'), encoding: 'utf8', maxBuffer: 128 << 20 });
    const out = (r.stdout || '') + (r.stderr || '');
    const last = out.trim().split('\n').filter(Boolean).pop() || '';
    // 从「═══ 总计 通过 419 / 失败 0 ═══」里取真实条数，别再把数字写死在脚本里
    const m = out.match(/总计 通过 (\d+)/);
    if (m) e2eCount = Number(m[1]);
    if (r.status === 0) console.log(`✓ ${'e2e_suite.mjs'.padEnd(22)} ${e2eCount} 项　${last.slice(0, 50)}`);
    else { failed.push({ file: 'e2e_suite.mjs', out }); console.log(`✗ e2e_suite.mjs　${last}`); }
  }
  srv.kill();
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

fs.rmSync(TMP_HOME, { recursive: true, force: true });

if (skipped.length) console.log('⏭ 缺素材显式跳过：' + skipped.join('、'));
console.log('');
if (failed.length) {
  console.log('✗ 有 ' + failed.length + ' 套没过：' + failed.map((x) => x.file).join('、'));
  process.exit(1);
}
console.log('✓ 全部通过（源码级 ' + expectTotal + ' 项' + (WITH_E2E ? ' + e2e ' + e2eCount + ' 项' : '；e2e 加 --with-e2e') + '）');
