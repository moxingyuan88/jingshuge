/* ============================================================================
 * 第 3 步：自定义清理规则（编辑器 + 事件）
 *
 * T16 · 第四十一棒把 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 618–907 + 2284–2353 行（原文件已移到 _第四十一棒备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------------------------------------------------------------- 自定义清理规则
// 规则存在 localStorage 里，换书不丢；导出时作用在段落副本上，不会把规则叠加两次。
const RULE_KEY = 'jingshuge.rules.v1';
const R = window.JshRules || null;
const ZC = window.ZhConvert || null;

function loadRulesFromStore() {
  if (!R) return [];
  try {
    const raw = localStorage.getItem(RULE_KEY);
    if (!raw) return [];
    return R.parseRules(raw).rules || [];
  } catch (e) { return []; }
}

function saveRulesToStore() {
  if (!R) return;
  try { localStorage.setItem(RULE_KEY, R.serializeRules(S.rules)); } catch (e) { /* 存不下不影响本次使用 */ }
}

function ruleSummary(r) {
  const cut = (s, n) => {
    const t = String(s == null ? '' : s).replace(/\n/g, '⏎');
    return t.length > n ? t.slice(0, n) + '…' : t;
  };
  const to = r.replace === '' ? '（删除）' : cut(r.replace, 12);
  return cut(r.find, 26) + ' → ' + to;
}

function renderRules() {
  if (!R) return;
  const n = S.rules.length;
  const on = S.rules.filter((r) => r.enabled !== false).length;
  $('ruleCount').textContent = n ? `共 ${n} 条，启用 ${on} 条` : '';
  if (!n) {
    $('ruleBody').innerHTML = '<tr><td colspan="5" style="text-align:center;color:var(--ink-3);padding:20px">' +
      '还没有规则。点下面「添加规则」，或导入一个规则 JSON。</td></tr>';
    return;
  }
  $('ruleBody').innerHTML = S.rules.map((r) => {
    const on1 = r.enabled !== false;
    return '<tr>' +
      '<td><input type="checkbox" data-rule-on="' + esc(r.id) + '"' + (on1 ? ' checked' : '') +
        ' style="width:15px;height:15px;accent-color:var(--cinnabar)"></td>' +
      '<td>' + (r.type === 'regex' ? '正则' : '普通') + '</td>' +
      '<td>' + esc(r.name) + (r.crossPara ? ' <span class="tag info">跨段</span>' : '') + '</td>' +
      '<td class="mono" style="font-size:12px;color:var(--ink-2);word-break:break-all">' + esc(ruleSummary(r)) + '</td>' +
      '<td class="act"><button class="btn sm ghost" data-rule-edit="' + esc(r.id) + '">改</button>' +
      '<button class="btn sm ghost" data-rule-del="' + esc(r.id) + '">删</button></td></tr>';
  }).join('');
}

function openRuleEditor(id) {
  if (!R) return;
  const r = id ? S.rules.find((x) => x.id === id) : null;
  S.ruleEditId = r ? r.id : null;
  $('ruleName').value = r ? r.name : '';
  $('ruleType').value = r ? r.type : 'plain';
  $('ruleFind').value = r ? r.find : '';
  $('ruleReplace').value = r ? r.replace : '';
  $('ruleCross').checked = !!(r && r.crossPara);
  $('ruleEdit').classList.remove('hide');
  note('ruleNote', '');
  $('ruleName').focus();
}

function closeRuleEditor() {
  S.ruleEditId = null;
  $('ruleEdit').classList.add('hide');
}

function saveRuleEditor() {
  const raw = {
    id: S.ruleEditId || undefined,
    name: $('ruleName').value.trim(),
    type: $('ruleType').value,
    find: $('ruleFind').value,
    replace: $('ruleReplace').value,
    crossPara: $('ruleCross').checked,
    enabled: S.ruleEditId ? (S.rules.find((x) => x.id === S.ruleEditId) || {}).enabled !== false : true,
  };
  const n = R.normalizeRules([raw]);
  if (n.errors.length) { note('ruleNote', esc(n.errors.join('；')), 'err'); return; }
  const rule = n.rules[0];
  if (S.ruleEditId) {
    const i = S.rules.findIndex((x) => x.id === S.ruleEditId);
    if (i >= 0) S.rules[i] = rule;
  } else {
    S.rules.push(rule);
  }
  saveRulesToStore();
  closeRuleEditor();
  renderRules();
  note('ruleNote', `已保存「${esc(rule.name)}」，导出时生效。`, 'ok');
}

function exportRules() {
  if (!S.rules.length) { note('ruleNote', '还没有规则可导出。', 'err'); return; }
  const blob = new Blob([R.serializeRules(S.rules)], { type: 'application/json' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = '净书阁清理规则.json';
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  note('ruleNote', `已导出 ${S.rules.length} 条规则。`, 'ok');
}

// 第 3 步：问题项目
function renderIssues() {
  if (!S.stats) return;
  if (S.kind === 'epub') {
    // EPUB 没有 TXT 那套「广告 / 分隔线 / 页眉」问题项：标签和面板都收起来，换一句说明。
    // 面板清空是必须的 —— 留着上一本书的行，点按钮会按本不存在的行号去删。
    $('issueTabs').innerHTML = '';
    $('issuePanel').innerHTML = '';
    $('issueCount').textContent = '';
    $('issueEmpty').classList.add('hide');
    // 并排视图（T10）：EPUB 没有可清理的行，整块（开关 / 三栏 / 底部）都收起来
    if ($('issueViewBar')) $('issueViewBar').classList.add('hide');
    syncIssueChrome(false);
    note('epubIssueNote',
      '这本是 <b>EPUB</b> 输入，卷章和正文都按原书还原，没有需要清理的广告行。' +
      '直接下一步设置书名、封面和排版就行。', 'ok');
    return;
  }
  note('epubIssueNote', '');
  const { chs, avg } = chapterStats();
  renderIssueList(chs, avg);
}

// 问题项：顶部标签（其余项始终可见可切换）+ 下方详情面板。
// 面板里把有问题的行全部列出，不截断；能清理的给出「清理掉 / 保留」选择。
let curIssue = 0;

function renderIssueList(chs, avg) {
  const st = S.stats;
  const snap = S.snap || { ads: [], seps: [], heads: [], skip: [], typo: [] };
  const items = [];

  if (chs < 30) {
    items.push({ lv: 'err', short: '章节识别失败', count: chs,
      title: `只识别出 ${chs} 章`,
      desc: '书里几乎找不到「第X章」「001 标题」这类写法，也可能是抓取时整本挤成了一行。'
        + '这样导出的电子书没有目录，建议先打开源文件确认一下。',
      rows: [] });
  }
  if (avg > 25000 && chs >= 30) {
    items.push({ lv: 'warn', short: '章节太长', count: avg,
      title: `平均每章 ${avg.toLocaleString()} 字，切得太粗`,
      desc: '一章几万字，多半是漏了标题。',
      rows: [] });
  }

  // —— 默认清理的项靠前：广告 / 分隔线 / 重复标题 / 空标题 ——
  items.push({ lv: 'info', key: 'removeAds', short: '疑似广告', count: snap.ads.length,
    title: `有 ${snap.ads.length} 行疑似广告`,
    desc: '「顶点」「精华书阁」「换源 app」「本章未完」这类整行字，多半是小说站混进来的。',
    rows: snap.ads });
  items.push({ lv: 'info', key: 'removeSeps', short: '分隔线', count: snap.seps.length,
    title: `有 ${snap.seps.length} 行分隔线`,
    desc: '「------------」这种纯符号行，用来隔开章节。',
    rows: snap.seps });
  items.push({ lv: 'info', key: 'joinHeaders', short: '重复标题', count: snap.heads.length,
    title: `有 ${snap.heads.length} 处重复的章节标题`,
    desc: '抓取分页时，同一章的标题会出现好几次，正文也被切断了。'
      + '清掉重复的标题，断开的段落会接回一起。',
    rows: snap.heads });

  if (st.folded) {
    items.push({ lv: 'info', short: '空标题', count: st.folded,
      title: `有 ${st.folded} 个标题下面没有正文`,
      desc: '标题后面是空的（主角写大纲、目录块这类）。它们会并回上一章，'
        + '不占目录，也不丢字。',
      rows: [] });
  }

  // 章末注（T2）：动的是正文里的圈码，必须让用户看得见，否则就是「静默删字」
  if (st.notes && st.notes.chapters) {
    items.push({ lv: 'info', short: '章末注', count: st.notes.chapters,
      title: `有 ${st.notes.chapters} 章带圈码批注（共 ${st.notes.items} 条注）`,
      desc: `正文句末的 ①②③ 标记（共 ${st.notes.marks} 个）已经删掉，注文排到章末当注释。`
        + '这种体例多见于中文老书，删的是标记不是正文。',
      rows: [] });
  }

  // 重复章（T3）：源文件把同一章印了两遍，旧版会把第二遍接进上一章 —— 必须让用户看得见
  if (st.dup && st.dup.chapters) {
    items.push({ lv: 'info', short: '重复章', count: st.dup.chapters,
      title: `有 ${st.dup.chapters} 处重复的章节（同一章印了两遍）`,
      desc: `同一章印了两遍，后一遍整块去掉，省下 ${st.dup.chars.toLocaleString()} 字。`,
      rows: [] });
  }

  // 诗词（T4）：只换排版、不动字
  if (st.verse && st.verse.lines) {
    items.push({ lv: 'info', short: '诗词', count: st.verse.lines,
      title: `有 ${st.verse.chapters} 处诗句（共 ${st.verse.lines} 行）`,
      desc: '短句按诗句排版，一个字没改。',
      rows: [] });
  }

  // —— 默认保留的项靠后：疑似标题未计入 / 编号不连续 ——
  if (snap.skip.length) {
    items.push({ lv: 'warn', key: 'skipClean', short: '像标题没收录', count: snap.skip.length,
      title: `有 ${snap.skip.length} 行像标题，但没进目录`,
      desc: '格式像标题，编号对不上，留在正文里了。',
      rows: snap.skip });
  }
  if (snap.typo.length) {
    items.push({ lv: 'info', key: 'typoClean', short: '编号不连续', count: snap.typo.length,
      title: `有 ${snap.typo.length} 处章节编号不连续`,
      desc: '这些章节都收下了。编号只当标签，不影响正文。',
      rows: snap.typo });
  }

  if (S.cover) {
    items.push({ lv: 'ok', short: '封面', count: '',
      title: '封面已设置',
      desc: `${S.cover.w}×${S.cover.h}，${fmtBytes(S.cover.size)}。`, rows: [] });
  }

  S.issueItems = items;
  if (curIssue >= items.length) curIssue = 0;
  if (!S.issueTouched) {
    // 第一项常常是「章节太长」这类没有逐行内容的说明，默认落在第一个能逐行看的项上
    const firstRows = items.findIndex((it) => it.rows && it.rows.length);
    if (firstRows >= 0) curIssue = firstRows;
  }

  $('issueCount').textContent = `共 ${items.length} 项`;
  const split = S.issueView === 'split';
  if ($('issueViewBar')) $('issueViewBar').classList.remove('hide');
  syncIssueChrome(split);
  if (split) {
    // 并排视图自己带分类栏，不再渲染顶部标签与单列面板（DOM 少一半，也不会出现两组同名单选）
    $('issueTabs').innerHTML = '';
    $('issuePanel').innerHTML = '';
    renderSplit();
  } else {
    const TAG = { err: '严重', warn: '注意', ok: '已处理', info: '说明' };
    $('issueTabs').innerHTML = items.map((it, i) =>
      `<div class="itab${i === curIssue ? ' on' : ''}" data-i="${i}" title="${esc(it.title)}">`
      + `<span class="dot ${it.lv}"></span>`
      + `<span class="nm">${esc(it.short)}</span>`
      + (it.count !== '' ? `<span class="ct">${esc(String(it.count))}</span>` : '')
      + `</div>`).join('');
    renderIssuePanel();
  }
  $('issueEmpty').classList.toggle('hide', items.length > 0);
}

// 详情面板：说明 + 全部问题行（每行一个可回退的按钮）+ 整项选择
function renderIssuePanel() {
  const items = S.issueItems || [];
  const it = items[curIssue];
  if (!it) { $('issuePanel').innerHTML = ''; return; }
  const TAG = { err: '严重', warn: '注意', ok: '已处理', info: '说明' };

  let html = `<div class="ptitle"><span class="tag ${it.lv}">${TAG[it.lv]}</span>`
    + `<span>${esc(it.title)}</span></div>`
    + `<p class="pdesc">${esc(it.desc)}</p>`;

  const rows = it.rows || [];
  if (rows.length) {
    let changed = 0;
    html += `<div class="prows">`
      + rows.map((r) => {
        const clean = rowClean(r);
        if (S.rowState.has(r.line)) changed++;
        return `<div class="prow${clean ? ' is-clean' : ''}">`
          + `<span class="ln">${esc(r.ln)}</span>`
          + `<span class="tx">${esc(r.tx)}</span>`
          + `<span class="act"><button class="rbtn${clean ? ' clean' : ''}" data-row="${r.line}" `
          + `title="${clean ? '这一行会清掉。点一下改成保留' : '这一行会留着。点一下改成清除'}">`
          + `${clean ? '清除' : '保留'}</button></span></div>`;
      }).join('')
      + `</div><div class="pmore">共 ${rows.length.toLocaleString()} 条，全部列出`
      + (changed ? `　·　你手动改过 ${changed} 行` : '')
      + `</div>`
      + `<div class="phint">点一下切换：红色清除，灰色保留。</div>`;
  } else if (it.count !== '') {
    html += `<div class="pnone">这一项没有需要逐条列出的内容。</div>`;
  }

  if (it.key) {
    html += choiceHtml(it.key, !!S.opts[it.key]);
  }
  $('issuePanel').innerHTML = html;
}

// ── 以下是原 app.js 第 2284–2353 行 ──
// ---------- 自定义规则：事件 ----------
if (R) {
  const setRuleOpen = (open) => {
    const box = $('ruleBodyBox'), btn = $('btnRuleToggle');
    if (!box) return;
    box.classList.toggle('hide', !open);
    if (btn) btn.textContent = open ? '收起' : '展开';
  };
  on('btnRuleToggle', 'click', (e) => {
    e.stopPropagation();
    setRuleOpen($('ruleBodyBox').classList.contains('hide'));
  });
  on('ruleHead', 'click', () => setRuleOpen($('ruleBodyBox').classList.contains('hide')));
  on('btnRuleAdd', 'click', () => openRuleEditor(null));
  on('btnRuleSave', 'click', saveRuleEditor);
  on('btnRuleCancel', 'click', closeRuleEditor);
  on('btnRuleExport', 'click', exportRules);
  on('btnRuleClear', 'click', () => {
    if (!S.rules.length) return;
    if (!confirm(`确定清空 ${S.rules.length} 条自定义规则？`)) return;
    S.rules = [];
    saveRulesToStore();
    renderRules();
    note('ruleNote', '规则已清空。', 'ok');
  });
  on('btnRuleImport', 'click', () => $('ruleFile').click());
  on('ruleFile', 'change', async (e) => {
    const f = e.target.files[0];
    e.target.value = '';
    if (!f) return;
    try {
      const n = R.parseRules(await f.text());
      if (n.errors.length) { note('ruleNote', esc(n.errors.join('；')), 'err'); return; }
      if (!n.rules.length) { note('ruleNote', '这个文件里没有规则。', 'err'); return; }
      if (S.rules.length && !confirm(`导入 ${n.rules.length} 条规则，替换当前 ${S.rules.length} 条？`)) return;
      S.rules = n.rules;
      saveRulesToStore();
      renderRules();
      note('ruleNote', `已导入 ${S.rules.length} 条规则。`, 'ok');
    } catch (err) {
      note('ruleNote', '导入失败：' + esc(err.message), 'err');
    }
  });
  // 列表里的启用开关 / 改 / 删（事件委托，行是动态渲染的）
  $('ruleBody').addEventListener('change', (e) => {
    const id = e.target && e.target.getAttribute && e.target.getAttribute('data-rule-on');
    if (!id) return;
    const r = S.rules.find((x) => x.id === id);
    if (!r) return;
    r.enabled = !!e.target.checked;
    saveRulesToStore();
    renderRules();
  });
  $('ruleBody').addEventListener('click', (e) => {
    const t = e.target && e.target.closest ? e.target.closest('button') : null;
    if (!t) return;
    const editId = t.getAttribute('data-rule-edit');
    const delId = t.getAttribute('data-rule-del');
    if (editId) { openRuleEditor(editId); return; }
    if (delId) {
      const r = S.rules.find((x) => x.id === delId);
      if (!r || !confirm(`删除规则「${r.name}」？`)) return;
      S.rules = S.rules.filter((x) => x.id !== delId);
      saveRulesToStore();
      renderRules();
      note('ruleNote', '已删除。', 'ok');
    }
  });
}

