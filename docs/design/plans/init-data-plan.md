# 种子数据实施计划（init-data）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 重写 `init_data.py` 的权限与角色授权种子数据：45 个 `模块:动作` 权限码、admin 授全部 45 个、operator 授 32 个业务码且不授任何系统管理码；新增 operator 演示账号；移除旧通配权限码与 `viewer_perms` 逻辑；按删库重建流程落库。

**Architecture:** `init_data.py` 是根目录的幂等种子脚本：`seed_auth(db)` 在 `users` 表非空时整体提前返回，其余 seed 函数按表计数提前返回。权限定义改为三元组列表 `PERM_DEFS = [(code, name, description), ...]`，角色授权按 `BUSINESS_PERM_CODES`（32 个业务码）/ `SYSTEM_PERM_CODES`（13 个系统管理码）与 `ROLE_PERMISSION_CODES: dict[str, set[str]]` 精确分配（operator 复用 `BUSINESS_PERM_CODES`，不另设常量）。本地 `chenguang.db` 因 `seed_auth` 提前返回机制必须删库重建。

**Tech Stack:** Python 3.13、SQLAlchemy 2.0 async、aiosqlite、bcrypt（`hash_password`）。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4、5.6）

## 全局约束

- 权限码恰为 45 个，覆盖 PRD 5.3.4 清单；`模块:动作` 命名，多词动作连字符（`assign-role`、`assign-permission`）。
- 不保留任何通配权限码（`agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*`）。
- admin 角色授权 = 45 个全部；operator 角色授权 = 32 个业务码（agent 6、provider 5、model 4、prompt 5、knowledge 6、tool 6），**不授 `user:*` / `role:*` / `permission:*`**。
- 移除 `viewer_perms` 集合与基于它的授权分支，移除旧 `role:assign`、`user:update` 等不再使用的权限码。
- 演示账号：`admin / 123456 / admin@example.com`（保留）；新增 `operator / 123456 / operator@example.com`（赋 `operator` 角色，`is_superuser=False`）。
- 种子脚本幂等：首次执行建全量数据；第二次执行不重复、不报错。
- 删库重建：`rm chenguang.db` → `python bootstrap_db.py`（单步即可：`bootstrap_db.py:build_fresh()` 会在数据库文件不存在时内部调用 `init_data.py` 建表灌数，并 `alembic stamp head`；无需再手动执行一次 `init_data.py`）。
- 现有数据库中的手工数据会丢失（已决策接受）。
- 本计划不修改表结构、不新增迁移。

## Review Focus

1. **只改种子不删库**：旧库 `seed_auth` 提前返回 → 新权限码不出现；必须执行删库重建流程；由「执行删库重建」步骤与 `test_seed_creates_exactly_45_permission_codes`（隔离库）共同覆盖。
2. **operator 被误授系统管理码**：`test_operator_has_no_system_permission_codes` 断言无 `user:` / `role:` / `permission:` 前缀。
3. **权限码数量偏差**（多一个少一个）：`test_seed_creates_exactly_45_permission_codes` 与 code 集合逐项比较。
4. **重复执行种子**：`test_init_data_is_idempotent` 连续调用 `seed_auth` 两次断言 45 / 77 不变。
5. **`AGENT_DEFS` / `KNOWLEDGE_DEFS` 的 `pop` 副作用**：`seed_knowledge` 使用 `kd.pop("documents")`，第二次执行时若首次已提前返回不受影响，但同进程内重复调用会 KeyError；测试幂等时应使用独立模块状态或在首次调用后重新导入。记录为现有行为，不在本版修改（不影响多次进程内执行，因为每进程只跑一次）。

---

## 一、模块架构

```
init_data.py（根目录）
├── ROLE_DEFS            [(code, name, description)] × 2
├── PERM_DEFS            [(code, name, description)] × 45
├── BUSINESS_PERM_CODES  set[str] × 32
├── SYSTEM_PERM_CODES    set[str] × 13
├── ROLE_PERMISSION_CODES = {"admin": BUSINESS_PERM_CODES | SYSTEM_PERM_CODES,
│                            "operator": BUSINESS_PERM_CODES}
├── ADMIN_CREDENTIALS    ("admin", "123456", "admin@example.com")
├── OPERATOR_CREDENTIALS ("operator", "123456", "operator@example.com")
├── seed_auth(db)        用户 / 角色 / 权限 + 授权
└── seed_providers_and_models / seed_prompts / seed_knowledge /
    seed_tools / seed_agents（业务演示数据，不改）
```

### 1.1 `PERM_DEFS` 清单（45 个）

**业务码（32）— `BUSINESS_PERM_CODES`**

| 模块 | 权限码（name 建议） |
|---|---|
| agent (6) | `agent:list` 查看Agent、`agent:create` 创建Agent、`agent:update` 修改Agent、`agent:delete` 删除Agent、`agent:manage` 启停Agent、`agent:publish` 发布/回滚Agent |
| provider (5) | `provider:list` 查看供应商、`provider:create` 创建供应商、`provider:update` 修改供应商、`provider:delete` 删除供应商、`provider:test` 测试供应商连接 |
| model (4) | `model:list` 查看模型、`model:create` 创建模型、`model:update` 修改模型、`model:delete` 删除模型 |
| prompt (5) | `prompt:list` 查看Prompt、`prompt:create` 创建Prompt、`prompt:update` 修改Prompt、`prompt:delete` 删除Prompt、`prompt:publish` 发布/回滚Prompt |
| knowledge (6) | `knowledge:list` 查看知识库、`knowledge:create` 创建知识库、`knowledge:update` 修改知识库、`knowledge:delete` 删除知识库、`knowledge:upload` 上传文档、`knowledge:test` 检索测试 |
| tool (6) | `tool:list` 查看工具、`tool:create` 注册工具、`tool:update` 修改工具、`tool:delete` 删除工具、`tool:manage` 启停工具、`tool:test` 测试工具 |

**系统管理码（13）— `SYSTEM_PERM_CODES`**

| 模块 | 权限码 |
|---|---|
| user (4) | `user:list`、`user:create`、`user:delete`、`user:assign-role` |
| role (5) | `role:list`、`role:create`、`role:update`、`role:delete`、`role:assign-permission` |
| permission (4) | `permission:list`、`permission:create`、`permission:update`、`permission:delete` |

### 1.2 角色授权矩阵

| 角色 code | 权限数 | 来源 |
|---|---|---|
| `admin` | 45 | `BUSINESS_PERM_CODES | SYSTEM_PERM_CODES` |
| `operator` | 32 | `BUSINESS_PERM_CODES` |

### 1.3 用户种子

| username | password | email | is_superuser | 角色 |
|---|---|---|---|---|
| `admin` | `123456` | `admin@example.com` | True | `admin` |
| `operator` | `123456` | `operator@example.com` | False | `operator` |

---

## 二、数据库 / 存储模型

### 2.1 概念模型（种子数据涉及）

```mermaid
classDiagram
    class User {
        +int id
        +str username
        +str email
        +str hashed_password
        +bool is_superuser
    }
    class Role {
        +int id
        +str code
        +str name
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

### 2.2 物理模型（种子写入的行数）

| 表 | 行数 | 内容 |
|---|---|---|
| `users` | 2 | admin、operator |
| `roles` | 2 | admin、operator |
| `permissions` | 45 | 1.1 清单 |
| `user_roles` | 2 | admin→admin、operator→operator |
| `role_permissions` | 77 | admin 45 + operator 32 |

> 完整表结构见 `database-design-plan.md`（本计划不新增列 / 迁移）。

---

## 三、界面设计（本模块）

本模块无页面变更。种子数据影响的可见内容：

| 页面 | 影响 | 说明 |
|---|---|---|
| `/login` | 可用账号增加 operator | 演示账号 `operator / 123456` |
| `/system/roles` | 角色列表显示 admin（45 权限）与 operator（32 权限） | 角色管理页展示授权差异（原型 `docs/ui/v9_system.html`） |
| `/system/permissions` | 权限管理显示 45 条 | 无通配码 |
| `/system/users` | 用户列表显示 2 个账号 | — |

> 原型与状态见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: 重写 `PERM_DEFS` 与角色授权逻辑

**Files:**
- Modify: `init_data.py`
- Test: `test/test_seed_data.py`（新增，与 `database-design-plan.md` 共享）

**Interfaces:**
- Produces:
  - `BUSINESS_PERM_CODES: set[str]`（32 个，按 1.1 业务码）
  - `SYSTEM_PERM_CODES: set[str]`（13 个，按 1.1 系统管理码）
  - `PERM_DEFS: list[tuple[str, str, str]]`（45 条，`code` 顺序：业务码在前、系统码在后；name / description 按 1.1 建议）
  - `ROLE_PERMISSION_CODES: dict[str, set[str]] = {"admin": BUSINESS_PERM_CODES | SYSTEM_PERM_CODES, "operator": BUSINESS_PERM_CODES}`
  - `OPERATOR_CREDENTIALS = ("operator", "123456", "operator@example.com")`
  - `ROLE_DEFS` 保持 2 个角色（admin、operator）
  - `seed_auth(db)`：移除 `viewer_perms`；对每个角色只授权 `ROLE_PERMISSION_CODES[code]` 中的权限码；写入 admin 与 operator 两个用户及 `user_roles` 关联

- [ ] **Step 1: 写失败测试**

`test/test_seed_data.py`（使用隔离的临时 SQLite 引擎，不使用 `chenguang.db`；fixture 建表后调用 `seed_auth`）：

| 用例 | 断言 |
|---|---|
| `test_seed_creates_exactly_45_permission_codes` | 权限 45 条；code 集合 == `BUSINESS_PERM_CODES | SYSTEM_PERM_CODES`；无任何码含 `*` |
| `test_business_codes_count_32` | `len(BUSINESS_PERM_CODES) == 32` |
| `test_system_codes_count_13` | `len(SYSTEM_PERM_CODES) == 13` |
| `test_admin_role_has_45_permissions` | admin 角色 `len(permissions) == 45` |
| `test_operator_role_has_32_business_permissions` | operator 角色 `len(permissions) == 32` 且集合 == `BUSINESS_PERM_CODES` |
| `test_operator_has_no_system_permission_codes` | operator 的权限码均不以 `user:` / `role:` / `permission:` 开头 |
| `test_no_wildcard_codes` | 不存在以 `:*` 结尾的权限码；`init_data.py` 源码不含 `"agent:*"` 等字面量 |
| `test_operator_account_seeded` | `users` 表含 operator，`is_superuser is False`，角色为 operator |
| `test_admin_account_seeded_with_admin_role` | admin 存在，角色为 admin |
| `test_init_data_is_idempotent` | 连续两次执行 `seed_auth` 后：permissions 45、roles 2、users 2、role_permissions 77 |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_seed_data.py -v`
Expected: 失败（`BUSINESS_PERM_CODES` 不存在 / 权限数仍为旧 12 条）

- [ ] **Step 3: 实现**

1. `init_data.py`：用 `BUSINESS_PERM_CODES` / `SYSTEM_PERM_CODES` 常量重新定义 `PERM_DEFS`（45 条，按 1.1 表）。
2. 新增 `ROLE_PERMISSION_CODES`；`seed_auth` 中删除 `viewer_perms` 与按 `PERM_DEFS` 全量遍历的旧分支，改为 `for pcode in ROLE_PERMISSION_CODES[code]:` 授权。
3. 新增 `OPERATOR_CREDENTIALS` 并在 `seed_auth` 中创建 operator 用户并赋 `operator` 角色；保持 `admin` 用户创建逻辑（`is_superuser=True`）。
4. 打印汇总信息更新：`角色 2, 权限 45`（或含业务/系统拆分）。
5. 业务演示数据（providers / models / prompts / knowledge / tools / agents）不改动。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_seed_data.py -v`
Expected: 13 passed（10 个本任务用例 + 1 个由 `database-design-plan.md` Task 1b 追加的外键 PRAGMA 用例 + 2 个由 Task 2 追加的约束 / 级联用例；三者共用同一文件）

- [ ] **Step 5: 提交**

```bash
git add init_data.py test/test_seed_data.py
git commit -m "data: 重写 45 个权限码与角色授权种子数据"
```

### Task 2: 删库重建本地数据库

**Files:**
- Delete（本地、gitignored）: `chenguang.db`
- 可能备份: `chenguang.db` 中手工数据（已决策接受丢失）

**Interfaces:**
- Consumes: `bootstrap_db.py`（不存在库文件时调用 `init_data.py` 并 `alembic stamp head`）；`init_data.py`（Task 1 的产物）。
- Produces: 本地 `chenguang.db` 含 45 个权限码、admin 45 授权、operator 32 授权、2 个演示账号。

- [ ] **Step 1: 确认无未备份数据（用户确认）**

确认本地 `chenguang.db` 中无需要保留的手工数据后执行删库（`chenguang.db` 在 `.gitignore` 中，不进入版本库）。

- [ ] **Step 2: 删库重建**

Run:
```bash
rm -f chenguang.db
python bootstrap_db.py
```
Expected: `bootstrap_db.py` 内部调用 `init_data.py`（输出 `[auth] 创建用户 ... 权限 45`）并执行 `alembic stamp head`；最后输出「数据库初始化完成」。不要再手动执行第二遍 `init_data.py`。

- [ ] **Step 3: 验证本地库数据**

Run（sqlite3 或 Python）：
```bash
python -c "
import sqlite3
c = sqlite3.connect('chenguang.db')
print('permissions:', c.execute('select count(*) from permissions').fetchone()[0])
print('wildcards:', c.execute(\"select count(*) from permissions where code like '%:*'\").fetchone()[0])
print('users:', c.execute('select username, is_superuser from users').fetchall())
print('admin perms:', c.execute('select count(*) from role_permissions rp join roles r on r.id=rp.role_id where r.code=\'admin\'').fetchone()[0])
print('operator perms:', c.execute('select count(*) from role_permissions rp join roles r on r.id=rp.role_id where r.code=\'operator\'').fetchone()[0])
"
```
Expected: `permissions: 45`、`wildcards: 0`、`users: [('admin', 1), ('operator', 0)]`、`admin perms: 45`、`operator perms: 32`

- [ ] **Step 4: 提交**

本任务只改动本地数据库文件（gitignored），无提交内容；如同时修改了文档则提交相应文档。

### Task 3: 种子数据与接口联调回归

**Files:**
- Edit: `docs/design/plans/cross-module-checklist-plan.md`（在对应清单中勾选，可选）

**Interfaces:**
- Consumes: 全部模块计划（user / role / permission + 9 router）的产物；Task 2 的数据库。
- Produces: 端到端冒烟验证结果。

- [ ] **Step 1: 启动服务**

Run: `uvicorn src.main:app --port 8080 --reload`（或 `start.bat`）

- [ ] **Step 2: 冒烟验证（curl 或 Swagger `/docs`）**

| 验证 | 请求 | 预期 |
|---|---|---|
| 公开接口 | `GET /health`、`GET /api/v1/captcha` | 200 |
| 匿名受保护 | 无 token `GET /api/v1/agents` | `{"code": 401}` |
| admin 登录 | `POST /api/v1/auth/login`（验证码走 `/captcha`） | 返回 token |
| admin 权限 | 调 `GET /api/v1/users/me` | `permissions` 45 个；`len==45` |
| operator 登录 | 同上用 operator | — |
| operator 权限 | 调 `GET /api/v1/users/me` | `permissions` 32 个，无系统管理码 |
| operator 越权 | `GET /api/v1/users` | HTTP 200，`{"code": 403, "message": "无权限执行此操作"}` |
| operator 业务 | `GET /api/v1/agents` | `code == 200` |
| 登出 | `POST /api/v1/auth/logout` → 再调 `/users/me` | 登出 200；再调 `code == 401` |

- [ ] **Step 2: 记录结果**

记录冒烟结果到 `cross-module-checklist-plan.md` 验收表；失败项回到对应模块计划修复。

---

## 五、验收清单

- [ ] `PERM_DEFS` 恰为 45 条，无通配码
- [ ] admin 角色 45 条授权；operator 角色 32 条业务授权、0 条系统管理授权
- [ ] 移除 `viewer_perms` 与旧 `role:assign` / `user:update` 等残留
- [ ] operator 演示账号存在（密码 `123456`，`is_superuser=False`，operator 角色）
- [ ] 本地 `chenguang.db` 已删库重建并验证行数
- [ ] `seed_auth` 幂等（重复执行不重复写入）
- [ ] 冒烟验证表全部通过
