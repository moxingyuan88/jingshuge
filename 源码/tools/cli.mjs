#!/usr/bin/env node
/* ============================================================================
 * cli.mjs —— 净书阁 命令行入口
 *
 *   jingshuge-CLI 书.txt --fmt azw3
 *   jingshuge-CLI 书.txt --inspect --json
 *
 * 退出码：0 成功 / 1 用法错 / 2 转换失败
 * ========================================================================== */
import path from 'node:path';
import { analyze, convert, loadAny, readConfig, readHistory, homeDir, TYPO_PRESETS, usageError } from './lib.mjs';
import { VERSION } from './ver.mjs';   // 版本号唯一来源：源码/version.json
import C from '../src/epub-check.js';
import { runBatch } from './batch.mjs';

const HELP = `净书阁 · 命令行版 ${VERSION}

（同目录的 净书阁.exe 是图形界面版。它带参数启动时会把参数原样转到这里、不开窗口，
  所以直接写 净书阁.exe 书.txt 也能用。给 AI / 脚本调用时建议固定用本文件。）

用法
  jingshuge-CLI <书.txt> [选项]      转换
  jingshuge-CLI <书.docx> [选项]     转换（Word 2007+，按段落读、标题样式当章名）
  jingshuge-CLI <书.epub> [选项]     转换（EPUB 输入：按自带目录还原卷章）
  jingshuge-CLI <书.txt> --inspect   只看结构，不导出

输入
  .txt   自动认编码（GBK / GB18030 / UTF-8 / UTF-16），靠规则切卷章
  .docx  Word 2007+：按段落读正文，Word 的标题样式直接当章标题；
         表格按段落并入（不丢字），图片 / 脚注暂不搬，会写在告警里
         （旧版 .doc 请先在 Word 里另存为 .docx；PDF 暂不支持）
  .epub  解包读 nav / ncx 目录还原卷章，元数据与封面自动继承；
         这类书不走去广告/分隔线/页眉（本来就没有），--volume 也用不上

输出
  --out <目录>          输出到哪个文件夹（默认读软件的设置）
  --fmt <格式>          epub / azw3 / kfx（默认读软件的设置）
  --title <书名>        不填就用文件名
  --author <作者>
  --cover <图片>        封面图（PNG / JPEG / GIF / WebP / SVG / AVIF 原样嵌入，按文件头认格式，本工具不做缩放）
  --translator <名>     译者（写进 OPF 的 dc:contributor，role=trl）
  --publisher <社>      出版社
  --isbn <号>           ISBN（连字符会被去掉，写成 urn:isbn:）
  --subject <分类>      分类，可重复；也可一次给「玄幻,小说」
  --language <标签>     语言标签，默认 zh-CN（如 zh-TW / en）
  --zh <s2t|t2s>        简繁转换：s2t 简→繁 / t2s 繁→简（默认不转）
  --toc-level <auto|2|3> 目录层级：auto 按书自适应（默认）/ 2 只用两级 / 3 有节就切三级
  --description <文本>  简介（阅读器书籍详情里显示）

体检（--inspect）
  --chapters            连全量章标题一起输出（每章带行号），方便逐条核对目录。
                        只配合 --inspect 用；--json 时挂在每卷的「章」数组里。

验收（转换后自动跑，也可以单独验一个成品）
  --no-verify           转完不做结构验收（默认会做）
  --verify              只验收这个 .epub，不转换；退出码 0 通过 / 2 有问题 · 查什么：mimetype / OPF / manifest 坏链 / spine / nav+NCX / 正文 XHTML /
    图片与字体文件头 / 封面。结论写进历史记录（成品旁边不再放报告文件）；
                        打开 --json 会带上「验收」字段，明细在配置目录 reports\ 下。

规则（自定义清理，JSON 文件；界面里也能编辑 / 导入导出）
  {"rules":[{"name":"去网址","type":"plain","find":"www.","replace":""},
            {"name":"去括号数字","type":"regex","find":"（\\d+）","replace":"","crossPara":false}]} · type=plain 按字面量替换；regex 按正则（自动补 g，全部替换） · crossPara=true：整章段落连起来匹配（跨段的广告/分隔线用这个） · enabled=false 可临时停用；数组顺序就是执行顺序 · 只改正文段落，不改标题、不改行号（第 3 步逐条回退照旧）

版式附加（默认关；关着时成品与旧版逐字一致）
  --toc-page            书前加一页可点的「正文目录」（排在标题页之后）
  --chapter-nav         每章顶部加「上一章 / 目录 / 下一章」；目录链接需要同时开 --toc-page

排版（不填就用「标准」，与旧版成品一致）
  --preset <名>         预设：标准 / 舒朗 / 紧凑。下面的单项可再覆盖预设。
  --font-size <N>       字号百分比（60~200，默认 100）
  --line-height <N>     行高（1~3，默认 1.8）
  --margin <N>          左右边距 em（0~4，默认 1.1）
  --indent <N>          首行缩进 em（0~4，默认 2）
  --font <文件>         嵌入字体（ttf/otf/woff/woff2），整本书用这套字；不填用阅读器默认
  --font-preset <名字>  用内置字体：song / hei / kai / fang / yuan（与 --font 二选一）
  --css <文件>          追加自定义 CSS（.css 文件），覆盖默认样式；不填不加

分卷（可重复，按顺序）
  --volume 129234        加一个卷首，行号（1 起）
  --volume 一去不回      加一个卷首，用章标题关键词自动找（也搜卷标题）
  --volume 503=第三卷    卷首 + 卷名
  不填就用自动分卷。填了是**追加**在自动分卷之上（跟界面的「手动加卷首」一样），
  不会把自动分出来的其余卷丢掉。想只用自己给的卷首，加 --only-volumes。

清理
  --rules <文件>        自定义清理规则（JSON，见「规则」一节）
  --keep-ads            广告不删（默认删）
  --keep-seps           分隔线不删（默认删）
  --keep-headers        重复页眉不处理（默认处理）
  --skip-clean          把「疑似标题未计入」的行删掉（默认保留）
  --typo-clean          把「编号不连续」的行删掉（默认保留）
  --keep-lines 12,40    这几行强制保留（逗号分隔，支持 12-20 范围）
  --drop-lines 15       这几行强制删掉
  --join-lines 30       这几行按重复页眉处理（删掉并接句）

批量（给 AI，一次跑多本，GUI 仍是单本）
  --batch <清单.json>   按清单批量处理。清单里每本书可各带各的卷名/封面/修章设置。
  --jobs <N>            并发本数（1~64，默认 min(4, CPU 核数)）。只配合 --batch 用。
  清单格式：{ "jobs":4, "out":"D:\\书库", "fmt":"epub",
              "books":[ {"file":"a.txt","cover":"a.jpg","volume":["129=第一卷"],
                         "skipClean":true}, {"file":"b.txt","fmt":"azw3"}, "c.txt" ] }
            books 也可是裸数组；条目可是路径字符串（用全局默认）。
            每本选项写法与上面单本一致（volume/cover/title/author/fmt/out/
            skipClean/typoClean/keepLines/dropLines/joinLines/onlyVolumes/inspect/chapters/
            preset/fontSize/lineHeight/margin/indent/font/css）。
  约定：子进程并发跑现有单本命令；历史由主进程串行合并、同名输出先暂存再占位搬移，
        不会写乱历史、不会互相覆盖。一本失败不影响其余。
        --json 时 stdout 是汇总报告 {ok,总数,成功,失败,书:[逐本结果]}；
        退出码 0 全成功 / 1 清单用法错 / 2 有书失败。

其他
  --json                机器可读输出
  --no-history          不写进软件的历史记录
  --converter <路径>    指定 jingshuge-convert.exe（转换 AZW3/KFX 用）
  --quiet               只输出结果，不输出过程
  -h, --help            这份说明
  -v, --version         版本号

给脚本 / AI 的约定
  退出码 0 = 成功；1 = 参数用法错；2 = 文件或转换失败。
  加 --json 时，失败也会在 stdout 输出 {"ok":false,"错误":"中文原因"}，
  stderr 同时有一行「失败：…」；成功时 stdout 是一份 JSON 报告。
  判断成败请以退出码为准，JSON 里的「章数」「卷数」「输出」可直接用。
  （MCP 服务已移除：AI 请直接调用本命令行，一条命令一本书。）

例子
  jingshuge-CLI "D:\\书\\宿命之环.txt" --fmt azw3 --author 爱潜水的乌贼
  jingshuge-CLI 书.txt --inspect --json
  jingshuge-CLI 书.txt --inspect --json --chapters
  jingshuge-CLI 书.txt --volume 129234 --volume 259000=第三卷 --fmt kfx
  jingshuge-CLI --batch 清单.json --jobs 4 --json
`;

function parseArgs(argv) {
  const a = { _: [], volume: [] };
  const take = (i, name) => {
    if (i + 1 >= argv.length) throw new Error(`${name} 后面要跟一个值`);
    return argv[i + 1];
  };
  for (let i = 0; i < argv.length; i++) {
    let s = argv[i];
    if (s === '-h' || s === '--help') { a.help = true; continue; }
    if (s === '-v' || s === '--version') { a.version = true; continue; }
    if (!s.startsWith('--')) { a._.push(s); continue; }
    let val = null;
    const eq = s.indexOf('=');
    if (eq > 0) { val = s.slice(eq + 1); s = s.slice(0, eq); }
    const need = () => (val != null ? val : take(i++, s));
    switch (s) {
      case '--out': a.outDir = need(); break;
      case '--fmt': case '--format': a.fmt = need().toLowerCase(); break;
      case '--title': a.title = need(); break;
      case '--author': a.author = need(); break;
      case '--cover': a.cover = need(); break;
      case '--translator': a.translator = need(); break;
      case '--publisher': a.publisher = need(); break;
      case '--isbn': a.isbn = need(); break;
      case '--subject': (a.subjects = a.subjects || []).push(need()); break;
      case '--language': case '--lang': a.language = need(); break;
      case '--description': case '--desc': a.description = need(); break;
      case '--toc-level': {
        const v = String(need()).toLowerCase();
        if (!['auto', '2', '3'].includes(v)) throw new Error('--toc-level 只认 auto / 2 / 3');
        a.tocLevel = v;
        break;
      }
      case '--zh': {
        const v = String(need()).toLowerCase();
        if (v !== 's2t' && v !== 't2s' && v !== 'off') throw new Error('--zh 只认 s2t / t2s / off');
        a.zh = v;
        break;
      }
      case '--preset': a.preset = need(); break;
      case '--font-size': a.fontSize = parseTypoNum('--font-size', need(), 60, 200); break;
      case '--line-height': a.lineHeight = parseTypoNum('--line-height', need(), 1, 3); break;
      case '--margin': a.margin = parseTypoNum('--margin', need(), 0, 4); break;
      case '--indent': a.indent = parseTypoNum('--indent', need(), 0, 4); break;
      case '--font': a.font = need(); break;
      case '--font-preset': a.fontPreset = need(); break;
      case '--css': a.css = need(); break;
      case '--volume': a.volume.push(need()); break;
      case '--only-volumes': a.onlyVolumes = true; break;
      case '--keep-lines': a.keepLines = parseLines(need()); break;
      case '--drop-lines': a.dropLines = parseLines(need()); break;
      case '--join-lines': a.joinLines = parseLines(need()); break;
      case '--keep-ads': a.removeAds = false; break;
      case '--keep-seps': a.removeSeps = false; break;
      case '--keep-headers': a.joinHeaders = false; break;
      case '--skip-clean': a.skipClean = true; break;
      case '--typo-clean': a.typoClean = true; break;
      case '--json': a.json = true; break;
      case '--inspect': case '--dry-run': a.inspect = true; break;
      case '--chapters': a.chapters = true; break;
      case '--no-verify': a.verify = false; break;
      case '--rules': a.rules = need(); break;
      case '--toc-page': a.tocPage = true; break;
      case '--chapter-nav': a.chapterNav = true; break;
      case '--verify': a.verifyOnly = true; break;
      case '--no-history': a.history = false; break;
      case '--converter': a.converter = need(); break;
      case '--batch': a.batch = need(); break;
      case '--jobs': a.jobs = need(); break;
      case '--quiet': a.quiet = true; break;
      default: throw new Error(`不认识的选项：${s}（用 --help 看用法）`);
    }
  }
  // 显式给了空的 --out / --fmt 不能当成「没给」。
  // 以前 `--out=` 会被 `opt.outDir || cfg.outDir` 当成空串吃掉，静默写进默认目录
  // D:\电子书 —— 调用方以为指定了位置，其实写到了别处；`--fmt ""` 同样会静默用默认格式。
  if ('outDir' in a && !String(a.outDir).trim()) throw new Error('--out 后面要跟一个文件夹路径');
  if ('fmt' in a && !String(a.fmt).trim()) throw new Error('--fmt 后面要跟一个格式（epub / azw3 / kfx）');
  if (a.chapters && !a.inspect) throw new Error('--chapters 要配合 --inspect 用（体检时连全量章标题一起输出）');
  if (a.batch && a._.length) throw new Error('用了 --batch 就不要再跟单本书路径（书都在清单里）');
  if (a.jobs != null && !a.batch) throw new Error('--jobs 要配合 --batch 用');
  if ('batch' in a && !String(a.batch).trim()) throw new Error('--batch 后面要跟一个清单 JSON 路径');
  if (a.preset != null && !TYPO_PRESETS[a.preset]) {
    throw new Error(`不认识的排版预设：${a.preset}（可选 ${Object.keys(TYPO_PRESETS).join(' / ')}）`);
  }
  return a;
}

function parseTypoNum(name, raw, lo, hi) {
  const n = parseFloat(raw);
  if (!Number.isFinite(n)) throw new Error(`${name} 后面要跟一个数字（${lo}~${hi}）`);
  if (n < lo || n > hi) throw new Error(`${name} 超出范围：${raw}（应在 ${lo}~${hi} 之间）`);
  return n;
}

function parseLines(s) {
  const out = [];
  for (const part of String(s).split(/[,，\s]+/)) {
    if (!part) continue;
    const m = /^(\d+)-(\d+)$/.exec(part);
    if (m) {
      const [lo, hi] = [+m[1], +m[2]];
      if (lo > hi) throw new Error(`范围写反了：${part}`);
      if (hi - lo > 100000) throw new Error(`范围太大：${part}`);
      for (let n = lo; n <= hi; n++) out.push(n);
    } else if (/^\d+$/.test(part)) {
      out.push(+part);
    } else {
      throw new Error(`行号写法看不懂：${part}`);
    }
  }
  return out;
}

/** '行号' / '关键词' / '关键词=卷名' → 引擎认的卷首项 */
function parseVolumes(list) {
  return list.map((raw) => {
    const s = String(raw);
    const eq = s.indexOf('=');
    const head = eq >= 0 ? s.slice(0, eq).trim() : s.trim();
    const name = eq >= 0 ? s.slice(eq + 1).trim() : '';
    if (/^\d+$/.test(head)) {
      const n = +head;
      if (n < 1) throw usageError(`行号从 1 开始：${head}`);
      return { line: n, name };
    }
    if (!head) throw usageError(`卷首写空了：${raw}`);
    return { kw: head, name };
  });
}

function human(rep) {
  const L = [];
  const isEpub = rep.源类型 === 'epub';
  const srcMB = rep.源大小MB != null ? rep.源大小MB : rep.大小MB;
  L.push(`${rep.文件 || rep.书名}　${srcMB} MB　${rep.编码}　` +
    `${rep.总行数.toLocaleString()} ${isEpub ? '段' : '行'}`);
  L.push(`${rep.卷数} 卷 / ${rep.章数.toLocaleString()} 章` + (rep.总字数 ? `　${rep.总字数.toLocaleString()} 字` : ''));
  for (const v of rep.卷 || []) {
    const name = v.卷名 ? v.卷名 : '（无卷名）';
    L.push(isEpub
      ? `  ${v.序}. ${name}　${v.章数} 章`
      : `  ${v.序}. ${name}　起于第 ${v.起行} 行　${v.章数} 章`);
    for (const c of v.章 || []) L.push(isEpub ? `      ${c.题}` : `      第 ${c.行} 行　${c.题}`);
  }
  const p = rep.问题 || {};
  L.push(
    `问题　广告 ${p.广告} · 分隔线 ${p.分隔线} · 重复页眉 ${p.重复页眉} · ` +
    `空标题并段 ${p.空标题并段} · 疑似标题未计入 ${p.疑似标题未计入} · 编号不连续 ${p.编号不连续}`,
  );
  for (const w of rep.告警 || []) L.push(`告警　${w}`);
  // 章末注（T2）：删的是正文里的圈码标记，必须打出来，别让用户以为字丢了
  if (rep.章末注) {
    L.push(`章末注　${rep.章末注.章} 章 ${rep.章末注.条} 条注 · 正文圈码删 ${rep.章末注.删圈码} 个（注文排在章末）`);
  }
  // 重复章（T3）：删的是重复内容，也要让人看得见
  if (rep.重复章) {
    L.push(`重复章　${rep.重复章.处} 处（同一章印了两遍）· 去掉 ${rep.重复章.删行} 行 ${rep.重复章.删字} 字重复内容`);
  }
  // 诗词（T4）：只影响排版，说明一句即可
  if (rep.诗词) {
    L.push(`诗词　${rep.诗词.段} 处诗句（${rep.诗词.行} 行）按居中排版（一字未改）`);
  }
  return L.join('\n');
}

async function main() {
  const argv = process.argv.slice(2);

  // MCP 服务已移除。老客户端的配置可能还指着这里，给一句明确的指引而不是「找不到文件」。
  if (argv[0] === 'mcp' || argv[0] === '--mcp') {
    console.error('MCP 服务已移除，请直接调用命令行：jingshuge-CLI.exe 书.txt --inspect --json（用法见 --help）');
    return 1;
  }

  let a;
  try {
    a = parseArgs(argv);
  } catch (e) {
    console.error('参数有问题：' + e.message);
    return 1;
  }

  if (a.help || (!a._.length && !a.version && !a.batch)) { console.log(HELP); return a.help ? 0 : 1; }
  if (a.version) { console.log(`净书阁 命令行版 ${VERSION}`); return 0; }

  if (a.batch) return await runBatch(a);

  const file = a._[0];

  try {
    // parseVolumes 自己也会抛错（行号 0、写法看不懂），必须在 try 里算 ——
    // 放在外面会落到文件末尾的 .catch，被当成「意外错误」连堆栈一起打印出来。
    const shared = {
      file,
      volumeAt: a.volume.length ? parseVolumes(a.volume) : null,
      onlyVolumes: a.onlyVolumes,
      removeAds: a.removeAds,
      removeSeps: a.removeSeps,
      joinHeaders: a.joinHeaders,
      keepLines: a.keepLines,
      dropLines: a.dropLines,
      joinLines: a.joinLines,
      skipClean: a.skipClean,
      typoClean: a.typoClean,
    };
    if (a.verifyOnly) {
      const src = loadAny(file);
      if (src.kind !== 'epub') throw new Error('--verify 只用于 .epub 成品（TXT 还没打包，没有成品可验收）');
      const vr = await C.verifyEpub(src.bytes, {});
      if (a.json) {
        console.log(JSON.stringify({ 文件: path.basename(file), ...vr }, null, 2));
      } else {
        console.log(C.reportText(vr, { file, time: new Date().toLocaleString('zh-CN', { hour12: false }) }));
      }
      return vr.ok ? 0 : 2;
    }

    if (a.inspect) {
      const rep = await analyze(file, { ...shared, chapters: a.chapters });
      if (a.json) console.log(JSON.stringify(rep, null, 2));
      else if (!a.quiet) console.log(human(rep));
      return 0;
    }

    const cfg = readConfig();
    const rep = await convert({
      ...shared,
      outDir: a.outDir || cfg.outDir,
      fmt: a.fmt || cfg.fmt,
      title: a.title,
      author: a.author,
      cover: a.cover,
      fontPreset: a.fontPreset,
      preset: a.preset,
      fontSize: a.fontSize,
      lineHeight: a.lineHeight,
      margin: a.margin,
      indent: a.indent,
      font: a.font,
      css: a.css,
      converter: a.converter,
      history: a.history,
      verify: a.verify,
      tocPage: a.tocPage,
      chapterNav: a.chapterNav,
      rules: a.rules,
      translator: a.translator,
      publisher: a.publisher,
      isbn: a.isbn,
      subjects: a.subjects,
      language: a.language,
      description: a.description,
      zh: a.zh,
      tocLevel: a.tocLevel,
    });

    if (a.json) {
      console.log(JSON.stringify(rep, null, 2));
    } else {
      if (!a.quiet) console.log(human(rep));
      console.log(`完成　${rep.书名}.${rep.格式}　${rep.大小MB} MB　${rep.卷数} 卷 ${rep.章数} 章　用时 ${(rep.耗时ms / 1000).toFixed(1)} 秒`);
      console.log(`位置　${rep.输出}`);
      if (rep.简繁) console.log(`简繁　${rep.简繁.模式}　转换 ${rep.简繁.转换字} 处　影响 ${rep.简繁.影响章} 章`);
      if (rep.规则) {
        console.log(`规则　${rep.规则.条数} 条　命中 ${rep.规则.命中} 处　影响 ${rep.规则.影响章} 章`);
      }
      if (rep.验收) {
        // T5：不再往成品旁边写 .验收.txt；结论进历史 / --json，明细在配置目录 reports\
        console.log(`验收　${rep.验收.通过 ? '✓' : '✗'} ${rep.验收.摘要}` +
          (!rep.验收.通过 && rep.验收.明细 ? `　明细：${rep.验收.明细}` : ''));
      }
      if (rep.重名改名) console.log('注意　同名文件已存在，这次存成了带序号的名字');
      if (rep.有封面 === false) console.log('提示　没有封面，电子书会在书架里显示成默认样式');
    }
    return 0;
  } catch (e) {
    if (a && a.json) console.log(JSON.stringify({ ok: false, 错误: e.message }));
    console.error('失败：' + e.message);
    // 用法错（卷首行号/写法等参数问题）退 1，文件/转换失败退 2（全量测试 M9）。
    return e && e.usage ? 1 : 2;
  }
}

main().then((code) => { process.exitCode = code; }).catch((e) => {
  console.error('意外错误：' + (e && e.stack || e));
  process.exitCode = 2;
});
