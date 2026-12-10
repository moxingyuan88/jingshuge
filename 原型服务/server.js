/* 净书阁 · 原型服务端
 * 只做三件事：读写文件、调用 boko 内核、维护历史记录。
 * 解析算法全在 src/engine.js（浏览器端跑），这里不重复实现。
 */
'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { execFile } = require('child_process');

const ROOT = __dirname;
// 前端源码只有一份：源码/src（T16 · 第四十一棒）。
// 以前这里放的是手工 cp 出来的副本，改完界面忘了同步就会「测试跑的是旧代码」——
// 第二十七棒出过事故，现在直接指过去，没有第二份。
const SRC = path.resolve(ROOT, '..', '源码', 'src');
// 版本号不再手写：唯一来源是 源码/version.json（T13 · 第四十八棒），这里只是读过来。
const { version: VERSION } = require('../源码/version.json');
const APP_NAME = '净书阁';

// ---- 输出目录：桌面\电子书（0.6.11 起；用户 2026-12-08 要求从 D 盘改到桌面） ----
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
function readBody(req) {
  return new Promise((resolve) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => resolve(Buffer.concat(chunks)));
  });
}
function safeName(s) {
  return String(s || '').replace(/[\\/:*?"<>|]/g, '_').trim() || '未命名';
}

const PORT = Number(process.env.PORT) || 8777;

// ---- 路由 ----
const MIME = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.json': 'application/json; charset=utf-8',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.svg': 'image/svg+xml',
  '.otf': 'font/otf', '.ttf': 'font/ttf', '.woff2': 'font/woff2' };

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  const p = url.pathname;

  try {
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
      const buf = fs.readFileSync(fp);
      res.writeHead(200, { 'Content-Type': MIME[path.extname(fp)] || 'application/octet-stream',
        'Content-Length': buf.length });
      return res.end(buf);
    }

    // 读源文件（按路径，供浏览器端解析）
    if (p === '/api/read' && req.method === 'GET') {
      const fp = url.searchParams.get('path');
      if (!fp || !fs.existsSync(fp)) return sendJSON(res, { error: '文件不存在' }, 404);
      const buf = fs.readFileSync(fp);
      return sendJSON(res, { name: path.basename(fp), size: buf.length, b64: buf.toString('base64') });
    }

    // 环境信息
    if (p === '/api/env') {
      const drv = fs.existsSync('D:\\') ? 'D:' : 'C:';
      return sendJSON(res, {
        version: VERSION, appName: APP_NAME,
        outDir: conf.outDir, defaultOutDir: OUT_DIR, fmt: conf.fmt,
        drive: drv, boko: fs.existsSync(BOKO),
        platform: os.platform(),
      });
    }

    // 列出目录里的 txt（给文件选择器用）
    if (p === '/api/list' && req.method === 'GET') {
      const dir = url.searchParams.get('dir') || conf.outDir;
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

    // 导出：浏览器端已生成 EPUB，这里落盘并按需调 boko 转格式
    if (p === '/api/export' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req)).toString('utf8'));
      const title = safeName(body.title);
      const fmt = (body.fmt || 'epub').toLowerCase();
      const epubB64 = body.epub;
      if (!epubB64) return sendJSON(res, { error: '缺少 EPUB 数据' }, 400);

      const outDir = ensureDir(body.outDir || conf.outDir);
      const tmpEpub = path.join(os.tmpdir(), `jingshuge_${Date.now()}_${Math.random().toString(36).slice(2)}.epub`);
      fs.writeFileSync(tmpEpub, Buffer.from(epubB64, 'base64'));

      // 写盘（T6）：先写同目录临时名，写完 rename 提交。正式名字上不会出现半截文件。
      const finalPath = path.join(outDir, `${title}.${fmt}`);
      const tmpOut = path.join(outDir, `.${title}.${fmt}.jsh-tmp-${process.pid}-${Date.now().toString(36)}`);
      try {
        if (fmt === 'epub') {
          fs.copyFileSync(tmpEpub, tmpOut);
        } else {
          const r = await boko(['convert', tmpEpub, tmpOut]);
          if (!r.ok) return sendJSON(res, { error: '内核转换失败：' + r.msg }, 500);
        }
        // Windows 上 Node 的 rename 就是「覆盖式移动」，目标已存在也能成功
        fs.renameSync(tmpOut, finalPath);
      } catch (e) {
        try { fs.unlinkSync(tmpOut); } catch (_) { /* 清不掉不影响报错 */ }
        return sendJSON(res, { error: '写出成品失败：' + e.message }, 500);
      } finally {
        try { fs.unlinkSync(tmpEpub); } catch {}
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

    // 打开所在文件夹并选中文件
    if (p === '/api/reveal' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req)).toString('utf8'));
      const fp = body.path;
      if (!fp) return sendJSON(res, { error: '无路径' }, 400);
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

    // 打开外部链接（检查更新 → 去下载，T15）。原型里只回报、不真开浏览器，
    // 免得 e2e 一跑就弹一堆窗口；真的打开在 Rust 侧 open_url。
    if (p === '/api/openurl' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req)).toString('utf8'));
      const u = String(body.url || '');
      if (!/^https?:\/\//i.test(u)) return sendJSON(res, { error: '只支持 http / https 链接' }, 400);
      return sendJSON(res, { ok: true, mode: 'noop' });
    }

    // 保存设置
    if (p === '/api/conf' && req.method === 'POST') {
      const body = JSON.parse((await readBody(req)).toString('utf8'));
      if (body.outDir) conf.outDir = body.outDir;
      if (body.fmt) conf.fmt = body.fmt;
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
