/* ============================================================================
 * docx_test.mjs —— DOCX 输入专项验收（新增）
 *
 *   node 验收脚本/docx_test.mjs
 *
 * 这条防的是「读进来就完事」式的假成功：
 *   A 识别   —— DOCX / .doc / PDF 的文件头判据不能互相认错（.doc 不能被当 TXT 读成乱码）
 *   B 读取   —— 段落数、硬换行、表格文字、实体、文本框 Fallback 去重、元数据
 *   C 切章   —— Word 标题样式（hints）生效；**同一个文件不传 hints 时行为与旧版一致**
 *   D 端到端 —— 命令行转 EPUB：源类型、书名作者、章数、成品结构、正文不丢字
 *   E 反例   —— .doc / .pdf / 损坏包都给中文提示，不许静默当 TXT
 *
 * 固定素材：`验收脚本/fixtures/测试书.docx`（由 make_docx 脚本生成，2.3 KB）
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const DocIn = require('../源码/src/docin.js');
const R = require('../源码/src/epub-in.js');
const E = require('../源码/src/engine.js');
const B = require('../源码/src/epub.js');

const FIX = path.join(HERE, 'fixtures', '测试书.docx');
const CLI = path.join(ROOT, '源码', 'tools', 'cli.mjs');
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh-docx-'));
const ENV = Object.assign({}, process.env, { JINGSHUGE_HOME: path.join(TMP, 'home') });

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const group = (t) => console.log('\n' + t);
const U8 = (s) => new TextEncoder().encode(s);
const cnt = (r) => r.vols.reduce((a, v) => a + v.chapters.length, 0);

(async () => {
  group('A. 文件头判据：三种格式不许互相认错');
  const docxU8 = new Uint8Array(fs.readFileSync(FIX));
  ok(DocIn.looksDocx(docxU8), '正式 docx 认出来了');
  const PK = [0x50, 0x4b, 0x03, 0x04];
  ok(!DocIn.looksDocx(U8('第一章 测试\n正文')), '纯文本不会被当成 docx');
  ok(!DocIn.looksDocx(Uint8Array.from([...PK, ...U8(' 但没有 document.xml')])),
    '只有 PK 头、没有 document.xml 的不算 docx');
  const ole = Uint8Array.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1, 0, 1, 2, 3]);
  ok(DocIn.looksLegacyDoc(ole) && !DocIn.looksDocx(ole), '.doc（OLE）判成旧版 Word，不会误判 docx');
  ok(DocIn.looksPdf(U8('%PDF-1.7 ...')), 'PDF 文件头认得');

  group('B. 读取：段落 / 硬换行 / 表格 / 实体 / 文本框');
  const book = await DocIn.readDocx(docxU8, R.unzip);
  ok(book.kind === 'txt' && book.srcType === 'docx', '返回 TXT 模型，srcType=docx');
  ok(book.lines.length === 15, `段落行数 15（实际 ${book.lines.length}）`);
  ok(book.hints.size === 3 && [...book.hints].join(',') === '0,5,13', '三个 Word 标题样式被标成 hints');
  ok(book.title === '测试书·DOCX' && book.author === '测试作者', 'docProps/core.xml 的书名/作者读出来了');
  ok(book.lines[7] === '断行在这里' && book.lines[8] === '后面是同一段的第二行。', '段内硬换行拆成两行');
  ok(book.lines.includes('表格左格') && book.lines.includes('表格右格'), '表格单元格的文字没丢');
  ok(book.lines.filter((l) => l === '文本框里的字').length === 1, '文本框内容只出现一次（Fallback 已去掉）');
  ok(book.lines.some((l) => l.includes('&') && l.includes('“引号”')), '实体（&amp; / 引号）正确解码');
  ok(book.lines[3] === '', '空段落保留成空行');
  const w = book.warnings.join(' / ');
  ok(/表格/.test(w) && /图片/.test(w) && /脚注/.test(w), '表格 / 图片 / 脚注三条告警都在');
  ok(book.stats.paras === 14 && book.stats.headings === 3 && book.stats.tables === 1 &&
     book.stats.images === 1 && book.stats.notes === 1, '统计数字对得上（14 段 / 3 标题 / 1 表 / 1 图 / 1 注）',
  JSON.stringify(book.stats));

  group('C. 切章：hints 生效，但不传 hints 时与旧版一致');
  const noHint = E.parse(book.lines, [{ line: 0, name: '' }], null, {});
  const withHint = E.parse(book.lines, [{ line: 0, name: '' }], null, { hints: book.hints });
  ok(cnt(noHint) === 0, '不传 hints：一个章都认不出（说明这些标题不带「第X章」）');
  ok(cnt(withHint) === 3, `传 hints：切出 3 章（实际 ${cnt(withHint)}）`);
  const titles = withHint.vols.flatMap((v) => v.chapters.map((c) => c.text));
  ok(titles.join('|') === '起点|转折|归途', '三个章名就是三个 Word 标题', titles.join(' / '));
  ok(!withHint.vols[0].chapters[0].paras.includes('起点'), '标题行没有再当正文重复一遍');
  ok(withHint.stats.bodyChars === 86, `正文字数 86（实际 ${withHint.stats.bodyChars}）`);
  const emptyHints = E.parse(book.lines, [{ line: 0, name: '' }], null, { hints: new Set() });
  ok(cnt(emptyHints) === cnt(noHint), '空 hints 与不传完全等价（零回退）');

  group('D. 端到端：命令行转 EPUB');
  const out = path.join(TMP, 'out');
  const r1 = spawnSync(process.execPath,
    [CLI, FIX, '--fmt', 'epub', '--out', out, '--json', '--quiet', '--no-history'],
    { env: ENV, encoding: 'utf8', maxBuffer: 64 << 20 });
  let j = null;
  try { j = JSON.parse((r1.stdout || '').trim()); } catch (e) { /* 下面报 */ }
  ok(r1.status === 0 && j && j.ok, '转换成功（退出码 0）', (r1.stdout || '').slice(0, 80));
  ok(j && j['源类型'] === 'docx', 'JSON 里源类型是 docx');
  ok(j && j['书名'] === '测试书·DOCX' && j['作者'] === '测试作者', '书名 / 作者取文档属性');
  ok(j && j['章数'] === 3, `报告章数 3（实际 ${j && j['章数']}）`);
  ok(j && j['验收'] && j['验收']['通过'] === true, '成品结构验收通过');
  ok(j && (j['告警'] || []).some((x) => /表格/.test(x)), '告警进 JSON（表格已并入）');
  const ef = fs.existsSync(out) ? fs.readdirSync(out).find((n) => n.endsWith('.epub')) : null;
  ok(!!ef, '成品 epub 落盘');
  const e2 = ef ? await R.readEpub(new Uint8Array(fs.readFileSync(path.join(out, ef)))) : { vols: [] };
  ok(e2.vols.flatMap((v) => v.chapters.map((c) => c.text)).join('|') === '起点|转折|归途',
    '成品目录三章齐全', e2.vols.flatMap((v) => v.chapters.length).join(','));
  const all = e2.vols.flatMap((v) => v.chapters.map((c) => c.paras.join('\n'))).join('\n');
  ok(all.includes('表格左格') && all.includes('后面是同一段的第二行。'), '正文没丢字（表格、硬换行都在）');

  group('E. 反例：旧 .doc / PDF / 损坏包都给中文提示');
  const docPath = path.join(TMP, 'old.doc');
  fs.writeFileSync(docPath, Buffer.from(ole));
  const r2 = spawnSync(process.execPath, [CLI, docPath, '--inspect', '--json', '--quiet'],
    { env: ENV, encoding: 'utf8' });
  ok(r2.status !== 0 && /另存为\s*\.docx/.test(r2.stdout || ''), '旧版 .doc 提示「另存为 .docx」');
  const pdfPath = path.join(TMP, 'x.pdf');
  fs.writeFileSync(pdfPath, Buffer.from('%PDF-1.4 fake'));
  const r3 = spawnSync(process.execPath, [CLI, pdfPath, '--inspect', '--json', '--quiet'],
    { env: ENV, encoding: 'utf8' });
  ok(r3.status !== 0 && /PDF/.test(r3.stdout || '') && /还没做/.test(r3.stdout || ''),
    'PDF 给「还没做」的提示（不当乱码 TXT 读）');
  const broken = path.join(TMP, 'broken.docx');
  fs.writeFileSync(broken, Buffer.from([...PK, ...U8('word/document.xml')]));
  let brokenErr = '';
  try { await DocIn.readDocx(new Uint8Array(fs.readFileSync(broken)), R.unzip); }
  catch (e) { brokenErr = e.message; }
  ok(/ZIP|损坏|docx/i.test(brokenErr), '损坏的包报错而不是静默读空', brokenErr.slice(0, 50));

  fs.rmSync(TMP, { recursive: true, force: true });
  console.log('\n' + (fail ? '✗ 失败 ' + fail + ' 项' : '✓ 全部通过') + `（共 ${pass + fail} 项，通过 ${pass}）`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
  process.exit(fail ? 1 : 0);
})();
