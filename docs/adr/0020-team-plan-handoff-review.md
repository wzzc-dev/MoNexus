# ADR-0020：Team / Plan / Handoff / Review 领域模型

- 状态：Proposed（Phase 0 冻结候选；G0A 决策确认后冻结，G0B 通过后 Accepted）
- 日期：2026-12-01
- 依据：ADR-0004、0005、0006、0012、0014、0017；`packages/contracts/task.mbt`、`agent.mbt`、`bot_events.mbt`、`bots_rpc.mbt`；`services/host/tasks.mbt`、`agents.mbt`
- 关系：本 ADR 在现有 Bot/Chat/AgentSession、Task/Run/Decision/Evidence/Worktree 之上增加 Team 协作层。不改变 ADR-0017 的 Bot 身份、Chat 线程和 Agent 执行器边界，不把 Team 做成组织/HR/群聊。

## 1. 背景

V0.1/V0.2 已经有可执行的工作台：Bot 是长期身份，Chat 是用户可见线程，Agent 是执行器，Task/Run 是工作与执行，Worktree 隔离代码，Evidence 决定是否完成。缺的不是“更多聊天”，而是：

- 谁组成一个协作组；
- 谁提议工作计划，谁批准；
- 跨 Bot 的依赖如何结构化交接；
- 多个 Worker 的 diff、证据、预算和 Decision 如何在一个 Review 里看；
- 哪些动作会扩大权限、重复执行或静默超支。

本 ADR 的核心结论：

> **Team 是协作组，Plan 是不可变 DAG 提案，Handoff 是结构化交接，Review 是投影；所有可写动作落现有 Decision/Event/Task/Run，不新增第二套执行或审批权威。**

## 2. 硬不变量（T1–T12）

1. **T1 Team 成员只放 Bot**：Team 的成员表只允许 `bot_id`；Agent 在执行时由 Bot 的 AgentSession 分配，不进入 Team 成员表。
2. **T2 身份不改变**：加入/离开 Team 不改变 Bot 的身份、长期记忆、权限上限或 Chat 历史。
3. **T3 Lead 只能提议**：Lead Bot 只能创建 Plan 提案；Plan 必须由 owner 通过 Decision 批准，Lead 不能批准自己的 Plan。
4. **T4 Plan 不可变**：Plan 的任何节点、依赖、预算、验收或风险变化都产生新版本；旧版本保留并标记 `superseded`。
5. **T5 DAG 合法**：Plan 必须无环；每个节点必须有 assignee Bot、验收条件、证据要求、预算和风险级别；V0.3 只允许 finish-to-start 依赖。
6. **T6 跨 Bot 必须有 Handoff**：当依赖边的上游与下游 assignee 不同，必须有被下游接受的 Handoff；Handoff 未接受，下游不得从 `blocked` 进入 `ready`。
7. **T7 证据门**：Task 没有 `verified` Evidence，或 owner 没有通过 Decision `waived`，不得 done；Team 不得 done。
8. **T8 预算硬停**：Team/Task 预算超过上限必须停止并创建 Decision；不得静默超支、不得用新 Run 绕过。
9. **T9 权限取交集**：Team 的有效权限 = 成员 Bot 权限上限 ∩ Project 策略 ∩ 具体 Agent 配置 ∩ Task 风险策略；Lead/Plan/记忆/技能不能提权。
10. **T10 归档不删除**：Team、Plan、Handoff、Task、Run、Decision、Event 均保留历史；Team 只能 archive，事件 append-only，可回放。
11. **T11 不做多 Bot Chat**：V0.3 每个 Chat 仍只绑定一个 Bot；Team 时间线是只读投影，不能作为聊天参与者的替代。
12. **T12 高风险不自动批准**：Trigger、Lead、Worker、Plan 编译器和 Review 投影都不得自动批准高风险操作；必须回到 owner Decision。

## 3. 对象、ID 与所有权

| 对象 | 规范 ID | 所有者 | 作用 |
|---|---|---|---|
| Team | `tm_<ULID>` | 主控 host | Goal、Project、Lead、Bot 成员、预算/策略 |
| TeamMember | `(team_id, bot_id)` | 主控 host | Bot 成员关系；没有独立可写 ID |
| Plan | `pln_<ULID>` | 主控 host | Lead 提出的版本化 DAG |
| PlanNode | 在 Plan 内 `n1..nN` | Plan | 一个 Task 模板及依赖 |
| Handoff | `hnd_<ULID>` | 主控 host | 两个 Task 之间的结构化交接 |
| Review | 无独立 ID | 派生 | Plan/Task/Run/Evidence/Handoff/Budget/Decision 的只读投影 |
| Task | `tsk_<ULID>` | 主控 host | 现有工作目标，增加 Team/Plan 关联 |
| Run | `run_<ULID>` | 主控 host | 现有执行尝试，预算预占绑定 |
| Decision | `dec_<ULID>` | 主控 host | 计划批准、Review、预算、风险审批 |
| Evidence | `evd_<ULID>` | 主控 host | verify/验收证据 |

**不新增** `Dispatch`、`ReviewRecord`、`TeamMessage` 等持久对象。Task + Run 仍表达派工；Review 不是表；时间线不是事件权威。

### 3.1 Team 字段

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string | `tm_<ULID>` |
| `org_id` | string | 固定 `org_local`（V0.3 单组织） |
| `project_id` | string | 必须是一个已注册 Project；V0.3 一个 Team 只绑定一个 Project |
| `name` | string | 展示名，≤80 字符；不是权限边界 |
| `goal` | string | 目标，≤4000 字符 |
| `lead_bot_id` | string | 必须是 active Bot 成员 |
| `member_bot_ids` | array | 唯一、均为 active Bot；由 `team_members` 支撑 |
| `budget` | object | 见 ADR-0021；Team 级预算上限 |
| `policy` | object | `max_workers`（默认 3–5，上限 8）、`max_tasks`（默认 20）、`max_plan_revisions`（默认 2）、`max_retries`（默认 2）、`merge_mode` |
| `status` | enum | `active` / `archived` |
| `created_at` / `updated_at` | string | RFC3339 UTC |

### 3.2 Plan 字段

| 字段 | 类型 | 说明 |
|---|---|---|
| `id` | string | `pln_<ULID>` |
| `team_id` | string | 所属 Team |
| `version` | int | 从 1 开始，Team 内单调递增 |
| `status` | enum | `proposed` / `approved` / `rejected` / `superseded` / `withdrawn` |
| `goal` | string | 本版目标 |
| `nodes` | array | 1..20 个 PlanNode，见下 |
| `edges` | array | `{from,to}`；只允许 finish-to-start；由 `depends_on` 规范化生成 |
| `budget` | object | 本版申请的 Team 预算；不得超过 Team 上限 |
| `risk` | enum | `low` / `medium` / `high`；高风险节点单独记录 |
| `hash` | string | canonical JSON 的 SHA-256；批准与 Review 都绑定此值 |
| `created_by_bot_id` | string | 必须是 Lead Bot |
| `approved_by` | string | owner；未批准为空 |
| `decision_id` | string | 关联的 `plan_approval` Decision |
| `supersedes` / `superseded_by` | string | 版本链，只允许相邻版本 |
| `created_at` / `approved_at` | string | UTC |

**PlanNode**：

| 字段 | 类型 | 说明 |
|---|---|---|
| `node_id` | string | `n1..nN`，Plan 内唯一 |
| `title` / `goal` | string | 工作目标；title ≤200，goal ≤4000 |
| `assignee_bot_id` | string | 必须是 Team 成员；Agent 执行时分配 |
| `depends_on` | array | 前置 node id，最多 8 个 |
| `acceptance` | array | 至少 1 条可执行验收条件 |
| `evidence_required` | array | 至少 1 条 verify/证据要求 |
| `risk` | enum | `low` / `medium` / `high` |
| `budget` | object | 本 Task/Run 的上限，见 ADR-0021 |
| `handoff_required` | bool | 跨 Bot 依赖时为 true；编译器会强制 |
| `task_id` | string | 批准物化后写入；提案阶段为空 |

### 3.3 Handoff 字段

| 字段 | 类型 | 必填 | 说明 |
|---|---|---|---|
| `id` | string | 是 | `hnd_<ULID>` |
| `team_id` / `plan_id` | string | 是 | 作用域 |
| `from_task_id` / `to_task_id` | string | 是 | 必须是一条跨 Bot 依赖边 |
| `from_bot_id` / `to_bot_id` | string | 是 | 由 Task 的 assignee 派生；不可与 Task 不一致 |
| `status` | enum | 是 | `draft` / `submitted` / `accepted` / `rejected` / `superseded` |
| `summary` | string | 是 | 1..8000 字符；说明做了什么、为什么、边界 |
| `artifact_refs` | array | 条件 | 有代码/文件变更时至少 1 个 Artifact；可含 commit ref |
| `commit_ref` | object? | 条件 | `{repo, branch, sha}`；代码 Task 必填 |
| `decision_refs` | array | 是（可空） | 相关 Decision ID；无则显式空数组 |
| `constraints` | array | 是（可空） | 下游必须遵守的边界，≤20 条 |
| `open_questions` | array | 是（可空） | 每项 `{text, blocking}`；blocking=true 时下游不得 ready |
| `verification` | object | 是 | `{status: unverified|verified|failed|waived, evidence_ids, commands, verified_at}` |
| `submitted_at` / `accepted_at` / `rejected_at` | string | 否 | UTC |
| `accepted_by` / `rejected_by` | string | 否 | 下游 assignee Bot 或 owner |
| `reject_reason` | string | 条件 | rejection 必填，≤2000 字符 |
| `hash` | string | 是 | canonical JSON SHA-256，防止提交后静默修改 |

**Handoff 不是 Artifact**：Artifact 只承载文件/日志；Handoff 承载上下文和可验证承诺。聊天消息不能替代 Handoff。若 source Task 没有产生变更，`artifact_refs` 可为空，但仍必须有 summary 与 verification。

## 4. 状态机

### 4.1 Team

```text
(create) -> active -> archived
```

- 没有 `deleted`；归档后只读，不能再创建 Plan/Task/Run。
- 归档前必须没有 active Task/Run，或由 owner 明确 cancel；不能级联删除证据。

### 4.2 Plan

```text
proposed -> approved -> superseded
    |           |
    |           +-> withdrawn (仅提案人/owner，未物化)
    +-> rejected
    +-> withdrawn
```

- `proposed` 可以由 Lead 提出；owner 通过 `plan_approval` Decision 批准或拒绝。
- `approved` 之后不可修改；新版本必须 `proposed`，批准后旧版本 `superseded`。
- `rejected`/`withdrawn` 的 Plan 永不物化 Task。
- 非法 Plan 不进入状态机，直接整体拒绝，不部分落库。

### 4.3 Handoff

```text
draft -> submitted -> accepted
             |          |
             |          +-> superseded
             +-> rejected -> superseded (new version only)
```

- `submitted` 后不可修改；修正必须新 `hnd_` 版本，旧记录标记 `superseded`。
- 只有 `accepted` 才满足跨 Bot 依赖；`rejected` 不满足。
- 超时、blocking open question 或 verification 非 verified 都不得 `accepted`。

### 4.4 Task/Run

沿用现有 `task.mbt` 状态机。Team 只增加关联字段，不新增 Task 状态：

- Plan 批准物化时 Task 从无到 `planned`；
- 调度器在所有依赖 + Handoff 满足后转为 `ready`；
- Task done 必须由现有 Evidence 门（或 owner `waived` Decision）放行；
- `unverifiable` Run 不自动重试，必须 owner Decision；
- `lost` 的自动重试上限仍为 1 次。

## 5. 批准、权限与作用域

### 5.1 谁能做什么

| 动作 | 允许主体 | 约束 |
|---|---|---|
| 创建/归档 Team | owner（或 owner 明确授权的本地 RPC 调用者） | 成员必须 active Bot；Project 必须存在 |
| 修改 Team 成员/策略 | owner | 不能改变 Bot 身份/权限上限 |
| 提出 Plan | Team Lead Bot；owner 可代为发起 | 只能提出，不能批准 |
| 批准/拒绝 Plan | owner | 通过 `plan_approval` Decision；Lead 不能自批 |
| 物化 Task DAG | host 在 Plan 批准事务中 | 必须全量成功或全量回滚 |
| 提交 Handoff | source Task 的 assignee Bot | 必须有来源 Run/Evidence |
| 接受/拒绝 Handoff | 下游 Task 的 assignee Bot 或 owner | 不得由 source Bot 自接；拒绝必须有原因 |
| Review 决策 | owner | 通过 `review` Decision 的 `approve` / `request_changes` / `reject` |
| 高风险命令/环境/凭据 | owner | 仍走现有 policy Decision；Plan/Team 不能豁免 |
| 取消 Task/Run | owner；有权限的 Bot 只能取消自己作用域 | 不能取消别的 Bot 的 Run 后假装完成 |

### 5.2 有效权限

```text
effective =
  Bot.permission_limit
  ∩ Project.policy
  ∩ Agent.runtime_binding
  ∩ Task.risk_policy
  ∩ Team.policy
```

Plan 只能缩小授权，不能扩大授权。Lead 不能：

- 批准自己的 Plan；
- 给某个 Bot 提升权限；
- 覆盖 Project membership；
- 自动批准高风险命令；
- 让 Trigger 绕过 owner Decision。

### 5.3 Decision 绑定

- `plan_approval` Decision 绑定 `plan_id`、`plan_hash`、`team_id`；回答只能落到该版本。
- `review` Decision 绑定 `team_id`、`plan_id`、`review_hash`、当前 Task/Evidence 快照。
- `budget` Decision 绑定 Team/Task/Run 和已超出的维度。
- Decision 不可转移到新 Plan/Task/Run；新版本必须新 Decision。
- Decision 过期或回答非法 option 不改变状态；过期事件可重放。

## 6. Plan 编译器与物化

### 6.1 校验（全部通过才接受）

1. Team 存在且 `active`；Project 存在；Lead/成员都是 active Bot。
2. 节点数 1..20；node id 唯一；每个节点都有 title、assignee、至少一条 acceptance、至少一条 evidence。
3. 依赖只引用存在的节点；无自环、无环；只允许 finish-to-start。
4. 跨 Bot 依赖有 `handoff_required=true`；不能靠聊天代替。
5. 每个节点预算非负且不超过 Team 预算；所有节点预算之和不超过 Team 预算。
6. 风险级别合法；高风险节点必须标记，不能由 Plan 自动批准。
7. Plan 版本合法：前一版必须 `approved` 或 `rejected/superseded`；修订次数不超过 `max_plan_revisions`。
8. canonical JSON 可重算 `hash`；Plan 的 `created_by_bot_id` 是 Lead。

任一失败返回 `invalid_plan`，错误列表包含 `node_id`、字段和原因；不写任何 Task、Event 或投影。

### 6.2 批准后物化

在同一个 SQLite 事务中：

1. 将 Plan 从 `proposed` 改为 `approved`；
2. 创建每个节点对应的 Task（`planned`），写入 Team/Plan/node/assignee/acceptance/evidence/budget 字段；
3. 写入依赖边和 Handoff 要求；
4. 将旧批准 Plan 标记 `superseded`（若有）；
5. 写入 `plan.approved`、`task.plan.materialized` 和 Task 创建事件；
6. 提交后 scheduler 才可把满足条件的 Task 转为 `ready`。

任何一步失败整体回滚；不允许“Plan 批准了但只生成一半 Task”。

### 6.3 重规划

- Lead 可以提出新版本；owner 批准后旧版本 `superseded`。
- 未完成的旧 Task 不会被静默杀死：新 Plan 必须显式声明 `cancel` / `keep` / `rebase` 动作，否则 Plan 编译器拒绝。
- 运行中的 Task 保持原 Run，直到现有状态机结算；新 Plan 不得复用旧 Run 的审批或证据。
- 超过 2 次修订必须 owner 介入，不能继续自动提议。

## 7. Handoff 阻断与验收

### 7.1 何时需要 Handoff

- 依赖边 `from node` 与 `to node` 的 assignee Bot 不同：必须 Handoff。
- 同一 Bot 的连续依赖：可以只依赖 Task 完成 + Evidence，不必强制 Handoff。
- 任何跨 Project/远端 Worktree 的代码交接都视为跨 Bot 依赖，必须 Handoff。

### 7.2 下游 ready 条件

```text
source Task done
AND source Run/Evidence 可读
AND Handoff.status == accepted
AND Handoff.verification.status in {verified, waived}
AND 不存在 blocking open question
AND 下游 Task 的预算/容量已预占
```

缺任何一项，下游保持 `blocked`，并在 Review/Inbox 显示具体缺失字段。不能把“已发消息”当“已交接”。

### 7.3 Handoff 内容边界

- `summary`、`constraints`、`open_questions` 经过 redaction；不得含 secret/token/私钥。
- `artifact_refs` 必须是当前 Team/Project/Run 可读的 Artifact；坏引用整体拒绝。
- `commit_ref` 的 sha 必须存在于来源 Worktree 的可读 ref；合并前不可变。
- 大文件只放 Artifact，不把全文塞进 Handoff；Handoff 总大小默认 ≤32 KiB。
- 下游 reject 必须有 reason；reason 也进入事件，供 owner 决定重派或换 Bot。

## 8. Review 投影

### 8.1 定义

Review 没有 `review` 表、没有 `rvw_` ID、没有独立生命周期。`review.get` 在读取时组合：

- 当前 Plan 版本与 hash；
- DAG 与各 Task 状态；
- 每个 Run 的 diff、log、Artifact 和 stop_reason；
- 每个 Task 的 Evidence（verified/failed/waived）；
- Handoff 链（accepted/rejected/blocking questions）；
- Budget 的 reserved/consumed/remaining；
- 相关 Decision（pending/answered/expired）；
- 当前 risk/blocker 摘要。

### 8.2 读模型字段

```json
{
  "team_id": "tm_...",
  "plan_id": "pln_...",
  "plan_version": 1,
  "plan_hash": "sha256:...",
  "review_hash": "sha256:...",
  "generated_at": "RFC3339",
  "state": "not_ready|ready|changes_requested|approved|blocked",
  "sections": {"plan":{}, "dag":{}, "workers":[], "evidence":[], "handoffs":[], "budget":{}, "decisions":[]},
  "blockers": [],
  "review_decision_id": "dec_...",
  "stale": false
}
```

- `review_hash` 由当前快照 canonical hash 派生；UI 只能把它当“查看的是哪一版”。
- 允许短期缓存；缓存不得成为可写权威；事件/重连后必须可重建。
- `stale=true` 只表示读取快照落后于事件游标，不得自动批准或拒绝。

### 8.3 Review 动作

| 动作 | 实际写入 |
|---|---|
| Approve done | `decision.respond` on `review` Decision option `approve` |
| Request changes | `decision.respond` option `request_changes` + 文本；创建/更新 follow-up Task 或 Decision |
| Reject | `decision.respond` option `reject`；Task 不得 done |
| Ask Bot | `chat.send`（现有）；不创建 Review 对象 |
| Open Task Chat | `chat.get` / `chat.create`（现有/已定义） |

Review 投影不能直接改 Task/Run/Plan；所有变更必须回到 Decision/Event，并保留审计。

## 9. 事件

所有事件写同一 `events` 表，使用全局 seq、稳定 idempotency key、UTC 时间。新增事件：

| 事件 | 触发 |
|---|---|
| `team.created` / `team.updated` / `team.archived` | Team 生命周期 |
| `team.member.added` / `team.member.removed` | Bot 成员关系 |
| `plan.proposed` | Lead 提出 Plan + Decision |
| `plan.approved` / `plan.rejected` / `plan.superseded` | owner Decision / 新版本 |
| `task.plan.materialized` | Plan 批准后物化 Task DAG |
| `handoff.submitted` / `handoff.accepted` / `handoff.rejected` / `handoff.superseded` | Handoff 生命周期 |
| `review.requested` / `review.decided` | Review Decision 的创建/回答 |
| `budget.reserved` / `budget.reconciled` / `budget.exceeded` | ADR-0021 预算 |

事件 payload 必须包含 `team_id`、`plan_id`（适用时）、对象 id、actor、hash/版本、Decision id（适用时）和不含 secret 的摘要。Task/Run/Evidence 使用现有 `task.*`/`run.*`/`artifact.*` 事件，不重复写新事件。

## 10. RPC 契约

新增/扩展（所有新增 RPC 必须有 contract test + handler test）：

| RPC | 输入 | 输出/错误 |
|---|---|---|
| `team.create` | `name, goal, project_id, lead_bot_id, member_bot_ids, budget, policy` | `{team}`；非法 Bot/Project `invalid` |
| `team.get` / `team.list` | `team_id` / 过滤+游标 | Team + 成员摘要；不存在 `not_found` |
| `team.update` | `team_id, expected_version, patch` | 成员/预算/策略变更；owner only |
| `team.archive` | `team_id` | 归档；active Task/Run 冲突 |
| `plan.propose` | `team_id, goal, nodes, edges, budget, risk, expected_team_version` | `{plan, decision}`；整体校验失败 `invalid_plan` |
| `plan.get` / `plan.list` | `plan_id` / `team_id, version` | 不可变 Plan；版本链 |
| `plan.withdraw` | `plan_id, expected_hash` | 未物化提案撤回；已批准返回 `conflict` |
| `handoff.submit` | `from_task_id, to_task_id, summary, artifacts, commit_ref, decisions, constraints, open_questions, verification` | `{handoff}`；坏引用/secret `invalid` |
| `handoff.get` / `handoff.list` | `handoff_id` / `task_id` | Handoff 记录 |
| `handoff.accept` | `handoff_id, expected_hash` | 下游 assignee/owner；blocking question 缺失 `conflict` |
| `handoff.reject` | `handoff_id, reason` | 下游 assignee/owner；reason 必填 |
| `review.get` | `team_id, plan_id?, cursor?` | 只读投影；无持久化副作用 |
| `review.request` | `team_id, plan_id` | 幂等创建 `review` Decision；仅当所有证据满足/或 owner 调用 |

**Decision RPC**：沿用 `decision.list` / `decision.respond`。新增 Decision kinds：

- `plan_approval`：options `approve` / `request_changes` / `reject`；
- `review`：options `approve` / `request_changes` / `reject`；
- `budget`：options `top_up` / `terminate` / `fail`（由 ADR-0021 细化）。

**不新增** `review.create/update/delete`、`dispatch.create`、`team.message`。`review.get` 只读；Review 动作只走 `decision.respond`。

## 11. 存储与迁移契约

### 11.1 表

- `teams`：Team 记录；`status=archived` 不删除。
- `team_members`：`(team_id, bot_id, state, added_at, removed_at)`；唯一 active 关系。
- `team_plans`：Plan 记录，`nodes_json`/`edges_json` 存 canonical DAG；`hash` 唯一（team_id, version）。
- `handoffs`：Handoff 记录；`UNIQUE(from_task_id,to_task_id,version)`，`status` 可索引。
- 扩展 `tasks`：`team_id`、`plan_id`、`plan_node_id`、`assignee_bot_id`、`depends_on_json`、`acceptance_json`、`evidence_required_json`、`handoff_required`、`risk`、`budget_json`。
- 扩展 `runs`：`team_id`、`plan_id`、`plan_node_id`、`budget_reservation_id`（可选，便于预算回收）。

不新增 `reviews`、`team_messages`、`dispatch` 表。旧 Task/Run 记录在字段为空时 JSON 字节保持兼容。

### 11.2 版本/迁移

- `packages/machines/store.mbt::SCHEMA_VERSION` 升至 2（如果实现时当前值仍为 1）。
- 迁移只加表和 nullable 列；旧库按 `meta.schema_version` 幂等升级；比当前构建更新的库拒绝启动。
- 回滚测试：删除新表/字段后旧投影可读；不破坏已有 Task/Run/Decision/Evidence/Artifact。
- 事件重放测试：只靠 `events` 能重建 Team/Plan/Handoff/Task 投影，重复事件不产生重复对象。

### 11.3 Contract delta

1. `packages/contracts/team.mbt`、`team_events.mbt`、`team_rpc.mbt` 新增记录/枚举/错误。
2. `task.mbt` 扩展 Task/Run 可选字段和新增 stop_reason（见 ADR-0021）。
3. `agent.mbt` 新增 Decision kind/options；不得复用互不兼容的旧 kind。
4. `bots_rpc.mbt` 不新增 Team RPC；Team RPC 单独注册，避免 Bot 身份被 Team 权限污染。
5. 每个新增 RPC 注册 contract test、handler test、错误码和幂等测试。

## 12. 安全与 redaction

- Team goal、Plan node、Handoff、Review 投影、事件 payload、日志和 Artifact 全部走现有 `redact_secrets`/敏感字段扫描。
- Handoff 不接受 secret/token/credential；检测到即整体拒绝并写 `handoff.rejected`（reason=`secret_detected`），原文不入库。
- Artifact 仍走现有路径和大小上限；Handoff 只引用 Artifact，不复制大对象。
- 远端执行由现有 A1 策略/Decision 绑定；Team 不能把高风险步骤搬到不受控节点。
- Review 只读投影不得把未授权 Bot 的 transcript、credential 或跨 Project 内容拼进来。

## 13. 非目标与未决项

**V0.3 非目标**：组织架构/HR/绩效/薪酬、复杂审批流、群聊、嵌套 Team、动态“招聘 Bot”、自适应自动拆解、Review 持久对象、第二套事件/调度/审批系统、插件市场、Mobile、完整 IDE。

G0A 决策（owner 2026-12-01 已确认 1–7）：

1. ✅ 版本标签：V0.3 Team Lite；
2. ✅ Team 成员只放 Bot、Agent 执行时分配；
3. ✅ Handoff 作为 `hnd_` 一等对象；
4. ✅ Review 只做投影；
5. ✅ V0.3 不开放多 Bot Chat；
6. ✅ V0.3 不做自适应拆解；
7. ✅ 本地 Team Lite 先于远端 beta。

仍未决：ADR-0021 §9.2 的 8–9（预算三维度、`merge_conflict` 停机）。
