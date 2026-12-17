# 前端权限门控实施计划（frontend-permission）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 登录后调用 `/users/me` 获取权限集合，实现菜单级 / 路由级 / 按钮级三层权限门控；前端处理业务码 403 时只提示不跳登录页；刷新后可恢复权限状态且不闪烁；Mock 模式同样生效。

**Architecture:** `PermissionProvider`（`app/src/contexts/PermissionContext.tsx`）在 `AuthGuard` 内挂载，挂载时通过 `systemService.getCurrentUser()` 走 `apiClient` 请求 `GET /users/me`（mock 模式走 mock 服务），把 `permissions: string[]` 转为 `Set<string>` 存入 Context。`usePermission()` 暴露 `has(code)` / `hasAny(codes)`。`DashboardLayout` 按权限渲染菜单；`PermissionGuard` 包装路由，无权限渲染 `<Forbidden />`（不跳登录页）；页面按钮用 `has(code)` 条件渲染；`client.ts` 对业务码 403 抛 `ForbiddenError`，对业务码 401 与 HTTP 401 统一清 token 跳登录页。

**Tech Stack:** React 19、TypeScript（strict、noUnusedLocals、noUnusedParameters）、Vite、React Router 7、lucide-react；无前端测试运行器（Vitest 未引入），验证以 `npm run build` + `npm run lint` + 浏览器手动验收为准。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.4、5.5、7.3）

## 全局约束

- `/users/me` 必须走 `apiClient`（经 `systemService.getCurrentUser()`），不得复用 `api/auth.ts` 里的 `rawGet` / `rawPost`。
- Mock 模式（`VITE_USE_MOCK` 不为 `'false'`）与真实模式返回相同结构：`{ id, username, email, is_active, is_superuser, roles, permissions }`；`permissions` 是去重后的字符串数组。
- 前端未加载完权限前保持 loading 态，不先渲染菜单再隐藏。
- 403 处理：页面 toast / 行内提示「无权限执行此操作」，**不跳转登录页**；路由级 403 渲染 `<Forbidden />`。
- 401 处理：清 token，跳 `/login`（HTTP 401 或业务码 401 一致）。
- 业务码 403 与 401 的判断基于响应 JSON 的 `code` 字段（后端业务异常 HTTP 状态固定 200）。
- 菜单级 / 按钮级门控使用「不渲染」而不是「禁用置灰」。
- TypeScript 严格模式；无未使用变量。
- 原型与文案遵循 `ui-design-plan.md`。

## Review Focus

1. **`/users/me` 使用裸 fetch**：会绕过 401/403 统一处理；由代码 review 检查 `PermissionContext` 只调用 `systemService.getCurrentUser()`（其内部 `apiClient`）来覆盖。
2. **刷新时菜单闪烁**：`PermissionProvider` 在 `loading=true` 时渲染全屏 loading，不渲染 `DashboardLayout`；由浏览器手动验收：刷新 `/agents` 时无「全部菜单一闪」。
3. **Mock 模式门控失效**：`mockAuthService.login` 保存带 `permissions` 的用户对象，`mockSystemService.getCurrentUser` 返回同结构；由 Mock 手动验收覆盖。
4. **403 被当成 401 处理**：`client.ts` 先判断 `json.code === 403` 抛 `ForbiddenError`，不得清 token / 跳转；由手动验证「operator 访问无权限接口仍停留当前页」覆盖。
5. **业务码 401（HTTP 200）未触发重新登录**：`client.ts` 需同时处理 `json.code === 401`；由手动验证「登出后旧 token 再请求跳登录页」覆盖。
6. **权限集合大小写 / 重复**：后端返回去重数组，前端 `new Set(permissions)`；重复不影响。

---

## 一、前端架构

```
app/src/
├── App.tsx                                ← 路由表：AuthGuard → PermissionProvider → DashboardLayout；各路由包 PermissionGuard
├── contexts/
│   └── PermissionContext.tsx              ← 新增：权限状态（user / permissions Set / loading / refresh）
├── hooks/
│   └── usePermission.ts                   ← 新增：has(code) / hasAny(codes)
├── components/
│   ├── AuthGuard.tsx                      ← 既有：无 token 跳 /login
│   ├── PermissionGuard.tsx                ← 新增：路由级权限守卫，无权限渲染 Forbidden
│   └── ForbiddenToast / 现有提示组件        ← 403 业务提示
├── pages/
│   ├── Login.tsx                          ← 既有（不改）
│   ├── Forbidden.tsx                      ← 新增：403 提示页
│   └── ...                                ← 既有业务 / 系统页面（按钮门控）
├── layouts/
│   └── DashboardLayout.tsx                ← 菜单门控 + 登出调用后端
└── services/
    ├── api/client.ts                      ← 403 / 401 业务码处理
    ├── api/auth.ts                        ← logout 调用后端
    ├── api/system.ts                      ← BackendCurrentUser（含 permissions / is_superuser）
    ├── mock/auth.ts                       ← 登录写入带 permissions 的用户对象
    ├── mock/system.ts                     ← getCurrentUser 返回带 permissions 的用户对象
    ├── mock/data/permissions.ts           ← 新增：admin 45 / operator 32 权限码 mock 数据
    └── system.ts                          ← 导出 BackendCurrentUser 类型
```

### 1.1 权限数据流

```mermaid
sequenceDiagram
    participant L as Login.tsx
    participant S as systemService
    participant C as apiClient
    participant PC as PermissionProvider
    participant DL as DashboardLayout
    L->>S: login 成功
    L->>PC: 跳转 /，Provider 挂载
    PC->>PC: loading = true（渲染 loading）
    PC->>S: getCurrentUser()
    S->>C: GET /users/me（Bearer token）
    C-->>PC: {code:200, data:{roles, permissions:[...]}}
    PC->>PC: permissions = new Set(data.permissions); loading = false
    PC-->>DL: 按权限渲染菜单
```

### 1.2 Context 契约（`PermissionContext.tsx`）

| 导出 | 类型 | 说明 |
|---|---|---|
| `PermissionProvider` | React 组件 | props `{ children }`；挂载时调用 `systemService.getCurrentUser()`；卸载时忽略过期响应（用取消标记避免切换用户后脏写） |
| `usePermission()` | Hook | 返回 `{ has: (code: string) => boolean; hasAny: (codes: string[]) => boolean; permissions: Set<string>; loading: boolean; user: BackendCurrentUser \| null; refresh: () => Promise<void> }` |
| `CurrentUser` 类型 | `BackendCurrentUser` | 来自 `services/api/system.ts`：`{ id, username, email, is_active, is_superuser, roles, permissions: string[] }` |

- `has(code)`：`permissions.has(code)`；**不读取 `is_superuser`**。
- `hasAny(codes)`：`codes.some(c => permissions.has(c))`。
- `loading` 初始 `true`；请求成功或失败后置 `false`（失败由 401 分支处理跳转；其它错误展示可重试的错误态或空权限，不渲染菜单）。
- `refresh()` 重新请求 `/users/me`（登出 / 登录后使用）。

### 1.3 菜单门控表

| 菜单项 | 路径 | 所需权限 |
|---|---|---|
| 平台功能 > 工作台 | `/` | 登录（无 code） |
| Agent管理 | `/agents` | `agent:list` |
| 模型管理 | `/models` | `model:list` |
| Prompt管理 | `/prompts` | `prompt:list` |
| 知识库 | `/knowledge` | `knowledge:list` |
| 工具管理 | `/tools` | `tool:list` |
| 对话日志 | `/conversations` | 登录（无 code） |
| 数据统计 | `/analytics` | 登录（无 code） |
| 系统设置 > 系统管理 | — | 分组条件：`hasAny(['user:list','role:list','permission:list'])` |
| 系统设置 > 用户管理 | `/system/users` | `user:list` |
| 系统设置 > 角色管理 | `/system/roles` | `role:list` |
| 系统设置 > 权限管理 | `/system/permissions` | `permission:list` |
| 系统设置 > API密钥 / 审计日志 / 告警规则 / 系统配置 | `/system/*` | 无独立 code：随分组可见性（admin） |

- `operator` 的权限集合中不含任何 `user:*` / `role:*` / `permission:*`，因此「系统设置」分组标题与子项均不渲染。

### 1.4 路由门控表（`App.tsx` 中 `PermissionGuard` 的 `require`）

| 路由组 | 所需权限 |
|---|---|
| `/agents`、`/agents/:id`、`/agents/:id/test`、`/agents/:id/versions`、`/agents/:id/monitor` | `agent:list` |
| `/agents/create` | `agent:create` |
| `/agents/:id/edit` | `agent:update` |
| `/models`、`/models/:id/test` | `model:list` |
| `/models/providers` | `provider:list` |
| `/models/create` | `model:create` |
| `/models/:id/edit` | `model:update` |
| `/prompts`、`/prompts/:id/versions` | `prompt:list` |
| `/prompts/create` | `prompt:create` |
| `/prompts/:id/edit` | `prompt:update` |
| `/knowledge`、`/knowledge/:id`、`/knowledge/:id/documents`、`/knowledge/:id/segments` | `knowledge:list` |
| `/knowledge/create` | `knowledge:create` |
| `/knowledge/:id/test` | `knowledge:test` |
| `/tools`、`/tools/:id` | `tool:list` |
| `/tools/create` | `tool:create` |
| `/system/users` | `user:list` |
| `/system/roles` | `role:list` |
| `/system/permissions` | `permission:list` |
| `/system/api-keys`、`/system/audit`、`/system/alerts`、`/system/settings` | 数组任一命中：`['user:list','role:list','permission:list']` |
| `/conversations`、`/analytics`、`/profile`、`/settings` | 仅登录（无 PermissionGuard） |

> 精确路由与权限对应以 `ui-design-plan.md` 1.1 为准；`/models/providers` 使用 `provider:list`。

### 1.5 按钮门控清单

见 `ui-design-plan.md` 3.4 的完整表格（各业务页面 + 系统管理页面的按钮与权限码）。实现约定：`{has('xxx') && <Button ... />}`，不渲染禁用态按钮。

---

## 二、界面设计（本模块）

页面原型与状态定义见 `ui-design-plan.md`（403 提示页、403 toast、loading 态、侧边栏两种角色状态）。本模块需新增：

| 文件 | 说明 |
|---|---|
| `app/src/pages/Forbidden.tsx` | 403 提示页：ShieldAlert 图标、标题「无权限访问」、说明「你没有访问该页面的权限，请联系管理员。」、按钮「返回工作台」；放在 `DashboardLayout` 内容区内 |
| `app/src/components/PermissionGuard.tsx` | `require: string \| string[]`；`loading` 时渲染全屏 loading；无权限渲染 `<Forbidden />`；有权限渲染 children |

---

## 三、任务分解

### Task 1: 类型与 Mock 权限数据源

**Files:**
- Modify: `app/src/services/api/system.ts`
- Create: `app/src/services/mock/data/permissions.ts`
- Modify: `app/src/services/mock/auth.ts`
- Modify: `app/src/services/mock/system.ts`
- Modify: `app/src/services/system.ts`

**Interfaces:**
- Produces:
  - `BackendCurrentUser extends BackendUserWithRoles { is_superuser: boolean; permissions: string[] }`（导出）
  - `apiSystemService.getCurrentUser(): Promise<BackendCurrentUser>`（内部 `apiClient.get('/users/me')`）
  - `BackendUserWithRoles` 同时补充 `is_superuser: boolean`（`BackendUser` 已有 id/username/email/is_active）
  - `ADMIN_PERMISSIONS: string[]`（45 个）、`OPERATOR_PERMISSIONS: string[]`（32 个）于 `mock/data/permissions.ts`
  - `mockSystemService.getCurrentUser(): Promise<BackendCurrentUser>`：读取 `localStorage['user']` 中保存的 mock 用户（含 permissions）；不存在时按 `operator` 身份构造
  - `mockAuthService.login(data)`：按 `data.username === 'admin'` 选择 ADMIN_PERMISSIONS，否则 OPERATOR_PERMISSIONS；`localStorage['user']` 写入 `{ id, username, email, is_active, is_superuser, roles, permissions }`

- [ ] **Step 1: 修改类型与 API**

`api/system.ts`：新增 `BackendCurrentUser` 接口；`getCurrentUser` 返回类型改为 `Promise<BackendCurrentUser>`。`services/system.ts` 导出 `BackendCurrentUser`。

- [ ] **Step 2: 新增 mock 权限数据**

`mock/data/permissions.ts`：`ADMIN_PERMISSIONS` 为 PRD 5.3.4 的 45 个权限码；`OPERATOR_PERMISSIONS` 为 32 个业务权限码；导出 `resolveMockIdentity(username)` 返回 `BackendCurrentUser` 对象（admin → `is_superuser: true` + admin 角色 + 45 码；其他 → operator 角色 + 32 码）。

- [ ] **Step 3: 修改 mock auth / system**

`mock/auth.ts` 登录时写入带 permissions 的 `user`；`mock/system.ts` 增加 `getCurrentUser` 返回该对象。

- [ ] **Step 4: 类型检查**

Run: `cd app && npm run build`
Expected: 构建通过（若 `mockSystemService` 与 `apiSystemService` 联合类型报错，确认两者都有 `getCurrentUser` 且返回兼容类型）

- [ ] **Step 5: 提交**

```bash
git add app/src/services/api/system.ts app/src/services/mock/data/permissions.ts app/src/services/mock/auth.ts app/src/services/mock/system.ts app/src/services/system.ts
git commit -m "frontend: 权限类型与 mock 权限数据源"
```

### Task 2: `PermissionContext` 与 `usePermission`

**Files:**
- Create: `app/src/contexts/PermissionContext.tsx`
- Create: `app/src/hooks/usePermission.ts`
- 参考: `app/src/services/system.ts`

**Interfaces:**
- Consumes: `systemService.getCurrentUser()`；`BackendCurrentUser`。
- Produces:
  - `PermissionProvider` 组件（props `{ children: React.ReactNode }`）
  - `usePermission()` hook：返回 `{ has, hasAny, permissions, loading, user, refresh }`，签名按 1.2 表
  - `PermissionContextValue` 类型（导出，供测试 / 其他组件使用）

- [ ] **Step 1: 实现 Context**

`PermissionProvider` 的 state：`user: BackendCurrentUser | null`、`permissions: Set<string>`、`loading: boolean = true`。`useEffect` 挂载时调用 `systemService.getCurrentUser()`；用 `cancelled` 标记防止卸载后 setState；成功后 `setPermissions(new Set(data.permissions))`、`setUser(data)`、`setLoading(false)`；失败时 `setLoading(false)`（401 由 `client.ts` 跳转）。提供 `refresh()` 重新拉取；`has` / `hasAny` 用 `useCallback` 并依赖 `permissions`。

- [ ] **Step 2: 实现 `usePermission`**

`usePermission()` 调用 `useContext(PermissionContext)`；未在 Provider 内使用时抛出明确错误（便于开发期发现）。

- [ ] **Step 3: 构建检查**

Run: `cd app && npm run build`
Expected: 通过

- [ ] **Step 4: 提交**

```bash
git add app/src/contexts/PermissionContext.tsx app/src/hooks/usePermission.ts
git commit -m "frontend: 新增 PermissionContext 与 usePermission"
```

### Task 3: `PermissionGuard` 与 403 提示页

**Files:**
- Create: `app/src/components/PermissionGuard.tsx`
- Create: `app/src/pages/Forbidden.tsx`
- 参考: `ui-design-plan.md` 1.5、1.6

**Interfaces:**
- Consumes: `usePermission()`（`has`、`loading`）。
- Produces:
  - `<PermissionGuard require={string | string[]}>`：`loading` 为真时渲染全屏加载（spinner + 「加载中...」）；`require` 为数组时任一命中即放行；不命中渲染 `<Forbidden />`；命中渲染 `children`。
  - `<Forbidden />`：403 提示页，按钮「返回工作台」→ `useNavigate()('/')`。

- [ ] **Step 1: 实现 `Forbidden.tsx`**

按 `ui-design-plan.md` 1.5 布局与文案：lucide `ShieldAlert` 图标、H1「无权限访问」、说明文案、主按钮「返回工作台」；放在 `DashboardLayout` 内容区（页面自身不加 `min-h-screen`，用 `flex` 居中）。

- [ ] **Step 2: 实现 `PermissionGuard.tsx`**

按 Interfaces 实现；数组时使用 `hasAny`，字符串时使用 `has`；`loading` 时渲染 `<div className="flex h-full min-h-[400px] items-center justify-center">` 加载指示。

- [ ] **Step 3: 构建检查**

Run: `cd app && npm run build`
Expected: 通过

- [ ] **Step 4: 提交**

```bash
git add app/src/components/PermissionGuard.tsx app/src/pages/Forbidden.tsx
git commit -m "frontend: 新增路由权限守卫与 403 提示页"
```

### Task 4: `client.ts` 403 / 401 业务码处理

**Files:**
- Modify: `app/src/services/api/client.ts`
- 参考: `ui-design-plan.md` 1.6

**Interfaces:**
- Produces:
  - `class ForbiddenError extends Error { code = 403 }`（导出，供页面捕获并提示「无权限执行此操作」）
  - `handleResponse` 顺序：HTTP 401 → 清 token 跳 `/login`（既有）；HTTP 非 ok → 抛 `API Error`；解析 JSON；`json.code === 403` → **触发全局 403 提示（调用 `notifyForbidden()`，见 Task 4b）** 并抛 `ForbiddenError(json.message || "无权限执行此操作")`（**不清 token、不跳转**）；`json.code === 401` → 清 token 跳 `/login` 并抛 `Unauthorized`；其他非 200 业务码 → 抛 `Error(json.message)`（既有）。

- [ ] **Step 1: 实现**

按 Interfaces 修改 `handleResponse`；新增并导出 `ForbiddenError`。保留现有 `tokenStorage`、`get/post/put/delete` 签名。为便于手动验收 403 链路，在 `client.ts` 末尾加开发环境挂载：`if (import.meta.env.DEV) (window as unknown as { __apiClient: typeof apiClient }).__apiClient = apiClient`（仅开发构建生效，不影响生产；验收完成后可保留作为开发调试入口，也可一并移除）。

- [ ] **Step 2: 构建与 Lint**

Run: `cd app && npm run build && npm run lint`
Expected: 通过

- [ ] **Step 3: 提交**

```bash
git add app/src/services/api/client.ts
git commit -m "frontend: client 处理业务码 403 与 401"
```

### Task 4b: 全局 403 提示（toast）落地

**Files:**
- Create: `app/src/components/ForbiddenToast.tsx`（或复用现有 shadcn toast 组件；若 `app/src/components/ui/` 中已有 sonner / toast，则用其 API）
- Modify: `app/src/services/api/client.ts`（引入 `notifyForbidden` 触发）
- Modify: `app/src/App.tsx`（在所有路由外层挂载 `ForbiddenToast`）

**Interfaces:**
- Consumes: `ForbiddenError`（Task 4）、`ui-design-plan.md` 1.6 的文案与 3 秒自动消失规范。
- Produces:
  - `export function notifyForbidden(): void`（`app/src/services/api/client.ts` 同文件导出，或独立小模块 `app/src/services/forbidden-bus.ts`）：向订阅者广播；无订阅者时静默（不抛错）。
  - `<ForbiddenToast />`：订阅 `notifyForbidden` 事件，显示右上角 `role="alert"` 提示「无权限执行此操作」，`setTimeout` 3 秒后隐藏；挂载位置覆盖所有受保护页面（放在 `App.tsx` 的 `<Routes>` 外层或 `DashboardLayout` 内）。

- [ ] **Step 1: 实现事件广播与 toast 组件**

`client.ts` 中 `handleResponse` 遇到 `json.code === 403` 时先调用 `notifyForbidden()` 再 `throw new ForbiddenError(...)`；`ForbiddenToast` 订阅并显示提示（带 `role="alert"`、固定右上角、3 秒自动隐藏、新事件重置计时器）。

- [ ] **Step 2: 在 App.tsx 挂载**

将 `<ForbiddenToast />` 放入 `App.tsx`（`<BrowserRouter>` 内、`<Routes>` 外，或用 `DashboardLayout` 内挂载避免登录页出现）。

- [ ] **Step 3: 构建与 Lint**

Run: `cd app && npm run build && npm run lint`
Expected: 通过

- [ ] **Step 4: 提交**

```bash
git add app/src/components/ForbiddenToast.tsx app/src/services/api/client.ts app/src/App.tsx
git commit -m "frontend: 业务码 403 全局提示 toast"
```

### Task 5: 应用装配（App.tsx）与 `DashboardLayout` 菜单门控

**Files:**
- Modify: `app/src/App.tsx`
- Modify: `app/src/layouts/DashboardLayout.tsx`

**Interfaces:**
- Consumes: `PermissionProvider`、`PermissionGuard`、`usePermission`。
- Produces:
  - `App.tsx`：`<Route path="/" element={<AuthGuard><PermissionProvider><DashboardLayout /></PermissionProvider></AuthGuard>}>`；各路由元素包 `<PermissionGuard require="...">`（按 1.4 表）。
  - `DashboardLayout.tsx`：`menuItems` 增加 `permission?: string`；渲染时 `!item.permission || has(item.permission)` 才渲染；`systemMenuItems` 仅在 `hasAny(['user:list','role:list','permission:list'])` 时渲染整个「系统设置」分组（含标题）；系统子项按各自权限码过滤（API密钥 / 审计日志 / 告警规则 / 系统配置无权限码，随分组显示）。

- [ ] **Step 1: 修改 `App.tsx`**

按 1.4 表为每个路由包 `PermissionGuard`；`PermissionProvider` 置于 `AuthGuard` 内、`DashboardLayout` 外。

- [ ] **Step 2: 修改 `DashboardLayout.tsx`**

按 Interfaces 实现菜单门控；保留现有面包屑逻辑；不改视觉样式。

- [ ] **Step 3: 构建与 Lint**

Run: `cd app && npm run build && npm run lint`
Expected: 通过（注意 `noUnusedLocals`）

- [ ] **Step 4: 提交**

```bash
git add app/src/App.tsx app/src/layouts/DashboardLayout.tsx
git commit -m "frontend: 路由与菜单按权限门控"
```

### Task 6: 登出调用服务端接口

**Files:**
- Modify: `app/src/services/api/auth.ts`
- Modify: `app/src/services/mock/auth.ts`
- Modify: `app/src/layouts/DashboardLayout.tsx`

**Interfaces:**
- Produces:
  - `apiAuthService.logout(): Promise<void>`：先 `await apiClient.post('/auth/logout')`（携带 token）；`finally` 中 `tokenStorage.remove()` 与 `localStorage.removeItem('user')`；接口失败不阻塞本地清理。
  - `mockAuthService.logout(): Promise<void>`：清本地存储后 resolve。
  - `authService.logout()` 在两种模式下均为 `Promise<void>`。
  - `DashboardLayout` 登出处理改为 `try { await authService.logout() } finally { navigate('/login') }`（保证 `POST /auth/logout` 网络失败 / 403 等任何异常时也会跳转登录页；事件处理器外层用 `void` 包裹避免未处理 Promise）。

- [ ] **Step 1: 修改 `api/auth.ts`**

导入 `apiClient`（注意 `api/auth.ts` 当前只导入 `tokenStorage`；`apiClient` 来自 `./client`）。`logout` 改为异步并按 Interfaces 实现。

- [ ] **Step 2: 修改 mock 与 `DashboardLayout`**

`mockAuthService.logout` 改为 async；`DashboardLayout` 的退出菜单项调用改为 await 后跳转。

- [ ] **Step 3: 构建与 Lint**

Run: `cd app && npm run build && npm run lint`
Expected: 通过

- [ ] **Step 4: 提交**

```bash
git add app/src/services/api/auth.ts app/src/services/mock/auth.ts app/src/layouts/DashboardLayout.tsx
git commit -m "frontend: 登出调用服务端接口"
```

### Task 7: 页面按钮级门控

**Files:**
- Modify: 各业务 / 系统页面组件（按 `ui-design-plan.md` 3.4 清单）
  - `app/src/pages/system/Users.tsx`、`Roles.tsx`、`Permissions.tsx`
  - `app/src/pages/agent/*`、`model/*`、`prompt/*`、`knowledge/*`、`tool/*`
- 参考: `ui-design-plan.md` 3.4 按钮与权限码对照表

**Interfaces:**
- Consumes: `usePermission()` → `has(code)`。
- Produces: 按钮条件渲染；不改变既有 API 调用逻辑。

- [ ] **Step 1: 系统管理页面按钮门控**

按 `ui-design-plan.md` 3.3 的映射，用 `has(...)` 包裹对应按钮（新建 / 删除 / 分配角色 / 分配权限 / 编辑）；`operator` 进入时页面已被 `PermissionGuard` 拦截为 403，但按钮门控仍完整实现，以便未来新角色。

- [ ] **Step 2: 业务页面按钮门控**

按 `ui-design-plan.md` 3.4 映射，为 Agent / 模型 / 供应商 / Prompt / 知识库 / 工具页面的新建 / 编辑 / 删除 / 启停 / 发布 / 回滚 / 上传 / 重试 / 检索测试按钮加 `has(code)` 条件。

- [ ] **Step 3: 构建与 Lint**

Run: `cd app && npm run build && npm run lint`
Expected: 通过

- [ ] **Step 4: 提交**

```bash
git add app/src/pages
git commit -m "frontend: 业务与系统页面按钮权限门控"
```

### Task 8: 验收（构建 + 浏览器手动测试，真实模式与 Mock 模式）

**Files:**
- 无代码改动（验证任务）
- 参考: `docs/prd/PROJECT_SPEC_V2.md` 7.3、`ui-design-plan.md` 1.3

**Interfaces:**
- Consumes: 以上任务全部产物；后端 RBAC V2 已落地（auth/user/role/permission + 9 router + init_data.py）。

- [ ] **Step 1: 构建与 Lint**

Run: `cd app && npm run build && npm run lint`
Expected: 0 error

- [ ] **Step 2: 启动前后端，真实模式手动验收（`VITE_USE_MOCK=false`）**

| 验收项 | 操作 | 预期 |
|---|---|---|
| admin 菜单 | `admin / 123456` 登录 | 侧边栏含「系统设置」分组 |
| operator 菜单 | `operator / 123456` 登录 | 侧边栏**不出现**「系统设置」分组（无空标题） |
| operator 路由 403 | operator 手动输入 `/system/users` | 显示 403 提示页，**不跳 `/login`**，菜单仍是 operator 菜单 |
| operator 业务按钮 | 进入 Agent 页面 | 能看到并使用「新建」「删除」 |
| 刷新恢复 | 刷新 `/agents` | 权限恢复，无菜单闪烁（先 loading 再渲染） |
| 无权限接口 403 | 用 `npm run dev`（DEV 模式）启动前端；operator 页面打开浏览器控制台执行 `await window.__apiClient.get('/users')`（开发构建已挂载，请求经过 `client.ts` 同一处理链），或在页面操作中触发一个无权限接口 | 右上角出现 toast「无权限执行此操作」，**不跳登录页**，3 秒后消失 |
| 登出 | 点击退出登录 | 调 `POST /auth/logout` 成功；再带旧 token 请求会 401 并跳登录页 |

- [ ] **Step 3: Mock 模式验收（`VITE_USE_MOCK=true`）**

| 验收项 | 操作 | 预期 |
|---|---|---|
| mock operator | 用户名 `operator` 登录 | 看不到系统设置分组；直接访问 `/system/users` 显示 403 |
| mock admin | 用户名 `admin` 登录 | 可见系统设置分组 |
| mock 刷新 | 刷新 `/agents` | 权限恢复无闪烁 |

- [ ] **Step 4: 记录结果**

在 PR 描述或验收记录中逐项勾选；任何一项失败回到对应任务修复后重新验证。

---

## 四、验收清单

- [ ] operator 登录后侧边栏不含「系统设置」分组
- [ ] operator 手动访问 `/system/users` → 403 提示页，不跳登录页
- [ ] operator 在 Agent 页面能看到并使用「新建」「删除」
- [ ] 前端调用无权限接口 → 提示「无权限执行此操作」，不跳登录页
- [ ] 刷新页面后权限正确恢复，无菜单闪烁
- [ ] Mock 模式（`VITE_USE_MOCK=true`）下门控同样生效
- [ ] `/users/me` 走 `apiClient`，不走 `rawGet` / `rawPost`
- [ ] `npm run build` 与 `npm run lint` 通过
