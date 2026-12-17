# 模型模块（model）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 模型管理接口接入 RBAC：router 级要求登录，5 个接口分别挂 `model:list` / `model:create` / `model:update` / `model:delete`。

**Architecture:** `src/modules/model/api.py` 五件套结构不变。V2 为 router 加 `dependencies=[Depends(get_current_user)]`，5 个装饰器按 PRD 5.3.4 挂权限码。operator 拥有全部 4 个 model 权限码。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 model 段）

## 全局约束

- 路由前缀 `/models`，完整路径 `/api/v1/models`。
- 4 个权限码：`model:list`、`model:create`、`model:update`、`model:delete`。
- 业务模块：admin 与 operator 均可访问。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`；未登录 401。
- 不实现通配；不检查 `is_superuser`。
- 通用约束见 `architecture-plan.md`。

## Review Focus

1. **`GET /models/{model_id}` 与 `GET /models` 的静态段冲突**：只存在动态段；无冲突。验证未登录访问 `/models` 返回 401 而非 422；由 `test_unauthenticated_returns_401` 覆盖。
2. **operator 创建模型**：业务权限，200；由 `test_operator_crdu_model` 覆盖。
3. **删除不存在的模型**：现有 service 抛业务异常，HTTP 200 业务码；由 `test_delete_missing_model_is_business_error` 覆盖。
4. **创建时 `model_id` 唯一冲突**：数据库唯一约束在未校验时会抛 IntegrityError → 500；由 `test_create_duplicate_model_id_rejected` 覆盖，实现时必须在 `ModelService.create_model` 中做存在性检查并抛 `BizException(code=400, message="模型已存在")`。
5. **关联 `provider_id` 不存在**：现有 service 是否校验；测试断言返回业务错误而非 500；由 `test_create_model_with_invalid_provider` 覆盖。

---

## 一、模块架构

```
src/modules/model/
├── model.py        LLMModel（既有：name/model_id/provider_id/capabilities/context_length/status/价格/is_default/description）
├── schema.py       ModelCreate / ModelUpdate / ModelRead（既有）
├── repository.py   ModelRepository（既有）
├── service.py      ModelService（既有）
└── api.py          router = APIRouter(prefix="/models", tags=["模型管理"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 |
|---|---|---|---|
| 1 | POST | `/models` | `model:create` |
| 2 | GET | `/models` | `model:list` |
| 3 | GET | `/models/{model_id}` | `model:list` |
| 4 | PUT | `/models/{model_id}` | `model:update` |
| 5 | DELETE | `/models/{model_id}` | `model:delete` |

---

## 二、数据库 / 存储模型

### 2.1 概念模型

```mermaid
classDiagram
    class LLMModel {
        +int id
        +str name
        +str model_id
        +int provider_id
        +str capabilities
        +int context_length
        +str status
        +decimal input_price
        +decimal output_price
        +str currency
        +bool is_default
        +str description
    }
    class ModelProvider {
        +int id
        +str name
    }
    class Agent {
        +int id
        +str name
        +int model_id
    }
    ModelProvider "1" --> "*" LLMModel : provider_id CASCADE
    LLMModel "1" --> "*" Agent : model_id SET NULL
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `models` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `models` | `name` | VARCHAR(100) | NOT NULL | 显示名 |
| `models` | `model_id` | VARCHAR(100) | UNIQUE, NOT NULL | 模型标识，如 `gpt-4o` |
| `models` | `provider_id` | BIGINT | FK → model_providers.id ON DELETE CASCADE | 所属供应商 |
| `models` | `capabilities` | VARCHAR(500) | NULL | 逗号分隔：function_call,vision,streaming |
| `models` | `context_length` | INT | 默认 4096 | |
| `models` | `status` | VARCHAR(50) | 默认 `available` | available/unavailable/rate_limited |
| `models` | `input_price` | DECIMAL(10,6) | 默认 0 | 每 1K tokens |
| `models` | `output_price` | DECIMAL(10,6) | 默认 0 | |
| `models` | `currency` | VARCHAR(10) | 默认 `USD` | |
| `models` | `is_default` | BOOL | 默认 FALSE | |
| `models` | `description` | TEXT | NULL | |
| `models` | `created_at` / `updated_at` | DATETIME | BaseModel | |

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/models` 模型管理 | 按钮门控 | 「添加模型」按 `model:create`、编辑按 `model:update`、删除按 `model:delete` |
| `/models/create`、`/models/:id/edit` | 路由门控 | 分别按 `model:create` / `model:update`；无权限显示 403 |

- operator 拥有全部 model 权限码，操作均可见。
- 原型参照 `docs/ui/v3_models.html`；权限门控规则见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: model router 挂载登录依赖与 4 个权限码

**Files:**
- Modify: `src/modules/model/api.py`
- Test: `test/test_model_module.py`（新增）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`；`get_current_user`。
- Produces: `router = APIRouter(prefix="/models", tags=["模型管理"], dependencies=[Depends(get_current_user)])`；5 个接口权限码按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

`test/test_model_module.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_returns_401` | 不带 token 调 5 个接口 → 全部 `code == 401` |
| `test_operator_crdu_model` | operator 创建 → 列表 → 详情 → 更新 → 删除临时模型，全部业务码 200 |
| `test_admin_can_list_models` | admin 调 `GET /models` → 200 |
| `test_delete_missing_model_is_business_error` | 删除不存在 ID → HTTP 200 且 `code != 200` |
| `test_create_duplicate_model_id_rejected` | 创建 `model_id` 与现有一致的模型 → 业务码非 200（由 `ModelService.create_model` 的存在性检查保证，不得 500） |
| `test_create_model_with_invalid_provider` | 用不存在的 `provider_id` 创建 → 业务码非 200（服务端应校验或捕获 IntegrityError 转 BizException） |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_model_module.py -v`
Expected: 匿名可调 → 失败

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/models", tags=["模型管理"], dependencies=[Depends(get_current_user)])`。
2. 各装饰器按 1.1 表加 `dependencies=[Depends(require_permission("..."))]`。
3. 导入 `require_permission`、`get_current_user`。
4. 在 `ModelService.create_model` 中**必须**增加重复 `model_id` 存在性检查，重复时抛 `BizException(code=400, message="模型已存在")`（避免 IntegrityError 导致 500）。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_model_module.py -v`
Expected: 6 passed

- [ ] **Step 5: 提交**

```bash
git add src/modules/model/api.py test/test_model_module.py
git commit -m "model: 挂载登录依赖与 model 权限码"
```

---

## 五、验收清单

- [ ] 未带 token 调 5 个接口 → 401
- [ ] operator 可调全部 5 个接口
- [ ] admin 可调全部 5 个接口
- [ ] 权限码命名 `model:list/create/update/delete`
