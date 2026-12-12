/* 命令行接口自检
 *
 *   node 验收脚本/check_tools.mjs           快速（约 20 秒）
 *   node 验收脚本/check_tools.mjs --full    加上 JSH_BOOKS_DIR 20 本回归（约 1 分钟）
 *
 * 检查的是成品 exe，不是源码 —— 打包之后跑这个。
 */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { checkAll } from '../源码/tools/version.mjs';   // 版本号唯一口径
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(here, '..');
const EXE = path.join(ROOT, '命令行', 'jingshuge-CLI.exe');
const CONV = path.join(ROOT, '命令行', 'jingshuge-convert.exe');
const BOOK = need(CORPUS_BOOK, '一本 800+ 章的中文小说 TXT（book）');
const SMALL = need(CORPUS_BOOK2 || CORPUS_BOOK, '一本 200~400 章的中文小说 TXT（book2）');

const TMP_OUT = path.join(os.tmpdir(), 'jingshuge_check_' + Date.now());
const TMP_HOME = path.join(TMP_OUT, 'home');
fs.mkdirSync(TMP_HOME, { recursive: true });

// 所有调用都用临时配置目录，绝不碰用户真实的 config.json / history.json
const ENV = { ...process.env, JINGSHUGE_HOME: TMP_HOME };

let pass = 0, fail = 0;
const ok = (name, extra = '') => { pass++; console.log(`✓ ${name}${extra ? '　' + extra : ''}`); };
const bad = (name, extra = '') => { fail++; console.log(`✗ ${name}${extra ? '　' + extra : ''}`); };

function run(args, timeout = 180000) {
  const r = spawnSync(EXE, args, { encoding: 'utf8', env: ENV, timeout });
  // exe 不存在 / 启动失败时 spawnSync 给的是 error + undefined 的 stdout/stderr；
  // 不兜住的话后面 r.stdout.match 会甩一屏堆栈，看不出是「没构建」。
  return { status: r.status, stdout: r.stdout || '', stderr: r.stderr || '', error: r.error };
}

// ---------------------------------------------------------------- 0. 文件齐不齐
for (const [name, p] of [['jingshuge-CLI.exe', EXE], ['jingshuge-convert.exe', CONV]]) {
  fs.existsSync(p) ? ok(`${name} 存在`, (fs.statSync(p).size / 1048576).toFixed(1) + ' MB')
                   : bad(`${name} 不存在`, p);
}
{
  // T8：五款内置字体必须跟着命令行一起走，否则 --font-preset 在装机版上会失效
  const fd = path.join(ROOT, '命令行', 'fonts');
  const want = ['source-han-serif.otf', 'source-han-sans.otf', 'lxgw-wenkai.ttf', 'zhuque-fangsong.ttf', '975maru-sc.ttf'];
  const miss = want.filter((n) => !fs.existsSync(path.join(fd, n)));
  miss.length ? bad('内置字体五款随包', '缺 ' + miss.join('、')) : ok('内置字体五款随包', 'fonts\\ 目录');
}
{
  // 界面预览把字体做成 blob 交给 @font-face，CSP 不放 blob 的话包内预览永远不变样子（踩到）
  const conf = JSON.parse(fs.readFileSync(path.join(ROOT, '源码', 'src-tauri', 'tauri.conf.json'), 'utf8'));
  const csp = (conf.app && conf.app.security && conf.app.security.csp) || '';
  const m = csp.match(/font-src([^;]*)/);
  m && /blob:/.test(m[1])
    ? ok('CSP 放行 blob 字体', m[0].trim())
    : bad('CSP 放行 blob 字体', csp ? 'font-src 缺 blob：' + (m ? m[0] : '整条没写') : '没有 CSP');
  // connect-src 不能再放行任意 https（只留更新用的两个镜像 + 本机 8777）
  const cm = csp.match(/connect-src([^;]*)/);
  const conn = cm ? cm[1] : '';
  (!/(^|\s)https:(\s|$)/.test(conn) && /raw\.githubusercontent\.com/.test(conn) && /cdn\.jsdelivr\.net/.test(conn))
    ? ok('CSP 外联只放更新镜像', conn.trim())
    : bad('CSP 外联只放更新镜像', conn.trim() || '没有 connect-src');
  // 无路径限制的 read_text_file 命令必须删干净（含注册处）
  const rs = fs.readFileSync(path.join(ROOT, '源码', 'src-tauri', 'src', 'main.rs'), 'utf8');
  (!/fn read_text_file/.test(rs) && !/read_text_file[,\s]/.test(rs))
    ? ok('遗留读文件命令已删除', 'read_text_file')
    : bad('遗留读文件命令已删除', 'main.rs 里仍有 read_text_file');
}

// ---------------------------------------------------------------- 0.5 没构建命令行 exe 就别往下跑
// 有语料、但没跑过 源码/tools/build.mjs 时，spawnSync 直接 ENOENT：以前会先吐一串 ✗，
// 然后在 `a.stdout.match` 上抛 TypeError 收场。这里先说清原因再退出。
// 退出码用 1（失败）：2 在 run_all 里是「缺素材，显式跳过」，不能拿来掩盖没构建。
if (!fs.existsSync(EXE)) {
  bad('命令行 exe 可用', `找不到 ${EXE}，先跑 node 源码/tools/build.mjs`);
  console.log(`\n${pass}/${pass + fail} 通过`);
  console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
  process.exit(1);
}

// ---------------------------------------------------------------- 1. 基本命令
{
  const r = run(['--version']);
  r.status === 0 && /净书阁 命令行版 \d+\.\d+\.\d+/.test(r.stdout) ? ok('--version', r.stdout.trim()) : bad('--version', (r.stderr || r.stdout || '').slice(0, 120));
}
{
  const r = run(['--help']);
  r.status === 0 && r.stdout.includes('--inspect') && r.stdout.includes('--font-preset')
    ? ok('--help') : bad('--help', (r.stdout || r.stderr || '').slice(0, 120));
}

// ---------------------------------------------------------------- 1.5 主程序入口分流
// 别人（尤其 AI）常常只会启动「净书阁.exe」。0.2.0 起它带参数会自动转给命令行版，
// 不带参数但输出被管道接走时只打印指引 —— 目的是不让调用方卡在一个关不掉的窗口上。
const MAIN = [
  path.join(ROOT, '源码', 'src-tauri', 'target', 'release', '净书阁.exe'),
  path.join(ROOT, '源码', 'src-tauri', 'target', 'release', 'jingshuge.exe'),
  'D:/净书阁/净书阁.exe',
].find((p) => fs.existsSync(p));
if (!MAIN) {
  console.log('· 跳过主程序入口检查（没找到已构建的 净书阁.exe）');
} else {
  {
    const r = spawnSync(MAIN, ['--help'], { encoding: 'utf8', env: ENV, timeout: 30000 });
    r.status === 0 && /--inspect/.test(r.stdout || '')
      ? ok('主程序 --help 转交命令行版', '没有开窗口')
      : bad('主程序 --help 转交命令行版', (r.stderr || r.stdout || '').slice(0, 160));
  }
  {
    const r = spawnSync(MAIN, [SMALL, '--inspect', '--json', '--quiet'], { encoding: 'utf8', env: ENV, timeout: 120000 });
    let j = null;
    try { j = JSON.parse(r.stdout); } catch (e) { /* 下面统一报 */ }
    j && j.章数 > 0
      ? ok('主程序带书参数直接体检', `${j.卷数} 卷 ${j.章数} 章，stdout 是纯 JSON`)
      : bad('主程序带书参数直接体检', (r.stderr || r.stdout || '').slice(0, 160));
  }
  {
    // 不传参数、stdout 是管道 —— 这正是 AI 用 subprocess 调用时的样子。
    const t0 = Date.now();
    const r = spawnSync(MAIN, [], { encoding: 'utf8', env: ENV, timeout: 15000 });
    const ms = Date.now() - t0;
    r.status === 1 && /图形界面版/.test(r.stdout || '') && ms < 10000
      ? ok('无参数被管道调用：打印指引即退出', `${ms} ms，不弹窗`)
      : bad('无参数被管道调用', `退出码 ${r.status}，${ms} ms`);
  }
}

// ---------------------------------------------------------------- 2. 体检
{
  const r = run([BOOK, '--inspect', '--json', '--quiet']);
  let j = null;
  try { j = JSON.parse(r.stdout); } catch (e) { /* 下面统一报 */ }
  if (j && j.卷数 === 3 && j.章数 === 1464) ok('体检《重塑千禧年代》', `3 卷 1464 章`);
  else bad('体检《重塑千禧年代》', j ? `${j.卷数} 卷 ${j.章数} 章` : (r.stderr || '输出不是 JSON'));
}

// ---------------------------------------------------------------- 3. 手动卷首（追加语义）
{
  const r = run([BOOK, '--inspect', '--json', '--quiet', '--volume', '一去不回=第三卷']);
  let j = null;
  try { j = JSON.parse(r.stdout); } catch (e) { /* 同上 */ }
  if (j && j.卷数 === 4 && j.章数 === 1464 && j.卷[2].卷名 === '第三卷') {
    ok('追加卷首（关键词）', '4 卷 1464 章，第三卷=一去不回');
  } else {
    bad('追加卷首（关键词）', j ? `${j.卷数} 卷 ${j.章数} 章` : (r.stderr || '输出不是 JSON'));
  }
}
{
  const r = run([BOOK, '--inspect', '--json', '--quiet', '--only-volumes', '--volume', '1=第一卷', '--volume', '一去不回=第三卷']);
  let j = null;
  try { j = JSON.parse(r.stdout); } catch (e) { /* 同上 */ }
  j && j.卷数 === 2 ? ok('--only-volumes 只用手动卷首', '2 卷') : bad('--only-volumes 只用手动卷首', j ? `${j.卷数} 卷` : r.stderr);
}

// ---------------------------------------------------------------- 4. 三种格式落盘
// 文件头按**真实容器结构**判：EPUB 是 ZIP（PK），KFX 是 "CONT"，
// AZW3 是 PalmDB 容器 —— "BOOKMOBI" 固定在 0x3C，文件最前面是 32 字节库名 + 时间戳，
// 不是 "1\0"。以前这里按 "1\0" 判，成品明明是合法 AZW3 也会被判「文件头不对」。
function headOk(fmt, buf) {
  if (fmt === 'epub') return buf[0] === 0x50 && buf[1] === 0x4b;
  if (fmt === 'kfx') return buf[0] === 0x43 && buf[1] === 0x4f;             // "CO"
  if (fmt === 'azw3') {
    if (buf[0] === 0x31 && buf[1] === 0x00) return true;                    // 少数工具写 "1\0"
    return buf.subarray(0x3c, 0x3c + 8).toString('latin1') === 'BOOKMOBI';
  }
  return false;
}
for (const fmt of ['epub', 'azw3', 'kfx']) {
  const r = run([SMALL, '--fmt', fmt, '--out', TMP_OUT, '--quiet', '--no-history']);
  const out = r.status === 0 ? (r.stdout.match(/位置　(.+)/) || [])[1] : null;
  if (!out || !fs.existsSync(out.trim())) { bad(`输出 ${fmt}`, r.stderr || '没找到输出文件'); continue; }
  const buf = fs.readFileSync(out.trim());
  headOk(fmt, buf)
    ? ok(`输出 ${fmt}`, (buf.length / 1048576).toFixed(2) + ' MB，文件头正常')
    : bad(`输出 ${fmt}`, '文件头不对：' + buf.subarray(0, 4).toString('hex') +
      ' / 0x3C=' + buf.subarray(0x3c, 0x44).toString('latin1'));
}

// ---------------------------------------------------------------- 5. 重名保护
{
  const a = run([SMALL, '--fmt', 'epub', '--out', TMP_OUT, '--quiet', '--no-history']);
  const b = run([SMALL, '--fmt', 'epub', '--out', TMP_OUT, '--quiet', '--no-history']);
  const p1 = (a.stdout.match(/位置　(.+)/) || [])[1];
  const p2 = (b.stdout.match(/位置　(.+)/) || [])[1];
  p1 && p2 && p1.trim() !== p2.trim() && /\(\d+\)\.epub$/.test(p2.trim())
    ? ok('重名不覆盖', path.basename(p2.trim()))
    : bad('重名不覆盖', `${p1} / ${p2}`);
}

// ---------------------------------------------------------------- 6. 错误处理
{
  const r = run(['D:/绝对不存在.txt', '--inspect']);
  r.status !== 0 && /找不到文件/.test(r.stderr) ? ok('文件不存在时非零退出', `退出码 ${r.status}`)
                                                 : bad('文件不存在时非零退出');
}

// ---------------------------------------------------------------- 7. 命令行对 AI 的契约
{
  // --chapters：全量章标题（带行号），AI 逐条核对官方目录用
  const r = run([BOOK, '--inspect', '--json', '--quiet', '--chapters']);
  let j = null;
  try { j = JSON.parse(r.stdout); } catch (e) { /* 下面统一报 */ }
  const lists = j && Array.isArray(j.卷) ? j.卷.map((v) => v.章 || []) : [];
  const total = lists.reduce((a, l) => a + l.length, 0);
  const first = lists[0] && lists[0][0];
  j && total === j.章数 && first && first.行 > 0 && typeof first.题 === 'string'
    ? ok('--inspect --chapters 全量章标题', `${total} 章，首章「${first.题}」在第 ${first.行} 行`)
    : bad('--inspect --chapters 全量章标题', j ? `章数组共 ${total} 条，应为 ${j.章数}` : (r.stderr || '输出不是 JSON'));
}
{
  // MCP 已移除：老客户端可能还拿 mcp 参数来调，必须立刻给中文指引退出，不能挂住
  const t0 = Date.now();
  const r = run(['mcp'], 15000);
  const ms = Date.now() - t0;
  r.status === 1 && /MCP 服务已移除/.test(r.stderr || '') && ms < 10000
    ? ok('mcp 入口已移除', `${ms} ms 退出，中文指引`)
    : bad('mcp 入口已移除', `退出码 ${r.status}，${ms} ms`);
}
{
  const r = run(['--help']);
  r.status === 0 && /退出码 0/.test(r.stdout) && /--chapters/.test(r.stdout)
    ? ok('--help 写明退出码与 --chapters')
    : bad('--help 写明退出码与 --chapters');
}

// ---------------------------------------------------------------- 8. 20 本回归（可选）
if (process.argv.includes('--full')) {
  const BASE = [
    ['一世之尊', 8, 1410], ['亏成首富从游戏开始', 3, 1677], ['信息全知者', 1, 1033],
    ['剑徒之路', 1, 2339], ['剑道独尊', 1, 1486], ['大道争锋', 9, 2352],
    ['完美世界', 1, 2018], ['希灵帝国', 2, 1660], ['我加载了恋爱游戏', 1, 360],
    ['文艺时代', 1, 828], ['神国之上', 6, 483], ['突然成仙了怎么办', 3, 889],
    ['苍青之剑', 8, 868], ['遮天', 1, 1821], ['重燃', 5, 755],
    ['重生之大涅槃', 7, 735], ['重生之官路商途', 1, 1209], ['重生野性时代', 3, 735],
    ['问道红尘', 13, 1172], ['黎明之剑', 4, 1596],
  ];
  const files = fs.readdirSync(needDir(CORPUS_BOOKS_DIR, '放着一批 txt 的目录（--full 用）')).filter((f) => /\.txt$/i.test(f));
  for (const [kw, v, c] of BASE) {
    const f = files.find((x) => x.includes(kw));
    if (!f) { bad(kw, '找不到文件'); continue; }
    const r = run([path.join(CORPUS_BOOKS_DIR, f), '--inspect', '--json', '--quiet']);
    let j = null;
    try { j = JSON.parse(r.stdout); } catch (e) { /* 下面报 */ }
    j && j.卷数 === v && j.章数 === c ? ok(kw, `${j.卷数} 卷 ${j.章数} 章`)
                                     : bad(kw, j ? `${j.卷数} 卷 ${j.章数} 章，应为 ${v} 卷 ${c} 章` : r.stderr);
  }
}

// ---------------------------------------------------------------- 9. 安装包组装前提
// 界面打包会把这个 exe 当成 sidecar 带进去；缺一个 cargo tauri build 直接失败。
// 这一节是防止「改了 exe 忘了同步 sidecar」，打出来的安装包还是旧版。
{
  const BIN = path.join(ROOT, '源码', 'src-tauri', 'binaries');
  const confPath = path.join(ROOT, '源码', 'src-tauri', 'tauri.conf.json');
  let want = [];
  try {
    want = (JSON.parse(fs.readFileSync(confPath, 'utf8')).bundle || {}).externalBin || [];
  } catch (e) { /* 下面统一报 */ }
  const hasAi = want.some((x) => x.includes('jingshuge-CLI'));
  const hasConv = want.some((x) => x.includes('jingshuge-convert'));
  hasAi && hasConv
    ? ok('安装包配置 externalBin', want.join(' + '))
    : bad('安装包配置 externalBin', JSON.stringify(want));

  const triples = fs.existsSync(BIN)
    ? fs.readdirSync(BIN).filter((f) => /^jingshuge-CLI-.+\.exe$/.test(f))
    : [];
  if (!triples.length) {
    bad('sidecar 文件缺失', '先跑 源码/tools/build.mjs');
  } else {
    const triple = triples[0].replace(/^jingshuge-CLI-/, '');
    const sameSize = (a, b) => fs.existsSync(a) && fs.existsSync(b) && fs.statSync(a).size === fs.statSync(b).size;
    const ai = path.join(BIN, triples[0]);
    const cv = path.join(BIN, 'jingshuge-convert-' + triple);
    sameSize(ai, EXE)
      ? ok('sidecar 与交付 exe 一致', triple)
      : bad('sidecar 与交付 exe 不一致', '交付 exe 更新了？重跑 源码/tools/build.mjs');
    sameSize(cv, CONV)
      ? ok('sidecar 转换工具一致')
      : bad('sidecar 转换工具不一致', cv);
  }
}

// ---------------------------------------------------------------- 10. 版本号 18 处一致
// 0.6.4 栽过一次：main.rs 的 const VERSION 还停在 0.6.3，装好的包顶栏显示旧号，
// 而 --version 与文件属性都是新的 —— 光看那两处永远发现不了。
// 把这个口径收到一处：核对逻辑在 源码/tools/version.mjs，
// 覆盖 11 处字面量（package.json / index.html×4 / Cargo.toml / Cargo.lock / tauri.conf.json×2 / 根 version.json×2）
// + 7 处派生（main.rs×3 走 env!，build.mjs / cli.mjs×2 / 原型服务 走 version.json）。
// 那边加一处，这里自动跟着管 —— 不要再在脚本里单独 grep 版本号。
{
  const r = checkAll();
  const exeVer = (run(['--version']).stdout.match(/命令行版\s*([\d.]+)/) || [])[1] || null;
  const wrong = [...r.spots.filter((s) => !s.ok), ...r.derived.filter((d) => !d.ok)];
  if (r.ok && exeVer === r.version) {
    ok('版本号 18 处一致', `v${r.version}（11 处字面量 + 7 处派生；exe 也报 ${exeVer}）`);
  } else {
    bad('版本号 18 处一致',
      (wrong.length ? wrong.map((w) => `${w.rel}：${w.why}`).join('　')
                    : `源码全是 ${r.version}，但 exe 报 ${exeVer} —— 该重跑 源码/tools/build.mjs`));
  }
}

// ---------------------------------------------------------------- 11. 默认输出目录（0.6.11）
// 实测 2026-12-08 要求：默认输出从 D:\电子书 改到 桌面\电子书，旧位置直接弃用（不搬文件）；
// 但用户自己挑过的目录不能动。这里直接问源码里的 defaultOutDir / readConfig，
// 配置写在临时 JINGSHUGE_HOME 里，不碰真实目录。
{
  const libUrl = pathToFileURL(path.join(ROOT, '源码', 'tools', 'lib.mjs')).href;
  const helper = path.join(TMP_OUT, 'check_default_dir.mjs');
  fs.writeFileSync(helper, `
import fs from 'node:fs';
import path from 'node:path';
const m = await import(${JSON.stringify(libUrl)});
const home = process.env.JINGSHUGE_HOME;
const file = path.join(home, 'config.json');
const write = (o) => fs.writeFileSync(file, JSON.stringify(o, null, 2));
const out = { def: m.defaultOutDir() };
write({ outDir: 'D:\\\\电子书', fmt: 'azw3', extra: 1 });
out.migrated = m.readConfig();
out.persisted = JSON.parse(fs.readFileSync(file, 'utf8'));
write({ outDir: 'D:\\\\我的书', fmt: 'epub' });
out.kept = m.readConfig();
console.log(JSON.stringify(out));
`, 'utf8');
  const r = spawnSync(process.execPath, [helper], { encoding: 'utf8', env: ENV, timeout: 30000 });
  let j = null;
  try { j = JSON.parse(r.stdout); } catch (e) { /* 下面统一报 */ }
  const wantDef = path.join(os.homedir(), 'Desktop', '电子书');
  j && j.def === wantDef
    ? ok('默认输出 = 桌面\\电子书', j.def)
    : bad('默认输出 = 桌面\\电子书', (r.stdout || r.stderr || '').slice(0, 160));
  j && j.migrated.outDir === wantDef && j.persisted.outDir === wantDef
    && j.persisted.fmt === 'azw3' && j.persisted.extra === 1
    ? ok('旧输出目录直接弃用', 'D:\\电子书 → ' + wantDef + '（不搬文件，fmt/其他字段保留）')
    : bad('旧输出目录直接弃用', JSON.stringify(j && { migrated: j.migrated, persisted: j.persisted }));
  j && j.kept.outDir === 'D:\\我的书'
    ? ok('用户自选目录保留', j.kept.outDir)
    : bad('用户自选目录保留', JSON.stringify(j && j.kept));
}

// ---------------------------------------------------------------- 收尾
fs.rmSync(TMP_OUT, { recursive: true, force: true });
console.log(`\n${pass}/${pass + fail} 通过`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
