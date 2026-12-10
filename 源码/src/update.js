/* ============================================================================
 * 检查更新（T15 · a 档 + 「启动时查一次」）
 *
 * 做五件事：
 *   1. GET 一个 version.json、比版本号
 *   2. 用户点了按钮才查（a 档原样）
 *   3. **启动时也能查**：首次启动右上角问一次，开了才查，**一周最多一次**（第四十八棒·续）
 *   4. 有新版：关于页一行 + 说明（先显示三行、点开全看）+ 「关于」菜单上一个小红点
 *      再配一张右上角小卡（不弹框、不挡流程、20 秒自己收）
 *   5. 全程不下载、不安装、不写任何文件 —— 点「去下载」只是打开浏览器
 *
 * 两个地址先留空 —— 仓库建好（T13）之后填这里，别散在别处：
 *   VERSION_URL：仓库里的 version.json（raw 地址或任意静态托管）
 *   PAGE_URL   ：兜底下载页（一般是 Releases 页；version.json 里写了 url 就用它）
 *   地址空着时：自动检查与首次询问**一律不启动**（问了也没用），界面点了按钮只回「地址还没填」。
 *
 * 失败必须无害：断网 / 超时 / 404 / 返回不是 JSON / 字段缺失，一律只回一行灰字，
 * 不弹框、不挡导出（见 待做清单 T15「a 档要守的线」）。
 * ========================================================================== */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.Update = factory();
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  // 两个地址（第五十棒接真仓库时定）：**GitHub raw 优先，jsdelivr CDN 兜底**。
  // 国内网络访问 raw.githubusercontent.com 时不时会抽（实测这台机器第一次就超时，
  // 换 IPv4 又通了），而 cdn.jsdelivr.net 一般更稳。两个都超时才算失败。
  // 仓库：https://github.com/moxingyuan88/jingshuge
  const VERSION_URLS = [
    'https://raw.githubusercontent.com/moxingyuan88/jingshuge/main/version.json',
    'https://cdn.jsdelivr.net/gh/moxingyuan88/jingshuge@main/version.json',
  ];
  const VERSION_URL = VERSION_URLS[0];   // 兼容旧的单地址引用（--json / 验收脚本读它）
  const PAGE_URL = 'https://github.com/moxingyuan88/jingshuge/releases';
  const TIMEOUT = 3000;     // 单次 3 秒；两个地址最多 6 秒，安静失败
  const WEEK = 7 * 24 * 3600 * 1000;   // 自动检查的节流：一周一次（用户定的）
  const ASK_DELAY = 1500;   // 启动后多久问「要不要自动检查」
  const CHECK_DELAY = 3000; // 启动后多久真去查（别抢启动那一下）
  const CARD_MS = 20000;    // 右上角小卡自己收起来的时间

  const K_PREF = 'jsh.upd.pref';   // '1' 开 / '0' 关 / 空 = 还没问过
  const K_LAST = 'jsh.upd.last';   // 上次自动检查的时间戳
  const K_SEEN = 'jsh.upd.seen';   // 见过的远端版本（红点用，撑过重启）

  /** 存不下（隐私模式 / Node 里没有 localStorage）就退回内存，不影响本次会话 */
  const mem = {};
  function LS() { try { return typeof localStorage !== 'undefined' ? localStorage : null; } catch (e) { return null; } }
  function store(k, v) { const ls = LS(); try { if (ls) ls.setItem(k, v); else mem[k] = v; } catch (e) { mem[k] = v; } }
  function read(k) {
    const ls = LS();
    try { const v = ls ? ls.getItem(k) : mem[k]; return v == null ? '' : v; }
    catch (e) { return mem[k] || ''; }
  }

  /** '0.9.3' / 'v0.9.3' / '0.9.3-beta.1' → {nums:[0,9,3], pre:'beta.1'}；认不出返回 null */
  function parseVer(s) {
    if (typeof s !== 'string') return null;
    const m = /^v?(\d{1,4})\.(\d{1,4})\.(\d{1,4})(?:-([0-9A-Za-z.-]{1,20}))?$/.exec(s.trim());
    if (!m) return null;
    return { nums: [+m[1], +m[2], +m[3]], pre: m[4] || '' };
  }

  /** a>b → 1；a<b → -1；相等或认不出 → 0（认不出就不提示，宁可不打扰） */
  function cmpVer(a, b) {
    const x = parseVer(a), y = parseVer(b);
    if (!x || !y) return 0;
    for (let i = 0; i < 3; i++) {
      if (x.nums[i] !== y.nums[i]) return x.nums[i] > y.nums[i] ? 1 : -1;
    }
    if (x.pre === y.pre) return 0;
    if (!x.pre) return 1;          // 正式版 > 预发布
    if (!y.pre) return -1;
    return x.pre > y.pre ? 1 : -1;
  }

  /** 只认 http / https —— 远端给个 javascript: 也别指望程序去打开它 */
  function safeUrl(u) {
    const s = typeof u === 'string' ? u.trim() : '';
    return /^https?:\/\//i.test(s) ? s : '';
  }

  /** 远端字段归一化；版本号不合法就整条作废（返回 null = shape 错误） */
  function normalize(obj, fallbackUrl) {
    if (!obj || typeof obj !== 'object') return null;
    const raw = typeof obj.version === 'string' ? obj.version.trim() : '';
    const pv = parseVer(raw);
    if (!pv) return null;
    return {
      version: raw.replace(/^v/i, ''),
      url: safeUrl(obj.url) || safeUrl(fallbackUrl),
      // 说明放宽到 2000 字：会折叠显示，长一点才有「展开」的意义（a 档是 300）
      notes: typeof obj.notes === 'string' ? obj.notes.trim().slice(0, 2000) : '',
      date: typeof obj.date === 'string' ? obj.date.trim().slice(0, 20) : '',
    };
  }

  /** 界面上显示的是 #ver（env_info 给的真版本号）；取不到就返回空串 */
  function currentVersion() {
    try {
      if (typeof document === 'undefined') return '';
      const el = document.getElementById('ver');
      const m = /(\d+\.\d+\.\d+)/.exec((el && el.textContent) || '');
      return m ? m[1] : '';
    } catch (e) { return ''; }
  }

  /**
   * check({url, page, current, timeout}) → 统一结构
   *   {state:'unconfigured'}                       没配地址，没发请求
   *   {state:'latest'|'older'}                     不用提示
   *   {state:'newer', latest, url, notes, date}    有新版本
   *   {state:'error', reason:'timeout'|'http'|'parse'|'shape'|'network'}
   * opts.url 只给验收用（打假响应），正常调用一律走 VERSION_URL。
   */
  async function check(opts) {
    opts = opts || {};
    const current = opts.current || currentVersion();
    // opts.url 显式给了就只打那一个（验收用）；传空串表示「当作没配地址」
    const urls = opts.url != null ? (opts.url ? [opts.url] : []) : VERSION_URLS;
    if (!urls.length) return { state: 'unconfigured', current };
    let last = null;
    for (const url of urls) {
      const r = await checkOne(url, opts, current);
      if (r.state !== 'error') return r;   // 拿到合法结果就停（或 latest/older/newer）
      last = r;
    }
    return last;                            // 两个都失败：返回最后一次的错误
  }

  /** 打一个地址。抽出来是为了「多个镜像依次试」，逻辑与原来单地址完全一致 */
  async function checkOne(url, opts, current) {
    const timeout = opts.timeout || TIMEOUT;
    const ctl = typeof AbortController === 'function' ? new AbortController() : null;
    const timer = ctl ? setTimeout(() => ctl.abort(), timeout) : 0;
    try {
      const r = await fetch(url, {
        method: 'GET',
        cache: 'no-store',
        signal: ctl ? ctl.signal : undefined,
      });
      if (!r.ok) return { state: 'error', reason: 'http', status: r.status, current };
      const text = await r.text();
      let data;
      try { data = JSON.parse(text); } catch (e) { return { state: 'error', reason: 'parse', current }; }
      const info = normalize(data, opts.page || PAGE_URL);
      if (!info) return { state: 'error', reason: 'shape', current };
      const c = cmpVer(info.version, current);
      if (c > 0) {
        return { state: 'newer', current, latest: info.version, url: info.url, notes: info.notes, date: info.date };
      }
      return { state: c < 0 ? 'older' : 'latest', current, latest: info.version };
    } catch (e) {
      const aborted = !!(ctl && ctl.signal.aborted);
      return { state: 'error', reason: aborted ? 'timeout' : 'network', current };
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  // ------------------------------------------------------------ 自动检查的偏好
  /** '' = 还没问过；'1' = 开着；'0' = 关了 */
  function pref() { const v = read(K_PREF); return v === '1' || v === '0' ? v : ''; }

  function setPref(on) {
    store(K_PREF, on ? '1' : '0');
    if (!on) {                       // 关掉时把红点也收了，免得留个解释不清的点
      try { localStorage.removeItem(K_SEEN); } catch (e) { delete mem[K_SEEN]; }
      dot(false);
    }
    return pref();
  }

  function lastChecked() { const n = Number(read(K_LAST)); return Number.isFinite(n) && n > 0 ? n : 0; }

  function markChecked(now) { store(K_LAST, String(now || Date.now())); }

  /** 该不该自动查：开着 && 距上次 ≥ 一周（一周只看一次，别每次开程序都打一次网） */
  function shouldAuto(now) {
    if (pref() !== '1') return false;
    const t = Number.isFinite(now) ? now : Date.now();
    return t - lastChecked() >= WEEK;
  }

  /**
   * autoCheck({url, now, force}) → check 的结果，或 {state:'skipped'}
   * 自动路径走这里：节流、记时间、有新版时点红点并把版本号记住。
   * force:true 只给「用户刚点了开启」这种明确的动作。
   */
  async function autoCheck(opts) {
    opts = opts || {};
    const now = Number.isFinite(opts.now) ? opts.now : Date.now();
    if (!opts.force && !shouldAuto(now)) return { state: 'skipped' };
    let r;
    try { r = await check(opts); } catch (e) { r = { state: 'error', reason: 'network' }; }
    markChecked(now);
    if (r.state === 'newer') { store(K_SEEN, r.latest); dot(true); }
    return r;
  }

  // ------------------------------------------------------------ 界面
  let lastUrl = '';
  let cardTimer = 0;

  function setText(id, text) {
    const el = typeof document !== 'undefined' ? document.getElementById(id) : null;
    if (el) el.textContent = text;
  }
  function el(id) { return typeof document !== 'undefined' ? document.getElementById(id) : null; }

  /** 「关于」菜单上那个小红点；记住的版本号撑过重启，别一开程序就没了。
   *  返回「改到了没有」——没有这个元素（Node / 老界面）就 false，调用方不用判断。 */
  function dot(on) {
    const d = el('updDot');
    if (!d) return false;
    d.classList.toggle('hide', !on);
    return true;
  }
  function dotFromStore() { return dot(!!read(K_SEEN)); }

  function showToast(id, on) {
    const t = el(id);
    if (!t) return false;
    t.classList.remove('hide');
    // 下一帧加 .on，过渡动画才走得到
    setTimeout(() => t.classList.add('on'), 16);
    return true;
  }
  function hideToast(id) {
    const t = el(id);
    if (!t) return false;
    t.classList.remove('on');
    setTimeout(() => t.classList.add('hide'), 300);
    return true;
  }

  /** 右上角「发现了新版本」小卡。导出完成浮层也在这个角，同时出现就先不弹卡（只留红点） */
  function showNew(r) {
    if (!r || r.state !== 'newer') return false;
    const box = el('updCardBox');
    const done = el('doneCard');
    if (done && done.classList.contains('on')) return false;
    if (!box) return false;
    lastUrl = r.url || '';
    const v = 'v' + r.latest;
    box.innerHTML =
      '<div class="toast-tt">有新版 <b>' + esc(v) + '</b></div>' +
      (r.notes ? '<div class="toast-note clamp">' + esc(r.notes) + '</div>' : '') +
      '<div class="toast-acts">' +
        '<button class="btn sm primary" id="updCardGo" type="button">去下载</button>' +
        '<button class="btn sm ghost" id="updCardSee" type="button">查看说明</button>' +
      '</div>';
    showToast('updCard');
    clearTimeout(cardTimer);
    cardTimer = setTimeout(() => hideToast('updCard'), CARD_MS);
    return true;
  }

  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, (c) =>
      ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  /** 首次启动问一次：右上角小卡，两个按钮；× 等于「先不用」 */
  function showAsk() {
    if (pref()) return false;                 // 问过了就别再问
    if (!showToast('updAsk')) return false;
    return true;
  }

  function closeAsk(answer) {
    if (answer === 'on' || answer === 'off') setPref(answer === 'on');
    hideToast('updAsk');
    return pref();
  }

  /** 关于页那一行 + 说明（三行折叠 → 展开）+ 红点 */
  function render(r) {
    const go = el('updGo');
    const notes = el('updNotes');
    const note = el('updNote');
    const more = el('updMore');
    if (note) note.className = 'updtxt';
    if (notes) { notes.textContent = ''; notes.classList.add('hide'); notes.classList.remove('open'); }
    if (more) { more.classList.add('hide'); more.textContent = '展开说明'; }
    if (go) { go.classList.add('hide'); go.textContent = '去下载'; }
    lastUrl = '';

    if (r.state === 'unconfigured') {
      setText('updNote', '更新地址还没填。');
      return;
    }
    if (r.state === 'error') {
      if (note) note.className = 'updtxt err';
      setText('updNote', '检查失败，稍后再试。');
      return;
    }
    const v = r.latest ? ' v' + r.latest : '';
    if (r.state === 'newer') {
      if (note) note.className = 'updtxt new';
      setText('updNote', '有新版本' + v + '。');
      if (r.notes && notes) {
        notes.textContent = r.notes;
        notes.classList.remove('hide');
        // 装得下三行就不给「展开」按钮，免得点了一下什么都没变。
        // 量的办法：先按全量排一次（临时 open）拿到 scrollHeight，再折回去 ——
        // 直接读 try 会被 -webkit-line-clamp 影响，量不准。
        if (more) {
          notes.classList.add('open');
          const full = notes.scrollHeight;
          const lh = parseFloat(getComputedStyle(notes).lineHeight) || 20;
          notes.classList.remove('open');
          if (full > lh * 3 + 2) more.classList.remove('hide');
        }
      }
      lastUrl = r.url || '';
      if (go) {
        if (lastUrl) {
          go.textContent = '去下载' + v;
          go.classList.remove('hide');
        } else {
          setText('updNote', '有新版本' + v + '，还没配下载地址。');
        }
      }
      dot(true);
      return;
    }
    // latest / older（本地是开发版）：都不提示“更新”。older 时别把远端的低版本说成“最新版”
    if (note) note.className = 'updtxt ok';
    setText('updNote', '已是最新版' + (r.current ? ' v' + r.current : '') + '。');
  }

  /** 打开浏览器（原型服务里是空操作，免得 e2e 一跑弹一堆窗口） */
  async function openUrl(url) {
    if (!url) return false;
    try {
      await api('/api/openurl', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ url }),
      });
      return true;
    } catch (e) { return false; }
  }

  function openAbout() {
    const close = el('setClose');
    const drawer = el('setDrawer');
    if (drawer && drawer.classList.contains('open') && close) close.click();
    const b = document.querySelector('nav button[data-view="about"]');
    if (b) { b.click(); return true; }
    return false;
  }

  function initUI() {
    if (typeof document === 'undefined') return false;
    const btn = el('updCheck');
    if (!btn) return false;

    btn.addEventListener('click', async () => {
      if (btn.disabled) return;
      const label = btn.textContent;
      btn.disabled = true;
      btn.textContent = '检查中…';
      setText('updNote', '正在检查…');
      let r;
      try { r = await check(); }
      catch (e) { r = { state: 'error', reason: 'network' }; }
      btn.disabled = false;
      btn.textContent = label;
      render(r);
      if (r.state !== 'unconfigured' && r.state !== 'error') markChecked(Date.now());
    });

    const go = el('updGo');
    if (go) {
      go.addEventListener('click', async () => {
        if (!lastUrl) return;
        const okOpen = await openUrl(lastUrl);
        setText('updNote', okOpen ? '已在浏览器里打开下载页。' : '打不开浏览器，地址：' + lastUrl);
      });
    }

    // 说明：先显示三行，点开全看
    const more = el('updMore');
    if (more) {
      more.addEventListener('click', () => {
        const n = el('updNotes');
        if (!n) return;
        const open = n.classList.toggle('open');
        more.textContent = open ? '收起说明' : '展开说明';
      });
    }

    // 首次询问
    const yes = el('updAskYes'), no = el('updAskNo'), askX = el('updAskX');
    if (yes) yes.addEventListener('click', async () => {
      closeAsk('on');
      // 用户刚说要，就当场查一次（不等一周，也别等下次启动）
      const r = await autoCheck({ force: true });
      if (r.state === 'newer') showNew(r);
    });
    if (no) no.addEventListener('click', () => closeAsk('off'));
    if (askX) askX.addEventListener('click', () => closeAsk('off'));

    // 右上角小卡上的两个按钮 + 关闭
    const cardX = el('updCardX');
    if (cardX) cardX.addEventListener('click', () => hideToast('updCard'));
    const cardBox = el('updCardBox');
    if (cardBox) cardBox.addEventListener('click', async (e) => {
      const t = e.target;
      if (t && t.id === 'updCardGo') {
        const okOpen = await openUrl(lastUrl);
        if (!okOpen) { openAbout(); }
        hideToast('updCard');
      } else if (t && t.id === 'updCardSee') {
        hideToast('updCard');
        openAbout();
      }
    });

    return true;
  }

  /**
   * 启动时挂一下：
   *   地址没填 → 什么都不做（问了也没用，装机版现在就这状态）
   *   没问过 → 1.5 秒后问一次
   *   开着且距上次 ≥ 一周 → 3 秒后静默查（不成功也安静，只记时间）
   * 返回 false 表示这次启动没有挂任何东西。
   */
  function boot(opts) {
    opts = opts || {};
    if (typeof document === 'undefined') return false;
    dotFromStore();
    // 地址空着就完全不启动（问了也没用）；现在仓库建好、两个地址都填上了
    const hasUrl = opts.url != null ? !!opts.url : VERSION_URLS.length > 0;
    if (!hasUrl) return false;
    if (!pref()) {
      setTimeout(() => showAsk(), opts.askDelay != null ? opts.askDelay : ASK_DELAY);
      return true;
    }
    if (shouldAuto(opts.now)) {
      setTimeout(async () => {
        const r = await autoCheck(opts);
        if (r.state === 'newer') showNew(r);
      }, opts.checkDelay != null ? opts.checkDelay : CHECK_DELAY);
    }
    return true;
  }

  return {
    VERSION_URL, VERSION_URLS, PAGE_URL, TIMEOUT, WEEK,
    parseVer, cmpVer, normalize, check, currentVersion,
    pref, setPref, lastChecked, markChecked, shouldAuto, autoCheck,
    render, showNew, showAsk, closeAsk, dot, dotFromStore, boot,
    initUI, openAbout, hideToast,
  };
});
