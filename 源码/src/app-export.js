/* ============================================================================
 * 第 6 步：导出 + 历史记录
 *
 * 由 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 1831–1875 + 2583–2765 行（原文件已移到 _拆分前备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------- 导出 ----------
document.querySelectorAll('input[name=fmt]').forEach((r) => {
  r.addEventListener('change', () => {
    S.fmt = r.value;
    updateExportHint();
    // 设置抽屉里的「默认格式」跟着走（第 5 步改了，下一次导出时也会存成默认）
    document.querySelectorAll('input[name=setFmt]').forEach((x) => { x.checked = x.value === S.fmt; });
  });
});
function updateExportHint() {
  const map = {
    // Kindle 早就不直接认 EPUB 了（要经 send-to-kindle 转），别把话说满
    epub: '通用格式：多看、Apple Books、微信读书都能直接看；Kindle 请选 AZW3。',
    azw3: 'Kindle 自己的格式，老款 Kindle 和 Kindle App 都能看。',
    kfx: 'Kindle 现在用的新格式，排版最接近纸质书。较老的 Kindle 可能不认。',
  };
  $('fmtHint').textContent = map[S.fmt] || '';
  let chs = 0;
  for (const v of S.vols) chs += v.chapters.length;
  const t = ($('title').value || S.fileName.replace(/\.txt$/i, '') || '未命名');
  if ($('exTitle')) {
    $('exTitle').textContent = chs ? t : '—';
    $('exMeta').textContent = chs
      ? [$('author').value, `${S.vols.length} 卷 ${chs.toLocaleString()} 章`].filter(Boolean).join(' · ') : '';
    $('exFile').textContent = chs ? `文件名　${t}.${S.fmt}` : '';
    // 导出前把排版参数收成一行，最后一屏也能确认（不用退回第 5 步）
    const sum = $('exSum');
    if (sum) {
      if (!chs) sum.textContent = '';
      else {
        const pre = document.querySelector('input[name=typoPreset]:checked');
        const bits = [pre ? pre.value : '标准',
          `字号 ${$('tFontSizeV').textContent}`, `行高 ${$('tLineHeightV').textContent}`];
        const fn = $('fpName') ? $('fpName').textContent.trim() : '';
        if (fn) bits.push(fn);
        if ($('optTocPage').checked) bits.push('正文目录页');
        if ($('optChapterNav').checked) bits.push('章顶导航');
        sum.textContent = '排版　' + bits.join(' · ');
      }
    }
    const cov = $('exCover');
    if (S.coverUrl) {
      cov.style.backgroundImage = `url("${S.coverUrl}")`;
      cov.textContent = '';
      cov.classList.remove('empty');
    } else {
      cov.style.backgroundImage = '';
      cov.classList.add('empty');
      cov.innerHTML = '<span class="exglyph">书</span><span class="exchint">还没有封面</span>'
        + '<button class="btn sm" type="button" data-go-step="4">去第 4 步生成</button>';
    }
  }
  const eh = $('exportHint');
  if (chs) {
    eh.textContent = `将导出 ${S.vols.length} 卷 ${chs.toLocaleString()} 章。`;
    eh.classList.remove('hide');
  } else {
    eh.textContent = '';
    eh.classList.add('hide');
  }
}

on('title', 'input',  updateExportHint);
on('author', 'input',  () => { if (S.vols.length && curStep === 3) renderIssues(); });
// 没有封面时，封面卡里那个「去第 4 步生成」按钮。
// 封面内容会随有没有封面包重建（innerHTML 被换掉），所以用事件代理挂在容器上。
on('exCover', 'click', (e) => {
  const b = e.target.closest('[data-go-step]');
  if (b) gotoStep(Number(b.dataset.goStep));
});

on('btnResetOut', 'click',  () => {
  $('outDir').value = S.defaultOutDir || S.outDir;
});

// ── 以下是原 app.js 第 2583–2765 行 ──
// ---------- 历史记录 ----------
// T5：每条记录多了两样东西 —— 成品检查结论（verify）与书籍元数据（meta）。
// 明细全文在配置目录 reports\<id>.json，点「检查结果」现取现渲染，不塞进列表。
const VITEM_CN = {
  '压缩包': '文件完整', 'mimetype': '文件类型', 'container': '书籍入口', 'OPF': '书籍信息',
  'manifest': '文件清单', 'spine': '阅读顺序', 'nav': '目录', 'NCX': '旧设备目录',
  '目录一致性': '目录条数', '正文 XHTML': '正文格式', 'CSS': '样式', '图片': '插图',
  '字体': '内嵌字体', '封面': '封面', '章节数': '章节数',
};
function vName(k) { return VITEM_CN[k] || k || '检查'; }
function vPlain(k, s) {
  s = String(s || '');
  if (k === '封面') return '没有封面图，书架上会显示空白封面，不影响阅读。';
  if (k === 'NCX') return '老阅读器可能看不到目录，新设备不受影响。';
  if (k === 'OPF' && /^缺/.test(s)) return '书名或作者没填全，不影响阅读。';
  return s || '这一项没通过。';
}
function vTagOf(x) {
  const v = x.verify;
  if (!v) return '<span class="vbadge none">未检查</span>';
  const bad = Number(v.failed) || 0;
  return v.ok
    ? `<span class="vbadge ok" title="${esc(v.summary || '')}">检查通过</span>`
    : `<span class="vbadge err" title="${esc(v.summary || '')}">${bad || 1} 处问题</span>`;
}
function renderReport(d) {
  d = d || {};
  // 图标一律用线性 SVG（原来是 ✓ / ! 两个字符，字重和基线跟着字体跑）
  const ICON_OK = '<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>';
  const ICON_BAD = '<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M12 7v6M12 16.6v.4"/></svg>';
  const items = Array.isArray(d.检查) ? d.检查 : [];
  const probs = Array.isArray(d.问题) ? d.问题 : [];
  const pass = items.filter((x) => x.结果 === 'pass');
  const warn = items.filter((x) => x.结果 === 'warn');
  const fail = items.filter((x) => x.结果 === 'fail');
  const ok = d.ok !== false;
  const nBad = (fail.length + probs.filter((p) => p.级 === 'fail').length) || (ok ? 0 : 1);
  const sub = ok
    ? (warn.length ? `可以正常阅读，有 ${warn.length} 处提醒。` : '文件、目录、正文都没问题。')
    : `有 ${nBad} 处问题，可能会影响阅读。`;
  const need = probs.length
    ? probs.map((p) => {
        const cls = p.类 || '';
        const txt = cls === '封面' ? vPlain('封面', p.说明) : (p.说明 || '');
        return `<div class="ritem ${p.级 === 'fail' ? 'bad' : 'warn'}">` +
          `<span class="rk">${p.级 === 'fail' ? '错误' : '提醒'}</span>` +
          `<span class="rv">${cls ? esc(cls) + '：' : ''}${esc(txt)}` +
          `${p.位置 ? '（' + esc(p.位置) + '）' : ''}</span></div>`;
      }).join('')
    : [...warn, ...fail].map((c) => `<div class="ritem ${c.结果 === 'fail' ? 'bad' : 'warn'}">` +
        `<span class="rk">${esc(vName(c.项))}</span>` +
        `<span class="rv">${esc(vPlain(c.项, c.说明))}</span></div>`).join('');
  const passList = pass.map((c) => `<span class="rp">${ICON_OK}${esc(vName(c.项))}</span>`).join('');
  const raw = EC ? EC.reportText(d, {}) : JSON.stringify(d, null, 2);
  return `<div class="rep">
    <div class="rephead ${ok ? 'ok' : 'err'}">
      <div class="ic">${ok ? ICON_OK : ICON_BAD}</div>
      <div><div class="tt">${ok ? '成品检查通过' : '成品检查没通过'}</div><div class="ss">${sub}</div></div>
      <div class="st">${pass.length} 项通过${warn.length ? ` · ${warn.length} 项提醒` : ''}${fail.length ? ` · ${fail.length} 项问题` : ''}</div>
    </div>
    ${need ? `<div class="repsec"><div class="sh">需要注意</div>${need}</div>` : ''}
    ${pass.length ? `<div class="repsec"><details><summary>通过的项目（${pass.length}）</summary>
      <div class="rpass">${passList}</div></details></div>` : ''}
    <div class="repsec"><details><summary>技术详情</summary><pre class="repraw">${esc(raw)}</pre></details></div>
  </div>`;
}
function metaLineOf(x) {
  const m = x.meta;
  if (!m) return '';
  const bits = [];
  // 每项都带名字：以前出版社、分类是裸值，历史里单独一行「修仙」像条脏数据
  if (m.translator) bits.push('译者 ' + m.translator);
  if (m.publisher) bits.push('出版 ' + m.publisher);
  if (m.isbn) bits.push('ISBN ' + m.isbn);
  if (Array.isArray(m.subjects) && m.subjects.length) bits.push('分类 ' + m.subjects.join('/'));
  if (m.language && m.language !== 'zh-CN') bits.push('语言 ' + m.language);
  return bits.length ? `<div class="meta">${esc(bits.join(' · '))}</div>` : '';
}

async function loadHistory() {
  try {
    const r = await api('/api/history');
    const items = r.items || [];
    $('histEmpty').classList.toggle('hide', items.length > 0);
    $('hist').innerHTML = items.map((x) => {
      const path = String(x.path || '');
      const fname = path.split(/[\\/]/).pop() || path;
      const fmt = x.fmt ? String(x.fmt).toUpperCase() : '';
      return `
      <div class="hitem ${x.exists ? '' : 'gone'}">
        <div class="info">
          <div class="name">${esc(x.title)}${x.author ? `<span class="au">${esc(x.author)}</span>` : ''}${vTagOf(x)}</div>
          <div class="meta">${fmtTime(x.time)}${fmt ? ' · ' + esc(fmt) : ''} · ${x.volumes || 0} 卷 ${x.chapters || 0} 章 · ${fmtBytes(x.size || 0)}</div>
          ${metaLineOf(x)}
          <div class="fname" title="${esc(path)}">${esc(fname)}</div>
        </div>
        <div class="hacts">
          ${x.exists ? '' : '<span class="badge gone">文件已不在</span>'}
          ${x.verify && x.verify.report ? `<button class="btn sm ghost" aria-expanded="false" aria-controls="rep-${esc(x.id)}" data-rep="${esc(x.id)}">检查结果</button>` : ''}
          <button class="btn sm" data-reveal="${esc(path)}">打开位置</button>
          <button class="btn sm ghost" data-del="${esc(x.id)}">删除</button>
        </div>
        <div class="repbox hide" id="rep-${esc(x.id)}"></div>
      </div>`;
    }).join('');
  } catch (err) {
    $('hist').innerHTML = `<div class="note err">读取历史失败：${esc(err.message)}</div>`;
  }
}

on('hist', 'click',  async (e) => {
  const t = e.target.closest('button');
  if (!t) return;
  if (t.dataset.rep) {
    const box = $('rep-' + t.dataset.rep);
    if (!box) return;
    // 已展开就收起，不再请求
    if (!box.classList.contains('hide')) {
      box.classList.add('hide'); box.innerHTML = ''; t.textContent = '检查结果';
      t.setAttribute('aria-expanded', 'false');
      return;
    }
    t.disabled = true;
    try {
      const r = await api('/api/report?id=' + encodeURIComponent(t.dataset.rep));
      box.innerHTML = renderReport(r.detail || {});
    } catch (err) {
      box.innerHTML = `<div class="note err">${esc(err.message)}</div>`;
    } finally {
      box.classList.remove('hide');
      t.setAttribute('aria-expanded', 'true');
      t.textContent = '收起结果';
      t.disabled = false;
    }
  } else if (t.dataset.reveal) {
    try {
      const r = await api('/api/reveal', { method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ path: t.dataset.reveal }) });
      if (r.mode === 'dir') {
        alert('原文件已不在原位置，已为你打开它原来的文件夹。');
      }
    } catch (err) {
      alert('无法打开：' + err.message);
    }
  } else if (t.dataset.del) {
    try {
      await api('/api/history?id=' + encodeURIComponent(t.dataset.del), { method: 'DELETE' });
      loadHistory();
    } catch (err) { alert(err.message); }
  }
});
on('btnRefreshHist', 'click',  loadHistory);
on('btnOpenOut', 'click',  async () => {
  try { await api('/api/reveal', { method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ path: ($('outDir').value || S.outDir) + '\\' }) }); } catch {}
});
// 「清除失效记录」：先核对输出文件夹（文件可能被移动或改名），
// 能找回的修正路径，确实不存在的才删除。
on('btnClearGone', 'click',  async () => {
  const btn = $('btnClearGone');
  const orig = btn.textContent;
  btn.disabled = true;
  btn.textContent = '核对中…';
  try {
    let fixed = 0, gone = 0;
    if (await inTauri()) {
      const r = await api('/api/recheck');
      fixed = r.fixed; gone = r.gone;
    }
    // 再取一次核对后的列表
    const r2 = await api('/api/history');
    const dead = (r2.items || []).filter((x) => !x.exists);
    for (const x of dead) {
      await api('/api/history?id=' + encodeURIComponent(x.id), { method: 'DELETE' });
    }
    await loadHistory();
    const msg = [];
    if (fixed) msg.push(`有 <b>${fixed}</b> 条记录的文件被挪过位置，已经找回来了`);
    if (dead.length) msg.push(`清掉了 <b>${dead.length}</b> 条失效记录`);
    note('histNote', msg.length ? msg.join('，') + '。' : '没有失效记录，不用清。', msg.length ? 'ok' : '');
  } catch (err) {
    note('histNote', '操作失败：' + esc(err.message), 'err');
  } finally {
    btn.disabled = false;
    btn.textContent = orig;
  }
});
