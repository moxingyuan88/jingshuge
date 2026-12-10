/* ============================================================================
 * _corpus.mjs —— 测试语料的位置：一处配置，别散在每个脚本里
 *
 * 为什么有这个文件：验收脚本原来把真书路径写死在代码里（`D:/…/我的仙妻是反派…`），
 * 换台机器就全废，而且这种本机路径不该出现在公开仓库里。
 *
 * 查找顺序（先到先得）：
 *   1. 环境变量：JSH_BOOK / JSH_BOOK2 / JSH_BOOKS_DIR / GUIMI_BOOK
 *   2. 同目录 `corpus.local.json`（**不进仓库**，见 .gitignore）：
 *      { "book": "…", "book2": "…", "booksDir": "…", "baselineDir": "…", "guimi": "…" }
 *   3. 都没有 → 脚本报「缺素材」并退出（退出码 2），不甩 ENOENT 堆栈
 *
 * 需要哪两本书：
 *   book  —— 一本 800+ 章的中文小说 TXT（用于插入点/原子写盘/字体/EPUB 往返）
 *   book2 —— 一本 200~400 章的中文小说 TXT（用于界面 e2e 与多数源码级套件，跑得快）
 *   两本都只读，不会被改写。
 *
 * 想自己造：`node 验收脚本/make_sample_book.mjs` 会生成一本合成书（见该文件说明）。
 * ========================================================================== */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const LOCAL = path.join(HERE, 'corpus.local.json');

let conf = {};
try { conf = JSON.parse(fs.readFileSync(LOCAL, 'utf8')) || {}; } catch (e) { conf = {}; }

const pick = (...vals) => vals.find((v) => typeof v === 'string' && v.trim()) || '';

export const BOOK = pick(process.env.JSH_BOOK, conf.book);
export const BOOK2 = pick(process.env.JSH_BOOK2, conf.book2);
export const BOOKS_DIR = pick(process.env.JSH_BOOKS_DIR, conf.booksDir);
// 20 本引擎基线单独一个目录（和「随手抽几十本」的目录常常不是同一个）
export const BASELINE_DIR = pick(process.env.JSH_BASELINE_DIR, conf.baselineDir, conf.booksDir);
export const GUIMI_BOOK = pick(process.env.GUIMI_BOOK, conf.guimi);

/** 缺素材时给一句人话并退出，别让脚本在半路 ENOENT 炸出一屏堆栈 */
export function need(file, what) {
  if (file && fs.existsSync(file)) return file;
  console.log(`\n缺素材：${what}`);
  console.log(`  期望文件：${file || '（没配置）'}`);
  console.log('  配置办法（任选其一）：');
  console.log(' · 环境变量：JSH_BOOK=<长篇小说.txt>  JSH_BOOK2=<中篇小说.txt>');
  console.log(` · 或写 ${path.join('验收脚本', 'corpus.local.json')}：`);
  console.log('      { "book": "…", "book2": "…", "booksDir": "…" }');
  console.log('  也可以先跑 node 验收脚本/make_sample_book.mjs 造一本合成书顶上。');
  console.log('  （本仓库不分发任何书籍内容）');
  process.exit(2);
}

/** 目录版：给「批量抽查几十本」那种用法 */
export function needDir(dir, what) {
  if (dir && fs.existsSync(dir)) return dir;
  console.log(`\n缺素材：${what}`);
  console.log(`  期望目录：${dir || '（没配置）'}`);
  console.log('  配置：环境变量 JSH_BOOKS_DIR=<放着一批 txt 的目录>，或 corpus.local.json 里的 "booksDir"。');
  process.exit(2);
}
