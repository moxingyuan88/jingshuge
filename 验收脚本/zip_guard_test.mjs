/* ============================================================================
 * zip_guard_test.mjs —— 手写 ZIP 的容量上限（审计 L7）
 *
 *   node 验收脚本/zip_guard_test.mjs
 *
 * 手写 ZIP 没有 ZIP64：EOCD 条目数是 16 位、大小/偏移是 32 位。
 * 超限时必须给明确的中文错误，而不是生成一个「能写出、打不开」的坏 EPUB。
 * ========================================================================== */
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const B = require('../源码/src/epub.js');

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};

const U8 = (s) => new TextEncoder().encode(s);

console.log('\n【1】65,535 条目是上限：刚好可以，再多明确报错');
{
  const many = [];
  for (let i = 0; i < 0xffff; i++) {
    many.push({ name: 'f' + i, data: new Uint8Array([i & 0xff]), store: true });
  }
  let z = null, err = null;
  try { z = await B.makeZip(many); } catch (e) { err = e; }
  ok(!err && z && z.length > 1000, '65,535 个条目可以写出', err && err.message);

  many.push({ name: 'overflow', data: new Uint8Array([1]), store: true });
  let err2 = null;
  try { await B.makeZip(many); } catch (e) { err2 = e; }
  ok(err2 && /65,535/.test(err2.message) && /条目/.test(err2.message),
    '65,536 个条目给中文报错（不生成坏包）', err2 && err2.message);
}

console.log('\n【2】正常小包结构不变');
{
  const z = await B.makeZip([{ name: 'mimetype', data: U8('application/epub+zip'), store: true }]);
  const dv = new DataView(z.buffer, z.byteOffset, z.byteLength);
  ok(dv.getUint32(0, true) === 0x04034b50, '第一条是本地文件头');
  ok(dv.getUint32(z.length - 22, true) === 0x06054b50 && dv.getUint16(z.length - 22 + 8, true) === 1,
    'EOCD 在结尾且条目数 = 1');
}

console.log('\n' + '='.repeat(60));
console.log(`ZIP 上限验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
