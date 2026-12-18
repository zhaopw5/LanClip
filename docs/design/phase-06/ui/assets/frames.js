/* ==========================================================================
   LanClip · Phase 06 · Signal Paper / 信号纸
   Frames for Windows (1360×860) and Android (393×852).
   Design mockup only — no production code, no real pairing data, fake QR.
   ========================================================================== */
(function () {
  'use strict';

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
    history: '<path d="M3.6 12a8.4 8.4 0 1 0 2.5-6L3.6 8.4"/><path d="M3.6 4.4v4h4"/><path d="M12 7.6v4.6l3 1.8"/>'
  };

  function icon(name, size, cls) {
    const s = size || 18;
    return '<svg class="ic' + (cls ? ' ' + cls : '') + '" width="' + s + '" height="' + s + '" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + (I[name] || I.info) + '</svg>';
  }

  /* --------------------------- brand / primitives -------------------------- */
  function mark(size) {
    const s = size || 34;
    return '<svg class="mark" width="' + s + '" height="' + s + '" viewBox="0 0 40 40" aria-hidden="true">' +
      '<rect x="1" y="1" width="38" height="38" rx="11" fill="#E4573B"/>' +
      '<path d="M11.4 25.2c3.9 0 5-10.6 8.9-10.6s4.8 10.6 8.4 10.6" stroke="#FFFDF8" stroke-width="2.7" fill="none" stroke-linecap="round"/>' +
      '<circle cx="11.4" cy="25.2" r="3" fill="#FFFDF8"/>' +
      '<circle cx="28.7" cy="25.2" r="3" fill="#FFFDF8"/>' +
      '<circle cx="20.2" cy="14.7" r="2" fill="#E4573B" stroke="#FFFDF8" stroke-width="1.8"/>' +
      '</svg>';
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

  function winSidebar(active, badge) {
    function navItem(n) {
      const isActive = active === n.key;
      let b = '';
      if (n.key === 'files' && badge) b = '<span class="side-badge" aria-label="' + badge + ' 条待处理邀请">' + badge + '</span>';
      return '<div class="side-item' + (isActive ? ' is-active' : '') + '" role="link" aria-current="' + (isActive ? 'page' : 'false') + '">' + icon(n.icon, 19) + '<span>' + n.label + '</span>' + b + '</div>';
    }
    return '<aside class="win-side">' +
      '<div class="side-decor" aria-hidden="true"><svg viewBox="0 0 228 260" width="228" height="260" fill="none"><path d="M-20 250C40 190 52 132 118 124s96 38 150-34" stroke="#F6F2EA" stroke-opacity=".05" stroke-width="1.4"/><path d="M-20 268C46 212 64 158 124 150s92 34 154-26" stroke="#F6F2EA" stroke-opacity=".04" stroke-width="1.4"/><path d="M-20 286C52 234 76 184 130 176s88 30 158-18" stroke="#E4573B" stroke-opacity=".14" stroke-width="1.4"/></svg></div>' +
      '<div class="side-brand">' + mark(36) + '<div class="side-brand-text"><span class="side-wordmark">LanClip</span><span class="side-tag">局域网协作台 · Signal Paper</span></div></div>' +
      '<div class="side-rule"></div>' +
      '<div class="side-label">工作台</div>' +
      '<nav class="side-nav" aria-label="主导航">' + WIN_NAV.map(navItem).join('') + '</nav>' +
      '<div class="side-spacer"></div>' +
      '<nav class="side-nav side-nav-bottom" aria-label="辅助导航">' +
      '<div class="side-item" role="link">' + icon('settings', 19) + '<span>设置</span><span class="side-note">语言 · 端口</span></div>' +
      '<div class="side-item" role="link">' + icon('logs', 19) + '<span>日志</span><span class="side-note">排障</span></div>' +
      '</nav>' +
      '<div class="side-device"><div class="side-device-top"><span class="status-dot dot-on-deep"></span><span class="side-device-name">ZPW-PC</span><span class="side-device-tag">本机</span></div><div class="side-device-sub">服务运行中 · 本机在线</div></div>' +
      '<div class="side-version"><span>LanClip · 设计稿</span><span>LOCAL ONLY</span></div>' +
      '</aside>';
  }

  function winTitlebar() {
    return '<div class="win-titlebar">' + mark(18) + '<span class="tb-name">LanClip</span><span class="tb-sub">Signal Paper · 设计原型</span><span class="tb-spacer"></span>' +
      '<span class="tb-winbtn">' + icon('chevron-down', 12) + '</span><span class="tb-winbtn">' + '<svg width="11" height="11" viewBox="0 0 12 12"><rect x="1.5" y="1.5" width="9" height="9" rx="1" fill="none" stroke="currentColor" stroke-width="1.2"/></svg>' + '</span><span class="tb-winbtn tb-close">' + icon('x', 12) + '</span></div>';
  }

  function winTopbar(statusHtml) {
    return '<div class="win-topbar"><div class="topbar-date"><span class="date-sq"></span><span>12 月 18 日 · 周五</span><span class="date-sep"></span><span class="date-clock">14:36</span></div>' +
      '<div class="topbar-right">' + statusHtml + '<span class="topbar-sep"></span><button type="button" class="lang-btn">' + icon('globe', 14) + '<span>简体中文</span>' + icon('chevron-down', 11) + '</button></div></div>';
  }

  function pageHead(kicker, title, sub, actions) {
    return '<header class="page-head"><div class="page-head-l"><div class="kicker"><span class="kicker-bar"></span>' + kicker + '</div><h1>' + title + '</h1><p class="page-sub">' + sub + '</p></div>' + (actions ? '<div class="page-actions">' + actions + '</div>' : '') + '</header>';
  }

  function winFrame(opts) {
    return '<div class="win-frame" role="img" aria-label="' + (opts.aria || 'LanClip Windows 界面设计稿') + '">' +
      winTitlebar() +
      '<div class="win-body">' + winSidebar(opts.active, opts.badge) +
      '<main class="win-main">' + winTopbar(opts.statusHtml) + '<div class="win-page">' + opts.page + '</div></main></div>' +
      (opts.overlay || '') + '</div>';
  }

  /* -------------------------------- W1 ------------------------------------ */
  function clipCard(o) {
    const isImage = o.kind === 'image';
    return '<article class="clip-card' + (o.latest ? ' is-latest' : '') + '">' +
      '<div class="clip-top"><span class="type-chip ' + (isImage ? 'type-image' : 'type-text') + '">' + icon(isImage ? 'image' : 'text', 12) + (isImage ? '图片' : '文字') + '</span>' +
      '<span class="clip-meta">来自 ' + o.source + '<i>·</i>' + o.time + '</span>' + (o.latest ? '<span class="latest-tag">最新</span>' : '') +
      '<button type="button" class="btn btn-secondary btn-sm clip-copy">' + icon('copy', 13) + '<span>复制</span></button></div>' +
      (isImage
        ? '<div class="clip-image-row"><div class="img-ph">' + imagePh() + '</div><div class="img-info"><div class="img-name">设计稿速览.png</div><div class="img-sub">PNG · 1280 × 720 · 1.2 MB</div><div class="img-note">' + icon('image', 12) + ' 示例图片占位 · 点击卡片可复制回剪贴板</div></div></div>'
        : '<p class="clip-text">' + o.text + '</p>') +
      '</article>';
  }

  function winW1() {
    const inbox = '<div class="inbox-band">' +
      '<div class="band-labels"><span class="band-label">' + icon('inbox', 14) + '收件箱<span class="band-count">1 条待确认</span></span><span class="band-label band-label-r">' + icon('history', 14) + '最近文件<span class="band-link">全部记录' + icon('chevron-right', 11) + '</span></span></div>' +
      '<div class="inbox-row">' +
      '<div class="invite-strip"><span class="invite-ico">' + icon('inbox', 19) + '</span><div class="invite-main"><div class="invite-title">手机A 想发送 2 个文件 <span class="invite-dot">·</span> 6.0 MB</div><div class="invite-sub">' + icon('clock', 12) + '等待你确认 · 保存到 下载\\LanClip\\</div></div><div class="inbox-actions">' + btn('secondary', '拒绝', null, { size: 'sm' }) + btn('primary', '查看', 'eye', { size: 'sm', isize: 13 }) + '</div></div>' +
      '<div class="recent-strip">' + ftile('pdf') + '<div class="recent-main"><div class="recent-title">合同扫描.pdf</div><div class="recent-sub"><span class="ok-inline">' + icon('check', 11) + '已保存</span><i>·</i>2.4 MB<i>·</i>刚刚</div></div><button type="button" class="link-btn link-ink recent-link">' + icon('folder-open', 14) + '<span>打开所在位置</span></button></div>' +
      '</div></div>';

    const hist = '<section class="hist" aria-label="剪贴板历史">' +
      '<div class="hist-head"><div class="hist-title-wrap"><h2 class="sec-title">剪贴板历史</h2><span class="count-chip">8 条</span><span class="no-file-note">' + icon('shield', 12) + '文件不会进入历史</span></div>' +
      '<div class="hist-tools"><div class="seg" role="tablist"><span class="seg-item is-active">全部</span><span class="seg-item">文字</span><span class="seg-item">图片</span></div><button type="button" class="link-ink hist-clear">清空历史</button></div></div>' +
      '<div class="hist-list">' +
      clipCard({ kind: 'text', source: '手机A', time: '14:32', latest: true, text: '下午的评审改到 3 点，地点 4F 青竹厅。记得带上打印好的合同扫描件。' }) +
      clipCard({ kind: 'image', source: 'ZPW-PC', time: '14:28' }) +
      clipCard({ kind: 'text', source: 'ZPW-PC', time: '14:20', text: '把 3F 会议室换成 4F 青竹厅，其他不变。' }) +
      clipCard({ kind: 'text', source: '手机B', time: '昨天 18:02', text: '会议室投影仪遥控器在讲台左边第二个抽屉。' }) +
      '<button type="button" class="hist-more">' + icon('chevron-down', 13) + '还有 4 条 · 滚动查看全部 8 条</button>' +
      '</div></section>';

    const rail = '<aside class="rail">' +
      '<section class="rail-card"><div class="rail-kicker">' + icon('send', 12) + 'QUICK SEND · 快捷发送</div><div class="rail-quote">把 3F 会议室换成 4F 青竹厅，其他不变。</div><div class="rail-quote-meta">当前剪贴板 · 文字 · 22 字</div>' + btn('primary', '发送当前剪贴板', 'send', { block: true, cls: 'rail-send' }) + '<p class="rail-cap">只发给在线的 手机A。文件请走「文件传输」。</p></section>' +
      '<section class="rail-card"><div class="rail-head"><div class="rail-kicker">' + icon('devices', 12) + 'PAIRED · 已配对设备</div><button type="button" class="link-ink rail-link">管理设备' + icon('chevron-right', 11) + '</button></div>' +
      '<div class="rail-dev"><span class="status-dot dot-on"></span><span class="rail-dev-name">手机A</span><span class="rail-dev-state">在线</span><span class="rail-dev-meta">刚刚活跃</span></div>' +
      '<div class="rail-dev"><span class="status-dot dot-off"></span><span class="rail-dev-name">手机B</span><span class="rail-dev-state">离线</span><span class="rail-dev-meta">昨天 18:02</span></div></section>' +
      '<section class="rail-card rail-privacy"><span class="rail-privacy-ico">' + icon('shield', 16) + '</span><p>带敏感标记的剪贴板内容会跳过同步，不写历史，也不会发给手机。</p></section>' +
      '<section class="rail-deep"><div class="rail-deep-kicker">RULE · 设计规则</div><div class="rail-deep-title">文件有自己的轨道</div><p>清空剪贴板历史，不会删除已收到的文件；文件也不会被写进剪贴板历史。</p><span class="rail-deep-link">文件传输' + icon('arrow-up-right', 12) + '</span></section>' +
      '</aside>';

    const page = pageHead('CLIPBOARD · 剪贴板', '剪贴板', '复制即同步。文字和图片留在这里，文件走上面的收件箱。') +
      inbox + '<div class="win-grid">' + hist + rail + '</div>';

    return winFrame({ active: 'clip', badge: 1, statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W1 已连接 · 剪贴板' });
  }

  /* -------------------------------- W2 ------------------------------------ */
  function winW2() {
    const page = pageHead('DEVICES · 设备与连接', '设备', '配对手机、查看在线状态。设备离线时，剪贴板历史仍然留在这台电脑上。', btn('secondary', '刷新状态', 'refresh', { size: 'sm', isize: 14 })) +
      '<div class="w-alert w-alert-warn">' + icon('wifi-off', 17) + '<span><b>未连接任何手机</b> · 剪贴板同步暂停，历史仍可查看与复制。</span><span class="w-alert-side"><span class="status-dot dot-on"></span>电脑服务运行中</span></div>' +
      '<div class="w2-grid">' +
      '<div class="w2-left">' +
      '<section class="card pairing-card"><div class="pair-head"><span class="tile-ico tile-ver">' + icon('qr', 20) + '</span><div><h2 class="card-h2">用手机扫码配对</h2><p class="card-sub">打开手机 LanClip，点「扫一扫」；扫不出来就手动输入地址与配对码。</p></div></div>' +
      '<div class="pair-body"><div class="qr-box"><div class="qr-frame">' + fakeQr() + '</div><div class="qr-cap">' + icon('info', 11) + '示例图案 · 不可扫码</div></div>' +
      '<div class="pair-side"><div class="pair-label">配对码 <span class="demo-chip">演示占位</span></div><div class="pair-code">000 000</div><div class="pair-hint">' + icon('clock', 12) + '10 分钟内有效 · 配对成功后自动更换</div>' + btn('secondary', '重新生成', 'refresh', { size: 'sm', isize: 13 }) +
      '<div class="pair-rule"></div><div class="pair-label">电脑地址</div><div class="addr-row"><code class="addr">192.168.1.24:8765</code><button type="button" class="link-btn">' + icon('copy', 13) + '复制地址</button></div><p class="pair-tip">手机和电脑要连同一个 Wi-Fi 或热点；地址不止一个时，以这里显示的为准。</p></div></div>' +
      '<div class="pair-after"><span class="pair-after-k">配对成功后</span><span class="pair-after-item">' + icon('check', 12) + '手机出现在「已配对设备」</span><span class="pair-after-item">' + icon('check', 12) + '剪贴板可立即同步</span><span class="pair-after-item">' + icon('lock', 12) + '首次传文件再确认一次</span></div></section>' +
      '<section class="card tips-card"><div class="tips-title">' + icon('help', 15) + '连不上？先检查这三件事</div><div class="tips-row"><div class="tip"><span class="tip-no">01</span><div><b>同一个网络</b><span>手机和电脑连同一个 Wi-Fi 或热点，不是访客网络。</span></div></div><div class="tip"><span class="tip-no">02</span><div><b>防火墙放行</b><span>允许 LanClip 通过「专用」和「公用」网络。</span></div></div><div class="tip"><span class="tip-no">03</span><div><b>没有 AP 隔离</b><span>公司或酒店 Wi-Fi 可能禁止设备互访，改用自己的热点。</span></div></div></div></section>' +
      '</div>' +
      '<div class="w2-right">' +
      '<section class="card devices-card"><div class="card-head"><h2 class="card-h2">已配对设备</h2><span class="count-chip">2 台</span><span class="card-head-r">0 台在线</span></div>' +
      '<div class="pdev"><span class="pdev-ico">' + icon('phone', 20) + '</span><div class="pdev-main"><div class="pdev-name">手机A <span class="chip chip-off">离线</span></div><div class="pdev-sub">最近在线：今天 14:32 · 上次连接被中断</div></div>' + btn('secondary', '重试连接', 'refresh', { size: 'sm', isize: 13 }) + '</div>' +
      '<div class="pdev"><span class="pdev-ico">' + icon('phone', 20) + '</span><div class="pdev-main"><div class="pdev-name">手机B <span class="chip chip-off">离线</span></div><div class="pdev-sub">最近在线：昨天 18:02</div></div>' + btn('secondary', '重试连接', 'refresh', { size: 'sm', isize: 13 }) + '</div>' +
      '<p class="dev-foot">' + icon('info', 12) + '离线设备保留配对，重新上线后无需再次扫码。</p></section>' +
      '<section class="card local-card"><div class="local-top"><span class="tile-ico tile-teal">' + icon('history', 19) + '</span><div><div class="local-title">设备离线，历史不离线</div><p class="local-body">剪贴板历史仍保存在本机，可继续查看、复制和清空。重新连接后，只同步新内容。</p></div></div><div class="local-chips"><span class="soft-chip">本地历史 8 条</span><span class="soft-chip">文字 6</span><span class="soft-chip">图片 2</span><span class="soft-chip soft-chip-ok">' + icon('check', 11) + '全部可用</span></div></section>' +
      '<section class="card diag-card"><div class="card-head"><h2 class="card-h2">连接诊断</h2><span class="card-head-r">自动更新</span></div><div class="diag-row"><span>电脑服务</span><b class="diag-ok"><span class="status-dot dot-on"></span>运行中</b></div><div class="diag-row"><span>已配对设备</span><b>2 台 · 0 台在线</b></div><div class="diag-row"><span>上次成功连接</span><b>手机A · 今天 14:32</b></div><div class="diag-row"><span>最近错误</span><b>手机A 连接中断（14:36）</b></div></section>' +
      '</div></div>';
    return winFrame({ active: 'devices', statusHtml: pill('未连接设备', 'warn'), page: page, aria: 'W2 未连接 · 设备与配对' });
  }

  /* --------------------- files page (shared background) ------------------- */
  function winFilesIdle(mode) {
    const head = pageHead('FILES · 文件传输', '文件传输', '把文件送到另一台设备。对方确认、保存成功后，才算发送完成；文件不会进入剪贴板历史。', btn('primary', '选择文件', 'plus', { size: 'md' }));
    const drop = '<section class="drop-card"><span class="drop-ico">' + icon('upload', 24) + '</span><h2>把文件拖到这里，或点击「选择文件」</h2><p>选好文件后，还要选择接收的手机并发出邀请；不会拖入即发送。</p><div class="drop-chips"><span class="soft-chip">支持多选</span><span class="soft-chip">原图按原文件发送，不压缩</span><span class="soft-chip">发送前先确认</span></div></section>';
    const rail = '<aside class="rail"><section class="rail-card"><div class="rail-kicker">' + icon('shield', 12) + 'HOW IT WORKS · 传输规则</div><div class="rule-row"><span class="rule-no">01</span><div><b>先确认，再传内容</b><span>对方只会先看到文件清单与大小。</span></div></div><div class="rule-row"><span class="rule-no">02</span><div><b>保存成功才算成功</b><span>对方确认写入后，发送方才显示「已保存」。</span></div></div><div class="rule-row"><span class="rule-no">03</span><div><b>同名不覆盖</b><span>已有同名文件时另存为「名称 (1)」。</span></div></div></section>' +
      '<section class="rail-card"><div class="rail-head"><div class="rail-kicker">' + icon('history', 12) + 'RECENT · 最近文件</div><button type="button" class="link-ink rail-link">打开文件夹' + icon('arrow-up-right', 11) + '</button></div><div class="recent-row"><span class="ftile ft-pdf">PDF</span><div class="recent-main"><div class="recent-title">合同扫描.pdf</div><div class="recent-sub"><span class="ok-inline">' + icon('check', 11) + '已保存</span><i>·</i>2.4 MB<i>·</i>今天 14:20</div></div></div></section></aside>';
    return head + '<div class="files-idle-grid">' + drop + rail + '</div>';
  }

  /* -------------------------------- W3 ------------------------------------ */
  function winW3() {
    const overlay = '<div class="w3-backdrop" role="dialog" aria-modal="true" aria-label="选择接收的手机">' +
      '<div class="modal w3-modal">' +
      '<div class="modal-head"><div><div class="kicker"><span class="kicker-bar"></span>SEND FILES · 发送文件</div><h2 class="modal-h2">选择接收的手机</h2><p class="modal-sub">文件已经选好。对方确认并保存后，才算发送成功。</p></div><button type="button" class="icon-btn" aria-label="关闭">' + icon('x', 18) + '</button></div>' +
      '<div class="modal-sec"><div class="sec-row"><span class="sec-label">本次文件</span><span class="sec-count">2 个文件 · 6.5 MB</span><span class="sec-spacer"></span><button type="button" class="link-btn">' + icon('edit', 13) + '更改文件</button></div>' +
      '<div class="file-list paper-list"><div class="fl-row">' + ftile('pdf', true) + '<div class="fl-main"><div class="fl-name">合同扫描.pdf</div><div class="fl-meta">PDF 文档 · 2.4 MB</div></div><span class="fl-size">2.4 MB</span></div><div class="fl-row">' + ftile('jpg', true) + '<div class="fl-main"><div class="fl-name">原图 IMG_2048.jpg</div><div class="fl-meta">JPG 图片 · 4.1 MB · 按原文件发送，不压缩</div></div><span class="fl-size">4.1 MB</span></div></div></div>' +
      '<div class="modal-sec"><div class="sec-row"><span class="sec-label">发送给</span><span class="sec-hint">仅显示已配对设备</span></div><div class="target-list">' +
      '<div class="target is-selected" role="radio" aria-checked="true"><span class="radio">' + icon('check', 12) + '</span><span class="target-ico">' + icon('phone', 19) + '</span><div class="target-main"><div class="target-name">手机A <span class="chip chip-on">在线</span></div><div class="target-sub">刚刚活跃 · 同一 Wi-Fi · 邀请会直接显示在对方手机的 LanClip 里</div></div><span class="target-pick">已选择</span></div>' +
      '<div class="target is-disabled" role="radio" aria-checked="false" aria-disabled="true"><span class="radio"></span><span class="target-ico">' + icon('phone', 19) + '</span><div class="target-main"><div class="target-name">手机B <span class="chip chip-off">离线</span></div><div class="target-sub">离线，暂时不能发送；上线后可重新选择</div></div><span class="target-pick target-pick-off">不可选</span></div>' +
      '</div></div>' +
      '<div class="modal-note">' + icon('lock', 15) + '<span>对方确认前，不会收到文件正文。邀请 10 分钟内有效；对方拒绝或超时，文件不会传输，也不会显示为已发送。</span></div>' +
      '<div class="modal-foot"><span class="foot-hint">' + icon('shield', 13) + '只发给 手机A，手机B 看不到这次邀请</span><div class="modal-actions">' + btn('secondary', '取消', null, { size: 'md' }) + btn('primary', '发送邀请', 'send', { size: 'md' }) + '</div></div>' +
      '</div></div>';
    const page = winFilesIdle('idle');
    return winFrame({ active: 'files', statusHtml: pill('手机A 已连接', 'on'), page: page, overlay: overlay, aria: 'W3 选择设备 · 发送文件' });
  }

  /* -------------------------------- W4 ------------------------------------ */
  function winW4() {
    const left = '<div class="win-col"><section class="card invite-card"><div class="invite-head"><span class="sender-ico">' + icon('phone', 21) + '</span><div class="invite-hmain"><div class="kicker"><span class="kicker-bar"></span>INCOMING · 待接收邀请</div><h2 class="invite-h2">手机A 想发送 3 个文件</h2><div class="invite-meta">' + icon('clock', 13) + '等待你确认 · 还剩 9 分 42 秒<span class="dot-sep">·</span>2 秒前发出</div></div><span class="chip chip-warn">' + icon('clock', 12) + '等待确认</span></div>' +
      '<div class="file-list big-list">' +
      '<div class="fl-row">' + ftile('zip', true) + '<div class="fl-main"><div class="fl-name">设计稿.zip</div><div class="fl-meta">ZIP 压缩包 · 18.4 MB</div></div><span class="fl-size">18.4 MB</span></div>' +
      '<div class="fl-row">' + ftile('jpg', true) + '<div class="fl-main"><div class="fl-name">现场照片.jpg</div><div class="fl-meta">JPG 图片 · 4.2 MB · 按原文件接收</div></div><span class="fl-size">4.2 MB</span></div>' +
      '<div class="fl-row">' + ftile('txt', true) + '<div class="fl-main"><div class="fl-name">说明.txt</div><div class="fl-meta">TXT 文本 · 12 KB</div></div><span class="fl-size">12 KB</span></div>' +
      '</div>' +
      '<div class="save-row"><span class="save-ico">' + icon('folder', 19) + '</span><div class="save-main"><div class="save-label">保存到</div><div class="save-path">下载\\LanClip\\</div></div><span class="save-space">' + icon('check-circle', 13) + '可用空间 86.4 GB</span>' + btn('secondary', '更改', 'edit', { size: 'sm', isize: 13 }) + '</div>' +
      '<div class="soft-note soft-note-teal">' + icon('lock', 15) + '<span>你确认前，对方不会发送文件正文。同意后会先检查可用空间，再开始接收；同名文件不会覆盖。</span></div>' +
      '<div class="recv-flow"><span class="recv-flow-k">接下来</span><div class="recv-step"><i>1</i><div><b>接收</b><span>确认保存位置</span></div></div><em>' + icon('chevron-right', 11) + '</em><div class="recv-step"><i>2</i><div><b>检查空间</b><span>不足会在写入前提示</span></div></div><em>' + icon('chevron-right', 11) + '</em><div class="recv-step"><i>3</i><div><b>写入临时文件</b><span>校验通过才落盘</span></div></div><em>' + icon('chevron-right', 11) + '</em><div class="recv-step"><i>4</i><div><b>显示已保存</b><span>此时手机才看到成功</span></div></div></div>' +
      '<div class="invite-actions"><div class="actions-left">' + btn('secondary', '拒绝', 'x', { size: 'md', isize: 14 }) + '<span class="final-hint">拒绝后不会写入任何文件</span></div><div class="actions-right"><span class="final-hint">3 个文件 · 共 22.6 MB</span>' + btn('primary', '接收', 'download', { size: 'lg', isize: 16 }) + '</div></div></section>' +
      '<div class="cont-note"><span class="cont-ico">' + icon('clipboard', 17) + '</span><div><b>等待确认时，剪贴板照常可用</b><span>你可以继续查看、复制或同步文字与图片；文件不会进入剪贴板历史，这条邀请也不会被历史记录覆盖。</span></div><button type="button" class="link-btn cont-link">去剪贴板' + icon('arrow-up-right', 12) + '</button></div></div>';

    const rail = '<aside class="rail">' +
      '<section class="rail-card"><div class="rail-head"><div class="rail-kicker">' + icon('history', 12) + 'RECENT · 最近文件</div><button type="button" class="link-ink rail-link">全部记录' + icon('chevron-right', 11) + '</button></div><div class="recent-row"><span class="ftile ft-pdf">PDF</span><div class="recent-main"><div class="recent-title">合同扫描.pdf</div><div class="recent-sub"><span class="ok-inline">' + icon('check', 11) + '已保存</span><i>·</i>2.4 MB<i>·</i>今天 14:20</div></div><button type="button" class="icon-link" title="打开所在位置" aria-label="打开所在位置">' + icon('folder-open', 15) + '</button></div></section>' +
      '<section class="rail-card"><div class="rail-kicker">' + icon('inbox', 12) + 'CROSS-ENTRY · 两处入口</div><div class="rail-title">收件箱在剪贴板页也看得见</div><p class="rail-p">这条邀请同时显示在「剪贴板」顶部的收件箱条里。任一处接收或拒绝后，两处同步消失，文件始终不进入剪贴板历史。</p><button type="button" class="link-btn">去剪贴板页查看' + icon('arrow-up-right', 12) + '</button></section>' +
      '<section class="rail-card"><div class="rail-kicker">' + icon('shield', 12) + 'BEFORE YOU ACCEPT · 接收须知</div><div class="rule-row"><span class="rule-no">01</span><div><b>确认前不传正文</b><span>邀请只包含文件清单、大小与发送方。</span></div></div><div class="rule-row"><span class="rule-no">02</span><div><b>不覆盖同名文件</b><span>若目录里已有同名文件，另存为「设计稿 (1).zip」。</span></div></div><div class="rule-row"><span class="rule-no">03</span><div><b>失败不显示成功</b><span>断网或校验失败时标为失败，可只重试失败项。</span></div></div></section>' +
      '</aside>';
    const page = pageHead('FILES · 收件箱', '文件传输', '文件有单独的轨道：先确认，再接收；不会进入剪贴板历史。', btn('secondary', '选择文件', 'plus', { size: 'md' })) +
      '<div class="win-grid">' + left + rail + '</div>';
    return winFrame({ active: 'files', badge: 1, statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W4 待接收 · 来自手机A 的文件邀请' });
  }

  /* -------------------------------- W5 ------------------------------------ */
  function winW5() {
    const left = '<div class="win-col"><section class="card transfer-card"><div class="tr-head"><div><div class="kicker"><span class="kicker-bar"></span>INCOMING · 正在接收</div><h2 class="tr-h2">正在接收 3 个文件 <span class="chip chip-on">' + icon('download', 12) + '来自 手机A</span></h2></div><div class="tr-overall"><span class="tr-pct">94<small>%</small></span><span class="tr-size">21.2 / 22.6 MB</span></div></div>' +
      '<div class="bar bar-lg"><i style="width:94%"></i></div>' +
      '<div class="tr-meta"><span class="tr-meta-item">' + icon('zap', 13) + '12.6 MB/s</span><span class="tr-meta-item">' + icon('clock', 13) + '预计剩余不到 1 秒</span><span class="tr-meta-item">' + icon('folder', 13) + '保存到 下载\\LanClip\\</span><span class="tr-meta-spacer"></span>' + btn('secondary', '取消传输', 'stop', { size: 'sm', isize: 14, cls: 'btn-cancel' }) + '</div></section>' +
      '<section class="card queue-card"><div class="card-head"><h2 class="card-h2">接收队列</h2><span class="count-chip">3 个文件</span><span class="card-head-r">' + icon('check', 12) + '已保存 2 / 3</span></div>' +
      '<div class="queue-row is-done">' + ftile('zip') + '<div class="q-main"><div class="q-name">设计稿.zip</div><div class="q-meta">18.4 MB · 保存到 下载\\LanClip\\设计稿.zip</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="icon-link" title="打开所在位置" aria-label="打开所在位置">' + icon('folder-open', 15) + '</button></div>' +
      '<div class="queue-row is-done">' + ftile('txt') + '<div class="q-main"><div class="q-name">说明.txt</div><div class="q-meta">12 KB · 保存到 下载\\LanClip\\说明.txt</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="icon-link" title="打开所在位置" aria-label="打开所在位置">' + icon('folder-open', 15) + '</button></div>' +
      '<div class="queue-row is-active">' + ftile('jpg') + '<div class="q-main"><div class="q-name">现场照片.jpg <span class="q-state">正在接收</span></div><div class="q-meta">2.8 / 4.2 MB · 保存到 下载\\LanClip\\现场照片.jpg</div><div class="bar bar-sm"><i style="width:66%"></i></div></div><span class="q-pct">66%</span></div>' +
      '<div class="queue-foot">' + icon('info', 13) + '文件先写入临时文件，校验通过后才会显示「已保存」。同名文件不会覆盖，会另存为「现场照片 (1).jpg」。</div></section>' +
      '<div class="cont-note"><span class="cont-ico">' + icon('clipboard', 17) + '</span><div><b>剪贴板同步照常进行</b><span>接收文件期间，复制文字或图片仍会同步给在线的 手机A；文件不会进入剪贴板历史。</span></div><button type="button" class="link-btn cont-link">去剪贴板' + icon('arrow-up-right', 12) + '</button></div></div>';

    const rail = '<aside class="rail">' +
      '<section class="rail-card"><div class="rail-kicker">' + icon('transfer', 12) + 'THIS TRANSFER · 本次传输</div><div class="kv"><span>来源</span><b>手机A</b></div><div class="kv"><span>保存到</span><b class="kv-mono">下载\\LanClip\\</b></div><div class="kv"><span>开始时间</span><b>今天 14:36</b></div><div class="kv"><span>本次大小</span><b>3 个文件 · 22.6 MB</b></div><div class="kv"><span>当前结果</span><b class="kv-ok">' + icon('check-circle', 13) + '已保存 2 / 3</b></div><button type="button" class="btn btn-secondary btn-sm btn-block rail-open">' + icon('folder-open', 14) + '<span>打开所在位置</span></button></section>' +
      '<section class="rail-card"><div class="rail-kicker">' + icon('help', 12) + 'WHILE TRANSFERRING · 传输时</div><div class="rule-row"><span class="rule-no">01</span><div><b>手机留在 LanClip 前台</b><span>手机锁屏或切到别的 App，可能中断接收。</span></div></div><div class="rule-row"><span class="rule-no">02</span><div><b>电脑可以最小化到托盘</b><span>Windows 端无需一直开着窗口，传输与剪贴板照常。</span></div></div><div class="rule-row"><span class="rule-no">03</span><div><b>随时可以取消</b><span>取消后未完成项不保留成品；已保存的文件不受影响。</span></div></div></section>' +
      '<section class="rail-deep"><div class="rail-deep-kicker">RULE · 设计规则</div><div class="rail-deep-title">进度只说明正在传</div><p>「已保存」只在接收端校验并写入完成后出现；发送方也要等你这边确认，才显示成功。</p></section>' +
      '</aside>';
    const page = pageHead('FILES · 传输队列', '文件传输', '接收时也能正常使用剪贴板；文件不会进入历史，也不会触发同步。', btn('secondary', '选择文件', 'plus', { size: 'md' })) +
      '<div class="win-grid">' + left + rail + '</div>';
    return winFrame({ active: 'files', statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W5 传输中 · 接收队列' });
  }

  /* -------------------------------- W6 ------------------------------------ */
  function winW6() {
    const left = '<div class="win-col"><section class="card result-card"><div class="result-head"><span class="result-ico">' + icon('alert', 22) + '</span><div class="result-main"><div class="kicker"><span class="kicker-bar"></span>INCOMPLETE · 部分失败</div><h2 class="result-h2">传输中断，已保存 2 / 3</h2><p class="result-sub">来自 手机A · 14:36 开始 · 接收「现场照片.jpg」时网络中断（14:37）</p></div><div class="result-actions">' + btn('secondary', '打开所在位置', 'folder-open', { size: 'md', isize: 15 }) + btn('primary', '重试失败项', 'refresh', { size: 'md', isize: 15 }) + '</div></div>' +
      '<div class="result-stats"><div class="rstat rstat-ok"><span class="rstat-ico">' + icon('check-circle', 15) + '</span><b>2</b><span>已保存</span></div><div class="rstat rstat-bad"><span class="rstat-ico">' + icon('alert-circle', 15) + '</span><b>1</b><span>失败，未写入文件</span></div><div class="rstat rstat-mute"><span class="rstat-ico">' + icon('clock', 15) + '</span><b>—</b><span>未完成项没有成品</span></div><div class="rstat-spacer"></div><div class="result-save">' + icon('folder', 13) + '保存到 下载\\LanClip\\</div></div></section>' +
      '<section class="card queue-card"><div class="card-head"><h2 class="card-h2">逐文件结果</h2><span class="count-chip">3 个文件</span><span class="card-head-r">' + icon('info', 12) + '失败项从未完成的临时文件重新开始</span></div>' +
      '<div class="queue-row is-done">' + ftile('zip') + '<div class="q-main"><div class="q-name">设计稿.zip</div><div class="q-meta">18.4 MB · 已保存到 下载\\LanClip\\设计稿.zip</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="link-btn q-open">' + icon('folder-open', 14) + '打开</button></div>' +
      '<div class="queue-row is-failed">' + ftile('jpg') + '<div class="q-main"><div class="q-name">现场照片.jpg <span class="q-state q-state-bad">' + icon('alert-circle', 12) + '失败</span></div><div class="q-meta">网络中断，未写入文件 · 已接收 1.6 / 4.2 MB 后中断</div><div class="q-error">' + icon('lock', 12) + '不会留下半个文件；重试将从 0 开始（首版不续传）</div></div><span class="q-status q-bad">未保存</span>' + btn('secondary', '重试', 'refresh', { size: 'sm', isize: 12, cls: 'q-retry' }) + '</div>' +
      '<div class="queue-row is-done">' + ftile('txt') + '<div class="q-main"><div class="q-name">说明.txt</div><div class="q-meta">12 KB · 已保存到 下载\\LanClip\\说明.txt</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="link-btn q-open">' + icon('folder-open', 14) + '打开</button></div>' +
      '<div class="queue-foot">' + icon('shield', 13) + '重试只处理失败的「现场照片.jpg」；已保存的 2 个文件不会重复写入，也不会被覆盖。若目录里已有同名文件，将另存为「现场照片 (1).jpg」。</div></section></div>';

    const rail = '<aside class="rail">' +
      '<section class="rail-card"><div class="rail-kicker">' + icon('transfer', 12) + 'THIS TRANSFER · 本次传输</div><div class="kv"><span>来源</span><b>手机A</b></div><div class="kv"><span>保存到</span><b class="kv-mono">下载\\LanClip\\</b></div><div class="kv"><span>开始时间</span><b>今天 14:36</b></div><div class="kv"><span>本次大小</span><b>3 个文件 · 22.6 MB</b></div><div class="kv"><span>结果</span><b class="kv-bad">' + icon('alert-circle', 13) + '2 已保存 · 1 失败</b></div><button type="button" class="btn btn-secondary btn-sm btn-block rail-open">' + icon('folder-open', 14) + '<span>打开所在位置</span></button></section>' +
      '<section class="rail-card"><div class="rail-kicker">' + icon('send', 12) + 'SENDER VIEW · 发送方看到什么</div><div class="rule-row"><span class="rule-no">01</span><div><b>已发送 ≠ 已保存</b><span>手机A 发出正文后，只看到「等待对方保存」。</span></div></div><div class="rule-row"><span class="rule-no">02</span><div><b>你确认写入后才算成功</b><span>这次只有 2 项「已保存」，手机A 也只看到 2 项成功。</span></div></div><div class="rule-row"><span class="rule-no">03</span><div><b>回执丢失不重发</b><span>若保存回执没送到，发送方显示「等待确认」并查询原任务，不会创建第二份。</span></div></div></section>' +
      '<section class="rail-deep"><div class="rail-deep-kicker">RULE · 设计规则</div><div class="rail-deep-title">剪贴板没受影响</div><p>传输中断期间，剪贴板同步没有暂停，历史里也没有新增文件记录。清空历史不会动到已保存的文件。</p></section>' +
      '</aside>';
    const page = pageHead('FILES · 传输结果', '文件传输', '失败就是失败，不会显示成成功；重试只补没完成的那一项。', btn('secondary', '选择文件', 'plus', { size: 'md' })) +
      '<div class="win-grid">' + left + rail + '</div>';
    return winFrame({ active: 'files', statusHtml: pill('手机A 已连接', 'on'), page: page, aria: 'W6 部分失败 · 传输结果' });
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
      return '<div class="and-tab' + (on ? ' is-active' : '') + '" role="link" aria-current="' + (on ? 'page' : 'false') + '"><span class="and-tab-ico">' + icon(n.icon, 22) + (n.key === 'files' && badge ? '<span class="and-badge" aria-label="' + badge + ' 条待处理邀请">' + badge + '</span>' : '') + '</span><span class="and-tab-label">' + n.label + '</span></div>';
    }).join('') + '</nav><div class="and-gesture"><i></i></div>';
  }

  function andBar(left, right) {
    return '<div class="and-actionbar">' + left + right + '</div><div class="and-gesture"><i></i></div>';
  }

  function andTabFrame(o) {
    return '<div class="and-frame" role="img" aria-label="' + (o.aria || 'LanClip Android 界面设计稿') + '">' + andStatus() +
      '<div class="and-appbar"><span class="and-mark">' + mark(25) + '</span><span class="and-word">LanClip</span>' + o.pillHtml + '<span class="and-appbar-spacer"></span><button type="button" class="and-gear" aria-label="设置">' + icon('settings', 20) + '</button></div>' +
      '<div class="and-content">' + o.content + '</div>' + andNav(o.active, o.badge) + '</div>';
  }

  function andSubFrame(o) {
    return '<div class="and-frame" role="img" aria-label="' + (o.aria || 'LanClip Android 界面设计稿') + '">' + andStatus() +
      '<div class="and-appbar and-appbar-sub"><button type="button" class="and-back" aria-label="返回">' + icon('arrow-left', 22) + '</button><span class="and-subtitle">' + o.title + '</span><span class="and-appbar-spacer"></span>' + o.pillHtml + '</div>' +
      '<div class="and-content">' + o.content + '</div>' + o.bar + '</div>';
  }

  function aClipCard(o) {
    const isImage = o.kind === 'image';
    return '<article class="a-clip-card' + (o.latest ? ' is-latest' : '') + '">' +
      '<div class="a-clip-top"><span class="type-chip ' + (isImage ? 'type-image' : 'type-text') + '">' + icon(isImage ? 'image' : 'text', 12) + (isImage ? '图片' : '文字') + '</span><span class="a-clip-meta">来自 ' + o.source + ' · ' + o.time + '</span>' + (o.latest ? '<span class="latest-tag">最新</span>' : '') + '<button type="button" class="a-copy">' + icon('copy', 13) + '复制</button></div>' +
      (isImage ? '<div class="a-img">' + imagePh() + '</div><div class="a-img-foot">设计稿速览.png · 1280 × 720 · PNG 1.2 MB</div>' : '<p class="a-clip-text">' + o.text + '</p>') +
      '</article>';
  }

  /* -------------------------------- A1 ------------------------------------ */
  function andA1() {
    const content = '<div class="a-inbox"><div class="a-inbox-top"><span class="a-inbox-ico">' + icon('inbox', 17) + '</span><div class="a-inbox-main"><div class="a-inbox-title">ZPW-PC 想发送 2 个文件 <span class="a-inbox-dot">·</span> 6.0 MB</div><div class="a-inbox-sub">' + icon('clock', 11) + '收件箱 · 等待你确认</div></div></div><div class="a-inbox-foot"><span class="a-inbox-note">' + icon('lock', 11) + '同意前不会下载正文</span><div class="a-inbox-actions">' + btn('secondary', '拒绝', null, { size: 'xs' }) + btn('primary', '查看', 'eye', { size: 'xs', isize: 12 }) + '</div></div></div>' +
      '<div class="a-sec-head"><div class="a-sec-title-wrap"><h2 class="a-sec-title">剪贴板</h2><span class="count-chip">8 条</span></div><button type="button" class="a-send-chip">' + icon('send', 13) + '发送手机剪贴板</button></div>' +
      '<div class="a-clip-list">' +
      aClipCard({ kind: 'text', source: 'ZPW-PC', time: '14:32', latest: true, text: '下午的评审改到 3 点，地点 4F 青竹厅。' }) +
      aClipCard({ kind: 'image', source: 'ZPW-PC', time: '14:28' }) +
      aClipCard({ kind: 'text', source: 'ZPW-PC', time: '14:20', text: '把 3F 会议室换成 4F 青竹厅，其他不变。' }) +
      '</div>' +
      '<div class="a-recent"><div class="a-recent-head"><span class="a-recent-label">' + icon('history', 13) + '最近文件</span><span class="a-recent-more">全部' + icon('chevron-right', 11) + '</span></div><div class="a-recent-row"><span class="ftile ft-pdf">PDF</span><div class="a-recent-main"><div class="a-recent-name">合同扫描.pdf</div><div class="a-recent-sub"><span class="ok-inline">' + icon('check', 11) + '已保存</span> · 2.4 MB · 刚刚</div></div><button type="button" class="a-open-btn">' + icon('folder-open', 13) + '打开</button></div></div>' +
      '<div class="a-file-note">' + icon('shield', 12) + '文件只在收件箱和「文件」里，不会进入剪贴板历史</div>';
    return andTabFrame({ active: 'clip', badge: 1, pillHtml: pill('ZPW-PC 已连接', 'on', true), content: content, aria: 'A1 已连接 · 剪贴板' });
  }

  /* -------------------------------- A2 ------------------------------------ */
  function andA2() {
    const content = '<section class="a-hero"><div class="a-hero-art">' + signalOffArt() + '</div><h1 class="a-hero-title">还没连上电脑</h1><p class="a-hero-sub">让手机和电脑连上同一个 Wi-Fi 或热点，然后扫码配对；不方便扫码时也可以手动输入地址。</p><div class="a-hero-actions">' + btn('primary', '扫码连接', 'qr', { block: true, size: 'lg', isize: 17 }) + btn('secondary', '手动输入地址', 'keyboard', { block: true, size: 'md', isize: 15 }) + '</div></section>' +
      '<div class="a-sec-head a-sec-head-tight"><div class="a-sec-title-wrap"><h2 class="a-sec-title">已配对电脑</h2><span class="count-chip">1 台</span></div><span class="a-sec-hint">离线</span></div>' +
      '<div class="a-pc-card"><span class="tile-ico tile-teal">' + icon('monitor', 19) + '</span><div class="a-pc-main"><div class="a-pc-name">ZPW-PC <span class="chip chip-off">离线</span></div><div class="a-pc-sub">最近在线：今天 14:32 · 上次连接中断</div></div>' + btn('secondary', '重试', 'refresh', { size: 'sm', isize: 13 }) + '</div>' +
      '<div class="a-offline-note">' + icon('history', 15) + '<div><b>离线也能用本地历史</b><span>已缓存的剪贴板内容仍可查看、复制和清空。重新连接后只同步新内容。</span></div></div>' +
      '<div class="a-sec-head a-sec-head-tight"><div class="a-sec-title-wrap"><h2 class="a-sec-title">本地历史</h2><span class="count-chip">8 条</span></div><span class="a-sec-hint">无需连接</span></div>' +
      '<div class="a-clip-list">' +
      aClipCard({ kind: 'text', source: 'ZPW-PC', time: '今天 14:32', text: '下午的评审改到 3 点，地点 4F 青竹厅。' }) +
      aClipCard({ kind: 'text', source: 'ZPW-PC', time: '今天 14:20', text: '把 3F 会议室换成 4F 青竹厅，其他不变。' }) +
      '</div>';
    return andTabFrame({ active: 'clip', pillHtml: pill('未连接', 'warn', true), content: content, aria: 'A2 未连接 · 仍可使用本地历史' });
  }

  /* -------------------------------- A3 ------------------------------------ */
  function andA3() {
    const content = '<div class="a-steps"><span class="a-step is-done">' + icon('check', 11) + '选文件</span><i></i><span class="a-step is-active">2 选设备</span><i></i><span class="a-step">3 等对方确认</span></div>' +
      '<div class="kicker"><span class="kicker-bar"></span>SEND FILES · 选择接收设备</div><h1 class="a-h1">发送给谁？</h1><p class="a-h1-sub">文件已经选好，对方确认后才会开始传输。</p>' +
      '<div class="a-sec-row"><span class="a-field-label">已选文件</span><button type="button" class="link-btn">' + icon('edit', 13) + '更换文件</button></div>' +
      '<div class="a-file-card">' + ftile('zip', true) + '<div class="a-file-main"><div class="a-file-name">设计稿.zip</div><div class="a-file-meta">ZIP 压缩包 · 18.4 MB</div></div><span class="soft-chip">1 个文件</span></div>' +
      '<div class="a-sec-row"><span class="a-field-label">发送给</span><span class="a-sec-hint">仅显示已配对电脑</span></div>' +
      '<div class="a-target-list">' +
      '<div class="a-target is-selected" role="radio" aria-checked="true"><span class="radio">' + icon('check', 12) + '</span><span class="a-target-ico">' + icon('monitor', 20) + '</span><div class="a-target-main"><div class="a-target-name">ZPW-PC <span class="chip chip-on">在线</span></div><div class="a-target-sub">同一 Wi-Fi · 刚刚在线</div></div><span class="a-target-pick">已选择</span></div>' +
      '<div class="a-target is-disabled" role="radio" aria-checked="false" aria-disabled="true"><span class="radio"></span><span class="a-target-ico">' + icon('monitor', 20) + '</span><div class="a-target-main"><div class="a-target-name">ZPW-Laptop <span class="chip chip-off">离线</span></div><div class="a-target-sub">离线，暂时不能发送</div></div><span class="a-target-pick">不可选</span></div>' +
      '</div>' +
      '<p class="a-hint">' + icon('info', 12) + '离线电脑收不到邀请；等它重新上线后再发送。</p>' +
      '<div class="a-callout">' + icon('lock', 15) + '<div><b>对方确认并保存后，才算发送成功</b><span>对方会先看到文件清单，同意后才开始传输。文件按原样发送，不压缩。</span></div></div>' +
      '<section class="a-timeline"><div class="a-tl-head">' + icon('send', 13) + '发出邀请之后</div>' +
      '<div class="a-tl-row"><span class="a-tl-no">1</span><div><b>对方收到邀请</b><span>对方手机保持在前台时可见；邀请 10 分钟内有效。</span></div></div>' +
      '<div class="a-tl-row"><span class="a-tl-no">2</span><div><b>对方确认，开始传输</b><span>你可以随时取消；文件按原文件发送，不压缩。</span></div></div>' +
      '<div class="a-tl-row"><span class="a-tl-no">3</span><div><b>对方保存成功才算完成</b><span>只有收到保存确认，才显示「已保存」；回执丢失时不重发第二份。</span></div></div></section>';
    const bar = andBar(btn('secondary', '取消', null, { size: 'lg', cls: 'a-cancel-btn' }), btn('primary', '发送邀请', 'send', { size: 'lg', cls: 'a-primary-btn', isize: 16 }));
    return andSubFrame({ title: '发送文件', pillHtml: pill('ZPW-PC 在线', 'on', true), content: content, bar: bar, aria: 'A3 选择设备 · 发送文件' });
  }

  /* -------------------------------- A4 ------------------------------------ */
  function andA4() {
    const content = '<div class="kicker"><span class="kicker-bar"></span>INCOMING · 接收邀请</div>' +
      '<div class="a-invite-head"><span class="a-sender-ico">' + icon('monitor', 21) + '</span><div><h1 class="a-h1 a-h1-invite">ZPW-PC 想发送 2 个文件</h1><p class="a-h1-sub">' + icon('clock', 12) + '等待你确认 · 9 分 42 秒后失效</p></div></div>' +
      '<div class="a-filelist">' +
      '<div class="a-fl-row">' + ftile('jpg', true) + '<div class="a-fl-main"><div class="a-fl-name">原图 IMG_2048.jpg</div><div class="a-fl-meta">JPG 图片 · 原图不压缩</div></div><span class="a-fl-size">4.2 MB</span></div>' +
      '<div class="a-fl-row">' + ftile('pdf', true) + '<div class="a-fl-main"><div class="a-fl-name">合同.pdf</div><div class="a-fl-meta">PDF 文档</div></div><span class="a-fl-size">1.8 MB</span></div>' +
      '<div class="a-fl-foot"><span>2 个文件</span><b>共 6.0 MB</b></div></div>' +
      '<div class="a-save-card"><div class="a-save-main"><span class="a-save-ico">' + icon('folder', 17) + '</span><div><div class="a-field-label">保存到</div><div class="a-save-path">下载/LanClip</div></div></div>' + btn('secondary', '更改', 'edit', { size: 'sm', isize: 13 }) + '</div>' +
      '<p class="a-hint a-hint-in">' + icon('info', 12) + '可用空间 38.2 GB · 同名文件不会覆盖，将另存为「合同 (1).pdf」</p>' +
      '<div class="a-callout a-callout-warm">' + icon('phone', 15) + '<div><b>接受后才开始下载文件正文</b><span>请保持 LanClip 在前台。切到后台、锁屏或打开其他应用可能中断传输；已保存的文件不受影响。</span></div></div>' +
      '<p class="a-trust">' + icon('shield', 13) + '来自已配对电脑 ZPW-PC，文件只保存在这台手机。</p>' +
      '<section class="a-timeline"><div class="a-tl-head">' + icon('download', 13) + '接受之后会发生什么</div>' +
      '<div class="a-tl-row"><span class="a-tl-no">1</span><div><b>才开始下载文件正文</b><span>拒绝或让邀请过期，不会下载任何内容。</span></div></div>' +
      '<div class="a-tl-row"><span class="a-tl-no">2</span><div><b>先写临时文件，校验后保存</b><span>通过后才保存到 下载/LanClip；同名另存，不覆盖。</span></div></div>' +
      '<div class="a-tl-row"><span class="a-tl-no">3</span><div><b>保存成功才通知电脑</b><span>失败不显示成功，可只重试失败项；首版重试从 0 开始。</span></div></div></section>';
    const bar = andBar(btn('secondary', '拒绝', null, { size: 'lg', cls: 'a-cancel-btn' }), btn('primary', '接收并保存', 'download', { size: 'lg', cls: 'a-primary-btn', isize: 16 }));
    return andSubFrame({ title: '接收邀请', pillHtml: pill('ZPW-PC 在线', 'on', true), content: content, bar: bar, aria: 'A4 待接收 · 来自 ZPW-PC 的邀请' });
  }

  /* -------------------------------- A5 ------------------------------------ */
  function andA5() {
    const content = '<div class="a-page-head"><div><div class="kicker"><span class="kicker-bar"></span>INCOMING · 来自 ZPW-PC</div><h1 class="a-h1">正在接收</h1><p class="a-h1-sub">保存到 下载/LanClip · 接收期间请让手机保持前台</p></div><span class="chip chip-on chip-lg">' + icon('download', 13) + '接收中</span></div>' +
      '<section class="a-overall-card"><div class="a-overall-top"><span class="a-pct">85<small>%</small></span><div class="a-overall-side"><span class="a-overall-size">5.1 / 6.0 MB</span><span class="a-overall-done">' + icon('check-circle', 13) + '已保存 1 / 2</span></div></div><div class="bar bar-md"><i style="width:85%"></i></div><div class="a-overall-meta"><span>' + icon('zap', 13) + '6.4 MB/s</span><span>' + icon('clock', 13) + '预计剩余不到 1 秒</span><button type="button" class="a-cancel-link">' + icon('stop', 14) + '取消传输</button></div></section>' +
      '<section class="a-queue-card"><div class="a-card-head"><h2 class="a-card-title">文件队列</h2><span class="a-card-head-r">2 个文件</span></div>' +
      '<div class="a-q-row is-done">' + ftile('jpg') + '<div class="a-q-main"><div class="a-q-name">原图 IMG_2048.jpg</div><div class="a-q-meta">4.2 MB · 已保存到 下载/LanClip</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span></div>' +
      '<div class="a-q-row is-active">' + ftile('pdf') + '<div class="a-q-main"><div class="a-q-name">合同.pdf <span class="a-q-pct">50%</span></div><div class="a-q-meta">0.9 / 1.8 MB · 正在接收</div><div class="bar bar-sm"><i style="width:50%"></i></div></div></div></section>' +
      '<div class="a-foreground">' + icon('phone', 17) + '<div><b>请保持 LanClip 在前台</b><span>退回桌面或锁屏可能中断传输；已保存的原图不受影响。</span></div></div>' +
      '<div class="a-clip-note">' + icon('clipboard', 15) + '剪贴板同步照常进行，文件不会进入剪贴板历史。</div>' +
      '<button type="button" class="a-cancel-wide">' + icon('stop', 15) + '取消传输</button>';
    return andTabFrame({ active: 'files', pillHtml: pill('ZPW-PC 已连接', 'on', true), content: content, aria: 'A5 传输中 · 接收队列' });
  }

  /* -------------------------------- A6 ------------------------------------ */
  function andA6() {
    const content = '<div class="kicker"><span class="kicker-bar"></span>INCOMPLETE · 部分失败</div><h1 class="a-h1">传输中断</h1><p class="a-h1-sub">来自 ZPW-PC · 保存到 下载/LanClip</p>' +
      '<section class="a-result-card"><div class="a-result-top"><span class="a-result-ico">' + icon('alert', 21) + '</span><div class="a-result-main"><div class="a-result-title">已保存 1 / 2</div><div class="a-result-sub">合同.pdf 没有保存：网络中断，文件未写入。</div></div></div><div class="a-result-bar"><span class="a-result-ok">' + icon('check-circle', 13) + '原图已保存</span><span class="a-result-bad">' + icon('alert-circle', 13) + '1 项失败 · 可重试</span></div></section>' +
      '<section class="a-queue-card a-queue-fail"><div class="a-card-head"><h2 class="a-card-title">逐文件结果</h2><span class="a-card-head-r">2 个文件 · 6.0 MB</span></div>' +
      '<div class="a-q-row is-done">' + ftile('jpg') + '<div class="a-q-main"><div class="a-q-name">原图 IMG_2048.jpg</div><div class="a-q-meta">4.2 MB · 已保存到 下载/LanClip</div></div><span class="q-status q-ok">' + icon('check-circle', 15) + '已保存</span><button type="button" class="a-open-mini">打开</button></div>' +
      '<div class="a-q-row is-failed">' + ftile('pdf') + '<div class="a-q-main"><div class="a-q-name">合同.pdf <span class="q-state q-state-bad">' + icon('alert-circle', 12) + '失败</span></div><div class="a-q-meta">网络中断，未写入文件 · 已接收 0.7 MB</div><div class="q-error">' + icon('lock', 12) + '不会留下半个文件；重试从 0 开始</div></div><button type="button" class="a-retry-mini">' + icon('refresh', 12) + '重试</button></div></section>' +
      '<div class="a-info-box">' + icon('info', 15) + '<div><b>重试只处理失败的「合同.pdf」</b><span>已保存的原图不会重复写入或覆盖。首版重试从文件开头重新传输，已接收的 0.7 MB 不保留；若已有同名文件，将另存为「合同 (1).pdf」。</span></div></div>' +
      '<div class="a-result-actions">' + btn('secondary', '查看已保存', 'folder-open', { size: 'md', isize: 15, cls: 'a-view-btn' }) + btn('primary', '重试失败项', 'refresh', { size: 'md', isize: 15, cls: 'a-retry-btn' }) + '</div>' +
      '<div class="a-clip-note">' + icon('clipboard', 15) + '剪贴板同步没有受影响；文件不会进入剪贴板历史。</div>';
    return andTabFrame({ active: 'files', pillHtml: pill('ZPW-PC 已连接', 'on', true), content: content, aria: 'A6 部分失败 · 传输中断' });
  }

  /* ============================ state metadata ============================ */
  const STATES = {
    win: [
      {
        id: 'w1', no: 'W1', name: '已连接 · 剪贴板', en: 'Connected / Clipboard', png: 'windows-states/w1-connected-clipboard.png',
        lead: '首次打开仍然落在剪贴板。收件箱与最近文件在顶部，历史里有文字和图片，没有文件。',
        notes: [
          '收件箱条：手机A 的 2 个文件邀请，点「查看」进入 W4 的接收确认；点「拒绝」后两处同步消失。',
          '最近文件行：合同扫描.pdf 显示「已保存」与「打开所在位置」，不进历史列表。',
          '点文字/图片卡片或「复制」把内容写回电脑剪贴板，不新增历史；「发送当前剪贴板」只发给在线设备。',
          '侧栏「文件传输」角标与 Android 底栏角标都只表示待处理邀请，不表示未读消息。'
        ],
        callouts: ['收件箱 · 待确认邀请（查看 / 拒绝）', '最近文件 · 已保存可定位', '剪贴板历史只含文字与图片', '侧栏角标 = 待处理邀请']
      },
      {
        id: 'w2', no: 'W2', name: '未连接 · 设备/配对', en: 'Disconnected / Devices', png: 'windows-states/w2-disconnected-devices.png',
        lead: '没有手机在线时，把配对、重试与「历史仍可用」放在同一屏，避免用户以为数据没了。',
        notes: [
          '状态条明确「未连接任何手机 · 同步暂停」，同时说明电脑服务仍在运行。',
          '配对码用 000 000 占位并标注「演示占位」；二维码为不可扫码的示例图案；点「重新生成」轮换真实配对码。',
          '离线设备保留配对，[重试连接] 逐个重连；不要求重新扫码。',
          '历史与清空操作不依赖连接；下方连接诊断直接显示服务、设备与最近错误。'
        ],
        callouts: ['未连接状态条', '扫码 / 配对码 / 重新生成', '离线设备单个重试', '历史仍在本机可用']
      },
      {
        id: 'w3', no: 'W3', name: '选择设备 · 发送文件', en: 'Select Target', png: 'windows-states/w3-select-device.png',
        lead: '拖入或选好文件后先出确认面板：文件清单可更改、目标只能选在线手机、明确发送成功条件。',
        notes: [
          '在「文件传输」页上覆盖居中面板（保留上下文）；拖入文件只打开此面板，绝不静默发送。',
          '在线手机默认选中并高亮；离线手机保留可见但不可选，解释原因。',
          '「更改文件」回到系统文件选择器；文件清单只读展示名称、大小与「原图不压缩」。',
          '点「发送邀请」后进入等待对方确认；对方拒绝或 10 分钟超时不显示为已发送。'
        ],
        callouts: ['批量清单可更换', '只选在线目标', '发送成功 = 对方确认并保存']
      },
      {
        id: 'w4', no: 'W4', name: '待接收 · 邀请确认', en: 'Incoming Invite', png: 'windows-states/w4-receive-invite.png',
        lead: '接收前给足信息：谁发的、哪些文件、多大、存到哪、还剩多久；确认前对方拿不到正文通道。',
        notes: [
          '展示来源、3 个文件名、逐项大小、合计 22.6 MB、剩余有效时间。',
          '保存位置默认 下载\\LanClip\\，[更改] 打开系统目录选择；空间不足在接收前提示。',
          '[接收] 进入 W5 并开始接收；[拒绝] 立即结束邀请，不写任何文件。',
          '侧栏「文件传输」角标为 1；同一邀请也出现在剪贴板页收件箱条，任一处处理后同步消失。'
        ],
        callouts: ['来源 / 清单 / 总大小', '保存位置可更改', '确认前不传正文']
      },
      {
        id: 'w5', no: 'W5', name: '传输中 · 接收队列', en: 'Transferring', png: 'windows-states/w5-transferring.png',
        lead: '一眼看出总体 94%、逐文件状态、速度与剩余时间；已保存和正在接收绝不混用同一种进度提示。',
        notes: [
          '总进度 + 文件数 + 速度/ETA；「取消传输」始终可达，取消不会留下未完成成品。',
          '逐文件：设计稿.zip、说明.txt 已保存（带勾与打开入口）；现场照片.jpg 66% 正在接收。',
          '「已保存」只在临时文件校验通过并落盘后出现；发送方也以这个结果为准。',
          '剪贴板提示条说明同步照常、文件不进历史；手机需保持前台，电脑可最小化到托盘。'
        ],
        callouts: ['总进度 + 速度 / ETA', '逐文件状态与进度', '取消传输', '剪贴板同步继续']
      },
      {
        id: 'w6', no: 'W6', name: '部分失败 · 传输结果', en: 'Partial Failure', png: 'windows-states/w6-partial-failure.png',
        lead: '把「已保存 2/3」「失败未写入」「重试从头开始」「发送方只认已保存」四件事同时讲清楚。',
        notes: [
          '失败行明确：网络中断、未写入文件、已接收 1.6/4.2 MB 后中断、不会留下半个文件。',
          '[重试失败项] 只重试 现场照片.jpg，从 0 开始；已保存的 2 个文件不重复写入、不覆盖。',
          '[打开所在位置] 定位到 下载\\LanClip\\；同名文件存在时另存为「现场照片 (1).jpg」。',
          '右栏「发送方看到什么」：已发送 ≠ 已保存；回执丢失时发送方显示「等待确认」并查询原任务，不创建第二份。'
        ],
        callouts: ['原因 + 未写入', '仅重试失败项', '已保存 2/3 不重复写', '发送方只认已保存']
      }
    ],
    android: [
      {
        id: 'a1', no: 'A1', name: '已连接 · 剪贴板', en: 'Connected / Clipboard', png: 'android-states/a1-connected-clipboard.png',
        lead: 'Android 默认页。收件箱在顶部、最近文件在列表下方，剪贴板历史保持原来的轻量阅读节奏。',
        notes: [
          '顶部 app bar：新品牌标记 + LanClip + 「ZPW-PC 已连接」胶囊 + 设置齿轮。',
          '收件箱条来自 ZPW-PC 的 2 个文件邀请，[查看] 进入 A4，[拒绝] 直接结束邀请。',
          '长按或点「复制」把内容写回手机剪贴板；「发送手机剪贴板」沿用现有主动发送动作。',
          '底栏「文件」角标为 1；最近文件行可定位到已保存文件，文件不进入剪贴板历史。'
        ],
        callouts: ['连接胶囊', '收件箱：查看 / 拒绝', '最近文件 · 已保存', '底栏角标']
      },
      {
        id: 'a2', no: 'A2', name: '未连接', en: 'Disconnected', png: 'android-states/a2-disconnected.png',
        lead: '断线后先给两条恢复路径（扫码 / 手动输入），再告诉用户：本地历史还在，离线也能用。',
        notes: [
          '顶部胶囊变为「未连接」警示态；不弹窗打断，直接在页面内展示。',
          '[扫码连接] 为主按钮，[手动输入地址] 为次按钮；已配对电脑 ZPW-PC 离线，可单独[重试]。',
          '「离线也能用本地历史」：已缓存内容仍可查看、复制、清空；重新连接后只同步新内容。',
          '连接中断时若正在传文件，转入 A6 的部分失败/可重试状态，不虚报成功。'
        ],
        callouts: ['清晰未连接态', '扫码 / 手动输入', '已配对电脑 + 重试', '本地历史仍可用']
      },
      {
        id: 'a3', no: 'A3', name: '选择设备 · 发送文件', en: 'Select Target', png: 'android-states/a3-select-device.png',
        lead: '系统文件选择器返回后进入全屏步骤页：确认文件、选在线电脑、发出邀请；底部固定操作栏取代底栏。',
        notes: [
          '步骤条显示 1 选文件（完成）→ 2 选设备（当前）→ 3 等对方确认。',
          '已选文件卡片支持「更换文件」；目标列表只允许在线电脑，离线项保留并置灰。',
          '底部固定 [取消] [发送邀请]；隐藏底栏避免中途误触，返回等同取消。',
          '提示对方确认并保存后才算成功；文件按原样发送，不压缩。'
        ],
        callouts: ['步骤条', '已选文件可更换', '离线目标不可选', '确认后才算成功']
      },
      {
        id: 'a4', no: 'A4', name: '待接收 · 来自电脑', en: 'Incoming Invite', png: 'android-states/a4-receive-invite.png',
        lead: 'PC→手机：先看清单、总大小与保存位置，再决定是否接收；明确「接受后才下载正文」和前台限制。',
        notes: [
          '显示来源 ZPW-PC、2 个文件名、逐项大小、合计 6.0 MB、9 分 42 秒有效期。',
          '保存位置 下载/LanClip，[更改] 打开系统目录选择；提示可用空间与同名另存规则。',
          '[接收并保存] 进入 A5 并主动拉取正文；[拒绝] 不下载任何内容。',
          '橙色调提示条说明接受后才开始下载、请保持应用在前台；信任行强调只保存到本机。'
        ],
        callouts: ['来源 / 清单 / 总大小', '保存位置可更改', '接受后才下载正文', '前台限制提前说']
      },
      {
        id: 'a5', no: 'A5', name: '传输中 · 接收队列', en: 'Transferring', png: 'android-states/a5-transferring.png',
        lead: '手机端把「总进度、逐文件、取消、前台提醒、剪贴板不受影响」压缩在一屏内，先保证可读。',
        notes: [
          '总进度 85%（5.1 / 6.0 MB），速度 6.4 MB/s 与 ETA；取消入口在总进度卡与底部各一处。',
          '原图 IMG_2048.jpg 已保存；合同.pdf 50% 正在接收。两种状态用图标、文字、进度条三重区分。',
          '「请保持 LanClip 在前台」：退回桌面、锁屏或打开其他应用可能中断，已保存内容不受影响。',
          '底栏「文件」高亮；剪贴板提示说明同步照常，文件不进入历史。'
        ],
        callouts: ['总进度 + 速度 / ETA', '已保存 / 接收中区分', '取消传输', '前台提醒 + 剪贴板提示']
      },
      {
        id: 'a6', no: 'A6', name: '部分失败 · 传输中断', en: 'Partial Failure', png: 'android-states/a6-partial-failure.png',
        lead: '手机端断网：1 个已保存、1 个失败且未写入；重试只补失败项，首版从 0 开始并说明不会重复写。',
        notes: [
          '结果卡：已保存 1/2；失败行写明「网络中断，未写入文件 · 已接收 0.7 MB」。',
          '失败行与全局都提供 [重试]；[查看已保存] 打开 下载/LanClip 中的原图。',
          '说明框：重试只处理 合同.pdf，已保存的原图不会重复写入；首版从文件开头重传，0.7 MB 不保留；同名另存为「合同 (1).pdf」。',
          '剪贴板同步没受影响；底栏「文件」高亮，文件不进入历史。'
        ],
        callouts: ['1 已保存 / 1 失败', '失败原因与未写入', '仅重试失败项', '查看已保存']
      }
    ]
  };

  function renderFrame(platform, id) {
    const map = {
      w1: winW1, w2: winW2, w3: winW3, w4: winW4, w5: winW5, w6: winW6,
      a1: andA1, a2: andA2, a3: andA3, a4: andA4, a5: andA5, a6: andA6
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
    const head = '<header class="b-head"><div class="b-head-top"><div class="b-brand">' + mark(40) + '<div><div class="b-brand-word">LanClip <span>Signal Paper · 信号纸</span></div><div class="b-brand-sub">PHASE 06 · UI DESIGN REVIEW · 设计原型，非生产界面</div></div></div>' +
      '<div class="b-head-meta"><span>' + (isWin ? 'WINDOWS DESKTOP' : 'ANDROID MOBILE') + '</span><b>06 STATES</b><span>' + (isWin ? '1360 × 860' : '393 × 852') + '</span><span>NO. 06—' + (isWin ? 'W' : 'A') + '</span></div></div>' +
      '<h1 class="b-title">' + (isWin ? '把协作，放在一张安静的纸上。' : '一只手，也能完成确认。') + '</h1>' +
      '<p class="b-sub">' + (isWin
        ? 'Windows 桌面端 · 深色侧栏负责去向，暖纸内容区负责当下。收件箱、历史与传输各自有边界：文件从不进入剪贴板历史。'
        : 'Android 手机端 · 底部三栏（剪贴板 / 文件 / 设备）沿用同一套纸色、朱红与青绿。邀请先确认，传输可取消，失败不伪装成功。') + '</p></header>';
    const foot = '<footer class="b-foot"><div class="b-foot-l">' + mark(20) + '<span>LanClip · Phase 06 交互设计与原型 · 仅设计评审用，未改动生产代码、图标资源或应用数据。</span></div><div class="b-foot-r">Signal Paper / 信号纸 · ' + (isWin ? 'Windows' : 'Android') + ' board · v1.0</div></footer>';
    return '<div class="board board-' + kind + '">' + head + '<div class="b-grid b-grid-' + kind + '">' + frames + '</div>' + foot + '</div>';
  }

  window.LanClip = {
    STATES: STATES,
    renderFrame: renderFrame,
    renderBoard: renderBoard,
    mark: mark,
    icon: icon
  };
})();
