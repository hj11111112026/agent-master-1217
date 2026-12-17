# UI 设计实施计划（页面设计，静态原型 HTML + CSS + JavaScript / React 落地）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 为 RBAC V2 的权限门控补上 UI 设计：定义菜单 / 路由 / 按钮门控的页面状态与 403 提示，给出静态原型（HTML + CSS + JavaScript）清单，并确保前端现有页面与原型一致。

**Architecture:** 前端为 React 19 + TypeScript + Vite 的 PC SPA（无移动端、无小程序）。设计系统沿用 `docs/design/ui/ChenguangAgentDesign.md`（配色、字体、侧边栏 240px、表格样式）。静态原型放在 `docs/ui/`（既有 `v1_dashboard.html` … `v9_system.html` 保持不动；本版新增 `v10_rbac_states.html` 表达权限状态），用原生 HTML + CSS + JavaScript 描述页面结构与交互状态；React 页面的权限门控状态以 v10 为参考实现。V2 不新增业务页面，只新增 **403 提示页**、**权限加载态** 与 **菜单 / 按钮隐藏态**。

**Tech Stack:** HTML5、CSS（Tailwind 设计令牌）、JavaScript（原型交互）、React 19 + TypeScript（落地）、React Router 7、lucide-react 图标。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.5、7.3）

## 全局约束

- 仅 PC Web 端设计（≥1280px 桌面视口），不做移动端 / 平板专门适配（沿用现有响应式基础样式）。
- 设计令牌（`docs/design/ui/ChenguangAgentDesign.md`）：原色 `#2C3E50`、强调 `#EFA47F`、辅助 `#1ABC9C`、中性 `#F5F5F5`、衬线 `#D7393B`；字体 Inter + Playfair Display；侧边栏 240px。
- 现有页面的侧边栏与配色实现（`DashboardLayout.tsx` 使用 blue-500 渐变等）与原型 `docs/ui/*.html` 存在差异：**V2 不做全局视觉重构**，只做权限门控相关的结构 / 状态变更，遵循「最小改动」。
- 门控呈现规则（三个层级）：
  1. 菜单级：无权限的菜单项「不渲染」（不是禁用置灰）。
  2. 路由级：手动访问无权限 URL → 渲染 403 提示页，**不跳转登录页**。
  3. 按钮级：无权限的按钮「不渲染」。
- 403 提示页文案固定：标题「无权限访问」；说明「你没有访问该页面的权限，请联系管理员。」；操作按钮「返回工作台」。
- 权限加载中：不渲染菜单 / 页面内容，显示全屏 loading（避免先显示全部菜单再闪烁隐藏）。
- 前端收到业务码 403：弹出「无权限执行此操作」提示（toast / 行内错误），**不跳转登录页**；收到 401：清 token 跳 `/login`。
- 静态原型文件要求：能被浏览器直接打开（`file://`），不依赖构建；权限门控状态可用 URL 查询参数或页面内开关演示（见 Task 1）。

## Review Focus

1. **operator 登录后侧边栏**：「系统设置」分组完全不渲染，不留下空的分组标题；由原型 `v10_rbac_states.html?role=operator` 的 DOM 断言（或前端测试）覆盖。
2. **operator 直接访问 `/system/users`**：显示 403 提示页，地址栏不变，不跳 `/login`；由手动验收（浏览器）+ 原型参数状态覆盖。
3. **刷新页面时权限未加载完成**：不出现「全部菜单一闪而过」；由手动验收（刷新 `/agents` 无菜单闪烁）+ `frontend-permission-plan.md` Task 5 的 loading 实现覆盖。
4. **按钮级门控在 operator 下的表现**：Agent 页面的新建 / 删除按钮可见（operator 拥有 `agent:create` / `agent:delete`）；系统管理页面（若通过 URL 进入）按钮全部隐藏；由原型 `?role=operator&page=system` 状态覆盖。
5. **403 toast 与登录页跳转的界限**：业务码 403 只提示不跳转，业务码 401 才跳转；由 `frontend-permission-plan.md` 的 `client.ts` 测试覆盖。

---

## 一、页面清单（信息架构）

### 1.1 路由与权限码映射

| 路由 | 页面 | 所属分组 | 路由门控所需权限 | 备注 |
|---|---|---|---|---|
| `/login` | 登录页 | 公开 | 无 | 登录后跳 `/` |
| `/` | 工作台 | 平台功能 | 登录 | 所有登录用户可见 |
| `/agents` | Agent 列表 | 平台功能 | `agent:list` | |
| `/agents/create` | Agent 新建 | 平台功能 | `agent:create` | |
| `/agents/:id` | Agent 详情 | 平台功能 | `agent:list` | |
| `/agents/:id/edit` | Agent 编辑 | 平台功能 | `agent:update` | |
| `/agents/:id/test` | Agent 测试 | 平台功能 | `agent:list` | |
| `/agents/:id/versions` | Agent 版本 | 平台功能 | `agent:list` | |
| `/agents/:id/monitor` | Agent 监控 | 平台功能 | `agent:list` | |
| `/models` | 模型列表 | 平台功能 | `model:list` | |
| `/models/create` | 模型新建 | 平台功能 | `model:create` | |
| `/models/:id/edit` | 模型编辑 | 平台功能 | `model:update` | |
| `/models/:id/test` | 模型测试 | 平台功能 | `model:list` | |
| `/models/providers` | 供应商管理 | 平台功能 | `provider:list` | |
| `/prompts` | Prompt 列表 | 平台功能 | `prompt:list` | |
| `/prompts/create` | Prompt 新建 | 平台功能 | `prompt:create` | |
| `/prompts/:id/edit` | Prompt 编辑 | 平台功能 | `prompt:update` | |
| `/prompts/:id/versions` | Prompt 版本 | 平台功能 | `prompt:list` | |
| `/knowledge` | 知识库列表 | 平台功能 | `knowledge:list` | |
| `/knowledge/create` | 知识库新建 | 平台功能 | `knowledge:create` | |
| `/knowledge/:id` | 知识库详情 | 平台功能 | `knowledge:list` | |
| `/knowledge/:id/documents` | 文档列表 | 平台功能 | `knowledge:list` | |
| `/knowledge/:id/segments` | 分段管理 | 平台功能 | `knowledge:list` | |
| `/knowledge/:id/test` | 检索测试 | 平台功能 | `knowledge:test` | |
| `/tools` | 工具列表 | 平台功能 | `tool:list` | |
| `/tools/create` | 工具新建 | 平台功能 | `tool:create` | |
| `/tools/:id` | 工具详情 | 平台功能 | `tool:list` | |
| `/conversations`、`/conversations/:id` | 对话日志 | 平台功能 | 无权限码定义 | 仅登录（V3 智能助手范围外，保留现状） |
| `/analytics`、`/analytics/costs`、`/analytics/evaluation` | 数据统计 | 平台功能 | 无权限码定义 | 仅登录 |
| `/profile`、`/settings` | 个人资料 / 账户设置 | 平台功能（用户菜单） | 登录 | |
| `/system/users` | 用户管理 | 系统设置 | `user:list` | |
| `/system/roles` | 角色管理 | 系统设置 | `role:list` | |
| `/system/permissions` | 权限管理 | 系统设置 | `permission:list` | |
| `/system/api-keys`、`/system/audit`、`/system/alerts`、`/system/settings` | 系统其他页 | 系统设置 | 任一系统管理权限码（`user:list` / `role:list` / `permission:list`） | 本版无后端实现；菜单随系统管理分组可见性显示（admin），路由用同一组权限码（数组任一命中）门控，operator 手输 URL 也显示 403 |

> 说明：`/conversations`、`/analytics` 在 PRD 的 45 个权限码中没有对应权限码（后端未实现 / 后续版本），V2 仅要求「登录可访问」；系统设置分组的可见条件为「用户拥有任一系统管理权限码（`user:*` / `role:*` / `permission:*`）」，`/system/api-keys` 等无独立权限码的系统页面使用同一组条件做路由门控。operator 无此条件 → 分组不渲染，直接访问任意 `/system/*` 均为 403 提示页。

### 1.2 侧边栏结构

```
┌──────────────────────────┐
│ 辰光 Agent / Enterprise   │  240px
├──────────────────────────┤
│ 平台功能                  │  ← 分组标题：有任一子项可见才渲染
│  ▸ 工作台                 │  （登录即可见）
│  ▸ Agent管理              │  agent:list
│  ▸ 模型管理               │  model:list
│  ▸ Prompt管理             │  prompt:list
│  ▸ 知识库                 │  knowledge:list
│  ▸ 工具管理               │  tool:list
│  ▸ 对话日志               │  仅登录
│  ▸ 数据统计               │  仅登录
├──────────────────────────┤
│ 系统设置                  │  ← 分组标题：operator 登录时整块不渲染
│  ▸ 系统管理  ▾            │  user:list / role:list / permission:list 任一
│     · 用户管理            │     user:list
│     · 角色管理            │     role:list
│     · 权限管理            │     permission:list
│     · API密钥             │     同分组可见性
│     · 审计日志            │     同分组可见性
│     · 告警规则            │     同分组可见性
│     · 系统配置            │     同分组可见性
├──────────────────────────┤
│ 用户区（头像 / 名称）      │  登录即可见
└──────────────────────────┘
```

### 1.3 权限状态矩阵（按角色）

| 区域 / 页面 | admin（45 码） | operator（32 码） | 未登录 |
|---|---|---|---|
| 平台功能分组 | 全部显示 | 全部显示 | 不适用 |
| 系统设置分组 | 显示 | **不渲染** | 不适用 |
| `/system/users` 直接访问 | 正常 | **403 提示页** | 跳 `/login` |
| `/system/roles` 直接访问 | 正常 | 403 提示页 | 跳 `/login` |
| `/system/permissions` 直接访问 | 正常 | 403 提示页 | 跳 `/login` |
| `/system/api-keys` 等其余系统页直接访问 | 正常 | 403 提示页（任一系统管理权限码不满足） | 跳 `/login` |
| Agent 新建 / 删除按钮 | 显示 | 显示 | — |
| 系统管理页内新建 / 删除按钮 | 显示 | （页面已 403） | — |
| 无权限接口调用 | 成功 | 403 toast，不跳登录页 | 401 跳登录页 |
| 刷新页面 | 权限恢复，无菜单闪烁 | 同左 | 跳登录页 |

### 1.4 页面状态定义

| 状态 | 触发 | 呈现 | 用到的页面 |
|---|---|---|---|
| `loading` | 登录后 / 刷新后，`/users/me` 未返回 | 全屏 spinner；侧边栏与页面内容不渲染 | 全部受保护页面 |
| `ready` | 权限已加载 | 正常页面 | 全部 |
| `403-page` | 路由所需权限不满足 | 403 提示页（见 1.5） | 任意受保护路由 |
| `403-toast` | 接口返回业务码 403 | 右上角 toast「无权限执行此操作」，页面保留在当前路由 | 任意页面 |
| `401-redirect` | HTTP 401 或业务码 401 | 清本地 token，跳 `/login` | 任意页面 |
| `unauth` | `AuthGuard` 发现无 token | 跳 `/login` | 任意受保护路由 |

### 1.5 403 提示页（新增）

```
┌────────────────────────────────────────────┐
│  面包屑：首页 > 403                          │
├────────────────────────────────────────────┤
│                                            │
│                    🛡️   (lucide ShieldAlert) │
│                  无权限访问                   │
│        你没有访问该页面的权限，请联系管理员。     │
│                                            │
│              [ 返回工作台 ]                   │
│                                            │
└────────────────────────────────────────────┘
```

- 标题：`无权限访问`（H1，24px，`#2C3E50`）。
- 说明：`你没有访问该页面的权限，请联系管理员。`（正文 16px，`#6B7280`）。
- 按钮：`返回工作台`（主色按钮，点击 `navigate('/')`）；可附加「退出登录」文字链接（调用服务端登出后跳 `/login`）。
- 放在 `DashboardLayout` 的 `<main>` 内（侧边栏仍显示当前用户可见的菜单）。
- 文件名：`app/src/pages/Forbidden.tsx`；路由守卫组件放在 `app/src/components/PermissionGuard.tsx`（见 `frontend-permission-plan.md`）。

### 1.6 403 Toast 规范

- 位置：右上角；样式沿用现有 toast / 状态提示组件（若无 toast 组件，页面内 `role="alert"` 行内提示，红色系）。
- 文案固定：`无权限执行此操作`。
- 自动消失：3 秒。
- 不做跳转、不做登出。

---

## 二、静态原型文件清单

静态原型以原生 HTML + CSS + JavaScript 描述页面与状态（放在 `docs/ui/`，与现有 `v1`–`v9` 并列）：

| 文件 | 内容 | 状态说明 |
|---|---|---|
| `docs/ui/v10_rbac_states.html`（新增） | RBAC 状态总览原型：侧边栏门控、403 提示页、403 toast、loading 态 | 支持 URL 查询参数：`?role=admin|operator&state=ready|loading|forbidden|toast`；页面内提供角色 / 状态切换按钮（JavaScript）用于演示 |
| `docs/ui/v1_dashboard.html` – `v9_system.html`（既有） | 各业务 / 系统页面原型 | 不重绘、不修改（保持既有文件不动，权限状态统一在 v10 表达） |
| `docs/design/ui/ChenguangAgentDesign.md`（既有） | 设计系统 | 修改：末尾追加「6. 权限门控与 403 状态」一节（Task 2） |

### 2.1 `v10_rbac_states.html` 结构

```
<header> 角色切换：[admin] [operator]  状态切换：[ready] [loading] [forbidden] [toast]
<aside>  侧边栏（按 role 动态渲染：operator 不出现「系统设置」分组）
<main>
  ├─ ready     态：工作台统计卡片（复用 v1 样式片段）
  ├─ loading   态：居中的 spinner + 「加载中...」
  ├─ forbidden 态：403 提示页（1.5 布局）
  └─ toast     态：工作台 + 右上角 toast「无权限执行此操作」
```

### 2.2 原型交互（JavaScript 行为，仅原型）

| 交互 | 行为 |
|---|---|
| 点击角色切换 | 重渲染侧边栏：operator 时移除 `#system-group` 节点；同时更新地址栏 `?role=` |
| 点击状态切换 | 切换 `<main>` 的内容块（ready / loading / forbidden / toast） |
| 点击「返回工作台」 | 切回 `ready` 态 |
| 3 秒后 | toast 自动隐藏 |
| `?role=operator&state=forbidden` 首次加载 | 直接展示 operator 侧边栏 + 403 提示页 |

### 2.3 门控实现约定（供 React 落地参考）

| 门控 | 组件 / 位置 | 约定 |
|---|---|---|
| 路由级 | `app/src/components/PermissionGuard.tsx` | `<PermissionGuard require="user:list"><SystemUsers /></PermissionGuard>`；无权限渲染 `<Forbidden />`；loading 时渲染全屏 loading |
| 菜单级 | `app/src/layouts/DashboardLayout.tsx` | 菜单项定义带 `permission?: string`；`has(code)` 为假时不渲染对应 `<Link>`；分组标题在所有子项都不可见时不渲染 |
| 按钮级 | 各业务页面 | `{has('agent:create') && <Button>新建</Button>}` |
| 403 toast | `app/src/services/api/client.ts` + `app/src/components/ForbiddenToast`（或现有 toast） | 业务码 403 时触发 |

---

## 三、页面级设计规格（V2 变更部分）

### 3.1 登录页 `/login`

无视觉变更。登录成功后：`Login.tsx` 已 `navigate('/')`；`PermissionContext` 在进入受保护区域后调用 `/users/me`。**不**在登录响应里做权限跳转。

### 3.2 工作台 `/`

无变更。所有登录用户可见。

### 3.3 系统管理页面（`/system/users`、`/system/roles`、`/system/permissions`）

- 页面结构沿用 `docs/ui/v9_system.html`（顶部统计卡片 + 用户表格 + 角色表格）。
- 变更：路由外包 `PermissionGuard`，分别要求 `user:list` / `role:list` / `permission:list`。
- 按钮门控：
  - 用户管理：「新建用户」`user:create`；行内「删除」`user:delete`；「分配角色」`user:assign-role`。
  - 角色管理：「新建角色」`role:create`；「编辑」`role:update`；「删除」`role:delete`；「分配权限」`role:assign-permission`。
  - 权限管理：「新建权限」`permission:create`；「编辑」`permission:update`；「删除」`permission:delete`。
- 权限管理页表格列：ID、权限码（等宽字体）、名称、描述、操作。按模块分组可折叠（agent / provider / model / prompt / knowledge / tool / user / role / permission）——分组展示为增强，不强制。

### 3.4 业务页面按钮门控清单

| 页面 | 按钮 | 权限码 |
|---|---|---|
| Agent 列表 | 新建 / 删除 / 启用停用 / 发布 | `agent:create` / `agent:delete` / `agent:manage` / `agent:publish` |
| Agent 详情 / 版本 | 编辑 / 启停 / 发布 / 回滚 | `agent:update` / `agent:manage` / `agent:publish` / `agent:publish` |
| 模型列表 | 添加模型 / 编辑 / 删除 | `model:create` / `model:update` / `model:delete` |
| 供应商管理 | 新建 / 编辑 / 删除 / 测试连接 | `provider:create` / `provider:update` / `provider:delete` / `provider:test` |
| Prompt 列表 / 版本 | 新建 / 编辑 / 删除 / 发布 / 回滚 | `prompt:create` / `prompt:update` / `prompt:delete` / `prompt:publish` / `prompt:publish` |
| 知识库列表 / 详情 / 文档 / 分段 / 检索测试 | 新建 / 编辑配置 / 删除 / 上传 / 重试 / 编辑分段 / 删除分段 / 检索测试 | `knowledge:create` / `knowledge:update` / `knowledge:delete` / `knowledge:upload` / `knowledge:upload` / `knowledge:update` / `knowledge:delete` / `knowledge:test` |
| 工具列表 / 详情 | 注册 / 编辑 / 删除 / 启停 / 测试 | `tool:create` / `tool:update` / `tool:delete` / `tool:manage` / `tool:test` |

---

## 四、任务分解

### Task 1: 新增 RBAC 状态原型页 `docs/ui/v10_rbac_states.html`

**Files:**
- Create: `docs/ui/v10_rbac_states.html`
- 参考: `docs/ui/v1_dashboard.html`（侧边栏 / 表格 / 卡片样式）、`docs/ui/v9_system.html`（系统管理样式）、`docs/design/ui/ChenguangAgentDesign.md`

**Interfaces:**
- Consumes: 既有原型的 CSS 变量与类名（`--card`、`--border`、`--radius-lg`、`table-card` 等）。
- Produces: 一个可直接在浏览器打开的单文件原型；URL 参数 `role`、`state`；页面内角色 / 状态切换按钮；DOM 中 `#system-group` 仅在 `role=admin` 时存在。

- [ ] **Step 1: 编写页面骨架与样式**

按 1.2 侧边栏结构、1.5 403 提示页、1.6 toast 规范、2.1 结构实现；复刻现有原型的侧边栏宽度 240px、颜色变量；页面顶部加一条原型控制栏（仅原型可见）。

- [ ] **Step 2: 编写 JavaScript 交互**

实现 2.2 的全部交互：角色切换重渲染侧边栏（operator 移除系统设置分组）；状态切换显示对应 `<main>` 内容块；「返回工作台」切回 ready；toast 3 秒自动隐藏；首次加载读取 `?role=` 与 `?state=` 参数。

- [ ] **Step 3: 手动验证四种状态**

在浏览器打开以下四个地址，确认呈现符合 1.3 / 1.4：
- `docs/ui/v10_rbac_states.html?role=admin&state=ready` → 侧边栏含系统设置；工作台
- `docs/ui/v10_rbac_states.html?role=operator&state=ready` → 侧边栏无系统设置；工作台
- `docs/ui/v10_rbac_states.html?role=operator&state=forbidden` → 403 提示页
- `docs/ui/v10_rbac_states.html?role=admin&state=toast` → 工作台 + toast

- [ ] **Step 4: 提交**

```bash
git add docs/ui/v10_rbac_states.html
git commit -m "docs: 新增 RBAC 状态原型页"
```

### Task 2: 设计文档补充（403 页与门控规范）

**Files:**
- Modify: `docs/design/ui/ChenguangAgentDesign.md`
- 参考: 本计划 1.4 / 1.5 / 1.6 / 3.x

**Interfaces:**
- Consumes: 本计划定义的 403 提示页、toast、loading 态。
- Produces: 设计文档新增「权限门控与 403 状态」一节（文案、布局、交互）；后续页面实现以此为准。

- [ ] **Step 1: 追加章节**

在 `docs/design/ui/ChenguangAgentDesign.md` 末尾追加「## 6. 权限门控与 403 状态」：包含 1.3 状态矩阵、1.5 403 提示页布局、1.6 toast 规范、三层层级门控呈现规则（不渲染而非置灰）。

- [ ] **Step 2: 验证**

确认文档描述与 `v10_rbac_states.html` 的原型一致（文案逐字一致）。

- [ ] **Step 3: 提交**

```bash
git add docs/design/ui/ChenguangAgentDesign.md
git commit -m "docs: 补充权限门控与 403 状态设计规范"
```

---

## 五、验收清单

- [ ] `v10_rbac_states.html` 可在浏览器直接打开，四种状态与角色组合呈现正确
- [ ] operator 侧边栏不渲染「系统设置」分组（DOM 中无该分组节点）
- [ ] 403 提示页文案与布局符合 1.5
- [ ] 403 toast 文案与自动消失符合 1.6
- [ ] 设计文档已补充权限门控规范
- [ ] 既有 `v1`–`v9` 原型文件未被破坏
