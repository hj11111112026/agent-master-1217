# 模型供应商模块（provider）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 模型供应商管理接口接入 RBAC：router 级要求登录，6 个接口分别挂 `provider:list` / `provider:create` / `provider:update` / `provider:delete` / `provider:test`。

**Architecture:** `src/modules/provider/api.py` 五件套结构不变。V2 为 router 加 `dependencies=[Depends(get_current_user)]`，6 个装饰器按 PRD 5.3.4 挂权限码；`POST /providers/{provider_id}/test` 使用 `provider:test`。operator 拥有全部 5 个 provider 权限码。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 provider 段）

## 全局约束

- 路由前缀 `/providers`，完整路径 `/api/v1/providers`。
- 5 个权限码：`provider:list`、`provider:create`、`provider:update`、`provider:delete`、`provider:test`。
- 业务模块：admin 与 operator 均可访问。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`；未登录 401。
- 不实现通配；不检查 `is_superuser`。
- 通用约束见 `architecture-plan.md`。

## Review Focus

1. **operator 调用 `provider:test`**：业务模块，应有权限（200）；由 `test_operator_can_test_provider` 覆盖。
2. **未登录调用 `/providers/{id}/test`**：401 而非 422；由 `test_unauthenticated_returns_401` 覆盖。
3. **`GET /providers` 分页接口在无 keyword 时**：正常返回分页结构；由 `test_provider_list_ok` 覆盖。
4. **测试连接失败**：`/providers/{id}/test` 抛出业务异常时仍为 HTTP 200 业务码；由 `test_provider_test_failure_is_business_error` 覆盖（仅断言 HTTP 200 且响应有 code 字段）。
5. **删除被模型引用的供应商**：`models.provider_id` 外键 `ON DELETE CASCADE`，删除供应商会级联删除模型；由 `test_deleting_provider_cascades_models` 记录行为（断言删除后模型列表减少），不改变现有行为。

---

## 一、模块架构

```
src/modules/provider/
├── model.py        ModelProvider（既有：name/type/status/endpoint/api_key/description）
├── schema.py       ProviderCreate / ProviderUpdate / ProviderRead（既有）
├── repository.py   ProviderRepository（既有）
├── service.py      ProviderService（既有：create/get/list/update/delete/test_connection）
└── api.py          router = APIRouter(prefix="/providers", tags=["模型供应商"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 |
|---|---|---|---|
| 1 | POST | `/providers` | `provider:create` |
| 2 | GET | `/providers` | `provider:list` |
| 3 | GET | `/providers/{provider_id}` | `provider:list` |
| 4 | PUT | `/providers/{provider_id}` | `provider:update` |
| 5 | DELETE | `/providers/{provider_id}` | `provider:delete` |
| 6 | POST | `/providers/{provider_id}/test` | `provider:test` |

---

## 二、数据库 / 存储模型

### 2.1 概念模型

```mermaid
classDiagram
    class ModelProvider {
        +int id
        +str name
        +str type
        +str status
        +str endpoint
        +str api_key
        +str description
    }
    class LLMModel {
        +int id
        +str name
        +str model_id
        +int provider_id
    }
    ModelProvider "1" --> "*" LLMModel : provider_id
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `model_providers` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `model_providers` | `name` | VARCHAR(100) | NOT NULL | 供应商名称 |
| `model_providers` | `type` | VARCHAR(50) | NOT NULL | openai / anthropic / aliyun / azure / local / custom |
| `model_providers` | `status` | VARCHAR(50) | 默认 `disconnected` | connected / disconnected / error |
| `model_providers` | `endpoint` | VARCHAR(500) | NOT NULL | API 端点 |
| `model_providers` | `api_key` | TEXT | NULL | 密钥（注释：加密存储） |
| `model_providers` | `description` | VARCHAR(500) | NULL | |
| `model_providers` | `created_at` / `updated_at` | DATETIME | BaseModel | |

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/models/providers` 供应商管理 | 按钮门控 | 「新建」按 `provider:create`、编辑按 `provider:update`、删除按 `provider:delete`、「测试连接」按 `provider:test` |
| `/models` 模型管理 | 无变化 | — |

- operator 拥有全部 provider 权限码，因此按钮均可见可用；按钮门控机制仍实现以便未来新增角色。
- 原型参照 `docs/ui/v3_models.html`（模型管理）与 `docs/ui/v9_system.html` 的表格样式；权限门控规则见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: provider router 挂载登录依赖与 5 个权限码

**Files:**
- Modify: `src/modules/provider/api.py`
- Test: `test/test_provider_module.py`（新增）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`；`get_current_user`。
- Produces: `router = APIRouter(prefix="/providers", tags=["模型供应商"], dependencies=[Depends(get_current_user)])`；6 个接口的权限码按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

`test/test_provider_module.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_returns_401` | 不带 token 调 6 个接口 → 全部 `code == 401` |
| `test_operator_can_list_providers` | operator 调 `GET /providers` → `code == 200`（含分页结构） |
| `test_operator_can_test_provider` | operator 调 `POST /providers/{id}/test` → HTTP 200（业务码可能为失败，断言有 `code` 字段） |
| `test_operator_can_create_update_delete_provider` | operator 创建 → 更新 → 删除临时供应商，全部业务码 200 |
| `test_provider_test_failure_is_business_error` | 对不存在 ID 调 test → HTTP 200 且 `code != 200` |
| `test_deleting_provider_cascades_models` | 删除一个带模型的临时供应商后，模型列表不再包含其模型（依赖 SQLite 外键开启，见 `database-design-plan.md` Task 1b） |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_provider_module.py -v`
Expected: 匿名可调 → 失败

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/providers", tags=["模型供应商"], dependencies=[Depends(get_current_user)])`。
2. 各装饰器按 1.1 表加 `dependencies=[Depends(require_permission("..."))]`。
3. 导入 `require_permission`、`get_current_user`。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_provider_module.py -v`
Expected: 6 passed

- [ ] **Step 5: 提交**

```bash
git add src/modules/provider/api.py test/test_provider_module.py
git commit -m "provider: 挂载登录依赖与 provider 权限码"
```

---

## 五、验收清单

- [ ] 未带 token 调 6 个接口 → 401
- [ ] operator 可调全部 6 个接口
- [ ] admin 可调全部 6 个接口
- [ ] 权限码命名 `provider:list/create/update/delete/test`
