# 测试基础设施实施计划（testing）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 补齐后端授权路径测试的基础设施与用例：独立测试库 fixture、`httpx.AsyncClient` 应用 fixture、已登录用户 token fixture，以及未登录 / 无权限 / 有权限 / 白名单 / 登出失效 / 角色权限集合 / 全路由覆盖矩阵的自动化测试。

**Architecture:** 新增 `test/conftest.py`：用独立的临时 SQLite 引擎（`sqlite+aiosqlite://` 内存或临时文件）建表并覆盖 `get_db` 依赖（`app.dependency_overrides`），同时清空 / 隔离 fakeredis 客户端，保证不污染 `chenguang.db`。`client` fixture 返回 `httpx.AsyncClient(transport=ASGITransport(app), base_url="http://test")`。`admin_token` / `operator_token` fixture 直接签发 JWT（走 `encode_jwt`）。`test/test_authorization.py` 负责全路由覆盖矩阵与跨模块授权断言。

**Tech Stack:** pytest 9、pytest-asyncio 1.3（`@pytest.mark.asyncio`）、httpx 0.28（`ASGITransport`）、SQLAlchemy 2.0 async、aiosqlite、fakeredis。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（7.4）

## 全局约束

- 测试不依赖 `chenguang.db`，可独立运行；用 `tmp_path` 下的 SQLite 文件或内存库 + `Base.metadata.create_all`。
- 每个测试函数的 DB 状态独立（function-scope fixture 建表 / 清表）；`get_db` 用 `app.dependency_overrides` 指向测试 session。
- fakeredis 为进程内单例（`src.infra.redis_cache._redis_client`）：conftest 在每个测试前 `await redis_client.flushall()`，避免黑名单跨测试泄漏。
- 测试使用 `pytest.ini`（必做，见 Task 3）：`asyncio_mode = auto`、`asyncio_default_fixture_loop_scope = function`；异步测试仍保留 `@pytest.mark.asyncio` 标记以兼容。
- requirements.txt 为 UTF-16/BOM 编码，如需改动必须用脚本按原编码写回；当前已声明 `pytest==9.0.2`、`pytest-asyncio==1.3.0`、`httpx==0.28.1`、`aiosqlite==0.22.1`（经查已存在，无需新增依赖）。
- 测试命名：`test/test_<module>_module.py`、`test/test_authorization.py`、`test/test_permissions_unit.py`、`test/test_seed_data.py`。
- 白名单接口在测试中显式声明为「预期无权限码」，不是「待补」。

## Review Focus

1. **测试污染生产库**：如果 `get_db` 未被覆盖，测试会读写 `chenguang.db`；由 `test_conftest_uses_isolated_database` 断言测试 session 的引擎 URL 不指向 `chenguang.db` 覆盖。
2. **令牌黑名单跨测试泄漏**：`flushall` 在 fixture 中执行；由登出后测试与下一个测试的 `/users/me` 200 断言覆盖。
3. **测试顺序依赖**：所有测试通过 fixture 自建 admin / operator 用户与角色，不依赖 `init_data.py` 的输出；由「测试可独立运行，不依赖手工准备数据」用例覆盖。
4. **全路由矩阵漏检**：矩阵测试遍历 `app.routes`，断言每个 `/api/v1/*` 路由要么带登录依赖，要么在公开清单；受保护路由要么带 `permission_code`，要么在白名单；由 `test_all_routes_have_expected_protection` 覆盖。
5. **business 403 的 HTTP 状态**：断言 `resp.status_code == 200` 且 `resp.json()["code"] == 403`，防止未来有人改成 HTTP 403 破坏前端约定。

---

## 一、模块架构

```
test/
├── conftest.py                 ← 新增：engines / session / redis cleanup / client / admin_token / operator_token / admin_user / operator_user
├── test_permissions_unit.py    ← permissions 单元测试（架构计划）
├── test_authorization.py       ← 新增：全路由覆盖矩阵 + 跨模块授权断言
├── test_seed_data.py           ← 种子数据测试（init-data-plan）
├── test_jwt_config.py          ← jti / 密钥外置（auth-plan）
├── test_jwt.py                 ← 既有（扩展 jti 用例）
├── test_auth_blacklist.py      ← 黑名单（auth-plan）
├── test_auth_logout.py         ← 登出（auth-plan）
├── test_user_module.py / role / permission / provider / model / prompt / knowledge / tool / agent  ← 各模块测试
└── 既有 test_sample / test_async_sample / test_password / test_jwt / test_file_uploader
```

### 1.1 conftest fixture 契约

| fixture | 类型 | 说明 |
|---|---|---|
| `engine` | `AsyncEngine` | `create_async_engine(f"sqlite+aiosqlite:///{tmp_path}/test.db")`；函数级 |
| `db_session` | `AsyncSession` | 建表后产出一个 session；`Base.metadata.create_all` 在 `engine.begin()` 中执行 |
| `client` | `httpx.AsyncClient` | 在 `app.dependency_overrides[get_db] = override_get_db` 后创建；测试结束清 overrides |
| `redis_client` | fakeredis 实例 | 来自 `src.infra.redis_cache.get_redis_client()`；fixture 结束时 / 开始时 `flushall` |
| `admin_token` | `str` | 用 `encode_jwt({"sub": str(admin_user.id), "username": "admin", "email": "admin@example.com"})` 签发 |
| `operator_token` | `str` | 同上，operator 用户 |
| `admin_user` | `User` | 已持久化：`is_superuser=True`，`admin` 角色（45 权限） |
| `operator_user` | `User` | 已持久化：`is_superuser=False`，`operator` 角色（32 权限） |
| `seed_roles` | 辅助函数 | 按 `PERM_DEFS` / `ROLE_PERMISSION_CODES` 建角色与权限（复用 `init_data.py` 常量，或直接构造 45 个权限码） |

- `seed_roles` 直接 import `init_data.PERM_DEFS` / `ROLE_PERMISSION_CODES`（或 `BUSINESS_PERM_CODES` / `SYSTEM_PERM_CODES`）在测试库内自建数据，**不依赖 `init_data.py` 已执行**，也不污染 `chenguang.db`，保证「测试可独立运行」。
- `override_get_db`：**每次请求创建新的测试 session**（同一个测试 engine，`async_sessionmaker(engine, expire_on_commit=False)`），与生产 `get_db` 一致地在 `yield` 后 `commit()`、异常时 `rollback()`，请求结束 `close()`。每个测试函数结束由 fixture 清空 / 删除测试库，避免 identity map 复用导致「移除角色立即生效」类测试误判。
- 所有需要登录的测试通过 `headers={"Authorization": f"Bearer {token}"}` 传递。

### 1.2 测试分层

| 层 | 文件 | 作用 |
|---|---|---|
| 单元 | `test_permissions_unit.py` | `get_permission_codes` / `has_permission` / `require_permission` 纯逻辑（无 DB / 无 HTTP） |
| 模块集成 | `test_<module>_module.py` × 9 | 每个 router 的匿名 401、operator 403（系统模块）/ 200（业务模块）、router 权限码属性、核心流程；9 个模块为 user / role / permission / provider / model / prompt / knowledge / tool / agent（auth 单独由 `test_auth_*.py` 覆盖） |
| 跨模块 | `test_authorization.py` | 全路由覆盖矩阵、白名单、角色权限集合、即时失效、superuser 忽略 |
| 认证 | `test_auth_*.py`、`test_jwt_config.py` | 黑名单、登出、jti、配置外置 |
| 种子 | `test_seed_data.py` | 45 权限码 / 角色授权 / 幂等 |

---

## 二、数据库 / 存储模型（测试库）

```mermaid
erDiagram
    users ||--o{ user_roles : user_id
    roles ||--o{ user_roles : role_id
    roles ||--o{ role_permissions : role_id
    permissions ||--o{ role_permissions : permission_id
```

- 测试库 = 生产同一套 ORM 模型（`Base.metadata`），不新增表；每个测试函数独立建表 / 清空。

---

## 三、界面设计

无（测试基础设施）。前端手动验收见 `frontend-permission-plan.md` Task 8。

---

## 四、任务分解

### Task 1: `test/conftest.py` 测试基础设施

**Files:**
- Create: `test/conftest.py`
- Test: `test/test_authorization.py::test_conftest_uses_isolated_database`（在 Task 2）

**Interfaces:**
- Produces: 1.1 表中的全部 fixture（名称、类型固定，各模块测试依赖这些名称）。

- [ ] **Step 1: 编写 conftest**

使用 `pytest_asyncio.fixture`（配合 Task 3 新增的 `pytest.ini`：`asyncio_mode = auto`）。`client` 用 `httpx.ASGITransport(app=app)`（httpx 0.28）。`app` 从 `src.main` 导入。**测试 engine 创建后必须调用 `src.infra.database.enable_sqlite_foreign_keys(engine)`**（见 `database-design-plan.md` Task 1b），否则 SQLite 默认 `PRAGMA foreign_keys=0`，级联删除 / SET NULL 相关测试全部失效。`dependency_overrides[get_db]` 的实现需 `yield` 一个测试 session 并在结束后 `rollback()`；`override_get_db` 按 1.1 的说明每次请求新建 session 并 commit。

- [ ] **Step 2: 确认现有测试不被 conftest 破坏**

Run: `pytest test/test_jwt.py test/test_password.py test/test_sample.py -v`
Expected: 既有测试仍通过（conftest 的 fixture 不被它们使用）

- [ ] **Step 3: 提交**

```bash
git add test/conftest.py
git commit -m "test: 新增后端测试基础设施 conftest"
```

### Task 2: 全路由覆盖矩阵 `test/test_authorization.py`

**Files:**
- Create: `test/test_authorization.py`

**Interfaces:**
- Consumes: `client`、`admin_token`、`operator_token`、`admin_user`、`operator_user`、`db_session`、`redis_client` fixtures；`src.main.app.routes`；`src.core.permissions.require_permission`。

**期望矩阵常量（在测试文件顶部显式声明）：**

```python
PUBLIC_ROUTES = {
    ("GET", "/health"),
    ("POST", "/api/v1/auth/login"),
    ("GET", "/api/v1/captcha"),
    ("POST", "/api/v1/captcha"),
}
LOGIN_ONLY_ROUTES = {          # 白名单：仅登录，无权限码
    ("GET", "/api/v1/users/me"),
    ("POST", "/api/v1/auth/logout"),
}
EXPECTED_CODES = {
    # 72 个受保护接口 → 权限码，按架构计划 1.5 的映射
    ("GET", "/api/v1/users"): "user:list",
    ...
}
```

- [ ] **Step 1: 写矩阵测试**

| 用例 | 断言 |
|---|---|
| `test_conftest_uses_isolated_database` | `db_session.bind.url` 不包含 `chenguang.db` |
| `test_all_routes_have_expected_protection` | 遍历 `app.routes`：对 `/api/v1/*` 与 `/health` 的每个 `(method, path)`：若在 `PUBLIC_ROUTES` 跳过；否则检查路由 `dependant.dependencies`（含 router 级）中包含 `get_current_user`；若不在 `LOGIN_ONLY_ROUTES`，必须包含至少一个 `permission_code` 属性非空的依赖，且该 code 等于 `EXPECTED_CODES[(method, path)]` |
| `test_protected_routes_count_matches_spec` | `len(EXPECTED_CODES) == 72`；`len(LOGIN_ONLY_ROUTES) == 2`；`len(PUBLIC_ROUTES) == 4`；统计口径：只计 `/api/v1/*` 与 `/health` 的业务路由（排除 FastAPI 内置 `/openapi.json`、`/docs`、`/docs/oauth2-redirect`、`/redoc`），非公开路由数（72 + 2）加上公开路由 4（含 `/health`）= 78 |
| `test_unauthenticated_all_protected_routes_return_401` | 对每个受保护路由（不含公开）不带 token 调用 → HTTP 200 且 `code == 401`（构造最小合法请求：路径参数用 `999999`，POST/PUT 用 `{}`）；`code == 403` 或不含 `code` 字段（如 HTTP 401 detail）都算失败 |
| `test_operator_system_endpoint_returns_403` | operator token 调 `GET /api/v1/users` → `resp.status_code == 200` 且 `resp.json()["code"] == 403` 且 `message == "无权限执行此操作"` |
| `test_admin_can_call_every_route_path` | admin token 对 72 个路由逐一调用（路径参数用 `999999` 之类不存在的 ID，避免误删种子用户；POST/PUT body 用 `{}`）→ 无 `code == 401` 或 `code == 403`（业务错误、HTTP 422 校验错误、HTTP 500 允许） |
| `test_operator_can_call_all_business_route_paths` | operator 对业务模块 52 个路由（agent 10 + provider 6 + model 5 + prompt 8 + knowledge 15 + tool 8）逐一调用（同上用不存在的 ID）→ 无一返回 `code == 401` 或 `code == 403` |
| `test_whitelist_routes_require_login_only` | 无 token 调 `/users/me`、`/auth/logout` → 401；operator token 调 `/users/me` → 200；operator 调 `/auth/logout` → 200 |
| `test_superuser_flag_is_ignored` | 构造 `is_superuser=True` 且无任何角色的用户 token 调 `GET /api/v1/users` → `code == 403` |
| `test_role_removal_immediately_revokes_permission` | operator 用户调 `/agents` 200 → 从 DB 删除其 `user_roles` 行 → 再调 `/agents` → 403 |
| `test_admin_role_has_45_and_operator_32` | 从测试库读取 `admin` / `operator` 角色权限数分别为 45 / 32 |
| `test_logout_invalidates_token` | 见 `auth-plan.md` Task 4（此处可引用或重复一条快速断言） |

- [ ] **Step 2: 运行**

Run: `pytest test/test_authorization.py -v`
Expected: 全部通过（依赖所有模块计划已完成；若某个模块尚未完成，对应用例失败，回到该模块计划补齐）

- [ ] **Step 3: 提交**

```bash
git add test/test_authorization.py
git commit -m "test: 新增全路由授权覆盖矩阵测试"
```

### Task 3: 测试运行方式与依赖确认

**Files:**
- 读取: `requirements.txt`（UTF-16/BOM，不改）
- Create: `pytest.ini`（必做）
- 内容约定：`[pytest]` 下 `asyncio_mode = auto` 与 `asyncio_default_fixture_loop_scope = function`

**Interfaces:**
- Consumes: 现有 requirements 已含 pytest / pytest-asyncio / httpx / aiosqlite。

- [ ] **Step 1: 确认测试依赖已声明**

用 Python 按 UTF-16 解码读取 `requirements.txt`，确认 `pytest`、`pytest-asyncio`、`httpx`、`aiosqlite` 均在。若缺失，用脚本按 UTF-16（`encoding="utf-16"`）追加并写回，保留原编码与 CRLF。

- [ ] **Step 2: 全量测试运行**

Run: `pytest -v`
Expected: 既有测试与新增测试全部通过（`test_file_uploader.py` 依赖本地 MinIO，若环境未启动 MinIO 会失败，标记为既有环境依赖，不在本版修复范围）

- [ ] **Step 3: 提交**

提交 `pytest.ini`：

```bash
git add pytest.ini
git commit -m "test: 新增 pytest 异步配置"
```

---

## 五、验收清单

- [ ] `test/conftest.py` 提供独立测试库、`httpx.AsyncClient`、已登录 token fixtures
- [ ] 测试依赖（pytest / pytest-asyncio / httpx / aiosqlite）已声明
- [ ] 未登录访问受保护接口 → 401（全量 72 个路由矩阵）
- [ ] 已登录但无权限 → 业务码 403（HTTP 200）
- [ ] 已登录且有权限 → 200（admin 全量、operator 业务全量）
- [ ] 白名单接口（`/users/me`、`/auth/logout`）仅要求登录
- [ ] 登出后原 token 失效 → 401
- [ ] admin 45 / operator 32 权限集合符合预期
- [ ] 测试可独立运行，不依赖手工准备数据，不污染 `chenguang.db`
