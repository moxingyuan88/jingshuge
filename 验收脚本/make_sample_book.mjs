/* ============================================================================
 * make_sample_book.mjs —— 造一本合成测试书
 *
 *   node 验收脚本/make_sample_book.mjs              → 输出 ./样例-合成书.txt
 *   node 验收脚本/make_sample_book.mjs 300 out.txt  → 300 章，写到 out.txt
 *
 * 为什么要有它：验收脚本里有一批套件需要「一本真书」才能跑，而本仓库不分发任何书籍内容。
 * 这个脚本用自己写的句子拼出一本结构完整的书（3 卷 × N 章、每章 12 段、夹两条广告和一条分隔线），
 * 足够让「分章 / 分卷 / 清理 / 排版 / 落盘」这些流程跑起来看，也可以拿来当截图用的样本。
 *
 * **它不是真书**：所有文字都是脚本生成的，没有版权问题，也不会出现在发布版里。
 * 想跑依赖真书的那些套件（regress_engine / e2e 等），还是请你自己的语料 —— 见 `_corpus.mjs`。
 * ========================================================================== */
import fs from 'node:fs';

const chapters = Number(process.argv[2] || 120);
const out = process.argv[3] || '样例-合成书.txt';

const TITLE = '示例：山门纪事';
const AUTHOR = '净书阁验收集';
const VOLS = ['第一卷 入门', '第二卷 试炼', '第三卷 归途'];
const SENT = [
  '山路一直向上，石阶被露水浸得发亮。',
  '他把书册摊在膝上，就着窗缝漏进来的光读了半页。',
  '院子里有人在劈柴，一声一声，很稳。',
  '师父说过的话，他记得最清楚的是那句「别急」。',
  '风从廊下穿过，吹得灯芯一晃，影子跟着挪了半步。',
  '他数着更漏，数到第三遍，外面终于静了下来。',
  '茶凉了，他也没有换，只把杯口转了半圈。',
  '远处的钟声敲了三下，惊起檐上一群灰雀。',
  '她把伞收拢，靠在门边，雨水顺着伞骨滴成一个圈。',
  '天亮之前，这条街只有卖豆浆的人醒着。',
];

const para = (i, seed) => {
  const n = 3 + ((seed + i) % 3);
  let s = '';
  for (let k = 0; k < n; k++) s += SENT[(seed * 7 + i * 3 + k) % SENT.length];
  return '　　' + s;
};

const lines = [TITLE, '', `作者：${AUTHOR}`, '', '简介：一本用来验收的合成书，故事不重要，结构才重要。', ''];
let seed = 1;
const per = Math.max(1, Math.ceil(chapters / VOLS.length));
for (let v = 0; v < VOLS.length; v++) {
  lines.push(VOLS[v], '');
  const nums = [];
  for (let c = 1; c <= per && v * per + c <= chapters; c++) {
    const num = v * per + c;
    lines.push(`第${num}章　${['晨课', '夜读', '下山', '问路', '旧约', '新茶'][num % 6]}${num % 3 === 0 ? '（上）' : ''}`, '');
    for (let p = 0; p < 12; p++) { lines.push(para(p, seed++)); lines.push(''); }
    nums.push(num);
    // 每 7 章夹两条广告 + 一条分隔线，用来试清理规则
    if (num % 7 === 0) {
      lines.push('　　（本章完）');
      lines.push('更多精彩小说，尽在 www.example-novel.com，手机用户请浏览 m.example-novel.com 阅读。');
      lines.push('');
      lines.push('※※※');
      lines.push('');
      lines.push('（求收藏、求推荐票！）');
      lines.push('');
    }
  }
}
fs.writeFileSync(out, lines.join('\r\n') + '\r\n', 'utf8');
console.log(`写好 ${out}：${chapters} 章 / ${VOLS.length} 卷 / ${lines.length} 行`);
