# 辰光 Agent · UI 原型设计说明（v4）

> 本文件描述 `docs/design/ui/prototype/` 这套静态可交互原型的**实际**设计系统与交互约定。
> 所有色值、字号、尺寸均与 `prototype/css/app.css` 的 `:root` 定义一致，是当前唯一真相。
> 早期草案中的配色（深蓝灰 `#2C3E50` / 暖金 `#EFA47F` / 薄荷绿 `#1ABC9C`）已全部废弃，请勿沿用。

---

## 1. 定位与约束

| 项 | 约定 |
|----|------|
| 用途 | 在真实前端开发前确认视觉方向、信息架构与交互密度 |
| 技术 | 原生 HTML + CSS + JavaScript，**零构建、零外部依赖** |
| 运行 | 双击 `prototype/index.html` 即可，也可 `file://` 直接打开 |
| 图表 | 全部为手写 SVG（`js/charts.js`），无任何图表库/字体 CDN |
| 视口 | 1440 × 900 @2x（截图 2880 × 1800） |
| 数据 | **全部为占位演示数据**，不保证数值自洽，不可作为业务口径依据 |

> 离线自足是硬性要求：全站不得出现 `<script src="http…">`、`<link href="http…">`、`@import url(http…)` 或 Google Fonts。新增页面时请保持这一约束。

---

## 2. 设计令牌

主题：**商用科技 · 晨光淡蓝**。深海军蓝打底，冰蓝作画布，天蓝作强调。

### 2.1 品牌色阶（晨光蓝）

| 令牌 | 值 | 用途 |
|------|-----|------|
| `--blue-900` | `#0b2a52` | 最深，强调文字 |
| `--blue-800` | `#10407a` | 深色块 |
| `--blue-700` | `#1b5aa6` | 次级强调、信息文字 |
| `--blue-600` | `#2470c8` | **主色**：主按钮、激活态、链接 |
| `--blue-500` | `#3a8be0` | 悬停态 |
| `--blue-400` | `#6aabec` | **天蓝**：图表主序列 |
| `--blue-300` | `#9cc8f5` | 装饰弧线 |
| `--blue-200` | `#c3ddfa` | 浅底 |
| `--blue-100` | `#dcecfd` | 徽标底 |
| `--blue-50` | `#eef5fe` | 极浅底 |

### 2.2 画布与墨色

| 令牌 | 值 | 用途 |
|------|-----|------|
| `--canvas` | `#f2f6fb` | 页面底色（冰蓝） |
| `--surface` | `#ffffff` | 卡片/面板 |
| `--surface-2` | `#f8fafd` | 次级面板、表头 |
| `--line` | `#e3eaf3` | 常规分隔线 |
| `--line-strong` | `#cfdae8` | 强分隔线、输入框边框 |
| `--ink` | `#0f2038` | 主文字 |
| `--ink-2` | `#3a4c63` | 次级文字 |
| `--muted` | `#6b7c93` | 弱化说明文字 |
| `--faint` | `#9aa9bd` | 占位符、禁用态 |

### 2.3 侧边栏

| 令牌 | 值 |
|------|-----|
| `--side` | `#0c1e3a`（深海军蓝，与 `index.html` 令牌块的「侧栏」色一致） |
| `--side-2` | `#10284a` |
| `--side-line` | `#1c3760` |
| `--side-text` | `#a9bbd4` |
| `--side-dim` | `#5f7899` |

### 2.4 语义色

**设计约束：状态语义不使用红/粉**，异常态用砖橙而非正红，以保证深海军蓝基调下的整体克制感。

| 语义 | 主色 | 底色 | 文字 |
|------|------|------|------|
| 成功 | `#0d9b74` | `#e1f5ee` | `#096350` |
| 警告 | `#c9821a` | `#fdf0d8` | `#855110` |
| 异常 | `#c4522a` | `#fdeadf` | `#8a3512` |

另有中性 `--slate-bg: #edf1f7` / `--slate-ink: #52627a` 用于「自定义」「停用」等无倾向标签。

### 2.5 圆角、阴影与骨架尺寸

| 令牌 | 值 |
|------|-----|
| `--radius` / `--radius-sm` / `--radius-lg` | `10px` / `6px` / `14px` |
| `--shadow-sm` | `0 1px 2px rgba(16,40,74,.06)` |
| `--shadow-md` | `0 6px 18px rgba(16,40,74,.08)` |
| `--shadow-lg` | `0 18px 48px rgba(16,40,74,.14)` |
| `--side-w` | `236px`（侧边栏宽度） |
| `--top-h` | `56px`（顶栏高度） |

---

## 3. 字体与排版

| 令牌 | 字体栈 | 用途 |
|------|--------|------|
| `--font` | `"Source Han Sans SC", "Noto Sans SC", "Microsoft YaHei", "Segoe UI", system-ui, -apple-system, sans-serif` | 正文与标题（中文优先思源黑体） |
| `--font-num` | `"Segoe UI", "Inter", "Helvetica Neue", Arial, sans-serif` | 数字、指标 |
| `--font-mono` | `"Cascadia Code", "JetBrains Mono", Consolas, "Courier New", monospace` | 权限码、密钥、IP、ID |

- 基础字号 `14px`，行高 `1.6`
- 页面标题 `.page-title` 为 `22px`
- 全部字体走系统本地字体栈，**不加载任何 Web Font**

> 说明：早期草案里的 Inter + Playfair Display 组合已废弃。原型不引入衬线字体。

---

## 4. 版式

- 桌面优先，固定 `236px` 侧边栏 + 自适应主区，顶栏 `56px`。
- 主区内容以卡片（`.card` / `.panel`）承载，卡片内边距统一，卡片间距按 8px 栅格取值。
- 列表页统一结构：页头（标题 + 操作按钮）→ 统计条（可选）→ 工具条（筛选标签 + 搜索）→ 数据表/卡片网格。
- 详情页统一结构：页头 + 面包屑 → 指标卡 → 标签页 → 内容面板。
- 响应式未做精细适配，窄屏下允许横向滚动；这是有意的取舍，本原型只服务于桌面评审。

---

## 5. 组件约定

| 组件 | 类名 | 说明 |
|------|------|------|
| 卡片 | `.card` | 白底 + `--shadow-sm` + `--radius` |
| 面板 | `.panel` | 带 `panel-head` / `panel-body` 的区块容器 |
| 按钮 | `.btn`、`.btn-primary`、`.btn-ghost`、`.btn-sm` | 主操作 / 次操作 / 行内操作 |
| 状态标签 | `.badge`（含 `.slate`、`.no-dot`） | 语义色底 + 圆点 |
| 权限标签 | `.pill` / `.pill.off` | 启用 / 未启用；用于权限矩阵 |
| 标签页 | `.tabs` / `.tab` / `.tab.active` | 同时用于筛选标签（`data-filter`） |
| 图标 | `<i data-icon="name">` | 由 `app.js` 运行时注入 SVG，避免在 HTML 里重复内联 |
| 表格 | `.data-table` | 表头吸顶；行尾操作按需显示 |
| 弹窗 / 提示 | `#toast-root` + `data-toast` | 见 §7 |

---

## 6. 页面清单（22 页 + 1 总览）

| 分组 | 页数 | 页面 |
|------|:---:|------|
| 入口与工作台 | 2 | `login` · `dashboard` |
| 业务模块 | 8 | `agents` · `agent-detail` · `models` · `providers` · `prompts` · `knowledge` · `knowledge-detail` · `tools` |
| 对话与统计 | 3 | `conversations` · `conversation-detail` · `analytics` |
| 系统管理与 RBAC | 9 | `system-users` · `system-roles` · `system-permissions` · `system-apikeys` · `system-audit` · `system-alerts` · `system-settings` · `profile` · `forbidden` |
| 总览（导航入口，不计入 22） | — | `index.html` |

`index.html` 是原型总览页：上半部展示设计令牌与交互约定，下半部是 22 张缩略图卡片，缩略图取自 `../screenshots/`。

---

## 7. 交互实现（`js/app.js`）

全部为**原型级演示行为**，不涉及真实请求。核心函数：

| 函数 | 作用 |
|------|------|
| `hydrateIcons` | 扫描 `i[data-icon]` 并注入 SVG |
| `renderSidebar` | 按当前角色渲染侧边栏（**operator 不渲染「系统设置」分组**） |
| `renderTopbar` | 渲染顶栏用户信息与角色徽标 |
| `initTabs` | 标签页切换 |
| `initListFilters` | `data-filter` 筛选标签 + `data-search` 关键字即时过滤 |
| `initRoleSwitch` | 角色矩阵页切换 admin / operator / auditor 权限面板 |
| `initLogin` | 登录页：写入角色到 `localStorage` 后跳转工作台 |
| `initDelegates` | 兜底委托事件：`data-toast` 提示等 |

- 当前角色通过 `CG.currentRole()` 读取，来源为 `localStorage.cg_role`，默认 `admin`。
- 图表的数值写在 HTML 的 `data-values` 属性上，`js/charts.js` 在 `DOMContentLoaded` 时替换为内联 SVG。
- **约定：任何使用图表或迷你走势图（`.spark`）的页面，必须同时引入 `js/app.js` 与 `js/charts.js`。** 只引前者会导致图表区域空白。

---

## 8. 角色与权限演示

原型内置三个演示角色，用于展示按钮级/菜单级门控：

| 角色 | 权限数 | 构成 | 演示要点 |
|------|:---:|------|------|
| `admin` 管理员 | **45** | 全部 | 侧边栏含「系统设置」分组 |
| `operator` 运营人员 | **32** | 全部业务模块权限（Agent 6 + 供应商 5 + 模型 4 + Prompt 5 + 知识库 6 + 工具 6） | 侧边栏**不渲染**「系统设置」分组；`forbidden.html` 即以该身份渲染 |
| `auditor` 审计员 | **7** | 各业务模块 `list` × 6 + `user:list` | 只读，任何写操作按钮均不可用 |

权限码口径：**45 = 32 业务 + 13 系统**（系统侧为 用户 4 + 角色 5 + 权限 4）。完整清单见 `system-permissions.html`。

登录页演示账号 `admin` / `123456`；`operator` 同样可登录，登入后自动写入对应角色。

---

## 9. 运行与截图

**打开原型**

```
直接双击 docs/design/ui/prototype/index.html
```

**重新生成截图**（需本机已装 Chrome 与 Playwright）

```
node docs/design/ui/tools/screenshot.mjs            # 输出到 docs/design/ui/screenshots/
node docs/design/ui/tools/screenshot.mjs <outDir>   # 或指定输出目录
```

- 脚本固定 1440×900 视口、`deviceScaleFactor: 2`，输出 22 张 PNG，命名与页面一一对应。
- 脚本会收集页面 JS 错误并在结尾汇总；**出现「页面脚本错误」即视为产物不合格**。
- 脚本依赖 `chromium.launch({ channel: 'chrome' })`，即要求本机装有 Chrome；换机器若报找不到浏览器，需改用 Playwright 自带 Chromium。

---

## 10. 已知限制

- 演示数据为占位值，**未做跨页一致性校对**（工作台/统计页的汇总数与明细可能存在出入）。如需用于正式评审，应先建立统一 mock 数据源再回填。
- `ChenguangAgentPrototype.json`（位于 `docs/ui/`）是更早一版的 JSON-DSL 结构描述，与本套 v4 原型无对应关系，仅作历史留存。
- 未做移动端适配，未做深色主题。
