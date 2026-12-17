# RBAC V2 设计与实施计划索引

> 基准 PRD：`docs/prd/PROJECT_SPEC_V2.md`
> 本目录只包含设计 / 计划文档，不包含实现代码。

## 计划文档清单

| 计划 | 覆盖范围 | 主要产物 |
|---|---|---|
| [architecture-plan.md](architecture-plan.md) | 前后端分离总体架构、两层授权机制、权限码分布、响应契约、关键决策（ADR）、`src/core/permissions.py` 核心契约 | 架构设计 + 核心授权任务 |
| [ui-design-plan.md](ui-design-plan.md) | 页面清单与路由权限映射、侧边栏 / 菜单 / 路由 / 按钮门控状态、403 提示页、403 toast、loading 态、静态原型 `docs/ui/v10_rbac_states.html` 规格 | UI 设计 + 页面原型规格 |
| [database-design-plan.md](database-design-plan.md) | 概念模型（Mermaid 类图）+ 物理模型（Mermaid ER + 15 张表完整字段字典）、索引约束、本版数据库变更 | 数据库设计（概念 + 物理） |
| [auth-plan.md](auth-plan.md) | JWT 密钥外置、`jti`、Redis 黑名单、`POST /auth/logout` | 认证补全 |
| [user-plan.md](user-plan.md) | `/users/me` 扩展 `permissions`、命名遮蔽修复、`user:*` 权限码 | 用户模块授权 |
| [role-plan.md](role-plan.md) | `role:*` 权限码、角色 / 权限变更即时生效 | 角色模块授权 |
| [permission-plan.md](permission-plan.md) | `permission:*` 权限码、45 权限码数据校验 | 权限模块授权 |
| [agent-plan.md](agent-plan.md) | Agent 10 接口 6 权限码 | 业务模块授权 |
| [provider-plan.md](provider-plan.md) | 供应商 6 接口 5 权限码 | 业务模块授权 |
| [model-plan.md](model-plan.md) | 模型 5 接口 4 权限码 | 业务模块授权 |
| [prompt-plan.md](prompt-plan.md) | Prompt 8 接口 5 权限码 | 业务模块授权 |
| [knowledge-plan.md](knowledge-plan.md) | 知识库 15 接口 6 权限码 | 业务模块授权 |
| [tool-plan.md](tool-plan.md) | 工具 8 接口 6 权限码 | 业务模块授权 |
| [frontend-permission-plan.md](frontend-permission-plan.md) | `PermissionContext` / `usePermission` / `PermissionGuard` / `Forbidden` / 菜单与按钮门控 / `client.ts` 403 处理 / Mock 模式 | 前端权限门控 |
| [init-data-plan.md](init-data-plan.md) | 45 权限码种子数据、admin 45 / operator 32 授权、operator 演示账号、删库重建 | 种子数据 |
| [testing-plan.md](testing-plan.md) | `test/conftest.py`、全路由覆盖矩阵、授权路径测试用例 | 测试基础设施 |
| [cross-module-checklist-plan.md](cross-module-checklist-plan.md) | PRD 第七章验收项 → 任务 / 测试 / 证据的总映射 | 交付总验收 |

## 推荐阅读顺序

1. `architecture-plan.md`（全局架构与权限码总表）
2. `database-design-plan.md`（概念模型 + 物理模型）
3. `ui-design-plan.md`（页面与原型规格）
4. 各模块计划（auth → user/role/permission → 6 个业务模块）
5. `frontend-permission-plan.md`、`init-data-plan.md`、`testing-plan.md`
6. `cross-module-checklist-plan.md`（总验收）

## 通用约定

- 每个计划文档开头有 Goal / Architecture / Tech Stack / Spec / 全局约束 / Review Focus。
- 任务使用 `- [ ]` 复选框跟踪；Files / Interfaces 块声明文件与接口契约。
- 权限码 `模块:动作`，共 45 个；admin 全部 45 个，operator 32 个业务码。
- 无权限响应 `{"code": 403, "message": "无权限执行此操作", "data": null}`（HTTP 200）。
- 全局约束与 Review Focus 见各计划文档；跨模块验收见 `cross-module-checklist-plan.md`。

## 相关文档

- `docs/prd/PROJECT_SPEC_V2.md` — RBAC V2 产品需求文档
- `docs/design/ui/ChenguangAgentDesign.md` — 设计系统与原型说明
- `docs/ui/v1_dashboard.html` … `v9_system.html` — 现有静态原型
- `docs/ui/v10_rbac_states.html` — 本版计划新增的 RBAC 状态原型（待实现）
