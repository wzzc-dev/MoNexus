# ADR-0021：Team 调度、预算、失败与 Worktree 集成

- 状态：Accepted（2026-12-02；G0A 决策已确认，S3/S4c 已实现调度、预算硬停、失败路径与 A1 paired runtime Team 执行。S4c 补齐 literal `unverifiable` 与运行时 Team Task 两个边界；Gate 0B 通过，Gate 0 成立。SSH 远程 Team 执行与 environment Team Run 仍 fail closed）
- 日期：2026-12-01
- 依据：ADR-0004、0006、0012、0014、0017、0020；`packages/contracts/task.mbt`、`trigger.mbt`；`services/host/tasks.mbt`、`recovery.mbt`、`triggers.mbt`
- 关系：本 ADR 定义 Team Lite 如何在现有 Task/Run、每机器容量、Worktree lease、policy/Decision、A1 远端 runtime 和 A3 Trigger 之上调度。**不新增第二套 scheduler、executor、approval queue 或 event store。**

## 1. 背景与范围

V0.2 已经具备 Team Lite 需要的执行基础设施：

- Task 状态机、`run.create` 幂等键、每机器 `max_parallel`；
- Run 的 `queued/running/verifying/succeeded/failed/lost/unverifiable` 语义；
- verify/Evidence 门与 `waive/retry/fail` Decision；
- Worktree 隔离和 lease；
- A1 paired remote runtime 与重连/对账；
- A3 Trigger 的事件/日程/webhook 幂等与限流。

缺的是 **Team 层的确定性调度**：DAG 何时 ready、预算如何预占/结算/硬停、失败如何分类、跨 Bot 代码如何进入集成分支、Trigger 如何安全触发已批准的 Plan。本 ADR 只补这一层，并把所有写操作落回现有权威对象。

核心约束：

1. 只有 **finish-to-start** DAG；V0.3 不支持 overlap、条件边或运行时改图。
2. 调度决策必须可从 Event 和 Task/Run 字段重建；没有独立的 scheduler 内存权威。
3. 预算在 Run 创建前预占；没有预占不得启动。
4. 失败分类决定是否重试；`unverifiable` 永不自动重试。
5. 跨 Bot 代码合并走宿主串行队列，Agent 不能自行 ours/theirs。
6. Trigger 只能创建 Task 或触发**已批准**的 Team Run，不能批准、加预算或绕过 policy。

## 2. 调度模型

### 2.1 ready 条件

下游 Task 从 `blocked` 进入 `ready` 必须同时满足：

1. 所有上游 Task `succeeded`；
2. 上游 Run 有可读 Evidence，且状态为 `verified` 或 owner `waived`；
3. 若上游/下游 assignee 不同，存在下游已 `accepted` 的 Handoff；
4. Handoff 没有阻塞性 open question；
5. 预算预占成功（见 §4）；
6. 有可用 Agent slot 与机器容量；
7. 没有未解决的 high-risk、budget 或 review Decision 阻塞该 Task。

任一条不满足，Task 保持 `blocked` 并记录 `team.schedule.blocked` 事件，`reason` 必须是上述枚举之一。

### 2.2 并发与公平性

- Team 默认 3–5 个 Worker，硬上限 8；超限的 Plan 在编译期拒绝。
- 一个 Bot 同时最多 1 个 active Task（`queued`、`running`、`verifying`、`waiting_*` 均算 active）。
- 每台机器继续使用现有 `max_parallel`（`MONEXUS_MAX_PARALLEL`，默认 4）。
- ready 队列按 `ready_at` FIFO；同刻按 Task id 稳定排序；等待超过 `queue_timeout`（默认 10 分钟）生成 `budget`/`recovery` 之外的调度 Decision，不能静默饿死。
- 明确指定 `machine_id` 的 Task 优先该机器；否则按 Agent 能力、Worktree 可用性和当前负载匹配。
- Team/Plan 不能直接选择 CLI 或模型；它们只声明能力需求，由 Agent 配置和 policy 决定。

### 2.3 不重复执行

稳定执行键：

```text
team/<team_id>/plan/<plan_id>/<plan_version>/node/<node_id>/attempt/<n>
```

该键用于：

- `run.create.idempotency_key`；
- Worktree lease 绑定；
- 预算 reservation 绑定；
- 迟到结果的对账。

`queued -> running` 必须在同一事务中完成：状态 CAS、lease 获取、预算 reservation、`run.started` 事件。任一步失败则回滚到 `queued`，不得留下半启动 Run。

### 2.4 重连与迟到结果

- host 重启后先对账（现有 `reconcile`），再启动 Team scheduler。
- 远端迟到结果只在 **Run 仍 active 且 fencing token 匹配**时结算；否则只写审计 Event，不改变 Task 状态、不重复扣预算、不推进 DAG。
- 同一 stable key 的重复 `run.create` 返回现有 Run，不创建第二个执行。
- replay 一个 `plan_approval` Decision 只物化一个 DAG；物化本身使用 Plan `hash` + `approved` 状态做幂等。

## 3. 预算模型

### 3.1 维度与层级

预算维度：

| 维度 | 单位 | 说明 |
|---|---|---|
| `wall_ms` | 毫秒 | 执行墙钟时间 |
| `model_tokens` | token | Agent 模型调用；command Run 可为 0 |
| `cost_micros` | 微美元 | 统一成本归集；未知时标 `cost_unknown`，结算按 reserved 保守记账，不把 0 当真实成本 |

预算层级：Team、Plan、PlanNode、Run。每层都有 cap；`remaining = cap - reserved - spent`。

### 3.2 预占

Run 创建前计算：

```text
run_cap = min(
  team_remaining,
  team.policy.run_cap,
  plan_node.cap,
  task.cap,
  run_default_cap
)
```

若 `run_cap` 小于最小可执行预算（默认 1 分钟 wall 或 1k tokens），Task 进入 `blocked`，创建 `budget` Decision（options: `top_up`、`cancel`），不得启动。

预占与 Run 创建在同一事务：

1. 写 `budget_reservations`（`brs_<ULID>`，绑定 `run_id`、stable key、三项 cap：`wall_ms`/`model_tokens`/`cost_micros`）；
2. 更新 Team/PlanNode/Task 的 `reserved`；
3. 写 `budget.reserved` 事件；
4. 提交后再 queue Run。

### 3.3 结算

Run 结束时按实际用量结算：

- 已知实际值：`spent += actual`，`reserved -= reservation`；
- 未知值：标 `cost_unknown`，`spent += reserved`（保守记账），并发 `budget` Decision；
- 未使用部分释放；
- 写 `budget.reconciled` 或 `budget.released`。

`actual > reserved` 时：

1. 写 `budget.exceeded`；
2. 停止该 Team 所有新 Run；
3. 生成 `budget` Decision；
4. 不允许通过创建新 Run 绕过。

### 3.4 阈值与过期

- 达到 80%：写一次 `budget.warning`（每个 Team/Plan 每阈值只一次）。
- 达到 100%：硬停，写 `budget.exceeded` + Decision。
- 过期 reservation（默认 2× wall cap 未启动）：释放并写 `budget.released`。
- active 但不可观察的 Run：转为 `unverifiable`，释放未用预占，生成 Decision。

### 3.5 测试断言

- 80% 只警告一次；100% 后无法创建新 Run；
- `top_up` 后恢复，且旧 reservation 不重复扣；
- 重启后 reservation 可对账，不双扣；
- 未知成本按 reserved 保守结算；
- 重复结算请求幂等。

## 4. 失败分类与重试

### 4.1 分类

| `failure_kind` | 触发 | 自动重试 | 上限 | 说明 |
|---|---|---|---|---|
| `transient_exit` | 非零退出且输出匹配临时错误 | 是 | 1 次（attempt ≤2） | 网络抖动、锁竞争等 |
| `timeout` | wall 超时 | 预算/次数允许时 | Task 2 次失败 | 新 Run 新 Worktree |
| `lost` | transport/进程丢失 | 现有 reconcile 规则，最多 1 次 | 1 次 | 断线不当成功 |
| `unverifiable` | 无法观察结果 | **永不** | 0 | 立即 `waiting_owner` + Decision |
| `policy_denied` | policy 拒绝 | 否 | 0 | 需 owner 改策略 |
| `approval_denied` | owner 拒绝 | 否 | 0 | 终态 |
| `budget_exceeded` | 预算硬停 | 否 | 0 | 需 top_up/cancel |
| `dependency_failed` | 上游失败/取消 | 否 | 0 | 下游 blocked |
| `handoff_rejected` | Handoff 被拒 | 否 | 0 | 需重提或 replan |
| `merge_conflict` | 集成分支冲突 | 否 | 0 | 需 owner/人工解决 |
| `readiness_failed` | Agent/环境 probe 失败 | 否 | 0 | 现有 readiness Decision |
| `invalid_plan` | Plan 校验失败 | 不进入 Run | — | 整体拒绝 |

### 4.2 规则

- 每个 Task 最多 2 次可重试失败（`max_retries` 默认 2，attempt 总数 ≤3）。
- `unverifiable` 立即转 `waiting_owner` 并生成 `recovery` Decision，永不自动重试。
- 重试必须创建 **新 Run + 新 Worktree**，复用同一 PlanNode/attempt 链；旧 Worktree 不得被新 Run 复用。
- 死信是 **投影**（`task.dead_lettered` 事件 + Task 字段），不是新持久对象。
- Owner 动作：`retry`（若次数允许）、`replan`（新 Plan 版本）、`fail`（终态）。
- 上游失败/取消时下游保持 `blocked`，写 `team.schedule.blocked`，不得提前启动。
- Team 存在 dead-letter Task 时不能 done，除非 owner 通过 Review Decision 明确 `fail` 并调整范围。

## 5. Worktree 与合并

### 5.1 隔离

- 每个 active Run 独占一个 Worktree；一个 Worktree 同时最多一个 active Run。
- 重试创建新 Worktree，base 为该 Task 的 `base_commit`，不继承失败 Worktree 的未提交改动。
- 跨 Bot 代码交付必须是 `commit_ref` + Artifact/Evidence；聊天文本和未提交文件不算交接。

### 5.2 集成分支

Team 使用 `team/<tm_id>/integration` 作为集成分支。合并由宿主串行队列执行：

1. Worker 提交到自己的 Worktree 分支；
2. Handoff `commit_ref` 指向该提交；
3. Reviewer 验证后，合并请求进入 host merge queue；
4. host 以非交互方式 cherry-pick/merge 到 integration；
5. 冲突时写 `team.merge.conflict`，Task 转 `blocked`，生成 `merge_conflict` Decision。

Merge queue **不是** Agent，也不是审批权威；它只执行已批准的合并意图，不能自动选择 ours/theirs，不能 force push。

### 5.3 Team done 条件

- 所有 Task `succeeded`，或 owner 对失败证据 `waived` 且范围调整已记录；
- 所有跨 Bot Handoff 已 `accepted`；
- 所有 Task 的最终 `commit_ref` 已在 integration tip 中可见；
- 没有 blocking Decision；
- Review 投影已由 owner 批准（Review Decision `approve`）；
- 预算全部结算，无 open reservation。

## 6. Trigger 安全

### 6.1 允许的目标

现有 A3 Trigger 可以创建：

- 单个 Task（与当前行为一致）；
- `target.kind=team_run`：触发一个**已批准** Plan 的运行。

`team_run` 必须带：

```json
{"kind":"team_run","team_id":"tm_...","plan_id":"pln_...","plan_version":1}
```

host 校验 Team active、Plan `approved`、版本匹配、Plan `hash` 未变；任一不符则拒绝并审计。

### 6.2 禁止

Trigger 不能：

- 创建/归档 Team；
- 提议、批准或撤回 Plan；
- 增加预算或 waive Evidence；
- 改变 policy/权限；
- 绕过 high-risk Decision；
- 触发 `superseded`/`rejected` Plan。

Trigger 没有 Team 成员权限；它只是发起者，所有 Task 仍按 Bot 成员权限执行。

### 6.3 幂等与限流

- 去重键包含 `trigger_id`、`fire_id`、`plan_id`、`plan_version`；
- 同一 Trigger 最多 1 次 Team run/分钟，Team run 并发 1；
- 重复 webhook 只创建一个 Team run；
- 高风险节点仍在 Run 创建前进入 owner Decision。

## 7. 事件与契约增量

### 7.1 新事件

```text
budget.reserved
budget.reconciled
budget.released
budget.warning
budget.exceeded
team.schedule.ready
team.schedule.blocked
team.merge.completed
team.merge.conflict
task.dead_lettered
```

所有事件 append-only；payload 不含 secret，金额/ token 用整数，时间用 RFC3339 UTC。

### 7.2 Task/Run 字段扩展

存储字段名以 ADR-0020 §11.4 与 S1 实现为准；`node_id` 用于 Plan/事件 JSON，Task/Run 存储字段是 `plan_node_id`。为避免重复添加，先区分已有字段与 S3a 新增字段。

Task 已有（S1）：`team_id`、`plan_id`、`plan_node_id`、`assignee_bot_id`、`depends_on[]`、`acceptance`、`evidence_required`、`budget`（cap）。S3a 新增：

- `plan_version`；
- `failure_kind`、`dead_lettered`；`attempt` 只在 Run 上，不复制到 Task；
- `budget_reserved`、`budget_spent`。

Run 已有（S1 及更早）：`team_id`、`plan_id`、`plan_node_id`、`budget_reservation_id`、`attempt`。S3a 新增：

- `plan_version`；
- `fencing_token`；
- `cost_unknown`、`settled_at`。

### 7.3 Decision kinds

- `plan_approval`：options `approve` / `request_changes` / `reject`；撤回是独立 `plan.withdraw` RPC，不是 Decision option；
- `review`：options `approve` / `request_changes` / `reject`；
- `budget`：options `top_up` / `cancel`；
- `merge_conflict`：options `retry` / `cancel`；`retry` 只能由 `team.merge.retry` 消费。

Decision 绑定 Plan/Task/Run 作用域和过期时间；不能转移给其他 Team。

### 7.4 新 RPC（只读/窄写）

| RPC | 类型 | 作用 |
|---|---|---|
| `team.run.status` | read | DAG/ready/blocked/budget 汇总 |
| `budget.get` | read | Team/Task/Run 预算与 reservation |
| `team.merge.retry` | narrow write | 重新入 merge queue；需 owner Decision |

不新增 dispatch、review、timeline 可写表。

## 8. 测试

### 8.1 Unit / contract

- DAG 环、缺失依赖、非法成员、超预算 Plan 整体拒绝；
- 跨 Bot 无 Handoff 不 ready；Handoff 必填字段/坏引用/secret 拒绝；
- Bot 并发 1、机器容量、FIFO/公平性、queue timeout；
- 80%/100% 预算、top_up、重复结算、未知成本、重启对账；
- 失败分类、重试次数、`unverifiable` 不重试、dead-letter 投影；
- Worktree base、lease 冲突、merge 冲突不自动解决；
- 重复 Trigger/webhook 只创建一个 Team run。

### 8.2 Integration / e2e

- 3 Task DAG：批准前不物化；依赖满足才启动；
- Handoff 缺失下游 blocked，补齐并接受后 ready；
- retry / unverifiable / budget hard stop 三条路径；
- A1 断线重连不重复执行、不重复结算；
- 重复 webhook 只创建一个 Team run；
- 每个测试保存命令、退出码、event seq、Run/Task id、Artifact。

### 8.3 停止条件

无法证明以下任一项时，G0B 不通过、不得进入 beta：

- 无重复执行；
- 无静默超支；
- 无假成功（`unverifiable` 永不 success）；
- 无 secret 进入事件/日志/Handoff。

## 9. 非目标与 G0A 决策

### 9.1 非目标

- 第二套 queue/scheduler/executor；
- 跨 Team 预算共享；
- 动态招聘/动态成员；
- 自适应自动拆解；
- 自动 merge 冲突解决；
- Trigger 批准 Plan 或绕过审批；
- 离线远端审批；
- 多 Bot 群聊。

### 9.2 G0A 需 owner 确认

1. ✅ 版本标签：V0.3 Team Lite（owner 2026-12-01 确认）。
2. ✅ Team 成员只放 Bot，Agent 执行时分配。
3. ✅ Handoff 是一等 `hnd_` 对象。
4. ✅ Review 只是投影，不建持久表。
5. ✅ V0.3 不放开多 Bot Chat。
6. ✅ V0.3 不做自适应自动拆解。
7. ✅ 本地 Team Lite 优先，A1 远端 beta 作为 V0.3 内验证项。
8. ⬜ 预算三维度：`wall_ms`、`model_tokens`、`cost_micros`（待 owner 确认）。
9. ⬜ 合并冲突停为 `merge_conflict` Decision，不做自动 ours/theirs（待 owner 确认）。
