# 数据库设计实施计划（概念模型 + 物理模型）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 给出 RBAC V2 数据库的完整概念模型（类图）与物理模型（ER 模型），明确本版不新增表 / 列 / 迁移，仅重写权限种子数据并执行删库重建，使 45 个权限码与 admin / operator 两个角色的授权正确落库。

**Architecture:** 数据库使用 SQLAlchemy 2.0 声明式 ORM（`src/core/base_model.py:BaseModel` 提供 `id` / `created_at` / `updated_at`）。本地 SQLite（`chenguang.db`），生产 MySQL 8.4。业务模块保持五件套中的 `model.py` 定义；RBAC 由 `users` / `roles` / `permissions` 三表 + `user_roles` / `role_permissions` 两张 M:N 关联表构成。

**Tech Stack:** SQLAlchemy 2.0 async、aiosqlite（本地）/ MySQL 8.4（生产）、Alembic（迁移）、`init_data.py`（种子数据）。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（5.3.4、5.6、6.1）

## 全局约束

- 主键统一 `id`：`BigInteger().with_variant(Integer, "sqlite")`，自增；所有表含 `created_at`、`updated_at`（`server_default=func.now()`，`updated_at` 带 `onupdate`）。
- 关联表复合主键天然防重复，外键 `ondelete="CASCADE"`。
- `permissions.code`、`roles.code`、`users.username`、`users.email`、`models.model_id`、`tools.name` 均为唯一约束。
- 权限码 `模块:动作`，共 45 个，不实现通配 `*`。
- 本版**不新增表、不新增列、不新增迁移**；只改权限种子数据与重建本地库。
- 种子数据落地方式：删库重建（`rm chenguang.db` → `python bootstrap_db.py`；`bootstrap_db.py:build_fresh()` 内部会调用 `init_data.py` 并 `alembic stamp head`，无需再手动执行 `init_data.py`）。
- `init_data.py` 的 `seed_auth` 在 User 表非空时整体提前返回，因此必须删库，不能只改种子文件。
- 演示数据可完全由 `init_data.py` 再生；现有库中手工造的数据将丢失（已决策接受）。

## Review Focus

1. **旧库只改种子不删库**：`seed_auth` 提前返回导致 45 个新权限码不出现、旧 `agent:*` 残留 → 所有授权校验失败；由 `test_seed_creates_exactly_45_permission_codes`（在全新测试库执行）与 `init-data-plan.md` 的删库步骤共同覆盖。
2. **`admin` 角色权限不足 45 或 `operator` 超过 32**：由 `test_admin_role_has_45_permissions`、`test_operator_role_has_32_business_permissions` 覆盖。
3. **`operator` 意外拥有任何系统管理权限码**：由 `test_operator_has_no_system_permission_codes` 覆盖。
4. **重复执行 `init_data.py`**：幂等；第二次执行不得产生重复权限码或重复授权；由 `test_init_data_is_idempotent` 覆盖。
5. **存在重复权限码或悬空关联**：唯一约束 + 复合主键 + 外键 CASCADE 保证；由 `test_permission_code_unique_constraint` 与 `test_cascade_delete_role_cleans_role_permissions` 覆盖。

---

## 一、概念模型（类图）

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
        +datetime created_at
        +datetime updated_at
        +list~Role~ roles
    }

    class Role {
        +int id
        +str code
        +str name
        +str description
        +datetime created_at
        +datetime updated_at
        +list~Permission~ permissions
    }

    class Permission {
        +int id
        +str code
        +str name
        +str description
        +datetime created_at
        +datetime updated_at
    }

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
        +str capabilities
        +int context_length
        +str status
        +decimal input_price
        +decimal output_price
        +str currency
        +bool is_default
        +str description
    }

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

    User "*" --> "*" Role : user_roles
    Role "*" --> "*" Permission : role_permissions
    ModelProvider "1" --> "*" LLMModel : provider_id CASCADE
    LLMModel "1" --> "*" Agent : model_id SET NULL
    Agent "1" --> "*" AgentVersion : agent_id CASCADE
    Prompt "1" --> "*" PromptVersion : prompt_id CASCADE
    KnowledgeBase "1" --> "*" Document : knowledge_base_id CASCADE
    Document "1" --> "*" Segment : document_id CASCADE
    KnowledgeBase "1" --> "*" Segment : knowledge_base_id CASCADE
```

### 1.1 概念模型说明

| 实体 | 业务含义 | 关键约束 |
|---|---|---|
| User | 平台账号 | username / email 唯一；`is_superuser` 仅运维后门，不参与授权判定 |
| Role | 角色（admin / operator） | code 唯一 |
| Permission | 权限码（45 个） | code 唯一；`模块:动作` |
| user_roles | 用户-角色 M:N | 复合 PK（user_id, role_id） |
| role_permissions | 角色-权限 M:N | 复合 PK（role_id, permission_id） |
| ModelProvider | 模型供应商 | 删除级联删除其模型 |
| LLMModel | 大语言模型 | model_id 唯一；属于一个供应商；被 Agent 引用时删除置空 |
| Agent / AgentVersion | Agent 与版本快照 | Agent 删除级联删除版本 |
| Prompt / PromptVersion | Prompt 与版本快照 | Prompt 删除级联删除版本 |
| KnowledgeBase / Document / Segment | 知识库、文档、分段 | 三级级联删除；Segment 同时保留 knowledge_base_id（冗余外键，便于按库检索） |
| Tool | 可调用工具 | name 唯一 |

---

## 二、物理模型（ER 模型）

```mermaid
erDiagram
    users ||--o{ user_roles : "user_id"
    roles ||--o{ user_roles : "role_id"
    roles ||--o{ role_permissions : "role_id"
    permissions ||--o{ role_permissions : "permission_id"

    model_providers ||--o{ models : "provider_id"
    models ||--o{ agents : "model_id"
    agents ||--o{ agent_versions : "agent_id"
    prompts ||--o{ prompt_versions : "prompt_id"
    knowledge_bases ||--o{ documents : "knowledge_base_id"
    documents ||--o{ segments : "document_id"
    knowledge_bases ||--o{ segments : "knowledge_base_id"

    users {
        bigint id PK
        varchar(50) username UK
        varchar(100) email UK
        varchar(255) hashed_password
        bool is_active
        bool is_superuser
        datetime last_login
        datetime created_at
        datetime updated_at
    }
    roles {
        bigint id PK
        varchar(100) code UK
        varchar(100) name
        varchar(200) description
        datetime created_at
        datetime updated_at
    }
    permissions {
        bigint id PK
        varchar(100) code UK
        varchar(100) name
        varchar(200) description
        datetime created_at
        datetime updated_at
    }
    user_roles {
        bigint user_id PK,FK
        bigint role_id PK,FK
    }
    role_permissions {
        bigint role_id PK,FK
        bigint permission_id PK,FK
    }
    model_providers {
        bigint id PK
        varchar(100) name
        varchar(50) type
        varchar(50) status
        varchar(500) endpoint
        text api_key
        varchar(500) description
    }
    models {
        bigint id PK
        varchar(100) name
        varchar(100) model_id UK
        bigint provider_id FK
        varchar(500) capabilities
        int context_length
        varchar(50) status
        decimal input_price
        decimal output_price
        varchar(10) currency
        bool is_default
        text description
    }
    prompts {
        bigint id PK
        varchar(200) name
        varchar(500) description
        varchar(50) category
        json tags
        text content
        json variables
        varchar(50) version
        varchar(50) status
        varchar(100) created_by
    }
    prompt_versions {
        bigint id PK
        bigint prompt_id FK
        varchar(50) version
        text content
        varchar(500) changelog
        bool is_current
        varchar(100) published_by
        datetime published_at
    }
    knowledge_bases {
        bigint id PK
        varchar(200) name
        varchar(500) description
        varchar(50) status
        int document_count
        int segment_count
        varchar(100) embedding_model
        varchar(20) chunk_method
        int chunk_size
        int chunk_overlap
        varchar(20) retrieval_strategy
        int top_k
        float similarity_threshold
        varchar(100) created_by
    }
    documents {
        bigint id PK
        bigint knowledge_base_id FK
        varchar(500) file_name
        varchar(50) file_type
        varchar(50) file_size
        varchar(1000) minio_path
        varchar(50) status
        int segment_count
        int word_count
        text error_message
        varchar(100) uploaded_by
        datetime processed_at
    }
    segments {
        bigint id PK
        bigint knowledge_base_id FK
        bigint document_id FK
        int position
        text content
        int word_count
        int token_count
        int hit_count
    }
    tools {
        bigint id PK
        varchar(200) name UK
        text description
        varchar(50) type
        varchar(50) status
        json config
        json function_definition
        int call_count_7d
        decimal success_rate
        int avg_latency
        varchar(100) created_by
    }
    agents {
        bigint id PK
        varchar(200) name
        text description
        varchar(50) type
        varchar(50) status
        bigint model_id FK
        json config
        decimal success_rate
        int call_count_7d
        varchar(50) version
        varchar(100) created_by
    }
    agent_versions {
        bigint id PK
        bigint agent_id FK
        varchar(50) version
        json config
        varchar(500) changelog
        bool is_current
        varchar(100) published_by
        datetime published_at
    }
```

> 注：除 `user_roles`、`role_permissions` 两张关联表（仅复合主键，无 `id` / 时间戳）外，上述全部业务表均隐含 `id`（BigInteger / SQLite variant Integer，PK，自增）、`created_at`、`updated_at`（DATETIME）。`UK` 为唯一约束，`FK` 为外键。

### 2.1 表清单与数据量（种子数据）

| # | 表名 | 类别 | 种子数据量 | 所属模块 |
|---|---|---|---|---|
| 1 | `users` | 系统 | 2（admin、operator） | user |
| 2 | `roles` | 系统 | 2（admin、operator） | role |
| 3 | `permissions` | 系统 | 45 | permission |
| 4 | `user_roles` | 关联 | 2 | user / role |
| 5 | `role_permissions` | 关联 | 45 + 32 = 77 | role / permission |
| 6 | `model_providers` | 业务 | 5 | provider |
| 7 | `models` | 业务 | 10 | model |
| 8 | `prompts` | 业务 | 4 | prompt |
| 9 | `prompt_versions` | 业务 | 4 | prompt |
| 10 | `knowledge_bases` | 业务 | 3 | knowledge |
| 11 | `documents` | 业务 | 4 | knowledge |
| 12 | `segments` | 业务 | 8 | knowledge |
| 13 | `tools` | 业务 | 4 | tool |
| 14 | `agents` | 业务 | 4 | agent |
| 15 | `agent_versions` | 业务 | 4 | agent |

### 2.2 详细字段字典

#### 2.2.1 `users`

| 列 | 类型（MySQL / SQLite） | 可空 | 默认 | 键 / 索引 | 说明 |
|---|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK | 用户 ID |
| `username` | VARCHAR(50) | 否 | — | UNIQUE + INDEX | 登录名 |
| `email` | VARCHAR(100) | 否 | — | UNIQUE + INDEX | 邮箱 |
| `hashed_password` | VARCHAR(255) | 否 | — | | bcrypt 哈希 |
| `is_active` | BOOL | 否 | TRUE | | 是否启用 |
| `is_superuser` | BOOL | 否 | FALSE | | 运维后门，不参与判定 |
| `last_login` | DATETIME | 是 | NULL | | 最后登录时间 |
| `created_at` | DATETIME | 否 | now() | | |
| `updated_at` | DATETIME | 否 | now() | | onupdate |

#### 2.2.2 `roles`

| 列 | 类型 | 可空 | 键 / 索引 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | PK | 角色 ID |
| `code` | VARCHAR(100) | 否 | UNIQUE | `admin` / `operator` |
| `name` | VARCHAR(100) | 否 | | 中文名 |
| `description` | VARCHAR(200) | 是 | | 描述 |
| `created_at` / `updated_at` | DATETIME | 否 | | |

#### 2.2.3 `permissions`

| 列 | 类型 | 可空 | 键 / 索引 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | PK | 权限 ID |
| `code` | VARCHAR(100) | 否 | UNIQUE | 权限码 `模块:动作`（45 个） |
| `name` | VARCHAR(100) | 否 | | 中文名 |
| `description` | VARCHAR(200) | 是 | | 描述 |
| `created_at` / `updated_at` | DATETIME | 否 | | |

#### 2.2.4 `user_roles`

| 列 | 类型 | 键 | 说明 |
|---|---|---|---|
| `user_id` | BIGINT | PK（复合）, FK → `users.id` ON DELETE CASCADE | 用户 |
| `role_id` | BIGINT | PK（复合）, FK → `roles.id` ON DELETE CASCADE | 角色 |

#### 2.2.5 `role_permissions`

| 列 | 类型 | 键 | 说明 |
|---|---|---|---|
| `role_id` | BIGINT | PK（复合）, FK → `roles.id` ON DELETE CASCADE | 角色 |
| `permission_id` | BIGINT | PK（复合）, FK → `permissions.id` ON DELETE CASCADE | 权限 |

#### 2.2.6 `model_providers`（provider）

| 列 | 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `name` | VARCHAR(100) | 否 | | 名称 |
| `type` | VARCHAR(50) | 否 | | openai/anthropic/aliyun/azure/local/custom |
| `status` | VARCHAR(50) | 否 | `disconnected` | connected/disconnected/error |
| `endpoint` | VARCHAR(500) | 否 | | API 端点 |
| `api_key` | TEXT | 是 | NULL | 密钥 |
| `description` | VARCHAR(500) | 是 | NULL | 描述 |

#### 2.2.7 `models`（model）

| 列 | 类型 | 可空 | 默认 | 键 / 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `name` | VARCHAR(100) | 否 | | 显示名 |
| `model_id` | VARCHAR(100) | 否 | | UNIQUE，模型标识 |
| `provider_id` | BIGINT | 否 | | FK → `model_providers.id` ON DELETE CASCADE |
| `capabilities` | VARCHAR(500) | 是 | NULL | 逗号分隔 |
| `context_length` | INT | 否 | 4096 | 上下文窗口 |
| `status` | VARCHAR(50) | 否 | `available` | available/unavailable/rate_limited |
| `input_price` | DECIMAL(10,6) | 否 | 0 | 每 1K tokens |
| `output_price` | DECIMAL(10,6) | 否 | 0 | 每 1K tokens |
| `currency` | VARCHAR(10) | 否 | `USD` | |
| `is_default` | BOOL | 否 | FALSE | |
| `description` | TEXT | 是 | NULL | |

#### 2.2.8 `prompts` / `prompt_versions`

`prompts`：

| 列 | 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `name` | VARCHAR(200) | 否 | | 名称 |
| `description` | VARCHAR(500) | 是 | NULL | |
| `category` | VARCHAR(50) | 否 | `general` | 分类 |
| `tags` | JSON | 是 | NULL | JSON 数组 |
| `content` | TEXT | 否 | | 正文 |
| `variables` | JSON | 是 | NULL | JSON 数组 |
| `version` | VARCHAR(50) | 否 | `v0.1` | 当前版本 |
| `status` | VARCHAR(50) | 否 | `draft` | draft/published |
| `created_by` | VARCHAR(100) | 是 | NULL | |

`prompt_versions`：

| 列 | 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `prompt_id` | BIGINT | 否 | | FK → `prompts.id` ON DELETE CASCADE |
| `version` | VARCHAR(50) | 否 | | 版本号 |
| `content` | TEXT | 否 | | 内容快照 |
| `changelog` | VARCHAR(500) | 是 | NULL | 变更说明 |
| `is_current` | BOOL | 否 | FALSE | 是否当前版本 |
| `published_by` | VARCHAR(100) | 是 | NULL | 发布者 |
| `published_at` | DATETIME | 是 | NULL | 发布时间 |

#### 2.2.9 `knowledge_bases` / `documents` / `segments`

`knowledge_bases`：

| 列 | 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `name` | VARCHAR(200) | 否 | | 名称 |
| `description` | VARCHAR(500) | 是 | NULL | |
| `status` | VARCHAR(50) | 否 | `empty` | ready/indexing/error/empty |
| `document_count` | INT | 否 | 0 | 文档数 |
| `segment_count` | INT | 否 | 0 | 分段数 |
| `embedding_model` | VARCHAR(100) | 否 | `text-embedding-ada-002` | 向量化模型 |
| `chunk_method` | VARCHAR(20) | 否 | `fixed` | fixed/sentence/paragraph |
| `chunk_size` | INT | 否 | 500 | |
| `chunk_overlap` | INT | 否 | 50 | |
| `retrieval_strategy` | VARCHAR(20) | 否 | `hybrid` | vector/fulltext/hybrid |
| `top_k` | INT | 否 | 5 | |
| `similarity_threshold` | FLOAT | 否 | 0.7 | |
| `created_by` | VARCHAR(100) | 是 | NULL | |

`documents`：

| 列 | 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `knowledge_base_id` | BIGINT | 否 | | FK → `knowledge_bases.id` ON DELETE CASCADE |
| `file_name` | VARCHAR(500) | 否 | | 文件名 |
| `file_type` | VARCHAR(50) | 否 | | pdf/docx/md/txt/html/csv |
| `file_size` | VARCHAR(50) | 是 | NULL | |
| `minio_path` | VARCHAR(1000) | 是 | NULL | 对象存储路径 |
| `status` | VARCHAR(50) | 否 | `pending` | pending/processing/completed/failed |
| `segment_count` | INT | 否 | 0 | |
| `word_count` | INT | 否 | 0 | |
| `error_message` | TEXT | 是 | NULL | |
| `uploaded_by` | VARCHAR(100) | 是 | NULL | |
| `processed_at` | DATETIME | 是 | NULL | |

`segments`：

| 列 | 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `knowledge_base_id` | BIGINT | 否 | | FK → `knowledge_bases.id` ON DELETE CASCADE |
| `document_id` | BIGINT | 否 | | FK → `documents.id` ON DELETE CASCADE |
| `position` | INT | 否 | | 文档内序号 |
| `content` | TEXT | 否 | | 内容 |
| `word_count` | INT | 否 | 0 | 字数 |
| `token_count` | INT | 否 | 0 | Token 数 |
| `hit_count` | INT | 否 | 0 | 检索命中次数 |

#### 2.2.10 `tools`

| 列 | 类型 | 可空 | 默认 | 键 / 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `name` | VARCHAR(200) | 否 | | UNIQUE，工具名 |
| `description` | TEXT | 是 | NULL | |
| `type` | VARCHAR(50) | 否 | | builtin/http_api/custom_function |
| `status` | VARCHAR(50) | 否 | `disabled` | enabled/disabled/error |
| `config` | JSON | 是 | NULL | 工具配置 |
| `function_definition` | JSON | 是 | NULL | Function Calling 定义 |
| `call_count_7d` | INT | 否 | 0 | 近 7 天调用数 |
| `success_rate` | DECIMAL(5,2) | 否 | 0 | 成功率 % |
| `avg_latency` | INT | 否 | 0 | 平均延迟 ms |
| `created_by` | VARCHAR(100) | 是 | NULL | |

#### 2.2.11 `agents` / `agent_versions`

`agents`：

| 列 | 类型 | 可空 | 默认 | 键 / 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `name` | VARCHAR(200) | 否 | | 名称 |
| `description` | TEXT | 是 | NULL | |
| `type` | VARCHAR(50) | 否 | | conversation/tool/analysis/creative/workflow |
| `status` | VARCHAR(50) | 否 | `draft` | active/inactive/error/draft |
| `model_id` | BIGINT | 是 | NULL | FK → `models.id` ON DELETE SET NULL |
| `config` | JSON | 是 | NULL | 完整配置 |
| `success_rate` | DECIMAL(5,2) | 否 | 0 | 成功率 % |
| `call_count_7d` | INT | 否 | 0 | |
| `version` | VARCHAR(50) | 否 | `v0.1` | 当前版本 |
| `created_by` | VARCHAR(100) | 是 | NULL | |

`agent_versions`：

| 列 | 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT / INTEGER | 否 | 自增 | PK |
| `agent_id` | BIGINT | 否 | | FK → `agents.id` ON DELETE CASCADE |
| `version` | VARCHAR(50) | 否 | | 版本号 |
| `config` | JSON | 是 | NULL | 配置快照 |
| `changelog` | VARCHAR(500) | 是 | NULL | |
| `is_current` | BOOL | 否 | FALSE | |
| `published_by` | VARCHAR(100) | 是 | NULL | |
| `published_at` | DATETIME | 是 | NULL | |

### 2.3 索引与约束汇总

| 表 | 约束名（语义） | 类型 | 列 |
|---|---|---|---|
| `users` | `ix_users_username` | UNIQUE + INDEX | `username` |
| `users` | `ix_users_email` | UNIQUE + INDEX | `email` |
| `roles` | `uq_roles_code` | UNIQUE | `code` |
| `permissions` | `uq_permissions_code` | UNIQUE | `code` |
| `user_roles` | 复合主键 | PK | (`user_id`, `role_id`) |
| `role_permissions` | 复合主键 | PK | (`role_id`, `permission_id`) |
| `models` | `uq_models_model_id` | UNIQUE | `model_id` |
| `tools` | `uq_tools_name` | UNIQUE | `name` |

> 以上均由现有 ORM 定义；V2 不新增索引。若生产库需为 `permissions.code` / `permissions.name` 搜索加索引，另行立项。

### 2.4 本版数据库变更

| 项 | 变更 | 说明 |
|---|---|---|
| 表结构 | 无 | 不新增/修改列，不需要 alembic 迁移 |
| `permissions` 数据 | 整体替换 | 旧 12 条（含 `agent:*` 等通配）→ 新 45 条 `模块:动作` |
| `role_permissions` 数据 | 重新授权 | admin 45 条；operator 32 条 |
| `users` 数据 | 新增 operator 演示账号 | `operator / 123456 / operator@example.com`，赋 operator 角色 |
| 本地 `chenguang.db` | 删除重建 | `rm chenguang.db` → `python bootstrap_db.py`（内部调用 `init_data.py`） |

> 种子数据脚本改动与执行步骤见 `init-data-plan.md`。

---

## 三、界面设计（本模块）

本模块不涉及页面；但系统管理页面（`docs/ui/v9_system.html`）中「权限管理」应展示 45 个权限码、「角色管理」应展示 admin 45 / operator 32 的授权差异。相关页面规格见 `ui-design-plan.md`。

---

## 四、任务分解

### Task 1: 数据库概念/物理模型校验（只读）

**Files:**
- 验证对象: `src/modules/*/model.py`、`src/core/base_model.py`
- 参考文档: `docs/design/plans/database-design-plan.md`

**Interfaces:**
- Consumes: 现有 ORM 定义
- Produces: 确认 15 张表、字段、外键、索引与本文档一致；无需改动

- [ ] **Step 1: 对照 ORM 检查表清单**

用 `python -c "from src.core.base_model import Base;"` 导入所有 model 后打印 `Base.metadata.tables.keys()`，核对为本文档 2.1 的 15 张表。

Run: `python -c "import src.main; from src.core.base_model import Base; print(sorted(Base.metadata.tables.keys()))"`
Expected: 输出 15 个表名，与 2.1 表清单一致（`agent_versions, agents, documents, knowledge_bases, model_providers, models, permissions, prompt_versions, prompts, role_permissions, roles, segments, tools, user_roles, users`）

- [ ] **Step 2: 记录结果**

如发现不一致（例如新增表），更新本文档 2.1 / 2.2 后再执行种子数据任务。

- [ ] **Step 3: 提交**

本任务仅校验；若文档有修正则提交文档改动。

### Task 1b: SQLite 开启外键约束（使 `ON DELETE CASCADE` / `SET NULL` 生效）

**Files:**
- Modify: `src/infra/database.py`
- Modify: `test/conftest.py`（见 `testing-plan.md` Task 1）
- Test: `test/test_seed_data.py`（追加 `test_sqlite_foreign_keys_pragma_enabled`）

**Interfaces:**
- Consumes: `create_async_engine` 生成的 `engine`（`engine.sync_engine` 用于绑定 SQLAlchemy `connect` 事件）。
- Produces:
  - `def enable_sqlite_foreign_keys(engine: AsyncEngine) -> None`：当 `engine.dialect.name == "sqlite"` 时，监听 `engine.sync_engine` 的 `"connect"` 事件，对底层 DBAPI 连接执行 `cursor.execute("PRAGMA foreign_keys=ON")`；非 SQLite 方言为空操作。
  - 在 `src/infra/database.py` 创建主 `engine` 后调用 `enable_sqlite_foreign_keys(engine)`。
  - conftest 创建测试 engine 后同样调用该函数（否则级联删除测试全部失效）。

- [ ] **Step 1: 写失败测试**

`test/test_seed_data.py` 追加：

| 用例 | 断言 |
|---|---|
| `test_sqlite_foreign_keys_pragma_enabled` | 在测试 engine 上执行 `PRAGMA foreign_keys` 返回 `1` |

- [ ] **Step 2: 运行测试确认失败**

Run: `pytest test/test_seed_data.py::test_sqlite_foreign_keys_pragma_enabled -v`
Expected: 失败（默认 `PRAGMA foreign_keys` 为 0）

- [ ] **Step 3: 实现**

1. `src/infra/database.py`：新增 `enable_sqlite_foreign_keys(engine)` 并在主 engine 上调用。
2. `test/conftest.py`：测试 engine 创建后调用同一函数（`testing-plan.md` Task 1 同步说明）。

- [ ] **Step 4: 运行测试确认通过**

Run: `pytest test/test_seed_data.py -v`
Expected: 含外键用例全部通过；`test_cascade_delete_role_cleans_role_permissions` 生效

- [ ] **Step 5: 提交**

```bash
git add src/infra/database.py test/conftest.py test/test_seed_data.py
git commit -m "db: SQLite 开启外键约束"
```

### Task 2: 删库重建与种子数据验证

**Files:**
- Modify: `init_data.py`（配合 `init-data-plan.md`）
- Delete（本地、gitignored）: `chenguang.db`
- Test: `test/test_seed_data.py`（在隔离测试库执行，不依赖 `chenguang.db`）

**Interfaces:**
- Consumes: `init_data.py:seed_auth(db)`、`PERM_DEFS`、`ROLE_DEFS`、`BUSINESS_PERM_CODES`、`SYSTEM_PERM_CODES`、`ROLE_PERMISSION_CODES`（见 `init-data-plan.md`）
- Produces: 全新库中 45 条权限、admin 45 条授权、operator 32 条授权、2 个演示账号

- [ ] **Step 1: 在隔离测试库追加数据库约束用例**

`test/test_seed_data.py` 的唯一用例清单由 `init-data-plan.md` Task 1 定义（10 个）。本任务在同一文件**追加**以下 2 个用例（合计 12 个，不要重复定义已有用例）：

| 用例 | 断言 |
|---|---|
| `test_permission_code_unique_constraint` | 插入重复 `code` 抛 IntegrityError |
| `test_cascade_delete_role_cleans_role_permissions` | 删除角色后 `role_permissions` 对应行消失 |

> fixture 用内存 / 临时 SQLite，不使用 `chenguang.db`；其余 10 个用例见 `init-data-plan.md` Task 1 的表格。

- [ ] **Step 2: 执行删库重建（本地）**

Run（项目根目录，确认无未备份的本地业务数据）：
```bash
rm -f chenguang.db
python bootstrap_db.py
```
Expected: `bootstrap_db.py` 内部调用 `init_data.py`（输出 `[auth] 创建用户 ... 权限 45`）并 `alembic stamp head`，最终输出「数据库初始化完成」；检查 `permissions` 表 45 条。

- [ ] **Step 3: 运行种子测试**

Run: `pytest test/test_seed_data.py -v`
Expected: 13 passed（10 个种子用例 + Task 1b 的 1 个外键 PRAGMA 用例 + 本任务的 2 个约束 / 级联用例）

- [ ] **Step 4: 提交**

```bash
git add init_data.py test/test_seed_data.py
git commit -m "data: 重写 45 个权限码与角色授权种子数据"
```

---

## 五、验收清单

- [ ] 概念模型（类图）与物理模型（ER）覆盖全部 15 张表
- [ ] 未新增表 / 列，无 alembic 迁移
- [ ] 全新库 `permissions` 恰为 45 条 `模块:动作` 权限码，无通配
- [ ] admin 45 条授权，operator 32 条业务授权，无系统管理授权
- [ ] `init_data.py` 重复执行幂等
- [ ] 本地 `chenguang.db` 已按删库重建流程更新（不入 git）
