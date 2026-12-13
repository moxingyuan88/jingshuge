/* ============================================================================
 * 第 2 步：分卷调整 + 解析重跑（reparse / parseOpts / freezeIssues）
 *
 * 由 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 2354–2582 行（原文件已移到 _拆分前备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------- 分卷调整（第 2 步）----------
// 自动分卷靠「编号回到 1」。有的书下一卷编号没重置（例如下一卷从 503 继续），
// 自动分卷就切不出来。这里允许用户手动指定任意一章作为卷首。
// 手动边界存在 S.manualBounds（源行号数组），重新 parse 时传给 volSpec。

// 自动分卷与卷名猜测的规则都在 bookflow.js（界面与命令行共用）。
function autoBounds() { return BF.autoBounds(S.lines, E); }

// 收集三类可清理项的原始行，供问题面板逐条列出。
// 引擎的 stats 只给计数，不给原文，所以这里自己扫一遍。
function collectSamples() {
  const ads = [], seps = [], heads = [];
  const seenTitles = new Map();   // 标题 → 上次出现的行号
  // 先在全书范围内建行频次 —— 引擎删广告时会用「同书重复 ≥3 次」这条判据，
  // 面板要跟引擎删的一模一样，就必须也带上 freq，否则会少列一截（用户看到
  // 「说清了 0 行广告，成品里却少了 12 行」）。
  const adFreq = S.adFreq || (E.buildAdFreq ? E.buildAdFreq(S.lines) : null);
  // 引擎按广告处理的行（parse 的 stats.adLines）：面板列的就是它，不多一条不少一条。
  // 以前面板自己用 isAdLine 扫一遍，和引擎有两处对不上：
  //   ① 「像标题、编号接不上」又被标成广告的行，引擎会删（走 adTake），面板却当标题跳过了 ——
  //      实测《重塑千禧年代》5 行「1秒记住顶点：。」，体检说删 205 行、面板只列 200 行；
  //   ② 夹在两条广告之间的水印残片，引擎会删，面板用 isAdLine 列不出来。
  // 有 adLines 就以它为准；没有（调用方没传 wantAdLines）才退回自己扫。
  const adSet = S.stats && S.stats.adLines ? new Set(S.stats.adLines) : null;
  for (let i = 0; i < S.lines.length; i++) {
    const s = S.lines[i].trim();
    if (!s) continue;
    if (E.isSep(s)) { seps.push({ line: i + 1, raw: s }); continue; }
    if (adSet && adSet.has(i + 1)) {
      // 全部列出，不再截断到 2000（计数与面板要对得上）；rule 给第 3 步显示「命中了哪条规则」
      const rule = E.adRule ? E.adRule(s, adFreq) : '';
      ads.push({ line: i + 1, raw: s, rule: rule || '夹在广告之间的水印残片' });
      continue;
    }
    // 章节标题先认（与引擎同口径）：标题不算广告，否则面板把它列成「疑似广告」而导出却留着
    // 页眉：与上一章标题全等（宽松书同样用宽松判定，否则一个页眉都找不到）
    const c = E.headCandidate(s, S.loose);
    if (c && !c.special) {
      const t = E.tidyText(c.title);
      if (seenTitles.has(t)) {
        heads.push({ line: i + 1, raw: s });
      }
      seenTitles.set(t, i + 1);
      continue;
    }
    if (!adSet) {
      // 兜底：引擎没给 adLines 时，复用引擎的整行广告判定（含频次判据）
      const isAd = E.isAdLine ? E.isAdLine(s, adFreq) : (E.AD_LINE && E.AD_LINE.test(s));
      if (isAd) {
        ads.push({ line: i + 1, raw: s, rule: E.adRule ? E.adRule(s, adFreq) : '' });
        continue;
      }
    }
  }
  S.adSamples = ads;
  S.sepSamples = seps;
  S.headerSamples = heads;
  S.adFreq = adFreq;      // 留给下一次重解析复用（行没变就不用再扫一遍全书）
}

/**
 * 重解析。opt.samples=false 表示「行没变、只想看清理后的结果」，跳过 collectSamples。
 *
 * 为什么要这个开关：collectSamples 是**全书扫描**（先建广告频次再逐行判定），
 * 而清理页每勾一行都会走到这里。S.lines 在勾选时并不变，
 * 所以只有「宽松模式变了」或「明确要求」时才重扫 —— 面板仍然和引擎删得一模一样。
 *
 * 代价要说实话：即使跳过重扫，下面那次全量 E.parse 在 29 万行的书上实测要 **4.9–5.2 秒**
 * （2026-12-11，291,002 行），不是「几百毫秒」。大书逐行勾选仍然卡，要靠增量解析或
 * Worker 才能解决（另议）；别再按旧注释估这个数。
 */
function reparse(opt) {
  const wantSamples = !(opt && opt.samples === false);
  const prevLoose = !!S.loose;
  const po = parseOpts();
  if (S.adFreq) po.adFreq = S.adFreq;      // 频次表与 collectSamples 共用，省一遍全书扫描
  // 这次要重扫样本：让引擎把「按广告处理的行」记进 stats.adLines，面板照着列
  if (wantSamples || !S.adSamples) po.wantAdLines = true;
  const r = E.parse(S.lines, S.bounds, null, po);
  S.vols = r.vols;
  S.stats = r.stats;
  S.loose = !!r.loose;
  E.splitSpecial(S.vols);
  if (wantSamples || !!r.loose !== prevLoose || !S.adSamples) collectSamples();
}

// 载入时把问题行冻结成清单。之后不管怎么清理，面板里列出的行都不变，
// 每一行都能随时改回去 —— 否则清掉一行它就从列表里消失了，没法回退。
function freezeIssues() {
  const st = S.stats;
  const all = [];
  const push = (rows, kind, key, fmt) => {
    for (const x of rows || []) {
      all.push({ line: x.line, kind, key, ln: `第 ${x.line} 行`, tx: fmt ? fmt(x) : x.raw, rule: x.rule || '' });
    }
  };
  push(S.adSamples, 'ad', 'removeAds');
  push(S.sepSamples, 'sep', 'removeSeps');
  push(S.headerSamples, 'head', 'joinHeaders');
  push(st && st.skip, 'skip', 'skipClean');
  push(st && st.typo, 'typo', 'typoClean',
    (x) => `编号 ${x.got}（前一个是 ${x.expect}）　${x.raw}`);
  S.snap = {
    all,
    ads: all.filter((r) => r.kind === 'ad'),
    seps: all.filter((r) => r.kind === 'sep'),
    heads: all.filter((r) => r.kind === 'head'),
    skip: all.filter((r) => r.kind === 'skip'),
    typo: all.filter((r) => r.kind === 'typo'),
  };
}

// 这一行现在是清除还是保留：手动改过听手动，没改过听它那一项的默认。
function rowClean(r) {
  return S.rowState.has(r.line) ? S.rowState.get(r.line) : !!S.opts[r.key];
}

// 把逐条状态翻译成引擎认的三个行号集合。
function parseOpts() {
  const keep = new Set(), drop = new Set(), join = new Set();
  for (const r of (S.snap ? S.snap.all : [])) {
    const clean = rowClean(r);
    if (r.kind === 'head') {
      if (S.opts.joinHeaders) { if (!clean) keep.add(r.line); }
      else if (clean) join.add(r.line);
    } else if (r.kind === 'ad' || r.kind === 'sep') {
      if (S.opts[r.key]) { if (!clean) keep.add(r.line); }
      else if (clean) drop.add(r.line);
    } else if (clean) {
      drop.add(r.line);            // 疑似标题未计入 / 编号不连续：默认不删，用户点清除才删
    }
  }
  return {
    removeAds: S.opts.removeAds, removeSeps: S.opts.removeSeps, joinHeaders: S.opts.joinHeaders,
    keepLines: keep, dropLines: drop, joinLines: join,
    // DOCX 的 Word 标题样式：有才传，TXT / EPUB 不传（引擎行为与旧版一致）
    ...(S.headHints && S.headHints.size ? { hints: S.headHints } : {}),
  };
}

// 从卷首行往前找独立的卷名行。找不到返回 ''。
// 判据在 bookflow.js —— 界面与命令行共用，改一处两边都变。
function guessVolName(line) { return BF.guessVolName(S.lines, line, E); }

function setEpubBounds(bounds) {
  const total = S.epubChapters.length;
  const seen = new Set();
  const normalized = (bounds || []).filter((bound) => bound && Number.isInteger(bound.line) &&
    bound.line >= 0 && bound.line < total && !seen.has(bound.line) && seen.add(bound.line))
    .map((bound) => ({ line: bound.line, name: String(bound.name || '').trim() }))
    .sort((a, b) => a.line - b.line);
  if (!normalized.length || normalized[0].line !== 0) normalized.unshift({ line: 0, name: '' });
  S.bounds = normalized;
  S.manualLines = new Set(normalized.slice(1).map((bound) => bound.line));
  S.vols = BF.groupEpubChapters(S.epubChapters, S.bounds);
  renderVolTable();
  renderVolSearch($('volSearch').value);
  scheduleSave();
}

// 只列当前卷首：序 / 卷名(可改) / 卷首章节 / 章数 / 操作
// 手动加的边界可以单独取消；自动分出来的没有取消按钮（用「重置」整体还原）
function renderVolTable() {
  const rows = [];
  S.bounds.forEach((b, i) => {
    const vol = S.vols[i];
    const first = vol && vol.chapters.length ? vol.chapters[0] : null;
    const firstTitle = first ? (first.text || first.raw || '') : '（无章节）';
    const n = first && first.num ? String(first.num).padStart(3, '0') : '';
    const count = vol ? vol.chapters.length : 0;
    const manual = S.kind === 'epub' ? i > 0 : S.manualLines.has(b.line);
    rows.push(
      `<tr title="卷首：${esc((n ? n + ' ' : '') + firstTitle)}">` +
      `<td class="num">${i + 1}</td>` +
      `<td><input class="volname" data-volname="${b.line}" value="${esc(b.name || '')}" ` +
      `placeholder="（未识别，可自己填）"></td>` +
      `<td>${count.toLocaleString()}</td>` +
      `<td class="act">` +
      (manual
        ? `<button class="btn sm ghost" data-volrm="${b.line}">${S.kind === 'epub' ? '合并' : '取消'}</button>`
        : `<span style="font-size:11.5px;color:var(--ink-3)">${S.kind === 'epub' ? '原书' : '自动'}</span>`) +
      `</td></tr>`);
  });
  const vc = $('volCount');
  if (vc) vc.textContent = `共 ${S.bounds.length} 卷`;
  $('volBody').innerHTML = rows.join('') ||
    '<tr><td colspan="4" style="text-align:center;color:var(--ink-3);padding:20px">没有卷</td></tr>';

  // 分卷栏下面补一行统计（全书字数 + 最长 / 最短章）。
  // 单卷的书右栏原来空着大半屏，这里顺手把「有没有切歪的巨章、空章」也照出来。
  let chars = 0, hot = null, hotL = 0, cold = null, coldL = Infinity;
  for (const v of S.vols) {
    for (const c of v.chapters) {
      const len = c.paras ? c.paras.reduce((a, p) => a + p.length, 0) : 0;
      chars += len;
      if (len > hotL) { hotL = len; hot = c; }
      if (len < coldL) { coldL = len; cold = c; }
    }
  }
  const vs = $('volStat');
  if (vs) {
    const label = (c) => (c
      ? (c.num ? `第 ${c.num} 章` : String(c.text || c.raw || '').slice(0, 10) || '开头')
      : '—');
    const wan = chars >= 10000 ? (chars / 10000).toFixed(1) + ' 万字' : chars.toLocaleString() + ' 字';
    vs.classList.toggle('hide', !S.vols.length);
    vs.innerHTML = S.vols.length
      ? `<div class="vr"><span>全书</span><b>${wan}</b></div>` +
        `<div class="vr"><span>最长章</span><b class="${hotL > 50000 ? 'hot' : ''}" ` +
        `title="${esc(label(hot))}">${esc(label(hot))} · ${hotL.toLocaleString()} 字</b></div>` +
        `<div class="vr"><span>最短章</span><b title="${esc(label(cold))}">` +
        `${esc(label(cold))} · ${coldL.toLocaleString()} 字</b></div>`
      : '';
  }
  // 只有一卷时右栏空着大半屏：给一句「怎么分卷」的引导
  const vh = $('volHint');
  if (vh) vh.classList.toggle('hide', S.bounds.length > 1);
}

// 查找区：只在有搜索词时显示，列出匹配的章节供「设为卷首」
function renderVolSearch(kw) {
  kw = (kw || '').trim();
  const wrap = $('volSearchWrap');
  if (!kw) { wrap.classList.add('hide'); $('volSearchBody').innerHTML = ''; return; }
  const rows = [];
  let shown = 0;
  const MAX = 80;
  const isStart = new Set(S.bounds.map((b) => b.line));
  let chapterIndex = 0;
  for (const v of S.vols) {
    for (const c of v.chapters) {
      const line = S.kind === 'epub' ? chapterIndex : c.line;
      chapterIndex++;
      if (shown >= MAX) break;
      const title = c.text || c.raw || '';
      const n = c.unnumbered || !c.num ? '' : String(c.num).padStart(3, '0');
      if (!(title.includes(kw) || n.includes(kw) || String(c.num || '').includes(kw))) continue;
      rows.push(
        `<tr><td class="num">${esc(n || '—')}</td><td>${esc(title)}</td><td class="act">` +
        (isStart.has(line)
          ? '<span class="tag ok">已是卷首</span>'
          : `<button class="btn sm" data-voladd="${line}">设为卷首</button>`) +
        `</td></tr>`);
      shown++;
    }
  }
  $('volSearchBody').innerHTML = rows.join('') ||
    '<tr><td colspan="3" style="text-align:center;color:var(--ink-3);padding:24px">没有匹配的章节</td></tr>';
  wrap.classList.remove('hide');
}

// 加一个卷边界
on('volBody', 'click',  (e) => {
  const b = e.target.closest('button[data-volrm]');
  if (!b) return;
  const line = Number(b.dataset.volrm);
  // 至少保留一个卷
  if (S.bounds.length <= 1) { note('volNote', '至少要保留一个卷。', 'err'); return; }
  if (S.kind === 'epub') setEpubBounds(S.bounds.filter((x) => x.line !== line));
  else {
    S.bounds = S.bounds.filter((x) => x.line !== line);
    S.manualLines.delete(line);
    reparse();
  }
  if (S.kind !== 'epub') renderCheck();
  renderVolTable(); renderVolSearch($('volSearch').value);
  note('volNote', `已取消这个卷边界，现在共 <b>${S.vols.length}</b> 卷。`, 'ok');
  scheduleSave();
});

// 卷名可编辑
on('volBody', 'change',  (e) => {
  const inp = e.target.closest('input[data-volname]');
  if (!inp) return;
  const line = Number(inp.dataset.volname);
  const b = S.bounds.find((x) => x.line === line);
  if (!b) return;
  b.name = inp.value.trim();
  if (S.kind === 'epub') setEpubBounds(S.bounds);
  else { reparse(); renderCheck(); }
  note('volNote', `卷名已改为「<b>${esc(b.name || '（空）')}</b>」。`, 'ok');
  scheduleSave();
});

// 查找结果里点「设为卷首」
on('volSearchBody', 'click',  (e) => {
  const b = e.target.closest('button[data-voladd]');
  if (!b) return;
  const line = Number(b.dataset.voladd);
  if (S.bounds.some((x) => x.line === line)) return;
  const name = S.kind === 'epub' ? '' : guessVolName(line);
  const next = S.bounds.concat([{ line, name }]).sort((a, c) => a.line - c.line);
  // 去掉自动分卷里 line:0 的占位（手动加边界后它没意义了）
  const normalized = next.filter((x, i) => i === 0 || x.line !== 0);
  if (S.kind === 'epub') setEpubBounds(normalized);
  else {
    S.bounds = normalized;
    S.manualLines.add(line);
    reparse();
    renderCheck(); renderVolTable(); renderVolSearch($('volSearch').value);
  }
  const chapter = S.kind === 'epub' ? S.epubChapters[line] : null;
  const title = S.kind === 'epub' ? (chapter && (chapter.text || chapter.raw) || '') : S.lines[line].trim();
  note('volNote', `已把「<b>${esc(title.slice(0, 20))}</b>」设为卷首，现在共 <b>${S.vols.length}</b> 卷。` +
    (name ? `识别到卷名「<b>${esc(name)}</b>」。` : '没有识别到卷名，可以自己填。'), 'ok');
  scheduleSave();
});

on('btnVolSearch', 'click',  () => renderVolSearch($('volSearch').value));
on('volSearch', 'keydown',  (e) => {
  if (e.key === 'Enter') renderVolSearch($('volSearch').value);
});
on('volSearch', 'input',  () => {
  if (!$('volSearch').value.trim()) renderVolSearch('');
});
on('btnVolReset', 'click',  () => {
  if (S.kind === 'epub') setEpubBounds(S.epubSourceBounds);
  else {
    S.bounds = autoBounds();
    S.manualLines.clear();
    reparse();
  }
  if (S.kind !== 'epub') renderCheck();
  renderVolTable(); renderVolSearch('');
  $('volSearch').value = '';
  note('volNote', S.kind === 'epub'
    ? `已恢复原书分卷，共 <b>${S.vols.length}</b> 卷。`
    : `已重置为自动分卷，共 <b>${S.vols.length}</b> 卷。`, 'ok');
  scheduleSave();
});
