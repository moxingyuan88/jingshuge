/* ============================================================================
 * version.mjs —— 版本号归一 + 全部字面量核对
 *
 *   node 源码/tools/version.mjs              核对（默认），不一致时退出码 1
 *   node 源码/tools/version.mjs --json       同上，输出机器可读结果
 *   node 源码/tools/version.mjs --set 1.0.0  以 version.json 为准，一次改完所有字面量
 *
 * 为什么要这个东西：版本号原来散在 9 个文件 16 个串里，只能靠人记。
 * 0.6.4 栽过一次 —— main.rs 的 `const VERSION` 还停在上一版，装好的包顶栏显示旧号，
 * 而 `--version` 与文件属性都是新的，光看那两处永远发现不了。一次代码评估
 * （`桌面\净书阁-代码评估-20261210\`）也点了这个：`check_tools` 的用例名叫「十处一致」，
 * 实际只比对 8 处，`index.html` 另 3 处与原型服务的 VERSION 根本不在覆盖里。
 *
 * 现在的分工：
 *   · **真值一份**：`源码/version.json`
 *   · **派生的**（代码里不再出现字面量，因此也不会漏改）：
 *       tools/build.mjs、tools/cli.mjs ×2、原型服务/server.js → `import { VERSION } from './ver.mjs'`
 *       src-tauri/src/main.rs ×3 → `env!("CARGO_PKG_VERSION")`（跟 Cargo.toml 走，编译期定值）
 *   · **只能是字面量的**（静态 HTML / 构建元数据 / 命令转换工具，都得逐个写）：
 *       package.json 1、index.html 4、Cargo.toml 1、Cargo.lock 1、tauri.conf.json 2、
 *       根 version.json 2（更新源清单的 version 与 releases/tag/vX.Y.Z）
 *   字面量 + 派生版本引用，全部由本文件核对。
 *
 * 根 `version.json` 以前不在表里：1.1.1 是手工改的，下次 `--set` 照样会漏，
 * 旧客户端看到的更新地址就停在上一版。现在它和别的字面量一起改、一起核对
 * （`notes` / `date` 是人写的发行说明，`--set` 不动，命令行会提醒）。
 * ========================================================================== */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..');          // 项目根（含 源码\ 与 原型服务\）

/** 只能是字面量的 12 处。re 的三个捕获组 = 前缀 / 版本 / 后缀，替换时只动中间那段。 */
export const LITERAL = [
  ['源码/package.json', 'package.json · version',
    /("version"\s*:\s*")([\d.]+)(")/],
  ['源码/src/index.html', 'index.html · 顶栏 #ver（启动后被 env_info 覆盖，仍是首屏兜底）',
    /(<span class="ver" id="ver">v)([\d.]+)(<\/span>)/],
  ['源码/src/index.html', 'index.html · 关于页副标题',
    /(<p class="sub">净书阁 v)([\d.]+)(<\/p>)/],
  ['源码/src/index.html', 'index.html · 关于页「版本：」',
    /(<span>版本：<b>)([\d.]+)(<\/b><\/span>)/],
  ['源码/src/index.html', 'index.html · 设置抽屉底 setVer（打开设置时从 #ver 抄）',
    /(<b id="setVer">v)([\d.]+)(<\/b>)/],
  ['源码/src-tauri/Cargo.toml', 'Cargo.toml · 包版本（main.rs 的 env! 跟这里走）',
    /^(version\s*=\s*")([\d.]+)(")/m],
  ['源码/src-tauri/Cargo.lock', 'Cargo.lock · jingshuge 包条目',
    /(name = "jingshuge"\nversion = ")([\d.]+)(")/],
  ['源码/src-tauri/tauri.conf.json', 'tauri.conf.json · version',
    /("version"\s*:\s*")([\d.]+)(")/],
  ['源码/src-tauri/tauri.conf.json', 'tauri.conf.json · 窗口标题',
    /("title"\s*:\s*"净书阁 v)([\d.]+)(")/],
  // 仓库根的更新源清单：老客户端读它决定「有没有新版、下载地址是哪个」
  ['version.json', '根 version.json · 更新源清单 version',
    /("version"\s*:\s*")([\d.]+)(")/],
  ['version.json', '根 version.json · 更新源清单 url（releases/tag/vX.Y.Z）',
    /("url"\s*:\s*"[^"]*\/releases\/tag\/v)([\d.]+)(")/],
  ['README.md', 'README · 版本徽章',
    /(shields\.io\/badge\/version-)([\d.]+)(-6b7a58\.svg)/],
];

/** 派生的 7 处：这里**不该**再有字面量；出现了就是漏改，直接红。 */
export const DERIVED = [
  ['源码/src-tauri/src/main.rs', 'main.rs ×3 → env!("CARGO_PKG_VERSION")',
    [/const VERSION: &str = "[\d.]+"/, /净书阁\s+\d+\.\d+\.\d+/]],
  ['源码/tools/build.mjs', "build.mjs → import { VERSION } from './ver.mjs'",
    [/const VERSION = '[\d.]+'/]],
  ['源码/tools/cli.mjs', 'cli.mjs ×2 → import { VERSION }',
    [/命令行版\s*\d+\.\d+\.\d+/]],
  ['原型服务/server.js', 'server.js → require 源码/version.json',
    [/const VERSION = '[\d.]+'/]],
];

const VER_JSON = path.join(ROOT, '源码', 'version.json');

function readText(rel) {
  try { return fs.readFileSync(path.join(ROOT, rel), 'utf8'); } catch (e) { return null; }
}

function lineOf(text, index) {
  let n = 1;
  for (let i = 0; i < index && i < text.length; i++) if (text.charCodeAt(i) === 10) n++;
  return n;
}

/** 读 version.json；不合法（缺字段 / 不是 x.y.z）返回 null */
export function sourceVersion() {
  try {
    const v = JSON.parse(fs.readFileSync(VER_JSON, 'utf8')).version;
    return /^\d+\.\d+\.\d+$/.test(v) ? v : null;
  } catch (e) { return null; }
}

/**
 * 核对全部版本引用。
 * @returns {{version: string|null, spots: Array, derived: Array, ok: boolean}}
 */
export function checkAll() {
  const version = sourceVersion();
  const spots = LITERAL.map(([rel, label, re]) => {
    const text = readText(rel);
    if (text === null) return { rel, label, value: null, line: 0, ok: false, why: '文件不存在' };
    const m = text.match(re);
    if (!m) return { rel, label, value: null, line: 0, ok: false, why: '找不到那个位置' };
    const ok = m[2] === version;
    return { rel, label, value: m[2], line: lineOf(text, m.index), ok, why: ok ? '' : '与 version.json 不一致' };
  });

  const derived = DERIVED.map(([rel, label, res]) => {
    const text = readText(rel);
    if (text === null) return { rel, label, ok: false, why: '文件不存在' };
    const hit = res.map((re) => text.match(re)).find(Boolean);
    return { rel, label, ok: !hit, why: hit ? '还留着字面量：' + hit[0] : '' };
  });

  return {
    version,
    spots,
    derived,
    ok: !!version && spots.every((s) => s.ok) && derived.every((d) => d.ok),
  };
}

/** 以 version.json 为准，把全部字面量一次改完。返回每个文件的改动条数与新版本。 */
export function writeAll(next) {
  if (!/^\d+\.\d+\.\d+$/.test(next || '')) {
    throw new Error(`版本号要写成 x.y.z（收到「${next || ''}」）`);
  }
  // 按文件归组：index.html 有 4 处、tauri.conf.json 有 2 处，同一个文件里按顺序替换
  const groups = new Map();
  for (const [rel, , re] of LITERAL) groups.set(rel, [...(groups.get(rel) || []), re]);

  const files = [];
  for (const [rel, res] of groups) {
    let text = readText(rel);
    if (text === null) throw new Error(`缺文件：${rel}`);
    const from = [];
    for (const re of res) {
      if (!re.test(text)) throw new Error(`在 ${rel} 里眼看着要改第 ${from.length + 1} 处却找不到，先人工看一眼`);
      from.push(text.match(re)[2]);
      text = text.replace(re, (m, a, b, c) => a + next + c);
    }
    fs.writeFileSync(path.join(ROOT, rel), text, 'utf8');
    files.push({ rel, count: res.length, from });
  }
  fs.writeFileSync(VER_JSON, JSON.stringify({ version: next }, null, 2) + '\n', 'utf8');
  return { version: next, files };
}

// ---------------------------------------------------------------- 命令行
function isMain() {
  const self = process.argv[1] ? path.resolve(process.argv[1]) : '';
  return self === fileURLToPath(import.meta.url);
}

if (isMain()) {
  const argv = process.argv.slice(2);
  const setIdx = argv.findIndex((a) => a === '--set' || a === '--write');
  const wantJson = argv.includes('--json');

  if (setIdx >= 0) {
    const next = (argv[setIdx + 1] || '').trim();
    try {
      const r = writeAll(next);
      console.log(`版本号 → ${r.version}（以 源码/version.json 为准）`);
      for (const f of r.files) {
        console.log(`  ${f.rel}　${f.count} 处：${[...new Set(f.from)].join(' / ')} → ${r.version}`);
      }
      console.log('');
      console.log('别忘了：根 version.json 的 notes / date 是发行说明，脚本不改，得自己写。');
      console.log('');
      console.log('接着要做（顺序别反）：');
      console.log('  1) node 验收脚本/version_test.mjs          核对全部版本引用');
      console.log('  2) node 源码/tools/build.mjs               重打命令行 exe（版本号会带进去）');
      console.log('  3) CARGO_BUILD_JOBS=6 cargo tauri build --bundles nsis   （在 源码/ 下）');
      console.log('  4) node 验收脚本/check_tools.mjs           装机前最后一遍');
      process.exit(0);
    } catch (e) {
      console.error('改不动：' + e.message);
      process.exit(1);
    }
  }

  const r = checkAll();
  if (wantJson) { console.log(JSON.stringify(r, null, 2)); process.exit(r.ok ? 0 : 1); }
  if (!r.version) {
    console.error('✗ 源码/version.json 读不出来，或者 version 不是 x.y.z');
    process.exit(1);
  }
  console.log(`源码/version.json 是 ${r.version}`);
  console.log('');
  for (const s of r.spots) {
    const at = s.line ? `${s.rel}:${s.line}` : s.rel;
    console.log(`${s.ok ? '✓' : '✗'} ${at.padEnd(38)} ${s.value || '—'}${s.ok ? '' : '　' + s.why}`);
  }
  for (const d of r.derived) {
    console.log(`${d.ok ? '✓' : '✗'} ${d.rel.padEnd(38)} ${d.ok ? '派生，无字面量' : d.why}`);
  }
  const bad = r.spots.filter((s) => !s.ok).length + r.derived.filter((d) => !d.ok).length;
  console.log('');
  console.log(bad ? `${bad} 处不对，先改完再打包。` : `${r.spots.length + 7} 处一致（${r.spots.length} 处字面量 + 7 处派生）。`);
  process.exit(r.ok ? 0 : 1);
}
