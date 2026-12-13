/* e2e 共享脚手架：Chrome headless + CDP 驱动。
 * 把原来 5 个 e2e 脚本里各自重复的 ~90 行启动/连接代码抽到这里，
 * 断言全部搬进 e2e_suite.mjs，旧脚本归档到 _拆分前备份/测试脚本归档/。
 * 依赖：原型服务 node ../原型服务/server.js 已启动（127.0.0.1:8777）。
 */
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';

// 换机器 / CI 用 JSH_CHROME=<chrome.exe 路径> 覆盖（本机路径不许写死进验收）
export const CHROME = process.env.JSH_CHROME || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
export const APP = 'http://127.0.0.1:8777';
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// 启动一个独立 Chrome 实例并连上 CDP。返回 { evalJS, shot, close }。
// outDir 给了才能截图；不给则 shot 为空操作。
export async function createHarness(port, outDir) {
  if (!fs.existsSync(CHROME)) {
    throw new Error('缺素材：找不到 Chrome（' + CHROME + '）。装一个 Chrome，或设 JSH_CHROME=<chrome.exe 路径>。');
  }
  if (outDir) fs.mkdirSync(outDir, { recursive: true });
  const PROFILE = fs.mkdtempSync(path.join(os.tmpdir(), 'jingshuge-e2e-' + port + '-'));
  const chrome = spawn(CHROME, [
    `--remote-debugging-port=${port}`, `--user-data-dir=${PROFILE}`,
    '--headless=new', '--no-first-run', '--window-size=1280,900', APP,
  ], { stdio: 'ignore' });

  async function getWs() {
    // 这台机器冷启动 Chrome 要 12~15 秒（以前 40 次 × 300ms 正好卡在边界上，
    // 偶发「连不上 Chrome」把整组判红）。放宽到 30 秒，只影响真失败时多等一会儿。
    for (let i = 0; i < 100; i++) {
      try {
        const list = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
        const pg = list.find((x) => x.type === 'page' && x.url.startsWith(APP));
        if (pg) return pg.webSocketDebuggerUrl;
      } catch {}
      await sleep(300);
    }
    throw new Error('连不上 Chrome（端口 ' + port + '）');
  }

  let ws;
  const close = async () => {
    try { ws?.close(); } catch {}
    if (chrome.exitCode === null && !chrome.killed) chrome.kill();
    await sleep(400);
    fs.rmSync(PROFILE, { recursive: true, force: true, maxRetries: 5 });
  };
  try {
    ws = new WebSocket(await getWs());
    await new Promise((resolve, reject) => { ws.onopen = resolve; ws.onerror = reject; });
  } catch (err) {
    await close();
    throw err;
  }
  let id = 0; const waiting = new Map();
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.id && waiting.has(m.id)) {
      const w = waiting.get(m.id); waiting.delete(m.id);
      m.error ? w.rej(new Error(m.error.message)) : w.res(m.result);
    }
  };
  const send = (m, p = {}) => new Promise((res, rej) => {
    const mid = ++id; waiting.set(mid, { res, rej });
    ws.send(JSON.stringify({ id: mid, method: m, params: p }));
  });
  const evalJS = async (expr) => {
    const r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || 'JS 异常');
    return r.result.value;
  };
  const shot = async (name) => {
    if (!outDir) return;
    const r = await send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(outDir, name), Buffer.from(r.data, 'base64'));
  };
  await send('Runtime.enable'); await send('Page.enable');
  // 主题默认改成「自动（跟随系统）」。headless 的 prefers-color-scheme 跟着宿主系统走，
  // 宿主机是深色时整套断言（宣纸底、白卡片）都会翻车 —— 这里把系统偏好钉成浅色，
  // 要测深色/自动跟随的组自己再 Emulation.setEmulatedMedia 覆盖。
  await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: 'light' }] });
  await sleep(1500);
  // 页面可能在 emulation 生效前就按宿主系统的深色渲染过了，这里让主题按「已钉成浅色」的偏好重算一次
  try { await evalJS(`applyTheme(SET.theme)`); } catch { /* 页面还没起来就算了，下面各步自己等 */ }

  return { evalJS, shot, close, send };
}

// 拖入一个 TXT 文件并等到进入第 2 步（各脚本共用的载入动作）。
export async function loadBook(evalJS, file, name, tries = 500) {
  const b64 = fs.readFileSync(file).toString('base64');
  await evalJS(`(async()=>{
    const bin = Uint8Array.from(atob(${JSON.stringify(b64)}), c=>c.charCodeAt(0));
    const f = new File([bin], ${JSON.stringify(name)}, {type:'text/plain'});
    const dt = new DataTransfer(); dt.items.add(f);
    document.getElementById('drop').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true}));
    for(let i=0;i<${tries};i++){ if(document.querySelector('.stp.on')?.dataset.step==='2') break; await new Promise(r=>setTimeout(r,250)); }
  })()`);
  return b64;
}
