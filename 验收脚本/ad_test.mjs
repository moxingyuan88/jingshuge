/* ============================================================================
 * ad_test.mjs —— 广告清理验收（T1）
 *
 *   node 验收脚本/ad_test.mjs
 *
 * 覆盖六层：
 *   1. 站点表（整行站名 / 站名 + 域名 / 各种后缀写法）
 *   2. 网址与域名（整行网址 / 裸域名 / 多级子域）
 *   3. 章末标记（只删「本章未完」分页残片；结局标记一律保留）
 *   4. 广告话术 + 段尾残片（cleanText 只删尾巴，正文不动）
 *   5. 重复水印（同书 ≥3 次的同一句）
 *   6. 反例：正文 / 提到站名 / 提到网址 / 求票 —— 一个字都不能删
 *   7. 端到端：造一本夹广告的书，章数不变、只少广告那几行
 *
 * 为什么反例比正例还多：丢字是静默的。正例少一条只是少删一行广告，
 * 反例错一条就是把正文吃掉，而且没人会发现。
 * ========================================================================== */
const E = (await import('../源码/src/engine.js')).default;
const AD = (await import('../源码/src/ad-sites.js')).default;

let pass = 0, fail = 0;
const ok = (cond, msg, extra) => {
  if (cond) { pass++; console.log('  ✓ ' + msg + (extra ? '　' + extra : '')); }
  else { fail++; console.log('  ✗ ' + msg + (extra ? '　' + extra : '')); }
};
const ad = (s) => E.isAdLine(s);
const not = (s) => !E.isAdLine(s);

// ---------------------------------------------------------------- 1. 站点表
console.log('\n【1】站点表：整行站名');
{
  const names = ['笔趣阁', '新笔趣阁', '顶点小说', '精华书阁', '书趣阁', '69书吧', '奇书网',
    '八一中文', '得奇小说网', '多多看书', '56书库', '悠悠书盟', '落秋中文', '笔下文学',
    '去读读', '飞速中文', '世纪文学', '天籁小说', '乐文小说', '书迷楼', '看书网',
    '第九中文', '千千小说', '书荒部落', '小说阅读网', '言情小说吧', '看书堂', '零点看书',
    '梦书中文', '鸟书网', '悠久小说网', '燃文小说网', '全本小说网', '大熊猫文学', '101看书',
    '新天禧小说', '老幺小说网', '速读谷', '小说虎', '天天看小说', '黄易天地', '96读书',
    '东滩小说', '起点中文网', '纵横中文网', '晋江文学城', '番茄小说', '七猫小说'];
  const miss = names.filter((n) => !ad(n));
  ok(miss.length === 0, `${names.length} 家站名单独成行都认得出`, miss.length ? '漏：' + miss.join('、') : '');

  ok(ad('笔趣阁小说网'), '站名 + 后缀「小说网」');
  ok(ad('顶点小说手机版'), '站名 + 后缀「手机版」');
  ok(ad('香书小说手机版'), '站名 + 后缀（香书小说）');
  ok(ad('@精华书阁'), '前面挂 @ 的站名行', '老规则里这条是硬编码的');
  ok(ad('※奇书网'), '前面挂 ※ 的站名行');
}

console.log('\n【2】站点表：站名 + 域名 / 整行网址');
{
  ok(ad('笔趣阁 www.biquge.co'), '站名 + 空格 + 域名');
  ok(ad('顶点小说网：m.dingdian.net'), '站名 + 冒号 + 域名');
  ok(ad('新笔趣阁 https://www.xbiquge.so/0_7/'), '站名 + 完整 https 网址');
  ok(ad('www.biquge.co'), '整行 www 网址');
  ok(ad('https://www.xbiquge.so/0_7/'), '整行 https 网址');
  ok(ad('m.dingdian.net'), '整行手机版域名');
  ok(ad('a.biquge.co'), '多级子域（单字母子域）');
  ok(ad('bd999.cc'), '裸域名 .cc');
  ok(ad('69shuba.com'), '裸域名（69书吧）');
  ok(ad('wx.qq.com'), '普通域名也认（不限于书站）');
}

// ---------------------------------------------------------------- 3. 章末标记
console.log('\n【3】章末标记：保留正文收尾，只清分页提示');
{
  for (const s of ['本章完', '（本章完）', '(本章完).', '本章已完', '（本章未完）', '本章未完']) {
    ok(not(s), `保留非分页章末文字「${s}」`);
  }
  ok(ad('（本章未完，请翻页）'), '括号里带「请翻页」');
  ok(ad('本章未完，点击下一页继续阅读'), '不带括号但含「点击下一页」');

  // ↓ 2026-12-08 全量对照抓出来的误删：结局标记一辈子只出现一次，删了没人会发现
  const keepMarks = [
    ['【全书完】', '「【全书完】」是结局标记'],
    ['（全书完）', '「（全书完）」是结局标记（遮天实测 −5 字）'],
    ['全书完', '「全书完」单独一行'],
    ['全书终', '「全书终」是结局标记'],
    ['（大结局）', '「（大结局）」是结局标记'],
    ['大结局', '「大结局」单独一行'],
    ['（未完待续）', '「（未完待续）」是作者留的钩子（苍青之剑实测 −6 字）'],
    ['未完待续', '「未完待续」单独一行'],
    ['本章未完待续的剧情让他很难受，他合上了书。', '正文里出现「本章未完」'],
  ];
  for (const [s, why] of keepMarks) ok(not(s), why);
}

// ---------------------------------------------------------------- 4. 话术
console.log('\n【4】广告话术');
{
  ok(ad('加入书签，方便阅读'), '「加入书签」');
  ok(ad('一秒记住'), '「一秒记住」');
  ok(ad('一秒记住【顶点小说】'), '「一秒记住【站名】」');
  const wmFreq = E.buildAdFreq(['天才一秒记住本站地址：.。手机版阅读网址：m.', '天才一秒记住本站地址：.。手机版阅读网址：m.', '天才一秒记住本站地址：.。手机版阅读网址：m.']);
  ok(E.isAdLine('天才一秒记住本站地址：.。手机版阅读网址：m.', wmFreq), '真实水印（域名被摘要成 . / m.，靠「同书重复」认）');
  ok(ad('手机版阅读网址'), '「手机版阅读网址」');
  ok(ad('本站域名：www.abc123.com'), '「本站域名 + 域名」');
  ok(ad('最新网址：'), '「最新网址：」（域名被剥掉）');
  ok(ad('下载爱阅'), '「下载爱阅」');
  ok(ad('请退出转码页面，请下载爱阅app 阅读最新章节。'), '带句号的「下载爱阅」（无条件强词）');
  ok(!ad('网站即将关闭'), '不删：无尾巴的「网站即将关闭」可能是正文');
  ok(!ad('网站即将关闭，'), '不删：半强词后只有标点，没有水印尾巴');
  ok(ad('为您提供大神'), '「为您提供大神」');
  ok(ad('换源 app'), '「换源 app」（带空格）');
  ok(ad('换源app'), '「换源app」（不带空格）');
  ok(ad('看《深海余烬》最快更新请浏览器输入-M..COM-到进行查看。'), '「最快更新请浏览器输入」老水印');
  ok(ad('本作品由整理上传~~'), '「本作品由…整理上传」');
  ok(ad('本书由网友上传'), '「本书由网友上传」');
  ok(ad('内容版权归原作者所有'), '「内容版权归」');
  ok(ad('一 秒 记 住'), '拆字水印（字间空格）');
  ok(ad('最.新.小.说'), '拆字水印（字间点号）');
  ok(ad('章节错误，点此举报'), '「章节错误，点此举报」');
  ok(ad('返回目录'), '「返回目录」');
  ok(ad('@精华书阁：。民国奇人：'), '站名 + 冒号的水印残片');
}

console.log('\n【5】段尾残片（cleanText 只删尾巴）');
{
  const t1 = E.cleanText('他转身就走。天才一秒记住本站地址：www.abc.com');
  ok(t1 === '他转身就走。', '段尾水印剥掉，正文留下', t1);
  const t2 = E.cleanText('他转身就走。（本章未完！）');
  ok(t2 === '他转身就走。', '段尾「（本章未完！）」分页残片剥掉', t2);
  const t2b = E.cleanText('他转身就走。（本章完）');
  ok(t2b === '他转身就走。（本章完）', '段内「（本章完）」不剥（整行才是章末标记）', t2b);
  const t3 = E.cleanText('他转身就走。');
  ok(t3 === '他转身就走。', '正常段尾一个字不动', t3);
  const t4 = E.cleanText('他说：请记住本书首发域名这事很重要，别忘了。');
  ok(t4 === '他说：请记住本书首发域名这事很重要，别忘了。', '句中的水印字样不剥（只认段尾）', t4);
}

// ---------------------------------------------------------------- 6. 重复水印
console.log('\n【6】重复水印（同书 ≥3 次）');
{
  const lines = [
    '第一章 起', '正文第一段内容。',
    '本站所有小说为转载作品', '正文第二段。',
    '本站所有小说为转载作品', '正文第三段。',
    '本站所有小说为转载作品', '正文第四段。',
  ];
  const freq = E.buildAdFreq(lines);
  ok(E.isAdLine('本站所有小说为转载作品', freq), '重复 3 次的站名水印 → 认');
  ok(!E.isAdLine('本站所有小说为转载作品'), '不传 freq 时不认（单看这一行没特征）');
  ok(!E.isAdLine('他转身就走。', freq), '重复的正文短句不认');
  // 只在 2 次时别删
  const f2 = E.buildAdFreq(['本站所有小说为转载作品', '本站所有小说为转载作品', '正文。']);
  ok(!E.isAdLine('本站所有小说为转载作品', f2), '只重复 2 次不认（防误删）');
}

// ---------------------------------------------------------------- 7. 反例
console.log('\n【7】反例：正文一个字都不能删');
{
  const keep = [
    ['网站即将关闭', '半强词没有水印尾巴且没有重复佐证'],
    ['他打开电脑，输入 www.biquge.co 看了看，觉得没什么意思。', '正文里提到网址（长句）'],
    ['他打开 biquge.co 看了一会儿。', '正文里提到域名（有句号）'],
    ['请收藏这幅画。', '「请收藏」不是广告'],
    ['我要举报他。', '「举报」不是广告'],
    ['顶点在哪里？', '「顶点」在正文里'],
    ['顶点，一步就登顶，轻松的像喝水一样。', '「顶点，」开头的正文（实测误删过）'],
    ['他站在顶点的位置向下望，风很大。', '「顶点的位置」正文'],
    ['笔趣阁少年', '「笔趣阁」开头的正文'],
    ['他加入了书签群。', '「加入了书签」不是「加入书签」'],
    ['“一秒记住。”他说。', '带引号的短句不是广告'],
    ['他看了手机版阅读。', '「手机版阅读」在句子里'],
    ['这书由他整理过一遍。', '「整理」在正文里'],
    ['注意：在兑奖前请勿把中奖票根分享至书友群或书友圈中，避免冒领。', '含「书友群」的正文（实测误删过）'],
    ['他掏出一张月票递过去。', '「月票」在正文里'],
    ['我在看书。', '「书」不是广告特征'],
    ['网上说这件事不简单。', '「网」不是广告特征'],
    ['第一卷第3章 风起', '章节标题'],
    ['第三卷 大结局 第12章 归途', '标题里带「大结局」'],
    ['他说这本书的内容版权归作者所有，不许转载。', '「内容版权归」在长句里'],
    ['更新最快的还是他。', '「更新最快」在句子里（有标点）'],
    ['全书完这三个字写在最后一页的角落里。', '正文提到「全书完」'],
    ['这就是大结局吗？', '问句里的「大结局」'],
  ];
  let bad = 0;
  for (const [s, why] of keep) {
    if (ad(s)) { bad++; console.log('    ✗ 误删：' + s); }
    ok(!ad(s), why);
  }
  ok(bad === 0, '全部反例都没被删', bad ? bad + ' 条误删' : '');
}

// ---------------------------------------------------------------- 8. 数据表健康
console.log('\n【8】数据表健康');
{
  ok(AD.NAMES.length >= 100, '站名 ≥100 家', AD.NAMES.length + ' 家');
  ok(AD.PHRS.length + AD.WEAK_PHRS.length >= 40, '话术 ≥40 条（强 + 弱）',
    AD.PHRS.length + ' 强 + ' + AD.WEAK_PHRS.length + ' 弱');
  ok(AD.DOMAINS.length >= 40, '域名根 ≥40 个', AD.DOMAINS.length + ' 个');
  const dup = AD.NAMES.filter((n, i) => AD.NAMES.indexOf(n) !== i);
  ok(dup.length === 0, '站名无重复', dup.join('、'));
  ok(AD.NAMES.every((n) => n && n.length >= 2), '站名都 ≥2 字（防单字误伤）');
  const phDup = AD.PHRS.filter((n, i) => AD.PHRS.indexOf(n) !== i);
  ok(phDup.length === 0, '话术无重复', phDup.join('、'));
  ok(!AD.PHRS.includes('举报') && !AD.PHRS.includes('请收藏'),
    '裸「举报」「请收藏」不在话术表里（会误删正文）');
}

// ---------------------------------------------------------------- 9. 端到端
console.log('\n【9】端到端：夹广告的 5 章');
{
  const lines = [];
  for (let c = 1; c <= 5; c++) {
    lines.push(`第${c}章 标题${c}`);
    lines.push('这一章正文第一段，写了主角出门的过程。');
    lines.push('（本章完）');
    lines.push('（本章未完，请翻页）');
    lines.push('一秒记住【顶点小说】 www.dingdian.net');
    lines.push('加入书签，方便阅读');
    lines.push('这一章正文第二段，主角到达目的地并和人交谈。');
    lines.push('');
  }
  const before = lines.length;
  const r = E.parse(lines, null, null, { removeAds: true, removeSeps: true, joinHeaders: true });
  E.splitSpecial(r.vols);
  let ch = 0, chars = 0;
  for (const v of r.vols) { ch += v.chapters.length; chars += v.chars || 0; }
  ok(ch === 5, '5 章一个不少', '实得 ' + ch);
  ok(r.stats.ads === 15, '15 行广告全删（每章 3 行）', '实得 ' + r.stats.ads);
  const body = r.vols.flatMap((v) => v.chapters.flatMap((c) => c.paras)).join('\n');
  ok(body.includes('这一章正文第一段'), '正文第一段还在');
  ok(body.includes('（本章完）'), '本章完作为正文收尾保留');
  ok(body.includes('这一章正文第二段'), '正文第二段还在');
  ok(!body.includes('一秒记住'), '广告行不在成品里');
  ok(!body.includes('本章未完'), '章末标记不在成品里');
  ok(lines.length === before, '源文本没被改动（引擎只读）', before + ' 行');

  // 关掉 removeAds：广告行应该留在正文里（用户手动选「保留」）
  const r2 = E.parse(lines, null, null, { removeAds: false, removeSeps: true, joinHeaders: true });
  E.splitSpecial(r2.vols);
  const body2 = r2.vols.flatMap((v) => v.chapters.flatMap((c) => c.paras)).join('\n');
  ok(body2.includes('一秒记住') || body2.includes('加入书签'), '关掉「清理广告」后广告行留在成品里');
  ok(r2.stats.ads === 0, '关掉时不计数', '实得 ' + r2.stats.ads);
}

// ---------------------------------------------------------------- 10. inspect
console.log('\n【10】体检（inspect）口径与导出一致');
{
  const lines = [
    '第1章 起',
    '正文一段。',
    '一秒记住【笔趣阁】',
    '第2章 承',
    '正文二段。',
    '（本章未完！）',
  ];
  const ins = E.inspect(lines.join('\n'), lines);
  const r = E.parse(lines, null, null, { removeAds: true });
  ok(ins.ads === r.stats.ads, '体检的广告数 = 导出时删的行数', '体检 ' + ins.ads + ' / 导出 ' + r.stats.ads);
  ok(ins.adSamples.length === ins.ads, '样本条数与计数一致', ins.adSamples.length + ' 条');
  ok(String(ins.adSamples[0].text).includes('一秒记住'), '样本第一条是那句水印',
    ins.adSamples[0] ? ins.adSamples[0].text : '无');
  const residue = ['第1章 起', '正文起。', '一秒记住【笔趣阁】', '请记住本书', '一秒记住【笔趣阁】', '第2章 承', '正文承。'];
  const residueInspect = E.inspect(residue.join('\n'), residue);
  const residueParse = E.parse(residue, null, null, { removeAds: true });
  ok(residueInspect.ads === residueParse.stats.ads, '体检与导出都计入夹在水印间的残片', residueInspect.ads + ' / ' + residueParse.stats.ads);
}

// ---------------------------------------------------------------- 11. 外部评估回归
console.log('\n【11】外部评估回归：误删 / 漏识别 / 章节标题 / 关清理不改字');
{
  // 报告列的 11 句正文：10 句必须留；「网站即将关闭」整行原本就是本套认定的水印（见【5】），保持删除
  const keep = [
    ['本站域名备案信息如下。', '强话术 + 句号是叙述句'],
    ['请记住本书首发域名这事很重要。', '强话术 + 句号是叙述句'],
    ['3秒记住这个公式', '「秒记住」后面不是水印形态'],
    ['10秒记住这段话', '「秒记住」后面不是水印形态'],
    ['3秒记住！', '「秒记住」带感叹号'],
    ['换源 app 之后', '半强词后面不是水印形态'],
    ['“你下载爱阅app了吗？”他问。', '带引号问句里的「下载爱阅」'],
    ['他在应用商店下载爱阅app，准备看小说。', '叙述句里的「下载爱阅」'],
    ['本站域名是www.abc.com，别忘了。', '水印词 + 域名，但后面跟着叙述分句'],
    ['他读到请记住本书首发域名www.abc.com这句话。', '水印词 + 域名，但整句是叙述句'],
  ];
  for (const [s, why] of keep) ok(!ad(s), '不删：' + why, ad(s) ? '仍被删' : '');

  // 漏识别（外部报告列的那几类）
  const hit = [
    ['关注公众号：读书小站', '社交账号'],
    ['QQ：123456789', '社交账号'],
    ['微信：abc12345', '社交账号'],
    ['书友群：123456', '社交账号'],
    ['abc.top', '新域名整行'],
    ['abc.club', '新域名整行'],
    ['abc.vip/123', '新域名带路径'],
    ['更多精彩小说尽在www.abc.top', '推广句 + 域名'],
    ['看最新章节就上www.abc.com', '推广句 + 域名'],
    ['更多精彩小说，尽在 www.example-novel.com，手机用户请浏览 m.example-novel.com 阅读。', '61–90 字：水印词 + 域名'],
  ];
  for (const [s, why] of hit) ok(ad(s), '认得出：' + why, ad(s) ? '' : '漏了');
  ok(!ad('微信公众号上有人留言说……'), '不删：公众号那句是正文');
  ok(!ad('他关注公众号：读书小站'), '不删：叙述句里的公众号');
  ok(!ad('他在 club 里'), '不删：没有点号的 club');
  ok(!ad('更多精彩小说尽在www.abc.com，他记下了。'), '不删：推广句带句末标点是正文');
  ok(!ad('请记住本书首发域名：www.abc123.com，你记下了吗'), '不删：域名后面跟着叙述分句');
  ok(ad('网站即将关闭，请记住本站网址'), '认得出：半强词后面跟水印词');
  ok(!E.isAdLine('网站即将关闭'), '不删：孤立半强词没有重复佐证');
  const repeatedClose = E.buildAdFreq(['网站即将关闭', '网站即将关闭']);
  ok(E.isAdLine('网站即将关闭', repeatedClose), '认得出：孤立半强词在同书重复出现');
  ok(ad('3秒记住【顶点小说】'), '认得出：秒记住 + 方括号站名');
  ok(ad('3秒记住本站地址'), '认得出：秒记住 + 本站类水印词');
  ok(ad('下载爱阅app'), '认得出：整行下载爱阅 + app');
  ok(ad('请记住本书首发域名：www.abc.com。手机版阅读网址：m.abc.com'), '认得出：两句拼一行的水印');

  // 收紧之后从 45 本真书里找回来的真水印形态（少删一行都不行）
  ok(ad('1秒记住顶点：。'), '认得出：秒记住 + 站名 + 冒号（站名表里没有的站名）');
  ok(ad('实习宠兽饲养员。网站即将关闭，下载爱阅app为您提供大神渔雪的'), '认得出：同一行两个以上强词拼行');
  ok(ad('【稳定运行多年的小说app，媲美老版追书神器，老书虫都在用的换源App，huanyuanapp.com】'), '认得出：方括号块里话术 + 域名');
  ok(ad('网页版章节内容慢，请下载爱阅app阅读最新内容'), '认得出：下载爱阅 + 阅读最新内容');
  ok(!ad('3秒记住这句话。'), '不删：秒记住 + 叙述句');
  ok(!ad('（他读到请记住本书首发域名www.abc.com这句话。）'), '不删：方括号里的叙述句');

  // 不丢字：上面 10 句反例放进一本书里解析，成品里必须逐句都在（正文或章标题里）
  const inv = ['第1章 起', '正文起。', ...keep.map(([s]) => s), '第2章 承', '正文承。'];
  const ri = E.parse(inv, null, null, { removeAds: true, removeSeps: true, joinHeaders: true });
  const allText = ri.vols.flatMap((v) => v.chapters.flatMap((c) => [c.text, ...c.paras])).join('\n');
  const lost = keep.filter(([s]) => !allText.includes(s));
  ok(lost.length === 0, '不丢字：10 句反例在成品里逐句都在', lost.map(([s]) => s).join(' ｜ '));

  // 章节标题先认：标题里带广告词也不能把整章吃掉
  const book = ['第1章 网站即将关闭', '正文一。', '第2章 3秒记住这个公式', '正文二。', '第3章 正常标题', '正文三。'];
  const r = E.parse(book, null, null, { removeAds: true, removeSeps: true, joinHeaders: true });
  const chs = r.vols.reduce((n, v) => n + v.chapters.length, 0);
  const body = r.vols.flatMap((v) => v.chapters.flatMap((c) => c.paras)).join('|');
  ok(chs === 3 && body === '正文一。|正文二。|正文三。', '标题含广告词：3 章 3 段正文都在', chs + ' 章 / ' + body);
  ok(r.stats.ads === 0, '标题不算广告', 'ads=' + r.stats.ads);

  const spamHead = '第一百三十五章 梦境的结束免费阅读：，！';
  const polluted = ['第一章 梦境的结束', '正文开头。', spamHead, '正文续写。', '第二章 早晨', '新章正文。'];
  const cleaned = E.parse(polluted, [{ line: 0, name: '' }], null, { removeAds: true });
  const cleanedChapters = cleaned.vols.flatMap((v) => v.chapters);
  ok(ad(spamHead) && E.headCandidate(spamHead, false) === null, '带「免费阅读：」尾巴的伪章名识别为广告而非标题');
  ok(cleanedChapters.length === 2 && cleaned.stats.ads === 1,
    '伪章名不增加章界且清理数为 1', `${cleanedChapters.length} 章 / ${cleaned.stats.ads} 行`);
  ok(cleanedChapters[0].paras.join('').includes('正文续写。') && !cleanedChapters[0].paras.join('').includes('免费阅读'),
    '清除伪章名但保留其后的正文段落');
  ok(ad('82中文网'), '「82中文网」独立水印行');
  ok(E.cleanText('正文内容。 首发更新@') === '正文内容。', '清理正文末尾的「首发更新@」水印');
  ok(E.cleanText('正文内容。 百度搜索@精华书阁看深海余烬最新章节。') === '正文内容。', '清理插入正文的百度搜索水印');
  ok(E.cleanText('正文内容。@精华\\/书阁j·h·s·s·d·c·o·m首发更新~~(本章未完！)') === '正文内容。', '清理带混淆域名的精华书阁水印尾巴');

  // 关掉「清理广告」：正文与输入逐字一致（只做首尾空白与全角空格归一）
  const src = ['第1章 开头', '开头正文。请记住本书首发域名 www.abc.com', '中间（本章未完！）还有正文。', '结尾正文。'];
  const r2 = E.parse(src, null, null, { removeAds: false, removeSeps: true, joinHeaders: true });
  const out = r2.vols.flatMap((v) => v.chapters.flatMap((c) => c.paras));
  ok(out.length === 3 && out[0] === src[1] && out[1] === src[2] && out[2] === src[3],
    '关清理：正文一个字不改', JSON.stringify(out));

  // 面板与引擎对账：引擎按广告处理的每一行都记进 stats.adLines（面板照着列，不多不少）
  const mk = ['第1章 起', '正文起。', '第2章 承', '正文承。', '1秒记住顶点：。', '第3章 转', '正文转。'];
  const rm = E.parse(mk, null, null, { removeAds: true, removeSeps: true, joinHeaders: true });
  ok((rm.stats.adLines || []).includes(5) && rm.stats.ads === 1,
    'adLines：像标题、编号接不上、又被标成广告的那行也记下来', JSON.stringify(rm.stats.adLines));
  ok(!(rm.stats.adLines || []).includes(1), 'adLines：被收成章节的标题不算广告');
  const mf = ['第1章 起', '正文起。', '一秒记住【顶点小说】', '本站', '一秒记住【顶点小说】', '第2章 承', '正文承。'];
  const rf = E.parse(mf, null, null, { removeAds: true, removeSeps: true, joinHeaders: true });
  ok(rf.stats.adLines.length === 3 && rf.stats.adLines.includes(4),
    'adLines：夹在两条广告之间的水印残片也记下来', JSON.stringify(rf.stats.adLines));
  const rk = E.parse(mk, null, null, { removeAds: false, removeSeps: true, joinHeaders: true, wantAdLines: true });
  ok(rk.stats.ads === 0 && (rk.stats.adLines || []).includes(5),
    '关清理 + wantAdLines：照样列出广告行，但一个不删', JSON.stringify(rk.stats.adLines));
  const rn = E.parse(mk, null, null, { removeAds: false, removeSeps: true, joinHeaders: true });
  ok(rn.stats.adLines === null, '关清理且没要 adLines：跳过扫描');
}

// ---------------------------------------------------------------- 12. 用户词表 / 白名单 / 命中规则
console.log('\n【12】用户自定义广告词 / 白名单 / 命中规则');
{
  // 命中规则：每条规则都有名字（面板「命中规则」一栏显示用）
  const ruleCases = [
    ['笔趣阁', '站名'],
    ['www.biquge.co', '整行网址'],
    ['（本章完）', null],
    ['本站域名：www.abc.com', '话术 + 水印特征'],
    ['1秒记住顶点：。', '秒记住水印'],
  ];
  for (const [s, want] of ruleCases) {
    ok(E.adRule(s) === want, want ? `规则名：${s} → ${want}` : `非广告正文不命中：${s}`, String(E.adRule(s)));
  }
  ok(E.adRule('正文里的一句话。') === null, '规则名：正文返回 null');
  ok(E.adRule('') === null && E.adRule(null) === null, '规则名：空行返回 null');

  // 白名单：整行原文精确匹配 → 永不当广告，段尾残片也不剥
  const tailLine = '他转身就走。请记住本书首发域名 www.abc.com';
  E.setAdConfig({ allow: ['笔趣阁', tailLine] });
  ok(!ad('笔趣阁') && E.adRule('笔趣阁') === null, '白名单：整行站名不再当广告');
  ok(ad('笔趣阁 www.biquge.co'), '白名单：只放行一模一样的整行');
  ok(ad('笔趣阁小说网'), '白名单：带后缀的另一行不受影响');
  ok(E.cleanText(tailLine) === tailLine, '白名单：段尾残片也不剥', E.cleanText(tailLine));
  const rw = E.parse(['第1章 起', '笔趣阁', '正文。'], null, null,
    { removeAds: true, removeSeps: true, joinHeaders: true });
  const wBody = rw.vols.flatMap((v) => v.chapters.flatMap((c) => c.paras));
  ok(rw.stats.ads === 0 && wBody.includes('笔趣阁'), '白名单：解析后这行留在正文里', 'ads=' + rw.stats.ads);
  E.setAdConfig({});
  ok(ad('笔趣阁'), '白名单：清空后恢复原样');
  ok(E.cleanText(tailLine) !== tailLine, '白名单：清空后段尾残片照旧剥掉');

  // 自定义广告词：整行形态 / 行首 + 水印特征；夹着正常句子的一律不删
  E.setAdConfig({ extra: ['某某书坊'] });
  ok(ad('某某书坊') && E.adRule('某某书坊') === '自定义广告词', '自定义词：整行就是它');
  ok(ad('某某书坊。'), '自定义词：整行 + 句号');
  ok(ad('某某书坊【独家首发】'), '自定义词：整行 + 括号注释');
  ok(ad('某某书坊 www.abc.com'), '自定义词：行首 + 域名');
  ok(ad('@某某书坊'), '自定义词：前面挂符号');
  ok(!ad('某某书坊今天很热闹'), '自定义词：后面跟着正常句子不删');
  ok(!ad('某某书坊出品'), '自定义词：后面挂着正常字不删');
  ok(!ad('他去了某某书坊。'), '自定义词：叙述句不删');
  ok(ad('笔趣阁'), '自定义词：内置规则照旧');
  E.setAdConfig({});
  ok(!ad('某某书坊'), '自定义词：清空后不再认');

  // 输入归一：太短 / 太长的词丢掉，空行与 null 丢掉，首尾空白去掉
  const cfg = E.setAdConfig({ extra: ['a', '书坊', 'x'.repeat(31), '  某某书坊  '], allow: ['  笔趣阁  ', '', null] });
  ok(cfg.extra.length === 2 && cfg.extra[0] === '书坊' && cfg.extra[1] === '某某书坊',
    '自定义词：2~30 字才收，其余丢掉', JSON.stringify(cfg.extra));
  ok(cfg.allow.length === 1 && cfg.allow[0] === '笔趣阁', '白名单：去首尾空白、丢空行', JSON.stringify(cfg.allow));
  ok(E.getAdConfig().extra.length === 2, 'getAdConfig：读回来的就是设进去的');
  E.setAdConfig({});
  ok(E.getAdConfig().extra.length === 0 && E.getAdConfig().allow.length === 0, 'getAdConfig：清空后为空');
}

console.log('\n' + '='.repeat(60));
console.log(`广告清理验收　通过 ${pass} / 失败 ${fail}`);
console.log('__JSH_COUNT__=' + pass + '/' + (pass + fail));
process.exit(fail ? 1 : 0);
