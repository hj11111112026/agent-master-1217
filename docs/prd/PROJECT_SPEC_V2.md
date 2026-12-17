# 辰光Agent平台 — 产品需求文档 V2（RBAC 模块）

> 版本：V2.1
> 日期：2026-12-17
> 基准文档：`docs/PROJECT_SPEC.md`（V1）
> 状态：待审核

---

## 一、背景与本版目标

### 1.1 写这份文档的原因

V1 交付后项目已能启动运行，业务模块（Agent / 模型 / Prompt / 知识库 / 工具）均已连通。但在进入下一阶段前，暴露出一个**安全性缺口**：

**当前 76 个后端接口中，除少数几个外，全部没有做任何授权校验。** 任何持有有效 token 的用户——不论其角色是什么——都可以调用系统的全部接口，包括用户管理、角色管理、权限管理这些本应只有管理员才能操作的接口。

### 1.2 RBAC 模块的现状盘点

需要澄清一个前提：**RBAC 并非全新模块，它已完成约一半。**

| 能力 | 状态 | 说明 |
|---|---|---|
| 登录（认证） | ✅ 已实现 | 验证码 + bcrypt 密码校验 + 签发 JWT |
| Token 校验 | ✅ 已实现 | `get_current_user` 依赖，从 `Authorization: Bearer` 解析 |
| 数据模型 | ✅ 已实现 | User / Role / Permission 三表 + 两张 M:N 关联表 |
| 角色-权限分配 | ✅ 已实现 | `PUT /roles/{id}/permissions` |
| 用户-角色分配 | ✅ 已实现 | `PUT /users/{id}/roles` |
| **接口授权校验** | ❌ **完全缺失** | 76 个接口中仅 2 处用到 `get_current_user`，且不校验权限 |
| **前端权限门控** | ❌ **完全缺失** | 所有登录用户看到全部菜单与按钮 |
| 服务端登出 | ❌ 缺失 | 登出仅为前端删除 localStorage |
| JWT 密钥管理 | ⚠️ 有隐患 | 密钥硬编码在源码中 |

**结论：本版的核心工作是「授权」，以及补齐「认证」上的几个缺口。**

### 1.3 接口规模（授权改造的覆盖面）

| 模块 | 接口数 | 模块 | 接口数 |
|---|---|---|---|
| agent | 10 | tool | 8 |
| knowledge | 15 | user | 8 |
| prompt | 8 | role | 7 |
| permission | 6 | provider | 6 |
| model | 5 | captcha | 2（公开） |
| auth | 1（公开） | **合计** | **76** |

### 1.4 本版目标

1. **授权**：建立可用的权限校验机制，使 operator 等非管理员角色被真正限制
2. **认证补全**：服务端登出（token 作废）、JWT 密钥外置
3. **前端配套**：登录后获取权限、菜单与按钮按权限隐藏

### 1.5 明确不在本版范围

- **智能助手模块**：见第九章，**规划至 V3 版本**，本版仅记录范围界定与待定问题
- OAuth2 / SSO / 第三方登录
- 数据权限（如"只能查看自己创建的 Agent"这类行级授权）
- 审计日志（`/system/audit` 页面已在 UI 中存在，但后端实现不在本版范围）
- 权限缓存（见 6.2 决策说明）

---

## 二、术语

| 术语 | 含义 |
|---|---|
| **认证（Authentication）** | 确认"你是谁"。即登录，产出 token |
| **授权（Authorization）** | 确认"你能做什么"。即权限校验 |
| **权限码** | 描述一个具体操作的字符串，格式 `模块:动作`，如 `agent:create` |
| **RBAC** | Role-Based Access Control，基于角色的访问控制。用户→角色→权限 |
| **deny-by-default** | 默认拒绝：未显式放行的请求一律拒绝 |

---

## 三、用户与场景

### 3.1 角色定义

| 角色 | code | 定位 | 权限范围 |
|---|---|---|---|
| 管理员 | `admin` | 平台运维者 | 全部 45 个权限码 |
| 运营人员 | `operator` | 日常业务使用者 | **业务模块全部权限（32 个码）；系统管理完全不可见** |

### 3.2 角色能力对照表

| 模块 | admin | operator |
|---|---|---|
| 工作台 `/` | ✅ | ✅ |
| Agent 管理 | ✅ 全部 | ✅ 全部（含新建/删除/发布） |
| 模型管理 / 供应商 | ✅ 全部 | ✅ 全部 |
| Prompt 管理 | ✅ 全部 | ✅ 全部 |
| 知识库 | ✅ 全部 | ✅ 全部 |
| 工具管理 | ✅ 全部 | ✅ 全部 |
| **系统管理（用户/角色/权限）** | ✅ 全部 | ❌ **菜单不可见** |

### 3.3 核心用例

**用例 1：认证（登录）**

```
运营人员「张三」打开平台 → 输入账号密码 + 验证码 → 登录成功
→ 后端返回 token → 前端用 token 调 /users/me 获取自己的角色与权限
→ 前端据此渲染出「属于张三」的界面
```

**用例 2：授权（菜单与操作被限制）**

```
张三（operator）登录 → 侧边栏只显示「平台功能」分组，看不到「系统设置」
→ 张三手动输入 URL 访问 /system/users
→ 前端路由守卫拦截 → 后端亦返回 {"code": 403}
```

**用例 3：管理员视角**

```
管理员登录 → /users/me 返回全部 45 个权限码 → 侧边栏显示全部菜单
→ 可进入「系统管理」进行用户/角色/权限的增删改
```

---

## 四、方案选择

### 4.1 授权校验的实现位置（已决策）

| 方案 | 做法 | 取舍 | 结论 |
|---|---|---|---|
| 一：每接口显式依赖 | 逐个接口挂 `Depends(require_permission(...))` | 直观、进 OpenAPI 文档；但**漏挂即静默放行** | ❌ |
| 二：集中式中间件 | 一张 `(方法,路径)→权限码` 表，中间件统一判定 | 不会遗漏、审计友好；但路径匹配需自写，脱离 FastAPI 体系 | ❌ |
| **三：两层兜底** | **router 级"必须登录" + 接口级权限码** | **默认 deny，漏挂只降级为"要求登录"** | ✅ **采纳** |

**选择方案三的理由**：当前系统是 76/76 全开放。在这种起点上，改造过程本身就是风险窗口。方案一与方案二都是 **allow-by-default** ——漏挂一个权限码，接口就裸奔。

方案三把默认值翻转为 **deny-by-default**，最坏情况只是"要求登录"，不会出现"任何人可调"。且允许分两步落地：

```
第 1 步：9 个 router 全挂 get_current_user  →  全站"必须登录"
第 2 步：逐接口补 require_permission(code)  →  细粒度授权
```

### 4.2 其他已决策项

| 决策点 | 选择 | 理由 |
|---|---|---|
| 授权判定依据 | **纯 RBAC**（roles→permissions） | `is_superuser` 仅作运维后门保留，不参与判定，保证 admin 也能被降权 |
| 权限码粒度 | **`模块:动作`** | 能表达"只能看不能改"；不实现通配匹配，语义更明确 |
| 权限不足的响应 | **HTTP 200 + 业务码 403** | 与现有"业务异常一律 200"约定一致；避免前端 401 逻辑误触发跳登录页 |
| 前端获取权限的时机 | **`/users/me` 扩展返回** | 职责单一；刷新页面可重新拉取 |
| 登出 | **服务端登出 + Redis 黑名单** | 企业平台需能在服务端作废凭证 |
| JWT 有效期 | **保持 30 分钟，不引入 refresh token** | 控制本版改造范围 |
| 验收方式 | **授权路径的 pytest** | 76 个接口的挂载正确性需自动回归 |
| 权限缓存 | **本版不做**（见 6.2） | 现有 `selectin` 已一次性加载，缓存收益低、耦合高 |
| 种子数据落地 | **删库重建**（见 5.6） | 演示数据可再生，避免新旧权限码混存 |

---

## 五、功能需求

### 5.1 【认证】服务端登出

| 项 | 内容 |
|---|---|
| 接口 | `POST /api/v1/auth/logout` |
| 入参 | 无（从 `Authorization` 头取 token） |
| 行为 | 解析 token 取得 `jti` 与剩余有效期 → 写入 Redis 黑名单，TTL = token 剩余有效期 |
| 校验 | `get_current_user` 在解析 token 后额外查黑名单，命中则拒绝 |
| 返回 | `{"code": 200, "message": "登出成功", "data": null}` |

**实现要点**：
- 当前 JWT payload 无 `jti` 字段，需在签发时加入
- `get_current_user` 增加 `redis: Redis = Depends(get_redis_client)` 参数。`get_redis_client` 已是 Depends 兼容的异步函数（`src/infra/redis_cache.py`），不影响调用方

**已知限制（本版接受）**：本地开发用 `fakeredis` 内存实现，且为**进程内单例**。这意味着：
- 单进程 `uvicorn` 下黑名单正常工作 ✅
- 多 worker / `--reload` 多进程下，A 进程签发的黑名单对 B 进程不可见 ⚠️
- 生产环境切换真实 Redis 后无此问题

本版不解决该限制，但**在文档与代码注释中显式标注**，避免误以为开发环境等同于生产。

### 5.2 【认证】JWT 密钥外置

| 项 | 内容 |
|---|---|
| 现状 | `SECRET_KEY` 硬编码在 `src/utils/jwt_utils.py` 源码中 |
| 目标 | 移至 `src/core/config.py` 的 `Settings`，从 `.env` 读取 |
| 兼容 | `.env.example` 补充 `JWT_SECRET_KEY`、`JWT_ALGORITHM`、`JWT_EXPIRE_MINUTES` |

**说明**：这是安全债而非新功能，但既然要动认证代码，一并处理。

### 5.3 【授权】权限校验机制

**5.3.1 第一层：router 级登录兜底**

| router | prefix | 是否挂登录 |
|---|---|---|
| user | `/users` | ✅ |
| role | `/roles` | ✅ |
| permission | `/permissions` | ✅ |
| provider | `/providers` | ✅ |
| model | `/models` | ✅ |
| prompt | `/prompts` | ✅ |
| knowledge | `/knowledge-bases` | ✅ |
| tool | `/tools` | ✅ |
| agent | `/agents` | ✅ |
| auth | `/auth` | ❌ 公开（登录接口本身） |
| captcha | `/captcha` | ❌ 公开（登录前需获取） |

`GET /health` 保持公开。

**5.3.2 第二层：接口级权限校验**

新增 `src/core/permissions.py`，提供：

```python
def require_permission(code: str) -> Callable:
    """返回一个 FastAPI 依赖，校验当前用户是否拥有指定权限码"""

async def get_permission_codes(user: User) -> set[str]:
    """取得用户的全部权限码（去重）"""

def has_permission(user: User, code: str) -> bool:
    """判定用户是否拥有某权限码"""
```

使用方式：

```python
@router.post("", dependencies=[Depends(require_permission("agent:create"))])
async def create_agent(...):
```

**判定规则**：
- 遍历 `user.roles[].permissions[].code`，命中即通过
- **不检查 `is_superuser`**
- 不实现通配匹配（`agent:*`）——admin 的权限在种子数据中逐条列全

**失败响应**：

```json
{"code": 403, "message": "无权限执行此操作", "data": null}
```

**5.3.3 已登录但不校验权限的接口（白名单）**

以下接口**只要求登录，不要求任何权限码**，否则会出现死锁：

| 接口 | 原因 |
|---|---|
| `GET /api/v1/users/me` | 前端靠它引导自己的权限集合，若它本身要求权限，刷新页面后无法恢复状态 |
| `POST /api/v1/auth/logout` | 任何登录用户都应能登出自己 |

这份白名单必须在测试中显式声明为"预期无权限码"，而非"待补"。

**5.3.4 完整权限码清单（45 个）**

按 `模块:动作` 规范定义，每个码与其覆盖的接口一一对应：

**业务模块（operator 全部拥有，32 个）**

| 权限码 | 覆盖接口 |
|---|---|
| `agent:list` | `GET /agents`、`GET /agents/{id}`、`GET /agents/{id}/versions` |
| `agent:create` | `POST /agents` |
| `agent:update` | `PUT /agents/{id}` |
| `agent:delete` | `DELETE /agents/{id}` |
| `agent:manage` | `POST /agents/{id}/start`、`POST /agents/{id}/stop` |
| `agent:publish` | `POST /agents/{id}/publish`、`POST /agents/{id}/rollback` |
| `provider:list` | `GET /providers`、`GET /providers/{id}` |
| `provider:create` | `POST /providers` |
| `provider:update` | `PUT /providers/{id}` |
| `provider:delete` | `DELETE /providers/{id}` |
| `provider:test` | `POST /providers/{id}/test` |
| `model:list` | `GET /models`、`GET /models/{id}` |
| `model:create` | `POST /models` |
| `model:update` | `PUT /models/{id}` |
| `model:delete` | `DELETE /models/{id}` |
| `prompt:list` | `GET /prompts`、`GET /prompts/{id}`、`GET /prompts/{id}/versions` |
| `prompt:create` | `POST /prompts` |
| `prompt:update` | `PUT /prompts/{id}` |
| `prompt:delete` | `DELETE /prompts/{id}` |
| `prompt:publish` | `POST /prompts/{id}/publish`、`POST /prompts/{id}/rollback` |
| `knowledge:list` | `GET /knowledge-bases`、`GET /{kb_id}`、`GET /{kb_id}/documents`、`GET /{kb_id}/documents/{doc_id}/segments`、`GET /{kb_id}/segments` |
| `knowledge:create` | `POST /knowledge-bases` |
| `knowledge:update` | `PUT /{kb_id}`、`PUT /{kb_id}/config`、`PUT /{kb_id}/segments/{seg_id}` |
| `knowledge:delete` | `DELETE /{kb_id}`、`DELETE /{kb_id}/documents/{doc_id}`、`DELETE /{kb_id}/segments/{seg_id}` |
| `knowledge:upload` | `POST /{kb_id}/documents`、`POST /{kb_id}/documents/{doc_id}/retry` |
| `knowledge:test` | `POST /{kb_id}/retrieval-test` |
| `tool:list` | `GET /tools`、`GET /tools/{id}` |
| `tool:create` | `POST /tools` |
| `tool:update` | `PUT /tools/{id}` |
| `tool:delete` | `DELETE /tools/{id}` |
| `tool:manage` | `POST /tools/{id}/enable`、`POST /tools/{id}/disable` |
| `tool:test` | `POST /tools/{id}/test` |

**系统管理模块（仅 admin，13 个）**

| 权限码 | 覆盖接口 |
|---|---|
| `user:list` | `GET /users`、`GET /users/search`、`GET /users/{id}`、`GET /users/{id}/roles` |
| `user:create` | `POST /users` |
| `user:delete` | `DELETE /users/{id}` |
| `user:assign-role` | `PUT /users/{id}/roles` |
| `role:list` | `GET /roles/`、`GET /roles/{id}`、`GET /roles/search` |
| `role:create` | `POST /roles` |
| `role:update` | `PUT /roles/{id}` |
| `role:delete` | `DELETE /roles/{id}` |
| `role:assign-permission` | `PUT /roles/{id}/permissions` |
| `permission:list` | `GET /permissions/`、`GET /permissions/{id}`、`GET /permissions/search` |
| `permission:create` | `POST /permissions` |
| `permission:update` | `PUT /permissions/{id}` |
| `permission:delete` | `DELETE /permissions/{id}` |

**权限码命名一致性要求**：现有 `init_data.py` 中混用了 `role:assign` 与 `user:list` 两种风格。统一为 `模块:动作`，动作部分用连字符连接多词（`assign-role`、`assign-permission`）。

### 5.4 【授权】登录后返回用户权限

`GET /api/v1/users/me` 扩展返回：

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "id": 1,
    "username": "admin",
    "email": "admin@example.com",
    "is_active": true,
    "is_superuser": true,
    "roles": [{"id": 1, "code": "admin", "name": "管理员", "permissions": [...]}],
    "permissions": ["agent:list", "agent:create", "..."]
  }
}
```

**注意**：`permissions` 是去重后的**权限码字符串数组**（非对象数组），便于前端做 `Set` 查找。

**兼容性**：复用现有 `UserWithRolesRead`，新增 `permissions` 字段。原字段不变，前端旧代码不受影响。

### 5.5 【前端】权限门控

| 项 | 内容 |
|---|---|
| 权限状态 | 登录后调 `/users/me`，将 `permissions` 存入 React Context |
| 判定 Hook | `usePermission()` → `has(code)` / `hasAny(codes)` |
| 菜单门控 | 侧边栏菜单项按权限隐藏（无权限则不渲染） |
| 按钮门控 | 页面内"新建/删除/发布"等按钮按权限隐藏 |
| 路由门控 | 无权限路由直接渲染 403 提示页，不跳登录页 |
| 403 处理 | `client.ts` 增加 403 分支——**仅提示，不跳登录页** |
| 刷新恢复 | 页面刷新后重新调 `/users/me` 恢复权限状态 |

**实现要求**：

1. `/users/me` 的请求**必须走 `apiClient`**，不得复用 `api/auth.ts` 中的 `rawGet`/`rawPost` 裸 fetch —— 后者绕过了 401/403 统一处理。
2. **Mock 模式必须同步支持**：`services/mock/auth.ts` 与 mock 服务需返回带 `permissions` 的用户对象，否则 `VITE_USE_MOCK=true` 时门控逻辑失效。
3. `PermissionContext` 在**未加载完成**时应保持 loading 态，避免先渲染全部菜单再闪烁隐藏。

**验收标准**：operator 登录后，侧边栏**不出现**「系统设置」分组；手动访问 `/system/users` 看到 403 提示而非登录页跳转。

> **说明**：本版只有 admin / operator 两个角色，operator 拥有全部业务模块权限、无任何系统管理权限。因此**按钮级门控**在当前两个角色下表现为"系统管理页面内按钮全隐藏"，而**菜单级门控**是最直观的演示点。按钮级门控机制仍需完整实现，以便未来新增角色（如"只能看不能改"的审计角色）时直接可用。

### 5.6 种子数据与数据库落地

**问题**：`init_data.py` 的 `seed_auth()` 在 User 表非空时**整体提前返回**。因此仅修改种子文件对现有 `chenguang.db` 完全无效——旧的 `agent:*` 通配码会残留，新的 `agent:create` 永不出现，结果是**所有权限校验全部失败，operator 静默失去全部访问权，且没有任何错误提示**。

**已决策方案：删库重建**

```bash
# 1. 删除现有数据库文件
rm chenguang.db
# 2. 重建表结构
python bootstrap_db.py
# 3. 重新灌入种子数据（含新权限码与角色授权）
python init_data.py
```

**影响**：现有数据库中的全部数据丢失，包括手工造的数据。演示数据可完全由 `init_data.py` 再生，因此可接受。

**`init_data.py` 需同步修改**：
- `PERM_DEFS` 按 5.3.4 的 45 个权限码重写
- `ROLE_DEFS` 的授权逻辑：`admin` 授全部 45 个；`operator` 授 32 个业务码、**不授任何系统管理码**
- 移除 `viewer_perms` 及基于 `agent:*` 之类的通配授权逻辑

---

## 六、技术约束与决策

### 6.1 技术约束

| 约束 | 说明 |
|---|---|
| 后端框架 | FastAPI + SQLAlchemy 2.0 异步，遵循现有五件套分层 |
| 数据库 | 本地 SQLite（`chenguang.db`），生产 MySQL |
| 缓存 | 本地 fakeredis（进程内单例），生产 Redis |
| 响应格式 | 统一 `{code, message, data}`，业务异常 HTTP 200 |
| 编码 | `start.bat` 需保持 GBK + CRLF |

### 6.2 决策：本版不做权限缓存

PRD 初稿曾提出"权限集合可缓存于 Redis"。**最终决定不做**，理由：

- `User.roles` 与 `Role.permissions` 均已配置 `lazy="selectin"`，一次查询即可拿到完整权限链，并非 N+1
- 引入缓存需要在 `role/service.py:assign_permissions` 与 `user/service.py:assign_roles` 加入主动失效逻辑，把缓存耦合进业务模块
- 未测得性能问题前，收益不足以抵消复杂度

若未来出现性能问题，再作为独立优化项引入。

### 6.3 命名冲突（需一并修复）

`src/modules/user/api.py:47` 定义了一个**局部函数 `get_current_user`**（即 `/users/me` 的处理器），与从 `src/core/deps.py` 导入的 `get_current_user` **同名**，形成遮蔽。

**当前是否出错：否。** 经核查，`router = APIRouter(...)` 在第 12 行执行，早于第 47 行的重新绑定，因此模块级 `Depends(get_current_user)` 目前解析到的是**正确的导入版本**。但这依赖执行顺序，是一处静默陷阱——本版恰好要在该文件顶部添加 `dependencies=[Depends(get_current_user)]`。

**处理**：将局部处理器重命名为 `read_current_user`。同时排查其余模块是否存在同类遮蔽。

---

## 七、验收标准

### 7.1 认证

- [ ] 登出后，原 token 再调任何接口返回 401
- [ ] 登出接口本身需要登录才能调用
- [ ] JWT 密钥从 `.env` 读取，源码中无硬编码密钥
- [ ] `.env.example` 已更新

### 7.2 授权

- [ ] 未带 token 调任意受保护接口 → 401
- [ ] operator 调用系统管理接口 → `{"code": 403}`
- [ ] admin 调用任意接口 → 成功
- [ ] operator 调用业务模块接口 → 成功
- [ ] **76 个接口全部完成挂载，无遗漏**（白名单中的 2 个除外，且这 2 个显式标注为"仅登录"）
- [ ] 用户被移除某角色后，其对应权限立即失效

### 7.3 前端

- [ ] operator 登录后侧边栏不含「系统设置」分组
- [ ] operator 手动访问 `/system/users` → 显示 403 提示，**不跳转登录页**
- [ ] operator 在 Agent 页面能看到并使用「新建」「删除」
- [ ] 前端调用无权限接口时，页面提示"无权限"，**不跳转登录页**
- [ ] 刷新页面后权限状态正确恢复，且不出现菜单闪烁
- [ ] Mock 模式（`VITE_USE_MOCK=true`）下门控逻辑同样生效

### 7.4 自动化测试

**测试基础设施（当前缺失，需先补齐）**：

- [ ] 新增 `test/conftest.py`：提供异步 DB fixture（独立测试库，不污染 `chenguang.db`）、`httpx.AsyncClient` app fixture、已登录用户的 token fixture
- [ ] 确认并补充测试依赖：`pytest`、`pytest-asyncio`、`httpx`（当前 `requirements.txt` 未声明）

**测试用例**：

- [ ] 未登录访问受保护接口 → 401
- [ ] 已登录但无权限 → 业务码 403
- [ ] 已登录且有权限 → 200
- [ ] 白名单接口（`/users/me`、`/auth/logout`）仅要求登录即可访问
- [ ] 登出后原 token 失效 → 401
- [ ] `admin` / `operator` 两个角色的权限集合符合预期（admin 45 个、operator 32 个）
- [ ] 测试可独立运行，不依赖手工准备数据

---

## 八、影响面

| 层 | 文件 | 变更 |
|---|---|---|
| 后端核心 | `src/core/permissions.py` | **新增**：`require_permission` / `get_permission_codes` / `has_permission` |
| 后端核心 | `src/core/deps.py` | 修改：`get_current_user` 增加 Redis 黑名单校验 |
| 后端核心 | `src/core/config.py` | 修改：新增 JWT 配置项 |
| 后端核心 | `src/core/exceptions.py` | 修改：新增 403 错误码常量 |
| 后端工具 | `src/utils/jwt_utils.py` | 修改：密钥改从配置读取；payload 增加 `jti` |
| 后端模块 | `src/modules/*/api.py`（9 个业务/管理模块） | 修改：挂 router 级登录依赖 + 接口级权限码 |
| 后端模块 | `src/modules/user/api.py` | 修改：**重命名局部 `get_current_user`** + 挂权限码 |
| 后端模块 | `src/modules/auth/api.py` | 修改：新增 `POST /logout` |
| 后端模块 | `src/modules/user/schema.py` | 修改：`UserWithRolesRead` 增加 `permissions` |
| 种子数据 | `init_data.py` | 修改：45 个权限码 + 两角色授权逻辑 |
| 数据库 | `chenguang.db` | **删除重建** |
| 前端 | `app/src/services/api/client.ts` | 修改：403 分支处理 |
| 前端 | `app/src/services/api/auth.ts` | 修改：`logout` 调用后端接口 |
| 前端 | `app/src/services/api/system.ts` | 修改：`/users/me` 返回类型增加 `permissions` |
| 前端 | `app/src/services/mock/*` | 修改：mock 用户对象补充 `permissions` |
| 前端 | `app/src/contexts/PermissionContext.tsx` | **新增**：权限状态管理 |
| 前端 | `app/src/hooks/usePermission.ts` | **新增**：权限判定 Hook |
| 前端 | `app/src/layouts/DashboardLayout.tsx` | 修改：菜单按权限渲染 |
| 前端 | 各业务页面 + `App.tsx` | 修改：按钮门控 + 路由门控 |
| 测试 | `test/conftest.py` | **新增**：测试基础设施 |
| 测试 | `test/test_authorization.py` | **新增**：授权路径测试 |

---

## 九、智能助手模块（本版不实现，规划至 V3）

### 9.1 范围界定

**已决策：「智能助手」不在 V2 实现，规划至 V3 版本。** 本版仅记录边界与待定问题，V3 立项时另行 brainstorm。

### 9.2 与 RBAC 的依赖关系

智能助手预计会**消费** RBAC 的产出：

- 助手需要知道"当前用户是谁" → 复用 `get_current_user`
- 助手的行为可能受权限约束（如"只有 admin 能让助手改配置"） → 复用 `require_permission`
- 助手的对话可能需按用户隔离 → 依赖用户身份

**因此先做 RBAC 是正确顺序**，RBAC 是智能助手的前置依赖。

### 9.3 待定问题（留待专项 brainstorm）

1. 智能助手的载体是什么？对话式页面 / 侧边浮窗 / 嵌入各模块的上下文助手？
2. 它能做哪些操作？只回答，还是能实际执行（建 Agent、改 Prompt）？
3. 它的"智能"来自哪个模型？复用平台已管理的模型，还是独立配置？
4. 是否需要多轮会话记忆？存储在哪？
5. 与既有「Agent 管理」模块的区别与复用关系？

**这些问题不阻塞本版交付。**

---

## 十、变更记录

| 日期 | 版本 | 变更 |
|---|---|---|
| 2026-12-17 | V2.0 | 基于 V1 新增 RBAC 模块需求（认证补全 + 授权实现）；智能助手列入范围外 |
| 2026-12-17 | V2.1 | 经设计评审修订：接口数 68→76 更正；补齐 45 个权限码完整清单；明确 operator 权限范围（业务全权、系统不可见）；新增种子数据删库重建方案；新增命名冲突修复项；明确本版不做权限缓存；补充白名单接口与测试基础设施要求 |
| 2026-12-17 | V2.2 | 确认「智能助手」规划至 V3 版本，V2 不实现 |
