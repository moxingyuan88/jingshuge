/* ============================================================================
 * 第 1 步载入：TXT / EPUB、已载入摘要、检查结果
 *
 * 由 app.js（3,055 行）按分区整段拆开，正文一个字符都没改。
 * 来源：app.js 第 369–617 行（原文件已移到 _拆分前备份\拆app前\）
 * 加载顺序见 index.html：core → load → clean → review → book → export → type → vol → shell
 * ========================================================================== */
'use strict';
// ---------- 载入 TXT ----------
on('drop', 'click',  () => $('file').click());
on('file', 'change',  (e) => {
  const f = e.target.files[0];
  if (f) loadFile(f);
});
['dragenter', 'dragover'].forEach((ev) =>
  $('drop').addEventListener(ev, (e) => { e.preventDefault(); $('drop').classList.add('over'); }));
['dragleave', 'drop'].forEach((ev) =>
  $('drop').addEventListener(ev, (e) => { e.preventDefault(); $('drop').classList.remove('over'); }));
on('drop', 'drop',  (e) => {
  e.stopPropagation();
  const f = e.dataTransfer.files[0];
  if (f) loadFile(f);
});
// 整个窗口也接受拖放（含封面图）
window.addEventListener('dragover', (e) => e.preventDefault());
window.addEventListener('drop', (e) => {
  e.preventDefault();
  const f = e.dataTransfer.files[0];
  if (!f) return;
  if (/\.(txt|epub|docx|doc|pdf)$/i.test(f.name)) loadFile(f);
  else if (f.type.startsWith('image/')) setCoverFile(f);
});

function note(id, html, cls) {
  const el = $(id);
  if (!html) { el.classList.add('hide'); el.innerHTML = ''; return; }
  el.className = 'note' + (cls ? ' ' + cls : '');
  el.innerHTML = html;
}

// 载入上限：一次性 arrayBuffer 进内存没有上限，一个 2 GB 的 TXT
// 能让整个界面直接 OOM 崩掉。超过这个数就明确拒绝，并告诉用户怎么办。
const MAX_LOAD = 200 * 1024 * 1024;

// 载入过程反馈：落书区进入「读取中」状态，下面一条来回走的墨条 + 阶段文案。
// 以前只有一句「正在读取与体检…」，29 万行的书要等一两秒，界面一点变化都没有。
function loadBusy(text) {
  const row = $('loadRow'), txt = $('loadText'), drop = $('drop');
  if (!row || !txt || !drop) return;
  if (!text) {
    row.classList.add('hide');
    drop.classList.remove('busy');
    return;
  }
  txt.textContent = text;
  row.classList.remove('hide');
  drop.classList.add('busy');
}

async function loadFile(file) {
  try {
    if (file && file.size > MAX_LOAD) {
      note('loadNote', `这个文件 ${fmtBytes(file.size)}，超过 ${fmtBytes(MAX_LOAD)} 上限读不了。`
        + '可以先切成几本，或用命令行版分批处理（命令行没有这个限制）。', 'err');
      return;
    }
    note('loadNote', '');
    loadBusy('正在读取文件…');
    const buf = await file.arrayBuffer();
    const u8 = new Uint8Array(buf);
    loadBusy('正在认格式、切分卷章…');

    // 认格式只问 formats.js（与命令行同一份判据）。
    // 加一种输入格式 = 在 formats.js 注册一个适配器、读出同一种「书模型」，这里一行不用改。
    // 加 DOCX 就是这么加的：本文件只多传了一个 DOC（docin.js）。
    const src = FM.detect(file.name, u8, BF, DOC);
    const book = await src.read(u8, { engine: E, reader: window.EpubReader, flow: BF, doc: DOC });
    loadBusy('');
    if (book.kind === 'epub') { await applyEpubBook(file, book, u8); return; }
    applyTxtBook(file, book, u8);
  } catch (err) {
    loadBusy('');
    note('loadNote', '读取失败：' + esc(err.message), 'err');
  }
}

// TXT / DOCX 载入。book = { kind:'txt', srcType?, encoding, text, lines, hints?, warnings?, title?, author? }
function applyTxtBook(file, book, u8) {
  S.kind = 'txt';
  S.size = u8.length;
  S.epubMeta = null;
  S.epubWarn = [];
  S.epubImages = [];
  S.epubChapters = [];
  S.epubSourceBounds = [];
  note('epubIssueNote', '');
  S.fileName = file.name;
  S.encoding = book.encoding;
  S.text = book.text;
  S.lines = book.lines;
  S._hash = null;              // 换书：内容指纹作废
  // DOCX：Word 标题样式给的行号，解析时直接当章标题；TXT 没有这两个字段
  S.srcType = book.srcType || 'txt';
  S.headHints = book.hints || null;
  S.loadWarn = book.warnings || [];

  S.bounds = autoBounds();
  S.manualLines.clear();
  // 换书了：上一本的逐行改动和冻结清单都得扔掉，否则会套到这一本上；
  // 清理五项 / 目录页 / 章顶导航回到「设置」里的默认值（这本存过方案的话，下面 applyProject 会覆盖）。
  S.rowState.clear();
  S.snap = null;
  S.splitCat = ''; S.splitFocus = 0; S.splitAt = 1; S.splitScroll = 0;   // 换书了，并排视图回到第一行
  applyExportDefaults();
  applyDefaultFont();
  // 自动分出来的卷如果没卷名，往前找找看有没有独立的卷名行
  // 单卷书不猜：只有一卷时「第1卷」不该有名字，往前找只会抓到「作者：辰东」这类页眉
  if (S.bounds.length > 1) {
    S.bounds.forEach((b) => { if (!b.name) b.name = guessVolName(b.line); });
  }
  // wantAdLines：紧跟着要 collectSamples，面板要列「引擎按广告处理的行」
  S.adFreq = E.buildAdFreq ? E.buildAdFreq(S.lines) : null;
  const r = E.parse(S.lines, S.bounds, null, Object.assign(parseOpts(), { wantAdLines: true, adFreq: S.adFreq }));
  S.vols = r.vols;
  S.stats = r.stats;
  S.loose = !!r.loose;
  E.splitSpecial(S.vols);
  collectSamples();
  freezeIssues();

  const meta = BF.inferMetadata(file.name, S.lines, book);
  $('title').value = meta.title;
  $('author').value = meta.author;

  // 这本以前存过方案？把分卷 / 清理选择 / 书籍信息 / 排版都套回来
  const pj = readProject(projFingerprint());
  if (pj) applyProject(pj);

  note('loadNote', '');
  renderPicked();
  // 载入成功后自动进第 2 步
  gotoStep(2);
}

// ---------------------------------------------------------------- EPUB 输入
// 认 EPUB 的判据在 bookflow.js（isEpubBytes），界面与命令行共用一份，不再抄第二遍。
// EPUB 走另一条路：不跑引擎、不认清理项，卷章完全按原书目录还原。
// book = { kind:'epub', title, author, vols, meta, warnings, images, cover }
async function applyEpubBook(file, book, u8) {
  S.kind = 'epub';
  S.size = u8.length;
  S.fileName = file.name;
  S.encoding = 'EPUB';
  // 换书了：DOCX 留下的标题提示与告警不能带到 EPUB 上
  S.srcType = 'epub';
  S.headHints = null;
  S.loadWarn = [];
  S.text = '';
  S.lines = [];
  S._hash = null;              // 换书：内容指纹作废
  S.epubChapters = book.vols.flatMap((volume) => volume.chapters || []);
  S.bounds = [];
  let chapterAt = 0;
  for (const volume of book.vols) {
    if (!volume.chapters || !volume.chapters.length) continue;
    S.bounds.push({ line: chapterAt, name: volume.name || '' });
    chapterAt += volume.chapters.length;
  }
  if (!S.bounds.length) S.bounds = [{ line: 0, name: '' }];
  S.epubSourceBounds = S.bounds.map((bound) => ({ ...bound }));
  S.manualLines = new Set(S.bounds.slice(1).map((bound) => bound.line));
  S.rowState.clear();
  S.snap = { all: [], ads: [], seps: [], heads: [], skip: [], typo: [] };
  applyExportDefaults();
  applyDefaultFont();
  S.vols = BF.groupEpubChapters(S.epubChapters, S.bounds);
  let chars = 0;
  for (const v of book.vols) chars += v.chars || 0;
  S.stats = { ads: 0, seps: 0, headers: 0, joins: 0, folded: 0, skip: [], typo: [], titles: 0, bodyChars: chars };
  S.loose = false;
  S.epubMeta = book.meta;
  S.epubWarn = book.warnings;
  S.epubImages = book.images;
  S.issueItems = [];

  const meta = BF.inferMetadata(file.name, [], book);
  $('title').value = meta.title;
  $('author').value = meta.author;

  // 封面直接继承原书（仍走「缩放/转 JPG」那套流程，跟手动选封面结果一致）
  if (book.cover && book.cover.bytes && book.cover.bytes.length) {
    try {
      const ext = book.cover.mime === 'image/png' ? 'png' : 'jpg';
      await setCoverFile(new File([book.cover.bytes], 'cover.' + ext, { type: book.cover.mime }));
    } catch (e) { /* 封面处理失败不影响转换 */ }
  }

  // 这本 EPUB 以前存过方案？恢复书名、封面、排版与用户自定义分卷。
  const pj = readProject(projFingerprint());
  if (pj) applyProject(pj);

  note('loadNote', '');
  renderPicked();
  gotoStep(2);
}

// 第 1 步：显示已载入的文件摘要
function renderPicked() {
  const s1 = $('step1');
  if (!S.vols.length) {
    $('card-picked').classList.add('hide');
    if (s1) s1.classList.remove('has-book');
    return;
  }
  let chs = 0;
  for (const v of S.vols) chs += v.chapters.length;
  const isEpub = S.kind === 'epub';
  const cells = [
    ['文件名', S.fileName],
    ['来源', isEpub ? 'EPUB' : S.encoding],
    ['大小', fmtBytes(isEpub ? S.size : S.text.length)],
    [isEpub ? '还原章节' : '识别章节', chs.toLocaleString() + ' 章'],
  ];
  $('pickedStats').innerHTML = cells.map(([k, v]) =>
    `<div class="stat"><div class="k">${esc(k)}</div>` +
    `<div class="v${String(v).length > 9 ? ' sm' : ''}" title="${esc(v)}">${esc(v)}</div></div>`).join('');
  $('card-picked').classList.remove('hide');
  // 有书了就把拖放区收窄，别让摘要浮在一整屏空白下面
  if (s1) s1.classList.add('has-book');
}

function guessTitle() {
  for (let i = 0; i < Math.min(10, S.lines.length); i++) {
    const s = S.lines[i].trim();
    const m = /^书名[:：]\s*(.+)$/.exec(s);
    if (m) return m[1].replace(/[《》]/g, '').trim();
  }
  return '';
}
function guessAuthor() {
  for (let i = 0; i < Math.min(10, S.lines.length); i++) {
    const s = S.lines[i].trim();
    const m = /^作者[:：]\s*(.+)$/.exec(s);
    if (m) return m[1].replace(/[。，]$/, '').trim();
  }
  return '';
}

// ---------- 渲染（按步骤拆分，各自独立）----------
function chapterStats() {
  let chs = 0, chars = 0;
  for (const v of S.vols) { chs += v.chapters.length; chars += v.chars || 0; }
  return { chs, chars, avg: chs ? Math.round(chars / chs) : 0 };
}

// 第 2 步：文档检查
function renderCheck() {
  if (!S.stats) return;
  const st = S.stats;
  const { chs, chars, avg } = chapterStats();

  if (S.kind === 'epub') {
    const meta = S.epubMeta || {};
    const srcName = { nav: 'EPUB3 目录（nav）', ncx: 'EPUB2 目录（ncx）', none: '没找到目录' }[meta.tocSource] || '';
    const cells = [
      ['来源', 'EPUB', 'good'],
      ['目录来源', srcName, meta.tocSource === 'none' ? 'bad' : 'good'],
      ['正文文件', (meta.docs || 0).toLocaleString(), ''],
      ['卷数', S.vols.length, S.vols.length > 1 ? 'good' : '', 1],
      ['章节数', chs.toLocaleString(), chs < 30 ? 'bad' : 'good', 1],
      ['总字数', chars.toLocaleString(), '', 1],
      ['平均字/章', avg.toLocaleString(), avg > 25000 ? 'bad' : ''],
      // 正文插图（T7）：只有原书真带图才多这一格，没图的书界面与旧版一致
      ...((S.epubImages || []).length ? [['正文插图', S.epubImages.length + ' 张', 'good']] : []),
    ];
    $('stats').innerHTML = cells.map(([k, v, c, big]) =>
      `<div class="stat ${c}${big ? ' big' : ''}"><div class="k">${esc(k)}</div>` +
      `<div class="v${String(v).length > 9 ? ' sm' : ''}" title="${esc(v)}">${esc(v)}</div></div>`).join('');

    const notes = [['ok',
      '这是 <b>EPUB</b>：卷章按原书目录还原，正文重新排版，不需要清理广告。']];
    if (meta.tocSource === 'none') {
      notes.push(['warn', '原书没有目录，只能按正文顺序切章，建议到第二步的章节表里核一遍。']);
    }
    for (const w of S.epubWarn) notes.push(['warn', esc(w)]);
    $('checkNotes').innerHTML = notes.map(([c, h]) => `<div class="note ${c}">${h}</div>`).join('');
    return;
  }

  const cells = [
    ['编码', S.encoding, ''],
    ['行数', S.lines.length.toLocaleString(), ''],
    ['卷数', S.vols.length, S.vols.length > 1 ? 'good' : '', 1],
    ['章节数', chs.toLocaleString(), chs < 30 ? 'bad' : 'good', 1],
    ['平均字数', avg.toLocaleString(), avg > 25000 ? 'bad' : '', 1],
    ...(st.sections ? [['小节', st.sections.toLocaleString(), '']] : []),
    ['清除广告', st.ads, ''],
    ['清除分隔线', st.seps, ''],
    ['修页眉', st.headers, ''],
    ['像标题', st.skip.length, st.skip.length > 20 ? 'bad' : ''],
  ];
  $('stats').innerHTML = cells.map(([k, v, c, big]) =>
    `<div class="stat ${c}${big ? ' big' : ''}"><div class="k">${esc(k)}</div>` +
    `<div class="v${String(v).length > 9 ? ' sm' : ''}" title="${esc(v)}">${esc(v)}</div></div>`).join('');

  const notes = [];
  if (S.srcType === 'docx') {
    notes.push(['ok', '这是 <b>DOCX</b>：按段落切正文，Word 的标题样式直接当章标题。']);
  }
  if (chs < 30) {
    notes.push(['err', `只识别出 <b>${chs}</b> 章。书里几乎没有「第X章」这类标题，先打开源文件看看。`]);
  }
  if (avg > 25000 && chs >= 30) {
    notes.push(['warn', `平均每章 <b>${avg.toLocaleString()}</b> 字，可能漏了标题。`]);
  }
  if (S.vols.length > 1) {
    notes.push(['ok', `识别出 <b>${S.vols.length}</b> 卷，卷名取自原文。`]);
  }
  for (const w of (S.loadWarn || [])) notes.push(['warn', esc(w)]);
  $('checkNotes').innerHTML = notes.map(([c, h]) => `<div class="note ${c}">${h}</div>`).join('');
}
