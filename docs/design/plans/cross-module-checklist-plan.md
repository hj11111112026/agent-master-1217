# 跨模块验收清单实施计划（cross-module-checklist）

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 `docs/prd/PROJECT_SPEC_V2.md` 第七章的验收标准逐条映射到本计划目录中的具体任务与测试文件，作为交付前的总门禁。

**Architecture:** 本计划不产生新代码，只定义验收顺序、证据文件与判定口径；所有验收项必须能在对应计划文档中找到实现任务或测试用例。

**Tech Stack:** pytest、npm run build / lint、浏览器手动验收、curl / Swagger。

**Spec:** `docs/prd/PROJECT_SPEC_V2.md`（第七章）

## 全局约束

- 任一验收项未通过不得视为本版完成；未通过项回到对应模块计划修复并重新验证。
- 自动化测试优先；前端无测试运行器，使用浏览器手动验收（记录结果）。
- 测试必须能独立运行，不依赖手工准备数据，不污染 `chenguang.db`。
- 验收记录逐条勾选并写明证据（测试名 / 命令 / 截图 / 手动结果）。

## Review Focus

1. **验收项 7.2「76 个接口全部完成挂载，无遗漏」**：现有 76 个接口 + 新增 logout = 77 个 API 接口（再加 `/health` 共 78 条路由）；白名单 2 个显式标注。由 `test_all_routes_have_expected_protection` 全路由矩阵覆盖，不能只抽查。
2. **7.3「operator 手动访问 `/system/users` 显示 403 不跳登录页」**：前端路由守卫 + 后端 403 双保险；由 `frontend-permission-plan.md` Task 8 手动验收覆盖。
3. **7.4「测试可独立运行，不依赖手工准备数据」**：由 `testing-plan.md` conftest fixtures 覆盖。
4. **「用户被移除某角色后，其对应权限立即失效」**：由 `test_role_removal_immediately_revokes_permission` 覆盖。
5. **7.1「JWT 密钥从 `.env` 读取，源码中无硬编码密钥」**：由 `test_jwt_config.py` 覆盖。

---

## 一、验收矩阵（PRD 7.1 – 7.4）

### 7.1 认证

| 验收项 | 负责计划 | 证据（测试 / 检查） |
|---|---|---|
| 登出后原 token 再调任何接口返回 401 | `auth-plan.md` Task 4；`testing-plan.md` | `test_logout_invalidates_token` |
| 登出接口本身需要登录才能调用 | `auth-plan.md` Task 4 | `test_logout_requires_login` |
| JWT 密钥从 `.env` 读取，源码中无硬编码密钥 | `auth-plan.md` Task 1 | `test_secret_key_has_no_source_default`、`test_jwt_utils_has_no_hardcoded_secret` |
| `.env.example` 已更新 | `auth-plan.md` Task 1 | 人工检查 `.env.example` 含 `JWT_SECRET_KEY` / `JWT_ALGORITHM` / `JWT_EXPIRE_MINUTES` |

### 7.2 授权

| 验收项 | 负责计划 | 证据 |
|---|---|---|
| 未带 token 调任意受保护接口 → 401 | 各模块计划；`testing-plan.md` | `test_unauthenticated_all_protected_routes_return_401` + 各模块 `test_unauthenticated_returns_401` |
| operator 调用系统管理接口 → `{"code": 403}` | `user/role/permission-plan.md`；`testing-plan.md` | `test_operator_gets_403_on_*`、`test_operator_system_endpoint_returns_403`（断言 HTTP 200 且 `code == 403`、`message == "无权限执行此操作"`） |
| admin 调用任意接口 → 成功 | 各模块计划 | `test_admin_can_call_every_route_path`（不出现 401/403） |
| operator 调用业务模块接口 → 成功 | 6 个业务模块计划 | `test_operator_can_call_all_business_route_paths` + 各模块 operator 用例 |
| 76 个接口全部完成挂载，无遗漏（白名单 2 个除外且显式标注） | `architecture-plan.md`；`testing-plan.md` | `test_all_routes_have_expected_protection`、`test_protected_routes_count_matches_spec`（72 权限码路由 + 2 白名单 + 3 公开 API = 77，`/health` 另计） |
| 用户被移除某角色后，其对应权限立即失效 | `role-plan.md` Task 2；`testing-plan.md` | `test_role_removal_immediately_revokes_permission`、`test_remove_role_from_user_immediately_revokes` |

### 7.3 前端

| 验收项 | 负责计划 | 证据 |
|---|---|---|
| operator 登录后侧边栏不含「系统设置」分组 | `frontend-permission-plan.md` Task 5 / 8；`ui-design-plan.md` | 浏览器手动验收（真实模式 + Mock 模式） |
| operator 手动访问 `/system/users` → 显示 403 提示，不跳登录页 | `frontend-permission-plan.md` Task 3 / 5 / 8 | 浏览器手动验收 |
| operator 在 Agent 页面能看到并使用「新建」「删除」 | `frontend-permission-plan.md` Task 7 / 8；`agent-plan.md` | 浏览器手动验收 |
| 前端调用无权限接口时，页面提示「无权限」，不跳登录页 | `frontend-permission-plan.md` Task 4 / 8 | 浏览器手动验收（devtools 调 `/users`） |
| 刷新页面后权限状态正确恢复，且不出现菜单闪烁 | `frontend-permission-plan.md` Task 2 / 5 / 8 | 浏览器手动验收 |
| Mock 模式（`VITE_USE_MOCK=true`）下门控逻辑同样生效 | `frontend-permission-plan.md` Task 1 / 8 | 浏览器手动验收 |

### 7.4 自动化测试

| 验收项 | 负责计划 | 证据 |
|---|---|---|
| 新增 `test/conftest.py`（独立测试库、httpx AsyncClient、token fixtures） | `testing-plan.md` Task 1 | `test_conftest_uses_isolated_database` |
| 确认并补充测试依赖（pytest / pytest-asyncio / httpx） | `testing-plan.md` Task 3 | 检查 requirements.txt（已含） |
| 未登录访问受保护接口 → 401 | `testing-plan.md` | `test_unauthenticated_all_protected_routes_return_401` |
| 已登录但无权限 → 业务码 403 | `testing-plan.md` | `test_operator_system_endpoint_returns_403` |
| 已登录且有权限 → 200 | `testing-plan.md` | `test_admin_can_call_every_route_path`、`test_operator_can_call_all_business_route_paths` |
| 白名单接口（`/users/me`、`/auth/logout`）仅要求登录即可访问 | `testing-plan.md` | `test_whitelist_routes_require_login_only` |
| 登出后原 token 失效 → 401 | `testing-plan.md`；`auth-plan.md` | `test_logout_invalidates_token` |
| admin / operator 权限集合符合预期（45 / 32） | `init-data-plan.md`；`testing-plan.md` | `test_admin_role_has_45_permissions`、`test_operator_role_has_32_business_permissions`、`test_admin_role_has_45_and_operator_32` |
| 测试可独立运行，不依赖手工准备数据 | `testing-plan.md` Task 1 | conftest fixtures；`test_conftest_uses_isolated_database` |

### 7.5 数据库与种子（交付前置）

| 验收项 | 负责计划 | 证据 |
|---|---|---|
| 45 个权限码全部落库、无通配 | `init-data-plan.md` Task 1 / 2 | `test_seed_creates_exactly_45_permission_codes`、本地库检查 `wildcards: 0` |
| 本地 `chenguang.db` 已删库重建 | `init-data-plan.md` Task 2 | 本地库行数检查输出 |
| operator 演示账号可登录 | `init-data-plan.md` Task 1 | `test_operator_account_seeded`、冒烟登录 |
| 无表结构变更、无新迁移 | `database-design-plan.md` | `Base.metadata.tables` 清单核对 |

---

## 二、推荐执行顺序

```mermaid
graph TD
    A[architecture-plan: permissions.py + 403 常量] --> B[auth-plan: JWT 配置 / jti / 黑名单 / logout]
    A --> C[testing-plan: conftest + 覆盖矩阵]
    B --> D[user/role/permission-plan]
    B --> E[agent/provider/model/prompt/knowledge/tool-plan]
    F[init-data-plan: 种子数据 + 删库重建] --> D
    F --> E
    D --> C
    E --> C
    C --> G[frontend-permission-plan]
    H[ui-design-plan: 原型与规范] --> G
    D --> I[cross-module-checklist]
    E --> I
    G --> I
```

1. `architecture-plan.md`（核心权限模块）
2. `auth-plan.md`（认证补全）
3. `init-data-plan.md`（45 权限码 + 角色授权 + 删库重建）
4. 10 个模块计划（user / role / permission / provider / model / prompt / knowledge / tool / agent）可并行
5. `testing-plan.md`（conftest 可先于模块测试；覆盖矩阵最后跑全量）
6. `frontend-permission-plan.md` + `ui-design-plan.md`
7. 本清单总验收

---

## 三、任务分解

### Task 1: 交付前总验收

**Files:**
- 无代码产物（验收记录可写入本文件末尾「验收记录」表）

**Interfaces:**
- Consumes: 所有计划的产物。

- [ ] **Step 1: 后端全量测试**

Run: `pytest -v`
Expected: 除既有环境依赖用例（`test_file_uploader.py` 需要本地 MinIO）外全部通过；将结果记入验收记录。

- [ ] **Step 2: 前端构建与 Lint**

Run: `cd app && npm run build && npm run lint`
Expected: 0 error。

- [ ] **Step 3: 冒烟与浏览器验收**

按 7.1 – 7.4 表格逐项执行并勾选；前端项按 `frontend-permission-plan.md` Task 8 的验收表执行。

- [ ] **Step 4: 记录验收结论**

在下方「验收记录」填入日期、执行人、测试命令输出摘要、未通过项与处理结果。

---

## 四、验收记录（交付时填写）

| 日期 | 验收范围 | 结果 | 证据 / 备注 |
|---|---|---|---|
| 待填 | 7.1 认证 | ☐ 通过 / ☐ 不通过 | |
| 待填 | 7.2 授权 | ☐ 通过 / ☐ 不通过 | |
| 待填 | 7.3 前端 | ☐ 通过 / ☐ 不通过 | |
| 待填 | 7.4 自动化测试 | ☐ 通过 / ☐ 不通过 | |
| 待填 | 7.5 数据库与种子 | ☐ 通过 / ☐ 不通过 | |
