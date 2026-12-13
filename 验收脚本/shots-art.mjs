/* ============================================================================
 * shots-art.mjs —— 美术与动效验收截图
 *
 *   设置 SHOT_OUT 为新的截图目录，再运行 node 验收脚本/shots-art.mjs。
 *
 * 自己起原型服务（配置目录指到临时目录，不碰用户真实的 %USERPROFILE%\.jingshuge），
 * 用**合成书**（make_sample_book.mjs 生成，不用真实小说）把六步 + 历史 / 关于 / 设置 /
 * 导出浮层走一遍，浅色、深色各出一套，存到指定的新目录。
 *
 * 用途：改了样式或动效之后，肉眼核对「有没有走样」，而不是只看 e2e 的断言。
 * ========================================================================== */
import { createHarness, sleep, loadBook } from './e2e_lib.mjs';
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
if (!process.env.SHOT_OUT) throw new Error('请用 SHOT_OUT 指定新的截图目录');
const OUT = path.resolve(process.env.SHOT_OUT);
if (fs.existsSync(OUT)) throw new Error('截图目录已存在，请指定新目录');
if (process.env.SHOT_BOOK && !fs.statSync(process.env.SHOT_BOOK).isFile()) throw new Error('请指定有效的样书');
const TMP_HOME = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-shots-'));
const TMP_OUT = path.join(TMP_HOME, 'export');
const BOOK = process.env.SHOT_BOOK || path.join(TMP_HOME, '样例-合成书.txt');
let srv;
process.once('exit', () => {
  if (srv && srv.exitCode === null && !srv.killed) srv.kill();
  fs.rmSync(TMP_HOME, { recursive: true, force: true, maxRetries: 5 });
});
fs.mkdirSync(TMP_OUT);
if (!process.env.SHOT_BOOK) {
  const r = spawnSync(process.execPath, [path.join(HERE, 'make_sample_book.mjs'), '200', BOOK], { encoding: 'utf8' });
  if (r.status !== 0) { console.error('造不出合成书：' + (r.stderr || r.stdout)); process.exit(1); }
}

srv = spawn(process.execPath, [path.join(HERE, '..', '原型服务', 'server.js')],
  { env: { ...process.env, JINGSHUGE_HOME: TMP_HOME, JSH_DEV: '1' }, stdio: 'ignore' });
let up = false;
for (let attempt = 0; attempt < 40 && srv.exitCode === null; attempt++) {
  await sleep(300);
  try {
    const token = fs.readFileSync(path.join(TMP_HOME, 'proto-token'), 'utf8').trim();
    const response = await fetch('http://127.0.0.1:8777/api/env', { headers: { 'X-JSH-Token': token } });
    if (response.ok && srv.exitCode === null) { up = true; break; }
  } catch {}
}
if (!up) throw new Error('本次原型服务未就绪，检查端口 8777 是否已被占用');
fs.mkdirSync(OUT);

const h = await createHarness(9421, OUT);
const { evalJS, shot, close } = h;
const next = (want) => evalJS(`(async()=>{const step=()=>document.querySelector('.stp.on')?.dataset.step;
  for(let i=0;i<80;i++){ if(step()===${JSON.stringify(want)}) break; document.getElementById('btnNext').click(); await new Promise(r=>setTimeout(r,150)); }
  return step();})()`);
const dismissAsk = () => evalJS(`(() => { const n = document.getElementById('updAskNo');
  if (n && !document.getElementById('updAsk').classList.contains('hide')) n.click(); return true; })()`);
const genCover = async () => {
  await evalJS(`document.getElementById('btnArtGen').click()`);
  for (let i = 0; i < 80; i++) {
    if (!(await evalJS(`document.getElementById('coverDiag').classList.contains('hide')`))) break;
    await sleep(200);
  }
};

try {
  await sleep(700);
  await dismissAsk();
  await shot('01-第1步-空-浅.png');
  await evalJS(`document.getElementById('drop').classList.add('over')`);
  await sleep(400);
  await shot('02-第1步-拖入中-浅.png');
  await evalJS(`document.getElementById('drop').classList.remove('over')`);

  await loadBook(evalJS, BOOK, '样例-合成书.txt', 200);
  await sleep(700);
  await shot('03-第2步-浅.png');
  await next('3'); await sleep(700);
  await shot('04-第3步-浅.png');
  await next('4'); await sleep(700);
  await genCover();
  await sleep(500);
  await shot('05-第4步-浅.png');
  await next('5'); await sleep(800);
  await shot('06-第5步-浅.png');
  await next('6'); await sleep(800);
  await shot('07-第6步-浅.png');

  // 导出到临时目录（不碰用户桌面\电子书）
  await evalJS(`(() => { const i = document.getElementById('outDir');
    i.value = ${JSON.stringify(TMP_OUT)}; i.dispatchEvent(new Event('input', { bubbles: true })); })()`);
  await evalJS(`document.getElementById('btnNext').click()`);
  for (let i = 0; i < 120; i++) {
    if (await evalJS(`document.getElementById('doneCard').classList.contains('on')`)) break;
    await sleep(250);
  }
  await sleep(900);
  await shot('08-导出完成-浅.png');

  await evalJS(`document.querySelector('nav button[data-view="history"]').click()`);
  await sleep(800);
  await shot('09-历史-浅.png');
  await evalJS(`document.querySelector('nav button[data-view="about"]').click()`);
  await sleep(700);
  await shot('10-关于-浅.png');
  await evalJS(`document.getElementById('btnSettings').click()`);
  await sleep(700);
  await shot('11-设置-浅.png');
  await evalJS(`document.getElementById('setClose').click()`);
  await sleep(400);
  await evalJS(`document.querySelector('nav button[data-view="home"]').click()`);
  await sleep(500);

  // 深色一套
  await evalJS(`document.getElementById('btnTheme').click()`);
  await sleep(1700);
  await shot('12-第1步-深.png');
  await loadBook(evalJS, BOOK, '样例-合成书.txt', 200);
  await sleep(700);
  await shot('13-第2步-深.png');
  await next('3'); await sleep(700);
  await shot('14-第3步-深.png');
  await next('4'); await sleep(700);
  await genCover();
  await sleep(500);
  await shot('15-第4步-深.png');
  await next('5'); await sleep(800);
  await shot('16-第5步-深.png');
  await next('6'); await sleep(800);
  await shot('17-第6步-深.png');
  await evalJS(`document.querySelector('nav button[data-view="about"]').click()`);
  await sleep(700);
  await shot('18-关于-深.png');

  console.log('截图完成 → ' + OUT);
} catch (e) {
  console.error('截图失败：' + e.message);
  process.exitCode = 1;
} finally {
  await close();
  srv.kill();
}
