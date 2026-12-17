# 角色模块（role）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 角色管理接口接入 RBAC：router 级要求登录，7 个接口分别挂 `role:list` / `role:create` / `role:update` / `role:delete` / `role:assign-permission` 权限码，仅 admin 可用。

**Architecture:** `src/modules/role/api.py` 维持现有五件套结构。V2 仅在 router 声明加 `dependencies=[Depends(get_current_user)]`，并在每个路由装饰器加 `dependencies=[Depends(require_permission("..."))]`。角色-权限分配接口 `PUT /roles/{role_id}/permissions` 使用 `role:assign-permission`（PRD 5.3.4 统一命名，不使用旧 `role:assign`）。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 role 段）

## 全局约束

- 路由前缀 `/roles`，完整路径 `/api/v1/roles`。
- 5 个权限码：`role:list`、`role:create`、`role:update`、`role:delete`、`role:assign-permission`。
- 角色管理接口仅 admin 可调；operator 调用返回业务码 403、HTTP 200。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`。
- 不实现通配；不检查 `is_superuser`。
- 角色赋值变化立即生效（无缓存）：`user.roles` / `role.permissions` 均 `lazy="selectin"`，下次请求重新加载。
- 种子数据：admin 角色拥有全部 45 个权限；operator 角色不拥有任何系统管理权限码（见 `init-data-plan.md`）。

## Review Focus

1. **移除某角色的某个权限后**：已登录且持有该角色的用户下一次请求立即被 403（无缓存）；由 `test_role_permission_removal_immediately_revokes` 覆盖。
2. **给 operator 用户硬塞 admin 角色后再撤销**：撤销后立即恢复 403；由 `test_remove_role_from_user_immediately_revokes` 覆盖。
3. **`PUT /roles/{id}/permissions` 传空数组**：角色权限被清空，该角色用户的权限立即为空（业务上允许）；由 `test_assign_empty_permissions_clears_role` 覆盖。
4. **`role:assign-permission` 命名与旧 `role:assign` 混用**：权限码集合中只能存在新命名；由 `test_permission_code_naming_consistent` 覆盖。
5. **`GET /roles/` 与 `GET /roles/{role_id}` 路由冲突**：静态 `/` 尾斜杠路径与动态段共存，现有测试保持通过；由 `test_role_list_root_route` 覆盖。

---

## 一、模块架构

```
src/modules/role/
├── model.py        Role / role_permissions / user_roles（既有）
├── schema.py       RoleCreate / RoleUpdate / RoleRead / RoleAssignPermissions（既有）
├── repository.py   RoleRepository（既有）
├── service.py      RoleService（既有：create_role/get_role/list_roles/update_role/delete_role/assign_permissions/search_page）
└── api.py          router = APIRouter(prefix="/roles", tags=["角色"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 |
|---|---|---|---|
| 1 | GET | `/roles/search` | `role:list` |
| 2 | POST | `/roles` | `role:create` |
| 3 | GET | `/roles/{role_id}` | `role:list` |
| 4 | GET | `/roles/` | `role:list` |
| 5 | PUT | `/roles/{role_id}` | `role:update` |
| 6 | DELETE | `/roles/{role_id}` | `role:delete` |
| 7 | PUT | `/roles/{role_id}/permissions` | `role:assign-permission` |

> 已知缺陷（记录，不在本版修复）：`src/modules/role/service.py` 中的 `create_role` / `get_role` 等处 `raise BizException("...")` 只传了 message 字符串，与 `BizException(code, message)` 签名不符；在授权测试中如触发，记入缺陷清单，不阻塞本模块。

### 1.2 权限校验时序

```mermaid
sequenceDiagram
    participant C as 前端
    participant A as role/api.py
    participant D as get_current_user
    participant P as require_permission("role:list")
    C->>A: GET /api/v1/roles/
    A->>D: 登录校验
    D-->>A: User
    A->>P: 检查 role:list
    alt 无权限
        P-->>C: HTTP 200 code=403
    else 有权限
        P-->>A: 放行
        A-->>C: HTTP 200 code=200 data=[...]
    end
```

---

## 二、数据库 / 存储模型

### 2.1 概念模型

```mermaid
classDiagram
    class Role {
        +int id
        +str code
        +str name
        +str description
        +Permission[] permissions
    }
    class Permission {
        +int id
        +str code
        +str name
        +str description
    }
    class User {
        +int id
        +str username
    }
    User "*" --> "*" Role : user_roles
    Role "*" --> "*" Permission : role_permissions
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `roles` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `roles` | `code` | VARCHAR(100) | UNIQUE, NOT NULL | 角色编码，如 `admin` / `operator` |
| `roles` | `name` | VARCHAR(100) | NOT NULL | 角色名称 |
| `roles` | `description` | VARCHAR(200) | NULL | |
| `roles` | `created_at` / `updated_at` | DATETIME | BaseModel | |
| `role_permissions` | `role_id` | BIGINT | PK, FK → roles.id ON DELETE CASCADE | 复合主键的一部分 |
| `role_permissions` | `permission_id` | BIGINT | PK, FK → permissions.id ON DELETE CASCADE | 复合主键防重复 |
| `user_roles` | `user_id` | BIGINT | PK, FK → users.id ON DELETE CASCADE | |
| `user_roles` | `role_id` | BIGINT | PK, FK → roles.id ON DELETE CASCADE | |

### 2.3 种子授权矩阵（概念）

| 角色 | 权限码数量 | 权限码范围 |
|---|---|---|
| `admin` | 45 | 全部业务 + 全部系统管理 |
| `operator` | 32 | 仅业务（agent / provider / model / prompt / knowledge / tool） |

- 授权逻辑在 `init_data.py` 的 `seed_auth`：按 `ROLE_PERMISSION_CODES["operator"]`（= `BUSINESS_PERM_CODES`，32 个）授 operator；admin 授 `ROLE_PERMISSION_CODES["admin"]`（45 个全部）。移除旧 `viewer_perms` 与通配逻辑。

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/system/roles` 角色管理 | 路由门控 `role:list`；按钮门控 | 「新建角色」按 `role:create`、编辑按 `role:update`、删除按 `role:delete`、「分配权限」按 `role:assign-permission` |
| 权限分配弹窗 | 无视觉变更 | 提交 `PUT /roles/{id}/permissions` |

- operator 看不到该页面（菜单隐藏 + 路由 403 提示）。
- 原型参照 `docs/ui/v9_system.html`；权限提示组件与状态见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: role router 挂载登录依赖与 5 个权限码

**Files:**
- Modify: `src/modules/role/api.py`
- Test: `test/test_role_module.py`（新增）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`；`get_current_user`。
- Produces: `router = APIRouter(prefix="/roles", tags=["角色"], dependencies=[Depends(get_current_user)])`；7 个接口的权限码严格按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

`test/test_role_module.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_role_endpoints_return_401` | 不带 token 调 7 个接口 → 全部 `code == 401` |
| `test_operator_gets_403_on_role_endpoints` | operator token 调 7 个接口 → 全部 `code == 403`（HTTP 200） |
| `test_admin_role_list_ok` | admin 调 `GET /roles/` → `code == 200` 且 `data` 含 admin、operator |
| `test_role_list_root_route` | `GET /roles/` 返回 200（尾斜杠路由正常） |
| `test_permission_code_naming_consistent` | 遍历 role router 的所有 `permission_code` 属性，集合等于 `{"role:list","role:create","role:update","role:delete","role:assign-permission"}`，不含 `role:assign` |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_role_module.py -v`
Expected: 匿名可调 / 无 `permission_code` 属性 → 失败

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/roles", tags=["角色"], dependencies=[Depends(get_current_user)])`。
2. 各装饰器按 1.1 表加 `dependencies=[Depends(require_permission("..."))]`。
3. 导入 `require_permission`、`get_current_user`。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_role_module.py -v`
Expected: 5 passed

- [ ] **Step 5: 提交**

```bash
git add src/modules/role/api.py test/test_role_module.py
git commit -m "role: 挂载登录依赖与 role 权限码"
```

### Task 2: 角色/权限变更即时生效回归

**Files:**
- Test: `test/test_role_module.py`（追加）
- 无生产代码改动（验证 `selectin` 加载下的即时生效）

**Interfaces:**
- Consumes: `PUT /roles/{id}/permissions`、`PUT /users/{id}/roles`（user-plan Task 2）、`GET /users/me`（user-plan Task 1）；测试直接操作 DB 或调用管理接口构造状态。

- [ ] **Step 1: 写测试**

| 用例 | 步骤 | 断言 |
|---|---|---|
| `test_role_permission_removal_immediately_revokes` | 给 operator 角色临时加 `role:list` → operator 调 `/roles/` 得 200 → 从角色移除该权限 → operator 再调 `/roles/` | 第一次 200，第二次 403 |
| `test_remove_role_from_user_immediately_revokes` | 给 operator 用户临时赋 `admin` 角色 → 调 `/users` 得 200 → 改回只有 `operator` 角色 → 再调 `/users` | 第一次 200，第二次 403 |
| `test_assign_empty_permissions_clears_role` | admin 调 `PUT /roles/{operator_id}/permissions`，body `{"permission_ids": []}` → operator 调 `GET /agents` | 返回 403（operator 无任何权限） |
| `test_operator_me_reflects_role_change` | 角色变更后重新调 `/users/me` | `permissions` 数量随变更更新 |

- [ ] **Step 2: 运行测试确认结果**

Run: `pytest test/test_role_module.py -v`
Expected: 通过（若失败说明存在权限缓存或 session 未刷新，需排查 `expire_on_commit=False` 下的会话复用；测试 fixture 中每个请求独立 session）

- [ ] **Step 3: 提交**

```bash
git add test/test_role_module.py
git commit -m "role: 补充角色权限变更即时生效测试"
```

---

## 五、验收清单

- [ ] 未带 token 调 7 个接口 → 401
- [ ] operator 调 7 个接口 → 403（HTTP 200）
- [ ] admin 调角色管理接口成功
- [ ] 权限码集合恰为 5 个新命名，无 `role:assign` 残留
- [ ] 角色 / 用户角色变更后权限立即生效（无缓存）
