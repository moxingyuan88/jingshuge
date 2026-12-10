/* ============================================================================
 * ver.mjs —— 版本号在 Node 侧的唯一出口（T13 · 第四十八棒）
 *
 *   import { VERSION } from './ver.mjs';
 *
 * 真值只在 `源码/version.json` 一个文件里。**别再写 `'0.9.4'` 这样的字面量** ——
 * 改版本请跑 `node 源码/tools/version.mjs --set 1.0.0`，它会一次改完所有该改的地方。
 *
 * 为什么用 `with { type: 'json' }` 而不是 fs.readFileSync：
 *   命令行版要经 esbuild 打成 CJS 再塞进 SEA —— esbuild 会把 JSON 直接内联进包，
 *   而 `import.meta.url` 在 CJS 输出里是空的，用 createRequire 那套会在打包版里炸。
 *   这个写法直跑（node tools/cli.mjs）和打包版都验过。
 * ========================================================================== */
import pkg from '../version.json' with { type: 'json' };

export const VERSION = pkg.version;
export default VERSION;
