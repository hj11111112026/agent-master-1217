# Prompt 模块（prompt）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prompt 管理接口接入 RBAC：router 级要求登录，8 个接口分别挂 `prompt:list` / `prompt:create` / `prompt:update` / `prompt:delete` / `prompt:publish`。

**Architecture:** `src/modules/prompt/api.py` 五件套结构不变。V2 为 router 加 `dependencies=[Depends(get_current_user)]`，8 个装饰器按 PRD 5.3.4 挂权限码；`publish` 与 `rollback` 共用 `prompt:publish`。operator 拥有全部 5 个 prompt 权限码。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 prompt 段）

## 全局约束

- 路由前缀 `/prompts`，完整路径 `/api/v1/prompts`。
- 5 个权限码：`prompt:list`、`prompt:create`、`prompt:update`、`prompt:delete`、`prompt:publish`。
- 业务模块：admin 与 operator 均可访问。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`；未登录 401。
- 不实现通配；不检查 `is_superuser`。
- 通用约束见 `architecture-plan.md`。

## Review Focus

1. **`POST /prompts/{id}/publish` 与 `POST /prompts/{id}/rollback` 使用同一 `prompt:publish`**：两者权限码一致；由 `test_publish_and_rollback_use_prompt_publish` 覆盖。
2. **`GET /prompts/{id}/versions` 归入 `prompt:list`**：只读，operator 200；由 `test_operator_can_list_versions` 覆盖。
3. **未登录访问 `/prompts/{id}/publish`**：401 而非 405/422；由 `test_unauthenticated_returns_401` 覆盖。
4. **`prompt:list` 以外的写接口在 operator 下也应 200**（operator 全权业务）；由 `test_operator_crud_prompt` 覆盖。
5. **回滚到不属于当前 Prompt 的版本 ID**：`PromptService.rollback` 会抛 `BizException(code=42002, message="版本不存在")`；由 `test_rollback_invalid_version_is_business_error` 覆盖（发布版本号由 `_next_version` 自动递增，不存在重复版本号的失败场景）。

---

## 一、模块架构

```
src/modules/prompt/
├── model.py        Prompt / PromptVersion（既有）
├── schema.py       PromptCreate / PromptUpdate / PromptRead / PromptVersionRead / PublishRequest / RollbackRequest
├── repository.py   PromptRepository（既有）
├── service.py      PromptService（既有：create/get/list/update/delete/publish/rollback/get_versions）
└── api.py          router = APIRouter(prefix="/prompts", tags=["Prompt管理"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 |
|---|---|---|---|
| 1 | POST | `/prompts` | `prompt:create` |
| 2 | GET | `/prompts` | `prompt:list` |
| 3 | GET | `/prompts/{prompt_id}` | `prompt:list` |
| 4 | PUT | `/prompts/{prompt_id}` | `prompt:update` |
| 5 | DELETE | `/prompts/{prompt_id}` | `prompt:delete` |
| 6 | POST | `/prompts/{prompt_id}/publish` | `prompt:publish` |
| 7 | GET | `/prompts/{prompt_id}/versions` | `prompt:list` |
| 8 | POST | `/prompts/{prompt_id}/rollback` | `prompt:publish` |

---

## 二、数据库 / 存储模型

### 2.1 概念模型

```mermaid
classDiagram
    class Prompt {
        +int id
        +str name
        +str description
        +str category
        +json tags
        +text content
        +json variables
        +str version
        +str status
        +str created_by
    }
    class PromptVersion {
        +int id
        +int prompt_id
        +str version
        +text content
        +str changelog
        +bool is_current
        +str published_by
        +datetime published_at
    }
    Prompt "1" --> "*" PromptVersion : prompt_id CASCADE
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `prompts` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `prompts` | `name` | VARCHAR(200) | NOT NULL | |
| `prompts` | `description` | VARCHAR(500) | NULL | |
| `prompts` | `category` | VARCHAR(50) | 默认 `general` | |
| `prompts` | `tags` | JSON | NULL | JSON 数组 |
| `prompts` | `content` | TEXT | NOT NULL | 正文 |
| `prompts` | `variables` | JSON | NULL | JSON 数组 |
| `prompts` | `version` | VARCHAR(50) | 默认 `v0.1` | 当前版本号 |
| `prompts` | `status` | VARCHAR(50) | 默认 `draft` | draft / published |
| `prompts` | `created_by` | VARCHAR(100) | NULL | |
| `prompts` | `created_at` / `updated_at` | DATETIME | BaseModel | |
| `prompt_versions` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `prompt_versions` | `prompt_id` | BIGINT | FK → prompts.id ON DELETE CASCADE | |
| `prompt_versions` | `version` | VARCHAR(50) | NOT NULL | 版本号 |
| `prompt_versions` | `content` | TEXT | NOT NULL | 内容快照 |
| `prompt_versions` | `changelog` | VARCHAR(500) | NULL | |
| `prompt_versions` | `is_current` | BOOL | 默认 FALSE | |
| `prompt_versions` | `published_by` | VARCHAR(100) | NULL | |
| `prompt_versions` | `published_at` | DATETIME | NULL | |

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/prompts` Prompt 列表 | 按钮门控 | 「新建」按 `prompt:create`、编辑按 `prompt:update`、删除按 `prompt:delete`、「发布」按 `prompt:publish` |
| `/prompts/create`、`/prompts/:id/edit` | 路由门控 | 按 `prompt:create` / `prompt:update` |
| `/prompts/:id/versions` | 页面 | 发布 / 回滚按钮按 `prompt:publish` 显示 |

- 原型参照 `docs/ui/v4_prompts.html`；权限门控规则见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: prompt router 挂载登录依赖与 5 个权限码

**Files:**
- Modify: `src/modules/prompt/api.py`
- Test: `test/test_prompt_module.py`（新增）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`；`get_current_user`。
- Produces: `router = APIRouter(prefix="/prompts", tags=["Prompt管理"], dependencies=[Depends(get_current_user)])`；8 个接口权限码按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

`test/test_prompt_module.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_returns_401` | 不带 token 调 8 个接口 → 全部 `code == 401` |
| `test_operator_crud_prompt` | operator 创建 → 列表 → 详情 → 更新 → 删除临时 Prompt，全部业务码 200 |
| `test_operator_can_list_versions` | operator 调 `GET /prompts/{id}/versions` → 200 |
| `test_publish_and_rollback_use_prompt_publish` | 遍历 prompt router 中 publish / rollback 两个路由的 `permission_code` 均为 `prompt:publish` |
| `test_rollback_invalid_version_is_business_error` | 调 `POST /prompts/{id}/rollback` 传 `{"version_id": 999999}` → HTTP 200 且业务码非 200（`code == 42002`） |
| `test_admin_can_list_prompts` | admin 调 `GET /prompts` → 200 |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_prompt_module.py -v`
Expected: 匿名可调 → 失败

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/prompts", tags=["Prompt管理"], dependencies=[Depends(get_current_user)])`。
2. 各装饰器按 1.1 表加 `dependencies=[Depends(require_permission("..."))]`。
3. 导入 `require_permission`、`get_current_user`。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_prompt_module.py -v`
Expected: 6 passed

- [ ] **Step 5: 提交**

```bash
git add src/modules/prompt/api.py test/test_prompt_module.py
git commit -m "prompt: 挂载登录依赖与 prompt 权限码"
```

---

## 五、验收清单

- [ ] 未带 token 调 8 个接口 → 401
- [ ] operator 可调全部 8 个接口
- [ ] publish / rollback 权限码为 `prompt:publish`
- [ ] versions 权限码为 `prompt:list`
