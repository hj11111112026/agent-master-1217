# 用户模块（user）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让用户管理接口接入 RBAC：8 个接口中 7 个挂权限码、`GET /users/me` 保持仅登录并扩展返回 `permissions` 数组，同时消除 `get_current_user` 同名遮蔽。

**Architecture:** `src/modules/user/api.py` 是用户管理五件套的 API 层。V2 将该 router 的 `APIRouter` 增加 `dependencies=[Depends(get_current_user)]`，各接口按 `docs/prd/PROJECT_SPEC_V2.md` 5.3.4 挂 `require_permission(code)`；`/users/me` 例外，只要求登录。`UserWithRolesRead` 增加 `permissions: list[str]`，由 `UserService`/API 组装去重权限码。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 user 段、5.4、6.3）

## 全局约束

- 路由前缀 `/users`，完整路径 `/api/v1/users`。
- 4 个权限码：`user:list`、`user:create`、`user:delete`、`user:assign-role`；仅 admin 拥有。
- 白名单接口 `GET /users/me`：只要求登录、不挂权限码。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`。
- `permissions` 为去重后的字符串数组，不是对象数组。
- `UserWithRolesRead` 原有字段不变（`id`、`username`、`email`、`is_active`、`roles`），新增 `is_superuser: bool = False` 与 `permissions: list[str] = []`（PRD 5.4 响应示例含 `is_superuser`；两个新增字段均有默认值，旧数据校验不报错）。
- 局部函数 `get_current_user` 必须重命名为 `read_current_user`，避免遮蔽导入的 `get_current_user`（当前依赖执行顺序侥幸正确）。
- 不实现通配匹配，不检查 `is_superuser`。

## Review Focus

1. **`/users/me` 被误挂 `user:list`**：预期 operator 仍可访问 `/users/me`（白名单），否则前端无法初始化权限；由 `test_me_requires_login` + `test_users_me_still_accessible_to_operator` 覆盖。
2. **`roles` 中存在重复权限码（同一 permission 被两个角色共享）**：`permissions` 必须去重；由 `test_me_permissions_are_deduped` 覆盖。
3. **`/users/{user_id}` 与 `/users/search` 路由顺序**：静态路径在前，防止 `search` 被当作 `user_id`；由 `test_search_route_not_shadowed` 覆盖。
4. **用户被移除角色后**：`/users/me` 的 `permissions` 立即变化；由 `test_me_permissions_updated_after_role_change` 覆盖。
5. **`is_superuser=True` 无角色用户调用 `/users/me`**：`permissions` 为空数组且 admin 接口返回 403；由 `test_superuser_without_role_gets_empty_permissions` 与 `test_superuser_flag_is_ignored`（testing-plan）覆盖。

---

## 一、模块架构

```
src/modules/user/
├── model.py        User（既有：username/email/hashed_password/is_active/is_superuser/last_login/roles）
├── schema.py       UserCreate / UserRead / UserWithRolesRead(+permissions) / UserAssignRoles
├── repository.py   UserRepository（既有）
├── service.py      UserService（既有；不新增方法，权限码在 api 层用 get_permission_codes 组装）
└── api.py          router = APIRouter(prefix="/users", tags=["User"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 | 说明 |
|---|---|---|---|---|
| 1 | POST | `/users` | `user:create` | 创建用户 |
| 2 | GET | `/users/search` | `user:list` | 分页搜索 |
| 3 | GET | `/users/me` | **无（白名单，仅登录）** | 扩展返回 `permissions` |
| 4 | GET | `/users/{user_id}` | `user:list` | 用户详情（含角色） |
| 5 | GET | `/users` | `user:list` | 用户列表 |
| 6 | PUT | `/users/{user_id}/roles` | `user:assign-role` | 分配角色 |
| 7 | GET | `/users/{user_id}/roles` | `user:list` | 用户角色列表 |
| 8 | DELETE | `/users/{user_id}` | `user:delete` | 删除用户 |

### 1.2 响应契约 `GET /users/me`

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "id": 1,
    "username": "admin",
    "email": "admin@example.com",
    "is_active": true,
    "is_superuser": true,
    "roles": [{"id": 1, "code": "admin", "name": "管理员", "permissions": [...]}],
    "permissions": ["agent:list", "agent:create", "..."]
  }
}
```

- 现有 `UserRead` 字段（id/username/email/is_active）保留；响应模型从 `UserRead` 改为 `UserWithRolesRead`（新增 `roles` 与 `permissions`）。
- `permissions` 顺序不保证；前端以 `Set` 使用。

### 1.3 登录后权限返回时序

```mermaid
sequenceDiagram
    participant F as 前端 PermissionContext
    participant U as GET /api/v1/users/me
    participant D as get_current_user
    participant G as get_permission_codes
    F->>U: Bearer token
    U->>D: 解析用户（含 roles→permissions selectin）
    D-->>U: User
    U->>G: 收集权限码并去重
    G-->>U: set[str]
    U-->>F: {code:200, data:{...,permissions:[...]}}
```

---

## 二、数据库 / 存储模型

### 2.1 概念模型（用户模块相关）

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
    class Role {
        +int id
        +str code
        +str name
        +str description
    }
    class Permission {
        +int id
        +str code
        +str name
        +str description
    }
    User "*" --> "*" Role : user_roles
    Role "*" --> "*" Permission : role_permissions
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `users` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `users` | `username` | VARCHAR(50) | UNIQUE, INDEX, NOT NULL | |
| `users` | `email` | VARCHAR(100) | UNIQUE, INDEX, NOT NULL | |
| `users` | `hashed_password` | VARCHAR(255) | NOT NULL | |
| `users` | `is_active` | BOOL | 默认 TRUE | |
| `users` | `is_superuser` | BOOL | 默认 FALSE | 仅作运维后门，不参与授权判定 |
| `users` | `last_login` | DATETIME | NULL | |
| `users` | `created_at` | DATETIME | server_default now() | BaseModel |
| `users` | `updated_at` | DATETIME | server_default now() onupdate | BaseModel |
| `user_roles` | `user_id` | BIGINT | PK, FK → users.id ON DELETE CASCADE | |
| `user_roles` | `role_id` | BIGINT | PK, FK → roles.id ON DELETE CASCADE | 复合主键防重复 |

### 2.3 种子数据（`init_data.py` 配合）

- 保留 `ADMIN_CREDENTIALS = ("admin", "123456", "admin@example.com")`，`admin` 赋 `admin` 角色。
- V2 需新增运营演示账号 `operator` / `123456` / `operator@example.com`，赋 `operator` 角色，便于验证 operator 边界（见 `init-data-plan.md`）。
- 本模块不改表结构，不需要 alembic 迁移。

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/system/users` 用户管理 | 按钮门控 | 「新建用户」「删除」按钮按 `user:create` / `user:delete` 权限渲染；路由按 `user:list` 门控 |
| `/system/roles` 角色管理 | 路由门控 | 按 `role:list` |
| `/system/permissions` 权限管理 | 路由门控 | 按 `permission:list` |
| `/profile` / `/` 工作台 | 无变化 | |

- operator 登录后「系统设置」分组整体不渲染，无法进入上述页面（见 `frontend-permission-plan.md`）。
- 静态原型参考 `docs/ui/v9_system.html`（系统管理页）；页面布局、状态与权限提示见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: 重命名局部 `get_current_user` 为 `read_current_user` 并扩展 `/users/me`

**Files:**
- Modify: `src/modules/user/schema.py`
- Modify: `src/modules/user/api.py`
- Test: `test/test_user_module.py`（新增）

**Interfaces:**
- Consumes: `src.core.permissions.get_permission_codes(user: User) -> set[str]`；`src.core.deps.get_current_user`。
- Produces:
  - `UserWithRolesRead` 新增字段 `is_superuser: bool = False` 与 `permissions: list[str] = []`（其他字段不变）。
  - `GET /users/me` 处理器函数名 `read_current_user(current_user: User = Depends(get_current_user))`，响应模型 `ResponseSchema[UserWithRolesRead]`。
  - `permissions` 的值 = `sorted(get_permission_codes(current_user))`（排序仅为输出稳定，便于测试；数组内容为去重后的权限码）。

- [ ] **Step 1: 写失败测试**

`test/test_user_module.py` 用例（用 conftest 的 `client` / `admin_token` / `operator_token` / `db_session`）：

| 用例 | 断言 |
|---|---|
| `test_me_requires_login` | 无 token 调 `/users/me` → `code == 401` |
| `test_me_returns_roles_and_permissions` | admin 调 `/users/me` → `code == 200`；`data.roles` 非空；`data.permissions` 共 45 个；含 `"user:create"` |
| `test_me_permissions_are_deduped` | 给 admin 再赋一个含重复权限码的角色 → `len(data.permissions) == len(set(data.permissions))` |
| `test_operator_me_has_32_permissions` | operator 调 `/users/me` → 32 个，且不含任何 `user:` / `role:` / `permission:` 前缀 |
| `test_me_permissions_updated_after_role_change` | 用 `PUT /users/{id}/roles` 把 operator 用户的角色清空（`{"role_ids": []}`）→ 再调 `/users/me` | `data.permissions == []`（角色移除后权限立即变化） |
| `test_superuser_without_role_gets_empty_permissions` | 新建 `is_superuser=True` 且无任何角色的用户 token 调 `/users/me` | `data.permissions == []`；`data.is_superuser is True` |
| `test_read_current_user_name_used` | `from src.modules.user.api import read_current_user` 可导入；`get_current_user` 仍是从 `src.core.deps` 导入的版本（`api.get_current_user is deps.get_current_user`） |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_user_module.py -v`
Expected: 失败（`permissions` 字段缺失 / 函数名仍是 `get_current_user`）

- [ ] **Step 3: 实现**

1. `src/modules/user/schema.py`：`UserWithRolesRead` 增加 `is_superuser: bool = False` 与 `permissions: list[str] = []`。
2. `src/modules/user/api.py`：
   - 将 `async def get_current_user` 重命名为 `read_current_user`；
   - 响应模型改为 `ResponseSchema[UserWithRolesRead]`；
   - 返回前用 `get_permission_codes(current_user)` 计算并填入 `permissions`（`sorted` 后输出）；
   - 顶部 `from src.core.permissions import get_permission_codes`；
   - 保持该接口无权限码依赖。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_user_module.py -v`
Expected: 全部通过（权限集合断言依赖 `init-data-plan.md` 的种子数据；若尚未执行种子修改，先在测试 fixture 内构造 45 个权限码的用户数据，或先完成 init-data-plan）

- [ ] **Step 5: 提交**

```bash
git add src/modules/user/schema.py src/modules/user/api.py test/test_user_module.py
git commit -m "user: 重命名 me 处理器并扩展返回 permissions"
```

### Task 2: user router 挂载登录依赖与权限码

**Files:**
- Modify: `src/modules/user/api.py`
- Test: `test/test_user_module.py`（追加）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`（带 `permission_code` 属性）；`get_current_user`。
- Produces: `router = APIRouter(prefix="/users", tags=["User"], dependencies=[Depends(get_current_user)])`；各接口的 `dependencies=[Depends(require_permission("..."))]` 严格按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

追加用例（用 `test_authorization.py` 的期望矩阵 helper 或直接调用）：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_users_endpoints_return_401` | 不带 token 调 `/users`、`/users/search`、`/users/{id}`、`/users/{id}/roles`、`POST /users`、`PUT /users/{id}/roles`、`DELETE /users/{id}` → 全部 `code == 401` |
| `test_operator_gets_403_on_user_endpoints` | operator token 调上述 7 个接口 → 全部 `code == 403`，HTTP 200 |
| `test_admin_can_call_user_list` | admin 调 `GET /users` → `code == 200` |
| `test_users_me_still_accessible_to_operator` | operator 调 `/users/me` → `code == 200` |
| `test_search_route_not_shadowed` | `GET /users/search?page=1&page_size=10` 返回分页结构而非 422（路由顺序未把 `search` 当 `user_id`） |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_user_module.py -v`
Expected: 未挂载用例失败（当前匿名可调）

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/users", tags=["User"], dependencies=[Depends(get_current_user)])`。
2. 每个接口装饰器加 `dependencies=[Depends(require_permission("..."))]`，映射严格按 1.1 表；`/users/me` 不加。
3. 导入 `from src.core.permissions import require_permission`。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_user_module.py -v`
Expected: 全部通过

- [ ] **Step 5: 提交**

```bash
git add src/modules/user/api.py test/test_user_module.py
git commit -m "user: 挂载登录依赖与 user 权限码"
```

---

## 五、验收清单

- [ ] 未带 token 调 7 个受保护接口 → 401
- [ ] operator 调 7 个受保护接口 → 业务码 403（HTTP 200）
- [ ] operator 调 `/users/me` → 200，含 32 个业务权限码
- [ ] admin 调任何接口 → 成功，`/users/me` 返回 45 个权限码
- [ ] `permissions` 去重
- [ ] 局部 `get_current_user` 已重命名为 `read_current_user`，模块内无遮蔽
