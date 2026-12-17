# 认证模块（auth）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 补齐认证侧的两个缺口：JWT 密钥从源码外置到配置，服务端登出通过 Redis 黑名单使 token 立即失效；同时为所有 token 增加 `jti` 以支持精确吊销。

**Architecture:** `src/utils/jwt_utils.py` 只负责签发与解析（签名密钥、算法、有效期全部来自 `src/core/config.py:Settings`）。`src/core/deps.py:get_current_user` 在解析 token 后查询 Redis 黑名单。`POST /api/v1/auth/logout` 位于 auth 模块，只要求登录（白名单），把 `jti` 写入 Redis，TTL 等于 token 剩余有效期。

**Tech Stack:** FastAPI、python-jose/PyJWT（现状 `jwt` 库）、redis.asyncio + fakeredis、pydantic-settings。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.1、5.2、5.3.3、7.1）

## 全局约束

- 响应统一 `{code, message, data}`，业务异常 HTTP 200。
- 未登录 / token 过期 / 已登出：`{"code": 401, "message": "未登录或 token 已过期", "data": null}`。
- 登出成功：`{"code": 200, "message": "登出成功", "data": null}`。
- JWT 有效期保持 30 分钟，不引入 refresh token。
- `POST /auth/logout` 仅要求登录，不要求任何权限码（白名单）；`/auth/login` 保持公开；`/auth` router 不挂 router 级登录依赖（因为 login 是公开接口）。
- JWT 密钥不得出现在源码中；`.env.example` 使用占位值，`.env` 不入 git。
- 本地 fakeredis 为进程内单例：单进程 uvicorn 下黑名单正常；多 worker / `--reload` 多进程下不共享。此限制必须在代码注释与 README 中标注，不视为本版缺陷。
- JWT payload 增加 `jti`（UUID4 hex），并保留原有 `sub`（字符串用户 ID）、`username`、`email`、`iat`、`exp`。

## Review Focus

1. **旧 token（无 `jti`）**：预期被拒绝为 401，而不是跳过黑名单校验放行；由 `test_token_without_jti_is_rejected` 覆盖。
2. **登出后立即复用同一 token**：预期 401；由 `test_logout_invalidates_token` 覆盖。
3. **重复登出 / 并发登出**：第二次调用应得 401（token 已失效）；由 `test_logout_twice_second_returns_401` 覆盖。
4. **登出请求本身不带 token**：预期 401，不得写入黑名单；由 `test_logout_requires_login` 覆盖。
5. **密钥配置缺失**：预期应用启动时失败而不是使用默认密钥；由 `test_secret_key_has_no_source_default` 覆盖（检查 `Settings.model_fields["JWT_SECRET_KEY"].is_required()`）。

---

## 一、模块架构

```
src/core/config.py        Settings 新增 JWT_SECRET_KEY / JWT_ALGORITHM / JWT_EXPIRE_MINUTES
        │
        ▼
src/utils/jwt_utils.py    encode_jwt（注入 jti/iat/exp）· verify_jwt
        │                        ├─ TOKEN_BLACKLIST_PREFIX = "auth:blacklist:"
        │                        └─ token_blacklist_key(jti) -> str
        ▼
src/core/deps.py          get_current_user(token, db, redis)
                               ├─ verify_jwt
                               ├─ payload 必须含 jti
                               └─ redis.exists(key) → 401
        ▲
        │
src/modules/auth/service.py   AuthService.login（保持）· AuthService.logout(token)
src/modules/auth/api.py       POST /auth/logout（Depends(get_current_user) + oauth2_scheme）
```

### 1.1 接口定义

| 接口 | 方法 | 是否公开 | 权限码 | 响应 `data` |
|---|---|---|---|---|
| `/api/v1/auth/login` | POST | 公开 | — | `TokenResponse` |
| `/api/v1/auth/logout`（新增） | POST | 仅登录 | 无（白名单） | `null`，`message = "登出成功"` |

### 1.2 Redis 键设计

| 键 | 值 | TTL | 写入方 | 读取方 |
|---|---|---|---|---|
| `auth:blacklist:{jti}` | `"1"` | `exp - now`（秒，最小 1） | `AuthService.logout` | `get_current_user` |

### 1.3 配置项

| 配置项 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `JWT_SECRET_KEY` | `str` | 无默认（必填） | 签名密钥，从 `.env` 读取 |
| `JWT_ALGORITHM` | `str` | `HS256` | 签名算法 |
| `JWT_EXPIRE_MINUTES` | `int` | `30` | 有效期（分钟） |

---

## 二、数据库 / 存储模型

### 2.1 概念模型（本模块只涉及参与认证的实体）

```mermaid
classDiagram
    class User {
        +int id
        +str username
        +str email
        +str hashed_password
        +bool is_active
        +bool is_superuser
        +datetime last_login
    }
    class Role
    class Permission
    User "1" --> "*" Role : roles (user_roles)
    Role "1" --> "*" Permission : permissions (role_permissions)
```

- 认证不新增表、不新增列；`last_login` 在登录成功时更新（现有行为保留）。
- `jti` / `exp` 存在 JWT token 与 Redis 中，不落关系型数据库。

### 2.2 物理模型（既有表的相关列）

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `users` | `id` | BIGINT / INTEGER | PK, 自增 | 用户 ID |
| `users` | `username` | VARCHAR(50) | UNIQUE, INDEX, NOT NULL | 登录名 |
| `users` | `email` | VARCHAR(100) | UNIQUE, INDEX, NOT NULL | 邮箱 |
| `users` | `hashed_password` | VARCHAR(255) | NOT NULL | bcrypt 哈希 |
| `users` | `is_active` | BOOL | 默认 TRUE | 禁用用户登录返回 10004，请求返回 401 |
| `users` | `last_login` | DATETIME | NULL | 最后登录时间 |

> 完整 ER 与全部表见 `database-design-plan.md`。

### 2.3 状态存储（Redis）

| 键模式 | 数据结构 | 生命周期 |
|---|---|---|
| `auth:blacklist:{jti}` | string（值为 `"1"`） | `SET ... EX <剩余秒数>`；到期自动删除 |

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/login` 登录页 | 无视觉变更 | 登录表单与验证码保持现状（`app/src/pages/Login.tsx`） |
| 侧边栏用户下拉「退出登录」 | 行为变更 | 点击后先调用 `POST /auth/logout`，成功或失败都清本地 token 并跳转 `/login`；失败不阻塞登出（见 `frontend-permission-plan.md` Task 8） |

页面原型沿用现有静态页面设计系统（`docs/design/ui/ChenguangAgentDesign.md`）；本模块无新增页面。UI 页面清单与状态矩阵见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: JWT 配置外置

**Files:**
- Modify: `src/core/config.py`
- Modify: `src/utils/jwt_utils.py`
- Modify: `.env.example`
- Test: `test/test_jwt_config.py`（新增）

**Interfaces:**
- Consumes: `get_settings() -> Settings`（`lru_cache` 单例）。
- Produces:
  - `Settings.JWT_SECRET_KEY: str`（必填，无源码默认值）
  - `Settings.JWT_ALGORITHM: str = "HS256"`
  - `Settings.JWT_EXPIRE_MINUTES: int = 30`
  - `src/utils/jwt_utils.py` 中不再存在模块级 `SECRET_KEY` / `ALGORITHM` 常量；`encode_jwt` / `verify_jwt` 通过 `get_settings()` 读取配置。
  - `oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/api/v1/auth/login", auto_error=False)`：**必须**改 `auto_error=False`，否则无 token 时 FastAPI 返回 HTTP 401 `{"detail": "Not authenticated"}`（无 `code` 字段），与「未登录 → 200 + code 401」的响应契约及下游所有测试断言不符；缺失 token 的处理移到 `get_current_user`（Task 3）。

- [ ] **Step 1: 写失败测试**

`test/test_jwt_config.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_secret_key_has_no_source_default` | `Settings.model_fields["JWT_SECRET_KEY"].is_required() is True` |
| `test_jwt_settings_defaults` | `Settings.model_fields["JWT_ALGORITHM"].default == "HS256"`；`Settings.model_fields["JWT_EXPIRE_MINUTES"].default == 30`（Pydantic v2 用 `model_fields[...].default`，不用类属性访问） |
| `test_jwt_utils_has_no_hardcoded_secret` | `src/utils/jwt_utils.py` 源码不包含 `SECRET_KEY = "` 形式的常量赋值（用 `inspect.getsource` 断言不含字面量 `"12af38e3..."`） |
| `test_encode_verify_roundtrip_uses_settings_key` | 用当前 settings 签发再校验，`verify_jwt(token)["sub"] == "1"` |

> 同时处理既有 `test/test_jwt.py::test_my_token`：该用例内置的旧 token 由旧硬编码密钥签发且 `exp=1773754926` 已过期，密钥外置后必然校验失败。**明确删除该用例**（本任务一并提交删除），不要保留为「环境依赖」。

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_jwt_config.py -v`
Expected: 失败（`Settings` 无字段 / 源码仍含硬编码密钥）

- [ ] **Step 3: 实现**

1. `src/core/config.py` 的 `Settings` 新增三个字段，类型 / 默认值严格按 Interfaces；`JWT_SECRET_KEY` 不写默认值。
2. `src/utils/jwt_utils.py`：删除 `SECRET_KEY`、`ALGORITHM` 常量；`encode_jwt` / `verify_jwt` 内部改为读取 `get_settings().JWT_SECRET_KEY` / `.JWT_ALGORITHM`；`encode_jwt` 的过期时间取 `get_settings().JWT_EXPIRE_MINUTES`。`oauth2_scheme` 保持不变。
3. `.env.example` 追加三行（注释 + 占位值）：`JWT_SECRET_KEY=change-me-to-a-random-secret`、`JWT_ALGORITHM=HS256`、`JWT_EXPIRE_MINUTES=30`。本地 `.env` 填入真实随机值（≥32 字节），不提交。
4. 注意 `config.py:get_settings` 为 `lru_cache` 单例，测试若修改环境变量需先 `get_settings.cache_clear()`。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_jwt_config.py -v`
Expected: 4 passed

- [ ] **Step 5: 提交**

```bash
git add src/core/config.py src/utils/jwt_utils.py .env.example test/test_jwt_config.py test/test_jwt.py
git commit -m "auth: JWT 密钥与有效期配置外置到 Settings"
```

### Task 2: token 签发加入 `jti` 与可配置有效期

**Files:**
- Modify: `src/utils/jwt_utils.py`
- Test: `test/test_jwt.py`（扩展现有测试）

**Interfaces:**
- Produces:
  - `encode_jwt(payload: dict, expires_minutes: int | None = None) -> str`：复制入参，写入 `jti = uuid.uuid4().hex`、`iat`、`exp`（UTC）；`expires_minutes` 为空时取 `Settings.JWT_EXPIRE_MINUTES`。不修改调用方传入的 dict。
  - `TOKEN_BLACKLIST_PREFIX = "auth:blacklist:"`
  - `token_blacklist_key(jti: str) -> str`：返回 `TOKEN_BLACKLIST_PREFIX + jti`。
  - `verify_jwt(token: str) -> dict` 签名与异常行为保持不变。

- [ ] **Step 1: 写失败测试**

在 `test/test_jwt.py` 追加：

| 用例 | 断言 |
|---|---|
| `test_encode_adds_jti_iat_exp` | 返回 token 校验后 payload 含非空 `jti`、`iat`、`exp`，原有 `sub` 保留 |
| `test_two_tokens_have_different_jti` | 同一 payload 连续两次签发的 `jti` 不相等 |
| `test_encode_respects_expires_minutes` | `encode_jwt({"sub":"1"}, expires_minutes=1)` 的 `exp - iat` 约 60 秒（59–61） |
| `test_blacklist_key_prefix` | `token_blacklist_key("abc") == "auth:blacklist:abc"` |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_jwt.py -v`
Expected: 新增用例失败（payload 无 `jti`）

- [ ] **Step 3: 实现**

按 Interfaces 修改 `src/utils/jwt_utils.py`；注意兼容现有调用 `encode_jwt(payload)`（`expires_minutes` 有默认值）。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_jwt.py -v`
Expected: 原有用例 + 新增 4 个全部通过；`test_my_token` 已在 Task 1 删除，若仍存在则本步失败，回到 Task 1 处理。

- [ ] **Step 5: 提交**

```bash
git add src/utils/jwt_utils.py test/test_jwt.py
git commit -m "auth: JWT 增加 jti 与可配置有效期"
```

### Task 3: `get_current_user` 增加 Redis 黑名单校验

**Files:**
- Modify: `src/core/deps.py`
- Test: `test/test_auth_blacklist.py`（新增，依赖 `testing-plan.md` 的 conftest）

**Interfaces:**
- Consumes: `src.utils.jwt_utils.verify_jwt`、`token_blacklist_key`；`src.infra.redis_cache.get_redis_client`（已是 Depends 兼容的异步函数）。
- Produces:
  - `get_current_user(token: str | None = Depends(oauth2_scheme), db: AsyncSession = Depends(get_db), redis: Redis = Depends(get_redis_client)) -> User`
  - 行为顺序：**`token is None` 直接抛 401**（对应 `auto_error=False` 改造）→ `verify_jwt` → `sub` 转 int → 取 `jti`（缺失即 401）→ `await redis.exists(token_blacklist_key(jti))` 命中即 401 → 查 User（不存在 / 禁用 → 401）→ 返回 User。
  - 所有失败统一 `BizException(code=401, message="未登录或 token 已过期")`（用户禁用保持现有 `"账号已被禁用"` 也可，但 code 必须为 401）。
  - 依赖 `oauth2_scheme` 已由 Task 1 改为 `auto_error=False`，所以无 `Authorization` 头时得到 `token=None` 而不是框架 HTTPException。

- [ ] **Step 1: 写失败测试**

`test/test_auth_blacklist.py` 用例（使用 conftest 的 `client`、`db_session`、`redis_client`、`admin_user` fixtures）：

| 用例 | 步骤 | 断言 |
|---|---|---|
| `test_valid_token_without_blacklist_passes` | 签发有效 token 调 `GET /api/v1/users/me` | `code == 200` |
| `test_blacklisted_token_returns_401` | 把该 token 的 `jti` 写入 `auth:blacklist:{jti}` 后再调用 | `code == 401` |
| `test_token_without_jti_is_rejected` | 手工签发不带 `jti` 的 token 调用 | `code == 401` |
| `test_expired_token_returns_401` | `encode_jwt(..., expires_minutes=-1)` 调用 | `code == 401` |
| `test_missing_token_returns_biz_401` | 不带 `Authorization` 头调 `GET /api/v1/users/me` | HTTP 200，body `code == 401`（不是 HTTP 401 + detail） |
| `test_blacklist_key_ttl_set` | 在 Redis 写入带 TTL 的键 | `await redis.ttl(key) > 0` |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_auth_blacklist.py -v`
Expected: `test_blacklisted_token_returns_401` / `test_token_without_jti_is_rejected` 失败（当前不查黑名单）

- [ ] **Step 3: 实现**

按 Interfaces 修改 `src/core/deps.py` 的 `get_current_user`：参数类型改为 `token: str | None`，函数体开头判断 `if not token: raise BizException(code=401, message="未登录或 token 已过期")`；新增 `redis: Redis = Depends(get_redis_client)` 参数；在 `verify_jwt` 成功后增加 `jti` 校验与 `redis.exists`；保留现有 `print` 调试语句可删除（改为 `logger` 可选，不强制）。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_auth_blacklist.py test/test_jwt.py test/test_permissions_unit.py -v`
Expected: 全部通过

- [ ] **Step 5: 提交**

```bash
git add src/core/deps.py test/test_auth_blacklist.py
git commit -m "auth: get_current_user 增加 token 黑名单校验"
```

### Task 4: 服务端登出接口 `POST /api/v1/auth/logout`

**Files:**
- Modify: `src/modules/auth/service.py`
- Modify: `src/modules/auth/api.py`
- Test: `test/test_auth_logout.py`（新增）

**Interfaces:**
- Consumes: `AuthService.__init__(db: AsyncSession, redis: Redis)`（需保存 `self.redis = redis`）；`get_redis_client`；`oauth2_scheme`；`verify_jwt`；`token_blacklist_key`；`get_settings`。
- Produces:
  - `AuthService.logout(token: str) -> None`：`verify_jwt(token)` 取 `jti` 与 `exp`；`ttl = max(1, int(exp - time.time()))`；`await self.redis.set(token_blacklist_key(jti), "1", ex=ttl)`。
  - `POST /api/v1/auth/logout`：依赖 `current_user: User = Depends(get_current_user)`、`token: str | None = Depends(oauth2_scheme)`、`redis: Redis = Depends(get_redis_client)`；处理函数内先 `if not token: raise BizException(code=401, message="未登录或 token 已过期")`（`get_current_user` 已先行拦截，此处是防御性类型收窄，保证传给 `AuthService.logout(token: str)` 的是 `str`）；返回 `ResponseSchema(message="登出成功", data=None)`；**不挂任何权限码**。
  - auth router 保持公开（不挂 router 级依赖）；logout 通过接口级 `Depends(get_current_user)` 要求登录。

- [ ] **Step 1: 写失败测试**

`test/test_auth_logout.py` 用例：

| 用例 | 步骤 | 断言 |
|---|---|---|
| `test_logout_requires_login` | 无 token 调 `POST /api/v1/auth/logout` | `code == 401` |
| `test_logout_success_response` | admin token 调登出 | `code == 200`，`message == "登出成功"`，`data is None` |
| `test_logout_invalidates_token` | 登出后用同一 token 调 `GET /api/v1/users/me` | `code == 401` |
| `test_logout_writes_blacklist_with_ttl` | 登出后检查 `auth:blacklist:{jti}` | 键存在且 `ttl > 0` |
| `test_logout_twice_second_returns_401` | 连续两次登出 | 第一次 200，第二次 401 |
| `test_login_after_logout_works` | 重新调用 `encode_jwt`（模拟再登录）签发新 token 调 `/users/me` | `code == 200`（新 jti 不在黑名单） |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_auth_logout.py -v`
Expected: 404 / 405（接口不存在）

- [ ] **Step 3: 实现**

1. `src/modules/auth/service.py`：`__init__` 保存 `self.redis = redis`；新增 `async def logout(self, token: str) -> None`，按 Interfaces 实现。
2. `src/modules/auth/api.py`：新增 `@router.post("/logout", response_model=ResponseSchema, summary="用户登出")`，按 Interfaces 声明依赖（`token: str | None`，函数内先校验非空并抛 `BizException(code=401, ...)`），校验通过后调用 `get_auth_service` 的 `logout(token)`。
3. 在 `src/core/deps.py` 与 `src/utils/jwt_utils.py` 的对应位置加注释：本地 fakeredis 为进程内单例，多 worker 下黑名单不跨进程共享，生产切真实 Redis。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_auth_logout.py test/test_auth_blacklist.py -v`
Expected: 全部通过

- [ ] **Step 5: 提交**

```bash
git add src/modules/auth/service.py src/modules/auth/api.py test/test_auth_logout.py
git commit -m "auth: 新增服务端登出与 token 黑名单"
```

---

## 五、验收清单

- [ ] 登出后原 token 再调任意接口返回 `code = 401`
- [ ] 登出接口本身需要登录，无 token 返回 401
- [ ] JWT 密钥从 `.env` 读取，源码中无硬编码密钥
- [ ] `.env.example` 已更新 `JWT_SECRET_KEY`、`JWT_ALGORITHM`、`JWT_EXPIRE_MINUTES`
- [ ] 无 `jti` 的 token 被拒绝（401）
- [ ] 重复登出第二次返回 401
- [ ] 本地 fakeredis 限制已在代码注释 / README 标注
