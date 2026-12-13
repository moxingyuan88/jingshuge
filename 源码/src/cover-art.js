/* ============================================================================
 * 净书阁 · 自绘封面
 *
 * 没封面图也能出一张像样的封面：书名 + 作者（没填作者就不加）+ 一方印章，
 * 六款古风版式 × 五套配色，纯前端 canvas，不碰引擎、不动 Rust。
 *
 * 用法（app.js 里）：
 *   await CoverArt.ready(async (id) => bytesOf(id));      // 载入内置字体，失败静默回落系统字体
 *   const { canvas, info } = CoverArt.render({ title, author, tpl, pal });
 *   const blob = await CoverArt.toBlob(canvas, 'image/jpeg', 0.92);
 *   await setCoverFile(new File([blob], 'cover.jpg', { type: 'image/jpeg' }));
 *
 * 约定：
 *   - 画布固定 900×1200（3:4，够大：诊断表不会给「偏小」/「偏宽」）；
 *   - 同一份输入（版式 + 配色 + 书名 + 作者）出同一张图 —— 随机量全走带种子的 PRNG，
 *     验收脚本才能断言像素，而不是每次都不一样；
 *   - 竖排书名：汉字逐字下落，半角字母数字整段顺时针转 90°（竖排里西文的惯例）；
 *   - 书名太长自动分列（右起第一列），字号跟着降，封面上永远放得下；
 *   - 作者为空 → 封面上一个字都不提，只留书名与印章。
 * ========================================================================== */
(function (root) {
  'use strict';

  const W = 900, H = 1200;

  // ------------------------------------------------------------------ 配色
  // base 底色 · base2 底色暗部 · ink 正文墨色 · sub 次要字色 · accent 点缀（朱）
  // gold 泥金 · mount 绫边/裱边 · cloth 布面 · wall 宫墙红 · label 题签纸色
  const PALETTES = [
    { id: 'xuan', name: '宣纸', base: '#EFE6D3', base2: '#DFD3BA', ink: '#2A2420', sub: '#5F5448',
      accent: '#A8322A', gold: '#B08A45', mount: '#4B4038', cloth: '#2E4A5A', wall: '#96322A',
      label: '#F6F0E0', labelInk: '#2A2420' },
    { id: 'silk', name: '绢金', base: '#E7D4A8', base2: '#D6BE8A', ink: '#2B2118', sub: '#6A553B',
      accent: '#9C2B22', gold: '#A9792B', mount: '#5A4526', cloth: '#7A2E26', wall: '#8E2B22',
      label: '#F3E7C8', labelInk: '#2B2118' },
    { id: 'dai', name: '黛青', base: '#2B4453', base2: '#1B2F3B', ink: '#EFE6D0', sub: '#C7BDA6',
      accent: '#C4473A', gold: '#DCBA72', mount: '#16252E', cloth: '#1B2E3A', wall: '#A63A2E',
      label: '#E9E1CC', labelInk: '#1E2A31' },
    { id: 'zhu', name: '朱砂', base: '#8B2A21', base2: '#6B1C16', ink: '#F7E9CC', sub: '#EBCFA6',
      accent: '#E7C067', gold: '#E7C067', mount: '#4E1510', cloth: '#5C1B16', wall: '#8B2A21',
      label: '#F1E0BE', labelInk: '#6B1C16' },
    { id: 'mo', name: '墨黑', base: '#1E1B19', base2: '#121110', ink: '#EDE4CF', sub: '#B9AE9B',
      accent: '#B7402F', gold: '#C9A65C', mount: '#0F0E0D', cloth: '#191817', wall: '#7E261E',
      label: '#E8DFC8', labelInk: '#1E1B19' },
  ];

  // ------------------------------------------------------------------ 版式
  const TEMPLATES = [
    { id: 'horizon', name: '山河远照', hint: '横排大字 · 叠嶂远帆 · 朱日' },
    { id: 'scroll', name: '立轴画卷', hint: '天杆地轴 · 远山淡墨 · 竖排题款' },
    { id: 'bind',   name: '线装题签', hint: '靛蓝布面 · 四眼线装 · 白笺题签' },
    { id: 'jian',   name: '素笺朱栏', hint: '宣纸留白 · 版框界行 · 朱丝栏' },
    { id: 'qinglv', name: '青绿山水', hint: '青峰叠翠 · 江上孤舟 · 朱日' },
    { id: 'gong',   name: '朱墙鎏金', hint: '朱砂底 · 回纹金框 · 锦地暗纹' },
    { id: 'shuimo', name: '水墨寒江', hint: '大留白 · 淡墨远山 · 孤舟飞鸟' },
    { id: 'bamboo', name: '月下风竹', hint: '疏影横斜 · 墨色清润 · 行书题款' },
  ];

  // 字体链：内置字体（CoverSong 等，由 ready() 注册）→ 系统同名/近似字体 → 通用族
  const FONT = {
    song: '"CoverSong","Source Han Serif SC","Noto Serif CJK SC","SimSun","宋体",serif',
    kai:  '"CoverKai","LXGW WenKai","STKaiti","KaiTi","楷体",serif',
    fang: '"CoverFang","FangSong","STFangsong","仿宋",serif',
  };
  const FAM = { song: 'CoverSong', kai: 'CoverKai', fang: 'CoverFang' };
  const fontOf = (k, px) => `${Math.round(px)}px ${FONT[k] || FONT.song}`;

  // ------------------------------------------------------------------ 小工具
  function mulberry32(a) {
    return function () {
      a |= 0; a = (a + 0x6D2B79F5) | 0;
      let t = Math.imul(a ^ (a >>> 15), 1 | a);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  function hashStr(s) {
    let h = 2166136261;
    for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619); }
    return h >>> 0;
  }
  function rgb(hex) {
    const h = String(hex).replace('#', '');
    const n = h.length === 3 ? h.split('').map((c) => c + c).join('') : h;
    return [parseInt(n.slice(0, 2), 16), parseInt(n.slice(2, 4), 16), parseInt(n.slice(4, 6), 16)];
  }
  function rgba(hex, a) {
    const c = rgb(hex);
    return `rgba(${c[0]},${c[1]},${c[2]},${Math.max(0, Math.min(1, a))})`;
  }
  function lum(hex) {
    const c = rgb(hex);
    return (0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]) / 255;
  }
  function rr(cx, x, y, w, h, r) {
    cx.beginPath();
    cx.moveTo(x + r, y);
    cx.arcTo(x + w, y, x + w, y + h, r);
    cx.arcTo(x + w, y + h, x, y + h, r);
    cx.arcTo(x, y + h, x, y, r);
    cx.arcTo(x, y, x + w, y, r);
    cx.closePath();
  }
  function cleanText(s) {
    return String(s || '')
      .replace(/[《》〈〉「」『』【】〔〕()［］\[\]"“”‘’]/g, '')
      .replace(/^[\s·、。：；！？—\-]+|[\s·、。：；！？—\-]+$/g, '')
      .replace(/\s+/g, ' ')
      .trim();
  }

  // ------------------------------------------------------------------ 纸 / 绢 / 布
  function paper(cx, P, R, x, y, w, h, o) {
    o = o || {};
    cx.save();
    cx.beginPath(); cx.rect(x, y, w, h); cx.clip();
    cx.fillStyle = P.base; cx.fillRect(x, y, w, h);
    const g = cx.createLinearGradient(0, y, 0, y + h);
    g.addColorStop(0, rgba(P.base2, 0));
    g.addColorStop(1, rgba(P.base2, o.shade == null ? 0.85 : o.shade));
    cx.fillStyle = g; cx.fillRect(x, y, w, h);

    const n = Math.round((w * h) / 1500);
    for (let i = 0; i < n; i++) {
      const px = x + R() * w, py = y + R() * h, r = 0.4 + R() * 1.3;
      cx.fillStyle = R() < 0.5 ? rgba(P.ink, 0.03 + R() * 0.05) : rgba('#ffffff', 0.05 + R() * 0.07);
      cx.beginPath(); cx.arc(px, py, r, 0, 6.2832); cx.fill();
    }
    const f = Math.round((w * h) / 8500);
    cx.lineWidth = 0.8;
    for (let i = 0; i < f; i++) {
      const px = x + R() * w, py = y + R() * h, a = R() * 6.2832, len = 8 + R() * 28;
      cx.strokeStyle = rgba(P.ink, 0.03 + R() * 0.05);
      cx.beginPath(); cx.moveTo(px, py);
      cx.quadraticCurveTo(px + Math.cos(a) * len * 0.5 + (R() - 0.5) * 9,
        py + Math.sin(a) * len * 0.5 + (R() - 0.5) * 9,
        px + Math.cos(a) * len, py + Math.sin(a) * len);
      cx.stroke();
    }
    if (o.vignette !== false) {
      const vg = cx.createRadialGradient(x + w / 2, y + h * 0.45, Math.min(w, h) * 0.32,
        x + w / 2, y + h / 2, Math.max(w, h) * 0.78);
      vg.addColorStop(0, 'rgba(0,0,0,0)');
      vg.addColorStop(1, o.vig || (lum(P.base) > 0.5 ? 'rgba(60,40,20,0.16)' : 'rgba(0,0,0,0.34)'));
      cx.fillStyle = vg; cx.fillRect(x, y, w, h);
    }
    cx.restore();
  }

  function cloth(cx, P, R, x, y, w, h, a) {
    cx.save();
    cx.beginPath(); cx.rect(x, y, w, h); cx.clip();
    cx.lineWidth = 1;
    for (let i = 0; i < w; i += 4) {
      cx.strokeStyle = rgba('#ffffff', a * (0.4 + R() * 0.9));
      cx.beginPath(); cx.moveTo(x + i, y); cx.lineTo(x + i, y + h); cx.stroke();
    }
    for (let j = 0; j < h; j += 4) {
      cx.strokeStyle = rgba('#000000', a * (0.5 + R() * 0.9));
      cx.beginPath(); cx.moveTo(x, y + j); cx.lineTo(x + w, y + j); cx.stroke();
    }
    cx.restore();
  }

  function lattice(cx, x, y, w, h, color, a, step) {
    cx.save();
    cx.beginPath(); cx.rect(x, y, w, h); cx.clip();
    cx.strokeStyle = rgba(color, a); cx.lineWidth = 1;
    for (let i = -h; i < w + h; i += step) {
      cx.beginPath(); cx.moveTo(x + i, y); cx.lineTo(x + i + h, y + h); cx.stroke();
      cx.beginPath(); cx.moveTo(x + i + h, y); cx.lineTo(x + i, y + h); cx.stroke();
    }
    cx.restore();
  }

  // ------------------------------------------------------------------ 山 / 云 / 日 / 鸟 / 舟
  function blob(cx, cx0, cy0, rx, ry, color, a) {
    cx.save();
    cx.translate(cx0, cy0); cx.scale(1, ry / rx);
    const g = cx.createRadialGradient(0, 0, 0, 0, 0, rx);
    g.addColorStop(0, rgba(color, a));
    g.addColorStop(0.55, rgba(color, a * 0.5));
    g.addColorStop(1, rgba(color, 0));
    cx.fillStyle = g;
    cx.beginPath(); cx.arc(0, 0, rx, 0, 6.2832); cx.fill();
    cx.restore();
  }

  // 山脊：若干高斯峰叠出山峦（左右宽窄不一，一侧陡一侧缓）；谷底再垫一层低频起伏，
  // 不然峰与峰之间会拉出一条笔直的横线，一眼就露馅。
  // 山的画法调过：峰更宽更矮、细碎抖动更小、
  // 填充带一点模糊（淡墨晕开的感觉），金线也调细调淡。
  function ridgePts(R, x0, x1, topY, amp, n, custom) {
    const peaks = [];
    if (custom && custom.length) {
      // 指定峰形：[位置 0~1, 高 0~1, 宽, 左右陡缓(±1)] —— 巨碑式主峰、「一河两岸」远山都靠它摆
      for (const c of custom) peaks.push({ t: c[0], h: c[1], w: c[2], s: c[3] || 1 });
    } else {
      for (let i = 0; i < n; i++) {
        peaks.push({
          t: (i + 0.12 + R() * 0.76) / n,
          h: 0.4 + R() * 0.5,
          w: 0.042 + R() * 0.04,
          s: R() < 0.5 ? -1 : 1,
        });
      }
    }
    const p1 = R() * 6.28, p2 = R() * 6.28, p3 = R() * 6.28;
    const pts = [];
    const steps = 180;
    for (let i = 0; i <= steps; i++) {
      const t = i / steps;
      let v = 0;
      for (const p of peaks) {
        const d = t - p.t;
        const w = d * p.s > 0 ? p.w : p.w * 0.68;
        v = Math.max(v, p.h * Math.exp(-(d * d) / (2 * w * w)));
      }
      const valley = 0.2 + 0.1 * Math.sin(t * 4.3 + p3) + 0.05 * Math.sin(t * 9.1 + p1);
      v = Math.max(v, valley) * 0.84 + 0.018 * Math.sin(t * 41 + p1) + 0.01 * Math.sin(t * 83 + p2);
      pts.push([x0 + (x1 - x0) * t, topY + amp * (1 - Math.max(0, Math.min(1.15, v)))]);
    }
    return pts;
  }

  function mountain(cx, R, o) {
    const pts = ridgePts(R, o.x0, o.x1, o.topY, o.amp, o.n || 3);
    const path = () => {
      cx.beginPath();
      cx.moveTo(o.x0, o.bottomY);
      for (const [x, y] of pts) cx.lineTo(x, y);
      cx.lineTo(o.x1, o.bottomY);
      cx.closePath();
    };
    cx.save();
    if (o.soft) cx.filter = `blur(${o.soft}px)`;      // 淡墨晕开：边缘不再是一条硬线
    path();
    const g = cx.createLinearGradient(0, o.topY - o.amp, 0, o.bottomY);
    g.addColorStop(0, rgba(o.color, o.alpha));
    g.addColorStop(1, rgba(o.color2 || o.color, o.alpha2 == null ? o.alpha * 0.2 : o.alpha2));
    cx.fillStyle = g; cx.fill();
    cx.filter = 'none';
    if (o.fadeR || o.fadeL) {                        // 山体两侧化进雾里，不留竖直硬边
      const pc = o.paper || '#ffffff';
      const top = o.topY - o.amp;
      cx.save(); path(); cx.clip();                   // 只盖山体，别把天空也盖出一块矩形
      if (o.fadeR) {
        const w = (o.x1 - o.x0) * o.fadeR;
        const g2 = cx.createLinearGradient(o.x1 - w, 0, o.x1, 0);
        g2.addColorStop(0, rgba(pc, 0)); g2.addColorStop(1, rgba(pc, 0.96));
        cx.fillStyle = g2; cx.fillRect(o.x1 - w, top, w + 4, o.bottomY - top);
      }
      if (o.fadeL) {
        const w = (o.x1 - o.x0) * o.fadeL;
        const g2 = cx.createLinearGradient(o.x0, 0, o.x0 + w, 0);
        g2.addColorStop(0, rgba(pc, 0.96)); g2.addColorStop(1, rgba(pc, 0));
        cx.fillStyle = g2; cx.fillRect(o.x0 - 4, top, w + 4, o.bottomY - top);
      }
      cx.restore();
    }
    if (o.gold) {
      cx.beginPath();
      pts.forEach(([x, y], i) => (i ? cx.lineTo(x, y) : cx.moveTo(x, y)));
      cx.strokeStyle = rgba(o.gold, o.goldAlpha == null ? 0.4 : o.goldAlpha);
      cx.lineWidth = o.goldW || 1.2;
      cx.lineJoin = 'round';
      cx.stroke();
    }
    cx.restore();
    return pts;
  }

  function sun(cx, x, y, r, color) {
    blob(cx, x, y, r * 3, r * 3, color, 0.2);
    cx.save();
    cx.fillStyle = rgba(color, 0.9);
    cx.beginPath(); cx.arc(x, y, r, 0, 6.2832); cx.fill();
    cx.restore();
  }

  function birds(cx, R, x, y, n, color, a) {
    cx.save();
    cx.lineCap = 'round'; cx.lineWidth = 2;
    for (let i = 0; i < n; i++) {
      const bx = x + i * 44 + R() * 16, by = y + (i % 2 ? 15 : -9) + R() * 10, s = 11 + R() * 6;
      cx.strokeStyle = rgba(color, a);
      cx.beginPath();
      cx.moveTo(bx - s, by);
      cx.quadraticCurveTo(bx - s * 0.45, by - s * 0.6, bx, by);
      cx.quadraticCurveTo(bx + s * 0.45, by - s * 0.6, bx + s, by);
      cx.stroke();
    }
    cx.restore();
  }

  function boat(cx, x, y, w, color) {
    cx.save();
    cx.fillStyle = rgba(color, 0.72);
    cx.beginPath();
    cx.moveTo(x - w / 2, y);
    cx.quadraticCurveTo(x, y + w * 0.17, x + w / 2, y);
    cx.quadraticCurveTo(x, y + w * 0.075, x - w / 2, y);
    cx.fill();
    cx.beginPath();                                    // 篷
    cx.moveTo(x - w * 0.1, y + w * 0.025);
    cx.quadraticCurveTo(x + w * 0.04, y - w * 0.17, x + w * 0.2, y + w * 0.025);
    cx.fill();
    cx.beginPath(); cx.arc(x - w * 0.28, y - w * 0.05, w * 0.035, 0, 6.2832); cx.fill();   // 人
    cx.strokeStyle = rgba(color, 0.66); cx.lineWidth = 2; cx.lineCap = 'round';
    cx.beginPath(); cx.moveTo(x - w * 0.33, y - w * 0.02); cx.lineTo(x - w * 0.54, y + w * 0.1); cx.stroke();
    cx.restore();
  }

  // ---- 山水（参考宋元大师）----
  // 山体 = 罩染（淡墨 / 石青，带一点晕开）+ 皴（自山脊向下的披麻皴）+ 苔点（沿脊线攒点）+ 可选泥金勾边。
  // 只画「罩染」的山是剪纸；有了皴和苔点才有骨法。
  function shan(cx, R, o) {
    const pts = ridgePts(R, o.x0, o.x1, o.topY, o.amp, o.n || 3, o.peaks);
    // 山脊在两侧自然降到山脚：不然填充区在边缘是一条竖直硬边
    const taper = (fromEnd, k) => {
      const n = pts.length, cnt = Math.max(2, Math.round(n * k));
      for (let i = 0; i < cnt; i++) {
        const idx = fromEnd ? n - 1 - i : i;
        const t = 1 - i / cnt;
        pts[idx][1] += (o.baseY - pts[idx][1]) * Math.pow(t, 1.6);
      }
    };
    if (o.taperR) taper(true, o.taperR);
    if (o.taperL) taper(false, o.taperL);
    const path = () => {
      cx.beginPath();
      cx.moveTo(o.x0, o.baseY);
      for (const [x, y] of pts) cx.lineTo(x, y);
      cx.lineTo(o.x1, o.baseY);
      cx.closePath();
    };
    cx.save();
    if (o.soft) cx.filter = `blur(${o.soft}px)`;
    path();
    const g = cx.createLinearGradient(0, o.topY - o.amp, 0, o.baseY);
    g.addColorStop(0, rgba(o.color, o.alpha));
    if (o.bodyFade) {
      // 山体向下尽快化掉：不然山脊下面是一大片平涂的灰板，像块板子不像山
      g.addColorStop(o.bodyFade * 0.5, rgba(o.color, o.alpha * 0.62));
      g.addColorStop(o.bodyFade, rgba(o.color, o.alpha * 0.26));
      g.addColorStop(Math.min(1, o.bodyFade + 0.22), rgba(o.color2 || o.color, (o.alpha2 || 0) * 0.3));
      g.addColorStop(1, rgba(o.color2 || o.color, 0));
    } else {
      g.addColorStop(1, rgba(o.color2 || o.color, o.alpha2 == null ? o.alpha * 0.2 : o.alpha2));
    }
    cx.fillStyle = g; cx.fill();
    cx.filter = 'none';

    if (o.cun || o.dots) {
      cx.save();
      path(); cx.clip();
      if (o.cun) {                                   // 披麻皴：顺着山势往下排线
        cx.lineCap = 'round';
        const N = Math.round((o.x1 - o.x0) / (o.cunGap || 9));
        for (let i = 0; i < N; i++) {
          const idx = Math.floor(R() * (pts.length - 2)) + 1;
          const [px, py] = pts[idx];
          const slope = (pts[idx + 1][1] - pts[idx - 1][1]) / ((pts[idx + 1][0] - pts[idx - 1][0]) || 1);
          const len = (o.cunLen || 60) * (0.4 + R() * 0.9);
          const dx = Math.max(-len * 0.42, Math.min(len * 0.42, -slope * len * 0.4 + (R() - 0.5) * len * 0.1));
          cx.strokeStyle = rgba(o.cunColor || o.color, (o.cunA || 0.16) * (0.5 + R() * 0.8));
          cx.lineWidth = 0.8 + R() * 1.1;
          cx.beginPath();
          cx.moveTo(px, py + 2 + R() * 6);
          cx.quadraticCurveTo(px + dx * 0.3, py + len * 0.5, px + dx, py + len);
          cx.stroke();
        }
      }
      if (o.dots) {                                  // 苔点：沿脊线三两成簇
        for (let i = 0; i < o.dots; i++) {
          const [px, py] = pts[Math.floor(R() * (pts.length - 1))];
          const k = 1 + Math.floor(R() * 3);
          for (let j = 0; j < k; j++) {
            cx.fillStyle = rgba(o.dotColor || o.color, (o.dotA || 0.6) * (0.5 + R() * 0.6));
            cx.beginPath();
            cx.arc(px + (R() - 0.5) * 14, py + 2 + R() * 10, 1.2 + R() * 1.8, 0, 6.2832);
            cx.fill();
          }
        }
      }
      cx.restore();
    }
    if (o.fadeR || o.fadeL) {                        // 山体两侧化进雾里，不留竖直硬边
      const pc = o.paper || '#ffffff';
      const top = o.topY - o.amp;
      cx.save(); path(); cx.clip();                   // 只盖山体，别把天空也盖出一块矩形
      if (o.fadeR) {
        const w = (o.x1 - o.x0) * o.fadeR;
        const g2 = cx.createLinearGradient(o.x1 - w, 0, o.x1, 0);
        g2.addColorStop(0, rgba(pc, 0)); g2.addColorStop(1, rgba(pc, 0.96));
        cx.fillStyle = g2; cx.fillRect(o.x1 - w, top, w + 4, o.baseY - top);
      }
      if (o.fadeL) {
        const w = (o.x1 - o.x0) * o.fadeL;
        const g2 = cx.createLinearGradient(o.x0, 0, o.x0 + w, 0);
        g2.addColorStop(0, rgba(pc, 0.96)); g2.addColorStop(1, rgba(pc, 0));
        cx.fillStyle = g2; cx.fillRect(o.x0 - 4, top, w + 4, o.baseY - top);
      }
      cx.restore();
    }
    if (o.gold) {
      cx.beginPath();
      pts.forEach(([x, y], i) => (i ? cx.lineTo(x, y) : cx.moveTo(x, y)));
      cx.strokeStyle = rgba(o.gold, o.goldAlpha == null ? 0.4 : o.goldAlpha);
      cx.lineWidth = o.goldW || 1.2;
      cx.lineJoin = 'round';
      cx.stroke();
    }
    cx.restore();
    return pts;
  }

  // 水纹：几道极淡的横线，其余全留白（水在中国画里就是「不画」）
  function water(cx, R, o) {
    cx.save();
    cx.lineCap = 'round'; cx.lineWidth = 1;
    for (let i = 0; i < o.n; i++) {
      const y = o.y0 + (o.y1 - o.y0) * R();
      const x = o.x0 + (o.x1 - o.x0) * R();
      const len = 40 + R() * 120;
      cx.strokeStyle = rgba(o.color, o.a * (0.4 + R() * 0.8));
      cx.beginPath();
      cx.moveTo(x, y);
      cx.quadraticCurveTo(x + len * 0.5, y + (R() - 0.5) * 3, x + len, y);
      cx.stroke();
    }
    cx.restore();
  }

  // 树：倪瓒式的疏树 —— 直干 + 蟹爪枝，叶子只点几笔
  function tree(cx, R, o) {
    const topX = o.x + (R() - 0.5) * o.h * 0.12, topY = o.yBase - o.h;
    cx.save();
    cx.lineCap = 'round';
    cx.strokeStyle = rgba(o.color, o.a);
    cx.lineWidth = Math.max(1.6, o.h * 0.035);
    cx.beginPath();
    cx.moveTo(o.x, o.yBase);
    cx.quadraticCurveTo(o.x + (R() - 0.5) * o.h * 0.1, o.yBase - o.h * 0.5, topX, topY);
    cx.stroke();
    const nb = o.bare ? 5 : 4;
    for (let i = 0; i < nb; i++) {
      const t = 0.42 + 0.58 * (i / nb);
      const bx = o.x + (topX - o.x) * t, by = o.yBase - o.h * t;
      const dir = i % 2 ? 1 : -1;
      const len = o.h * (0.2 + R() * 0.22);
      const ang = -Math.PI / 2 + dir * (0.45 + R() * 0.55);
      const ex = bx + Math.cos(ang) * len, ey = by + Math.sin(ang) * len;
      cx.lineWidth = Math.max(1, o.h * 0.018);
      cx.beginPath();
      cx.moveTo(bx, by);
      cx.quadraticCurveTo(bx + Math.cos(ang) * len * 0.5, by + Math.sin(ang) * len * 0.5 - len * 0.12, ex, ey);
      cx.stroke();
      if (!o.bare) {
        for (let j = 0; j < 5; j++) {
          cx.fillStyle = rgba(o.color, o.a * (0.4 + R() * 0.4));
          cx.beginPath();
          cx.arc(ex + (R() - 0.5) * 12, ey + (R() - 0.5) * 9, 1.5 + R() * 2, 0, 6.2832);
          cx.fill();
        }
      }
    }
    cx.restore();
  }

  // 近岸石：几块不规则的石头叠在一条基线上，带皴
  function rocks(cx, R, o) {
    cx.save();
    const n = o.n || 4;
    for (let i = 0; i < n; i++) {
      const w = (o.x1 - o.x0) / n * (0.9 + R() * 0.5);
      const x = o.x0 + ((o.x1 - o.x0) / n) * i + (R() - 0.5) * 20;
      const h = o.h * (0.45 + R() * 0.75);
      cx.beginPath();
      cx.moveTo(x - w * 0.5, o.yBase);
      cx.quadraticCurveTo(x - w * 0.42, o.yBase - h * 0.7, x - w * 0.1, o.yBase - h);
      cx.quadraticCurveTo(x + w * 0.3, o.yBase - h * 0.9, x + w * 0.5, o.yBase - h * 0.3);
      cx.lineTo(x + w * 0.55, o.yBase);
      cx.closePath();
      const g = cx.createLinearGradient(0, o.yBase - h, 0, o.yBase);
      g.addColorStop(0, rgba(o.color, o.a));
      g.addColorStop(1, rgba(o.color, o.a * 0.25));
      cx.fillStyle = g; cx.fill();
      cx.strokeStyle = rgba(o.color, o.a * 0.9); cx.lineWidth = 1.4;
      cx.beginPath();
      cx.moveTo(x - w * 0.5, o.yBase);
      cx.quadraticCurveTo(x - w * 0.42, o.yBase - h * 0.7, x - w * 0.1, o.yBase - h);
      cx.stroke();
      for (let k = 0; k < 5; k++) {
        const sx = x - w * 0.3 + R() * w * 0.6, sy = o.yBase - h * (0.2 + R() * 0.6);
        cx.strokeStyle = rgba(o.color, o.a * (0.3 + R() * 0.4)); cx.lineWidth = 1;
        cx.beginPath(); cx.moveTo(sx, sy); cx.lineTo(sx + (R() - 0.5) * 8, sy + h * 0.25); cx.stroke();
      }
    }
    cx.restore();
  }

  // 回纹单元：一个完整的方形回旋（比只画一半的「钩」像样得多）
  function fretUnit(cx, x, y, s) {
    cx.beginPath();
    cx.moveTo(x, y + s);
    cx.lineTo(x, y);
    cx.lineTo(x + s, y);
    cx.lineTo(x + s, y + s);
    cx.lineTo(x + s * 0.28, y + s);
    cx.lineTo(x + s * 0.28, y + s * 0.28);
    cx.lineTo(x + s * 0.72, y + s * 0.28);
    cx.lineTo(x + s * 0.72, y + s * 0.72);
    cx.lineTo(x + s * 0.5, y + s * 0.72);
    cx.stroke();
  }

  // 团花暗纹：给大面积留白一点「锦地」的底气
  function rosette(cx, x, y, r, color, a) {
    cx.save();
    cx.translate(x, y);
    cx.strokeStyle = rgba(color, a); cx.lineWidth = 2;
    cx.beginPath(); cx.arc(0, 0, r, 0, 6.2832); cx.stroke();
    cx.beginPath(); cx.arc(0, 0, r * 0.74, 0, 6.2832); cx.stroke();
    for (let i = 0; i < 8; i++) {
      cx.save(); cx.rotate((i * Math.PI) / 4);
      cx.beginPath(); cx.ellipse(0, -r * 0.37, r * 0.15, r * 0.29, 0, 0, 6.2832); cx.stroke();
      cx.restore();
    }
    cx.beginPath(); cx.arc(0, 0, r * 0.15, 0, 6.2832); cx.stroke();
    cx.restore();
  }

  // ------------------------------------------------------------------ 竖排题款
  function runs(text) {
    const out = [];
    let cur = null;
    for (const ch of String(text)) {
      if (ch === ' ') { cur = null; continue; }
      if (/[\x21-\x7E]/.test(ch)) {
        if (!cur) { cur = { t: 'lat', s: '' }; out.push(cur); }
        cur.s += ch;
      } else { out.push({ t: 'cjk', s: ch }); cur = null; }
    }
    return out;
  }
  function runH(cx, r, fs, fk, lineH) {
    if (r.t === 'cjk') return fs * lineH;
    cx.save(); cx.font = fontOf(fk, fs);
    const w = cx.measureText(r.s).width;
    cx.restore();
    return w + fs * 0.22;
  }
  function layoutV(cx, text, fs, fk, maxH, lineH) {
    const rs = runs(text);
    if (!rs.length) return { columns: [], total: 0 };
    const hs = rs.map((r) => runH(cx, r, fs, fk, lineH));
    const total = hs.reduce((a, b) => a + b, 0);
    const n = Math.max(1, Math.ceil(total / maxH));
    const target = total / n;
    const columns = [];
    let cur = [], curH = 0;
    for (let i = 0; i < rs.length; i++) {
      if (columns.length < n - 1 && cur.length && curH + hs[i] > target * 1.12) {
        columns.push({ items: cur, h: curH }); cur = []; curH = 0;
      }
      cur.push(rs[i]); curH += hs[i];
    }
    if (cur.length) columns.push({ items: cur, h: curH });
    return { columns, total };
  }
  // 短书名优先单列：宁可字号小一点，也不要把「大道争锋」拆成两列。
  // 单列放到 oneMin 还放不下，才允许分列（古籍里长书名本来就是两列）。
  function fitV(cx, text, fk, maxH, maxFS, minFS, maxCols, lineH, oneMin) {
    const floor1 = Math.max(minFS, oneMin == null ? 56 : oneMin);
    if (floor1 > 0) {
      for (let fs = maxFS; fs >= floor1; fs -= 3) {
        const L = layoutV(cx, text, fs, fk, maxH, lineH);
        if (L.columns.length <= 1) return { fs, columns: L.columns, total: L.total };
      }
    }
    let fs = maxFS, L = null;
    while (fs >= minFS) {
      L = layoutV(cx, text, fs, fk, maxH, lineH);
      if (L.columns.length <= maxCols) return { fs, columns: L.columns, total: L.total };
      fs -= 3;
    }
    L = layoutV(cx, text, minFS, fk, maxH, lineH);
    return { fs: minFS, columns: L.columns, total: L.total };
  }
  function drawRun(cx, r, x, cy) {
    if (r.t === 'cjk') { cx.fillText(r.s, x, cy); return; }
    cx.save(); cx.translate(x, cy); cx.rotate(Math.PI / 2); cx.fillText(r.s, 0, 0); cx.restore();
  }
  function drawV(cx, col, x, yTop, fs, fk, color, lineH, shadow) {
    cx.save();
    cx.textAlign = 'center'; cx.textBaseline = 'middle';
    let y = yTop;
    for (const r of col.items) {
      const h = runH(cx, r, fs, fk, lineH);
      cx.font = fontOf(fk, fs);
      if (shadow) { cx.fillStyle = shadow.c; drawRun(cx, r, x + shadow.dx, y + h / 2 + shadow.dy); }
      cx.fillStyle = color;
      drawRun(cx, r, x, y + h / 2);
      y += h;
    }
    cx.restore();
    return y - yTop;
  }

  // 印章：先画在离屏画布上，再挖掉几粒「印泥斑驳」，最后贴到主图 —— 直接在主图上
  // destination-out 会把底下的纸一起挖穿。
  function seal(cx, R, x, y, size, ch, bg, fg, fk) {
    const c = document.createElement('canvas');
    c.width = c.height = Math.ceil(size * 1.3);
    const g = c.getContext('2d');
    const o = (c.width - size) / 2, s = size;
    rr(g, o, o, s, s, s * 0.09); g.fillStyle = bg; g.fill();
    g.strokeStyle = fg; g.globalAlpha = 0.5; g.lineWidth = Math.max(1.4, s * 0.028);
    rr(g, o + s * 0.075, o + s * 0.075, s * 0.85, s * 0.85, s * 0.05); g.stroke();
    g.globalAlpha = 1;
    g.fillStyle = fg; g.textAlign = 'center'; g.textBaseline = 'middle';
    g.font = fontOf(fk || 'song', s * 0.6);
    g.fillText(ch, c.width / 2, c.height / 2 + s * 0.02);
    g.globalCompositeOperation = 'destination-out';
    const n = Math.round(s * 0.85);
    for (let i = 0; i < n; i++) {
      const px = o + R() * s, py = o + R() * s, pr = 0.4 + R() * s * 0.03;
      g.beginPath(); g.arc(px, py, pr, 0, 6.2832); g.fill();
    }
    g.globalCompositeOperation = 'source-over';
    cx.drawImage(c, x - o, y - o);
  }

  function sealChar(title) {
    const m = String(title).match(/[\u3400-\u9FFF]/);
    return m ? m[0] : '书';
  }

  /* 题款：书名（右起竖排）+ 作者（小字一列，无作者则不画）+ 印章。
   * cfg: { title, author, xRight, yTop, maxH, maxFS, minFS, maxCols, lineH, colGap,
   *        font, authorFont, color, subColor, sealBg, sealFg, shadow, authorMax, authorBias, sealSize } */
  function inscribe(cx, R, P, cfg, info) {
    const lineH = cfg.lineH || 1.16;
    const fit = fitV(cx, cfg.title, cfg.font || 'song', cfg.maxH, cfg.maxFS,
      cfg.minFS || 30, cfg.maxCols || 2, lineH, cfg.oneMin);
    const fs = fit.fs;
    const colGap = fs * (cfg.colGap || 1.28);
    const shadow = cfg.shadow || null;
    let x = cfg.xRight - fs / 2;
    let bottom = cfg.yTop;
    for (const col of fit.columns) {
      const h = drawV(cx, col, x, cfg.yTop, fs, cfg.font || 'song', cfg.color, lineH, shadow);
      bottom = Math.max(bottom, cfg.yTop + h);
      x -= colGap;
    }
    const blockLeft = x + colGap - fs / 2;
    info.cols = fit.columns.length;
    info.fs = fs;
    info.hasAuthor = !!cfg.author;

    // 印章：右缘永远留在题款左侧留白之外，绝不压到书名
    const gap = fs * 0.24;
    let sealX = Math.min(cfg.xRight - fs * 0.9, blockLeft - gap);
    let sealY = bottom + fs * 0.32;
    let sz = cfg.sealSize || Math.max(54, Math.min(96, Math.round(fs * 0.62)));
    let authorLeft = blockLeft;
    let aRect = null;
    if (cfg.author) {
      const afs = Math.max(18, Math.round(Math.min(fs * 0.44, cfg.authorMax || 36)));
      const aL = layoutV(cx, cfg.author, afs, cfg.authorFont || cfg.font || 'song', cfg.maxH, 1.2);
      const aH = aL.total;
      const ax = blockLeft - afs * 0.95;
      const ay = cfg.yTop + Math.max(0, (bottom - cfg.yTop - aH) * (cfg.authorBias == null ? 0.62 : cfg.authorBias));
      let lx = ax;
      for (const col of aL.columns) {
        drawV(cx, col, lx, ay, afs, cfg.authorFont || cfg.font || 'song', cfg.subColor, 1.2, shadow);
        lx -= afs * 1.3;
      }
      authorLeft = Math.min(ax - afs * 0.6, lx);
      aRect = { x0: Math.round(authorLeft), y0: Math.round(ay), x1: Math.round(ax + afs * 0.5), y1: Math.round(ay + aH) };
      sz = cfg.sealSize || Math.max(54, Math.min(96, Math.round(afs * 2.1)));
      sealX = Math.min(ax - sz / 2, blockLeft - sz - gap);
      sealY = ay + aH + afs * 0.5;
      info.authorFs = afs;
    }
    sealX = Math.max(24, sealX);
    sealY = Math.max(24, Math.min(sealY, H - sz - 24));
    seal(cx, R, sealX, sealY, sz, sealChar(cfg.title), cfg.sealBg || P.accent, cfg.sealFg || P.label, 'song');
    info.blockLeft = blockLeft;
    info.blockBottom = bottom;
    info.block = { x0: Math.round(blockLeft), y0: Math.round(cfg.yTop), x1: Math.round(cfg.xRight), y1: Math.round(bottom) };
    info.authorRect = aRect;
    info.seal = { x: Math.round(sealX), y: Math.round(sealY), size: sz };
  }

  // ------------------------------------------------------------------ 六款版式
  const DRAW = {
    horizon(cx, palette, random, text, info) {
      paper(cx, palette, random, 0, 0, W, H);
      const dark = lum(palette.base) < 0.5;
      const pine = dark ? palette.ink : '#204b50';
      const mist = dark ? palette.gold : '#49777a';
      sun(cx, 652, 770, 93, palette.accent);
      birds(cx, random, 275, 685, 4, palette.ink, 0.8);
      const ridge = (top, height, bottom, color, alpha, peaks) => {
        mountain(cx, random, { x0: -18, x1: W + 18, topY: top, amp: height, bottomY: bottom,
          color, alpha, alpha2: 0, n: peaks });
      };
      ridge(668, 210, 995, mist, 0.36, 6);
      ridge(726, 225, 1048, pine, 0.56, 4);
      ridge(802, 218, 1108, pine, 0.76, 3);
      water(cx, random, { x0: 0, x1: W, y0: 984, y1: 1190, color: pine, n: 95, a: 0.25 });
      boat(cx, 528, 1050, 114, pine);
      cx.save();
      cx.strokeStyle = rgba(palette.gold, 0.85);
      cx.lineWidth = 2;
      cx.strokeRect(31, 31, W - 62, H - 62);
      cx.textAlign = 'center';
      cx.textBaseline = 'middle';
      const chars = Array.from(text.title);
      const count = Math.min(4, Math.ceil(chars.length / 7));
      const width = Math.ceil(chars.length / count);
      const size = Math.floor(Math.min(184, 740 / width, 380 / (count * 1.18)));
      const step = Math.max(size, 12) * 1.18;
      const start = 306 - (count - 1) * step / 2;
      cx.font = '600 ' + fontOf('song', Math.max(12, size));
      cx.fillStyle = palette.ink;
      for (let index = 0; index < count; index++) {
        const row = chars.slice(Math.round(index * chars.length / count), Math.round((index + 1) * chars.length / count));
        cx.fillText(row.join('').trim(), W / 2, start + index * step, 752);
      }
      const center = W / 2;
      const baseline = 330 + count * step / 2;
      const stamp = 48;
      cx.fillStyle = palette.sub;
      cx.font = fontOf('kai', 43);
      const author = text.author ? text.author + ' 著' : '';
      const length = Math.min(550, cx.measureText(author).width);
      const left = center - (length + (author ? 18 : 0) + stamp) / 2;
      if (author) cx.fillText(author, left + length / 2, baseline, 550);
      const xSeal = W - left - stamp;
      seal(cx, random, xSeal, baseline - stamp / 2, stamp, sealChar(text.title), palette.accent, palette.base, 'kai');
      cx.beginPath();
      cx.moveTo(left - 106, baseline); cx.lineTo(left - 26, baseline);
      cx.moveTo(W - left + 26, baseline); cx.lineTo(W - left + 106, baseline);
      cx.stroke();
      cx.restore();
      info.rows = count;
      info.fs = Math.max(12, size);
      info.seal = { x: xSeal, y: baseline - stamp / 2, size: stamp };
    },
    // 立轴：天杆地轴 + 绫边裱边 + 画心里的远山与朱日
    scroll(cx, P, R, T, info) {
      cx.fillStyle = P.mount; cx.fillRect(0, 0, W, H);
      cloth(cx, P, R, 0, 0, W, H, 0.045);

      // 天杆 / 地轴
      const rodH = 52;
      cx.fillStyle = rgba('#000000', 0.28); cx.fillRect(0, 0, W, rodH);
      cx.fillStyle = rgba('#ffffff', 0.07); cx.fillRect(0, rodH - 4, W, 3);
      cx.fillStyle = rgba('#000000', 0.34); cx.fillRect(0, H - rodH - 14, W, rodH + 14);
      cx.fillStyle = rgba('#ffffff', 0.06); cx.fillRect(0, H - rodH - 14, W, 3);
      // 轴头
      cx.fillStyle = rgba(P.gold, 0.55);
      rr(cx, 26, H - rodH - 8, 54, rodH + 2, 8); cx.fill();
      rr(cx, W - 80, H - rodH - 8, 54, rodH + 2, 8); cx.fill();

      // 隔水（上下一条窄绫）
      const px = 74, py = rodH + 26, pw = W - px * 2, ph = H - py - rodH - 40;
      cx.fillStyle = rgba('#ffffff', 0.06); cx.fillRect(px - 14, py - 16, pw + 28, ph + 32);
      cx.strokeStyle = rgba(P.gold, 0.42); cx.lineWidth = 1.5;
      cx.strokeRect(px - 14.5, py - 16.5, pw + 29, ph + 33);

      paper(cx, P, R, px, py, pw, ph);
      cx.save();
      cx.beginPath(); cx.rect(px, py, pw, ph); cx.clip();
      // 远山：极淡，不勾不皴（范宽画里的「远山无皴」）
      shan(cx, R, { x0: px, x1: px + pw * 0.72, topY: py + ph * 0.16, amp: 70, n: 3, baseY: py + ph * 0.6,
        color: P.ink, alpha: 0.07, alpha2: 0.01, soft: 3, taperR: 0.3 });
      // 主峰：巨碑式一座大山压在画面左中 —— 一座主峰 + 两肩，披麻皴 + 苔点，山腰一道瀑布留白
      const main = shan(cx, R, { x0: px - 30, x1: px + pw * 0.68, topY: py + ph * 0.13, amp: 262, n: 2,
        baseY: py + ph * 0.84, color: P.ink, alpha: 0.42, alpha2: 0.08, soft: 1.4,
        peaks: [[0.3, 1, 0.092, 1], [0.12, 0.6, 0.06, -1], [0.5, 0.74, 0.064, 1], [0.74, 0.42, 0.05, 1]],
        cun: true, cunGap: 5, cunLen: 48, cunA: 0.22, dots: 60, dotA: 0.55,
        bodyFade: 0.62, taperR: 0.26 });
      const peak = main[Math.floor(main.length * 0.3)];
      cx.fillStyle = rgba(P.base, 0.8);                  // 瀑布：一道细长的留白
      cx.beginPath();
      cx.moveTo(peak[0] + 14, peak[1] + 70);
      cx.quadraticCurveTo(peak[0] + 24, peak[1] + 170, peak[0] + 12, peak[1] + 270);
      cx.lineTo(peak[0] + 20, peak[1] + 270);
      cx.quadraticCurveTo(peak[0] + 34, peak[1] + 170, peak[0] + 22, peak[1] + 70);
      cx.closePath(); cx.fill();
      // 山脚云雾：把山腰以下化掉
      blob(cx, px + pw * 0.34, py + ph * 0.82, pw * 0.7, 70, P.base, 0.74);
      blob(cx, px + pw * 0.62, py + ph * 0.74, pw * 0.36, 46, P.base, 0.5);
      // 近景：坡石 + 几棵疏树
      rocks(cx, R, { x0: px, x1: px + pw * 0.9, yBase: py + ph, h: 56, color: P.ink, a: 0.34, n: 5 });
      for (const [tx, th, bare] of [[px + 60, 96, true], [px + 112, 78, false], [px + 168, 104, true], [px + 420, 84, false]]) {
        tree(cx, R, { x: tx, yBase: py + ph - 14, h: th, color: P.ink, a: 0.5, bare });
      }
      blob(cx, px + pw * 0.5, py + ph * 0.97, pw * 0.7, 34, P.base, 0.5);
      cx.restore();

      const dark = lum(P.base) < 0.5;
      inscribe(cx, R, P, {
        title: T.title, author: T.author,
        xRight: px + pw - 96, yTop: py + 76, maxH: ph * 0.56, maxFS: 118, minFS: 34, maxCols: 2,
        font: 'kai', authorFont: 'kai',
        color: dark ? P.gold : P.ink, subColor: dark ? P.sub : P.sub,
        sealBg: P.accent, sealFg: P.label,
        shadow: dark ? { c: 'rgba(0,0,0,0.35)', dx: 2, dy: 2 } : null,
      }, info);
    },

    // 线装：靛蓝布面 + 四眼线装 + 白笺题签
    bind(cx, P, R, T, info) {
      cx.fillStyle = P.cloth; cx.fillRect(0, 0, W, H);
      cloth(cx, P, R, 0, 0, W, H, 0.05);
      const vg = cx.createRadialGradient(W * 0.55, H * 0.42, 120, W * 0.5, H * 0.5, H * 0.8);
      vg.addColorStop(0, 'rgba(255,255,255,0.07)');
      vg.addColorStop(1, 'rgba(0,0,0,0.3)');
      cx.fillStyle = vg; cx.fillRect(0, 0, W, H);
      // 一圈暗边：把大片布面收住，像书衣的压边
      cx.strokeStyle = rgba(P.label, 0.16); cx.lineWidth = 1.6;
      cx.strokeRect(40, 40, W - 80, H - 80);

      // 订口：靠左一条暗带 + 四眼 + 线
      cx.fillStyle = rgba('#000000', 0.2); cx.fillRect(0, 0, 96, H);
      cx.fillStyle = rgba('#ffffff', 0.05); cx.fillRect(96, 0, 2, H);
      const hx = 58, ys = [H * 0.13, H * 0.38, H * 0.62, H * 0.87];
      const thread = rgba(P.label, 0.92);
      cx.save();
      cx.lineCap = 'round';
      cx.strokeStyle = thread; cx.lineWidth = 3;
      cx.beginPath(); cx.moveTo(hx, ys[0]); cx.lineTo(hx, ys[3]); cx.stroke();
      for (const y of ys) {
        cx.beginPath(); cx.moveTo(0, y); cx.lineTo(hx, y); cx.stroke();
      }
      cx.beginPath(); cx.moveTo(hx, ys[0]); cx.lineTo(hx, 0); cx.stroke();
      cx.beginPath(); cx.moveTo(hx, ys[3]); cx.lineTo(hx, H); cx.stroke();
      cx.fillStyle = rgba('#000000', 0.55);
      for (const y of ys) { cx.beginPath(); cx.arc(hx, y, 6.5, 0, 6.2832); cx.fill(); }
      cx.strokeStyle = thread; cx.lineWidth = 2.4;
      for (const y of ys) { cx.beginPath(); cx.arc(hx, y, 6.5, 0, 6.2832); cx.stroke(); }
      cx.restore();

      // 题签
      const padX = 26, padY = 30;
      const maxH = H - 300;
      // 题签是竖长条：书名一长就分两列，不然那根白笺会顶到天上去
      const fit = fitV(cx, T.title, 'song', maxH, 92, 34, 2, 1.16, 72);
      const fs = fit.fs;
      const colGap = fs * 1.3;
      const titleH = fit.total / fit.columns.length;
      let authorH = 0, afs = 0, aL = null;
      if (T.author) {
        afs = Math.max(18, Math.round(Math.min(fs * 0.44, 34)));
        aL = layoutV(cx, T.author, afs, 'kai', maxH * 0.6, 1.2);
        authorH = aL.total + fs * 0.4;
      }
      const cols = fit.columns.length;
      const innerW = Math.max(fs, cols * fs + (cols - 1) * (colGap - fs)) + padX * 2;
      const sw = Math.max(170, innerW + 8);
      const sh = Math.min(H - 190, padY * 2 + titleH + authorH + 8);
      const sx = 142, sy = 112;
      cx.save();
      cx.shadowColor = 'rgba(0,0,0,0.35)'; cx.shadowBlur = 18; cx.shadowOffsetY = 6;
      cx.fillStyle = P.label; cx.fillRect(sx, sy, sw, sh);
      cx.restore();
      cx.strokeStyle = rgba(P.labelInk, 0.85); cx.lineWidth = 2.4;
      cx.strokeRect(sx + 9, sy + 9, sw - 18, sh - 18);
      cx.lineWidth = 1;
      cx.strokeRect(sx + 14.5, sy + 14.5, sw - 29, sh - 29);

      let x = sx + sw - padX - fs / 2;
      let y = sy + padY;
      for (const col of fit.columns) {
        drawV(cx, col, x, y, fs, 'song', P.labelInk, 1.16, null);
        x -= colGap;
      }
      if (T.author && aL) {
        const ay = y + titleH + fs * 0.4;
        const ax = sx + sw / 2;
        let lx = ax + (aL.columns.length - 1) * afs * 0.65;
        for (const col of aL.columns) {
          drawV(cx, col, lx, ay, afs, 'kai', rgba(P.labelInk, 0.82), 1.2, null);
          lx -= afs * 1.3;
        }
      }
      info.cols = cols; info.fs = fs; info.hasAuthor = !!T.author;
      info.blockLeft = sx; info.blockBottom = sy + sh;
      info.block = { x0: sx, y0: sy, x1: sx + sw, y1: sy + sh };

      const sz = 98;
      seal(cx, R, W - 200, H - 236, sz, sealChar(T.title), P.accent, P.label, 'song');
      info.seal = { x: W - 200, y: H - 236, size: sz };
    },

    // 素笺：宣纸留白 + 版框 + 朱丝界行（题款处让开不压线）
    jian(cx, P, R, T, info) {
      paper(cx, P, R, 0, 0, W, H);
      const m = 86;
      const line = lum(P.base) > 0.5 ? P.accent : P.gold;
      const x0 = m + 11, x1 = W - m - 11, y0 = m + 11, y1 = H - m - 11;

      const cfg = {
        title: T.title, author: T.author,
        xRight: x1 - 70, yTop: y0 + 60, maxH: (y1 - y0) * 0.62, maxFS: 116, minFS: 34, maxCols: 2,
        font: 'kai', authorFont: 'kai',
        color: P.ink, subColor: P.sub, sealBg: P.accent, sealFg: P.label,
      };
      // 先在离屏画布上把题款「空跑」一遍，量出它占哪一块 —— 界行直接不画进这一段，
      // 而不是画完再盖一块纯色（那样会露出一块没纹理的色块，还会压到版框）。
      const probe = document.createElement('canvas').getContext('2d');
      const pinfo = {};
      inscribe(probe, mulberry32(7), P, cfg, pinfo);
      const bandL = pinfo.block.x0 - 16;
      const bandR = cfg.xRight + 16;

      cx.save();
      cx.strokeStyle = rgba(line, 0.9); cx.lineWidth = 5;
      cx.strokeRect(m, m, W - m * 2, H - m * 2);
      cx.lineWidth = 1.4; cx.strokeStyle = rgba(line, 0.75);
      cx.strokeRect(m + 11, m + 11, W - m * 2 - 22, H - m * 2 - 22);
      const n = 10;
      cx.lineWidth = 1; cx.strokeStyle = rgba(line, 0.26);
      for (let i = 1; i < n; i++) {
        const x = x0 + ((x1 - x0) * i) / n;
        if (x > bandL && x < bandR) continue;          // 让开题款
        cx.beginPath(); cx.moveTo(x, y0); cx.lineTo(x, y1); cx.stroke();
      }
      cx.restore();

      inscribe(cx, R, P, cfg, info);
    },

    qinglv(cx, palette, random, text, info) {
      paper(cx, palette, random, 0, 0, W, H);
      const dark = lum(palette.base) < 0.5;
      const gilt = dark ? '#f5d591' : '#ce9b54';
      sun(cx, 313, 325, 74, dark ? '#e8ac65' : '#c95035');
      birds(cx, random, 375, 414, 3, palette.ink, .65);
      const wash = cx.createLinearGradient(0, 680, 0, H);
      wash.addColorStop(0, rgba('#70a595', 0));
      wash.addColorStop(1, rgba('#60a39b', dark ? .48 : .26));
      cx.fillStyle = wash;
      cx.fillRect(0, 680, W, H - 680);
      function ridge(points, foot, blue, green, opacity) {
        const edge = [points[0]];
        function crag([left, top], [right, bottom], depth) {
          if (!depth) { edge.push([right, bottom]); return; }
          const mid = [(left + right) / 2, (top + bottom) / 2 + (random() - .5) * (right - left) * .39];
          crag([left, top], mid, depth - 1);
          crag(mid, [right, bottom], depth - 1);
        }
        points.slice(1).forEach((point, index) => crag(points[index], point, 4));
        const top = Math.min(...points.map(point => point[1]));
        const color = cx.createLinearGradient(0, top, 0, foot);
        color.addColorStop(0, blue); color.addColorStop(.58, green);
        color.addColorStop(1, rgba(palette.base, foot > H ? .12 : .06));
        cx.save(); cx.globalAlpha = opacity;
        const crest = new Path2D();
        edge.forEach(([left, height]) => crest.lineTo(left, height));
        const shape = new Path2D(crest);
        shape.lineTo(edge.at(-1)[0], foot); shape.lineTo(edge[0][0], foot); shape.closePath();
        cx.fillStyle = color; cx.fill(shape);
        cx.strokeStyle = rgba(gilt, .84); cx.lineWidth = 2; cx.stroke(crest);
        cx.clip(shape);
        for (const [left, height] of edge) {
          const drift = (left < 435 ? -1 : 1) * (18 + random() * 115);
          const length = (foot - height) * (.2 + random() * .8);
          cx.beginPath(); cx.moveTo(left, height);
          cx.bezierCurveTo(left + drift * .1, height + length * .45, left + drift * .8, height + length * .62, left + drift, height + length);
          cx.strokeStyle = random() < .38 ? rgba('#081e34', random() * .18) : rgba('#e1d088', random() * .19);
          cx.lineWidth = .6 + random() * 3; cx.stroke();
          for (let dot = 0; dot < 11; dot++) {
            cx.fillStyle = rgba(dot % 3 ? '#062f3c' : '#f2ce86', .24 + random() * .35);
            cx.fillRect(left + random() * 10, height + random() ** 2 * 105, random() * 3, random() * 2);
          }
        }
        cx.restore();
      }
      ridge([[-15,416],[110,315],[168,399],[211,380],[302,538],[372,482],[486,608],[670,742],[920,584]], 849, '#356e86','#77a694', .43);
      ridge([[-10,522],[82,472],[134,547],[197,456],[248,502],[275,591],[317,551],[375,695],[421,657],[478,738],[561,785],[753,849]], 893, '#155585','#258d80', .91);
      ridge([[270,925],[546,828],[652,774],[697,791],[807,700],[839,720],[920,643]], 948, '#204a71','#2b897b', .77);
      water(cx, random, { x0: 68, x1: 840, y0: 868, y1: 1194, color: dark ? gilt : '#265d6b', a: .32, n: 62 });
      boat(cx, 493, 986, 113, dark ? palette.ink : '#243b40');
      ridge([[-12,698],[61,770],[120,749],[171,863],[246,913],[293,1020],[441,1081]], 1110, '#123f60','#126558', 1);
      ridge([[315,1240],[519,1150],[620,1125],[712,1007],[770,1033],[854,898],[919,863]], 1410, '#153d56','#0c5550', 1);
      ridge([[-20,976],[65,1029],[103,1086],[175,1098],[260,1177],[505,1230]], 1340, '#163945','#0b4543', 1);
      inscribe(cx, random, palette, {
        title: text.title, author: text.author, xRight: 800, yTop: 100, maxH: 516,
        maxFS: 110, minFS: 30, maxCols: 2, font: 'song', authorFont: 'kai',
        color: palette.ink, subColor: palette.sub, sealBg: palette.accent, sealFg: palette.label,
      }, info);
    },

    // 朱墙：旧宫墙的沉静朱砂、月洞窗与克制的鎏金边饰
    gong(cx, P, R, T, info) {
      cx.fillStyle = P.wall; cx.fillRect(0, 0, W, H);
      lattice(cx, 0, 0, W, H, '#000000', 0.022, 84);
      const vg = cx.createLinearGradient(0, 0, W * 0.86, H);
      vg.addColorStop(0, 'rgba(255,220,170,0.10)');
      vg.addColorStop(0.55, 'rgba(255,220,170,0.015)');
      vg.addColorStop(1, 'rgba(0,0,0,0.32)');
      cx.fillStyle = vg; cx.fillRect(0, 0, W, H);

      const gold = P.gold;
      const moonX = 300, moonY = 590, moonR = 154;
      const halo = cx.createRadialGradient(moonX, moonY, 10, moonX, moonY, 228);
      halo.addColorStop(0, rgba(gold, 0.17));
      halo.addColorStop(0.68, rgba(gold, 0.055));
      halo.addColorStop(1, rgba(gold, 0));
      cx.fillStyle = halo; cx.fillRect(58, 340, 484, 484);
      cx.save();
      cx.strokeStyle = rgba(gold, 0.55); cx.lineWidth = 1.5;
      cx.beginPath(); cx.arc(moonX, moonY, moonR, 0, Math.PI * 2); cx.stroke();
      cx.strokeStyle = rgba(gold, 0.2); cx.lineWidth = 1;
      cx.beginPath(); cx.arc(moonX, moonY, moonR - 12, 0, Math.PI * 2); cx.stroke();
      cx.fillStyle = rgba('#32130f', 0.3);
      cx.beginPath();
      cx.moveTo(moonX - 112, moonY + 72);
      cx.lineTo(moonX - 88, moonY + 45); cx.lineTo(moonX - 44, moonY + 45);
      cx.lineTo(moonX - 22, moonY + 14); cx.lineTo(moonX + 18, moonY + 14);
      cx.lineTo(moonX + 42, moonY + 45); cx.lineTo(moonX + 87, moonY + 45);
      cx.lineTo(moonX + 112, moonY + 72); cx.closePath(); cx.fill();
      cx.strokeStyle = rgba(gold, 0.5); cx.lineWidth = 1.5;
      cx.beginPath();
      cx.moveTo(moonX - 128, moonY + 74);
      cx.quadraticCurveTo(moonX, moonY + 28, moonX + 128, moonY + 74);
      cx.stroke();
      cx.restore();

      cx.save();
      cx.strokeStyle = rgba(gold, 0.78); cx.lineWidth = 2.2;
      cx.strokeRect(52, 52, W - 104, H - 104);
      cx.lineWidth = 1; cx.strokeStyle = rgba(gold, 0.38);
      cx.strokeRect(66, 66, W - 132, H - 132);

      // 四角回纹（整只回字，转四个方向）
      const unit = 38;
      const corners = [[82, 82, 0], [W - 82, 82, 1], [W - 82, H - 82, 2], [82, H - 82, 3]];
      for (const [cxp, cyp, rot] of corners) {
        cx.save();
        cx.translate(cxp, cyp); cx.rotate((rot * Math.PI) / 2);
        cx.strokeStyle = rgba(gold, 0.72); cx.lineWidth = 1.6; cx.lineCap = 'square'; cx.lineJoin = 'miter';
        fretUnit(cx, 0, 0, unit);
        cx.restore();
      }
      // 上下回纹带
      cx.strokeStyle = rgba(gold, 0.42); cx.lineWidth = 1;
      cx.beginPath(); cx.moveTo(158, 122); cx.lineTo(W - 158, 122);
      cx.moveTo(158, H - 122); cx.lineTo(W - 158, H - 122); cx.stroke();
      cx.restore();

      inscribe(cx, R, P, {
        title: T.title, author: T.author,
        xRight: W - 196, yTop: 206, maxH: H * 0.46, maxFS: 112, minFS: 34, maxCols: 2,
        font: 'song', authorFont: 'kai',
        color: gold, subColor: rgba(gold, 0.82),
        sealBg: P.label, sealFg: P.wall,
        shadow: { c: 'rgba(0,0,0,0.4)', dx: 2, dy: 2 },
      }, info);
    },

    // 水墨：月照寒江、两岸隔雾；留白把题款与山水分开。
    shuimo(cx, P, R, T, info) {
      paper(cx, P, R, 0, 0, W, H);
      const moon = '#e8ddbd';
      sun(cx, 254, 356, 78, moon);
      // 三重远山由冷墨渐淡，峰线错开，避免齐平的剪纸感。
      shan(cx, R, { x0: -25, x1: W * 0.82, topY: 210, amp: 118, n: 4, baseY: 490,
        color: P.ink, alpha: 0.12, alpha2: 0.025, soft: 3.2, taperR: 0.3 });
      shan(cx, R, { x0: W * 0.12, x1: W + 28, topY: 315, amp: 102, n: 3, baseY: 610,
        color: P.ink, alpha: 0.2, alpha2: 0.035, soft: 1.8, taperL: 0.32 });
      blob(cx, W * 0.52, 558, W * 0.72, 94, P.base, 0.58);
      birds(cx, R, 412, 402, 3, P.ink, 0.52);
      // 江面以稀疏横纹带出尺度，孤舟放在留白交界处。
      water(cx, R, { x0: 24, x1: W - 24, y0: 582, y1: 878, color: P.ink, a: 0.1, n: 13 });
      boat(cx, 338, 766, 86, P.ink);
      rocks(cx, R, { x0: -18, x1: 468, yBase: H * 1.02, h: 148, color: P.ink, a: 0.34, n: 6 });
      for (const [tx, th, bare] of [[46, 192, true], [108, 142, false], [166, 174, true], [228, 112, false]]) {
        tree(cx, R, { x: tx, yBase: H * 0.99, h: th, color: P.ink, a: 0.5, bare });
      }
      rocks(cx, R, { x0: 664, x1: W + 18, yBase: H * 1.02, h: 92, color: P.ink, a: 0.25, n: 4 });

      inscribe(cx, R, P, {
        title: T.title, author: T.author,
        xRight: W - 138, yTop: 126, maxH: H * 0.48, maxFS: 116, minFS: 34, maxCols: 2,
        font: 'kai', authorFont: 'kai',
        color: P.ink, subColor: P.sub, sealBg: P.accent, sealFg: P.label,
      }, info);
    },

    bamboo(cx, palette, random, text, info) {
      paper(cx, palette, random, 0, 0, W, H);
      const dark = lum(palette.base) < .5;
      const ink = dark ? '#e5ecd8' : '#172f2a';
      const moon = dark ? '#f4d69e' : '#fffcf0';
      blob(cx, 309, 357, 341, 341, moon, .18);
      cx.fillStyle = rgba(moon, dark ? .12 : .54);
      cx.beginPath(); cx.arc(309, 357, 204, 0, Math.PI * 2); cx.fill();
      function blade(left, top, angle, length, density) {
        const width = length * (.055 + random() * .052);
        const bend = (random() - .34) * length * .42;
        cx.save(); cx.translate(left, top); cx.rotate(angle);
        const stroke = cx.createLinearGradient(0, 0, length, bend);
        stroke.addColorStop(0, rgba(ink, density * .59));
        stroke.addColorStop(.36, rgba(ink, density));
        stroke.addColorStop(1, rgba(ink, density * .67));
        cx.fillStyle = stroke;
        cx.beginPath(); cx.moveTo(0, 0);
        cx.bezierCurveTo(length * .27, -width * 1.45, length * .51, bend - width, length, bend);
        cx.bezierCurveTo(length * .52, bend + width * .36, length * .29, width, 0, 0);
        cx.fill(); cx.restore();
      }
      function spray(left, top, reach, rise, size, density) {
        const direction = Math.sign(reach);
        const at = fraction => [left + reach * fraction, top + rise * fraction - 50 * fraction * (1 - fraction)];
        cx.strokeStyle = rgba(ink, density); cx.lineWidth = 3.2 * size;
        cx.beginPath(); cx.moveTo(left, top); cx.quadraticCurveTo(left + reach / 2, top + rise / 2 - 25, ...at(1)); cx.stroke();
        for (const [fraction, slope] of [[.29,-.68],[.52,.76],[.79,-.38],[1,.31]]) {
          const [baseX, baseY] = at(fraction);
          const twigX = baseX + direction * (24 + random() * 32) * size;
          const twigY = baseY + slope * (56 + random() * 36) * size;
          cx.beginPath(); cx.moveTo(baseX, baseY); cx.lineTo(twigX, twigY); cx.lineWidth = 1.9 * size; cx.stroke();
          for (const spread of [-.56, -.08, .29, .83]) {
            const angle = slope + spread + random() * .24;
            blade(twigX, twigY, direction > 0 ? angle : Math.PI - angle, (70 + random() * 100) * size, density * (.68 + random() * .32));
          }
        }
      }
      function cane(nodes, weight, density) {
        for (let index = 1; index < nodes.length; index++) {
          const [startX, startY] = nodes[index - 1], [endX, endY] = nodes[index];
          const width = weight * (1 - index / nodes.length * .57);
          const length = Math.hypot(endX - startX, endY - startY);
          cx.save(); cx.translate(startX, startY); cx.rotate(Math.atan2(endY - startY, endX - startX));
          const tint = cx.createLinearGradient(0, -width, 0, width);
          for (const [stop, strength] of [[0,.95],[.2,.77],[.65,.48],[.83,.61],[1,1]]) tint.addColorStop(stop, rgba(ink, density * strength));
          cx.fillStyle = tint; cx.beginPath(); cx.moveTo(3, -width);
          cx.quadraticCurveTo(length / 2, -width * .62, length - 3, -width * .83);
          cx.lineTo(length - 3, width * .83); cx.quadraticCurveTo(length / 2, width * .58, 3, width); cx.fill();
          cx.lineWidth = 4; cx.strokeStyle = rgba(ink, density); cx.beginPath(); cx.moveTo(length - 6, -width * 1.29);
          cx.quadraticCurveTo(length + 3, 0, length - 5, width * 1.22); cx.stroke(); cx.restore();
        }
      }
      cane([[334,1240],[283,966],[213,686],[144,389],[86,92],[70,-30]], 13, .2);
      spray(213,686,206,-196,.92,.17); spray(144,389,155,-107,.77,.21);
      cane([[-46,1250],[34,944],[106,653],[164,377],[213,123],[222,-48]], 23, .97);
      cane([[90,1250],[162,1034],[223,815],[280,618],[314,472]], 12, .58);
      spray(213,123,163,10,.82,.75); spray(164,377,-155,-151,.98,.89);
      spray(106,653,156,-275,1.14,.94); spray(314,472,97,-67,.67,.58);
      spray(280,618,136,40,.85,.64); spray(223,815,-184,-94,1,.59);
      spray(34,944,364,-96,1.22,.97); spray(162,1034,136,45,.96,.52);
      spray(972,1159,-275,-163,1.04,.87);
      inscribe(cx, random, palette, {
        title: text.title, author: text.author, xRight: 807, yTop: 116, maxH: 606,
        maxFS: 124, minFS: 32, maxCols: 2, font: 'kai', authorFont: 'kai',
        color: palette.ink, subColor: palette.sub, sealBg: palette.accent, sealFg: palette.label,
      }, info);
    },
  };

  // ------------------------------------------------------------------ 对外接口
  let lastInfo = null;
  let fontPromise = null;

  /** 载入内置字体（song / kai / fang）。任何一个失败都静默回落系统字体，绝不挡封面生成。 */
  function ready(provider) {
    if (fontPromise) return fontPromise;
    fontPromise = (async () => {
      if (!provider || typeof FontFace === 'undefined' || !document.fonts) return false;
      let any = false;
      for (const id of ['song', 'kai', 'fang']) {
        try {
          const b = await provider(id);
          if (!b) continue;
          const u8 = b instanceof Uint8Array ? b : new Uint8Array(b);
          const ab = u8.buffer.slice(u8.byteOffset, u8.byteOffset + u8.byteLength);
          const fe = new FontFace(FAM[id], ab);
          await fe.load();
          document.fonts.add(fe);
          any = true;
        } catch (e) { /* 回落系统字体 */ }
      }
      return any;
    })();
    return fontPromise;
  }

  function render(o) {
    o = o || {};
    const title = cleanText(o.title) || '未命名';
    const author = cleanText(o.author);
    const tpl = TEMPLATES.find((t) => t.id === o.tpl) || TEMPLATES[0];
    const pal = PALETTES.find((p) => p.id === o.pal) || PALETTES[0];
    const cv = document.createElement('canvas');
    cv.width = W; cv.height = H;
    const cx = cv.getContext('2d');
    const R = mulberry32(hashStr([tpl.id, pal.id, title, author].join('|')));
    const info = { tpl: tpl.id, pal: pal.id, title, author, hasAuthor: !!author, w: W, h: H,
      cols: 1, fs: 0, seal: null };
    cx.fillStyle = pal.base; cx.fillRect(0, 0, W, H);
    (DRAW[tpl.id] || DRAW.scroll)(cx, pal, R, { title, author }, info);
    lastInfo = info;
    return { canvas: cv, info };
  }

  function toBlob(canvas, type, q) {
    return new Promise((resolve, reject) => {
      try {
        canvas.toBlob((b) => (b ? resolve(b) : reject(new Error('编码失败'))), type || 'image/jpeg', q);
      } catch (e) { reject(e); }
    });
  }

  root.CoverArt = {
    W, H, TEMPLATES, PALETTES,
    ready, render, toBlob,
    get lastInfo() { return lastInfo; },
  };
})(window);
