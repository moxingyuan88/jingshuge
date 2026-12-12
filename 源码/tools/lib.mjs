/* ============================================================================
 * lib.mjs —— 命令行转换管线
 *
 * 这里不重新实现任何解析逻辑，全部调用界面版同一份 engine.js / epub.js。
 * 界面改了引擎，这里跟着变；反之亦然。
 *
 * 管线与 app.js 的载入流程一一对应：
 *   解码 → 去隐形字符 → 切行 → detectSegments → parse → splitSpecial → buildEpub
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import E from '../src/engine.js';
import B from '../src/epub.js';
import R from '../src/epub-in.js';
import C from '../src/epub-check.js';
import Rules from '../src/rules.js';
import Z from '../src/zh-convert.js';
import BF from '../src/bookflow.js';
import F from '../src/formats.js';
import DocIn from '../src/docin.js';
import IF from '../src/imgfmt.js';

// SEA 打包成 CJS 后 import.meta.url 是 undefined，fileURLToPath 会直接抛错；
// 这里兜底用 cwd —— exe 版找字体优先看 exe 同级的 fonts\，不依赖这个值。
const HERE = (() => {
  try {
    if (import.meta && import.meta.url) return path.dirname(fileURLToPath(import.meta.url));
  } catch (e) { /* 落到 cwd */ }
  return process.cwd();
})();

// 内置字体（T8）：子集化后的五款，沿用原字体名，界面与命令行共用 源码/fonts 这一份。
export const FONT_PRESETS = {
  song: { file: 'source-han-serif.otf', name: '思源宋体',   mime: 'font/otf' },
  hei:  { file: 'source-han-sans.otf',  name: '思源黑体',   mime: 'font/otf' },
  kai:  { file: 'lxgw-wenkai.ttf',      name: '霞鹜文楷',   mime: 'font/ttf' },
  fang: { file: 'zhuque-fangsong.ttf',  name: '朱雀仿宋',   mime: 'font/ttf' },
  yuan: { file: '975maru-sc.ttf',       name: '975圆体',    mime: 'font/ttf' },
};

/** 内置字体目录：安装版在 exe 同级的 fonts\，源码版在 源码/fonts/ */
export function presetFontPath(file) {
  const dirs = [
    path.join(path.dirname(process.execPath), 'fonts'),
    path.resolve(HERE, '..', 'fonts'),
    path.resolve(process.cwd(), '源码', 'fonts'),
    path.resolve(process.cwd(), 'fonts'),
  ];
  for (const d of dirs) {
    const p = path.join(d, file);
    if (fs.existsSync(p)) return p;
  }
  return null;
}

// 排版预设（标准/舒朗/紧凑），命令行与界面共用同一份定义。
export const TYPO_PRESETS = B.TYPO_PRESETS;

// ------------------------------------------------------------ 配置与历史
// 与界面版共用 %USERPROFILE%\.jingshuge\。JINGSHUGE_HOME 可改到别处（测试用）。

export function homeDir() {
  const o = process.env.JINGSHUGE_HOME;
  if (o) return o;
  return path.join(os.homedir(), '.jingshuge');
}

export function readConfig() {
  const def = { outDir: defaultOutDir(), fmt: 'epub', adExtra: [], adAllow: [] };
  try {
    const file = path.join(homeDir(), 'config.json');
    const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
    let outDir = raw.outDir || def.outDir;
    // 旧的输出位置已弃用（0.1 的 重排工具输出、0.2–0.6.10 的 D:\电子书）：
    // 读到就换成桌面，不搬文件、不提示；只改 outDir，别的字段原样保留。
    if (isDeprecatedOutDir(outDir)) {
      outDir = def.outDir;
      try { atomicWrite(file, JSON.stringify({ ...raw, outDir }, null, 2)); } catch (e) { /* 写不进去不影响本次 */ }
    }
    // 用户自定义广告词 / 白名单：界面和命令行共用 config.json 里的这一份
    const list = (v) => (Array.isArray(v) ? v.map((x) => String(x == null ? '' : x).trim()).filter(Boolean) : []);
    return { outDir, fmt: (raw.fmt || def.fmt).toLowerCase(), adExtra: list(raw.adExtra), adAllow: list(raw.adAllow) };
  } catch (e) {
    return def;
  }
}

/** 把 config.json 里的自定义广告词 / 白名单交给引擎。解析与体检前都要先调一次。 */
export function applyAdConfig(cfg) {
  const c = cfg || readConfig();
  if (E.setAdConfig) E.setAdConfig({ extra: c.adExtra || [], allow: c.adAllow || [] });
}

/** 桌面目录：优先 %USERPROFILE%\Desktop；OneDrive 把桌面重定向走时用 OneDrive\Desktop */
function desktopDir() {
  const home = os.homedir();
  const cands = [];
  if (process.env.OneDrive) cands.push(path.join(process.env.OneDrive, 'Desktop'));
  cands.push(path.join(home, 'Desktop'));
  for (const c of cands) {
    try { if (fs.statSync(c).isDirectory()) return c; } catch (e) { /* 继续找下一个 */ }
  }
  return path.join(home, 'Desktop');
}

/** 默认输出目录：桌面\电子书（0.6.11 起。实测 2026-12-08 要求从 D 盘改到桌面） */
export function defaultOutDir() {
  if (process.platform !== 'win32') return path.join(os.homedir(), '电子书');
  return path.join(desktopDir(), '电子书');
}

function isDeprecatedOutDir(p) {
  const t = String(p).replace(/[\\/]+$/, '');
  return t === 'D:\\重排工具输出' || t === 'C:\\重排工具输出'
      || t === 'D:\\电子书' || t === 'C:\\电子书';
}

export function readHistory() {
  try {
    const v = JSON.parse(fs.readFileSync(path.join(homeDir(), 'history.json'), 'utf8'));
    return Array.isArray(v) ? v : [];
  } catch (e) {
    return [];
  }
}

/**
 * 原子写：先写同目录临时文件，再 rename 覆盖。
 * Windows 上 `renameSync` 走 MoveFileEx(REPLACE_EXISTING)，是原子的 —— 写一半被杀 / 断电
 * 不会留下截断的 JSON（以前直接 writeFileSync，截断后下次读就是「解析失败」）。
 */
export function atomicWrite(file, body) {
  const dir = path.dirname(file);
  const tmp = path.join(dir, `.${path.basename(file)}.jsh-w-${process.pid}-${Date.now().toString(36)}`);
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(tmp, body, 'utf8');
  try {
    fs.renameSync(tmp, file);
  } catch (e) {
    try { fs.unlinkSync(tmp); } catch (_) { /* 清不掉就算了 */ }
    throw e;
  }
}

/**
 * 成品内容指纹：FNV-1a 64 位，十六进制 16 位（读不出来返回空串）。
 * 与 Rust `main.rs::file_hash` 同一算法 —— 界面「重新关联历史」靠它确认
 * 「同名同大小」的确实是同一本书；以前只比名字和大小，换了版本的同名书会认错。
 *
 * 分块读（1 MB 一块）：成品可能几十 MB，整份 readFileSync 会在导出本来就高的内存峰值上
 * 再叠一份全文件内存。指纹只依赖字节序列，分块读不影响结果。
 */
export function fileHash(file) {
  let fd;
  try { fd = fs.openSync(file, 'r'); } catch (e) { return ''; }
  try {
    let h = 0xcbf29ce484222325n;
    const P = 0x100000001b3n;
    const M = (1n << 64n) - 1n;
    const buf = Buffer.allocUnsafe(1 << 20);
    for (;;) {
      const n = fs.readSync(fd, buf, 0, buf.length, null);
      if (n <= 0) break;
      for (let i = 0; i < n; i++) {
        h = ((h ^ BigInt(buf[i])) * P) & M;
      }
    }
    return h.toString(16).padStart(16, '0');
  } catch (e) {
    return '';
  } finally {
    try { fs.closeSync(fd); } catch (_) { /* 关不掉就算了 */ }
  }
}

/** 同步睡一会儿（用于抢锁；Node 没有同步 sleep） */
function sleepSync(ms) {
  try { Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms); } catch (e) { /* 不支持就忙等 */ }
}

/**
 * 跨进程锁：`history.lock` 用 'wx' 抢。
 * 为什么需要：界面（Rust）和命令行写的是同一个 `~/.jingshuge/history.json`，
 * 「读-改-写」不加锁，同时导出就会互相覆盖，丢一条记录。
 * 抢不到等 20ms 重试，最多 3 秒；锁文件 10 秒没动静当残留（进程被杀）删掉重抢。
 * 3 秒还抢不到就照常写 —— 宁可少一层保护，也不让导出卡住。
 */
function withConfLock(fn) {
  const dir = homeDir();
  fs.mkdirSync(dir, { recursive: true });
  const lock = path.join(dir, 'history.lock');
  const t0 = Date.now();
  let owned = false;
  for (;;) {
    try {
      fs.closeSync(fs.openSync(lock, 'wx'));
      owned = true;
      break;
    } catch (e) {
      if (e.code !== 'EEXIST') break;               // 目录不可写之类：别卡着，直接写
      let stale = false;
      try { stale = Date.now() - fs.statSync(lock).mtimeMs >= 10000; } catch (_) { /* 刚被删 */ }
      if (stale) { try { fs.unlinkSync(lock); } catch (_) { /* 抢不到重来 */ } continue; }
      if (Date.now() - t0 >= 3000) break;           // 放弃加锁
      sleepSync(20);
    }
  }
  try {
    return fn();
  } finally {
    // 只删自己抢到的那把：放弃加锁时删掉的是别人刚建的有效锁，
    // 两个进程就会同时写 history.json —— 正是这把锁要防的事。
    if (owned) { try { fs.unlinkSync(lock); } catch (_) { /* 别人先删了 */ } }
  }
}

/**
 * 写一条历史（结构与 Rust 端 HistRec 的序列化字段一致，界面读得懂）。
 * 读不出来：**先把坏文件改名备份**（history.json.bad-<毫秒>），再当空历史重建 ——
 * 与 Rust 端 read_history 同一口径。原实现是「读不出就返回 false 什么也不写」，
 * 界面那边却是「当空数组写回」，两端行为不一致；现在都留备份。
 */
export function appendHistory(rec) {
  return withConfLock(() => {
    const file = path.join(homeDir(), 'history.json');
    let list = [];
    if (fs.existsSync(file)) {
      try {
        const v = JSON.parse(fs.readFileSync(file, 'utf8'));
        if (Array.isArray(v)) list = v;
        else throw new Error('不是数组');
      } catch (e) {
        try { fs.renameSync(file, `${file}.bad-${Date.now()}`); } catch (_) { return false; }
        list = [];
      }
    }
    list.unshift(rec);
    if (list.length > 500) list.length = 500;
    try {
      atomicWrite(file, JSON.stringify(list, null, 2));
      return true;
    } catch (e) {
      return false;
    }
  });
}

/** 验收明细目录（T5）：配置目录\reports\ */
export function reportsDir() {
  const d = path.join(homeDir(), 'reports');
  fs.mkdirSync(d, { recursive: true });
  return d;
}

/**
 * 把整份验收结果写成 reports\<id>.json，返回文件名（失败返回空串）。
 * 历史里只存摘要 + 这个文件名 —— 明细几十项，全塞进 history.json 会把它撑胖。
 */
export function saveReportFile(id, vr) {
  try {
    const name = String(id).replace(/[^0-9a-zA-Z]/g, '') + '.json';
    fs.writeFileSync(path.join(reportsDir(), name), JSON.stringify(vr, null, 2), 'utf8');
    return name;
  } catch (e) {
    return '';
  }
}

/** 历史里的验收摘要（字段名与 Rust 端 VerifySum 一致） */
export function verifySum(vr, reportName) {
  if (!vr) return null;
  return {
    ok: !!vr.ok,
    summary: vr.摘要 || '',
    items: Array.isArray(vr.检查) ? vr.检查.length : 0,
    failed: vr.失败数 || 0,
    warn: vr.警告数 || 0,
    time: Date.now(),
    report: reportName || '',
  };
}

/** 历史里的元数据六项；全空返回 null（与 Rust 端 MetaInfo::is_empty 同一口径） */
export function histMeta(meta, subjects) {
  const m = {
    translator: meta.translator || '',
    publisher: meta.publisher || '',
    isbn: meta.isbn || '',
    subjects: Array.isArray(subjects) ? subjects : [],
    language: meta.language || '',
    description: meta.description || '',
  };
  const empty = !m.translator && !m.publisher && !m.isbn && !m.subjects.length &&
    (!m.language || m.language === 'zh-CN') && !m.description;
  return empty ? null : m;
}

// ------------------------------------------------------------ 小工具

/** 用法错（参数写法不对）：cli 主 catch 见到 .usage 就退出码 1，而不是 2（全量测试 M9）。 */
export function usageError(msg) {
  const e = new Error(msg);
  e.usage = true;
  return e;
}

/** Windows 保留设备名（不分大小写，带扩展名也一样不能用） */
const WIN_RESERVED = /^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$/;

export function safeName(s) {
  // 与 Rust 端 safe_name 共用同一张规则表，两边导出的文件名必须一致：
  // 非法字符 → _；控制字符删掉；截 80 字（Windows 单段路径上限）；去掉结尾的点/空格；
  // 命中 CON / PRN / AUX / NUL / COM1-9 / LPT1-9 的加一个下划线后缀。
  let t = String(s == null ? '' : s)
    .replace(/[\\/:*?"<>|]/g, '_')
    .replace(/[\x00-\x1f]/g, '')
    .trim()
    .slice(0, 80)
    .replace(/[. ]+$/, '')
    .trim();
  if (!t) return '未命名';
  if (WIN_RESERVED.test(t.split('.')[0].toUpperCase())) t += '_';
  return t;
}

/** 历史记录 id：UUID。毫秒 + 16 位随机在并发下会撞，撞了 reports 互相覆盖。 */
export function genHistId() {
  return randomUUID();
}

// 原 uniquePath（existsSync 看一眼就选名字）已删除：它挡不住跨进程撞名，已被 claimPath 取代。
/**
 * 原子占名：书名.ext → 书名(2).ext → 书名(3).ext …，用 `open(..., 'wx')` 真正创建一个空占位文件。
 * 'wx' 在文件已存在时抛 EEXIST —— 这是操作系统级的原子操作，多个进程同时抢同一个名字，
 * 只有一个能成功，其余自动顺延到 (2)/(3)。uniquePath 的 existsSync 只是「看一眼」，
 * 两个进程会同时看到「不存在」然后选同一个名字，后写的把先写的覆盖掉（全量测试 M2）。
 *
 * 返回的路径上已经有一个 0 字节占位文件。0.6.8（T6）起调用方不再往里直接写内容
 * —— 那会在正式名字上留半截文件 —— 而是内容先写 tempSibling，最后 commitTemp 用
 * rename 一次性覆盖这个占位。
 * 目录必须已存在（调用方先 mkdirSync）。
 */
export function claimPath(dir, stem, ext) {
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
  // 9999 个同名都占了（几乎不可能）：用时间戳+进程号兜底，仍走原子创建。
  const p = path.join(dir, `${stem}_${Date.now()}_${process.pid}.${ext}`);
  fs.closeSync(fs.openSync(p, 'wx'));
  return p;
}

/**
 * 成品的临时名。两个讲究：
 *  1) 必须落在**输出目录**里 —— 同目录 = 同一个卷，rename 才是原子的；跨卷 rename 会失败。
 *  2) 以点开头并带 `.jsh-tmp-`：占名候选是「书名.epub」「书名(2).epub」，不会撞上临时文件。
 */
export function tempSibling(dir, stem, ext) {
  return path.join(dir, `.${stem}.${ext}.jsh-tmp-${process.pid}-${Date.now().toString(36)}`);
}

/**
 * 把临时文件提交成正式名字：先原子占名（防跨进程撞名），紧接着 rename 覆盖那个 0 字节占位。
 * 0.6.8（T6）起所有成品都走这条路 —— 正式名字上要么没文件、要么是完整的一份，
 * 中途杀进程 / 断电都不会在书库里留下打不开的半截 epub。
 */
export function commitTemp(tmp, dir, stem, ext) {
  // claimPath 现在只有「真的建出了空占位」才返回（其余错误直接抛），
  // 所以下面删 finalPath 一定是删自己建的那个 —— 与 Rust 端 Claim.owned 同一语义。
  const finalPath = claimPath(dir, stem, ext);
  try {
    fs.renameSync(tmp, finalPath);
    return finalPath;
  } catch (e) {
    try { fs.unlinkSync(finalPath); } catch (_) { /* 占位删不掉就算了 */ }
    // 临时成品也删：名字带随机串，留着用户认不出，下次导出还要等一小时才被扫走
    try { fs.unlinkSync(tmp); } catch (_) { /* 同上 */ }
    throw new Error(`写出成品失败（目标可能正被别的程序打开）：${e.message}`);
  }
}

/**
 * 清掉上次被强杀留下的临时成品（点开头 + `.jsh-tmp-`）。
 * 只删一小时以前的：同一秒里另一个进程正在写的临时文件不能动。
 */
export function sweepTemps(dir) {
  let names = [];
  try { names = fs.readdirSync(dir); } catch (e) { return; }
  const cutoff = Date.now() - 3600 * 1000;
  for (const n of names) {
    if (!n.startsWith('.') || !n.includes('.jsh-tmp-')) continue;
    const p = path.join(dir, n);
    try { if (fs.statSync(p).mtimeMs < cutoff) fs.unlinkSync(p); } catch (e) { /* 删不掉不影响导出 */ }
  }
}

/** 封面格式：与正文插图 / 写出 / 自检共用 imgfmt.js 那张表，别再写第二份映射 */
function mimeOf(name, bytes) {
  const mime = IF.sniff(bytes);
  const ext = IF.extOf(mime);
  if (!ext) {
    // 以前这里默认按 JPEG 放行：塞一个改了扩展名的文本文件也能「成功」，EPUB 里就是一张坏图。
    throw new Error(`封面不是有效的图片（PNG / JPEG / GIF / WebP / SVG / AVIF）：${name}`);
  }
  return { mime, ext };
}

// ------------------------------------------------------------ 载入

export function loadBook(file) {
  if (!fs.existsSync(file)) throw new Error(`找不到文件：${file}`);
  const st = fs.statSync(file);
  if (st.isDirectory()) throw new Error(`传进来的是文件夹：${file}`);
  const u8 = new Uint8Array(fs.readFileSync(file));
  // 解码 → 去隐形字符 → 切行：与界面共用同一份（bookflow.js）
  const t = BF.readTxt(u8, E);
  return {
    file,
    bytes: u8.length,
    encoding: t.encoding,
    text: t.text,
    lines: t.lines,
    mtime: st.mtimeMs,
  };
}

/**
 * 认 EPUB：先看扩展名，再看文件头（PK + 开头写了 application/epub+zip）。
 * 有些书的扩展名被改成 .txt / 没有扩展名，只看名字会把一本 EPUB 当乱码 TXT 读。
 * 判据在 bookflow.js，界面与命令行共用。
 */
export function isEpubBytes(file, u8) {
  return BF.isEpubBytes(file, u8);
}

/** 统一的入口：TXT 走解码切行，EPUB 交给 epub-in.js 拆回卷章。 */
export function loadAny(file) {
  if (!fs.existsSync(file)) throw new Error(`找不到文件：${file}`);
  const st = fs.statSync(file);
  if (st.isDirectory()) throw new Error(`传进来的是文件夹：${file}`);
  const u8 = new Uint8Array(fs.readFileSync(file));
  // 认格式只问 formats.js：加一种格式 = 在那边注册一个适配器，这里主干不用改
  const fmt = F.detect(file, u8, BF, DocIn);
  if (fmt.id === 'epub') {
    return { kind: 'epub', srcType: 'epub', file, bytes: u8, size: u8.length, mtime: st.mtimeMs };
  }
  // DOCX 要解压（异步），先把字节交出去，由 analyze / convert 里 await 读出来
  if (fmt.id === 'docx') {
    return { kind: 'docx', srcType: 'docx', file, bytes: u8, size: u8.length, mtime: st.mtimeMs };
  }
  // .doc / .pdf：read() 直接抛中文提示，别把二进制当乱码 TXT 读进去
  if (fmt.id !== 'txt') fmt.read(u8, { engine: E, flow: BF, doc: DocIn });
  const t = BF.readTxt(u8, E);
  return {
    kind: 'txt', srcType: 'txt', file, bytes: u8.length, size: u8.length, encoding: t.encoding,
    text: t.text, lines: t.lines, mtime: st.mtimeMs,
  };
}

/**
 * DOCX → 与 TXT 同一种书模型。
 * 界面那边由 formats.js 的适配器直接返回；命令行这里补上 file/mtime 之后就能走同一条解析路径。
 */
async function docxBook(src) {
  const b = await F.input('docx').read(src.bytes, { engine: E, reader: R, flow: BF, doc: DocIn });
  return Object.assign({}, b, {
    kind: 'txt', file: src.file, bytes: src.bytes.length, size: src.size, mtime: src.mtime,
  });
}

/**
 * 卷首列表。
 *
 * 语义和界面版一致：先自动分卷，再把手动设的卷首**追加**进去（不是覆盖）。
 * 界面上是「自动分卷 → 手动加卷首」，这里必须一样，否则 AI 加一个卷首会把其余全丢掉。
 * （2026-12-05 实测踩过：只传一个卷首，结果 3 卷变 2 卷。）
 *
 * 卷首写法：
 *   503            行号（1 起）
 *   '一去不回'      章标题关键词，去找第一个含这几个字的标题行
 *   {kw:'一去不回', name:'第三卷'}
 *   {line: 129234, name: '第三卷'}
 * only=true 时忽略自动分卷，只用给定的这几个。
 */
export function buildBounds(lines, volumeAt, opt = {}) {
  const auto = autoBounds(lines);
  if (!volumeAt || !volumeAt.length) return auto;

  const manual = volumeAt.map((v) => resolveVolume(v, lines, !!auto.loose));
  if (opt.only) return withZero(manual, lines, !!auto.loose);

  const map = new Map(auto.map((b) => [b.line, b]));
  for (const m of manual) {
    // 关键词命中的是卷标题时，位置本来就是「那一卷」；自动分卷若已经切在同一处附近，
    // 直接复用它，别在原地再切一刀（否则会多出一个同名的空卷）。
    let line = m.line;
    if (m.volTitle) {
      const near = auto.find((b) => Math.abs(b.line - line) <= 3);
      if (near) line = near.line;
    }
    const old = map.get(line);
    map.set(line, { line, name: m.name || (old && old.name) || '' });
  }
  // 注意：这里**不补第 0 行**。自动分卷本来就从第一个章节开始，
  // 前面那段（书名、简介之类）界面版也是不要的；补一个 0 行会多出一个 0 章的空卷。
  return [...map.values()].sort((a, b) => a.line - b.line);
}

function autoBounds(lines) {
  // 规则在 bookflow.js（界面与命令行共用）；数组上也挂了 loose，
  // 手动卷首找关键词时要用同一套判定，否则宽松书一本也设不上。
  return BF.autoBounds(lines, E);
}

function withZero(list, lines, loose) {
  const sorted = list.slice().sort((a, b) => a.line - b.line);
  if (sorted.some((x) => x.line === 0)) return sorted;
  // 补第 0 行的目的是别把「第一个卷首之前的章节」丢掉（内容简介、序之类）。
  // 但第一个卷首之前如果压根没有章节，补 0 行只会多出一个 0 章空卷
  // （`--only-volumes --volume 1=第一卷` 就是这种情况）。
  const first = sorted.length ? sorted[0].line : 0;
  for (let i = 0; i < first; i++) {
    if (E.headCandidate((lines[i] || '').trim(), loose)) {
      sorted.unshift({ line: 0, name: '' });
      break;
    }
  }
  return sorted;
}

/** 关键字找行：判据与引擎内部一致（标题里包含这几个字，取第一次出现） */
function findHeadLine(lines, kw, loose) {
  for (let i = 0; i < lines.length; i++) {
    const c = E.headCandidate((lines[i] || '').trim(), loose);
    if (c && c.title.indexOf(kw) >= 0) return i;
  }
  return -1;
}

function resolveVolume(v, lines, loose) {
  // 行号必须落在书里。以前只挡了 <1，传个 99999999 会在 engine 里取到 undefined 再 .trim()，
  // 用户看到的是一句「Cannot read properties of undefined」，根本联想不到行号。
  const checkLine = (n) => {
    if (n < 1) throw usageError('行号从 1 开始');
    if (n > lines.length) throw usageError(`卷首行号 ${n} 超出范围（本书共 ${lines.length} 行）`);
    return n;
  };
  // 2026-12-06：卷只能从章首开始。传进来的行号落在书名/简介里（比如 `--volume 1`）时，
  // 原来会切出一个 0 章的空卷，EPUB 目录里就挂着一个点进去什么都没有的「第一卷」。
  // 现在往后吸到最近的章首；200 行内找不到就按原样，交给后面的空卷兜底。
  const snapToHead = (at) => {
    if (E.headCandidate((lines[at] || '').trim(), loose)) return at;
    for (let i = at + 1; i < lines.length && i <= at + 200; i++) {
      if (E.headCandidate((lines[i] || '').trim(), loose)) return i;
    }
    return at;
  };
  if (typeof v === 'number') return { line: snapToHead(checkLine(v) - 1), name: '' };
  if (typeof v === 'string') return resolveVolume({ kw: v }, lines, loose);
  if (!v || typeof v !== 'object') throw usageError('卷首写法看不懂：' + JSON.stringify(v));

  if (typeof v.line === 'number') {
    return { line: snapToHead(checkLine(v.line) - 1), name: v.name || '' };
  }
  let at = findHeadLine(lines, v.kw, loose);
  let fromVolTitle = false;
  let volTitleText = '';
  if (at < 0) {
    // 关键词也可能指的是卷标题本身：`--volume 人有病=第五卷` 里「人有病」是卷名，不是章名。
    const h = lines.findIndex((s) => {
      const t = (s || '').trim();
      return t && E.volHeadOf(t, loose) && t.indexOf(v.kw) >= 0;
    });
    if (h >= 0) {
      let j = h + 1;                                  // 卷标题的下一章才是卷首
      while (j < lines.length && !E.headCandidate((lines[j] || '').trim(), loose)) j++;
      if (j < lines.length) {
        at = j; fromVolTitle = true;
        volTitleText = (lines[h] || '').trim().replace(/\s+/g, ' ');
      }
    }
  }
  if (at < 0) throw new Error(`找不到含「${v.kw}」的章节标题或卷标题，卷首没设上`);
  // 没显式给名字、又是靠卷标题定位的：就用那行卷标题当卷名，别留空（全量测试 M7）。
  return { line: at, name: v.name || volTitleText, volTitle: fromVolTitle };
}

// 从卷首行往前找独立卷名行（与 app.js 的 guessVolName 同一套判据）
// 从卷首行往前找独立的卷名行。判据在 bookflow.js（界面与命令行共用）。
function guessVolName(lines, line) {
  return BF.guessVolName(lines, line, E);
}

// ------------------------------------------------------------ 分析（不落盘）

/**
 * 分章可信度告警（全量测试 M5）。只提示、不影响 ok/退出码，给 AI 和用户一个
 * 「这本书可能切得不对」的信号。判据与界面 renderCheck 一致（平均 > 2.5 万字算过粗）。
 */
function buildWarnings(chapters, bodyChars, loose) {
  const w = [];
  const wan = +(bodyChars / 10000).toFixed(1);
  if (chapters === 0) {
    w.push('零章：一个章节标题都没认出来，请确认源文件是否有章节标记（可能整本是无标记正文）');
  } else {
    if (chapters < 5 && bodyChars > 30000) w.push(`只认出 ${chapters} 章，但全文约 ${wan} 万字，很可能分章失败`);
    const avg = Math.round(bodyChars / chapters);
    if (avg > 25000) w.push(`平均每章 ${avg} 字，章节过粗，可能有漏切`);
  }
  if (loose) w.push('本书走了宽松识别（中文数字 / Part.N / 裸编号等兜底写法），建议抽查目录');
  return w;
}

export async function analyze(file, opt = {}) {
  const t0 = Date.now();
  let src = loadAny(file);
  if (src.kind === 'docx') src = await docxBook(src);   // DOCX 按段落读成 TXT 模型
  if (src.kind === 'epub') {
    const e = await R.readEpub(src.bytes);
    if ((opt.volumeAt && opt.volumeAt.length) || opt.onlyVolumes) {
      e.warnings.push('EPUB 输入按自带目录还原卷章，--volume / --only-volumes 用不上，已忽略');
    }
    return epubReport(file, src, e, t0, opt);
  }

  const book = src;
  const lines = book.lines;
  const bounds = buildBounds(lines, opt.volumeAt, { only: opt.onlyVolumes });
  const r = parseBook(lines, bounds, Object.assign({}, opt, { hints: book.hints, wantAdLines: true }));

  let chapters = 0;
  const vols = r.vols.map((v, i) => {
    chapters += v.chapters.length;
    const chs = v.chapters;
    return {
      序: i + 1,
      卷名: v.name || '',
      起行: chs.length ? chs[0].line + 1 : null,
      章数: chs.length,
      字数: v.chars || 0,
      首章: chs.length ? chs[0].text : '',
      末章: chs.length ? chs[chs.length - 1].text : '',
      // --chapters：全量章标题（带行号），给 AI 逐条核对官方目录用
      ...(opt.chapters ? { 章: chs.map((c) => ({ 行: c.line + 1, 题: c.text })) } : {}),
    };
  });

  const st = r.stats || {};
  const samples = collectSamples(lines, st.adLines);

  return {
    文件: path.basename(file),
    路径: file,
    源类型: book.srcType || 'txt',
    大小MB: +(book.bytes / 1048576).toFixed(2),
    编码: book.encoding,
    总行数: lines.length,
    总字数: st.bodyChars || 0,
    卷数: vols.length,
    章数: chapters,
    卷: vols,
    // 这本书是靠严格规则认出来的，还是走了兜底（中文数字顿号 / Part.N / 裸编号）识别
    宽松: !!r.loose,
    问题: {
      广告: st.ads || 0,
      分隔线: st.seps || 0,
      重复页眉: st.headers || 0,
      空标题并段: st.folded || 0,
      疑似标题未计入: (st.skip || []).length,
      编号不连续: (st.typo || []).length,
    },
    告警: buildWarnings(chapters, st.bodyChars || 0, !!r.loose).concat(book.warnings || []),
    样例: {
      广告: samples.ads,
      分隔线: samples.seps,
      重复页眉: samples.heads,
      疑似标题未计入: (st.skip || []).slice(0, 5).map((x) => ({ 行: x.line, 文: String(x.raw || '').slice(0, 60) })),
      编号不连续: (st.typo || []).slice(0, 5).map((x) => ({ 行: x.line, 编号: x.got, 前一个: x.expect })),
    },
    // 章末注（T2）/ 重复章（T3）/ 诗词（T4）：和转换报告用一模一样的字段与出现条件。
    // 以前这三项只加在 convert() 的返回里，--inspect 走的是这里，于是「体检说有、转换不掉」
    // 的错觉就出来了 —— 引擎早改完了，报告没跟上。走到的书才出现，其余书结构与旧版一字不差。
    ...(st.notes && st.notes.chapters ? {
      章末注: { 章: st.notes.chapters, 条: st.notes.items, 删圈码: st.notes.marks },
    } : {}),
    ...(st.dup && st.dup.chapters ? {
      重复章: { 处: st.dup.chapters, 删行: st.dup.lines, 删字: st.dup.chars },
    } : {}),
    ...(st.verse && st.verse.lines ? {
      诗词: { 段: st.verse.chapters, 行: st.verse.lines },
    } : {}),
    耗时ms: Date.now() - t0,
  };
}

/**
 * EPUB 输入的体检报告。字段与 TXT 那份严格对齐（AI 只认一套字段），差异只有三处：
 *   编码固定 "EPUB"；总行数指「正文段落数」（EPUB 没有行号）；清理项一律 0。
 * 另外多给一份「元数据」，AI 判断目录有没有读对，看 目录来源 / 正文文件数 就够。
 */
function epubReport(file, src, e, t0, opt) {
  const vols = e.vols.map((v, i) => {
    const chs = v.chapters;
    return {
      序: i + 1,
      卷名: v.name || '',
      起行: null,
      章数: chs.length,
      字数: v.chars || 0,
      首章: chs.length ? chs[0].text : '',
      末章: chs.length ? chs[chs.length - 1].text : '',
      ...(opt.chapters ? { 章: chs.map((c) => ({ 行: null, 题: c.text })) } : {}),
    };
  });
  let chapters = 0, chars = 0, paras = 0;
  for (const v of e.vols) {
    chapters += v.chapters.length;
    chars += v.chars || 0;
    for (const c of v.chapters) paras += c.paras.length;
  }
  const warn = ['来源是 EPUB：按自带目录还原卷章，去广告 / 分隔线 / 页眉这些 TXT 清理项不适用'];
  for (const w of e.warnings) warn.push(w);
  return {
    文件: path.basename(file),
    路径: file,
    源类型: 'epub',
    大小MB: +(src.size / 1048576).toFixed(2),
    编码: 'EPUB',
    总行数: paras,
    总字数: chars,
    卷数: e.vols.length,
    章数: chapters,
    卷: vols,
    宽松: false,
    问题: { 广告: 0, 分隔线: 0, 重复页眉: 0, 空标题并段: 0, 疑似标题未计入: 0, 编号不连续: 0 },
    告警: warn,
    样例: { 广告: [], 分隔线: [], 重复页眉: [], 疑似标题未计入: [], 编号不连续: [] },
    元数据: {
      书名: e.title || '',
      作者: e.author || '',
      语言: e.language || '',
      目录来源: e.meta.tocSource,
      正文文件数: e.meta.docs,
      有封面: !!e.cover,
    },
    耗时ms: Date.now() - t0,
  };
}

/**
 * 问题行样例。判据与 app.js 的 collectSamples 一致（广告/分隔线/重复页眉各取前 5 条），
 * 让 AI 能看见具体是哪些行被判成了问题，而不是只看一个数字。
 */
function collectSamples(lines, adLines) {
  const ads = [], seps = [], heads = [];
  const seen = new Map();
  applyAdConfig();      // 与解析同口径：自定义广告词 / 白名单也要体现在样例里
  // 必须带 freq —— 引擎有条「同书重复 ≥3 次的水印」判据，不带 freq 就漏掉这一类，
  // 于是出现「问题.广告 = 177，样例.广告 只有 6 条」，AI 读 JSON 会以为只删了 6 行
  //（D08）。界面侧 app.js 早就带了，这里补齐。
  const adFreq = E.buildAdFreq ? E.buildAdFreq(lines) : null;
  // 引擎按广告处理的行（stats.adLines）：给了就以它为准，样例与「问题.广告」对得上；
  // 没给才退回自己用 isAdLine 扫（会漏掉「像标题却被删」和「夹在广告之间的残片」两类）。
  const adSet = Array.isArray(adLines) ? new Set(adLines) : null;
  for (let i = 0; i < lines.length; i++) {
    const s = (lines[i] || '').trim();
    if (!s) continue;
    if (E.isSep(s)) { if (seps.length < 5) seps.push({ 行: i + 1, 文: s.slice(0, 60) }); continue; }
    const isAd = adSet ? adSet.has(i + 1)
      : (E.isAdLine ? E.isAdLine(s, adFreq) : (E.AD_LINE && E.AD_LINE.test(s)));
    if (isAd) {
      if (ads.length < 5) {
        ads.push({ 行: i + 1, 文: s.slice(0, 60), 规则: (E.adRule && E.adRule(s, adFreq)) || '夹在广告之间的水印残片' });
      }
      continue;
    }
    const c = E.headCandidate(s);
    if (c && !c.special) {
      const t = E.tidyText(c.title);
      if (seen.has(t)) { if (heads.length < 5) heads.push({ 行: i + 1, 文: s.slice(0, 60) }); }
      seen.set(t, i + 1);
    }
  }
  return { ads, seps, heads };
}

// ------------------------------------------------------------ 选项

// 解析开关的归一化在 bookflow.js（界面与命令行共用）。
export function parseOpts(opt = {}) {
  return BF.parseOpts(opt);
}

/**
 * 解析一本书，含 skipClean / typoClean 两项「先看清再删」的清理。
 *
 * 这两项要删的行号是 parse 自己算出来的（疑似标题、编号不连续），所以只能跑两遍：
 * 第一遍拿到行号，第二遍带着 dropLines 重跑。界面上是「逐条点删除」，效果一样。
 * 以前 CLI 收了这两个开关却没往下传，等于按了没反应。
 */
export function parseBook(lines, bounds, opt = {}) {
  applyAdConfig();      // 用户自定义广告词 / 白名单：与界面读同一份配置
  const po = parseOpts(opt);
  if (opt.wantAdLines) po.wantAdLines = true;     // 体检报告要列「引擎按广告处理的行」
  let r = E.parse(lines, bounds, null, po);
  if (opt.skipClean || opt.typoClean) {
    const extra = [];
    if (opt.skipClean) for (const x of r.stats.skip || []) extra.push(x.line);
    if (opt.typoClean) for (const x of r.stats.typo || []) extra.push(x.line);
    if (extra.length) {
      const o2 = parseOpts(opt);
      if (opt.wantAdLines) o2.wantAdLines = true;
      o2.dropLines = new Set([...(o2.dropLines ? [...o2.dropLines] : []), ...extra]);
      r = E.parse(lines, bounds, null, o2);
    }
  }
  E.splitSpecial(r.vols);
  return r;
}

// ------------------------------------------------------------ 格式转换（Rust 小工具）

/** 找 jingshuge-convert.exe：显式指定 → 环境变量 → 本程序同目录 → 源码目录（开发时） */
export function findConverter(explicit) {
  const cands = [];
  if (explicit) cands.push(explicit);
  if (process.env.JINGSHUGE_CONVERT) cands.push(process.env.JINGSHUGE_CONVERT);
  const here = path.dirname(process.execPath);
  cands.push(path.join(here, 'jingshuge-convert.exe'));
  cands.push(path.join(here, '..', 'convert-rs', 'target', 'release', 'jingshuge-convert.exe'));
  if (process.env.JINGSHUGE_TOOLS) cands.push(path.join(process.env.JINGSHUGE_TOOLS, 'jingshuge-convert.exe'));
  for (const c of cands) if (fs.existsSync(c)) return c;
  return null;
}

// 转换器可能挂住（boko 在畸形输入上死循环过），也可能喷出海量日志：
// 给一个硬上限，别让 CLI 挂着不动。
const CONVERT_TIMEOUT_MS = Number(process.env.JSH_CONVERT_TIMEOUT_MS) || 10 * 60 * 1000;  // 10 分钟
const CONVERT_MAX_OUT = 4 * 1024 * 1024;                                                   // 输出最多留 4 MB

function runConverter(exe, inp, out, fmt) {
  const r = spawnSync(exe, ['--in', inp, '--out', out, '--fmt', fmt], {
    encoding: 'utf8',
    timeout: CONVERT_TIMEOUT_MS,
    maxBuffer: CONVERT_MAX_OUT,
    windowsHide: true,
  });
  if (r.error) {
    const timedOut = r.error.code === 'ETIMEDOUT' || /timed? ?out/i.test(r.error.message);
    if (timedOut) {
      throw new Error(`格式转换超时（超过 ${Math.round(CONVERT_TIMEOUT_MS / 1000)} 秒），已中止；`
        + '这本书可能在转换器里卡住了，换 EPUB 输出或先检查源文件');
    }
    throw new Error(`调用格式转换程序失败：${r.error.message}`);
  }
  if (r.signal) {
    throw new Error(`格式转换被中止（${r.signal}）`);
  }
  if (r.status !== 0) {
    const msg = (r.stderr || r.stdout || '').trim() || `退出码 ${r.status}`;
    throw new Error('格式转换失败：' + msg);
  }
}

// ------------------------------------------------------------ 自定义规则

/**
 * 读规则：opt.rules 可以是文件路径（CLI）或现成数组（批量/界面）。
 * 有任何一条写错就直接抛 —— 静默跳过会让用户以为规则生效了。
 */
export function loadRules(src) {
  if (!src) return { rules: [], file: '' };
  if (Array.isArray(src)) {
    const n = Rules.normalizeRules(src);
    if (n.errors.length) throw usageError('规则有问题：' + n.errors.join('；'));
    return { rules: n.rules, file: '' };
  }
  if (!fs.existsSync(src)) throw new Error(`找不到规则文件：${src}`);
  const n = Rules.parseRules(fs.readFileSync(src, 'utf8'));
  if (n.errors.length) throw usageError(`规则文件有问题（${src}）：` + n.errors.join('；'));
  if (!n.rules.length) throw usageError(`规则文件里一条规则都没有：${src}`);
  return { rules: n.rules, file: src };
}

// ------------------------------------------------------------ 转换（落盘）

export async function convert(opt) {
  const t0 = Date.now();
  const file = opt.file;
  const fmt = String(opt.fmt || 'epub').toLowerCase();
  // 输出格式表在 formats.js（界面与命令行共用）；这里不再写死一份。
  // 加新格式：formats.js 的 OUTPUTS 加一项 + Rust 侧支持同名格式即可。
  if (!F.isOutput(fmt)) throw new Error(`不支持的格式：${fmt}（可选 ${F.outputHint()}）`);

  const cfg = readConfig();
  const outDir = path.resolve(opt.outDir || cfg.outDir);
  // 输出位置指向一个已存在的文件时，mkdirSync 会抛英文 EEXIST，用户看不懂。
  if (fs.existsSync(outDir) && !fs.statSync(outDir).isDirectory()) {
    throw new Error(`输出位置是一个文件，请给文件夹路径：${outDir}`);
  }
  try {
    fs.mkdirSync(outDir, { recursive: true });
  } catch (e) {
    // 盘符不存在（Z:\xxx）时 Node 只会抛 "ENOENT: no such file or directory, mkdir ..."，
    // 对用户来说等于没说。这里翻成人话。
    const why = e.code === 'ENOENT' ? '路径里的盘或上级目录不存在'
      : e.code === 'EACCES' || e.code === 'EPERM' ? '没有写入权限'
      : e.code === 'ENOSPC' ? '磁盘空间不足'
      : e.code || e.message;
    throw new Error(`建不了输出目录：${outDir}（${why}）`);
  }
  // 上次被强杀留下的临时成品，顺手清掉（只删一小时以前的）
  sweepTemps(outDir);

  // ---------- 载入：TXT / DOCX 走引擎切章，EPUB 走自带目录还原 ----------
  let src = loadAny(file);
  if (src.kind === 'docx') src = await docxBook(src);
  let vols = [];
  let chapters = 0;
  let encoding = 'UTF-8';
  let lineCount = 0;
  let stats = null;
  let defTitle = '';
  let defAuthor = '';
  let defCover = null;
  let defImages = [];
  let looseFlag = false;
  const extraWarn = [];

  if (src.kind === 'epub') {
    const e = await R.readEpub(src.bytes);
    vols = e.vols;
    encoding = 'EPUB';
    for (const v of vols) {
      chapters += v.chapters.length;
      for (const c of v.chapters) lineCount += c.paras.length;
    }
    stats = {
      ads: 0, seps: 0, headers: 0, folded: 0, skip: [], typo: [],
      bodyChars: vols.reduce((a, v) => a + (v.chars || 0), 0),
    };
    defTitle = e.title || '';
    defAuthor = e.author || '';
    defCover = e.cover || null;
    defImages = e.images || [];        // 正文插图（T7）：原样搬进成品
    extraWarn.push('来源是 EPUB：按自带目录还原卷章，去广告 / 分隔线 / 页眉这些 TXT 清理项不适用');
    for (const w of e.warnings) extraWarn.push(w);
    if ((opt.volumeAt && opt.volumeAt.length) || opt.onlyVolumes) {
      extraWarn.push('--volume / --only-volumes 对 EPUB 输入无效（卷章以 EPUB 自带目录为准），已忽略');
    }
    if (!chapters) throw new Error('这个 EPUB 一个章节都没还原出来：目录和正文都读不出内容。');
  } else {
    const book = src;
    const lines = book.lines;
    encoding = book.encoding;
    lineCount = lines.length;
    // DOCX：文档属性里的书名/作者优先，读入时的告警（表格/图片/脚注）带进报告
    defTitle = book.title || '';
    defAuthor = book.author || '';
    for (const w of (book.warnings || [])) extraWarn.push(w);
    const bounds = buildBounds(lines, opt.volumeAt, { only: opt.onlyVolumes });
    const r = parseBook(lines, bounds, Object.assign({}, opt, { hints: book.hints }));
    vols = r.vols;
    stats = r.stats || {};
    looseFlag = !!r.loose;

    // 卷名空着的，按界面的规矩往前找一行当卷名（界面也是给所有空卷名兜底）
    // 单卷书不猜：一整本只有一卷时，「第1卷」本来就不该有名字，往前找只会抓到
    // 「作者：辰东」这类页眉。epub.js 对「单卷且无卷名」也是出扁平目录，两边一致。
    if (vols.length > 1) {
      vols.forEach((v, i) => {
        if (v.name) return;
        const at = v.chapters.length ? v.chapters[0].line : 0;   // 引擎的章 line 是 0 起
        v.name = guessVolName(lines, at);
        // 往前也找不到名字的多卷书：补「第N卷」，别在目录/报告里留一串空卷名（M7）。
        // epub.js 对空卷名本来也是渲染「第N卷」，这里只是让报告与成品一致。
        if (!v.name) v.name = '第' + B.cnNum(i + 1) + '卷';
      });
    }

    for (const v of vols) chapters += v.chapters.length;
    if (!chapters) throw new Error('一个章节都没切出来：这本书没有可识别的章节标记，或卷首设错了。');
  }

  // 目录层级：auto = 按书自适应（多数书只有两级），2 / 3 是强制
  const tocLevel = ['auto', '2', '3'].includes(String(opt.tocLevel || '')) ? String(opt.tocLevel) : 'auto';
  const secOpt = tocLevel === '2' ? 'off' : tocLevel === '3' ? 'on' : 'auto';

  // 自定义清理规则：作用在改好的正文段落上，不碰行号，不影响第 3 步的逐条回退
  const rulePack = loadRules(opt.rules);
  const ruleStat = rulePack.rules.length ? Rules.applyToVols(vols, rulePack.rules) : null;
  if (ruleStat) {
    // 规则会改字数：体检里的总字数跟着重算，别报一个已经不存在的老数字
    let charsNow = 0;
    for (const v of vols) for (const c of v.chapters) charsNow += (c.paras || []).reduce((a, p) => a + p.length, 0);
    stats.bodyChars = charsNow;
  }

  // 简繁转换：放在规则之后（规则按原文字写，转完就查不到了）
  const zhMode = ['s2t', 't2s'].includes(String(opt.zh || '').toLowerCase()) ? String(opt.zh).toLowerCase() : 'off';
  const zhStat = Z.convertVols(vols, zhMode);
  if (zhMode !== 'off') {
    stats.bodyChars = vols.reduce((a, v) => a + v.chapters.reduce((x, c) => x + (c.paras || []).reduce((y, p) => y + p.length, 0), 0), 0);
  }

  let cover = null;
  if (opt.cover) {
    if (!fs.existsSync(opt.cover)) throw new Error(`找不到封面图：${opt.cover}`);
    const cbytes = new Uint8Array(fs.readFileSync(opt.cover));
    const m = mimeOf(opt.cover, cbytes);
    cover = { bytes: cbytes, mime: m.mime, name: 'cover.' + m.ext };
  } else if (defCover) {
    cover = defCover;              // EPUB 输入：直接继承原书封面
  }

  const title = opt.title || defTitle || path.basename(file, path.extname(file));
  const author = opt.author || defAuthor || '';
  // 扩展元数据（都可空；全空时 OPF 与旧版逐字一致）
  const subjects = (Array.isArray(opt.subjects) ? opt.subjects : String(opt.subjects || '').split(/[,，;；]/))
    .map((x) => String(x).trim()).filter(Boolean);
  const meta = {
    translator: String(opt.translator || '').trim(),
    publisher: String(opt.publisher || '').trim(),
    isbn: String(opt.isbn || '').trim(),
    language: String(opt.language || '').trim() || 'zh-CN',
    description: String(opt.description || '').trim(),
  };

  // 排版：预设打底，显式参数覆盖。不传时 buildCSS 用默认值，成品与旧版一致。
  const preset = (opt.preset && B.TYPO_PRESETS[opt.preset]) || {};
  const typo = {
    fontSize: opt.fontSize != null ? opt.fontSize : preset.fontSize,
    lineHeight: opt.lineHeight != null ? opt.lineHeight : preset.lineHeight,
    margin: opt.margin != null ? opt.margin : preset.margin,
    indent: opt.indent != null ? opt.indent : preset.indent,
  };

  // 嵌入字体 / 自定义 CSS（可选）。不传时成品与旧版一致。
  let font = null;
  if (opt.font && opt.fontPreset) {
    throw new Error('--font 和 --font-preset 只能给一个');
  }
  if (opt.fontPreset) {
    const id = String(opt.fontPreset).toLowerCase();
    const meta = FONT_PRESETS[id];
    if (!meta) throw new Error(`未知内置字体：${opt.fontPreset}（可选 song / hei / kai / fang / yuan）`);
    const p = presetFontPath(meta.file);
    if (!p) throw new Error(`找不到内置字体 ${meta.name}，安装目录下应有 fonts\\${meta.file}`);
    const fbytes = new Uint8Array(fs.readFileSync(p));
    const fe = B.fontMagicError(fbytes, B.fontExt({ name: meta.file }));
    if (fe) throw new Error(`内置字体损坏：${fe}（${p}）`);
    font = { name: meta.file, bytes: fbytes, mime: meta.mime };
  }
  if (opt.font) {
    if (!fs.existsSync(opt.font)) throw new Error(`找不到字体文件：${opt.font}`);
    if (!/\.(ttf|otf|woff2?)$/i.test(opt.font)) throw new Error(`字体格式不支持（只认 ttf/otf/woff/woff2）：${opt.font}`);
    const fbytes = new Uint8Array(fs.readFileSync(opt.font));
    // 光看扩展名不够：改名叫 .ttf 的文本/图片也会被嵌进去，成品在阅读器里乱码或打不开。
    // 按真实文件头校验（与界面字体选择器同一套判据，epub.js 导出）。
    const fe = B.fontMagicError(fbytes, B.fontExt({ name: path.basename(opt.font) }));
    if (fe) throw new Error(`字体文件无效：${fe}（${opt.font}）`);
    font = { name: path.basename(opt.font), bytes: fbytes };
  }
  let customCss = '';
  if (opt.css) {
    if (!fs.existsSync(opt.css)) throw new Error(`找不到 CSS 文件：${opt.css}`);
    customCss = fs.readFileSync(opt.css, 'utf8');
  }

  const built = await B.buildEpub(
    {
      title, author, cover, volumes: vols,
      images: defImages,
      translator: meta.translator, publisher: meta.publisher, isbn: meta.isbn,
      subjects, language: meta.language, description: meta.description,
    },
    {
      renumber: opt.renumber !== false,
      volumePrefix: !!opt.volumePrefix,
      withCoverPage: !!cover,
      withTitlePage: opt.withTitlePage !== false,
      withTocPage: !!opt.tocPage,
      withChapterNav: !!opt.chapterNav,
      sections: secOpt,
      removeAds: opt.removeAds !== false,
      removeSeps: opt.removeSeps !== false,
      joinHeaders: opt.joinHeaders !== false,
      fontSize: typo.fontSize,
      lineHeight: typo.lineHeight,
      margin: typo.margin,
      indent: typo.indent,
      font,
      fontFamily: opt.fontFamily,
      css: customCss || undefined,
    },
  );

  // 成品结构验收：转完立刻查一遍（mimetype / OPF / 坏链 / XHTML / 图片字体魔数）。
  // 查的是 built.bytes 本身，所以 AZW3 / KFX 也等于查了中间那份 EPUB。
  const verifyWarn = [];
  let vr = null;
  if (opt.verify !== false) {
    try { vr = await C.verifyEpub(built.bytes, { chapters }); }
    catch (e) { verifyWarn.push('成品验收没跑起来：' + e.message); }
  }

  // 写盘（T6）：内容先写同目录的临时名，写完再「占名 + rename」一次提交。
  // 原来直接写正式名，中途断电 / 被杀会在书库里留一份打不开的半截 epub。
  const stem = safeName(title);
  const tmpOut = tempSibling(outDir, stem, fmt);

  let conv = null;
  try {
    if (fmt === 'epub') {
      fs.writeFileSync(tmpOut, built.bytes);
    } else {
      const exe = findConverter(opt.converter);
      if (!exe) {
        throw new Error(
          '找不到格式转换程序 jingshuge-convert.exe。' +
          '它应该和本程序放在同一个文件夹里；也可以用 --converter 指定路径，或设环境变量 JINGSHUGE_CONVERT。',
        );
      }
      const tmp = path.join(os.tmpdir(), `jingshuge_${process.pid}_${Date.now()}.epub`);
      fs.writeFileSync(tmp, built.bytes);
      try {
        // 转换器往临时名里写，写完由本进程提交 —— 它自己崩了也污染不到正式名字
        runConverter(exe, tmp, tmpOut, fmt);
      } finally {
        try { fs.unlinkSync(tmp); } catch (e) { /* 临时文件删不掉不影响结果 */ }
      }
      conv = exe;
    }
  } catch (e) {
    try { fs.unlinkSync(tmpOut); } catch (_) { /* 清理失败不掩盖真正的原因 */ }
    throw e;
  }

  const finalPath = commitTemp(tmpOut, outDir, stem, fmt);
  const renamed = path.basename(finalPath) !== `${stem}.${fmt}`;

  const size = fs.statSync(finalPath).size;

  // 验收（T5）：结论进 stdout JSON 与历史，明细进 配置目录\reports\<id>.json。
  // 0.6.7 起不再往成品旁边写「书名.验收.txt」侧车。
  const histId = genHistId();
  let reportFile = '';
  if (vr) {
    reportFile = saveReportFile(histId, vr);
    if (!reportFile) verifyWarn.push('验收明细写不进去（结论仍记在历史里）');
    if (!vr.ok) {
      for (const p of (vr.问题 || []).filter((x) => x.级 === 'fail').slice(0, 5)) verifyWarn.push('成品验收：' + p.说明);
    }
  }

  const result = {
    ok: true,
    输出: finalPath,
    格式: fmt,
    书名: title,
    作者: author,
    源类型: src.srcType || src.kind,
    源大小MB: +(src.size / 1048576).toFixed(2),
    大小MB: +(size / 1048576).toFixed(2),
    编码: encoding,
    总行数: lineCount,
    卷数: vols.length,
    章数: chapters,
    ...(tocLevel === 'auto' ? { 目录层级: '自适应' } : { 目录层级: tocLevel === '3' ? '三级' : '两级' }),
    卷: vols.map((v, i) => ({
      序: i + 1,
      卷名: v.name || '',
      起行: src.kind === 'epub' ? null : (v.chapters.length ? v.chapters[0].line + 1 : null),
      章数: v.chapters.length,
    })),
    问题: {
      广告: stats.ads || 0,
      分隔线: stats.seps || 0,
      重复页眉: stats.headers || 0,
      空标题并段: stats.folded || 0,
      疑似标题未计入: (stats.skip || []).length,
      编号不连续: (stats.typo || []).length,
    },
    告警: [...(src.kind === 'epub'
      ? extraWarn
      : buildWarnings(chapters, stats.bodyChars || 0, !!looseFlag).concat(extraWarn)), ...verifyWarn],
    重名改名: renamed,
    有封面: !!cover,
    // 正文插图（T7）：只有源书真带图才出现这个键，没图的书报告结构与旧版一字不差
    ...(defImages.length ? { 插图: defImages.length } : {}),
    ...(meta.translator || meta.publisher || meta.isbn || subjects.length || meta.description ||
      (meta.language && meta.language !== 'zh-CN') ? {
      元数据: {
        译者: meta.translator || null, 出版社: meta.publisher || null, ISBN: meta.isbn || null,
        分类: subjects, 语言: meta.language, 简介: meta.description || null,
      },
    } : {}),
    ...(zhStat.模式 !== 'off' ? { 简繁: { 模式: zhStat.模式 === 's2t' ? '简→繁' : '繁→简', 转换字: zhStat.字 + zhStat.词, 影响章: zhStat.影响章 } } : {}),
    // 章末注（T2）：只有真走到注文块的书才出现这个键，其余书报告结构与旧版一字不差
    ...(stats.notes && stats.notes.chapters ? {
      章末注: { 章: stats.notes.chapters, 条: stats.notes.items, 删圈码: stats.notes.marks },
    } : {}),
    // 重复章（T3）：源文件把同一章印两遍，整块跳过；只有真遇到才出现这个键
    ...(stats.dup && stats.dup.chapters ? {
      重复章: { 处: stats.dup.chapters, 删行: stats.dup.lines, 删字: stats.dup.chars },
    } : {}),
    // 诗词（T4）：只换排版、不动字，报告里点一句让用户知道为什么那几行居中了
    ...(stats.verse && stats.verse.lines ? {
      诗词: { 段: stats.verse.chapters, 行: stats.verse.lines },
    } : {}),
    ...(ruleStat ? {
      规则: { 文件: rulePack.file || null, 条数: ruleStat.条数, 命中: ruleStat.命中, 影响章: ruleStat.影响章 },
    } : {}),
    ...(vr ? {
      验收: {
        通过: vr.ok, 摘要: vr.摘要, 错误: vr.失败数, 提醒: vr.警告数,
        项数: Array.isArray(vr.检查) ? vr.检查.length : 0,
        明细: reportFile ? path.join(reportsDir(), reportFile) : null,
        统计: vr.统计,
      },
    } : {}),
    耗时ms: Date.now() - t0,
  };

  if (opt.history !== false) {
    const rec = {
      id: histId,
      title,
      author,
      fmt,
      path: finalPath,
      size,
      time: Date.now(),
      chapters,
      volumes: vols.length,
      srcName: path.basename(file),
      hasCover: !!cover,
      renamed,
      hash: fileHash(finalPath),
    };
    // T5：验收摘要 + 元数据一起进历史（两者都可缺省，旧记录读出来仍是十项）
    const vs = verifySum(vr, reportFile);
    if (vs) rec.verify = vs;
    const mt = histMeta(meta, subjects);
    if (mt) rec.meta = mt;
    result.写入历史 = appendHistory(rec);
  }

  return result;
}
