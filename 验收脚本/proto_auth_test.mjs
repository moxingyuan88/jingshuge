/* ============================================================================
 * proto_auth_test.mjs —— 原型服务访问控制（审计 H1）
 *
 *   node 验收脚本/proto_auth_test.mjs
 *
 * 这个服务只给开发和验收用，但一旦在跑就是本机的读写面。四道闸各验一次：
 *   ① 没有 JSH_DEV=1 拒绝启动
 *   ② /api/* 不带 token → 403
 *   ③ 跨源 Origin → 403
 *   ④ 导出目录在白名单外 → 400
 *   ⑤ 同名成品自动顺延 (2)，不覆盖（H1 的「写接口复用占名」）
 *   ⑥ /api/read 已删除 → 404
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const SERVER = path.join(ROOT, '原型服务', 'server.js');
const PORT = 8800 + (process.pid % 900);
const HOME = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-auth-home-'));
const OUT = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-auth-out-'));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};

function payload(meta, bytes) {
  const m = Buffer.from(JSON.stringify(meta), 'utf8');
  const head = Buffer.alloc(4);
  head.writeUInt32LE(m.length, 0);
  return Buffer.concat([head, m, bytes]);
}

// ① 开发模式闸：不带 JSH_DEV 必须直接退出
{
  const env = Object.assign({}, process.env, { JINGSHUGE_HOME: HOME, PORT: String(PORT) });
  delete env.JSH_DEV;
  const r = spawnSync(process.execPath, [SERVER], { env, timeout: 8000, encoding: 'utf8' });
  ok(r.status !== 0 && /JSH_DEV/.test((r.stdout || '') + (r.stderr || '')),
    '没有 JSH_DEV=1 时拒绝启动', '退出码 ' + r.status);
}

// 起服务（独立端口 + 临时配置目录）
const env = Object.assign({}, process.env, { JSH_DEV: '1', JINGSHUGE_HOME: HOME, PORT: String(PORT) });
const srv = spawn(process.execPath, [SERVER], { env, stdio: 'ignore' });
const BASE = `http://127.0.0.1:${PORT}`;

async function up() {
  for (let i = 0; i < 50; i++) {
    try { const r = await fetch(BASE + '/'); if (r.ok) return true; } catch (e) { /* 还没起来 */ }
    await sleep(200);
  }
  return false;
}

try {
  ok(await up(), '原型服务起来了（JSH_DEV=1）');
  const TOKEN = fs.readFileSync(path.join(HOME, 'proto-token'), 'utf8').trim();
  ok(TOKEN.length >= 16, 'token 已写进配置目录 proto-token');

  const r1 = await fetch(BASE + '/api/env');
  ok(r1.status === 403, '不带 token 的 /api/* → 403', 'HTTP ' + r1.status);

  const r2 = await fetch(BASE + '/api/env', {
    headers: { 'X-JSH-Token': TOKEN, Origin: 'http://evil.example' },
  });
  ok(r2.status === 403, '跨源 Origin → 403', 'HTTP ' + r2.status);

  const evilDir = path.join(os.homedir(), 'AppData', 'Roaming', 'jsh-should-not-write-' + Date.now());
  const r3 = await fetch(BASE + '/api/export', {
    method: 'POST',
    headers: { 'X-JSH-Token': TOKEN, 'Content-Type': 'application/octet-stream' },
    body: payload({ title: '越界', fmt: 'epub', outDir: evilDir }, Buffer.from('PK\x03\x04x')),
  });
  ok(r3.status === 400 && !fs.existsSync(evilDir), '写到允许根外 → 400 且一个文件都没建', 'HTTP ' + r3.status);

  const epubBytes = Buffer.concat([Buffer.from('PK\x03\x04'), Buffer.from('fake-epub-body')]);
  const req = () => fetch(BASE + '/api/export', {
    method: 'POST',
    headers: { 'X-JSH-Token': TOKEN, 'Content-Type': 'application/octet-stream' },
    body: payload({ title: '重名测试', fmt: 'epub', outDir: OUT }, epubBytes),
  });
  const j1 = await (await req()).json();
  const j2 = await (await req()).json();
  const p1 = j1.rec && j1.rec.path;
  const p2 = j2.rec && j2.rec.path;
  ok(!!p1 && !!p2 && /重名测试\.epub$/.test(p1) && /重名测试\(2\)\.epub$/.test(p2)
    && fs.existsSync(p1) && fs.existsSync(p2)
    && fs.readFileSync(p1).equals(epubBytes) && fs.readFileSync(p2).equals(epubBytes),
  '同名成品自动顺延 (2)，两份都在且都是完整内容', (p1 || '') + ' / ' + (p2 || ''));

  const r6 = await fetch(BASE + '/api/read?path=' + encodeURIComponent('C:\\Windows\\win.ini'), {
    headers: { 'X-JSH-Token': TOKEN },
  });
  ok(r6.status === 404, '/api/read 已删除（任意文件读接口不存在）', 'HTTP ' + r6.status);
} finally {
  srv.kill();
  await sleep(300);
  try { fs.rmSync(HOME, { recursive: true, force: true }); } catch (e) { /* 忽略 */ }
  try { fs.rmSync(OUT, { recursive: true, force: true }); } catch (e) { /* 忽略 */ }
}

console.log('\n' + '='.repeat(60));
console.log(`原型服务访问控制验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
