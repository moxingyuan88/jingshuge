/* ============================================================================
 * metadata_test.mjs —— 元数据扩展验收（新增）
 *
 *   node 验收脚本/metadata_test.mjs
 *
 * 要点：留空时 OPF 与旧版一致（不多标签）；填了就写对（ISBN 归一、译者带 role、
 * 分类可多条、简介转义）；命令行与成品结构都验。
 * ========================================================================== */
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { BOOK as CORPUS_BOOK, BOOK2 as CORPUS_BOOK2, BOOKS_DIR as CORPUS_BOOKS_DIR, GUIMI_BOOK as CORPUS_GUIMI, need, needDir } from './_corpus.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..');
const B = (await import('../源码/src/epub.js')).default;
const C = (await import('../源码/src/epub-check.js')).default;
const BF = (await import('../源码/src/bookflow.js')).default;

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};

const vols = [{ name: '', chapters: [{ num: 1, text: '开端', paras: ['正文。'], unnumbered: false }] }];
const opfOf = (built) => new TextDecoder().decode(built.entries.find((e) => e.name === 'OEBPS/content.opf').data);
const dcLines = (opf) => opf.split('\n').map((l) => l.trim()).filter((l) => l.startsWith('<dc:') || l.startsWith('<meta refines'));

console.log('\n【0】TXT/EPUB 元数据抓取');
{
  let meta = BF.inferMetadata('《长夜难明》（精校版全本）作者：紫金陈.txt', []);
  ok(meta.title === '长夜难明', '书名从书名号提取并清理版本后缀', meta.title);
  ok(meta.author === '紫金陈', '作者从文件名提取', meta.author);
  meta = BF.inferMetadata('《书名》作者：作者甲【校订版】.txt', []);
  ok(meta.title === '书名' && meta.author === '作者甲', '作者后带版本标签时仍能提取');
  meta = BF.inferMetadata('小说名 [校订版].txt', ['作品名称：正文书名', '作者：正文作者']);
  ok(meta.title === '正文书名' && meta.author === '正文作者', '前 80 行元数据覆盖文件名回退值');
  meta = BF.inferMetadata('《文件名书》.epub', [], { title: 'OPF书名', author: 'OPF作者' });
  ok(meta.title === 'OPF书名' && meta.author === 'OPF作者', 'EPUB OPF 元数据优先');
  const grouped = BF.groupEpubChapters([
    { text: '甲', paras: ['正文甲'] }, { text: '乙', paras: ['正文乙'] }, { text: '丙', paras: ['正文丙'] },
  ], [{ line: 0, name: '上卷' }, { line: 2, name: '下卷' }]);
  ok(grouped.length === 2 && grouped[0].chapters.length === 2 && grouped[1].chapters[0].text === '丙', 'EPUB 手动卷界不丢章');
  const missingZero = BF.groupEpubChapters([{ text: '甲' }, { text: '乙' }], [{ line: 1, name: '异常' }]);
  ok(missingZero.length === 2 && missingZero[0].chapters[0].text === '甲',
    'EPUB 缺少零号边界时保留首章');
}

console.log('\n【1】留空时与旧版一致');
{
  const a = await B.buildEpub({ title: '甲', author: '乙', volumes: vols }, {});
  const b = await B.buildEpub({ title: '甲', author: '乙', volumes: vols, translator: '', publisher: '', isbn: '', subjects: [], language: '', description: '' }, {});
  const la = dcLines(opfOf(a)).filter((l) => !/identifier id="bookid"/.test(l));
  const lb = dcLines(opfOf(b)).filter((l) => !/identifier id="bookid"/.test(l));
  ok(JSON.stringify(la) === JSON.stringify(lb), '空字段不产生任何额外标签', la.length + ' 行');
  ok(!/dc:contributor|dc:publisher|dc:subject|dc:description/.test(opfOf(a)), '默认没有扩展标签');
  ok(/<dc:language>zh-CN<\/dc:language>/.test(opfOf(a)), '语言默认 zh-CN');
}

console.log('\n【2】填齐后逐项写对');
{
  const built = await B.buildEpub({
    title: '甲 & <乙>', author: '丙', volumes: vols,
    translator: '丁', publisher: '戊出版社', isbn: '978-7-111-12345-6',
    subjects: ['玄幻', '网络小说'], language: 'zh-TW', description: '简介 & <测试>',
  }, {});
  const opf = opfOf(built);
  ok(/<dc:language>zh-TW<\/dc:language>/.test(opf), '语言写成 zh-TW');
  ok(/xml:lang="zh-TW"/.test(opf), 'package 的 xml:lang 跟着变');
  ok(/<dc:identifier>urn:isbn:9787111123456<\/dc:identifier>/.test(opf), 'ISBN 去掉连字符、写成 urn:isbn');
  ok(/<dc:contributor id="translator">丁<\/dc:contributor>/.test(opf), '译者写成 dc:contributor');
  ok(/property="role" scheme="marc:relators">trl</.test(opf), '译者带 role=trl');
  ok(/<dc:publisher>戊出版社<\/dc:publisher>/.test(opf), '出版社');
  ok((opf.match(/<dc:subject>/g) || []).length === 2, '两个分类写成两条 dc:subject');
  ok(/<dc:description>简介 &amp; &lt;测试&gt;<\/dc:description>/.test(opf), '简介里的 & < 被转义');
  ok(/<dc:title>甲 &amp; &lt;乙&gt;<\/dc:title>/.test(opf), '书名转义不受影响');

  const r = await C.verifyEpub(built.bytes, { chapters: 1 });
  ok(r.ok, '带扩展元数据的成品结构合格', r.摘要);
}

console.log('\n【3】分类的几种写法');
{
  const one = opfOf(await B.buildEpub({ title: '甲', volumes: vols, subjects: '玄幻, 小说' }, {}));
  ok((one.match(/<dc:subject>/g) || []).length === 2, '字符串「玄幻, 小说」拆成两条');
  const arr = opfOf(await B.buildEpub({ title: '甲', volumes: vols, subjects: ['只有一条'] }, {}));
  ok((arr.match(/<dc:subject>/g) || []).length === 1, '数组写法也认');
}

console.log('\n【4】命令行 --translator/--publisher/--isbn/--subject/--language/--description');
{
  const book = need(CORPUS_BOOK2 || CORPUS_BOOK, '一本 200~400 章的中文小说 TXT（book2）');
  if (!fs.existsSync(book)) {
    console.log(' · 跳过（没找到测试书）');
  } else {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_meta_'));
    const home = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_meta_home_'));
    const env = Object.assign({}, process.env, { JINGSHUGE_HOME: home });
    const cli = path.join(ROOT, '源码', 'tools', 'cli.mjs');
    const r = spawnSync(process.execPath, [cli, book, '--out', tmp, '--json', '--quiet', '--no-history',
      '--translator', '测试译者', '--publisher', '测试出版社', '--isbn', '978-7-000-00000-0',
      '--subject', '玄幻', '--subject', '小说', '--language', 'zh-TW', '--description', '一句话简介',
    ], { encoding: 'utf8', env });
    let j = {};
    try { j = JSON.parse(r.stdout); } catch (e) { /* 按失败算 */ }
    ok(r.status === 0 && j.ok, '带元数据参数转换成功', '退出码 ' + r.status);
    ok(j.元数据 && j.元数据.译者 === '测试译者', 'JSON 回显译者', j.元数据 && j.元数据.译者);
    ok(j.元数据 && j.元数据.ISBN === '978-7-000-00000-0', 'JSON 回显原始 ISBN');
    ok(j.元数据 && j.元数据.分类 && j.元数据.分类.length === 2, 'JSON 分类两条');

    let opf = '';
    if (j.输出 && fs.existsSync(j.输出)) {
      // 直接从 zip 里抠 content.opf
      const buf = fs.readFileSync(j.输出);
      let off = 0;
      while (off + 30 <= buf.length && buf.readUInt32LE(off) === 0x04034b50) {
        const method = buf.readUInt16LE(off + 8);
        const csize = buf.readUInt32LE(off + 18);
        const nlen = buf.readUInt16LE(off + 26);
        const elen = buf.readUInt16LE(off + 28);
        const name = buf.toString('utf8', off + 30, off + 30 + nlen);
        if (name === 'OEBPS/content.opf') {
          const raw = buf.subarray(off + 30 + nlen + elen, off + 30 + nlen + elen + csize);
          opf = (method === 8 ? zlib.inflateRawSync(raw) : raw).toString('utf8');
          break;
        }
        off += 30 + nlen + elen + csize;
      }
    }
    ok(/测试译者/.test(opf), '成品 OPF 里有译者');
    ok(/测试出版社/.test(opf) && /urn:isbn:9787000000000/.test(opf), '成品 OPF 里有出版社与归一化 ISBN');
    ok(/zh-TW/.test(opf) && /玄幻/.test(opf), '成品 OPF 里有语言与分类');
    try { fs.rmSync(tmp, { recursive: true, force: true }); fs.rmSync(home, { recursive: true, force: true }); } catch (e) { /* 忽略 */ }
  }
}

console.log('\n' + '='.repeat(60));
console.log(`元数据扩展验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
