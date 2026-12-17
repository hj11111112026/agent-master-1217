# 权限模块（permission）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 权限管理接口接入 RBAC：router 级要求登录，6 个接口分别挂 `permission:list` / `permission:create` / `permission:update` / `permission:delete`，仅 admin 可用。

**Architecture:** `src/modules/permission/api.py` 是权限五件套的 API 层。V2 为 router 增加 `dependencies=[Depends(get_current_user)]`，并在 6 个路由装饰器按 PRD 5.3.4 挂 `require_permission(code)`。权限码是 `模块:动作` 字符串，存储于 `permissions.code`，不做通配匹配。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 permission 段）

## 全局约束

- 路由前缀 `/permissions`，完整路径 `/api/v1/permissions`。
- 4 个权限码：`permission:list`、`permission:create`、`permission:update`、`permission:delete`。
- 接口仅 admin 可调；operator 返回 `code == 403`、HTTP 200。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`。
- `permissions.code` 全局唯一；权限码命名规范 `模块:动作`，多词动作使用连字符。
- 权限码总清单在种子数据中为 45 个（`init-data-plan.md`）；权限管理接口本身可以增删改权限记录，但**不改变**已挂在接口上的校验码（接口校验码在代码里，不读数据库）。
- 不实现通配；不检查 `is_superuser`。

## Review Focus

1. **权限记录被删除后，对应接口的校验行为**：`require_permission` 读的是用户角色的权限集合；若 `permission:delete` 删掉了某权限码记录，拥有该码的角色将失去它；接口校验本身不因记录缺失而崩溃；由 `test_deleting_permission_record_removes_code_from_users` 覆盖。
2. **创建重复 code 的权限**：数据库 `code` 唯一约束若不处理会抛 IntegrityError → 500；由 `test_create_duplicate_permission_code_is_rejected` 覆盖，实现时**必须**在 `PermissionService.create_permission` 中增加重复 `code` 检查并抛 `BizException(code=400, message="权限码已存在")`。
3. **operator 访问 `/permissions/search` 与 `/permissions/`**：必须 403 而非 401（已登录但无权限）；由 `test_operator_gets_403` 覆盖。
4. **`GET /permissions/` 尾斜杠路由**：与 `/permissions/{permission_id}` 共存时不得把空段当 ID；由 `test_permission_list_root_route` 覆盖。
5. **未登录访问**：`/permissions/search` 先被 router 级拦截为 401，不得返回 422；由 `test_unauthenticated_returns_401` 覆盖。

---

## 一、模块架构

```
src/modules/permission/
├── model.py        Permission（既有：code/name/description）
├── schema.py       PermissionCreate / PermissionUpdate / PermissionRead（既有）
├── repository.py   PermissionRepository（既有）
├── service.py      PermissionService（既有：get_permission/create_permission/update_permission/delete_permission/list_permissions/search_page）
└── api.py          router = APIRouter(prefix="/permissions", tags=["权限"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 |
|---|---|---|---|
| 1 | GET | `/permissions/search` | `permission:list` |
| 2 | GET | `/permissions/{permission_id}` | `permission:list` |
| 3 | GET | `/permissions/` | `permission:list` |
| 4 | POST | `/permissions` | `permission:create` |
| 5 | PUT | `/permissions/{permission_id}` | `permission:update` |
| 6 | DELETE | `/permissions/{permission_id}` | `permission:delete` |

### 1.2 权限数据与校验的关系

- `require_permission(code)` 的 `code` 是代码常量（如 `"permission:list"`），**不查询 `permissions` 表**。
- 判定路径：`User.roles[].permissions[].code`（`selectin` 加载）包含该 `code` 即通过。
- 因此 `permissions` 表记录必须与代码中的 45 个权限码一致（由种子数据保证）；接口列表的变更不影响路由校验。

---

## 二、数据库 / 存储模型

### 2.1 概念模型

```mermaid
classDiagram
    class Permission {
        +int id
        +str code
        +str name
        +str description
    }
    class Role {
        +int id
        +str code
        +str name
    }
    Role "*" --> "*" Permission : role_permissions
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `permissions` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `permissions` | `code` | VARCHAR(100) | UNIQUE, NOT NULL | 权限码 `模块:动作` |
| `permissions` | `name` | VARCHAR(100) | NOT NULL | 中文名称 |
| `permissions` | `description` | VARCHAR(200) | NULL | |
| `permissions` | `created_at` / `updated_at` | DATETIME | BaseModel | |
| `role_permissions` | `role_id` / `permission_id` | BIGINT | 复合 PK，FK CASCADE | 角色-权限关联 |

### 2.3 45 个权限码清单（种子数据）

完整清单见 `docs/prd/PROJECT_SPEC_V2.md` 5.3.4，种子数据落地见 `init-data-plan.md`：

- 业务（32）：`agent:list/create/update/delete/manage/publish`、`provider:list/create/update/delete/test`、`model:list/create/update/delete`、`prompt:list/create/update/delete/publish`、`knowledge:list/create/update/delete/upload/test`、`tool:list/create/update/delete/manage/test`
- 系统（13）：`user:list/create/delete/assign-role`、`role:list/create/update/delete/assign-permission`、`permission:list/create/update/delete`

> 数量关系：业务 6+5+4+5+6+6 = 32；系统 4+5+4 = 13；合计 45。admin 45，operator 32。

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/system/permissions` 权限管理 | 路由门控 `permission:list`；按钮门控 | 「新建权限」按 `permission:create`、编辑按 `permission:update`、删除按 `permission:delete` |
| 权限列表表格 | 展示 45 个权限码 | 可按模块分组（agent / provider / ...）展示；原型参照 `docs/ui/v9_system.html` 表格样式 |

- operator 登录后「系统设置」分组不渲染，无法进入该页面。
- 权限不足提示样式与 403 页见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: permission router 挂载登录依赖与 4 个权限码

**Files:**
- Modify: `src/modules/permission/api.py`
- Test: `test/test_permission_module.py`（新增）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`；`get_current_user`。
- Produces: `router = APIRouter(prefix="/permissions", tags=["权限"], dependencies=[Depends(get_current_user)])`；6 个接口权限码按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

`test/test_permission_module.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_returns_401` | 不带 token 调 6 个接口 → 全部 `code == 401` |
| `test_operator_gets_403` | operator token 调 6 个接口 → 全部 `code == 403`（HTTP 200） |
| `test_permission_list_root_route` | admin 调 `GET /permissions/` → `code == 200`，45 条 |
| `test_admin_creates_and_deletes_permission` | admin 创建临时权限码 → 200 → 删除 → 200 |
| `test_deleting_permission_record_removes_code_from_users` | 删除某临时权限码记录后，拥有该码的角色用户再调对应权限的操作返回 403（或该码从 `/users/me` 的 permissions 中消失） |
| `test_create_duplicate_permission_code_is_rejected` | 创建已存在的 `agent:list` → 返回业务错误（code != 200），不得 500 |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_permission_module.py -v`
Expected: 匿名可调 → 失败

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/permissions", tags=["权限"], dependencies=[Depends(get_current_user)])`。
2. 各装饰器按 1.1 表加 `dependencies=[Depends(require_permission("..."))]`。
3. 导入 `require_permission`、`get_current_user`。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_permission_module.py -v`
Expected: 6 passed（`test_create_duplicate_permission_code_is_rejected` 需同步在 `PermissionService.create_permission` 增加重复 `code` 检查并抛 `BizException(code=400, message="权限码已存在")`，作为本步实现的一部分一并提交）

- [ ] **Step 5: 提交**

```bash
git add src/modules/permission/api.py test/test_permission_module.py
git commit -m "permission: 挂载登录依赖与 permission 权限码"
```

---

## 五、验收清单

- [ ] 未带 token 调 6 个接口 → 401
- [ ] operator 调 6 个接口 → 403（HTTP 200）
- [ ] admin 调权限管理接口成功
- [ ] 权限码命名符合 `模块:动作`，无通配
- [ ] 删除权限记录后对应角色的权限集合同步变化（无缓存）
