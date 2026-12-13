/* ============================================================================
 * 设置抽屉 + 初始化（必须最后加载）
 *
 * 由 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 2766–3055 行（原文件已移到 _拆分前备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------- 设置抽屉 ----------
// 入口：顶栏 ⚙ / 关于页「打开设置」。只放全局默认，具体到某一本的调整仍在第 3 / 5 步。
function setNote(html, cls) {
  const el = $('setNote');
  if (!el) return;
  if (!html) { el.className = 'note hide'; el.innerHTML = ''; return; }
  el.className = 'note' + (cls ? ' ' + cls : '');
  el.innerHTML = html;
}

// 新书 / 换书时套用「导出默认」：清理五项 + 目录页 / 章顶导航 / 目录层级
function applyExportDefaults() {
  S.opts = defaultOpts();
  if ($('optTocPage')) $('optTocPage').checked = !!SET.tocPage;
  if ($('optChapterNav')) $('optChapterNav').checked = !!SET.chapterNav;
  const r = document.querySelector(`input[name=tocLevel][value="${SET.tocLevel}"]`);
  if (r) r.checked = true;
}

function fillArtSelects() {
  const T = window.CoverArt;
  const ts = $('setArtTpl'), ps = $('setArtPal');
  if (!T || !ts || !ps) return;
  if (!ts.options.length) {
    ts.innerHTML = T.TEMPLATES.map((t) => `<option value="${esc(t.id)}">${esc(t.name)}</option>`).join('');
    ps.innerHTML = T.PALETTES.map((p) => `<option value="${esc(p.id)}">${esc(p.name)}</option>`).join('');
  }
  ts.value = artTpl;
  ps.value = artPal;
}

function projStats() {
  let idx = [];
  try { idx = JSON.parse(localStorage.getItem(PROJ_INDEX) || '[]'); } catch (e) { idx = []; }
  let bytes = 0;
  for (const it of idx) {
    try { bytes += (localStorage.getItem(PROJ_ITEM(it.fp)) || '').length; } catch (e) { /* 忽略 */ }
  }
  return `${idx.length} 本 · 约 ${fmtBytes(bytes)}`;
}

function syncSettingsUI() {
  if (!$('setDrawer')) return;
  const out = $('setOutDir');
  if (out && document.activeElement !== out) out.value = S.outDir || S.defaultOutDir || '';
  document.querySelectorAll('input[name=setFmt]').forEach((r) => { r.checked = r.value === S.fmt; });
  document.querySelectorAll('input[name=setTheme]').forEach((r) => { r.checked = r.value === SET.theme; });
  if ($('setFont')) $('setFont').value = SET.font;
  if ($('setTocPage')) $('setTocPage').checked = !!SET.tocPage;
  if ($('setChapterNav')) $('setChapterNav').checked = !!SET.chapterNav;
  document.querySelectorAll('input[name=setTocLevel]').forEach((r) => { r.checked = r.value === SET.tocLevel; });
  if ($('setCleanAds')) $('setCleanAds').checked = !!SET.clean.removeAds;
  if ($('setCleanSeps')) $('setCleanSeps').checked = !!SET.clean.removeSeps;
  if ($('setCleanHeads')) $('setCleanHeads').checked = !!SET.clean.joinHeaders;
  if ($('setCleanSkip')) $('setCleanSkip').checked = !!SET.clean.skipClean;
  if ($('setCleanTypo')) $('setCleanTypo').checked = !!SET.clean.typoClean;
  if ($('setAdExtra') && document.activeElement !== $('setAdExtra')) $('setAdExtra').value = (S.adExtra || []).join('\n');
  if ($('setAdAllow') && document.activeElement !== $('setAdAllow')) $('setAdAllow').value = (S.adAllow || []).join('\n');
  fillArtSelects();
  if ($('setProjInfo')) $('setProjInfo').textContent = projStats();
  if ($('setVer') && $('ver')) $('setVer').textContent = $('ver').textContent;
  // 启动时检查更新：偏好存在 localStorage，不占 config.json
  if ($('setAutoUpd') && window.Update) $('setAutoUpd').checked = window.Update.pref() === '1';
}

function showSettingsGroup(group) {
  const drawer = $('setDrawer');
  drawer.querySelectorAll('[data-settings]').forEach(button => {
    button.setAttribute('aria-pressed', String(button.dataset.settings === group));
  });
  drawer.querySelectorAll('.dsec').forEach(section => { section.hidden = section.dataset.group !== group; });
  drawer.querySelector('.dbody').scrollTop = 0;
  setNote('');
}
$('settingsGroups').addEventListener('click', event => {
  const button = event.target.closest('[data-settings]');
  if (button) showSettingsGroup(button.dataset.settings);
});
new ResizeObserver(([entry]) => {
  $('setDrawer').style.setProperty('--header-height', entry.target.offsetHeight + 'px');
}).observe(document.querySelector('header'));
let settingsReturnFocus;
function openSettings() {
  settingsReturnFocus = document.activeElement;
  syncSettingsUI();
  showSettingsGroup('general');
  $('setDrawer').inert = false;
  $('btnSettings').setAttribute('aria-expanded', 'true');
  if ($('setMask')) $('setMask').classList.add('on');
  if ($('setDrawer')) {
    $('setDrawer').classList.add('open');
    $('setDrawer').setAttribute('aria-hidden', 'false');
    $('setClose').focus({ preventScroll: true });
  }
}
function closeSettings() {
  if ($('setDrawer').inert) return;
  if ($('setDrawer').contains(document.activeElement)) settingsReturnFocus?.focus({ preventScroll: true });
  $('setDrawer').inert = true;
  $('btnSettings').setAttribute('aria-expanded', 'false');
  if ($('setMask')) $('setMask').classList.remove('on');
  if ($('setDrawer')) {
    $('setDrawer').classList.remove('open');
    $('setDrawer').setAttribute('aria-hidden', 'true');
  }
}
on('btnSettings', 'click', () => $('setDrawer').inert ? openSettings() : closeSettings());
on('btnAboutSet', 'click', openSettings);
on('setClose', 'click', closeSettings);
on('setMask', 'click', closeSettings);
on('setAbout', 'click', () => {
  closeSettings();
  const b = document.querySelector('nav button[data-view="about"]');
  if (b) b.click();
});
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && $('setDrawer') && $('setDrawer').classList.contains('open')) closeSettings();
});

async function chooseOutputFolder(inputId) {
  const fromSettings = inputId === 'setOutDir';
  const button = $(fromSettings ? 'setOutPick' : 'btnPickOut');
  if (button.disabled) return;
  button.disabled = true;
  try {
    if (!(await inTauri())) throw new Error('浏览器预览不能读取本机完整路径，请在桌面版选择文件夹，或直接粘贴路径。');
    const selected = await tauriCore.invoke('pick_output_dir', { initial: $(inputId).value.trim() });
    if (!selected) return;
    if (fromSettings) await saveOutConf(null, selected);
    else {
      $('outDir').value = selected;
      $('outHint').textContent = '导出时会记住这个文件夹';
    }
  } catch (error) {
    const message = String(error.message || error);
    if (fromSettings) setNote(esc(message), 'err');
    else $('outHint').textContent = message;
  } finally {
    button.disabled = false;
  }
}
on('setOutPick', 'click', () => chooseOutputFolder('setOutDir'));
on('btnPickOut', 'click', () => chooseOutputFolder('outDir'));

async function saveOutConf(msg, dir = $('setOutDir').value.trim() || S.defaultOutDir) {
  try {
    const r = await api('/api/conf', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ outDir: dir, fmt: S.fmt }) });
    S.outDir = (r.conf && r.conf.outDir) || dir;
    if ($('setOutDir')) $('setOutDir').value = S.outDir;
    if ($('outDir')) $('outDir').value = S.outDir;
    setNote(msg || '默认输出目录已保存。', 'ok');
  } catch (e) {
    $('setOutDir').value = S.outDir;
    setNote('保存失败：' + esc(e.message || String(e)), 'err');
  }
}
on('setOutDir', 'change', () => saveOutConf());
on('setOutReset', 'click', () => {
  saveOutConf('已恢复成内置默认目录。', S.defaultOutDir || S.outDir);
});
document.querySelectorAll('input[name=setFmt]').forEach((r) => {
  r.addEventListener('change', async () => {
    S.fmt = r.value;
    const sr = document.querySelector(`input[name=fmt][value="${S.fmt}"]`);
    if (sr) sr.checked = true;
    updateExportHint();
    try {
      await api('/api/conf', { method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ outDir: S.outDir, fmt: S.fmt }) });
      setNote('默认格式已保存。', 'ok');
    } catch (e) {
      setNote('保存失败：' + esc(e.message), 'err');
    }
  });
});

// ---------- 广告词表----------
// 存 config.json（后端管），界面和命令行读的是同一份；自带规则不动，这里只加用户自己的。
function adWordsFromBox(id) {
  const el = $(id);
  if (!el) return [];
  return el.value.split(/\r?\n/).map((x) => x.trim()).filter(Boolean);
}

// 词表变了 → 交给引擎 → 当前这本书重新扫问题行、重新解析、整页刷新
function applyAdWords(extra, allow) {
  S.adExtra = extra || [];
  S.adAllow = allow || [];
  if (E.setAdConfig) E.setAdConfig({ extra: S.adExtra, allow: S.adAllow });
  if (S.kind && S.kind !== 'epub' && S.lines && S.lines.length && S.bounds) {
    // 按新词表重新解析并重扫样本，再按新样本重建冻结清单。
    // 面板的「疑似广告」以引擎记下的 stats.adLines 为准，所以顺序是：先解析 → 再冻结。
    reparse({ samples: true });
    freezeIssues();
    const { chs, avg } = chapterStats();
    renderIssueList(chs, avg);          // 里面会重画第 3 步的并排视图
    renderCheck(); renderVolTable(); renderChapters();
    scheduleSave();
  }
}

async function saveAdWords(msg) {
  const adExtra = adWordsFromBox('setAdExtra'), adAllow = adWordsFromBox('setAdAllow');
  try {
    const r = await api('/api/conf', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ adExtra, adAllow }) });
    applyAdWords((r.conf && r.conf.adExtra) || adExtra, (r.conf && r.conf.adAllow) || adAllow);
    setNote(msg || `词表已保存：${S.adExtra.length} 个广告词、${S.adAllow.length} 条白名单。`, 'ok');
  } catch (e) {
    setNote('保存失败：' + esc(e.message), 'err');
  }
}
on('setAdSave', 'click', () => saveAdWords());

// 第 3 步某一行被误删 →「以后都保留」：整行原文进白名单，存配置，这本书重扫
async function allowAdLine(raw) {
  const line = String(raw || '').trim();
  if (!line) return;
  if ((S.adAllow || []).includes(line)) { note('adNote', '这一行已经在白名单里了。', ''); return; }
  const adAllow = (S.adAllow || []).concat([line]);
  try {
    const r = await api('/api/conf', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ adAllow }) });
    applyAdWords(S.adExtra, (r.conf && r.conf.adAllow) || adAllow);
    note('adNote', '已把这一行加进白名单，以后都不当广告了。要撤销去「设置 → 广告词表」。', 'ok');
  } catch (e) {
    note('adNote', '保存失败：' + esc(e.message), 'err');
  }
}

// 主题三态
document.querySelectorAll('input[name=setTheme]').forEach((r) => {
  r.addEventListener('change', () => {
    SET.theme = r.value;
    saveSettings();
    applyTheme(SET.theme);
    try { localStorage.setItem(THEME_KEY, curTheme()); } catch (e) { /* 忽略 */ }
    setNote(SET.theme === 'system' ? '主题：跟随系统。' : '主题已切换。', 'ok');
  });
});

// 默认字体：选了就立刻加载（预览与导出一致），并把「上一本用过的字体」一起更新
function applyDefaultFont() {
  const id = SET.font;
  if (!id || id === 'none') { clearEmbedFont(); return; }
  if (embedFont && embedFont.preset === id) return;
  selectFont(id).catch((error) => note('fontNote', '默认字体未加载：' + esc(error.message), 'err'));
}
on('setFont', 'change', async () => {
  const id = $('setFont').value;
  try {
    if (id === 'none') resetFontChoice();
    else if (!await selectFont(id)) return;
    setNote('默认字体已保存，下一本自动用。', 'ok');
  } catch (error) {
    $('setFont').value = SET.font;
    setNote('字体没能切换：' + esc(error.message), 'err');
  }
});

// 新书的目录默认值：只存默认，不动当前这本（当前这本在第 5 步改）
on('setTocPage', 'change', () => {
  SET.tocPage = !!$('setTocPage').checked; saveSettings();
  setNote('已保存，下一本生效。', 'ok');
});
on('setChapterNav', 'change', () => {
  SET.chapterNav = !!$('setChapterNav').checked; saveSettings();
  setNote('已保存，下一本生效。', 'ok');
});
document.querySelectorAll('input[name=setTocLevel]').forEach((r) => {
  r.addEventListener('change', () => {
    SET.tocLevel = r.value; saveSettings();
    setNote('已保存，下一本生效。', 'ok');
  });
});

// 清理默认
const CLEAN_BOXES = [
  ['setCleanAds', 'removeAds'], ['setCleanSeps', 'removeSeps'], ['setCleanHeads', 'joinHeaders'],
  ['setCleanSkip', 'skipClean'], ['setCleanTypo', 'typoClean'],
];
CLEAN_BOXES.forEach(([id, key]) => {
  on(id, 'change', () => {
    SET.clean[key] = !!$(id).checked;
    saveSettings();
    setNote('清理默认已保存；新载入的书按这套勾。', 'ok');
  });
});

// 启动时检查更新：偏好存 localStorage（jsh.upd.pref），不进 config.json
on('setAutoUpd', 'change', async () => {
  if (!window.Update) return;
  const onNow = !!$('setAutoUpd').checked;
  window.Update.setPref(onNow);
  if (!onNow) {
    setNote('已关闭：只在你点「检查更新」时联网。', 'ok');
    return;
  }
  setNote('已打开，正在查一次…', 'ok');
  // 刚说「要」的那一刻就查一次，别让人等一周才知道有没有新版
  const r = await window.Update.autoCheck({ force: true });
  if (r.state === 'newer') window.Update.showNew(r);
  else if (r.state === 'error') setNote('已打开。这次没连上，一周后再试。', 'ok');
  else if (r.state === 'unconfigured') setNote('已打开。更新地址还没填，填上才会查。', 'ok');
  else setNote('已打开：已是最新版。', 'ok');
});

// 封面默认版式 / 配色（与第 4 步共用同一份偏好）
on('setArtTpl', 'change', () => {
  artTpl = $('setArtTpl').value;
  try { localStorage.setItem(ART_TPL_KEY, artTpl); } catch (e) { /* 忽略 */ }
  paintArt();
  setNote('默认版式已保存。', 'ok');
});
on('setArtPal', 'change', () => {
  artPal = $('setArtPal').value;
  try { localStorage.setItem(ART_PAL_KEY, artPal); } catch (e) { /* 忽略 */ }
  paintArt();
  setNote('默认配色已保存。', 'ok');
});

// 方案记忆：清空（只删方案，不动历史与成品）
on('setProjClear', 'click', () => {
  let idx = [];
  try { idx = JSON.parse(localStorage.getItem(PROJ_INDEX) || '[]'); } catch (e) { idx = []; }
  if (!idx.length) { setNote('现在没有存下来的方案。', ''); return; }
  if (!window.confirm(`清空 ${idx.length} 本书的方案记忆？\n只删「记住的分卷 / 清理选择 / 书名封面 / 排版」，不动历史记录和已导出的书。`)) return;
  for (const it of idx) {
    try { localStorage.removeItem(PROJ_ITEM(it.fp)); } catch (e) { /* 忽略 */ }
  }
  try { localStorage.removeItem(PROJ_INDEX); } catch (e) { /* 忽略 */ }
  projRestoredFp = '';
  if ($('setProjInfo')) $('setProjInfo').textContent = projStats();
  setNote('方案记忆已清空。', 'ok');
});

// 配置目录：复制路径（WebView 里 clipboard 不一定可用，带一个 textarea 兜底）
on('setCopyPath', 'click', async () => {
  const txt = '%USERPROFILE%\\.jingshuge';
  try {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      await navigator.clipboard.writeText(txt);
    } else {
      const ta = document.createElement('textarea');
      ta.value = txt; document.body.appendChild(ta); ta.select();
      document.execCommand('copy'); ta.remove();
    }
    setNote('已复制。粘到资源管理器地址栏回车即可打开。', 'ok');
  } catch (e) {
    setNote('复制失败，手动输入即可：<b>%USERPROFILE%\\.jingshuge</b>', 'err');
  }
});
on('setOpenOut', 'click', () => {
  try {
    api('/api/reveal', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ path: (S.outDir || S.defaultOutDir) + '\\' }) });
  } catch (e) { /* 打不开就算了，不影响 */ }
});

// ---------- 初始化 ----------
const CREDITS = [
  ['boko', '电子书格式转换内核（EPUB / AZW3 / KFX 读写）', 'zacharydenton',
    'https://github.com/zacharydenton/boko', 'GPL-3.0-or-later'],
  ['calibre', 'KFX / MOBI 格式规范参考与一致性校验', 'Kovid Goyal 及贡献者',
    'https://calibre-ebook.com/', 'GPL-3.0'],
  ['kfxlib', 'KFX 一致性参考实现', 'John Howell (jhowell)',
    'https://www.mobileread.com/forums/showthread.php?t=291290', '—'],
  ['epubcheck', 'EPUB 校验工具', 'DAISY Consortium / W3C',
    'https://github.com/w3c/epubcheck', 'BSD-3-Clause'],
  ['内置字体', '思源宋体 / 思源黑体 / 霞鹜文楷 / 朱雀仿宋 / 975 圆体（各取常用 7,306 字子集，原字体名，SIL OFL 1.1）',
    'Adobe / Google / LXGW / TrionesType / 975Maru', 'https://openfontlicense.org', 'SIL OFL 1.1'],
];

// ---------- 关于页：仓库地址 ----------
// 走 /api/openurl：后端过域名白名单后用系统默认浏览器打开。
// 不用 <a href>（WebView 会自己跳走，壳里回不来），也不用 window.open（绕开白名单）。
const REPO_URL = 'https://github.com/moxingyuan88/jingshuge';
on('btnRepo', 'click', async () => {
  const el = $('repoNote');
  const say = (cls, text) => { if (el) { el.className = 'updtxt ' + cls; el.textContent = text; } };
  try {
    await api('/api/openurl', { method: 'POST', body: JSON.stringify({ url: REPO_URL }) });
    say('ok', '已在浏览器里打开仓库页。');
  } catch (e) {
    say('err', '打不开浏览器，地址是 ' + REPO_URL);
  }
});

(async function init() {
  try {
    const env = await api('/api/env');
    $('ver').textContent = 'v' + env.version;
    S.outDir = env.outDir; S.defaultOutDir = env.defaultOutDir; S.fmt = env.fmt || 'epub';
    // 自定义广告词 / 白名单：启动时先交给引擎，之后载入的书都按这套判
    S.adExtra = Array.isArray(env.adExtra) ? env.adExtra : [];
    S.adAllow = Array.isArray(env.adAllow) ? env.adAllow : [];
    if (E.setAdConfig) E.setAdConfig({ extra: S.adExtra, allow: S.adAllow });
    $('outDir').value = S.outDir;
    const r = document.querySelector(`input[name=fmt][value="${S.fmt}"]`);
    if (r) r.checked = true;
    updateExportHint();
  } catch (err) {
    note('loadNote', '无法连接本地服务：' + esc(err.message), 'err');
  }
  // 初始化停在第 1 步，等用户拖入文件
  S.rules = loadRulesFromStore();
  renderRules();
  resetTypo();
  applyExportDefaults();          // 第 5 步的目录选项先按设置里的默认值摆好
  applyDefaultFont();
  initCoverArt();
  if (window.Update) window.Update.initUI();   // 检查更新：只绑按钮，不发请求
  // ：启动时也能查（首次启动先问一次；开了以后一周最多一次）。
  // 地址没填时 boot() 直接返回 false，什么都不做 —— 装机版现在就是这状态。
  if (window.Update && window.Update.boot) window.Update.boot();
  gotoStep(1);

  $('credits').innerHTML = CREDITS.map(([n, d, a, u, l]) =>
    `<li><span class="tag info">${esc(l)}</span><span class="txt"><b>${esc(n)}</b>　${esc(d)}` +
    `<div class="mono">作者：${esc(a)}　·　<a href="${esc(u)}" target="_blank" rel="noopener">${esc(u)}</a></div></span></li>`).join('');
})();
