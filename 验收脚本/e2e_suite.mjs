/* 界面验收合并套件（重写）
 * 用法：node 验收脚本/e2e_suite.mjs
 * 依赖：原型服务 node ../原型服务/server.js 已启动（127.0.0.1:8777）。
 *       它直接读 源码/src，不用再 cp 副本。
 * 原来 5 个脚本（e2e_steps/new/v3/vol/rows）的断言全部搬到这里，共用 e2e_lib.mjs 脚手架；
 * 每组仍用独立 Chrome 实例，保证状态隔离与旧脚本一致。旧脚本已归档。
 */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { createRequire } from 'node:module';
import { createHarness, loadBook, sleep } from './e2e_lib.mjs';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

// 从成品 epub 取指定条目（epub.js local header 带尺寸，无 data descriptor）
function epubEntry(file, want) {
  const buf = fs.readFileSync(file);
  let off = 0;
  while (off + 30 <= buf.length && buf.readUInt32LE(off) === 0x04034b50) {
    const method = buf.readUInt16LE(off + 8);
    const csize = buf.readUInt32LE(off + 18);
    const nlen = buf.readUInt16LE(off + 26);
    const elen = buf.readUInt16LE(off + 28);
    const name = buf.toString('utf8', off + 30, off + 30 + nlen);
    const ds = off + 30 + nlen + elen;
    if (name === want) {
      const data = buf.subarray(ds, ds + csize);
      return method === 8 ? zlib.inflateRawSync(data) : Buffer.from(data);
    }
    off = ds + csize;
  }
  return null;
}
function epubNames(file) {
  const buf = fs.readFileSync(file);
  const names = [];
  let off = 0;
  while (off + 30 <= buf.length && buf.readUInt32LE(off) === 0x04034b50) {
    const csize = buf.readUInt32LE(off + 18);
    const nlen = buf.readUInt16LE(off + 26);
    const elen = buf.readUInt16LE(off + 28);
    names.push(buf.toString('utf8', off + 30, off + 30 + nlen));
    off = off + 30 + nlen + elen + csize;
  }
  return names;
}
function epubCss(file) {
  const b = epubEntry(file, 'OEBPS/style.css');
  return b ? b.toString('utf8') : null;
}

// 轮询等条件成立（布局/切步在负载下比固定 sleep 慢），避免偶发假红
async function waitFor(evalJS, expr, ms = 5000) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    if (await evalJS(expr)) return true;
    await sleep(150);
  }
  return false;
}

const BOOK = need(CORPUS_BOOK, '一本 800+ 章的中文小说 TXT（book）');
const BOOK2 = need(CORPUS_BOOK2 || CORPUS_BOOK, '一本 200~400 章的中文小说 TXT（book2）');
const require = createRequire(import.meta.url);
const E = require('../源码/src/engine.js');
const COVER = (() => {
  const cands = [
    path.join(process.cwd(), '源码', 'src-tauri', 'icons', 'icon.png'),
    path.join(process.cwd(), 'src-tauri', 'icons', 'icon.png'),
    path.join(process.cwd(), '参考资料', '参考成品-重塑千禧年代_封面重编号版.epub'),
  ];
  return cands.find((p) => fs.existsSync(p)) || cands[0];
})();
const OUT = process.env.SHOT_OUT || '';
const workDir = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-'));
process.once('exit', () => {
  fs.rmSync(workDir, { recursive: true, force: true, maxRetries: 5 });
});
Object.assign(process.env, { TEMP: workDir, TMP: workDir, TMPDIR: workDir });

let pass = 0, fail = 0, skipped = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

// ════════════════════════════════════════════════════════════════ 步骤流程（原 e2e_steps）
async function groupSteps() {
  const h = await createHarness(9350, OUT);
  const { evalJS, shot } = h;
  const stepState = () => evalJS(`({
    step: document.querySelector('.stp.on')?.dataset.step,
    hint: document.getElementById('stepHint').textContent,
    visible: [...document.querySelectorAll('.step')].filter(e=>!e.classList.contains('hide')).map(e=>e.dataset.step),
    prevDisabled: document.getElementById('btnPrev').disabled,
    nextDisabled: document.getElementById('btnNext').disabled,
    nextText: document.getElementById('btnNext').textContent,
    bodyScroll: document.documentElement.scrollHeight > window.innerHeight + 2,
  })`);
  try {
    console.log('\n【1】初始停在第 1 步');
    let s = await stepState();
    ok(s.step === '1', `当前步骤 = ${s.step}`);
    ok(s.visible.length === 1 && s.visible[0] === '1', '只显示第 1 步内容');
    ok(s.prevDisabled, '「上一步」禁用');
    ok(s.nextDisabled === false, '「下一步」可点（未载入时点了给提示）');
    ok(!s.bodyScroll, '页面不整体下滑');
    ok(s.hint.includes('1') && s.hint.includes('6'), `提示：${s.hint}`);
    await shot('01-第1步-选择文件.png');

    console.log('\n【2】没载入文件时点「下一步」应被拦住');
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(300);
    s = await stepState();
    ok(s.step === '1', '仍停在第 1 步');
    ok(await evalJS(`!document.getElementById('loadNote').classList.contains('hide')`),
      '给出提示：请先拖入或选择一个 TXT 文件');

    console.log('\n【3】落书区拖入只载入一次');
    await evalJS(`(() => {
      window.__parseCalls = 0;
      window.__originalParse = E.parse;
      E.parse = (...args) => { window.__parseCalls++; return window.__originalParse(...args); };
      const transfer = new DataTransfer();
      transfer.items.add(new File(['第1章 开始\\n正文内容'], '拖放测试.txt', { type: 'text/plain' }));
      document.getElementById('drop').dispatchEvent(new DragEvent('drop', { bubbles: true, cancelable: true, dataTransfer: transfer }));
      return true;
    })()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '2'`);
    await sleep(300);
    ok(await evalJS(`window.__parseCalls`) === 1, '落书区事件不会冒泡到窗口重复读取');
    await evalJS(`E.parse = window.__originalParse; delete window.__originalParse; delete window.__parseCalls`);

    console.log('\n【3】拖入 TXT → 自动进第 2 步');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 120);
    s = await stepState();
    ok(s.step === '2', `自动进到第 ${s.step} 步`);
    ok(s.nextDisabled === false, '「下一步」已启用');
    ok(await evalJS(`document.getElementById('stats').children.length > 0`), '体检统计已渲染');
    ok(await evalJS(`!document.getElementById('card-picked').classList.contains('hide')`), '第 1 步显示已载入摘要');
    await shot('02-第2步-文档检查.png');

    console.log('\n【4】第 3 步：问题项目');
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(400);
    s = await stepState();
    ok(s.step === '3', `进到第 ${s.step} 步`);
    ok(await evalJS(`document.querySelectorAll('#splitNav .si').length > 0`),
      `清理分类 ${await evalJS(`document.querySelectorAll('#splitNav .si').length`)} 项`);
    ok(await evalJS(`document.querySelectorAll('#splitSrc .sline').length > 0`), '中栏逐行原文已渲染');
    ok(await evalJS(`document.getElementById('chBody').children.length > 0`), '章节表已渲染');
    ok(await evalJS(`document.querySelectorAll('.stp.done').length === 2`), '前 2 步标记为已完成');
    await shot('03-第3步-问题项目.png');

    console.log('\n【5】第 4 步：书籍信息 + 封面');
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(400);
    s = await stepState();
    ok(s.step === '4', `进到第 ${s.step} 步`);
    await evalJS(`(()=>{ const a=document.getElementById('author'); a.value='测试作者'; a.dispatchEvent(new Event('input')); })()`);
    const cb64 = fs.readFileSync(COVER).toString('base64');
    const cov = await evalJS(`(async()=>{
      const bin = Uint8Array.from(atob(${JSON.stringify(cb64)}), c=>c.charCodeAt(0));
      const f = new File([bin], 'cover.png', {type:'image/png'});
      const dt = new DataTransfer(); dt.items.add(f);
      document.getElementById('coverPrev').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true}));
      for(let i=0;i<80;i++){ if(document.getElementById('coverPrev').querySelector('img')) break; await new Promise(r=>setTimeout(r,250)); }
      return {img: !!document.getElementById('coverPrev').querySelector('img'),
              note: document.getElementById('coverNote').textContent};
    })()`);
    ok(cov.img, '封面已插入');
    console.log('     ' + cov.note);
    await shot('04-第4步-书籍信息.png');

    console.log('\n【6】第 5 步：排版 → 第 6 步：导出');
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(400);
    s = await stepState();
    ok(s.step === '5', `先到第 ${s.step} 步（排版）`);
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(400);
    s = await stepState();
    ok(s.step === '6', `再到第 ${s.step} 步（导出）`);
    ok(s.nextText === '导出并完成', `最后一步按钮文字 = 「${s.nextText}」`);
    ok(await evalJS(`document.getElementById('exportHint').textContent.includes('将导出')`), '导出提示已显示');
    await shot('06-第6步-导出.png');
    // 「保存到」输入框独占一行、撑满卡片（以前和按钮挤一行，长目录名被截）
    ok(await evalJS(`(()=>{const i=document.getElementById('outDir');
      const card=i.closest('.card');
      return i.getBoundingClientRect().width > card.getBoundingClientRect().width * 0.82;})()`),
      '「保存到」输入框撑满卡片（长路径放得下）');

    console.log('\n【7】点「导出并完成」→ 导出成功并自动回第 1 步');
    // 导出到临时目录：以前这一步用默认目录，会把「步骤测试.epub」写进用户真实的 桌面\电子书
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-steps-'));
    const r = await evalJS(`(async()=>{
      document.getElementById('title').value='步骤测试';
      document.getElementById('title').dispatchEvent(new Event('input'));
      document.getElementById('outDir').value=${JSON.stringify(tmpOut)};
      document.getElementById('btnNext').click();
      for(let i=0;i<300;i++){
        if(document.querySelector('.stp.on')?.dataset.step==='1') break;
        await new Promise(r=>setTimeout(r,250));
      }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(r.includes('导出完成'), '导出成功：' + r.replace(/\n/g, ' ').slice(0, 90));
    await sleep(300);
    s = await stepState();
    ok(s.step === '1', `自动回到第 ${s.step} 步`);
    ok(await evalJS(`!document.getElementById('doneCard').classList.contains('hide')`), '第 1 步出现导出完成浮层');
    ok(await evalJS(`document.getElementById('doneCard').classList.contains('on')`), '浮层淡入（.on）');
    ok(await evalJS(`document.getElementById('doneBox').innerText.includes('已记入历史记录')`), '浮层里带检查结论');
    ok(s.nextDisabled === false, '「下一步」可点（状态已重置）');
    ok(await evalJS(`document.getElementById('title').value === ''`), '书名已清空');
    ok(await evalJS(`document.getElementById('card-picked').classList.contains('hide')`), '已载入摘要已隐藏');
    await shot('07-完成后回到第1步.png');
    await sleep(7000);
    ok(await evalJS(`document.getElementById('doneCard').classList.contains('hide')`), '浮层几秒后自动淡出');
    fs.rmSync(tmpOut, { recursive: true, force: true });

    console.log('\n【8】「上一步」可回退');
    await loadBook(evalJS, BOOK2, '测试.txt', 120);
    // 载入后渲染可能比上一行的轮询慢一拍：先等按钮可用再点，超时给足（曾出现偶发假红）
    await waitFor(evalJS, `!document.getElementById('btnNext').disabled`, 15000);
    await evalJS(`document.getElementById('btnNext').click()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '3'`, 15000);
    s = await stepState();
    ok(s.step === '3', '进到第 3 步');
    await evalJS(`document.getElementById('btnPrev').click()`); await sleep(300);
    s = await stepState();
    ok(s.step === '2', `「上一步」回退到第 ${s.step} 步`);

    console.log('\n【9】切到历史/关于时步骤条隐藏');
    await evalJS(`document.querySelector('nav button[data-view=history]').click()`);
    await sleep(800);
    ok(await evalJS(`document.getElementById('stepper').classList.contains('hide')`), '历史页隐藏步骤条');
    ok(await evalJS(`document.getElementById('stepnav').classList.contains('hide')`), '历史页隐藏底部导航');
    ok(await evalJS(`document.querySelectorAll('.hitem').length > 0`), '历史记录有内容');
    await shot('08-历史页.png');
    await evalJS(`document.querySelector('nav button[data-view=home]').click()`);
    await sleep(500);
    ok(await evalJS(`!document.getElementById('stepper').classList.contains('hide')`), '回转换页步骤条恢复');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 分卷/问题项/章节表/封面（原 e2e_new）
async function groupNew() {
  const h = await createHarness(9362, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】载入《重塑千禧年代》');
    await loadBook(evalJS, BOOK, '重塑千禧年代.txt', 500);

    console.log('\n【2】分卷表只列卷首（不是 400 章）');
    const volRows = await evalJS(`document.getElementById('volBody').children.length`);
    ok(volRows <= 6, `卷首表 ${volRows} 行（应等于卷数，不是 400）`);
    const volInfo = await evalJS(`(()=>{
      const trs=[...document.getElementById('volBody').children];
      return trs.map(t=>{
        const td=t.children;
        const inp=td[1].querySelector('input');
        return { seq: td[0].innerText.trim(), name: inp?inp.value:'', count: td[2].innerText.trim(), act: td[3].innerText.trim() };
      });
    })()`);
    for (const v of volInfo) {
      console.log(`     第${v.seq}卷  卷名「${v.name || '空'}」  ${v.count}章  [${v.act}]`);
    }
    ok(volInfo.every((v) => v.act === '自动'), '自动分出的卷标「自动」，没有取消按钮');
    ok(volInfo[0].name === '安得广厦千万间', `第 1 卷识别到卷名「${volInfo[0].name}」`);
    ok(volInfo[1].name === '', '第 2 卷无卷名（源文件没有），可自己填');
    await shot('10-分卷表.png');

    console.log('\n【3】查找 → 设为卷首 → 单独取消');
    await evalJS(`(()=>{ const s=document.getElementById('volSearch'); s.value='一去不回'; document.getElementById('btnVolSearch').click(); })()`);
    await sleep(600);
    ok(await evalJS(`!document.getElementById('volSearchWrap').classList.contains('hide')`), '查找区显示');
    ok(await evalJS(`document.getElementById('volSearchBody').children.length > 0`), '有匹配结果');
    await evalJS(`(()=>{ const b=document.querySelector('#volSearchBody button[data-voladd]'); if(b) b.click(); })()`);
    await sleep(3000);
    const after = await evalJS(`({
      rows: document.getElementById('volBody').children.length,
      hasCancel: !!document.querySelector('#volBody button[data-volrm]'),
      note: document.getElementById('volNote').textContent,
      vols: document.getElementById('stats').innerText.match(/卷数\\s*(\\d+)/)?.[1],
    })`);
    ok(after.rows === 4, `卷首表变 ${after.rows} 行`);
    ok(after.vols === '4', `分卷数 = ${after.vols}`);
    ok(after.hasCancel, '手动加的卷有「取消」按钮');
    console.log('     提示:', after.note);
    await shot('11-加卷边界后.png');

    await evalJS(`document.querySelector('#volBody button[data-volrm]').click()`);
    await sleep(3000);
    const back = await evalJS(`({
      rows: document.getElementById('volBody').children.length,
      vols: document.getElementById('stats').innerText.match(/卷数\\s*(\\d+)/)?.[1],
      note: document.getElementById('volNote').textContent,
    })`);
    ok(back.rows === 3, `单独取消后回 ${back.rows} 行`);
    ok(back.vols === '3', `分卷数回到 ${back.vols}`);
    ok(back.note.includes('取消'), `提示：${back.note}`);

    console.log('\n【4】卷名可编辑');
    await evalJS(`(()=>{
      const inp=[...document.querySelectorAll('#volBody input[data-volname]')][1];
      inp.value='测试卷名'; inp.dispatchEvent(new Event('change',{bubbles:true}));
    })()`);
    await sleep(2500);
    const vn = await evalJS(`(()=>{
      const inp=[...document.querySelectorAll('#volBody input[data-volname]')][1];
      return { val: inp.value, note: document.getElementById('volNote').textContent };
    })()`);
    ok(vn.val === '测试卷名', `卷名已改：${vn.val}`);
    console.log('     提示:', vn.note);

    console.log('\n【5】「重置」按钮');
    ok(await evalJS(`document.getElementById('btnVolReset').textContent.trim() === '重置'`), '按钮文字是「重置」');
    await evalJS(`document.getElementById('btnVolReset').click()`);
    await sleep(3000);
    ok(await evalJS(`document.getElementById('volBody').children.length === 3`), '重置后回到 3 卷');

    console.log('\n【6】第 3 步：分类在左栏（起只有对照视图）');
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(1500);
    const n = await evalJS(`document.querySelectorAll('#splitNav .si').length`);
    ok(n > 0, `左栏分类 ${n} 个`);
    ok(await evalJS(`document.querySelectorAll('#splitNav .si.on').length === 1`), '只有 1 个选中');
    ok(await evalJS(`!document.getElementById('issueSplit').classList.contains('hide')`), '三栏对照可见');
    ok(await evalJS(`!document.getElementById('issueViewSeg')`), '不再有「列表 / 对照」开关');
    await shot('12-对照视图.png');

    console.log('\n【7】清理/保留 选择生效');
    const beforeAds = await evalJS(`document.getElementById('stats').innerText.match(/清除广告\\s*([\\d,]+)/)?.[1]`);
    const adId = await evalJS(`(()=>{
      const ns=[...document.querySelectorAll('#splitNav .si')];
      const i=ns.findIndex(x=>x.textContent.includes('广告'));
      if(i>=0) ns[i].click();
      return i;
    })()`);
    ok(adId >= 0, `找到广告分类（第 ${adId + 1} 个）`);
    await sleep(600);
    await evalJS(`(()=>{
      const r=document.querySelector('#splitBar input[name="opt-removeAds"][value="0"]');
      if(r){ r.checked=true; r.dispatchEvent(new Event('change',{bubbles:true})); }
    })()`);
    await sleep(4000);
    const afterOpt = await evalJS(`(()=>{
      const t=document.getElementById('stats').innerText;
      return {
        ads: t.match(/清除广告\\s*([\\d,]+)/)?.[1],
        on: (document.querySelector('#splitNav .si.on')||{}).textContent || '',
        reds: document.querySelectorAll('#splitSrc .sline.hit.clean').length,
        checked: !!document.querySelector('#splitBar input[value="0"]:checked'),
      };
    })()`);
    ok(afterOpt.ads === '0', `选「保留」后清除广告 = ${afterOpt.ads}（之前 ${beforeAds}）`);
    ok(afterOpt.on.includes('广告'), '重渲染后仍停在广告分类');
    ok(afterOpt.reds === 0, '本屏没有红底行');
    ok(afterOpt.checked, '「保留」保持选中');
    await shot('13-选择保留广告.png');

    console.log('\n【8】章节表精简');
    const chRows = await evalJS(`document.getElementById('chBody').children.length`);
    ok(chRows < 40, `章节表 ${chRows} 行（应远小于 400）`);
    ok(await evalJS(`document.getElementById('chNote').textContent.includes('省略')`), '说明里写明省略');
    console.log('     ' + (await evalJS(`document.getElementById('chNote').textContent`)));

    console.log('\n【9】封面提示 & 开始导出板块');
    ok(await evalJS(`document.getElementById('coverPrev').textContent.includes('拖到这里')`), '封面框提示「把图片拖到这里」');
    ok(await evalJS(`!document.body.innerText.includes('开始导出')`), '「开始导出」板块已删');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 标签页/重名/历史（原 e2e_v3）
async function groupV3() {
  const h = await createHarness(9370, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】载入并进到第 3 步');
    const b64 = await loadBook(evalJS, BOOK, '重塑千禧年代.txt', 500);
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(800);

    console.log('\n【2】左栏分类：所有项都在左边、可随时切换');
    const tabs = await evalJS(`(()=>{
      const ts=[...document.querySelectorAll('#splitNav .si')];
      return ts.map(t=>({ nm: t.querySelector('.nm').textContent, ct: t.querySelector('.ct')?.textContent||'', on: t.classList.contains('on') }));
    })()`);
    ok(tabs.length >= 4, `分类 ${tabs.length} 个，都在左栏`);
    ok(tabs.filter((t) => t.on).length === 1, '只有 1 个分类处于选中态');
    console.log('     ' + tabs.map((t) => `${t.nm}${t.ct ? '(' + t.ct + ')' : ''}`).join(' | '));
    await shot('20-对照视图总览.png');

    console.log('\n【3】中栏逐行列出（不是只给几行样例）');
    const p0 = await evalJS(`(()=>{
      const s=document.getElementById('splitSrc');
      const rows=[...s.querySelectorAll('.sline')];
      return {
        n: rows.length,
        hit: s.querySelectorAll('.sline.hit').length,
        range: document.getElementById('splitRange').textContent,
        scrollable: s.scrollHeight > s.clientHeight,
        title: (s.querySelector('.sline.hit .tx')||{}).textContent||'',
      };
    })()`);
    ok(p0.n > 10, `中栏这一屏列出 ${p0.n} 行`);
    ok(p0.hit > 0, `其中可点的 ${p0.hit} 行`);
    ok(p0.range.includes('本屏'), `范围：${p0.range}`);
    console.log('     第一行：' + p0.title.slice(0, 40));

    console.log('\n【4】切换分类');
    const idx2 = await evalJS(`(()=>{const ns=[...document.querySelectorAll('#splitNav .si')];if(ns.length<3)return -1;ns[2].click();return 2;})()`);
    await sleep(600);
    const p2 = await evalJS(`(()=>{
      const ns=[...document.querySelectorAll('#splitNav .si')];
      return {
        onIdx: ns.findIndex(t=>t.classList.contains('on')),
        nm: (ns.find(t=>t.classList.contains('on'))||{}).textContent||'',
        hit: document.querySelectorAll('#splitSrc .sline.hit').length,
        range: document.getElementById('splitRange').textContent,
      };
    })()`);
    ok(idx2 >= 0 && p2.onIdx === 2, `选中第 3 个分类（${p2.nm.split('\n')[0]}）`);
    ok(p2.hit > 0, `这一类也有可点的行（${p2.hit}）`);
    ok(p2.range !== p0.range, '中栏跟着跳到这一类的第一处');
    await shot('21-切换分类后.png');

    console.log('\n【5】清理/保留 选择');
    const adIdx = await evalJS(`(()=>{const ns=[...document.querySelectorAll('#splitNav .si')];const i=ns.findIndex(t=>t.textContent.includes('广告'));if(i>=0)ns[i].click();return i;})()`);
    ok(adIdx >= 0, `广告分类在第 ${adIdx + 1} 位`);
    await sleep(600);
    await evalJS(`(()=>{
      const r=document.querySelector('#splitBar input[name="opt-removeAds"][value="0"]');
      if(r){ r.checked=true; r.dispatchEvent(new Event('change',{bubbles:true})); }
    })()`);
    await sleep(4000);
    const after = await evalJS(`(()=>{
      const t=document.getElementById('stats').innerText;
      const ns=[...document.querySelectorAll('#splitNav .si')];
      return { ads: t.match(/清除广告\\s*([\\d,]+)/)?.[1], on: ns.findIndex(x=>x.classList.contains('on')) };
    })()`);
    ok(after.ads === '0', `选「保留」后清除广告 = ${after.ads}`);
    ok(after.on === adIdx, '重渲染后仍停留在广告分类');
    await shot('23-保留广告后.png');
    // 切回「清除」，后面导出重名那一步要按默认设置跑
    await evalJS(`(()=>{
      const r=document.querySelector('#splitBar input[name="opt-removeAds"][value="1"]');
      if(r){ r.checked=true; r.dispatchEvent(new Event('change',{bubbles:true})); }
    })()`);
    await sleep(2500);

    console.log('\n【8】导出重名保护');
    await evalJS(`document.querySelector('nav button[data-view=home]').click()`);
    await sleep(400);
    const load2 = `(()=>{
      const dt=new DataTransfer();
      return (async()=>{
        const bin = Uint8Array.from(atob(${JSON.stringify(b64)}), c=>c.charCodeAt(0));
        const f = new File([bin], '重塑千禧年代.txt', {type:'text/plain'});
        dt.items.add(f);
        document.getElementById('drop').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true}));
        for(let i=0;i<500;i++){ if(document.querySelector('.stp.on')?.dataset.step==='2') break; await new Promise(r=>setTimeout(r,250)); }
      })();
    })()`;
    await evalJS(load2);
    // 同理：重名测试也导到临时目录，别写进用户的 桌面\电子书
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-dup-'));
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(tmpOut)}`);
    for (let k = 0; k < 2; k++) {
      for (let st = 2; st <= 5; st++) {
        await evalJS(`document.getElementById('btnNext').click()`);
        await sleep(st === 2 ? 3000 : 500);
      }
      await evalJS(`(()=>{ const t=document.getElementById('title'); t.value='重名测试'; t.dispatchEvent(new Event('input')); })()`);
      await evalJS(`document.getElementById('btnNext').click()`);
      for (let i = 0; i < 400; i++) {
        const done = await evalJS(`document.querySelector('.stp.on')?.dataset.step === '1' && !document.getElementById('doneCard').classList.contains('hide')`);
        if (done) break;
        await sleep(500);
      }
      if (k === 0) { await sleep(800); await evalJS(load2); }
    }
    const dn = await evalJS(`document.getElementById('doneBox').innerText`);
    ok(dn.includes('导出完成'), `第二次导出成功`);
    console.log('     ' + dn.replace(/\n/g, ' | ').slice(0, 150));
    fs.rmSync(tmpOut, { recursive: true, force: true });

    console.log('\n【9】历史核对');
    await evalJS(`document.querySelector('nav button[data-view=history]').click()`);
    await sleep(1500);
    const h0 = await evalJS(`document.querySelectorAll('.hitem').length`);
    ok(h0 > 0, `历史记录 ${h0} 条`);
    ok(await evalJS(`!!document.getElementById('histNote')`), '有操作提示位');
    await evalJS(`document.getElementById('btnClearGone').click()`);
    await sleep(3000);
    const hn = await evalJS(`document.getElementById('histNote').innerText`);
    ok(hn.length > 0, `清除失效记录有反馈：${hn}`);
    await shot('24-历史核对后.png');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 分卷调整（原 e2e_vol）
async function groupVol() {
  const h = await createHarness(9351, OUT);
  const { evalJS } = h;
  try {
    console.log('\n【1】载入《重塑千禧年代》');
    await loadBook(evalJS, BOOK, '重塑千禧年代.txt', 400);
    const vols1 = await evalJS(`document.getElementById('stats').innerText.match(/卷数\\s*(\\d+)/)?.[1]`);
    ok(vols1 === '3', `自动分卷 = ${vols1} 卷（预期 3）`);

    console.log('\n【2】搜索「一去不回」并设为卷首');
    await evalJS(`(()=>{ const s=document.getElementById('volSearch'); s.value='一去不回'; document.getElementById('btnVolSearch').click(); })()`);
    await sleep(500);
    const rows = await evalJS(`document.getElementById('volSearchBody').children.length`);
    ok(rows > 0, `搜索结果 ${rows} 行`);
    const target = await evalJS(`(()=>{
      const tr=[...document.getElementById('volSearchBody').children].find(t=>t.innerText.includes('一去不回') && t.querySelector('button'));
      if(!tr) return null;
      const b=tr.querySelector('button[data-voladd]');
      return b? b.dataset.voladd : null;
    })()`);
    ok(target, `找到「一去不回」章节（源行 ${target}）`);

    await evalJS(`(()=>{ const b=document.querySelector('#volSearchBody button[data-voladd="${target}"]'); if(b) b.click(); })()`);
    await sleep(2500);

    console.log('\n【3】验证变成 4 卷');
    const vols2 = await evalJS(`document.getElementById('stats').innerText.match(/卷数\\s*(\\d+)/)?.[1]`);
    ok(vols2 === '4', `加边界后 = ${vols2} 卷（预期 4）`);
    const chs = await evalJS(`document.getElementById('stats').innerText.match(/章节数\\s*([\\d,]+)/)?.[1]`);
    ok(chs === '1,464', `章节数 = ${chs}（预期 1,464，与自动分卷一致）`);
    ok(await evalJS(`document.getElementById('volNote').textContent.includes('4')`), '给出提示：已加卷边界');
    const detail = await evalJS(`(()=>{
      const t=[...document.querySelectorAll('#volBody tr')].map(r=>r.innerText.replace(/\\n/g,' ')).slice(0,3);
      return t.join(' | ');
    })()`);
    console.log('     表格:', detail);

    console.log('\n【4】恢复自动分卷');
    await evalJS(`document.getElementById('btnVolReset').click()`);
    await sleep(2500);
    const vols3 = await evalJS(`document.getElementById('stats').innerText.match(/卷数\\s*(\\d+)/)?.[1]`);
    ok(vols3 === '3', `恢复后 = ${vols3} 卷（预期 3）`);
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 逐行复核（原 e2e_rows；改成只剩对照视图）
async function groupRows() {
  const h = await createHarness(9352, OUT);
  const { evalJS } = h;
  const waitFor = async (expr, ms = 25000) => {
    const t0 = Date.now();
    while (Date.now() - t0 < ms) {
      if (await evalJS(expr)) return true;
      await sleep(300);
    }
    return false;
  };
  const cats = () => evalJS(`[...document.querySelectorAll('#splitNav .si')].map(n=>({
    id:n.dataset.id, nm:n.querySelector('.nm').textContent, ct:+n.querySelector('.ct').textContent,
    on:n.classList.contains('on') }))`);
  const pickCat = async (kw) => {
    const hit = await evalJS(`(()=>{const n=[...document.querySelectorAll('#splitNav .si')]
      .find(x=>x.textContent.includes(${JSON.stringify(kw)}));if(!n)return false;n.click();return true;})()`);
    await sleep(500);
    return hit;
  };
  const firstRow = () => evalJS(`(()=>{
    const r=document.querySelector('#splitSrc .sline.hit[data-line]');
    if(!r) return null;
    return { line:+r.dataset.line, clean:r.classList.contains('clean'),
      txt:(r.querySelector('.tx')||{}).textContent||'' };
  })()`);
  const cleanLines = () => evalJS(`document.querySelectorAll('#splitSrc .sline.hit.clean').length`);
  const hitLines = () => evalJS(`document.querySelectorAll('#splitSrc .sline.hit').length`);
  const rangeText = () => evalJS(`document.getElementById('splitRange').textContent`);
  const clickRow = (line) => evalJS(`document.querySelector('#splitSrc .sline.hit[data-line="${line}"]').click()`);
  const adsStat = () => evalJS(`Number((document.getElementById('stats').innerText.match(/清除广告\\s*([\\d,]+)/)?.[1]||'0').replace(/,/g,''))`);
  try {
    console.log('\n【1】载入并进到第 3 步：只有对照视图');
    await loadBook(evalJS, BOOK, '重塑千禧年代.txt', 400);
    await waitFor(`!document.getElementById('btnNext').disabled`, 15000);
    await evalJS(`document.getElementById('btnNext').click()`);
    const reached3 = await waitFor(`document.querySelector('.stp.on')?.dataset.step === '3'`, 30000);
    ok(reached3, '进到第 3 步');
    ok(await evalJS(`!document.getElementById('issueViewSeg')`), '「列表 / 对照」开关已删掉');
    ok(await evalJS(`!document.getElementById('issueSplit').classList.contains('hide')`), '三栏对照可见');
    ok(await evalJS(`!document.getElementById('issueTabs') && !document.getElementById('issuePanel')`), '旧列表的标签条与面板已删除');
    const c0 = await cats();
    ok(c0.length >= 4, `左栏分类 ${c0.length} 个：${c0.map((x) => x.nm).join(' / ')}`);
    ok((await hitLines()) > 0, `中栏有可点的行（本屏 ${await hitLines()} 行）`);
    await h.shot('18-对照视图.png');

    console.log('\n【2】默认落在「疑似广告」，并自动跳到第一处');
    const adCat = c0.find((x) => x.nm.includes('广告'));
    ok(!!adCat && adCat.on, `默认分类 = 疑似广告（实际 ${(c0.find((x) => x.on) || {}).nm}）`);
    const r0 = await firstRow();
    ok(r0 && r0.line > 1, `中栏已跳到第一处（第 ${r0?.line} 行），不是停在全书第 1 行`);
    const ads0 = await adsStat();
    ok(adCat.ct === ads0, `左栏计数 ${adCat?.ct} = 体检「清除广告」${ads0}`);

    console.log('\n【3】点一行 = 清掉 / 留着；再点回来');
    ok(r0.clean, '这一行默认是「清掉」（红底 + 删除线）');
    await clickRow(r0.line);
    await waitFor(`!document.querySelector('#splitSrc .sline.hit[data-line="${r0.line}"]').classList.contains('clean')`);
    const ads1 = await adsStat();
    ok(ads1 === ads0 - 1, `点一下改成留着：体检 ${ads0} → ${ads1}`);
    ok(await evalJS(`!!document.querySelector('#splitSrc .sline.hit[data-line="${r0.line}"]')`), '这一行还在，可以改回去');
    await clickRow(r0.line);
    await waitFor(`document.querySelector('#splitSrc .sline.hit[data-line="${r0.line}"]').classList.contains('clean')`);
    ok((await adsStat()) === ads0, `再点一下恢复：体检 ${ads1} → ${await adsStat()}`);

    console.log('\n【4】换分类：中栏跟着跳');
    const before = await rangeText();
    ok(await pickCat('分隔线'), '左栏有「分隔线」');
    const after = await rangeText();
    const sepCat = (await cats()).find((x) => x.on);
    ok(sepCat && sepCat.nm.includes('分隔线'), `选中的分类 = ${sepCat?.nm}`);
    ok(after !== before, `中栏跳到另一段：${before.slice(0, 22)}… → ${after.slice(0, 22)}…`);
    ok((await hitLines()) > 0, '分隔线也有可点的行');

    console.log('\n【5】整项单选：全部跟着变');
    await pickCat('广告');
    await evalJS(`(()=>{ const r=document.querySelector('#splitBar input[name="opt-removeAds"][value="0"]'); r.checked=true; r.dispatchEvent(new Event('change',{bubbles:true})); })()`);
    await waitFor(`document.querySelectorAll('#splitSrc .sline.hit.clean').length === 0`);
    ok((await cleanLines()) === 0, '选「保留」后本屏没有红底行');
    ok((await adsStat()) === 0, `体检「清除广告」= ${await adsStat()}`);
    await evalJS(`(()=>{ const r=document.querySelector('#splitBar input[name="opt-removeAds"][value="1"]'); r.checked=true; r.dispatchEvent(new Event('change',{bubbles:true})); })()`);
    await waitFor(`document.querySelectorAll('#splitSrc .sline.hit.clean').length > 0`);
    ok((await cleanLines()) > 0, '选回「清除」后红底行回来了');
    ok((await adsStat()) === ads0, `体检「清除广告」恢复 = ${await adsStat()}`);

    console.log('\n【6】「段落合并」分类在（重复标题不再单列一行）');
    const c1 = await cats();
    const merge = c1.find((x) => x.nm.includes('段落合并'));
    ok(!!merge && merge.ct > 0, `段落合并 ${merge ? merge.ct : 0} 处`);
    ok(!c1.some((x) => x.nm === '重复标题'), '「重复标题」不再与「段落合并」重复列出');

    console.log('\n【7】换一本书：上一本的改动不串');
    const keepLine = (await firstRow()).line;
    await clickRow(keepLine);
    await waitFor(`!document.querySelector('#splitSrc .sline.hit[data-line="${keepLine}"]').classList.contains('clean')`);
    ok(true, '先留一个手动改动');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 400);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '2'`, 20000);
    await evalJS(`document.getElementById('btnNext').click()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '3'`, 15000);
    await sleep(600);
    const c2 = await cats();
    ok(c2.length > 0, `新书左栏 ${c2.length} 类：${c2.map((x) => x.nm).join(' / ')}`);
    ok((await adsStat()) === 0, '新书体检「清除广告」= 0（旧书那 205 条没带过来）');
    ok(!c2.some((x) => x.nm.includes('广告')), '新书没有广告分类（它本来就没有广告行）');
    ok((await evalJS(`document.getElementById('splitRange').textContent`)).includes('本屏'), '三栏照常工作');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 排版可调
async function groupTypo() {
  const h = await createHarness(9353, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】载入并到第 5 步，排版卡片就位');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 120);
    for (let i = 0; i < 3; i++) { await evalJS(`document.getElementById('btnNext').click()`); await sleep(400); }
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '5'`);
    ok(await evalJS(`document.querySelector('.stp.on')?.dataset.step === '5'`), '到第 5 步');
    ok(await evalJS(`!!document.getElementById('typoSeg') && !!document.getElementById('typoPrev')`), '排版卡片 + 预览存在');
    ok(await evalJS(`document.querySelectorAll('.typo-row input[type=range]').length === 4`), '四个滑块（字号/行高/边距/缩进）');
    ok(await evalJS(`document.querySelector('input[name=typoPreset]:checked')?.value === '标准'`), '默认预设 = 标准');
    const def = await evalJS(`({fs:document.getElementById('tFontSize').value,lh:document.getElementById('tLineHeight').value,mg:document.getElementById('tMargin').value,id:document.getElementById('tIndent').value})`);
    ok(def.fs === '100' && def.lh === '1.8' && def.mg === '1.1' && def.id === '2', '默认值 100/1.8/1.1/2（与旧版一致）');
    ok(await evalJS(`document.getElementById('typoPrev').style.fontSize === '100%'`), '预览初始字号 100%');
    ok(await evalJS(`document.documentElement.scrollHeight <= window.innerHeight + 2`), '加排版卡片后页面仍不整体下滑');
    await shot('09-第5步-排版默认.png');

    console.log('\n【2】切「舒朗」预设，滑块与预览联动');
    await evalJS(`document.querySelector('input[name=typoPreset][value="舒朗"]').click()`);
    await sleep(200);
    const s = await evalJS(`({fs:document.getElementById('tFontSize').value,lh:document.getElementById('tLineHeight').value,mg:document.getElementById('tMargin').value,pv:document.getElementById('typoPrev').style.fontSize})`);
    ok(s.fs === '105' && s.lh === '1.65' && s.mg === '1.3', '舒朗滑块 105/1.65/1.3');
    ok(s.pv === '105%', '预览字号随预设变 105%');

    console.log('\n【3】手动拖滑块 → 自动切「自定义」');
    await evalJS(`(()=>{const e=document.getElementById('tFontSize');e.value=130;e.dispatchEvent(new Event('input'));})()`);
    await sleep(200);
    ok(await evalJS(`document.querySelector('input[name=typoPreset]:checked')?.value === '自定义'`), '手动调后预设 = 自定义');
    ok(await evalJS(`document.getElementById('tFontSizeV').textContent === '130%'`), '字号标签 130%');
    ok(await evalJS(`document.getElementById('typoPrev').style.fontSize === '130%'`), '预览字号 130%');
    await evalJS(`(()=>{const e=document.getElementById('tIndent');e.value=3;e.dispatchEvent(new Event('input'));})()`);
    await sleep(150);
    ok(await evalJS(`document.querySelector('#typoPrev p:not(.tp-end)').style.textIndent === '3em'`), '预览首行缩进 3em');
    await shot('10-第5步-排版自定义.png');

    console.log('\n【4】带排版导出 → 成品 CSS 真生效');
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-typo-'));
    const done = await evalJS(`(async()=>{
      document.getElementById('title').value='排版测试';
      document.getElementById('title').dispatchEvent(new Event('input'));
      document.getElementById('outDir').value=${JSON.stringify(tmpOut)};
      document.getElementById('btnNext').click();
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='6') break; await new Promise(r=>setTimeout(r,150)); }
      document.getElementById('btnNext').click();
      for(let i=0;i<300;i++){ if(document.querySelector('.stp.on')?.dataset.step==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(done.includes('导出完成'), '导出成功：' + done.replace(/\n/g, ' ').slice(0, 70));
    const epubFile = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    ok(!!epubFile, '成品 epub 落盘');
    const cssTxt = epubFile ? epubCss(path.join(tmpOut, epubFile)) : null;
    ok(cssTxt && cssTxt.includes('font-size: 130%;') && cssTxt.includes('text-indent: 3em;'), 'GUI 排版落进成品 CSS（字号130/缩进3）');
    ok(await evalJS(`document.querySelector('input[name=typoPreset]:checked')?.value === '标准' && document.getElementById('tFontSize').value === '100'`), '导出后排版重置为标准');
    ok(await evalJS(`document.getElementById('btnNext').textContent.trim() === '下一步' && document.getElementById('stepHint').textContent.includes('第 1 步')`), '导出完成后底部按钮回到「下一步」、步骤回第 1 步');
    // 导出会 POST /api/conf 持久化 outDir；还原回原目录，免得把临时目录写进真实配置
    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 嵌入字体/自定义CSS
async function groupFontCss() {
  const h = await createHarness(9354, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】载入到第 5 步，字体/CSS 卡片就位');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 120);
    for (let i = 0; i < 3; i++) { await evalJS(`document.getElementById('btnNext').click()`); await sleep(400); }
    ok(await evalJS(`!!document.getElementById('fontFile') && !!document.getElementById('customCSS')`), '嵌入字体 + 自定义 CSS 控件存在');
    ok(await evalJS(`getComputedStyle(document.getElementById('fontBar')).display === 'none' && document.getElementById('fontName').textContent === ''`), '默认不嵌入（字体行不显示）');
    ok(await evalJS(`document.getElementById('fontClear').textContent.trim() === '重置' && getComputedStyle(document.getElementById('fontFile')).display === 'none'`), '按钮叫「重置」，不露原生文件框');
    ok(await evalJS(`document.getElementById('customCSS').value === ''`), '默认自定义 CSS 为空');

    console.log('\n【2】选字体 + 填 CSS，预览联动');
    // 字体来源：JSH_FONT > Windows 自带 marlett.ttf > 仓库自带的一款 .ttf（Linux / 无 Windows 字体时也能跑）
    const fontPath = (() => {
      const bundled = path.join(process.cwd(), '源码', 'fonts');
      const cands = [process.env.JSH_FONT, 'C:/Windows/Fonts/marlett.ttf'];
      for (const n of ['lxgw-wenkai.ttf', 'zhuque-fangsong.ttf', '975maru-sc.ttf']) cands.push(path.join(bundled, n));
      return cands.find((p) => p && fs.existsSync(p)) || cands[1];
    })();
    const fontName = path.basename(fontPath);
    const b64 = fs.readFileSync(fontPath).toString('base64');
    await evalJS(`(()=>{
      const bin=atob(${JSON.stringify(b64)}); const u8=new Uint8Array(bin.length);
      for(let i=0;i<bin.length;i++)u8[i]=bin.charCodeAt(i);
      const dt=new DataTransfer(); dt.items.add(new File([u8],${JSON.stringify(fontName)},{type:'font/ttf'}));
      const inp=document.getElementById('fontFile'); inp.files=dt.files;
      inp.dispatchEvent(new Event('change'));
    })()`);
    await sleep(600);
    ok(await evalJS(`document.getElementById('fontName').textContent.includes(${JSON.stringify(fontName)})`), '字体名显示已选文件');
    ok(await evalJS(`getComputedStyle(document.getElementById('typoPrev')).fontFamily.includes('Book Font')`), '预览用上嵌入字体');
    await evalJS(`(()=>{const t=document.getElementById('customCSS');t.value='p { color: #333; }';t.dispatchEvent(new Event('input'));})()`);
    ok(await evalJS(`document.documentElement.scrollHeight <= window.innerHeight + 2`), '加字体/CSS 卡片后页面仍不整体下滑');
    await shot('11-第5步-字体CSS.png');

    console.log('\n【3】导出 → 字体进 zip + CSS 追加');
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-font-'));
    const done = await evalJS(`(async()=>{
      document.getElementById('title').value='字体测试';
      document.getElementById('title').dispatchEvent(new Event('input'));
      document.getElementById('outDir').value=${JSON.stringify(tmpOut)};
      document.getElementById('btnNext').click();
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='6') break; await new Promise(r=>setTimeout(r,150)); }
      document.getElementById('btnNext').click();
      for(let i=0;i<300;i++){ if(document.querySelector('.stp.on')?.dataset.step==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(done.includes('导出完成'), '导出成功');
    ok(done.includes('成品检查'), '完成卡片里有成品检查结论');
    // T5：验收结论进历史，成品旁边不再有 .验收.txt
    ok(!fs.readdirSync(tmpOut).some((n) => n.endsWith('.验收.txt')), '成品旁边没有 .验收.txt 侧车');
    ok(done.includes('历史记录'), '完成卡片提示结论已进历史记录');
    const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    ok(!!ef && epubNames(path.join(tmpOut, ef)).includes('OEBPS/fonts/embed.ttf'), '成品 epub 含嵌入字体文件');
    const css = ef ? epubCss(path.join(tmpOut, ef)) : null;
    ok(css && css.includes('@font-face') && css.includes('p { color: #333; }'), '成品 CSS 有 @font-face + 自定义规则');
    ok(await evalJS(`getComputedStyle(document.getElementById('fontBar')).display === 'none' && document.getElementById('customCSS').value===''`), '导出后字体/CSS 复位');
    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ EPUB 输入
// 页面里用 EpubBuilder 现造一本小 EPUB 再拖进去 —— 不用真书，跑得快，也不受素材路径影响。
async function groupEpubIn() {
  const h = await createHarness(9355, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】拖入 EPUB → 自动进第 2 步，按自带目录还原');
    await evalJS(`(async()=>{
      const built = await EpubBuilder.buildEpub({
        title:'EPUB输入测试', author:'测试作者',
        volumes:[{name:'第一卷 起', chapters:[
          {num:1,text:'开端',paras:['第一段正文。','第二段正文。']},
          {num:2,text:'承接',paras:['承接段。']}]}]
      },{});
      window.__epubBytes = built.bytes;
    })()`);
    await evalJS(`(()=>{
      const f = new File([window.__epubBytes], 'epub输入测试.epub', {type:'application/epub+zip'});
      const dt = new DataTransfer(); dt.items.add(f);
      document.getElementById('drop').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true}));
    })()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '2'`, 200);
    ok(await evalJS(`document.querySelector('.stp.on')?.dataset.step === '2'`), 'EPUB 载入后自动进第 2 步');
    const stats = await evalJS(`document.getElementById('stats').innerText.replace(/\\n/g,' ')`);
    ok(stats.includes('EPUB'), '体检显示来源 EPUB');
    ok(stats.includes('nav'), '体检显示目录来源 nav（不是按文件硬切）');
    ok(await evalJS(`!document.getElementById('volCard').classList.contains('hide')`), 'EPUB 输入时可见分卷调整卡片');
    await evalJS(`document.getElementById('volSearch').value='承接'; document.getElementById('btnVolSearch').click()`);
    await evalJS(`document.querySelector('#volSearchBody button[data-voladd]').click()`);
    ok(await evalJS(`document.getElementById('volBody').children.length === 2`), 'EPUB 搜索章节后可新增卷');
    await evalJS(`(()=>{const i=document.querySelector('#volBody input[data-volname]');i.value='手动分卷';i.dispatchEvent(new Event('change',{bubbles:true}));})()`);
    ok(await evalJS(`document.querySelector('#volBody input[data-volname]')?.value === '手动分卷'`), 'EPUB 卷名可编辑');
    await evalJS(`document.querySelector('#volBody button[data-volrm]').click()`);
    ok(await evalJS(`document.getElementById('volBody').children.length === 1`), 'EPUB 可合并卷');
    await evalJS(`document.getElementById('btnVolReset').click()`);
    ok(await evalJS(`document.getElementById('volBody').children.length === 1`), 'EPUB 重置恢复原书分卷');
   const rows = await evalJS(`document.querySelectorAll('#chBody tr').length`);
   ok(rows === 2, `章节结构表 2 行（实际 ${rows}）`);
    await shot('11-EPUB-第2步.png');

    console.log('\n【2】第 3 步：清理项不适用，换成一句说明');
    await evalJS(`document.getElementById('btnNext').click()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '3'`);
    ok(await evalJS(`!document.getElementById('issueTabs') && !document.getElementById('issuePanel')`), '问题标签栏与面板已删除');
    ok(await evalJS(`!document.getElementById('epubIssueNote').classList.contains('hide')`), '显示 EPUB 专用说明');
    ok(await evalJS(`document.getElementById('epubIssueNote').innerText.includes('EPUB')`), '说明里点明是 EPUB 输入');
    await shot('12-EPUB-第3步.png');

    console.log('\n【3】第 4 步：书名/作者从 OPF 继承');
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(300);
    ok(await evalJS(`document.getElementById('title').value === 'EPUB输入测试'`), '书名自动填好', await evalJS(`document.getElementById('title').value`));
    ok(await evalJS(`document.getElementById('author').value === '测试作者'`), '作者自动填好', await evalJS(`document.getElementById('author').value`));

    console.log('\n【4】第 5 步导出 → 成品按原书结构');
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-epubin-'));
    // 必须先把输出目录指到临时目录，否则成品会写进用户真实的 D:\电子书
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(tmpOut)}`);
    const done = await evalJS(`(async()=>{
      document.getElementById('btnNext').click();          // 第 4 步 → 第 5 步
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='5') break; await new Promise(r=>setTimeout(r,150)); }
      document.getElementById('btnNext').click();          // 第 5 步 → 第 6 步
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='6') break; await new Promise(r=>setTimeout(r,150)); }
      document.getElementById('btnNext').click();          // 第 6 步 → 导出
      for(let i=0;i<300;i++){ if(document.querySelector('.stp.on')?.dataset.step==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(done.includes('导出完成'), '导出成功：' + done.replace(/\n/g, ' ').slice(0, 60));
    ok(done.includes('成品检查'), '完成卡片里有成品检查结论');
    // T5：不再写 .验收.txt 侧车
    ok(!fs.readdirSync(tmpOut).some((n) => n.endsWith('.验收.txt')), '成品旁边没有 .验收.txt 侧车');
    const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    ok(!!ef, '成品 epub 落盘');
    const navBuf = ef ? epubEntry(path.join(tmpOut, ef), 'OEBPS/nav.xhtml') : null;
    const navTxt = navBuf ? navBuf.toString('utf8') : '';
    ok(navTxt.includes('开端') && navTxt.includes('承接'), '成品目录含两章（开端 / 承接）');
    // 注意：href 里的 c0001.xhtml 也含 "001"，只能查「001 001」这种叠号
    ok(!/001\s+001/.test(navTxt) && /001\s*开端/.test(navTxt), '成品目录只有一个 001（没叠成 001 001 开端）');
    const ch1 = ef ? epubEntry(path.join(tmpOut, ef), 'OEBPS/text/c0001.xhtml') : null;
    const ch1Txt = ch1 ? ch1.toString('utf8') : '';
    ok(!/<p>\s*(?:\d+\s*)?开端\s*<\/p>/.test(ch1Txt), '第一章正文里没有再印一遍标题');
    ok(ch1Txt.includes('第一段正文。'), '第一章正文完整');

    console.log('\n【5】历史记录页：检查结论 + 明细（T5）');
    await evalJS(`document.querySelector('nav button[data-view=history]').click()`);
    await sleep(900);
    ok(await evalJS(`document.querySelector('nav button[data-view=history]').textContent.trim() === '历史记录'`),
      '导航上叫「历史记录」（不再是「历史转换」）');
    const hstate = await evalJS(`(()=>{
      const it = document.querySelector('.hitem');
      if (!it) return null;
      const b = it.querySelector('.vbadge');
      return { badge: !!b, ok: b ? b.classList.contains('ok') : false,
               rep: !!it.querySelector('button[data-rep]') };
    })()`);
    ok(!!hstate && hstate.badge, '历史条目显示检查结论徽标');
    ok(!!hstate && hstate.ok, '刚导出的这本检查是「通过」');
    ok(!!hstate && hstate.rep, '历史条目带「检查结果」按钮');
    await evalJS(`document.querySelector('.hitem button[data-rep]').click()`);
    await sleep(1400);
    const repTxt = await evalJS(`(document.querySelector('.hitem .repbox .rep') || {}).innerText || ''`);
    ok(repTxt.includes('成品检查') && repTxt.includes('通过的项目'), '点开能看人话版检查结果', repTxt.slice(0, 40));
    ok(await evalJS(`(() => {
      const report = document.querySelector('.hitem .repbox:not(.hide)');
      const card = report.parentElement;
      const rect = report.getBoundingClientRect(), outer = card.getBoundingClientRect();
      return card.classList.contains('hitem') && Math.abs((rect.left - outer.left) - (outer.right - rect.right)) < 2;
    })()`), '报告独占整行，左右留白对称');
    await shot('13-历史记录-检查结果.png');
    await evalJS(`document.querySelector('nav button[data-view=home]').click()`);
    await sleep(400);

    // 导出会 POST /api/conf 持久化 outDir；还原，别把临时目录写进真实配置
    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ DOCX 输入
async function groupDocxIn() {
  const h = await createHarness(9359, OUT);
  const { evalJS, shot } = h;
  const DOCX = path.join(process.cwd(), '验收脚本', 'fixtures', '测试书.docx');
  try {
    console.log('\n【1】拖入 DOCX → 第 2 步');
    await loadBook(evalJS, DOCX, '测试书.docx', 300);
    ok(await evalJS(`document.querySelector('.stp.on')?.dataset.step === '2'`), 'DOCX 载入后自动进第 2 步');
    const stats = await evalJS(`document.getElementById('stats').innerText.replace(/\\n/g,' ')`);
    ok(stats.includes('DOCX'), '体检显示来源 DOCX');
    ok(await evalJS(`document.querySelectorAll('#chBody tr').length === 3`),
      '章节表 3 行（Word 标题样式直接当章标题）');
    const notes = await evalJS(`document.getElementById('checkNotes').innerText`);
    ok(notes.includes('DOCX') && notes.includes('标题样式'), '检查说明点明「Word 标题样式当章标题」');
    ok(notes.includes('表格') && notes.includes('图片') && notes.includes('脚注'), '表格 / 图片 / 脚注都在告警里');
    await shot('90-DOCX-第2步.png');

    console.log('\n【2】第 3 步照常可复核（DOCX 走 TXT 那条路）');
    await evalJS(`document.getElementById('btnNext').click()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '3'`, 8000);
    // 这本 DOCX 只有 3 章、没有问题项：分类栏可能是空的，这时中栏会给一句「没有可逐行复核的行」
    ok(await evalJS(`document.querySelectorAll('#splitNav .si').length > 0
      || document.getElementById('splitSrc').innerText.includes('没有可逐行复核')`),
      '清理页正常渲染（没问题项时给出提示）');

    console.log('\n【3】第 4 步：书名 / 作者来自文档属性');
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(300);
    ok(await evalJS(`document.getElementById('title').value === '测试书·DOCX'`), '书名取自 docProps/core.xml',
      await evalJS(`document.getElementById('title').value`));
    ok(await evalJS(`document.getElementById('author').value === '测试作者'`), '作者取自文档属性',
      await evalJS(`document.getElementById('author').value`));

    console.log('\n【4】导出 → 三章 + 表格文字都在');
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-docx-'));
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(tmpOut)}`);
    const done = await evalJS(`(async()=>{
      document.getElementById('btnNext').click();
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='5') break; await new Promise(r=>setTimeout(r,150)); }
      document.getElementById('btnNext').click();
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='6') break; await new Promise(r=>setTimeout(r,150)); }
      document.getElementById('btnNext').click();
      for(let i=0;i<300;i++){ if(document.querySelector('.stp.on')?.dataset.step==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(done.includes('导出完成'), '导出成功');
    const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    ok(!!ef, '成品 epub 落盘');
    const navTxt = ef ? (epubEntry(path.join(tmpOut, ef), 'OEBPS/nav.xhtml') || '').toString('utf8') : '';
    ok(navTxt.includes('起点') && navTxt.includes('转折') && navTxt.includes('归途'),
      '成品目录含三章（起点 / 转折 / 归途）');
    const ch2 = ef ? (epubEntry(path.join(tmpOut, ef), 'OEBPS/text/c0002.xhtml') || '').toString('utf8') : '';
    ok(ch2.includes('表格左格') && ch2.includes('表格右格'), '表格里的文字没丢');
    ok((ch2.match(/文本框里的字/g) || []).length === 1, '文本框内容只出现一次（Fallback 已去重）');
    await shot('91-DOCX-导出完成.png');

    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 正文目录页 / 章顶导航
async function groupTocNav() {
  const h = await createHarness(9356, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】第 5 步：两个开关默认关闭');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 120);
    for (let i = 0; i < 3; i++) { await evalJS(`document.getElementById('btnNext').click()`); await sleep(350); }
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '5'`);
    ok(await evalJS(`!!document.getElementById('optTocPage') && !!document.getElementById('optChapterNav')`), '两个勾选项都在');
    ok(await evalJS(`!document.getElementById('optTocPage').checked && !document.getElementById('optChapterNav').checked`), '默认都没勾（零回退）');
    ok(await evalJS(`document.querySelectorAll('input[name=tocLevel]').length === 3`), '目录层级三个选项都在');
    ok(await evalJS(`document.querySelector('input[name=tocLevel]:checked')?.value === 'auto'`), '目录层级默认「自适应」');

    console.log('\n【2】勾上后导出');
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-toc-'));
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(tmpOut)}`);
    await evalJS(`(()=>{document.getElementById('optTocPage').click();document.getElementById('optChapterNav').click();})()`);
    ok(await evalJS(`document.getElementById('optTocPage').checked && document.getElementById('optChapterNav').checked`), '两个都勾上了');
    const done = await evalJS(`(async()=>{
      document.getElementById('title').value='目录页测试';
      document.getElementById('title').dispatchEvent(new Event('input'));
      document.getElementById('btnNext').click();
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='6') break; await new Promise(r=>setTimeout(r,150)); }
      document.getElementById('btnNext').click();
      for(let i=0;i<300;i++){ if(document.querySelector('.stp.on')?.dataset.step==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(done.includes('导出完成'), '导出成功');

    const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    ok(!!ef, '成品 epub 落盘');
    const names = ef ? epubNames(path.join(tmpOut, ef)) : [];
    ok(names.includes('OEBPS/text/tocpage.xhtml'), '成品里有正文目录页');
    const c1 = ef ? epubEntry(path.join(tmpOut, ef), 'OEBPS/text/c0001.xhtml') : null;
    const c1Txt = c1 ? c1.toString('utf8') : '';
    ok(c1Txt.includes('chap-nav') && c1Txt.includes('下一章'), '第一章章顶有导航条');
    ok(!c1Txt.includes('上一章'), '第一章没有「上一章」');

    console.log('\n【3】导出后开关复位');
    ok(await evalJS(`!document.getElementById('optTocPage').checked && !document.getElementById('optChapterNav').checked`), '两个勾选都已复位');
    await shot('13-第5步-目录页导航.png');
    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 自定义清理规则
async function groupRules() {
  const h = await createHarness(9357, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】第 3 步：规则卡片就位、初始为空');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 120);
    await waitFor(evalJS, `!document.getElementById('btnNext').disabled`, 15000);
    await evalJS(`document.getElementById('btnNext').click()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '3'`, 15000);
    ok(await evalJS(`!!document.getElementById('ruleBody') && !!document.getElementById('btnRuleAdd')`), '规则卡片与按钮都在');
    ok(await evalJS(`document.getElementById('ruleBody').innerText.includes('还没有规则')`), '初始是空态');

    console.log('\n【2】加两条规则（一条正则写坏，先验拦截）');
    await evalJS(`document.getElementById('btnRuleAdd').click()`);
    await sleep(200);
    await evalJS(`(()=>{
      const set=(id,v)=>{const e=document.getElementById(id);e.value=v;e.dispatchEvent(new Event('input'));};
      set('ruleName','坏正则'); set('ruleFind','(');
      document.getElementById('ruleType').value='regex';
      document.getElementById('btnRuleSave').click();
    })()`);
    await sleep(250);
    ok(await evalJS(`!document.getElementById('ruleNote').classList.contains('hide') && document.getElementById('ruleNote').innerText.includes('正则')`), '坏正则给红字提示');
    ok(await evalJS(`!document.getElementById('ruleBody').innerText.includes('坏正则')`), '坏规则没有进列表');
    await evalJS(`document.getElementById('btnRuleCancel').click()`);

    const addRule = async (name, find, replace, type) => {
      await evalJS(`document.getElementById('btnRuleAdd').click()`);
      await sleep(120);
      await evalJS(`(()=>{
        const set=(id,v)=>{const e=document.getElementById(id);e.value=v;e.dispatchEvent(new Event('input'));};
        set('ruleName',${JSON.stringify(name)}); set('ruleFind',${JSON.stringify(find)}); set('ruleReplace',${JSON.stringify(replace)});
        document.getElementById('ruleType').value=${JSON.stringify(type || 'plain')};
        document.getElementById('btnRuleSave').click();
      })()`);
      await sleep(250);
    };
    await addRule('的→之', '的', '之', 'plain');
    await addRule('压缩句号', '。{3,}', '……', 'regex');
    ok(await evalJS(`document.querySelectorAll('#ruleBody tr').length === 2`), '列表有 2 条规则');
    ok(await evalJS(`document.getElementById('ruleCount').textContent.includes('共 2 条')`), '标题显示共 2 条');
    await shot('14-第3步-自定义规则.png');

    console.log('\n【3】带规则导出：成品正文真的被改写');
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-rules-'));
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(tmpOut)}`);
    const done = await evalJS(`(async()=>{
      const step = () => document.querySelector('.stp.on')?.dataset.step;
      // 第 3 步 → 4 → 5 → 6：一步一点，等到位再点下一步
      for (const want of ['4','5','6']) {
        document.getElementById('btnNext').click();
        for(let i=0;i<60;i++){ if(step()===want) break; await new Promise(r=>setTimeout(r,150)); }
      }
      document.getElementById('btnNext').click();   // 第 6 步 → 导出
      for(let i=0;i<300;i++){ if(step()==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    const errText = done.includes('导出完成') ? '' : await evalJS(`document.getElementById('exportResult').innerText`);
    ok(done.includes('导出完成'), '导出成功' + (errText ? '　错误：' + errText.slice(0, 120) : ''));
    ok(done.includes('规则'), '完成卡片有规则统计：' + (done.match(/规则[^\n]*/) || [''])[0]);
    const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    ok(!!ef, '成品 epub 落盘');
    const cnames = ef ? epubNames(path.join(tmpOut, ef)).filter((n) => /text\/c\d{4}\.xhtml$/.test(n)) : [];
    let joined = '';
    for (const n of cnames.slice(0, 5)) joined += epubEntry(path.join(tmpOut, ef), n).toString('utf8');
    ok(joined.length > 0 && !joined.includes('的') && joined.includes('之'), '章节正文「的」已变「之」');
    ok(await evalJS(`localStorage.getItem('jingshuge.rules.v1') !== null`), '规则已持久化到 localStorage');

    console.log('\n【4】删除规则');
    await evalJS(`window.confirm = () => true`);
    await evalJS(`document.querySelector('#ruleBody button[data-rule-del]').click()`);
    await sleep(250);
    ok(await evalJS(`document.getElementById('ruleCount').textContent.includes('共 1 条')`), '删除后剩 1 条');
    ok(await evalJS(`JSON.parse(localStorage.getItem('jingshuge.rules.v1')).rules.length === 1`), '删除也写回了 localStorage');

    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 元数据 + 简繁
async function groupMetaZh() {
  const h = await createHarness(9358, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】第 4 步：扩展元数据表单就位');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 120);
    for (let i = 0; i < 2; i++) {
      await waitFor(evalJS, `!document.getElementById('btnNext').disabled`, 15000);
      await evalJS(`document.getElementById('btnNext').click()`);
      await sleep(300);
    }
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '4'`, 15000);
    ok(await evalJS(`!!document.getElementById('translator') && !!document.getElementById('isbn') && !!document.getElementById('description')`), '译者/ISBN/简介等控件都在');
    ok(await evalJS(`document.getElementById('language').value === 'zh-CN'`), '语言默认 zh-CN');
    ok(await evalJS(`document.getElementById('subjects').placeholder.includes('玄幻')`), '分类输入框有提示');

    console.log('\n【2】填元数据 + 第 3 步选简→繁');
    await evalJS(`(()=>{
      const set=(id,v)=>{const e=document.getElementById(id);e.value=v;e.dispatchEvent(new Event('input'));};
      set('translator','測試譯者'); set('publisher','測試出版社'); set('isbn','978-7-000-00000-0');
      set('subjects','玄幻, 小说'); set('language','zh-TW'); set('description','一句话简介。');
    })()`);
    ok(await evalJS(`document.getElementById('language').value === 'zh-TW'`), '语言改成 zh-TW');
    await evalJS(`document.getElementById('btnPrev').click()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '3'`);
    // 简繁从第 3 步挪到第 5 步「排版」，预览要跟着转
    ok(await evalJS(`(() => {
      const s3 = document.querySelector('.wrap.step[data-step="3"]');
      return document.querySelector('.stp.on')?.dataset.step === '3' && !s3.querySelector('input[name=zhMode]');
    })()`), '第 3 步不再有简繁（挪到排版页了）');
    await evalJS(`document.getElementById('btnNext').click()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '4'`, 15000);
    await evalJS(`document.getElementById('btnNext').click()`);
    await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '5'`, 15000);
    ok(await evalJS(`(() => {
      const s5 = document.querySelector('.wrap.step[data-step="5"]');
      return !!s5.querySelector('input[name=zhMode][value=s2t]') && s5.offsetParent !== null;
    })()`), '排版页有简繁选项（且真的显示着）');
    const zhBefore = await evalJS(`document.querySelector('#typoPrev p')?.textContent || ''`);
    await evalJS(`document.querySelector('input[name=zhMode][value=s2t]').click()`);
    await sleep(700);
    const zhAfter = await evalJS(`document.querySelector('#typoPrev p')?.textContent || ''`);
    ok(await evalJS(`document.querySelector('input[name=zhMode]:checked').value === 's2t'`), '选中简→繁');
    ok(!!zhBefore && zhBefore !== zhAfter, '左边预览跟着转成繁体了',
      (zhBefore || '').slice(0, 10) + ' → ' + (zhAfter || '').slice(0, 10));

    console.log('\n【3】导出：OPF 与正文都对');
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-metazh-'));
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(tmpOut)}`);
    const done = await evalJS(`(async()=>{
      const step = () => document.querySelector('.stp.on')?.dataset.step;
      // 走到这里已经在第 5 步（简繁那步），只差第 6 步
      for (const want of ['6']) {
        document.getElementById('btnNext').click();
        for(let i=0;i<60;i++){ if(step()===want) break; await new Promise(r=>setTimeout(r,150)); }
      }
      document.getElementById('btnNext').click();
      for(let i=0;i<300;i++){ if(step()==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(done.includes('导出完成'), '导出成功');
    ok(done.includes('简繁') && done.includes('简→繁'), '完成卡片显示简繁：' + (done.match(/简繁[^\n]*/) || [''])[0]);
    const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    ok(!!ef, '成品落盘');
    const opf = ef ? epubEntry(path.join(tmpOut, ef), 'OEBPS/content.opf').toString('utf8') : '';
    ok(opf.includes('測試譯者') && opf.includes('測試出版社') && opf.includes('urn:isbn:9787000000000'),
      'OPF 里有译者/出版社/ISBN' + (opf ? '' : '　（OPF 没读到）') + (opf && !opf.includes('測試譯者') ? '　片段：' + opf.slice(0, 160).replace(/\n/g, ' ') : ''));
    ok(opf.includes('zh-TW') && (opf.match(/<dc:subject>/g) || []).length === 2, 'OPF 里有语言与两条分类');
    const c1 = ef ? epubEntry(path.join(tmpOut, ef), 'OEBPS/text/c0001.xhtml').toString('utf8') : '';
    ok(/[陸與這個們裡發後]/.test(c1), '正文确实是繁体');

    console.log('\n【4】导出后表单复位');
    ok(await evalJS(`document.getElementById('language').value === 'zh-CN' && document.getElementById('translator').value === ''`), '元数据清空、语言回 zh-CN');
    await shot('15-第4步-元数据.png');
    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 方案记忆
// 分卷 / 清理选择 / 书籍信息 记住 + 自动恢复 + 导出导入 + 清除
async function groupProj() {
  const h = await createHarness(9371, OUT);
  const { evalJS, shot } = h;
  const volName = (i = 0) => evalJS(`(()=>{
    const tr = document.getElementById('volBody').children[${i}];
    const inp = tr && tr.children[1].querySelector('input');
    return inp ? inp.value : null;
  })()`);
  const projState = () => evalJS(`({
    note: document.getElementById('projState').textContent + ' ' + document.getElementById('projNote').textContent,
    hasItem: !!localStorage.getItem('jingshuge.proj.v1.item.' + (window.__fpProbe || '')),
    idx: JSON.parse(localStorage.getItem('jingshuge.proj.v1') || '[]').length,
    keys: Object.keys(localStorage).filter(k => k.startsWith('jingshuge.proj.v1.item.')).length,
  })`);
  try {
    console.log('\n【1】载入并改卷名');
    await loadBook(evalJS, BOOK2, '方案记忆.txt', 120);
    ok(await evalJS(`document.querySelector('.stp.on').dataset.step === '2'`), '进到第 2 步');
    const before = await volName(0);
    await evalJS(`(()=>{
      const inp = document.getElementById('volBody').children[0].children[1].querySelector('input');
      inp.value = '第一卷·测试';
      inp.dispatchEvent(new Event('change', { bubbles: true }));
    })()`);
    await sleep(1400);   // 等防抖写入
    let st = await projState();
    ok(st.keys === 1, `方案已自动写入（${st.keys} 本）`);
    ok(st.idx === 1, `索引里有 ${st.idx} 条`);
    ok(st.note.includes('已自动记住'), '状态行显示「已自动记住」：' + st.note.slice(0, 40));
    ok(await volName(0) === '第一卷·测试', '卷名已改成测试值');
    await shot('33-方案记忆-已保存.png');

    console.log('\n【2】刷新页面后重新载入同一本书 → 自动恢复');
    await evalJS(`location.reload()`);
    await sleep(2200);
    let ready = false;
    for (let i = 0; i < 30; i++) {
      try { if (await evalJS(`!!document.getElementById('drop')`)) { ready = true; break; } } catch (e) {}
      await sleep(300);
    }
    ok(ready, '页面重新起来');
    await loadBook(evalJS, BOOK2, '方案记忆.txt', 120);
    await sleep(600);
    ok(await volName(0) === '第一卷·测试', '卷名被恢复成「' + (await volName(0)) + '」');
    st = await projState();
    ok(st.note.includes('已恢复'), '状态行显示「已恢复」：' + st.note.slice(0, 46));
    ok(await evalJS(`document.getElementById('title').value.length > 0`), '书名也一起回来了');
    await shot('34-方案记忆-自动恢复.png');

    console.log('\n【3】「丢弃」→ 回到自动分卷 + 存下来的方案删掉');
    await evalJS(`document.getElementById('btnProjDiscard') && document.getElementById('btnProjDiscard').click()`);
    await sleep(600);
    const after = await volName(0);
    ok(after !== '第一卷·测试', `卷名回到自动（现在是「${after || '空'}」，原来是「${before || '空'}」）`);
    st = await projState();
    ok(st.keys === 0, 'localStorage 里这本的方案已删除');
    ok(st.note.includes('丢弃'), '状态行提示已丢弃');

    console.log('\n【4】导入方案文件');
    const pj = {
      v: 1, fp: 'imported', kind: 'txt', fileName: '方案记忆.txt', size: 1,
      bounds: [{ line: 0, name: '导入的卷名' }], manual: [],
      opts: { removeAds: true, removeSeps: true, joinHeaders: true, skipClean: false, typoClean: false },
      rows: [], info: { title: '导入的书名', author: '导入作者' }, out: {}, cover: null,
    };
    await evalJS(`(()=>{
      const f = new File([${JSON.stringify(JSON.stringify(pj))}], 'p.json', {type:'application/json'});
      const dt = new DataTransfer(); dt.items.add(f);
      const inp = document.getElementById('projFile');
      inp.files = dt.files;
      inp.dispatchEvent(new Event('change', { bubbles: true }));
    })()`);
    await sleep(900);
    ok(await volName(0) === '导入的卷名', '卷名来自导入的方案');
    ok(await evalJS(`document.getElementById('title').value === '导入的书名'`), '书名来自导入的方案');
    st = await projState();
    ok(st.note.includes('已导入'), '状态行提示已导入：' + st.note.slice(0, 40));

    console.log('\n【5】导出方案 → 提示 + 有下载文件');
    await evalJS(`window.__dl = null;
      const _c = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function(){ window.__dl = this.download; };
      document.getElementById('btnProjExport').click();
      HTMLAnchorElement.prototype.click = _c;`);
    await sleep(400);
    const dl = await evalJS(`window.__dl`);
    ok(/净书阁方案\.json$/.test(String(dl)), `导出文件名 = ${dl}`);
    ok(await evalJS(`document.getElementById('projNote').textContent.includes('已导出方案')`), '状态行提示已导出');

    console.log('\n【6】清除这本的方案（确认框选「是」）');
    await evalJS(`window.confirm = () => true`);
    await evalJS(`document.getElementById('btnProjClear').click()`);
    await sleep(500);
    st = await projState();
    ok(st.keys === 0, '清除后 localStorage 没有这本的方案');
    ok(await volName(0) === '导入的卷名', '清除方案不动当前界面的分卷（只删存档）');
    await shot('35-方案记忆-清除后.png');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 深色主题
async function groupTheme() {
  const h = await createHarness(9372, OUT);
  const { evalJS, shot } = h;
  const st = () => evalJS(`({
    theme: document.documentElement.dataset.theme || '',
    mode: document.getElementById('btnTheme').dataset.mode,
    auto: document.getElementById('btnTheme').classList.contains('auto'),
    sun: getComputedStyle(document.querySelector('#btnTheme .ti-sun')).display !== 'none',
    moon: getComputedStyle(document.querySelector('#btnTheme .ti-moon')).display !== 'none',
    badge: getComputedStyle(document.querySelector('#btnTheme .ta')).display !== 'none',
    title: document.getElementById('btnTheme').title,
    radio: (document.querySelector('#setThemeSeg input:checked') || {}).value || '',
    body: getComputedStyle(document.body).backgroundColor,
    ink: getComputedStyle(document.body).color,
    card: (document.querySelector('.card') ? getComputedStyle(document.querySelector('.card')).backgroundColor : ''),
    stat: (document.querySelector('.stat') ? getComputedStyle(document.querySelector('.stat')).backgroundColor : ''),
    input: getComputedStyle(document.getElementById('title')).backgroundColor,
    stored: localStorage.getItem('jingshuge.theme'),
  })`);
  try {
    console.log('\n【1】默认「自动」：图标跟系统、带一个 A');
    let s = await st();
    ok(s.mode === 'system' && s.auto && s.badge, `默认自动（mode=${s.mode}，带 A）`);
    ok(s.sun && !s.moon, '浅色下显示太阳（不是月亮）');
    ok(s.title.includes('跟随系统'), `按钮提示：${s.title}`);
    ok(s.radio === 'system', '设置里「自动」是选中态');
    // headless 的 prefers-color-scheme 是浅色，所以自动模式下页面也是浅的
    ok(s.theme === '', `data-theme = 「${s.theme || '未设置'}」`);
    ok(s.body === 'rgb(243, 239, 228)', `背景是宣纸色 ${s.body}`);
    await shot('36-主题-自动.png');

    console.log('\n【2】点按钮 → 改成手动深色（A 消失，图标变月亮）');
    await evalJS(`document.getElementById('btnTheme').click()`);
    await sleep(1500);                                   // 等 View Transition 走完（1.15s）
    s = await st();
    ok(s.theme === 'dark', `data-theme = ${s.theme}`);
    ok(s.stored === 'dark', `已记在 localStorage：${s.stored}`);
    ok(s.mode === 'dark' && !s.auto && !s.badge, '点一下就从「自动」变成手动（A 没了）');
    ok(s.moon && !s.sun, '深色下显示月亮（不是太阳）');
    ok(s.radio === 'dark', '设置里的主题跟着变成「深色」—— 自动被关掉了');
    ok(s.body === 'rgb(20, 28, 28)', `背景是墨底 ${s.body}`);
    ok(s.ink === 'rgb(240, 234, 220)', `文字是宣纸白 ${s.ink}`);
    ok(s.card === 'rgb(32, 44, 44)', `卡片底色跟着换 ${s.card}`);
    ok(await evalJS(`!!document.getElementById('inkBlob')`), '墨团元素在');
    ok(await evalJS(`document.getElementById('inkBlob').dataset.to === 'dark'`), '墨团目标是深色');
    ok(await evalJS(`document.getElementById('btnTheme').classList.contains('spin')`), '按钮图标带转场');
    ok(await evalJS(`getComputedStyle(document.documentElement).getPropertyValue('--ink-x').includes('px')`),
      '晕开中心记在 --ink-x');
    ok(await evalJS(`(() => {
      const button = document.getElementById('btnTheme');
      for (let index = 0; index < 8; index++) {
        button.click();
        if (button.dataset.mode !== (index % 2 ? 'dark' : 'light')) return false;
      }
      return true;
    })()`), '连续切换八次，每次立即生效');
    await sleep(450);
    await shot('37-主题-深色.png');

    console.log('\n【3】载入一本书，看深色下各块不残留白底');
    await loadBook(evalJS, BOOK2, '深色测试.txt', 120);
    await sleep(500);
    s = await st();
    ok(await evalJS(`(() => {
      const card = document.getElementById('volCard');
      const ratio = card.clientWidth / card.parentElement.clientWidth;
      const table = card.querySelector('.chwrap');
      return ratio > .41 && ratio < .5 && table.scrollWidth <= table.clientWidth + 1;
    })()`), '分卷占四成以上，表格无横向溢出');
    ok(s.stat === 'rgb(34, 48, 47)', `统计格底色 ${s.stat}`);
    ok(s.input === 'rgb(37, 52, 51)', `输入框底色 ${s.input}`);
    ok(await evalJS(`!getComputedStyle(document.querySelector('.stepper')).backgroundColor.includes('251, 248, 241')`),
      '步骤条底色也没留白');
    ok(await evalJS(`getComputedStyle(document.querySelector('.card')).boxShadow.includes('inset')`),
      '深色卡片带一道内高光（水墨的「留白边」）');
    await shot('38-主题-深色-第2步.png');
    await h.send('Emulation.setDeviceMetricsOverride', { width: 940, height: 640, deviceScaleFactor: 1, mobile: false });
    try {
      ok(await evalJS(`(() => {
        const table = document.querySelector('#volCard .grow');
        const name = table.querySelector('input.volname');
        return table.clientHeight >= 125 && name.clientWidth >= 170 && table.scrollWidth <= table.clientWidth + 1;
      })()`), '最小窗口分卷行可见，卷名可编辑且无需横滚');
    } finally { await h.send('Emulation.clearDeviceMetricsOverride'); }

    console.log('\n【4】刷新后保持深色');
    await evalJS(`location.reload()`);
    await sleep(2200);
    let ready = false;
    for (let i = 0; i < 30; i++) {
      try { if (await evalJS(`!!document.getElementById('btnTheme')`)) { ready = true; break; } } catch (e) {}
      await sleep(300);
    }
    ok(ready, '页面重新起来');
    s = await st();
    ok(s.theme === 'dark', '刷新后仍是深色');
    ok(s.mode === 'dark' && !s.auto, '刷新后仍是手动（A 不在）');
    ok(s.moon, '图标仍是月亮');

    console.log('\n【5】再点回浅色');
    await evalJS(`document.getElementById('btnTheme').click()`);
    await sleep(1500);
    s = await st();
    ok(s.theme === '', '回到浅色（属性已移除）');
    ok(s.stored === 'light', `记住 ${s.stored}`);
    ok(s.body === 'rgb(243, 239, 228)', `背景回到 ${s.body}`);
    ok(s.sun && !s.moon, '图标变回太阳');
    ok(await evalJS(`document.getElementById('inkBlob').dataset.to === 'light'`), '这回墨团是纸色');
    ok(await evalJS(`!document.getElementById('btnTheme').classList.contains('spin')`), '图标转回来');
    await shot('39-主题-回到浅色.png');

    console.log('\n【6】设置里选「自动」→ 按钮带 A；系统换深色时自动跟着变');
    await evalJS(`(()=>{const r=document.querySelector('input[name=setTheme][value="system"]');r.checked=true;r.dispatchEvent(new Event('change',{bubbles:true}));})()`);
    await sleep(900);
    s = await st();
    ok(s.mode === 'system' && s.auto && s.badge, '选「自动」后按钮带 A');
    ok(s.title.includes('跟随系统'), `提示改成：${s.title}`);
    ok((await evalJS(`JSON.parse(localStorage.getItem('jsh.settings')).theme`)) === 'system', '设置存成 system');
    // 把「系统」切成深色：自动模式应该自己跟着变，A 还在
    await h.send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: 'dark' }] });
    await sleep(900);
    s = await st();
    ok(s.theme === 'dark' && s.auto && s.badge, `系统切深色，自动跟着变深（data-theme=${s.theme}，A 还在）`);
    await h.send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: 'light' }] });
    await sleep(900);
    s = await st();
    ok(s.theme === '' && s.auto, '系统换回浅色，自动也跟着回来');

    console.log('\n【7】自动状态下点顶栏图标 → 变手动，设置里也关掉自动');
    await evalJS(`document.getElementById('btnTheme').click()`);
    await sleep(1500);
    s = await st();
    ok(!s.auto && !s.badge, '点一下顶栏图标就退出自动（A 消失）');
    ok(s.mode === 'dark', '自动是浅色时点一下 = 手动改成深色');
    ok(s.radio === s.mode, '设置里也跟着变成手动那一项');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 封面诊断
async function groupCoverDiag() {
  const h = await createHarness(9373, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】载入 → 第 4 步');
    await loadBook(evalJS, BOOK2, '封面诊断.txt', 120);
    await evalJS(`document.getElementById('btnNext').click()`);   // 2 → 3
    await sleep(400);
    await evalJS(`document.getElementById('btnNext').click()`);   // 3 → 4
    await sleep(400);
    ok(await evalJS(`document.querySelector('.stp.on').dataset.step === '4'`), '进到第 4 步');
    ok(await evalJS(`document.getElementById('coverDiag').classList.contains('hide')`), '没选封面时诊断表不显示');

    console.log('\n【2】拖一张 256×256 的 PNG 进去');
    const cb64 = fs.readFileSync(COVER).toString('base64');
    const diag = await evalJS(`(async()=>{
      const bin = Uint8Array.from(atob(${JSON.stringify(cb64)}), c=>c.charCodeAt(0));
      const f = new File([bin], 'cover.png', {type:'image/png'});
      const dt = new DataTransfer(); dt.items.add(f);
      document.getElementById('coverPrev').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true}));
      for(let i=0;i<80;i++){ if(!document.getElementById('coverDiag').classList.contains('hide')) break; await new Promise(r=>setTimeout(r,200)); }
      const box = document.getElementById('coverDiag');
      const rows = [...box.querySelectorAll('.drow')].map(r => ({
        k: r.querySelector('.dk').textContent,
        v: r.querySelector('.dv').textContent,
        tag: r.querySelector('.tag') ? r.querySelector('.tag').textContent : '',
        lv: r.querySelector('.tag') ? r.querySelector('.tag').className.replace('tag ','') : '',
      }));
      return { hidden: box.classList.contains('hide'), rows, note: document.getElementById('coverNote').textContent };
    })()`);
    ok(!diag.hidden, '诊断表显示出来了');
    console.log('     ' + diag.rows.map((r) => `${r.k}=${r.v}[${r.tag}]`).join('　'));
    ok(diag.rows.length >= 4, `诊断 ${diag.rows.length} 行`);
    ok(diag.rows.some((r) => r.k === '原始尺寸' && r.v === '256×256'), '原始尺寸 256×256');
    const sizeRow = diag.rows.find((r) => r.k === '原始尺寸');
    ok(sizeRow && sizeRow.tag === '偏小' && sizeRow.lv === 'warn', '尺寸偏小 → 黄色「偏小」');
    const fmtRow = diag.rows.find((r) => r.k === '原始格式');
    ok(fmtRow && fmtRow.v === 'PNG', `原始格式 = ${fmtRow && fmtRow.v}`);
    ok(fmtRow && fmtRow.tag.includes('透明'), 'PNG 提示透明区会变白');
    const outRow = diag.rows.find((r) => r.k === '成品');
    ok(outRow && /×/.test(outRow.v) && /KB|B/.test(outRow.v), `成品行 = ${outRow && outRow.v}`);
    await shot('40-封面诊断.png');

    console.log('\n【3】移除封面 → 诊断表收起');
    await evalJS(`document.getElementById('btnCoverRm').click()`);
    await sleep(400);
    ok(await evalJS(`document.getElementById('coverDiag').classList.contains('hide')`), '诊断表已收起');
    ok(await evalJS(`document.getElementById('coverDiag').innerHTML === ''`), '诊断表内容已清空');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 正文插图（T7·）
// 页面里现造一本带图 EPUB 拖进去 → 导出 → 检查成品里图片与引用都还在。
// 这里走的是完整链路（读源书 → 界面状态 → 打包 → 落盘 → 验收），比 img_test 多一层界面对接。
function groupEpubImg() {
  return (async () => {
    const h = await createHarness(9361, OUT);
    const { evalJS, shot } = h;
    try {
      console.log('\n【1】拖入带图 EPUB → 第 2 步显示「正文插图」');
      await evalJS(`(async()=>{
        const b64='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==';
        const bin=atob(b64); const u8=new Uint8Array(bin.length);
        for(let i=0;i<bin.length;i++) u8[i]=bin.charCodeAt(i);
        const built = await EpubBuilder.buildEpub({
          title:'带图输入测试', author:'测试作者',
          images:[{mime:'image/png', bytes:u8}],
          volumes:[{name:'', chapters:[
            {num:1,text:'带图章',paras:['第一段正文。','\uE1000\uE101','第二段正文。']}]}]
        },{});
        window.__imgEpub = built.bytes;
      })()`);
      await evalJS(`(()=>{
        const f = new File([window.__imgEpub], '带图输入测试.epub', {type:'application/epub+zip'});
        const dt = new DataTransfer(); dt.items.add(f);
        document.getElementById('drop').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true}));
      })()`);
      await waitFor(evalJS, `document.querySelector('.stp.on')?.dataset.step === '2'`, 200);
      ok(await evalJS(`document.querySelector('.stp.on')?.dataset.step === '2'`), '带图 EPUB 载入后进第 2 步');
      const st = await evalJS(`document.getElementById('stats').innerText.replace(/\\n/g,' ')`);
      ok(st.includes('正文插图'), '体检里多出「正文插图」一格', st.slice(0, 80));
      ok(st.includes('1 张'), '认出了 1 张正文图');
      // 这一格是拿 S.epubImages 渲染出来的，所以它显示 1 张就说明状态里确实存着这张图
      const imgCell = await evalJS(`(()=>{const c=[...document.querySelectorAll('#stats .stat')].find(x=>x.innerText.includes('正文插图'));return c?c.querySelector('.v').innerText:'(无)';})()`);
      ok(imgCell.trim() === '1 张', '插图计数那一格写的是「1 张」', imgCell);
      await shot('41-带图EPUB-第2步.png');

      console.log('\n【2】导出 → 成品里图片与引用都在');
      const origOut = await evalJS(`document.getElementById('outDir').value`);
      const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-img-'));
      await evalJS(`document.getElementById('outDir').value=${JSON.stringify(tmpOut)}`);
      const done = await evalJS(`(async()=>{
        // EPUB 输入也是 6 步：2 → 3 → 4 → 5 → 6 → 导出，逐跳等，别指望一次点到位
        for (const target of ['3','4','5','6']) {
          document.getElementById('btnNext').click();
          for(let i=0;i<60;i++){
            if(document.querySelector('.stp.on')?.dataset.step===target) break;
            await new Promise(r=>setTimeout(r,150));
          }
        }
        document.getElementById('btnNext').click();
        for(let i=0;i<300;i++){ if(document.querySelector('.stp.on')?.dataset.step==='1') break; await new Promise(r=>setTimeout(r,250)); }
        return document.getElementById('doneBox').innerText;
      })()`);
      ok(done.includes('导出完成'), '导出成功：' + done.replace(/\n/g, ' ').slice(0, 50));
      ok(done.includes('通过'), '结构验收通过');

      const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
      ok(!!ef, '成品 epub 落盘');
      const fp = ef ? path.join(tmpOut, ef) : '';
      const names = ef ? epubNames(fp) : [];
      ok(names.some((n) => /^OEBPS\/images\/i\d{4}\.png$/.test(n)), '图片文件写进成品了');
      const c1 = ef ? epubEntry(fp, 'OEBPS/text/c0001.xhtml') : null;
      const c1Txt = c1 ? c1.toString('utf8') : '';
      ok(/<div class="illus"><img src="\.\.\/images\/i\d{4}\.png"/.test(c1Txt), '正文里写成了插图块，路径对得上');
      ok(c1Txt.includes('第一段正文。') && c1Txt.includes('第二段正文。'), '前后正文都还在');
      const css = ef ? epubCss(fp) : null;
      ok(!!css && css.includes('.illus'), 'CSS 里带上了 .illus 规则');
      await shot('42-带图EPUB-成品.png');

      // 还原输出目录，别把临时目录写进真实配置
      await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
      await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
      fs.rmSync(tmpOut, { recursive: true, force: true });
    } catch (e) {
      console.error('\n验收中断:', e.message); fail++;
    } finally { await h.close(); }
  })();
}

// ════════════════════════════════════════════════════════════════ 内置字体（T8）
async function groupFontPreset() {
  const h = await createHarness(9360, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】第 5 步：7 个字体芯片，默认不嵌入');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 120);
    for (let i = 0; i < 3; i++) { await evalJS(`document.getElementById('btnNext').click()`); await sleep(400); }
    ok(await evalJS(`document.querySelectorAll('#fontChips .fchip').length === 7`), '七个芯片（不嵌入 + 五款 + 自定义）');
    ok(await evalJS(`document.querySelector('#fontChips .fchip.on')?.dataset.font === 'none'`), '默认选中「不嵌入」');
    ok(await evalJS(`document.documentElement.scrollHeight <= window.innerHeight + 2`), '加字体预览后页面仍不整体下滑');

    console.log('\n【2】点「霞鹜文楷」→ 预览换字、本地字体真的加载');
    await evalJS(`document.querySelector('#fontChips .fchip[data-font="kai"]').click()`);
    let got = false;
    for (let i = 0; i < 40; i++) {
      got = await evalJS(`document.getElementById('fontName').textContent.includes('霞鹜文楷')`);
      if (got) break;
      await sleep(200);
    }
    ok(got, '字体名显示「霞鹜文楷」');
    ok(await evalJS(`document.querySelector('#fontChips .fchip.on')?.dataset.font === 'kai'`), '楷体芯片高亮');
    let fontOk = false;
    for (let i = 0; i < 30; i++) {
      fontOk = await evalJS(`[...document.fonts].some(face => face.family.startsWith('Book Font ') && face.status === 'loaded')`);
      if (fontOk) break;
      await sleep(150);
    }
    ok(fontOk, '字体真的加载进浏览器');
    ok(await evalJS(`getComputedStyle(document.getElementById('typoPrev')).fontFamily.includes('Book Font')`), '左边大预览用上嵌入字体');
    ok(await evalJS(`localStorage.getItem('jsh.fontPreset') === 'kai'`), '选择记在 localStorage');
    await shot('16-第5步-内置字体楷.png');

    console.log('\n【3】导出 → 字体进 zip，导出后复位');
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-fpreset-'));
    const done = await evalJS(`(async()=>{
      document.getElementById('title').value='字体预设测试';
      document.getElementById('title').dispatchEvent(new Event('input'));
      document.getElementById('outDir').value=${JSON.stringify(tmpOut)};
      document.getElementById('btnNext').click();
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='6') break; await new Promise(r=>setTimeout(r,150)); }
      document.getElementById('btnNext').click();
      for(let i=0;i<300;i++){ if(document.querySelector('.stp.on')?.dataset.step==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(done.includes('导出完成'), '导出成功');
    const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    const names = ef ? epubNames(path.join(tmpOut, ef)) : [];
    ok(names.includes('OEBPS/fonts/embed.ttf'), '成品含 OEBPS/fonts/embed.ttf');
    const css = ef ? epubCss(path.join(tmpOut, ef)) : '';
    ok(css && css.includes('@font-face'), '成品 CSS 有 @font-face');
    ok(await evalJS(`getComputedStyle(document.getElementById('fontBar')).display === 'none'`), '导出后字体复位');
    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });

    console.log('\n【4】自定义导入 → 芯片切到「自定义」');
    const custom = await evalJS(`(async()=>{
      const b = await (await fetch('/fonts/zhuque-fangsong.ttf')).arrayBuffer();
      const f = new File([b], '我的字体.ttf', {type:'font/ttf'});
      const dt = new DataTransfer(); dt.items.add(f);
      const el = document.getElementById('fontFile'); el.files = dt.files;
      el.dispatchEvent(new Event('change'));
      for (let i=0;i<40;i++){ if(document.getElementById('fontName').textContent.includes('我的字体')) return true; await new Promise(r=>setTimeout(r,200)); }
      return document.getElementById('fontName').textContent;
    })()`);
    ok(custom === true, '自定义字体导入成功');
    ok(await evalJS(`document.querySelector('#fontChips .fchip.on')?.dataset.font === 'custom'`), '自定义芯片高亮');
    ok(await evalJS(`localStorage.getItem('jsh.fontPreset') === 'custom'`), '自定义选择也记住');
    await shot('17-第5步-自定义字体.png');

    console.log('\n【5】字体直接作用在左边大预览上（删掉单独那句话样张）');
    ok(await evalJS(`document.getElementById('fpName').textContent === '我的字体（嵌入）'`),
      `自定义字体时字体名写「${await evalJS(`document.getElementById('fpName').textContent`)}」`);
    await evalJS(`document.querySelector('#fontChips .fchip[data-font="none"]').click()`);
    await sleep(600);
    ok(await evalJS(`document.getElementById('fpName').textContent === '系统宋体（不嵌入）' && !document.getElementById('fpName').classList.contains('on')`),
      '切「不嵌入」→ 字体名变「系统宋体（不嵌入）」且不高亮');
    await evalJS(`document.querySelector('#fontChips .fchip[data-font="kai"]').click()`);
    await sleep(2500);
    ok(await evalJS(`document.getElementById('fpName').textContent === '霞鹜文楷（嵌入）' && document.getElementById('fpName').classList.contains('on')`),
      '切「霞鹜文楷」→ 字体名变「霞鹜文楷（嵌入）」并高亮');
    ok(await evalJS(`!document.getElementById('fontPrev') && !document.querySelector('.fp-line')`),
      '单独的一句话字体样张已删掉');
    ok(await evalJS(`getComputedStyle(document.getElementById('typoPrev')).fontFamily.includes('Book Font')`),
      '左边大预览（这本书的开头）用上嵌入字体');
    const ink = await evalJS(`(()=>{
      const el = document.getElementById('typoPrev');
      const fam = getComputedStyle(el).fontFamily;
      const c = document.createElement('canvas').getContext('2d');
      const m = (f) => { c.font = f; const x = c.measureText('暮'); return Math.round(x.actualBoundingBoxAscent * 10) / 10 + '/' + Math.round(x.actualBoundingBoxDescent * 10) / 10; };
      return { emb: m('100px ' + fam), serif: m('100px serif') };
    })()`);
    ok(ink.emb !== ink.serif, `大预览真的用了嵌入字体（墨迹盒 ${ink.emb} ≠ 宋体 ${ink.serif}）`);
    ok(await evalJS(`!document.getElementById('fontSample')`), '不再显示小样张');
    const glyphs = await evalJS(`(async () => {
      const canvas = document.createElement('canvas');
      canvas.width = 360; canvas.height = 90;
      const context = canvas.getContext('2d');
      const images = new Set();
      for (const id of ['song', 'hei', 'fang', 'yuan', 'kai']) {
        const chip = document.querySelector('#fontChips [data-font="' + id + '"]');
        chip.click();
        for (let tick = 0; tick < 100 && !chip.classList.contains('on'); tick++) await new Promise(resolve => setTimeout(resolve, 50));
        const family = getComputedStyle(document.querySelector('#typoPrev p')).fontFamily;
        if (!chip.classList.contains('on') || !family.includes('Book Font')) return -1;
        context.clearRect(0, 0, 360, 90);
        context.font = '64px ' + family;
        context.fillText('山河明月', 4, 70);
        images.add(canvas.toDataURL());
      }
      return images.size;
    })()`);
    ok(glyphs === 5, '大预览正文五款字体的中文笔画均不同');
    ok(await evalJS(`(async () => {
      for (const id of ['song', 'hei', 'none']) document.querySelector('#fontChips [data-font="' + id + '"]').click();
      await new Promise(resolve => setTimeout(resolve, 500));
      return !getComputedStyle(document.querySelector('#typoPrev p')).fontFamily.includes('Book Font') &&
        ![...document.fonts].some(face => face.family.startsWith('Book Font '));
    })()`), '快速连点后重置，不被迟到的字体覆盖');
    await evalJS(`document.querySelector('#fontChips [data-font="kai"]').click()`);
    await waitFor(evalJS, `document.querySelector('#fontChips [data-font="kai"]').classList.contains('on')`);
    ok(await evalJS(`document.getElementById('fontNote').textContent.length > 0 && !document.getElementById('fontNote').classList.contains('hide')`),
      '第 5 步就地给一句回执', await evalJS(`document.getElementById('fontNote').textContent`));
    await evalJS(`document.getElementById('typoPrev').scrollIntoView({block:'center'})`);
    await sleep(400);
    await shot('18-第5步-字体预览.png');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 自绘封面
// 选版式 → 生成 → 诊断表出现 → 导出带封面；顺带守住三条硬规矩：
//   没作者就不加、印章不许压书名、移除后不许自动变回来。
async function groupCoverArt() {
  const h = await createHarness(9375, OUT);
  const { evalJS, shot } = h;
  const sig = `(()=>{const c=document.getElementById('artPrev');const d=c.getContext('2d').getImageData(0,0,c.width,c.height).data;let s=0;for(let i=0;i<d.length;i+=4*53)s=(s*31+d[i]+d[i+1]*3+d[i+2]*7)>>>0;return s;})()`;
  try {
    console.log('\n【1】载入 → 第 4 步，「生成封面」卡片就位');
    await loadBook(evalJS, BOOK2, '自绘封面.txt', 120);
    await evalJS(`document.getElementById('btnNext').click()`);   // 2 → 3
    await sleep(400);
    await evalJS(`document.getElementById('btnNext').click()`);   // 3 → 4
    await sleep(500);
    await evalJS(`document.getElementById('author').value=''; document.getElementById('author').dispatchEvent(new Event('input'))`);
    ok(await evalJS(`document.querySelector('.stp.on').dataset.step === '4'`), '进到第 4 步');
    ok(await evalJS(`!!document.getElementById('artCard') && !!document.getElementById('artPrev')`), '生成封面卡片与预览画布在');
    ok(await evalJS(`document.querySelectorAll('#artTpls [data-tpl]').length === 8`), '八款封面版式');
    ok(await evalJS(`document.querySelectorAll('#artPals [data-pal]').length === 5`), '五套配色芯片');
    ok(await evalJS(`document.querySelector('#artTpls .fchip.on')?.dataset.tpl === 'horizon'`), '默认选中「山河远照」');
    ok(await evalJS(`CoverArt.render({ title: '山河故人', tpl: 'horizon' }).info.fs >= 150 &&
      CoverArt.render({ title: '横排长书名在封面上自动折行显示', tpl: 'horizon' }).info.rows >= 2`), '横排封面短书名放大，长书名折行');
    const colors = await evalJS(`(()=>{const c=document.getElementById('artPrev');const d=c.getContext('2d').getImageData(0,0,c.width,c.height).data;const set=new Set();for(let i=0;i<d.length;i+=4*97)set.add((d[i]>>3)+','+(d[i+1]>>3)+','+(d[i+2]>>3));return set.size;})()`);
    ok(colors > 20, `预览画布有内容（抽样色数 ${colors}）`);

    console.log('\n【2】书名 / 作者联动：没作者就不加');
    await evalJS(`document.getElementById('title').value='大道争锋'; document.getElementById('title').dispatchEvent(new Event('input'))`);
    await sleep(250);
    ok(await evalJS(`CoverArt.lastInfo.title === '大道争锋' && CoverArt.lastInfo.hasAuthor === false`), '没填作者 → 封面上不加作者');
    ok(await evalJS(`document.getElementById('artHint').textContent.includes('没填作者')`), '提示说清「没填作者，封面上不加」');
    await evalJS(`document.getElementById('author').value='误道者'; document.getElementById('author').dispatchEvent(new Event('input'))`);
    await sleep(250);
    ok(await evalJS(`CoverArt.lastInfo.author === '误道者' && CoverArt.lastInfo.hasAuthor === true`), '填了作者 → 封面带作者');

    console.log('\n【3】切版式 / 配色：预览跟着变，选择被记住');
    const s0 = await evalJS(sig);
    await evalJS(`document.querySelector('#artTpls [data-tpl="bind"]').click()`);
    await sleep(350);
    const s1 = await evalJS(sig);
    ok(await evalJS(`document.querySelector('#artTpls .fchip.on')?.dataset.tpl === 'bind'`), '点「线装题签」→ 芯片高亮');
    ok(await evalJS(`localStorage.getItem('jsh.coverTpl') === 'bind'`), '版式选择记在 localStorage');
    ok(s0 !== s1, '预览跟着换了一张');
    await evalJS(`document.querySelector('#artPals [data-pal="dai"]').click()`);
    await sleep(350);
    const s2 = await evalJS(sig);
    ok(await evalJS(`localStorage.getItem('jsh.coverPal') === 'dai'`), '配色选择记在 localStorage');
    ok(s1 !== s2, '换配色预览也变');
    await evalJS(`document.querySelector('#artTpls [data-tpl="bamboo"]').click()`);
    await sleep(350);
    const s3 = await evalJS(sig);
    ok(await evalJS(`CoverArt.lastInfo.tpl === 'bamboo'`), '切到「月下风竹」');
    ok(s2 !== s3, '月下风竹版式预览也换了');
    const classicCovers = await evalJS(`(()=>['gong','shuimo'].every(tpl=>CoverArt.PALETTES.every(pal=>{
      const r=CoverArt.render({title:'长风万里归途',author:'佚名',tpl,pal:pal.id});
      const i=r.info,d=r.canvas.getContext('2d').getImageData(0,0,r.canvas.width,r.canvas.height).data;
      const colors=new Set();for(let p=0;p<d.length;p+=4*97)colors.add((d[p]>>3)+','+(d[p+1]>>3)+','+(d[p+2]>>3));
      return i.fs>0&&i.cols>0&&i.seal&&i.seal.x>=0&&i.seal.y>=0&&
        i.seal.x+i.seal.size<=r.canvas.width&&i.seal.y+i.seal.size<=r.canvas.height&&colors.size>20;
    })))()`);
    ok(classicCovers, '朱墙鎏金与水墨寒江在五套配色下均有完整画面与题款');
    await evalJS(`document.querySelector('#artTpls [data-tpl="bind"]').click()`);
    await sleep(350);

    console.log('\n【4】点「生成封面」→ 走 setCoverFile 同一条路，诊断表照常出');
    await evalJS(`document.getElementById('btnArtGen').click()`);
    const got = await evalJS(`(async()=>{
      for(let i=0;i<100;i++){ if(!document.getElementById('coverDiag').classList.contains('hide')) break; await new Promise(r=>setTimeout(r,200)); }
      const box = document.getElementById('coverDiag');
      const rows = [...box.querySelectorAll('.drow')].map(r => ({
        k: r.querySelector('.dk').textContent, v: r.querySelector('.dv').textContent,
        tag: r.querySelector('.tag') ? r.querySelector('.tag').textContent : '',
        lv: r.querySelector('.tag') ? r.querySelector('.tag').className.replace('tag ','') : '',
      }));
      return { img: !!document.getElementById('coverPrev').querySelector('img'), rows,
               note: document.getElementById('coverNote').textContent,
               artNote: document.getElementById('artNote').textContent };
    })()`);
    ok(got.img, '封面已插进封面框');
    const sizeRow = got.rows.find((r) => r.k === '原始尺寸');
    ok(sizeRow && sizeRow.v === '900×1200', `诊断表：原始尺寸 = ${sizeRow && sizeRow.v}`);
    ok(sizeRow && sizeRow.tag === '够用' && sizeRow.lv === 'ok', '尺寸「够用」，不报警');
    const ratioRow = got.rows.find((r) => r.k === '宽高比');
    ok(ratioRow && ratioRow.tag === '接近书封', `宽高比「接近书封」（${ratioRow && ratioRow.v}）`);
    ok(got.artNote.includes('已生成'), `生成提示：${got.artNote}`);
    await shot('41-自绘封面-诊断表.png');
    await evalJS(`document.getElementById('artCard').scrollIntoView({block:'center'})`);
    await sleep(400);
    await shot('42-自绘封面-生成卡片.png');
    await evalJS(`document.getElementById('v-home').scrollTop = 0`);
    await sleep(200);

    console.log('\n【5】印章不许压题款；长书名自动分列');
    // 判据用「矩形不相交」，而不是「印章在题款左边」—— 线装版的印章在右下角，本来就不在左边；
    // 作者小字只占一段高度，印章在它下方也不算压。
    const noOverlap = `(()=>{const i=CoverArt.lastInfo;if(!i.seal||!i.block)return false;
      const s={x0:i.seal.x,y0:i.seal.y,x1:i.seal.x+i.seal.size,y1:i.seal.y+i.seal.size};
      const hit=(r)=>!(s.x1<=r.x0||s.x0>=r.x1||s.y1<=r.y0||s.y0>=r.y1);
      return !hit(i.block) && !(i.authorRect && hit(i.authorRect));})()`;
    ok(await evalJS(noOverlap), '印章矩形与题款矩形不相交');
    await evalJS(`document.getElementById('title').value='重生后才发现我有青梅竹马'; document.getElementById('title').dispatchEvent(new Event('input'))`);
    await sleep(300);
    const info = await evalJS(`({cols:CoverArt.lastInfo.cols, fs:CoverArt.lastInfo.fs, seal:CoverArt.lastInfo.seal})`);
    ok(info.cols >= 2, `长书名在线装题签里自动分列（${info.cols} 列 · ${info.fs}px）`);
    ok(await evalJS(noOverlap), '长书名下印章仍不压题款');
    ok(info.seal && info.seal.x >= 0 && info.seal.y + info.seal.size <= 1200, '印章落在画布内');
    await evalJS(`document.querySelector('#artTpls [data-tpl="qinglv"]').click()`);
    await sleep(400);
    const q = await evalJS(`({cols:CoverArt.lastInfo.cols, fs:CoverArt.lastInfo.fs})`);
    ok(q.cols >= 2, `同一本书换到青绿山水也分列（${q.cols} 列 · ${q.fs}px）`);
    ok(await evalJS(noOverlap), '青绿版印章也不压题款');

    console.log('\n【6】导出 → 成品里带着这张封面');
    await evalJS(`document.getElementById('title').value='自绘封面测试'; document.getElementById('title').dispatchEvent(new Event('input'))`);
    await sleep(900);                                   // 等手停下来，防抖后自动重画
    const origOut = await evalJS(`document.getElementById('outDir').value`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-art-'));
    const done = await evalJS(`(async()=>{
      document.getElementById('outDir').value=${JSON.stringify(tmpOut)};
      document.getElementById('btnNext').click();                 // 4 → 5
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='5') break; await new Promise(r=>setTimeout(r,200)); }
      document.getElementById('btnNext').click();                 // 5 → 6
      for(let i=0;i<40;i++){ if(document.querySelector('.stp.on')?.dataset.step==='6') break; await new Promise(r=>setTimeout(r,200)); }
      document.getElementById('btnNext').click();                 // 第 6 步的按钮就是「导出并完成」
      for(let i=0;i<300;i++){ if(document.querySelector('.stp.on')?.dataset.step==='1') break; await new Promise(r=>setTimeout(r,250)); }
      return document.getElementById('doneBox').innerText;
    })()`);
    ok(done.includes('导出完成'), '导出成功');
    const ef = fs.readdirSync(tmpOut).find((n) => n.endsWith('.epub'));
    const names = ef ? epubNames(path.join(tmpOut, ef)) : [];
    ok(names.includes('OEBPS/images/cover.jpg'), '成品 epub 含封面图 OEBPS/images/cover.jpg');
    ok(names.includes('OEBPS/text/cover.xhtml'), '成品 epub 含封面页');
    const cov = ef ? epubEntry(path.join(tmpOut, ef), 'OEBPS/images/cover.jpg') : null;
    ok(cov && cov.length > 20000, `封面图有实际内容（${cov ? cov.length : 0} 字节）`);
    await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({outDir:${JSON.stringify(origOut)}})})`);
    await evalJS(`document.getElementById('outDir').value=${JSON.stringify(origOut)}`);
    fs.rmSync(tmpOut, { recursive: true, force: true });

    console.log('\n【7】移除封面后，换版式不许自动变回来');
    await loadBook(evalJS, BOOK2, '自绘封面2.txt', 120);
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(400);
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(400);
    await evalJS(`document.getElementById('btnArtGen').click()`);
    await sleep(1500);
    ok(await evalJS(`!!document.getElementById('coverPrev').querySelector('img')`), '重新生成了一张');
    await evalJS(`document.getElementById('btnCoverRm').click()`);
    await sleep(400);
    await evalJS(`document.querySelector('#artTpls [data-tpl="gong"]').click()`);
    await sleep(600);
    ok(await evalJS(`!document.getElementById('coverPrev').querySelector('img')`), '移除后换版式不会自动把封面变回来');

    console.log('\n【8】自己上传的封面，不能被「生成封面」悄悄盖掉');
    const cb64 = fs.readFileSync(COVER).toString('base64');
    await evalJS(`(async()=>{
      const bin = Uint8Array.from(atob(${JSON.stringify(cb64)}), c=>c.charCodeAt(0));
      const f = new File([bin], 'my-cover.png', {type:'image/png'});
      const dt = new DataTransfer(); dt.items.add(f);
      document.getElementById('coverPrev').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true}));
      for(let i=0;i<80;i++){ if(document.getElementById('coverPrev').querySelector('img')) break; await new Promise(r=>setTimeout(r,200)); }
    })()`);
    ok(await evalJS(`!!document.getElementById('coverPrev').querySelector('img')`), '自己的图插上了');
    const mine = await evalJS(`document.getElementById('coverNote').textContent`);
    await evalJS(`document.querySelector('#artTpls [data-tpl="shuimo"]').click()`);
    await sleep(800);
    ok(await evalJS(`document.getElementById('coverNote').textContent === ${JSON.stringify(mine)}`),
      '换版式不会自动重画掉我的图');
    await evalJS(`document.getElementById('btnArtGen').click()`);
    await sleep(700);
    ok(await evalJS(`document.getElementById('btnArtGen').textContent.trim() === '替换成生成的封面'`),
      '第一次点：按钮改成「替换成生成的封面」');
    ok(await evalJS(`document.getElementById('artNote').textContent.includes('自己上传的封面')`), '先提醒，不静默覆盖');
    ok(await evalJS(`document.getElementById('coverNote').textContent === ${JSON.stringify(mine)}`), '封面还是我那张');
    await evalJS(`document.getElementById('btnArtGen').click()`);
    await sleep(2200);
    ok(await evalJS(`document.getElementById('coverNote').textContent.includes('900×1200')`), '再点一次才真的替换成生成的');
    ok(await evalJS(`document.getElementById('btnArtGen').textContent.trim() === '生成封面'`), '按钮文案复位');

    console.log('\n【9】加了卡片，页面仍不整体下滑');
    ok(await evalJS(`document.documentElement.scrollHeight <= window.innerHeight + 2`), '页面不整体下滑');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 逐行并排复核
async function groupSplit() {
  const h = await createHarness(9360, OUT);
  const { evalJS, shot } = h;
  const waitFor = async (expr, ms = 25000) => {
    const t0 = Date.now();
    while (Date.now() - t0 < ms) {
      if (await evalJS(expr)) return true;
      await sleep(250);
    }
    return false;
  };
  const adsStat = () => evalJS(`(()=>{const m=document.getElementById('stats').innerText.match(/清除广告\\s*([\\d,]+)/);return m?Number(m[1].replace(/,/g,'')):0;})()`);
  const rangeText = () => evalJS(`document.getElementById('splitRange').textContent`);
  const firstHit = () => evalJS(`(()=>{const b=document.querySelector('#splitSrc .sline.hit');return b?{line:Number(b.dataset.line),cls:b.className}:null;})()`);
  const navText = () => evalJS(`[...document.querySelectorAll('#splitNav .si')].map(x=>x.innerText.replace(/\\n/g,' '))`);
  try {
    console.log('\n【1】进第 3 步：只有对照视图（删掉列表）');
    await loadBook(evalJS, BOOK, '重塑千禧年代.txt', 400);
    await waitFor(`!document.getElementById('btnNext').disabled`, 15000);
    await evalJS(`document.getElementById('btnNext').click()`);
    const ok3 = await waitFor(`document.querySelector('.stp.on')?.dataset.step === '3'`, 30000);
    ok(ok3, '进到第 3 步');
    ok(await evalJS(`!document.getElementById('issueViewSeg')`), '「列表 / 对照」开关已删掉');
    ok(await evalJS(`!document.getElementById('issueSplit').classList.contains('hide')`), '三栏默认就是展开的');
    ok(await evalJS(`!document.getElementById('issueTabs') && !document.getElementById('issuePanel')`), '旧列表的标签条与面板已删除');

    console.log('\n【2】三栏都出来：左分类 / 中原文 / 右处理后');
    const nav = await navText();
    ok(nav.length >= 4, `左栏 ${nav.length} 类：${nav.slice(0, 5).join(' / ')}`);
    ok(nav.some((x) => x.includes('段落合并')), '左栏有「段落合并」这一类');
    ok(await evalJS(`!document.querySelector('.itabs') && !document.querySelector('.ipanel')`), '列表标签已删除（不重复渲染）');
    ok(await evalJS(`document.querySelectorAll('#splitSrc .sline').length > 0`), `中栏原文 ${await evalJS(`document.querySelectorAll('#splitSrc .sline').length`)} 行`);
    ok(await evalJS(`document.querySelectorAll('#splitOut .ochap').length > 0`), `右栏处理后 ${await evalJS(`document.querySelectorAll('#splitOut .ochap').length`)} 章`);
    ok(await evalJS(`!!document.querySelector('#splitOut .ochap .oht')?.textContent.trim()`), '右栏有章标题');
    ok(await evalJS(`!!document.querySelector('#splitOut .ochap p')`), '右栏按段排（有 <p>）');
    await shot('43-并排复核-三栏.png');

    console.log('\n【3】中栏：行号 + 清掉的划红；点非问题行没反应');
    const h0 = await firstHit();
    ok(h0 && Number.isFinite(h0.line), `第一处问题在第 ${h0 && h0.line} 行`);
    ok(h0 && h0.cls.includes('clean'), '默认清掉的行带 clean');
    const deco = await evalJS(`(()=>{const b=document.querySelector('#splitSrc .sline.hit.clean');if(!b)return null;const cs=getComputedStyle(b.querySelector('.tx'));return {line:cs.textDecorationLine, bg:getComputedStyle(b).backgroundColor};})()`);
    ok(deco && deco.line.includes('line-through'), '有删除线');
    ok(deco && deco.bg !== 'rgba(0, 0, 0, 0)', `有底色（${deco && deco.bg}）`);
    const ads0 = await adsStat();
    await evalJS(`(()=>{const b=[...document.querySelectorAll('#splitSrc .sline')].find(x=>!x.classList.contains('hit')); if(b) b.click();})()`);
    await sleep(700);
    ok((await adsStat()) === ads0, '点普通行不改任何东西');

    console.log('\n【4】点中间的问题行 = 点列表里的按钮');
    await evalJS(`document.querySelector('#splitSrc .sline.hit').click()`);
    const became = await waitFor(`document.querySelector('#splitSrc .sline.hit')?.className.includes('keep')`, 20000);
    ok(became, '点一下变「留着」（红底与删除线消失）');
    ok((await adsStat()) === ads0 - 1, `体检「清除广告」少 1：${ads0} → ${await adsStat()}`);
    const keepLine = (await firstHit()).line;

    console.log('\n【5】切走再切回来：改动还在（同一份 rowState）');
    await evalJS(`[...document.querySelectorAll('#splitNav .si')].find(x=>x.innerText.includes('分隔线')).click()`);
    await sleep(700);
    await evalJS(`[...document.querySelectorAll('#splitNav .si')].find(x=>x.innerText.includes('广告')).click()`);
    await sleep(700);
    await evalJS(`document.getElementById('splitGo').value='${keepLine}'; document.getElementById('splitGoBtn').click()`);
    await sleep(700);
    const back = await evalJS(`(()=>{const r=document.querySelector('#splitSrc .sline.hit[data-line="${keepLine}"]');return r?{cls:r.className}:null;})()`);
    ok(back && back.cls.includes('keep'), `切走再切回来，第 ${keepLine} 行仍是「留着」`);

    console.log('\n【6】再点一下恢复');
    await evalJS(`document.querySelector('#splitSrc .sline.hit[data-line="${keepLine}"]').click()`);
    await waitFor(`document.querySelector('#splitSrc .sline.hit[data-line="${keepLine}"]')?.className.includes('clean')`, 20000);
    ok((await adsStat()) === ads0, `再点一下恢复：${await adsStat()}`);

    console.log('\n【7】换分类 / 逐条复核 / 跳行 / 翻页');
    await evalJS(`[...document.querySelectorAll('#splitNav .si')].find(x=>x.innerText.includes('分隔线')).click()`);
    await sleep(800);
    ok(await evalJS(`document.querySelector('#splitNav .si.on')?.innerText.includes('分隔线')`), '左栏「分隔线」高亮');
    const sepHit = await firstHit();
    const r1 = await rangeText();
    ok(sepHit && r1.includes(sepHit.line.toLocaleString()), `这一屏确实有分隔线（第 ${sepHit && sepHit.line} 行）；${r1}`);
    const before = r1;
    ok(await evalJS(`document.getElementById('splitNextHit').textContent.includes('下一条问题') && document.getElementById('splitNextSeg').textContent.includes('下翻 200 行')`), '逐条复核与浏览原文使用不同的按钮文案');
    const adjacent = await evalJS(`document.querySelectorAll('#splitSrc .hit')[1]?.dataset.line`);
    await evalJS(`document.getElementById('splitNextHit').click()`);
    await sleep(700);
    ok((await rangeText()) !== before, '「下一条问题」改变定位');
    if (adjacent) ok(await evalJS(`document.querySelector('#splitSrc .hit.current')?.dataset.line === '${adjacent}'`), '同屏相邻问题不跳过');
    await evalJS(`document.getElementById('splitGo').value='5000'; document.getElementById('splitGoBtn').click()`);
    await sleep(700);
    const r2 = await rangeText();
    ok(r2.includes('5,000'), `跳行生效：${r2}`);
    ok((await evalJS(`document.querySelector('#splitSrc .sline .ln')?.textContent`)) === '5000', '中栏从第 5000 行开始');
    await evalJS(`document.getElementById('splitNextSeg').click()`);
    await sleep(700);
    ok((await rangeText()).includes('5,200'), `「下翻 200 行」翻到 5,200 行：${await rangeText()}`);

    console.log('\n【8】整项批量在并排里也能用');
    const adIdx2 = await evalJS(`[...document.querySelectorAll('#splitNav .si')].findIndex(x=>x.innerText.includes('广告'))`);
    await evalJS(`document.querySelectorAll('#splitNav .si')[${adIdx2}].click()`);
    await sleep(700);
    await evalJS(`(()=>{const r=document.querySelector('#splitBar input[name="opt-removeAds"][value="0"]'); r.checked=true; r.dispatchEvent(new Event('change',{bubbles:true}));})()`);
    await waitFor(`document.querySelectorAll('#splitSrc .sline.hit.clean').length === 0`, 20000);
    ok((await adsStat()) === 0, '选「保留」后体检「清除广告」= 0');
    await evalJS(`(()=>{const r=document.querySelector('#splitBar input[name="opt-removeAds"][value="1"]'); r.checked=true; r.dispatchEvent(new Event('change',{bubbles:true}));})()`);
    await waitFor(`document.querySelectorAll('#splitSrc .sline.hit.clean').length > 0`, 20000);
    ok((await adsStat()) === ads0, `选回「清理掉」后恢复 = ${await adsStat()}`);

    console.log('\n【9】深色下三栏照常能看');
    const lightBg = await evalJS(`getComputedStyle(document.querySelector('#splitSrc .sline.hit.clean')).backgroundColor`);
    await evalJS(`document.getElementById('btnTheme').click()`);
    await sleep(1600);
    const darkBg = await evalJS(`getComputedStyle(document.querySelector('#splitSrc .sline.hit.clean')).backgroundColor`);
    ok(darkBg !== lightBg, `清掉行的底色跟着主题变（${lightBg} → ${darkBg}）`);
    ok(await evalJS(`document.querySelectorAll('#splitOut .ochap').length > 0`), '深色下右栏仍有内容');
    await shot('44-并排复核-深色.png');
    await evalJS(`document.getElementById('btnTheme').click()`);
    await sleep(1600);

    console.log('\n【10】页面不整体下滑；换一本书窗口回到新书');
    ok(await evalJS(`document.documentElement.scrollHeight <= window.innerHeight + 2`), '页面不整体下滑');
    await loadBook(evalJS, BOOK2, '我的仙妻是反派.txt', 200);
    await waitFor(`document.querySelector('.stp.on')?.dataset.step === '2'`, 20000);
    await evalJS(`document.getElementById('btnNext').click()`);
    await waitFor(`document.querySelector('.stp.on')?.dataset.step === '3'`, 15000);
    await sleep(800);
    const r3 = await rangeText();
    ok(r3.includes('本屏') && !r3.includes('292,164'), `换书后行号范围是新书的：${r3}`);
    ok(await evalJS(`!document.getElementById('issueSplit').classList.contains('hide')`), '换书后仍是三栏对照');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 设置抽屉
async function groupSettings() {
  const h = await createHarness(9361, OUT);
  const { evalJS, shot } = h;
  const waitFor = async (expr, ms = 20000) => {
    const t0 = Date.now();
    while (Date.now() - t0 < ms) {
      if (await evalJS(expr)) return true;
      await sleep(250);
    }
    return false;
  };
  const setRadio = (name, value) => evalJS(`(()=>{const r=document.querySelector('input[name=${name}][value="${value}"]'); if(!r) return false; r.checked=true; r.dispatchEvent(new Event('change',{bubbles:true})); return true;})()`);
  const setCheck = (id, on) => evalJS(`(()=>{const c=document.getElementById('${id}'); c.checked=${on}; c.dispatchEvent(new Event('change',{bubbles:true}));})()`);
  try {
    console.log('\n【1】顶栏打开设置，分类切换和快速连续点击');
    await sleep(600);
    ok(await evalJS(`!!document.getElementById('btnSettings')`), '顶栏有设置按钮');
    await evalJS(`document.getElementById('btnSettings').click()`);
    await waitFor(`document.getElementById('setDrawer').classList.contains('open')`);
    ok(await evalJS(`document.getElementById('setDrawer').classList.contains('open')`), '抽屉打开');
    ok(await evalJS(`document.getElementById('setMask').classList.contains('on')`), '遮罩出现');
    const secs = await evalJS(`[...document.querySelectorAll('#setDrawer .dsec h4')].map(x=>x.textContent)`);
    ok(secs.length === 6 && secs.join('|') === '输出|外观|新书的默认值|清理默认|广告词表|数据', `六组：${secs.join(' / ')}`);
    ok(await evalJS(`(() => {
      const button = document.getElementById('btnSettings');
      const drawer = document.getElementById('setDrawer');
      const rect = button.getBoundingClientRect();
      if (!button.contains(document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2))) return false;
      button.click();
      if (!drawer.inert) return false;
      button.click();
      return !drawer.inert && button.getAttribute('aria-expanded') === 'true';
    })()`), '设置打开时顶栏按钮仍可点击，连点可关可开');
    ok(await evalJS(`[...document.querySelectorAll('[data-settings]')].every(button => {
      button.click();
      return [...document.querySelectorAll('.dsec')].every(section => section.hidden === (section.dataset.group !== button.dataset.settings));
    })`), '各分类只显示对应的选项');
    await evalJS(`document.querySelector('[data-settings=general]').click()`);
    ok(await evalJS(`getComputedStyle(document.querySelector('#setDrawer .dbody')).overflowY === 'auto'`), '内容超出时抽屉内部滚动');
    ok(await evalJS(`(async () => {
      const saved = tauriCore;
      const current = document.getElementById('outDir').value;
      const setting = document.getElementById('setOutDir').value;
      const requests = [];
      try {
        tauriCore = { invoke: async (name, args) => { requests.push([name, args.initial]); return null; } };
        await chooseOutputFolder('setOutDir');
        await chooseOutputFolder('outDir');
        return requests.length === 2 && requests.every(([name]) => name === 'pick_output_dir') &&
          document.getElementById('setOutDir').value === setting && document.getElementById('outDir').value === current &&
          !document.getElementById('btnPickOut').disabled && !document.getElementById('setOutPick').disabled;
      } finally { tauriCore = saved; }
    })()`), '两处取消选择文件夹均保留原路径并恢复按钮');
    await shot('45-设置-浅色.png');

    console.log('\n【2】输出：默认格式 / 目录立刻生效');
    const fmt0 = await evalJS(`document.querySelector('input[name=setFmt]:checked').value`);
    ok(fmt0 === (await evalJS(`S.fmt`)), `设置里的格式 = 当前默认（${fmt0}）`);
    await setRadio('setFmt', 'azw3');
    await sleep(500);
    ok((await evalJS(`S.fmt`)) === 'azw3', 'S.fmt 跟着变 azw3');
    ok((await evalJS(`document.querySelector('input[name=fmt]:checked').value`)) === 'azw3', '第 5 步格式同步');
    const envFmt = await evalJS(`fetch('/api/env',{headers:{'X-JSH-Token':window.__JSH_TOKEN__}}).then(r=>r.json()).then(x=>x.fmt)`);
    ok(envFmt === 'azw3', `config.json 已保存（env.fmt=${envFmt}）`);
    const tmpOut = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-e2e-set-'));
    await evalJS(`(()=>{const i=document.getElementById('setOutDir'); i.value=${JSON.stringify(tmpOut)}; i.dispatchEvent(new Event('change',{bubbles:true}));})()`);
    await sleep(600);
    ok((await evalJS(`document.getElementById('outDir').value`)) === tmpOut, '第 5 步输出目录同步');
    const envOut = await evalJS(`fetch('/api/env',{headers:{'X-JSH-Token':window.__JSH_TOKEN__}}).then(r=>r.json()).then(x=>x.outDir)`);
    ok(envOut === tmpOut, '输出目录写进 config.json');
    await evalJS(`document.getElementById('setOutReset').click()`);
    await sleep(600);
    ok((await evalJS(`document.getElementById('outDir').value`)) !== tmpOut, '「恢复默认」能退回内置目录');
    fs.rmSync(tmpOut, { recursive: true, force: true });

    console.log('\n【3】主题三态：深色 / 跟随系统 / 浅色');
    await setRadio('setTheme', 'dark');
    await sleep(700);
    ok((await evalJS(`document.documentElement.dataset.theme`)) === 'dark', '深色生效');
    ok((await evalJS(`JSON.parse(localStorage.getItem('jsh.settings')).theme`)) === 'dark', '选择写进设置');
    await setRadio('setTheme', 'system');
    await sleep(500);
    ok((await evalJS(`JSON.parse(localStorage.getItem('jsh.settings')).theme`)) === 'system', '跟随系统被记住');
    ok(await evalJS(`document.getElementById('btnTheme').title.includes('跟随系统')`), '顶栏按钮提示改成「跟随系统」');
    await setRadio('setTheme', 'light');
    await sleep(600);
    ok(!(await evalJS(`document.documentElement.dataset.theme`)), '切回浅色（移除 data-theme）');

    console.log('\n【4】新书默认：清理关广告 + 目录页开 + 默认字体');
    await setCheck('setCleanAds', false);
    await setCheck('setTocPage', true);
    await evalJS(`(()=>{const s=document.getElementById('setFont'); s.value='kai'; s.dispatchEvent(new Event('change',{bubbles:true}));})()`);
    await waitFor(`document.getElementById('fontName').textContent.includes('霞鹜文楷')`, 15000);
    ok(await evalJS(`document.querySelector('#fontChips .fchip.on')?.dataset.font === 'kai'`), '默认字体加载成霞鹜文楷');
    await evalJS(`document.getElementById('setClose').click()`);
    await sleep(300);
    ok(!(await evalJS(`document.getElementById('setDrawer').classList.contains('open')`)), '抽屉关闭');

    await loadBook(evalJS, BOOK2, '设置测试书.txt', 200);
    await sleep(900);
    ok((await evalJS(`S.opts.removeAds`)) === false, '新书按默认：广告不自动清');
    ok((await evalJS(`document.getElementById('optTocPage').checked`)) === true, '新书按默认：正文目录页勾上');
    ok((await evalJS(`document.querySelector('#fontChips .fchip.on')?.dataset.font`)) === 'kai', '新书自动用默认字体');

    console.log('\n【4b】广告词表：自定义广告词 / 白名单 / 命中规则 / 「以后都保留」');
    const envJson = () => evalJS(`fetch('/api/env',{headers:{'X-JSH-Token':window.__JSH_TOKEN__}}).then(r=>r.json())`);
    const shortWordStatus = await evalJS(`fetch('/api/conf',{method:'POST',headers:{'Content-Type':'application/json','X-JSH-Token':window.__JSH_TOKEN__},body:JSON.stringify({adExtra:['书']})}).then(r=>r.status)`);
    ok(shortWordStatus === 400, '服务端拒绝少于 2 字的自定义广告词');
    const adsBefore = await evalJS(`(S.snap && S.snap.ads || []).length`);
    // 找一行「现在是正文、加成广告词后整行会被认成广告」的短句（整行形态，不靠模糊判定）
    const cand = await evalJS(`(()=>{
      const saved = E.getAdConfig();
      let pick = null;
      for (let i = 0; i < S.lines.length && !pick; i++) {
        const s = (S.lines[i] || '').trim();
        if (s.length < 2 || s.length > 12 || !/^[\\u4e00-\\u9fff]+[。]?$/.test(s)) continue;
        if (E.isSep(s) || E.headCandidate(s, S.loose) || E.isAdLine(s)) continue;
        E.setAdConfig({ extra: [s], allow: [] });
        if (E.isAdLine(s)) pick = { line: i + 1, raw: s };
      }
      E.setAdConfig(saved);
      return pick;
    })()`);
    if (!cand) {
      console.log('4b 自定义广告词探测：当前语料没有符合条件的短句，跳过相关交互断言');
    }
    if (cand) {
    ok(!!cand, `找到一行能当测试句的短正文：${cand.raw}`);
    await evalJS(`document.getElementById('btnSettings').click()`);
    await sleep(400);
    await evalJS(`(()=>{document.getElementById('setAdExtra').value=${JSON.stringify(cand ? cand.raw : '')};})()`);
    await evalJS(`document.getElementById('setAdSave').click()`);
    await waitFor(`(S.snap && S.snap.ads || []).some(r=>r.line===${cand ? cand.line : -1})`, 20000);
    ok(await evalJS(`(S.snap.ads||[]).some(r=>r.line===${cand ? cand.line : -1})`), '自定义广告词：这一行现在被列成广告');
    ok((await evalJS(`S.adExtra`)).length === 1, '自定义广告词进了 S.adExtra');
    ok((await envJson()).adExtra.join('|') === cand.raw, '自定义广告词写进 config.json（命令行读同一份）');
    // 第 3 步：广告行旁边显示命中规则 + 「以后都保留」
    await evalJS(`document.getElementById('setClose').click()`);
    await evalJS(`gotoStep(3)`);
    await waitFor(`document.querySelectorAll('#splitSrc .sline').length > 0`, 20000);
    const ruleTxt = await evalJS(`document.querySelector('#splitSrc .sline .srule')?.textContent || ''`);
    ok(ruleTxt.length > 0, `广告行显示命中规则：${ruleTxt}`);
    const tgt = await evalJS(`(()=>{const b=document.querySelector('#splitSrc .sline .skeep'); if(!b) return null;
      const row=b.closest('.sline'); const line=Number(row.dataset.line);
      return { line, raw:(S.lines[line-1]||'').trim() };})()`);
    ok(!!tgt, '广告行旁边有「以后都保留」按钮');
    if (tgt) {
      await evalJS(`document.querySelector('#splitSrc .sline[data-line="${tgt.line}"] .skeep').click()`);
      await waitFor(`!(S.snap.ads||[]).some(r=>r.line===${tgt.line})`, 20000);
      ok(!(await evalJS(`(S.snap.ads||[]).some(r=>r.line===${tgt.line})`)), '点了「以后都保留」：这一行不再算广告');
      ok((await evalJS(`S.adAllow`)).includes(tgt.raw), '整行原文进了白名单');
      ok((await envJson()).adAllow.includes(tgt.raw), '白名单写进 config.json');
    }
    // 清空词表，回到原样
    await evalJS(`document.getElementById('btnSettings').click()`);
    await sleep(400);
    await evalJS(`(()=>{document.getElementById('setAdExtra').value=''; document.getElementById('setAdAllow').value='';})()`);
    await evalJS(`document.getElementById('setAdSave').click()`);
    await waitFor(`S.adExtra.length === 0 && S.adAllow.length === 0`, 20000);
    ok((await evalJS(`S.adExtra.length + S.adAllow.length`)) === 0, '清空词表后两栏都空');
    ok((await evalJS(`(S.snap && S.snap.ads || []).length`)) === adsBefore, `广告行数回到原样（${adsBefore}）`);
    await evalJS(`document.getElementById('setClose').click()`);
    await evalJS(`gotoStep(2)`);
    await sleep(300);

    }
    console.log('\n【5】方案记忆：统计 + 一键清空');
    await evalJS(`(()=>{const i=document.querySelector('#volBody input[data-volname]'); if(i){i.value='设置测试卷'; i.dispatchEvent(new Event('input',{bubbles:true}));}})()`);
    await sleep(1400);
    await evalJS(`document.getElementById('btnSettings').click()`);
    await sleep(500);
    ok((await evalJS(`document.getElementById('setProjInfo').textContent`)).includes('1 本'), `方案记忆统计：${await evalJS(`document.getElementById('setProjInfo').textContent`)}`);
    await evalJS(`window.confirm = () => true`);
    await evalJS(`document.getElementById('setProjClear').click()`);
    await sleep(500);
    ok((await evalJS(`document.getElementById('setProjInfo').textContent`)).startsWith('0 本'), '清空后 0 本');
    ok((await evalJS(`Object.keys(localStorage).filter(k=>k.startsWith('jingshuge.proj')).length`)) === 0, 'localStorage 里的方案键清干净');
    ok((await evalJS(`document.querySelector('#volBody input[data-volname]')?.value`)) === '设置测试卷', '清方案不动当前界面');

    console.log('\n【6】关于页：致谢在首屏 + 设置入口');
    await evalJS(`document.getElementById('setClose').click()`);
    await sleep(300);
    await evalJS(`document.querySelector('nav button[data-view="about"]').click()`);
    await sleep(600);
    ok((await evalJS(`document.querySelector('.view.on')?.id`)) === 'v-about', '进到关于页');
    ok(await evalJS(`(()=>{const r=document.getElementById('credits').getBoundingClientRect(); return r.top < window.innerHeight;})()`), '致谢首屏可见');
    ok(await evalJS(`!!document.getElementById('btnAboutSet')`), '关于页有「打开设置」');
    await evalJS(`document.getElementById('btnAboutSet').click()`);
    await sleep(400);
    ok(await evalJS(`document.getElementById('setDrawer').classList.contains('open')`), '从关于页能打开设置');
    await evalJS(`document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'}))`);
    await sleep(400);
    ok(!(await evalJS(`document.getElementById('setDrawer').classList.contains('open')`)), 'Esc 能关掉');

    console.log('\n【7】刷新后设置还在');
    await evalJS(`location.reload()`);
    await sleep(1600);
    const st = await evalJS(`({set:JSON.parse(localStorage.getItem('jsh.settings')), fmt:S.fmt, theme:document.documentElement.dataset.theme||'(light)'})`);
    ok(st.set.theme === 'light' && st.theme === '(light)', '主题设置保留');
    ok(st.set.clean.removeAds === false, '清理默认保留');
    ok(st.fmt === 'azw3', '默认格式保留（config.json）');

    console.log('\n【8】收尾：把默认值改回去，别影响后面的组');
    await evalJS(`document.getElementById('btnSettings').click()`);
    await sleep(400);
    await setRadio('setFmt', 'epub');
    await setCheck('setCleanAds', true);
    await setCheck('setTocPage', false);
    await evalJS(`(()=>{const s=document.getElementById('setFont'); s.value='none'; s.dispatchEvent(new Event('change',{bubbles:true}));})()`);
    await setRadio('setTheme', 'light');
    await evalJS(`document.getElementById('setOutReset').click()`);
    await sleep(800);
    const fin = await evalJS(`({fmt:S.fmt, set:JSON.parse(localStorage.getItem('jsh.settings'))})`);
    ok(fin.fmt === 'epub' && fin.set.clean.removeAds === true, '默认值已复位');
    await evalJS(`document.getElementById('setClose').click()`);
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 第 4 步布局
// 设计要求：书名与作者 + 更多元数据合成一张卡放最上面；「封面」「生成封面」两张卡并排。
// 这几条是防回退用的：以后谁再拆成两张卡、或改回上下摞，这里立刻红。
async function groupStep4Layout() {
  const h = await createHarness(9374, OUT);
  const { evalJS, shot } = h;
  try {
    console.log('\n【1】载入 → 第 4 步');
    await loadBook(evalJS, BOOK2, '布局检查.txt', 120);
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(400);
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(500);
    ok(await evalJS(`document.querySelector('.stp.on').dataset.step === '4'`), '进到第 4 步');

    console.log('\n【2】书目信息：八项在同一张卡里，排在最上面');
    const meta = await evalJS(`(()=>{
      const first = document.querySelector('[data-step="4"] .card');
      const ids = ['title','author','translator','publisher','isbn','language','subjects','description'];
      const inside = ids.filter((id) => first.contains(document.getElementById(id)));
      const titles = [...document.querySelectorAll('[data-step="4"] .card > h3')].map((x) => x.textContent.trim());
      const grid = getComputedStyle(document.querySelector('.meta-grid')).gridTemplateColumns.split(' ').length;
      return { inside: inside.length, h3: titles, firstH3: first.querySelector('h3').textContent.trim(), cols: grid };
    })()`);
    ok(meta.inside === 8, `八项都在第一张卡里（${meta.inside}/8）`);
    ok(meta.firstH3.startsWith('书目信息'), `第一张卡标题 = ${meta.firstH3}`);
    ok(!meta.h3.some((t) => t.includes('更多元数据')), '「更多元数据」不再单独成卡');
    ok(meta.cols === 4, `四列排（${meta.cols} 列）`);

    console.log('\n【3】封面两张卡并排，预览同尺寸');
    const geo = await evalJS(`(()=>{
      const rr=(el)=>{const b=el.getBoundingClientRect();return {x:Math.round(b.x),y:Math.round(b.y),w:Math.round(b.width),h:Math.round(b.height)}};
      const cards=[...document.querySelectorAll('.cover-row > .card')];
      return { n: cards.length, a: cards[0] && rr(cards[0]), b: cards[1] && rr(cards[1]),
        prev: rr(document.getElementById('coverPrev')), art: rr(document.getElementById('artPrev')) };
    })()`);
    ok(geo.n === 2, `并排两张卡（${geo.n}）`);
    ok(geo.a.y === geo.b.y, '两张卡顶边齐平');
    ok(geo.b.x > geo.a.x + geo.a.w - 2, '左右并排（右卡在左卡右边）');
    ok(Math.abs(geo.a.h - geo.b.h) <= 1, '两张卡等高');
    ok(geo.prev.w === geo.art.w && geo.prev.h === geo.art.h, `两张预览同尺寸（${geo.prev.w}×${geo.prev.h}）`);
    await shot('80-第4步-书目合并-封面并排.png');

    console.log('\n【4】没封面时给一句「没有也能导出」，有封面后收起');
    // 生成封面改成整行主按钮（以前是个小按钮，藏在芯片下面）
    ok(await evalJS(`(()=>{const b=document.getElementById('btnArtGen');
      const row=b.parentElement; return b.classList.contains('primary')
        && b.getBoundingClientRect().width > row.getBoundingClientRect().width * 0.9;})()`),
      '「生成封面」是整行主按钮（够显眼）');
    ok(!(await evalJS(`document.getElementById('coverEmpty').classList.contains('hide')`)), '空封面时脚注可见');
    await evalJS(`document.getElementById('btnArtGen').click()`);
    for (let i = 0; i < 80; i++) {
      if (!(await evalJS(`document.getElementById('coverDiag').classList.contains('hide')`))) break;
      await sleep(200);
    }
    ok(await evalJS(`document.getElementById('coverEmpty').classList.contains('hide')`), '有封面后脚注收起');
    ok(await evalJS(`document.getElementById('coverDiag').getBoundingClientRect().width > 400`), '诊断表横跨整张卡，不再挤在半栏里');
    await evalJS(`document.getElementById('artCard').scrollIntoView({block:'end'})`);
    await sleep(400);
    await shot('81-第4步-并排-有封面.png');

    console.log('\n【5】表单值仍然能读能写（合并不许弄丢字段）');
    await evalJS(`(()=>{
      const set=(id,v)=>{const el=document.getElementById(id);el.value=v;el.dispatchEvent(new Event('input'));};
      set('title','布局检查'); set('author','某人'); set('translator','译者甲');
      set('publisher','某社'); set('isbn','978-7-000-00000-0'); set('subjects','玄幻, 测试');
      set('description','一句简介。');
    })()`);
    await sleep(300);
    const vals = await evalJS(`({t:S.cover?1:0, title:document.getElementById('title').value, isbn:document.getElementById('isbn').value, desc:document.getElementById('description').value})`);
    ok(vals.title === '布局检查' && vals.isbn.startsWith('978') && vals.desc === '一句简介。', '八项都能正常输入');
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 检查更新
// 只测「查版本 → 摆结果 → 去下载」这一层：真联网不测，fetch 在页面里换成假响应。
async function groupUpdate() {
  const h = await createHarness(9365, OUT);
  const { evalJS, shot } = h;
  const waitFor = async (expr, ms = 8000) => {
    const t0 = Date.now();
    while (Date.now() - t0 < ms) {
      if (await evalJS(expr)) return true;
      await sleep(200);
    }
    return false;
  };
  try {
    console.log('\n【1】关于页有一行更新入口，默认不显「去下载」');
    await evalJS(`document.querySelector('nav button[data-view="about"]').click()`);
    await sleep(400);
    ok(await evalJS(`!!document.getElementById('updCheck')`), '有「检查更新」按钮');
    ok(await evalJS(`document.getElementById('updNote').textContent === '看看有没有新版本。'`), '默认一句说明');
    ok(await evalJS(`document.getElementById('updGo').classList.contains('hide')`), '「去下载」默认收起');
    ok(await evalJS(`document.getElementById('credits').getBoundingClientRect().top < window.innerHeight`), '致谢仍在首屏（没被这一行挤下去）');

    // 仓库地址：点它要走 /api/openurl（后端白名单 + 系统浏览器），不能是 <a href> / window.open
    ok(await evalJS(`(()=>{const b=document.getElementById('btnRepo'); return !!b && b.tagName==='BUTTON' && !b.getAttribute('href') && b.textContent.trim()==='github.com/moxingyuan88/jingshuge';})()`), '关于页有仓库入口（按钮，不是链接）');
    await evalJS(`(()=>{ window.__openurl=[]; window.__of=window.fetch; window.fetch=async(u,o)=>{ const r=await window.__of(u,o); if(String(u).indexOf('/api/openurl')>=0) window.__openurl.push({url:JSON.parse(o.body).url, status:r.status}); return r; }; return true; })()`);
    await evalJS(`document.getElementById('btnRepo').click()`);
    await waitFor(`window.__openurl.length === 1`);
    const ou = await evalJS(`window.__openurl[0] || null`);
    ok(!!ou && ou.status === 200 && ou.url === 'https://github.com/moxingyuan88/jingshuge', '点仓库入口 → 请求走到 /api/openurl，服务端放行');
    ok(await evalJS(`document.getElementById('repoNote').textContent === '已在浏览器里打开仓库页。'`), '点完给一句回执');
    await evalJS(`window.fetch = window.__of`);

    console.log('\n【2】地址已配置（真仓库）：点一下会去查，失败也安静');
    // VERSION_URL 填上了 raw + jsdelivr 两个地址，所以「没地址」这条线改成显式给空串来测
    ok(await evalJS(`(async () => (await Update.check({ url: '' })).state === 'unconfigured')()`), '地址给空串 → 判「没配地址」');
    ok(await evalJS(`Array.isArray(Update.VERSION_URLS) && Update.VERSION_URLS.length === 2`), '配了两个地址（raw + jsdelivr）');
    await evalJS(`window.__of = window.fetch; window.fetch = () => { throw new Error('断网'); }`);
    await evalJS(`document.getElementById('updCheck').click()`);
    await waitFor(`document.getElementById('updNote').textContent === '检查失败，稍后再试。'`);
    ok(await evalJS(`document.getElementById('updNote').textContent === '检查失败，稍后再试。'`), '断网时只说「检查失败，稍后再试。」');
    ok(await evalJS(`document.getElementById('updGo').classList.contains('hide')`), '没有下载按钮');

    console.log('\n【3】远端更高：新版号 + 说明 + 去下载');
    await evalJS(`window.fetch = () => Promise.resolve(new Response(JSON.stringify({
      version: '9.9.9', url: 'https://github.com/moxingyuan88/jingshuge/releases', notes: '示例更新说明', date: '2026-12-11'
    }), { status: 200 }))`);
    const state = await evalJS(`(async () => { const r = await Update.check({ url: 'https://example.com/v.json' }); Update.render(r); return r.state; })()`);
    ok(state === 'newer', '判断为有新版本');
    ok(await evalJS(`document.getElementById('updNote').textContent === '有新版本 v9.9.9。'`), '显示新版号');
    ok(await evalJS(`document.getElementById('updNotes').textContent === '示例更新说明' && !document.getElementById('updNotes').classList.contains('hide')`), '显示更新说明');
    ok(await evalJS(`!document.getElementById('updGo').classList.contains('hide') && document.getElementById('updGo').textContent === '去下载 v9.9.9'`), '出现「去下载 v9.9.9」');
    await shot('90-检查更新-有新版本.png');

    console.log('\n【4】去下载：交给后端打开浏览器');
    await evalJS(`document.getElementById('updGo').click()`);
    await waitFor(`document.getElementById('updNote').textContent === '已在浏览器里打开下载页。'`);
    ok(await evalJS(`document.getElementById('updNote').textContent === '已在浏览器里打开下载页。'`), '点完给一句回执');

    console.log('\n【5】同版本 / 坏响应：都不提示更新');
    await evalJS(`window.fetch = () => Promise.resolve(new Response(JSON.stringify({ version: Update.currentVersion() }), { status: 200 }))`);
    await evalJS(`(async () => { Update.render(await Update.check({ url: 'https://example.com/v.json' })); })()`);
    await sleep(300);
    ok(await evalJS(`document.getElementById('updNote').textContent.startsWith('已是最新版')`), '同版本 → 「已是最新版」');
    ok(await evalJS(`document.getElementById('updGo').classList.contains('hide')`), '没有下载按钮');

    await evalJS(`window.fetch = () => Promise.resolve(new Response('<html>404</html>', { status: 200 }))`);
    const bad = await evalJS(`(async () => { const r = await Update.check({ url: 'https://example.com/v.json' }); Update.render(r); return r.reason; })()`);
    ok(bad === 'parse', '返回 HTML 判为 parse 失败');
    ok(await evalJS(`document.getElementById('updNote').textContent === '检查失败，稍后再试。'`), '界面只给一句「检查失败，稍后再试。」');

    console.log('\n【6】启动时检查更新');
    await evalJS(`(() => { localStorage.removeItem('jsh.upd.pref'); localStorage.removeItem('jsh.upd.last'); localStorage.removeItem('jsh.upd.seen'); return true; })()`);
    ok(await evalJS(`Update.pref() === ''`), '没存过偏好 = 还没问过');
    // 起地址已经填了：boot() 会挂（首次问 / 一周一次）；只有显式给空串才完全不启动
    ok(await evalJS(`Update.boot() === true`), '地址配好后 boot() 会挂上（首问或周检查）');
    ok(await evalJS(`Update.boot({ url: '' }) === false`), '地址给空串 → 仍然什么都不做');
    ok(await evalJS(`Update.showAsk() === true && !document.getElementById('updAsk').classList.contains('hide')`), '首次启动问一次（右上角小卡）');
    await sleep(200);
    await shot('91-检查更新-首次询问.png');
    ok(await evalJS(`document.getElementById('updAskYes').textContent === '开启' && document.getElementById('updAskNo').textContent === '先不用'`), '两个按钮：开启 / 先不用');
    await evalJS(`document.getElementById('updAskNo').click()`);
    ok(await evalJS(`Update.pref() === '0'`), '点「先不用」→ 偏好记为关');
    ok(await evalJS(`Update.showAsk() === false`), '问过就不会再问第二次');

    console.log('\n【7】设置里的开关');
    await evalJS(`document.getElementById('btnSettings').click()`);
    await sleep(350);
    ok(await evalJS(`document.getElementById('setAutoUpd').checked === false`), '开关跟着偏好（当前关）');
    // 勾上会真去查一次：先把 fetch 打死成「就是当前版本」，结果才稳定
    await evalJS(`window.fetch = () => Promise.resolve(new Response(JSON.stringify({ version: '1.0.0' }), { status: 200 }))`);
    await evalJS(`(() => { const c = document.getElementById('setAutoUpd'); c.checked = true; c.dispatchEvent(new Event('change')); return true; })()`);
    await sleep(700);
    ok(await evalJS(`Update.pref() === '1'`), '勾上 → 偏好记为开');
    ok(await evalJS(`document.getElementById('setNote').textContent === '已打开：已是最新版。'`), '勾上当场查一次并如实回执');
    ok(await evalJS(`document.getElementById('updCard').classList.contains('on') === false`), '没有新版就不弹卡');

    console.log('\n【8】有新版：右上角小卡 + 「关于」小红点');
    const NOTES = Array(8).fill('① 分批导出；② 封面修复；③ 这一行写得长一点，用来验证卡片里压成两行、关于页能展开看全部；④ 再来一句凑到第三行。').join('');
    await evalJS(`window.fetch = () => Promise.resolve(new Response(JSON.stringify({
      version: '9.9.9', url: 'https://example.com/dl', notes: ${JSON.stringify(NOTES)}
    }), { status: 200 }))`);
    const st = await evalJS(`(async () => { const r = await Update.autoCheck({ url: 'https://example.com/v.json', force: true, current: '0.9.3' }); Update.showNew(r); return r.state; })()`);
    ok(st === 'newer', '自动查到有新版本');
    await sleep(250);   // 小卡是下一帧才加 .on（过渡动画要走得到）
    ok(await evalJS(`document.getElementById('updCard').classList.contains('on')`), '右上角小卡淡入出现');
    ok(await evalJS(`document.getElementById('updCardBox').textContent.includes('9.9.9')`), '卡上写着新版本号');
    ok(await evalJS(`!document.getElementById('updDot').classList.contains('hide')`), '「关于」菜单上出现小红点');
    ok(await evalJS(`Update.lastChecked() > 0`), '记下了这次检查的时间');
    ok(await evalJS(`Update.shouldAuto(Date.now()) === false`), '一周之内不会再自动查');
    ok(await evalJS(`Update.shouldAuto(Date.now() + 8 * 86400000) === true`), '过了一周才会再查');
    ok(await evalJS(`(async () => (await Update.autoCheck()).state === 'skipped')()`), '节流期内 autoCheck 直接跳过，不发请求');
    await shot('92-检查更新-右上角小卡.png');

    console.log('\n【9】关于页：说明先显示三行，点开全看');
    await evalJS(`(async () => { const r = await Update.check({ url: 'https://example.com/v.json' }); Update.render(r); })()`);
    await sleep(300);
    ok(await evalJS(`!document.getElementById('updMore').classList.contains('hide')`), '说明超过三行才出现「展开说明」');
    ok(await evalJS(`!document.getElementById('updNotes').classList.contains('open')`), '默认折叠（只显示三行）');
    await evalJS(`document.getElementById('updMore').click()`);
    ok(await evalJS(`document.getElementById('updNotes').classList.contains('open') && document.getElementById('updMore').textContent === '收起说明'`), '点一下展开，按钮变「收起说明」');
    await shot('93-检查更新-关于页展开说明.png');
    await evalJS(`document.getElementById('updMore').click()`);
    ok(await evalJS(`!document.getElementById('updNotes').classList.contains('open')`), '再点一下收起');

    console.log('\n【10】导出浮层在同一角落：它在的时候不弹更新卡');
    ok(await evalJS(`(() => { const c = document.getElementById('doneCard'); c.classList.add('on');
      const r = Update.showNew({ state: 'newer', latest: '9.9.9', url: 'https://example.com/dl', notes: 'x' });
      c.classList.remove('on'); return r === false; })()`), '导出浮层显示时不抢那个位置（只留红点）');

    console.log('\n【11】关掉开关：红点收掉，之后不再联网');
    await evalJS(`document.getElementById('updCardX').click()`);
    await evalJS(`(() => { const c = document.getElementById('setAutoUpd'); c.checked = false; c.dispatchEvent(new Event('change')); return true; })()`);
    await sleep(200);
    ok(await evalJS(`Update.pref() === '0'`), '偏好回到关');
    ok(await evalJS(`document.getElementById('updDot').classList.contains('hide')`), '红点收掉');
    ok(await evalJS(`Update.shouldAuto(Date.now() + 8 * 86400000) === false`), '关掉后多久都不自动查');
    await evalJS(`document.getElementById('setClose').click()`);
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally {
    await evalJS(`window.fetch = window.__of || window.fetch`).catch(() => {});
    await h.close();
  }
}

// ════════════════════════════════════════════════════════════════ 右键菜单
// 壳里的 WebView2 自带右键菜单（刷新 / 查看源代码 / 检查）要拦掉；输入框里必须留着，否则没法复制粘贴。
// 用真实右键（CDP 发鼠标事件）而不是页面里造合成事件：合成事件证明不了浏览器自己那个菜单被拦了。
async function groupContextMenu() {
  const h = await createHarness(9366, OUT);
  const { evalJS, send } = h;
  // 记下每次右键的默认行为有没有被拦。监听器在页面脚本之后注册，看到的是最终结果。
  const rightClick = async (x, y) => {
    await evalJS(`(()=>{ window.__ctx=[]; if(!window.__ctxOn){ window.__ctxOn=true;
      document.addEventListener('contextmenu',(e)=>{ window.__ctx.push(e.defaultPrevented); }); }
      return true; })()`);
    await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'right', clickCount: 1 });
    await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'right', clickCount: 1 });
    await sleep(300);
    return evalJS(`window.__ctx.slice()`);
  };
  // 页面空白处：找一个不在输入框里的点
  const blankPoint = () => evalJS(`(()=>{ for (const [x,y] of [[window.innerWidth-40,300],[40,300],[window.innerWidth-40,620],[640,860]]) {
    const el=document.elementFromPoint(x,y); if (el && !el.closest('input,textarea,[contenteditable]')) return {x,y,tag:el.tagName}; }
    return null; })()`);
  // 输入框正中间（看不见的返回 null）
  const centerOf = (id) => evalJS(`(()=>{ const el=document.getElementById('${id}'); if(!el) return null;
    const r=el.getBoundingClientRect(); if(!r.width || !r.height) return null;
    return {x:r.left+r.width/2, y:r.top+r.height/2}; })()`);
  try {
    console.log('\n【1】页面空白处右键：菜单被拦掉');
    await sleep(400);
    const p = await blankPoint();
    const got = p ? await rightClick(p.x, p.y) : [];
    ok(got.length === 1 && got[0] === true, `空白处（${p ? p.tag : '没找到落点'}）右键：默认菜单被拦掉`);

    console.log('\n【2】输入框里右键：菜单照常放行（复制粘贴还在）');
    await loadBook(evalJS, BOOK2, '右键菜单测试书.txt', 200);
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(400);
    await evalJS(`document.getElementById('btnNext').click()`);
    await sleep(600);
    const t = await centerOf('title');
    const inTitle = t ? await rightClick(t.x, t.y) : [];
    await evalJS(`document.getElementById('btnSettings').click()`);
    await sleep(700);
    const o = await centerOf('setOutDir');
    const inSet = o ? await rightClick(o.x, o.y) : [];
    ok(inTitle.length === 1 && inTitle[0] === false && inSet.length === 1 && inSet[0] === false,
      '第 4 步书名框、设置里的路径框右键：菜单照常放行');
    await evalJS(`document.getElementById('setClose').click()`);
  } catch (e) {
    console.error('\n验收中断:', e.message); fail++;
  } finally { await h.close(); }
}

// ════════════════════════════════════════════════════════════════ 主流程
const GROUPS = [
  ['步骤流程（6 步）', groupSteps],
  ['分卷/问题项/章节表/封面', groupNew],
  ['标签页/导出重名/历史核对', groupV3],
  ['分卷调整', groupVol],
  ['逐条按钮', groupRows],
  ['逐行并排复核', groupSplit],
  ['排版可调（字号/行高/边距/缩进+预设）', groupTypo],
  ['嵌入字体/自定义CSS', groupFontCss],
  ['内置字体（五款 + 自定义）', groupFontPreset],
  ['EPUB 输入', groupEpubIn],
  ['DOCX 输入', groupDocxIn],
  ['EPUB 正文插图', groupEpubImg],
  ['正文目录/章顶导航', groupTocNav],
  ['自定义清理规则', groupRules],
  ['元数据 + 简繁', groupMetaZh],
  ['方案记忆', groupProj],
  ['深色主题', groupTheme],
  ['封面诊断', groupCoverDiag],
  ['自绘封面（T9）', groupCoverArt],
  ['第4步布局（书目合并/封面并排）', groupStep4Layout],
  ['设置抽屉', groupSettings],
  ['检查更新', groupUpdate],
  ['右键菜单', groupContextMenu],
];
const REAL_BOOK_GROUPS = new Set([groupNew, groupV3, groupVol, groupRows, groupSplit]);
const bookText = E.decodeBuffer(new Uint8Array(fs.readFileSync(BOOK))).text;
const hasRealBookFixture = bookText.includes('安得广厦千万间') && bookText.includes('一去不回');
console.log('界面验收合并套件　→　' + 'http://127.0.0.1:8777');
// 可选：只跑名字里带某个词的组（例：node 验收脚本/e2e_suite.mjs 并排）
const only = process.argv[2] || '';
if (only) console.log('只跑匹配「' + only + '」的组');
for (const [name, fn] of GROUPS) {
  if (only && !name.includes(only)) continue;
  if (REAL_BOOK_GROUPS.has(fn) && !hasRealBookFixture) {
    skipped++;
    console.log(`\nSKIP ${name}：当前 JSH_BOOK 不含本组要求的《重塑千禧年代》卷名与章节`);
    continue;
  }
  console.log('\n════════════════════════════════════════════════════════════');
  console.log('◆ ' + name);
  console.log('════════════════════════════════════════════════════════════');
  await fn();
}
console.log('\n════════════════════════════════════════════════════════════');
console.log(`═══ 总计 通过 ${pass} / 失败 ${fail} / 跳过 ${skipped} 组 ═══`);
process.exit(fail ? 1 : 0);
