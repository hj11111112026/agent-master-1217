# 总体架构实施计划（RBAC V2）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在现有前后端分离架构上落地 RBAC V2 的授权基础设施：全部受保护接口默认需要登录，逐接口按 `模块:动作` 权限码校验，默认拒绝（deny-by-default）。

**Architecture:** 前端为 React 19 + TypeScript + Vite 的 PC 端 SPA，独立于后端部署，通过 `/api/v1` 的 JSON API 通信。后端为 Python 3.13 + FastAPI 服务，按 `src/modules/*` 五件套分层（model / schema / repository / service / api），共享能力位于 `src/core`。授权采用两层兜底：router 级 `get_current_user` 强制登录，接口级 `require_permission(code)` 做细粒度判定；判定依据是纯 RBAC（用户→角色→权限），不读取 `is_superuser`。

**Tech Stack:** React 19、TypeScript、Vite、React Router 7；Python 3.13、FastAPI、SQLAlchemy 2.0 async、Pydantic v2；本地 SQLite（`chenguang.db`）+ fakeredis，生产 MySQL 8.4 + Redis + MinIO。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`

## 全局约束

- 前后端分离：没有移动端（鸿蒙 / Android / iOS），没有微信小程序；前端仅 PC Web。
- 统一响应格式 `{code, message, data}`；业务异常由 `BizException` 抛出，HTTP 状态码固定 200。
- 无权限响应：`{"code": 403, "message": "无权限执行此操作", "data": null}`；未登录 / 失效 token：`code = 401`。
- 权限码格式 `模块:动作`，多词动作用连字符（如 `user:assign-role`），共 45 个；不实现 `agent:*` 通配匹配。
- 判定只遍历 `user.roles[].permissions[].code`，**不检查 `is_superuser`**。
- 所有 9 个业务 / 管理 router 必须挂 router 级登录依赖；接口级权限码逐接口显式挂载。
- 公开接口（无需登录）：`GET /health`、`POST /api/v1/auth/login`、`GET /api/v1/captcha`、`POST /api/v1/captcha`。
- 仅登录、无权限码（白名单，测试中显式声明）：`GET /api/v1/users/me`、`POST /api/v1/auth/logout`。
- `start.bat` 保持 GBK + CRLF，本版不改动它。
- 本版不做权限缓存、不做 refresh token（JWT 有效期仍为 30 分钟）。
- 不生成任何代码到本计划文中；本目录只放设计 / 计划文档。

## Review Focus

以下输入 / 失败模式在 PRD 中隐含、也是最可能出问题的情况，按顺序列出；每条均已由下列测试覆盖：

1. **持有有效 token 的 operator 调用任意系统管理接口** → 预期业务码 403 且 HTTP 200，前端不得被踢回登录页；由 `test_operator_system_endpoint_returns_403` 与前端 403 分支任务共同覆盖。
2. **被降权的用户（移除角色 / 移除权限）在 token 未过期时继续操作** → 预期下一次请求立即生效为 403（不缓存）；由 `test_role_removal_immediately_revokes_permission` 覆盖。
3. **`is_superuser=True` 但没有任何 RBAC 角色的用户** → 预期同样被拒绝，不能走后门；由 `test_superuser_flag_is_ignored` 覆盖。
4. **漏挂权限码的受保护接口**（未来新增接口时）→ 预期最坏只降级为「必须登录」而不是匿名可调；由全路由覆盖矩阵测试 `test_all_routes_have_expected_protection` 覆盖。
5. **登出后同一 token 再次调用任意接口** → 预期 401；由 `test_logout_invalidates_token` 覆盖。

---

## 一、架构总览

```
┌──────────────────────────────────────────────┐
│  浏览器（PC，仅桌面端）                         │
│  React 19 + TypeScript + Vite (app/)          │
│  ├─ AuthGuard  ── 未登录跳转 /login             │
│  ├─ PermissionProvider ── /users/me 拉权限      │
│  ├─ DashboardLayout ── 菜单按权限渲染            │
│  └─ apiClient ── Bearer token / 403 分支        │
└──────────────────────┬───────────────────────┘
                       │ HTTP JSON  /api/v1
                       │ Authorization: Bearer <jwt>
┌──────────────────────▼───────────────────────┐
│  FastAPI 服务（src/main.py）                   │
│  ├─ LoggingMiddleware / CORS                  │
│  ├─ core.deps.get_current_user                │
│  │    └─ verify_jwt → jti → Redis 黑名单       │
│  ├─ core.permissions.require_permission(code) │
│  └─ modules/* 五件套                           │
│        api → service → repository → model     │
├──────────────────────────────────────────────┤
│  基础设施                                       │
│  ├─ SQLite chenguang.db（本地） / MySQL（生产） │
│  ├─ fakeredis（本地进程内） / Redis（生产）      │
│  └─ MinIO（知识库文档）                         │
└──────────────────────────────────────────────┘
```

### 1.1 前端架构（`app/`）

| 层 | 位置 | 职责 |
|---|---|---|
| 路由 | `app/src/App.tsx` | 路由表；V2 增加路由级权限守卫（见 `frontend-permission-plan.md`） |
| 布局 | `app/src/layouts/DashboardLayout.tsx` | 侧边栏菜单按权限渲染；登出调用后端 |
| 权限状态 | `app/src/contexts/PermissionContext.tsx` | 登录后拉取 `/users/me`，提供 `permissions` / `loading` |
| 权限判定 | `app/src/hooks/usePermission.ts` | `has(code)`、`hasAny(codes)` |
| API 层 | `app/src/services/api/client.ts` | 统一注入 Bearer token；处理 401 / 403 业务码 |
| 服务切换 | `app/src/services/config.ts` | `VITE_USE_MOCK` 切换 mock / 真实 API |

### 1.2 后端架构（`src/`）

| 层 | 位置 | 职责 |
|---|---|---|
| 配置 | `src/core/config.py` | pydantic-settings 单例；V2 新增 JWT 配置 |
| 认证依赖 | `src/core/deps.py` | `get_current_user`、`PageParams`；V2 增加 Redis 黑名单校验 |
| 授权核心 | `src/core/permissions.py`（新增） | `get_permission_codes`、`has_permission`、`require_permission` |
| 异常 | `src/core/exceptions.py` | `BizException` 与错误码常量；V2 新增 403 |
| JWT 工具 | `src/utils/jwt_utils.py` | 签发 / 校验 token；V2 增加 `jti` 并外置密钥 |
| 业务模块 | `src/modules/<module>/` | `model.py` / `schema.py` / `repository.py` / `service.py` / `api.py` |
| 基础设施 | `src/infra/` | `database.py`、`redis_cache.py`、MinIO 客户端 |

模块清单：`user`、`auth`、`captcha`、`permission`、`role`、`provider`、`model`、`prompt`、`knowledge`、`tool`、`agent`。
全部路由在 `src/main.py` 以 `/api/v1` 前缀注册。

### 1.3 请求认证授权时序

```mermaid
sequenceDiagram
    participant C as 前端 apiClient
    participant R as FastAPI 路由
    participant D as get_current_user
    participant P as require_permission
    participant DB as 数据库
    participant RD as Redis

    C->>R: HTTP 请求 + Bearer token
    R->>D: 解析 token
    D->>D: verify_jwt → payload（含 jti）
    D->>RD: EXISTS auth:blacklist:{jti}
    RD-->>D: 0
    D->>DB: 按 sub 查 User（selectin 加载 roles→permissions）
    DB-->>D: User
    D-->>R: User
    R->>P: 检查权限码（若接口挂了 require_permission）
    P->>P: 遍历 user.roles[].permissions[].code
    alt 无权限码
        P-->>C: HTTP 200 {"code":403,"message":"无权限执行此操作","data":null}
    else 有权限
        P-->>R: 放行
        R-->>C: HTTP 200 {"code":200,...}
    end
```

### 1.4 两层兜底授权机制

| 层 | 挂载位置 | 作用 | 漏挂后果 |
|---|---|---|---|
| 第一层：router 级登录 | 9 个 router 的 `APIRouter(..., dependencies=[Depends(get_current_user)])` | 整个 router 至少要求登录 | 该 router 任何接口匿名可调（构建期即可发现） |
| 第二层：接口级权限码 | 72 个接口的 `dependencies=[Depends(require_permission("模块:动作"))]` | 校验具体权限码 | 仅降级为「要求登录」，不会匿名可调 |

- `require_permission(code)` 返回的依赖函数本身也依赖 `get_current_user`；FastAPI 对同一请求内相同依赖只执行一次，因此 router 级与接口级同时挂载不会重复查询用户。
- `require_permission(code)` 返回的函数必须带一个可读属性 `permission_code`（值为 `code`），供测试遍历路由时提取和断言。
- 白名单接口（`GET /users/me`、`POST /auth/logout`）只有登录要求、没有权限码；其中 `/users/me` 由 user router 级依赖提供登录校验，`/auth/logout` 因 `/auth` router 保持公开而在接口上显式 `Depends(get_current_user)`。两者在 `testing-plan.md` 的期望矩阵中显式声明为「仅登录」。

### 1.5 权限码分布（45 个）

| 分组 | 模块 | 权限码数 | 覆盖接口数 | 角色 |
|---|---|---|---|---|
| 业务模块 | agent | 6 | 10 | admin + operator |
| 业务模块 | provider | 5 | 6 | admin + operator |
| 业务模块 | model | 4 | 5 | admin + operator |
| 业务模块 | prompt | 5 | 8 | admin + operator |
| 业务模块 | knowledge | 6 | 15 | admin + operator |
| 业务模块 | tool | 6 | 8 | admin + operator |
| 系统管理 | user | 4 | 7（另 1 个白名单） | 仅 admin |
| 系统管理 | role | 5 | 7 | 仅 admin |
| 系统管理 | permission | 4 | 6 | 仅 admin |
| **合计** | | **45** | **72（+2 白名单 +3 公开 = 77）** | |

### 1.6 响应契约

| 场景 | HTTP 状态 | 响应体 |
|---|---|---|
| 成功 | 200 | `{"code": 200, "message": "success", "data": ...}` |
| 未登录 / token 过期 / 已登出 | 200 | `{"code": 401, "message": "未登录或 token 已过期", "data": null}` |
| 已登录但无权限 | 200 | `{"code": 403, "message": "无权限执行此操作", "data": null}` |
| 业务异常 | 200 | `{"code": <业务码>, "message": "...", "data": null}` |
| 未登录（无 Authorization 头） | 200 | `{"code": 401, "message": "未登录或 token 已过期", "data": null}`（需将 `oauth2_scheme` 改为 `auto_error=False`，见 auth-plan Task 3） |

> 说明：后端一律 HTTP 200，前端按业务码分流。`client.ts` 遇到业务码 403 只提示、不跳登录页；遇到业务码 401 与 HTTP 401 一致，清 token 并跳登录页。
>
> **注意（现状缺口）**：现有 `oauth2_scheme = OAuth2PasswordBearer(tokenUrl=...)` 默认 `auto_error=True`，缺少 Authorization 头时 FastAPI 直接返回 HTTP 401 `{"detail":"Not authenticated"}`，**没有 `code` 字段**，与上表不符。v2 需在 `auth-plan.md` Task 3 中将 `oauth2_scheme` 改为 `auto_error=False`，并在 `get_current_user` 中 `token is None` 时抛 `BizException(code=401, message="未登录或 token 已过期")`，使所有"未登录 → 200 + code 401"的断言成立。

### 1.7 部署拓扑

| 环境 | 前端 | 后端 | 数据库 | 缓存 |
|---|---|---|---|---|
| 本地开发 | `npm run dev`（5173） | `uvicorn src.main:app --port 8080 --reload` | SQLite 文件 `chenguang.db` | fakeredis（进程内单例） |
| 生产 | Vite 构建产物（静态托管） | uvicorn 多 worker | MySQL 8.4 | Redis |

> 已知限制：本地 fakeredis 为进程内单例，多 worker / `--reload` 多进程下 token 黑名单不跨进程共享；生产切真实 Redis 后无此问题。该限制在代码注释与 README 中显式标注。

### 1.8 关键决策（ADR 摘要）

| 决策点 | 选择 | 理由 |
|---|---|---|
| 授权校验位置 | 两层兜底 | 起点是 76/76 全开放，需要 deny-by-default |
| 判定依据 | 纯 RBAC，忽略 `is_superuser` | 保证 admin 也能被降权 |
| 权限码粒度 | `模块:动作`，无通配 | 能表达「只能看不能改」；admin 逐条列全 |
| 403 响应 | HTTP 200 + 业务码 403 | 与现有业务异常约定一致；避免触发前端 HTTP 401 逻辑 |
| 权限获取时机 | `/users/me` 扩展返回 | 职责单一；刷新可恢复 |
| 登出 | 服务端黑名单（Redis，TTL=剩余有效期） | 企业平台需服务端作废凭证 |
| 权限缓存 | 本版不做 | `selectin` 已一次性加载，收益低 |
| 种子数据 | 删库重建 | 避免旧 `agent:*` 通配码残留 |

---

## 二、任务分解

### Task 1: 授权核心模块 `src/core/permissions.py`

**Files:**
- Create: `src/core/permissions.py`
- Test: `test/test_permissions_unit.py`

**Interfaces:**
- Consumes: `src.modules.user.model.User`（其 `roles`、`Role.permissions` 均为 `lazy="selectin"`）；`src.core.deps.get_current_user`；`src.core.exceptions.BizException`。
- Produces（后续所有模块计划依赖以下精确签名）:
  - `get_permission_codes(user: User) -> set[str]`：遍历 `user.roles` → `role.permissions` → `perm.code`，返回去重集合；不读 `is_superuser`。
  - `has_permission(user: User, code: str) -> bool`：`code in get_permission_codes(user)`。
  - `require_permission(code: str) -> Callable`：返回一个异步依赖函数，签名为 `async def dependency(current_user: User = Depends(get_current_user)) -> None`；无权限时抛 `BizException(code=403, message="无权限执行此操作")`；返回的函数对象带属性 `permission_code = code`。
  - 模块级常量 `PERMISSION_DENIED_MESSAGE = "无权限执行此操作"`。

- [ ] **Step 1: 写单元测试（先失败）**

`test/test_permissions_unit.py` 用例与断言：

| 用例 | 构造 | 断言 |
|---|---|---|
| `test_collects_and_dedupes_codes` | User 有两个 Role，共享同一个 Permission 码 | `get_permission_codes` 返回去重后的集合，大小等于唯一码数量 |
| `test_has_permission_true_and_false` | 用户拥有 `agent:list` | `has_permission(user, "agent:list") is True`；`has_permission(user, "agent:create") is False` |
| `test_superuser_flag_is_ignored` | `User(is_superuser=True)`，无角色 | `get_permission_codes(user) == set()`；`has_permission(..., "agent:list") is False` |
| `test_require_permission_allows` | 用户拥有 `agent:create`；`dep = require_permission("agent:create")` | `await dep(user)` 不抛异常 |
| `test_require_permission_denies_403` | 用户只有 `agent:list`；`dep(user)` | 抛 `BizException`，`exc.code == 403`，`exc.message == "无权限执行此操作"` |
| `test_dependency_exposes_permission_code` | `dep = require_permission("agent:create")` | `dep.permission_code == "agent:create"` |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_permissions_unit.py -v`
Expected: `ModuleNotFoundError: No module named 'src.core.permissions'`（失败）

- [ ] **Step 3: 实现 `src/core/permissions.py`**

按 Interfaces 中三个函数与一个常量实现。注意：依赖函数使用 `Depends(get_current_user)` 作为默认参数；不要引入 `is_superuser` 分支；不要做通配匹配。`require_permission` 中 `BizException(code=403, message=PERMISSION_DENIED_MESSAGE)` 可先使用字面量 `403` / `"无权限执行此操作"`（与 Task 2 的 `ERROR_CODE_403` / `ERROR_MSG_403` 值一致；Task 2 落地后可改为引用常量，行为不变）。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_permissions_unit.py -v`
Expected: 6 passed

- [ ] **Step 5: 提交**

```bash
git add src/core/permissions.py test/test_permissions_unit.py
git commit -m "rbac: 新增授权核心模块 permissions"
```

### Task 2: 403 错误码常量与响应消息

**Files:**
- Modify: `src/core/exceptions.py`
- Test: `test/test_permissions_unit.py`（追加断言）

**Interfaces:**
- Produces:
  - `ERROR_CODE_403 = 403`
  - `ERROR_MSG_403 = "无权限执行此操作"`
- 既有 `BizException(code, message)` 与异常处理器不改动；`register_exception_handlers` 仍返回 HTTP 200。

- [ ] **Step 1: 追加测试**

在 `test/test_permissions_unit.py` 新增 `test_error_code_403_constant`：导入 `ERROR_CODE_403`、`ERROR_MSG_403`，断言 `ERROR_CODE_403 == 403` 且 `ERROR_MSG_403 == "无权限执行此操作"`。

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_permissions_unit.py::test_error_code_403_constant -v`
Expected: `ImportError`（失败）

- [ ] **Step 3: 修改 `src/core/exceptions.py`**

在现有 400 / 404 / 500 常量旁新增 `ERROR_CODE_403` 与 `ERROR_MSG_403`，值严格按 Interfaces。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_permissions_unit.py -v`
Expected: 7 passed

- [ ] **Step 5: 提交**

```bash
git add src/core/exceptions.py test/test_permissions_unit.py
git commit -m "rbac: 新增 403 无权限错误码常量"
```

### Task 3: 架构验收 — 模块依赖与全局覆盖

**Files:**
- Modify: 无（仅验证）
- Test: `test/test_authorization.py`（在 `testing-plan.md` 中落地全路由覆盖矩阵）

**Interfaces:**
- Consumes: 以上两个任务的 `require_permission` / 403 常量；各模块计划的 router 挂载结果。

- [ ] **Step 1: 确认无循环导入**

Run: `python -c "import src.main"`
Expected: 无输出、退出码 0。若出现循环导入，检查 `src/core/permissions.py` 只导入 `src.modules.user.model.User`（不要反向被 user.model 导入）。

- [ ] **Step 2: 运行全局授权覆盖矩阵测试（依赖 testing-plan.md 的 Task 2）**

Run: `pytest test/test_authorization.py -v`
Expected: 全部通过；每个受保护路由都同时带 `get_current_user` 与至少一个 `permission_code`，白名单 2 条显式豁免。

- [ ] **Step 3: 提交（若本任务无文件改动则跳过）**

本任务仅做验收门禁；若发现遗漏，回到对应模块计划补齐后提交相应模块。
