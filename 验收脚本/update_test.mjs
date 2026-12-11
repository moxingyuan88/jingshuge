/* ============================================================================
 * update_test.mjs —— 检查更新（T15 · a 档）验收
 *
 *   node 验收脚本/update_test.mjs
 *
 * 只测 update.js 这一层：版本号比较、远端字段归一、五种坏情况安静失败、
 * 以及「没配地址就一个请求都不发」。真的打开浏览器在 Rust 侧，不在这里测。
 * 全程用假 fetch，不联网。
 * ========================================================================== */
import U from '../源码/src/update.js';

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const eq = (a, b, msg) => ok(a === b, msg, a === b ? '' : JSON.stringify(a) + ' ≠ ' + JSON.stringify(b));

const realFetch = globalThis.fetch;
const realAC = globalThis.AbortController;
let calls = 0;
function stub(fn) { calls = 0; globalThis.fetch = (...a) => { calls++; return fn(...a); }; }
function restore() { globalThis.fetch = realFetch; }
const json = (obj, status) => new Response(JSON.stringify(obj), { status: status || 200 });

console.log('\n【1】版本号');
{
  ok(U.parseVer('0.9.3') !== null, '0.9.3 认得出');
  ok(U.parseVer('v0.9.3') !== null, '带 v 也认');
  ok(U.parseVer('0.9') === null, '0.9 认不出（必须三段）');
  ok(U.parseVer('0.9.3-beta.1').pre === 'beta.1', '预发布后缀能取到');
  eq(U.cmpVer('0.9.10', '0.9.9'), 1, '0.9.10 比 0.9.9 新（按数字比，不按字符串）');
  eq(U.cmpVer('0.10.0', '0.9.9'), 1, '0.10.0 比 0.9.9 新');
  eq(U.cmpVer('v1.0.0', '1.0.0'), 0, 'v 前缀不影响相等');
  eq(U.cmpVer('0.9.3-beta.1', '0.9.3'), -1, '预发布比正式版旧');
  eq(U.cmpVer('abc', '1.0.0'), 0, '认不出的版本号按「不提示」处理');
}

console.log('\n【2】远端字段归一');
{
  const a = U.normalize({ version: 'v0.9.4', url: 'https://x/y', notes: '说明', date: '2026-12-11' });
  eq(a.version, '0.9.4', '版本号去掉 v');
  eq(a.url, 'https://x/y', 'url 原样保留');
  eq(a.notes, '说明', 'notes 保留');
  eq(U.normalize({ version: 'abc' }), null, '版本号不合法 → 整条作废');
  eq(U.normalize({ url: 'https://x' }), null, '缺 version → 作废');
  eq(U.normalize({ version: '0.9.4', url: 'javascript:alert(1)' }).url, '', 'javascript: 不接受');
  eq(U.normalize({ version: '0.9.4' }, 'https://page/dl').url, 'https://page/dl', '远端没写 url 时用兜底下载页');
  ok(U.normalize({ version: '0.9.4', notes: 'x'.repeat(400) }).notes.length === 400, 'notes 放到 2000 字以内（要够长才有「展开」的意义）');
  ok(U.normalize({ version: '0.9.4', notes: 'x'.repeat(3000) }).notes.length === 2000, 'notes 上限 2000 字');
}

console.log('\n【3】没配地址：一个请求都不发');
{
  // 起真仓库地址已经填进 update.js 了，所以这里显式给空串来测「没地址」这条线
  stub(() => { calls++; throw new Error('不该发请求'); });
  const r = await U.check({ url: '', current: '0.9.3' });
  eq(r.state, 'unconfigured', '状态是 unconfigured');
  eq(calls, 0, 'fetch 没有被调用');
  restore();
}

console.log('\n【3b】两个镜像：第一个挂了就试第二个');
{
  ok(Array.isArray(U.VERSION_URLS) && U.VERSION_URLS.length >= 2, '配了至少两个地址（raw + jsdelivr）');
  ok(U.VERSION_URLS[0].includes('raw.githubusercontent.com'), '第一个是 GitHub raw');
  ok(U.VERSION_URLS[1].includes('jsdelivr.net'), '第二个是 jsdelivr 兜底');

  let n = 0;
  const hit = [];
  stub((u) => {
    n++; hit.push(String(u));
    if (String(u).includes('raw.githubusercontent')) return Promise.reject(new TypeError('Failed to fetch'));
    return json({ version: '9.9.9', url: 'https://x/dl', notes: '从兜底地址拿到' });
  });
  const r = await U.check({ current: '1.0.0' });
  eq(r.state, 'newer', '第一个失败，第二个给到结果');
  eq(n, 2, '按顺序打了两个地址');
  ok(hit[0].includes('raw') && hit[1].includes('jsdelivr'), '顺序没反');

  // 两个都失败：安静返回 error，不抛
  n = 0;
  stub(() => { n++; return Promise.reject(new TypeError('Failed to fetch')); });
  const r2 = await U.check({ current: '1.0.0' });
  eq(r2.state, 'error', '两个都挂 → error');
  eq(n, 2, '只打两次（不重试、不循环）');
  restore();
}

console.log('\n【4】正常三种');
{
  stub(() => json({ version: '0.9.3', url: 'https://x/dl', notes: '同版' }));
  let r = await U.check({ url: 'https://x/v.json', current: '0.9.3' });
  eq(r.state, 'latest', '同版本 → latest');
  eq(calls, 1, '只发一次请求');

  stub(() => json({ version: '0.9.4', url: 'https://x/dl', notes: '修了两处', date: '2026-12-11' }));
  r = await U.check({ url: 'https://x/v.json', current: '0.9.3' });
  eq(r.state, 'newer', '远端更高 → newer');
  eq(r.latest, '0.9.4', '新版号带回来');
  eq(r.url, 'https://x/dl', '下载地址带回来');
  eq(r.notes, '修了两处', '更新说明带回来');

  stub(() => json({ version: '0.9.2', url: 'https://x/dl' }));
  r = await U.check({ url: 'https://x/v.json', current: '0.9.3' });
  eq(r.state, 'older', '本地是开发版 → older（界面不提示更新）');
  restore();
}

console.log('\n【5】请求形态：只发一个 GET，不带本机信息');
{
  let seen = null;
  stub((u, o) => { seen = { u, o }; return json({ version: '0.9.3' }); });
  await U.check({ url: 'https://x/v.json', current: '0.9.3' });
  eq(seen.o.method, 'GET', '方法是 GET');
  eq(seen.o.cache, 'no-store', '不缓存（避免拿到旧版本号）');
  ok(!seen.o.body && !seen.o.headers, '没有请求体、没有自定义头');
  eq(seen.u, 'https://x/v.json', '地址就是常量里那个');
  restore();
}

console.log('\n【6】五种坏情况：全部安静失败');
{
  stub(() => new Response('', { status: 404 }));
  let r = await U.check({ url: 'https://x/v.json', current: '0.9.3' });
  eq(r.state, 'error', '404 → error');
  eq(r.reason, 'http', '原因是 http');

  stub(() => new Response('<!doctype html><h1>404</h1>', { status: 200 }));
  r = await U.check({ url: 'https://x/v.json', current: '0.9.3' });
  eq(r.reason, 'parse', '返回 HTML → parse 失败');

  stub(() => json({ version: 'abc' }));
  r = await U.check({ url: 'https://x/v.json', current: '0.9.3' });
  eq(r.reason, 'shape', '字段缺失 / 版本号不合法 → shape');

  stub(() => Promise.reject(new TypeError('Failed to fetch')));
  r = await U.check({ url: 'https://x/v.json', current: '0.9.3' });
  eq(r.reason, 'network', '断网 → network');

  stub((u, o) => new Promise((_, rej) => {
    o.signal.addEventListener('abort', () => rej(new Error('aborted')));
  }));
  const t0 = Date.now();
  r = await U.check({ url: 'https://x/v.json', current: '0.9.3', timeout: 60 });
  const ms = Date.now() - t0;
  eq(r.reason, 'timeout', '超时 → timeout');
  ok(ms >= 50 && ms < 1500, '真的在 60ms 左右就断了', ms + 'ms');
  restore();
}

console.log('\n【7】启动时检查：偏好 + 一周节流');
{
  // Node 里没有 localStorage，走内存兜底；测试之间手工清干净
  U.setPref(false);
  eq(U.pref(), '0', '关 = 0');
  eq(U.setPref(true), '1', '开 = 1');
  eq(U.WEEK, 7 * 24 * 3600 * 1000, '一周 = 7×24h（用户定的频率）');

  const now = 1800000000000;
  U.markChecked(now);
  eq(U.lastChecked(), now, '记下了上次检查时间');
  eq(U.shouldAuto(now), false, '刚查过 → 不再查');
  eq(U.shouldAuto(now + U.WEEK - 1), false, '差 1 毫秒不到一周 → 不查');
  eq(U.shouldAuto(now + U.WEEK), true, '满一周 → 该查了');
  U.setPref(false);
  eq(U.shouldAuto(now + 10 * U.WEEK), false, '关掉后多久都不查');

  // 关着的时候 autoCheck 连 fetch 都不碰
  let calls = 0;
  stub(() => { calls++; return json({ version: '9.9.9' }); });
  const r0 = await U.autoCheck({ url: 'https://x/v.json', current: '0.9.3', now: now + 99 * U.WEEK });
  eq(r0.state, 'skipped', '偏好关着 → skipped');
  eq(calls, 0, '一个请求都没发');

  // 开着、刚查过：还是不发
  U.setPref(true); U.markChecked(now);
  const r1 = await U.autoCheck({ url: 'https://x/v.json', current: '0.9.3', now: now + 86400000 });
  eq(r1.state, 'skipped', '一周内 → skipped');
  eq(calls, 0, '仍然不发请求');

  // 开着、满一周：发一次，报有新版，并把时间往前推
  const r2 = await U.autoCheck({ url: 'https://x/v.json', current: '0.9.3', now: now + 8 * 86400000 });
  eq(r2.state, 'newer', '满一周 → 真去查，报有新版本');
  eq(r2.latest, '9.9.9', '带回远端版本号');
  eq(calls, 1, '只发一次');
  eq(U.lastChecked(), now + 8 * 86400000, '查完就把时间记成这一次');
  eq(U.shouldAuto(now + 8 * 86400000 + 1000), false, '查完当下再问 → 不用查了');

  // force：用户刚点了「开启」，不等一周
  U.markChecked(Date.now());
  const r3 = await U.autoCheck({ url: 'https://x/v.json', current: '0.9.3', force: true });
  eq(r3.state, 'newer', 'force=true 绕过节流（用户刚点开启时要立刻查一次）');

  // 失败也算查过 —— 别让断网时每开一次程序就打一次网
  calls = 0;
  stub(() => Promise.reject(new TypeError('Failed to fetch')));
  const before = Date.now();
  const r4 = await U.autoCheck({ url: 'https://x/v.json', current: '0.9.3', force: true });
  eq(r4.state, 'error', '断网 → 安静失败');
  ok(U.lastChecked() >= before, '失败也记时间（避免每次启动都重试）');
  restore();
}

console.log('\n【8】界面渲染（无 DOM 时不动）');
{
  eq(U.initUI(), false, 'Node 里没有 #updCheck，initUI 返回 false 而不是抛异常');
  eq(U.boot(), false, 'Node 里 boot() 直接 false');
  eq(U.showAsk(), false, '没有 DOM 时 showAsk() 返回 false，不抛');
  eq(U.showNew({ state: 'newer', latest: '9.9.9' }), false, '没有 DOM 时 showNew() 返回 false');
  eq(U.dot(true), false, '没有 #updDot 时 dot() 返回 false');
  eq(U.currentVersion(), '', '没有 #ver 时当前版本是空串');
}

globalThis.AbortController = realAC;
console.log(`\n═══ 更新检查 通过 ${pass} / 失败 ${fail} ═══`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
