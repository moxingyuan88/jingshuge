/* ============================================================================
 * batch.mjs —— 命令行批量编排（给 AI 用）
 *
 *   jingshuge-CLI --batch 清单.json --jobs 4 --json
 *
 * 设计要点：
 *   - GUI 不参与，界面仍是单本五步。这里只编排命令行。
 *   - 真并发：主进程开 N 个子进程，每个子进程就是「现有单本命令」，
 *     复用已验证的单本路径（engine.js / epub.js 一行不改）。
 *     exe 是 Node SEA，子进程直接 spawn 自己（process.execPath）最稳。
 *   - 两个并发坑都堵上：
 *     ① 历史记录：子进程一律 --no-history，跑完由主进程**串行**合并写入，
 *        不会读-改-写互相冲掉。
 *     ② 同名覆盖：每本书先写到自己的暂存子目录，主进程再串行占名（claimPath）、
 *        rename 到最终目录 —— 跨进程也不会撞名。
 *   - 错误隔离：一本失败不影响其余；汇总报告逐本给 ok/错误。
 *
 * 清单格式（JSON）：
 *   {
 *     "jobs": 4, "out": "D:\\书库", "fmt": "epub", "history": true,
 *     "books": [
 *       { "file": "a.txt", "title": "书名", "author": "作者", "cover": "a.jpg",
 *         "volume": ["129=第一卷", "一去不回=第三卷"], "skipClean": true,
 *         "dropLines": [15, 20], "fmt": "azw3" },
 *       { "file": "b.txt", "inspect": true, "chapters": true },
 *       "c.txt"
 *     ]
 *   }
 *   books 也可以是裸数组；条目可以是字符串（只给路径，用全局默认）。
 *   每本书的选项原样转成单本命令行参数，由子进程校验，写法与 --help 一致。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { isSea } from 'node:sea';
import { readConfig, appendHistory, safeName, claimPath, genHistId, fileHash } from './lib.mjs';

/** 子进程怎么启动自己：SEA exe 直接跑 execPath；源码模式跑 node cli.mjs */
function selfArgv0() {
  if (isSea()) return [process.execPath];
  return [process.execPath, process.argv[1]];
}

// 子进程也要有硬上限：卡住的子进程会让整批永远挂着，喷日志的会吃光内存。
const CHILD_TIMEOUT_MS = Number(process.env.JSH_BATCH_TIMEOUT_MS) || 15 * 60 * 1000;  // 单本 15 分钟
const CHILD_TAIL = 64 * 1024;   // 每个子进程只留尾部 64 KB 输出（报错信息都在尾部）

function tailAppend(prev, d) {
  const s = prev + d;
  return s.length > CHILD_TAIL * 2 ? s.slice(-CHILD_TAIL) : s;
}

/** 跑一条完整命令（argv[0] 是程序名）。导出是为了验收能直接喂一条会卡住的命令。 */
export function runChildRaw(argv, timeoutMs) {
  const limit = timeoutMs || CHILD_TIMEOUT_MS;
  return new Promise((resolve) => {
    const [cmd, ...pre] = argv;
    let p;
    try {
      p = spawn(cmd, pre, { windowsHide: true });
    } catch (e) {
      resolve({ code: -1, out: '', err: String(e && e.message || e) });
      return;
    }
    let out = '', err = '';
    let done = false;
    let timedOut = false;
    const finish = (r) => {
      if (done) return;
      done = true;
      clearTimeout(timer);
      resolve(r);
    };
    const timer = setTimeout(() => {
      timedOut = true;
      try { p.kill(); } catch (_) { /* 已经退出 */ }
      // Windows 上 kill 有时打不穿（孙进程还在），3 秒后再补一刀
      setTimeout(() => { try { p.kill('SIGKILL'); } catch (_) { /* ignore */ } }, 3000);
    }, limit);
    timer.unref && timer.unref();
    p.stdout.setEncoding('utf8');
    p.stderr.setEncoding('utf8');
    p.stdout.on('data', (d) => { out = tailAppend(out, d); });
    p.stderr.on('data', (d) => { err = tailAppend(err, d); });
    p.on('error', (e) => finish({ code: -1, out, err: String(e && e.message || e) }));
    p.on('close', (code) => {
      if (timedOut) {
        finish({
          code: -1,
          out,
          err: err + `\n（这一本超过 ${limit >= 60000 ? Math.round(limit / 60000) + ' 分钟' : Math.max(1, Math.round(limit / 1000)) + ' 秒'}，已中止）`,
        });
        return;
      }
      finish({ code: code == null ? -1 : code, out, err });
    });
  });
}

function runChild(args) {
  return runChildRaw([...selfArgv0(), ...args]);
}

/**
 * 清掉上次被强杀留下的暂存目录（`.jsh-batch-<pid>-<i>`）。里面往往还躺着半截成品，
 * 混在书库里很碍眼。只删一小时以前的 —— 本次正在跑的那些目录都是几分钟内的。
 */
const sweptStaging = new Set();
function sweepStaging(dir) {
  if (sweptStaging.has(dir)) return;
  let names = [];
  // 目录还不存在就没什么可扫的，也别记成「已扫过」——后面这本建好目录的还要扫
  try { names = fs.readdirSync(dir); } catch (e) { return; }
  sweptStaging.add(dir);
  const cutoff = Date.now() - 3600 * 1000;
  for (const n of names) {
    if (!n.startsWith('.jsh-batch-')) continue;
    const p = path.join(dir, n);
    try {
      if (fs.statSync(p).mtimeMs < cutoff) fs.rmSync(p, { recursive: true, force: true });
    } catch (e) { /* 删不掉不影响这一批 */ }
  }
}

/** 固定并发数的任务池：结果按原顺序回填 */
async function pool(items, jobs, worker) {
  const results = new Array(items.length);
  let next = 0;
  const runner = async () => {
    for (;;) {
      const i = next++;
      if (i >= items.length) return;
      results[i] = await worker(items[i], i);
    }
  };
  const n = Math.max(1, Math.min(jobs, items.length));
  await Promise.all(Array.from({ length: n }, runner));
  return results;
}

function asLineList(v) {
  if (v == null) return null;
  if (Array.isArray(v)) return v.join(',');
  return String(v);
}

/** 把一本书的清单选项转成单本命令行参数（校验交给子进程） */
function bookArgs(b, g, stagingDir) {
  const args = [b.file, '--json', '--quiet', '--no-history'];
  const push = (flag, val) => { if (val != null && val !== '') args.push(flag, String(val)); };

  if (b.inspect) {
    args.push('--inspect');
    if (b.chapters) args.push('--chapters');
  } else {
    push('--out', stagingDir);
    push('--fmt', b.fmt || g.fmt);
  }
  push('--title', b.title);
  push('--author', b.author);
  push('--cover', b.cover);
  push('--converter', b.converter || g.converter);
  push('--preset', b.preset != null ? b.preset : g.preset);
  push('--font-size', b.fontSize != null ? b.fontSize : g.fontSize);
  push('--line-height', b.lineHeight != null ? b.lineHeight : g.lineHeight);
  push('--margin', b.margin != null ? b.margin : g.margin);
  push('--indent', b.indent != null ? b.indent : g.indent);
  const bookFont = b.font != null ? b.font : g.font;
  push('--font', bookFont);
  // 给了具体字体文件就不再传预设，命令行那边两者互斥
  if (bookFont == null) push('--font-preset', b.fontPreset != null ? b.fontPreset : g.fontPreset);
  push('--css', b.css != null ? b.css : g.css);
  push('--translator', b.translator || g.translator);
  push('--publisher', b.publisher || g.publisher);
  push('--isbn', b.isbn || g.isbn);
  push('--language', b.language || g.language);
  push('--zh', b.zh || g.zh);
  push('--toc-level', b.tocLevel || g.tocLevel);
  push('--description', b.description || g.description);
  for (const x of (Array.isArray(b.subject) ? b.subject : (b.subject ? [b.subject] : []))) push('--subject', x);

  const vols = Array.isArray(b.volume) ? b.volume : (b.volume != null ? [b.volume] : []);
  for (const v of vols) args.push('--volume', String(v));
  if (b.onlyVolumes) args.push('--only-volumes');

  if (b.skipClean) args.push('--skip-clean');
  if (b.typoClean) args.push('--typo-clean');
  push('--keep-lines', asLineList(b.keepLines));
  push('--drop-lines', asLineList(b.dropLines));
  push('--join-lines', asLineList(b.joinLines));
  if (b.noVerify || g.noVerify) args.push('--no-verify');
  push('--rules', b.rules || g.rules);
  if (b.tocPage || g.tocPage) args.push('--toc-page');
  if (b.chapterNav || g.chapterNav) args.push('--chapter-nav');
  if (b.keepAds) args.push('--keep-ads');
  if (b.keepSeps) args.push('--keep-seps');
  if (b.keepHeaders) args.push('--keep-headers');
  return args;
}

function parseManifest(text) {
  let m;
  try {
    // 记事本/PowerShell 存的 UTF-8 常带 BOM（U+FEFF），JSON.parse 会把它当非法字符报错。
    // 先剥掉 BOM 再解析（全量测试 M1）。
    m = JSON.parse(String(text).replace(/^\uFEFF/, ''));
  } catch (e) {
    throw new Error('清单不是合法 JSON：' + e.message);
  }
  let books, g = {};
  if (Array.isArray(m)) {
    books = m;
  } else if (m && typeof m === 'object') {
    books = m.books;
    g = m;
  } else {
    throw new Error('清单顶层要是对象（含 books）或数组');
  }
  if (!Array.isArray(books) || !books.length) throw new Error('清单里 books 为空：至少要有一本书');
  const norm = books.map((b, i) => {
    if (typeof b === 'string') return { file: b };
    if (b && typeof b === 'object' && typeof b.file === 'string' && b.file.trim()) return b;
    throw new Error(`第 ${i + 1} 本书写法不对：要么是路径字符串，要么是含 file 的对象`);
  });
  return { books: norm, g };
}

function resolveJobs(a, g) {
  const raw = a.jobs != null ? a.jobs : g.jobs;
  const def = Math.max(1, Math.min(4, os.cpus().length || 1));
  if (raw == null || raw === '') return def;
  const n = Number(raw);
  if (!Number.isInteger(n) || n < 1 || n > 64) throw new Error('--jobs 要是 1~64 的整数');
  return n;
}

/**
 * 批量主流程。返回退出码：0 全成功 / 1 清单用法错 / 2 有书失败。
 * a 是 cli 解析出的参数（a.batch / a.jobs / a.json / a.quiet / a.history / a.outDir / a.fmt / a.converter）。
 */
export async function runBatch(a) {
  const t0 = Date.now();
  const say = (s) => { if (!a.json && !a.quiet) process.stdout.write(s + '\n'); };
  // 清单用法错：--json 时也要在 stdout 给 {ok:false,错误}，别让调用方只拿到空 stdout（M3）。
  const failUsage = (msg) => {
    if (a.json) console.log(JSON.stringify({ ok: false, 错误: msg }));
    console.error(msg);
    return 1;
  };

  let manifestPath = a.batch;
  let text;
  try {
    text = fs.readFileSync(manifestPath, 'utf8');
  } catch (e) {
    return failUsage('读不了清单：' + manifestPath + '（' + (e.code || e.message) + '）');
  }

  let books, g, jobs, cfg;
  try {
    ({ books, g } = parseManifest(text));
    jobs = resolveJobs(a, g);
    cfg = readConfig();
  } catch (e) {
    return failUsage('清单有问题：' + e.message);
  }

  const gOut = a.outDir || g.out || cfg.outDir;
  const gFmt = (a.fmt || g.fmt || cfg.fmt || 'epub').toLowerCase();
  const gConverter = a.converter || g.converter;
  const wantHistory = a.history !== false && g.history !== false;
  const global = {
    out: gOut, fmt: gFmt, converter: gConverter,
    preset: g.preset, fontSize: g.fontSize, lineHeight: g.lineHeight, margin: g.margin, indent: g.indent,
    font: g.font, fontPreset: g.fontPreset, css: g.css,
  };

  say(`批量　${books.length} 本　并发 ${jobs}　输出 ${gOut}　格式 ${gFmt}`);

  const histRecs = [];
  let done = 0;

  const results = await pool(books, jobs, async (b, i) => {
    const bookOut = path.resolve(b.out || gOut);
    const inspect = !!b.inspect;
    // 每本书一个独立暂存子目录（转换才需要）；体检不落盘。
    if (!inspect) sweepStaging(bookOut);
    const stagingDir = inspect ? null : path.join(bookOut, `.jsh-batch-${process.pid}-${i}`);
    const args = bookArgs(b, global, stagingDir);
    const r = await runChild(args);

    let rep = null;
    if (r.out && r.out.trim()) {
      try { rep = JSON.parse(r.out); } catch (e) { rep = null; }
    }

    const finish = (entry) => {
      done++;
      const tag = entry.ok ? '✓' : '✗';
      const name = entry.书名 || entry.文件 || b.file;
      if (entry.ok && !inspect) {
        say(`[${done}/${books.length}] ${tag} ${name}　${entry.卷数} 卷 ${entry.章数} 章　→ ${entry.输出}`);
      } else if (entry.ok) {
        say(`[${done}/${books.length}] ${tag} ${name}　体检 ${entry.卷数} 卷 ${entry.章数} 章`);
      } else {
        say(`[${done}/${books.length}] ${tag} ${name}　失败：${entry.错误}`);
      }
      return entry;
    };

    if (r.code !== 0 || !rep || rep.ok === false) {
      const why = (rep && (rep.错误 || rep.错误信息)) || (r.err || '').trim() || `子进程退出码 ${r.code}`;
      if (stagingDir) { try { fs.rmSync(stagingDir, { recursive: true, force: true }); } catch (e) {} }
      return finish({ 文件: b.file, ok: false, 错误: why });
    }

    if (inspect) {
      return finish({ ...rep, 文件: b.file, ok: true, 体检: true });
    }

    // 转换成功：把暂存成品串行占位、搬到最终目录，杜绝同名覆盖。
    try {
      const staged = rep.输出;
      const fmt = rep.格式 || gFmt;
      const title = rep.书名 || safeName(path.basename(b.file, path.extname(b.file)));
      fs.mkdirSync(bookOut, { recursive: true });
      // 原子占名：多进程同时抢同一个名字也只有一个成功，其余顺延 (2)/(3)，
      // 再 rename 覆盖那个 0 字节占位（旧的 existsSync 判断挡不住跨进程撞名）。
      const dest = claimPath(bookOut, safeName(title), fmt);
      try {
        fs.renameSync(staged, dest);
      } catch (e) {
        // 占位是 0 字节空壳，搬不过去就清掉，别在书库里留一本打不开的假书
        try { fs.unlinkSync(dest); } catch (_) {}
        throw e;
      }
      const size = fs.statSync(dest).size;
      const renamed = path.basename(dest) !== `${safeName(title)}.${fmt}`;
      // T5：验收结论跟着成品走，明细由子进程写进配置目录 reports\ ，
      // 不再有「书名.验收.txt」要在暂存目录与成品目录之间搬。
      if (wantHistory) {
        // 明细文件名就是子进程的验收 id —— 历史记录沿用同一个 id，
        // 删记录时才能连带删掉 reports\<id>.json（与界面版同一口径）
        const repId = rep.验收 && rep.验收.明细 ? path.basename(rep.验收.明细, '.json') : '';
        const rec = {
          id: repId || genHistId(),
          title, author: rep.作者 || '', fmt, path: dest, size, time: Date.now(),
          chapters: rep.章数, volumes: rep.卷数,
          srcName: path.basename(b.file), hasCover: !!rep.有封面, renamed,
          // 内容指纹（与单本导出、Rust 端同一算法）：没有它，批量产生的历史只能按
          // 「同名 + 大小」重新关联，换过版本但同名同大小的书会被认错。
          hash: fileHash(dest),
        };
        // 验收摘要与元数据（子进程已算好，这里原样搬进历史）
        if (rep.验收) {
          rec.verify = {
            ok: rep.验收.通过 === true, summary: rep.验收.摘要 || '',
            items: rep.验收.项数 || 0, failed: rep.验收.错误 || 0, warn: rep.验收.提醒 || 0,
            time: Date.now(),
            report: rep.验收.明细 ? path.basename(rep.验收.明细) : '',
          };
        }
        if (rep.元数据) {
          const m = rep.元数据;
          rec.meta = {
            translator: m.译者 || '', publisher: m.出版社 || '', isbn: m.ISBN || '',
            subjects: m.分类 || [], language: m.语言 || 'zh-CN', description: m.简介 || '',
          };
        }
        histRecs.push(rec);
      }
      return finish({
        ...rep, 文件: b.file, ok: true, 输出: dest,
        大小MB: +(size / 1048576).toFixed(2), 重名改名: renamed,
      });
    } catch (e) {
      return finish({ 文件: b.file, ok: false, 错误: '搬移成品失败：' + e.message });
    } finally {
      if (stagingDir) { try { fs.rmSync(stagingDir, { recursive: true, force: true }); } catch (e) {} }
    }
  });

  // 历史串行合并写入（主进程单线程，逐条 append，不会互相冲掉）
  let histOK = 0;
  if (wantHistory) {
    for (const rec of histRecs) { if (appendHistory(rec)) histOK++; }
  }

  const okCount = results.filter((x) => x && x.ok).length;
  const failCount = results.length - okCount;
  const verifyBad = results.filter((x) => x && x.ok && x.验收 && x.验收.通过 === false).length;
  const summary = {
    ok: failCount === 0,
    批量: true,
    总数: results.length,
    成功: okCount,
    失败: failCount,
    并发: jobs,
    写入历史: wantHistory ? histOK : 0,
    验收未通过: verifyBad,
    耗时ms: Date.now() - t0,
    书: results,
  };

  if (a.json) {
    console.log(JSON.stringify(summary, null, 2));
  } else {
    console.log(`完成　成功 ${okCount} / 失败 ${failCount}　共 ${results.length} 本　用时 ${(summary.耗时ms / 1000).toFixed(1)} 秒`);
    if (verifyBad) console.log(`注意　有 ${verifyBad} 本成品结构验收没通过，看各自结果里的「验收.明细」（配置目录 reports\\）`);
    if (failCount) {
      console.log('失败的书：');
      for (const x of results) if (!x.ok) console.log(`  ${x.文件}　${x.错误}`);
    }
  }
  return failCount === 0 ? 0 : 2;
}