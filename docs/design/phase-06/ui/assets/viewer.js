/* LanClip Phase 06 · interactive prototype viewer */
(function () {
  'use strict';
  var L = window.LanClip;
  var S = L.STATES;
  var state = { platform: 'win', id: 'w1', zoom: 'fit' };
  var el = {
    list: document.getElementById('vwList'),
    stage: document.getElementById('vwStage'),
    scaler: document.getElementById('vwScaler'),
    frame: document.getElementById('vwFrame'),
    no: document.getElementById('vwNo'),
    name: document.getElementById('vwName'),
    en: document.getElementById('vwEn'),
    info: document.getElementById('vwInfo'),
    png: document.getElementById('vwPng'),
    fit: document.getElementById('vwFit'),
    native: document.getElementById('vwNative'),
    tabs: Array.prototype.slice.call(document.querySelectorAll('.vw-tab'))
  };

  function findState(platform, id) {
    var list = S[platform] || [];
    for (var i = 0; i < list.length; i++) if (list[i].id === id) return list[i];
    return list[0];
  }

  function renderList() {
    el.list.innerHTML = '';
    S[state.platform].forEach(function (st) {
      var b = document.createElement('button');
      b.type = 'button';
      b.className = 'vw-item' + (st.id === state.id ? ' is-active' : '');
      b.setAttribute('data-id', st.id);
      b.innerHTML = '<span class="vw-item-no">' + st.no + '</span><span class="vw-item-main"><span class="vw-item-name">' + st.name + '</span><span class="vw-item-en">' + st.en + '</span></span>';
      b.addEventListener('click', function () { select(state.platform, st.id); });
      el.list.appendChild(b);
    });
    el.tabs.forEach(function (t) {
      var on = t.getAttribute('data-plat') === state.platform;
      t.classList.toggle('is-active', on);
      t.setAttribute('aria-selected', on ? 'true' : 'false');
    });
  }

  function layout() {
    var st = findState(state.platform, state.id);
    var w = state.platform === 'win' ? 1360 : 393;
    var h = state.platform === 'win' ? 860 : 852;
    var avail = el.stage.clientWidth - 40;
    var scale;
    if (state.zoom === 'native' || avail >= w) scale = 1; else scale = Math.max(0.3, avail / w);
    el.scaler.style.width = Math.round(w * scale) + 'px';
    el.scaler.style.height = Math.round(h * scale) + 'px';
    el.frame.style.width = w + 'px';
    el.frame.style.height = h + 'px';
    el.frame.style.transform = 'scale(' + scale + ')';
    el.stage.classList.toggle('is-native', state.zoom === 'native');
    el.fit.classList.toggle('is-on', state.zoom !== 'native');
    el.native.classList.toggle('is-on', state.zoom === 'native');
    void st;
  }

  function select(platform, id, opts) {
    opts = opts || {};
    state.platform = platform;
    state.id = id;
    var st = findState(platform, id);
    state.id = st.id;
    renderList();
    el.frame.innerHTML = L.renderFrame(platform, st.id);
    el.no.textContent = st.no;
    el.name.textContent = st.name;
    el.en.textContent = st.en;
    el.png.href = st.png;
    el.png.setAttribute('download', st.png.split('/').pop());
    el.info.innerHTML =
      '<div class="vw-info-card"><div class="vw-info-kicker">' + L.icon('eye', 12) + '这一屏在做什么</div><p class="vw-info-lead">' + st.lead + '</p><div class="vw-info-callouts">' +
      (st.callouts || []).map(function (c, i) { return '<span class="vw-callout"><i>' + (i + 1) + '</i>' + c + '</span>'; }).join('') +
      '</div></div><div class="vw-info-card"><div class="vw-info-kicker">' + L.icon('edit', 12) + '交互与规则</div><ol class="vw-notes" style="list-style:none">' +
      st.notes.map(function (n) { return '<li>' + n + '</li>'; }).join('') + '</ol></div>';
    if (!opts.silent) {
      try { history.replaceState(null, '', '#' + st.id); } catch (e) { /* file:// may restrict */ }
    }
    requestAnimationFrame(layout);
    if (opts.scroll) window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  function syncFromHash() {
    var id = (location.hash || '').replace('#', '');
    var platform = id.charAt(0) === 'a' ? 'android' : 'win';
    var list = S[platform] || [];
    var ok = list.some(function (s) { return s.id === id; });
    select(platform, ok ? id : 'w1', { silent: true });
  }

  el.tabs.forEach(function (t) {
    t.addEventListener('click', function () {
      var p = t.getAttribute('data-plat');
      select(p, p === 'win' ? 'w1' : 'a1');
    });
  });
  el.fit.addEventListener('click', function () { state.zoom = 'fit'; layout(); });
  el.native.addEventListener('click', function () { state.zoom = 'native'; layout(); });
  window.addEventListener('resize', function () { layout(); });
  window.addEventListener('hashchange', syncFromHash);
  document.addEventListener('keydown', function (e) {
    if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
    var list = S[state.platform];
    var i = list.findIndex(function (s) { return s.id === state.id; });
    var next = e.key === 'ArrowRight' ? (i + 1) % list.length : (i - 1 + list.length) % list.length;
    select(state.platform, list[next].id);
  });

  syncFromHash();
  window.addEventListener('load', layout);
})();
