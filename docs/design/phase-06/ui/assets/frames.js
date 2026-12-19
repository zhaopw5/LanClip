/* ==========================================================================
   LanClip · Phase 06 · Signal Paper / 信号纸
   Frames for Windows (1360×860) and Android (393×852).
   Design mockup only — no production code, no real pairing data, fake QR.
   ========================================================================== */
(function () {
  'use strict';

  /* ======================================================================
     Phase 06-R3 · 源文件版本检查 vs 传输完整性（画面文字不变；仅注释/说明）
     - 邀请时只记录源文件的属性+身份指纹（解析路径/URI、size、mtime、稳定身份；
       Windows 卷序列+文件 ID；Android document URI+元数据）；不是内容哈希；
       不预读全文 hash、不做内容快照/版本库/持续监控。
     - 属性/身份检查是 best-effort：能发现不存在/删除/移动/重命名、身份/size/mtime
       变化；不能保证识别所有内容变化——原地覆盖且 size/mtime/身份不变的替换
       首版可能完全检测不到（不承诺检测、不作为验收失败）。
     - 长度 + SHA-256 只用于传输完整性：只证明本次实际发送/接收/落盘字节一致、
       未在链路或写入中损坏；不能证明字节是邀请创建时的版本，不能检测源内容
       替换，不做源指纹兜底；完整性失败与源版本失败是不同失败原因。
     - 整批 0 字节失败只适用于正式传输前的整批预检；正式传输中每个文件开始读取前
       再次 revalidate；后续文件读取前/读取中变化 -> 停止该文件与剩余未发送文件；
       已 saved 保留、不追溯/不回滚/不重传；结果部分失败或失败且无文件；
       不得称为整批 0 字节。已完整发送并校验/已进入保存阶段的文件不追溯。
     - W6 / A6 画面示例仍为网络中断；变体文案见 STATES notes 与 UI 文档 §8.5。
     ====================================================================== */


  /* ----------------------------- line icons ----------------------------- */
  const I = {
    clipboard: '<rect x="8" y="2.6" width="8" height="4.2" rx="1.6"/><path d="M8 4.8H6.6A2.6 2.6 0 0 0 4 7.4v11.2A2.6 2.6 0 0 0 6.6 21.2h10.8a2.6 2.6 0 0 0 2.6-2.6V7.4a2.6 2.6 0 0 0-2.6-2.6H16"/><path d="M8.4 11.2h7.2M8.4 15.4h4.6"/>',
    transfer: '<path d="M4 8.2h13.4M13.4 4.2l4 4-4 4"/><path d="M20 15.8H6.6M10.6 11.8l-4 4 4 4"/>',
    devices: '<rect x="2.6" y="4.2" width="13" height="9.8" rx="1.8"/><path d="M6 18.4h5.6M8.8 14v4.4"/><rect x="16.6" y="9.2" width="4.8" height="9.8" rx="1.5"/><path d="M18.5 16.4h1"/>',
    settings: '<circle cx="12" cy="12" r="3.1"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1.08-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.6h.08A1.65 1.65 0 0 0 10 3.09V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.08a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>',
    logs: '<path d="M7 3.4h10a2 2 0 0 1 2 2V21l-2.6-1.6L14 21l-2-1.6L10 21l-2.4-1.6L5 21V5.4a2 2 0 0 1 2-2z"/><path d="M8.8 8h6.4M8.8 12h6.4M8.8 16h3.6"/>',
    send: '<path d="M21 3 10.6 13.4"/><path d="M21 3l-6.6 18-3.8-7.6L3 9.6 21 3z"/>',
    check: '<path d="M4.6 12.6 9 17l10.4-10.2"/>',
    'check-circle': '<circle cx="12" cy="12" r="9"/><path d="m8 12.3 2.8 2.8L16 9.6"/>',
    alert: '<path d="M12 3.6 2.9 19.3h18.2L12 3.6z"/><path d="M12 9.4v4.5"/><circle cx="12" cy="16.5" r=".95" fill="currentColor" stroke="none"/>',
    'alert-circle': '<circle cx="12" cy="12" r="9"/><path d="M12 7.4v5.6"/><circle cx="12" cy="16.4" r=".95" fill="currentColor" stroke="none"/>',
    x: '<path d="M5.6 5.6l12.8 12.8M18.4 5.6 5.6 18.4"/>',
    clock: '<circle cx="12" cy="12" r="9"/><path d="M12 6.8v5.4l3.4 2"/>',
    refresh: '<path d="M20 11a8 8 0 0 0-14.6-4.2L4 8.5"/><path d="M4 4v4.5h4.5"/><path d="M4 13a8 8 0 0 0 14.6 4.2L20 15.5"/><path d="M20 20v-4.5h-4.5"/>',
    'folder-open': '<path d="M3.2 8.2V6.6a2 2 0 0 1 2-2h3.6l2 2.1h6a2 2 0 0 1 2 2v1.5"/><path d="M3 9.8h18.1L19.2 19a1.7 1.7 0 0 1-1.7 1.4H5.3A1.8 1.8 0 0 1 3.5 18.6L3 9.8z"/>',
    folder: '<path d="M3 7.4A2 2 0 0 1 5 5.4h3.8l2 2.2H19a2 2 0 0 1 2 2v7.8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7.4z"/>',
    copy: '<rect x="8.4" y="8.4" width="11.2" height="11.2" rx="2.2"/><path d="M15.6 8.4V6.6a2.2 2.2 0 0 0-2.2-2.2H6.6a2.2 2.2 0 0 0-2.2 2.2v6.8a2.2 2.2 0 0 0 2.2 2.2h1.8"/>',
    image: '<rect x="3" y="4.6" width="18" height="14.8" rx="2.2"/><circle cx="8.4" cy="9.6" r="1.7"/><path d="m3.6 17 4.9-4.5 3.6 3.1 3-2.5 5.3 4.5"/>',
    archive: '<rect x="3.5" y="3.8" width="17" height="4.8" rx="1.4"/><path d="M5 8.6V19a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8.6"/><path d="M10 12.2h4"/>',
    'file-text': '<path d="M13.6 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8.4L13.6 3z"/><path d="M13.6 3v5.4H19"/><path d="M8.8 12.4h6.4M8.8 16h4.2"/>',
    file: '<path d="M13.6 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8.4L13.6 3z"/><path d="M13.6 3v5.4H19"/>',
    info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5.2"/><circle cx="12" cy="7.8" r=".95" fill="currentColor" stroke="none"/>',
    edit: '<path d="M4 20h4.2L19.2 9a2.25 2.25 0 0 0-3.2-3.2L5 16.8 4 20z"/><path d="m14 7.6 2.6 2.6"/>',
    'chevron-right': '<path d="m9 5.6 6.4 6.4L9 18.4"/>',
    'chevron-down': '<path d="m5.6 9 6.4 6.4L18.4 9"/>',
    'arrow-left': '<path d="M20 12H4M10 6l-6 6 6 6"/>',
    'arrow-up-right': '<path d="M7 17 17 7M8 7h9v9"/>',
    download: '<path d="M12 3.6v11.2M7.6 10.4 12 14.8l4.4-4.4"/><path d="M4.2 20h15.6"/>',
    upload: '<path d="M12 15.6V4.4M7.6 8.8 12 4.4l4.4 4.4"/><path d="M4.2 20h15.6"/>',
    inbox: '<path d="M3.6 13.4 6 5.4a2 2 0 0 1 1.9-1.4h8.2A2 2 0 0 1 18 5.4l2.4 8"/><path d="M3.6 13.4v4.4a2 2 0 0 0 2 2h12.8a2 2 0 0 0 2-2v-4.4h-5.2a3.7 3.7 0 0 1-7.4 0H3.6z"/>',
    qr: '<rect x="3.4" y="3.4" width="6.6" height="6.6" rx="1.1"/><rect x="14" y="3.4" width="6.6" height="6.6" rx="1.1"/><rect x="3.4" y="14" width="6.6" height="6.6" rx="1.1"/><path d="M14 14h2.6v2.6H14zM18.2 14h2.4M20.6 16.6v3.8M14 18.2v2.4h2.6M18.4 20.6h2.2"/>',
    keyboard: '<rect x="2.4" y="6" width="19.2" height="12" rx="2"/><path d="M6 10h.01M9.4 10h.01M12.8 10h.01M16.2 10h.01M19 10h.01M7 14h10"/>',
    stop: '<circle cx="12" cy="12" r="9"/><rect x="8.6" y="8.6" width="6.8" height="6.8" rx="1.4"/>',
    monitor: '<rect x="2.6" y="4" width="18.8" height="12.6" rx="2"/><path d="M8 20h8M12 16.6V20"/>',
    phone: '<rect x="7.2" y="2.5" width="9.6" height="19" rx="2.4"/><path d="M10.8 5.5h2.4"/><circle cx="12" cy="18.2" r=".9" fill="currentColor" stroke="none"/>',
    globe: '<circle cx="12" cy="12" r="9"/><path d="M3.2 12h17.6M12 3c2.6 2.6 3.9 5.6 3.9 9s-1.3 6.4-3.9 9c-2.6-2.6-3.9-5.6-3.9-9S9.4 5.6 12 3z"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    shield: '<path d="M12 3 4.6 6v5.3c0 4.4 2.9 7.8 7.4 9.6 4.5-1.8 7.4-5.2 7.4-9.6V6L12 3z"/><path d="m8.9 12 2.2 2.2 4-4.3"/>',
    lock: '<rect x="5" y="10.4" width="14" height="10.2" rx="2.2"/><path d="M8.2 10.4V7.8a3.8 3.8 0 0 1 7.6 0v2.6"/><circle cx="12" cy="15.5" r="1" fill="currentColor" stroke="none"/>',
    'wifi-off': '<path d="M3 3l18 18"/><path d="M8.7 16.2a5.3 5.3 0 0 1 6.6 0"/><path d="M5.6 12.9a10 10 0 0 1 3.3-1.9"/><path d="M15.2 11a10 10 0 0 1 3.2 1.9"/><path d="M2.5 9.4a14.6 14.6 0 0 1 5-2.8"/><path d="M14.9 6.8a14.6 14.6 0 0 1 6.6 2.6"/><circle cx="12" cy="19.5" r="1" fill="currentColor" stroke="none"/>',
    wifi: '<path d="M2.6 9.4a14.4 14.4 0 0 1 18.8 0"/><path d="M5.7 12.9a10 10 0 0 1 12.6 0"/><path d="M8.7 16.2a5.3 5.3 0 0 1 6.6 0"/><circle cx="12" cy="19.5" r="1" fill="currentColor" stroke="none"/>',
    zap: '<path d="M13 2.6 4.6 13.6h6l-1 7.8 8.8-11.6h-6L13 2.6z"/>',
    external: '<path d="M14 4h6v6M20 4l-8 8"/><path d="M18 14v4a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h4"/>',
    trash: '<path d="M4 7h16M9.5 7V4.8h5V7M6.4 7l.9 12.2a1.8 1.8 0 0 0 1.8 1.6h5.8a1.8 1.8 0 0 0 1.8-1.6L17.6 7"/><path d="M10 11v5.5M14 11v5.5"/>',
    text: '<path d="M5 6.2h14M5 10.2h14M5 14.2h9.6M5 18.2h6.2"/>',
    more: '<circle cx="5.4" cy="12" r="1.2" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.2" fill="currentColor" stroke="none"/><circle cx="18.6" cy="12" r="1.2" fill="currentColor" stroke="none"/>',
    eye: '<path d="M2.6 12S6 5.8 12 5.8 21.4 12 21.4 12 18 18.2 12 18.2 2.6 12 2.6 12z"/><circle cx="12" cy="12" r="2.8"/>',
    help: '<circle cx="12" cy="12" r="9"/><path d="M9.4 9.2a2.7 2.7 0 1 1 4.2 2.2c-.9.6-1.6 1.1-1.6 2.3"/><circle cx="12" cy="16.8" r=".95" fill="currentColor" stroke="none"/>',
    history: '<path d="M3.6 12a8.4 8.4 0 1 0 2.5-6L3.6 8.4"/><path d="M3.6 4.4v4h4"/><path d="M12 7.6v4.6l3 1.8"/>',
    drive: '<rect x="3" y="5" width="18" height="14" rx="2.4"/><path d="M3 13.5h18"/><circle cx="7" cy="16.2" r=".9" fill="currentColor" stroke="none"/><path d="M11 16.2h6"/>'
  };

  function icon(name, size, cls) {
    const s = size || 18;
    return '<svg class="ic' + (cls ? ' ' + cls : '') + '" width="' + s + '" height="' + s + '" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + (I[name] || I.info) + '</svg>';
  }

  /* --------------------------- brand / primitives -------------------------- */
  function brandMark(size, tone) {
    const s = size || 34;
    const B = (typeof window !== 'undefined' && window.LANCLIP_BRAND) || null;
    const svg = B ? (tone === 'light' ? B.svgLight : B.svg) : '<svg viewBox="0 0 512 512"><rect width="512" height="512" rx="116" fill="#13282D"/></svg>';
    return '<span class="brand-ic' + (tone === 'light' ? ' brand-ic-light' : '') + '" style="width:' + s + 'px;height:' + s + 'px" aria-hidden="true">' + svg + '</span>';
  }

  function pill(text, tone, small) {
    return '<span class="pill pill-' + (tone || 'on') + (small ? ' pill-sm' : '') + '"><span class="pill-dot"></span>' + text + '</span>';
  }

  function btn(kind, label, iconName, opts) {
    opts = opts || {};
    return '<button type="button" class="btn btn-' + kind + (opts.size ? ' btn-' + opts.size : '') + (opts.block ? ' btn-block' : '') + (opts.cls ? ' ' + opts.cls : '') + '">' + (iconName ? icon(iconName, opts.isize || 15) : '') + '<span>' + label + '</span></button>';
  }

  const FILE_EXT = { pdf: 'PDF', jpg: 'JPG', zip: 'ZIP', txt: 'TXT', png: 'PNG', file: 'FILE' };
  function ftile(kind, large) {
    return '<span class="ftile ft-' + kind + (large ? ' ftile-lg' : '') + '">' + (FILE_EXT[kind] || 'FILE') + '</span>';
  }

  /* --------------------------- fake QR (DEMO only) ------------------------- */
  function fakeQr() {
    const n = 25, q = 2, total = n + q * 2;
    let s = 0x5eedc0de;
    const rnd = function () { s = (Math.imul(s, 1664525) + 1013904223) >>> 0; return s / 4294967296; };
    const g = [];
    for (let r = 0; r < n; r++) { g.push(new Array(n).fill(0)); }
    function inFinder(r, c) {
      return (r < 8 && c < 8) || (r < 8 && c >= n - 8) || (r >= n - 8 && c < 8);
    }
    for (let r = 0; r < n; r++) {
      for (let c = 0; c < n; c++) {
        if (inFinder(r, c)) continue;
        if (r === 6 || c === 6) { g[r][c] = ((r + c) % 2 === 0) ? 1 : 0; continue; }
        g[r][c] = rnd() < 0.47 ? 1 : 0;
      }
    }
    function r(x, y, w, h, fill) { return '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" fill="' + fill + '"/>'; }
    const INK = '#16262B', PAPER = '#FFFDF8';
    let out = '<rect width="' + total + '" height="' + total + '" fill="' + PAPER + '"/>';
    for (let r0 = 0; r0 < n; r0++) for (let c0 = 0; c0 < n; c0++) if (g[r0][c0]) out += r(c0 + q, r0 + q, 1, 1, INK);
    // alignment pattern around (18,18): ink 5×5, paper 3×3, ink 1×1
    out += r(16 + q, 16 + q, 5, 5, INK) + r(17 + q, 17 + q, 3, 3, PAPER) + r(18 + q, 18 + q, 1, 1, INK);
    // three finder patterns, drawn last so the rings stay intact
    [[0, 0], [0, n - 7], [n - 7, 0]].forEach(function (p) {
      out += r(p[1] + q, p[0] + q, 7, 7, INK) + r(p[1] + q + 1, p[0] + q + 1, 5, 5, PAPER) + r(p[1] + q + 2, p[0] + q + 2, 3, 3, INK);
    });
    return '<svg class="qr-svg" viewBox="0 0 ' + total + ' ' + total + '" role="img" aria-label="示例二维码占位图案，不可扫码">' + out + '</svg>';
  }

  /* ------------------------ illustrative placeholders ---------------------- */
  function imagePh(w, h) {
    return '<svg viewBox="0 0 320 120" preserveAspectRatio="xMidYMid slice" width="' + (w || '100%') + '" height="' + (h || '100%') + '" role="img" aria-label="剪贴板图片占位示意图">' +
      '<defs><linearGradient id="ph-g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#12393E"/><stop offset=".55" stop-color="#1B7F78"/><stop offset="1" stop-color="#2A9385"/></linearGradient></defs>' +
      '<rect width="320" height="120" fill="url(#ph-g)"/>' +
      '<circle cx="286" cy="14" r="58" fill="#FFFDF8" opacity=".07"/>' +
      '<circle cx="250" cy="108" r="36" fill="#E4573B" opacity=".28"/>' +
      '<rect x="18" y="15" width="66" height="7" rx="3.5" fill="#FFFDF8" opacity=".92"/>' +
      '<rect x="18" y="28" width="102" height="4" rx="2" fill="#FFFDF8" opacity=".42"/>' +
      '<rect x="18" y="46" width="92" height="46" rx="7" fill="#FFFDF8" opacity=".12" stroke="#FFFDF8" stroke-opacity=".36"/>' +
      '<rect x="26" y="54" width="42" height="5" rx="2.5" fill="#FFFDF8" opacity=".8"/>' +
      '<rect x="26" y="65" width="58" height="4" rx="2" fill="#FFFDF8" opacity=".38"/>' +
      '<rect x="26" y="75" width="34" height="4" rx="2" fill="#FFFDF8" opacity=".38"/>' +
      '<rect x="120" y="46" width="74" height="46" rx="7" fill="#E4573B"/>' +
      '<path d="M132 76l11-12 9 8 7-6 13 14" fill="none" stroke="#FFFDF8" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>' +
      '<circle cx="139" cy="58" r="3.2" fill="#FFFDF8"/>' +
      '<rect x="206" y="46" width="96" height="46" rx="7" fill="#FFFDF8" opacity=".1" stroke="#FFFDF8" stroke-opacity=".26"/>' +
      '<rect x="215" y="55" width="38" height="26" rx="4" fill="#FFFDF8" opacity=".2"/>' +
      '<rect x="260" y="56" width="32" height="5" rx="2.5" fill="#FFFDF8" opacity=".7"/>' +
      '<rect x="260" y="67" width="24" height="4" rx="2" fill="#FFFDF8" opacity=".4"/>' +
      '<rect x="260" y="77" width="30" height="4" rx="2" fill="#FFFDF8" opacity=".4"/>' +
      '</svg>';
  }

  function signalOffArt() {
    return '<svg viewBox="0 0 220 110" width="220" height="110" role="img" aria-label="手机与电脑之间的信号断开示意图">' +
      '<circle cx="110" cy="56" r="52" fill="#FBE5DD"/>' +
      '<circle cx="110" cy="56" r="70" fill="none" stroke="#E4573B" stroke-opacity=".16" stroke-dasharray="2 6"/>' +
      '<rect x="26" y="44" width="48" height="34" rx="6" fill="#FFFDF8" stroke="#16262B" stroke-width="2"/>' +
      '<path d="M42 88h16M50 78v10" stroke="#16262B" stroke-width="2" stroke-linecap="round"/>' +
      '<rect x="150" y="34" width="26" height="48" rx="6" fill="#FFFDF8" stroke="#16262B" stroke-width="2"/>' +
      '<path d="M158 40h10" stroke="#16262B" stroke-width="2" stroke-linecap="round"/>' +
      '<circle cx="163" cy="74" r="1.6" fill="#16262B"/>' +
      '<path d="M86 56h16M112 42l10 14-10 14" fill="none" stroke="#E4573B" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" stroke-dasharray="4 5"/>' +
      '<circle cx="86" cy="56" r="3" fill="#E4573B"/>' +
      '</svg>';
  }

  /* ============================== WINDOWS ================================= */
  const WIN_NAV = [
    { key: 'clip', label: '剪贴板', icon: 'clipboard' },
    { key: 'files', label: '文件传输', icon: 'transfer' },
    { key: 'devices', label: '设备', icon: 'devices' }
  ];

  function winSidebar(active, opts) {
    opts = opts || {};
    function navItem(n) {
      const isActive = active === n.key;
      let b = '';
      if (n.key === 'files') {
        if (opts.filesNote) b = '<span class="side-note side-note-flag">' + opts.filesNote + '</span>';
        else if (opts.badge) b = '<span class="side-badge" aria-label="' + opts.badge + ' 条待确认邀请">' + opts.badge + '</span>';
      }
      return '<div class="side-item' + (isActive ? ' is-active' : '') + '" role="link" aria-current="' + (isActive ? 'page' : 'false') + '">' + icon(n.icon, 19) + '<span>' + n.label + '</span>' + b + '</div>';
    }
    return '<aside class="win-side">' +
      '<div class="side-decor" aria-hidden="true"><svg viewBox="0 0 228 260" width="228" height="260" fill="none"><path d="M-20 250C40 190 52 132 118 124s96 38 150-34" stroke="#F6F2EA" stroke-opacity=".05" stroke-width="1.4"/><path d="M-20 268C46 212 64 158 124 150s92 34 154-26" stroke="#F6F2EA" stroke-opacity=".04" stroke-width="1.4"/><path d="M-20 286C52 234 76 184 130 176s88 30 158-18" stroke="#E4573B" stroke-opacity=".14" stroke-width="1.4"/></svg></div>' +
      '<div class="side-brand">' + brandMark(36, 'light') + '<div class="side-brand-text"><span class="side-wordmark">LanClip</span></div></div>' +
      '<div class="side-rule"></div>' +
      '<nav class="side-nav" aria-label="主导航">' + WIN_NAV.map(navItem).join('') + '</nav>' +
      '<div class="side-spacer"></div>' +
      '<nav class="side-nav side-nav-bottom" aria-label="辅助导航">' +
      '<div class="side-item" role="link">' + icon('settings', 19) + '<span>设置</span></div>' +
      '<div class="side-item" role="link">' + icon('logs', 19) + '<span>日志</span></div>' +
      '</nav>' +
      '<div class="side-device"><div class="side-device-top"><span class="status-dot dot-on-deep"></span><span class="side-device-name">ZPW-PC</span><span class="side-device-tag">本机</span></div><div class="side-device-sub">服务运行中</div></div>' +
      '<div class="side-version"><span>Phase 06 · 设计稿</span></div>' +
      '</aside>';
  }

  function winTitlebar() {
    return '<div class="win-titlebar">' + brandMark(18, 'light') + '<span class="tb-name">LanClip</span><span class="tb-spacer"></span>' +
      '<span class="tb-winbtn">' + icon('chevron-down', 12) + '</span><span class="tb-winbtn"><svg width="11" height="11" viewBox="0 0 12 12"><rect x="1.5" y="1.5" width="9" height="9" rx="1" fill="none" stroke="currentColor" stroke-width="1.2"/></svg></span><span class="tb-winbtn tb-close">' + icon('x', 12) + '</span></div>';
  }

  function winTopbar(statusHtml) {
    return '<div class="win-topbar"><div class="topbar-date"><span class="date-sq"></span><span>12 月 18 日 · 周五</span><span class="date-sep"></span><span class="date-clock">14:36</span></div>' +
      '<div class="topbar-right">' + statusHtml + '<span class="topbar-sep"></span><button type="button" class="lang-btn">' + icon('globe', 14) + '<span>简体中文</span>' + icon('chevron-down', 11) + '</button></div></div>';
  }

  function pageHead(kicker, title, sub, actions) {
    return '<header class="page-head"><div class="page-head-l"><div class="kicker"><span class="kicker-bar"></span>' + kicker + '</div><h1>' + title + '</h1>' + (sub ? '<p class="page-sub">' + sub + '</p>' : '') + '</div>' + (actions ? '<div class="page-actions">' + actions + '</div>' : '') + '</header>';
  }

  function stateBadge(tone, iconName, label) {
    return '<span class="state-badge state-' + tone + '">' + icon(iconName, 13) + label + '</span>';
  }

  function winFrame(opts) {
    return '<div class="win-frame" role="img" aria-label="' + (opts.aria || 'LanClip Windows 界面设计稿') + '">' +
      winTitlebar() +
      '<div class="win-body">' + winSidebar(opts.active, { badge: opts.badge, filesNote: opts.filesNote }) +
      '<main class="win-main">' + winTopbar(opts.statusHtml) + '<div class="win-page">' + opts.page + '</div></main></div>' +
      (opts.overlay || '') + '</div>';
  }

  /* -------------------------------- W1 ------------------------------------ */
  function clipCard(o) {
    const isImage = o.kind === 'image';
    return '<article class="clip-card' + (o.latest ? ' is-latest' : '') + '">' +
      '<div class="clip-top"><span class="type-chip ' + (isImage ? 'type-image' : 'type-text') + '">' + icon(isImage ? 'image' : 'text', 12) + (isImage ? '图片' : '文字') + '</span>' +
      '<span class="clip-meta">' + o.source + '<i>·</i>' + o.time + '</span>' + (o.latest ? '<span class="latest-tag">最新</span>' : '') +
      '<button type="button" class="btn btn-secondary btn-sm clip-copy">' + icon('copy', 13) + '<span>复制</span></button></div>' +
      (isImage
        ? '<div class="clip-image-row"><div class="img-ph">' + imagePh() + '</div><div class="img-info"><div class="img-name">设计稿速览.png</div><div class="img-sub">PNG · 1280 × 720 · 1.2 MB</div></div></div>'
        : '<p class="clip-text">' + o.text + '</p>') +
      '</article>';
  }

  function winW1() {
    const inbox = '<div class="inbox-row">' +
      '<div class="invite-strip"><span class="invite-ico">' + icon('inbox', 19) + '</span><div class="invite-main"><div class="invite-kicker">收件箱 · 1 条待确认</div><div class="invite-title">手机A 想发送 2 个文件 <span class="invite-dot">·</span> 6.0 MB</div><div class="invite-sub">' + icon('clock', 12) + '等待你确认 · 保存到 下载\\LanClip\\</div></div><div class="inbox-actions">' + btn('secondary', '拒绝', null, { size: 'md' }) + btn('primary', '查看', 'eye', { size: 'md', isize: 14 }) + '</div></div>' +
      '<div class="recent-strip"><span class="ftile ft-pdf">PDF</span><div class="recent-main"><div class="recent-kicker">最近文件</div><div class="recent-title">合同扫描.pdf</div><div class="recent-sub"><span class="ok-inline">' + icon('check', 11) + '已保存</span><i>·</i>2.4 MB</div></div><button type="button" class="link-btn link-ink recent-link">' + icon('folder-open', 15) + '<span>打开所在位置</span></button></div>' +
      '</div>';

    const hist = '<section class="hist" aria-label="剪贴板历史">' +
      '<div class="hist-head"><div class="hist-title-wrap"><h2 class="sec-title">剪贴板历史</h2><span class="count-chip">8 条</span><span class="no-file-note">' + icon('shield', 12) + '文件不会进入历史</span></div>' +
      '<button type="button" class="link-ink hist-clear">清空历史</button></div>' +
      '<div class="hist-list">' +
      clipCard({ kind: 'text', source: '手机A', time: '14:32', latest: true, text: '下午的评审改到 3 点，地点 4F 青竹厅。记得带上打印好的合同扫描件。' }) +
      clipCard({ kind: 'image', source: 'ZPW-PC', time: '14:28' }) +
      clipCard({ kind: 'text', source: 'ZPW-PC', time: '14:20', text: '把 3F 会议室换成 4F 青竹厅，其他不变。' }) +
      clipCard({ kind: 'text', source: '手机B', time: '昨天 18:02', text: '会议室投影仪遥控器在讲台左边第二个抽屉。' }) +
      '<button type="button" class="hist-more">' + icon('chevron-down', 13) + '还有 4 条</button>' +
      '</div></section>';

    const rail = '<aside class="rail">' +
      '<section class="rail-card"><div class="rail-head"><h3 class="rail-h3">已配对设备</h3><button type="button" class="link-ink rail-link">管理设备' + icon('chevron-right', 11) + '</button></div>' +
      '<div class="rail-dev"><span class="status-dot dot-on"></span><span class="rail-dev-name">手机A</span><span class="rail-dev-state">在线</span><span class="rail-dev-meta">刚刚活跃</span></div>' +
      '<div class="rail-dev"><span class="status-dot dot-off"></span><span class="rail-dev-name">手机B</span><span class="rail-dev-state">离线</span><span class="rail-dev-meta">昨天 18:02</span></div></section>' +
      '<section class="rail-card"><div class="rail-kicker">' + icon('clipboard', 12) + '当前剪贴板</div><div class="rail-quote">把 3F 会议室换成 4F 青竹厅，其他不变。</div><div class="rail-quote-meta">文字 · 22 字 · 14:35 复制</div></section>' +
      '</aside>';

    const page = pageHead('CLIPBOARD', '剪贴板', '复制即同步。', btn('primary', '发送当前剪贴板', 'send', { size: 'md' })) +
      inbox + '<div class="win-grid">' + hist + rail + '</div>';

    return winFrame({ active: 'clip', badge: 1, statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W1 已连接 · 剪贴板' });
  }

  /* -------------------------------- W2 ------------------------------------ */
  function winW2() {
    const page = pageHead('DEVICES', '设备', '配对手机。离线时，历史仍可用。') +
      '<div class="w-alert w-alert-warn">' + icon('wifi-off', 17) + '<span><b>未连接任何手机</b> · 剪贴板同步暂停</span><span class="w-alert-side"><span class="status-dot dot-on"></span>历史仍可用</span></div>' +
      '<div class="w2-top">' +
      '<section class="card pairing-card"><div class="pair-head"><span class="tile-ico tile-ver">' + icon('qr', 20) + '</span><div><h2 class="card-h2">用手机扫码配对</h2><p class="card-sub">手机与电脑连接同一 Wi-Fi 或热点。</p></div></div>' +
      '<div class="pair-body"><div class="qr-box"><div class="qr-frame">' + fakeQr() + '</div><div class="qr-cap">' + icon('info', 11) + '示例图案 · 不可扫码</div></div>' +
      '<div class="pair-side"><div class="pair-label">配对码 <span class="demo-chip">演示占位</span></div><div class="pair-code">000 000</div><div class="pair-hint">' + icon('clock', 12) + '10 分钟内有效 · 用后自动更换</div>' + btn('secondary', '重新生成', 'refresh', { size: 'md', isize: 14 }) +
      '<div class="pair-rule"></div><div class="pair-label">电脑地址</div><div class="addr-row"><code class="addr">192.168.1.24:8765</code><button type="button" class="link-btn">' + icon('copy', 13) + '复制地址</button></div><p class="pair-tip">扫码不便时，也可以在手机端手动输入地址和配对码。</p></div></div></section>' +
      '<section class="card devices-card"><div class="card-head"><h2 class="card-h2">已配对设备</h2><span class="count-chip">2 台</span><span class="card-head-r">0 台在线</span></div>' +
      '<div class="pdev"><span class="pdev-ico">' + icon('phone', 20) + '</span><div class="pdev-main"><div class="pdev-name">手机A <span class="chip chip-off">离线</span></div><div class="pdev-sub">今天 14:32 在线</div></div>' + btn('secondary', '重试连接', 'refresh', { size: 'sm', isize: 13 }) + '</div>' +
      '<div class="pdev"><span class="pdev-ico">' + icon('phone', 20) + '</span><div class="pdev-main"><div class="pdev-name">手机B <span class="chip chip-off">离线</span></div><div class="pdev-sub">昨天 18:02 在线</div></div>' + btn('secondary', '重试连接', 'refresh', { size: 'sm', isize: 13 }) + '</div>' +
      '<div class="dev-cap"><span class="dev-cap-k">' + icon('transfer', 13) + '文件能力</span><b>未启用</b><span class="dev-cap-note">后续版本启用，剪贴板不受影响</span></div>' +
      '<p class="dev-foot">' + icon('info', 12) + '离线只影响同步；历史仍在本机，可继续查看与复制。</p></section>' +
      '</div>' +
      '<section class="card tips-card tips-wide"><div class="tips-title">' + icon('help', 15) + '连不上？先检查</div><div class="tips-row"><div class="tip"><span class="tip-no">01</span><div><b>同一个网络</b><span>手机和电脑连同一个 Wi-Fi 或热点。</span></div></div><div class="tip"><span class="tip-no">02</span><div><b>防火墙放行</b><span>允许 LanClip 通过专用和公用网络。</span></div></div><div class="tip"><span class="tip-no">03</span><div><b>没有 AP 隔离</b><span>访客或公共 Wi-Fi 可能禁止设备互访。</span></div></div></div></section>';
    return winFrame({ active: 'devices', statusHtml: pill('未连接设备', 'warn'), page: page, aria: 'W2 未连接 · 设备与配对' });
  }

  /* --------------------- files page (background for W3) ------------------- */
  function filesIdlePage() {
    return pageHead('FILES', '文件传输', '选择文件后，再选择接收的手机。', btn('primary', '选择文件', 'plus', { size: 'md' })) +
      '<section class="drop-card drop-wide"><span class="drop-ico">' + icon('upload', 24) + '</span><h2>把文件拖到这里</h2><p>或点右上角「选择文件」；拖入后还要确认接收的手机，不会直接发送。</p><div class="drop-chips"><span class="soft-chip">支持多选</span><span class="soft-chip">原图不压缩</span></div></section>';
  }

  /* -------------------------------- W3 ------------------------------------ */
  function winW3() {
    const overlay = '<div class="w3-backdrop" role="dialog" aria-modal="true" aria-label="选择接收的手机">' +
      '<div class="modal w3-modal">' +
      '<div class="modal-head"><div><div class="kicker"><span class="kicker-bar"></span>SEND FILES</div><h2 class="modal-h2">选择接收的手机</h2></div><button type="button" class="icon-btn" aria-label="关闭">' + icon('x', 18) + '</button></div>' +
      '<div class="modal-sec"><div class="sec-row"><span class="sec-label">本次文件</span><span class="sec-count">2 个文件 · 6.5 MB</span><span class="sec-spacer"></span><button type="button" class="link-btn">' + icon('edit', 13) + '更改文件</button></div>' +
      '<div class="file-list paper-list"><div class="fl-row">' + ftile('pdf', true) + '<div class="fl-main"><div class="fl-name">合同扫描.pdf</div></div><span class="fl-size">2.4 MB</span></div><div class="fl-row">' + ftile('jpg', true) + '<div class="fl-main"><div class="fl-name">原图 IMG_2048.jpg <span class="mini-tag">原图不压缩</span></div></div><span class="fl-size">4.1 MB</span></div></div></div>' +
      '<div class="modal-sec"><div class="sec-row"><span class="sec-label">发送给</span><span class="sec-hint">已配对手机</span></div><div class="target-list">' +
      '<div class="target is-selected" role="radio" aria-checked="true"><span class="radio">' + icon('check', 12) + '</span><span class="target-ico">' + icon('phone', 19) + '</span><div class="target-main"><div class="target-name">手机A <span class="chip chip-on">在线</span></div><div class="target-sub">刚刚活跃 · 同一 Wi-Fi</div></div><span class="target-pick">已选择</span></div>' +
      '<div class="target" role="radio" aria-checked="false"><span class="radio"></span><span class="target-ico">' + icon('phone', 19) + '</span><div class="target-main"><div class="target-name">手机B <span class="chip chip-off">离线</span></div><div class="target-sub">离线也可发送 · 有效期内上线即可接受</div></div><span class="target-pick target-pick-soft">可发送</span></div>' +
      '</div></div>' +
      '<div class="modal-note">' + icon('lock', 15) + '<span>对方确认并保存后，才算发送成功。邀请自创建起 10 分钟内有效；对方接受前不发送正文。</span></div>' +
      '<div class="modal-foot"><span class="foot-hint">' + icon('shield', 13) + '只发给选中的手机，其他设备看不到</span><div class="modal-actions">' + btn('secondary', '取消', null, { size: 'md' }) + btn('primary', '发送邀请', 'send', { size: 'md' }) + '</div></div>' +
      '</div></div>';
    return winFrame({ active: 'files', statusHtml: pill('手机A 已连接', 'on'), page: filesIdlePage(), overlay: overlay, aria: 'W3 选择设备 · 发送文件' });
  }

  /* -------------------------------- W4 ------------------------------------ */
  function fileRow(kind, name, size, opts) {
    opts = opts || {};
    return '<div class="fl-row">' + ftile(kind, true) + '<div class="fl-main"><div class="fl-name">' + name + (opts.tag ? ' <span class="mini-tag">' + opts.tag + '</span>' : '') + '</div></div><span class="fl-size">' + size + '</span></div>';
  }

  function winW4() {
    const page = pageHead('INCOMING · 收件箱', '手机A 想发送 3 个文件', '自创建起 10 分钟内有效 · 还剩 9 分 42 秒', stateBadge('warn', 'clock', '等待确认')) +
      '<div class="receive-wrap"><section class="card receive-card">' +
      '<div class="file-list big-list receive-list">' + fileRow('zip', '设计稿.zip', '18.4 MB') + fileRow('jpg', '现场照片.jpg', '4.2 MB') + fileRow('txt', '说明.txt', '12 KB') + '<div class="receive-total"><span>3 个文件</span><b>共 22.6 MB</b></div></div>' +
      '<div class="save-row"><span class="save-ico">' + icon('folder', 19) + '</span><div class="save-main"><div class="save-label">保存到</div><div class="save-path">下载\\LanClip\\</div></div><span class="save-space">' + icon('check-circle', 13) + '可用 86.4 GB</span>' + btn('secondary', '更改', 'edit', { size: 'md', isize: 14 }) + '</div>' +
      '<div class="w4-reserve">' + icon('drive', 14) + '<span>预计需预留约 <b>90 MB</b>（含 64 MiB 余量）</span></div>' +
      '<div class="soft-note soft-note-teal">' + icon('lock', 15) + '<span>你确认前，对方不会发送文件正文。</span></div>' +
      '<div class="receive-actions">' + btn('secondary', '拒绝', 'x', { size: 'lg', isize: 16 }) + btn('primary', '接收', 'download', { size: 'lg', isize: 17 }) + '</div>' +
      '</section>' +
      '<div class="receive-cross">' + icon('inbox', 13) + '同一邀请也在剪贴板页的收件箱里。<button type="button" class="link-btn">去剪贴板' + icon('arrow-up-right', 12) + '</button></div></div>';
    return winFrame({ active: 'files', badge: 1, statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W4 待接收 · 来自手机A 的文件邀请' });
  }

  /* -------------------------------- W5 ------------------------------------ */
  function winW5() {
    const page = pageHead('FILES · 接收中', '正在接收', '来自 手机A · 保存到 下载\\LanClip\\') +
      '<section class="card w5-overall">' +
      '<div class="w5o-left"><span class="state-badge state-live">' + icon('download', 13) + '接收中</span><div class="overall-pct">94<small>%</small></div><div class="overall-size">21.2 / 22.6 MB</div></div>' +
      '<div class="w5o-mid"><div class="w5o-bar-row"><div class="bar bar-xl"><i style="width:94%"></i></div><span class="w5o-bar-note">' + icon('check', 12) + '已保存 2 / 3</span></div><div class="overall-meta"><span>' + icon('zap', 14) + '12.6 MB/s</span><span>' + icon('clock', 14) + '剩余不到 1 秒</span><span>' + icon('drive', 14) + '需预留约 90 MB</span></div><div class="overall-foot">' + icon('clipboard', 13) + '剪贴板同步照常 · 文件不进历史</div></div>' +
      '<div class="w5o-right">' + btn('secondary', '取消传输', 'stop', { size: 'lg', isize: 17, cls: 'w5-cancel' }) + '</div>' +
      '</section>' +
      '<section class="card queue-card w5-queue"><div class="card-head"><h2 class="card-h2">接收队列</h2><span class="count-chip">3 个文件</span><span class="card-head-r">' + icon('info', 12) + '校验通过并写入后，才显示「已保存」</span></div>' +
      '<div class="queue-row is-done">' + ftile('zip') + '<div class="q-main"><div class="q-name">设计稿.zip</div><div class="q-meta">18.4 MB · 已保存</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="icon-link" title="打开所在位置" aria-label="打开所在位置">' + icon('folder-open', 15) + '</button></div>' +
      '<div class="queue-row is-done">' + ftile('txt') + '<div class="q-main"><div class="q-name">说明.txt</div><div class="q-meta">12 KB · 已保存</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="icon-link" title="打开所在位置" aria-label="打开所在位置">' + icon('folder-open', 15) + '</button></div>' +
      '<div class="queue-row is-active">' + ftile('jpg') + '<div class="q-main"><div class="q-name">现场照片.jpg <span class="q-state">正在接收</span></div><div class="q-meta">2.8 / 4.2 MB</div><div class="bar bar-sm"><i style="width:66%"></i></div></div><span class="q-pct">66%</span></div>' +
      '</section>';
    return winFrame({ active: 'files', statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W5 传输中 · 接收队列' });
  }

  /* -------------------------------- W6 ------------------------------------ */
  function winW6() {
    const page = pageHead('FILES · 结果', '传输中断，已保存 2 / 3', '来自 手机A · 接收 现场照片.jpg 时网络中断 · 保存到 下载\\LanClip\\',
      btn('secondary', '打开所在位置', 'folder-open', { size: 'md' }) + btn('primary', '重试失败项', 'refresh', { size: 'md' })) +
      '<div class="w6-wrap"><section class="card w6-card">' +
      '<div class="w6-stats"><div class="w6-stat w6-ok">' + icon('check-circle', 17) + '<b>2</b><span>已保存</span></div><div class="w6-stat w6-bad">' + icon('alert-circle', 17) + '<b>1</b><span>失败 · 未写入</span></div><div class="w6-path">' + icon('folder', 14) + '下载\\LanClip\\</div></div>' +
      '<div class="queue-row is-done">' + ftile('zip') + '<div class="q-main"><div class="q-name">设计稿.zip</div><div class="q-meta">18.4 MB · 已保存</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="link-btn q-open">' + icon('folder-open', 14) + '打开</button></div>' +
      '<div class="queue-row is-failed">' + ftile('jpg') + '<div class="q-main"><div class="q-name">现场照片.jpg <span class="q-state q-state-bad">' + icon('alert-circle', 12) + '失败</span></div><div class="q-meta">网络中断 · 未写入 · 已接收 1.6 / 4.2 MB</div><div class="q-error">' + icon('refresh', 12) + '重试从 0 开始，不会留下半个文件</div></div><span class="q-status q-bad">未保存</span>' + btn('secondary', '重试', 'refresh', { size: 'sm', isize: 12, cls: 'q-retry' }) + '</div>' +
      '<div class="queue-row is-done">' + ftile('txt') + '<div class="q-main"><div class="q-name">说明.txt</div><div class="q-meta">12 KB · 已保存</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="link-btn q-open">' + icon('folder-open', 14) + '打开</button></div>' +
      '<div class="w6-notes"><div class="w6-note">' + icon('refresh', 14) + '<span><b>重试只补失败的 现场照片.jpg</b>，已保存的 2 个文件不会重复写入。</span></div><div class="w6-note">' + icon('send', 14) + '<span><b>发送方只看到已保存的 2 项</b>——「已发送」不等于「已保存」。</span></div></div>' +
      '</section></div>';
    return winFrame({ active: 'files', statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W6 部分失败 · 传输结果' });
  }

  /* -------------------------------- W7 ------------------------------------ */
  /* W7 = 电脑 → 手机方向。三态并排仅为设计对照（评审稿）；真实运行时只显示当前状态。*/
  function winW7() {
    const page = pageHead('FILES · 发送队列', '发送给 手机A', '设计对照：三态同屏；运行时只显示当前状态。') +
      '<div class="send-batch"><span class="ftile ft-pdf">PDF</span><b>合同扫描.pdf</b><span class="send-batch-size">2.4 MB</span><span class="send-batch-sep"></span><span class="ftile ft-jpg">JPG</span><b>原图 IMG_2048.jpg</b><span class="send-batch-size">4.1 MB</span><span class="send-batch-total">2 个文件 · 6.5 MB</span></div>' +
      '<div class="send-grid">' +
      '<section class="send-card sc-accept"><div class="send-card-top"><span class="send-no">01</span>' + stateBadge('warn', 'clock', '等待接受') + '</div><h2 class="send-title">等待对方接受</h2><div class="send-big send-big-wait">09:42</div><div class="send-sub">邀请已发出 · 自创建起 10 分钟内有效</div>' +
      '<ul class="send-points"><li>已向 手机A 发出邀请</li><li>对方接受前不发送正文</li><li>手机A 离线也可等待；有效期内上线即可接受</li></ul>' +
      '<div class="send-actions">' + btn('secondary', '取消邀请', 'x', { size: 'lg', block: true, isize: 15 }) + '</div></section>' +
      '<section class="send-card sc-send"><div class="send-card-top"><span class="send-no">02</span>' + stateBadge('live', 'send', '发送中') + '</div><h2 class="send-title">正在发送</h2><div class="send-pct">46<small>%</small></div><div class="send-sub"><b>3.0 / 6.5 MB</b> · 8.4 MB/s · 剩余约 1 秒</div><div class="bar bar-lg"><i style="width:46%"></i></div>' +
      '<div class="send-files"><div class="send-file"><span class="ftile ft-pdf">PDF</span><span class="sf-name">合同扫描.pdf</span><span class="sf-state">已传完 2.4 MB</span></div><div class="send-file"><span class="ftile ft-jpg">JPG</span><span class="sf-name">原图 IMG_2048.jpg</span><span class="sf-state sf-live">37% · 0.6 / 4.1 MB</span></div></div>' +
      '<div class="send-actions">' + btn('secondary', '取消发送', 'x', { size: 'lg', block: true, isize: 15 }) + '</div></section>' +
      '<section class="send-card sc-save"><div class="send-card-top"><span class="send-no">03</span>' + stateBadge('wait', 'shield', '待保存') + '</div><h2 class="send-title">等待对方保存</h2><div class="send-big send-big-sm">6.5 / 6.5 MB</div><div class="send-sub">文件已传完，等待 手机A 校验并保存</div>' +
      '<div class="send-alert">' + icon('alert-circle', 15) + '<span><b>已发送 ≠ 已保存</b>。对方确认写入后，才算成功。</span></div>' +
      '<div class="send-actions send-actions-row">' + btn('secondary', '取消', null, { size: 'lg', isize: 15 }) + btn('primary', '继续等待', 'clock', { size: 'lg', isize: 15 }) + '</div></section>' +
      '</div>' +
      '<div class="send-note">设计对照：运行时只显示当前一态（三张卡不会同时出现）。</div>' +
      '<div class="send-rail"><span class="sr-step sr-1">等待接受</span><span class="sr-arr">→</span><span class="sr-step sr-2">正在发送</span><span class="sr-arr">→</span><span class="sr-step sr-3">等待保存</span><span class="sr-arr">→</span><span class="sr-step sr-4">' + icon('check-circle', 13) + '已保存 <em>对方确认写入后</em></span></div>';
    return winFrame({ active: 'files', statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W7 发送等待 · 等待接受 / 正在发送 / 等待对方保存' });
  }

  /* -------------------------------- W8 ------------------------------------ */
  function winW8() {
    const page = pageHead('FILES', '文件传输', '当前版本仅启用共享剪贴板。') +
      '<div class="placeholder-wrap"><div class="placeholder">' +
      '<span class="ph-ico">' + icon('transfer', 30) + '</span>' +
      '<div class="kicker ph-kicker"><span class="kicker-bar"></span>NOT YET AVAILABLE · 暂未启用</div>' +
      '<h2 class="ph-title">文件传输将在后续版本启用</h2>' +
      '<p class="ph-body">文件传输默认关闭。剪贴板同步、配对与历史不受影响，无需重新配对。</p>' +
      '<div class="ph-chips"><span class="soft-chip">' + icon('check', 12) + '剪贴板照常可用</span><span class="soft-chip">无需重新配对</span><span class="soft-chip">启用后在这里收件</span></div>' +
      '<div class="ph-cap"><div class="ph-cap-item"><span>剪贴板</span><b class="ph-on">' + icon('check-circle', 14) + '已启用</b></div><div class="ph-cap-item"><span>文件传输</span><b class="ph-off"><i></i>未启用</b></div><div class="ph-cap-item"><span>手机A / 手机B</span><b class="ph-off"><i></i>仅剪贴板</b></div><div class="ph-cap-item"><span>文件端口 8766</span><b class="ph-off"><i></i>未启用</b></div></div>' +
      '<p class="ph-note">本机未启用，或设备显示「需升级」时，都只显示这个占位；不会出现选择文件、发送或接收操作。</p>' +
      '</div></div>';
    return winFrame({ active: 'files', filesNote: '未启用', statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W8 文件传输未启用 · 占位' });
  }

  /* ============================== ANDROID ================================= */
  function andStatus() {
    return '<div class="and-status"><span class="as-time">9:41</span><span class="as-icons">' +
      '<svg width="17" height="12" viewBox="0 0 17 12" aria-hidden="true"><rect x="0" y="7.6" width="2.8" height="4.4" rx=".8" fill="#16262B"/><rect x="4.4" y="5.4" width="2.8" height="6.6" rx=".8" fill="#16262B"/><rect x="8.8" y="2.8" width="2.8" height="9.2" rx=".8" fill="#16262B"/><rect x="13.2" y=".4" width="2.8" height="11.6" rx=".8" fill="#16262B"/></svg>' +
      '<svg width="16" height="12" viewBox="0 0 16 12" aria-hidden="true"><path d="M1 4.2a10.6 10.6 0 0 1 14 0M3.5 6.7a6.8 6.8 0 0 1 9 0M6.1 9.1a3 3 0 0 1 3.8 0" fill="none" stroke="#16262B" stroke-width="1.5" stroke-linecap="round"/><circle cx="8" cy="11" r="1" fill="#16262B"/></svg>' +
      '<svg width="25" height="12" viewBox="0 0 25 12" aria-hidden="true"><rect x=".8" y=".8" width="20.4" height="10.4" rx="3" fill="none" stroke="#16262B" stroke-width="1.3"/><rect x="2.6" y="2.6" width="14.4" height="6.8" rx="1.6" fill="#16262B"/><path d="M23 4.2v3.6" stroke="#16262B" stroke-width="1.8" stroke-linecap="round"/></svg>' +
      '</span></div>';
  }

  function andNav(active, badge) {
    const items = [{ key: 'clip', label: '剪贴板', icon: 'clipboard' }, { key: 'files', label: '文件', icon: 'transfer' }, { key: 'devices', label: '设备', icon: 'devices' }];
    return '<nav class="and-nav" aria-label="主导航">' + items.map(function (n) {
      const on = active === n.key;
      return '<div class="and-tab' + (on ? ' is-active' : '') + '" role="link" aria-current="' + (on ? 'page' : 'false') + '"><span class="and-tab-ico">' + icon(n.icon, 22) + (n.key === 'files' && badge ? '<span class="and-badge" aria-label="' + badge + ' 条待确认邀请">' + badge + '</span>' : '') + '</span><span class="and-tab-label">' + n.label + '</span></div>';
    }).join('') + '</nav><div class="and-gesture"><i></i></div>';
  }

  function andBar(left, right) {
    return '<div class="and-actionbar">' + left + right + '</div><div class="and-gesture"><i></i></div>';
  }

  function andTabFrame(o) {
    return '<div class="and-frame" role="img" aria-label="' + (o.aria || 'LanClip Android 界面设计稿') + '">' + andStatus() +
      '<div class="and-appbar"><span class="and-mark">' + brandMark(26, 'light') + '</span><span class="and-word">LanClip</span>' + o.pillHtml + '<span class="and-appbar-spacer"></span><button type="button" class="and-gear" aria-label="设置">' + icon('settings', 20) + '</button></div>' +
      '<div class="and-scroll"><div class="and-scroll-inner' + (o.scrollClass || '') + '">' + o.content + '</div></div>' +
      '<div class="and-footer">' + andNav(o.active, o.badge) + '</div></div>';
  }

  function andSubFrame(o) {
    return '<div class="and-frame" role="img" aria-label="' + (o.aria || 'LanClip Android 界面设计稿') + '">' + andStatus() +
      '<div class="and-appbar and-appbar-sub"><button type="button" class="and-back" aria-label="返回">' + icon('arrow-left', 22) + '</button><span class="and-subtitle">' + o.title + '</span><span class="and-appbar-spacer"></span>' + o.pillHtml + '</div>' +
      '<div class="and-scroll"><div class="and-scroll-inner' + (o.scrollClass || '') + '">' + o.content + '</div></div>' +
      '<div class="and-footer">' + o.bar + '</div></div>';
  }

  function aClipCard(o) {
    const isImage = o.kind === 'image';
    return '<article class="a-clip-card' + (o.latest ? ' is-latest' : '') + '">' +
      '<div class="a-clip-top"><span class="type-chip ' + (isImage ? 'type-image' : 'type-text') + '">' + icon(isImage ? 'image' : 'text', 12) + (isImage ? '图片' : '文字') + '</span><span class="a-clip-meta">' + o.source + ' · ' + o.time + '</span>' + (o.latest ? '<span class="latest-tag">最新</span>' : '') + '<button type="button" class="a-copy">' + icon('copy', 13) + '复制</button></div>' +
      (isImage ? '<div class="a-img">' + imagePh() + '</div><div class="a-img-foot">设计稿速览.png · 1280 × 720 · PNG 1.2 MB</div>' : '<p class="a-clip-text">' + o.text + '</p>') +
      '</article>';
  }

  /* -------------------------------- A1 ------------------------------------ */
  function andA1() {
    const content = '<div class="a-inbox"><div class="a-inbox-top"><span class="a-inbox-ico">' + icon('inbox', 17) + '</span><div class="a-inbox-main"><div class="a-inbox-title">ZPW-PC 想发送 2 个文件 <span class="a-inbox-dot">·</span> 6.0 MB</div><div class="a-inbox-sub">' + icon('clock', 11) + '收件箱 · 等待确认</div></div></div><div class="a-inbox-foot"><span class="a-inbox-note">' + icon('lock', 11) + '同意前不下载正文</span><div class="a-inbox-actions">' + btn('secondary', '拒绝', null, { size: 'xs' }) + btn('primary', '查看', 'eye', { size: 'xs', isize: 12 }) + '</div></div></div>' +
      '<div class="a-sec-head"><div class="a-sec-title-wrap"><h2 class="a-sec-title">剪贴板</h2><span class="count-chip">8 条</span><span class="count-chip count-chip-quiet">不含文件</span></div><button type="button" class="a-send-chip">' + icon('send', 13) + '发送手机剪贴板</button></div>' +
      '<div class="a-clip-list">' +
      aClipCard({ kind: 'text', source: 'ZPW-PC', time: '14:32', latest: true, text: '下午的评审改到 3 点，地点 4F 青竹厅。' }) +
      aClipCard({ kind: 'image', source: 'ZPW-PC', time: '14:28' }) +
      aClipCard({ kind: 'text', source: 'ZPW-PC', time: '14:20', text: '把 3F 会议室换成 4F 青竹厅，其他不变。' }) +
      '</div>' +
      '<div class="a-recent"><div class="a-recent-head"><span class="a-recent-label">' + icon('history', 13) + '最近文件</span></div><div class="a-recent-row"><span class="ftile ft-pdf">PDF</span><div class="a-recent-main"><div class="a-recent-name">合同扫描.pdf</div><div class="a-recent-sub"><span class="ok-inline">' + icon('check', 11) + '已保存</span> · 2.4 MB · 刚刚</div></div><button type="button" class="a-open-btn">' + icon('folder-open', 13) + '打开</button></div></div>';
    return andTabFrame({ active: 'clip', badge: 1, pillHtml: pill('ZPW-PC 已连接', 'on', true), content: content, aria: 'A1 已连接 · 剪贴板' });
  }

  /* -------------------------------- A2 ------------------------------------ */
  function andA2() {
    const content = '<section class="a-hero"><div class="a-hero-art">' + signalOffArt() + '</div><h1 class="a-hero-title">还没连上电脑</h1><p class="a-hero-sub">连接同一 Wi-Fi 或热点，扫码连接；也可以手动输入地址。</p><div class="a-hero-actions">' + btn('primary', '扫码连接', 'qr', { block: true, size: 'lg', isize: 17 }) + btn('secondary', '手动输入地址', 'keyboard', { block: true, size: 'md', isize: 15 }) + '</div></section>' +
      '<div class="a-sec-head a-sec-head-tight"><div class="a-sec-title-wrap"><h2 class="a-sec-title">当前电脑</h2></div><span class="a-sec-hint">一次只连接一台</span></div>' +
      '<div class="a-pc-card"><span class="tile-ico tile-teal">' + icon('monitor', 19) + '</span><div class="a-pc-main"><div class="a-pc-name">ZPW-PC <span class="chip chip-off">离线</span></div><div class="a-pc-sub">最近在线：今天 14:32</div></div>' + btn('secondary', '重试', 'refresh', { size: 'sm', isize: 13 }) + '</div>' +
      '<div class="a-offline-empty"><span class="a-oe-ico">' + icon('history', 20) + '</span><div><b>连接电脑后查看剪贴板历史</b><span>离线期间不保存历史；换电脑需断开后重新扫码。</span><span>电脑离线时不能发送文件，也不会排队。</span></div></div>';
    return andTabFrame({ active: 'clip', pillHtml: pill('未连接', 'warn', true), content: content, scrollClass: ' a-vcenter', aria: 'A2 未连接 · 离线空态' });
  }

  /* -------------------------------- A3 ------------------------------------ */
  function andA3() {
    const content = '<div class="kicker"><span class="kicker-bar"></span>SEND FILES · 选择接收设备</div><h1 class="a-h1">发送给谁？</h1><p class="a-h1-sub">文件已选好。</p>' +
      '<div class="a-sec-row"><span class="a-field-label">已选文件</span><button type="button" class="link-btn">' + icon('edit', 13) + '更换文件</button></div>' +
      '<div class="a-file-card">' + ftile('zip', true) + '<div class="a-file-main"><div class="a-file-name">设计稿.zip</div><div class="a-file-meta">ZIP 压缩包 · 18.4 MB</div></div></div>' +
      '<div class="a-sec-row"><span class="a-field-label">发送给</span><span class="a-sec-hint">当前电脑</span></div>' +
      '<div class="a-target-list"><div class="a-target is-selected" role="radio" aria-checked="true"><span class="radio">' + icon('check', 12) + '</span><span class="a-target-ico">' + icon('monitor', 20) + '</span><div class="a-target-main"><div class="a-target-name">ZPW-PC <span class="chip chip-on">在线</span></div><div class="a-target-sub">同一 Wi-Fi · 刚刚在线</div></div><span class="a-target-pick">已选择</span></div></div>' +
      '<p class="a-hint">' + icon('info', 12) + '只连接这一台电脑；电脑离线时不能发送，也不会排队。</p>' +
      '<div class="a-callout">' + icon('lock', 15) + '<div><b>对方确认并保存后，才算发送成功</b><span>邀请自创建起 10 分钟内有效；对方接受前不发送正文。</span></div></div>';
    const bar = andBar(btn('secondary', '取消', null, { size: 'lg', cls: 'a-cancel-btn' }), btn('primary', '发送邀请', 'send', { size: 'lg', cls: 'a-primary-btn', isize: 16 }));
    return andSubFrame({ title: '发送文件', pillHtml: pill('ZPW-PC 在线', 'on', true), content: content, scrollClass: ' a-vcenter', bar: bar, aria: 'A3 选择设备 · 发送文件（单电脑）' });
  }

  /* -------------------------------- A4 ------------------------------------ */
  function andA4() {
    const content = '<div class="kicker"><span class="kicker-bar"></span>INCOMING · 接收邀请</div>' +
      '<div class="a-invite-head"><span class="a-sender-ico">' + icon('monitor', 21) + '</span><div><h1 class="a-h1 a-h1-invite">ZPW-PC 想发送 2 个文件</h1><p class="a-h1-sub">' + icon('clock', 12) + '自创建起 10 分钟内有效 · 还剩 9 分 42 秒</p></div></div>' +
      '<div class="a-filelist"><div class="a-fl-row">' + ftile('jpg', true) + '<div class="a-fl-main"><div class="a-fl-name">原图 IMG_2048.jpg</div><div class="a-fl-meta">JPG 图片 · 原图不压缩</div></div><span class="a-fl-size">4.2 MB</span></div><div class="a-fl-row">' + ftile('pdf', true) + '<div class="a-fl-main"><div class="a-fl-name">合同.pdf</div><div class="a-fl-meta">PDF 文档</div></div><span class="a-fl-size">1.8 MB</span></div><div class="a-fl-foot"><span>2 个文件</span><b>共 6.0 MB</b></div></div>' +
      '<div class="a-save-card"><div class="a-save-main"><span class="a-save-ico">' + icon('folder', 17) + '</span><div><div class="a-field-label">保存到</div><div class="a-save-path">下载/LanClip</div></div></div>' + btn('secondary', '更改', 'edit', { size: 'sm', isize: 13 }) + '</div>' +
      '<div class="a-reserve"><span class="a-reserve-ico">' + icon('drive', 17) + '</span><div class="a-reserve-main"><b>预计需预留约 77 MB</b><span>暂存与最终文件短暂并存，另含 64 MiB 余量</span></div><span class="a-reserve-avail">' + icon('check-circle', 12) + '可用 38.2 GB</span></div>' +
      '<p class="a-hint a-hint-in">' + icon('info', 12) + '同名文件将另存，不覆盖；空间不足会在接收前提示</p>' +
      '<div class="a-callout a-callout-warm">' + icon('phone', 15) + '<div><b>接受后才开始下载文件正文</b><span>请保持 LanClip 在前台；切到后台或锁屏可能中断。</span></div></div>';
    const bar = andBar(btn('secondary', '拒绝', null, { size: 'lg', cls: 'a-cancel-btn' }), btn('primary', '接收并保存', 'download', { size: 'lg', cls: 'a-primary-btn', isize: 16 }));
    return andSubFrame({ title: '接收邀请', pillHtml: pill('ZPW-PC 在线', 'on', true), content: content, scrollClass: ' a-vcenter', bar: bar, aria: 'A4 待接收 · 来自 ZPW-PC 的邀请' });
  }

  /* -------------------------------- A5 ------------------------------------ */
  function andA5() {
    const content = '<div class="a-page-head"><div><div class="kicker"><span class="kicker-bar"></span>INCOMING · 来自 ZPW-PC</div><h1 class="a-h1">正在接收</h1><p class="a-h1-sub">保存到 下载/LanClip</p></div><span class="chip chip-on chip-lg">' + icon('download', 13) + '接收中</span></div>' +
      '<section class="a-overall-card"><div class="a-overall-top"><span class="a-pct">85<small>%</small></span><div class="a-overall-side"><span class="a-overall-size">5.1 / 6.0 MB</span><span class="a-overall-done">' + icon('check-circle', 13) + '已保存 1 / 2</span></div></div><div class="bar bar-md"><i style="width:85%"></i></div><div class="a-overall-meta"><span>' + icon('zap', 13) + '6.4 MB/s</span><span>' + icon('clock', 13) + '剩余不到 1 秒</span><span>' + icon('drive', 13) + '预留约 77 MB</span></div></section>' +
      '<section class="a-queue-card"><div class="a-card-head"><h2 class="a-card-title">文件队列</h2><span class="a-card-head-r">2 个文件</span></div><div class="a-q-row is-done">' + ftile('jpg') + '<div class="a-q-main"><div class="a-q-name">原图 IMG_2048.jpg</div><div class="a-q-meta">4.2 MB · 已保存到 下载/LanClip</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span></div><div class="a-q-row is-active">' + ftile('pdf') + '<div class="a-q-main"><div class="a-q-name">合同.pdf <span class="a-q-pct">50%</span></div><div class="a-q-meta">0.9 / 1.8 MB · 正在接收</div><div class="bar bar-sm"><i style="width:50%"></i></div></div></div></section>' +
      '<div class="a-foreground">' + icon('phone', 17) + '<div><b>请保持 LanClip 在前台</b><span>切到后台或锁屏可能中断传输。</span></div></div>' +
      '<button type="button" class="a-cancel-wide">' + icon('stop', 15) + '取消传输</button>' +
      '<div class="a-clip-note">' + icon('clipboard', 15) + '剪贴板同步照常，文件不进历史。</div>';
    return andTabFrame({ active: 'files', pillHtml: pill('ZPW-PC 已连接', 'on', true), content: content, scrollClass: ' a-vcenter', aria: 'A5 传输中 · 接收队列' });
  }

  /* -------------------------------- A6 ------------------------------------ */
  function andA6() {
    const content = '<div class="kicker"><span class="kicker-bar"></span>INCOMPLETE · 部分失败</div><h1 class="a-h1">传输中断</h1><p class="a-h1-sub">已保存 1 / 2 · 来自 ZPW-PC</p>' +
      '<section class="a-result-card"><div class="a-result-top"><span class="a-result-ico">' + icon('alert', 21) + '</span><div class="a-result-main"><div class="a-result-title">已保存 1 / 2</div><div class="a-result-sub">合同.pdf 未保存：网络中断，文件未写入。</div></div></div></section>' +
      '<section class="a-queue-card a-queue-fail"><div class="a-q-row is-done">' + ftile('jpg') + '<div class="a-q-main"><div class="a-q-name">原图 IMG_2048.jpg</div><div class="a-q-meta">4.2 MB · 已保存到 下载/LanClip</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="a-open-mini">打开</button></div><div class="a-q-row is-failed">' + ftile('pdf') + '<div class="a-q-main"><div class="a-q-name">合同.pdf <span class="q-state q-state-bad">' + icon('alert-circle', 12) + '失败</span></div><div class="a-q-meta">网络中断 · 未写入 · 已接收 0.7 MB</div><div class="q-error">' + icon('refresh', 12) + '重试从 0 开始，不会留下半个文件</div></div><button type="button" class="a-retry-mini">' + icon('refresh', 12) + '重试</button></div></section>' +
      '<div class="a-info-box">' + icon('info', 15) + '<div>重试只补失败项；原图不会重复写入，首版从 0 开始。</div></div>' +
      '<div class="a-result-actions">' + btn('secondary', '查看已保存', 'folder-open', { size: 'md', isize: 15, cls: 'a-view-btn' }) + btn('primary', '重试失败项', 'refresh', { size: 'md', isize: 15, cls: 'a-retry-btn' }) + '</div>';
    return andTabFrame({ active: 'files', pillHtml: pill('ZPW-PC 已连接', 'on', true), content: content, scrollClass: ' a-vcenter', aria: 'A6 部分失败 · 传输中断' });
  }

  /* -------------------------------- A7 ------------------------------------ */
  /* A7 = 手机 → 电脑方向。三态并排仅为设计对照（评审稿）；真实运行时只显示当前状态。
     手机→电脑：电脑离线时不能发起（无队列、无离线等待）；不要把 W7 的「离线也可等待」用到这里。*/
  function andA7() {
    const content = '<div class="kicker"><span class="kicker-bar"></span>SENDING · 发送队列</div><h1 class="a-h1">发送给 ZPW-PC</h1><p class="a-h1-sub">设计稿.zip · 18.4 MB · 设计对照：三态同屏，运行时只显示当前态</p>' +
      '<div class="a-ss-list">' +
      '<section class="a-ss a-ss-accept"><div class="a-ss-head"><span class="a-ss-no">1</span><b class="a-ss-title">等待对方接受</b><span class="a-ss-flag">等待接受</span></div><div class="a-ss-main"><span class="a-ss-big a-ss-count">09:42</span><div class="a-ss-info"><b>邀请已发给 ZPW-PC</b><span>自创建起 10 分钟内有效 · 接受前不传输正文</span></div></div><div class="a-ss-foot"><span class="a-ss-note">电脑离线后无法接受；可取消，重连后再发送</span><button type="button" class="a-ss-btn">取消邀请</button></div></section>' +
      '<section class="a-ss a-ss-send"><div class="a-ss-head"><span class="a-ss-no">2</span><b class="a-ss-title">正在发送</b><span class="a-ss-flag a-ss-flag-live">发送中</span></div><div class="a-ss-main"><span class="a-ss-big">68<small>%</small></span><div class="a-ss-info"><b>12.5 / 18.4 MB</b><span>6.4 MB/s · 剩余约 1 秒</span></div></div><div class="bar bar-md"><i style="width:68%"></i></div><div class="a-ss-foot"><span class="a-ss-note">字节进度，不代表对方已保存</span><button type="button" class="a-ss-btn">取消发送</button></div></section>' +
      '<section class="a-ss a-ss-save"><div class="a-ss-head"><span class="a-ss-no">3</span><b class="a-ss-title">等待对方保存</b><span class="a-ss-flag a-ss-flag-wait">待保存</span></div><div class="a-ss-main"><span class="a-ss-big a-ss-big-sm">18.4 / 18.4 MB</span><div class="a-ss-info"><b>文件已传完</b><span>等待 ZPW-PC 校验并保存</span></div></div><div class="a-ss-alert">' + icon('alert-circle', 13) + '已发送 ≠ 已保存；对方确认写入后才算成功。</div><div class="a-ss-foot"><span class="a-ss-note">可继续等待，或取消这次发送</span><span class="a-ss-actions"><button type="button" class="a-ss-btn a-ss-btn-soft">取消</button><button type="button" class="a-ss-btn a-ss-btn-primary">继续等待</button></span></div></section>' +
      '</div>' +
      '<p class="a-send-foot">' + icon('lock', 12) + '设计对照：运行时只显示当前一态；对方保存成功后才显示「已保存」。</p>';
    return andTabFrame({ active: 'files', pillHtml: pill('ZPW-PC 已连接', 'on', true), content: content, scrollClass: ' a-vcenter', aria: 'A7 发送等待 · 等待接受 / 正在发送 / 等待对方保存' });
  }

  /* -------------------------------- A8 ------------------------------------ */
  function andA8() {
    const content = '<div class="a-ph-wrap"><span class="a-ph-ico">' + icon('transfer', 26) + '</span><div class="kicker ph-kicker"><span class="kicker-bar"></span>NOT YET AVAILABLE · 暂未启用</div><h1 class="a-ph-title">文件传输将在后续版本启用</h1><p class="a-ph-body">当前版本只启用共享剪贴板。文件传输默认关闭，剪贴板照常同步。</p><div class="ph-chips"><span class="soft-chip">' + icon('check', 12) + '剪贴板照常可用</span><span class="soft-chip">无需重新配对</span></div><div class="a-ph-cap"><div class="a-ph-row"><span>剪贴板</span><b class="ph-on">' + icon('check-circle', 14) + '已启用</b></div><div class="a-ph-row"><span>文件传输</span><b class="ph-off"><i></i>未启用</b></div><div class="a-ph-row"><span>当前电脑 ZPW-PC</span><b class="ph-off"><i></i>仅剪贴板</b></div></div><p class="a-ph-note">本机未启用，或电脑显示「需升级」时，都只显示这个占位；不会出现选文件、发送或接收操作。</p></div>';
    return andTabFrame({ active: 'files', pillHtml: pill('ZPW-PC 已连接', 'on', true), content: content, aria: 'A8 文件传输未启用 · 占位' });
  }

  /* ============================ state metadata ============================ */
  const STATES = {
    win: [
      {
        id: 'w1', no: 'W1', name: '已连接 · 剪贴板', en: 'Connected / Clipboard', png: 'windows-states/w1-connected-clipboard.png',
        lead: '首开仍落在剪贴板：顶部收件箱条与最近文件；历史只有文字与图片。',
        notes: [
          '收件箱条展示手机A 的 2 个文件邀请；[查看] 进入 W4 的接收确认，[拒绝] 立即结束邀请，两处同步消失。',
          '最近文件行展示已保存的 合同扫描.pdf 与 [打开所在位置]；失败、进行中、待确认的文件不会出现在这里。',
          '点卡片或 [复制] 把内容写回电脑剪贴板，不新增历史；[发送当前剪贴板] 是唯一主操作，只发给在线设备。',
          '历史标题旁常驻「文件不会进入历史」；侧栏角标只统计待确认邀请（pending invitations）——不数历史/已接收/进行中/失败/占位，也不是未读消息。'
        ],
        callouts: ['收件箱 · 查看 / 拒绝', '最近文件 · 打开所在位置', '文件不进历史', '侧栏角标 = 待确认邀请']
      },
      {
        id: 'w2', no: 'W2', name: '未连接 · 设备/配对', en: 'Disconnected / Devices', png: 'windows-states/w2-disconnected-devices.png',
        lead: '未连接：扫码/配对码、离线设备重试、历史仍在本机；只保留必要提示。',
        notes: [
          '状态条明确「未连接任何手机 · 剪贴板同步暂停」；右侧说明历史仍可用。',
          '配对码 000 000 标注「演示占位」，二维码为不可扫码示例图案；[重新生成] 轮换真实配对码。',
          '离线设备保留配对，逐个 [重试连接]；Windows 可配对多台手机。',
          '历史与清空操作不依赖连接；离线只影响同步。端口：v1 剪贴板 8765；文件 HTTPS 8766 在文件模块未启用时不监听。'
        ],
        callouts: ['未连接状态条', '扫码 + 配对码占位', '离线设备逐个重试', '历史仍在本机']
      },
      {
        id: 'w3', no: 'W3', name: '选择设备 · 发送文件', en: 'Select Target', png: 'windows-states/w3-select-device.png',
        lead: '发送前确认：清单可改；在线或离线的已配对手机都可选；邀请自创建起 10 分钟内有效。',
        notes: [
          '在文件页上覆盖 700px 居中面板；拖入/选择文件只打开此面板，不静默发送。',
          '手机A 在线已选；手机B 离线仍可选——离线也可发送，对方在邀请有效期内上线即可接受；超时可重发或取消邀请。',
          '文件清单可 [更改文件]；原图按原文件发送不压缩。',
          '发送成功 = 对方确认并保存。TTL 自邀请创建时间起算 10 分钟（不因发送/接受/重试延长）；等待接受阶段不显示传输进度、不称已发送；三种进行中状态见 W7。'
        ],
        callouts: ['离线手机也可发送', '自创建起 10 分钟有效', '确认保存才算成功']
      },
      {
        id: 'w4', no: 'W4', name: '待接收 · 邀请确认', en: 'Incoming Invite', png: 'windows-states/w4-receive-invite.png',
        lead: '接收确认：来源、清单、总大小、保存位置、需预留约 90 MB 与倒计时；确认前不传正文。',
        notes: [
          '手机A 想发送 3 个文件（设计稿.zip 18.4 MB、现场照片.jpg 4.2 MB、说明.txt 12 KB），合计 22.6 MB；邀请自创建起 10 分钟内有效，还剩 9 分 42 秒。',
          '保存位置默认 下载\\LanClip\\，[更改] 打开系统目录选择；接收前检查可用空间。预计需预留约 90 MB：ΣS 22.6 MB + 64 MiB（67.11 MB）≈ 89.71 MB；Windows 先写 .part 再原子改名，不产生双份。',
          '[接收] 进入 W5；[拒绝] 立即结束邀请、不写任何文件。邀请 TTL 统一 10 分钟（两个方向），自邀请创建时间起算；接受后 10 分钟内开始，不因重试/预检延长。',
          '侧栏「文件传输」角标为 1，只对应这条待确认邀请；同一邀请也在剪贴板页收件箱条里，任一处处理后同步消失。'
        ],
        callouts: ['3 个文件 · 22.6 MB', '保存位置 / 需预留约 90 MB', '确认前不传正文', '自创建起 10 分钟有效']
      },
      {
        id: 'w5', no: 'W5', name: '传输中 · 接收队列', en: 'Transferring', png: 'windows-states/w5-transferring.png',
        lead: '接收中：94% 总进度、逐文件状态、速度 / ETA 与取消；需预留约 90 MB；剪贴板同步照常。',
        notes: [
          '总进度 94%（21.2 / 22.6 MB）、12.6 MB/s、剩余不到 1 秒；[取消传输] 始终可达，取消不清除已保存文件；元信息保留「需预留约 90 MB」提示。',
          '逐文件：设计稿.zip、说明.txt 已保存；现场照片.jpg 66% 正在接收（2.8 / 4.2 MB）。',
          '「已保存」只在临时文件校验通过并写入后出现；发送方也以该结果为准。',
          '剪贴板同步照常、文件不进历史；手机保持前台，电脑可最小化到托盘。本屏无待确认邀请（已接受），不显示角标。'
        ],
        callouts: ['总进度 + 速度 / ETA', '已保存与接收中区分', '取消传输', '剪贴板同步继续']
      },
      {
        id: 'w6', no: 'W6', name: '部分失败 · 传输结果', en: 'Partial Failure', png: 'windows-states/w6-partial-failure.png',
        lead: '部分失败：已保存 2 / 3；失败未写入、重试只补失败项；发送方只认已保存。',
        notes: [
          '现场照片.jpg 因网络中断未写入（已接收 1.6 / 4.2 MB 后中断），不会留下半个文件；已保存 2 项不受影响。',
          '[重试失败项] 只重试 现场照片.jpg，从 0 开始；已保存文件不重复写入。同名已存在时另存为「现场照片 (1).jpg」。',
          '[打开所在位置] 定位 下载\\LanClip\\；文件记录与剪贴板历史互不影响。',
          '发送方相同视角：只看到已保存的 2 项；「已发送」不等于「已保存」。回执丢失时显示「等待确认」并查询原任务，不重发第二份。本屏已接受批次不计角标。',
          '源文件变更变体（不新增屏幕；本屏示例仍是网络中断）：① 接受后、正式传输前整批预检任一文件不存在/身份变化/大小或 mtime 变化 → 整批 0 字节失败、旧邀请立即失效、无临时/成品、无旧重试；② 正式传输中每个文件开始读取前再次 revalidate；后续文件读取前/读取中检测到属性/身份变化 → 停止该文件与剩余未发送文件，已 saved 保留、不追溯/不回滚/不重传；已完整发送并校验/已进入保存阶段的文件不追溯；结果部分失败或失败且无文件，不称整批 0 字节；③ 发送方主提示/失败原因「源文件已变更或不存在，请重新选择文件并发送新邀请」；接收端失败原因标题行「源文件已变更或不存在，未保存」，说明「请发送方重新选择文件并发送新邀请」；旧「重试」不可用，改为「重新选择文件并发送新邀请」。源版本检查只比属性+身份（best-effort，不能保证识别所有内容变化；原地覆盖且 size/mtime/身份不变可能漏检）；长度/SHA-256 仅为传输完整性（只证明本次收发/落盘字节一致、未损坏，不证明字节是邀请创建时的版本），完整性失败是另一失败原因。'
        ],
        callouts: ['失败未写入', '仅重试失败项', '已保存不重写', '已发送 ≠ 已保存']
      },
      {
        id: 'w7', no: 'W7', name: '发送等待 · 三种进行中状态', en: 'Sender Pending States', png: 'windows-states/w7-sender-pending.png',
        lead: '发送方三态设计对照（电脑→手机；运行时只显示当前状态）：等待接受 → 正在发送 → 等待保存；三者都不是成功。',
        notes: [
          '【设计对照】三态在评审稿中同屏并排；真实运行时按当前状态只显示对应的一张卡（单态），不会出现三列仪表盘。W7 为电脑→手机方向。本屏无待确认邀请，因此不显示角标。',
          '① 等待对方接受：邀请已发出；倒计时自邀请创建起 10 分钟；不显示传输进度、不称已发送；可取消邀请。手机A 离线也可发邀请并等待，10 分钟有效期内上线即可接受，超时可重发/取消。',
          '② 正在发送：字节进度 46%（3.0 / 6.5 MB）、8.4 MB/s、剩余约 1 秒；文件「已传完」只指字节传完，不是已保存；可取消发送。',
          '③ 等待对方保存：6.5 / 6.5 MB 已传完，等待 手机A 校验落盘与 saved 回执；不是成功，不显示已保存；可取消或继续等待。',
          '转移：等待接受 →(接受) 正在发送 →(字节发完) 等待保存 →(saved 回执) 已保存（成功，同 W6/W5 的已保存语义）。拒绝/过期/取消 → 未发送/已取消；回执丢失保持等待确认并查询原任务，不重发第二份。'
        ],
        callouts: ['等待接受 · 可取消邀请', '正在发送 · 字节进度 + 取消', '等待保存 · 已发送 ≠ 已保存', '设计对照 · 运行时单态']
      },
      {
        id: 'w8', no: 'W8', name: '文件传输未启用 · 占位', en: 'Transfer Disabled Placeholder', png: 'windows-states/w8-transfer-disabled.png',
        lead: 'Phase 07 文件模块默认关闭：入口可见，只显示统一占位；没有选择/发送/接收操作，剪贴板不受影响。',
        notes: [
          '文件页可达（侧栏「文件传输」带「未启用」注记），但页面不出现「选择文件」等任何文件操作；收件箱条与角标不出现。',
          '统一占位同时用于两种情况：本机未启用（Phase 07 默认关闭）与对端版本过旧/需升级；设备页的文件能力显示「未启用 / 仅剪贴板 / 需升级」。',
          '剪贴板配对、同步与历史照常，无需重新配对；文件端口 8766 未启用（v1 剪贴板 8765 不变）。',
          '文件凭据 401：只清文件凭据/文件任务并提示重扫启用文件；剪贴板配对与同步有效，不跳回配对、不断开剪贴板。'
        ],
        callouts: ['文件传输未启用', '无文件操作按钮', '剪贴板照常', '设备显示仅剪贴板 / 需升级']
      }
    ],
    android: [
      {
        id: 'a1', no: 'A1', name: '已连接 · 剪贴板', en: 'Connected / Clipboard', png: 'android-states/a1-connected-clipboard.png',
        lead: '默认首屏：收件箱条在顶、历史居中、最近文件在下；底栏「文件」角标 1。',
        notes: [
          '顶栏：候选 F 应用图标 + LanClip + 「ZPW-PC 已连接」胶囊 + 设置。',
          '收件箱条来自 ZPW-PC 的 2 个文件邀请；[查看] 进入 A4，[拒绝] 直接结束邀请。',
          '历史只含文字与图片（「不含文件」标签）；点卡片或 [复制] 写回手机剪贴板；[发送手机剪贴板] 保留主动发送。',
          '最近文件行可打开已保存文件（打开所在位置 / 系统查看器）；文件不进历史。底栏角标只统计待确认邀请（pending invitations）：不数历史/已接收/进行中/失败/占位。'
        ],
        callouts: ['收件箱 · 查看 / 拒绝', '历史不含文件', '最近文件 · 打开', '底栏角标']
      },
      {
        id: 'a2', no: 'A2', name: '未连接 · 离线空态', en: 'Disconnected', png: 'android-states/a2-disconnected.png',
        lead: '未连接：扫码/手输两条路；离线空态不再展示历史列表；一次只连接一台电脑；手机→电脑方向离线不能发送、无队列。',
        notes: [
          '顶部胶囊「未连接」；[扫码连接] 主按钮 + [手动输入地址] 次按钮；当前电脑 ZPW-PC 离线，可单独 [重试]。',
          '首版 Android 不新增持久离线历史：离线不展示历史列表；本次打开期间已加载的内容仅在当前会话可见，重进/离线后需连接电脑重新拉取。',
          'Android 一次只配对/连接一台电脑；换电脑 = 断开当前连接并重新扫码，不提供多电脑列表。',
          '手机→电脑：电脑不在线时不能发起发送（无队列、无离线等待）；重连后在 A3 选择当前电脑。离线空态卡明示「电脑离线时不能发送文件，也不会排队。」本屏无待确认邀请，不显示角标。'
        ],
        callouts: ['未连接胶囊', '扫码 / 手动输入', '离线空态：连接后看历史', '一次只连接一台']
      },
      {
        id: 'a3', no: 'A3', name: '选择设备 · 发送文件', en: 'Select Target', png: 'android-states/a3-select-device.png',
        lead: '选择目标：只列当前电脑 ZPW-PC；设计稿.zip 18.4 MB；手机→电脑方向电脑离线不能发送、不排队；邀请自创建起 10 分钟内有效。',
        notes: [
          '系统文件选择器返回后进入全屏步骤页：隐藏底栏，底部固定 [取消] [发送邀请]。',
          '已选文件卡片可 [更换文件]；目标列表只有当前连接的电脑 ZPW-PC（在线已选）。',
          '电脑离线时不能发送、也没有队列：提示先回设备页重连；不会出现多电脑列表。',
          '邀请自邀请创建时间起算 10 分钟内有效；电脑须在线（离线不能发起、无队列）；对方确认并保存后才算成功；等待接受阶段不显示进度、不称已发送（见 A7）。'
        ],
        callouts: ['只列当前电脑', '文件可更换', '离线不能发送、不排队', '自创建起 10 分钟内有效']
      },
      {
        id: 'a4', no: 'A4', name: '待接收 · 来自电脑', en: 'Incoming Invite', png: 'android-states/a4-receive-invite.png',
        lead: 'PC→手机邀请：2 个文件 · 6.0 MB；保存位置可改；预计需预留约 77 MB；接受后才下载正文；保持前台。',
        notes: [
          '来源 ZPW-PC，原图 IMG_2048.jpg 4.2 MB + 合同.pdf 1.8 MB，合计 6.0 MB；邀请自创建起 10 分钟内有效，还剩 9 分 42 秒。',
          '保存位置 下载/LanClip，[更改] 打开系统目录选择；同名另存不覆盖；接收前检查可用空间。预计需预留约 77 MB：ΣS 6.0 + Smax 4.2 + 64 MiB（67.11 MB）≈ 77.31 MB；应用私有卷另需 Smax + 64 MiB ≈ 71.31 MB（暂存与最终文件并存，峰值约 S+S）。',
          '[接收并保存] 进入 A5 并主动拉取正文；[拒绝] 不下载任何内容。',
          '接受后才开始下载；请保持应用在前台，切到后台或锁屏可能中断；已保存内容不受影响。'
        ],
        callouts: ['来源 / 清单 / 总大小', '保存位置可改 · 需预留约 77 MB', '接受后才下载正文', '前台限制']
      },
      {
        id: 'a5', no: 'A5', name: '传输中 · 接收队列', en: 'Transferring', png: 'android-states/a5-transferring.png',
        lead: '接收中：85%、逐文件、取消、前台提醒、预留约 77 MB、剪贴板照常。',
        notes: [
          '总进度 85%（5.1 / 6.0 MB），6.4 MB/s，剩余不到 1 秒；只有一处通栏 [取消传输]；元信息保留「预留约 77 MB」提示。',
          '原图 IMG_2048.jpg 已保存；合同.pdf 50% 正在接收。图标 + 文字 + 进度条三重区分。',
          '「请保持 LanClip 在前台」：退回桌面或锁屏可能中断；已保存内容不受影响。',
          '底栏「文件」高亮；剪贴板同步照常、文件不进历史。本屏无待确认邀请（已接受），不显示角标。'
        ],
        callouts: ['总进度 + 速度 / ETA', '已保存 / 接收中区分', '取消传输', '前台提醒']
      },
      {
        id: 'a6', no: 'A6', name: '部分失败 · 传输中断', en: 'Partial Failure', png: 'android-states/a6-partial-failure.png',
        lead: '部分失败：1 已保存 / 1 失败未写入；重试只补失败项、从 0 开始；原图不重写。',
        notes: [
          '结果 1 / 2：原图 IMG_2048.jpg 已保存；合同.pdf 因网络中断未写入（已接收 0.7 MB）。',
          '失败行与全局都提供 [重试]；[查看已保存] 打开 下载/LanClip 中的原图。',
          '重试只处理 合同.pdf，从 0 开始，0.7 MB 不保留；原图不重复写入；同名另存为「合同 (1).pdf」。',
          '失败不显示成功；剪贴板同步不受影响；文件不进历史。已接受批次不计角标（本屏无角标）。',
          '源文件变更变体（不新增屏幕；本屏示例仍是网络中断）：① 接受后、正式传输前整批预检任一文件不存在/身份变化/大小或 mtime 变化 → 整批 0 字节失败、旧邀请立即失效、无临时/成品、无旧重试；② 正式传输中每个文件开始读取前再次 revalidate；后续文件读取前/读取中检测到属性/身份变化 → 停止该文件与剩余未发送文件，已 saved 保留、不追溯/不回滚/不重传；已完整发送并校验/已进入保存阶段的文件不追溯；结果部分失败或失败且无文件，不称整批 0 字节；③ 发送方主提示/失败原因「源文件已变更或不存在，请重新选择文件并发送新邀请」；接收端失败原因标题行「源文件已变更或不存在，未保存」，说明「请发送方重新选择文件并发送新邀请」；旧「重试」不可用，改为「重新选择文件并发送新邀请」。源版本检查只比属性+身份（best-effort，不能保证识别所有内容变化；原地覆盖且 size/mtime/身份不变可能漏检）；长度/SHA-256 仅为传输完整性（只证明本次收发/落盘字节一致、未损坏，不证明字节是邀请创建时的版本），完整性失败是另一失败原因。'
        ],
        callouts: ['1 已保存 / 1 失败', '失败未写入', '重试从 0 开始', '查看已保存']
      },
      {
        id: 'a7', no: 'A7', name: '发送等待 · 三种进行中状态', en: 'Sender Pending States', png: 'android-states/a7-sender-pending.png',
        lead: '手机→电脑方向发送三态设计对照（运行时只显示当前状态）：等待接受 → 正在发送 → 等待保存；电脑离线时不能发起、无队列；都不是成功。',
        notes: [
          '【设计对照】三态同屏仅为评审；真实运行时按当前状态只显示对应一张卡（单态）。A7 为手机→电脑方向：电脑离线时不能发起、没有队列，也不存在「离线等待」；等待期间电脑离线则无法接受，可取消后重连再发。本屏无待确认邀请，不显示角标。',
          '① 等待对方接受：邀请已发给 ZPW-PC，倒计时 09:42 自邀请创建起算；10 分钟内有效；接受前不传输正文；[取消邀请]。电脑离线后无法接受；可取消，重连后再发送。',
          '② 正在发送：68%（12.5 / 18.4 MB）、6.4 MB/s、剩余约 1 秒；字节进度不代表已保存；[取消发送]。',
          '③ 等待对方保存：18.4 / 18.4 MB 已传完，等待 ZPW-PC 校验写入；「已发送 ≠ 已保存」；[取消] 或 [继续等待]。',
          '转移：接受 → 正在发送 → 发送完毕 → 等待保存 →(saved 回执) 已保存（成功）。拒绝/过期/取消 → 未发送/已取消；回执丢失保持等待确认并查询原任务，不重发第二份。'
        ],
        callouts: ['等待接受 · 取消邀请', '正在发送 · 取消发送', '等待保存 · 继续等待 / 取消', '设计对照 · 运行时单态']
      },
      {
        id: 'a8', no: 'A8', name: '文件传输未启用 · 占位', en: 'Transfer Disabled Placeholder', png: 'android-states/a8-transfer-disabled.png',
        lead: '文件模块未启用占位：无选文件 / 发送 / 接收操作；剪贴板照常；设备只显示仅剪贴板。',
        notes: [
          '底栏「文件」仍可见并可达，但页面只有统一占位，没有选择文件、发送、接收、收件箱或角标。',
          '统一占位同时用于：本机未启用（Phase 07 默认关闭）与电脑端版本过旧/需升级；设备页当前电脑文件能力显示「未启用 / 仅剪贴板 / 需升级」。',
          '剪贴板配对与同步不受影响，无需重新配对；电脑离线时仍按 A2 处理。',
          '文件凭据 401：只清文件凭据/任务并提示重扫启用文件；剪贴板配对与同步有效，不回到配对页。'
        ],
        callouts: ['未启用占位', '无文件操作', '剪贴板照常可用', '仅剪贴板']
      }
    ]
  };

  function renderFrame(platform, id) {
    const map = {
      w1: winW1, w2: winW2, w3: winW3, w4: winW4, w5: winW5, w6: winW6, w7: winW7, w8: winW8,
      a1: andA1, a2: andA2, a3: andA3, a4: andA4, a5: andA5, a6: andA6, a7: andA7, a8: andA8
    };
    return map[id] ? map[id]() : '<div class="missing">未知画面：' + id + '</div>';
  }

  /* ------------------------------ boards ---------------------------------- */
  function boardCaption(st) {
    const chips = (st.callouts || []).map(function (c, i) { return '<span class="b-callout"><i>' + (i + 1) + '</i>' + c + '</span>'; }).join('');
    return '<div class="b-cap"><div class="b-cap-lead">' + st.lead + '</div><div class="b-callouts">' + chips + '</div></div>';
  }

  function renderBoard(kind) {
    const isWin = kind === 'win';
    const list = STATES[isWin ? 'win' : 'android'];
    const frames = list.map(function (st) {
      return '<section class="b-cell b-cell-' + kind + '">' +
        '<div class="b-label"><span class="b-no">' + st.no.slice(1) + '</span><div class="b-label-main"><h3>' + st.name + '</h3><span>' + st.no + ' · ' + st.en.toUpperCase() + '</span></div></div>' +
        '<div class="b-frame-wrap b-frame-' + kind + '">' + renderFrame(isWin ? 'win' : 'android', st.id) + '</div>' + boardCaption(st) + '</section>';
    }).join('');
    const head = '<header class="b-head"><div class="b-head-top"><div class="b-brand">' + brandMark(40) + '<div><div class="b-brand-word">LanClip <span>Signal Paper · 信号纸</span></div><div class="b-brand-sub">PHASE 06-R3 · UI DESIGN REVIEW · 设计原型，非生产界面</div></div></div>' +
      '<div class="b-head-meta"><span>' + (isWin ? 'WINDOWS DESKTOP' : 'ANDROID MOBILE') + '</span><b>08 STATES</b><span>' + (isWin ? '1360 × 860' : '393 × 852') + '</span><span>NO. 06—' + (isWin ? 'W' : 'A') + '</span></div></div>' +
      '<h1 class="b-title">' + (isWin ? '把协作，放在一张安静的纸上。' : '一只手，也能完成确认。') + '</h1>' +
      '<p class="b-sub">' + (isWin
        ? 'Windows 桌面端 · 8 态。R3：修复总览板 frame 的 display:block 覆盖（现 display:flex；侧栏到底、与单屏 1:1 一致，negative-control 作负向对照）；源文件版本检查（属性+身份，best-effort）≠ 传输完整性（长度+SHA-256，只证本次字节一致）；整批 0 字节仅用于正式传输前预检。R2：TTL 自创建起 10 分钟；角标只数 incoming 待确认邀请；三态仅设计对照；W4/W5 预留约 90 MB。'
        : 'Android 手机端 · 8 态。R3：修复总览板 frame 的 display:block 覆盖（现 display:flex；底栏/操作栏贴底、与单屏 1:1 一致，negative-control 作负向对照）；源版本检查 ≠ 传输完整性；整批 0 字节仅用于正式传输前预检。R2：固定底栏/安全区、中间独立滚动；A4 预计需预留约 77 MB；A7 手机→电脑不写离线等待；角标只数 incoming 待确认邀请；三态仅设计对照。') + '</p></header>';
    const foot = '<footer class="b-foot"><div class="b-foot-l">' + brandMark(20) + '<span>LanClip · Phase 06-R3 交互设计与原型 · 应用图标仍用当前推荐 F「双屏一线」；不新增候选、暂不替换正式应用图标（定稿前不改生产资源）。</span></div><div class="b-foot-r">Signal Paper / 信号纸 · ' + (isWin ? 'Windows' : 'Android') + ' board · v1.3</div></footer>';
    return '<div class="board board-' + kind + '">' + head + '<div class="b-grid b-grid-' + kind + '">' + frames + '</div>' + foot + '</div>';
  }

  window.LanClip = {
    STATES: STATES,
    renderFrame: renderFrame,
    renderBoard: renderBoard,
    brandMark: brandMark,
    icon: icon
  };
})();
