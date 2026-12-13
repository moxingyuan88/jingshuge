/* ============================================================================
 * 第 3 步：列表 / 并排逐行复核
 *
 * 由 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 908–1268 行（原文件已移到 _拆分前备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------- 第 3 步：并排复核 ----------
// 左：分类 + 计数；中：原文逐行（清掉的划线 + 红底）；右：这一段处理完的样子。
// 勾选还是 S.rowState 那一份状态，两种看法随时切，导出结果完全一样。
// 一屏固定 200 行：真书里有 29 万行的（《重塑千禧年代》），整本铺出来会把界面拖死。
const SPLIT_SPAN = 200;
const KIND_NAME = {
  ad: '疑似广告', sep: '分隔线', head: '重复标题',
  skip: '像标题没收录', typo: '编号不连续',
};

// 第 3 步只有「对照」（三栏）这一种看法；列表视图的 DOM 与渲染已删除。
// split=false 只给 EPUB 用：没有可清理的行时把三栏整块收起来。
function syncIssueChrome(split) {
  if ($('issueLead')) $('issueLead').classList.toggle('hide', split);
  if ($('issueSplit')) $('issueSplit').classList.toggle('hide', !split);
  if ($('splitBar')) $('splitBar').classList.toggle('hide', !split);
  if (!split) {
    for (const id of ['splitNav', 'splitSrc', 'splitOut', 'splitBar']) {
      if ($(id)) $(id).innerHTML = '';
    }
  }
}

function splitCats() {
  return (S.issueItems || []).filter((item) => item.rows && item.rows.length).map((item) => ({
    ...item, id: item.key,
    short: item.key === 'joinHeaders' ? '段落合并' : item.short,
  }));
}

function focusIssue(line) {
  S.splitFocus = line;
  S.splitAt = Math.max(1, line - 4);
  S.splitScroll = 0;
}

function renderSplit() {
  if (!$('issueSplit')) return;
  const cats = splitCats();
  const nav = $('splitNav'), src = $('splitSrc'), out = $('splitOut'), bar = $('splitBar');
  if (!cats.length) {
    bar.innerHTML = '';
    nav.innerHTML = '';
    src.innerHTML = '<div class="pnone" style="padding:10px 12px">这本书没有可逐行复核的行。</div>';
    out.innerHTML = '';
    if ($('splitRange')) $('splitRange').textContent = '原文';
    if ($('splitOutHead')) $('splitOutHead').textContent = '处理后';
    return;
  }
  let picked = false;
  if (!cats.some((c) => c.id === S.splitCat)) { S.splitCat = cats[0].id; picked = true; }
  const cat = cats.find((c) => c.id === S.splitCat);
  // 第一次落到某一类时，直接跳到这一类的第一处（以前是切换看法时做的；
  // 删掉开关后，进第 3 步就得自己跳，否则停在全书第 1 行、看着像没内容）
  if (picked) focusIssue(cat.rows[0].line);
  const total = S.lines.length || 1;
  if (!S.splitAt || S.splitAt > total) S.splitAt = 1;
  const from = S.splitAt;
  const to = Math.min(total, from + SPLIT_SPAN - 1);

  // 左栏（底部带翻页按钮：分类少的时候这里空着一大片，正好放）
  // 说明类的问题（章末注 / 重复章 / 诗词 / 空标题）没有逐行内容，删掉列表后
  // 在底部用一行字交代，别让用户以为这些项消失了。
  const noteItems = (S.issueItems || []).filter((it) => (!it.rows || !it.rows.length) && it.count !== '');
  const noteHtml = noteItems.length
    ? `<div class="snavnote">另有 ${noteItems.map((n) => `${esc(n.short)} ${esc(String(n.count))}`).join(' · ')}</div>`
    : '';
  nav.innerHTML = '<div class="snavtitle">问题分类</div>' + cats.map((c) =>
    `<button type="button" class="si${c.id === cat.id ? ' on' : ''}" data-id="${c.id}" title="${esc(c.title)}">`
    + `<span class="dot ${c.lv}"></span><span class="nm">${esc(c.short)}</span>`
    + `<span class="ct">${esc(String(c.rows.length))}</span></button>`).join('')
    + noteHtml
    + (total > SPLIT_SPAN ? `<div class="snavfoot">浏览原文
      <button type="button" data-seg="-1" id="splitPrevSeg" ${from === 1 ? 'disabled' : ''}>↑ 上翻 ${SPLIT_SPAN} 行</button>
      <button type="button" data-seg="1" id="splitNextSeg" ${to === total ? 'disabled' : ''}>↓ 下翻 ${SPLIT_SPAN} 行</button></div>` : '');

  const cleanCount = cat.rows.filter((row) => rowClean(row)).length;
  const mixed = cleanCount > 0 && cleanCount < cat.rows.length;
  bar.innerHTML = `<span class="cat-summary"><strong>${esc(cat.short)}</strong>清除 ${cleanCount} · 保留 ${cat.rows.length - cleanCount}</span>`
    + (cat.key ? choiceHtml(cat.key, cleanCount > 0, mixed) : '')
    + `<span class="spacer"></span>`
    + `<label class="sgo">跳到第 <input type="number" id="splitGo" min="1" max="${total}" `
    + `step="1" value="${from}"> 行</label>`
    + `<button class="btn sm ghost" id="splitGoBtn" type="button">跳转</button>`;

  // 中栏：原文逐行，只渲染这一屏
  const byLine = new Map();
  for (const r of (S.snap ? S.snap.all : [])) byLine.set(r.line, r);
  const onCat = new Set(cat.rows.map((r) => r.line));
  let inWin = 0;
  for (const l of onCat) if (l >= from && l <= to) inWin++;
  const parts = [];
  for (let i = from; i <= to; i++) {
    const s = (S.lines[i - 1] || '').trim();
    if (!s) continue;                       // 空行不占屏（行号照旧连续）
    const t = s.length > 300 ? s.slice(0, 300) + '…' : s;
    const r = byLine.get(i);
    if (!r) {
      parts.push(`<div class="sline"><span class="ln">${i}</span><span class="tx">${esc(t)}</span></div>`);
      continue;
    }
    const clean = rowClean(r);
    const hit = onCat.has(i);
    const isAd = r.kind === 'ad';
    const tip = hit
      ? (clean ? '这一行会清掉，点一下改成保留' : '这一行会留着，点一下改成清除')
      : `也在「${KIND_NAME[r.kind] || '问题项'}」里`;
    parts.push(`<div class="sline ${clean ? 'clean' : 'keep'} ${hit ? 'hit mark' : 'other'}${hit && i === S.splitFocus ? ' current' : ''}" `
      + `data-line="${i}" title="${esc(tip)}">`
      + `<span class="ln">${i}</span><span class="tx">${esc(t)}</span>`
      + (hit ? '<div class="line-actions"><button type="button" class="line-toggle" title="' + esc(tip) + '">' + (clean ? '清除' : '保留') + '</button>' : '')
      + (hit && isAd && r.rule ? `<span class="srule" title="命中规则：${esc(r.rule)}">${esc(r.rule)}</span>` : '')
      + (hit && isAd ? `<button type="button" class="skeep" data-allow="${i}" `
        + `title="这一行以后都当正文，不当广告">以后都保留</button>` : '')
      + (hit ? '</div>' : '')
      + `</div>`);
  }
  src.innerHTML = parts.join('') || '<div class="pnone" style="padding:10px 12px">这一屏没有正文。</div>';

  // 右栏：这一屏盖到的章，按段排出来（合并与切章一眼能看出来）
  const inRange = chaptersInRange(from, to);
  out.innerHTML = inRange.length ? inRange.map(({ vol, c }) => {
    const head = c.unnumbered
      ? (c.text || c.raw || '（无标题）')
      : `第 ${c.num} 章${c.text ? ' · ' + c.text : ''}`;
    const paras = c.paras || [];
    const MAXP = 60;
    const body = paras.slice(0, MAXP).map((p) =>
      /^[\uE100][0-9]+[\uE101]$/.test(p)
        ? '<p class="illus">〔插图〕</p>'
        : `<p>${esc(p)}</p>`).join('');
    const more = paras.length > MAXP
      ? `<div class="omore">…这一章还有 ${paras.length - MAXP} 段，往下翻或看成品</div>` : '';
    return `<div class="ochap"><div class="oht">${esc(head)}`
      + (vol ? `<span class="ohv">${esc(vol)}</span>` : '')
      + `</div>${body || '<p class="omore">这一章没有正文</p>'}${more}</div>`;
  }).join('') : '<div class="pnone" style="padding:10px 12px">这一屏还没有成章的内容。</div>';

  if ($('splitRange')) {
    $('splitRange').textContent =
      `原文 ${from.toLocaleString()}–${to.toLocaleString()}`
      + ` · 本屏 ${inWin} 处` + (S.splitFocus ? ` · 定位 ${S.splitFocus.toLocaleString()}` : '');
  }
  if ($('splitOutHead')) {
    $('splitOutHead').textContent = `处理后${inRange.length ? ` · ${inRange.length} 章` : ''}`;
  }
  src.scrollTop = S.splitScroll || 0;
  const current = src.querySelector('.current');
  if (current && !S.splitScroll) {
    const delta = current.getBoundingClientRect().top - src.getBoundingClientRect().top;
    if (delta > src.clientHeight * 0.5) src.scrollTop = delta - src.clientHeight * 0.3;
  }
}

// 章标题在源文件里的行号（engine 存的是 0 基）→ 找出这一屏盖到的章。
// 拆出来的特殊章（简介 / 番外）可能没有 line，就并进前一段，不单独定位。
function chaptersInRange(from, to) {
  const all = [];
  for (const v of (S.vols || [])) {
    for (const c of (v.chapters || [])) all.push({ vol: v.name || '', c, at: null });
  }
  let at = null;
  for (const x of all) {
    if (typeof x.c.line === 'number') at = x.c.line + 1;
    x.at = at;
  }
  const out = [];
  const total = S.lines.length;
  for (let i = 0; i < all.length; i++) {
    const start = all[i].at;
    if (start == null) continue;
    let end = total;
    for (let j = i + 1; j < all.length; j++) {
      if (all[j].at != null) { end = Math.max(start, all[j].at - 1); break; }
    }
    if (end >= from && start <= to) out.push(all[i]);
  }
  return out;
}

// 逐行改：和列表里的按钮走同一条路（手动状态与该项默认相同就不记）
function toggleLine(line) {
  const row = (S.snap ? S.snap.all : []).find((x) => x.line === line);
  if (!row) return;
  S.splitFocus = line;
  const want = !rowClean(row);
  if (want === !!S.opts[row.key]) S.rowState.delete(line);
  else S.rowState.set(line, want);
  if ($('splitSrc')) S.splitScroll = $('splitSrc').scrollTop;
  refreshAfterClean();
}

// 改整项的清理选项 → 重新解析
function onOptChange(e) {
  const r = e.target.closest('input[type=radio][name^="opt-"]');
  if (!r) return;
  const key = r.name.replace(/^opt-/, '');
  S.opts[key] = r.value === '1';
  // 整项都改了，之前单独调过的行跟着回到这一项的新默认
  for (const row of (S.snap ? S.snap.all : [])) {
    if (row.key === key) S.rowState.delete(row.line);
  }
  refreshAfterClean();
}
on('splitBar',   'change',  onOptChange);   // 并排视图顶部那组单选

// ---------- 并排视图的交互 ----------
// 删掉「列表 / 对照」开关：第 3 步只有并排这一种看法，这里不再有切换处理器。

// 左栏换分类 → 落在这一类的第一处；底部的翻页按钮也走这里（内容是重渲染的，靠事件代理）
on('splitNav', 'click',  (e) => {
  const seg = e.target.closest('[data-seg]');
  if (seg) { splitSeg(Number(seg.dataset.seg)); return; }
  const n = e.target.closest('.si');
  if (!n) return;
  S.splitCat = n.dataset.id;
  const cat = splitCats().find((c) => c.id === S.splitCat);
  focusIssue(cat.rows[0].line);
  renderSplit();
});

// 点中间的行 = 点列表里的按钮
on('splitSrc', 'click',  (e) => {
  // 「以后都保留」：按钮在行里面，必须先于整行点击处理
  const keep = e.target.closest('button[data-allow]');
  if (keep) {
    e.stopPropagation();
    const raw = (S.lines[Number(keep.dataset.allow) - 1] || '').trim();
    if (typeof allowAdLine === 'function') allowAdLine(raw);
    return;
  }
  const ln = e.target.closest('.sline.hit[data-line]');
  if (!ln) return;
  toggleLine(Number(ln.dataset.line));
});
// 记住滚动位置：勾选一次会整体重渲染，不记就跳回顶部
on('splitSrc', 'scroll',  () => {
  if ($('splitSrc')) S.splitScroll = $('splitSrc').scrollTop;
});

// 一屏一屏翻
function splitSeg(dir) {
  const total = S.lines.length || 1;
  const maxAt = Math.max(1, total - SPLIT_SPAN + 1);
  S.splitFocus = 0;
  S.splitAt = Math.min(maxAt, Math.max(1, S.splitAt + dir * SPLIT_SPAN));
  S.splitScroll = 0;
  renderSplit();
}
function splitHit(dir) {
  const cat = splitCats().find((item) => item.id === S.splitCat);
  if (!cat || !cat.rows.length) return;
  const lines = cat.rows.map((row) => row.line).sort((left, right) => left - right);
  const anchor = S.splitFocus || S.splitAt;
  const next = dir > 0 ? lines.find((line) => line >= anchor + (S.splitFocus ? 1 : 0)) ?? lines[0]
    : lines.findLast((line) => line < anchor) ?? lines[lines.length - 1];
  focusIssue(next);
  renderSplit();
}
on('splitPrevHit', 'click',  () => splitHit(-1));
on('splitNextHit', 'click',  () => splitHit(1));

// 跳到第 N 行（大书 29 万行，靠翻屏翻不过来；这个输入框是必要的）
on('splitBar', 'click',  (e) => {
  if (e.target.id !== 'splitGoBtn') return;
  const el = $('splitGo');
  const v = Number(el && el.value);
  if (!Number.isFinite(v) || v < 1) return;
  S.splitFocus = 0;
  const maxAt = S.lines.length || 1;
  S.splitAt = Math.min(maxAt, Math.floor(v));
  S.splitScroll = 0;
  renderSplit();
});
on('splitBar', 'keydown',  (e) => {
  if (e.target.id === 'splitGo' && e.key === 'Enter') {
    e.preventDefault();
    if ($('splitGoBtn')) $('splitGoBtn').click();
  }
});

// 清理页的刷新走防抖：连续勾十几行时只在停手后算一次，
// 不然每点一下都是一次全量 parse + 五张表重画。80ms 内连点会被合并。
// 注意：防抖只合并连点，**不减少单次成本** —— 29 万行的书单次 refreshNow 实测约 5 秒（见 reparse 的注释）。
let refreshTimer = 0;
function refreshAfterClean() {
  clearTimeout(refreshTimer);
  refreshTimer = setTimeout(refreshNow, 80);
}

function refreshNow() {
  // 勾选不改 S.lines，所以样本不必重扫（见 reparse 的注释）
  reparse({ samples: false });
  const { chs, avg } = chapterStats();
  renderIssueList(chs, avg);
  renderCheck();
  renderVolTable();
  renderChapters();
  scheduleSave();
}

// 整项的清理 / 保留 单选
// 文案跟着逐行按钮走：那边写「清除 / 保留」，这里就不能再叫「清理掉」
function choiceHtml(key, checked, mixed) {
  return `<div class="choice"><span class="lb">本类全部</span>`
    + `<label><input type="radio" name="opt-${key}" value="1"${!mixed && checked ? ' checked' : ''}>`
    + `<span>清除</span></label>`
    + `<label><input type="radio" name="opt-${key}" value="0"${mixed || checked ? '' : ' checked'}>`
    + `<span>保留</span></label></div>`;
}


function renderChapters() {
  // 只是「意思一下」：每卷列头几章 + 最后一章，中间用省略行带过。
  // 全书目录在第 2 步的分卷表和导出的电子书里看。
  // 4/1 → 8/1，把左栏那片空白填上（仍远少于 e2e 的 40 行上限）。
  const HEAD = 8, TAIL = 1;
  const rows = [];
  let total = 0;
  for (const v of S.vols) {
    const chs = v.chapters;
    total += chs.length;
    if (!chs.length) continue;
    const vname = v.name || '';
    const emit = (c) => {
      const n = c.unnumbered || !c.num ? '—' : String(c.num).padStart(3, '0');
      const len = c.paras ? c.paras.reduce((a, p) => a + p.length, 0) : 0;
      rows.push(`<tr><td class="num">${esc(n)}</td><td class="vol">${esc(vname)}</td>` +
        `<td>${esc(c.text || c.raw || '')}</td><td>${len.toLocaleString()}</td></tr>`);
    };
    if (chs.length <= HEAD + TAIL) {
      chs.forEach(emit);
    } else {
      chs.slice(0, HEAD).forEach(emit);
      rows.push(`<tr><td colspan="4" style="text-align:center;color:var(--ink-3);padding:8px 0">` +
        `⋯ 中间省略 ${(chs.length - HEAD - TAIL).toLocaleString()} 章 ⋯</td></tr>`);
      chs.slice(-TAIL).forEach(emit);
    }
  }
  $('chBody').innerHTML = rows.join('');
  const cc = $('chCount');
  if (cc) cc.textContent = `共 ${S.vols.length} 卷 ${total.toLocaleString()} 章`;
  note('chNote', `每卷只列开头几章和最后一章，中间省略；导出仍是全书。`);
}
