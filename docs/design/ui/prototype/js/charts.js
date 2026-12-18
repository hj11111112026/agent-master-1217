/* ============================================================
   辰光 Agent 平台 — 原型图表脚本（纯 SVG，无外部依赖）
   支持：迷你走势线、面积趋势图、柱线组合图、环形图、柱状图
   ============================================================ */
(function () {
  'use strict';

  var CG = (window.CG = window.CG || {});
  var NS = 'http://www.w3.org/2000/svg';
  var FONT = '"Segoe UI","Inter","Microsoft YaHei",sans-serif';

  function parseList(str) {
    if (!str) return [];
    return str.split(',').map(function (s) { return parseFloat(s.trim()); });
  }
  function parseLabels(str) {
    if (!str) return [];
    return str.split(',').map(function (s) { return s.trim(); });
  }
  function fmt(v) {
    if (Math.abs(v) >= 1000000) return (v / 1000000).toFixed(2) + 'M';
    if (Math.abs(v) >= 1000) return (v / 1000).toFixed(Math.abs(v) >= 10000 ? 1 : 2) + 'k';
    return String(Math.round(v * 100) / 100);
  }
  function fmtDefault(v) {
    if (Math.abs(v) >= 1000) return Math.round(v).toLocaleString('en-US');
    return String(Math.round(v * 100) / 100);
  }

  /* ---------- 平滑曲线（Catmull-Rom → 三次贝塞尔） ---------- */
  function smoothPath(pts) {
    if (!pts.length) return '';
    if (pts.length === 1) return 'M' + pts[0][0] + ',' + pts[0][1];
    var d = 'M' + pts[0][0].toFixed(1) + ',' + pts[0][1].toFixed(1);
    for (var i = 0; i < pts.length - 1; i++) {
      var p0 = pts[i - 1] || pts[i];
      var p1 = pts[i];
      var p2 = pts[i + 1];
      var p3 = pts[i + 2] || p2;
      var c1x = p1[0] + (p2[0] - p0[0]) / 6;
      var c1y = p1[1] + (p2[1] - p0[1]) / 6;
      var c2x = p2[0] - (p3[0] - p1[0]) / 6;
      var c2y = p2[1] - (p3[1] - p1[1]) / 6;
      d += ' C' + c1x.toFixed(1) + ',' + c1y.toFixed(1) + ' ' + c2x.toFixed(1) + ',' + c2y.toFixed(1) + ' ' + p2[0].toFixed(1) + ',' + p2[1].toFixed(1);
    }
    return d;
  }

  /* ---------- 迷你走势线 ---------- */
  function renderSparks() {
    document.querySelectorAll('.spark[data-values]').forEach(function (el) {
      var vals = parseList(el.getAttribute('data-values'));
      var color = el.getAttribute('data-color') || '#3a8be0';
      var w = 84, h = 26, pad = 3;
      var min = Math.min.apply(null, vals), max = Math.max.apply(null, vals);
      if (max === min) max = min + 1;
      var pts = vals.map(function (v, i) {
        var x = pad + (i * (w - pad * 2)) / Math.max(vals.length - 1, 1);
        var y = h - pad - ((v - min) / (max - min)) * (h - pad * 2);
        return [x, y];
      });
      var line = smoothPath(pts);
      var area = line + ' L' + pts[pts.length - 1][0].toFixed(1) + ',' + h + ' L' + pts[0][0].toFixed(1) + ',' + h + ' Z';
      var gid = 'sg' + Math.random().toString(36).slice(2, 8);
      el.innerHTML =
        '<svg viewBox="0 0 ' + w + ' ' + h + '" width="84" height="26" preserveAspectRatio="none" aria-hidden="true">' +
        '<defs><linearGradient id="' + gid + '" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="' + color + '" stop-opacity="0.26"/><stop offset="1" stop-color="' + color + '" stop-opacity="0"/></linearGradient></defs>' +
        '<path d="' + area + '" fill="url(#' + gid + ')"/>' +
        '<path d="' + line + '" fill="none" stroke="' + color + '" stroke-width="1.8" stroke-linecap="round"/>' +
        '</svg>';
    });
  }

  /* ---------- 面积趋势图 ---------- */
  function renderTrend(el) {
    var labels = parseLabels(el.getAttribute('data-labels'));
    var values = parseList(el.getAttribute('data-values'));
    var alt = parseList(el.getAttribute('data-alt-values'));
    var active = el.getAttribute('data-active-series') === 'alt' ? 'alt' : 'main';
    var series = active === 'alt' && alt.length ? alt : values;
    var color = active === 'alt' ? '#1b5aa6' : '#2470c8';
    var W = 720, H = 236, L = 46, R = 14, T = 16, B = 30;
    var iw = W - L - R, ih = H - T - B;
    var max = Math.max.apply(null, series);
    var min = Math.min.apply(null, series);
    var padMax = max + (max - min) * 0.25;
    var padMin = Math.max(0, min - (max - min) * 0.35);
    if (padMax === padMin) padMax = padMin + 1;
    var pts = series.map(function (v, i) {
      var x = L + (i * iw) / Math.max(series.length - 1, 1);
      var y = T + ih - ((v - padMin) / (padMax - padMin)) * ih;
      return [x, y];
    });
    var line = smoothPath(pts);
    var area = line + ' L' + pts[pts.length - 1][0].toFixed(1) + ',' + (T + ih) + ' L' + pts[0][0].toFixed(1) + ',' + (T + ih) + ' Z';
    var gid = 'tg' + Math.random().toString(36).slice(2, 8);

    var svg = '<svg class="chart" viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="趋势图">';
    svg += '<defs><linearGradient id="' + gid + '" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="' + color + '" stop-opacity="0.22"/><stop offset="1" stop-color="' + color + '" stop-opacity="0.01"/></linearGradient></defs>';

    for (var g = 0; g <= 4; g++) {
      var gy = T + (ih * g) / 4;
      var gv = padMax - ((padMax - padMin) * g) / 4;
      svg += '<line x1="' + L + '" y1="' + gy.toFixed(1) + '" x2="' + (W - R) + '" y2="' + gy.toFixed(1) + '" stroke="#e3eaf3" stroke-width="1" stroke-dasharray="' + (g === 4 ? '0' : '3 4') + '"/>';
      svg += '<text x="' + (L - 8) + '" y="' + (gy + 4).toFixed(1) + '" text-anchor="end" font-family=' + JSON.stringify(FONT) + ' font-size="11" fill="#8a9bb0">' + fmt(gv) + '</text>';
    }
    svg += '<path d="' + area + '" fill="url(#' + gid + ')"/>';
    svg += '<path d="' + line + '" fill="none" stroke="' + color + '" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>';
    pts.forEach(function (p, i) {
      svg += '<circle cx="' + p[0].toFixed(1) + '" cy="' + p[1].toFixed(1) + '" r="3.6" fill="#fff" stroke="' + color + '" stroke-width="2"/>';
      if (labels[i]) {
        svg += '<text x="' + p[0].toFixed(1) + '" y="' + (H - 9) + '" text-anchor="middle" font-family=' + JSON.stringify(FONT) + ' font-size="11" fill="#8a9bb0">' + labels[i] + '</text>';
      }
    });
    svg += '</svg>';
    el.innerHTML = svg;
  }

  function renderAllTrends() {
    document.querySelectorAll('[data-chart="trend"]').forEach(renderTrend);
  }

  /* ---------- 柱线组合图 ---------- */
  function renderBarsLine(el) {
    var labels = parseLabels(el.getAttribute('data-labels'));
    var bars = parseList(el.getAttribute('data-bars'));
    var lineVals = parseList(el.getAttribute('data-line'));
    var W = 720, H = 250, L = 48, R = 48, T = 18, B = 32;
    var iw = W - L - R, ih = H - T - B;
    var barMax = Math.max.apply(null, bars) * 1.2;
    var lineMax = Math.max.apply(null, lineVals) * 1.15;
    var lineMin = Math.min.apply(null, lineVals) * 0.8;
    var n = bars.length;
    var slot = iw / n;
    var bw = Math.min(34, slot * 0.46);

    var svg = '<svg class="chart" viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="柱线组合图">';
    svg += '<defs><linearGradient id="bg-blue" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5a9fe6"/><stop offset="1" stop-color="#2470c8"/></linearGradient></defs>';
    for (var g = 0; g <= 4; g++) {
      var gy = T + (ih * g) / 4;
      svg += '<line x1="' + L + '" y1="' + gy.toFixed(1) + '" x2="' + (W - R) + '" y2="' + gy.toFixed(1) + '" stroke="#e3eaf3" stroke-width="1" stroke-dasharray="' + (g === 4 ? '0' : '3 4') + '"/>';
      svg += '<text x="' + (L - 8) + '" y="' + (gy + 4).toFixed(1) + '" text-anchor="end" font-family=' + JSON.stringify(FONT) + ' font-size="11" fill="#8a9bb0">' + fmt(barMax - (barMax * g) / 4) + '</text>';
      svg += '<text x="' + (W - R + 8) + '" y="' + (gy + 4).toFixed(1) + '" text-anchor="start" font-family=' + JSON.stringify(FONT) + ' font-size="11" fill="#8a9bb0">' + fmt(lineMax - ((lineMax - lineMin) * g) / 4) + '</text>';
    }
    bars.forEach(function (v, i) {
      var bh = (v / barMax) * ih;
      var x = L + slot * i + (slot - bw) / 2;
      var y = T + ih - bh;
      svg += '<rect x="' + x.toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + bw.toFixed(1) + '" height="' + Math.max(bh, 1).toFixed(1) + '" rx="4" fill="url(#bg-blue)" opacity="0.9"/>';
      if (labels[i]) {
        svg += '<text x="' + (L + slot * i + slot / 2).toFixed(1) + '" y="' + (H - 10) + '" text-anchor="middle" font-family=' + JSON.stringify(FONT) + ' font-size="11" fill="#8a9bb0">' + labels[i] + '</text>';
      }
    });
    if (lineVals.length) {
      var lpts = lineVals.map(function (v, i) {
        var x = L + slot * i + slot / 2;
        var y = T + ih - ((v - lineMin) / (lineMax - lineMin || 1)) * ih;
        return [x, y];
      });
      var lp = smoothPath(lpts);
      svg += '<path d="' + lp + '" fill="none" stroke="#0b2a52" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>';
      lpts.forEach(function (p) {
        svg += '<circle cx="' + p[0].toFixed(1) + '" cy="' + p[1].toFixed(1) + '" r="3.4" fill="#fff" stroke="#0b2a52" stroke-width="2"/>';
      });
    }
    svg += '</svg>';
    el.innerHTML = svg;
  }

  /* ---------- 环形图 ---------- */
  function renderDonut(el) {
    var values = parseList(el.getAttribute('data-values'));
    var colors = (el.getAttribute('data-colors') || '#2470c8,#6aabec,#9cc8f5,#c3ddfa').split(',');
    var center = el.getAttribute('data-center') || '';
    var caption = el.getAttribute('data-caption') || '';
    var total = values.reduce(function (a, b) { return a + b; }, 0) || 1;
    var r = 62, cx = 90, cy = 90, C = 2 * Math.PI * r;
    var offset = 0;
    var svg = '<svg class="chart" viewBox="0 0 180 180" role="img" aria-label="环形图" style="max-width:200px;margin:0 auto">';
    svg += '<circle cx="' + cx + '" cy="' + cy + '" r="' + r + '" fill="none" stroke="#eef5fe" stroke-width="24"/>';
    values.forEach(function (v, i) {
      var len = (v / total) * C;
      var dash = Math.max(len - 3, 1) + ' ' + (C - Math.max(len - 3, 1));
      svg += '<circle cx="' + cx + '" cy="' + cy + '" r="' + r + '" fill="none" stroke="' + colors[i % colors.length] + '" stroke-width="24" stroke-dasharray="' + dash + '" stroke-dashoffset="' + (-offset) + '" transform="rotate(-90 ' + cx + ' ' + cy + ')" stroke-linecap="butt"/>';
      offset += len;
    });
    svg += '<text x="' + cx + '" y="' + (cy - 2) + '" text-anchor="middle" font-family=' + JSON.stringify(FONT) + ' font-size="19" font-weight="700" fill="#0f2038">' + center + '</text>';
    svg += '<text x="' + cx + '" y="' + (cy + 17) + '" text-anchor="middle" font-family=' + JSON.stringify(FONT) + ' font-size="11" fill="#6b7c93">' + caption + '</text>';
    svg += '</svg>';
    el.innerHTML = svg;
  }

  /* ---------- 单序列柱状图 ---------- */
  function renderBars(el) {
    var labels = parseLabels(el.getAttribute('data-labels'));
    var values = parseList(el.getAttribute('data-values'));
    var unit = el.getAttribute('data-unit') || '';
    var W = 720, H = 220, L = 44, R = 14, T = 18, B = 30;
    var iw = W - L - R, ih = H - T - B;
    var max = Math.max.apply(null, values) * 1.18;
    var n = values.length, slot = iw / n, bw = Math.min(40, slot * 0.48);
    var svg = '<svg class="chart" viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="柱状图">';
    svg += '<defs><linearGradient id="bg-bar" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#7db8f0"/><stop offset="1" stop-color="#2470c8"/></linearGradient></defs>';
    for (var g = 0; g <= 4; g++) {
      var gy = T + (ih * g) / 4;
      svg += '<line x1="' + L + '" y1="' + gy.toFixed(1) + '" x2="' + (W - R) + '" y2="' + gy.toFixed(1) + '" stroke="#e3eaf3" stroke-width="1" stroke-dasharray="' + (g === 4 ? '0' : '3 4') + '"/>';
      svg += '<text x="' + (L - 8) + '" y="' + (gy + 4).toFixed(1) + '" text-anchor="end" font-family=' + JSON.stringify(FONT) + ' font-size="11" fill="#8a9bb0">' + fmt(max * (4 - g) / 4) + '</text>';
    }
    values.forEach(function (v, i) {
      var bh = (v / max) * ih;
      var x = L + slot * i + (slot - bw) / 2;
      var y = T + ih - bh;
      svg += '<rect x="' + x.toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + bw.toFixed(1) + '" height="' + Math.max(bh, 1).toFixed(1) + '" rx="4" fill="url(#bg-bar)" opacity="' + (i === values.length - 1 ? '1' : '0.82') + '"/>';
      if (labels[i]) {
        svg += '<text x="' + (L + slot * i + slot / 2).toFixed(1) + '" y="' + (H - 10) + '" text-anchor="middle" font-family=' + JSON.stringify(FONT) + ' font-size="11" fill="#8a9bb0">' + labels[i] + '</text>';
      }
      if (unit === 'top' && i === values.length - 1) {
        svg += '<text x="' + (L + slot * i + slot / 2).toFixed(1) + '" y="' + (y - 7).toFixed(1) + '" text-anchor="middle" font-family=' + JSON.stringify(FONT) + ' font-size="11" font-weight="600" fill="#1b5aa6">' + fmtDefault(v) + '</text>';
      }
    });
    svg += '</svg>';
    el.innerHTML = svg;
  }

  function renderCharts() {
    document.querySelectorAll('[data-chart="bars-line"]').forEach(renderBarsLine);
    document.querySelectorAll('[data-chart="donut"]').forEach(renderDonut);
    document.querySelectorAll('[data-chart="bars"]').forEach(renderBars);
    renderAllTrends();
    renderSparks();
  }

  /* ---------- 趋势图序列切换 ---------- */
  document.addEventListener('click', function (e) {
    var btn = e.target.closest('[data-trend-toggle]');
    if (!btn) return;
    var scope = btn.closest('[data-trend-scope]') || document;
    var chart = scope.querySelector('[data-chart="trend"]');
    if (!chart) return;
    var series = btn.getAttribute('data-trend-toggle');
    chart.setAttribute('data-active-series', series === 'alt' ? 'alt' : 'main');
    scope.querySelectorAll('[data-trend-toggle]').forEach(function (b) {
      b.classList.toggle('on', b === btn);
    });
    renderTrend(chart);
  });

  document.addEventListener('DOMContentLoaded', renderCharts);
  CG.renderCharts = renderCharts;
})();
