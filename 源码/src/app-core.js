/* 净书阁 · 前端逻辑
 * 解析用 engine.js（本地），打包用 epub.js，格式转换交给后端调 boko。
 */
'use strict';

const $ = (id) => document.getElementById(id);

// 安全绑定：元素不存在时只警告，不抛异常。
// 之前因为一个已删除的元素（#issues）导致整个脚本中断，后面所有按钮都没注册，
// 表现是「点了没反应」——这种错很难查，所以这里统一兜底。
function on(id, evt, fn) {
  const el = document.getElementById(id);
  if (!el) { console.warn('[绑定失败] 找不到元素 #' + id + '，事件 ' + evt + ' 未注册'); return null; }
  el.addEventListener(evt, fn);
  return el;
}
const E = window.TxtEngine;
const B = window.EpubBuilder || window.TxtEpub;
const EC = window.EpubChecker || null;
// 载入胶水与格式登记表。界面和命令行共用同一份（以前两边各抄一遍）。
const BF = window.BookFlow;
const FM = window.BookFormats;
const DOC = window.DocInput || null;   // DOCX / .doc / PDF 的文件头判据与读入（新增）

const S = {
  fileName: '', encoding: '', text: '', lines: [],
  // 这一本是从什么读进来的：'txt' 走引擎切章，'epub' 按自带目录还原
  kind: 'txt', size: 0,
  // 源格式（加 DOCX 用）：'txt' | 'docx' | 'epub'，只影响展示与解析提示
  srcType: 'txt',
  // DOCX 的 Word 标题样式给的行号集合（0 基）：解析时直接当章标题；TXT 为 null
  headHints: null,
  // 载入时的告警（DOCX 的表格 / 图片 / 脚注跳过计数），第 2 步展示
  loadWarn: [],
  // EPUB 专有信息（目录来源 / 正文文件数 / 读不出来的告警），第 2 步展示用
  epubMeta: null, epubWarn: [],
  // 正文插图（T7）：源 EPUB 里搬出来的图片 [{src,mime,bytes}]，导出时原样写进成品
  epubImages: [],
  // 自定义清理规则：只作用于导出时的正文段落副本，不动 S.vols / 行号
  rules: [], ruleEditId: null,
  vols: [], stats: null, bounds: null,
  // 这本书的章节是不是靠兜底规则认出来的（中文数字顿号 / Part.N / 裸编号）
  loose: false,
  cover: null, coverUrl: '',
  coverGen: false,          // 当前封面是不是「生成封面」画出来的（false = 用户自己的图）
  fmt: 'epub', outDir: '', defaultOutDir: '',
  // 用户自定义广告词 / 白名单：启动时从 /api/env 读，存 config.json
  adExtra: [], adAllow: [],
  busy: false,
  // 清理选项：由用户决定，默认清理（保持原有行为）
  // skipClean / typoClean 是「疑似标题未计入」「编号不连续」两项的默认，默认不清理。
  opts: { removeAds: true, removeSeps: true, joinHeaders: true, skipClean: false, typoClean: false },
  // 哪些边界是用户手动加的（可单独取消）
  manualLines: new Set(),
  // 问题项目的逐条状态：行号 → true（清除）/ false（保留）。
  // 没记录的行按它所属那一项的默认走。
  rowState: new Map(),
  // 载入时冻结的问题行清单。之后不管怎么清理，列表里的行都不变，
  // 每一行都能随时改回去 —— 否则清掉一行它就消失了，没法回退。
  snap: null,
  issueTouched: false,   // 用户自己点过分类没有（没点过时默认落在第一个有逐行内容的项上）
  splitCat: '',       // 并排视图当前分类（'i<下标>' 或 'merge'）
  splitAt: 1,         // 并排视图左栏原文的起始行（1 基）
  splitScroll: 0,     // 逐行勾选要重渲染，滚回原来的位置
};

// ---------- 全局设置 ----------
// 只放「全局默认」：输出目录/格式、主题、封面默认、新书的字体与目录选项、清理默认。
// 每一本的临时调整仍在第 3 / 5 步里做 —— 两处职责分开，流程不用变长。
// 存 localStorage（jsh.settings），换机器要重设；输出目录/格式仍在 config.json（后端管）。
const SET_KEY = 'jsh.settings';
const SET_VER = 2;              // 设置结构版本：起拿它做一次性迁移
const SET_DEF = {
  theme: 'system',           // light | dark | system（默认「自动」：跟着系统的深浅色走）
  font: 'none',              // none | song | hei | kai | fang | yuan | custom
  tocPage: false,
  chapterNav: false,
  tocLevel: 'auto',          // auto | 2 | 3
  clean: { removeAds: true, removeSeps: true, joinHeaders: true, skipClean: false, typoClean: false },
};

function loadSettings() {
  let o = {};
  try { o = JSON.parse(localStorage.getItem(SET_KEY) || '{}') || {}; } catch (e) { o = {}; }
  // 老版本只存了 jingshuge.theme（浅/深两态），第一次读设置时迁过来
  if (!o.theme) {
    try {
      const t = localStorage.getItem('jingshuge.theme');
      if (t === 'dark' || t === 'light') o.theme = t;
    } catch (e) { /* 隐私模式读不到就用默认 */ }
  }
  // 主题默认从「浅色」改成「自动」。老设置里是 'light' 的，绝大多数是以前的默认值
  // （根本没进设置选过）—— 一次性改成 system，让「自动」真正生效；明确选过 dark 的保留原样。
  // ver >= 2 之后不再迁移，用户之后再选浅色就是真的选浅色。
  if (o.theme === 'light' && !(o.ver >= SET_VER)) o.theme = 'system';
  if (!o.font) {
    try { o.font = localStorage.getItem('jsh.fontPreset') || 'none'; } catch (e) { o.font = 'none'; }
  }
  return {
    theme: ['light', 'dark', 'system'].includes(o.theme) ? o.theme : SET_DEF.theme,
    font: typeof o.font === 'string' ? o.font : SET_DEF.font,
    tocPage: typeof o.tocPage === 'boolean' ? o.tocPage : SET_DEF.tocPage,
    chapterNav: typeof o.chapterNav === 'boolean' ? o.chapterNav : SET_DEF.chapterNav,
    tocLevel: ['auto', '2', '3'].includes(o.tocLevel) ? o.tocLevel : SET_DEF.tocLevel,
    clean: Object.assign({}, SET_DEF.clean, o.clean || {}),
    ver: SET_VER,
  };
}
const SET = loadSettings();
function saveSettings() {
  try { localStorage.setItem(SET_KEY, JSON.stringify(SET)); } catch (e) { /* 存不下不影响本次 */ }
}
function defaultOpts() { return Object.assign({}, SET.clean); }

// ---------- 深浅色主题 ----------
// 只切 <html data-theme>，颜色全在 index.html 的 CSS 变量里，布局一个字不动。
// 三态：浅色 / 深色 / 跟随系统（SET.theme）；顶栏月亮按钮仍是快速切浅深。
// 切换加了「墨晕晕开」动效（View Transitions + 一团墨），不支持时自动退化成普通切换。
const THEME_KEY = 'jingshuge.theme';
function systemDark() {
  return !!(window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches);
}
function curTheme() {
  return document.documentElement.dataset.theme === 'dark' ? 'dark' : 'light';
}
function applyTheme(pref) {
  const p = ['light', 'dark', 'system'].includes(pref) ? pref : 'system';
  const dark = p === 'system' ? systemDark() : p === 'dark';
  if (dark) document.documentElement.dataset.theme = 'dark';
  else document.documentElement.removeAttribute('data-theme');
  const b = document.getElementById('btnTheme');
  if (b) {
    // 图标显示的是「现在是什么」，不是「点了会变成什么」（设计要求）：
    // 浅色 → 太阳，深色 → 月亮；自动模式在图标右下角挂一个 A。
    b.dataset.dark = dark ? '1' : '0';
    b.dataset.mode = p;
    b.classList.toggle('auto', p === 'system');
    const t = p === 'system'
      ? '跟随系统（现在是' + (dark ? '深色' : '浅色') + '）· 点一下改为手动'
      : (dark ? '切换为浅色' : '切换为深色');
    b.title = t;
    b.setAttribute('aria-label', t);
  }
  const seg = document.getElementById('setThemeSeg');
  if (seg) {
    seg.querySelectorAll('input[name=setTheme]').forEach((r) => { r.checked = r.value === p; });
  }
}

// 从按钮处晕开一团墨：切到深色是墨团，切回浅色是纸色团
function bloomInk(to, x, y) {
  const el = document.getElementById('inkBlob');
  if (!el) return;
  const root = document.documentElement;
  root.style.setProperty('--ink-x', x + 'px');
  root.style.setProperty('--ink-y', y + 'px');
  el.dataset.to = to;
  el.classList.remove('on');
  void el.offsetWidth;            // 重启动画（同一帧内加类不会重新触发）
  el.classList.add('on');
}

function switchTheme(origin) {
  const next = curTheme() === 'dark' ? 'light' : 'dark';
  const root = document.documentElement;
  const btn = document.getElementById('btnTheme');
  let x = window.innerWidth - 120, y = 40;
  if (origin && typeof origin.clientX === 'number' && origin.clientX) { x = origin.clientX; y = origin.clientY; }
  else if (btn) { const r = btn.getBoundingClientRect(); x = r.left + r.width / 2; y = r.top + r.height / 2; }
  const reduce = !!(window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches);
  const commit = () => {
    SET.theme = next;                 // 顶栏快速切换 = 明确选浅/深，退出「跟随系统」
    saveSettings();
    applyTheme(next);
    try { localStorage.setItem(THEME_KEY, next); } catch (e) { /* 隐私模式存不下不影响本次 */ }
  };
  if (btn) {
    btn.classList.toggle('spin', next === 'dark');
  }
  if (reduce || typeof document.startViewTransition !== 'function') { commit(); return; }
  root.style.setProperty('--ink-x', x + 'px');
  root.style.setProperty('--ink-y', y + 'px');
  try {
    const vt = document.startViewTransition(commit);
    if (vt && vt.finished && vt.finished.catch) vt.finished.catch(() => {});
  } catch (e) { commit(); }
  bloomInk(next, x, y);
}

(function initTheme() {
  applyTheme(SET.theme);
  const b = document.getElementById('btnTheme');
  if (b) b.addEventListener('click', (e) => switchTheme(e));
  // 跟随系统：系统主题变了就跟着换（只在 SET.theme === 'system' 时生效）
  if (window.matchMedia) {
    const mq = window.matchMedia('(prefers-color-scheme: dark)');
    const on = () => { if (SET.theme === 'system') applyTheme('system'); };
    if (mq.addEventListener) mq.addEventListener('change', on);
    else if (mq.addListener) mq.addListener(on);
  }
})();

// ---------- 小工具 ----------
function esc(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, (c) =>
    ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
function fmtBytes(n) {
  if (n < 1024) return n + ' B';
  if (n < 1048576) return (n / 1024).toFixed(1) + ' KB';
  return (n / 1048576).toFixed(2) + ' MB';
}
function fmtTime(ms) {
  const d = new Date(ms);
  const p = (x) => String(x).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}`;
}
// 后端适配层：Tauri 走 invoke，原型（Node 服务）走 fetch。
// 调用点统一用 api('/api/xxx', {method, body})，这里翻译成对应的后端命令。
// invoke 显式从 @tauri-apps/api 导入（模块原样随包放在 vendor/tauri-api/），
// 不再依赖 window.__TAURI__ —— withGlobalTauri 已关，页面里没有那个全局对象。
// 原型服务下这个模块照样能加载，只是 isTauri() 为 false，照旧走 fetch。
let tauriCore = null;
const tauriReady = import('./vendor/tauri-api/core.js')
  .then((m) => { tauriCore = m.isTauri() ? m : null; })
  .catch(() => { tauriCore = null; });
// 是不是装在 Tauri 壳里（原型服务 / 浏览器里为 false）
async function inTauri() { await tauriReady; return !!tauriCore; }

async function api(path, opt) {
  opt = opt || {};
  await tauriReady;
  if (tauriCore) {
    const inv = tauriCore.invoke;
    const u = new URL(path, 'http://x');
    const q = Object.fromEntries(u.searchParams);
    const body = opt.body ? JSON.parse(opt.body) : {};
    const m = opt.method || 'GET';

    // 路由表：/api/xxx → Tauri 命令名 + 参数
    if (u.pathname === '/api/env') return inv('env_info');
    if (u.pathname === '/api/export') {
      // 请求体是二进制的「4 字节 meta 长度 + meta JSON + EPUB 字节」，
      // Tauri 收到 Uint8Array 会按 raw body 交给 Rust，不再走 base64 + JSON。
      // Tauri 的 export_book 直接返回记录对象；Node 原型返回 {ok, rec}。
      // 这里统一包成 {ok:true, rec}，前端只认这一种结构。
      const rec = await inv('export_book', opt.bodyRaw);
      return { ok: true, rec };
    }
    if (u.pathname === '/api/history') {
      if (m === 'DELETE') { await inv('delete_history', { id: q.id }); return { ok: true }; }
      return { items: await inv('get_history') };
    }
    if (u.pathname === '/api/recheck') {
      const r = await inv('recheck_history');
      return { ok: true, fixed: r[0], gone: r[1] };
    }
    if (u.pathname === '/api/report') {
      const text = await inv('read_report', { id: q.id });
      try { return { ok: true, detail: JSON.parse(text) }; }
      catch (e) { throw new Error('检查结果读不出来'); }
    }
    if (u.pathname === '/api/reveal') {
      const mode = await inv('reveal', { path: body.path });
      return { ok: true, mode };
    }
    if (u.pathname === '/api/openurl') {
      // 打开系统浏览器（检查更新 → 去下载、关于页 → 仓库地址）；Rust 侧只放行白名单域名
      await inv('open_url', { url: body.url });
      return { ok: true };
    }
    if (u.pathname === '/api/conf') {
      // 自定义广告词 / 白名单：没传就原样保留，传了就整份替换
      const conf = await inv('save_config', { outDir: body.outDir, fmt: body.fmt,
        adExtra: body.adExtra, adAllow: body.adAllow });
      return { ok: true, conf };
    }
    throw new Error('未知接口 ' + u.pathname);
  }

  // 原型服务（开发用）：每个 /api 请求都带一次性 token。
  // token 由 server.js 启动时生成，并在它发回来的 index.html 里注入 window.__JSH_TOKEN__。
  const headers = Object.assign({}, opt.headers || {});
  if (typeof window.__JSH_TOKEN__ === 'string' && window.__JSH_TOKEN__) {
    headers['X-JSH-Token'] = window.__JSH_TOKEN__;
  }
  // 二进制导出体：fetch 不会替我们写 Content-Type，服务端靠它区分新旧请求
  if (opt.bodyRaw) headers['Content-Type'] = 'application/octet-stream';
  const r = await fetch(path, Object.assign({}, opt, {
    headers,
    body: opt.bodyRaw || opt.body,   // bodyRaw 是 Uint8Array；普通请求仍是 JSON 字符串
  }));
  const j = await r.json().catch(() => ({ error: '响应解析失败' }));
  if (!r.ok) throw new Error(j.error || ('HTTP ' + r.status));
  return j;
}

// ---------- 右键菜单 ----------
// 壳里的 WebView2 自带右键菜单（刷新 / 查看源代码 / 检查），不该出现在用户面前。
// 输入框要放行：第 4 步填书名、设置里填路径都得靠它复制粘贴。
document.addEventListener('contextmenu', (e) => {
  const t = e.target;
  if (t && t.closest && t.closest('input, textarea, [contenteditable]')) return;
  e.preventDefault();
});

// ---------- 视图切换 ----------
let curView = 'home';
document.querySelectorAll('nav button').forEach((b) => {
  b.addEventListener('click', () => {
    if (typeof closeSettings === 'function') closeSettings();   // 切页时把设置抽屉收起来
    document.querySelectorAll('nav button').forEach((x) => x.classList.remove('on'));
    document.querySelectorAll('.view').forEach((x) => x.classList.remove('on'));
    b.classList.add('on');
    curView = b.dataset.view;
    const v = $('v-' + curView);
    v.classList.add('on');
    // 切页也走同一条转场（原来是一帧硬切）
    v.classList.remove('enter');
    void v.offsetWidth;
    v.classList.add('enter');
    clearTimeout(v._enterT);
    v._enterT = setTimeout(() => v.classList.remove('enter'), 420);
    // 步骤条和底部导航只在「转换」视图出现
    $('stepper').classList.toggle('hide', curView !== 'home');
    $('stepnav').classList.toggle('hide', curView !== 'home');
    if (curView === 'history') loadHistory();
  });
});

// ---------- 步骤控制 ----------
// 六步：1 选择文件 → 2 章节分卷 → 3 清理正文 → 4 书籍信息 → 5 排版 → 6 导出
// 每步只显示自己的内容，页面不整体下滑；没满足条件不能进下一步。
const TOTAL_STEPS = 6;
let curStep = 1;
let toastTimer = 0, toastHideTimer = 0, toastPath = '';

function canLeave(step) {
  if (step === 1) return S.vols.length > 0;   // 必须先载入文件
  return true;
}

function gotoStep(n) {
  n = Math.max(1, Math.min(TOTAL_STEPS, n));
  if (n > curStep && !canLeave(curStep)) {
    note('loadNote', '请先拖入或选择一个 TXT / EPUB 文件。', 'err');
    return;
  }
  // 转场方向：往前进从右边滑进来，往后退从左边；停在原地不动就不做动画
  const dir = n > curStep ? 1 : (n < curStep ? -1 : 0);
  curStep = n;
  document.querySelectorAll('.step').forEach((el) => {
    const on = Number(el.dataset.step) === n;
    el.classList.toggle('hide', !on);
    el.classList.remove('enter', 'enter-back');
    if (on && dir !== 0) {
      void el.offsetWidth;                        // 先落一帧，动画才会重新触发
      el.classList.add(dir > 0 ? 'enter' : 'enter-back');
      clearTimeout(el._enterT);
      // 入场类只留一小会儿：之后这一步里再重绘内容，不会又闪一次
      el._enterT = setTimeout(() => el.classList.remove('enter', 'enter-back'), 420);
    }
  });
  // 步骤条状态
  document.querySelectorAll('.stp').forEach((el) => {
    const s = Number(el.dataset.step);
    el.classList.toggle('on', s === n);
    el.classList.toggle('done', s < n);
  });
  // 底部按钮
  $('btnPrev').disabled = n === 1;
  // 最后一步的按钮就是「导出」本身：点了导出，成功后自动回第 1 步，不需要再点一次。
  $('btnNext').textContent = n === TOTAL_STEPS ? '导出并完成' : '下一步';
  // 「下一步」不禁用：没载入文件时点了会给出提示，比让用户猜为什么点不动更好。
  $('btnNext').disabled = false;
  $('stepHint').textContent = `第 ${n} 步 / 共 ${TOTAL_STEPS} 步`;
  // 回到顶部，避免上一步的滚动位置带过来
  $('v-home').scrollTop = 0;
  if (n === 2) {
    // EPUB 的分卷是原书定的，界面上不给「加卷首」那套（加了也没用），整张卡片收起来
    const vc = $('volCard');
    if (vc) vc.classList.toggle('hide', S.kind === 'epub');
    renderCheck(); renderVolTable(); renderVolSearch($('volSearch').value); renderChapters();
    renderProjState();
  }
  if (n === 3) { renderIssues(); renderRules(); }
  if (n === 4) paintArt();          // 书名/作者可能刚被填上或被方案记忆恢复
  if (n === 5) renderTypoPreview(); // 预览用这本书的开头
  if (n === 6) updateExportHint();
}

on('btnPrev', 'click',  () => gotoStep(curStep - 1));
on('btnNext', 'click',  () => {
  if (curStep === TOTAL_STEPS) {
    // 最后一步：点按钮就是导出，导出成功后自动回第 1 步
    doExport();
  } else {
    gotoStep(curStep + 1);
  }
});

// 换一本：清空状态回到第 1 步
function resetAll() {
  S.fileName = ''; S.encoding = ''; S.text = ''; S.lines = [];
  S.kind = 'txt'; S.size = 0; S.epubMeta = null; S.epubWarn = []; S.epubImages = [];
  S.vols = []; S.stats = null; S.bounds = null;
  S.manualLines.clear();
  applyExportDefaults();          // 清理五项 / 目录页 / 章顶导航 / 目录层级 → 设置里的默认值
  S.rowState.clear();
  S.snap = null;
  S.issueTouched = false; curIssue = 0;
  S.splitCat = ''; S.splitAt = 1; S.splitScroll = 0;
  S.cover = null;
  if (S.coverUrl) { URL.revokeObjectURL(S.coverUrl); S.coverUrl = ''; }
  $('file').value = '';
  $('title').value = '';
  $('author').value = '';
  if ($('translator')) {
    $('translator').value = ''; $('publisher').value = ''; $('isbn').value = '';
    $('subjects').value = ''; $('language').value = 'zh-CN'; $('description').value = '';
  }
  $('coverPrev').innerHTML = '把图片<br>拖到这里';
  $('btnCoverRm').classList.add('hide');
  $('optTocPage').checked = false;
  $('optChapterNav').checked = false;
  if ($('ruleEdit')) { $('ruleEdit').classList.add('hide'); S.ruleEditId = null; note('ruleNote', ''); }
  $('card-picked').classList.add('hide');
  $('exportResult').innerHTML = '';
  $('doneCard').classList.add('hide');
  $('doneCard').classList.remove('on', 'out');
  clearTimeout(toastTimer); clearTimeout(toastHideTimer);
  resetTypo();
  note('coverNote', ''); note('loadNote', ''); note('projNote', ''); note('artNote', '');
  artApplied = false; artConfirm = false; S.coverGen = false; resetArtBtn();
  paintArt();
  renderCoverDiag(null);
  projRestoredFp = '';
}

