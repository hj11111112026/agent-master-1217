/* ============================================================
   辰光 Agent 平台 — 原型通用脚本
   负责：图标、侧边栏/顶栏骨架、提示、弹窗、标签页、表格筛选
   ============================================================ */
(function () {
  'use strict';

  var CG = (window.CG = window.CG || {});

  /* ---------- 内联图标（lucide 风格线性图标） ---------- */
  var ICONS = {
    dashboard: '<rect x="3" y="3" width="7" height="9" rx="1.6"/><rect x="14" y="3" width="7" height="5" rx="1.6"/><rect x="14" y="12" width="7" height="9" rx="1.6"/><rect x="3" y="16" width="7" height="5" rx="1.6"/>',
    bot: '<rect x="4" y="8" width="16" height="12" rx="3"/><path d="M12 8V4"/><circle cx="12" cy="3" r="1"/><path d="M9 13h.01M15 13h.01"/><path d="M9.5 16.5c1.5 1 3.5 1 5 0"/>',
    cpu: '<rect x="6" y="6" width="12" height="12" rx="2"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/><rect x="9.5" y="9.5" width="5" height="5" rx="1"/>',
    file: '<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/><path d="M9 13h6M9 17h4"/>',
    database: '<ellipse cx="12" cy="5" rx="8" ry="3"/><path d="M4 5v6c0 1.7 3.6 3 8 3s8-1.3 8-3V5"/><path d="M4 11v6c0 1.7 3.6 3 8 3s8-1.3 8-3v-6"/>',
    wrench: '<path d="M14.7 6.3a4 4 0 0 0-5.4 5.4L4 17l3 3 5.3-5.3a4 4 0 0 0 5.4-5.4l-2.6 2.6-2.4-.6-.6-2.4z"/>',
    message: '<path d="M21 11.5a8.4 8.4 0 0 1-8.5 8.4c-1.4 0-2.8-.3-4-.9L3 20l1.1-4.9A8.4 8.4 0 1 1 21 11.5z"/><path d="M8 11h8M8 15h5"/>',
    chart: '<path d="M4 20V10M9 20V4M14 20v-7M19 20v-4"/><path d="M2 20h20"/>',
    settings: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.9l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.9-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.9.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.9 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.9l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.9.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.9-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.9V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>',
    users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>',
    shield: '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/>',
    shieldAlert: '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="M12 8v4"/><path d="M12 16h.01"/>',
    key: '<circle cx="7.5" cy="15.5" r="4.5"/><path d="M10.7 12.3 21 2M16 7l3 3M18.5 4.5l2 2"/>',
    scroll: '<path d="M8 21h11a2 2 0 0 0 2-2V5a2 2 0 0 0-2-2H8a2 2 0 0 0-2 2v14a2 2 0 0 1-2 2z"/><path d="M6 17h14"/><path d="M10 8h6M10 12h6"/>',
    bell: '<path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9"/><path d="M13.7 21a2 2 0 0 1-3.4 0"/>',
    sliders: '<path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3"/><path d="M1 14h6M9 8h6M17 16h6"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    search: '<circle cx="11" cy="11" r="7"/><path d="m21 21-4.3-4.3"/>',
    chevronRight: '<path d="m9 18 6-6-6-6"/>',
    chevronDown: '<path d="m6 9 6 6 6-6"/>',
    chevronLeft: '<path d="m15 18-6-6 6-6"/>',
    more: '<circle cx="5" cy="12" r="1"/><circle cx="12" cy="12" r="1"/><circle cx="19" cy="12" r="1"/>',
    refresh: '<path d="M21 12a9 9 0 1 1-2.6-6.4"/><path d="M21 3v6h-6"/>',
    upload: '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m17 8-5-5-5 5"/><path d="M12 3v12"/>',
    download: '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><path d="m7 10 5 5 5-5"/><path d="M12 15V3"/>',
    play: '<path d="m7 4 13 8-13 8z"/>',
    pause: '<rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/>',
    check: '<path d="m20 6-11 11-5-5"/>',
    x: '<path d="M18 6 6 18M6 6l12 12"/>',
    alert: '<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z"/><path d="M12 9v4"/><path d="M12 17h.01"/>',
    info: '<circle cx="12" cy="12" r="10"/><path d="M12 16v-4M12 8h.01"/>',
    logout: '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5"/><path d="M21 12H9"/>',
    user: '<path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>',
    arrowLeft: '<path d="M19 12H5M12 19l-7-7 7-7"/>',
    arrowRight: '<path d="M5 12h14M12 5l7 7-7 7"/>',
    copy: '<rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>',
    calendar: '<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>',
    clock: '<circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/>',
    zap: '<path d="M13 2 3 14h9l-1 8 10-12h-9z"/>',
    activity: '<path d="M22 12h-4l-3 9L9 3l-3 9H2"/>',
    sparkles: '<path d="m12 3 1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z"/><path d="M19 15l.9 2.1L22 18l-2.1.9L19 21l-.9-2.1L16 18l2.1-.9z"/>',
    trash: '<path d="M3 6h18M8 6V4a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v2M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6M10 11v6M14 11v6"/>',
    edit: '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z"/>',
    eye: '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>',
    external: '<path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/><path d="M15 3h6v6"/><path d="M10 14 21 3"/>',
    checkCircle: '<circle cx="12" cy="12" r="10"/><path d="m8 12 3 3 5-6"/>',
    lock: '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
    globe: '<circle cx="12" cy="12" r="10"/><path d="M2 12h20M12 2a15 15 0 0 1 0 20 15 15 0 0 1 0-20z"/>',
    mail: '<rect x="2" y="4" width="20" height="16" rx="2"/><path d="m22 7-10 6L2 7"/>',
    flask: '<path d="M9 3h6M10 3v6L4 20a2 2 0 0 0 1.8 2h12.4A2 2 0 0 0 20 20L14 9V3"/><path d="M7.5 15h9"/>',
    terminal: '<path d="m4 17 6-6-6-6M12 19h8"/>',
    server: '<rect x="2" y="3" width="20" height="7" rx="2"/><rect x="2" y="14" width="20" height="7" rx="2"/><path d="M6 6.5h.01M6 17.5h.01"/>',
    layers: '<path d="m12 2 10 5-10 5L2 7z"/><path d="m2 12 10 5 10-5"/><path d="m2 17 10 5 10-5"/>',
    filter: '<path d="M22 3H2l8 9.5V19l4 2v-8.5z"/>',
    star: '<path d="m12 2 3.1 6.3 6.9 1-5 4.9 1.2 6.8L12 17.8 5.8 21l1.2-6.8-5-4.9 6.9-1z"/>',
    gauge: '<path d="M12 14l4-4"/><path d="M3.3 19a10 10 0 1 1 17.4 0"/>',
    wallet: '<path d="M21 12V7a2 2 0 0 0-2-2H5a2 2 0 0 0 0 4h16a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5"/><path d="M16 12h.01"/>',
    folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
    link: '<path d="M10 13a5 5 0 0 0 7 0l3-3a5 5 0 0 0-7-7l-1.5 1.5"/><path d="M14 11a5 5 0 0 0-7 0l-3 3a5 5 0 0 0 7 7l1.5-1.5"/>',
    home: '<path d="m3 10 9-7 9 7v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><path d="M9 22V12h6v10"/>',
    tag: '<path d="M20.6 13.4 12 22l-9-9 8.6-8.6a2 2 0 0 1 1.4-.6H20a2 2 0 0 1 2 2v6.2a2 2 0 0 1-.6 1.4z"/><circle cx="16" cy="8" r="1"/>',
    square: '<rect x="3" y="3" width="18" height="18" rx="3"/>',
    clockFast: '<path d="M12 2v3M12 19v3M2 12h3M19 12h3"/><circle cx="12" cy="12" r="5"/><path d="M12 9.5V12l1.8 1"/>',
    menu: '<path d="M4 6h16M4 12h16M4 18h16"/>',
    send: '<path d="m22 2-7 20-4-9-9-4z"/><path d="M22 2 11 13"/>',
    botSmall: '<rect x="5" y="8" width="14" height="11" rx="3"/><path d="M12 8V5"/><circle cx="12" cy="4" r="1"/><path d="M9 13h.01M15 13h.01"/>'
  };

  CG.icon = function (name, cls) {
    var body = ICONS[name] || ICONS.info;
    return '<svg class="' + (cls || '') + '" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + body + '</svg>';
  };

  function hydrateIcons(root) {
    (root || document).querySelectorAll('i[data-icon]').forEach(function (el) {
      var span = document.createElement('span');
      span.innerHTML = CG.icon(el.getAttribute('data-icon'), el.className || '');
      var svg = span.firstChild;
      svg.setAttribute('style', el.getAttribute('style') || 'display:inline-flex;width:16px;height:16px');
      el.replaceWith(svg);
    });
  }
  CG.hydrateIcons = hydrateIcons;

  /* ---------- 导航配置 ---------- */
  var NAV_PLATFORM = [
    { key: 'dashboard', label: '工作台', href: 'dashboard.html', icon: 'dashboard' },
    { key: 'agents', label: 'Agent 管理', href: 'agents.html', icon: 'bot' },
    { key: 'models', label: '模型管理', href: 'models.html', icon: 'cpu' },
    { key: 'prompts', label: 'Prompt 管理', href: 'prompts.html', icon: 'file' },
    { key: 'knowledge', label: '知识库', href: 'knowledge.html', icon: 'database' },
    { key: 'tools', label: '工具管理', href: 'tools.html', icon: 'wrench' },
    { key: 'conversations', label: '对话日志', href: 'conversations.html', icon: 'message' },
    { key: 'analytics', label: '数据统计', href: 'analytics.html', icon: 'chart' }
  ];

  var NAV_SYSTEM = [
    { key: 'system-users', label: '用户管理', href: 'system-users.html', icon: 'users' },
    { key: 'system-roles', label: '角色管理', href: 'system-roles.html', icon: 'shield' },
    { key: 'system-permissions', label: '权限管理', href: 'system-permissions.html', icon: 'key' },
    { key: 'system-apikeys', label: 'API 密钥', href: 'system-apikeys.html', icon: 'terminal' },
    { key: 'system-audit', label: '审计日志', href: 'system-audit.html', icon: 'scroll' },
    { key: 'system-alerts', label: '告警规则', href: 'system-alerts.html', icon: 'bell' },
    { key: 'system-settings', label: '系统配置', href: 'system-settings.html', icon: 'sliders' }
  ];

  var ACTIVE_MAP = {
    'agent-detail': 'agents',
    'knowledge-detail': 'knowledge',
    'conversation-detail': 'conversations',
    'providers': 'models',
    'profile': ''
  };

  CG.ROLE_PROFILES = {
    admin: { name: '系统管理员', account: 'admin', roleLabel: '管理员 · 45 个权限码', avatar: '管' },
    operator: { name: '张三', account: 'operator', roleLabel: '运营人员 · 32 个权限码', avatar: '张' }
  };

  CG.currentRole = function () {
    var bodyRole = document.body.getAttribute('data-role');
    if (bodyRole) return bodyRole;
    try {
      return localStorage.getItem('cg_role') || 'admin';
    } catch (e) {
      return 'admin';
    }
  };

  /* ---------- 侧边栏 ---------- */
  function renderSidebar() {
    var el = document.getElementById('sidebar');
    if (!el) return;
    var page = document.body.getAttribute('data-page') || '';
    var activeKey = ACTIVE_MAP[page] || page;
    var role = CG.currentRole();
    var profile = CG.ROLE_PROFILES[role] || CG.ROLE_PROFILES.admin;

    var html = '';
    html += '<div class="brand">' +
      '<span class="brand-mark">' + CG.icon('sparkles') + '</span>' +
      '<span class="brand-name">辰光<em>Agent</em></span>' +
      '<span class="brand-tag">V4</span>' +
      '</div>';

    html += '<nav class="side-nav" aria-label="主导航">';
    html += '<div class="nav-group-title">平台功能</div>';
    NAV_PLATFORM.forEach(function (item) {
      html += '<a class="nav-item' + (item.key === activeKey ? ' active' : '') + '" href="' + item.href + '"' + (item.key === activeKey ? ' aria-current="page"' : '') + '>' + CG.icon(item.icon) + '<span>' + item.label + '</span></a>';
    });

    if (role !== 'operator') {
      var sysOpen = NAV_SYSTEM.some(function (i) { return i.key === activeKey; });
      html += '<div class="nav-group-title">系统设置</div>';
      html += '<div class="nav-group" id="system-group">';
      html += '<button class="nav-item nav-group-toggle" type="button" aria-expanded="' + (sysOpen ? 'true' : 'false') + '" data-toggle-group="system-sub">' + CG.icon('settings') + '<span>系统管理</span>' + CG.icon('chevronDown', 'chev') + '</button>';
      html += '<div class="nav-sub" id="system-sub"' + (sysOpen ? '' : ' hidden') + '>';
      NAV_SYSTEM.forEach(function (item) {
        html += '<a class="nav-item' + (item.key === activeKey ? ' active' : '') + '" href="' + item.href + '"' + (item.key === activeKey ? ' aria-current="page"' : '') + '>' + CG.icon(item.icon) + '<span>' + item.label + '</span></a>';
      });
      html += '</div></div>';
    }

    html += '</nav>';
    html += '<div class="side-foot">' +
      '<span class="avatar">' + profile.avatar + '</span>' +
      '<div style="min-width:0">' +
      '<div class="side-user-name">' + profile.name + '</div>' +
      '<div class="side-user-role">' + (role === 'operator' ? '运营人员' : '管理员') + '</div>' +
      '</div>' +
      '<a class="icon-btn" href="login.html" data-logout title="退出登录" style="margin-left:auto;color:#7f9ab9;width:30px;height:30px" aria-label="退出登录">' + CG.icon('logout') + '</a>' +
      '</div>';

    el.innerHTML = html;

    var toggle = el.querySelector('[data-toggle-group]');
    if (toggle) {
      toggle.addEventListener('click', function () {
        var sub = document.getElementById(toggle.getAttribute('data-toggle-group'));
        if (!sub) return;
        var open = toggle.getAttribute('aria-expanded') === 'true';
        toggle.setAttribute('aria-expanded', open ? 'false' : 'true');
        sub.hidden = open;
      });
    }
    var logout = el.querySelector('[data-logout]');
    if (logout) {
      logout.addEventListener('click', function () {
        try { localStorage.removeItem('cg_role'); } catch (e) {}
      });
    }
  }

  /* ---------- 顶栏 ---------- */
  function renderTopbar() {
    var el = document.getElementById('topbar');
    if (!el) return;
    var crumb = document.body.getAttribute('data-crumb') || '工作台';
    var parent = document.body.getAttribute('data-crumb-parent');
    var parentHref = document.body.getAttribute('data-crumb-parent-href') || '#';
    var role = CG.currentRole();
    var profile = CG.ROLE_PROFILES[role] || CG.ROLE_PROFILES.admin;

    var crumbs = '<a href="dashboard.html">首页</a>';
    if (parent) {
      crumbs += '<span class="sep">' + CG.icon('chevronRight') + '</span><a href="' + parentHref + '">' + parent + '</a>';
    }
    crumbs += '<span class="sep">' + CG.icon('chevronRight') + '</span><span class="here">' + crumb + '</span>';

    el.innerHTML =
      '<nav class="crumbs" aria-label="面包屑">' + crumbs + '</nav>' +
      '<div class="topbar-right">' +
      '<button class="global-search" type="button" data-toast="全局搜索：输入 Agent、模型或知识库名称" aria-label="全局搜索">' + CG.icon('search') + '<span>搜索 Agent、模型…</span><kbd>⌘K</kbd></button>' +
      '<span class="badge ok no-dot" style="background:var(--ok-bg);color:var(--ok-ink)" title="平台运行状态"><span style="width:6px;height:6px;border-radius:50%;background:currentColor;display:inline-block"></span>服务运行正常</span>' +
      '<button class="icon-btn" type="button" data-toast="暂无新的未读通知" aria-label="通知">' + CG.icon('bell') + '<span class="dot"></span></button>' +
      '<a class="user-chip" href="profile.html" aria-label="个人信息" style="display:flex;align-items:center;gap:8px;padding:3px 8px 3px 3px;border:1px solid var(--line);border-radius:20px;background:#fff">' +
      '<span class="avatar sm">' + profile.avatar + '</span>' +
      '<span style="font-size:12.5px;font-weight:600;color:var(--ink)">' + profile.name + '</span>' +
      '</a>' +
      '</div>';
  }

  /* ---------- Toast ---------- */
  CG.toast = function (message, type, duration) {
    var root = document.getElementById('toast-root');
    if (!root) {
      root = document.createElement('div');
      root.id = 'toast-root';
      document.body.appendChild(root);
    }
    root.className = 'toast-root';
    root.style.cssText = 'position:fixed;right:22px;top:18px;z-index:80;display:flex;flex-direction:column;gap:8px;align-items:flex-end';
    var iconName = type === 'warn' ? 'alert' : type === 'bad' ? 'alert' : type === 'ok' ? 'checkCircle' : 'info';
    var node = document.createElement('div');
    node.className = 'toast ' + (type || 'info');
    node.setAttribute('role', 'status');
    node.innerHTML = CG.icon(iconName) + '<span>' + message + '</span>';
    root.appendChild(node);
    setTimeout(function () {
      node.style.opacity = '0';
      node.style.transition = 'opacity .25s';
      setTimeout(function () { node.remove(); }, 260);
    }, duration || 2600);
  };

  /* ---------- 弹窗 ---------- */
  CG.openDialog = function (id) {
    var d = document.getElementById(id);
    if (d) d.hidden = false;
  };
  CG.closeDialog = function (id) {
    var d = document.getElementById(id);
    if (d) d.hidden = true;
  };

  /* ---------- 标签页 ---------- */
  function initTabs() {
    document.querySelectorAll('[data-tabs]').forEach(function (scope) {
      var tabs = scope.querySelectorAll('[data-tab]');
      var panels = scope.querySelectorAll('[data-panel]');
      tabs.forEach(function (tab) {
        tab.addEventListener('click', function () {
          var key = tab.getAttribute('data-tab');
          tabs.forEach(function (t) { t.classList.toggle('active', t === tab); });
          panels.forEach(function (p) { p.hidden = p.getAttribute('data-panel') !== key; });
        });
      });
    });
  }

  /* ---------- 表格筛选 + 搜索 ---------- */
  function initListFilters() {
    document.querySelectorAll('[data-list]').forEach(function (scope) {
      var rows = Array.prototype.slice.call(scope.querySelectorAll('table [data-row]'));
      var emptyRow = scope.querySelector('[data-empty-row]');
      var filterBtns = scope.querySelectorAll('[data-filter]');
      var searchInput = scope.querySelector('[data-search]');
      var countEls = scope.querySelectorAll('[data-visible-count]');
      var currentFilter = 'all';

      function apply() {
        var q = (searchInput ? searchInput.value : '').trim().toLowerCase();
        var visible = 0;
        rows.forEach(function (row) {
          var status = row.getAttribute('data-status') || '';
          var text = row.textContent.toLowerCase();
          var ok = (currentFilter === 'all' || status === currentFilter) && (!q || text.indexOf(q) !== -1);
          row.hidden = !ok;
          if (ok) visible++;
        });
        if (emptyRow) emptyRow.hidden = visible > 0;
        if (countEls.length) countEls.forEach(function (n) { n.textContent = visible; });
      }

      filterBtns.forEach(function (btn) {
        btn.addEventListener('click', function () {
          currentFilter = btn.getAttribute('data-filter') || 'all';
          filterBtns.forEach(function (b) { b.classList.toggle('active', b === btn); });
          apply();
        });
      });
      if (searchInput) searchInput.addEventListener('input', apply);
      apply();
    });
  }

  /* ---------- 角色面板切换（角色管理页） ---------- */
  function initRoleSwitch() {
    document.querySelectorAll('[data-role-switch]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var role = btn.getAttribute('data-role-switch');
        document.querySelectorAll('[data-role-switch]').forEach(function (b) { b.classList.toggle('on', b === btn); });
        document.querySelectorAll('[data-role-panel]').forEach(function (p) {
          p.hidden = p.getAttribute('data-role-panel') !== role;
        });
      });
    });
  }

  /* ---------- 登录页 ---------- */
  function initLogin() {
    var form = document.getElementById('loginForm');
    if (!form) return;
    var captchaEl = document.getElementById('captchaBox');
    var captchaInput = document.getElementById('captchaInput');
    var usernameInput = document.getElementById('username');
    var passwordInput = document.getElementById('password');
    var submitBtn = document.getElementById('loginSubmit');
    var chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

    function genCaptcha() {
      var code = '';
      for (var i = 0; i < 4; i++) code += chars.charAt(Math.floor(Math.random() * chars.length));
      if (captchaEl) captchaEl.textContent = code;
      if (captchaInput) captchaInput.value = code;
      return code;
    }
    genCaptcha();
    if (captchaEl) captchaEl.addEventListener('click', genCaptcha);
    var refreshBtn = document.getElementById('captchaRefresh');
    if (refreshBtn) refreshBtn.addEventListener('click', genCaptcha);

    document.querySelectorAll('[data-fill-account]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var acc = btn.getAttribute('data-fill-account');
        if (usernameInput) usernameInput.value = acc;
        if (passwordInput) passwordInput.value = '123456';
      });
    });

    form.addEventListener('submit', function (e) {
      e.preventDefault();
      var name = (usernameInput ? usernameInput.value : '').trim();
      var pwd = (passwordInput ? passwordInput.value : '').trim();
      if (!name || !pwd) {
        CG.toast('请输入用户名和密码', 'warn');
        return;
      }
      var role = name.toLowerCase() === 'admin' ? 'admin' : 'operator';
      try { localStorage.setItem('cg_role', role); } catch (err) {}
      if (submitBtn) {
        submitBtn.disabled = true;
        submitBtn.textContent = '登录中…';
      }
      setTimeout(function () {
        window.location.href = 'dashboard.html';
      }, 480);
    });
  }

  /* ---------- 全局委托 ---------- */
  function initDelegates() {
    document.addEventListener('click', function (e) {
      var toastEl = e.target.closest('[data-toast]');
      if (toastEl) {
        var msg = toastEl.getAttribute('data-toast');
        var type = toastEl.getAttribute('data-toast-type') || 'info';
        CG.toast(msg, type);
      }
      var openEl = e.target.closest('[data-open]');
      if (openEl) {
        e.preventDefault();
        CG.openDialog(openEl.getAttribute('data-open'));
      }
      var closeEl = e.target.closest('[data-close]');
      if (closeEl) {
        var backdrop = closeEl.closest('.dialog-backdrop');
        if (backdrop) backdrop.hidden = true;
      }
      if (e.target.classList && e.target.classList.contains('dialog-backdrop')) {
        e.target.hidden = true;
      }
      var row = e.target.closest('tr[data-href]');
      if (row && !e.target.closest('a, button, input, select, label')) {
        window.location.href = row.getAttribute('data-href');
      }
    });
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape') {
        document.querySelectorAll('.dialog-backdrop').forEach(function (d) { d.hidden = true; });
      }
    });
  }

  /* ---------- 启动 ---------- */
  document.addEventListener('DOMContentLoaded', function () {
    var layout = document.body.getAttribute('data-layout');
    if (layout !== 'blank') {
      renderSidebar();
      renderTopbar();
    }
    hydrateIcons(document);
    initTabs();
    initListFilters();
    initRoleSwitch();
    initLogin();
    initDelegates();
  });
})();
