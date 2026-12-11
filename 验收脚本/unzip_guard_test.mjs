/* ============================================================================
 * unzip_guard_test.mjs —— 解包上限
 *
 *   node 验收脚本/unzip_guard_test.mjs
 *
 * 来源不明的 EPUB / DOCX 可以是构造出来的压缩炸弹：几百 KB 解出几 GB，把 WebView 撑爆。
 * 这里用**手工拼出来的 ZIP** 验九件事：
 *   ① 正常包照常读
 *   ② 单条声明解压后 > 64 MB → 跳过（不是崩）
 *   ③ 压缩比 > 1000:1 → 跳过
 *   ④ 解压总量 > 256 MB → 后面的不再解
 *   ⑤ 条目数超过 LIMIT.count → 明确报错（中文，不是 OOM）
 *   ⑥ 7000+ 条目的合法长篇（一章一个 xhtml）照常读，不许误伤
 *   ⑦ 伪造 `usize`（声明 100、实际 20 MB）→ 按实际字节拦下
 *   ⑧ stored 条目按实际长度计总量
 *   ⑨ 单条数据损坏 → 只跳过这一条，其余条目照样能读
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

console.log('\n【4】总量超上限 → 后面的不再解');
{
  const warns = [];
  // 临时把总量闸调小，用真实字节数验证「按实际输出累计」：30 字节 × 3 = 90 ≤ 100，
  // 第 4 条会到 120 > 100 → 从第 4 条起不再解。旧实现看声明值，这条断言测不出来。
  const saved = E.LIMIT.total;
  E.LIMIT.total = 100;
  let files;
  try {
    const mk = (n) => ({ name: `OEBPS/p${n}.bin`, data: 'y'.repeat(30) });
    files = await E.unzip(zip([mk(1), mk(2), mk(3), mk(4), mk(5)]), (m) => warns.push(m));
  } finally { E.LIMIT.total = saved; }
  ok(files.size === 3, '前三条放行，第四条起不再解', `${files.size} 条`);
  ok(warns.some((m) => m.includes('解压总量超过')), '告警说清是总量超限', warns.join(' | '));
}

console.log('\n【5】条目数上限（按 LIMIT.count 动态取，不再写死 4000）');
{
  const many = [];
  const N = E.LIMIT.count + 1;          // 22 万个条目连 ZIP 都编不出来，这里只多一条
  for (let i = 0; i < N; i++) many.push({ name: `f${i}`, data: '' });
  let msg = '';
  let threw = false;
  try { await E.unzip(zip(many)); } catch (e) { threw = true; msg = e.message; }
  ok(threw, '条目数超限要抛错，不是硬扛');
  ok(msg.includes('超过上限'), '错误是中文且说清上限', msg.slice(0, 60));
}

console.log('\n【6】7000+ 条目的合法书不能被误伤（一章一个 xhtml 的长篇）');
{
  // 真实反馈：7135 个条目的 EPUB 被 4000 上限挡掉。分章文件多不是炸弹特征，
  // 真正的闸是解压后的字节数 —— 这里每章 1 KB 左右，应当照常读出。
  const many = [];
  for (let i = 0; i < 7135; i++) {
    many.push({ name: `OEBPS/text/c${i}.xhtml`, data: `<html><body><p>第${i}章 正文</p></body></html>` });
  }
  const warns = [];
  const files = await E.unzip(zip(many), (m) => warns.push(m));
  ok(files.size === 7135, '7135 个条目全部读出', `${files.size} 条`);
  ok(warns.length === 0, '没有超限告警', warns.slice(0, 2).join(' | '));
}

console.log('\n【7】伪造 usize：声明 100 字节、实际解出 70 MB → 按实际字节拦下');
{
  // 旧实现只比中央目录的声明值：声明 100 就能把 70 MB 放进内存，几百条叠加即 OOM。
  const zlib = await import('node:zlib');
  const big = Buffer.alloc(70 * 1024 * 1024, 0x7a);        // 70 MB 原文（超过单条 64 MB 闸）
  const deflated = zlib.deflateRawSync(big, { level: 9 });
  const warns = [];
  const bytes = zip([
    { name: 'mimetype', data: 'application/epub+zip' },
    { name: 'OEBPS/liar.bin', data: deflated, method: 8, csize: deflated.length, usize: 100 },
  ]);
  const files = await E.unzip(bytes, (m) => warns.push(m));
  ok(!files.has('OEBPS/liar.bin'), '谎报尺寸的条目被拒，没进结果');
  ok(warns.some((m) => m.includes('实际解压超过')), '告警说清是实际字节超限', warns.join(' | ').slice(0, 80));
}

console.log('\n【8】stored 条目同样按实际长度算总量');
{
  // method=0 时 raw.length 就是真实长度，声明 usize 写小也没用
  const warns = [];
  const files = await E.unzip(zip([
    { name: 'mimetype', data: 'application/epub+zip' },
    { name: 'OEBPS/s.bin', data: 'q'.repeat(1024), usize: 10 },
  ]), (m) => warns.push(m));
  ok(files.get('OEBPS/s.bin').length === 1024, '按真实长度读入（1024 字节）');
  ok(warns.length === 0, '正常小文件不告警');
}

console.log('\n【9】单条数据损坏 → 只跳过这一条');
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
