/* ============================================================================
 * 第 5 步：排版参数 + 五款内置字体（T8）
 *
 * T16 · 把 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 1876–2283 行（原文件已移到 _拆分前备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------- 排版（第 5 步）----------
// 预设与 epub.js 共用同一份定义（B.TYPO_PRESETS）；兜底一份以防内核未加载。
const TYPO_PRESETS = (B && B.TYPO_PRESETS) || {
  '标准': { fontSize: 100, lineHeight: 1.8, margin: 1.1, indent: 2 },
  '舒朗': { fontSize: 105, lineHeight: 1.65, margin: 1.3, indent: 2 },
  '紧凑': { fontSize: 100, lineHeight: 1.5, margin: 0.8, indent: 2 },
};
function typoVals() {
  return {
    fontSize: +$('tFontSize').value,
    lineHeight: +$('tLineHeight').value,
    margin: +$('tMargin').value,
    indent: +$('tIndent').value,
  };
}
function setTypoSliders(t) {
  $('tFontSize').value = t.fontSize;
  $('tLineHeight').value = t.lineHeight;
  $('tMargin').value = t.margin;
  $('tIndent').value = t.indent;
}
function updateTypoPreview() {
  const t = typoVals();
  $('tFontSizeV').textContent = t.fontSize + '%';
  $('tLineHeightV').textContent = String(+t.lineHeight.toFixed(2));
  $('tMarginV').textContent = t.margin + 'em';
  $('tIndentV').textContent = t.indent + 'em';
  // 滑轨上「已选那段」的朱砂进度（CSS 变量 --p）。
  // 只给 accent-color 的话，未选中的轨道由系统画，深色主题下是一条白线。
  for (const id of ['tFontSize', 'tLineHeight', 'tMargin', 'tIndent']) {
    const el = $(id);
    if (!el) continue;
    const lo = +el.min, hi = +el.max;
    const pct = hi > lo ? ((+el.value - lo) / (hi - lo)) * 100 : 0;
    el.style.setProperty('--p', pct.toFixed(1) + '%');
  }
  const pv = $('typoPrev');
  pv.style.fontSize = t.fontSize + '%';
  pv.style.lineHeight = t.lineHeight;
  pv.style.padding = '0 ' + t.margin + 'em';
  pv.querySelectorAll('p').forEach((p) => {
    if (!p.classList.contains('tp-end')) p.style.textIndent = t.indent + 'em';
  });
  // 装不下时给底部加淡出（字号拉大时会发生），别把字切一半
  requestAnimationFrame(() => {
    pv.classList.toggle('clip', pv.scrollHeight > pv.clientHeight + 2);
  });
}

// 预览不再用固定的示例句，改成**这本书的开头**。
// 实测结论「预览直接使用该文本的开头来展示，那么大一片填充文字进去」。
// 取第一章的前几段，凑到差不多一屏就停（多了会被 overflow 切在半个字上）。
function renderTypoPreview() {
  const pv = $('typoPrev');
  if (!pv) return;
  // 简繁（从第 3 步挪进来）：预览就按这里转，用户不用导一遍才知道效果
  const zhMode = (document.querySelector('input[name=zhMode]:checked') || {}).value || 'off';
  const cv = (s) => (zhMode !== 'off' && typeof ZC !== 'undefined' && ZC.convertText
    ? ZC.convertText(String(s == null ? '' : s), zhMode) : String(s == null ? '' : s));
  const ch = (S.vols && S.vols[0] && S.vols[0].chapters && S.vols[0].chapters[0]) || null;
  if (!ch) {
    // 还没载入书（理论上进不到这一步）：留一段中性的示例，避免空白
    pv.innerHTML = '<div class="tp-h">' + esc(cv('第一章　示例')) + '</div>'
      + '<p>' + esc(cv('先把书拖进来，这里会用这本书的开头做预览。')) + '</p>'
      + '<p class="tp-end">（示例）</p>';
    updateTypoPreview();
    return;
  }
  // 章名有时已经自带「第X章」（《我的仙妻是反派》就是），再拼一次就成了「第1章　第1章」
  const t0 = ch.text || '';
  const head = cv(/^第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话]/.test(t0)
    ? t0
    : (ch.num ? `第${ch.num}章　${t0}` : (t0 || '正文')));
  const ps = [];
  let used = 0;
  for (const p of (ch.paras || [])) {
    if (ps.length >= 8) break;
    const t = /^[\uE100][0-9]+[\uE101]$/.test(p) ? '〔插图〕' : cv(p);
    if (used + t.length > 520 && ps.length >= 2) break;
    ps.push(t);
    used += t.length;
  }
  pv.innerHTML = `<div class="tp-h">${esc(head)}</div>`
    + ps.map((p) => `<p>${esc(p)}</p>`).join('')
    + '<p class="tp-end">（本章完）</p>';
  updateTypoPreview();
}
document.querySelectorAll('input[name=typoPreset]').forEach((r) => {
  r.addEventListener('change', () => {
    if (r.value !== '自定义' && TYPO_PRESETS[r.value]) setTypoSliders(TYPO_PRESETS[r.value]);
    updateTypoPreview();
  });
});
['tFontSize', 'tLineHeight', 'tMargin', 'tIndent'].forEach((id) => {
  $(id).addEventListener('input', () => {
    const r = document.querySelector('input[name=typoPreset][value="自定义"]');
    if (r) r.checked = true;
    updateTypoPreview();
  });
});
// 简繁：换一下就把左边预览重排一遍，立刻能看见转出来的字
document.querySelectorAll('input[name=zhMode]').forEach((r) => {
  r.addEventListener('change', () => renderTypoPreview());
});
function resetTypo() {
  const r = document.querySelector('input[name=typoPreset][value="标准"]');
  if (r) r.checked = true;
  setTypoSliders(TYPO_PRESETS['标准']);
  updateTypoPreview();
  clearEmbedFont();
  $('customCSS').value = '';
}

// ---- 字体（T8）：5 款内置 + 自定义导入；默认「不嵌入」，成品与旧版一致 ----
const FONT_PRESETS = {
  song: { name: '思源宋体', file: 'source-han-serif.otf', mime: 'font/otf' },
  hei:  { name: '思源黑体', file: 'source-han-sans.otf',  mime: 'font/otf' },
  kai:  { name: '霞鹜文楷', file: 'lxgw-wenkai.ttf',      mime: 'font/ttf' },
  fang: { name: '朱雀仿宋', file: 'zhuque-fangsong.ttf',  mime: 'font/ttf' },
  yuan: { name: '975圆体',  file: '975maru-sc.ttf',       mime: 'font/ttf' },
};
let embedFont = null;   // { name, bytes, mime, url, preset }

function setFontChips(id) {
  document.querySelectorAll('#fontChips .fchip').forEach((b) => {
    b.classList.toggle('on', b.dataset.font === id);
  });
}
function applyPreviewFont() {
  let st = document.getElementById('typoFontFace');
  if (!st) { st = document.createElement('style'); st.id = 'typoFontFace'; document.head.appendChild(st); }
  // **连后代一起点名**。以前只写 `#typoPrev{font-family:…}`，
  // 只要将来哪个孩子自己写了 font-family，就会「点了字体、字却没变」。
  st.textContent = embedFont
    ? '@font-face{font-family:"Book Font";src:url(' + embedFont.url + ');}' +
      '#typoPrev,#typoPrev *,#fontSample{font-family:"Book Font", var(--serif);}'
    : '';
  // 样张右上角写清「现在用的是哪一款」：14.5px 的正文看不出差别，靠这行和上面的大字认
  const nm = $('fpName');
  const sample = $('fontSample');
  const sampleName = $('fontSampleName');
  const short = embedFont ? embedFont.name.replace(/\.[A-Za-z0-9]{2,5}$/, '') : '';
  if (sample) sample.style.fontFamily = embedFont ? '"Book Font", var(--serif)' : 'var(--serif)';
  if (sampleName) sampleName.textContent = embedFont ? short : '系统宋体';
  if (nm) {
    nm.textContent = embedFont ? short + '（嵌入）' : '系统宋体（不嵌入）';
    nm.classList.toggle('on', !!embedFont);
  }
}

/** 等字体真进浏览器再算成功。只改 style 不看结果的话，加载失败时界面「看着切了、字没变」 */
async function fontReady() {
  if (!embedFont) return true;
  try {
    const faces = await document.fonts.load('19px "Book Font"');
    return faces.length > 0 || document.fonts.check('19px "Book Font"');
  } catch (e) { return false; }
}
async function useFontBytes(bytes, name, mime, preset) {
  const fe = B.fontMagicError(bytes, B.fontExt({ name, mime }));
  if (fe) throw new Error(fe);
  if (embedFont && embedFont.url) URL.revokeObjectURL(embedFont.url);
  const url = URL.createObjectURL(new Blob([bytes], { type: mime || 'font/ttf' }));
  embedFont = { name, bytes, mime, url, preset };
  $('fontName').textContent = name + '（' + fmtBytes(bytes.length) + '）';
  $('fontBar').style.display = 'flex';
  applyPreviewFont();
  // 等它真的进浏览器。失败就当作没选成 —— 否则界面写着「已嵌入」、
  // 字却还是系统宋体，用户只会说「点了没反应」。
  const ready = await fontReady();
  if (!ready) {
    clearEmbedFont();
    throw new Error('这个字体装不进浏览器（文件可能损坏，或浏览器不支持这种格式）');
  }
  setFontChips(preset || 'none');
}
async function fontBytesOf(id) {
  const meta = FONT_PRESETS[id];
  if (!meta) throw new Error('未知字体');
  return TAURI
    ? new Uint8Array(await window.__TAURI__.core.invoke('read_font', { preset: id }))
    : new Uint8Array(await (await fetch('fonts/' + meta.file)).arrayBuffer());
}
async function loadPresetFont(id) {
  const meta = FONT_PRESETS[id];
  const bytes = await fontBytesOf(id);
  await useFontBytes(bytes, meta.name, meta.mime, id);
  try { localStorage.setItem('jsh.fontPreset', id); } catch (e) { /* 忽略 */ }
  SET.font = id; saveSettings();
  if ($('setFont')) $('setFont').value = id;
}
function clearEmbedFont() {
  if (embedFont && embedFont.url) URL.revokeObjectURL(embedFont.url);
  embedFont = null;
  $('fontFile').value = '';
  $('fontName').textContent = '';
  $('fontBar').style.display = 'none';
  applyPreviewFont();
  setFontChips('none');
  // 这里只清「这一本当前用的字体」，不删偏好、也不删导入过的自定义字体：
  // 以前这里会 removeItem + idbDel，导致「不嵌入」或每次启动都把默认字体/自定义字体清掉。
  // 默认字体由 SET.font 管，换书/重启后由 applyDefaultFont() 重新加载。
}

// 自定义字体：存 IndexedDB，重开程序还能用；不上传、不写系统字体目录
function idbOpen() {
  return new Promise((resolve, reject) => {
    const r = indexedDB.open('jingshuge', 1);
    r.onupgradeneeded = () => { if (!r.result.objectStoreNames.contains('kv')) r.result.createObjectStore('kv'); };
    r.onsuccess = () => resolve(r.result);
    r.onerror = () => reject(r.error);
  });
}
async function idbPut(key, val) {
  const db = await idbOpen();
  return new Promise((resolve, reject) => {
    const t = db.transaction('kv', 'readwrite');
    t.objectStore('kv').put(val, key);
    t.oncomplete = () => resolve(true);
    t.onerror = () => reject(t.error);
  });
}
async function idbGet(key) {
  const db = await idbOpen();
  return new Promise((resolve, reject) => {
    const t = db.transaction('kv', 'readonly');
    const q = t.objectStore('kv').get(key);
    q.onsuccess = () => resolve(q.result || null);
    q.onerror = () => reject(q.error);
  });
}
async function idbDel(key) {
  const db = await idbOpen();
  return new Promise((resolve) => {
    const t = db.transaction('kv', 'readwrite');
    t.objectStore('kv').delete(key);
    t.oncomplete = () => resolve(true);
    t.onerror = () => resolve(false);
  });
}

document.querySelectorAll('#fontChips .fchip').forEach((btn) => {
  btn.addEventListener('click', async () => {
    const id = btn.dataset.font;
    if (id === 'custom') { $('fontFile').click(); return; }
    if (id === 'none') {
      clearEmbedFont();
      SET.font = 'none'; saveSettings();
      if ($('setFont')) $('setFont').value = 'none';
      note('fontNote', '已回到系统宋体（不嵌入）。', 'ok');
      return;
    }
    try {
      await loadPresetFont(id);
      const nm = (FONT_PRESETS[id] || {}).name || id;
      note('fontNote', '已切到「' + nm + '」：左边预览和上面那块样张都按它显示。', 'ok');
    } catch (e) {
      // 错误就地显示在第 5 步（以前写去 exportHint = 第 6 步，用户在排版页什么都看不到）
      note('fontNote', '字体没换成：' + e.message, 'err');
      clearEmbedFont();
    }
  });
});
$('fontFile').addEventListener('change', async () => {
  const f = $('fontFile').files && $('fontFile').files[0];
  if (!f) { return; }
  if (!/\.(ttf|otf|woff2?)$/i.test(f.name)) {
    note('fontNote', '字体只认 ttf / otf / woff / woff2。', 'err');
    $('fontFile').value = '';
    return;
  }
  const bytes = new Uint8Array(await f.arrayBuffer());
  // 光看扩展名不够：改名叫 .ttf 的文本/图片也会被嵌进去，成品在阅读器里乱码或打不开。
  try {
    await useFontBytes(bytes, f.name, f.type || 'font/ttf', 'custom');
    try {
      localStorage.setItem('jsh.fontPreset', 'custom');
      await idbPut('customFont', { name: f.name, mime: f.type || 'font/ttf', bytes });
    } catch (e) { /* 存不下也能用，只是下次要重选 */ }
    SET.font = 'custom'; saveSettings();
    if ($('setFont')) $('setFont').value = 'custom';
    // 文件名是用户输入的，note() 走 innerHTML —— 必须转义（审计 L9）
    note('fontNote', '已用上「' + esc(f.name) + '」：左边预览和上面那块样张都按它显示。', 'ok');
  } catch (e) {
    note('fontNote', '字体文件不能用：' + e.message, 'err');
    $('fontFile').value = '';
  }
});
$('fontClear').addEventListener('click', () => {
  clearEmbedFont();
  SET.font = 'none'; saveSettings();
  if ($('setFont')) $('setFont').value = 'none';
});

async function restoreFontSelection() {
  const id = SET.font;              // 设置里的「默认字体」就是唯一来源
  if (!id || id === 'none') return;
  try {
    if (id === 'custom') {
      const rec = await idbGet('customFont');
      if (!rec || !rec.bytes) return;
      await useFontBytes(new Uint8Array(rec.bytes), rec.name, rec.mime, 'custom');
    } else if (FONT_PRESETS[id]) {
      await loadPresetFont(id);
    }
  } catch (e) {
    // 字体文件被删 / 浏览器禁了 IndexedDB：静默回到「不嵌入」，不挡导出
    clearEmbedFont();
  }
}

// 导出进度：一条来回走的墨条 + 阶段文案（原来是 35% → 70% → 100% 三段假跳）
function progStage(text) {
  const p = $('prog'), t = $('progText');
  if (!p) return;
  p.classList.remove('hide');
  p.classList.add('indet');
  if (t) { t.textContent = text; t.classList.remove('hide'); }
}
function progDone() {
  const p = $('prog'), t = $('progText');
  if (!p) return;
  p.classList.remove('indet');
  p.querySelector('i').style.width = '100%';
  if (t) t.textContent = '完成';
}

async function doExport() {
  if (S.busy) return;
  if (!S.vols.length) { note('loadNote', '请先拖入一个 TXT 或 EPUB 文件。', 'err'); return; }
  const title = ($('title').value || S.fileName.replace(/\.[^.]+$/, '') || '未命名').trim();
  const author = $('author').value.trim();
  const outDir = ($('outDir').value || S.outDir).trim();

  S.busy = true;
  $('btnNext').disabled = true;
  const origText = $('btnNext').textContent;
  $('btnNext').textContent = '导出中…';
  progStage('正在排版…');
  $('exportResult').innerHTML = '';

  try {
    // 规则作用在副本上：反复导出不会把规则叠加两次
    const zhMode = (document.querySelector('input[name=zhMode]:checked') || {}).value || 'off';
    let volsOut = S.vols;
    let ruleStat = null;
    let zhStat = null;
    if ((R && S.rules.length) || zhMode !== 'off') {
      volsOut = S.vols.map((v) => ({ ...v, chapters: v.chapters.map((c) => ({ ...c, paras: (c.paras || []).slice() })) }));
      if (R && S.rules.length) ruleStat = R.applyToVols(volsOut, S.rules);
      if (ZC && zhMode !== 'off') zhStat = ZC.convertVols(volsOut, zhMode);
    }
    const built = await B.buildEpub({
      title, author,
      cover: S.cover ? { bytes: S.cover.bytes, mime: S.cover.mime, name: S.cover.name } : null,
      volumes: volsOut,
      images: S.epubImages || [],
      translator: $('translator').value.trim(),
      publisher: $('publisher').value.trim(),
      isbn: $('isbn').value.trim(),
      subjects: $('subjects').value.split(/[,，;；]/).map((x) => x.trim()).filter(Boolean),
      language: $('language').value.trim() || 'zh-CN',
      description: $('description').value.trim(),
    }, {
      renumber: true, volumePrefix: false,
      withCoverPage: !!S.cover, withTitlePage: true,
      withTocPage: !!$('optTocPage').checked,
      withChapterNav: !!$('optChapterNav').checked,
      sections: (() => {
        const v = (document.querySelector('input[name=tocLevel]:checked') || {}).value || 'auto';
        return v === '2' ? 'off' : v === '3' ? 'on' : 'auto';
      })(),
      removeAds: true, removeSeps: true, joinHeaders: true,
      ...typoVals(),
      font: embedFont ? { name: embedFont.name, bytes: embedFont.bytes, mime: embedFont.mime } : null,
      css: $('customCSS').value.trim() || undefined,
    });
    progStage('正在写盘…');

    // buildEpub 返回 { bytes: Uint8Array, report, entries }
    const u8 = built.bytes;

    let chs = 0;
    for (const v of S.vols) chs += v.chapters.length;

    // 成品结构验收：查的就是马上要写出去的那份字节（AZW3/KFX 也等于查了中间那份 EPUB）。
    // 验收失败不拦导出 —— 文件已经生成，让用户拿到手再决定，但要把问题摆出来。
    // T5：结论进历史（明细由后端另存 reports\<id>.json），成品旁边不再放 .验收.txt。
    let vr = null;
    if (EC) {
      try { vr = await EC.verifyEpub(u8, { chapters: chs }); }
      catch (e) { vr = null; }
    }

    // 先把输出目录/格式存成默认：后端的导出白名单只认「配置里的目录」或默认目录（审计 M1）。
    // 用户换过目录后第一次导出，也能顺利通过。
    await api('/api/conf', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ outDir, fmt: S.fmt }) }).catch(() => {});

    // 导出请求体（审计 M7-2）：4 字节小端 meta 长度 + meta JSON + EPUB 原始字节。
    // 全程不做 base64、不把整本拼成字符串，内存峰值从数倍降到约两倍。
    const meta = {
      title, author, fmt: S.fmt, outDir,
      chapters: chs, volumes: S.vols.length,
      srcName: S.fileName, hasCover: !!S.cover,
      verify: vr,
      meta: {
        translator: $('translator').value.trim(),
        publisher: $('publisher').value.trim(),
        isbn: $('isbn').value.trim(),
        subjects: $('subjects').value.split(/[,，;；]/).map((x) => x.trim()).filter(Boolean),
        language: $('language').value.trim() || 'zh-CN',
        description: $('description').value.trim(),
      },
    };
    const metaU8 = new TextEncoder().encode(JSON.stringify(meta));
    const payload = new Uint8Array(4 + metaU8.length + u8.length);
    new DataView(payload.buffer).setUint32(0, metaU8.length, true);
    payload.set(metaU8, 4);
    payload.set(u8, 4 + metaU8.length);
    const r = await api('/api/export', { method: 'POST', bodyRaw: payload });

    progDone();
    // 第 5 步里改的目录/格式也存成新的默认（设置抽屉打开时读的是 S.outDir / S.fmt）
    S.outDir = outDir;

    // 导出成功：记下结果，回到第 1 步并把结果带过去（设计要求导出完成即回第一步）
    const done = {
      path: r.rec.path, vols: r.rec.volumes, chs: r.rec.chapters, size: r.rec.size,
      renamed: !!r.rec.renamed,
      verify: vr ? { ok: vr.ok, 摘要: vr.摘要, 统计: vr.统计 } : null,
      rule: ruleStat,
      zh: zhStat,
    };
    resetAll();
    gotoStep(1);
    showDone(done);
  } catch (err) {
    $('exportResult').innerHTML = `<div class="note err">导出失败：${esc(err.message)}</div>`;
  } finally {
    S.busy = false;
    $('btnNext').disabled = false;
    // 导出成功会 resetAll + gotoStep(1)，按钮已经变回「下一步」；
    // 只有还停在第 6 步（失败 / 中途退出）才恢复成「导出」。
    // 这里以前无条件写 origText，结果导出完按钮还挂着「导出」（修）。
    $('btnNext').textContent = curStep === TOTAL_STEPS ? origText : '下一步';
    setTimeout(() => {
      const p = $('prog'), t = $('progText');
      if (p) { p.classList.add('hide'); p.classList.remove('indet'); p.querySelector('i').style.width = '0'; }
      if (t) t.classList.add('hide');
    }, 700);
  }
}

// 导出成功后回到第 1 步，右上角浮层报一句，几秒后淡出
function showDone(d) {
  const el = $('doneCard');
  const ok = !d.verify || d.verify.ok;
  const card = el.querySelector('.toast-card');
  if (card) card.classList.toggle('err', !ok);
  const path = String(d.path || '');
  const file = path.split(/[\\/]/).pop() || path;
  toastPath = path;
  // 规则与简繁原来各占一行，五行小字叠在一起像日志；并成一行。
  // 简繁那一项带上「简繁」两个字 —— 只说「简→繁 1,258 处」看不出这是哪个功能。
  const extras = [];
  if (d.rule) extras.push(`规则 ${d.rule.条数} 条 · 命中 ${d.rule.命中} 处`);
  if (d.zh) extras.push(`简繁 ${d.zh.模式 === 's2t' ? '简→繁' : '繁→简'} · ${(d.zh.字 + d.zh.词).toLocaleString()} 处`);
  $('doneBox').innerHTML =
    `<div class="toast-tt">导出完成` +
      (d.verify ? `<span class="vbadge ${ok ? 'ok' : 'err'}">${ok ? '检查通过' : `${d.verify.failed || 1} 处问题`}</span>` : '') +
    `</div>` +
    `<div class="toast-file" title="${esc(path)}">${esc(file)}</div>` +
    `<div class="toast-meta">${d.vols} 卷 ${d.chs} 章 · ${fmtBytes(d.size)}</div>` +
    (d.renamed ? `<div class="toast-note">有同名文件，这次存成了 ${esc(file)}</div>` : '') +
    (extras.length ? `<div class="toast-note">${esc(extras.join(' · '))}</div>` : '') +
    (d.verify ? `<div class="toast-note">成品检查 ${ok ? '通过' : `有 ${d.verify.failed || 1} 处问题`} · 已记入历史记录</div>` : '') +
    (path ? `<div class="toast-acts"><button class="btn sm ghost" id="toastOpen" type="button">打开位置</button></div>` : '');
  clearTimeout(toastTimer); clearTimeout(toastHideTimer);
  el.classList.remove('hide', 'out');
  void el.offsetWidth;          // 先落一帧，重新出现时才有淡入
  el.classList.add('on');
  toastTimer = setTimeout(hideToast, 6200);
}

function hideToast() {
  const el = $('doneCard');
  if (!el || el.classList.contains('hide')) return;
  clearTimeout(toastTimer);
  el.classList.remove('on');
  el.classList.add('out');
  clearTimeout(toastHideTimer);
  toastHideTimer = setTimeout(() => {
    el.classList.add('hide');
    el.classList.remove('out');
  }, 320);
}

// 鼠标停在上面就先别消失，移开再给 2.6 秒
on('doneCard', 'mouseenter', () => clearTimeout(toastTimer));
on('doneCard', 'mouseleave', () => {
  clearTimeout(toastTimer);
  toastTimer = setTimeout(hideToast, 2600);
});
on('doneCard', 'click', async (e) => {
  if (e.target.closest('#toastClose')) { hideToast(); return; }
  if (!e.target.closest('#toastOpen')) return;
  try {
    const r = await api('/api/reveal', { method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ path: toastPath }) });
    if (r.mode === 'dir') alert('原文件已不在原位置，已为你打开它原来的文件夹。');
  } catch (err) { alert('无法打开：' + err.message); }
});

