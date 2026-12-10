/* ============================================================================
 * build.mjs —— 打包成不依赖 Node 的独立 exe
 *
 *   node build.mjs            在 ../../命令行 下产出交付目录
 *
 * 三步：
 *   1. esbuild 把 cli.mjs + engine.js + epub.js 打成一份 CJS
 *   2. node --experimental-sea-config 生成 SEA blob
 *   3. 复制 node.exe → 注入 blob（postject）→ 得到 jingshuge-CLI.exe
 * 再顺手把 Rust 的 jingshuge-convert.exe 一起拷过去。
 *
 * 产出的 jingshuge-CLI.exe 有两个去处：
 *   - 命令行\  ：给用户 / AI 直接跑命令行（MCP 服务已移除，目录名沿用旧名）
 *   - src-tauri\binaries\ ：作为 sidecar 打进安装包，跟界面程序并排
 * 用 ASCII 文件名是故意的：个别客户端 / 脚本解析中文路径会出错。
 * ========================================================================== */
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { VERSION } from './ver.mjs';   // 版本号唯一来源：源码/version.json（T13 · 第四十八棒）

const here = path.dirname(fileURLToPath(import.meta.url));
const OUT_DIR = path.resolve(here, '..', '..', '命令行');
const TMP = path.join(here, '.build');
const SIDECAR_DIR = path.resolve(here, '..', 'src-tauri', 'binaries');
const EXE_NAME = 'jingshuge-CLI';

/// externalBin 要求文件名带 target triple，比如 xxx-x86_64-pc-windows-msvc.exe
function hostTriple() {
  const cargoBin = path.join(process.env.USERPROFILE || '', '.cargo', 'bin');
  const cands = [process.env.RUSTC || 'rustc', path.join(cargoBin, 'rustc.exe')];
  for (const c of cands) {
    try {
      const r = spawnSync(c, ['--print', 'host-tuple'], { encoding: 'utf8' });
      const t = (r.stdout || '').trim();
      if (r.status === 0 && t) return t;
    } catch {}
  }
  return 'x86_64-pc-windows-msvc';
}
const TRIPLE = hostTriple();

function run(cmd, args, opt = {}) {
  const r = spawnSync(cmd, args, { stdio: 'inherit', ...opt });
  if (r.status !== 0) {
    throw new Error(`${cmd} ${args.join(' ')} 失败（退出码 ${r.status}）`);
  }
}

fs.rmSync(TMP, { recursive: true, force: true });
fs.mkdirSync(TMP, { recursive: true });
fs.mkdirSync(OUT_DIR, { recursive: true });

// 1) 打成一个 CJS
console.log('[1/5] 打包 JS');
const { build } = await import('esbuild');
await build({
  entryPoints: [path.join(here, 'cli.mjs')],
  bundle: true,
  platform: 'node',
  format: 'cjs',
  target: 'node22',
  outfile: path.join(TMP, 'bundle.cjs'),
  logLevel: 'warning',
});

// 2) SEA blob
console.log('[2/5] 生成 SEA blob');
const cfg = path.join(TMP, 'sea-config.json');
fs.writeFileSync(cfg, JSON.stringify({
  main: path.join(TMP, 'bundle.cjs'),
  output: path.join(TMP, 'sea.blob'),
  disableExperimentalSEAWarning: true,
  useSnapshot: false,
  useCodeCache: false,
}, null, 2));
run(process.execPath, ['--experimental-sea-config', cfg]);

// 3) 注入
console.log('[3/5] 生成 ' + EXE_NAME + '.exe');
const exe = path.join(OUT_DIR, EXE_NAME + '.exe');
fs.copyFileSync(process.execPath, exe);          // 用当前运行的 node.exe 当宿主
const postjectCli = path.join(here, 'node_modules', 'postject', 'dist', 'cli.js');
run(process.execPath, [
  postjectCli, exe, 'NODE_SEA_BLOB', path.join(TMP, 'sea.blob'),
  '--sentinel-fuse', 'NODE_SEA_FUSE_fce680ab2cc467b6e072b8b5df1996b2',
]);

// 4) 格式转换小工具 + 内置字体 + 说明
console.log('[4/5] 拷贝格式转换工具');
const conv = path.join(here, 'convert-rs', 'target', 'release', 'jingshuge-convert.exe');
if (!fs.existsSync(conv)) {
  throw new Error('缺少 jingshuge-convert.exe，先跑：cd convert-rs && cargo build --release');
}
fs.copyFileSync(conv, path.join(OUT_DIR, 'jingshuge-convert.exe'));

// 5) 内置字体（T8）：命令行版与界面版共用 源码/fonts 这一份。
//    - 命令行\fonts\ ：给直接跑命令行 / 测试用
//    - src-tauri\fonts\   ：作为安装包 resources 装到 <安装目录>\fonts
console.log('[5/5] 拷贝内置字体');
const FONT_SRC = path.resolve(here, '..', 'fonts');
const FONT_CLI = path.join(OUT_DIR, 'fonts');
const FONT_TAURI = path.resolve(here, '..', 'src-tauri', 'fonts');
for (const d of [FONT_CLI, FONT_TAURI]) {
  fs.rmSync(d, { recursive: true, force: true });
  fs.mkdirSync(d, { recursive: true });
  for (const name of fs.readdirSync(FONT_SRC)) {
    fs.copyFileSync(path.join(FONT_SRC, name), path.join(d, name));
  }
}

fs.writeFileSync(path.join(OUT_DIR, '版本.txt'), `净书阁 命令行版 ${VERSION}\n打包时间 ${new Date().toLocaleString('zh-CN')}\n`);

// 同步给安装包：这两份作为 sidecar 一起装进安装目录，界面程序旁边就有。
// jingshuge-convert.exe 必须一起去 —— AI 那边转 AZW3/KFX 靠它，缺了就只剩 EPUB。
fs.mkdirSync(SIDECAR_DIR, { recursive: true });
const sidecar = path.join(SIDECAR_DIR, `${EXE_NAME}-${TRIPLE}.exe`);
fs.copyFileSync(exe, sidecar);
const sidecarConv = path.join(SIDECAR_DIR, `jingshuge-convert-${TRIPLE}.exe`);
fs.copyFileSync(path.join(OUT_DIR, 'jingshuge-convert.exe'), sidecarConv);

const mb = (p) => (fs.statSync(p).size / 1048576).toFixed(1) + ' MB';
console.log('');
console.log('打包完成 →', OUT_DIR);
console.log('  ' + EXE_NAME + '.exe', mb(exe));
console.log('  jingshuge-convert.exe', mb(path.join(OUT_DIR, 'jingshuge-convert.exe')));
console.log('  sidecar         ', mb(sidecar), '→', sidecar);
console.log('  sidecar(转换)   ', mb(sidecarConv));
console.log('');
console.log('自检：');
run(exe, ['--version']);
