/* ============================================================================
 * proc_guard_test.mjs —— 外部进程上限（审计 M5）
 *
 *   node 验收脚本/proc_guard_test.mjs
 *
 * 两处「会永久挂着」的地方：
 *   ① CLI 调 jingshuge-convert（spawnSync）：加 timeout + maxBuffer
 *   ② 批量起子进程（spawn）：加定时 kill + 输出只留尾部 64 KB
 *
 * ①的接线用源码检查（真跑要一个会卡死的 exe，没法在仓库里带），②是真跑：
 * 起一个 `node -e "setTimeout(()=>{},60000)"` 看它会不会被掐掉。
 * ========================================================================== */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');

let pass = 0, fail = 0;
function ok(cond, name, extra) {
  if (cond) { pass++; console.log('  ✓ ' + name + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + name + (extra ? '　' + extra : '')); }
}

console.log('\n【1】转换器调用：timeout / maxBuffer 接线在位');
{
  const src = fs.readFileSync(path.join(ROOT, '源码', 'tools', 'lib.mjs'), 'utf8');
  ok(/CONVERT_TIMEOUT_MS/.test(src), '有可配置的超时常量（JSH_CONVERT_TIMEOUT_MS）');
  ok(/CONVERT_MAX_OUT/.test(src), '有输出上限常量（maxBuffer）');
  const m = /spawnSync\(exe,[\s\S]{0,300}?\}\)/.exec(src);
  const blk = m ? m[0] : '';
  ok(/timeout:\s*CONVERT_TIMEOUT_MS/.test(blk), 'spawnSync 传了 timeout');
  ok(/maxBuffer:\s*CONVERT_MAX_OUT/.test(blk), 'spawnSync 传了 maxBuffer');
  ok(/超时/.test(src) && /已中止/.test(src), '超时会给出中文提示（不是英文堆栈）');
}

console.log('\n【2】批量子进程：卡住会被掐掉');
{
  const BATCH = pathToFileURL(path.join(ROOT, '源码', 'tools', 'batch.mjs')).href;
  const { runChildRaw } = await import(BATCH);
  const t0 = Date.now();
  // 一个睡 60 秒的子进程；给它 800ms 上限
  const r = await runChildRaw([process.execPath, '-e', 'setTimeout(()=>{}, 60000)'], 800);
  const ms = Date.now() - t0;
  ok(r.code !== 0, '超时的子进程被判失败', `code=${r.code}`);
  ok(/已中止/.test(r.err), '错误里写明「已中止」', (r.err || '').trim().slice(-40));
  ok(ms < 8000, '确实被掐掉了（没有等满 60 秒）', `${ms} ms`);
}

console.log('\n【3】批量子进程：输出只留尾部，不会吃光内存');
{
  const BATCH = pathToFileURL(path.join(ROOT, '源码', 'tools', 'batch.mjs')).href;
  const { runChildRaw } = await import(BATCH);
  // 喷 400 KB，超出 2×64 KB 的保留阈值
  const r = await runChildRaw([process.execPath, '-e', `
    const chunk = 'x'.repeat(4096);
    let n = 0;
    const t = setInterval(() => {
      process.stdout.write(chunk);
      if (++n >= 100) { clearInterval(t); }
    }, 1);
  `], 30000);
  ok(r.out.length <= 64 * 1024 * 2 + 4096, 'stdout 被截到尾部（有上限）', `${r.out.length} 字符`);
  ok(r.out.length > 0, '尾部内容还在（不至于什么都不剩）');
}

console.log('\n【4】批量子进程：正常退出照常拿到输出与退出码');
{
  const BATCH = pathToFileURL(path.join(ROOT, '源码', 'tools', 'batch.mjs')).href;
  const { runChildRaw } = await import(BATCH);
  const r = await runChildRaw([process.execPath, '-e', 'console.log("hi"); process.exit(0)'], 30000);
  ok(r.code === 0, '退出码 0 透传', `code=${r.code}`);
  ok(/hi/.test(r.out), 'stdout 拿到');
}

console.log('\n' + '='.repeat(60));
console.log(`外部进程上限验收　通过 ${pass} / 失败 ${fail}`);
console.log('='.repeat(60));
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
