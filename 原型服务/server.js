/* 净书阁 · 原型服务端
 * 只做三件事：读写文件、调用 boko 内核、维护历史记录。
 * 解析算法全在 src/engine.js（浏览器端跑），这里不重复实现。
 */
'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const crypto = require('crypto');
const { execFile } = require('child_process');

const ROOT = __dirname;
// 前端源码只有一份：源码/src。
// 以前这里放的是手工 cp 出来的副本，改完界面忘了同步就会「测试跑的是旧代码」——
// 出过事故，现在直接指过去，没有第二份。
const SRC = path.resolve(ROOT, '..', '源码', 'src');
// 版本号不再手写：唯一来源是 源码/version.json，这里只是读过来。
const { version: VERSION } = require('../源码/version.json');
const APP_NAME = '净书阁';

// ---- 输出目录：桌面\电子书（0.6.11 起；实测 2026-12-08 要求从 D 盘改到桌面） ----
function desktopDir() {
  const home = os.homedir();
  const cands = [];
  if (process.env.OneDrive) cands.push(path.join(process.env.OneDrive, 'Desktop'));
  cands.push(path.join(home, 'Desktop'));
  for (const c of cands) {
    try { if (fs.statSync(c).isDirectory()) return c; } catch (e) { /* 继续找 */ }
  }
  return path.join(home, 'Desktop');
}
function defaultOutDir() {
  return path.join(desktopDir(), '电子书');
}
/** 已弃用的旧输出位置：0.1 的重排工具输出、0.2–0.6.10 的 D:\电子书（读到就改用桌面） */
function isDeprecatedOutDir(p) {
  const t = String(p).replace(/[\\/]+$/, '');
  return t === 'D:\\重排工具输出' || t === 'C:\\重排工具输出'
      || t === 'D:\\电子书' || t === 'C:\\电子书';
}
function ensureDir(d) { fs.mkdirSync(d, { recursive: true }); return d; }

const OUT_DIR = ensureDir(defaultOutDir());

// ---- 配置文件 ----
// 与界面版、命令行版同一个目录；JINGSHUGE_HOME 可指到临时目录，跑验收时别污染真实记录。
const CONF_DIR = process.env.JINGSHUGE_HOME || path.join(os.homedir(), '.jingshuge');
const CONF = path.join(CONF_DIR, 'config.json');
function readConf() {
  try { return JSON.parse(fs.readFileSync(CONF, 'utf8')); } catch { return {}; }
}
function writeConf(o) {
  ensureDir(CONF_DIR);
  fs.writeFileSync(CONF, JSON.stringify(o, null, 2), 'utf8');
}
// 词表归一：去首尾空白、丢空串、去重，保留原顺序
function wordList(v) {
  if (!Array.isArray(v)) return [];
  const out = [];
  for (const x of v) {
    const t = String(x == null ? '' : x).trim();
    if (t && !out.includes(t)) out.push(t);
  }
  return out;
}
let conf = Object.assign({ outDir: OUT_DIR, fmt: 'epub' }, readConf());
// 旧输出位置已弃用：读到就换成桌面，不搬文件（与界面版、命令行同一套规则）
if (isDeprecatedOutDir(conf.outDir)) {
  conf.outDir = OUT_DIR;
  try { writeConf(conf); } catch (e) { /* 写不进去不影响本次 */ }
}
ensureDir(conf.outDir);

// ---- 历史记录 ----
// T5：验收结论进历史（summary 几行），明细另存 reports\<id>.json，
// 不再往成品旁边写「书名.验收.txt」侧车。字段结构与 Rust 端 HistRec 一致。
const HIST = path.join(CONF_DIR, 'history.json');
const REPORTS = path.join(CONF_DIR, 'reports');
function readHist() {
  try { return JSON.parse(fs.readFileSync(HIST, 'utf8')); } catch { return []; }
}
function reportId(id) { return String(id || '').replace(/[^0-9a-zA-Z]/g, ''); }
function reportPath(id) { return path.join(REPORTS, reportId(id) + '.json'); }

/** 明细落盘，返回文件名；写不进去只影响「查看明细」，不影响结论 */
function saveReport(id, vr) {
  try {
    ensureDir(REPORTS);
    const name = reportId(id) + '.json';
    fs.writeFileSync(path.join(REPORTS, name), JSON.stringify(vr, null, 2), 'utf8');
    return name;
  } catch { return ''; }
}

/** 从整份验收结果里抠摘要（字段是中文，来自 epub-check.js） */
function verifySummary(vr, id) {
  if (!vr) return null;
  return {
    ok: !!vr.ok,
    summary: vr['摘要'] || '',
    items: Array.isArray(vr['检查']) ? vr['检查'].length : 0,
    failed: vr['失败数'] || 0,
    warn: vr['警告数'] || 0,
    time: Date.now(),
    report: saveReport(id, vr),
  };
}

/** 元数据六项，全空就不写这个字段（与 Rust 端 MetaInfo::is_empty 同一口径） */
function hasMeta(m) {
  if (!m) return false;
  const t = (s) => String(s == null ? '' : s).trim();
  return !!(t(m.translator) || t(m.publisher) || t(m.isbn) || (m.subjects && m.subjects.length) ||
    (t(m.language) && t(m.language) !== 'zh-CN') || t(m.description));
}

function addHist(rec) {
  ensureDir(CONF_DIR);
  const h = readHist();
  h.unshift(rec);
  for (const dropped of h.splice(500)) {
    try { fs.unlinkSync(reportPath(dropped.id)); } catch {}
  }
  fs.writeFileSync(HIST, JSON.stringify(h, null, 2), 'utf8');
}
function delHist(id) {
  ensureDir(CONF_DIR);
  const h = readHist().filter((x) => x.id !== id);
  fs.writeFileSync(HIST, JSON.stringify(h, null, 2), 'utf8');
  try { fs.unlinkSync(reportPath(id)); } catch {}
}

// ---- boko 内核 ----
const BOKO = path.join(ROOT, 'bin', 'boko.exe');
function boko(args, timeout) {
  return new Promise((resolve) => {
    execFile(BOKO, args, { timeout: timeout || 180000, windowsHide: true },
      (err, stdout, stderr) => {
        if (err) return resolve({ ok: false, msg: (stderr || err.message || '').trim().slice(0, 400) });
        resolve({ ok: true, out: stdout });
      });
  });
}

// ---- HTTP 工具 ----
function sendJSON(res, obj, code) {
  const body = JSON.stringify(obj);
  res.writeHead(code || 200, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
  });
  res.end(body);
}
function readBody(req, limit) {
  const max = limit || 64 * 1024 * 1024;
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > max) { reject(new Error('请求体太大')); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}
// 与 Rust / CLI 同一张规则表：截 80 字、去控制字符与结尾点空格、保留名加后缀
const WIN_RESERVED = /^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$/i;
function safeName(s) {
  let t = String(s || '')
    .replace(/[\\/:*?"<>|]/g, '_')
    .replace(/[\x00-\x1f]/g, '')
    .trim()
    .slice(0, 80)
    .replace(/[. ]+$/, '')
    .trim();
  if (!t) return '未命名';
  if (WIN_RESERVED.test(t.split('.')[0])) t += '_';
  return t;
}

const PORT = Number(process.env.PORT) || 8777;

// ---------------------------------------------------------------- 访问控制
// 这个服务只给开发和验收用：不随安装包发布，但一旦在跑，它就是本机上的读写面。
// 三道闸：
//   ① 显式开发模式：没有 JSH_DEV=1 直接拒绝启动，避免「随手 node server.js」留在后台；
//   ② Host / Origin 白名单：只认 127.0.0.1:PORT / localhost:PORT（挡 DNS rebinding）；
//   ③ 一次性 token：启动时生成，写进配置目录 proto-token，并在发给浏览器的 index.html
//      里注入 window.__JSH_TOKEN__；所有 /api/* 请求必须带 X-JSH-Token，否则 403。
// 读接口不再提供「按任意路径读文件」：/api/read 已删除（界面走 File API）。
if (process.env.JSH_DEV !== '1') {
  console.log('原型服务只给开发和验收用，已拒绝启动。');
  console.log('启动方式：JSH_DEV=1 JINGSHUGE_HOME=<临时目录> node 原型服务/server.js');
  process.exit(1);
}
const TOKEN = crypto.randomBytes(16).toString('hex');
try {
  // 写之前先把配置目录建出来：JINGSHUGE_HOME 指到不存在的目录时，
  // 旧实现会静默失败，外部 e2e 就读不到 token（页面内注入不受影响，极难排查）
  ensureDir(CONF_DIR);
  fs.writeFileSync(path.join(CONF_DIR, 'proto-token'), TOKEN, 'utf8');
} catch (e) { /* 写不进去只影响外部读取 */ }

function hostOk(req) {
  const h = String(req.headers.host || '');
  return h === `127.0.0.1:${PORT}` || h === `localhost:${PORT}`;
}
function originOk(req) {
  const o = String(req.headers.origin || '');
  if (!o) return true;   // 同源 GET / 非浏览器调用可能不带 Origin
  return o === `http://127.0.0.1:${PORT}` || o === `http://localhost:${PORT}`;
}
function tokenOk(req) {
  const t = String(req.headers['x-jsh-token'] || '');
  return t.length === TOKEN.length && crypto.timingSafeEqual(Buffer.from(t), Buffer.from(TOKEN));
}

// 写接口的目录白名单：当前输出目录、默认输出目录、系统临时目录（e2e 用）。
// 「当前输出目录」也可以由 /api/conf 设置，但那边同样要过这张表。
const TMP_ROOT = os.tmpdir();
function normLower(p) {
  const r = path.resolve(String(p || ''));
  return r.toLowerCase().replace(/\//g, '\\').replace(/\\+$/, '');
}
function underRoot(p, root) {
  const rp = normLower(p);
  const rr = normLower(root);
  return !!rr && (rp === rr || rp.startsWith(rr + '\\'));
}
function outDirAllowed(d) {
  return [conf.outDir, OUT_DIR, TMP_ROOT].some((r) => underRoot(d, r));
}
/** 原子占名：书名.ext → 书名(2).ext …，先建 0 字节占位，再 rename 覆盖。 */
function claimName(dir, stem, ext) {
  for (let n = 1; n <= 9999; n++) {
    const name = n === 1 ? `${stem}.${ext}` : `${stem}(${n}).${ext}`;
    const p = path.join(dir, name);
    try {
      fs.closeSync(fs.openSync(p, 'wx'));
      return p;
    } catch (e) {
      if (e.code !== 'EEXIST') throw e;
    }
  }
  throw new Error('同名文件太多了，没法起名字');
}

/** 链接白名单：与 Rust 端 open_url 一致 */
function urlAllowed(u) {
  const s = String(u || '').trim().toLowerCase();
  let scheme = '', rest = '';
  if (s.startsWith('https://')) { scheme = 'https'; rest = s.slice(8); }
  else if (s.startsWith('http://')) { scheme = 'http'; rest = s.slice(7); }
  else return false;
  const hostPort = rest.split(/[/?#]/)[0] || '';
  // userinfo 伪装：`https://github.com:443@evil.com` 的真正主机是 evil.com，
  // 不剥 @ 会被当成 github.com 放行
  if (hostPort.includes('@')) return false;
  const host = hostPort.split(':')[0];
  if (['github.com', 'raw.githubusercontent.com', 'cdn.jsdelivr.net'].includes(host)) return scheme === 'https';
  if (host === '127.0.0.1' || host === 'localhost') return true;
  return false;
}

// ---- 路由 ----
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.json': 'application/json; charset=utf-8',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.svg': 'image/svg+xml',
  '.otf': 'font/otf', '.ttf': 'font/ttf', '.woff2': 'font/woff2' };

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  const p = url.pathname;

  try {
    // 访问控制：Host / Origin 白名单 → /api/* 一律要 token
    if (!hostOk(req) || !originOk(req)) return sendJSON(res, { error: '拒绝访问' }, 403);
    if (p.startsWith('/api/') && !tokenOk(req)) {
      return sendJSON(res, { error: '缺少或错误的访问令牌（原型服务只给本机验收用）' }, 403);
    }

    // 内置字体（T8）：与安装版共用 源码/fonts 这一份（五款，沿用原字体名）
    if (req.method === 'GET' && p.startsWith('/fonts/')) {
      const name = path.basename(p);
      const fp = path.join(ROOT, '..', '源码', 'fonts', name);
      if (!fs.existsSync(fp)) { res.writeHead(404); return res.end('not found'); }
      const buf = fs.readFileSync(fp);
      res.writeHead(200, { 'Content-Type': MIME[path.extname(fp)] || 'application/octet-stream',
        'Content-Length': buf.length });
      return res.end(buf);
    }

    // 静态文件（直接读 源码/src，不复制）
    if (req.method === 'GET' && !p.startsWith('/api/')) {
      const rel = p === '/' ? 'index.html' : p.replace(/^\/+/, '');
      const fp = path.join(SRC, rel);
      const back = path.relative(SRC, fp);
      if (back.startsWith('..') || path.isAbsolute(back)
        || !fs.existsSync(fp) || fs.statSync(fp).isDirectory()) {
        res.writeHead(404); return res.end('not found');
      }
      let buf = fs.readFileSync(fp);
      // 给页面注入一次性 token：前端所有 /api/* 请求带 X-JSH-Token。
      if (rel === 'index.html') {
        const html = buf.toString('utf8')
          .replace(/<head>/i, '<head>\n<script>window.__JSH_TOKEN__=' + JSON.stringify(TOKEN) + ';</script>');
        buf = Buffer.from(html, 'utf8');
      }
      res.writeHead(200, { 'Content-Type': MIME[path.extname(fp)] || 'application/octet-stream',
        'Content-Length': buf.length });
      return res.end(buf);
    }

    // 原 /api/read（按任意路径读文件）已删除：界面用 File API，不需要这个口子。

    // 环境信息
    if (p === '/api/env') {
      const drv = fs.existsSync('D:\\') ? 'D:' : 'C:';
      return sendJSON(res, {
        version: VERSION, appName: APP_NAME,
        outDir: conf.outDir, defaultOutDir: OUT_DIR, fmt: conf.fmt,
        drive: drv, boko: fs.existsSync(BOKO),
        platform: os.platform(),
        // 用户自定义广告词 / 白名单：界面启动时交给引擎
        adExtra: wordList(conf.adExtra), adAllow: wordList(conf.adAllow),
      });
    }

    // 列出目录里的 txt（给文件选择器用）。只允许白名单目录，避免变成任意目录枚举。
    if (p === '/api/list' && req.method === 'GET') {
      const dir = url.searchParams.get('dir') || conf.outDir;
      if (!outDirAllowed(dir)) return sendJSON(res, { error: '这个目录不允许枚举' }, 400);
      if (!fs.existsSync(dir)) return sendJSON(res, { dir, items: [] });
      const items = fs.readdirSync(dir, { withFileTypes: true })
        .filter((e) => e.isFile() && /\.(txt|epub|azw3|kfx)$/i.test(e.name))
        .map((e) => {
          const st = fs.statSync(path.join(dir, e.name));
          return { name: e.name, size: st.size, mtime: st.mtimeMs, path: path.join(dir, e.name) };
        })
        .sort((a, b) => b.mtime - a.mtime);
      return sendJSON(res, { dir, items });
    }

    // 导出：浏览器端已生成 EPUB，这里落盘并按需调 boko 转格式。
    // 请求体：Content-Type: application/octet-stream 时是
    // 「4 字节小端 meta 长度 + meta JSON + EPUB 原始字节」，全程 base64 只留给旧 JSON 调试路径。
    if (p === '/api/export' && req.method === 'POST') {
      const raw = await readBody(req, 1024 * 1024 * 1024);
      let body = {};
      let epubBuf = null;
      if (String(req.headers['content-type'] || '').includes('application/octet-stream')) {
        if (raw.length < 4) return sendJSON(res, { error: '导出请求格式不对' }, 400);
        const n = raw.readUInt32LE(0);
        if (!n || n > 16 * 1024 * 1024 || 4 + n > raw.length) {
          return sendJSON(res, { error: '导出请求格式不对（参数长度不合法）' }, 400);
        }
        try { body = JSON.parse(raw.subarray(4, 4 + n).toString('utf8')); }
        catch (e) { return sendJSON(res, { error: '导出参数读不出来' }, 400); }
        epubBuf = raw.subarray(4 + n);
      } else {
        try { body = JSON.parse(raw.toString('utf8')); }
        catch (e) { return sendJSON(res, { error: '请求体不是合法 JSON' }, 400); }
        if (!body.epub) return sendJSON(res, { error: '缺少 EPUB 数据' }, 400);
        epubBuf = Buffer.from(String(body.epub), 'base64');
      }
      const title = safeName(body.title);
      const fmt = (body.fmt || 'epub').toLowerCase();
      const outDir = path.resolve(body.outDir || conf.outDir);
      // 写目录白名单：默认输出目录 / 当前输出目录 / 系统临时目录
      if (!outDirAllowed(outDir)) {
        return sendJSON(res, { error: '输出目录不在允许范围内（只允许默认输出目录或临时目录）' }, 400);
      }
      ensureDir(outDir);

      // 写盘：内容先写同目录临时名；正式名字用 create_new 原子占名，
      // 同名自动顺延 (2)，不再直接覆盖；最后 rename 提交。
      const tmpOut = path.join(outDir, `.${title}.${fmt}.jsh-tmp-${process.pid}-${Date.now().toString(36)}`);
      let finalPath = '';
      try {
        if (fmt === 'epub') {
          fs.writeFileSync(tmpOut, epubBuf);
        } else {
          const tmpEpub = path.join(os.tmpdir(), `jingshuge_${Date.now()}_${Math.random().toString(36).slice(2)}.epub`);
          fs.writeFileSync(tmpEpub, epubBuf);
          try {
            const r = await boko(['convert', tmpEpub, tmpOut]);
            if (!r.ok) return sendJSON(res, { error: '内核转换失败：' + r.msg }, 500);
          } finally {
            try { fs.unlinkSync(tmpEpub); } catch (_) { /* 忽略 */ }
          }
        }
        finalPath = claimName(outDir, title, fmt);
        try {
          fs.renameSync(tmpOut, finalPath);
        } catch (e) {
          try { fs.unlinkSync(finalPath); } catch (_) { /* 删自己建的占位 */ }
          throw e;
        }
      } catch (e) {
        try { fs.unlinkSync(tmpOut); } catch (_) { /* 清不掉不影响报错 */ }
        return sendJSON(res, { error: '写出成品失败：' + e.message }, 500);
      }

      // 成品结构验收：结论进历史（0.6.7 起不再写「书名.验收.txt」侧车）
      const st = fs.statSync(finalPath);
      const rec = {
        id: Date.now().toString(36) + Math.random().toString(36).slice(2, 6),
        title: body.title || title, author: body.author || '',
        fmt, path: finalPath, size: st.size, time: Date.now(),
        chapters: body.chapters || 0, volumes: body.volumes || 0,
        srcName: body.srcName || '', hasCover: !!body.hasCover,
        renamed: !!body.renamed,
      };
      const vs = verifySummary(body.verify, rec.id);
      if (vs) rec.verify = vs;
      if (hasMeta(body.meta)) rec.meta = body.meta;
      addHist(rec);
      return sendJSON(res, { ok: true, rec });
    }

    // 某条记录的验收明细（T5）
    if (p === '/api/report' && req.method === 'GET') {
      const fp = reportPath(url.searchParams.get('id'));
      if (!fs.existsSync(fp)) return sendJSON(res, { error: '这次导出的验收明细已不在' }, 404);
      try {
        return sendJSON(res, { ok: true, detail: JSON.parse(fs.readFileSync(fp, 'utf8')) });
      } catch (e) {
        return sendJSON(res, { error: '验收明细读不出来：' + e.message }, 500);
      }
    }

    // 历史记录（带文件是否还在）
    if (p === '/api/history' && req.method === 'GET') {
      const h = readHist().map((x) => ({ ...x, exists: fs.existsSync(x.path) }));
      return sendJSON(res, { items: h });
    }
    if (p === '/api/history' && req.method === 'DELETE') {
      delHist(url.searchParams.get('id'));
      return sendJSON(res, { ok: true });
    }

    // 打开所在文件夹并选中文件。只接受历史记录里出现过的成品路径。
    if (p === '/api/reveal' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req)).toString('utf8'));
      const fp = String(body.path || '');
      if (!fp) return sendJSON(res, { error: '无路径' }, 400);
      const target = normLower(fp);
      const okPath = readHist().some((r) => {
        const hp = normLower(r.path || '');
        return hp && (target === hp || target === path.dirname(hp));
      });
      if (!okPath) return sendJSON(res, { error: '只能打开历史记录里的成品位置' }, 403);
      if (fs.existsSync(fp)) {
        execFile('explorer.exe', ['/select,', fp], () => {});
        return sendJSON(res, { ok: true, mode: 'file' });
      }
      // 文件被删/移走：退化为打开它原来的目录
      const dir = path.dirname(fp);
      if (fs.existsSync(dir)) {
        execFile('explorer.exe', [dir], () => {});
        return sendJSON(res, { ok: true, mode: 'dir' });
      }
      return sendJSON(res, { ok: false, mode: 'gone', error: '文件与所在目录都已不存在' }, 404);
    }

    // 打开外部链接（检查更新 → 去下载、关于页 → 仓库地址）。原型里只回报、不真开浏览器，
    // 免得 e2e 一跑就弹一堆窗口；真的打开在 Rust 侧 open_url。
    if (p === '/api/openurl' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req)).toString('utf8'));
      const u = String(body.url || '');
      if (!urlAllowed(u)) return sendJSON(res, { error: '这个地址不在允许范围内' }, 400);
      return sendJSON(res, { ok: true, mode: 'noop' });
    }

    // 保存设置。输出目录同样过白名单：不能借设置把服务变成任意目录写入口。
    if (p === '/api/conf' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req)).toString('utf8'));
      if (body.outDir) {
        const d = path.resolve(body.outDir);
        if (!outDirAllowed(d) && d !== path.resolve(conf.outDir)) {
          return sendJSON(res, { error: '输出目录不在允许范围内（只允许默认输出目录或临时目录）' }, 400);
        }
        conf.outDir = d;
      }
      if (body.fmt) conf.fmt = body.fmt;
      // 自定义广告词 / 白名单：没传就原样保留，传了就整份替换；数量 / 长度与 Rust 侧同一套上限
      if (body.adExtra !== undefined) {
        const v = wordList(body.adExtra);
        if (v.length > 500 || v.some((x) => [...x].length < 2 || [...x].length > 30)) {
          return sendJSON(res, { error: '自定义广告词太多或长度不合适（最多 500 条，每条 2～30 字）' }, 400);
        }
        conf.adExtra = v;
      }
      if (body.adAllow !== undefined) {
        const v = wordList(body.adAllow);
        if (v.length > 2000 || v.some((x) => [...x].length > 200)) {
          return sendJSON(res, { error: '白名单太多或太长（最多 2000 条，每条不超过 200 字）' }, 400);
        }
        conf.adAllow = v;
      }
      writeConf(conf);
      ensureDir(conf.outDir);
      return sendJSON(res, { ok: true, conf });
    }

    sendJSON(res, { error: '未知接口' }, 404);
  } catch (e) {
    sendJSON(res, { error: String(e && e.message || e) }, 500);
  }
});

server.listen(PORT, '127.0.0.1', () => {
  console.log(`原型服务 http://127.0.0.1:${PORT}`);
});
