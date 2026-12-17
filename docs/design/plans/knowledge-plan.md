# 知识库模块（knowledge）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 知识库管理接口接入 RBAC：router 级要求登录，15 个接口分别挂 `knowledge:list` / `knowledge:create` / `knowledge:update` / `knowledge:delete` / `knowledge:upload` / `knowledge:test`。

**Architecture:** `src/modules/knowledge/api.py` 五件套结构不变。该模块接口最多（15 个），按 PRD 5.3.4 的 knowledge 段映射：读接口归 `knowledge:list`、知识库创建归 `knowledge:create`、编辑 / 配置归 `knowledge:update`、删除类归 `knowledge:delete`、上传 / 重试归 `knowledge:upload`、检索测试归 `knowledge:test`。上传接口已有 `user: User = Depends(get_current_user)`，V2 叠加 router 级与接口级依赖（FastAPI 同一依赖只解析一次）。

**Tech Stack:** FastAPI、SQLAlchemy 2.0 async、Pydantic v2、UploadFile / BackgroundTasks。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4 knowledge 段）

## 全局约束

- 路由前缀 `/knowledge-bases`，完整路径 `/api/v1/knowledge-bases`。
- 6 个权限码：`knowledge:list`、`knowledge:create`、`knowledge:update`、`knowledge:delete`、`knowledge:upload`、`knowledge:test`。
- 业务模块：admin 与 operator 均可访问。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`；未登录 401。
- 不实现通配；不检查 `is_superuser`。
- 通用约束见 `architecture-plan.md`。

## Review Focus

1. **上传接口的多重依赖**（router 级 `get_current_user` + 接口级 `require_permission("knowledge:upload")` + 处理器参数 `user = Depends(get_current_user)`）：三者共存不得报错或重复查询；由 `test_upload_endpoint_dependencies_coexist` 覆盖。
2. **15 个接口逐一挂载、无遗漏**：由 `test_all_knowledge_routes_have_permission_codes` 遍历 router 断言每个路由的 `permission_code` 非空。
3. **`GET /knowledge-bases/{kb_id}/documents/{doc_id}/segments` 归 `knowledge:list`**：只读；由 `test_segments_list_requires_knowledge_list` 覆盖。
4. **`PUT /{kb_id}/segments/{seg_id}` 归 `knowledge:update`**、`DELETE /{kb_id}/segments/{seg_id}` 归 `knowledge:delete`：由 `test_segment_routes_use_update_and_delete` 覆盖。
5. **未登录调上传接口**：401 而非 422（表单参数不应先于认证报错）；由 `test_unauthenticated_returns_401` 覆盖。

---

## 一、模块架构

```
src/modules/knowledge/
├── model.py        KnowledgeBase / Document / Segment（既有）
├── schema.py       KnowledgeBaseCreate/Update/ConfigUpdate/Read、DocumentRead、SegmentRead/Update、RetrievalTest*
├── repository.py   KnowledgeRepository（既有）
├── service.py      KnowledgeService（既有）
└── api.py          router = APIRouter(prefix="/knowledge-bases", tags=["知识库管理"], dependencies=[Depends(get_current_user)])
```

### 1.1 接口与权限码对照

| # | 方法 | 路径 | 权限码 |
|---|---|---|---|
| 1 | POST | `/knowledge-bases` | `knowledge:create` |
| 2 | GET | `/knowledge-bases` | `knowledge:list` |
| 3 | GET | `/knowledge-bases/{kb_id}` | `knowledge:list` |
| 4 | PUT | `/knowledge-bases/{kb_id}` | `knowledge:update` |
| 5 | PUT | `/knowledge-bases/{kb_id}/config` | `knowledge:update` |
| 6 | DELETE | `/knowledge-bases/{kb_id}` | `knowledge:delete` |
| 7 | POST | `/knowledge-bases/{kb_id}/documents` | `knowledge:upload` |
| 8 | GET | `/knowledge-bases/{kb_id}/documents` | `knowledge:list` |
| 9 | DELETE | `/knowledge-bases/{kb_id}/documents/{doc_id}` | `knowledge:delete` |
| 10 | POST | `/knowledge-bases/{kb_id}/documents/{doc_id}/retry` | `knowledge:upload` |
| 11 | GET | `/knowledge-bases/{kb_id}/documents/{doc_id}/segments` | `knowledge:list` |
| 12 | GET | `/knowledge-bases/{kb_id}/segments` | `knowledge:list` |
| 13 | PUT | `/knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:update` |
| 14 | DELETE | `/knowledge-bases/{kb_id}/segments/{seg_id}` | `knowledge:delete` |
| 15 | POST | `/knowledge-bases/{kb_id}/retrieval-test` | `knowledge:test` |

---

## 二、数据库 / 存储模型

### 2.1 概念模型

```mermaid
classDiagram
    class KnowledgeBase {
        +int id
        +str name
        +str description
        +str status
        +int document_count
        +int segment_count
        +str embedding_model
        +str chunk_method
        +int chunk_size
        +int chunk_overlap
        +str retrieval_strategy
        +int top_k
        +float similarity_threshold
        +str created_by
    }
    class Document {
        +int id
        +int knowledge_base_id
        +str file_name
        +str file_type
        +str file_size
        +str minio_path
        +str status
        +int segment_count
        +int word_count
        +str error_message
        +str uploaded_by
        +datetime processed_at
    }
    class Segment {
        +int id
        +int knowledge_base_id
        +int document_id
        +int position
        +text content
        +int word_count
        +int token_count
        +int hit_count
    }
    KnowledgeBase "1" --> "*" Document : knowledge_base_id CASCADE
    Document "1" --> "*" Segment : document_id CASCADE
    KnowledgeBase "1" --> "*" Segment : knowledge_base_id CASCADE
```

### 2.2 物理模型

| 表 | 列 | 类型（MySQL / SQLite） | 约束 | 说明 |
|---|---|---|---|---|
| `knowledge_bases` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `knowledge_bases` | `name` | VARCHAR(200) | NOT NULL | |
| `knowledge_bases` | `description` | VARCHAR(500) | NULL | |
| `knowledge_bases` | `status` | VARCHAR(50) | 默认 `empty` | ready/indexing/error/empty |
| `knowledge_bases` | `document_count` | INT | 默认 0 | |
| `knowledge_bases` | `segment_count` | INT | 默认 0 | |
| `knowledge_bases` | `embedding_model` | VARCHAR(100) | 默认 `text-embedding-ada-002` | |
| `knowledge_bases` | `chunk_method` | VARCHAR(20) | 默认 `fixed` | fixed/sentence/paragraph |
| `knowledge_bases` | `chunk_size` | INT | 默认 500 | |
| `knowledge_bases` | `chunk_overlap` | INT | 默认 50 | |
| `knowledge_bases` | `retrieval_strategy` | VARCHAR(20) | 默认 `hybrid` | vector/fulltext/hybrid |
| `knowledge_bases` | `top_k` | INT | 默认 5 | |
| `knowledge_bases` | `similarity_threshold` | FLOAT | 默认 0.7 | |
| `knowledge_bases` | `created_by` | VARCHAR(100) | NULL | |
| `knowledge_bases` | `created_at` / `updated_at` | DATETIME | BaseModel | |
| `documents` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `documents` | `knowledge_base_id` | BIGINT | FK → knowledge_bases.id ON DELETE CASCADE | |
| `documents` | `file_name` | VARCHAR(500) | NOT NULL | |
| `documents` | `file_type` | VARCHAR(50) | NOT NULL | pdf/docx/md/txt/html/csv |
| `documents` | `file_size` | VARCHAR(50) | NULL | |
| `documents` | `minio_path` | VARCHAR(1000) | NULL | |
| `documents` | `status` | VARCHAR(50) | 默认 `pending` | pending/processing/completed/failed |
| `documents` | `segment_count` | INT | 默认 0 | |
| `documents` | `word_count` | INT | 默认 0 | |
| `documents` | `error_message` | TEXT | NULL | |
| `documents` | `uploaded_by` | VARCHAR(100) | NULL | |
| `documents` | `processed_at` | DATETIME | NULL | |
| `segments` | `id` | BIGINT / INTEGER | PK, 自增 | |
| `segments` | `knowledge_base_id` | BIGINT | FK → knowledge_bases.id ON DELETE CASCADE | |
| `segments` | `document_id` | BIGINT | FK → documents.id ON DELETE CASCADE | |
| `segments` | `position` | INT | NOT NULL | 文档内序号 |
| `segments` | `content` | TEXT | NOT NULL | 分段内容 |
| `segments` | `word_count` | INT | 默认 0 | |
| `segments` | `token_count` | INT | 默认 0 | |
| `segments` | `hit_count` | INT | 默认 0 | 检索命中次数 |

---

## 三、界面设计（本模块）

| 页面 | 变更 | 说明 |
|---|---|---|
| `/knowledge` 知识库列表 | 按钮门控 | 「新建」按 `knowledge:create`、删除按 `knowledge:delete` |
| `/knowledge/:id` 详情 | 按钮门控 | 「上传文档」按 `knowledge:upload`、编辑配置按 `knowledge:update` |
| `/knowledge/:id/documents` | 按钮门控 | 删除文档按 `knowledge:delete`、重试按 `knowledge:upload` |
| `/knowledge/:id/segments` | 按钮门控 | 编辑分段按 `knowledge:update`、删除分段按 `knowledge:delete` |
| `/knowledge/:id/test` | 按钮门控 | 检索测试按 `knowledge:test` |

- 原型参照 `docs/ui/v5_kb.html`；权限门控规则见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: knowledge router 挂载登录依赖与 6 个权限码

**Files:**
- Modify: `src/modules/knowledge/api.py`
- Test: `test/test_knowledge_module.py`（新增）

**Interfaces:**
- Consumes: `require_permission(code: str) -> Callable`；`get_current_user`（已导入，用于上传接口的 `user` 参数）。
- Produces: `router = APIRouter(prefix="/knowledge-bases", tags=["知识库管理"], dependencies=[Depends(get_current_user)])`；15 个接口权限码严格按 1.1 表挂载。

- [ ] **Step 1: 写失败测试**

`test/test_knowledge_module.py` 用例：

| 用例 | 断言 |
|---|---|
| `test_unauthenticated_returns_401` | 不带 token 调 15 个接口 → 全部 `code == 401` |
| `test_all_knowledge_routes_have_permission_codes` | 遍历 `knowledge_router.routes`，排除 `/openapi.json` 等内置路由后每个路由都有 `permission_code` 属性且非空，数量 15 |
| `test_operator_can_list_knowledge_bases` | operator 调 `GET /knowledge-bases` → 200 |
| `test_segments_list_requires_knowledge_list` | `GET /knowledge-bases/{kb_id}/documents/{doc_id}/segments` 与 `GET /{kb_id}/segments` 的 `permission_code == "knowledge:list"` |
| `test_segment_routes_use_update_and_delete` | PUT 分段 → `knowledge:update`；DELETE 分段 → `knowledge:delete` |
| `test_upload_endpoint_dependencies_coexist` | operator 调 `POST /knowledge-bases/{kb_id}/documents`（用内存文件）→ 不因依赖冲突报 500 |
| `test_operator_can_retrieval_test` | operator 调 `POST /knowledge-bases/{kb_id}/retrieval-test` → HTTP 200（业务码可因无向量数据非 200） |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_knowledge_module.py -v`
Expected: 匿名可调 / 无 `permission_code` → 失败

- [ ] **Step 3: 实现**

1. `router = APIRouter(prefix="/knowledge-bases", tags=["知识库管理"], dependencies=[Depends(get_current_user)])`。
2. 各装饰器按 1.1 表加 `dependencies=[Depends(require_permission("..."))]`；上传接口保留处理器参数 `user: User = Depends(get_current_user)`。
3. 导入 `require_permission`。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_knowledge_module.py -v`
Expected: 7 passed

- [ ] **Step 5: 提交**

```bash
git add src/modules/knowledge/api.py test/test_knowledge_module.py
git commit -m "knowledge: 挂载登录依赖与 knowledge 权限码"
```

---

## 五、验收清单

- [ ] 未带 token 调 15 个接口 → 401
- [ ] operator 可调全部 15 个接口
- [ ] 15 个路由全部有权限码，无遗漏
- [ ] 上传接口依赖共存无冲突
