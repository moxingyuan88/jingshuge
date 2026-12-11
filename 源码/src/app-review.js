/* ============================================================================
 * 第 3 步：列表 / 并排逐行复核（T10）
 *
 * T16 · 把 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 908–1268 行（原文件已移到 _拆分前备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------- 第 3 步：并排复核（T10）----------
// 左：分类 + 计数；中：原文逐行（清掉的划线 + 红底）；右：这一段处理完的样子。
// 勾选还是 S.rowState 那一份状态，两种看法随时切，导出结果完全一样。
// 一屏固定 200 行：真书里有 29 万行的（《重塑千禧年代》），整本铺出来会把界面拖死。
const SPLIT_SPAN = 200;
const KIND_NAME = {
  ad: '疑似广告', sep: '分隔线', head: '重复标题',
  skip: '像标题没收录', typo: '编号不连续',
};

function syncIssueChrome(split) {
  // 第 3 步现在恒为并排，列表那套 DOM 一直藏着
  if ($('issueTabs')) $('issueTabs').classList.toggle('hide', split);
  // 并排时那句「上面选一项…」是重复的，收起来给三栏多留 30px
  if ($('issueLead')) $('issueLead').classList.toggle('hide', split);
  if ($('issuePanel')) $('issuePanel').classList.toggle('hide', split);
  if ($('issueSplit')) $('issueSplit').classList.toggle('hide', !split);
  if ($('splitBar')) $('splitBar').classList.toggle('hide', !split);
  if (!split) {
    // 只清动态内容，别动三栏的外壳 —— 表头里的上下按钮是在载入时一次性绑好事件的，
    // 连壳一起清掉，切回来按钮就没反应了（第一次验证就栽在这）。
    for (const id of ['splitNav', 'splitSrc', 'splitOut', 'splitBar']) {
      if ($(id)) $(id).innerHTML = '';
    }
  }
}

// 按设计要求删掉「列表」，第 3 步只剩「对照」（三栏）。
// setIssueView / 视图开关一并删掉；S.issueView 恒为 'split'，
// 列表那套渲染代码还在（renderIssuePanel / issueTabs），只是永远不显示。

function firstHitAt(rows) {
  let min = Infinity;
  for (const r of rows) if (r.line < min) min = r.line;
  return Number.isFinite(min) ? Math.max(1, min - 4) : 1;
}

// 并排视图的左栏分类：只收「有行可复核」的项，另加一个「段落合并」。
// 说明类的问题（章末注 / 重复章 / 诗词 / 空标题）没有逐行内容，留在列表视图里看。
function splitCats() {
  const out = [];
  // 「段落合并」用的就是重复标题那批行（joinHeaders 打开时）。两个分类同时列出来，
  // 左栏会出现两行一模一样的 8 —— 只留「段落合并」那一行。
  const mergeRows = (S.opts.joinHeaders && S.snap) ? S.snap.heads.filter((r) => rowClean(r)) : [];
  (S.issueItems || []).forEach((it, i) => {
    if (!it.rows || !it.rows.length) return;
    if (it.key === 'joinHeaders' && mergeRows.length) return;
    out.push({ id: 'i' + i, short: it.short === '像标题没收录' ? '像标题' : it.short, lv: it.lv, rows: it.rows, key: it.key || '',
      title: it.title, desc: it.desc });
  });
  // 「段落合并」= 现在真的会被清掉（接回上一段）的重复标题。
  // 与「重复标题」是同一批行，但这里只看会合并的位置，计数跟着勾选实时变。
  if (mergeRows.length) {
    out.push({
      id: 'merge', short: '段落合并', lv: 'info', rows: mergeRows, key: 'joinHeaders',
      title: `有 ${mergeRows.length} 处重复标题会合并`,
      desc: '清掉后，断开的段落会接回去。',
    });
  }
  return out;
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
  if (picked && cat && cat.rows.length) S.splitAt = firstHitAt(cat.rows);
  const total = S.lines.length || 1;
  if (!S.splitAt || S.splitAt > total) S.splitAt = 1;
  const from = S.splitAt;
  const to = Math.min(total, from + SPLIT_SPAN - 1);

  // 左栏（底部带翻段按钮：分类少的时候这里空着一大片，正好放）
  // 说明类的问题（章末注 / 重复章 / 诗词 / 空标题）没有逐行内容，删掉列表后
  // 在底部用一行字交代，别让用户以为这些项消失了。
  const noteItems = (S.issueItems || []).filter((it) => (!it.rows || !it.rows.length) && it.count !== '');
  const noteHtml = noteItems.length
    ? `<div class="snavnote">另有 ${noteItems.map((n) => `${esc(n.short)} ${esc(String(n.count))}`).join(' · ')}</div>`
    : '';
  nav.innerHTML = cats.map((c) =>
    `<div class="si${c.id === cat.id ? ' on' : ''}" data-id="${c.id}" title="${esc(c.title)}">`
    + `<span class="dot ${c.lv}"></span><span class="nm">${esc(c.short)}</span>`
    + `<span class="ct">${esc(String(c.rows.length))}</span></div>`).join('')
    + noteHtml
    + `<div class="snavfoot">`
    + `<button type="button" data-seg="-1" id="splitPrevSeg">▲ 上一段</button>`
    + `<button type="button" data-seg="1" id="splitNextSeg">▼ 下一段</button></div>`;

  // 顶部：整项批量（和列表里那组单选是同一份）+ 跳行
  bar.innerHTML = (cat.key ? choiceHtml(cat.key, !!S.opts[cat.key]) : '')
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
    const tip = hit
      ? (clean ? '这一行会清掉，点一下改成保留' : '这一行会留着，点一下改成清除')
      : `也在「${KIND_NAME[r.kind] || '问题项'}」里`;
    parts.push(`<div class="sline ${clean ? 'clean' : 'keep'} ${hit ? 'hit mark' : 'other'}" `
      + `data-line="${i}" title="${esc(tip)}">`
      + `<span class="ln">${i}</span><span class="tx">${esc(t)}</span></div>`);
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
      `原文 · 第 ${from.toLocaleString()}–${to.toLocaleString()} 行 / 共 ${total.toLocaleString()} 行`
      + ` · 本屏 ${inWin} 处`;
  }
  if ($('splitOutHead')) {
    $('splitOutHead').textContent = `处理后${inRange.length ? ` · ${inRange.length} 章` : ''}`;
  }
  src.scrollTop = S.splitScroll || 0;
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
  const want = !rowClean(row);
  if (want === !!S.opts[row.key]) S.rowState.delete(line);
  else S.rowState.set(line, want);
  if (S.issueView === 'split' && $('splitSrc')) S.splitScroll = $('splitSrc').scrollTop;
  refreshAfterClean();
}

// 点标签切换
on('issueTabs', 'click',  (e) => {
  const t = e.target.closest('.itab');
  if (!t) return;
  S.issueTouched = true;
  curIssue = Number(t.dataset.i);
  document.querySelectorAll('#issueTabs .itab').forEach((x) =>
    x.classList.toggle('on', Number(x.dataset.i) === curIssue));
  renderIssuePanel();
});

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
on('issuePanel', 'change',  onOptChange);
on('splitBar',   'change',  onOptChange);   // 并排视图顶部那组单选是同一份

// 逐行按钮：点一下换一种处理方式，再点一下换回来
on('issuePanel', 'click',  (e) => {
  const b = e.target.closest('button[data-row]');
  if (!b) return;
  toggleLine(Number(b.dataset.row));
});

// ---------- 并排视图的交互（T10）----------
// 删掉「列表 / 对照」开关：第 3 步只有并排这一种看法，这里不再有切换处理器。

// 左栏换分类 → 落在这一类的第一处；底部的翻段按钮也走这里（内容是重渲染的，靠事件代理）
on('splitNav', 'click',  (e) => {
  const seg = e.target.closest('[data-seg]');
  if (seg) { splitSeg(Number(seg.dataset.seg)); return; }
  const n = e.target.closest('.si');
  if (!n) return;
  S.splitCat = n.dataset.id;
  const cat = splitCats().find((c) => c.id === S.splitCat);
  S.splitAt = cat && cat.rows.length ? firstHitAt(cat.rows) : 1;
  S.splitScroll = 0;
  renderSplit();
});

// 点中间的行 = 点列表里的按钮
on('splitSrc', 'click',  (e) => {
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
  S.splitAt = Math.min(maxAt, Math.max(1, S.splitAt + dir * SPLIT_SPAN));
  S.splitScroll = 0;
  renderSplit();
}
// 一处一处跳：跨过这一屏找下一个问题行，找不到就绕回第一处
function splitHit(dir) {
  const cat = splitCats().find((c) => c.id === S.splitCat);
  if (!cat || !cat.rows.length) return;
  const lines = cat.rows.map((r) => r.line).sort((a, b) => a - b);
  const end = S.splitAt + SPLIT_SPAN - 1;
  let at;
  if (dir > 0) at = lines.find((l) => l > end) ?? lines[0];
  else at = [...lines].reverse().find((l) => l < S.splitAt) ?? lines[lines.length - 1];
  S.splitAt = Math.max(1, at - 4);
  S.splitScroll = 0;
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
  const maxAt = Math.max(1, (S.lines.length || 1) - SPLIT_SPAN + 1);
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

// 清理页的刷新走防抖（审计 M7）：连续勾十几行时只在停手后算一次，
// 不然每点一下都是一次全量 parse + 五张表重画。80ms 内连点会被合并。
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
function choiceHtml(key, checked) {
  return `<div class="choice"><span class="lb">全部改成</span>`
    + `<label><input type="radio" name="opt-${key}" value="1"${checked ? ' checked' : ''}>`
    + `<span>清除</span></label>`
    + `<label><input type="radio" name="opt-${key}" value="0"${checked ? '' : ' checked'}>`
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

