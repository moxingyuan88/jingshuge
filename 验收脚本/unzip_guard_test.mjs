/* ============================================================================
 * unzip_guard_test.mjs —— 解包上限（审计 M3）
 *
 *   node 验收脚本/unzip_guard_test.mjs
 *
 * 来源不明的 EPUB / DOCX 可以是构造出来的压缩炸弹：几百 KB 解出几 GB，把 WebView 撑爆。
 * 这里用**手工拼出来的 ZIP** 验六件事：
 *   ① 正常包照常读
 *   ② 单条声明解压后 > 64 MB → 跳过（不是崩）
 *   ③ 压缩比 > 1000:1 → 跳过
 *   ④ 解压总量 > 256 MB → 后面的不再解
 *   ⑤ 条目数 > 4000 → 明确报错（中文，不是 OOM）
 *   ⑥ 单条数据损坏 → 只跳过这一条，其余条目照样能读
 *
 * 不依赖任何真书，纯内存构造。
 * ========================================================================== */
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const HERE = path.dirname(fileURLToPath(import.meta.url));
const E = require(path.join(HERE, '..', '源码', 'src', 'epub-in.js'));

let pass = 0, fail = 0;
function ok(cond, name, extra) {
  if (cond) { pass++; console.log('  ✓ ' + name + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + name + (extra ? '　' + extra : '')); }
}

// ---------------------------------------------------------------- 手工 ZIP
// 只拼「存储(0)」和「deflate(8)」两种；csize/usize 可以故意谎报，用来模拟炸弹。
function zip(entries) {
  const parts = [];
  const central = [];
  let offset = 0;
  for (const e of entries) {
    const name = Buffer.from(e.name, 'utf8');
    const data = Buffer.isBuffer(e.data) ? e.data : Buffer.from(e.data || '');
    const csize = e.csize != null ? e.csize : data.length;
    const usize = e.usize != null ? e.usize : data.length;
    const method = e.method != null ? e.method : 0;

    const lh = Buffer.alloc(30);
    lh.writeUInt32LE(0x04034b50, 0);
    lh.writeUInt16LE(20, 4);
    lh.writeUInt16LE(0x0800, 6);          // UTF-8 名字
    lh.writeUInt16LE(method, 8);
    lh.writeUInt32LE(0, 14);              // crc（读的时候不校验）
    lh.writeUInt32LE(csize, 18);
    lh.writeUInt32LE(usize, 22);
    lh.writeUInt16LE(name.length, 26);
    lh.writeUInt16LE(0, 28);
    parts.push(lh, name, data);

    const cd = Buffer.alloc(46);
    cd.writeUInt32LE(0x02014b50, 0);
    cd.writeUInt16LE(20, 4);
    cd.writeUInt16LE(20, 6);
    cd.writeUInt16LE(0x0800, 8);
    cd.writeUInt16LE(method, 10);
    cd.writeUInt32LE(0, 16);
    cd.writeUInt32LE(csize, 20);
    cd.writeUInt32LE(usize, 24);
    cd.writeUInt16LE(name.length, 28);
    cd.writeUInt32LE(offset, 42);
    central.push(cd, name);

    offset += 30 + name.length + data.length;
  }
  const cdBuf = Buffer.concat(central);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(entries.length, 8);
  eocd.writeUInt16LE(entries.length, 10);
  eocd.writeUInt32LE(cdBuf.length, 12);
  eocd.writeUInt32LE(offset, 16);
  return new Uint8Array(Buffer.concat([...parts, cdBuf, eocd]));
}

console.log('\n【1】正常包：两条都能读');
{
  const warns = [];
  const files = await E.unzip(zip([
    { name: 'mimetype', data: 'application/epub+zip' },
    { name: 'OEBPS/a.xhtml', data: '<html>x</html>' },
  ]), (m) => warns.push(m));
  ok(files.size === 2, '两个条目都读出来了', `${files.size} 条`);
  ok(warns.length === 0, '没有多余告警');
}

console.log('\n【2】单条声明解压后 100 MB → 跳过，不崩');
{
  const warns = [];
  const files = await E.unzip(zip([
    { name: 'mimetype', data: 'application/epub+zip' },
    { name: 'OEBPS/big.bin', data: 'x'.repeat(10), usize: 100 * 1024 * 1024 },
  ]), (m) => warns.push(m));
  ok(files.size === 1 && !files.has('OEBPS/big.bin'), '超大条目被跳过，其它条目照常');
  ok(warns.some((m) => m.includes('超过单条上限')), '告警说清是单条超限', warns.join(' | '));
}

console.log('\n【3】压缩比 100000:1 → 跳过');
{
  const warns = [];
  const files = await E.unzip(zip([
    { name: 'OEBPS/bomb.bin', data: Buffer.alloc(200), method: 8, csize: 100, usize: 10 * 1024 * 1024 },
  ]), (m) => warns.push(m));
  ok(files.size === 0, '压缩比异常的条目被跳过');
  ok(warns.some((m) => m.includes('压缩比')), '告警说清是压缩比', warns.join(' | '));
}

console.log('\n【4】总量超 256 MB → 后面的不再解');
{
  const warns = [];
  // 每条 60 MB（不撞单条 64 MB 上限），第 5 条会让总量超过 256 MB
  // csize 一起写成 60 MB：否则会先被「压缩比」那条规则拦下，测不到总量闸
  const SIXTY = 60 * 1024 * 1024;
  const mk = (n) => ({ name: `OEBPS/p${n}.bin`, data: 'y'.repeat(8), csize: SIXTY, usize: SIXTY });
  const files = await E.unzip(zip([mk(1), mk(2), mk(3), mk(4), mk(5)]), (m) => warns.push(m));
  ok(files.size === 4, '前四条放行，第五条起不再解', `${files.size} 条`);
  ok(warns.some((m) => m.includes('解压总量超过')), '告警说清是总量超限', warns.join(' | '));
}

console.log('\n【5】条目数 4001 → 明确报错');
{
  const many = [];
  for (let i = 0; i < 4001; i++) many.push({ name: `f${i}`, data: '' });
  let msg = '';
  let threw = false;
  try { await E.unzip(zip(many)); } catch (e) { threw = true; msg = e.message; }
  ok(threw, '条目数超限要抛错，不是硬扛');
  ok(msg.includes('超过上限'), '错误是中文且说清上限', msg.slice(0, 60));
}

console.log('\n【6】单条数据损坏 → 只跳过这一条');
{
  const warns = [];
  const files = await E.unzip(zip([
    { name: 'mimetype', data: 'application/epub+zip' },
    // method=8 但内容是垃圾：inflate 会失败
    { name: 'OEBPS/broken.xhtml', data: Buffer.from([9, 9, 9, 9, 9]), method: 8, csize: 5, usize: 100 },
    { name: 'OEBPS/ok.xhtml', data: '<html>ok</html>' },
  ]), (m) => warns.push(m));
  ok(!files.has('OEBPS/broken.xhtml'), '坏条目没进结果');
  ok(files.has('OEBPS/ok.xhtml') && files.has('mimetype'), '好条目照常可用');
  ok(warns.some((m) => m.includes('解压失败')), '告警说清哪一条坏了', warns.join(' | '));
}

console.log('\n' + '='.repeat(60));
console.log(`解包上限验收　通过 ${pass} / 失败 ${fail}`);
console.log('='.repeat(60));
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
