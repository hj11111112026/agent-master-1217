# 工具模块（tool）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 工具管理接口接入 RBAC：router 级要求登录，8 个接口分别挂 `tool:list` / `tool:create` / `tool:update` / `tool:delete` / `tool:manage` / `tool:test`。

**Architecture:** `src/modules/tool/api.py` 五件套结构不变。V2 为 router 加 `dependencies=[Depends(get_current_user)]`，8 个装饰器按 PRD 5.3.4 挂权限码：`enable` / `disable` 共用 `tool:manage`，`test` 使用 `tool:test`。operator 拥有全部 6 个 tool 权限码。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 tool 段）

## 全局约束

- 路由前缀 `/tools`，完整路径 `/api/v1/tools`。
- 6 个权限码：`tool:list`、`tool:create`、`tool:update`、`tool:delete`、`tool:manage`、`tool:test`。
- 业务模块：admin 与 operator 均可访问。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`；未登录 401。
- 不实现通配；不检查 `is_superuser`。
- 通用约束见 `architecture-plan.md`。

## Review Focus

1. **`enable` 与 `disable` 共用 `tool:manage`**：两个路由的 `permission_code` 必须都是 `tool:manage`；由 `test_enable_disable_use_tool_manage` 覆盖。
2. **`POST /tools/{id}/test` 归 `tool:test`**（不是 `tool:manage`）；由 `test_tool_test_route_permission_code` 覆盖。
3. **未登录访问 `/tools/{id}/enable`**：401；由 `test_unauthenticated_returns_401` 覆盖。
4. **operator 启停已禁用工具**：业务状态变化正常；由 `test_operator_can_toggle_tool` 覆盖。
5. **工具名唯一冲突**：`tools.name` 唯一索引，重复创建时现有 service 是否返回业务错误而非 500；由 `test_create_duplicate_tool_name_rejected` 覆盖。

---

## 一、模块架构

```
src/modules/tool/
├── model.py        Tool（既有：name/description/type/status/config/function_definition/统计字段/created_by）
├── schema.py       ToolCreate / ToolUpdate / ToolRead / ToolTestResponse（既有）
├── repository.py   ToolRepository（既有）
├── service.py      ToolService（既有）
└── api.py          router = APIRouter(prefix="/tools", tags=["工具管理"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 |
|---|---|---|---|
| 1 | POST | `/tools` | `tool:create` |
| 2 | GET | `/tools` | `tool:list` |
| 3 | GET | `/tools/{tool_id}` | `tool:list` |
| 4 | PUT | `/tools/{tool_id}` | `tool:update` |
| 5 | DELETE | `/tools/{tool_id}` | `tool:delete` |
| 6 | POST | `/tools/{tool_id}/enable` | `tool:manage` |
| 7 | POST | `/tools/{tool_id}/disable` | `tool:manage` |
| 8 | POST | `/tools/{tool_id}/test` | `tool:test` |

---

## 二、数据库 / 存储模型

### 2.1 概念模型

```mermaid
classDiagram
    class Tool {
        +int id
        +str name
        +str description
        +str type
        +str status
        +json config
        +json function_definition
        +int call_count_7d
        +decimal success_rate
        +int avg_latency
        +str created_by
    }
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `tools` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `tools` | `name` | VARCHAR(200) | UNIQUE, NOT NULL | 工具名称 |
| `tools` | `description` | TEXT | NULL | |
| `tools` | `type` | VARCHAR(50) | NOT NULL | builtin/http_api/custom_function |
| `tools` | `status` | VARCHAR(50) | 默认 `disabled` | enabled/disabled/error |
| `tools` | `config` | JSON | NULL | 因类型而异 |
| `tools` | `function_definition` | JSON | NULL | OpenAI Function Calling 格式 |
| `tools` | `call_count_7d` | INT | 默认 0 | |
| `tools` | `success_rate` | DECIMAL(5,2) | 默认 0 | 成功率 % |
| `tools` | `avg_latency` | INT | 默认 0 | 平均延迟 ms |
| `tools` | `created_by` | VARCHAR(100) | NULL | |
| `tools` | `created_at` / `updated_at` | DATETIME | BaseModel | |

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/tools` 工具列表 | 按钮门控 | 「注册工具」按 `tool:create`、启用/禁用按 `tool:manage`、测试按 `tool:test`、删除按 `tool:delete` |
| `/tools/create` | 路由门控 | 按 `tool:create` |
| `/tools/:id` 工具详情 | 按钮门控 | 编辑按 `tool:update`、启停按 `tool:manage`、测试按 `tool:test` |

- 原型参照 `docs/ui/v6_tools.html`；权限门控规则见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: tool router 挂载登录依赖与 6 个权限码

**Files:**
- Modify: `src/modules/tool/api.py`
- Test: `test/test_tool_module.py`（新增）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`；`get_current_user`。
- Produces: `router = APIRouter(prefix="/tools", tags=["工具管理"], dependencies=[Depends(get_current_user)])`；8 个接口权限码按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

`test/test_tool_module.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_returns_401` | 不带 token 调 8 个接口 → 全部 `code == 401` |
| `test_operator_crud_tool` | operator 创建 → 列表 → 详情 → 更新 → 删除临时工具，全部业务码 200 |
| `test_operator_can_toggle_tool` | operator 调 disable → enable → 状态符合 |
| `test_enable_disable_use_tool_manage` | enable / disable 两个路由的 `permission_code` 均为 `tool:manage` |
| `test_tool_test_route_permission_code` | test 路由的 `permission_code == "tool:test"` |
| `test_create_duplicate_tool_name_rejected` | 创建同名工具 → 业务码非 200（不得 500） |
| `test_admin_can_list_tools` | admin 调 `GET /tools` → 200 |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_tool_module.py -v`
Expected: 匿名可调 → 失败

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/tools", tags=["工具管理"], dependencies=[Depends(get_current_user)])`。
2. 各装饰器按 1.1 表加 `dependencies=[Depends(require_permission("..."))]`。
3. 导入 `require_permission`、`get_current_user`。
4. 在 `ToolService.create_tool` 中**必须**增加同名工具存在性检查，重复时抛 `BizException(code=400, message="工具名称已存在")`（避免 IntegrityError 导致 500）。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_tool_module.py -v`
Expected: 7 passed

- [ ] **Step 5: 提交**

```bash
git add src/modules/tool/api.py test/test_tool_module.py
git commit -m "tool: 挂载登录依赖与 tool 权限码"
```

---

## 五、验收清单

- [ ] 未带 token 调 8 个接口 → 401
- [ ] operator 可调全部 8 个接口
- [ ] enable / disable 用 `tool:manage`，test 用 `tool:test`
