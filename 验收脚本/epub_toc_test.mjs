/* ============================================================================
 * epub_toc_test.mjs —— 正文目录页 + 章顶导航（新增）
 *
 *   node 验收脚本/epub_toc_test.mjs
 *
 * 两件事必须同时成立：
 *   ① 开了功能：目录页存在、位置对、链接对、章顶上一章/下一章在边界与跨卷处都对
 *   ② 没开功能：成品与旧版逐字一致（不多文件、不改 CSS、章节里没有导航条）
 * 外加：链接必须是「整份文件」而不带 #锚点（带锚点时部分 Kindle 会弹脚注气泡）。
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

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};

// 从 buildEpub 的 entries 直接取文件（不用重新解压）
const fileOf = (built, name) => {
  const e = built.entries.find((x) => x.name === name);
  return e ? new TextDecoder().decode(e.data) : '';
};

const book = {
  title: '目录测试', author: '测试',
  volumes: [
    { name: '第一卷 起', chapters: [
      { num: 1, text: '开端', paras: ['一。'], unnumbered: false },
      { num: 2, text: '承接', paras: ['二。'], unnumbered: false },
    ] },
    { name: '第二卷 承', chapters: [
      { num: 1, text: '转折', paras: ['三。'], unnumbered: false },
      { num: 2, text: '收束', paras: ['四。'], unnumbered: false },
    ] },
  ],
};

console.log('\n【1】默认关闭：与旧版一致');
{
  const built = await B.buildEpub(book, {});
  const names = built.entries.map((e) => e.name);
  ok(!names.includes('OEBPS/text/tocpage.xhtml'), '没有目录页文件');
  const c1 = fileOf(built, 'OEBPS/text/c0001.xhtml');
  ok(!c1.includes('chap-nav'), '章节里没有导航条');
  const css = fileOf(built, 'OEBPS/style.css');
  ok(!css.includes('.chap-nav'), 'CSS 里没有导航样式');
  ok(css === B.buildCSS(), 'CSS 与 buildCSS() 默认输出一字不差');
}

console.log('\n【2】开目录页：位置、链接、卷名');
{
  const built = await B.buildEpub(book, { withTocPage: true });
  const names = built.entries.map((e) => e.name);
  ok(names.includes('OEBPS/text/tocpage.xhtml'), '目录页文件已生成');
  const opf = fileOf(built, 'OEBPS/content.opf');
  ok(/id="tocpage"/.test(opf), 'OPF manifest 里登记了目录页');
  // spine 顺序：titlepage → tocpage → vol1 → …
  const spine = [...opf.matchAll(/<itemref\b[^>]*idref\s*=\s*"([^"]+)"/g)].map((m) => m[1]);
  const at = spine.indexOf('tocpage');
  ok(at > 0 && spine[at - 1] === 'tp', '目录页紧跟标题页之后', spine.slice(0, 4).join(' → '));
  ok(spine.indexOf('v1') > at, '目录页排在所有卷之前');

  const toc = fileOf(built, 'OEBPS/text/tocpage.xhtml');
  ok((toc.match(/<a\b/g) || []).length === 4, '4 条章链接');
  ok(toc.includes('第一卷 起') && toc.includes('第二卷 承'), '两个卷名都在');
  ok(toc.includes('href="c0001.xhtml"') && toc.includes('href="c0004.xhtml"'), '链接是 text/ 内的相对路径');
  ok(!toc.includes('#'), '链接不带 #锚点（避免 Kindle 脚注气泡）');
  ok(C.xmlOk(toc) === null, '目录页 XML 合法');
}

console.log('\n【3】章顶导航：边界与跨卷');
{
  const built = await B.buildEpub(book, { withTocPage: true, withChapterNav: true });
  const c1 = fileOf(built, 'OEBPS/text/c0001.xhtml');
  ok(!c1.includes('上一章'), '第一章没有「上一章」');
  ok(c1.includes('href="c0002.xhtml"') && c1.includes('下一章'), '第一章有「下一章」');
  ok(c1.includes('href="tocpage.xhtml"') && c1.includes('目录'), '有「目录」链接且指向目录页');

  const c2 = fileOf(built, 'OEBPS/text/c0002.xhtml');
  ok(c2.includes('href="c0001.xhtml"'), '第二章「上一章」指回第一章');
  ok(c2.includes('href="c0003.xhtml"'), '跨卷：第二章「下一章」指向第二卷首章');

  const c4 = fileOf(built, 'OEBPS/text/c0004.xhtml');
  ok(!c4.includes('下一章'), '最后一章没有「下一章」');
  ok(!c4.includes('#'), '章节导航也不带 #锚点');

  const css = fileOf(built, 'OEBPS/style.css');
  ok(css.includes('.chap-nav') && css.includes('.toc-page'), 'CSS 只在开启时追加了导航/目录样式');
}

console.log('\n【4】只开章顶导航（不开目录页）');
{
  const built = await B.buildEpub(book, { withChapterNav: true });
  ok(!built.entries.some((e) => e.name.endsWith('tocpage.xhtml')), '没有目录页文件');
  const c1 = fileOf(built, 'OEBPS/text/c0001.xhtml');
  ok(!c1.includes('目录</a>'), '没有「目录」链接（目录页没开）');
  ok(c1.includes('下一章'), '「下一章」仍然有');
}

console.log('\n【5】成品结构验收仍然通过');
{
  const built = await B.buildEpub(book, { withTocPage: true, withChapterNav: true });
  const r = await C.verifyEpub(built.bytes, { chapters: 4 });
  ok(r.ok, '开两个功能后成品结构合格', r.摘要);
  ok(r.统计.章节 === 4, '章节数仍是 4（目录页不计章）', String(r.统计.章节));
}

console.log('\n【6】命令行 --toc-page / --chapter-nav');
{
  const bookPath = need(CORPUS_BOOK2 || CORPUS_BOOK, '一本 200~400 章的中文小说 TXT（book2）');
  if (!fs.existsSync(bookPath)) {
    console.log(' · 跳过（没找到测试书）');
  } else {
    const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_toc_'));
    const home = fs.mkdtempSync(path.join(os.tmpdir(), 'jsh_toc_home_'));
    const env = Object.assign({}, process.env, { JINGSHUGE_HOME: home });
    const cli = path.join(ROOT, '源码', 'tools', 'cli.mjs');
    const run = (args) => spawnSync(process.execPath, [cli, ...args], { encoding: 'utf8', env });

    const r1 = run([bookPath, '--out', tmp, '--toc-page', '--chapter-nav', '--json', '--quiet', '--no-history']);
    let j = {};
    try { j = JSON.parse(r1.stdout); } catch (e) { /* 下面按失败算 */ }
    ok(r1.status === 0 && j.ok, '带参数转换成功', '退出码 ' + r1.status);
    const out = j.输出 || '';
    const names = [];
    if (out && fs.existsSync(out)) {
      const buf = fs.readFileSync(out);
      let off = 0;
      while (off + 30 <= buf.length && buf.readUInt32LE(off) === 0x04034b50) {
        const csize = buf.readUInt32LE(off + 18);
        const nlen = buf.readUInt16LE(off + 26);
        const elen = buf.readUInt16LE(off + 28);
        names.push(buf.toString('utf8', off + 30, off + 30 + nlen));
        off += 30 + nlen + elen + csize;
      }
    }
    ok(names.includes('OEBPS/text/tocpage.xhtml'), '成品里有目录页');
    ok(names.some((n) => /text\/c0001\.xhtml$/.test(n)), '成品里有章节文件');
    if (out) {
      const c1Idx = names.indexOf('OEBPS/text/c0001.xhtml');
      if (c1Idx >= 0) {
        const buf = fs.readFileSync(out);
        let off = 0, data = null;
        for (let k = 0; k < names.length; k++) {
          const method = buf.readUInt16LE(off + 8);
          const csize = buf.readUInt32LE(off + 18);
          const nlen = buf.readUInt16LE(off + 26);
          const elen = buf.readUInt16LE(off + 28);
          if (k === c1Idx) {
            const raw = buf.subarray(off + 30 + nlen + elen, off + 30 + nlen + elen + csize);
            data = method === 8 ? zlib.inflateRawSync(raw) : raw;
            break;
          }
          off += 30 + nlen + elen + csize;
        }
        const txt = data ? data.toString('utf8') : '';
        ok(txt.includes('chap-nav') && txt.includes('下一章'), '第一章章顶有导航条');
      }
    }
    try { fs.rmSync(tmp, { recursive: true, force: true }); fs.rmSync(home, { recursive: true, force: true }); } catch (e) { /* 忽略 */ }
  }
}

console.log('\n' + '='.repeat(60));
console.log(`目录页/章顶导航验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
