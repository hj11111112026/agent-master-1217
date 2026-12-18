-- =====================================================================
-- 辰光Agent平台 — 数据库建表脚本（生产目标：MySQL 8.4）
-- ---------------------------------------------------------------------
-- 本文件是生产库（MySQL 8.4，utf8mb4）的权威 DDL，与 ORM 模型
-- （src/modules/*/model.py）逐列一致。
-- 本地开发阶段使用 SQLite（chenguang.db），由 SQLAlchemy ORM 的
-- Base.metadata.create_all 或 bootstrap_db.py 创建，见文末「SQLite 开发适配」。
--
-- 共 15 张表：
--   系统（RBAC） users / roles / permissions / user_roles / role_permissions
--   业务        model_providers / models / prompts / prompt_versions /
--               knowledge_bases / documents / segments / tools /
--               agents / agent_versions
--
-- 约定：
--   1. 所有业务表主键 id 为 BIGINT 自增；user_roles / role_permissions
--      为复合主键关联表，无 id / 时间戳。
--   2. 所有业务表均含 created_at、updated_at（DATETIME NOT NULL，
--      DEFAULT CURRENT_TIMESTAMP；updated_at 带 ON UPDATE CURRENT_TIMESTAMP）。
--   3. created_by / uploaded_by / published_by 为 varchar(100) 快照，
--      不是外键（避免用户改名 / 删除后审计断链）。
--   4. 外键删除行为：CASCADE（随父删除）或 SET NULL（解除引用）。
-- =====================================================================

CREATE DATABASE IF NOT EXISTS `chenguang`
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_unicode_ci;

USE `chenguang`;

SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;

-- ---------------------------------------------------------------------
-- 1. users — 用户表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `users`;
CREATE TABLE `users` (
  `id`              BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `username`        VARCHAR(50)  NOT NULL COMMENT '用户名（登录名，唯一）',
  `email`           VARCHAR(100) NOT NULL COMMENT '邮箱（唯一）',
  `hashed_password` VARCHAR(255) NOT NULL COMMENT 'bcrypt 密码哈希',
  `is_active`       TINYINT(1)   NOT NULL DEFAULT 1 COMMENT '是否启用（0 否 / 1 是）',
  `is_superuser`    TINYINT(1)   NOT NULL DEFAULT 0 COMMENT '是否为超级管理员（仅运维后门，不参与授权判定）',
  `last_login`      DATETIME     NULL DEFAULT NULL COMMENT '最后登录时间',
  `created_at`      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `ix_users_username` (`username`),
  UNIQUE KEY `ix_users_email` (`email`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='用户表';

-- ---------------------------------------------------------------------
-- 2. roles — 角色表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `roles`;
CREATE TABLE `roles` (
  `id`          BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `code`        VARCHAR(100) NOT NULL COMMENT '角色编码（admin / operator）',
  `name`        VARCHAR(100) NOT NULL COMMENT '角色名称',
  `description` VARCHAR(200) NULL DEFAULT NULL COMMENT '角色描述',
  `created_at`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_roles_code` (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='角色表';

-- ---------------------------------------------------------------------
-- 3. permissions — 权限表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `permissions`;
CREATE TABLE `permissions` (
  `id`          BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `code`        VARCHAR(100) NOT NULL COMMENT '权限编码（模块:动作，共 45 个）',
  `name`        VARCHAR(100) NOT NULL COMMENT '权限名称',
  `description` VARCHAR(200) NULL DEFAULT NULL COMMENT '权限描述',
  `created_at`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_permissions_code` (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='权限表';

-- ---------------------------------------------------------------------
-- 4. user_roles — 用户-角色关联表（M:N）
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `user_roles`;
CREATE TABLE `user_roles` (
  `user_id` BIGINT NOT NULL COMMENT '用户 ID',
  `role_id` BIGINT NOT NULL COMMENT '角色 ID',
  PRIMARY KEY (`user_id`, `role_id`),
  KEY `ix_user_roles_role_id` (`role_id`),
  CONSTRAINT `fk_user_roles_user_id` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_user_roles_role_id` FOREIGN KEY (`role_id`) REFERENCES `roles` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='用户-角色关联表';

-- ---------------------------------------------------------------------
-- 5. role_permissions — 角色-权限关联表（M:N）
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `role_permissions`;
CREATE TABLE `role_permissions` (
  `role_id`       BIGINT NOT NULL COMMENT '角色 ID',
  `permission_id` BIGINT NOT NULL COMMENT '权限 ID',
  PRIMARY KEY (`role_id`, `permission_id`),
  KEY `ix_role_permissions_permission_id` (`permission_id`),
  CONSTRAINT `fk_role_permissions_role_id` FOREIGN KEY (`role_id`) REFERENCES `roles` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_role_permissions_permission_id` FOREIGN KEY (`permission_id`) REFERENCES `permissions` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='角色-权限关联表';

-- ---------------------------------------------------------------------
-- 6. model_providers — 模型供应商表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `model_providers`;
CREATE TABLE `model_providers` (
  `id`          BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name`        VARCHAR(100) NOT NULL COMMENT '供应商名称',
  `type`        VARCHAR(50)  NOT NULL COMMENT '供应商类型: openai/anthropic/aliyun/azure/local/custom',
  `status`      VARCHAR(50)  NOT NULL DEFAULT 'disconnected' COMMENT '连接状态: connected/disconnected/error',
  `endpoint`    VARCHAR(500) NOT NULL COMMENT 'API 端点地址',
  `api_key`     TEXT         NULL COMMENT 'API 密钥（加密存储）',
  `description` VARCHAR(500) NULL DEFAULT NULL COMMENT '供应商描述',
  `created_at`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='模型供应商表';

-- ---------------------------------------------------------------------
-- 7. models — 大语言模型表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `models`;
CREATE TABLE `models` (
  `id`             BIGINT        NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name`           VARCHAR(100)  NOT NULL COMMENT '模型显示名称',
  `model_id`       VARCHAR(100)  NOT NULL COMMENT '模型标识符，如 gpt-4o',
  `provider_id`    BIGINT        NOT NULL COMMENT '所属供应商 ID',
  `capabilities`   VARCHAR(500)  NULL DEFAULT NULL COMMENT '能力标签，逗号分隔: function_call,vision,streaming',
  `context_length` INT           NOT NULL DEFAULT 4096 COMMENT '上下文窗口大小（tokens）',
  `status`         VARCHAR(50)   NOT NULL DEFAULT 'available' COMMENT '状态: available/unavailable/rate_limited',
  `input_price`    DECIMAL(10,6) NOT NULL DEFAULT 0 COMMENT '输入价格（每 1K tokens）',
  `output_price`   DECIMAL(10,6) NOT NULL DEFAULT 0 COMMENT '输出价格（每 1K tokens）',
  `currency`       VARCHAR(10)   NOT NULL DEFAULT 'USD' COMMENT '货币单位',
  `is_default`     TINYINT(1)    NOT NULL DEFAULT 0 COMMENT '是否为默认模型',
  `description`    TEXT          NULL COMMENT '模型描述',
  `created_at`     DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`     DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_models_model_id` (`model_id`),
  KEY `ix_models_provider_id` (`provider_id`),
  CONSTRAINT `fk_models_provider_id` FOREIGN KEY (`provider_id`) REFERENCES `model_providers` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='大语言模型表';

-- ---------------------------------------------------------------------
-- 8. prompts — Prompt 模板表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `prompts`;
CREATE TABLE `prompts` (
  `id`          BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name`        VARCHAR(200) NOT NULL COMMENT 'Prompt 名称',
  `description` VARCHAR(500) NULL DEFAULT NULL COMMENT '描述',
  `category`    VARCHAR(50)  NOT NULL DEFAULT 'general' COMMENT '分类',
  `tags`        JSON         NULL COMMENT '标签列表，JSON 数组',
  `content`     TEXT         NOT NULL COMMENT 'Prompt 正文内容',
  `variables`   JSON         NULL COMMENT '变量定义，JSON 数组',
  `version`     VARCHAR(50)  NOT NULL DEFAULT 'v0.1' COMMENT '当前版本号',
  `status`      VARCHAR(50)  NOT NULL DEFAULT 'draft' COMMENT '状态: draft/published',
  `created_by`  VARCHAR(100) NULL DEFAULT NULL COMMENT '创建者',
  `created_at`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Prompt 模板表';

-- ---------------------------------------------------------------------
-- 9. prompt_versions — Prompt 版本表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `prompt_versions`;
CREATE TABLE `prompt_versions` (
  `id`           BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `prompt_id`    BIGINT       NOT NULL COMMENT '所属 Prompt ID',
  `version`      VARCHAR(50)  NOT NULL COMMENT '版本号',
  `content`      TEXT         NOT NULL COMMENT '该版本的内容快照',
  `changelog`    VARCHAR(500) NULL DEFAULT NULL COMMENT '变更说明',
  `is_current`   TINYINT(1)   NOT NULL DEFAULT 0 COMMENT '是否为当前版本',
  `published_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '发布者',
  `published_at` DATETIME     NULL DEFAULT NULL COMMENT '发布时间',
  `created_at`   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `ix_prompt_versions_prompt_id` (`prompt_id`),
  CONSTRAINT `fk_prompt_versions_prompt_id` FOREIGN KEY (`prompt_id`) REFERENCES `prompts` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Prompt 版本表';

-- ---------------------------------------------------------------------
-- 10. knowledge_bases — 知识库表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `knowledge_bases`;
CREATE TABLE `knowledge_bases` (
  `id`                   BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name`                 VARCHAR(200) NOT NULL COMMENT '知识库名称',
  `description`          VARCHAR(500) NULL DEFAULT NULL COMMENT '描述',
  `status`               VARCHAR(50)  NOT NULL DEFAULT 'empty' COMMENT '状态: ready/indexing/error/empty',
  `document_count`       INT          NOT NULL DEFAULT 0 COMMENT '文档数量',
  `segment_count`        INT          NOT NULL DEFAULT 0 COMMENT '分段数量',
  `embedding_model`      VARCHAR(100) NOT NULL DEFAULT 'text-embedding-ada-002' COMMENT '向量化模型',
  `chunk_method`         VARCHAR(20)  NOT NULL DEFAULT 'fixed' COMMENT '分段方式: fixed/sentence/paragraph',
  `chunk_size`           INT          NOT NULL DEFAULT 500 COMMENT '分段大小（tokens）',
  `chunk_overlap`        INT          NOT NULL DEFAULT 50 COMMENT '重叠大小（tokens）',
  `retrieval_strategy`   VARCHAR(20)  NOT NULL DEFAULT 'hybrid' COMMENT '检索策略: vector/fulltext/hybrid',
  `top_k`                INT          NOT NULL DEFAULT 5 COMMENT '返回结果数',
  `similarity_threshold` FLOAT        NOT NULL DEFAULT 0.7 COMMENT '相似度阈值',
  `created_by`           VARCHAR(100) NULL DEFAULT NULL COMMENT '创建者',
  `created_at`           DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`           DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='知识库表';

-- ---------------------------------------------------------------------
-- 11. documents — 文档表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `documents`;
CREATE TABLE `documents` (
  `id`                BIGINT        NOT NULL AUTO_INCREMENT COMMENT '主键',
  `knowledge_base_id` BIGINT        NOT NULL COMMENT '所属知识库 ID',
  `file_name`         VARCHAR(500)  NOT NULL COMMENT '文件名',
  `file_type`         VARCHAR(50)   NOT NULL COMMENT '文件类型: pdf/docx/md/txt/html/csv',
  `file_size`         VARCHAR(50)   NULL DEFAULT NULL COMMENT '文件大小',
  `minio_path`        VARCHAR(1000) NULL DEFAULT NULL COMMENT 'MinIO 存储路径',
  `status`            VARCHAR(50)   NOT NULL DEFAULT 'pending' COMMENT '处理状态: pending/processing/completed/failed',
  `segment_count`     INT           NOT NULL DEFAULT 0 COMMENT '分段数量',
  `word_count`        INT           NOT NULL DEFAULT 0 COMMENT '字数',
  `error_message`     TEXT          NULL COMMENT '错误信息',
  `uploaded_by`       VARCHAR(100)  NULL DEFAULT NULL COMMENT '上传者',
  `processed_at`      DATETIME      NULL DEFAULT NULL COMMENT '处理完成时间',
  `created_at`        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`        DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `ix_documents_knowledge_base_id` (`knowledge_base_id`),
  CONSTRAINT `fk_documents_knowledge_base_id` FOREIGN KEY (`knowledge_base_id`) REFERENCES `knowledge_bases` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文档表';

-- ---------------------------------------------------------------------
-- 12. segments — 文档分段表
--     knowledge_base_id 为冗余外键（便于按库检索），与 document_id 一起级联删除
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `segments`;
CREATE TABLE `segments` (
  `id`                BIGINT NOT NULL AUTO_INCREMENT COMMENT '主键',
  `knowledge_base_id` BIGINT NOT NULL COMMENT '所属知识库 ID（冗余外键）',
  `document_id`       BIGINT NOT NULL COMMENT '所属文档 ID',
  `position`          INT    NOT NULL COMMENT '在文档中的位置序号',
  `content`           TEXT   NOT NULL COMMENT '分段内容',
  `word_count`        INT    NOT NULL DEFAULT 0 COMMENT '字数',
  `token_count`       INT    NOT NULL DEFAULT 0 COMMENT 'Token 数',
  `hit_count`         INT    NOT NULL DEFAULT 0 COMMENT '检索命中次数',
  `created_at`        DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`        DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `ix_segments_knowledge_base_id` (`knowledge_base_id`),
  KEY `ix_segments_document_id` (`document_id`),
  CONSTRAINT `fk_segments_knowledge_base_id` FOREIGN KEY (`knowledge_base_id`) REFERENCES `knowledge_bases` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_segments_document_id` FOREIGN KEY (`document_id`) REFERENCES `documents` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文档分段表';

-- ---------------------------------------------------------------------
-- 13. tools — 工具表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `tools`;
CREATE TABLE `tools` (
  `id`                  BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name`                VARCHAR(200) NOT NULL COMMENT '工具名称（唯一）',
  `description`         TEXT         NULL COMMENT '工具描述',
  `type`                VARCHAR(50)  NOT NULL COMMENT '工具类型: builtin/http_api/custom_function',
  `status`              VARCHAR(50)  NOT NULL DEFAULT 'disabled' COMMENT '状态: enabled/disabled/error',
  `config`              JSON         NULL COMMENT '工具配置（因类型而异）',
  `function_definition` JSON         NULL COMMENT 'Function Calling 定义（OpenAI 格式）',
  `call_count_7d`       INT          NOT NULL DEFAULT 0 COMMENT '近 7 天调用次数',
  `success_rate`        DECIMAL(5,2) NOT NULL DEFAULT 0 COMMENT '成功率 %',
  `avg_latency`         INT          NOT NULL DEFAULT 0 COMMENT '平均延迟 ms',
  `created_by`          VARCHAR(100) NULL DEFAULT NULL COMMENT '创建者',
  `created_at`          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`          DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uq_tools_name` (`name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='工具表';

-- ---------------------------------------------------------------------
-- 14. agents — Agent 表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `agents`;
CREATE TABLE `agents` (
  `id`            BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `name`          VARCHAR(200) NOT NULL COMMENT 'Agent 名称',
  `description`   TEXT         NULL COMMENT '描述',
  `type`          VARCHAR(50)  NOT NULL COMMENT '类型: conversation/tool/analysis/creative/workflow',
  `status`        VARCHAR(50)  NOT NULL DEFAULT 'draft' COMMENT '状态: active/inactive/error/draft',
  `model_id`      BIGINT       NULL DEFAULT NULL COMMENT '关联的模型 ID（模型删除时置空）',
  `config`        JSON         NULL COMMENT 'Agent 完整配置',
  `success_rate`  DECIMAL(5,2) NOT NULL DEFAULT 0 COMMENT '成功率 %',
  `call_count_7d` INT          NOT NULL DEFAULT 0 COMMENT '近 7 天调用次数',
  `version`       VARCHAR(50)  NOT NULL DEFAULT 'v0.1' COMMENT '当前版本号',
  `created_by`    VARCHAR(100) NULL DEFAULT NULL COMMENT '创建者',
  `created_at`    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `ix_agents_model_id` (`model_id`),
  CONSTRAINT `fk_agents_model_id` FOREIGN KEY (`model_id`) REFERENCES `models` (`id`) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Agent 表';

-- ---------------------------------------------------------------------
-- 15. agent_versions — Agent 版本表
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS `agent_versions`;
CREATE TABLE `agent_versions` (
  `id`           BIGINT       NOT NULL AUTO_INCREMENT COMMENT '主键',
  `agent_id`     BIGINT       NOT NULL COMMENT '所属 Agent ID',
  `version`      VARCHAR(50)  NOT NULL COMMENT '版本号',
  `config`       JSON         NULL COMMENT '该版本的配置快照',
  `changelog`    VARCHAR(500) NULL DEFAULT NULL COMMENT '变更说明',
  `is_current`   TINYINT(1)   NOT NULL DEFAULT 0 COMMENT '是否为当前版本',
  `published_by` VARCHAR(100) NULL DEFAULT NULL COMMENT '发布者',
  `published_at` DATETIME     NULL DEFAULT NULL COMMENT '发布时间',
  `created_at`   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at`   DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '更新时间',
  PRIMARY KEY (`id`),
  KEY `ix_agent_versions_agent_id` (`agent_id`),
  CONSTRAINT `fk_agent_versions_agent_id` FOREIGN KEY (`agent_id`) REFERENCES `agents` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='Agent 版本表';

SET FOREIGN_KEY_CHECKS = 1;

-- =====================================================================
-- SQLite 开发适配（本地阶段，不执行上面的 MySQL 语句）
-- ---------------------------------------------------------------------
-- 本地开发无需 Docker：SQLAlchemy 引擎 = sqlite+aiosqlite:///./chenguang.db，
-- 建表方式为 `python bootstrap_db.py`（内部调用 `python init_data.py`，
-- 其 main() 执行 Base.metadata.create_all）。
-- 与 MySQL 的差异（由 ORM 的 with_variant / 方言自动处理）：
--   1. 主键 `BigInteger().with_variant(Integer, "sqlite")` → SQLite 用 INTEGER
--      （SQLite 仅 INTEGER PRIMARY KEY 才自增）。
--   2. JSON 列在 SQLite 中存为 TEXT。
--   3. DATETIME / TINYINT(1) 在 SQLite 中为类型亲和，行为等价。
--   4. 外键约束需执行 `PRAGMA foreign_keys=ON` 才生效（每个连接）。
--   5. 默认时间戳用 SQLAlchemy 的 func.now()，SQLite 对应 CURRENT_TIMESTAMP。
-- =====================================================================
