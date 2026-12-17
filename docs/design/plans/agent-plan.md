# Agent 模块（agent）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Agent 管理接口接入 RBAC：router 级要求登录，10 个接口分别挂 `agent:list` / `agent:create` / `agent:update` / `agent:delete` / `agent:manage` / `agent:publish`。

**Architecture:** `src/modules/agent/api.py` 五件套结构不变。V2 为 router 加 `dependencies=[Depends(get_current_user)]`，10 个装饰器按 PRD 5.3.4 挂权限码：`start` / `stop` 共用 `agent:manage`，`publish` / `rollback` 共用 `agent:publish`，`versions` 归 `agent:list`。operator 拥有全部 6 个 agent 权限码。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 agent 段）

## 全局约束

- 路由前缀 `/agents`，完整路径 `/api/v1/agents`。
- 6 个权限码：`agent:list`、`agent:create`、`agent:update`、`agent:delete`、`agent:manage`、`agent:publish`。
- 业务模块：admin 与 operator 均可访问。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`；未登录 401。
- 不实现通配；不检查 `is_superuser`。
- 通用约束见 `architecture-plan.md`。

## Review Focus

1. **`POST /agents/{id}/publish` 与 `POST /agents/{id}/rollback` 共用 `agent:publish`**；由 `test_publish_rollback_share_code` 覆盖。
2. **`start` / `stop` 共用 `agent:manage`**，`versions` 归 `agent:list`；由 `test_start_stop_versions_codes` 覆盖。
3. **未登录调 `/agents/{id}/start`**：401；由 `test_unauthenticated_returns_401` 覆盖。
4. **operator 全流程**：创建 → 启动 → 停止 → 发布 → 版本列表 → 回滚 → 删除临时 Agent 全部 200；由 `test_operator_agent_lifecycle` 覆盖。
5. **Agent 状态机非法操作**（如对 draft 直接 stop）：现有 service 返回业务异常；测试断言 HTTP 200 且响应有 code；由 `test_invalid_agent_transition_is_business_error` 覆盖。

---

## 一、模块架构

```
src/modules/agent/
├── model.py        Agent / AgentVersion（既有）
├── schema.py       AgentCreate / AgentUpdate / AgentRead / AgentVersionRead / PublishRequest / RollbackRequest
├── repository.py   AgentRepository（既有）
├── service.py      AgentService（既有：create_agent/list_agents/get_agent/update_agent/delete_agent/start_agent/stop_agent/publish/rollback/get_versions）
└── api.py          router = APIRouter(prefix="/agents", tags=["Agent管理"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 |
|---|---|---|---|
| 1 | POST | `/agents` | `agent:create` |
| 2 | GET | `/agents` | `agent:list` |
| 3 | GET | `/agents/{agent_id}` | `agent:list` |
| 4 | PUT | `/agents/{agent_id}` | `agent:update` |
| 5 | DELETE | `/agents/{agent_id}` | `agent:delete` |
| 6 | POST | `/agents/{agent_id}/start` | `agent:manage` |
| 7 | POST | `/agents/{agent_id}/stop` | `agent:manage` |
| 8 | POST | `/agents/{agent_id}/publish` | `agent:publish` |
| 9 | GET | `/agents/{agent_id}/versions` | `agent:list` |
| 10 | POST | `/agents/{agent_id}/rollback` | `agent:publish` |

---

## 二、数据库 / 存储模型

### 2.1 概念模型

```mermaid
classDiagram
    class Agent {
        +int id
        +str name
        +str description
        +str type
        +str status
        +int model_id
        +json config
        +float success_rate
        +int call_count_7d
        +str version
        +str created_by
    }
    class AgentVersion {
        +int id
        +int agent_id
        +str version
        +json config
        +str changelog
        +bool is_current
        +str published_by
        +datetime published_at
    }
    class LLMModel {
        +int id
        +str name
    }
    Agent "1" --> "*" AgentVersion : agent_id CASCADE
    LLMModel "1" --> "*" Agent : model_id SET NULL
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `agents` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `agents` | `name` | VARCHAR(200) | NOT NULL | |
| `agents` | `description` | TEXT | NULL | |
| `agents` | `type` | VARCHAR(50) | NOT NULL | conversation/tool/analysis/creative/workflow |
| `agents` | `status` | VARCHAR(50) | 默认 `draft` | active/inactive/error/draft |
| `agents` | `model_id` | BIGINT | FK → models.id ON DELETE SET NULL, NULL | |
| `agents` | `config` | JSON | NULL | 完整配置 |
| `agents` | `success_rate` | DECIMAL(5,2) | 默认 0 | |
| `agents` | `call_count_7d` | INT | 默认 0 | |
| `agents` | `version` | VARCHAR(50) | 默认 `v0.1` | 当前版本 |
| `agents` | `created_by` | VARCHAR(100) | NULL | |
| `agents` | `created_at` / `updated_at` | DATETIME | BaseModel | |
| `agent_versions` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `agent_versions` | `agent_id` | BIGINT | FK → agents.id ON DELETE CASCADE | |
| `agent_versions` | `version` | VARCHAR(50) | NOT NULL | |
| `agent_versions` | `config` | JSON | NULL | 配置快照 |
| `agent_versions` | `changelog` | VARCHAR(500) | NULL | |
| `agent_versions` | `is_current` | BOOL | 默认 FALSE | |
| `agent_versions` | `published_by` | VARCHAR(100) | NULL | |
| `agent_versions` | `published_at` | DATETIME | NULL | |

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/agents` Agent 列表 | 按钮门控 | 「新建」按 `agent:create`、删除按 `agent:delete`、启动/停止按 `agent:manage`、发布按 `agent:publish` |
| `/agents/create`、`/agents/:id/edit` | 路由门控 | 按 `agent:create` / `agent:update` |
| `/agents/:id` 详情 | 按钮门控 | 编辑、启停、发布、回滚按各自权限码 |
| `/agents/:id/versions` | 按钮门控 | 回滚按 `agent:publish` |
| `/agents/:id/test`、`/agents/:id/monitor` | 无权限码 | 只读 / 测试页面按 `agent:list` 路由门控（页面内操作按钮待后续版本定义权限码） |

- 原型参照 `docs/ui/v2_agents.html`；权限门控规则见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: agent router 挂载登录依赖与 6 个权限码

**Files:**
- Modify: `src/modules/agent/api.py`
- Test: `test/test_agent_module.py`（新增）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`；`get_current_user`。
- Produces: `router = APIRouter(prefix="/agents", tags=["Agent管理"], dependencies=[Depends(get_current_user)])`；10 个接口权限码按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

`test/test_agent_module.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_returns_401` | 不带 token 调 10 个接口 → 全部 `code == 401` |
| `test_publish_rollback_share_code` | publish / rollback 路由的 `permission_code == "agent:publish"` |
| `test_start_stop_versions_codes` | start/stop → `agent:manage`；versions → `agent:list` |
| `test_operator_agent_lifecycle` | operator 创建 → 启动 → 停止 → 发布 → 版本列表 → 回滚 → 删除临时 Agent，全部业务码 200 |
| `test_invalid_agent_transition_is_business_error` | 对不存在 ID 调 start → HTTP 200 且业务码非 200 |
| `test_admin_can_list_agents` | admin 调 `GET /agents` → 200 |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_agent_module.py -v`
Expected: 匿名可调 → 失败

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/agents", tags=["Agent管理"], dependencies=[Depends(get_current_user)])`。
2. 各装饰器按 1.1 表加 `dependencies=[Depends(require_permission("..."))]`。
3. 导入 `require_permission`、`get_current_user`。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_agent_module.py -v`
Expected: 6 passed

- [ ] **Step 5: 提交**

```bash
git add src/modules/agent/api.py test/test_agent_module.py
git commit -m "agent: 挂载登录依赖与 agent 权限码"
```

---

## 五、验收清单

- [ ] 未带 token 调 10 个接口 → 401
- [ ] operator 可调全部 10 个接口（含新建 / 删除 / 发布）
- [ ] 10 个路由全部有权限码，publish/rollback 共用 `agent:publish`
