# 辰光Agent平台 — 数据库设计报告

> 版本：1.0
> 日期：2026-12-18
> 依据：`docs/prd/PROJECT_SPEC_V3.md`、`docs/design/plans/**/*.md`、`src/modules/*/model.py`
> 产物目录：`docs/design/db/`

---

## 一、范围与选型

| 项 | 内容 |
|---|---|
| 关系型数据库 | **MySQL 8.4**（生产）；**SQLite 3.x**（本地开发阶段，`chenguang.db`，经 SQLAlchemy `aiosqlite` 访问） |
| NoSQL 数据库 | **Redis**（生产）；**fakeredis**（本地进程内实现，接口一致） |
| 对象存储 | MinIO（非数据库，知识库文档文件存放；`documents.minio_path` 记录对象路径） |
| 迁移工具 | Alembic（异步引擎，复用 `settings.DATABASE_URL`） |
| ORM | SQLAlchemy 2.0 声明式异步 ORM |

**为什么有两套关系库形态**：本地开发免 Docker，`src/core/config.py:DATABASE_URL` 硬编码 `sqlite+aiosqlite:///./chenguang.db`；上线后切换 MySQL 8.4。为同时兼容两者，主键使用 `BigInteger().with_variant(Integer, "sqlite")`，其余类型在 SQLite 中按类型亲和性处理。

**本文档的权威性**：表结构以 `src/modules/*/model.py` 为准，并与 `plans/database-design-plan.md` 的 15 张表清单逐列核对一致。`script.sql`（MySQL DDL）与 ORM 元数据已由脚本逐表逐列比对通过（列名、类型、默认值、可空、外键均一致）。

---

## 二、概念设计模型（概念 ER）

概念模型以实体与关系为主；为对应 ORM 字段，实体框内用 `bigint` / `text` / `enum` / `bool` / `datetime` 等**概念级类型标注**（非精确 SQL 类型，精确类型见第三章）。图文件：`er-conceptual.png`（由 `er-conceptual.html` 导出，图内文字为英文以免中文字体在浏览器渲染时偏宽）。

![辰光Agent平台概念 ER](er-conceptual.png)

### 2.1 实体清单（13 个）

| 领域 | 实体 | 业务含义 | 关键约束 |
|---|---|---|---|
| 访问控制 | **User** | 平台账号 | `username` / `email` 唯一；`is_superuser` 仅运维后门，**不参与授权判定** |
| 访问控制 | **Role** | 角色（admin / operator） | `code` 唯一 |
| 访问控制 | **Permission** | 权限码（45 个） | `code` 唯一，格式 `模块:动作` |
| 模型 | **ModelProvider** | 模型供应商 | — |
| 模型 | **LLMModel** | 大语言模型 | `model_id` 唯一；属于一个供应商 |
| 模型 | **Tool** | 可调用工具 | `name` 唯一 |
| Agent | **Agent** | Agent 定义 | 可空引用 LLMModel |
| Agent | **AgentVersion** | Agent 版本快照 | 随 Agent 级联删除 |
| Prompt | **Prompt** | Prompt 模板 | — |
| Prompt | **PromptVersion** | Prompt 版本快照 | 随 Prompt 级联删除 |
| 知识库 | **KnowledgeBase** | RAG 知识库 | 分段/检索策略字段 |
| 知识库 | **Document** | 知识库文档 | 随知识库级联删除；`minio_path` 指向对象存储 |
| 知识库 | **Segment** | 文档分段 | 冗余外键 `knowledge_base_id`，便于按库检索 |

### 2.2 关系清单（9 条）

| # | 关系 | 基数 | 关联表 / 外键 | 说明 |
|---|---|---|---|---|
| R1 | User — Role | M:N | `user_roles` | 复合主键防重复 |
| R2 | Role — Permission | M:N | `role_permissions` | 复合主键防重复 |
| R3 | ModelProvider → LLMModel | 1:N | `models.provider_id` | 供应商删除级联删除模型 |
| R4 | LLMModel → Agent | 1:N（0..1） | `agents.model_id` | 模型删除时置空，不删 Agent |
| R5 | Agent → AgentVersion | 1:N | `agent_versions.agent_id` | 级联删除 |
| R6 | Prompt → PromptVersion | 1:N | `prompt_versions.prompt_id` | 级联删除 |
| R7 | KnowledgeBase → Document | 1:N | `documents.knowledge_base_id` | 级联删除 |
| R8 | Document → Segment | 1:N | `segments.document_id` | 级联删除 |
| R9 | KnowledgeBase → Segment | 1:N | `segments.knowledge_base_id` | 冗余外键，便于按库检索（级联删除） |

> 图中未画出的“软关联”有三处：`created_by` / `uploaded_by` / `published_by` 均为 `varchar(100)` **用户名快照，不是外键**（避免用户改名或删除后审计断链）；`agents.config.knowledge_base` 是 JSON 内的知识库名称（松耦合）；`Agent` 与 `Tool`、`Prompt` 的关系只存在于 `agents.config` 的 JSON 中，当前无关联表（见 §7 演进建议）。

---

## 三、物理设计模型（物理 ER）

物理模型给出真实表名、列、SQL 类型、主键 / 唯一 / 外键与 `ON DELETE` 动作。图文件：`er-physical.png`（由 `er-physical.html` 导出）。

![辰光Agent平台物理 ER](er-physical.png)

> 版本说明：`segments.keywords` 曾在早期迁移 `5c1b6df00e83` 中创建，随后被 `d858feccac09` 迁移 **`drop_column('segments','keywords')`** 删除；当前 ORM 模型亦无该字段。因此物理模型**不包含 `keywords`**，与 ORM / `script.sql` 一致。

### 3.1 表清单与种子数据量（15 张表）

| # | 表名 | 类别 | 种子数据量 | 所属模块 |
|---|---|---|---|---|
| 1 | `users` | 系统 | 2（admin、operator） | user |
| 2 | `roles` | 系统 | 2（admin、operator） | role |
| 3 | `permissions` | 系统 | 45 | permission |
| 4 | `user_roles` | 关联 | 2 | user / role |
| 5 | `role_permissions` | 关联 | 77（admin 45 + operator 32） | role / permission |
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

### 3.2 通用设计约定

1. **主键**：业务表统一 `id` 自增；`user_roles`、`role_permissions` 为复合主键关联表，**无** `id` / 时间戳。
2. **时间戳**：业务表均含 `created_at`、`updated_at`（`DATETIME NOT NULL`，`DEFAULT CURRENT_TIMESTAMP`，`updated_at` 带 `ON UPDATE CURRENT_TIMESTAMP`；SQLite 侧为 `func.now()`）。
3. **字符集**：MySQL 8.4 统一 `utf8mb4` / `utf8mb4_unicode_ci`（`docker-compose.yaml` 亦以 `utf8mb4` 初始化）。
4. **外键动作**：`CASCADE`（随父删除）或 `SET NULL`（解除引用），见下表。
5. **快照字段**：`created_by` / `uploaded_by` / `published_by` 为 `varchar(100)` 用户名快照，非外键。
6. **JSON 列**：MySQL 8.4 原生 `JSON`，SQLite 侧存为 `TEXT`。

### 3.3 外键与删除动作汇总

| 子表 | 外键列 | 父表 | 动作 |
|---|---|---|---|
| `models` | `provider_id` | `model_providers` | `ON DELETE CASCADE` |
| `agents` | `model_id` | `models` | `ON DELETE SET NULL`（列可空） |
| `agent_versions` | `agent_id` | `agents` | `ON DELETE CASCADE` |
| `prompt_versions` | `prompt_id` | `prompts` | `ON DELETE CASCADE` |
| `documents` | `knowledge_base_id` | `knowledge_bases` | `ON DELETE CASCADE` |
| `segments` | `document_id` | `documents` | `ON DELETE CASCADE` |
| `segments` | `knowledge_base_id` | `knowledge_bases` | `ON DELETE CASCADE` |
| `user_roles` | `user_id` / `role_id` | `users` / `roles` | `ON DELETE CASCADE` |
| `role_permissions` | `role_id` / `permission_id` | `roles` / `permissions` | `ON DELETE CASCADE` |

> **SQLite 注意**：SQLite 默认不启用外键，需对每个连接执行 `PRAGMA foreign_keys=ON`。`plans/database-design-plan.md` Task 1b 规划了 `enable_sqlite_foreign_keys(engine)`（监听 `connect` 事件执行该 PRAGMA），**该实现尚未落地**——当前 `src/infra/database.py` 中没有此函数或事件监听，属 RBAC V2 实施计划的待办项；上线 SQLite 到 MySQL 切换前不阻断。本次验证脚本自行对连接开启该 PRAGMA 后，级联删除与 `SET NULL` 行为与 MySQL 设计一致（见 §6）。

### 3.4 逐表字段字典

#### 3.4.1 `users` — 用户表

| 列 | MySQL 类型 | 可空 | 默认 | 键 / 索引 | 说明 |
|---|---|---|---|---|---|
| `id` | BIGINT（SQLite INTEGER） | 否 | 自增 | PK | 用户 ID |
| `username` | VARCHAR(50) | 否 | — | UNIQUE + INDEX | 登录名 |
| `email` | VARCHAR(100) | 否 | — | UNIQUE + INDEX | 邮箱 |
| `hashed_password` | VARCHAR(255) | 否 | — | | bcrypt 哈希 |
| `is_active` | TINYINT(1) / BOOL | 否 | TRUE | | 是否启用 |
| `is_superuser` | TINYINT(1) / BOOL | 否 | FALSE | | 运维后门，不参与授权判定 |
| `last_login` | DATETIME | 是 | NULL | | 最后登录时间 |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | | 更新时间 |

#### 3.4.2 `roles` — 角色表

| 列 | MySQL 类型 | 可空 | 默认 | 键 / 索引 | 说明 |
|---|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK | 角色 ID |
| `code` | VARCHAR(100) | 否 | — | UNIQUE | `admin` / `operator` |
| `name` | VARCHAR(100) | 否 | — | | 角色名称 |
| `description` | VARCHAR(200) | 是 | NULL | | 角色描述 |
| `created_at` / `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP | | 时间戳 |

#### 3.4.3 `permissions` — 权限表

| 列 | MySQL 类型 | 可空 | 默认 | 键 / 索引 | 说明 |
|---|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK | 权限 ID |
| `code` | VARCHAR(100) | 否 | — | UNIQUE | 权限码 `模块:动作`（45 个，无通配） |
| `name` | VARCHAR(100) | 否 | — | | 权限名称 |
| `description` | VARCHAR(200) | 是 | NULL | | 权限描述 |
| `created_at` / `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP | | 时间戳 |

#### 3.4.4 `user_roles` — 用户-角色关联表

| 列 | MySQL 类型 | 键 | 说明 |
|---|---|---|---|
| `user_id` | BIGINT | PK（复合）, FK → `users.id` `ON DELETE CASCADE` | 用户 |
| `role_id` | BIGINT | PK（复合）, FK → `roles.id` `ON DELETE CASCADE` | 角色 |

#### 3.4.5 `role_permissions` — 角色-权限关联表

| 列 | MySQL 类型 | 键 | 说明 |
|---|---|---|---|
| `role_id` | BIGINT | PK（复合）, FK → `roles.id` `ON DELETE CASCADE` | 角色 |
| `permission_id` | BIGINT | PK（复合）, FK → `permissions.id` `ON DELETE CASCADE` | 权限 |

#### 3.4.6 `model_providers` — 模型供应商表

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `name` | VARCHAR(100) | 否 | | 供应商名称 |
| `type` | VARCHAR(50) | 否 | | openai/anthropic/aliyun/azure/local/custom |
| `status` | VARCHAR(50) | 否 | `disconnected` | connected/disconnected/error |
| `endpoint` | VARCHAR(500) | 否 | | API 端点地址 |
| `api_key` | TEXT | 是 | NULL | API 密钥（注释要求加密存储；当前种子为演示值） |
| `description` | VARCHAR(500) | 是 | NULL | 供应商描述 |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

#### 3.4.7 `models` — 大语言模型表

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `name` | VARCHAR(100) | 否 | | 模型显示名称 |
| `model_id` | VARCHAR(100) | 否 | | UNIQUE，模型标识（如 `gpt-4o`） |
| `provider_id` | BIGINT | 否 | | FK → `model_providers.id` CASCADE |
| `capabilities` | VARCHAR(500) | 是 | NULL | 逗号分隔能力标签 |
| `context_length` | INT | 否 | 4096 | 上下文窗口（tokens） |
| `status` | VARCHAR(50) | 否 | `available` | available/unavailable/rate_limited |
| `input_price` | DECIMAL(10,6) | 否 | 0 | 输入价格（每 1K tokens） |
| `output_price` | DECIMAL(10,6) | 否 | 0 | 输出价格（每 1K tokens） |
| `currency` | VARCHAR(10) | 否 | `USD` | 货币单位 |
| `is_default` | TINYINT(1) / BOOL | 否 | FALSE | 是否默认模型 |
| `description` | TEXT | 是 | NULL | 模型描述 |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

#### 3.4.8 `prompts` / `prompt_versions` — Prompt 与版本

`prompts`：

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `name` | VARCHAR(200) | 否 | | 名称 |
| `description` | VARCHAR(500) | 是 | NULL | 描述 |
| `category` | VARCHAR(50) | 否 | `general` | 分类 |
| `tags` | JSON | 是 | NULL | JSON 数组 |
| `content` | TEXT | 否 | | Prompt 正文 |
| `variables` | JSON | 是 | NULL | 变量定义 JSON 数组 |
| `version` | VARCHAR(50) | 否 | `v0.1` | 当前版本 |
| `status` | VARCHAR(50) | 否 | `draft` | draft/published |
| `created_by` | VARCHAR(100) | 是 | NULL | 创建者（用户名快照） |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

`prompt_versions`：

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `prompt_id` | BIGINT | 否 | | FK → `prompts.id` CASCADE |
| `version` | VARCHAR(50) | 否 | | 版本号 |
| `content` | TEXT | 否 | | 内容快照 |
| `changelog` | VARCHAR(500) | 是 | NULL | 变更说明 |
| `is_current` | BOOL | 否 | FALSE | 是否当前版本 |
| `published_by` | VARCHAR(100) | 是 | NULL | 发布者（用户名快照） |
| `published_at` | DATETIME | 是 | NULL | 发布时间 |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

#### 3.4.9 `knowledge_bases` / `documents` / `segments` — 知识库三表

`knowledge_bases`：

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `name` | VARCHAR(200) | 否 | | 知识库名称 |
| `description` | VARCHAR(500) | 是 | NULL | 描述 |
| `status` | VARCHAR(50) | 否 | `empty` | ready/indexing/error/empty |
| `document_count` | INT | 否 | 0 | 文档数 |
| `segment_count` | INT | 否 | 0 | 分段数 |
| `embedding_model` | VARCHAR(100) | 否 | `text-embedding-ada-002` | 向量化模型 |
| `chunk_method` | VARCHAR(20) | 否 | `fixed` | fixed/sentence/paragraph |
| `chunk_size` | INT | 否 | 500 | 分段大小（tokens） |
| `chunk_overlap` | INT | 否 | 50 | 重叠大小（tokens） |
| `retrieval_strategy` | VARCHAR(20) | 否 | `hybrid` | vector/fulltext/hybrid |
| `top_k` | INT | 否 | 5 | 返回结果数 |
| `similarity_threshold` | FLOAT | 否 | 0.7 | 相似度阈值 |
| `created_by` | VARCHAR(100) | 是 | NULL | 创建者（用户名快照） |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

`documents`：

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `knowledge_base_id` | BIGINT | 否 | | FK → `knowledge_bases.id` CASCADE |
| `file_name` | VARCHAR(500) | 否 | | 文件名 |
| `file_type` | VARCHAR(50) | 否 | | pdf/docx/md/txt/html/csv |
| `file_size` | VARCHAR(50) | 是 | NULL | 文件大小（字符串，如 `4.2 KB`） |
| `minio_path` | VARCHAR(1000) | 是 | NULL | MinIO 对象路径 |
| `status` | VARCHAR(50) | 否 | `pending` | pending/processing/completed/failed |
| `segment_count` | INT | 否 | 0 | 分段数量 |
| `word_count` | INT | 否 | 0 | 字数 |
| `error_message` | TEXT | 是 | NULL | 错误信息 |
| `uploaded_by` | VARCHAR(100) | 是 | NULL | 上传者（用户名快照） |
| `processed_at` | DATETIME | 是 | NULL | 处理完成时间 |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

`segments`：

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `knowledge_base_id` | BIGINT | 否 | | FK → `knowledge_bases.id` CASCADE（冗余外键，便于按库检索） |
| `document_id` | BIGINT | 否 | | FK → `documents.id` CASCADE |
| `position` | INT | 否 | | 文档内序号 |
| `content` | TEXT | 否 | | 分段内容 |
| `word_count` | INT | 否 | 0 | 字数 |
| `token_count` | INT | 否 | 0 | Token 数 |
| `hit_count` | INT | 否 | 0 | 检索命中次数 |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

#### 3.4.10 `tools` — 工具表

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `name` | VARCHAR(200) | 否 | | UNIQUE，工具名 |
| `description` | TEXT | 是 | NULL | 工具描述 |
| `type` | VARCHAR(50) | 否 | | builtin/http_api/custom_function |
| `status` | VARCHAR(50) | 否 | `disabled` | enabled/disabled/error |
| `config` | JSON | 是 | NULL | 工具配置 |
| `function_definition` | JSON | 是 | NULL | Function Calling 定义（OpenAI 格式） |
| `call_count_7d` | INT | 否 | 0 | 近 7 天调用数 |
| `success_rate` | DECIMAL(5,2) | 否 | 0 | 成功率 % |
| `avg_latency` | INT | 否 | 0 | 平均延迟 ms |
| `created_by` | VARCHAR(100) | 是 | NULL | 创建者（用户名快照） |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

#### 3.4.11 `agents` / `agent_versions` — Agent 与版本

`agents`：

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `name` | VARCHAR(200) | 否 | | Agent 名称 |
| `description` | TEXT | 是 | NULL | 描述 |
| `type` | VARCHAR(50) | 否 | | conversation/tool/analysis/creative/workflow |
| `status` | VARCHAR(50) | 否 | `draft` | active/inactive/error/draft |
| `model_id` | BIGINT | 是 | NULL | FK → `models.id` **SET NULL** |
| `config` | JSON | 是 | NULL | 完整配置（system_prompt / temperature / max_tokens / knowledge_base 等） |
| `success_rate` | DECIMAL(5,2) | 否 | 0 | 成功率 % |
| `call_count_7d` | INT | 否 | 0 | 近 7 天调用数 |
| `version` | VARCHAR(50) | 否 | `v0.1` | 当前版本号 |
| `created_by` | VARCHAR(100) | 是 | NULL | 创建者（用户名快照） |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

`agent_versions`：

| 列 | MySQL 类型 | 可空 | 默认 | 说明 |
|---|---|---|---|---|
| `id` | BIGINT | 否 | 自增 | PK |
| `agent_id` | BIGINT | 否 | | FK → `agents.id` CASCADE |
| `version` | VARCHAR(50) | 否 | | 版本号 |
| `config` | JSON | 是 | NULL | 配置快照 |
| `changelog` | VARCHAR(500) | 是 | NULL | 变更说明 |
| `is_current` | BOOL | 否 | FALSE | 是否当前版本 |
| `published_by` | VARCHAR(100) | 是 | NULL | 发布者（用户名快照） |
| `published_at` | DATETIME | 是 | NULL | 发布时间 |
| `created_at` | DATETIME | 否 | CURRENT_TIMESTAMP | 创建时间 |
| `updated_at` | DATETIME | 否 | CURRENT_TIMESTAMP ON UPDATE | 更新时间 |

### 3.5 索引与约束汇总

| 表 | 约束名 | 类型 | 列 |
|---|---|---|---|
| `users` | `ix_users_username` | UNIQUE + INDEX | `username` |
| `users` | `ix_users_email` | UNIQUE + INDEX | `email` |
| `roles` | `uq_roles_code` | UNIQUE | `code` |
| `permissions` | `uq_permissions_code` | UNIQUE | `code` |
| `user_roles` | 复合主键 | PK | (`user_id`, `role_id`) |
| `role_permissions` | 复合主键 | PK | (`role_id`, `permission_id`) |
| `models` | `uq_models_model_id` | UNIQUE | `model_id` |
| `tools` | `uq_tools_name` | UNIQUE | `name` |

另在 MySQL 8.4 为每个外键列补建了普通索引（InnoDB 会自动创建，显式命名以保持 `script.sql` 可读）：`models.provider_id`、`agents.model_id`、`agent_versions.agent_id`、`prompt_versions.prompt_id`、`documents.knowledge_base_id`、`segments.knowledge_base_id`、`segments.document_id`、`user_roles.role_id`、`role_permissions.permission_id`。以上唯一约束 / 复合主键均由 ORM 定义；**本版不新增业务索引**。

---

## 四、NoSQL（Redis）设计

Redis 承担两类**短生命周期、可丢失**的数据，全部不落关系型数据库：

| 键模式 | 值 | TTL | 写入方 | 读取方 | 说明 |
|---|---|---|---|---|---|
| `captcha:{captcha_id}` | 4 位验证码字符串 | 300 秒（`CaptchaService.CAPTCHA_EXPIRE`，`ex=300`） | `CaptchaService.create_captcha` | `CaptchaService.verify_captcha` | `captcha_id` 为 UUID；验证成功后立即 `DELETE` |
| `auth:blacklist:{jti}` | `"1"` | `exp - now` 秒（最小 1） | `AuthService.logout`（`auth-plan.md`） | `get_current_user` | token 登出黑名单；`jti` 为 UUID4 hex，随 JWT payload 下发 |

**键设计与约定**

- 命名空间前缀：`captcha:`（验证码）、`auth:blacklist:`（token 黑名单）。新增缓存键应沿用 `<域>:<用途>:{id}` 格式。
- 值类型：均为 `string`（`decode_responses=True`）。
- 生命周期：全部靠 TTL 自动过期，不依赖定时清理；验证码另外“验证即删”。
- **本版不做权限缓存**（见 PRD §9.8）：权限判定每次从数据库 `selectin` 加载 `roles → permissions`，角色 / 权限变更立即生效。

**本地开发差异**

- 本地 `src/infra/redis_cache.py` 无条件返回 `fakeredis.aioredis.FakeRedis` 单例（进程内），`.env` 的 `REDIS_*` 字段**不生效**；进程重启、`--reload` 热重载或多 worker 时黑名单不共享 / 会清空，**生产必须切换真实 Redis**（需改 `redis_cache.py` 并设置 `REDIS_*`）。
- 验证码在本地同样只存在于进程内存中，重启即失效（可接受：验证码 5 分钟过期）。

---

## 五、种子数据设计（`init_data.sql` / `init_data.py`）

### 5.1 权限码（45 个）

按 `模块:动作` 规范，共 **45 个**，**无任何通配码**（旧的 `agent:*`、`model:*` 等已移除）。`plans/init-data-plan.md` 与 `PROJECT_SPEC_V3.md §6.5` 给出完整清单，本脚本逐条落库。

| 模块 | 权限码数 | 权限码 |
|---|---|---|
| agent | 6 | `agent:list`、`agent:create`、`agent:update`、`agent:delete`、`agent:manage`、`agent:publish` |
| provider | 5 | `provider:list`、`provider:create`、`provider:update`、`provider:delete`、`provider:test` |
| model | 4 | `model:list`、`model:create`、`model:update`、`model:delete` |
| prompt | 5 | `prompt:list`、`prompt:create`、`prompt:update`、`prompt:delete`、`prompt:publish` |
| knowledge | 6 | `knowledge:list`、`knowledge:create`、`knowledge:update`、`knowledge:delete`、`knowledge:upload`、`knowledge:test` |
| tool | 6 | `tool:list`、`tool:create`、`tool:update`、`tool:delete`、`tool:manage`、`tool:test` |
| user | 4 | `user:list`、`user:create`、`user:delete`、`user:assign-role` |
| role | 5 | `role:list`、`role:create`、`role:update`、`role:delete`、`role:assign-permission` |
| permission | 4 | `permission:list`、`permission:create`、`permission:update`、`permission:delete` |
| **合计** | **45** | 业务 32 + 系统管理 13 |

### 5.2 角色授权矩阵

| 角色 | `role_permissions` 条数 | 来源 |
|---|---|---|
| `admin` | 45 | 全部权限码 |
| `operator` | 32 | 仅业务码（agent / provider / model / prompt / knowledge / tool），**不含任何 `user:*` / `role:*` / `permission:*`** |

### 5.3 演示账号

| username | password（明文） | email | is_superuser | 角色 |
|---|---|---|---|---|
| `admin` | `123456` | admin@example.com | 1 | admin |
| `operator` | `123456` | operator@example.com | 0 | operator |

> 与 `PROJECT_SPEC_V3.md §9.7`、`plans/init-data-plan.md` 一致：两账号密码均为 `123456`。密码以 bcrypt（cost 12）哈希写入 `init_data.sql`，生成方式与 `src/utils/password_utils.py:hash_password` 一致，已用 `bcrypt.checkpw` 回验通过。

### 5.4 演示业务数据

供应商 5、模型 10、Prompt 4（`prompt_versions` 4）、知识库 3（`documents` 4、`segments` 8）、工具 4、Agent 4（`agent_versions` 4）。内容与 `init_data.py` 的 `PROVIDER_DEFS` / `MODEL_DEFS` / `PROMPT_DEFS` / `KNOWLEDGE_DEFS` / `TOOL_DEFS` / `AGENT_DEFS` 一致；`segments.word_count` / `token_count` 按 `init_data.py:559` 的 `len(content)` / `len(content) // 2` 生成。

### 5.5 幂等与重建

- `init_data.sql` 开头按外键依赖逆序 `DELETE` 全部表，再按依赖顺序插入，可重复执行。
- `init_data.py` 的 `seed_auth()` 在 `users` 表非空时提前返回，改种子后**必须删库重建**：`rm chenguang.db` → `python bootstrap_db.py`（内部调用 `init_data.py` 并 `alembic stamp head`）。
- **MinIO 孤儿对象**：删库不会清理已上传对象，需手工清理 bucket。

---

## 六、验证记录

本次生成后执行了以下自动校验（工具：`D:/python313/python.exe` + 项目 `.venv/Lib/site-packages`）：

| 校验 | 方法 | 结果 |
|---|---|---|
| ORM 元数据表数 | `Base.metadata.tables` | **15 张**，与设计一致 |
| `script.sql` ↔ ORM 逐列比对 | 解析 DDL 列与类型，逐表对比 `metadata.tables` | **0 处差异**（表、列名、类型、可空、默认值） |
| `init_data.sql` 行数 | 去掉 MySQL 专用 `USE` 语句后在 ORM 生成的 SQLite 库上执行 `init_data.sql` | users 2 / roles 2 / permissions 45 / user_roles 2 / role_permissions 77 / providers 5 / models 10 / prompts 4 / prompt_versions 4 / knowledge_bases 3 / documents 4 / segments 8 / tools 4 / agents 4 / agent_versions 4，**全部命中** |
| 权限口径 | SQL 聚合 | admin 45、operator 32、通配码 0、operator 系统码 0 |
| 密码哈希 | `bcrypt.checkpw` | admin / operator 的 `123456` 均通过 |
| JSON 字段合法性 | `json.loads` 逐列 | prompts.tags/variables、tools.config/function_definition、agents.config、agent_versions.config 均合法 |
| 外键完整性 | `PRAGMA foreign_key_check`（SQLite 开外键） | 无违规 |
| 级联删除 | 删除 provider 5 → models 由 10 变 8；删除 agent 4 → agent_versions 由 4 变 3 | 符合 `CASCADE` 设计 |
| ER HTML 图 | diagram-design 技能自带 `self_check.py` / `verify_geometry.py` | 两图均为 **OK / 0 finding** |

---

## 七、已知差异、限制与演进建议

### 7.1 `init_data.py` 与 V3 口径的差异（待改造）

`init_data.py` 的 `PERM_DEFS` 目前仍是**旧口径**：只有 12 条权限码，且包含 `agent:*`、`model:*`、`prompt:*`、`knowledge:*`、`tool:*` 通配码；`seed_auth()` 仅创建 `admin` 一个用户并只授 `role_permissions` 中的 `admin` 与含 `viewer_perms` 的部分角色，**没有 operator 种子账号**。按 `plans/init-data-plan.md` 改造后，需执行删库重建并运行 `test/test_seed_data.py`。

**本次生成的 `docs/design/db/init_data.sql` 已按 V3 口径（45 码、admin 45、operator 32、admin/operator 双账号）编写**，可直接导入验证；`init_data.py` 的改造仍属 RBAC V2 实施计划范围。

### 7.2 结构层面的现状与建议

| 现状 | 影响 | 建议（演进项，非本版） |
|---|---|---|
| 关系库目前是 SQLite，生产需切 MySQL 8.4 | 两套 DDL 并存（`config.py` 的 `DATABASE_URL` 硬编码） | 上线前把 `DATABASE_URL` 外置为配置并回归 `script.sql`；确认 MySQL 驱动 `asyncmy` 生效 |
| Redis 本地为 fakeredis 单例 | 黑名单重启清空、多 worker 不共享 | 按 `APP_ENV` 切换真实 Redis，已在 §4 与 PRD §9.1 登记 |
| `segments` 无向量列 | RAG 仅存文本与分段，向量检索尚未落库（无 pgvector/向量表） | 若未来做真实向量检索，可新增 `segment_embeddings` 或改用向量库；当前检索测试基于内容 |
| `Agent` / `Tool` / `Prompt` 之间无关系表 | 它们的关联仅存于 `agents.config` JSON（如知识库名） | 如需按 Prompt/Tool 反查 Agent，建议增设 `agent_tools` 关联表并给 `agents.prompt_id` 外键 |
| `created_by` 等是用户名快照 | 用户改名后审计字段不跟随；无引用完整性 | 已有意设计（审计断链规避），保持即可 |
| `models.is_default` 无唯一约束 | 可能存在多条 `is_default=1` | 业务层保证；如需强约束可加生成列 + 唯一索引（MySQL 8） |
| `api_key` 注释“加密存储”但当前为明文演示值 | 生产必须做字段级加密 | 上线前接入 KMS / 对称加密 |
| 知识库文档对象在 MinIO | 删库有孤儿对象 | 运维清单记录手工清理 bucket |
| `documents.file_size` 是字符串 | 无法按大小排序/统计 | 如需统计可加数值列 `size_bytes` |

### 7.3 与前端类型的一处差异（提示）

前端 `app/src/services/types/knowledge.ts` 的 `Segment` 仍有 `keywords: string[]`（Mock 层遗留），而数据库经迁移 `d858feccac09` 已**删除** `segments.keywords`。对接真实后端时该字段不会被返回，前端应按后端口径处理。

---

## 八、文件清单

| 文件 | 说明 |
|---|---|
| `script.sql` | MySQL 8.4 建库建表 DDL（15 张表 + 11 个外键约束 + 唯一索引），文末附 SQLite 开发适配说明 |
| `init_data.sql` | MySQL 8.4 初始化数据（45 权限码 / 2 角色 / 2 账号 / 演示业务数据），可重复执行 |
| `er-conceptual.html` / `er-conceptual.png` | 概念 ER 图（实体 + M:N 关联）；PNG 为 3x 导出（4944×3696），画布内容水平与垂直均居中（左右各 ~118px、上下各 ~240px） |
| `er-physical.html` / `er-physical.png` | 物理 ER 图（15 表全列 + 外键 `ON DELETE` 动作）；PNG 为 3x 导出（5256×4860），画布内容水平与垂直均居中（左右各 ~118px、上下各 ~265px） |
| `database-design-report.md` | 本报告 |
