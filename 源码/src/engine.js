/* ============================================================================
 * engine.js —— TXT 文本体检 / 分章 / 分卷 引擎
 * 从 build_book.py 移植，保持判定逻辑一致：不信任编号，只信「位置」。
 * 无 DOM 依赖，可在 Node 里直接 require 做回归测试。
 * ========================================================================== */
(function (root) {
  'use strict';

  // ---------------------------------------------------------------- 识别规则
  const RE_HEAD = /^0*(\d{1,4})\s*章?\s*(\S.*)$/;
  const RE_CN_HEAD = /^第\s*([0-9０-９一二三四五六七八九十百千零〇两]{1,9})\s*([章回节话])\s*(.*)$/;
  const RE_AD_CHAPTER_TITLE = /^第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话]\s*\S.{0,39}免费阅读\s*[：:][，,。．.!！?？~～]*$/;
  // 「第X集」：多数书里是卷标记，但《二十诸天》（59 集）、《斗天》（779 集）这类
  // 整本书的章节单位就是「集」——严格规则 0 章，而「集」又被当卷标记切走，
  // 结果整本 0 章、正文全挤成一段。只在宽松模式把它当章用（见 headCandidate ②b）。
  const RE_JI_HEAD = /^第\s*([0-9０-９一二三四五六七八九十百千零〇两]{1,9})\s*集\s*[:：、.，,]?\s*(.*)$/;
  // 章节标记前带「正文 / VIP」这类标签：《超级宠物制造池》整本 791 章都写成
  // 「正文 第1章 诡异事件」，标签不是标题的一部分，判定前先剥掉。
  const RE_HEAD_LABEL = /^(?:正文|VIP|vip|Vip|公众章节?|免费章节?)[\s　:：]+/;
  // 日式分节 / 讲稿单位：第X夜、第X幕、第X折、第X讲、第X课（要求单位字后带分隔符）
  // 「第X萌」是《萌娘武侠世界》的整本章节单位（1062 章），单位字必须带分隔符才认，
  // 与夜/幕/折/讲/课 同一套判据。
  const RE_CN_RARE = /^第\s*([0-9０-９一二三四五六七八九十百千零〇两]{1,9})\s*([夜幕折讲课萌])([\s　:：、]+)(\S.*)$/;
  // 方括号编号：`〔一〕桃花带杀`（《斩龙》整本 89 万字只有 1 章就是它）。
  // 括号里必须是纯数字，标题不许带句末标点 —— 〔注〕〔按〕这类注记栏不会被认。
  const RE_BRACKET_NUM = /^〔\s*([0-9０-９一二三四五六七八九十百千零〇两]{1,9})\s*〕\s*([^。！？]{1,30})$/;
  // 无编号小节的另一种写法：标题后面挂「（一）（二）」序号。
  // 实测《暗蚀》（15,105 行、83 万字）整本只有 2 章，小节标题全是「委托（一）」「委托（二）」。
  // 收得很紧：标题里不许有数字和冒号，序号只认中文数字 ——
  // 《垂钓之神》正文里有 28 行「灵气：48（48）」这种数值行，一开始放宽就多切出 28 个假章。
  const RE_SPECIAL_SEQ = /^([^\s　（(0-9０-９：:，。、]{1,12})\s*[（(]([一二三四五六七八九十]{1,3})[）)]$/;
  // 章标题前的装饰符号（`☆、第九十三章 …`）。只剥「纯装饰 + 可选分隔符」，
  // 且必须由 headCandidate 复核后面确实是章节标记 —— 正文以符号开头的句子不受影响。
  const RE_DECOR = /^[☆★◆◇●○■□▲△▽※◎▍▎▏·•~～\-—_=+＊*]{1,3}\s*[、.．:：]?[\s　]*/;
  // 卷名允许中文逗号（「人有病，天知否」），但正文的强标点仍然要排掉：
  // 「第三部分，便只有一个——青空剑灵！」实测被当成「第三部」的卷标题，凭空切出一卷。
  // `(?!分)` 是防「第三部分」这种词：部/篇 后面紧跟「分」的不是卷。
  // Ⅰ-Ⅻ（U+2160–216B）：《星海猎人》992 章全写成「第Ⅰ卷 梦开始的地方 第001章 降临」，
  // 罗马数字卷号以前不认，整本 0 章。
  const VOL_CHARS = '0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ';
  const VOL_NUM = '[' + VOL_CHARS + ']{1,9}';
  const VOL_TAIL = '(\\S[^。！？—…]{0,18})';
  const RE_VOL_HEAD = new RegExp('^第\\s*(' + VOL_NUM + ')\\s*[卷部篇集](?!分)\\s*' + VOL_TAIL + '?$');
  // 纯卷标题行的另两种写法：`卷一 玄音` / `五元素之卷 背景`
  // 注意：卷名部分不能含「第X章/回/节/话」，否则 `卷一 楔子` 这类会被误当纯卷标题吃掉整章。
  const RE_VOL_ONLY = new RegExp('^(?:卷\\s*' + VOL_NUM + '|' + VOL_NUM + '[^\\s　]{0,6}之卷)\\s+' + VOL_TAIL + '$');
  // 实体书 / 纸书排版常见的卷标题：`上卷 风起云涌`、`下卷`、`上部 少年时`、`终卷`。
  // 网络小说里几乎不出现这两个字单独成行的写法，所以只要行短、标题段不带句读就认。
  const RE_VOL_PLAIN = new RegExp('^(?:上|中|下|终|续|外)(?:卷|部|篇)(?:\\s*[' + VOL_CHARS + ']{1,3})?\\s*' + VOL_TAIL + '?$');
  // 宽松版「卷名 + 章名同行」：额外接受实体书的卷前缀（上卷/中卷/下卷）和
  // 宽松章名写法（`一、少年心事当拏云`）。只在 loose 模式调用。
  // 实测《灞陵雪》：整本 31 章全是 `上卷 一、xxx` / `中卷 十一、xxx`，严格规则 0 章。
  const RE_VOL_ANY = /^(?:第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[卷部篇集册]|卷\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}|[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}[^\s　]{0,6}之卷|上|中|下|终|续|外)(?:卷|部|篇)\s+(\S.*)$/;
  function splitVolChapLoose(s) {
    if (!s || s.length > 60) return null;
    // 卷号 + 卷标题 + 汉字序号章名同行：`第一卷  春之甦醒 一  清越`（《越京四时歌》25 章）。
    // 章名部分是宽松写法「一 清越」，严格规则不认，所以只挂在 loose 上。
    const m6 = /^第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[卷部]\s+(\S.{0,17}?)\s+([一二三四五六七八九十]{1,3}\s+\S.{0,23}|卷首诗)$/.exec(s);
    if (m6 && headCandidate(m6[2], true)) {
      const vn = s.slice(0, s.length - m6[2].length).trim().replace(/\s+/g, ' ');
      if (!isBogusVolName(vn)) return { vol: vn, chap: m6[2] };
    }
    const m = RE_VOL_ANY.exec(s);
    if (!m) return null;
    const rest = m[1].trim();
    if (!rest) return null;
    const volName = s.slice(0, s.length - rest.length).trim().replace(/\s+/g, ' ');
    if (isBogusVolName(volName)) return null;
    if (!headCandidate(rest, true)) return null;
    return { vol: volName, chap: rest };
  }

  // 统一的「这一行是不是纯卷标题」判定：分卷、parse 跳过卷标题行都用它，免得两处规则漂移。
  // 2026-12-06：卷名里只要还留着「第X章/回/节/话/集」的残片，说明这行本来是「卷名+章名同行」，
  // 只是章名部分没被 splitVolChap 拆出来（《蹉跎》里有一行写成「第一卷：挣脱桎梏 第四十二集 观战」，
  // 「集」不是章单位，于是整行被当卷名，目录里多出一个叫「第一卷：挣脱桎梏 第四十二集 观战」的卷）。
  // 这种行一律不当卷标题 —— 宁可少切一卷，也不能在目录里挂一句半截标题。
  const RE_CHAP_RESIDUE = /第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话集]/;

  // 整行被方括号包住的卷标题：`【第五部 红祭司】`。
  // 章标题早就能认 `【第X章 …】`（splitVolChap / headCandidate），卷标题一直没有对应的剥壳：
  // 《诡秘之主》专项里实测 `【第五部 红祭司】` 单独一行时卷名回收不到（卷数章数都对，只是名字空着）。
  // 收得很紧：**整行只有一对【】，里面正好是一条卷标题**；里面夹了别的字
  // （`【第一卷 我们的故事】他在其中`）一律不算 —— 那多半是正文里引用卷名。
  // 第六种写法同理在 volPrefixLike 里已经剥过（那处是「卷名 + 章名同行」）。
  const RE_VOL_WRAPPED = /^【\s*([^【】]{1,26}?)\s*】$/;
  function unwrapVolName(s) {
    const m = RE_VOL_WRAPPED.exec(String(s || '').trim());
    return m ? m[1].trim() : '';
  }

  function volHeadOf(s, loose) {
    if (!s) return '';
    const t = unwrapVolName(s) || s;     // 【第五部 红祭司】→ 第五部 红祭司
    if (t.length > 30) return '';
    if (loose && RE_JI_HEAD.test(t)) return '';           // 「第X集」在宽松模式下是章，不是卷
    if (splitVolChap(t, loose)) return '';                // 卷名 + 章名同行
    if (loose && splitVolChapLoose(t)) return '';
    const m = RE_VOL_HEAD.exec(t) || RE_VOL_ONLY.exec(t) || RE_VOL_PLAIN.exec(t);
    if (!m) return '';
    if (isBogusVolName(t)) return '';        // 作者随笔 / 书名号 / 长句
    if (RE_CHAP_RESIDUE.test(volTail(t))) return '';
    return t.replace(/\s+/g, ' ').trim();
  }
  // 规范化卷名：只留「第X卷 / 卷X / X之卷」前缀本身，用于同名卷去重
  function volKey(name) {
    const m = /^(第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[卷部篇集]|卷\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}|[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}[^\s　]{0,6}之卷)/.exec(name || '');
    return m ? m[1].replace(/\s+/g, '') : (name || '').replace(/\s+/g, '');
  }

  // 卷前缀之后的那一段（去掉「第X卷 / 卷X / X之卷」本身）
  function volTail(name) {
    const s = String(name || '');
    const m = /^(?:第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[卷部篇集]|卷\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}|[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}[^\s　]{0,6}之卷)/.exec(s);
    return (m ? s.slice(m[0].length) : s).replace(/^[\s　:：,，.、·—-]+/, '').trim();
  }

  // 卷标题里不该出现的「作者话」。这类行其实是章节（作者写在卷末的随笔/请假条），
  // 例如诡秘之主的「第一部总结兼请假」「第三部总结和请假」「第六部总结兼请假兼求月票」。
  // 误当卷标题的后果有两层：卷名全变成这些句子，而且整篇感言会被算进下一卷正文。
  const VOL_META = /^(?:总结|小结|请假|感言|单章|公告|通知|说明|汇报|盘点|感谢|答读者|求票|求月票|月票|加更|停更|更新|完本|结束|暂更|休更|上架|推荐|打赏|订阅|新书|本书|剧情|写作|聊聊|随便说)/;
  function isMetaVolName(name) {
    const t = volTail(name);
    if (!t) return false;              // 光秃秃的「第一卷」仍是合法卷标题，只是没名字
    return VOL_META.test(t);
  }

  // 有些行长得像卷标题，其实是正文句子：「第三篇乃是《近期要进行的科考事宜公告》」
  // （实测《1852铁血中华》被它凭空切出一卷）。
  // 判据只抓明显的句子特征，别把「第三卷 我们的故事」这种真卷名误伤：
  //   · 书名号/引号 → 正文
  //   · 长（>8 字）且带「是/为/乃/的/了」 → 正文
  function isProseVolLine(name) {
    const t = volTail(name);
    if (!t) return false;
    if (/[《》「」『』]/.test(t)) return true;
    if (t.length > 8 && /[是为乃的了着在]/.test(t)) return true;
    return false;
  }

  /** 这一行/这个名字不能当卷标题（作者随笔、正文句子） */
  function isBogusVolName(name) {
    return isMetaVolName(name) || isProseVolLine(name) || isPunctVolName(name);
  }

  // 卷名尾巴只剩标点、或以句读收尾的，这行是正文（或标题被拦腰截断），不是卷名。
  // 实测 1544 本里 12 本中招，目录里挂出来的是：
  //   《不当小明星》第二集。／第二部？   《傲剑天穹》第四卷。   《刀碎星河》上卷。
  //   《从斗罗开始打卡》外部。           《大流寇》第十六集团军提督为徐勇；
  //   《从天后演唱会出道》第二集，素，蔬菜；   《德云日记》：／《步步登神》、
  // 这类行留下来，用户点进目录看到的是被切碎的正文，比少切一卷糟糕得多。
  // 只认句读收尾，不收「？」——「第二十卷 后面是谁？」这种真卷名（《地狱公寓》）要留着。
  function isPunctVolName(name) {
    const t = volTail(name);
    if (!t) return /[。！？，；、：]$/.test(String(name || '').trim());
    if (!/[^\s　。！？，；、：·—…]/.test(t)) return true;   // 整段都是标点
    return /[。；：，、]$/.test(t);
  }
  const RE_SPECIAL = /^(楔\s*子|序\s*章|序\s*幕|序\s*言|引\s*子|前\s*言|自\s*序|代\s*序|译者序|编者序|后\s*记|尾\s*声|终\s*章|最\s*终\s*章|收\s*官\s*章[一二三四五六七八九十0-9]{0,2}|大\s*结\s*局|卷首诗|番外[一二三四五六七八九十0-9]*|附录[一二三四五六七八九十0-9]*|完本感言|作者的话|内容简介|跋|序)\s*[:：]?\s*(.*)$/;

  // ---- 2026-12-04 新增：卷前缀变体 + 卷章同行 ----
  // 实测样本里出现的三种此前完全不认的写法（71 本抽样）：
  //   大唐剑歌  `卷一 第1回 雪中遁迹险逃生`      （192 行，整本 0 章）
  //   帝世纪    `五元素之卷 第一章 空桑之岛`     （790 候选全拒）
  //   mm都在天上飞 `第一卷 生当做人杰 第一章 穿越前……`（403 行，只认出 2 章）
  //   不堪抄    `第一集 春之篇·雨呗　第一节　妄言`
  // 做法：把「卷名 + 章名」拆成两段，卷名交给分卷，章名交给分章。
  // 卷名允许：第X卷/部/篇/集、卷X、X之卷（X 前可带修饰词，如「五元素之卷」）
  // 2026-12-06：卷前缀后面除了空格，也允许冒号 —— 实测《蹉跎》整本都是
  //   `第一卷：挣脱桎梏 第一章 虫灾`
  // 冒号不是分隔符时这条规则完全匹配不上，于是每行都被当成纯卷标题，
  // 16,985 行只切出 2 章。加 `[：:]` 之后卷名交给分卷、章名交给分章。
  const RE_VOL_PREFIX = /^(?:第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[卷部篇集]|卷\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}|[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}[^\s　]{0,6}之卷)[\s　：:]+(.*)$/;
  // 英文 Chapter N（大小写不敏感），标题可空
  const RE_EN_CHAPTER = /^(?:chapter|chap\.?)\s*([0-9]{1,4})\s*[:.\-—]?\s*(.*)$/i;

  // ---- 2026-12-06 新增：兜底（宽松）识别 ----
  // 只在「严格规则几乎认不出章」时启用（默认认出的章数 < 5），所以放宽的代价可控。
  // 实测这类书写法（500 本抽样里 1.8%）：
  //   一、灯市 / 壹、顺天丁酉科场案        —— 中文数字 + 顿号（实体书、出版稿最常见）
  //   单独的「一」「二」                    —— 小节号独占一行
  //   Part.1 冷面总监 / BOOK I           —— 英文分部
  //   章一 断肠                           —— 编号字在前（《尘缘》，1544 本里仅此一本）
  // 严格规则只要认出 ≥5 章，这些规则一律不参与，所以不会影响现有 500 本的结果。
  const CN_NUM_CHARS = '一二三四五六七八九十百千零〇两廿卅卌壹贰叁肆伍陆柒捌玖拾佰仟';
  // 编号字在前的写法：`章一 断肠` / `回十二 xxx`。
  // 《尘缘》整本 17,883 行、121 万字全是这个写法，严格规则只认出 2 章（序章 + 一处卷标题）。
  // 只在宽松模式启用，且要求编号后面必须跟标题，正文里「章一」这种开头几乎不存在。
  const RE_LOOSE_ZHANG = new RegExp('^([章回节话])\\s*([' + CN_NUM_CHARS + ']{1,4}|[0-9０-９]{1,4})\\s*(\\S.*)$');
  const RE_LOOSE_DUN = new RegExp(
    '^(?:第\\s*)?([0-9０-９]{1,4}|[' + CN_NUM_CHARS + ']{1,9})\\s*[、.．]\\s*(\\S.*)$'
  );
  // 大写数字 + 空格：`壹　想当清官不容易`（出版稿/实体书排版，用全角空格当顿号）。
  const RE_LOOSE_DAXIE = new RegExp('^([壹贰叁肆伍陆柒捌玖拾佰仟]{1,9})\\s+(\\S.*)$');
  // 小写数字 + 空格：`一 两个警察三十年` `二 报案`。
  // 以前故意不给这个口子（正文里「一 个人」容易撞），但《案藏玄机》（7,907 行只切出 4 章）、
  // 《等风来》（1,761 行 2 章）整本都是这个写法，只能收。收紧三条：序号 1..30、标题 2..24 字、
  // 不像句子；而且只在 loose 模式下走（严格规则认不出章的书才会到这儿），波及面被压在几十本以内。
  const RE_LOOSE_CN_SPACE = new RegExp('^([一二三四五六七八九十]{1,3})\\s+(\\S.{0,23})$');
  // 「第X天 / 第X夜 / 第X日」当章用：余华《第七天》整本就是 7 个裸标题「第一天」…「第七天」，
  // 以前只认「第X夜/幕/折」且必须带标题，这类整本切不开。只认「裸标题」或「第X天 + 分隔符 +
  // 短标题」，正文里的「第二天一早，…」既不是裸标题也没有分隔符，进不来。只在 loose 模式。
  const RE_DAY_HEAD = new RegExp('^第\\s*([一二三四五六七八九十]{1,3}|[0-9]{1,2})\\s*([天夜日])(?:[\\s　:：、]+(\\S.*))?$');
  // 裸编号独占一行（「一」「十二」「壹」）。要求整行只有编号，正文里几乎不可能。
  const RE_LOOSE_BARE = new RegExp('^([' + CN_NUM_CHARS + ']{1,4})$');
  // 英文分部：`Part.1 冷面总监` / `PART 2` / `BOOK I` / `Volume 2`。
  // 注意点号在编号**前面**（Part.1），别写成编号后的分隔符 —— 那样一本都认不出。
  const RE_LOOSE_PART = /^(?:part|book|volume|vol)\.?\s*([0-9]{1,3}|[ivxlcdm]{1,6})\s*[:：.\-—]?\s*(.*)$/i;
  // 间隔点分段：`白骨恸·第一篇·及笄`（《江山策》56 章）—— 卷名·第X篇·章名。只挂 loose。
  const RE_LOOSE_PIAN = /^([^\s·]{1,12})·第\s*([一二三四五六七八九十百]{1,4})篇·(\S{1,24})$/;
  const RE_ROMAN = /^[ivxlcdm]+$/i;
  function roman2num(s) {
    const V = { i: 1, v: 5, x: 10, l: 50, c: 100, d: 500, m: 1000 };
    const t = s.toLowerCase();
    let n = 0;
    for (let i = 0; i < t.length; i++) {
      const a = V[t[i]], b = V[t[i + 1]] || 0;
      n += a < b ? -a : a;
    }
    return n;
  }
  // 宽松标题的公共闸门：短、不像整句。宁可少认，也别把正文段落变成章节。
  function looseTitleOk(t) {
    if (!t) return false;
    if (t.length > 24) return false;
    if (/[。！？；]/.test(t)) return false;
    if (/^[的，,、。：:]/.test(t)) return false;
    return true;
  }

  // ---- 2026-12-07 古籍 / 无编号短标题 兜底（全部只挂 loose）----
  // 史书体例：高帝纪第一 / 宋本纪上第一 / 太祖纪一 / 志八 食货志 /
  //           载记第一 刘元海（子和 刘宣） / 末帝纪上 / 序纪。
  // 核心部分（第一个空格前）匹配体例，后缀是人名/篇名，允许带括号。
  const RE_CLASSIC_CORE = /^(.{0,10}?)(本纪|帝纪|列传|载记|世家|附录|纪|传|志|表|考)([上下中]?)(?:第?([一二三四五六七八九十百千]+))?([上下中]?)$/;
  // 太平广记体例：类目 + 中文数字（神仙一 / 文章三 / 杂录八）。
  const RE_TAIPING = /^(.{2,5}?)([一二三四五六七八九十百]+)$/;
  // 无编号短标题（D-19）：整行不许有任何标点 / 空格 / 数字。
  const D19_PUNCT = /[。！？；，、：…—．,.!?;:"“”‘’「」『』（）()《》〈〉【】〔〕\[\]·\s0-9０-９]/;
  const CLASSIC_PUNCT = /[。！？；，、：…—．,.!?;:"“”‘’「」『』（）()《》〈〉【】]/;

  // 为宽松模式预计算「行上下文」：缩进、前后空行、下一非空行，以及三类兜底规则
  // 的命中表（按行号）。headCandidate 拿到 lctx 后直接查表，避免每行重算全书。
  // 三条规则共同的硬闸门：标题行必须**不缩进**（古籍目录块是全角空格缩进的，
  // 正文标题不缩进 —— 这是区分目录和正文的关键），且下一非空行要么缩进、
  // 要么是长正文（目录里下一条还是短标题，据此排掉整块目录）。
  function buildLooseCtx(lines) {
    const n = lines.length;
    const trims = new Array(n), ind = new Array(n);
    let nonBlank = 0, indented = 0;
    for (let i = 0; i < n; i++) {
      const raw = lines[i];
      const t = raw.trim();
      trims[i] = t;
      const m = /^[\s　]+/.exec(raw);
      ind[i] = m ? m[0].length : 0;
      if (t) { nonBlank++; if (ind[i] > 0) indented++; }
    }
    const indentRate = nonBlank ? indented / nonBlank : 0;
    const nextNB = new Array(n).fill(-1);
    for (let i = n - 2; i >= 0; i--) nextNB[i] = trims[i + 1] ? i + 1 : nextNB[i + 1];
    const hits = new Map();

    const classicCore = (t) => {
      const core = t.split(/[\s　]+/)[0];
      const m = RE_CLASSIC_CORE.exec(core);
      if (!m) return null;
      // 必须有编号或上/中/下；「序纪」是魏书独有的无编号篇，单独放行。
      if (!m[4] && !m[3] && !m[5] && core !== '序纪') return null;
      if (CLASSIC_PUNCT.test(core)) return null;
      return m;
    };
    const nextOk = (i) => {
      const j = nextNB[i];
      // 目录块的特征是「下一条还是体例标题」；正文哪怕以短行（△月掩犯五纬）开头也算正文。
      return j >= 0 && !classicCore(trims[j]);
    };

    // ① 史书体例（汉书/晋书/魏书/南史/旧五代史/金史/明史）
    for (let i = 0; i < n; i++) {
      const t = trims[i];
      if (!t || ind[i] !== 0 || t.length > 60) continue;
      if (isAdLine(t) || isSep(t)) continue;
      const m = classicCore(t);
      if (!m) continue;
      const tail = t.slice(m[0].length).replace(/^[\s　]+/, '');
      if (tail.length > 400 || /[。！？]/.test(tail)) continue;
      if (!nextOk(i)) continue;
      const num = m[4] ? cn2num(m[4]) : null;
      if (num != null && (num < 1 || num > 999)) continue;
      const title = t.replace(/[\s　]+/, ' ');
      hits.set(i, num != null
        ? { num, title, raw: t, kind: 'cn' }
        : { num: null, special: true, kind: 'special', title, raw: t });
    }

    // ② 太平广记：类目 + 编号。人名误判（张元一 / 李八百 / 封抱一）靠
    // 「同一类目至少出现 2 个不同编号」排掉 —— 真类目神仙一..四十反复出现。
    // 只在「全书没有史书体例标题」时启用：否则《魏书》地形志的「领县十三 / 领郡五」
    // 会被当成类目误收（实测多出 287 个假章）。类书与纪传体史书不会混用这两种体例。
    if (hits.size === 0) {
      const catNums = new Map();
      const catLines = [];
      for (let i = 0; i < n; i++) {
        const t = trims[i];
        if (!t || ind[i] !== 0 || t.length > 8) continue;
        if (isAdLine(t) || isSep(t)) continue;
        const m = RE_TAIPING.exec(t);
        if (!m) continue;
        const num = cn2num(m[2]);
        if (num < 1 || num > 999) continue;
        if (!catNums.has(m[1])) catNums.set(m[1], new Set());
        catNums.get(m[1]).add(num);
        catLines.push({ i, t, prefix: m[1], num });
      }
      for (const c of catLines) {
        if (catNums.get(c.prefix).size < 2) continue;
        if (nextNB[c.i] < 0) continue;
        hits.set(c.i, { num: c.num, title: c.t, raw: c.t, kind: 'cn' });
      }
    }

    // ③ D-19 无编号短标题（《带灯》289 个小节只切出 3 章、《百年好合》只有 2 章）。
    // 两种排版形态，都要求「前一行空行 + 短 + 无任何标点 + 下一非空行缩进」：
    //   A 标题不缩进、正文缩进（带灯，缩进率 > 60%）：标题 ≤ 12 字；
    //   B 标题与正文同缩进（百年好合，缩进率 ≥ 90%）：标题 ≤ 8 字。
    // 缩进率居中的书（匆匆那年 / 北京教父，原书真没标题）不启用，避免误伤。
    // 已有规则认得的行（楔子/番外/一、xxx）跳过，走原路。
    if (indentRate > 0.6) {
      for (let i = 0; i < n; i++) {
        const t = trims[i];
        if (!t || hits.has(i)) continue;
        if (isAdLine(t) || isSep(t)) continue;
        if (D19_PUNCT.test(t)) continue;
        if (!CJK.test(t)) continue;                     // 纯符号场景分隔（※※※ / ★★★ 等）不是标题
        if (headCandidate(t, true)) continue;
        if (i > 0 && trims[i - 1]) continue;            // 前一行必须是空行
        const j = nextNB[i];
        if (j < 0 || ind[j] === 0) continue;
        if (ind[i] === 0) {
          if (t.length > 12) continue;
        } else {
          if (indentRate < 0.9 || t.length > 8) continue;
        }
        hits.set(i, { num: null, special: true, kind: 'special', title: t, raw: t });
      }
    }

    // ③c 《末世爱情》型：正文整体不缩进（缩进率 < 10%），但书首有一块**缩进的短标题目录**，
    // 正文里的小标题与目录逐字相同。靠「目录逐字匹配」精确定位，不用宽泛的短行规则
    // （那会把唐诗 / 对话短句全切成章）。目录条目必须稀疏（≤ 非空行 5%），排除诗集目录。
    if (indentRate < 0.1) {
      const head = Math.min(n, 40);
      const toc = new Set();
      let run = 0, maxRun = 0;
      for (let i = 0; i < head; i++) {
        const t = trims[i];
        if (t && ind[i] > 0 && t.length <= 12 && !D19_PUNCT.test(t) && CJK.test(t)) { run++; toc.add(t); if (run > maxRun) maxRun = run; }
        else if (t) run = 0;
      }
      if (maxRun >= 5 && toc.size >= 5 && toc.size <= nonBlank * 0.05) {
        for (let i = 0; i < n; i++) {
          const t = trims[i];
          if (!t || ind[i] !== 0 || hits.has(i) || !toc.has(t)) continue;
          if (isAdLine(t) || isSep(t)) continue;
          if (i > 0 && trims[i - 1]) continue;          // 前一行空行，排掉页眉重复
          const j = nextNB[i];
          if (j < 0 || trims[j].length <= 15) continue; // 后面是长正文
          hits.set(i, { num: null, special: true, kind: 'special', title: t, raw: t });
        }
      }
    }
    return { hits, indentRate };
  }

  // 章名部分：第X章/回/节/话，或裸数字+标题。全角空格也算分隔。
  const RE_CHAP_TAIL = /^(第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话]\s*\S.*|0*\d{1,4}\s*章?\s*\S.*)$/;
  // 在一段文字里找「章名起点」，用于卷名自带标题的情况
  const RE_CHAP_FIND = /(第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话]\s*\S|0*\d{1,4}\s*章?\s*\S)/;

  // 拆解「卷名 + 章名」同行。返回 {vol, chap} 或 null。
  // 原来只认「第X卷(空格)章名」和【第一卷 …】两种写法，
  // 实测一批书因此整本并成一两个巨章（「怒海潜沙 第一章 蛇眉铜鱼」「卷三神之永曜 第221章」
  // 「第一卷身在何处 第一章 两个时间点」「【关内篇】第四百八十九章 暗涌」）。
  // 现在多走一条「按章标记位置切」的路，但前缀必须是**卷名形态**或**全书反复出现**的前缀，
  // 否则「他翻开第二章，看到…」这种正文会被误切（见 volPrefixLike）。
  function splitVolChap(s, loose, volFreq) {
    if (!s || s.length > 60) return null;
    // 【卷名】包裹 + 章名同行（《坏蛋是怎样炼成的Ⅰ》346 章全是 `【第一卷 少年热血】 第1章`）。
    // 章名可能是裸「第1章」（无标题），所以用 headCandidate 校验而不是 RE_CHAP_TAIL。
    const bm = /^【\s*(第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[卷部篇集][^】]{0,20}|卷\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}[^】]{0,20})\s*】\s*(\S.*)$/.exec(s);
    if (bm) {
      const vol = bm[1].trim().replace(/\s+/g, ' ');
      const chap = bm[2].trim();
      if (!isBogusVolName(vol) && headCandidate(chap, loose)) return { vol, chap };
    }
    const m = RE_VOL_PREFIX.exec(s);
    if (m) {
      let rest = m[1].trim();
      if (rest) {
        // 情况 A：卷前缀后直接就是章名（`卷一 第1回 xxx`；宽松模式下的「一、少年如清晨」也走这里）
        // 必须排除 special（尾声/楔子/后记）：「第六卷 尾声」是卷标题 + 卷名，不是「卷六的尾声章」。
        // 不排除的话最后一卷会被并进上一卷（《神国之上》回归 6 卷 → 5 卷）。
        let cA = headCandidate(rest, loose);
        // 卷名后面还挂着一个【卷标题】/【章号】：
        //   `第7卷 【醒掌天下权，醉卧美人膝】 第894章 我现在就想……`
        //   `第1卷 【001】昆神`（《高玩》：【001】本身就是章号，先按原样判，判不过再剥括号）
        if (!cA) {
          const bt = /^【[^】]{1,30}】\s*(\S.*)$/.exec(rest);
          if (bt) { rest = bt[1].trim(); cA = headCandidate(rest, loose); }
        }
        if (cA && cA.kind !== 'special') {
          const volName = s.slice(0, s.length - m[1].trim().length).trim().replace(/\s+/g, ' ');
          return { vol: volName, chap: rest };
        }
        // 情况 B：卷名自带标题，再跟章名（`第一卷 生当做人杰 第一章 穿越前……`）
        const f = RE_CHAP_FIND.exec(rest);
        if (f && f.index > 0) {
          const chap = rest.slice(f.index).trim();
          const volName = s.slice(0, s.length - rest.length + f.index).trim().replace(/[\s　]+/g, ' ');
          // 「第一卷 总结兼请假 第一章 xxx」这种是作者随笔，不是卷名
          if (RE_CHAP_TAIL.test(chap) && !isBogusVolName(volName)) return { vol: volName, chap };
        }
      }
    }
    // 情况 C：章标记出现在行中，前面那截当卷名 —— 只认「卷名形态」或「全书反复出现」的前缀。
    const mk = RE_CHAP_MARK.exec(s);
    if (mk && mk.index > 0) {
      const chap = s.slice(mk.index).trim();
      const pre = s.slice(0, mk.index).trim();
      const cC = chap ? headCandidate(chap, loose) : null;
      const lv = volPrefixLike(pre, volFreq);
      // 靠「反复出现」认出来的裸卷名（lv=2）要多一道闸：标题里不许有句读/叹问。
      // 《傲世九重天》正文「九劫剑第二节，就在这里！」就是被这条挡住的（误切 3 章）。
      // 标准卷名（lv=1，`炎黄之卷 第一百零六章 情难舍，剑难拔`）照旧放行。
      // 标点闸只挡「第X章/节」这类在正文里也会出现的写法；
      // 「第X幕 / 第X夜 / 第X折」是舞台/日式分节单位，正文几乎不会这么写，
      // 标题里带「……」「！」是常态（《异界之无坚不摧》「少女之战第一幕：黑幕老虎机……开动吧！」）。
      const rareUnit = /^第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[幕夜折讲课]/.test(cC ? cC.raw : '');
      if (cC && cC.kind !== 'special' && lv && !(lv === 2 && !rareUnit && /[，。！？；…]/.test(cC.title))) {
        let vol = pre.replace(/\s+/g, ' ');
        const br = /^【\s*([^】]{1,20})\s*】$/.exec(vol);      // 【关内篇】→ 关内篇
        if (br) vol = br[1].trim();
        return { vol, chap };
      }
    }
    return null;
  }

  // 章标记（行内任意位置）：「第X章/回/节/话」
  // 章标记（行内任意位置）。补「幕」：「少女之战第一幕：黑幕老虎机……开动吧！」
  // 这类「篇名 + 第X幕」的写法靠 情况 C 切开（《异界之无坚不摧》官方 422 章、我们只有 408，
  // 差的就是尾巴这 20 多幕）。只加「幕」，不加夜/折 —— 那两个在正文里太常见。
  const RE_CHAP_MARK = /第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[章回节话幕]/;

  // 全书「卷名前缀」频次 + 紧跟的章号序列（只给 情况 C 的裸卷名用）。
  // 一本书只算一次，parse / detectSegments 共用同一份，避免两边切的卷不一致。
  //   nums 用来挡「下午第二节」「他翻开第二章」这类正文：真卷名后面跟的是连续的章号，
  //   正文里同一个前缀后面不会连着 1、2、3。
  function buildVolFreq(lines) {
    const m = new Map();
    if (!lines) return m;
    for (let i = 0; i < lines.length; i++) {
      const s = (lines[i] || '').trim();
      if (!s || s.length > 60) continue;
      const mk = RE_CHAP_MARK.exec(s);
      if (!mk || mk.index === 0) continue;
      const pre = s.slice(0, mk.index).trim().replace(/\s+/g, ' ');
      if (!pre || pre.length > 20 || /[，。！？；：、]/.test(pre.replace(/【[^】]*】/g, ''))) continue;
      const nm = /第\s*([0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9})\s*[章回节话幕]/.exec(s.slice(mk.index));
      const num = nm ? cn2num(nm[1]) : null;
      let e = m.get(pre);
      if (!e) { e = { n: 0, nums: [] }; m.set(pre, e); }
      e.n++;
      if (num != null && e.nums.length < 60) e.nums.push(num);
    }
    return m;
  }

  // 前缀后面是否真的跟着「连号」的章标题（≥3 个，n / n+1 / n+2）
  function volSeqOk(e) {
    if (!e || !e.nums || e.nums.length < 3) return false;
    for (let i = 0; i + 2 < e.nums.length; i++) {
      if (e.nums[i + 1] === e.nums[i] + 1 && e.nums[i + 2] === e.nums[i] + 2) return true;
    }
    return false;
  }

  // 同一份 lines 在 parse / detectSegments 之间会反复进来，频次只扫一次（WeakMap 缓存）
  const VOLFREQ_CACHE = new WeakMap();
  function volFreqOf(lines) {
    if (!lines || typeof lines !== 'object') return null;
    let m = VOLFREQ_CACHE.get(lines);
    if (!m) { m = buildVolFreq(lines); VOLFREQ_CACHE.set(lines, m); }
    return m;
  }

  // ---------------------------------------------------------------- 裸编号「成链」判定
  // 有些书的章号不是 +1 连续：跳号（886 → 907）、甚至乱序（886 → 907 → 908 → 889 → 890…）。
  // 《神秘之旅》446 万字，因为这一条，105 万字并成了一章（占全书 24%）。
  //
  // 判据（三条同时成立才算「可信的章标题行」）：
  //   ① 形态：裸编号 + 空格 + 2~16 字、以汉字开头、不带句读的短标题；
  //   ② 成链：这个编号的**前后两个号**在全书里也各出现过至少一次
  //      （真章号是稠密的 889/890/891；正文里的「800元」「2019 年」是稀疏的，凑不出邻居）；
  //   ③ 标题位：前一行是空行或分隔线，且后面紧跟着正文（下一非空行 > 20 字）。
  // 全书可信行少于 8 条时整条规则不生效（一两个编号列表不值得为它冒险）。
  const NUMTRUST_CACHE = new WeakMap();
  function buildNumTrust(lines) {
    const out = new Set();
    if (!lines || lines.length < 20) return out;
    const cand = [];
    const nums = new Set();
    for (let i = 0; i < lines.length; i++) {
      const s = (lines[i] || '').trim();
      if (!s || s.length > 26) continue;
      const m = /^0*(\d{1,4})[\s　]+(\S.*)$/.exec(s);
      if (!m) continue;
      const n = parseInt(m[1], 10);
      if (!(n >= 1 && n <= 9999)) continue;
      const t = m[2].trim();
      if (t.length < 2 || t.length > 16) continue;
      if (!/[\u4e00-\u9fff]/.test(t.charAt(0))) continue;
      if (/[，。！？；：、,.!?;:…—]/.test(t)) continue;
      if (n >= 1900 && n <= 2100 && t.charAt(0) === '年') continue;
      cand.push({ i, n });
      nums.add(n);
    }
    for (const c of cand) {
      if (!nums.has(c.n - 1) || !nums.has(c.n + 1)) continue;
      const prev = (lines[c.i - 1] || '').trim();
      if (prev && !isSep(prev)) continue;                 // 必须是标题位（前一行空行或分隔线）
      let nx = '';
      for (let j = c.i + 1; j < lines.length && j <= c.i + 3; j++) {
        const t = (lines[j] || '').trim();
        if (t) { nx = t; break; }
      }
      if (nx.length <= 20) continue;                      // 后面得是正文，不是另一个短行
      if (nums.has(parseInt((nx.match(/^0*(\d{1,4})\s/) || [])[1], 10))) continue;
      out.add(c.i);
    }
    return out.size >= 8 ? out : new Set();
  }
  function numTrustOf(lines) {
    if (!lines || typeof lines !== 'object') return null;
    let m = NUMTRUST_CACHE.get(lines);
    if (!m) { m = buildNumTrust(lines); NUMTRUST_CACHE.set(lines, m); }
    return m;
  }

  // 这一截看着像卷名吗？（情况 C 的闸门）
  //   ① 标准卷名前缀：第X卷 / 卷X / X之卷 / 【…】包着 —— 直接认；
  //   ② 裸卷名（`怒海潜沙` `炎黄之卷`）：≤6 个汉字、无标点、不是常用词，
  //      且全书出现 ≥3 次、后面确实跟着连号的章标题。
  // ② 的两道闸是给正文挡的：一次性出现的「他翻开」过不了频次，
  // 「下午第二节 / 下午第三节」过不了常用词表（实测《重生之俗人一枚》就这么误切出 1 章）。
  const VOL_PRE_STOP = new Set(['下午', '上午', '晚上', '今天', '明天', '昨天', '前天', '次日', '当时',
    '此时', '此刻', '现在', '后来', '然后', '于是', '因为', '所以', '但是', '可是', '如果', '虽然',
    '这时', '那时', '同时', '另外', '其中', '这个', '那个', '他们', '我们', '你们', '她们', '自己',
    '这', '那', '他', '她']);
  function volPrefixLike(pre, volFreq) {
    const s = (pre || '').trim();
    if (!s || s.length > 20) return false;
    const core = /^【\s*[^】]{1,20}\s*】$/.test(s) ? s.replace(/^【\s*|\s*】$/g, '') : s;
    if (/^(?:第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[卷部篇集]|卷\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9})/.test(core)) return 1;
    if (/之卷$|卷$/.test(core) && core.length <= 10 && /[\u4e00-\u9fff]/.test(core)) return 1;
    if (/【\s*[^】]{1,20}\s*】/.test(s)) return 1;
    if (s.length > 6 || /[^\u4e00-\u9fff]/.test(s)) return 0;
    if (VOL_PRE_STOP.has(s)) return 0;
    if (/[的了是在有和与就都也又很把被让给对从向]$/.test(s)) return 0;
    const e = volFreq && volFreq.get(s);
    return (e && e.n >= 3 && volSeqOk(e)) ? 2 : 0;
  }

  // 标题不能以这些符号开头（多半是正文/表格残片）
  const BAD_TITLE_START = new Set(
    ('、，。；：！？)）】」’”"\'·-+…％%').split('')
  );
  // 只有「纯数量词」才当正文：「500万元」「3个月」「12号」这类。
  // 2026-12-06：以前把「万/亿/元/个…」直接列为标题禁用首字，
  // 于是「1321 万事俱备（4K）」被拒 —— 更糟的是它后面所有裸数字标题
  // 因为接不上号一起被拒（第三卷 114/262，全书 1320/1468）。
  // 现在只拒「整段就是个数量」的标题，不拒以这些字打头的正常词。
  const QUANTITY_ONLY = /^(?:[0-9０-９]+(?:\.[0-9]+)?\s*)?[万亿千百十]*(?:个月|公里|元|块|倍|岁|吨|斤|克|号|个|天|年|月|日|米)$/;
  const CJK = /[\u4e00-\u9fff]/;

  // ---------------------------------------------------------------- 广告规则
  // 2026-12-08：从「十几条硬编码正则」改成「数据表 + 结构判定」。
  // 站点 7 家 → 90+，话术 10 条 → 60+，数据全在 ad-sites.js（改表不改逻辑）。
  //
  // 判定原则（宁可少删，不可错删 —— 丢字是静默的）：
  //   ① 整行网址 / 裸域名
  //   ② 整行章末标记（带括号的收得宽，不带括号的只认「本章未完」这一类）
  //   ③ 整行 = 站名（+ 可选后缀），或 站名 + 域名
  //   ④ 短行含强广告话术，且不像一句话（结尾无句末标点、无引号书名号）
  //   ⑤ 同书内重复 ≥3 次的短水印行
  // 正文里「提到」站名/网址不受影响 —— 所有判据都要求整行结构或短行模式。
  const ADS = (function () {
    if (typeof module !== 'undefined' && module.exports && typeof require === 'function') {
      try { return require('./ad-sites.js'); } catch (e) { /* 单文件运行，走兜底 */ }
    }
    return (root && root.AdSites) || null;
  })();

  // 兜底：ad-sites.js 没加载时至少保住原来那七家，规则不至于全废
  const AD_FALLBACK = {
    NAMES: ['顶点小说', '精华书阁', '笔趣阁', '新笔趣阁', '言情小说吧', '零点看书', '看书堂'],
    AMBIG: [],
    SUFFIX: ['小说网', '中文网', '网', '手机版', '手机阅读', '阅读'],
    PHRS: ['下载爱阅', '为您提供大神', '请退出转码页面', '请记住本书首发', '请记住本站',
      '本站域名', '本站地址', '最新网址', '手机用户请浏览', '手机版阅读', '收藏本站',
      '请收藏本站', '点此举报', '最快更新最新章节'],
    WEAK_PHRS: ['加入书签', '一秒记住', '记住本站', '书友群', '本书由', '本作品由', '整理上传',
      '返回目录', '请翻页', '章节错误', '更新最快', '最快更新', '防丢失'],
    LOOSE_PHRS: [],
    DOMAINS: ['biquge', 'xbiquge', 'dingdian', 'shuquge', 'b520'],
    TAILS: ['请记住本书首发域名[:：]?\\s*(?:[a-z0-9-]{1,63}\\.)+[a-z]{2,6}\\S*',
      '一秒记住\\s*(?:本站地址)?[:：]?\\s*(?:[a-z0-9-]{1,63}\\.)+[a-z]{2,6}\\S*',
      '手机用户请浏览\\s*\\S*?\\s*阅读[，,]?\\s*更?优质的阅读体验[。.]?',
      '本章未完[，,]?\\s*(?:请翻页|点击下一页继续阅读|请点击下一页)'],
    ENDMARKS: ['本章未完', '本章完', '本章已完'],
    ENDMARKS_BARE: ['本章未完', '本章完', '本章已完'],
    ENDFRAG: ['本章未完'],
    SOFT: ['求月票', '求推荐票', '打赏', '作者的话'],
  };
  const AD = (ADS && ADS.NAMES && ADS.NAMES.length) ? ADS : AD_FALLBACK;

  const reEsc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const reAlt = (arr) => arr.map(reEsc).join('|');
  const byLenDesc = (a, b) => b.length - a.length;

  // ---------------------------------------------------- 用户自定义词表
  // extra：额外的强广告话术（每条 2~30 字）。只认两种形态 ——「整行就是它」或
  //        「贴在行首 + 不像一句话 + 与水印特征同现」，同样受句末标点 / 分句护栏约束，
  //        不做模糊判定。用户自己填的词，粗筛 AD_MAYBE 认不出来，所以单独判。
  // allow：整行原文白名单（trim 后精确匹配）。命中就永不当广告，段尾残片也不剥。
  const USER_CFG = { extra: [], allow: new Set() };
  let RE_EXTRA = null, RE_EXTRA_FULL = null;
  function setAdConfig(cfg) {
    cfg = cfg || {};
    const extra = (Array.isArray(cfg.extra) ? cfg.extra : [])
      .map((x) => String(x == null ? '' : x).trim())
      .filter((x) => x.length >= 2 && x.length <= 30);
    USER_CFG.extra = Array.from(new Set(extra)).slice(0, 500);
    const allow = (Array.isArray(cfg.allow) ? cfg.allow : [])
      .map((x) => String(x == null ? '' : x).trim())
      .filter((x) => x && x.length <= 200);
    USER_CFG.allow = new Set(allow.slice(0, 2000));
    RE_EXTRA = USER_CFG.extra.length ? new RegExp(reAlt(USER_CFG.extra), 'i') : null;
    RE_EXTRA_FULL = USER_CFG.extra.length ? new RegExp(
      '^(?:' + reAlt(USER_CFG.extra) + ')[，,、。.！!：:；;]?' +
      '(?:[【（(][^】）)]{0,12}[】）)])?$') : null;
    return getAdConfig();
  }
  function getAdConfig() {
    return { extra: USER_CFG.extra.slice(), allow: Array.from(USER_CFG.allow) };
  }

  const RE_SITE_SUFFIX = AD.SUFFIX.slice().sort(byLenDesc).map(reEsc).join('|');

  // 整行 = 站名（+ 可选后缀）
  const RE_SITE = new RegExp('^(?:' + reAlt(AD.NAMES) + ')(?:' + RE_SITE_SUFFIX + ')?$');

  // 顶级域白名单：站名 + 域名、整行网址、强水印域名判定共用一份。
  // 2026-12-12 补了一批常见水印域名（.top / .club / .vip 等）；它们只在「整行网址」「站名 + 域名」
  // 和带护栏的「话术 + 域名」里生效，不会因为句子里出现个把域名就删。
  const TLD = 'com|net|cc|la|info|org|cn|me|tv|xyz|co|so|io' +
    '|top|club|vip|app|site|online|store|book|wang|xin|ren|icu|link|pro|mobi';

  // 站名 + 域名：「笔趣阁 www.biquge.co」「顶点小说网：m.dingdian.net」
  const RE_SITE_URL = new RegExp(
    '^(?:' + reAlt(AD.NAMES) + ')(?:' + RE_SITE_SUFFIX + ')?\\s*[·\\-—:：,，]?\\s*' +
    '(?:https?:\\/\\/|www\\.|m\\.|(?:[a-z0-9-]{1,63}\\.)+(?:' + TLD + '))\\S*$',
    'i');

  // 歧义短名（掌阅 / 得书 / 书友吧 …）：整行出现可能是正文，见 ad-sites.js 的 AMBIG。
  // 只认「带后缀」和「带域名」两种形态；「整行就是它」要靠同书重复 ≥3 次。
  const AMBIG = (AD.AMBIG && AD.AMBIG.length) ? AD.AMBIG : [];
  const RE_AMBIG_SUFFIX = AMBIG.length
    ? new RegExp('^(?:' + reAlt(AMBIG) + ')(?:' + RE_SITE_SUFFIX + ')+$') : null;
  const RE_AMBIG_URL = AMBIG.length
    ? new RegExp('^(?:' + reAlt(AMBIG) + ')(?:' + RE_SITE_SUFFIX + ')?\\s*[·\\-—:：,，]?\\s*' +
      '(?:https?:\\/\\/|www\\.|m\\.|(?:[a-z0-9-]{1,63}\\.)+(?:' + TLD + '))\\S*$', 'i') : null;
  const RE_AMBIG_PLAIN = AMBIG.length
    ? new RegExp('^(?:' + reAlt(AMBIG) + ')$') : null;

  // 原先这里有一条 RE_SITE_HEAD_URL：行首站名 + 40 字自由文本 + 域名。
  // 2026-12-08 早前都指出它把正文当广告：
  //   「顶点小说网的网址是 www.dingdian.net，他记下了」
  //   「笔趣阁的网址是www.biquge.co」
  // 而且它比 RE_SITE_URL 只多出「中间可以夹自由文本」这一点，真水印用不上。
  // 直接删掉，不留「收紧到 N 字」的版本 —— 只要还存在「自由文本」这个口子，
  // 就永远要回答「夹多少字算正文」，这个答案谁都给不准。

  // 整行网址 / 裸域名（允许多级子域：m.biquge.co、a.b.c.com）
  const RE_URL_LINE = new RegExp(
    '^(?:https?:\\/\\/|www\\.|m\\.)[^\\s]{3,}$' +
    '|^(?:[a-z0-9-]{1,63}\\.)+(?:' + TLD + ')(?:\\/\\S*)?$', 'i');

  // 整行章末标记：带括号的宽，不带括号的只认 ENDMARKS_BARE
  // 括号后面允许挂一个多余标点 —— 抓站时常见「(本章完).」这种残片。
  // 只允许**一个**，且要求这之后就是行尾：「（本章完）他说」不会被误判。
  const RE_END_PAREN = new RegExp(
    '^\\s*[（(【\\[]\\s*(?:' + reAlt(AD.ENDMARKS) + ')\\s*[，,、！!。.]?\\s*' +
    '(?:请翻页|请点击下一页继续阅读|点击下一页继续阅读|请点击下一页)\\s*[）)】\\]][。.，,！!]?\\s*$');
  const RE_END_BARE = new RegExp(
    '^\\s*(?:' + reAlt(AD.ENDMARKS_BARE) + ')\\s*[，,]?\\s*' +
    '(?:请翻页|点击下一页继续阅读|请点击下一页)\\s*[！!。.]?\\s*$');

  // 段落**里面**的截断残片：只剥 ENDFRAG（本章未完），正文一个字不动。
  // 不能把 ENDMARKS 整张表拿来用 —— 「他转身就走（本章完）」里的（本章完）
  // 是章末标记，旧版保留，剥掉就是改了原文。
  // 剥的时候要求**前面还有字**：「（本章未完）他转身就走」是行首残片，
  // 剥掉就等于改了这句话的开头，所以行首命中不剥（D12）。
  const RE_FRAG = AD.ENDFRAG || ['本章未完'];
  const MARK = new RegExp(
    '[（(【\\[]\\s*(?:' + reAlt(RE_FRAG) + ')\\s*[，,、！!。.]?\\s*' +
    '(?:请翻页|点击下一页继续阅读|请点击下一页)?\\s*[）)】\\]]' +
    '|(?:本章未完)[，,]?\\s*(?:请翻页|点击下一页继续阅读|请点击下一页)', 'g');

  // 强广告话术（长、特异：「请记住本书首发」「本站域名」这类，正文里不会自然成句）
  const RE_PHRASE = new RegExp(reAlt(AD.PHRS), 'i');
  // 强话术的「整行形态」：允许尾随一个标点，或一个括号注释（「一秒记住【顶点小说】」）
  const RE_PHRASE_FULL = new RegExp(
    '^(?:' + reAlt(AD.PHRS) + ')[，,、。.！!：:；;]?' +
    '(?:[【（(][^】）)]{0,12}[】）)])?$');
  // 弱话术（「书友群」「本书由」这类正常中文词）：只认整行 / 同现水印特征
  const WEAK = (AD.WEAK_PHRS && AD.WEAK_PHRS.length) ? AD.WEAK_PHRS : [];
  const RE_WEAK = WEAK.length ? new RegExp(reAlt(WEAK), 'i') : null;
  const RE_WEAK_FULL = WEAK.length
    ? new RegExp('^(?:' + reAlt(WEAK) + ')[，,、。.！!：:；;]?' +
      '(?:[【（(][^】）)]{0,12}[】）)])?$') : null;
  // 「一段里命中几个话术」用 —— 命中 ≥2 个基本只能是水印拼行。
  // **按不重叠方式数**：`请记住本书首发` 和 `首发域名` 是套在一起的同一个词串，
  // 数成 2 个就会把「请记住本书首发域名这事很重要」这种正文判成水印。
  const NAV = (AD.NAV_PHRS && AD.NAV_PHRS.length) ? AD.NAV_PHRS : [];
  const ALL_PHRS = AD.PHRS.concat(WEAK, NAV).filter((w) => w && w.length >= 2)
    .sort((a, b) => b.length - a.length);
  function countPhraseHits(s) {
    let n = 0, i = 0;
    while (i < s.length) {
      let best = -1, bestPos = -1;
      for (const p of ALL_PHRS) {
        const at = s.indexOf(p, i);
        if (at >= 0 && (bestPos < 0 || at < bestPos)) { bestPos = at; best = p.length; }
      }
      if (bestPos < 0) break;
      n++; i = bestPos + best;      // 跳过这段，防止嵌套重复计数
    }
    return n;
  }
  // 拆字水印：**整行锚定**。不锚定的话「他说：最 新 小 说 都 是 骗 人 的」会被删。
  const RE_PHRASE_LOOSE = (AD.LOOSE_PHRS && AD.LOOSE_PHRS.length)
    ? new RegExp('^(?:' + AD.LOOSE_PHRS.join('|') + ')$', 'i') : null;

  // 「最新网址」：只在「后面空着」或「后面是域名」时才算广告。
  // 放进 PHRS 的话，「最新网址：这个说法很有意思。」会被整行删掉
  // （S3-0059）—— 它跟「本站域名」不一样，后面接正常句子太自然了。
  const RE_NEW_URL = new RegExp(
    '^(?:最新网址|最新地址|最新域名)\\s*[:：]?\\s*' +
    '(?:(?:[a-z0-9-]{1,63}\\.)+[a-z]{2,6}\\S*)?$', 'i');

  // 段尾残片（只删尾巴，不整行删）
  // 捕获前导句号、替换时补回去 —— 否则「他转身就走。天才一秒记住…」会被删成「他转身就走」
  const AD_TAIL = new RegExp('([。.]?)\\s*(?:' + AD.TAILS.join('|') + ')\\s*$');

  // 「重复行」判据的提示词：只认站点 / 网址 / 收藏类。
  // 故意不含求票词 —— 「求月票」这类在正文对话里也可能出现。
  // 注意：这里**不能**用整张 PHRS —— 「书友群」「打赏」这类词正文里也有，
  // 一旦靠「重复 ≥3 次」判广告，就会静默删掉正常句子（实测《蜀山镇世地仙》的
  // 「注意：在兑奖前请勿把中奖票根分享至书友群或书友圈中」被误删过一次）。
  const AD_HINT = new RegExp(
    reAlt(AD.NAMES) + '|' + reAlt(AD.AMBIG || []) + '|' + reAlt(AD.DOMAINS) +
    '|一秒记住|加入书签|本站|本站域名|本站网址|本站地址|请收藏本站|收藏本站|首发域名|' +
    '手机版阅读|手机用户请|更新最快|请记住本书|为您提供大神|网站即将关闭|下载爱阅|转载作品', 'i');

  // 社交账号水印：「QQ：123456789」「微信：abc12345」「关注公众号：读书小站」。
  // 整行锚定 + 账号形态（4–20 位字母数字，或 2–8 个汉字）+ 不带句读引号 ——
  // 「微信公众号上有人留言说……」「他关注公众号：读书小站」是正文。
  const RE_SOCIAL = /^(?:QQ|qq|微信|公众号|微信公众号|关注公众号|书友群|读者群|交流群|客服QQ|客服微信)\s*[：:]\s*(?:[A-Za-z0-9_-]{4,20}|[一-龥]{2,8})\s*$/;
  // 通用推广句 + 域名：「更多精彩小说尽在www.abc.top」「看最新章节就上www.abc.com」。
  // 带句末标点的是正文（「更多精彩小说尽在www.abc.com，他记下了。」）。
  const RE_PROMO = /(?:更多(?:精彩)?小说|最新章节|全文阅读|全本小说|免费小说|无弹窗小说).{0,6}?(?:尽在|请访问|就上|请上|请登录|请搜索|请认准)\s*(?:www\.|https?:\/\/)?[a-z0-9][a-z0-9-]*(?:\.[a-z0-9-]+)+/i;

  // 极短行里的水印：≤12 字还带这些字样，不可能是正文。
  // 只收「秒记住」这一族 —— 它前面永远带数字或站名前缀，正文里不会这么写。
  //
  // **不能收「本章未完」「本章完」「本站地址」这类**：它们常贴在正文屁股后面，
  // 判「含这个词」就会把正文一起吃掉。实测抓到 3 条：
  //   「那一颗…(本章未完！)」「嫉妒，(本章未完！)」「。(本章未完！)」
  // 章末标记有专门锚定的 RE_END_PAREN / RE_END_BARE 管，不用在这条兜。
  const RE_TINY_WM = /[0-9]秒记住|秒记住[顶精笔]/;
  // 「秒记住」后面必须是水印形态才算：行尾 / 方括号站名 / 已知站名 / 域名 / 「本站·网址·域名」这类水印词。
  // 「3秒记住这个公式」「10秒记住这段话」「3秒记住！」都是正文，不能删。
  const RE_TINY_TAIL = /^(?:$|[（(【\[]|(?:www\.|https?:\/\/)?[a-z0-9][a-z0-9\-]*(?:\.[a-z0-9\-]+)+|本站(?:地址|网址|域名)?|网址|域名)/i;

  // 无条件强词：这串字出现在一整行里就绝不可能是正文（带标点也删）
  const RE_AD_STRONG = /请退出转码页面/;
  // 「下载爱阅」「为您提供大神」只认水印形态：整行就是它，后面最多带 app 名 / 括号 / 网址 /「阅读最新章节」这类尾巴，
  // 行里不许有句读和引号 ——「“你下载爱阅app了吗？”他问。」「他在应用商店下载爱阅app，准备看小说。」都是正文。
  const RE_AD_APP = /下载爱阅|为您提供大神/;
  const RE_APP_READ = /(?:阅读|查看|畅读)(?:最新|全文|精彩)|最新章节|章节内容/;
  const RE_AD_FAMILY = /下载爱阅|为您提供大神|网站即将关闭|请退出转码页面/g;
  const countFamily = (t) => { const m = t.match(RE_AD_FAMILY); return m ? new Set(m).size : 0; };
  const RE_AD_APP_WM = new RegExp(
    '^(?:下载爱阅|为您提供大神)' +
    '(?:\\s*(?:app|APP|小说|阅读|客户端|电子书))?' +
    '(?:\\s*[（(【\\[][^）)】\\]]{0,16}[）)】\\]])?' +
    '(?:\\s*(?:阅读|查看|畅读)?(?:最新章节|全文|全书))?' +
    '(?:\\s*(?:https?:\\/\\/|www\\.)?[a-z0-9][a-z0-9\\-]*(?:\\.[a-z0-9\\-]+)+(?:\\/[^\\s]*)?)?' +
    '\\s*$', 'i');
  // 半强词：本身也可能是正常句子，要求整行不带句末标点才算。
  // 「这个网站即将关闭了。」「他换源 app 之后终于能看了。」都是正文
  //（B 组）；而「我们班的网站即将关闭很热闹」没有标点，是水印。
  const RE_AD_HALF = /网站即将关闭|换源\s*app/;
  // 半强词后面必须是水印形态：没有尾巴 / 网址 / 站名 / 方括号 /「请记住·本站·网址·域名·最新章节」这类水印词。
  // 「换源 app 之后」「我们班的网站即将关闭很热闹」是正文；「网站即将关闭，请记住本站网址」是水印。
  const RE_HALF_TAIL = /^(?:[\s，,：:；;]*$|[\s，,：:；;]*(?:[（(【\[]|(?:https?:\/\/|www\.)?[a-z0-9][a-z0-9\-]*(?:\.[a-z0-9\-]+)+|请记住|本站|网址|域名|最新章节|多个站点|同时查看|阅读))/i;
  // 半强词 + 「同时查看多个站点」这类导航话：带句号也删。
  // 「换源app, 同时查看本书在多个站点的最新章节。】」是真实水印（重塑千禧年代 5 行），
  // 但它带着句号和一个收尾括号，靠「无句末标点」那条走不到。
  const RE_AD_NAV = /换源\s*app[^。！？]{0,40}(?:多个站点|同时查看)/;
  // 「本书由某某整理上传」：整行都是这个句式。
  // 「由」后面出现人称代词就是叙述（「本书由他一个人写成」「本作品由他改编成剧本」），
  // 一律不算 —— 这是 S3 抓出来的那一类。
  const RE_SRC_LINE =
    /^(?:本书|本作品|本文|此文|该书|全集|全本)由[^，。！？他她我你您它]{0,10}?(?:整理|制作|上传|提供|收集|扫校)[~～。.\s]*$/;
  // 句末标点（含引号收尾）：出现就说明这是一句话，不是水印
  const SENT_END = /[。！？…”"』」]/;
  // 括号注释（「【顶点小说】」「（本站）」）：结构化水印特征之一
  const RE_BRACKET = /[【（(][^）)】]{0,16}[）)】]/;
  // 叙述句特征：人称代词 + 说/读/看/写这类动词，或「这句话 / 这段话」这类回指。
  // 「他读到请记住本书首发域名www.abc.com这句话。」是正文，不是水印。
  const RE_NARRATIVE = /[他她我你它咱][^，。！？]{0,8}(?:读到|看到|听见|听说|说|问|道|写|找|想|知道|发现|记得|忘了)|这句话|这段话|这话|那句话/;
  // 推广短语分句：「更多精彩小说」「温馨提示」这种只有话术、没有水印字样也没有域名的短分句
  const RE_GLUE = /^(?:更多|最新|精彩|小说|章节|请|访问|尽在|就上|看|手机|电脑|用户|阅读|浏览|本站|地址|网址|域名|温馨提示|提示|注意|支持|收藏|推荐|订阅|打赏|月票|谢谢|感谢|欢迎|大家|各位|读者|朋友|书友|喜欢|记得|别忘|多多|认准|记住|登录|搜索|打开|输入|浏览器|的|在|上|和|与|或|\s)+$/;
  const isWmClause = (c) => {
    const x = c.trim();
    return !x || RE_WM_WORD.test(x) || RE_PHRASE.test(x) || (RE_WEAK && RE_WEAK.test(x)) ||
      RE_DOT_DOMAIN.test(x) || RE_SITE.test(x) || (RE_EXTRA && RE_EXTRA.test(x)) ||
      (x.length <= 14 && RE_GLUE.test(x));
  };
  /** 强水印组合：水印字样 + 域名同现，且整行没有叙述句特征、每个分句都是水印或推广短语 */
  const wmCombo = (t) => t.length <= 90 && RE_WM_WORD.test(t) && RE_DOT_DOMAIN.test(t) &&
    !RE_NARRATIVE.test(t) && t.split(/[，,；;。！？]/).every(isWmClause);
  /** 用户自定义广告词：整行形态，或「行首 + 不像一句话 + 后面只跟水印特征」 */
  const extraHit = (t) => {
    if (!RE_EXTRA || t.length > 60) return false;
    if (RE_EXTRA_FULL.test(t)) return true;                 // 整行就是它（可带一个标点或括号注释）
    const core = t.replace(/^[@＠※★☆。.、,，『』「」【】［］\s]+/, '').replace(/[。！？…\s]+$/, '');
    if (core.search(RE_EXTRA) !== 0) return false;          // 只认贴在行首的
    if (SENT_END.test(core)) return false;                  // 带句末标点 = 一句话，是正文
    if (!t.split(/[，,；;。！？]/).every(isWmClause)) return false;
    // 去掉这个词之后剩下的字也得是水印 / 推广短语 ——「某某书坊今天很热闹」这种正文不删
    const rest = core.replace(RE_EXTRA, '').trim();
    if (rest && !isWmClause(rest)) return false;
    return RE_DOT_DOMAIN.test(t) || RE_SITE.test(t) || RE_BRACKET.test(t) || !rest;
  };

  // 行首站名 + 紧跟标点：「@精华书阁：。民国奇人：」这种水印残片。
  // 要求后面就是标点，所以「顶点在这本书里」这类正文不会被删。
  const RE_SITE_PREFIX = new RegExp(
    '^(?:' + reAlt(AD.NAMES) + ')(?:' + RE_SITE_SUFFIX + ')?\\s*[：:·\\-—]');

  // 只提示不删（求票 / 作者的话）
  const SOFT_RE = new RegExp(reAlt(AD.SOFT), 'i');

  // 强水印组合：真实水印常是两个短句拼一行（中间还有句号），普通「短行 + 无标点」
  // 判定会被标点挡掉，所以单独给一条：**行里有强水印字样 + 行里有域名**才算。
  // 缺一个条件就不删 —— 「他打开 www.biquge.co 看了看」没有水印字样，留着。
  const RE_WM_WORD = new RegExp(
    '(?:首发域名|手机版阅读网址|手机版网址|手机阅读网址|一秒记住|请记住本站|本站域名|' +
    '加入书签|请收藏本站|手机用户请|最新章节请|为您提供大神|本书由)', 'i');
  const RE_DOT_DOMAIN = new RegExp('[a-z0-9-]{1,}\\.(?:' + TLD + ')\\b', 'i');

  // 便宜的粗筛：不含「任一站名/话术/章末标记的首字」也不含网址特征的行，直接过。
  // 首字集合是从数据表生成的 —— 加一家站，粗筛自动跟着扩，不用手改。
  const MAYBE_CHARS = (function () {
    const set = new Set();
    for (const arr of [AD.NAMES, AD.AMBIG || [], AD.PHRS, AD.WEAK_PHRS || [], AD.NAV_PHRS || [],
      AD.ENDMARKS, AD.ENDMARKS_BARE]) {
      for (const w of arr) if (w && w.length) set.add(w[0]);
    }
    return Array.from(set).join('').replace(/[\\\]^-]/g, '\\$&');
  })();
  const AD_MAYBE = new RegExp(
    '[' + MAYBE_CHARS + ']|https?:\\/\\/|www\\.|[a-z0-9-]{1,}\\.[a-z]{2,6}\\b', 'i');

  // 起点 / 知轩导出 TXT 的逐章元信息戳：`更新时间2013-8-16 10:53:21  字数：908`
  // 只认「日期 + 字数」这个完整形态，别的句子撞不上。
  const RE_STAMP = /^更新时间\s*[:：]?\s*\d{4}[-/.]\d{1,2}[-/.]\d{1,2}[^\n]{0,20}?字数\s*[:：]\s*\d+\s*$/;

  // 全书行频次：只统计「可能像广告」的短行，Map 规模很小
  function buildAdFreq(lines) {
    const m = new Map();
    for (let i = 0; i < lines.length; i++) {
      const t = lines[i].trim();
      if (!t || t.length > 60 || !AD_MAYBE.test(t)) continue;
      m.set(t, (m.get(t) || 0) + 1);
    }
    return m;
  }

  /**
   * 一行是不是广告、命中的是哪条规则。
   * 返回规则名（面板「命中规则」一栏显示用），不是广告返回 null。
   * @param {string} s 已 trim 的行
   * @param {Map<string,number>} [freq] 全书行频次（buildAdFreq），用于「重复水印」判据
   */
  function adRuleOf(s, freq) {
    if (!s) return null;
    const t = s.trim();
    if (!t) return null;
    // 用户白名单：整行原文精确匹配，永不当广告
    if (USER_CFG.allow.size && USER_CFG.allow.has(t)) return null;
    if (RE_AD_CHAPTER_TITLE.test(t)) return '广告章节标题';
    // 广告行几乎都在 50 字以内（最长那句「请记住本书首发域名…」也就 40 出头）。
    // 61–90 字只认「水印字样 + 域名同现」这一种（真实水印常两句拼一行），其余一律不是广告。
    if (t.length > 60) return wmCombo(t) ? '水印字样 + 域名' : null;
    // 站点导出带的「更新时间 + 字数」戳：
    //   `更新时间2013-8-16 10:53:21  字数：908`
    // 起点/知轩导出的 TXT 每章顶上一行，纯元信息、正文里不可能成句。
    // 放在 AD_MAYBE 粗筛之前：它不以水印词开头，粗筛认不出来。
    if (RE_STAMP.test(t)) return '更新时间 + 字数戳';
    // 社交账号：放在粗筛之前 ——「QQ：123456789」既没有站名也没有域名，粗筛认不出来
    if (t.length <= 30 && RE_SOCIAL.test(t)) return '社交账号';
    // 用户自定义广告词：粗筛认不出用户自己填的词，所以同样放在它前面
    if (extraHit(t)) return '自定义广告词';
    if (!AD_MAYBE.test(t)) return null;

    // 「看《书名》最快更新请浏览器输入…查看」：域名常被摘要成 -M..COM-，靠词语认
    if (t.length <= 60 && /最快更新请浏览器输入/.test(t)) return '浏览器输入网址';
    if (t.length <= 60 && RE_AD_STRONG.test(t)) return '转码页面提示';
    if (t.length <= 60 && RE_AD_APP.test(t) && RE_AD_APP_WM.test(t)) return '下载 App 水印';
    // 「下载爱阅 + 阅读最新内容 / 最新章节」这类整句水印（网页版章节内容慢，请下载爱阅app阅读最新内容）：
    // 不带引号、没有叙述句特征才算；「他在应用商店下载爱阅app，准备看小说。」是正文。
    if (t.length <= 60 && RE_AD_APP.test(t) && RE_APP_READ.test(t) &&
      !RE_NARRATIVE.test(t) && !/[“”"「」『』]/.test(t)) return '下载 App 水印';
    // 同一行里出现两个以上「下载爱阅 / 为您提供大神 / 网站即将关闭 / 请退出转码页面」——
    // 单个可能是正文（「他换源 app 之后下载爱阅app，准备看小说」也只有下载爱阅一个），两个以上只可能是水印拼行。
    if (t.length <= 60 && countFamily(t) >= 2 && !/[“”"「」『』]/.test(t)) return '多条水印拼行';
    // 半强词：带句末标点就是一句话，不删
    if (t.length <= 60 && !SENT_END.test(t) && RE_AD_HALF.test(t)) {
      const hm = RE_AD_HALF.exec(t);
      const tail = t.slice(hm.index + hm[0].length);
      if ((/[^\s，,：:；;]/.test(tail) ? (RE_HALF_TAIL.test(tail) || RE_SITE.test(tail) ||
        (RE_AMBIG_SUFFIX && RE_AMBIG_SUFFIX.test(tail))) : ((freq && freq.get(t) || 0) >= 2))) return '半强词水印';
    }
    if (t.length <= 60 && RE_AD_NAV.test(t)) return '换源导航话术';
    if (t.length <= 12 && RE_TINY_WM.test(t)) {
      const tail = t.slice(t.indexOf('秒记住') + 3);
      const tail2 = tail.replace(/[\s：:。.，,；;！!？?、~～]+$/, '');   // 「1秒记住顶点：。」尾巴上挂着标点
      if (tail === '' || (tail2 && (RE_TINY_TAIL.test(tail2) || RE_SITE.test(tail2) ||
        (RE_AMBIG_SUFFIX && RE_AMBIG_SUFFIX.test(tail2)) ||
        (RE_AMBIG_PLAIN && RE_AMBIG_PLAIN.test(tail2)) ||
        // 「1秒记住顶点：。」—— 站名表里没有的站名，靠「站名 + 冒号」这个形态认
        (/[：:]/.test(tail) && /^[一-龥A-Za-z0-9]{2,6}$/.test(tail2))))) return '秒记住水印';
    }
    // 「本书由某某整理上传」整行句式（由后面不能是人称代词）
    if (RE_SRC_LINE.test(t)) return '整理上传声明';

    if (RE_URL_LINE.test(t)) return '整行网址';
    if (RE_NEW_URL.test(t)) return '最新网址';
    // 推广句 + 域名（整行不带句末标点、没有叙述句特征）
    if (t.length <= 60 && RE_PROMO.test(t) && !SENT_END.test(t) && !RE_NARRATIVE.test(t)) return '推广句 + 域名';

    // 前导符号先剥掉再判。「@精华书阁」「『』 ，最快更新…」这类水印常挂符号。
    // **不剥书名号《》** —— 「《无弹窗小说网》」是提到书/站，不是水印。
    const core = t.replace(/^[@＠※★☆。.、,，『』「」【】［］\s]+/, '');
    const core2 = core.replace(/[】］」』\s]+$/, '');
    const coreNoEnd = core.replace(/[。！？…\s]+$/, '');

    if (RE_END_PAREN.test(t) || (core !== t && RE_END_PAREN.test(core))) return '章末标记';
    if (RE_SITE.test(core2) || RE_SITE_URL.test(core2)) return '站名';
    // 整行就是一个方括号块，块里「话术 + 域名」同现：【…老书虫都在用的换源App，huanyuanapp.com】
    if (/^[【（(][^】）)]{4,58}[】）)]$/.test(t) && RE_DOT_DOMAIN.test(t) &&
      (RE_PHRASE.test(t) || (RE_WEAK && RE_WEAK.test(t)) || RE_AD_HALF.test(t) || RE_AD_APP.test(t)) &&
      !RE_NARRATIVE.test(t)) return '方括号水印块';
    if (core.length <= 30 && RE_SITE_PREFIX.test(core)) return '行首站名';
    if (core !== t && RE_END_BARE.test(core)) return '章末标记';
    if (RE_END_BARE.test(t)) return '章末标记';

    // 歧义短名：带后缀 / 带域名才算；整行就是它要靠「同书重复 ≥3 次」
    if (RE_AMBIG_SUFFIX && RE_AMBIG_SUFFIX.test(core2)) return '歧义短名';
    if (RE_AMBIG_URL && RE_AMBIG_URL.test(core2)) return '歧义短名';
    if (RE_AMBIG_PLAIN && RE_AMBIG_PLAIN.test(core2) && freq && (freq.get(t) || 0) >= 3) return '重复短名';

    // ---- 话术 ----
    // 旧判据是「短行 + 无句末标点 + 话术贴在行首 index ≤ 2」，太宽：
    // 「本书由他一个人写成」「书友群里很热闹」「关注公众号的人越来越多」
    // 都会整段被删（A 组 14 条）。现在按强度分三档。
    if (RE_PHRASE_FULL.test(coreNoEnd)) return '整行话术';
    if (RE_WEAK_FULL && RE_WEAK_FULL.test(coreNoEnd)) return '整行弱话术';
    // 一段里命中两个以上话术：「本作品由整理上传~~」「章节错误，点此举报」
    if ((core.length <= 24 || /\|/.test(core)) && !SENT_END.test(coreNoEnd) &&
      countPhraseHits(core) >= 2) return '多条话术拼行';

    if (core.length <= 60) {
      const hasDomain = RE_DOT_DOMAIN.test(t);
      const hasSite = RE_SITE.test(core2) || RE_SITE_URL.test(core2) ||
        !!(RE_AMBIG_SUFFIX && RE_AMBIG_SUFFIX.test(core2));
      const at = core.search(RE_PHRASE);
      // 每个逗号/句号分句都得是水印或推广短语（带叙述分句的是正文）
      const clausesOk = t.split(/[，,；;。！？]/).every(isWmClause);
      // 强话术贴在行首（或「天才」这种 2 字前缀）+ 不像一句话 + 与结构化水印特征同现（域名 / 站名 / 括号），
      // 或者整行基本就是这句話术（后面最多挂 4 个字：「请记住本书首发域名」「手机版阅读网址」）。
      // 光靠「话术在行首」太宽：「请记住本书首发域名这事很重要」也是这么开头的。
      const pm = at >= 0 ? core.slice(at).match(RE_PHRASE) : null;
      const wholePhrase = !!pm && coreNoEnd.length <= at + pm[0].length + 4;
      if (at >= 0 && (at === 0 || (at === 2 && core.startsWith('天才'))) &&
        !SENT_END.test(core) && clausesOk &&
        (hasDomain || hasSite || RE_BRACKET.test(t) || wholePhrase)) return '话术 + 水印特征';
      // 强话术 + 同现域名 / 站名：「本站域名：www.abc.com」「一秒记住【顶点小说】」。
      // 带句末标点、或夹着叙述分句（「本站域名是www.abc.com，别忘了。」）的是正文，不删。
      if (at >= 0 && (hasDomain || hasSite) && !SENT_END.test(core) && clausesOk) return '话术 + 域名/站名';
      // 弱话术：只认「同现水印特征」，不看位置（同样不带句末标点、不夹叙述分句）
      if (RE_WEAK && RE_WEAK.test(core) && (hasDomain || hasSite) && !SENT_END.test(core) && clausesOk) return '弱话术 + 水印特征';
      // 弱话术 + 数字串：「书友群292791o（时光建的群）」
      if (RE_WEAK && RE_WEAK.test(core) && core.length <= 18 && /\d{4,}/.test(core)) return '弱话术 + 数字串';
    }
    // 拆字水印：整行锚定（「一 秒 记 住」「最.新.小.说」）
    if (RE_PHRASE_LOOSE && core.length <= 30 && RE_PHRASE_LOOSE.test(core2)) return '拆字水印';

    // 强水印组合：水印字样 + 域名同现（允许句号，因为真实水印常两句拼一行）。
    // 收紧：整行不能有叙述句特征，且每个逗号/句号分句要么带水印字样或域名，要么是推广短语 ——
    // 「本站域名是www.abc.com，别忘了。」「他读到请记住本书首发域名www.abc.com这句话。」是正文。
    if (wmCombo(t)) return '水印字样 + 域名';

    // 同书内重复 ≥3 次的水印（「每章开头都印同一句站名」）
    if (freq && (freq.get(t) || 0) >= 3 && AD_HINT.test(t)) return '同书重复水印';

    return null;
  }

  /**
   * 一行是不是广告。判定顺序与 adRuleOf 完全一致（isAdLine = adRuleOf 有没有命中规则）。
   */
  function isAdLine(s, freq) {
    return !!adRuleOf(s, freq);
  }

  /**
   * 标记 from~to 范围内的广告行。除了逐行判，还要收「多行广告块里夹着的短残片」：
   *     （本章未完，请翻页）
   *     ─────
   *     一秒记住【顶点小说】
   * 中间那行。
   *
   * 2026-12-08  D04：原先只看「≤16 字 + 没标点 + 不像第X章」，
   * 于是夹在两条广告之间的「他看着她」「楔子」「序章」「李明」都会被删 ——
   * 而且这行**不会出现在界面的广告列表里**（列表用 isAdLine），
   * 用户根本看不见少了什么。
   * 现在要求这一行本身带水印特征（AD_HINT），只剩「纯符号残片」和
   * 「水印词残片」两类会被收掉。
   */
  function markAdRange(lines, from, to, freq) {
    const m = new Uint8Array(Math.max(0, to - from));
    for (let i = from; i < to; i++) {
      const t = lines[i].trim();
      if (t && isAdLine(t, freq)) m[i - from] = 1;
    }
    for (let i = from + 1; i < to - 1; i++) {
      if (m[i - from] || !m[i - from - 1] || !m[i - from + 1]) continue;
      const t = lines[i].trim();
      if (!t || t.length > 16 || isSep(t) || /^第\s*[0-9０-９一二三四五六七八九十]/.test(t)) continue;
      if (USER_CFG.allow.size && USER_CFG.allow.has(t)) continue;   // 白名单行不收
      if (/[。！？，；：、,.!?;:]/.test(t)) continue;
      if (!AD_HINT.test(t)) continue;      // ★ 没有水印特征就不动（D04）
      m[i - from] = 1;
    }
    return m;
  }

  // 兼容：老代码 / 老测试还在直接 .test() 这个正则
  const AD_LINE = { test: (s) => isAdLine(s) };

  // 插图占位段（`\uE100n\uE101`）：统计字数时不算正文
  const IMG_PARA = /\uE100\d+\uE101/;
  const SEP = /^[-=_*~·—\s]{3,}$/;

  function isSep(s) {
    return SEP.test(s) && /[-=_*~·—]/.test(s);
  }

  // ------------------------------------------------------------ 标题候选判定
  // 只看格式；是否真成立由上下文（上一行是否分隔线）决定。
  // 三种写法：001 标题 / 第X章 标题 / 楔子·番外·完本感言（无编号）
  // loose=true 时额外接受实体书 / 出版稿写法（见 RE_LOOSE_*），只由 detectSegments 在
  // 「严格规则认出的章数太少」时打开，普通网络小说走的还是原来那套。
  function headCandidate(s, loose, lctx, i) {
    if (!s) return null;
    const line = String(s).trim();
    if (!(USER_CFG.allow.size && USER_CFG.allow.has(line)) && RE_AD_CHAPTER_TITLE.test(line)) return null;
    // 外部给的「这一行是标题」提示（DOCX 里 Word 的标题样式）：不猜格式，直接认。
    // 只在调用方传了 hints 时生效 —— TXT / EPUB 不传，行为与旧版一模一样。
    // 与「序 / 楔子」同类（special：不占编号、标题原样保留）。
    if (lctx && lctx.hints && i != null && lctx.hints.has(i)) {
      const t = String(s).trim();
      if (t && t.length <= 60) {
        return { num: null, special: true, kind: 'special', title: t, raw: t };
      }
    }
    const raw0 = s;
    s = s.replace(RE_HEAD_LABEL, '');
    // 装饰符号打头的章标题（，《完美世界》《斗罗大陆》一类 TXT 的常见排版）：
    //   `☆、第九十三章 破石毅纪录` `★ 第一章 穿越` `◆◆ 第12章 …`
    // 只在「去掉装饰后确实是章节标记」时才剥；装饰符号本身不进标题。
    {
      const dm = RE_DECOR.exec(s);
      if (dm) {
        const rest = s.slice(dm[0].length);
        if (/^(?:第\s*[0-9０-９一二三四五六七八九十百千零〇两Ⅰ-Ⅻ]{1,9}\s*[章回节话集幕夜]|0*\d{1,4}\s*章?[\s　])/.test(rest)) s = rest;
      }
    }
    // 【第X章】包裹的章标题（《合租情人》1540 章全是 `【第001章】 女人是恶魔`）。
    // 缺左括号的残行 `第287章】 xxx` 也收；剥掉括号后走正常「第X章」规则。
    s = s.replace(/^【\s*(第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话])\s*】\s*/, '$1 ');
    s = s.replace(/^(第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话])\s*】\s*/, '$1 ');
    // `【第三章 重生之北大生】`：括号把整行包住（不是只包编号），剥掉首尾再判。
    // 《重生之我有一双透视眼》整本这个写法，78 万字只切出 4 章。
    {
      const bw = /^【\s*(第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话][^】]{0,34})\s*】$/.exec(s);
      if (bw) s = bw[1].trim();
    }
    // 兜底规则命中表（只在 loose + 整行判定时生效；卷章同行的章名部分不带 lctx）
    if (loose && lctx && i != null) {
      const hit = lctx.hits.get(i);
      if (hit) return hit;
    }
    if (!s || s.length > 42) return null;
    const dot = s.indexOf('。');
    const dotOk = dot < 0 || dot === s.length - 1;   // 只有结尾的句号可以容忍

    // ① 数字 + 标题（原 build_book 规则）
    // 句号在中间一般是正文句子，但标题本身也可能带句号（《春宴》96 个标题全是
    // 「第一章 歧照。书信和写作」这种）。所以「第X章/回/节 + 分隔符 + 短标题」放行，
    // 紧贴型的（`第一章写完，他就走了。`）照旧当正文挡掉。
    if (!dotOk) {
      const cu = RE_CN_HEAD.exec(s);
      const sep = cu ? s.slice(s.indexOf(cu[2]) + 1) : '';
      const t = cu ? cu[3].trim() : '';
      if (!cu || !/^[\s:：、.．]/.test(sep) || !t || t.length > 24 || /[！？；]/.test(t)) return null;
    }
    // ①' 古籍体例：篇名 + 第N（始計第一 / 學而第一 / 曲禮上第一）。
    // 整行只有「标题 ≤10 字 + 第+中文数字」；现代小说几乎不这么写（20 本现代书抽查 0 命中）。
    const mAnc = /^([^\s，。！？；：、]{1,10})第([一二三四五六七八九十百零〇]{1,4})$/.exec(s);
    if (mAnc) {
      const an = cn2num(mAnc[2]);
      if (an != null && an > 0) return { num: an, title: s.trim(), raw: raw0, kind: 'anc' };
    }

    const m = RE_HEAD.exec(s);
    if (m) {
      const n = parseInt(m[1], 10);
      // 上限从 2000 抬到 9999：2000 章以上的书（裸数字编号）会在第 2001 章断掉，
      // 而且断掉之后后面全部接不上号 —— 和「万事俱备」那次是同一个雪崩。
      if (n >= 1 && n <= 9999) {
        const t = m[2].trim();
        // 「2019 年 3 月」这类年份开头的正文不算标题（单卷上千章的书仍能认）
        const looksLikeYear = n >= 1900 && n <= 2100 && t.charAt(0) === '年';
        // 「11 月的第二周，公司上上下下…」：以时间/量词打头再接「的」的，是正文句子
        const dateLike = /^(?:年|月|日|号|时|点|分|秒|周|天|个|元|块)[的，,：:]/.test(t);
        if (t && !looksLikeYear && !dateLike && !BAD_TITLE_START.has(t[0]) && !QUANTITY_ONLY.test(t) && t.length <= 34) {
          const between = s.slice(0, s.indexOf(t));
          // 数字与标题之间既没空格也没「章」，且标题不以汉字开头 → 正文。
          // 例外：标题被书名号包起来（`0001【父子俩】`，《北宋穿越指南》1138 章全是这样）。
          // 这种写法整行只可能是标题，括号本身已经是分隔符。
          const bracketed = /^【[^】]{1,34}】/.test(t);
          if (/[\s章]/.test(between) || CJK.test(t[0]) || bracketed) return { num: n, title: t, raw: s, kind: 'num' };
        }
      }
    }

    // ② 第X章 / 第X回 / 第X节（有「第…章」前缀，标题是什么字都认）
    const m2 = RE_CN_HEAD.exec(s);
    if (m2) {
      const n = cn2num(m2[1]);
      // 上限 9999 → 99999：《极品全能高手》写到「第10130章」，
      // 超过 9999 之后整段被拒，后面接不上号，一口气并成 482 万字的巨章。
      // 第X章自带身份，放宽上限不影响正文（年份/比分那些走的是裸数字分支）。
      // 「第零章」单独走 special（不占编号）：《赤色黎明》整段插叙都叫第零章，
      // 若按 0 编号，第二行起就会被当成「同号页眉」接进上一章。
      if (n === 0) {
        return { num: null, special: true, kind: 'special', title: s.trim(), raw: raw0 };
      }
      if (n != null && n >= 1 && n <= 99999) {
        let t = m2[3].trim().replace(/^[:：、.,，\s]+/, '');
        if (!t) t = '第' + m2[1] + m2[2];
        if (t.length <= 34) {
          // 2026-12-04：正文里的「第X节/回/章」误收闸门。
          // 实测 71 本样本：紧贴型（单位字后无分隔符）的行里，
          //   真标题 12 条 → 长度中位数 8.5、含逗号 33%
          //   正文误收 368 条 → 长度中位数 44、含逗号 93%
          // 典型误收：「第二节比赛开始，篮网队先攻。」「第三节打了半节多，张昊才被换上…」
          // 典型真标题：「第八十章【巨蛋生死进行时】（八）」「第1章爱发呆的林二蛋」
          // 所以只在「紧贴 + 长 + 含逗号」三重同时成立时拒，孤证不拒。
          const m3 = RE_CN_HEAD.exec(s);
          const tail = m3 ? s.slice(s.indexOf(m3[2]) + 1) : '';
          const glued = tail !== '' && !/^[\s:：、.．]/.test(tail);
          if (glued) {
            // 判据 A：紧贴 + 含逗号 + 长（>20 字）。真标题长度中位数 8.5，误收 44。
            if (/[，,]/.test(t) && t.length > 20) return null;
            // 判据 B：紧贴 + 含逗号 + 以句号/问号结尾。
            if (/[，,]/.test(t) && /[。？]$/.test(s)) return null;
            // 判据 C：紧贴 + 以句号结尾（不限逗号）。
            // 实测 71 本：命中真标题 0 条，命中误收 243 条。
            // 典型：「第二节比赛依旧打的难分难解。」「第十章的订阅人数也有3315。」
            // 注意「第0180章 永眠者的力量。」有空格分隔，不算紧贴，不受影响（坑 3 的修法保留）。
            if (/[。]$/.test(s)) return null;
          }
          return { num: n, title: t, raw: raw0, kind: 'cn' };
        }
      }
    }

    // ②b 「第X集」当章用 —— 只在宽松模式下认。
    // 正常书里「第X集」是卷标记（「第一卷」那套写法），混进章里编号会立刻回退、
    // 整本被切成几十个单章卷；而 loose 意味着严格规则几乎认不出章，
    // 这时「集」只可能是这本书唯一的章节单位。
    if (loose) {
      const m2b = RE_JI_HEAD.exec(s);
      if (m2b) {
        const n = cn2num(m2b[1]);
        const t = m2b[2].trim();
        if (n >= 1 && n <= 9999 && looseTitleOk(t || '集')) {
          return { num: n, title: t || ('第' + m2b[1] + '集'), raw: raw0, kind: 'cn' };
        }
      }
    }

    // ②c 「第X夜 / 第X幕 / 第X折 / 第X讲 / 第X课」—— 日式分节和讲稿常用。
    // 实测《东瀛百鬼》整本 3,955 行只有 1 章，标题全是「第一夜 人面疮」「第二夜 裂口女」。
    // 这几个单位字在正文里出现得少，但「第一夜，他睡不着」这种句子还是会被误收，
    // 所以要求单位字后面必须跟一个明确的分隔符（空格 / 冒号 / 顿号）。
    {
      const m2c = RE_CN_RARE.exec(s);
      if (m2c) {
        const n = cn2num(m2c[1]);
        const t = m2c[4].trim().replace(/^[:：、\s]+/, '');
        if (n >= 1 && n <= 9999 && t && t.length <= 34) {
          return { num: n, title: t, raw: raw0, kind: 'cn' };
        }
      }
    }

    // ②d 「第X天 / 第X夜 / 第X日」裸标题（《第七天》整本 7 个「第一天」…「第七天」）。
    // 只在 loose 模式：正常书里「第一天」多半是正文一句话的开头，不能随便认。
    if (loose) {
      const md = RE_DAY_HEAD.exec(s);
      if (md) {
        const n = cn2num(md[1]);
        const t = (md[3] || '').trim();
        if (n >= 1 && n <= 99 && (!t || looseTitleOk(t))) {
          return { num: n, title: t || ('第' + md[1] + md[2]), raw: raw0, kind: 'cn' };
        }
      }
    }

    // ②f 方括号编号当章：`【八】` / `【001】昆神`
    // 只认两种：中文数字（【八】【十二】），或补零到 3 位以上的阿拉伯数字（【001】）。
    // 正文里的列表通常是【1】【2】这种 1–2 位阿拉伯数字，故意不收。
    {
      const mq = /^【\s*([一二三四五六七八九十百千零〇两]{1,6}|[0-9０-９]{3,4})\s*】\s*(.{0,30})$/.exec(s);
      if (mq) {
        const n = cn2num(mq[1]);
        const t = mq[2].trim();
        if (n != null && n >= 1 && n <= 9999 && !/[。！？]/.test(t) && t.length <= 30) {
          return { num: n, title: t || s.trim(), raw: raw0, kind: 'cn' };
        }
      }
    }

    // ②e 方括号编号：`〔一〕桃花带杀`
    {
      const mb = RE_BRACKET_NUM.exec(s);
      if (mb) {
        const n = cn2num(mb[1]);
        const t = mb[2].trim();
        if (n != null && n >= 1 && n <= 9999 && t.length >= 2 && t.length <= 30) {
          return { num: n, title: t, raw: raw0, kind: 'cn' };
        }
      }
    }

    // ②j 收官章 / 最终章：书末才出现，标题带逗号也认（《雪中悍刀行》「收官章二 雪中的江湖，有人有始有终」）
    // ③ 的判据不许标题带句读，收官章这种「大标题式」写法会被挡掉，整段并进上一章（7 万字）。
    {
      const me = /^(收官章[一二三四五六七八九十0-9]{0,2}|最终章)\s*[:：]?\s*(.{0,24})$/.exec(s);
      if (me) return { num: null, special: true, kind: 'special', title: s.trim(), raw: raw0 };
    }

    // ③ 无编号小节
    const m3 = RE_SPECIAL.exec(s);
    if (m3) {
      const rest = m3[2].trim();
      // 后记 / 番外这类小节常带编号和长标题（`后记一百零二·颠鸾倒凤是一个成语`）。
      // 12 字的上限会把 100 之后的后记全挡掉（《北宋穿越指南》）：
      // 「一百零二·…」16 字、一百一十二以后更长。带「中文数字 + 分隔符」的放宽到 26 字，
      // 其余（`后记：今天更新晚了`）仍是 12 字，行为不变。
      const numbered = /^[一二三四五六七八九十百千零〇0-9]{1,8}\s*[·、.．:：\-—]\s*\S/.test(rest);
      if (rest.length <= (numbered ? 26 : 12) && !/[。，！？；]/.test(rest)) {
        return { num: null, special: true, kind: 'special', title: (m3[1] + (rest ? ' ' + rest : '')).trim(), raw: s };
      }
    }

    // ③b 无编号小节带「（一）」序号（见 RE_SPECIAL_SEQ）
    {
      const ms = RE_SPECIAL_SEQ.exec(s);
      if (ms) {
        return { num: null, special: true, kind: 'special', title: s.trim(), raw: raw0 };
      }
    }

    // ④ 英文 Chapter N（2026-12-04 新增；实测：第一夜的蔷薇 13 行、冬日最灿烂的阳光 9 行）
    // 只认纯编号形式，要求整行短且编号合法；`Chapter 1 标题` 也收。
    const m4 = RE_EN_CHAPTER.exec(s);
    if (m4) {
      const n = parseInt(m4[1], 10);
      const t = (m4[2] || '').trim();
      if (n >= 1 && n <= 9999 && t.length <= 34 && !/[。！？]/.test(t)) {
        return { num: n, title: t || ('Chapter ' + n), raw: s, kind: 'cn' };
      }
    }

    // ⑤ 兜底：只在宽松模式启用（严格规则几乎认不出章时）
    if (loose && dotOk) {
      // 编号字在前：`章一 断肠` `回十二 雪夜`（《尘缘》整本这个写法）
      const zh = RE_LOOSE_ZHANG.exec(s);
      if (zh) {
        const n = cn2num(zh[2]);
        const t = zh[3].trim();
        if (n >= 1 && n <= 9999 && looseTitleOk(t)) {
          return { num: n, title: t, raw: s, kind: 'cn' };
        }
      }
      // 中文数字 + 顿号：`一、灯市` `壹、顺天丁酉科场案` `十二、雪夜`
      const d = RE_LOOSE_DUN.exec(s);
      if (d) {
        const n = cn2num(d[1]);
        const t = d[2].trim();
        if (n >= 1 && n <= 9999 && looseTitleOk(t)) {
          return { num: n, title: t, raw: s, kind: 'cn' };
        }
      }
      // 裸编号独占一行：`一` `十二` `壹`
      const b = RE_LOOSE_BARE.exec(s);
      if (b) {
        const n = cn2num(b[1]);
        if (n >= 1 && n <= 9999) return { num: n, title: s, raw: s, kind: 'cn' };
      }
      // 大写数字 + 空格：`壹　想当清官不容易`
      const dx = RE_LOOSE_DAXIE.exec(s);
      if (dx) {
        const n = cn2num(dx[1]);
        const t = dx[2].trim();
        if (n >= 1 && n <= 9999 && looseTitleOk(t)) {
          return { num: n, title: t, raw: s, kind: 'cn' };
        }
      }
      // 小写数字 + 空格：`一 两个警察三十年` `二 报案`
      const cs = RE_LOOSE_CN_SPACE.exec(s);
      if (cs) {
        const n = cn2num(cs[1]);
        const t = cs[2].trim();
        if (n >= 1 && n <= 30 && t.length >= 2 && looseTitleOk(t)) {
          return { num: n, title: t, raw: s, kind: 'cn' };
        }
      }
      // 间隔点分段：`白骨恸·第一篇·及笄`（《江山策》）
      const mp = RE_LOOSE_PIAN.exec(s);
      if (mp) {
        const n = cn2num(mp[2]);
        if (n >= 1 && n <= 9999 && looseTitleOk(mp[3])) {
          return { num: n, title: s, raw: s, kind: 'cn' };
        }
      }
      // 英文分部：`Part.1 冷面总监` `BOOK I` `Volume 2`
      const p = RE_LOOSE_PART.exec(s);
      if (p) {
        const n = RE_ROMAN.test(p[1]) ? roman2num(p[1]) : parseInt(p[1], 10);
        const t = (p[2] || '').trim();
        if (n >= 1 && n <= 9999 && (!t || looseTitleOk(t))) {
          return { num: n, title: t || s, raw: s, kind: 'cn' };
        }
      }
    }
    return null;
  }

  // 中文数字 / 全角数字 → 整数
  function cn2num(s) {
    const ROMAN_U = 'ⅠⅡⅢⅣⅤⅥⅦⅧⅨⅩⅪⅫ';
    if (s.length === 1 && ROMAN_U.includes(s)) return ROMAN_U.indexOf(s) + 1;
    if (/^[0-9０-９]+$/.test(s)) {
      return parseInt(s.replace(/[０-９]/g, (c) => String.fromCharCode(c.charCodeAt(0) - 0xfee0)), 10);
    }
    // 廿/卅/卌 是十位合体字：`廿一` = 21、`卅二` = 32。
    // 按普通「数字累加」会算成 1 / 2（《灞陵雪》下卷 9 章就是这么丢的）。
    const PRE = { 廿: 20, 卅: 30, 卌: 40 };
    if (PRE[s[0]] !== undefined) {
      const rest = s.slice(1);
      return PRE[s[0]] + (rest ? cn2num(rest) : 0);
    }
    const D = { 零: 0, 〇: 0, 一: 1, 二: 2, 两: 2, 三: 3, 四: 4, 五: 5, 六: 6, 七: 7, 八: 8, 九: 9,
      廿: 20, 卅: 30, 卌: 40,
      壹: 1, 贰: 2, 叁: 3, 肆: 4, 伍: 5, 陆: 6, 柒: 7, 捌: 8, 玖: 9 };
    const U = { 十: 10, 百: 100, 千: 1000, 拾: 10, 佰: 100, 仟: 1000 };
    let total = 0, cur = 0;
    for (const ch of s) {
      if (ch in D) cur = D[ch];
      else if (ch in U) { total += (cur === 0 ? 1 : cur) * U[ch]; cur = 0; }
    }
    return total + cur;
  }

  // ---------------------------------------------------------------- 标题清洗
  // 剥掉站点塞进标题的尾巴：（二合一）（4k）（求月票）……；保留（大结局）。
  function tidyText(raw) {
    let t = raw.trim();
    t = t.replace(/[（(][^）)]*(?:二合一|三合一|四合一|感谢[^）)]*|求[首订月票推荐收藏]*[^）)]*)\s*[）)]/g, '');
    t = t.replace(/[\s（(]*(?:\d+(?:\.\d+)?)\s*[kK千]\s*[）)]?$/, '');
    t = t.replace(/^\d+章\s*/, '');
    t = t.replace(/\s{2,}/g, ' ').trim();
    t = t.replace(/^[\s\-—·]+|[\s\-—·]+$/g, '');
    // 兜底：清洗后为空要保留原文，否则目录里会出现裸编号
    if (!t) t = raw.trim();
    return t;
  }

  const pad = (n) => String(n).padStart(3, '0');

  // 章标题的「归一化」：只用来判断同一章标题是不是被印了两遍
  //（`0829【朱皇帝…】` 与 `第834章 0829【朱皇帝…】` 归一后相同）。
  // 注意：只能用在「当前章还没有正文」的场景，否则会把同名的正常章当成页眉。
  function normTitle(t) {
    return String(t || '')
      .replace(/^第\s*[0-9０-９一二三四五六七八九十百千零〇两]{1,9}\s*[章回节话]\s*/, '')
      .replace(/^0*\d{1,4}\s*章?\s*/, '')
      .replace(/[【】\[\]（）()「」『』〈〉《》\s　·・:：、.。,，!！?？]/g, '');
  }

  // ---------------------------------------------------------------- 文本清洗
  // 段落级清理。两条硬保护（早前 D03）：
  //   ① MARK（章末残片）只剥**句中**的，行首命中不剥 ——
  //      「（本章未完）他转身就走」剥完就变成「他转身就走」，等于改了原文开头。
  //   ② 段尾残片剥完**必须还剩 ≥4 字**，否则一个字不动 ——
  //      「更多内容请关注后续章节。」整段就是这条尾巴，剥完变空串：
  //      那不是「删广告」，是把正文删没了，而且不报错。
  const MIN_KEEP = 4;
  function stripAdTail(t) {
    const m = AD_TAIL.exec(t);
    if (!m) return t;
    const head = t.slice(0, m.index);
    const dot = m[1] || '';
    if (head.replace(/[\s。.]/g, '').length < MIN_KEEP) return t;  // 前面没正文 → 不剥
    const out = (head + dot).trim();
    if (out.length < MIN_KEEP) return t;
    return out;
  }

  function cleanText(s, ads) {
    let t = s.trim().replace(/\u3000/g, ' ').trim();
    if (ads === false) return t;                 // 关掉「清理广告」：只做空白归一，一个字不改
    // 用户白名单：整行原文命中，段尾残片也不剥
    if (USER_CFG.allow.size && (USER_CFG.allow.has(s.trim()) || USER_CFG.allow.has(t))) return t;
    // 只为「句中残片」剥：用一个带 offset 的回调，行首命中原样保留
    t = t.replace(MARK, (m, off) => (off === 0 ? m : ''));
    t = stripAdTail(t).trim();
    t = t.replace(/百度搜索[@＠]精华(?:[\\/／]?\s*)书阁看[^。！？.!?]{0,30}最新章节[。！？.!?]?/g, '');
    t = t.replace(/\s*(?:首发更新|首次更新)[@＠](?=\s|[”’」』）)]|$)/g, '');
    t = t.replace(/\s*[@＠]精华(?:\\?[/／])?书阁(?:[A-Za-z0-9·.*＊_-]{0,32})首发更新[~～]*(?:[（(]本章未完[!！]?[）)])?/g, '');
    return t.trim();
  }

  function stripInvisibles(text) {
    return text
      .replace(/^\uFEFF/, '')
      .replace(/[\u200b-\u200f\u202a-\u202e\u2060\ufeff]/g, '')
      .replace(/\u00a0/g, ' ');
  }

  // ---------------------------------------------------------------- 编码探测
  // 浏览器 TextDecoder 原生支持 gb18030 / big5，逐个试 + 打分。
  //
  // 2026-12-06 改：老的打法是「CJK 多 + 标点多就赢」，GBK 被当 Big5 解开时
  // 依然全是合法汉字（只是每个字都错），两边分数只差 0.3 分，实测《超神制卡师》
  // 就这样被判成 BIG5 —— 结果整本乱码、0 章。现在按「高频常用字覆盖率」打分：
  // 正确解码的中文里，前 200 个常用字能占三成以上；乱码几乎一个都不沾。
  const COMMON_SIMP =
    '的一是了我不人在他有这个上们来到时大地为子中你说生国年着就那和要她出也得里后自以会家可下而过天去能对小多然于心学么之都好看起发当没成只如事把还用第样道想作种开美总从无情己面最女但现前些所同日手又行意动方期它头经长儿回位分爱老因很给名法间斯知世什两次使身者被高已亲其进此话常与活正感见明问力理尔点文几定本公特做外孩相西果走将月十实向声车全信重三机工物气每并别真打太新比才便夫再书部水像眼等体却加电主界门利海受听表德少克代员许先口由死安写性马光白或住难望教命花结乐色';
  const COMMON_TRAD =
    '的一是了我不人在他有這個上們來到時大地為子中你說生國年著就那和要她出也得裡後自以會家可下而過天去能對小多然於心學麼之都好看起發當沒成只如事把還用第樣道想作種開美總從無情己面最女但現前些所同日手又行意動方期它頭經長兒回位分愛老因很給名法間斯知世什兩次使身者被高已親其進此話常與活正感見明問力理爾點文幾定本公特做外孩相西果走將月十實向聲車全信重三機工物氣每並別真打太新比才便夫再書部水像眼等體卻加電主界門利海受聽表德少克代員許先口由死安寫性馬光白或住難望教命花結樂色';
  const COMMON_SET = COMMON_SIMP + COMMON_TRAD;
  const PUNCT_OK = '，。！？、；：“”‘’（）《》…—';

  function scoreText(text) {
    const n = Math.min(text.length, 200000);
    if (!n) return -1e9;
    let cjk = 0, common = 0, punct = 0, rare = 0;
    for (let i = 0; i < n; i++) {
      const ch = text[i];
      const c = text.charCodeAt(i);
      if (c >= 0x4e00 && c <= 0x9fff) {
        cjk++;
        if (COMMON_SET.indexOf(ch) >= 0) common++;
      } else if (c === 0xfffd) {
        rare += 8;
      } else if (PUNCT_OK.indexOf(ch) >= 0) {
        punct++;
      } else if ((c >= 0x80 && c <= 0xff) || (c >= 0x3000 && c <= 0x303f)) {
        rare++;
      }
    }
    // 常用字覆盖率是主判据，标点次之，乱码重罚；CJK 总量只作微调
    // （乱码同样全是 CJK，这一项必须给低权重）。
    return (common / n) * 1000 + (punct / n) * 100 + (cjk / n) * 20 - (rare / n) * 200;
  }

  function decodeBuffer(buf) {
    const u8 = new Uint8Array(buf);
    if (u8.length >= 3 && u8[0] === 0xef && u8[1] === 0xbb && u8[2] === 0xbf) {
      return { text: new TextDecoder('utf-8').decode(u8), encoding: 'UTF-8 (BOM)' };
    }
    if (u8.length >= 2 && u8[0] === 0xff && u8[1] === 0xfe) {
      return { text: new TextDecoder('utf-16le').decode(u8), encoding: 'UTF-16 LE' };
    }
    if (u8.length >= 2 && u8[0] === 0xfe && u8[1] === 0xff) {
      return { text: new TextDecoder('utf-16be').decode(u8), encoding: 'UTF-16 BE' };
    }
    try {
      // fatal 模式能完整解码 = 字节序列就是合法 UTF-8，直接采信。
      // 2026-12-07：以前还要求文本里不含 U+FFFD，但脏 TXT 的广告块里会嵌着
      // 字面 U+FFFD 残字（《背叛》《末世爱情》），把整本 UTF-8 误判成 GB18030，
      // 全文乱码、0 章。字面 FFFD 是内容垃圾，不是编码信号。
      const t = new TextDecoder('utf-8', { fatal: true }).decode(u8);
      return { text: t, encoding: 'UTF-8' };
    } catch (e) { /* 继续猜 */ }

    let best = null, bestName = 'GB18030', bestScore = -1e9;
    for (const enc of ['gb18030', 'big5', 'shift_jis']) {
      let t;
      try { t = new TextDecoder(enc).decode(u8); } catch (e) { continue; }
      const sc = scoreText(t);
      if (sc > bestScore) { best = t; bestName = enc.toUpperCase(); bestScore = sc; }
    }
    return { text: best == null ? new TextDecoder('gb18030').decode(u8) : best, encoding: bestName };
  }

  // -------------------------------------------------------------------- 分卷
  // 按编号「回退」自动切段（每卷重新从 001 开始的特征），供分卷确认页使用。
  // 用和 parse 相同的「标题位」规则计数，否则假页眉会被算成章，段章数虚高。
  function detectSegmentsCore(lines, opts) {
    opts = opts || {};
    const minChapters = opts.minChapters || 3;
    const loose = !!opts.loose;
    const hints = opts.hints || null;
    // hints：DOCX 的 Word 标题样式给的行号集合（0 基）。不传时 lctx 与旧版一致。
    const lctx = loose ? buildLooseCtx(lines) : (hints ? { hits: new Map() } : null);
    if (lctx && hints) lctx.hints = hints;
    const volFreq = volFreqOf(lines);
    const numTrust = opts.numTrust || numTrustOf(lines);
    const segs = [];
    let seg = null, cur = 0, curTitle = '', prevSep = false, started = false, prevNum = 0;
    let lastVolKey = '';

    const flush = () => { if (seg && (seg.count > 0 || seg.name)) segs.push(seg); };

    for (let i = 0; i < lines.length; i++) {
      const s = lines[i].trim();
      if (!s) continue;                       // 空行不影响「标题位」判定
      if (isSep(s)) { prevSep = true; continue; }
      if (AD_LINE.test(s)) continue;

      // 「第一卷 发迹之淘金潮」这种卷标题：新卷从这里开始，卷名直接拿来用。
      // 2026-12-04：同时接受 `卷一 xxx` / `五元素之卷 xxx` 这两种此前不认的写法。
      // 2026-12-06：排除「第X部总结兼请假」这类作者随笔（理由见 VOL_META）；
      //             并接受实体书写法 `上卷 xxx`（volHeadOf 统一判定）。
      const vname = volHeadOf(s, loose);
      if (vname) {
        flush();
        seg = { startLine: i, count: 0, chars: 0, firstTitle: '', lastTitle: '', name: vname };
        started = false; cur = 0; curTitle = ''; prevNum = 0; prevSep = false;
        lastVolKey = volKey(vname);
        continue;
      }

      // 「卷一 第1回 雪中遁迹险逃生」：卷名和章名同行。
      // 只有卷名和「最近一次见到的卷名」不同才切新卷 —— 这类书每章都带卷前缀，
      // 用 seg.name 比较不够：seg 会被 flush 成 null，导致同名卷重复切段。
      const vc = splitVolChap(s, loose, volFreq) || (loose ? splitVolChapLoose(s) : null);
      if (vc && volKey(vc.vol) !== lastVolKey) {
        flush();
        seg = { startLine: i, count: 0, chars: 0, firstTitle: vc.chap, lastTitle: vc.chap, name: vc.vol };
        started = false; cur = 0; curTitle = ''; prevNum = 0; prevSep = true;
        lastVolKey = volKey(vc.vol);
        // 继续往下走，让章名部分被正常识别为本卷第一章
      }

      const c = headCandidate(vc ? vc.chap : s, loose, vc ? null : lctx, i);
      if (c) {
        const tClean = c.special ? c.title : tidyText(c.title);
        const same = tClean === curTitle;
        // 编号回到 1：这是卷边界，必须先判，否则重开编号的第一章会被当成「编号对不上」拒掉。
        // 「第X章」自证身份，可以直接判；裸数字要加一道「前面是分隔线」，免得正文里的日期误切。
        const restart = !c.special && started && c.num <= 3 && prevNum >= 10 &&
          (c.kind === 'cn' || prevSep);

        // 与 parse 的分支顺序严格一致
        let accept = restart;
        if (!accept) {
          if (c.special) accept = true;
          else if (!started) accept = true;
          else if (prevSep && !(c.num === cur && same)) accept = true;
          else if (c.num === cur + 1) accept = true;
          else if (c.num > cur && c.num <= cur + 5) accept = true;
          else if (c.kind === 'num' && numTrust.has(i) && !(c.num === cur && same)) accept = true;
        }

        if (accept) {
          if (restart) { flush(); seg = null; started = false; }
          if (!seg) {
            seg = { startLine: i, count: 0, chars: 0, firstTitle: s, lastTitle: s, firstNum: c.num };
          }
          seg.count++;
          seg.lastTitle = s;
          seg.chars += s.length;
          cur = c.special ? cur + 1 : c.num;
          curTitle = tClean;
          started = true;
          if (!c.special) prevNum = c.num;
          prevSep = false;
          continue;
        }
        prevSep = false;
        continue;
      }

      if (seg) seg.chars += s.length;
      prevSep = false;
    }
    flush();
    // 太短的段（多为正文里冒出来的 001 假起点）并进上一段。
    // 只合并、不丢弃——丢掉一段就等于丢正文。
    // 开头没有卷名的「内容简介/序」短段并进后面的第一卷，避免出现无名卷
    if (segs.length > 1 && !segs[0].name && segs[0].count < 10) {
      segs[1].startLine = segs[0].startLine;
      segs[1].count += segs[0].count;
      segs[1].chars += segs[0].chars;
      segs.shift();
    }

    const out = [];
    for (const s of segs) {
      if (out.length && s.count < minChapters) {
        const p = out[out.length - 1];
        p.count += s.count;
        p.chars += s.chars;
        p.lastTitle = s.lastTitle;
      } else {
        out.push(s);
      }
    }
    return out;
  }

  // 对外入口：先按严格规则分卷；认得太粗（章数少 / 每章行数异常多）再试一次宽松规则。
  // 结果数组上挂 `loose` 标记，parse 据此决定章节判定要不要放宽 —— 两边必须一致，
  // 否则分卷按宽松切、分章按严格认，章数会归零。
  //
  // 触发条件（两条任一）：
  //   ① 严格章数 < 5                        —— 基本没认出来
  //   ② 每章平均行数 > 120，且宽松版章数 ≥ 1.5 倍 —— 认出了一部分、但明显还有大量正文没切开
  // 条件 ② 是给《案藏杀机》这种「4 个第X章 + 22 个大写小节」的混排书用的：
  // 严格规则刚好凑出 5 章，只看 ① 就永远不启用宽松，22 个小节全部埋进正文。
  function detectSegments(lines, opts) {
    opts = opts || {};
    const countOf = (segs) => segs.reduce((a, s) => a + (s.count || 0), 0);
    const strict = detectSegmentsCore(lines, Object.assign({}, opts, { loose: false }));
    if (opts.loose !== undefined) {
      const only = detectSegmentsCore(lines, Object.assign({}, opts, { loose: !!opts.loose }));
      only.loose = !!opts.loose;
      return only;
    }
    const threshold = opts.looseBelow == null ? 5 : opts.looseBelow;
    const nStrict = countOf(strict);
    let nonBlank = 0;
    for (const l of lines) if (l && l.trim()) nonBlank++;
    const perChapter = nonBlank / Math.max(nStrict, 1);
    if (nStrict >= threshold && perChapter <= (opts.loosePerChapter || 120)) return strict;
    const relaxed = detectSegmentsCore(lines, Object.assign({}, opts, { loose: true }));
    const nLoose = countOf(relaxed);
    // 宽松版要真的多认出章来，且不能细到「每 3 行一章」（那是把正文段落当标题了）。
    // 下限 12 章是给短篇留的：几百行的中短篇，正文行本来就少，不能按 3 行一章卡。
    if (nLoose > nStrict && nLoose >= (nStrict >= threshold ? nStrict * 1.5 : 0) && nLoose <= Math.max(12, nonBlank / 3)) {
      relaxed.loose = true;
      return relaxed;
    }
    return strict;
  }

  // -------------------------------------------------------------------- 解析
  // volSpec: [{name, kw}] 或 [{name, line}]；不给则单卷，按编号回退自动切。
  // opts: {removeAds, removeSeps, joinHeaders}；wantAdLines:true 时即使关着清理也算出 stats.adLines
  // 扩展模式（实体书宽松回退）的标题质量闸：明显不像篇名的标题算「junk」
  function badExtTitle(t) {
    const s = String(t || '').trim();
    if (s.length <= 2) return true;
    if (/^[0-9０-９]+\s*[.、．]/.test(s)) return true;
    if (/^[（(【\[〔]/.test(s)) return true;
    if (s.length > 34) return true;
    return false;
  }

  function parse(lines, volSpec, onProgress, opts) {
    opts = Object.assign({ removeAds: true, removeSeps: true, joinHeaders: true }, opts || {});
    const trace = typeof opts.trace === 'function' ? opts.trace : null;
    // —— 逐条控制（问题项目里每一行一个按钮用）——
    // 三个集合都是「1 起始的行号」，都可以不给；不给时行为和以前完全一样。
    //   keepLines：这些行别清理（全局选「清理」时也留着）
    //   dropLines：这些行直接删掉（全局选「保留」时也清掉）
    //   joinLines：这些行按「重复标题」处理并接句（全局选「保留」时也接）
    const keepLines = opts.keepLines || null;
    const dropLines = opts.dropLines || null;
    const joinLines = opts.joinLines || null;
    const keep = (ln) => !!(keepLines && keepLines.has(ln));
    const drop = (ln) => !!(dropLines && dropLines.has(ln));
    const join = (ln) => (opts.joinHeaders ? !keep(ln) : !!(joinLines && joinLines.has(ln)));

    // 先探一次自动分卷：顺便拿到「这本书要不要走宽松识别」。
    // 无论有没有手动卷首都要探（手动卷首只是切卷方式不同，章节写法还是那本书的写法）。
    const autoSegs = opts.loose === undefined
      ? detectSegments(lines, { minChapters: 50, looseBelow: 5, hints: opts.hints }) : null;
    const loose = opts.loose !== undefined ? !!opts.loose : !!(autoSegs && autoSegs.loose);
    const lctx = loose ? buildLooseCtx(lines) : (opts.hints ? { hits: new Map() } : null);
    if (lctx && opts.hints) lctx.hints = opts.hints;
    const volFreq = volFreqOf(lines);
    const numTrust = numTrustOf(lines) || new Set();

    let starts;
    if (volSpec && volSpec.length) {
      starts = [];
      for (const v of volSpec) {
        if (typeof v.line === 'number') { starts.push({ line: v.line, name: v.name }); continue; }
        let hit = -1;
        for (let i = 0; i < lines.length; i++) {
          const s = lines[i].trim();
          const c = headCandidate(s, loose, lctx, i);
          if (c && c.title.indexOf(v.kw) >= 0) { hit = i; break; }
        }
        if (hit < 0) {
          const err = new Error('找不到卷起点：' + v.kw);
          err.code = 'VOL_NOT_FOUND';
          err.keyword = v.kw;
          throw err;
        }
        starts.push({ line: hit, name: v.name });
      }
      starts.sort((a, b) => a.line - b.line);
    } else {
      // 退化为单卷；若检测到编号回退，则按回退点自动切
      const segs = autoSegs || detectSegments(lines, { minChapters: 50, hints: opts.hints });
      if (segs.length > 1) {
        starts = segs.map((sg, k) => ({ line: sg.startLine, name: '第' + (k + 1) + '卷' }));
      } else {
        starts = [{ line: 0, name: '' }];
      }
    }

    const bounds = starts.map((st, k) => ({
      start: st.line,
      end: k + 1 < starts.length ? starts[k + 1].line : lines.length,
      name: st.name,
    }));

    // 全书行频次：判「每章都印同一句水印」（只统计短行，Map 很小）。
    // 关掉「清理广告」时不用扫 —— 广告行原样留在正文里，判不判都不影响结果；
    // 例外：调用方要 `adLines`（界面面板 / 命令行体检要列「引擎按广告处理的是哪些行」）。
    const needMarks = opts.removeAds || !!opts.wantAdLines;
    const adFreq = needMarks ? (opts.adFreq || buildAdFreq(lines)) : null;

    // 内容级重复章（T3）：卷内相邻两章同号同题、正文逐段完全相同 → 后一块整块跳过。
    // 判据只认「一模一样」，**不做相似度**（相似度会误合并）。
    const dup = (opts.dedupe === false) ? { skip: null, hits: [] }
      : findDupBlocks(lines, bounds, loose, lctx, adFreq, opts.removeAds);

    const stats = {
      ads: 0, seps: 0, headers: 0, joins: 0, typo: [], skip: [], titles: 0, bodyChars: 0, folded: 0,
      // 引擎按广告处理的行号（1 基，升序）。**与「删没删」无关** —— 用户逐条改成保留的行也在里面，
      // 所以面板能一直列着它、随时改回去。它与 stats.ads 的差就是「被用户留下 / 关了清理」的那些。
      adLines: needMarks ? [] : null,
      notes: { chapters: 0, items: 0, marks: 0 },   // 章末注（T2）：走到的章数 / 注条数 / 删掉的正文圈码数
      dup: { chapters: 0, lines: 0, chars: 0 },     // 重复章（T3）：合并处数 / 去掉的行数 / 去掉的字数
      verse: { chapters: 0, lines: 0 },             // 诗词（T4）：章数 / 判成诗句的行数
    };
    for (const h of dup.hits) {
      stats.dup.chapters++;
      stats.dup.lines += h.lines;
      stats.dup.chars += h.chars;
    }
    const vols = [];

    for (const b of bounds) {
      let cur = 0;
      let lostNum = 0;                 // 刚被拒掉的那一章的编号（用于防止后续雪崩）
      let prevSep = false;
      let chapters = [];
      let state = { num: 0, text: '', paras: null, join: false, _v: null };

      const flush = () => {
        if (state.paras !== null) {
          chapters.push({
            num: state.num, text: state.text, paras: state.paras, _v: state._v,
            unnumbered: !!state.unnumbered, line: state.line, raw: state.raw,
          });
        }
        state.paras = null;
      };

      // isV = 这一行「长得像诗句」（逐行判据见 verseLine）。
      // 只记标记、不动文字：字一个都不少，最坏是多两行居中。
      const addPara = (t, isV) => {
        if (state.join && state.paras && state.paras.length) {
          state.paras[state.paras.length - 1] += t;
          state._v[state._v.length - 1] = false;   // 接完句就不是短句了
          stats.joins++;
          state.join = false;
        } else if (state.paras) {
          state.paras.push(t);
          state._v.push(!!isV);
        }
        stats.bodyChars += t.length;
      };

      let startAt = b.start;
      if (startAt < b.end && volHeadOf(lines[startAt].trim(), loose)) startAt++;   // 卷标题行单独排掉

      // 本章范围内的广告行标记：逐行判 + 「夹在两条广告之间的短残片」一并算
      const adMark = adFreq ? markAdRange(lines, startAt, b.end, adFreq) : null;

      // 这一行按广告处理：删掉，或用户要留 / 关了清理时原样收进正文。返回 true = 已处理完。
      let curS = '';
      let curIdx = 0;
      let curAd = false;
      const adTake = () => {
        if (!curAd) return false;
        if (stats.adLines) stats.adLines.push(curIdx + 1);   // 面板要列的就是这些行（删没删都算）
        if (opts.removeAds && !keep(curIdx + 1)) { stats.ads++; prevSep = false; return true; }
        addPara(cleanText(curS, opts.removeAds) || curS); prevSep = false; return true;
      };

      for (let i = startAt; i < b.end; i++) {
        const raw = lines[i];
        const s = raw.trim();
        if (!s) continue;
        curS = s; curIdx = i; curAd = !!(adMark && adMark[i - startAt]);
        if (dup.skip && dup.skip.has(i)) continue;        // 重复章（T3）：整块跳过，不留半截
        if (drop(i + 1)) {                                // 用户逐条指定：这行删掉
          if (curAd && stats.adLines) stats.adLines.push(i + 1);   // 标成广告又被逐条删的，面板照样列出来
          continue;
        }
        if (isSep(s)) {
          if (opts.removeSeps && !keep(i + 1)) { stats.seps++; prevSep = true; continue; }
          addPara(s); prevSep = true; continue;
        }
        // 「卷一 第1回 xxx」：卷名和章名同行。卷边界由 detectSegments 给出，
        // 这里只需要把章名部分当标题判（卷名本身不进正文）。
        const vc = splitVolChap(s, loose, volFreq) || (loose ? splitVolChapLoose(s) : null);
        const cand = headCandidate(vc ? vc.chap : s, loose, vc ? null : lctx, i);

        // 章节标题先认：被标成广告的标题也按标题走 —— 否则这一章的正文没处放，整章就丢了。
        // 只有「真被收成章节」才走标题这条路；没认成章节的（疑似标题未计入）照旧按广告处理。
        if (!cand && adTake()) continue;
        if (cand) {
          const n = cand.num;
          const tClean = cand.special ? cand.title : tidyText(cand.title);
          // 页眉是「原标题再出现一次」，所以要比全等，不能用前 4 字包含：
          // 否则「一张船票6 / 一张船票7」这种同前缀的相邻章会被当成页眉吃掉。
          const sameAsCur = tClean === state.text;
          // 同一章标题被印了两遍：站点把 `0829【朱皇帝…】` 和 `第834章 0829【朱皇帝…】`
          // 都留在正文里（《北宋穿越指南》有 20 多处）。当前章还没有任何正文时，
          // 归一化后标题相同 = 同一个标题的另一种写法，整行丢掉，不另起一章。
          // **只在零正文时判定**：真实章节（已有段落）不受影响，不会把同名章当页眉吃掉。
          if (cand.kind !== 'special' && state.paras && state.paras.length === 0 &&
              i - state.line <= 4 && normTitle(tClean) &&
              normTitle(tClean) === normTitle(state.text)) {
            if (trace) trace(i + 1, 'dup-head', { raw: s });
            prevSep = false;
            continue;
          }
          let accept = null;

          if (cand.kind === 'special') {
            accept = cur;                                 // 楔子 / 番外 / 完本感言：必收，不占编号
          } else if (cand.kind === 'cn') {
            // 「第X章」自带身份，正文几乎不会这么开头 —— 不必看编号和上下文
            if (n === cur && sameAsCur) {
              if (join(i + 1)) {
                if (trace) trace(i + 1, 'header', { n, cur, sameAsCur, raw: s });
                stats.headers++;
                state.join = true;
                prevSep = false;
                continue;
              }
            }
            accept = n;
            if (cur && n > cur + 5) stats.typo.push({ line: i + 1, got: n, expect: cur + 1, raw: s });
          } else if (state.paras === null) {
            accept = n;                                   // 本卷第一章
          } else if (prevSep && !(n === cur && sameAsCur)) {
            accept = n;                                   // 标题位：+1 / 跳号 / 重复 / 倒退都收
            if (n > cur + 5) stats.typo.push({ line: i + 1, got: n, expect: cur + 1, raw: s });
          } else if (n === cur + 1) {
            accept = n;                                   // 缺分隔线但编号接得上
          } else if (lostNum && n > lostNum && n <= lostNum + 2) {
            // 上一章标题写法没认出来（n 恰好等于 cur+1 但被判成正文），
            // 下一章不能跟着一起废掉 —— 否则整卷雪崩。
            // 只接「紧跟着的那一两章」，且要求上一行确实像标题（没逗号没句号），
            // 不放宽成「+5 都收」，否则正文里「44比6的那场选举…」会被当成第 44 章。
            accept = n;
            lostNum = 0;
            if (n > cur + 1) stats.typo.push({ line: i + 1, got: n, expect: cur + 1, raw: s });
          } else if (numTrust && numTrust.has(i) && !(n === cur && sameAsCur)) {
            // 裸编号成链（见 buildNumTrust）：这本书的章号本身有跳号/乱序，不能按 +1 硬卡。
            // 判据不是「放宽到 +N」，而是「这个编号在全书里前后都出现过、这一行又是孤立标题位」，
            // 所以正文里的「800元报销费…」这类数字行进不来（它们没有成链的邻居号）。
            accept = n;
            if (cur && (n > cur + 5 || n < cur)) stats.typo.push({ line: i + 1, got: n, expect: cur + 1, raw: s });
          } else if (n === cur || sameAsCur) {
            if (join(i + 1)) {
              if (trace) trace(i + 1, 'header', { n, cur, sameAsCur, raw: s });
              stats.headers++;                            // 抓取分页页眉：删掉并接句
              state.join = true;
              prevSep = false;
              continue;
            }
            if (adTake()) continue;
            addPara(tClean);                               // 关掉时保留成正文
            prevSep = false;
            continue;
          }

          if (trace) trace(i + 1, accept === null ? 'reject' : 'accept', { n, cur, prevSep, sameAsCur, raw: s });
          if (accept !== null) {
            flush();
            state.num = cand.special ? 0 : accept;
            state.text = cand.special ? cand.title : tidyText(cand.title);
            state.paras = [];
            state._v = [];
            state.join = false;
            state.unnumbered = !!cand.special;
            state.line = i;
            state.raw = s;
            if (!cand.special) cur = accept;
            prevSep = false;
            stats.titles++;
            continue;
          }
          // 记下「本来该是这一章」但没认出来的编号：只认接得上号的、且不像句子的行。
          if (cand.kind === 'num' && n === cur + 1 && cand.title.length <= 24) lostNum = n;
          // 只把「真像标题」的行记进疑似面板：带句读的正文、「44比6」比分、纯数字行
          // 记进去只会刷屏（《我真的只是想打铁》2163 条误报），--skip-clean 也不该删它们。
          // 上面的 lostNum 接号逻辑不受影响，这些行照旧留在正文里。
          if (!/[。！？…，,、；!?]/.test(s) && !/^\d+\s*比\s*\d+/.test(s) && !/^[\d\s.]+$/.test(cand.title || '')) {
            stats.skip.push({ line: i + 1, num: n, raw: s });
          }
          // 没被当成章节 ≠ 这行该消失。它只是「长得像标题、但编号接不上」的正文，
          // 必须原样留在段落里。以前这里直接 continue，于是所有以数字/日期开头的正常段落
          // 都被整段吞掉 —— 实测《重塑千禧年代》吞了 592 行：
          //   「7点20，一辆黑色奥迪打着灰尘的旋儿停在长江饭店的门口。」
          //   「10月20号，庐州，暴雨。」
          //   「800元报销费+10%换成1500元+5%，嗯，周辛脸上荡漾着满意的笑容。」
          // 界面上「疑似标题未计入」默认就是「保留」，这里跟它对齐。
          if (adTake()) continue;
          {
            const t2 = cleanText(s, opts.removeAds);
            if (t2) addPara(t2, verseTag(raw, t2));
          }
          prevSep = false;
          continue;
        }

        // 长得像「编号 + 标题」却被 headCandidate 判成正文的行（标题带标点/过长等），
        // 也记下编号：下一章紧跟着接上号就收，避免一条坏标题让后面整卷认不出。
        if (!vc && !cand) {
          const mm = RE_HEAD.exec(s);
          if (mm) {
            const n0 = parseInt(mm[1], 10);
            if (n0 === cur + 1 && n0 >= 1 && n0 <= 9999) lostNum = n0;
          }
        }

        const t = cleanText(s, opts.removeAds);
        if (t) addPara(t, verseTag(raw, t));
        prevSep = false;
      }

      flush();

      // 空标题（书里主角写大纲、目录块等）并回上一段正文，既不占目录也不丢字
      const kept = [];
      let carry = [];
      let carryV = [];
      for (const c of chapters) {
        if (!c.paras.length) {
          const prev = kept[kept.length - 1];
          if (prev) { prev.paras.push(c.raw || c.text); prev._v.push(false); stats.folded++; }
          else { carry.push(c.raw || c.text); carryV.push(false); }
          continue;
        }
        if (carry.length) {
          c.paras = carry.concat(c.paras);
          c._v = carryV.concat(c._v || []);
          carry = [];
          carryV = [];
        }
        kept.push(c);
      }
      chapters = kept;

      // 章末注（T2）：在算字数之前做，删掉的圈码要算进字数变化里
      if (opts.notes !== false) {
        const nst = attachNotes(chapters);
        stats.notes.chapters += nst.chapters;
        stats.notes.items += nst.items;
        stats.notes.marks += nst.marks;
      }

      // 诗词韵文（T4）：把「连续几行短的、以逗号收尾的」标成 verse，只影响排版。
      // 在注文处理之后算 —— 索引是按 paras 走的，先算会被后面的段落改动打乱。
      const vst = markVerse(chapters, opts.verse !== false);

      let chars = 0;
      for (const c of chapters) for (const p of c.paras) chars += p.length;
      vols.push({ name: b.name, chapters, chars });
      stats.verse.chapters += vst.chapters;
      stats.verse.lines += vst.lines;
      if (onProgress) onProgress((b.end / lines.length) * 100);
    }

    // ---------------------------------------------------------------- 番外独立成卷 + 卷内再切
    // 测过 7713 本：有「番外/后记」章且 ≥1 万字的 172 本，其中只有 31 本的番外里能找到 ≥3 个子标题，
    // 但就是这 31 本贡献了绝大部分「番外一大坨」：《泡妞低手》24.9 万字 114 段、《蓝白社》8.9 万 6 段。
    // 两条都只在**书末连续**的番外上做（中间穿插的番外不动，否则会打乱阅读顺序）：
    //   ① 末尾连续的番外/后记/感言 → 单独一「番外」卷，正文目录干净；
    //   ② 这些章里若能找到 ≥3 个「番外式编号」（篇名（N）/ 数字. / 一二三、/ 第N点想法 / X之N），
    //      就按它们切开；每段至少 300 字，标题 3~34 字，不像句子。
    const exStats = regroupExtras(vols);
    if (exStats) stats.extra = exStats;

    // 三级目录：给章挂小节（找不到就保持 undefined，成品仍是两级）
    stats.sections = attachSections(vols);

    // 章末注删掉的圈码要算进「正文字数」的变化里，否则界面上的字数对不上
    if (stats.notes.marks) stats.bodyChars = Math.max(0, stats.bodyChars - stats.notes.marks);

    // ---------------------------------------------------------------- 实体书扩展
    // 散文集 / 文集 / 传记这类书：章少、单章很大、正文里是「篇名」而不是「第X章」。
    // 严格模式认不出篇名，整本只能切出十几章（《别太单纯，也别太不单纯》14 章、每章 1.3 万字）。
    // 这种书再跑一遍**宽松模式**（篇名走 D-19 无编号短标题判据）通常能切到几十上百篇 ——
    // 实测 336 本非网文里有 90 本明显变好（14→135 章）；对「通篇没有篇名」的书（三体 / 明清十大奇案）
    // 无效，那种情况宽松跑完章数不变，这里保持原结果。
    // 只有「章数 < 60 且最大章 ≥ 1 万字」才试（实测 2026-12-10：网文很少单章上万），且宽松结果必须多出 ≥5 章才采用 —— 避免网文被误扩。
    if (!loose && !opts._extended) {
      let mx = 0, cn = 0;
      for (const v of vols) for (const c of v.chapters) {
        cn++;
        let n = 0;
        for (const para of c.paras || []) if (!IMG_PARA.test(para)) n += para.length;
        if (n > mx) mx = n;
      }
      if (cn > 0 && cn < 60 && mx >= 10000) {
        const r2 = parse(lines, volSpec, onProgress, Object.assign({}, opts, { loose: true, _extended: true }));
        let c2 = 0, junk = 0;
        for (const v of r2.vols) for (const c of v.chapters) {
          c2++;
          if (badExtTitle(c.text)) junk++;
        }
        // 宽松结果虽然章多，但标题质量要过关：≤2 字、「1.」开头、括号开头、超长标题
        // 占超过 10% 就不采用 —— 《刁蛮公主》（99%）、《酒国》（81%）、《三体》（15%）
        // 就是这么被挡回去的：宁可不切，也不要一本目录里全是「一」「二」「三」。
        if (c2 >= cn + 5 && junk / c2 <= 0.10) return r2;
      }
    }

    return { vols, stats, loose };
  }

  // ---------------------------------------------------------------- 番外
  const RE_EXTRA_TITLE = /^(?:番外|后记|尾声|终章|最终章|完本感言|作者的话|附录|外传|彩蛋|写在)/;
  const RE_EXTRA_SUB = [
    /^[^\s　]{2,8}\s*[（(【\[]\s*[0-9一二三四五六七八九十]{1,3}\s*[）)】\]]$/,   // 星汉篇（1）
    /^关于[^，。]{2,20}的?第?[一二三四五六七八九十0-9]{1,3}[点篇章节][^，。]{0,16}$/,  // 关于山海经的第X点想法
    /^[0-9]{1,3}\s*[.、．]\s*\S{2,20}$/,                                        // 1. xxx
    /^[一二三四五六七八九十]{1,3}\s*[、.．]\s*\S{2,20}$/,                         // 一、xxx
    /^[^\s　]{2,10}之[一二三四五六七八九十0-9]{1,3}\s*[:：]?\s*\S{0,18}$/,          // 巫殇之三：xxx
  ];
  function extraSubHit(t) {
    if (!t || t.length < 3 || t.length > 34) return false;
    // 带句读的一律不算小标题：《蓝白社》番外里「至于古希腊，百分之五十以上的文献…」
    // 会被「X之N」误撞（「百分之五十」里的「之」+「五」），一刀切掉句读最省事。
    if (/[，。！？…；]/.test(t)) return false;
    return RE_EXTRA_SUB.some((re) => re.test(t));
  }
  // 返回 { vols: 改动后的卷数, moved: 挪进番外卷的章数, split: 新切出的章数 }
  function regroupExtras(vols) {
    if (!vols || !vols.length) return null;
    const last = vols[vols.length - 1];
    const chs = last.chapters;
    // 从最后一章往前，收集连续的书末番外
    let i = chs.length - 1;
    const tail = [];
    while (i >= 0 && RE_EXTRA_TITLE.test(chs[i].text || '')) { tail.unshift(chs[i]); i--; }
    if (!tail.length) return null;
    // 番外章至少要 1 万字才有必要处理（小番外保持原样，别把目录切碎）
    const totalChars = tail.reduce((a, c) => a + (c.paras || []).join('').length, 0);
    if (totalChars < 10000) return null;

    let split = 0;
    const out = [];
    for (const c of tail) {
      const para = (c.paras || []);
      const idx = [];
      for (let k = 0; k < para.length; k++) if (extraSubHit(para[k].trim())) idx.push(k);
      if (idx.length < 3) { out.push(c); continue; }
      // 按子标题切段：每个子标题开一段，标题就是那一行；第一个子标题之前的内容
      // （通常是「番外」声明或引言）单独成段，沿用原章名 —— 段落一条都不能丢。
      const pieces = [];
      if (idx[0] > 0) {
        pieces.push({
          text: c.text || '番外',
          paras: para.slice(0, idx[0]),
          num: null, special: true, kind: 'special',
        });
      }
      for (let gi = 0; gi < idx.length; gi++) {
        const from = idx[gi];
        const to = gi + 1 < idx.length ? idx[gi + 1] : para.length;
        pieces.push({
          text: para[from].trim(),
          paras: para.slice(from + 1, to),
          num: null, special: true, kind: 'special',
        });
      }
      // 太碎的段并不回去：只保留有正文的段，标题段就算空正文也留着（否则读到一半找不到标题）
      if (pieces.length < 3) { out.push(c); continue; }
      pieces.forEach((x) => out.push(x));
      split += pieces.length - 1;
    }
    // 没有切出东西、番外本来就只有一章 → 不值得为它单开一卷（否则每本书都多一个「番外」卷）
    // 只有**真的切出声**了才单开番外卷：番外本来就有 2~3 章的书不动（否则每本书都多一个卷）
    if (split === 0) return null;
    // 只把番外章从原卷里摘出来，原卷剩下的章一个都不能动
    const keep = chs.slice(0, chs.length - tail.length);
    if (keep.length) {
      last.chapters = keep;
      last.chars = keep.reduce((a, c) => a + (c.paras || []).join('').length, 0);
    } else {
      vols.pop();
    }
    vols.push({ name: '番外', chapters: out, chars: out.reduce((a, c) => a + (c.paras || []).join('').length, 0) });
    return { vols: vols.length, moved: tail.length, split };
  }

  // 把「完本感言」这类无编号小节从最后一章里摘出来，做成独立章节
  const SPECIALS = ['完本感言', '作者的话', '后记', '尾声', '感言'];
  // ---------------------------------------------------------------- 小节（三级目录）
  // 只在章内部找「节」级标题：第X节 / 一、xxx / （一）xxx。找不到就返回空，成品仍是两级。
  const RE_SEC = [
    /^第[0-9０-９一二三四五六七八九十百零〇]{1,4}\s*节[\s　:：、.．]*(.{0,30})$/,
    /^([一二三四五六七八九十]{1,3})[、.．]\s*(\S.{0,28})$/,
    /^[（(]([一二三四五六七八九十0-9]{1,3})[）)]\s*(\S.{0,28})$/,
  ];

  function findSections(paras) {
    const hits = [];
    for (let i = 0; i < paras.length; i++) {
      const t = String(paras[i] || '').trim();
      if (!t || t.length > 34) continue;
      if (/[。！？；，、]$/.test(t)) continue;          // 标题不以句读收尾
      if (!RE_SEC.some((re) => re.test(t))) continue;
      // 下一段得比标题长一截，否则更像列表项或章末残留
      const next = String(paras[i + 1] || '').trim();
      if (next.length < Math.max(10, t.length + 2)) continue;
      hits.push({ idx: i, title: t });
    }
    return hits;
  }

  /** 给每章挂 c.sections（含开头前言 c.lead）；没找到就保持 undefined，成品仍是两级 */
  function attachSections(vols) {
    let total = 0;
    for (const v of vols || []) {
      for (const c of v.chapters || []) {
        if (!c.paras || c.paras.length < 3) continue;
        const hits = findSections(c.paras);
        if (hits.length < 2) continue;
        const lead = hits[0].idx > 0 ? c.paras.slice(0, hits[0].idx) : [];
        const secs = [];
        for (let k = 0; k < hits.length; k++) {
          const from = hits[k].idx + 1;
          const to = k + 1 < hits.length ? hits[k + 1].idx : c.paras.length;
          secs.push({ text: hits[k].title, paras: c.paras.slice(from, to) });
        }
        c.sections = secs;
        if (lead.length) c.lead = lead;
        total += secs.length;
      }
    }
    return total;
  }

  function splitSpecial(vols) {
    const last = vols[vols.length - 1];
    if (!last || !last.chapters.length) return false;
    const ch = last.chapters[last.chapters.length - 1];
    const idx = ch.paras.findIndex((p) => SPECIALS.indexOf(p.trim()) >= 0);
    if (idx <= 0) return false;
    const body = ch.paras.slice(0, idx);
    const tail = ch.paras.slice(idx + 1);
    last.chapters[last.chapters.length - 1] = { num: ch.num, text: ch.text, paras: body };
    last.chapters.push({ num: 0, text: ch.paras[idx].trim(), paras: tail, unnumbered: true });
    return true;
  }

  // ------------------------------------------------------------ 章末注（圈码批注）
  // T2。中文老书常见体例：正文句末挂一个裸圈码「他走了进来①。」，
  // 章末再用一段段「①注文」把注释交代清楚。旧版把这些全当正文排，成品里读着乱。
  //
  // 只做最保守的那一类，**两个条件必须同时成立，缺一不做**：
  //   ① 章末是一串圈码注文块：①②③… 从①起、号码连续、一直排到本章最后一段；
  //   ② 正文（注文块之前）里确实出现了这些圈码，而且**正文里的每个圈码都在注号集合里**。
  // 为什么要两条并存 —— 真书里「①②③」绝大多数不是注：
  //   《我的细胞监狱》195 行「①.xxx」是系统提示列表（章末也整块出现，但正文里没有标记）；
  //   《希灵帝国》66 行把 ⑦/⑨ 当「等级」「智商」的梗写在句子中间。
  //   只看「章末有圈码块」，前者会被误当注文排版；只看「正文有圈码」，后者会被误删。
  //   两条都不成立时一个字不动，代价是漏做，不是错做。
  // 正文圈码一律「只删不建链」（弹注要 EPUB3 epub:type="noteref"，Kindle 表现没验过，不做）。
  const CIRCLED = '①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳㉑㉒㉓㉔㉕㉖㉗㉘㉙㉚㉛㉜㉝㉞㉟';
  const CIRCLED_AT = new Map();
  for (let i = 0; i < CIRCLED.length; i++) CIRCLED_AT.set(CIRCLED[i], i + 1);
  // 「①注文」；「① 注文」也行；「①.」「①、」「①：」这类**列举写法一律不认**
  // （注释不会用编号列表的分隔符，而列表一定用）。
  const RE_NOTE_ITEM = new RegExp('^([' + CIRCLED + '])\\s*([^\\s.．、,，:：)）].*)$');

  function noteItem(s) {
    const m = RE_NOTE_ITEM.exec(String(s == null ? '' : s).trim());
    if (!m) return null;
    const text = m[2].trim();
    if (text.length < 2) return null;
    return { n: CIRCLED_AT.get(m[1]), text };
  }

  /** 章末注文块：从最后一段往回扫，号码必须 ①、②、③… 连续，且一直顶到章末 */
  function findNoteBlock(paras) {
    const arr = paras || [];
    if (arr.length < 3) return null;                 // 至少「正文 + 两条注」
    const items = [];
    let k = arr.length - 1;
    while (k >= 0) {
      const it = noteItem(arr[k]);
      if (!it) break;
      items.unshift(it);
      k--;
    }
    if (items.length < 2) return null;
    for (let i = 0; i < items.length; i++) if (items[i].n !== i + 1) return null;
    return { from: k + 1, items };
  }

  /** 删正文里的裸圈码：一段里只有一个、不在行首、且号码确实有注 → 删。
   *  一段里有两个以上（列举）、行首（列表项）、号码没有注 → 一律不动。 */
  function stripNoteMarks(paras, from, nset) {
    let removed = 0;
    for (let i = 0; i < from; i++) {
      const p = String(paras[i]);
      const at = [];
      for (let k = 0; k < p.length; k++) if (CIRCLED_AT.has(p[k])) at.push(k);
      if (at.length !== 1) continue;
      const pos = at[0];
      if (pos === 0) continue;
      if (!nset.has(CIRCLED_AT.get(p[pos]))) continue;
      const out = (p.slice(0, pos) + p.slice(pos + 1)).trim();
      if (out.length < 2) continue;                  // 删完只剩个标点就不是「标记」了
      paras[i] = out;
      removed++;
    }
    return removed;
  }

  /** 对一卷的章节做章末注处理；就地改 paras，返回 { chapters, items, marks } */
  function attachNotes(chapters) {
    const stat = { chapters: 0, items: 0, marks: 0 };
    for (const c of chapters || []) {
      const nb = findNoteBlock(c.paras);
      if (!nb) continue;
      const nset = new Set(nb.items.map((x) => x.n));
      let foreign = false;                           // 正文里冒出「没有注文的圈码」
      let refs = 0;
      for (let i = 0; i < nb.from && !foreign; i++) {
        const p = String(c.paras[i]);
        for (let k = 0; k < p.length; k++) {
          const n = CIRCLED_AT.get(p[k]);
          if (n == null) continue;
          if (!nset.has(n)) { foreign = true; break; }
          refs++;
        }
      }
      if (foreign || !refs) continue;                // 两个条件只成立一个 → 整章不动
      const marks = stripNoteMarks(c.paras, nb.from, nset);
      if (!marks) continue;                          // 一个都没删（圈码都在行首）→ 不当注文排版
      c.noteCount = nb.items.length;                 // epub.js 只认这个数：段数对不上就不排版
      stat.chapters++;
      stat.items += nb.items.length;
      stat.marks += marks;
    }
    return stat;
  }

  // ---------------------------------------------------------------- 重复章（T3）/ 诗词（T4）
  // 内容级重复章：源文件把同一章印两遍时，旧版会把第二遍当成「页眉 + 续写」接进上一章，
  // 结果正文里出现一长串拼起来的怪段落。现在整块认出来直接跳过 —— 判据只有一条：
  // **同卷、相邻、同号、同题、逐段清理后一字不差**。不做相似度（相似度会误合并）。
  // 诗词：只标样式，不动一个字。逐行判据 = 行首两个全角空格 + ≤24 字 + 以逗号类收尾
  // + 不含引号/冒号（对话不算诗）；连续 ≥2 行、且各行字数相近才算一首。
  const PUNCT_ALL = /[。！？；…，、,.“”‘’「」『』：:（）()《》〈〉—·!?;."']/g;
  function coreLen(s) { return String(s).replace(PUNCT_ALL, '').length; }

  // 一行「像不像诗句」：判断的是**原始行**——parse 里先 trim 了，缩进信息只在 raw 上。
  const RE_VERSE_IND = /^[\u3000 ]{2,}/;
  // 候选形状：缩进两格 + ≤24 字 + 不含引号/冒号（对话与「他说：」都不算诗）
  function verseIndent(raw, s) {
    if (!s || s.length > 24) return false;
    if (!RE_VERSE_IND.test(String(raw))) return false;
    if (/[“”「」『』"']/.test(s)) return false;
    if (s.indexOf('：') >= 0) return false;
    return coreLen(s) >= 4;
  }
  // 诗句的中间行以逗号类收尾，整首的最后一句以句号类收尾
  function verseText(s) { return /[，、；]$/.test(String(s)) && verseIndent('　　', s); }
  function verseTail(s) { return /[。！？…]$/.test(String(s)) && verseIndent('　　', s); }

  /** 把连续诗句标成 c.verse（paras 的下标数组）。字一个都不改，只给排版层一个凭据。 */
  // 诗行形状：缩进、<=24 字、无引号/冒号/括注、以标点收尾、去标点 4~14 字
  // 注意这**不区分**逗号还是句号 —— 绝句律诗是「上句逗号、下句句号」交替，
  // 只认逗号行会让整首诗一行都认不出来（《大道争锋》开篇诗 4 行全漏）。
  const unquote = (x) => String(x).replace(/^[\u201C\u300C\u300E"']+/, '').replace(/[\u201D\u300D\u300F"']+$/, '');
  const RE_POEM_END = /[\uFF0C\u3001\uFF1B\u3002\uFF01\uFF1F\u2026]$/;
  function verseShape(s) {
    if (!s || s.length > 30) return false;
    // 首尾引号可以剥（书中常见 吟道：“…”），剥完中间还有引号就是对话
    const t = unquote(s);
    if (/[\u201C\u201D\u300C\u300D\u300E\u300F"']/.test(t)) return false;
    if (t.indexOf('\uFF1A') >= 0) return false;
    if (/[\uFF08(]/.test(t)) return false;
    if (!RE_POEM_END.test(t)) return false;
    const n = coreLen(t);
    return n >= 4 && n <= 14;
  }
  function verseLine(raw, s) { return verseIndent(raw, s) && verseShape(s); }
  // parse 打 _v 标记用这个：只判「原始行缩进 + 短」，内容判据留到 markVerse 成段时再做
  // （引号里的诗要成段才认得出来，逐行就否掉会漏掉「吟道：“…”」开头的整首）
  function verseTag(raw, s) {
    if (!s || s.length > 24) return false;
    if (!RE_VERSE_IND.test(String(raw))) return false;
    return coreLen(s) >= 4;
  }

  /** 把连续诗句标成 c.verse（paras 的下标数组）。字一个都不改，只给排版层一个凭据。 */
  // 「做歌曰：“混沌辟生无贵贱，岂叫神人坐金殿……”」——
  // 诗句内嵌在叙述段里（整段以冒号 + 引号收尾），缩进与整行判据一辈子也认不到它。
  // 拆法：叙述留一段，引号里的句子按标点每两句一行，**一个字符都不增删**（只把断行挪到标点后）。
  // 空白也要捕获（冒号与引号之间、收尾引号之后），否则拆完会少掉一个空格 ——
  // 实测《大道争锋》开关前后字数差 1，就是这里丢的。拆段原则是**一个字符都不能少**。
  const RE_INLINE = /^(.*[\uFF1A:])([\s\u3000]*)([\u201C"])([^\u201C\u201D\u300C\u300D\u300E\u300F"]{10,})([\u201D"])([\s\u3000]*)$/;
  // 分句：文字后面跟**一串**标点（省略号是「……」两个字符，只吃一个会掉字）
  const RE_CLAUSE = /[^\uFF0C\u3001\uFF1B\u3002\uFF01\uFF1F\u2026]+[\uFF0C\u3001\uFF1B\u3002\uFF01\uFF1F\u2026]+/g;
  /** 引号里这段是不是「整齐的诗」：偶数个分句（4 / 6 / 8）、全是五言或七言、除末句外都逗号收尾 */
  function poemClauses(q) {
    const raw = String(q);
    const parts = raw.match(RE_CLAUSE);
    if (!parts || parts.length < 4 || parts.length % 2) return null;
    // 分句拼回去必须与引号内原文一模一样 —— 差一个标点都不行（「……」曾掉过一个 …）
    if (parts.join('') !== raw) return null;
    const lens = parts.map(function (x) { return coreLen(x); });
    const L = lens[0];
    // 律诗绝句是「齐言」：每个分句字数一字不差。差一个字就松成对白了
    // （实测《大道争锋》里「却是我误言了，张君说得是，在下今日此来，却是另有一事。」
    //   6/5/6/6 只差 1 个字，按「±1」放行就整段被当诗居中）
    if (!lens.every(function (x) { return x === L; })) return null;
    if (L !== 5 && L !== 7) return null;                             // 只认五言 / 七言；词与古风放过
    if (!/[\u3002\uFF01\uFF1F\u2026]$/.test(parts[parts.length - 1])) return null;
    const commaN = parts.filter(function (x) { return /[\uFF0C\u3001\uFF1B]$/.test(x); }).length;
    if (commaN < parts.length - 1) return null;                      // 除末句外应该都是逗号收尾
    // 白话对白的尾巴：了 / 的 / 吗 / 呢 / 吧 / 啊 / 么 —— 诗句几乎不会这么收
    if (parts.some(function (x) { return /[\u4E86\u7684\u5417\u5462\u5427\u554A\u4E48\u5440]$/.test(x.replace(/[\uFF0C\u3001\uFF1B\u3002\uFF01\uFF1F\u2026]$/, '')); })) return null;
    // 同一句里「你」「我」都出现，是两人对话（《大道争锋》「我听你方才言论，似论及栖霞仙子，
    // 观你们行途匆匆，又是要往哪里去？」四句七个字，光看字数会误判成七言绝句）
    const q2 = String(q);
    if (q2.indexOf('\u4F60') >= 0 && q2.indexOf('\u6211') >= 0) return null;
    return parts;
  }
  /** 就地拆段：返回「已确定要标诗」的新下标数组；没拆就返回 null（不动 c.paras） */
  function splitInlinePoem(c) {
    const ps = c.paras || [];
    if (!ps.length) return null;
    const fl = c._v || [];
    const out = [], vout = [], marks = [];
    for (let i = 0; i < ps.length; i++) {
      const m = RE_INLINE.exec(ps[i]);
      const parts = m ? poemClauses(m[4]) : null;
      if (!parts) { out.push(ps[i]); vout.push(!!fl[i]); continue; }
      out.push(m[1] + m[2]);                // 叙述部分（含冒号与后面的空白），原样留一段
      vout.push(false);
      const lines = [];
      for (let k = 0; k < parts.length; k += 2) lines.push(parts.slice(k, k + 2).join(''));
      lines[0] = m[3] + lines[0];           // 开引号跟着第一行
      lines[lines.length - 1] += m[5] + m[6]; // 收引号与尾部空白跟着末行
      for (const ln of lines) { marks.push(out.length); out.push(ln); vout.push(true); }
    }
    if (!marks.length) return null;
    c.paras = out;
    c._v = vout;
    return marks;
  }

  /** 把连续诗句标成 c.verse（paras 的下标数组）。字一个都不改，只给排版层一个凭据。 */
  function markVerse(chapters, on) {
    const st = { chapters: 0, lines: 0 };
    for (const c of chapters || []) {
      let ps = c.paras || [];
      let fl = c._v || [];
      if (!on) { delete c._v; continue; }
      // 硬换行排版的书（源文件按标点断行，一段切成好几行）不能标诗：
      // 那种书里「缩进 + 短 + 逗号收尾」是正文的常态，一整章按诗排会把正文全居中
      // （《深夜书屋》实测：短行占比中位 0.51，正常书只有 0.03~0.07）
      if (ps.length >= 8) {
        let shortish = 0;
        for (const p of ps) if (p.length <= 24 && /[\uFF0C\u3001\uFF1B\u3002]$/.test(p)) shortish++;
        if (shortish / ps.length > 0.32) { delete c._v; continue; }
      }
      // 先拆「诗句藏在叙述段里」的，再按连续短行成首（拆完 ps / fl 都换了新数组）
      const forced = splitInlinePoem(c) || [];
      ps = c.paras;
      fl = c._v || [];
      const hits = [];
      let run = [];
      const flush = () => {
        // 尾巴上「不是句号类收尾」或「字数跟首句差得远」的行剥掉：
        // 诗后面常紧跟一句短话（「说完就走了。」「杀！杀！杀！」），不该因为它整首丢掉
        const allCommaOf = (arr) => arr.length >= 4 &&
          arr.every(function (k) { return /[\uFF0C\u3001]$/.test(unquote(ps[k])); });
        while (run.length >= 4) {
          if (allCommaOf(run)) break;                  // 整段没句号 = 诗被截断，别再剥了
          const last = run[run.length - 1];
          // 诗是「上句逗、下句句」交替；连着两句都以句号类收尾，后一句多半是正文
          const twoEnd = run.length >= 2 &&
            /[\u3002\uFF01\uFF1F\u2026]$/.test(unquote(ps[run[run.length - 2]]));
          const okTail = /[\u3002\uFF01\uFF1F\u2026]$/.test(unquote(ps[last])) && !twoEnd;
          const okLen = Math.abs(coreLen(ps[last]) - coreLen(ps[run[0]])) <= 1;
          if (okTail && okLen) break;
          run.pop();
        }
        if (run.length >= 4) {
          const L = coreLen(ps[run[0]]);
          const sameLen = run.every(function (k) { return Math.abs(coreLen(ps[k]) - L) <= 1; });
          // 至少两句是逗号/分号收尾 —— 纯「短句+句号」的连排是正文，不是诗
          const commaN = run.filter(function (k) { return /[\uFF0C\u3001]$/.test(unquote(ps[k])); }).length;
          // 整首以句号类收尾
          const tailOk = /[\u3002\uFF01\uFF1F\u2026]$/.test(unquote(ps[run[run.length - 1]]));
          // 编号名单：「3项芷茗，/4奚梦琰，」行首数字递增
          const nums = run.map(function (k) {
            const m = /^(\d{1,3})/.exec(ps[k]); return m ? +m[1] : NaN;
          }).filter(function (x) { return !isNaN(x); });
          const seqOk = !(nums.length >= 2 && nums.every(function (x, i) { return i === 0 || x > nums[i - 1]; }));
          const okMain = tailOk && commaN >= 2;
          const okCut = allCommaOf(run) && commaN === run.length;
          if (sameLen && seqOk && L >= 4 && L <= 16 && (okMain || okCut)) {
            for (const k of run) hits.push(k);
          }
        }
        run = [];
      };
      for (let i = 0; i < ps.length; i++) {
        if (fl[i] && verseShape(ps[i])) { run.push(i); continue; }
        flush();
      }
      flush();
      delete c._v;
      // 拆出来的那几行已经确定是诗，别再被「连续短行」判据二次否决；合并去重后一起标
      const all = [...new Set(forced.concat(hits))].sort(function (a, b) { return a - b; });
      if (all.length) {
        c.verse = all;
        st.chapters++;
        st.lines += all.length;
      }
    }
    return st;
  }

  /** 一个章块清理后的正文（空行 / 分隔线 / 广告行都不算内容） */
  function blockBody(lines, from, to, adFreq, cleanAds) {
    const out = [];
    for (let i = from; i < to; i++) {
      const s = lines[i].trim();
      if (!s) continue;
      if (isSep(s)) continue;
      if (adFreq && isAdLine(s, adFreq)) continue;
      const t = cleanText(s, cleanAds);
      if (t) out.push(t);
    }
    return out;
  }

  /** 卷内相邻重复章：返回 { skip: 要整块跳过的行下标, hits: 报告用 } */
  function findDupBlocks(lines, bounds, loose, lctx, adFreq, cleanAds) {
    const skip = new Set();
    const hits = [];
    for (const b of bounds || []) {
      const heads = [];
      for (let i = b.start; i < b.end; i++) {
        const s = lines[i].trim();
        if (!s || isSep(s)) continue;
        const c = headCandidate(s, loose, lctx, i);
        if (c && c.kind !== 'special' && c.num != null) heads.push({ i, c });
      }
      for (let k = 1; k < heads.length; k++) {
        const A = heads[k - 1];
        const B = heads[k];
        if (A.c.num !== B.c.num) continue;
        if (tidyText(A.c.title) !== tidyText(B.c.title)) continue;
        const endB = k + 1 < heads.length ? heads[k + 1].i : b.end;
        const bodyA = blockBody(lines, A.i + 1, B.i, adFreq, cleanAds);
        if (bodyA.length < 2) continue;              // 只有一段的「重复」太容易撞，不做
        const bodyB = blockBody(lines, B.i + 1, endB, adFreq, cleanAds);
        if (bodyA.length !== bodyB.length) continue;
        let same = true;
        for (let x = 0; x < bodyA.length; x++) {
          if (bodyA[x] !== bodyB[x]) { same = false; break; }
        }
        if (!same) continue;
        let n = 0, chars = 0;
        for (let i = B.i; i < endB; i++) {
          if (skip.has(i)) continue;
          skip.add(i);
          n++;
          chars += lines[i].trim().length;
        }
        hits.push({ line: B.i + 1, num: B.c.num, paras: bodyA.length, lines: n, chars });
      }
    }
    return { skip, hits };
  }

  // ------------------------------------------------------------ 一身检查 / 体检
  function inspect(text, lines, opts) {
    const sample = lines;
    // 体检也走同一套判定：这本书是严格规则认得出，还是要靠宽松规则
    const loose = !!detectSegments(lines, { minChapters: 3 }).loose;
    const lctx = loose ? buildLooseCtx(lines) : null;
    let ad = 0, sep = 0, cand = 0, blank = 0, maxLen = 0, chars = 0;
    const adSamples = [];
    const freq = buildAdFreq(sample);
    const adMarks = markAdRange(sample, 0, sample.length, freq);
    for (let i = 0; i < sample.length; i++) {
      const s = sample[i].trim();
      if (!s) { blank++; continue; }
      chars += s.length;
      if (s.length > maxLen) maxLen = s.length;
      if (isSep(s)) { sep++; continue; }
      // 章节标题先认（与 parse 同口径）：标题不算广告
      if (headCandidate(s, loose, lctx, i)) { cand++; continue; }
      if (adMarks[i]) {
        ad++;
        if (adSamples.length < ((opts && opts.sampleLimit) || 8)) adSamples.push({ line: i + 1, text: s.slice(0, 60) });
        continue;
      }
    }
    // 编号回退次数
    let prev = 0, back = 0;
    const backs = [];
    for (let i = 0; i < lines.length; i++) {
      const s = lines[i].trim();
      if (!s) continue;
      const c = headCandidate(s, loose, lctx, i);
      if (!c || c.num == null) continue;      // 无编号小节不参与回退统计
      if (prev && c.num < prev) {
        back++;
        if (backs.length < 12) backs.push({ line: i + 1, from: prev, to: c.num });
      }
      prev = c.num;
    }
    return {
      bytes: text.length,
      lines: lines.length,
      chars,
      blank,
      maxLen,
      candidates: cand,
      ads: ad,
      seps: sep,
      regression: back,
      regressions: backs,
      adSamples,
      loose,
      singleLine: lines.length <= 8 && maxLen > 1200,
    };
  }

  const api = {
    RE_HEAD, RE_VOL_HEAD, headCandidate, tidyText, cleanText, stripInvisibles,
    decodeBuffer, scoreText, detectSegments, parse, splitSpecial, inspect, isSep, pad,
    splitVolChap, volKey, volTail, isMetaVolName, isBogusVolName, volHeadOf,
    // 广告判定：界面用 isAdLine 列被判定为广告的原始行（与引擎删的完全一致）
    isAdLine, buildAdFreq, markAdRange, AD_LINE, SOFT_RE,
    // 命中的是哪条规则（面板显示用）；用户自定义词表 / 白名单
    adRule: (s, freq) => adRuleOf(s, freq), setAdConfig, getAdConfig,
    AD_SITES: AD,
    // 章末注（T2）：验收脚本与打包器共用同一份判据
    findNoteBlock, noteItem, stripNoteMarks, attachNotes, CIRCLED,
    // 重复章（T3）/ 诗词（T4）：验收脚本直接对付这两个判据
    findDupBlocks, blockBody, verseLine, verseText, verseTail, verseIndent, verseTag, verseShape,
    markVerse, coreLen, poemClauses, splitInlinePoem,
  };

  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.TxtEngine = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
