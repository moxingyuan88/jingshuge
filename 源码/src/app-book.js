/* ============================================================================
 * 第 4 步：封面、自绘封面（T9）、方案记忆（含书目与排版记忆）
 *
 * 由 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 1269–1830 行（原文件已移到 _拆分前备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------- 封面 ----------
on('btnCover', 'click',  () => $('coverFile').click());
on('coverFile', 'change',  (e) => {
  const f = e.target.files[0];
  if (f) setCoverFile(f);
});
on('btnCoverRm', 'click',  () => {
  S.cover = null; S.coverUrl = '';
  artApplied = false;          // 手动移除了就别再自动重画，否则用户会觉得「删不掉」
  S.coverGen = false; artConfirm = false; resetArtBtn();
  $('coverPrev').innerHTML = '把图片<br>拖到这里';
  $('btnCoverRm').classList.add('hide');
  note('coverNote', '');
  note('artNote', '');
  renderCoverDiag(null);
  if (S.vols.length && curStep === 3) renderIssues();
});
window.addEventListener('paste', (e) => {
  const items = e.clipboardData && e.clipboardData.items;
  if (!items) return;
  for (const it of items) {
    if (it.type.startsWith('image/')) {
      const f = it.getAsFile();
      if (f) setCoverFile(f);
      break;
    }
  }
});

async function setCoverFile(file, fromArt) {
  if (!file.type.startsWith('image/')) {
    note('coverNote', '只支持图片文件。', 'err'); return;
  }
  if (file.size > 30 * 1048576) {
    note('coverNote', '图片超过 30 MB，请换一张。', 'err'); return;
  }
  try {
    const prepared = await prepareCover(file);
    S.cover = prepared;
    // 这张图是谁放上来的：生成的（fromArt）还是用户自己的（拖图 / 粘贴 / EPUB 自带 / 方案恢复）。
    // 用户自己的图绝不能被「换版式自动重画」悄悄盖掉 —— 所以这里要把自动重画关掉。
    S.coverGen = !!fromArt;
    if (!fromArt) { artApplied = false; artConfirm = false; resetArtBtn(); }
    if (S.coverUrl) URL.revokeObjectURL(S.coverUrl);
    S.coverUrl = URL.createObjectURL(new Blob([prepared.bytes], { type: prepared.mime }));
    $('coverPrev').innerHTML = `<img src="${S.coverUrl}" alt="封面">`;
    $('btnCoverRm').classList.remove('hide');
    const ratio = prepared.w / prepared.h;
    const warn = ratio > 1 ? '　横版图在阅读器里上下会留白，建议用 3:4 竖版。' : '';
    note('coverNote', `已处理：${prepared.w}×${prepared.h}，${fmtBytes(prepared.size)}` +
      (prepared.note ? `（${esc(prepared.note)}）` : '') + warn, 'ok');
    renderCoverDiag(prepared);
    scheduleSave();
    if (S.vols.length && curStep === 3) renderIssues();
  } catch (err) {
    note('coverNote', '封面处理失败：' + esc(err.message), 'err');
    renderCoverDiag(null);
  }
}

// 封面诊断：把「原始长什么样」和「成品长什么样」并排摊开，
// 免得导出后才发现是横版图 / 几十 KB 的假封面 / 一张 20 MB 的大图。
function coverDiagRows(c) {
  const rows = [];
  const round2 = (x) => Math.round(x * 100) / 100;
  if (c.origW && c.origH) {
    const small = c.origW < 600 || c.origH < 800;
    rows.push(['原始尺寸', `${c.origW}×${c.origH}`, small ? 'warn' : 'ok',
      small ? '偏小' : '够用']);
    const r = c.origW / c.origH;
    const fit = r >= 0.58 && r <= 0.8;
    const shape = r > 1.05 ? '横版' : (r < 0.9 ? '竖版' : '方形');
    rows.push(['宽高比', `${round2(r)}　${shape}`, fit ? 'ok' : 'warn',
      fit ? '接近书封' : (r > 0.8 ? '偏宽' : '偏窄')]);
  }
  if (c.origBytes) {
    const big = c.origBytes > 5 * 1048576;
    rows.push(['原始体积', fmtBytes(c.origBytes), big ? 'warn' : 'ok', big ? '偏大' : '正常']);
  }
  if (c.origType) {
    const isJpg = /jpe?g/i.test(c.origType);
    const isPng = /png/i.test(c.origType);
    rows.push(['原始格式', c.origType.replace('image/', '').toUpperCase(),
      isJpg ? 'ok' : 'warn',
      isJpg ? '已是 JPG' : (isPng ? '透明区会变白' : '已转 JPG')]);
  }
  rows.push(['成品', `${c.w}×${c.h} · ${fmtBytes(c.size)}`, 'ok', c.note || '已压缩']);
  return rows;
}

function renderCoverDiag(c) {
  const box = $('coverDiag');
  if (!box) return;
  // 没封面时把「没有也能导出」这句话亮出来，正好填住左卡底部那块空
  if ($('coverEmpty')) $('coverEmpty').classList.toggle('hide', !!c);
  if (!c) { box.classList.add('hide'); box.innerHTML = ''; return; }
  const TAG = { ok: 'ok', warn: 'warn', bad: 'err' };
  box.innerHTML = coverDiagRows(c).map(([k, v, lv, tag]) =>
    `<div class="drow"><span class="dk">${esc(k)}</span>` +
    `<span class="dv">${esc(v)}</span>` +
    (tag ? `<span class="tag ${TAG[lv] || 'info'}">${esc(tag)}</span>` : '') +
    `</div>`).join('');
  box.classList.remove('hide');
}

// 等比缩小到 1200×1800 内，非 JPEG 转 JPG（透明区填白）
function prepareCover(file) {
  return new Promise((resolve, reject) => {
    const img = new Image();
    const url = URL.createObjectURL(file);
    img.onload = () => {
      URL.revokeObjectURL(url);
      const MAXW = 1200, MAXH = 1800;
      let w = img.naturalWidth, h = img.naturalHeight;
      const scale = Math.min(1, MAXW / w, MAXH / h);
      const nw = Math.max(1, Math.round(w * scale));
      const nh = Math.max(1, Math.round(h * scale));
      const cv = document.createElement('canvas');
      cv.width = nw; cv.height = nh;
      const cx = cv.getContext('2d');
      cx.fillStyle = '#ffffff';
      cx.fillRect(0, 0, nw, nh);
      cx.drawImage(img, 0, 0, nw, nh);
      cv.toBlob((blob) => {
        if (!blob) return reject(new Error('编码失败'));
        blob.arrayBuffer().then((ab) => {
          resolve({
            name: file.name.replace(/\.[^.]+$/, '') + '.jpg',
            mime: 'image/jpeg', bytes: new Uint8Array(ab),
            w: nw, h: nh, size: blob.size,
            note: scale < 1 ? `原图 ${w}×${h}，已缩小` : '尺寸合适',
            // 诊断要用：原图长什么样、多大、什么格式
            origW: w, origH: h, origBytes: file.size,
            origType: file.type || (/\.png$/i.test(file.name) ? 'image/png'
              : /\.webp$/i.test(file.name) ? 'image/webp'
              : /\.gif$/i.test(file.name) ? 'image/gif'
              : /\.bmp$/i.test(file.name) ? 'image/bmp' : 'image/jpeg'),
          });
        }).catch(reject);
      }, 'image/jpeg', 0.88);
    };
    img.onerror = () => { URL.revokeObjectURL(url); reject(new Error('图片无法解码')); };
    img.src = url;
  });
}

// ---------- 自绘封面（T9） ----------
// 没图也能出封面：六款版式 × 五套配色，画在 canvas 上，出图后走 setCoverFile 同一条路 ——
// 所以诊断表、方案记忆、导出全都不用另写一套。纯前端，不碰引擎、不动 Rust。
const ART_TPL_KEY = 'jsh.coverTpl';
const ART_PAL_KEY = 'jsh.coverPal';
let artTpl = 'horizon';
let artPal = 'xuan';
let artApplied = false;   // 点过「生成封面」之后，换版式/配色/改书名就自动重画，不用再点一次
let artConfirm = false;   // 现在封面是用户自己的图：第一次点只提醒，再点一次才真的替换
let artTimer = null;

function resetArtBtn() {
  const b = $('btnArtGen');
  if (b) b.textContent = '生成封面';
}

function artTitle() {
  const t = ($('title').value || '').trim();
  if (t) return t;
  return (S.fileName || '').replace(/\.[^.]+$/, '') || '未命名';
}
function artAuthor() { return ($('author').value || '').trim(); }

function paintArt() {
  const T = window.CoverArt, cv = $('artPrev');
  if (!T || !cv) return;
  document.querySelectorAll('#artTpls [data-tpl]').forEach((b) => b.classList.toggle('on', b.dataset.tpl === artTpl));
  document.querySelectorAll('#artPals [data-pal]').forEach((b) => b.classList.toggle('on', b.dataset.pal === artPal));
  const { canvas, info } = T.render({ title: artTitle(), author: artAuthor(), tpl: artTpl, pal: artPal });
  const g = cv.getContext('2d');
  g.clearRect(0, 0, cv.width, cv.height);
  g.drawImage(canvas, 0, 0, cv.width, cv.height);
  const hint = $('artHint');
  if (hint) {
    hint.textContent = info.hasAuthor
      ? `书名「${info.title}」+ 作者「${info.author}」`
      : `书名「${info.title}」；没填作者，封面上不加`;
  }
}

async function applyArt() {
  const T = window.CoverArt;
  if (!T) return;
  const btn = $('btnArtGen');
  // 现在这张是用户自己插的图 —— 不问一声就盖掉，等于把人家的封面弄丢了。
  // 第一次点只提醒；再点一次才真的替换。
  if (S.cover && !S.coverGen && !artConfirm) {
    artConfirm = true;
    if (btn) btn.textContent = '替换成生成的封面';
    note('artNote', '你现在用的是自己上传的封面。再点一次「替换成生成的封面」才会换掉它；' +
      '想留着用自己的图，就别点。', 'err');
    return;
  }
  artConfirm = false;
  resetArtBtn();
  if (btn) btn.disabled = true;
  try {
    await T.ready(fontBytesOf);
    const { canvas, info } = T.render({ title: artTitle(), author: artAuthor(), tpl: artTpl, pal: artPal });
    const blob = await T.toBlob(canvas, 'image/jpeg', 0.92);
    await setCoverFile(new File([blob], `封面-${info.tpl}-${info.pal}.jpg`, { type: 'image/jpeg' }), true);
    artApplied = true;
    const tn = T.TEMPLATES.find((t) => t.id === info.tpl), pn = T.PALETTES.find((p) => p.id === info.pal);
    note('artNote', `已生成：${tn ? tn.name : info.tpl} · ${pn ? pn.name : info.pal}，900×1200。`, 'ok');
  } catch (err) {
    note('artNote', '生成失败：' + esc(err.message), 'err');
  } finally {
    if (btn) btn.disabled = false;
  }
}

// 改书名/作者时别每个字都重出一张图：预览立刻跟上，成品等手停下来再换
function scheduleApply() {
  clearTimeout(artTimer);
  artTimer = setTimeout(() => { if (artApplied) applyArt(); }, 450);
}

function initCoverArt() {
  const T = window.CoverArt;
  const bt = $('artTpls'), bp = $('artPals');
  if (!T || !bt || !bp) return;
  try {
    artTpl = localStorage.getItem(ART_TPL_KEY) || artTpl;
    artPal = localStorage.getItem(ART_PAL_KEY) || artPal;
  } catch (e) { /* 读不到就用默认 */ }
  if (!T.TEMPLATES.some((t) => t.id === artTpl)) artTpl = T.TEMPLATES[0].id;
  if (!T.PALETTES.some((p) => p.id === artPal)) artPal = T.PALETTES[0].id;
  bt.innerHTML = T.TEMPLATES.map((t) =>
    `<button class="fchip" data-tpl="${t.id}" title="${esc(t.hint)}">${esc(t.name)}</button>`).join('');
  bp.innerHTML = T.PALETTES.map((p) =>
    `<button class="fchip" data-pal="${p.id}">${esc(p.name)}</button>`).join('');
  bt.addEventListener('click', (e) => {
    const b = e.target.closest('[data-tpl]');
    if (!b) return;
    artTpl = b.dataset.tpl;
    try { localStorage.setItem(ART_TPL_KEY, artTpl); } catch (err) { /* 存不下不影响本次 */ }
    artConfirm = false; resetArtBtn();
    paintArt();
    if (artApplied) applyArt();
  });
  bp.addEventListener('click', (e) => {
    const b = e.target.closest('[data-pal]');
    if (!b) return;
    artPal = b.dataset.pal;
    try { localStorage.setItem(ART_PAL_KEY, artPal); } catch (err) { /* 存不下不影响本次 */ }
    artConfirm = false; resetArtBtn();
    paintArt();
    if (artApplied) applyArt();
  });
  on('btnArtGen', 'click', () => applyArt());
  ['title', 'author'].forEach((id) => {
    const el = $(id);
    if (el) el.addEventListener('input', () => { paintArt(); scheduleApply(); });
  });
  paintArt();
  T.ready(fontBytesOf).then(paintArt);   // 内置字体到位后重画一次，预览才用得上
}

// ---------- 方案记忆（分卷 / 清理选择 / 书籍信息 / 排版）----------
// 用户最早的痛点：手动调好的分卷，换本书或关掉软件就没了。
// 做法：按「来源 + 文件名 + 大小 + 行数」认书（浏览器里拿不到完整路径），
// 改动防抖后写进 localStorage；下次载入同一本书自动套回来，并给一行提示（可一键丢弃）。
// 恢复走的是和手动调分卷完全同一条路（改 bounds → reparse），engine.js 一行没动。
const PROJ_INDEX = 'jingshuge.proj.v1';
const PROJ_ITEM = (fp) => 'jingshuge.proj.v1.item.' + fp;
const PROJ_MAX = 30;                 // 最多记 30 本，旧的先走
const PROJ_COVER_MAX = 700 * 1024;   // 封面超过这个体积就不跟着方案存（localStorage 总共约 5MB）

let projTimer = null;
let projRestoredFp = '';             // 刚恢复过哪一本（决定第 2 步的提示文案）

// 内容指纹：以前是 kind|文件名|大小|行数 ——
// 同名同大小同行数的两本书会互相认领，而同一本书改个文件名就认不回来。
// 现在去掉文件名，改用内容的 FNV-1a 32 位哈希：改名不影响，内容不同就撞不上。
// 结果缓存在 S._hash（载入时清空；正文载入后不再变）。
function contentHash() {
  if (S._hash != null) return S._hash;
  const src = S.kind === 'epub'
    ? (S.vols || []).map((v) => (v.chapters || [])
      .map((c) => (c.text || '') + '\n' + (c.paras || []).join('\n')).join('\n')).join('\n')
    : String(S.text || '');
  let h = 0x811c9dc5;
  for (let i = 0; i < src.length; i++) {
    const c = src.charCodeAt(i);
    h ^= c & 0xff;
    h = Math.imul(h, 0x01000193);
    h ^= (c >>> 8) & 0xff;
    h = Math.imul(h, 0x01000193);
  }
  S._hash = (h >>> 0).toString(16);
  return S._hash;
}

function projFingerprint() {
  if (!S.fileName) return '';
  return [S.kind, S.size, contentHash()].join('|');
}

function bytesToB64(u8) {
  let s = '';
  const CH = 0x8000;
  for (let i = 0; i < u8.length; i += CH) s += String.fromCharCode.apply(null, u8.subarray(i, i + CH));
  return btoa(s);
}

function readProject(fp) {
  if (!fp) return null;
  try {
    const raw = localStorage.getItem(PROJ_ITEM(fp));
    return raw ? JSON.parse(raw) : null;
  } catch (e) { return null; }
}

function projSnapshot() {
  const typo = typoVals();
  let cover = null;
  if (S.cover && S.cover.bytes && S.cover.bytes.length <= PROJ_COVER_MAX) {
    cover = { data: bytesToB64(S.cover.bytes), mime: S.cover.mime, name: S.cover.name,
      w: S.cover.w, h: S.cover.h, size: S.cover.size };
  }
  return {
    v: 1, fp: projFingerprint(), kind: S.kind, fileName: S.fileName, size: S.size,
    savedAt: Date.now(),
    bounds: S.bounds.map((b) => ({ line: b.line, name: b.name || '' })),
    manual: [...S.manualLines],
    opts: { ...S.opts },
    rows: [...S.rowState.entries()],
    info: {
      title: $('title').value, author: $('author').value,
      translator: $('translator') ? $('translator').value : '',
      publisher: $('publisher') ? $('publisher').value : '',
      isbn: $('isbn') ? $('isbn').value : '',
      subjects: $('subjects') ? $('subjects').value : '',
      language: $('language') ? $('language').value : 'zh-CN',
      description: $('description') ? $('description').value : '',
    },
    out: {
      fmt: S.fmt,
      typo,
      tocPage: !!$('optTocPage').checked,
      chapterNav: !!$('optChapterNav').checked,
      tocLevel: (document.querySelector('input[name=tocLevel]:checked') || {}).value || 'auto',
      zhMode: (document.querySelector('input[name=zhMode]:checked') || {}).value || 'off',
      css: $('customCSS').value,
    },
    cover,
  };
}

// 改动防抖保存：600ms 内的连续改动只写一次
function scheduleSave(delay) {
  if (!S.vols.length || S.busy || !S.fileName) return;
  clearTimeout(projTimer);
  projTimer = setTimeout(saveProjectNow, delay == null ? 600 : delay);
}

function saveProjectNow() {
  projTimer = null;
  const fp = projFingerprint();
  if (!fp || !S.vols.length || S.busy) return;
  const snap = projSnapshot();
  let ok = false;
  try {
    localStorage.setItem(PROJ_ITEM(fp), JSON.stringify(snap));
    ok = true;
  } catch (e) {
    // 配额满（多半是封面太大）：去掉封面再写一次
    snap.cover = null;
    try {
      localStorage.setItem(PROJ_ITEM(fp), JSON.stringify(snap));
      ok = true;
      note('projNote', '本地空间不够，封面这次没跟着方案存下来，其余都记住了。', 'err');
    } catch (e2) { /* 真的存不下就不存，不影响转换 */ }
  }
  if (!ok) return;
  try {
    let idx = [];
    try { idx = JSON.parse(localStorage.getItem(PROJ_INDEX) || '[]'); } catch (e) { idx = []; }
    idx = idx.filter((x) => x.fp !== fp);
    idx.unshift({ fp, name: S.fileName, title: $('title').value || '', savedAt: snap.savedAt,
      kind: S.kind, size: S.size, vols: S.vols.length, chs: chapterStats().chs });
    localStorage.setItem(PROJ_INDEX, JSON.stringify(idx.slice(0, PROJ_MAX)));
  } catch (e) { /* 索引写不进不影响单本恢复 */ }
  renderProjState();
}

function dropProject(fp) {
  try {
    localStorage.removeItem(PROJ_ITEM(fp || projFingerprint()));
    let idx = [];
    try { idx = JSON.parse(localStorage.getItem(PROJ_INDEX) || '[]'); } catch (e) { idx = []; }
    localStorage.setItem(PROJ_INDEX, JSON.stringify(idx.filter((x) => x.fp !== (fp || projFingerprint()))));
  } catch (e) { /* ignore */ }
}

// 把存下来的方案套回界面。行号越界的边界直接丢掉（文件换过就整块不套，
// 因为指纹里带行数，正常不会走到这一步）。
function applyProject(p) {
  if (!p) return false;
  const max = Math.max(1, S.kind === 'epub' ? S.epubChapters.length : S.lines.length);
  const inRange = (l) => Number.isInteger(l) && l >= 0 && l < max;

  if (S.kind === 'epub') {
    const bounds = (p.bounds || []).filter((bound) => bound && inRange(bound.line))
      .map((bound) => ({ line: bound.line, name: bound.name || '' }))
      .sort((a, b) => a.line - b.line)
      .filter((bound, index, all) => index === 0 || bound.line !== all[index - 1].line);
    if (bounds.length) {
      if (bounds[0].line !== 0) bounds.unshift({ line: 0, name: '' });
      S.bounds = bounds;
      S.manualLines = new Set(bounds.slice(1).map((bound) => bound.line));
      S.vols = BF.groupEpubChapters(S.epubChapters, S.bounds);
    }
  } else {
    const bounds = (p.bounds || []).filter((b) => b && inRange(b.line));
    if (bounds.length) {
      S.bounds = bounds.map((b) => ({ line: b.line, name: b.name || '' }));
      S.manualLines = new Set((p.manual || []).filter(inRange));
    }
    if (p.opts) S.opts = { ...S.opts, ...p.opts };
    const rows = (p.rows || []).filter((r) => Array.isArray(r) && inRange(r[0]));
    if (rows.length) S.rowState = new Map(rows);
  }

  const i = p.info || {};
  if (i.title) $('title').value = i.title;
  if (i.author) $('author').value = i.author;
  if ($('translator')) {
    $('translator').value = i.translator || '';
    $('publisher').value = i.publisher || '';
    $('isbn').value = i.isbn || '';
    $('subjects').value = i.subjects || '';
    $('language').value = i.language || 'zh-CN';
    $('description').value = i.description || '';
  }

  const o = p.out || {};
  if (o.fmt) {
    S.fmt = o.fmt;
    const r = document.querySelector(`input[name=fmt][value="${S.fmt}"]`);
    if (r) r.checked = true;
  }
  if (o.typo) {
    setTypoSliders(o.typo);
    updateTypoPreview();
    let preset = '自定义';
    for (const k of Object.keys(TYPO_PRESETS)) {
      const t = TYPO_PRESETS[k];
      if (t.fontSize === +o.typo.fontSize && t.lineHeight === +o.typo.lineHeight &&
          t.margin === +o.typo.margin && t.indent === +o.typo.indent) { preset = k; break; }
    }
    const pr = document.querySelector(`input[name=typoPreset][value="${preset}"]`);
    if (pr) pr.checked = true;
  }
  if (typeof o.tocPage === 'boolean') $('optTocPage').checked = o.tocPage;
  if (typeof o.chapterNav === 'boolean') $('optChapterNav').checked = o.chapterNav;
  if (o.tocLevel) {
    const r = document.querySelector(`input[name=tocLevel][value="${o.tocLevel}"]`);
    if (r) r.checked = true;
  }
  if (o.zhMode) {
    const r = document.querySelector(`input[name=zhMode][value="${o.zhMode}"]`);
    if (r) r.checked = true;
  }
  if (typeof o.css === 'string') $('customCSS').value = o.css;

  if (p.cover && p.cover.data) {
    try {
      const bin = atob(p.cover.data);
      const u8 = new Uint8Array(bin.length);
      for (let k = 0; k < bin.length; k++) u8[k] = bin.charCodeAt(k);
      S.cover = { name: p.cover.name || 'cover.jpg', mime: p.cover.mime || 'image/jpeg',
        bytes: u8, w: p.cover.w || 0, h: p.cover.h || 0, size: p.cover.size || u8.length, note: '' };
      if (S.coverUrl) URL.revokeObjectURL(S.coverUrl);
      S.coverUrl = URL.createObjectURL(new Blob([u8], { type: S.cover.mime }));
      $('coverPrev').innerHTML = `<img src="${S.coverUrl}" alt="封面">`;
      $('btnCoverRm').classList.remove('hide');
      // 方案记忆里存的是「上次用的那张」—— 可能是生成的，也可能是用户自己的图。
      // 保险起见按「用户自己的图」对待：换版式不会自动把它重画掉。
      S.coverGen = false; artApplied = false; artConfirm = false; resetArtBtn();
      note('coverNote', `已恢复上次用的封面：${S.cover.w}×${S.cover.h}，${fmtBytes(S.cover.size)}`, 'ok');
    } catch (e) { /* 封面还原失败不影响其余 */ }
  }

// EPUB 的卷章只调整分组，不跑 TXT 引擎。
  if (S.kind !== 'epub') reparse();
  projRestoredFp = p.fp || projFingerprint();
  return true;
}

function projAge(ms) {
  const d = Date.now() - ms;
  if (d < 60e3) return '刚刚';
  if (d < 3600e3) return Math.round(d / 60e3) + ' 分钟前';
  if (d < 86400e3) return Math.round(d / 3600e3) + ' 小时前';
  return Math.round(d / 86400e3) + ' 天前';
}

// 第 2 步的状态行：恢复过就说恢复，没恢复过就说「已自动记住」
function renderProjState() {
  const fp = projFingerprint();
  const p = fp ? readProject(fp) : null;
  const st = $('projState');
  if (!p) {
    if (st) st.textContent = '方案会自动记住';
    note('projNote', '', '');
    return;
  }
  const n = chapterStats();
  if (st) st.textContent = `${S.kind === 'epub' ? '已记住' : '已自动记住'} · ${(p.bounds || []).length} 卷 / ${n.chs.toLocaleString()} 章`;
  if (p.fp === projRestoredFp) {
    note('projNote',
      `已恢复上次的方案${S.kind === 'epub' ? '（含自定义分卷）' : ''}` +
      `<button class="lnk" id="btnProjDiscard" style="margin-left:8px">丢弃，回到自动分卷</button>`, 'ok');
  } else {
    note('projNote', '', '');
  }
}

// 丢弃：回到自动分卷，清理选择也回默认；存下来的方案一起删掉
function discardProject() {
  if (S.kind === 'epub') {
    S.bounds = S.epubSourceBounds.map((bound) => ({ ...bound }));
    S.manualLines = new Set(S.bounds.slice(1).map((bound) => bound.line));
    S.vols = BF.groupEpubChapters(S.epubChapters, S.bounds);
  } else {
    S.bounds = autoBounds();
    S.manualLines.clear();
  }
  S.opts = defaultOpts();
  S.rowState.clear();
  if (S.kind !== 'epub') reparse();
  freezeIssues();
  if (S.kind !== 'epub') renderCheck();
  renderVolTable(); renderVolSearch($('volSearch').value); renderChapters();
  dropProject();
  projRestoredFp = '';
  note('projNote', S.kind === 'epub' ? '已丢弃方案，恢复 EPUB 原卷。' : '已丢弃这本的方案，回到自动分卷。之后的改动会重新记住。', '');
}

// 导出 / 导入方案文件（.json），换机器或备份用
function exportProject() {
  if (!S.vols.length) { note('projNote', '先载入一本书再导出方案。', 'err'); return; }
  const p = projSnapshot();
  const blob = new Blob([JSON.stringify(p, null, 2)], { type: 'application/json' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  const nm = ($('title').value || S.fileName.replace(/\.[^.]+$/, '') || '未命名').trim();
  a.download = nm + '.净书阁方案.json';
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 3000);
  note('projNote', `已导出方案：${esc(a.download)}`, 'ok');
}

async function importProjectFile(file) {
  try {
    const p = JSON.parse(await file.text());
    if (!p || p.v !== 1 || !p.bounds) throw new Error('不像是净书阁的方案文件');
    if (p.kind && S.kind && p.kind !== S.kind) throw new Error('方案和这本书的来源不一致（TXT / EPUB）');
    S.manualLines.clear();
    S.rowState.clear();
    applyProject(p);
    if (S.kind !== 'epub') renderCheck();
    renderVolTable(); renderVolSearch($('volSearch').value); renderChapters();
    // 先让它把方案存回本地（会刷状态行），再补一句「已导入」，否则提示会被覆盖
    scheduleSave(0);
    const msg = `已导入方案：${(p.bounds || []).length} 卷，书名「${esc($('title').value || '未命名')}」。`;
    setTimeout(() => note('projNote', msg, 'ok'), 50);
  } catch (err) {
    note('projNote', '导入失败：' + esc(err.message), 'err');
  }
}

on('btnProjExport', 'click', exportProject);
on('btnProjImport', 'click', () => $('projFile').click());
on('projFile', 'change', (e) => {
  const f = e.target.files[0];
  e.target.value = '';
  if (f) importProjectFile(f);
});
on('btnProjClear', 'click', () => {
  const fp = projFingerprint();
  if (!fp || !readProject(fp)) { note('projNote', '这本还没有存过方案。', ''); return; }
  if (!confirm('清除这本书记住的方案？（分卷、清理选择、书名封面、排版都回到默认）')) return;
  dropProject(fp);
  projRestoredFp = '';
  renderProjState();
  note('projNote', '已清除这本的方案。', 'ok');
});
on('projNote', 'click', (e) => {
  if (e.target && e.target.closest && e.target.closest('#btnProjDiscard')) discardProject();
});

// 界面里的改动统一防抖保存（捕获阶段，动态渲染的控件也能覆盖）
document.addEventListener('change', () => scheduleSave(), true);
document.addEventListener('input', () => scheduleSave(), true);
