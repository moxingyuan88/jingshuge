/* ============================================================================
 * imgfmt.js —— 图片格式的唯一口径（审计 M6）：魔数 → MIME → 扩展名。
 *
 * 以前写出（epub.js）/ 读入（epub-in.js）/ 自检（epub-check.js）三处各写一套：
 * 写出端把 PNG/GIF/WebP/SVG 之外的都当 JPEG，于是 AVIF 会以 .jpg + image/jpeg 写进成品；
 * 自检又只认四种魔数，合法的 SVG/AVIF 成品反而被判「格式不符」。
 * 现在三处都调这里，加格式只改这一张表。
 * ========================================================================== */
(function (root) {
  'use strict';

  /** 按文件头认图片格式；认不出返回空串（调用方决定是拒绝还是告警） */
  function sniff(b) {
    if (!b || !b.length) return '';
    if (b.length >= 4) {
      if (b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return 'image/png';
      if (b[0] === 0xff && b[1] === 0xd8) return 'image/jpeg';
      if (b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46) return 'image/gif';
    }
    if (b.length >= 12) {
      if (b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 &&
        b[8] === 0x57 && b[9] === 0x45 && b[10] === 0x42 && b[11] === 0x50) return 'image/webp';
      // AVIF：ISO BMFF —— 4..8 是 "ftyp"，8..12 是主品牌 avif / avis
      if (b[4] === 0x66 && b[5] === 0x74 && b[6] === 0x79 && b[7] === 0x70) {
        const brand = String.fromCharCode(b[8], b[9], b[10], b[11]);
        if (brand === 'avif' || brand === 'avis') return 'image/avif';
        return '';                     // 其它 ftyp（HEIC 等）不在支持范围
      }
    }
    // SVG 是文本：允许 BOM / 空白 / XML 声明在前，512 字节内出现 <svg 就认
    let s = '';
    const n = Math.min(b.length, 512);
    for (let i = 0; i < n; i++) s += String.fromCharCode(b[i]);
    s = s.replace(/^\uFEFF/, '');
    return /^\s*(<\?xml[\s\S]*?)?<svg[\s>]/i.test(s) ? 'image/svg+xml' : '';
  }

  const EXT = {
    'image/png': 'png',
    'image/jpeg': 'jpg',
    'image/gif': 'gif',
    'image/webp': 'webp',
    'image/svg+xml': 'svg',
    'image/avif': 'avif',
  };

  function extOf(mime) { return EXT[String(mime || '').toLowerCase()] || ''; }
  function mimeOfExt(ext) {
    const e = String(ext || '').toLowerCase();
    if (e === 'jpeg') return 'image/jpeg';
    for (const k of Object.keys(EXT)) if (EXT[k] === e) return k;
    return '';
  }

  const api = { sniff, extOf, mimeOfExt, MIMES: Object.keys(EXT) };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.JshImgFmt = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
