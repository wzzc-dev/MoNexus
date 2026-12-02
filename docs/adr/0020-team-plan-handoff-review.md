# ADR-0020：Team / Plan / Handoff / Review 领域模型

- 状态：Accepted（2026-12-02；G0A 决策 1–9 已确认，S1–S4c 已实现并合并。S4c 补齐两个严格边界：host SIGKILL/重启后的 literal `unverifiable`，以及 A1 paired runtime 上的真实 Team Task；Gate 0B 通过，Gate 0 成立）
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
| `acceptance` | array | 至少 1 条非空白、可执行验收条件；空白项整体拒绝 |
| `evidence_required` | array | 至少 1 条非空白 verify/证据要求；空白项整体拒绝 |
| `verify` | array | 可选，0..8 条非空白 verify 命令；空/缺省表示继承 `project.verify`。S4a 新增，见 §11.4.7 |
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
    +-> rejected
    +-> withdrawn (仅提案人/owner，未物化)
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
2. 节点数 1..20；node id 唯一；每个节点都有 title、assignee、至少一条非空白 acceptance、至少一条非空白 evidence。
3. 依赖只引用存在的节点；无自环、无环；只允许 finish-to-start。
4. 跨 Bot 依赖有 `handoff_required=true`；不能靠聊天代替。
5. 每个节点预算非负且不超过 Team 预算；所有节点预算之和不超过 Team 预算。
6. 风险级别合法；高风险节点必须标记，不能由 Plan 自动批准。
7. Plan 版本合法：前一版必须 `approved`、`rejected`、`superseded` 或 `withdrawn`；修订次数不超过 `max_plan_revisions`。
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
- `artifact_refs` 必须是当前 Team/Project 且属于来源 Task 的 Run 所产出的 Artifact；`verification.evidence_ids` 必须属于来源 Task 的 Run；坏引用整体拒绝。
- `decision_refs` 必须是同 Team/Plan 的 Decision；若带 `run_id` 或 `plan_node_id`，必须落在来源 Task 的 Run/节点上；未知或越界 Decision 整体拒绝。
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
  "sections": {"plan":{}, "dag":{}, "workers":[], "evidence":[], "artifacts":[], "worktrees":[], "handoffs":[], "budget":{}, "decisions":[], "runs":[{"run":{}, "diff":""}]},
  "blockers": [],
  "review_decision_id": "dec_...",
  "stale": false
}
```

- `review_hash` 由当前 Plan/Task/Run/Handoff/非 Review Decision + host-owned Evidence/Artifact/Worktree/Budget 快照的 canonical hash 派生；UI 只能把它当“查看的是哪一版”。
- `review_hash` 排除 `kind=review` 的 Decision，避免 `review.request` 创建 Decision 后立即改变自身 hash；Review Decision 仍出现在 `sections.decisions` 和顶层 `decisions`，供 UI 展示。
- 允许短期缓存；缓存不得成为可写权威；事件/重连后必须可重建。
- `stale=true` 表示当前快照的 `review_hash` 与 pending Review Decision 绑定的 hash 不一致（例如新 Evidence/Artifact/Worktree/Budget 已到达）；不得自动批准或拒绝。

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
| `plan.approved` / `plan.rejected` / `plan.superseded` / `plan.withdrawn` | owner Decision / 新版本 / 提案人撤回 |
| `task.plan.materialized` | Plan 批准后物化 Task DAG |
| `handoff.submitted` / `handoff.accepted` / `handoff.rejected` / `handoff.superseded` | Handoff 生命周期 |
| `review.requested` / `review.decided` | Review Decision 的创建/回答 |
| `budget.reserved` / `budget.reconciled` / `budget.released` / `budget.warning` / `budget.exceeded` | ADR-0021 预算 |
| `team.schedule.ready` / `team.schedule.blocked` | DAG ready/blocked |
| `team.merge.completed` / `team.merge.conflict` | 宿主合并队列完成/冲突 |
| `task.dead_lettered` | 重试耗尽后的只读投影 |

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

**本地信任边界（S2）**：`monexus-host` 只绑定 `127.0.0.1`，当前 RPC 调用者即 owner 本机进程，因此 handler 内不另行解析调用者身份；`team.update`、`plan.withdraw`、`handoff.accept/reject` 的 owner-only/assignee 约束由本地调用面保证，`accepted_by`/`rejected_by` 等字段是审计标签，不是认证凭据。A1 远端、A3 Trigger/Webhook 或任何非本地调用面不得直接复用这些 Team RPC（包括只读的 `team.run.status`/`budget.get`/`review.get`）；若未来暴露，必须先有认证/授权层、调用者身份绑定和负向测试。

**Decision RPC**：沿用 `decision.list` / `decision.respond`。新增 Decision kinds：

- `plan_approval`：options `approve` / `request_changes` / `reject`；撤回是独立 `plan.withdraw` RPC，不是 Decision option；
- `review`：options `approve` / `request_changes` / `reject`；
- `budget`：options `top_up` / `cancel`；
- `merge_conflict`：options `retry` / `cancel`；`retry` 只能由 `team.merge.retry` 消费。

**不新增** `review.create/update/delete`、`dispatch.create`、`team.message`。`review.get` 只读；Review 动作只走 `decision.respond`。

## 11. 存储与迁移契约

### 11.1 表

- `teams`：Team 记录；`status=archived` 不删除。
- `team_members`：`(team_id, bot_id, state, added_at, removed_at)`；唯一 active 关系。
- `team_plans`：`id/team_id/version/status/hash` 为投影列，`record_json` 存含 nodes/edges 的 canonical Plan；`UNIQUE(team_id,version)`。
- `handoffs`：`id/team_id/plan_id/from_task_id/to_task_id/status/version` 为投影列，`record_json` 存完整 Handoff；`UNIQUE(from_task_id,to_task_id,version)`，`status` 可索引。
- 扩展 `tasks`：`team_id`、`plan_id`、`plan_node_id`、`assignee_bot_id`、`depends_on_json`、`acceptance_json`、`evidence_required_json`、`handoff_required`、`risk`、`budget_json`。
- 扩展 `runs`：`team_id`、`plan_id`、`plan_node_id`、`budget_reservation_id`（可选，便于预算回收）。

不新增 `reviews`、`team_messages`、`dispatch` 表。旧 Task/Run 记录在字段为空时 JSON 字节保持兼容。

S3a 新增的 `budget_reservations` 表见 §11.4.1；它同样只存一份 `record_json` 权威记录，其余列是查询投影。

### 11.2 版本/迁移

- `packages/machines/store.mbt::SCHEMA_VERSION` 按切片推进：S1 已把 Team/Plan/Handoff 主体从 1 升到 2；S3a 再升到 3（见 §11.4）。不能跳过中间版本，也不能让两个切片各自定义不同版本号。
- 迁移只加表和 nullable 列；旧库按 `meta.schema_version` 幂等升级；比当前构建更新的库拒绝启动。
- 回滚测试：删除新表/字段后旧投影可读；不破坏已有 Task/Run/Decision/Evidence/Artifact。
- 事件重放测试：只靠 `events` 能重建 Team/Plan/Handoff/Task 投影，重复事件不产生重复对象。

### 11.3 Contract delta

1. `packages/contracts/team.mbt`、`team_events.mbt`、`team_rpc.mbt` 新增记录/枚举/错误。
2. `task.mbt` 扩展 Task/Run 可选字段；失败分类用新增 `failure_kind`（ADR-0021 §4.1），复用现有 `stop_reason`，不新增 stop_reason。
3. `agent.mbt` 新增 Decision kind/options；不得复用互不兼容的旧 kind。
4. `bots_rpc.mbt` 不新增 Team RPC；Team RPC 单独注册，避免 Bot 身份被 Team 权限污染。
5. 每个新增 RPC 注册 contract test、handler test、错误码和幂等测试。

### 11.4 S3a 精确契约增量（v3 候选，待决策 8–9 确认）

S3a 只做 additive schema v3、纯契约/存储/RPC 和重规划校验，不实现 scheduler/budget。以下字段名、JSON key、DDL 与 RPC 形状是实现契约，不是示意；若 owner 对计划 §5.4 决策 8–9 的答案不同，先改本节再写代码。

#### 11.4.1 新表 `budget_reservations`

```sql
CREATE TABLE IF NOT EXISTS budget_reservations (
  id TEXT PRIMARY KEY,
  team_id TEXT NOT NULL,
  plan_id TEXT NOT NULL,
  plan_version INTEGER NOT NULL,
  plan_node_id TEXT NOT NULL,
  task_id TEXT NOT NULL,
  run_id TEXT NOT NULL,
  stable_key TEXT NOT NULL,
  status TEXT NOT NULL,
  cost_unknown INTEGER NOT NULL DEFAULT 0,
  settled_at TEXT NOT NULL DEFAULT '',
  record_json TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  UNIQUE(stable_key)
);
CREATE INDEX IF NOT EXISTS budget_reservations_team_status_idx
  ON budget_reservations(team_id,status);
CREATE INDEX IF NOT EXISTS budget_reservations_run_idx
  ON budget_reservations(run_id);
CREATE INDEX IF NOT EXISTS budget_reservations_task_idx
  ON budget_reservations(task_id);
```

`id` 使用 `brs_<ULID>`。`stable_key` 是 ADR-0021 §2.3 的稳定执行键；同一键只能有一条 reservation。`status` 只能是 `reserved`、`settled`、`released`；`release_reason` 只存在于 JSON，值为空、`expired` 或 `aborted`。

`record_json` 的 canonical 形状：

```json
{
  "id": "brs_...",
  "team_id": "tm_...",
  "plan_id": "pln_...",
  "plan_version": 1,
  "plan_node_id": "node_...",
  "task_id": "tsk_...",
  "run_id": "run_...",
  "stable_key": "team/tm_.../plan/pln_.../1/node/node_.../attempt/1",
  "reserved": {"wall_ms": 60000, "model_tokens": 10000, "cost_micros": 0},
  "actual": {"wall_ms": 0, "model_tokens": 0, "cost_micros": 0},
  "cost_unknown": false,
  "status": "reserved",
  "release_reason": "",
  "settled_at": "",
  "created_at": "RFC3339",
  "updated_at": "RFC3339"
}
```

`reserved`/`actual` 使用新的 `BudgetUsage`（三个 `Int64`，不含 `warning_percent`）；`reserved` 状态 `actual` 全为 0。结算时已知维度写实际值，未知维度写 reserved 的保守值并置 `cost_unknown=true`。

MoonBit 契约：

```moonbit
pub(all) struct BudgetUsage {
  wall_ms : Int64
  model_tokens : Int64
  cost_micros : Int64
}

pub(all) struct BudgetReservation {
  id : String
  team_id : String
  plan_id : String
  plan_version : Int
  plan_node_id : String
  task_id : String
  run_id : String
  stable_key : String
  reserved : BudgetUsage
  actual : BudgetUsage
  cost_unknown : Bool
  status : String
  release_reason : String
  settled_at : String
  created_at : String
  updated_at : String
}
```

#### 11.4.2 Task/Run additive 字段

Task 新增（全部可空/默认，旧记录不序列化）：

| 字段 | 类型 | 默认 | JSON key | 说明 |
|---|---|---|---|---|
| `plan_version` | `Int` | `0` | `plan_version` | 0 表示非 Team Task |
| `failure_kind` | `String` | `""` | `failure_kind` | ADR-0021 §4.1 的 11 个可落库值；空串表示未分类；`invalid_plan` 不进入 Run/Task，不写入该字段 |
| `dead_lettered` | `Bool` | `false` | `dead_lettered` | 重试耗尽的只读投影 |
| `budget_reserved` | `BudgetUsage` | 全 0 | `budget_reserved` | 当前预占聚合 |
| `budget_spent` | `BudgetUsage` | 全 0 | `budget_spent` | 已结算聚合 |

`attempt` 沿用现有 Run 字段，不新增第二份，也不在 Task 上复制；Task 的重试链由该 Task 的 Run `attempt` 投影。`budget` 仍是 cap，不混入 reserved/spent。

Run 新增：

| 字段 | 类型 | 默认 | JSON key | 说明 |
|---|---|---|---|---|
| `plan_version` | `Int` | `0` | `plan_version` | 与 Task 一致 |
| `fencing_token` | `String` | `""` | `fencing_token` | queue→running 时生成 |
| `cost_unknown` | `Bool` | `false` | `cost_unknown` | 结算时未知成本 |
| `settled_at` | `String` | `""` | `settled_at` | 结算时间 |

序列化规则：只有 `team_id != ""`（Task）或 `team_id != "" || budget_reservation_id != ""`（Run）时才进入 Team 字段块；块内新字段只在非默认值时写出。旧 Task/Run 不出现任何新 key，JSON 字节保持兼容。

`DecisionRecord` 同步新增两个 Team 作用域字段，避免节点级 Decision 只能绑定到 Team/Plan 而无法绑定精确版本或节点：

| 字段 | 类型 | 默认 | JSON key | 说明 |
|---|---|---|---|---|
| `plan_version` | `Int` | `0` | `plan_version` | 0 表示未绑定 Plan 版本；`merge_conflict` 等节点级 Decision 必须非 0 |
| `plan_node_id` | `String` | `""` | `plan_node_id` | 节点级 Decision 必须绑定 Plan node |

两字段只在 `team_id != ""` 的 Team 字段块内、且仅在非默认值时写出；旧 Decision 不出现新 key。`team.merge.retry` 要求 Decision 的 Team/Plan/版本/node 与请求完全一致。

DDL 增量：

```sql
ALTER TABLE tasks ADD COLUMN plan_version INTEGER NOT NULL DEFAULT 0;
ALTER TABLE tasks ADD COLUMN failure_kind TEXT NOT NULL DEFAULT '';
ALTER TABLE tasks ADD COLUMN dead_lettered INTEGER NOT NULL DEFAULT 0;
ALTER TABLE tasks ADD COLUMN budget_reserved_json TEXT NOT NULL DEFAULT '{}';
ALTER TABLE tasks ADD COLUMN budget_spent_json TEXT NOT NULL DEFAULT '{}';

ALTER TABLE runs ADD COLUMN plan_version INTEGER NOT NULL DEFAULT 0;
ALTER TABLE runs ADD COLUMN fencing_token TEXT NOT NULL DEFAULT '';
ALTER TABLE runs ADD COLUMN cost_unknown INTEGER NOT NULL DEFAULT 0;
ALTER TABLE runs ADD COLUMN settled_at TEXT NOT NULL DEFAULT '';
```

迁移沿用现有 `task_store.mbt` 的幂等模式：baseline 每次打开都重跑，重复列错误按已存在处理；不删除、不改写旧列。顺序固定为“先建表/加列，全部成功后才写 `meta.schema_version=3`”；任一步失败则本次 `open` 返回错误且不写新版本，重开可重试。S3a 不提供降级迁移；旧版本二进制打开 v3 库必须继续拒绝，S3a 只保证 v2→v3 向前迁移与旧数据保留。

#### 11.4.3 事件 payload

新增/补齐以下事件；所有 payload 必须含 `team_id`、`plan_id`、`plan_version`、`node_id`、`task_id`（适用时）和 RFC3339 时间，且不含 secret：

| 事件 | 必填 payload |
|---|---|
| `team.schedule.ready` | `run_id`、`ready_at`、`reason=dependencies_satisfied` |
| `team.schedule.blocked` | `reason`（`dependency_unmet`/`evidence_missing`/`handoff_missing`/`budget_unavailable`/`capacity_unavailable`/`decision_pending`）、`blocked_at` |
| `team.merge.completed` | `from_commit`、`integration_commit`、`merge_id`、`merged_at` |
| `team.merge.conflict` | `from_commit`、`integration_commit`、`conflict_files[]`、`decision_id`、`detected_at` |
| `budget.reserved` | `reservation_id`、`reserved`、`expires_at` |
| `budget.reconciled` | `reservation_id`、`actual`、`cost_unknown`、`released`、`settled_at` |
| `budget.released` | `reservation_id`、`reason`、`released`、`released_at` |
| `budget.warning` | `threshold_percent`、`cap`、`reserved`、`spent`、`remaining` |
| `budget.exceeded` | `cap`、`reserved`、`spent`、`actual`、`decision_id` |
| `task.dead_lettered` | `failure_kind`、`attempt` |

`team.schedule.ready` 与 `team.merge.completed` 目前未注册，S3a 在 `packages/contracts/team_events.mbt` 补齐；其余事件已在 S1 注册。

#### 11.4.4 RPC 形状

三个 RPC 均沿用现有 `{ok,result}` / 错误模型。读 RPC 不得 append 事件，不得改投影。

`team.run.status`：

```json
// params
{"team_id":"tm_...","plan_id":"pln_...","plan_version":1}
// result
{
  "team_id":"tm_...",
  "plan":{"plan_id":"pln_...","plan_version":1,"status":"approved","hash":"sha256:..."},
  "dag":{"nodes":[{"node_id":"node_...","task_id":"tsk_...","status":"ready","assignee_bot_id":"bot_...","blocked_reason":""}],"edges":[{"from_node_id":"node_a","to_node_id":"node_b"}]},
  "ready":["tsk_..."],
  "running":["tsk_..."],
  "blocked":[{"task_id":"tsk_...","reason":"handoff_missing"}],
  "budget":{"cap":{"wall_ms":0,"model_tokens":0,"cost_micros":0},"reserved":{"wall_ms":0,"model_tokens":0,"cost_micros":0},"spent":{"wall_ms":0,"model_tokens":0,"cost_micros":0},"remaining":{"wall_ms":0,"model_tokens":0,"cost_micros":0},"warning_percent":80},
  "generated_at":"RFC3339"
}
```

`plan_id` 省略时取该 Team 最近 `approved` 版本；找不到返回 `not_found`。`plan_version` 与 `plan_id` 同时出现时必须匹配，否则 `invalid`。

`budget.get`：

```json
// params: team_id/plan_id/task_id/run_id 至少一个；作用域优先级 run > task > plan > team
{"team_id":"tm_...","run_id":"run_..."}
// result
{
  "scope":"run|task|plan|team",
  "scope_id":"run_...",
  "cap":{"wall_ms":0,"model_tokens":0,"cost_micros":0},
  "reserved":{"wall_ms":0,"model_tokens":0,"cost_micros":0},
  "spent":{"wall_ms":0,"model_tokens":0,"cost_micros":0},
  "remaining":{"wall_ms":0,"model_tokens":0,"cost_micros":0},
  "warning_percent":80,
  "reservations":[{"id":"brs_...","status":"reserved","reserved":{"wall_ms":60000,"model_tokens":10000,"cost_micros":0},"actual":{"wall_ms":0,"model_tokens":0,"cost_micros":0},"cost_unknown":false}]
}
```

多个作用域同时出现时必须互相匹配（例如 `run.task_id` 必须等于传入的 `task_id`，`task.plan_id` 必须等于传入的 `plan_id`），否则返回 `invalid`；不能静默选择其中一个。

`team.merge.retry`：

```json
// params
{"team_id":"tm_...","plan_id":"pln_...","plan_version":1,"node_id":"node_...","decision_id":"dec_..."}
// result
{"task_id":"tsk_...","merge_id":"mrg_...","state":"queued"}
```

要求：`decision_id` 必须是已回答的 `merge_conflict` Decision，option 为 `retry`，作用域 Team/Plan/版本/node 完全匹配；否则 `invalid` 或 `conflict`。`mrg_` 是 merge attempt 的 correlation id，不新增 merge 表；状态仍由 Task/Run/Event 投影。幂等键为 `merge-retry/<team_id>/<plan_id>/<plan_version>/<node_id>/<decision_id>`；重复调用返回同一 `merge_id`，不重复入队。

#### 11.4.5 重规划承载字段

`PlanRecord` 新增（仅在非空时序列化并进入 Plan hash）：

```moonbit
pub(all) struct ReplanDisposition {
  task_id : String
  action : String   // cancel | keep | rebase
  to_node_id : String
}

// PlanRecord additions
replan_from_plan_id : String
replan_from_version : Int
replan_dispositions : Array[ReplanDisposition]
```

JSON key 与字段同名：`replan_from_plan_id`、`replan_from_version`、`replan_dispositions`（数组元素为 `{task_id, action, to_node_id}`）；三者都为空/0/空数组时不写出。

三个字段为空时不进入 canonical hash，因此旧 Plan 的 `hash` 不变；一旦非空则全部进入 hash，批准后不可变。

- `cancel`：`to_node_id` 必须为空；批准时原子取消旧 Task 及其 active Run，不创建新 Task。
- `keep`：`to_node_id` 必须等于旧 `plan_node_id`；新节点的 assignee/acceptance/evidence/budget/depends_on 必须与旧节点一致；Task 身份和 Run 历史保留，只把 `plan_id`/`plan_version` 更新为新 Plan。
- `rebase`：`to_node_id` 必须是新 Plan 的节点，且该节点 `task_id` 为空或等于旧 Task id；Task 身份和 Run 历史保留，`plan_id`/`plan_version`/`plan_node_id` 更新为新节点。

校验规则：v1 的 `replan_from_plan_id`/`replan_from_version` 必须为空/0，`replan_dispositions` 必须为空；v2+ 的 `replan_from_plan_id`/`replan_from_version` 必须等于紧邻的上一版，且上一版必须 `approved`、`rejected`、`superseded` 或 `withdrawn`；上一版所有非终态 Task 必须恰好出现一次；不得出现其他 Task；`to_node_id` 不得被两个处置复用；`keep`/`rebase` 的目标节点不得已有不同 `task_id`，且必须为空或等于旧 Task id。任一失败返回 `invalid_plan`，零 Task/Plan/Event 写入。批准时先应用处置，再物化未承载的新节点，最后 supersede 旧 Plan。

#### 11.4.6 S3a contract test 清单（实现前先写测试）

- `packages/contracts/team_test.mbt`：
  - `BudgetUsage` / `BudgetReservation` JSON round-trip；`status` 只能是 `reserved`/`settled`/`released`，`release_reason` 只能是空/`expired`/`aborted`；`reserved` 状态要求 `actual` 全 0。
  - Task 新增字段 round-trip；`failure_kind` 接受 ADR-0021 §4.1 的 11 个可落库值且拒绝 `invalid_plan`；普通 Task 与普通 Run 的 JSON 不出现任何 S3a 新 key；既有 `Run.budget_reservation_id` 保持 round-trip。
  - `DecisionRecord.plan_version`/`plan_node_id` round-trip，且旧 Decision JSON 不出现新 key。
  - Replan：空处置不改变旧 Plan hash；版本链不匹配、遗漏/重复/无关 Task、`cancel` 带 `to_node_id`、`keep` 字段不一致、`rebase` 目标冲突全部整体拒绝。
  - `merge_conflict` Decision kind 与 `retry`/`cancel` options 可解析；`team.merge.retry` 的结果/错误形状在 contract 层可构造。
- `packages/machines/team_store_test.mbt`：
  - v2→v3 迁移保留旧 Team/Plan/Handoff/Task/Run，创建 `budget_reservations`，schema stamp 为 3；重复打开幂等。
  - 迁移失败不写 `schema_version=3`；v4 数据库仍被拒绝；不承诺降级迁移。
  - 同一 `stable_key` 只能有一条 reservation；reserve→settle/release 状态转换与按 run/task/team 查询正确。
- `services/host/teams_wbtest.mbt`：
  - `team.run.status` 只读、不 append 事件；省略 `plan_id` 取最近 approved；`plan_id`/`plan_version` 不匹配返回 `invalid`。
  - `budget.get` 作用域优先级 run > task > plan > team；跨作用域不一致返回 `invalid`。
  - `team.merge.retry` 只接受已回答的 `merge_conflict` Decision 的 `retry` option 且作用域完全匹配；重复调用返回同一 `merge_id`，不重复入队。

证据必须记录测试名、命令、退出码、迁移前后 schema 版本，以及涉及的 Team/Plan/Task/Run/Reservation/Decision id；只报“测试全绿”不算通过。

#### 11.4.7 S4a：PlanNode per-node verify（已实现，PR #62）

**问题**：S3 物化 Team Task 时一律使用 `project.verify`。场景 1 的“复现失败 → 修复通过”要求复现节点断言“失败已复现”（该断言应通过），修复节点再跑全套 CI；同一个 `project.verify` 无法同时满足两个阶段，会把复现阶段误送进 `waiting_approval`。这不是测试缺口，是 Plan 契约缺字段。

**字段**：`PlanNode.verify: string[]`

- 可选；缺省或空数组表示继承 `project.verify`。
- 最多 8 条；每条非空白、≤1000 字符；出现空白项或超过 8 条时整个 Plan 拒绝，错误码 `invalid_plan`，零落库。
- 只允许 verify 命令，不新增 node 级 `command`/shell 入口；执行仍走现有 Run verify 管道与 S3 bwrap confinement。
- `PlanNode::to_json` 仅在 `verify` 非空时输出该 key，保证旧 Plan JSON 字节不变。
- `plan_node_hash_payload` 仅在 `verify` 非空时加入该 key，保证旧 Plan 的存储 hash 仍可校验；非空 `verify` 参与 canonical hash。
- `plan_node_carry_is_unchanged` 增加 verify 相等判断：`keep` 不能悄悄换掉 verify。

**物化解析顺序**：

1. `node.verify` 非空 → `task.verify = node.verify`；
2. 否则 `project.verify` 非空 → `task.verify = project.verify`；
3. 两者都空 → 保持 S3 行为：写合成 `kind="manual"`、`passed=false` Evidence，Run 进入 `waiting_approval`/`verify_missing`，只能 owner `waive`/`fail`，不得静默 done。

**schema**：不升 schema 版本。Plan/PlanNode 以 `record_json` 存储，`Task.verify` 已存在；这是 additive JSON 字段。旧 Plan 解析为 `verify=[]`，旧物化路径不变。

**场景 1 映射**：

- `n1 reproduce`：`verify=["sh -c 'grep -q \"exec_raise is unbound\" ci.log && grep -q \"SqliteError has no method to_string\" ci.log'"]`；复现成功即通过。
- `n2 fix`：`verify=["moon test --target native packages/machines"]`；修复后必须 48/48 通过。
- `n3 verify`：同一 CI 命令，由 Reviewer Bot 在独立 Worktree 重跑；缺 Handoff 时保持 blocked，accept 后 ready。

**S4a contract/machine/host test 清单**：

- `packages/contracts/team_test.mbt`：verify round-trip；缺省解析为 `[]`；空白项、超 8 条、非字符串整体拒绝；verify 非空改变 canonical hash；verify 空不影响旧 Plan hash；`keep` 遇到 verify 变化整体拒绝。
- `packages/machines/team_store_test.mbt`：旧 Plan JSON（无 verify key）加载后 `verify=[]`，存储 hash 仍匹配；新 Plan 带 verify 原样 round-trip。
- `services/host/teams_wbtest.mbt`：批准后 `task.verify` 取 node verify；node verify 为空时回退 `project.verify`；两者都空时生成 manual Evidence 与 `verify_missing` Decision；非法 verify 提案零 Plan/Task/Decision 落库。
- `services/host/team_scheduler_wbtest.mbt`：per-node verify 的 Task 在 verify 失败时进入 `waiting_approval`，不会被下游当作 verified evidence。

#### 11.4.8 S4b：Handoff 引用所有权与 Review 投影（已合并 PR #63）

**Handoff 引用所有权**：`handoff.submit` 在 shape/secret 校验后、落库前执行 host-side 所有权检查：

- `artifact_refs` 必须属于来源 Task 的任一 Run；不能引用其他 Task/Team 的 Artifact。
- `verification.evidence_ids` 必须属于来源 Task 的任一 Run。
- `decision_refs` 必须存在且属于同一 Team/Plan；若 Decision 带 `run_id`，该 Run 必须属于来源 Task；若带 `plan_node_id`，必须等于来源 Task 的节点。
- 任一坏引用整体返回 `invalid`，不写 Handoff/Event；错误信息列出具体字段和引用，不把无关内容拼进错误。

**Review 投影**：`review.get` 仍不创建 `rvw_` 对象，只读组合并返回：

- 顶层：`team_id/plan_id/plan_version/plan_hash/review_hash/generated_at/state/sections/blockers/review_decision_id/stale`，以及 Plan/Task/Run/Handoff/Decision 的完整记录。
- `sections.plan`、`sections.dag{nodes,edges}`、`sections.workers`（Lead/Worker 的 idle/running/blocked 与 active Task）、`sections.evidence`、`sections.artifacts`、`sections.worktrees`、`sections.handoffs`、`sections.budget`、`sections.decisions`、`sections.runs[{run,diff}]`。
- `state` 取值：`not_ready`（仍有非终态 Task）、`ready`（全部终态且无失败/预算硬停）、`changes_requested`、`approved`、`blocked`；`blockers` 包含 blocked/waiting Task、dead_letter、budget_exceeded 与 pending Decision。
- `review.request` 与 `review.get` 使用同一 canonical snapshot helper；`review_hash` 排除 `kind=review` Decision，避免创建 Review Decision 本身改变 hash。若 pending Review Decision 绑定的 hash 与当前快照不同，`review.get` 返回 `stale=true`。

**S4b 回归测试**：

- `Handoff accept requires verification, hash and submitted status`：新增真实来源 Run/Evidence/Artifact/Decision fixture；坏 `artifact_refs`、`evidence_ids`、`decision_refs` 三项同时被拒，错误信息逐项出现。
- `Review is a read-only projection and review.request is idempotent`：断言 `review.get` 暴露 DAG/workers/evidence/artifacts/worktrees/runs/budget/blockers/state；`review.request` 的 hash 与 `review.get` 完全相同；创建 Review Decision 后再次读取不误报 stale；新 Evidence/Artifact/Worktree/Reservation 到达后 `stale=true`，且 sections 中对应计数为 1。
- `review hash binds the exact projection snapshot`：同一 snapshot 哈希稳定，带 snapshot 与 legacy durable-only 哈希不同，旧 `review_compute_hash` 形状保留。

**S4b 明确未做**：真实多 Bot 场景 1–5、Team UI（S5）和 ACP tool-call sandbox。它们仍是 G0B/Gate 0 的未完成项，不能用本节的 unit/whitebox 绿灯替代。

#### 11.4.9 S4c：真实多 Bot 运行证据

**已执行**：`docs/dogfood-team-lite-s4c.md` 记录场景 1/2/3 完整通过，场景 4 的 ACP error 与字面 `unverifiable` 两条真实失败路径，场景 5 的本地 Trigger pinned replay、Agent binding、高风险 permission Decision 与 A1 paired runtime Team Task 通过。运行中发现并修复 6 个阻塞缺陷：Team Task 启动状态、verify retry rollup、Trigger Agent binding、ACP prompt error 边界、worktree base/diff、registered local machine 判定；另有嵌套 `sh -c` 引号、bwrap MoonBit cache、run-id branch 冲突修复。全部有回归测试。

**两个严格边界已闭合**：

- literal `unverifiable`：host SIGKILL/重启后 Run `run_01M8TN12E45WWPDSYF0000004K` 为 `lost`/`unverifiable`，Task `tsk_01M8TN12DY5WWPDSYF0000004D` 为 `waiting_owner`/`unverifiable`，recovery Decision `dec_01M8TN1KXH5WWPDSYF00000006` 等待 owner；6 秒后仍只有 1 个 Run，无自动 retry。
- A1 paired runtime Team Task：Team `tm_01M8TPDZWV5WWPDSYF0000000F`、Plan `pln_01M8TPJ9PS5WWPDSYF0000000M`、Task `tsk_01M8TPJCY95WWPDSYF0000000R`；Run `run_01M8TPKDMR5WWPDSYF00000011` 在 runtime machine `mch_01M8TP8PSA5WWPDSYF00000009` 上 `succeeded`/`verified`；agent session `agt_01M8TPKDN05WWPDSYF0000001A` 的 `cwd=teamproj`；节点侧 `result.txt` 写入并由 Evidence `evd_01M8TPM2TE5WWPDSYF0000001W`（`passed=true`）验收。

**S4c 保留限制**：runtime workspace 仅支持 non-git 根；SSH Team 执行与 environment Team Run 继续 fail closed；ACP tool calls 不在 bwrap 内，仅 command/verify shell 受约束。Gate 0B 通过，Gate 0 成立。

## 12. 安全与 redaction

- Team goal、Plan node、Handoff、Review 投影、事件 payload、日志和 Artifact 全部走现有 `redact_secrets`/敏感字段扫描。
- Handoff 不接受 secret/token/credential；检测到即整体拒绝并写 `handoff.rejected`（reason=`secret_detected`），原文不入库。
- Artifact 仍走现有路径和大小上限；Handoff 只引用 Artifact，不复制大对象。
- 远端执行由现有 A1 策略/Decision 绑定；Team 不能把高风险步骤搬到不受控节点。
- Review 只读投影不得把未授权 Bot 的 transcript、credential 或跨 Project 内容拼进来。

## 13. 非目标与未决项

**V0.3 非目标**：组织架构/HR/绩效/薪酬、复杂审批流、群聊、嵌套 Team、动态“招聘 Bot”、自适应自动拆解、Review 持久对象、第二套事件/调度/审批系统、插件市场、Mobile、完整 IDE。

G0A 决策（owner 2026-12-01 已确认 1–9）：

1. ✅ 版本标签：V0.3 Team Lite；
2. ✅ Team 成员只放 Bot、Agent 执行时分配；
3. ✅ Handoff 作为 `hnd_` 一等对象；
4. ✅ Review 只做投影；
5. ✅ V0.3 不开放多 Bot Chat；
6. ✅ V0.3 不做自适应拆解；
7. ✅ 本地 Team Lite 先于远端 beta；
8. ✅ 预算维度为 `wall_ms`/`model_tokens`/`cost_micros`，成本未知时标 `cost_unknown`；
9. ✅ `merge_conflict` 停在 owner Decision，不做自动 ours/theirs。
