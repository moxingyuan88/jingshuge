/* ============================================================================
 * version_test.mjs —— 版本号归一验收
 *
 *   node 验收脚本/version_test.mjs
 *
 * 守三件事：
 *   1. 真值只有 源码/version.json 一份，12 处字面量 + 7 处派生全部跟它一致；
 *   2. `--set` 能一次改完 12 处（写在临时沙盒里试，绝不碰真实源码）；
 *   3. 有一处没改到，核对必须红 —— 闸门得真会拦，不是摆设。
 *
 * 沙盒 = 把相关文件拷到临时目录再跑，真实源码一个字节都不动。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { checkAll, LITERAL, DERIVED, sourceVersion } from '../源码/tools/version.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const eq = (a, b, msg) => ok(a === b, msg, a === b ? '' : JSON.stringify(a) + ' ≠ ' + JSON.stringify(b));

// ---------------------------------------------------------------- 1. 唯一来源
console.log('\n【1】唯一来源');
{
  const v = sourceVersion();
  ok(!!v, '源码/version.json 读得出 x.y.z', v || '读不出');
  const raw = JSON.parse(fs.readFileSync(path.join(ROOT, '源码', 'version.json'), 'utf8'));
  eq(Object.keys(raw).join(','), 'version', 'version.json 只放 version 一个字段（别塞别的进去）');

  const verMjs = fs.readFileSync(path.join(ROOT, '源码', 'tools', 'ver.mjs'), 'utf8');
  ok(/from '\.\.\/version\.json'/.test(verMjs), 'ver.mjs 从 version.json 取，不写字面量');
  ok(!/\d+\.\d+\.\d+/.test(verMjs.replace(/\/\*[\s\S]*?\*\//g, '')), 'ver.mjs 正文里没有版本号字面量');
}

// ---------------------------------------------------------------- 2. 12 处字面量
console.log('\n【2】12 处字面量（静态 HTML / 构建元数据 / 命令转换工具 / 更新源清单 / README）');
{
  const r = checkAll();
  const v = r.version;
  ok(!!v, '核对器先认得出真值', v || '');
  const html = r.spots.filter((s) => s.rel.endsWith('index.html'));
  eq(html.length, 4, 'index.html 4 处都在表里（顶栏 / 关于页副标题 / 关于页版本行 / 设置抽屉）');
  for (const s of r.spots) {
    ok(s.ok, `${s.label}`, s.ok ? (s.value + (s.line ? `（第 ${s.line} 行）` : '')) : (s.value || '—') + '　' + s.why);
  }
}

// ---------------------------------------------------------------- 3. 7 处派生
console.log('\n【3】7 处派生（代码里不该再有字面量）');
{
  const r = checkAll();
  eq(r.derived.length, 4, '派生文件 4 个（main.rs ×3 / build.mjs / cli.mjs ×2 / server.js）');
  for (const d of r.derived) ok(d.ok, `${d.label}`, d.ok ? '' : d.why);
  eq(r.spots.length + 0, 12, '字面量 12 处（含 README 版本徽章）');
}

// ---------------------------------------------------------------- 4. 整体口径
console.log('\n【4】整体口径与命令行输出');
{
  const r = checkAll();
  ok(r.ok, '19 处此刻全绿');
  const run = spawnSync(process.execPath, [path.join(ROOT, '源码', 'tools', 'version.mjs')], { encoding: 'utf8' });
  eq(run.status, 0, 'version.mjs 核对退出码 0');
  ok(/19 处一致（12 处字面量 \+ 7 处派生）/.test(run.stdout), '命令行写明「19 处一致」', (run.stdout || '').trim().split('\n').pop());
  const js = spawnSync(process.execPath, [path.join(ROOT, '源码', 'tools', 'version.mjs'), '--json'], { encoding: 'utf8' });
  let j = null;
  try { j = JSON.parse(js.stdout); } catch (e) { /* 下面报 */ }
  ok(j && j.version === r.version && j.spots.length === 12 && j.derived.length === 4, '--json 输出机器可读结果');
}

// ---------------------------------------------------------------- 5. 沙盒：--set
const SANDBOX_FILES = [
  'version.json',              // 仓库根的更新源清单（version + url 两处）
  'README.md',
  '源码/version.json',
  '源码/package.json',
  '源码/src/index.html',
  '源码/src-tauri/Cargo.toml',
  '源码/src-tauri/Cargo.lock',
  '源码/src-tauri/tauri.conf.json',
  '源码/src-tauri/src/main.rs',
  '源码/tools/build.mjs',
  '源码/tools/cli.mjs',
  '源码/tools/ver.mjs',
  '源码/tools/version.mjs',
  '原型服务/server.js',
];
function makeSandbox() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-ver-'));
  for (const rel of SANDBOX_FILES) {
    const dst = path.join(tmp, rel);
    fs.mkdirSync(path.dirname(dst), { recursive: true });
    fs.copyFileSync(path.join(ROOT, rel), dst);
  }
  return tmp;
}
const sandbox = makeSandbox();
const sxVer = path.join(sandbox, '源码', 'tools', 'version.mjs');

console.log('\n【5】沙盒：--set 一次改完 12 处（真实源码不动）');
{
  const before = fs.readFileSync(path.join(ROOT, '源码', 'version.json'), 'utf8');
  const r = spawnSync(process.execPath, [sxVer, '--set', '1.2.3'], { encoding: 'utf8' });
  eq(r.status, 0, '--set 1.2.3 退出码 0');
  ok(/版本号 → 1\.2\.3/.test(r.stdout), '打印了新版本与逐文件改动条数');
  eq(fs.readFileSync(path.join(ROOT, '源码', 'version.json'), 'utf8'), before, '真实 version.json 没被动过');

  const c = JSON.parse(spawnSync(process.execPath, [sxVer, '--json'], { encoding: 'utf8' }).stdout);
  eq(c.version, '1.2.3', '沙盒 version.json → 1.2.3');
  eq(c.spots.filter((s) => s.ok).length, 12, '12 处字面量全部改成 1.2.3');
  ok(c.spots.every((s) => s.value === '1.2.3'), '逐处都是 1.2.3', c.spots.filter((s) => s.value !== '1.2.3').map((s) => s.label).join('、') || '');
  ok(c.ok, '改完自检全绿');

  const html = fs.readFileSync(path.join(sandbox, '源码', 'src', 'index.html'), 'utf8');
  eq((html.match(/v?1\.2\.3/g) || []).length, 4, 'index.html 里 4 处都换了');
  const conf = fs.readFileSync(path.join(sandbox, '源码', 'src-tauri', 'tauri.conf.json'), 'utf8');
  eq((conf.match(/1\.2\.3/g) || []).length, 2, 'tauri.conf.json 里 2 处都换了');
  ok(/^version = "1\.2\.3"$/m.test(fs.readFileSync(path.join(sandbox, '源码', 'src-tauri', 'Cargo.toml'), 'utf8')),
    'Cargo.toml 的包版本换了');
  ok(/"version": "1\.2\.3"/.test(fs.readFileSync(path.join(sandbox, '源码', 'package.json'), 'utf8')),
    'package.json 换了');
  ok(/name = "jingshuge"\nversion = "1\.2\.3"/.test(fs.readFileSync(path.join(sandbox, '源码', 'src-tauri', 'Cargo.lock'), 'utf8')),
    'Cargo.lock 换了（TOML 写法，别拿 JSON 的 `"version":` 去比）');
  ok(!/0\.9\.4/.test(fs.readFileSync(path.join(sandbox, '源码', 'version.json'), 'utf8')), 'version.json 换成 1.2.3');
}

console.log('\n【6】沙盒：漏改一处必须红');
{
  const p = path.join(sandbox, '源码', 'src', 'index.html');
  const text = fs.readFileSync(p, 'utf8');
  fs.writeFileSync(p, text.replace('<span>版本：<b>1.2.3</b></span>', '<span>版本：<b>0.9.4</b></span>'), 'utf8');
  const r = spawnSync(process.execPath, [sxVer, '--json'], { encoding: 'utf8' });
  eq(r.status, 1, '漏一处 → 退出码 1');
  const c = JSON.parse(r.stdout);
  eq(c.ok, false, '整体判红');
  const bad1 = c.spots.filter((s) => !s.ok);
  eq(bad1.length, 1, '只红那一处', bad1.map((s) => s.label).join('、'));
  ok(/关于页「版本：」/.test(bad1[0] ? bad1[0].label : ''), '报的是关于页「版本：」那处');
  // 改回去，后面接着用
  fs.writeFileSync(p, text, 'utf8');
  eq(JSON.parse(spawnSync(process.execPath, [sxVer, '--json'], { encoding: 'utf8' }).stdout).ok, true, '改回去又全绿');
}

console.log('\n【7】沙盒：非法版本号不落盘');
{
  const before = fs.readFileSync(path.join(sandbox, '源码', 'package.json'), 'utf8');
  for (const bad of ['1.2', 'v1.0.0', '', '1.2.3-beta']) {
    const r = spawnSync(process.execPath, [sxVer, '--set', bad], { encoding: 'utf8' });
    ok(r.status === 1 && /x\.y\.z/.test(r.stderr || ''), `--set 「${bad}」被拒（退出码 1 + 说明）`);
  }
  eq(fs.readFileSync(path.join(sandbox, '源码', 'package.json'), 'utf8'), before, '被拒时一个文件都没动');
  eq(JSON.parse(fs.readFileSync(path.join(sandbox, '源码', 'version.json'), 'utf8')).version, '1.2.3',
    'version.json 还是 1.2.3');
}

// ---------------------------------------------------------------- 8. 口径本身别写错
console.log('\n【8】表格与代码别打架');
{
  eq(LITERAL.length, 12, 'LITERAL 表 12 条');
  eq(DERIVED.length, 4, 'DERIVED 表 4 条（覆盖 7 处）');
  // index.html 那 4 条正则必须各命中一次，且互不重叠 —— 顺序搞错会「改了一处、另一处没动」
  const html = fs.readFileSync(path.join(ROOT, '源码', 'src', 'index.html'), 'utf8');
  for (const [, label, re] of LITERAL.filter((l) => l[0].endsWith('index.html'))) {
    const n = (html.match(new RegExp(re.source, 'g')) || []).length;
    eq(n, 1, `「${label}」在 index.html 里只命中一处`);
  }
}

fs.rmSync(sandbox, { recursive: true, force: true });
console.log(`\n═══ 版本号归一 通过 ${pass} / 失败 ${fail} ═══`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
