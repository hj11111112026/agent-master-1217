-- =====================================================================
-- 辰光Agent平台 — 初始化数据脚本（生产目标：MySQL 8.4）
-- ---------------------------------------------------------------------
-- 依赖 script.sql 已创建 15 张表。本脚本幂等：
--   1. 先清空全部业务表与系统表（按外键依赖逆序）；
--   2. 按依赖顺序灌入种子数据。
--
-- 数据口径（与 prd/PROJECT_SPEC_V3.md §6、plans/init-data-plan.md 一致）：
--   权限码 45 个 = 业务 32（agent 6 + provider 5 + model 4 + prompt 5 +
--                knowledge 6 + tool 6）+ 系统管理 13（user 4 + role 5 + permission 4）
--   角色 2 个：admin（45）/ operator（32，仅业务码）
--   用户 2 个：admin（is_superuser=1，admin 角色）
--               operator（is_superuser=0，operator 角色）
--   密码：admin / operator 均为 123456（bcrypt cost 12，与 init_data.py 的 hash_password 一致）
--   演示业务数据：供应商 5、模型 10、Prompt 4 + 版本 4、
--                 知识库 3 + 文档 4 + 分段 8、工具 4、Agent 4 + 版本 4
--
-- 与 init_data.py 的差异：init_data.py 当前仍写旧权限码（含 agent:* 通配），
-- 以 V3 PRD §6.5 的 45 码为准；本脚本按 V3 口径编写。
-- =====================================================================

USE `chenguang`;
SET NAMES utf8mb4;

-- 清空（按外键依赖逆序：先子表后父表，DELETE 在 MySQL / SQLite 均可用）
DELETE FROM `agent_versions`;
DELETE FROM `agents`;
DELETE FROM `tools`;
DELETE FROM `segments`;
DELETE FROM `documents`;
DELETE FROM `knowledge_bases`;
DELETE FROM `prompt_versions`;
DELETE FROM `prompts`;
DELETE FROM `models`;
DELETE FROM `model_providers`;
DELETE FROM `role_permissions`;
DELETE FROM `user_roles`;
DELETE FROM `permissions`;
DELETE FROM `roles`;
DELETE FROM `users`;

-- ---------------------------------------------------------------------
-- 1. users（2 条）
-- ---------------------------------------------------------------------
INSERT INTO `users` (`id`, `username`, `email`, `hashed_password`, `is_active`, `is_superuser`) VALUES
  (1, 'admin',    'admin@example.com',    '$2b$12$AXJDUFCL9YAtUyIk/FNhxuYej/xxLvMJI2UGo4xSESjvVIQ2erkLK', 1, 1),
  (2, 'operator', 'operator@example.com', '$2b$12$ZFjjwXu2nZ0N0rsi3gQ8d.KPoKepSxAazy5sMWNAEfzH0r9j.6Tmi', 1, 0);

-- ---------------------------------------------------------------------
-- 2. roles（2 条）
-- ---------------------------------------------------------------------
INSERT INTO `roles` (`id`, `code`, `name`, `description`) VALUES
  (1, 'admin',    '管理员',   '系统管理员,拥有全部权限'),
  (2, 'operator', '运营人员', '日常业务操作人员');

-- ---------------------------------------------------------------------
-- 3. permissions（45 条：业务 32 + 系统管理 13）
-- ---------------------------------------------------------------------
INSERT INTO `permissions` (`id`, `code`, `name`, `description`) VALUES
  -- 业务模块：agent（6）
  (1,  'agent:list',     '查看Agent',      'Agent 列表与详情查询'),
  (2,  'agent:create',   '创建Agent',      '创建 Agent'),
  (3,  'agent:update',   '修改Agent',      '修改 Agent 配置'),
  (4,  'agent:delete',   '删除Agent',      '删除 Agent'),
  (5,  'agent:manage',   '启停Agent',      '启动 / 停止 Agent'),
  (6,  'agent:publish',  '发布/回滚Agent', '发布与回滚 Agent 版本'),
  -- 业务模块：provider（5）
  (7,  'provider:list',   '查看供应商',     '供应商列表与详情查询'),
  (8,  'provider:create', '创建供应商',     '注册模型供应商'),
  (9,  'provider:update', '修改供应商',     '修改供应商配置'),
  (10, 'provider:delete', '删除供应商',     '删除供应商（级联删除其模型）'),
  (11, 'provider:test',   '测试供应商连接', '测试供应商连通性'),
  -- 业务模块：model（4）
  (12, 'model:list',   '查看模型', '模型列表与详情查询'),
  (13, 'model:create', '创建模型', '新增模型'),
  (14, 'model:update', '修改模型', '修改模型配置'),
  (15, 'model:delete', '删除模型', '删除模型'),
  -- 业务模块：prompt（5）
  (16, 'prompt:list',    '查看Prompt',      'Prompt 列表与详情查询'),
  (17, 'prompt:create',  '创建Prompt',      '创建 Prompt'),
  (18, 'prompt:update',  '修改Prompt',      '修改 Prompt'),
  (19, 'prompt:delete',  '删除Prompt',      '删除 Prompt'),
  (20, 'prompt:publish', '发布/回滚Prompt', '发布与回滚 Prompt 版本'),
  -- 业务模块：knowledge（6）
  (21, 'knowledge:list',   '查看知识库', '知识库、文档、分段查询'),
  (22, 'knowledge:create', '创建知识库', '创建知识库'),
  (23, 'knowledge:update', '修改知识库', '修改知识库配置与分段'),
  (24, 'knowledge:delete', '删除知识库', '删除知识库 / 文档 / 分段'),
  (25, 'knowledge:upload', '上传文档',   '上传文档与重试处理'),
  (26, 'knowledge:test',   '检索测试',   '知识库检索测试'),
  -- 业务模块：tool（6）
  (27, 'tool:list',   '查看工具', '工具列表与详情查询'),
  (28, 'tool:create', '注册工具', '注册工具'),
  (29, 'tool:update', '修改工具', '修改工具配置'),
  (30, 'tool:delete', '删除工具', '删除工具'),
  (31, 'tool:manage', '启停工具', '启用 / 禁用工具'),
  (32, 'tool:test',   '测试工具', '测试工具调用'),
  -- 系统管理：user（4）
  (33, 'user:list',        '查看用户',   '用户列表、详情与角色查询'),
  (34, 'user:create',      '创建用户',   '创建用户'),
  (35, 'user:delete',      '删除用户',   '删除用户'),
  (36, 'user:assign-role', '分配角色',   '为用户分配角色'),
  -- 系统管理：role（5）
  (37, 'role:list',              '查看角色',   '角色列表与详情查询'),
  (38, 'role:create',            '创建角色',   '创建角色'),
  (39, 'role:update',            '修改角色',   '修改角色'),
  (40, 'role:delete',            '删除角色',   '删除角色'),
  (41, 'role:assign-permission', '分配权限',   '为角色分配权限'),
  -- 系统管理：permission（4）
  (42, 'permission:list',   '查看权限', '权限列表与详情查询'),
  (43, 'permission:create', '创建权限', '创建权限'),
  (44, 'permission:update', '修改权限', '修改权限'),
  (45, 'permission:delete', '删除权限', '删除权限');

-- ---------------------------------------------------------------------
-- 4. user_roles（2 条：admin→admin、operator→operator）
-- ---------------------------------------------------------------------
INSERT INTO `user_roles` (`user_id`, `role_id`) VALUES
  (1, 1),
  (2, 2);

-- ---------------------------------------------------------------------
-- 5. role_permissions（77 条：admin 45 + operator 32）
-- ---------------------------------------------------------------------
-- admin：全部 45 个权限码
INSERT INTO `role_permissions` (`role_id`, `permission_id`) SELECT 1, `id` FROM `permissions`;

-- operator：仅 32 个业务码（agent / provider / model / prompt / knowledge / tool）
INSERT INTO `role_permissions` (`role_id`, `permission_id`)
  SELECT 2, `id` FROM `permissions`
  WHERE `code` LIKE 'agent:%'
     OR `code` LIKE 'provider:%'
     OR `code` LIKE 'model:%'
     OR `code` LIKE 'prompt:%'
     OR `code` LIKE 'knowledge:%'
     OR `code` LIKE 'tool:%';

-- ---------------------------------------------------------------------
-- 6. model_providers（5 条）
-- ---------------------------------------------------------------------
INSERT INTO `model_providers` (`id`, `name`, `type`, `status`, `endpoint`, `api_key`, `description`) VALUES
  (1, 'OpenAI',         'openai',    'connected', 'https://api.openai.com/v1',                          'sk-demo-openai-key',  'OpenAI 官方 API，支持 GPT-4o 等模型'),
  (2, 'Anthropic',      'anthropic', 'connected', 'https://api.anthropic.com',                          'sk-ant-demo-key',     'Anthropic Claude 系列模型'),
  (3, '阿里云通义千问', 'aliyun',    'connected', 'https://dashscope.aliyuncs.com/compatible-mode/v1',  'sk-demo-aliyun-key',  '阿里云通义千问大模型服务'),
  (4, '智谱AI',         'custom',    'connected', 'https://open.bigmodel.cn/api/paas/v4',               'sk-demo-zhipu-key',   '智谱 AI GLM 系列模型'),
  (5, 'DeepSeek',       'custom',    'connected', 'https://api.deepseek.com',                           'sk-demo-deepseek-key', '深度求索 DeepSeek 大模型');

-- ---------------------------------------------------------------------
-- 7. models（10 条）
-- ---------------------------------------------------------------------
INSERT INTO `models`
  (`id`, `name`, `model_id`, `provider_id`, `capabilities`, `context_length`, `status`, `input_price`, `output_price`, `currency`, `is_default`, `description`) VALUES
  (1,  'GPT-4o',              'gpt-4o',                      1, 'function_call,vision,streaming', 128000, 'available', 5.000000,  15.000000, 'USD', 1, 'OpenAI 旗舰多模态模型，支持视觉与工具调用'),
  (2,  'GPT-4o Mini',         'gpt-4o-mini',                 1, 'function_call,streaming',        128000, 'available', 0.150000,  0.600000,  'USD', 0, '轻量高效，适合日常对话与简单任务'),
  (3,  'Claude 3.5 Sonnet',   'claude-3-5-sonnet-20241022',  2, 'function_call,streaming',        200000, 'available', 3.000000,  15.000000, 'USD', 0, 'Anthropic 新一代主力模型，长上下文表现优秀'),
  (4,  'Claude 3.5 Haiku',    'claude-3-5-haiku-20241022',   2, 'streaming',                      200000, 'available', 0.800000,  4.000000,  'USD', 0, 'Anthropic 轻量快速模型'),
  (5,  '通义千问 Qwen-Max',   'qwen-max',                    3, 'function_call,streaming',        32000,  'available', 0.800000,  2.000000,  'USD', 0, '阿里云旗舰推理模型'),
  (6,  '通义千问 Qwen-Plus',  'qwen-plus',                   3, 'function_call,streaming',        128000, 'available', 0.280000,  0.920000,  'USD', 0, '通义千问高性价比模型'),
  (7,  '智谱 GLM-4',          'glm-4',                       4, 'function_call,streaming',        128000, 'available', 1.000000,  1.000000,  'USD', 0, '智谱 AI 通用大模型'),
  (8,  '智谱 GLM-4-Flash',    'glm-4-flash',                 4, 'streaming',                      128000, 'available', 0.050000,  0.050000,  'USD', 0, '智谱免费轻量模型'),
  (9,  'DeepSeek Chat',       'deepseek-chat',               5, 'function_call,streaming',        64000,  'available', 0.050000,  0.280000,  'USD', 0, 'DeepSeek 通用对话模型'),
  (10, 'DeepSeek Coder',      'deepseek-coder',              5, 'function_call,streaming',        128000, 'available', 0.140000,  0.280000,  'USD', 0, 'DeepSeek 代码生成专用模型');

-- ---------------------------------------------------------------------
-- 8. prompts（4 条）+ prompt_versions（4 条）
-- ---------------------------------------------------------------------
INSERT INTO `prompts` (`id`, `name`, `description`, `category`, `tags`, `content`, `variables`, `version`, `status`, `created_by`) VALUES
  (1, '智能客服助手', '通用智能客服系统提示词', 'customer_service',
   '["客服","问答","通用"]',
   '你是一位专业、耐心的智能客服助手。\n请遵循以下原则：\n1. 始终使用礼貌、友好的语气回复用户。\n2. 当不确定答案时，诚实告知并建议联系人工客服。\n3. 优先使用知识库中的信息回答，不要编造事实。\n4. 回复简洁明了，避免长篇大论。\n\n用户问题：{{question}}',
   '[{"name":"question","description":"用户提出的问题","type":"string"}]',
   'v1.0', 'published', 'admin'),
  (2, '代码审查专家', '对代码进行专业审查并给出改进建议', 'development',
   '["代码","审查","开发"]',
   '你是一位资深代码审查专家。请对以下代码进行审查：\n\n代码：\n```{{language}}\n{{code}}\n```\n\n请从以下维度分析：\n1. 正确性：是否存在逻辑错误或边界问题\n2. 性能：是否有可优化的空间\n3. 安全性：是否存在潜在安全隐患\n4. 可读性：命名、结构是否清晰\n5. 给出具体改进建议',
   '[{"name":"language","description":"编程语言","type":"string"},{"name":"code","description":"待审查的代码","type":"text"}]',
   'v1.0', 'published', 'admin'),
  (3, '文案润色助手', '润色和优化中文文案', 'writing',
   '["文案","润色","中文"]',
   '你是一位资深中文文案编辑。请对以下文案进行润色优化：\n\n原文：\n{{text}}\n\n要求：\n- 保持原意不变\n- 语言更流畅、专业\n- 突出核心卖点\n- 控制在 {{max_length}} 字以内',
   '[{"name":"text","description":"原始文案","type":"text"},{"name":"max_length","description":"最大字数","type":"number"}]',
   'v1.0', 'published', 'admin'),
  (4, '多语言翻译', '将文本翻译为指定语言', 'translation',
   '["翻译","多语言"]',
   '你是一位专业翻译。请将以下文本翻译为 {{target_language}}。\n要求：\n- 准确传达原意\n- 符合目标语言表达习惯\n- 保留专业术语\n\n原文：\n{{text}}',
   '[{"name":"target_language","description":"目标语言","type":"string"},{"name":"text","description":"待翻译文本","type":"text"}]',
   'v1.0', 'draft', 'admin');

INSERT INTO `prompt_versions` (`prompt_id`, `version`, `content`, `changelog`, `is_current`, `published_by`, `published_at`)
SELECT `id`, 'v1.0', `content`, '初始版本', 1, 'admin', CURRENT_TIMESTAMP FROM `prompts`;

-- ---------------------------------------------------------------------
-- 9. knowledge_bases（3 条）+ documents（4 条）+ segments（8 条）
-- ---------------------------------------------------------------------
INSERT INTO `knowledge_bases`
  (`id`, `name`, `description`, `status`, `document_count`, `segment_count`, `embedding_model`,
   `chunk_method`, `chunk_size`, `chunk_overlap`, `retrieval_strategy`, `top_k`, `similarity_threshold`, `created_by`) VALUES
  (1, '产品帮助中心', '产品使用文档、常见问题与操作指南', 'ready',    2, 4, 'text-embedding-ada-002', 'paragraph', 500, 50, 'hybrid', 5, 0.70, 'admin'),
  (2, '公司规章制度', '公司内部制度、考勤、报销等规范文档', 'ready',    1, 2, 'text-embedding-ada-002', 'fixed',     500, 50, 'vector', 3, 0.75, 'admin'),
  (3, '技术知识库',   '研发团队技术文档、架构设计与最佳实践', 'indexing', 1, 2, 'text-embedding-ada-002', 'sentence', 300, 30, 'hybrid', 5, 0.70, 'admin');

INSERT INTO `documents`
  (`id`, `knowledge_base_id`, `file_name`, `file_type`, `file_size`, `minio_path`, `status`,
   `segment_count`, `word_count`, `error_message`, `uploaded_by`, `processed_at`) VALUES
  (1, 1, '快速入门指南.md', 'md',  '4.2 KB',  '1/快速入门指南.md', 'completed', 2, 320, NULL, 'admin', CURRENT_TIMESTAMP),
  (2, 1, '常见问题FAQ.md',  'md',  '2.8 KB',  '1/常见问题FAQ.md',  'completed', 2, 280, NULL, 'admin', CURRENT_TIMESTAMP),
  (3, 2, '员工考勤制度.pdf', 'pdf', '156 KB',  '2/员工考勤制度.pdf', 'completed', 2, 410, NULL, 'admin', CURRENT_TIMESTAMP),
  (4, 3, '后端架构设计.md',  'md',  '6.5 KB',  '3/后端架构设计.md',  'completed', 2, 580, NULL, 'admin', CURRENT_TIMESTAMP);

INSERT INTO `segments`
  (`knowledge_base_id`, `document_id`, `position`, `content`, `word_count`, `token_count`, `hit_count`) VALUES
  (1, 1, 1, '辰光Agent平台是一个一站式 AI Agent 管理平台，支持模型管理、Prompt 编排、知识库 RAG、工具调用和 Agent 版本发布。登录后，管理员可在左侧导航栏进入各模块。', 92, 46, 7),
  (1, 1, 2, '快速创建第一个 Agent：进入「Agent 管理」点击「新建」，填写名称、选择绑定模型和知识库，配置系统提示词后保存即可。发布版本后可在对话测试中体验效果。', 79, 39, 4),
  (1, 2, 1, '如何重置密码？管理员可在「用户管理」中对指定用户执行重置密码操作，重置后密码为 123456，建议用户首次登录后修改。', 59, 29, 7),
  (1, 2, 2, '知识库支持哪些文件格式？目前支持 TXT、Markdown、PDF、DOCX、HTML、CSV 六种格式，单个文件建议不超过 10MB。', 68, 34, 4),
  (2, 3, 1, '公司实行标准工时制，工作日为周一至周五，上午 9:00 至下午 18:00，午休 12:00-13:30。迟到 30 分钟以内扣半天年假，超过 30 分钟计旷工半天。', 83, 41, 7),
  (2, 3, 2, '报销流程：员工在 OA 系统提交报销单，附发票原件照片，经部门主管审批后转交财务复核，一般 5 个工作日内到账。单次报销超过 5000 元需总监加签。', 75, 37, 4),
  (3, 4, 1, '后端采用 FastAPI + SQLAlchemy 2.0 异步架构，按模块划分 model/schema/repository/service/api 五层结构。数据库支持 MySQL 8.4，缓存使用 Redis，对象存储使用 MinIO。', 122, 61, 7),
  (3, 4, 2, '认证采用 JWT Bearer Token，登录态与验证码存储于 Redis。接口统一返回 ResponseSchema 结构 {code, message, data}，业务异常通过 BizException 抛出。', 109, 54, 4);

-- ---------------------------------------------------------------------
-- 10. tools（4 条）
-- ---------------------------------------------------------------------
INSERT INTO `tools`
  (`id`, `name`, `description`, `type`, `status`, `config`, `function_definition`, `call_count_7d`, `success_rate`, `avg_latency`, `created_by`) VALUES
  (1, '天气查询', '查询指定城市的实时天气信息', 'http_api', 'enabled',
   '{"method":"GET","url":"https://api.weather.example.com/current","headers":{"X-API-Key":"demo-key"}}',
   '{"name":"get_weather","description":"查询指定城市的天气","parameters":{"type":"object","properties":{"city":{"type":"string","description":"城市名称，如 北京"}},"required":["city"]}}',
   128, 98.50, 230, 'admin'),
  (2, '网络搜索', '调用搜索引擎获取最新信息', 'http_api', 'enabled',
   '{"method":"POST","url":"https://api.search.example.com/v1/search"}',
   '{"name":"web_search","description":"搜索互联网信息","parameters":{"type":"object","properties":{"query":{"type":"string","description":"搜索关键词"},"num":{"type":"integer","description":"返回结果数","default":5}},"required":["query"]}}',
   356, 95.20, 480, 'admin'),
  (3, '计算器', '执行数学表达式计算', 'builtin', 'enabled',
   '{"precision":10}',
   '{"name":"calculator","description":"计算数学表达式","parameters":{"type":"object","properties":{"expression":{"type":"string","description":"数学表达式，如 2+3*4"}},"required":["expression"]}}',
   89, 99.80, 12, 'admin'),
  (4, '代码执行器', '在沙箱环境中执行 Python 代码并返回结果', 'builtin', 'disabled',
   '{"timeout":30,"memory_limit":"512M"}',
   '{"name":"run_code","description":"执行 Python 代码","parameters":{"type":"object","properties":{"code":{"type":"string","description":"Python 代码"}},"required":["code"]}}',
   0, 0.00, 0, 'admin');

-- ---------------------------------------------------------------------
-- 11. agents（4 条）+ agent_versions（4 条）
-- ---------------------------------------------------------------------
INSERT INTO `agents`
  (`id`, `name`, `description`, `type`, `status`, `model_id`, `config`, `success_rate`, `call_count_7d`, `version`, `created_by`) VALUES
  (1, '智能客服助手', '基于知识库的智能客服，回答产品使用问题', 'conversation', 'active', 1,
   '{"system_prompt":"你是辰光Agent平台的智能客服助手，请基于知识库回答用户问题。","temperature":0.7,"max_tokens":2048,"knowledge_base":"产品帮助中心"}',
   96.80, 1240, 'v1.2', 'admin'),
  (2, '代码审查助手', '自动审查代码质量并给出改进建议', 'analysis', 'active', 9,
   '{"system_prompt":"你是资深代码审查专家，从正确性、性能、安全、可读性维度审查代码。","temperature":0.3,"max_tokens":4096}',
   92.30, 568, 'v1.0', 'admin'),
  (3, '营销文案生成器', '根据产品信息生成营销推广文案', 'creative', 'active', 6,
   '{"system_prompt":"你是资深营销文案编辑，擅长撰写吸引人的产品推广文案。","temperature":0.9,"max_tokens":1500}',
   88.50, 320, 'v1.1', 'admin'),
  (4, '数据分析助手', '帮助分析数据并生成可视化报告建议', 'analysis', 'draft', 3,
   '{"system_prompt":"你是数据分析专家，能够解读数据并给出业务洞察。","temperature":0.5,"max_tokens":3000}',
   0.00, 0, 'v0.1', 'admin');

INSERT INTO `agent_versions`
  (`agent_id`, `version`, `config`, `changelog`, `is_current`, `published_by`, `published_at`)
SELECT `id`, `version`, `config`, '初始发布版本', 1, 'admin', CURRENT_TIMESTAMP FROM `agents`;

-- =====================================================================
-- 验证查询（可选执行）
-- SELECT COUNT(*) AS permissions   FROM permissions;       -- 期望 45
-- SELECT COUNT(*) AS admin_perms   FROM role_permissions rp JOIN roles r ON r.id = rp.role_id WHERE r.code = 'admin';    -- 期望 45
-- SELECT COUNT(*) AS operator_perms FROM role_permissions rp JOIN roles r ON r.id = rp.role_id WHERE r.code = 'operator'; -- 期望 32
-- =====================================================================
