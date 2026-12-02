# Team Lite S4c 真实多 Bot 场景执行记录（2026-12-02）

- **状态**：场景 1、2、3 通过；场景 4 的字面 `unverifiable` 已在真实 host SIGKILL/重启后闭合；场景 5 的 A1 paired runtime Team Task 已在真实 host + runtime node 上闭合。两个严格边界均已闭合（证据见 §4、§5.3）。
- **结论**：S4c 发现了 7 个会阻断真实 Team 闭环的缺陷，均已修复并有回归测试。Gate 0B 的两项严格运行边界已补齐，Gate 0B 判定转为通过；S5 Team UI 仍不在本轮范围。
- **环境**：`team-s4-closure` 工作树；host `0.1.0`；state `/tmp/monexus-team-s4c-20261202h`；repo `/tmp/monexus-s4c-repo-20261202h`（`/home/chuang/Code/MoNexus` 的 linked worktree，基线 `e610874`）。
- **host**：前台 TTY `serve --state-dir /tmp/monexus-team-s4c-20261202h --heartbeat-ms 60000 --trigger-enabled true`；最终 endpoint `ws://127.0.0.1:48491/ws`。
- **基础实体**：machine `mch_01M8TD7BN35WWPDSYF00000001`，workspace `wsp_01M8TD7BNJ5WWPDSYF00000003`，project `prj_01M8TD7BP05WWPDSYF00000005`。
- **Agent binding**：Lead/Builder/Reviewer 均使用测试 ACP adapter `tests/agent/mock_acp_agent.mjs --exec-file /tmp/monexus-s4c-agent-20261202a.sh`。该 adapter 只用于确定性 dogfood，不进入生产二进制。

## 1. 场景 1：修 CI 的三阶段 DAG

Team `tm_01M8TD7BRR5WWPDSYF0000000D`，Plan `pln_01M8TD7BSV5WWPDSYF0000000G` v1，Plan Decision `dec_01M8TD7BSV5WWPDSYF0000000H` 由 owner `approve`。三个节点为 Repro（Builder）→ Fix（Builder）→ Verify（Reviewer），边为 `n1→n2→n3`。

| 节点 | Task | Run | Worktree | Evidence | Artifact | 结果 |
|---|---|---|---|---|---|---|
| n1 Reproduce | `tsk_01M8TD7BTJ5WWPDSYF0000000M` | `run_01M8TD7BTN5WWPDSYF0000000Y` | `wt_01M8TD7BXM5WWPDSYF0000001B` | `evd_01M8TD7YNG5WWPDSYF0000001M` | `art_01M8TD7YNX5WWPDSYF0000001N` | succeeded |
| n2 Repair | `tsk_01M8TD7BTJ5WWPDSYF0000000N` | `run_01M8TD8E5V5WWPDSYF00000021` | `wt_01M8TD8E925WWPDSYF0000002A` | `evd_01M8TD91WP5WWPDSYF0000002M` | `art_01M8TD93545WWPDSYF0000002N` | succeeded |
| n3 Verify | `tsk_01M8TD7BTJ5WWPDSYF0000000P` | `run_01M8TD9HHZ5WWPDSYF00000030` | `wt_01M8TD9HMS5WWPDSYF00000039` | `evd_01M8TDA4ZR5WWPDSYF0000003J` | `art_01M8TDA68M5WWPDSYF0000003K` | succeeded |

**调度与 Handoff 证据**：

- seq 24/26：n2、n3 因上游未完成写 `dependency_not_ready`。
- seq 43/44：n1 succeeded 且 Evidence verified 后，n2 因跨 Bot 依赖缺 Handoff 写 `handoff_missing`；n3 因上游 blocked 继续 blocked。
- `hnd_01M8TD89CY5WWPDSYF0000001Y`（n1→n2）提交并接受后，n2 同轮 ready；n2 完成后同理 `hnd_01M8TD9HH05WWPDSYF0000002X`（n2→n3）释放 n3。
- 三个 Run 均在独立 Worktree 中执行，branch 为完整 `monexus/<run_id>`，base 均为 `e610874baabbbe70c46a8c69d82aa491aa9c4799`。

**统一 Review**：

- Review Decision `dec_01M8TDB0KC5WWPDSYF0000003V`，`review_hash=sha256:f5be7e68392059ca5b78259836a55974a13708ca8bb80b232a766e7da24f175d`，owner `approve`。
- 最终 `review.get`：`state=approved`、`blockers=[]`、`stale=false`；3 Tasks、3 Evidence、3 Artifacts、3 Worktrees、2 accepted Handoffs、3 Runs。
- 三个 diff 长度分别为 `37983`、`1365`、`1365`；n2/n3 的 diff 是修复提交，说明 Review 读取的是 `base` 到当前提交的完整差异，而不是空的工作区 diff。

## 2. 场景 2：并行 Feature Team

Team `tm_01M8TDDVAQ5WWPDSYF00000042`，Plan `pln_01M8TDE2825WWPDSYF00000045` v1，Plan Decision `dec_01M8TDE2825WWPDSYF00000046` 已批准。两个无依赖节点由两个不同 Worker 并行执行。

| 节点 | Task | Run | Worktree | Evidence | 产物 |
|---|---|---|---|---|---|
| n1 Builder | `tsk_01M8TDE7DK5WWPDSYF00000049` | `run_01M8TDE7DP5WWPDSYF0000004H` | `wt_01M8TDE7GS5WWPDSYF00000056` | `evd_01M8TDE8KW5WWPDSYF0000005K` | `feature-builder.txt` |
| n2 Reviewer | `tsk_01M8TDE7DK5WWPDSYF0000004A` | `run_01M8TDE7DQ5WWPDSYF0000004Q` | `wt_01M8TDE7GQ5WWPDSYF00000053` | `evd_01M8TDE8RG5WWPDSYF0000005X` | `feature-reviewer.txt` |

- 两个 Run 的 started 事件为 seq 112/114，`created_at` 只差 1 ms，确认并行而非串行。
- Worktree 路径、branch（完整 run id）和 base 均不同/正确；Review diff 长度分别为 `170` 和 `174`。
- Review Decision `dec_01M8TDGKVQ5WWPDSYF00000067`，`review_hash=sha256:8c2cd5eb910f1c8750985b6039dd2ab5181a37cdcb5492ac3aea72bf0f7c0f9c`，最终 `state=approved`、`blockers=[]`。

## 3. 场景 3：预算 80% 告警、100% 硬停、owner top-up

Team `tm_01M8TDJ60W5WWPDSYF00000084`，计划预算 `wall_ms=750000`、`model_tokens=0`、`cost_micros=0`。三个节点都无依赖，但由于 `max_workers`/Bot 并发限制按顺序排队。

关键事件序列：

| seq | 事件 | 关键值 |
|---|---|---|
| 201 | `budget.warning` | reserved wall_ms=600000，spent=0，threshold=80 |
| 206 | `budget.exceeded` | reserved wall_ms=750000，spent=0 |
| 207 | `team.schedule.blocked` | n3 `budget_exhausted` |
| 209 | `decision.requested` | `dec_01M8TDJ6315WWPDSYF00000095`，options `top_up`/`cancel` |

Task/Run：

- n1 `tsk_01M8TDJ62Q5WWPDSYF0000008B` / `run_01M8TDJ62W5WWPDSYF0000008N`，succeeded。
- n2 `tsk_01M8TDJ62Q5WWPDSYF0000008C` / `run_01M8TDJ62Y5WWPDSYF0000008W`，succeeded。
- n3 `tsk_01M8TDJ62Q5WWPDSYF0000008D`：100% 时 `blocked`，owner 以 `{"wall_ms":600000,"model_tokens":0,"cost_micros":0}` 选择 `top_up` 后，Team 预算从 `750000` 扩展到 `1350000`；seq 246 重新 `ready`，新 Run `run_01M8TDK6WS5WWPDSYF000000AJ` succeeded。
- Evidence `evd_01M8TDJ7E75WWPDSYF000000A0`、`evd_01M8TDJ7E65WWPDSYF0000009Z`、`evd_01M8TDK82T5WWPDSYF000000B4` 均 passed；Review 三个 diff 均为 `142`。

预算规则按“预留/结算”执行：100% 时先拒绝启动新 Run，而不是等 Run 完成后再补记；top-up 原子更新 Team 预算并回答 Decision，随后恢复调度。另一个 `wall_ms=150000` 的 150k 探针仅用于验证低于单 Run 下限时立即硬停，不作为主证据。

## 4. 场景 4：失败分类与不自动重试

最终 Team `tm_01M8TE96H85WWPDSYF0000000W`，Plan `pln_01M8TE96JH5WWPDSYF0000000Z` v1，Plan Decision `dec_01M8TE96JH5WWPDSYF00000010` 已批准。节点 n1 的 goal 明确要求 ACP mock 以非零退出。

| 字段 | 值 |
|---|---|
| Task | `tsk_01M8TE96KC5WWPDSYF00000013` |
| Run | `run_01M8TE96KK5WWPDSYF00000019`，attempt 1 |
| Run 终态 | `failed` / `stop_reason=execution_failed` |
| `last_error` | `agent turn failed: {"code":-32603,"message":"mock exec-file failed: exec-file failed status=7 stderr="}` |
| Task 终态 | `waiting_owner`，`failure_kind=transient_exit`，`result_summary="0/1 runs succeeded, 1 failed"` |
| Recovery Decision | `dec_01M8TE97N65WWPDSYF0000001Z`，options `retry`/`fail` |
| 自动重试 | 未创建第二个 Run |

事件 seq 389 `run.failed`；seq 390 预算结算；seq 391/395/396 Task 进入 `waiting_owner`。Recovery Decision 在 host 重启后按 host-owned 过期处理（`status=expired`、`answered_by=host`），但从未自动选择 `retry`，Task 保持 `waiting_owner`。

**字面 `unverifiable` 真实运行（已闭合）**：本轮另起 Team `tm_01M8TN0HZ95WWPDSYF00000046` / Plan `pln_01M8TN0RG05WWPDSYF00000049`，节点 n1 使用真实 host 进程上的 mock ACP `--hang`。启动后杀掉 host 并重启，Run `run_01M8TN12E45WWPDSYF0000004K` 被判为 `lost`，`stop_reason=unverifiable`，`last_error="run has no durable handle; the host cannot observe it"`；Task `tsk_01M8TN12DY5WWPDSYF0000004D` 进入 `waiting_owner`、`failure_kind=unverifiable`、`result_summary="0/1 runs succeeded, 1 failed"`；recovery Decision `dec_01M8TN1KXH5WWPDSYF00000006` 提供 `retry`/`fail`。等待 6 秒后 Run 数仍为 1，没有自动重试。事件 seq 643 `run.lost`、644 `run.recovered action=run.unverifiable`、646 `decision.requested`、648 Task `waiting_owner`。

该边界与 ACP prompt error 是两条不同的真实路径：ACP error 走 `execution_failed`/`transient_exit`；`unverifiable` 走 host-owned `run.lost`、不自动重试、等待 owner。后续 host 重启会把已过期的 recovery Decision 重新升级为新的 pending Decision（现为 `dec_01M8TPCJH95WWPDSYF00000004`），但 Run 仍只有 1 个、Task 仍 `waiting_owner`、从未自动选择 `retry`。

## 5. 场景 5：Trigger 幂等与高风险审批

Trigger `trg_01M8TF2ZAF5WWPDSYF0000004D`（`s4c-trigger-once-v2`）启用 `start_run=true`，目标 Agent 为 `agw_01M8TE00005WWPDSYF00000002`，workspace 为 `wsp_01M8TD7BNJ5WWPDSYF00000003`。

### 5.1 pinned replay

第一次调用：

```sh
node tests/runtime/rpc_client.mjs call /tmp/monexus-team-s4c-20261202h \
  s4c-replay-3 trigger.fire \
  '{"client_request_id":"s4c-replay-3","trigger_id":"trg_01M8TF2ZAF5WWPDSYF0000004D","note":"pinned replay proof"}'
```

返回 `task_id=tsk_01M8TFJFYP5WWPDSYF0000005K`、`run_id=run_01M8TFJFYT5WWPDSYF0000005T`、`duplicate=false`。随后填充 600 条无关缓存，再用同一 `client_request_id` 和完全相同的参数重放，返回相同 Task/Run、`duplicate=true`。

数据库断言：

- `trigger_fires` 中 `manual:s4c-replay-3` 恰好 1 行。
- 该 fire 的 Task 恰好 1 个、Run 恰好 1 个。
- `trigger.fired` 恰好 1 条（seq 480）。
- 首次重复后 `dedupe_hits=1`；文档复核再次重放后为 2，但 Task/Run/fire/event 计数仍各为 1。

### 5.2 Trigger Agent 绑定修复后的真实 Run

修复前 trigger `start_run` 只传 `agent_id`，真实 Run 落回 host 默认 ACP，而不是配置的 mock adapter。修复后读取 Agent 记录并写入 `agent_command`/`agent_args`。

复核 fire `manual:s4c-permission-trigger-4`：

- Task `tsk_01M8TFRC1Q5WWPDSYF00000001`，Run `run_01M8TFRC1S5WWPDSYF00000008`。
- Run 记录 `agent_command=node`，`agent_args=[...mock_acp_agent.mjs, --exec-file, /tmp/monexus-s4c-agent-20261202a.sh]`，确认使用目标 Agent 绑定。
- 高风险 tool call 暂停在 permission Decision `dec_01M8TFRCYX5WWPDSYF0000000M`（`allow_once`/`reject_once`）。
- owner 回答 `allow_once` 后 Run 继续并 `succeeded`/`verified`；Evidence `evd_01M8TFRQT85WWPDSYF0000000Y` passed，Artifact `art_01M8TFRQTB5WWPDSYF0000000Z`。
- 该 fire 恰好 1 Task、1 Run、1 fire row、1 `trigger.fired`。

### 5.3 A1 远端边界（已闭合）

同一轮执行了 `scripts/runtime_e2e.sh`：**129 passed，1 skipped，0 failed**。其中 B9–B15 在 paired runtime 上执行真实 exec Task 并验证同一 `run_id` 的 replay 不重复执行；C1–C12 覆盖节点断开、重连、重启与游标追赶；F1–F3 覆盖密钥/命令文本 redaction。E1 真实模型 turn 因未设置 `M4_REAL_ACP=1` 而 SKIP。

本轮在同一 state 上启动真实 primary host + `runtime serve` 节点（pinned TLS、`--runtime-workspace-root`），并创建 runtime machine `mch_01M8TP8PSA5WWPDSYF00000009`、runtime workspace `wsp_01M8TPCS6H5WWPDSYF0000000A`（kind=`runtime`，root 为节点 workspace，non-git）。

Team `tm_01M8TPDZWV5WWPDSYF0000000F` / Plan `pln_01M8TPJ9PS5WWPDSYF0000000M` v1 由 Lead 提议、owner `approve`（Decision `dec_01M8TPJ9PS5WWPDSYF0000000N`），物化 Task `tsk_01M8TPJCY95WWPDSYF0000000R`。scheduler 选择 runtime machine 后创建 Run `run_01M8TPKDMR5WWPDSYF00000011`；agent session `agt_01M8TPKDN05WWPDSYF0000001A` 的 `cwd=teamproj`（节点 workspace 映射），启动经 `runtime.process.start` approval `dec_01M8TPKDN25WWPDSYF0000001D` 由 owner `approve`。节点磁盘写入 `teamproj/result.txt`（内容 `team-runtime-fixed`），随后 verify 命令 `sh -c 'test -f result.txt && grep -q team-runtime-fixed result.txt'` 在节点上经 runtime approval `dec_01M8TPKQ2J5WWPDSYF0000001H`、`dec_01M8TPM2TG5WWPDSYF0000001Z` 执行。

| 字段 | 值 |
|---|---|
| Team / Plan | `tm_01M8TPDZWV5WWPDSYF0000000F` / `pln_01M8TPJ9PS5WWPDSYF0000000M` v1 |
| Task | `tsk_01M8TPJCY95WWPDSYF0000000R`，`succeeded`，`1/1 runs succeeded` |
| Run | `run_01M8TPKDMR5WWPDSYF00000011`，`succeeded` / `stop_reason=verified` |
| Agent session | `agt_01M8TPKDN05WWPDSYF0000001A`，`cwd=teamproj`，`state=running` |
| Evidence / Artifact | `evd_01M8TPM2TE5WWPDSYF0000001W`（`passed=true`、`exit_code=0`）/ `art_01M8TPN01S5WWPDSYF00000027` |
| 预算预占 | `brs_01M8TPKDMR5WWPDSYF00000012`，reserved 600000ms / actual 51616ms，settled |

事件 seq 708 `run.queued`、710 `run.started`、712 `decision.requested`（runtime.process.start）、717 `agent.session.started`、721 `run.verifying`、727 `artifact.created`、728 `run.evidence`、729 `run.succeeded`、730 `budget.reconciled`、731/732 Task `succeeded`。

**同机 dogfood 的诚实边界**：本轮 primary 与 runtime node 位于同一台物理机（同机多进程），但连接是真实 pinned TLS pairing，进程启动与审批绑定在节点 transport，执行 cwd 为节点映射后的 `teamproj`。这证明 A1 协议与 Team 执行路径，不把小规模同机部署冒充跨机硬件证据。

**S3/S4 明确限制（不伪造能力）**：runtime workspace 在 S3 只支持 non-git 根；git workspace 因节点 git 绑定跨根会逃出 confinement，直接拒绝（`runtime git workspaces are not supported in S3`）。SSH Team 执行继续 fail closed（`remote Team execution over SSH is not supported in S3`）。environment Run 的 Team confinement 继续 fail closed。ACP tool calls 尚未沙箱化，仅 command/verify shell 受 bwrap 约束；runtime verify 在节点侧执行 bwrap，节点无 bwrap 时 exit 127。

## 6. S4c 发现并修复的缺陷

| # | 真实症状 | 根因 | 修复 | 回归测试 |
|---|---|---|---|---|
| 1 | Team Run 已启动，Task 仍是 `ready`，成功后无法 rollup | `dispatch_queued` 只把 Run 置 running，未同步 Team Task | `dispatch_queued` 在 Team Run 启动时把 Task 置 `running` | `starting a queued Team Run lets the Task roll up to succeeded` |
| 2 | verify 重试通过后 Task 仍停在 running，下游继续 blocked | Decision 的 retry 分支只重跑 verify，不重算 Task rollup/调度 | retry 完成后调用 `update_task_rollup_for_run` + `dispatch_queued` | `verify retry rolls the Team Task up and releases the scheduler` |
| 3 | Trigger `start_run` 使用默认 Claude ACP | 只传 `agent_id`，丢失 Agent 的 `runtime_binding.command/args` | 读取 Agent record，写入 `agent_command`/`agent_args` | `start_run launches the trigger target Agent binding` |
| 4 | ACP prompt error 被记为 Run 成功 | idle session 未检查 `stop_reason=error`/`last_error` | `agent_turn_failure` 在 Run 边界失败，并触发 `apply_stop_policy` | `ACP prompt error fails the Run boundary` |
| 5 | Review diff 为空/只含未提交改动 | worktree `base` 为空，diff 用 `HEAD` | 新建 worktree 记录 `head_commit()`；`run_diff_text` 对安全 base 做 diff | `worktree diff base accepts only safe revisions` + 真实场景 1/2 diff |
| 6 | 注册的 local machine 被当成 remote，Team 调度直接 fail closed | 多处只判断 `machine_id != ""` | `machine_is_local`/`machine_id_is_local_locked` 统一判断；local record 与空 id 等价 | `registered local machine workspaces schedule Team Tasks` |
| 7 | 拒绝权限后的 recovery Decision 被 `decision.list` 当成后续 Run 的 pending Decision | `decision.list` 只按 status/session 过滤，忽略请求里的 `run_id` | handler 按 `run_id` 过滤；Inbox 不再被其它 Run 的 Decision 抢占 | `decision.list filters pending decisions by run_id` |

同轮还修复了 `sh -c '...'` 嵌套引号被外层 shell 截断、bwrap 下 MoonBit 缓存不可写、以及 8 位 run id 后缀导致 branch 冲突；对应测试为 `worktree confinement preserves nested sh -c quoting`、`worktree confinement keeps build caches writable without exposing credentials`，branch 改为完整 `monexus/<run_id>`。

## 7. 验证命令

```sh
moon check packages/contracts services/host --target native
moon test --target native packages/contracts                 # 111/111
moon test --target native services/host                      # 112/112
moon test --target native $(bash scripts/native_packages.sh) # 828/828
python3 scripts/check_production_warnings.py                 # production warnings: none
bash scripts/check_rpc_coverage.sh                           # 188/188 wired
moon build --target native $(bash scripts/native_packages.sh)
bash scripts/runtime_e2e.sh                                  # 129 pass, 1 skip, 0 fail
git diff --check                                             # clean
```

## 8. Gate 0B 判定

| 断言 | 结果 | 证据 |
|---|---|---|
| DAG 无环、每 Task 有 assignee/验收/证据/预算 | 通过 | 场景 1/2 Plan 编译与物化；scheduler 测试 |
| 同一 Worktree 同时最多一个活跃 Run；跨 Bot 有 commit/证据引用 | 通过 | 场景 1 三 Worktree 串行依赖 + Handoff 引用校验；场景 2 两个独立 Worktree |
| 预占/结算/硬停在开始前拒绝超额 Run | 通过 | 场景 3 seq 206/207/209 + owner top-up |
| 重复执行有稳定 idempotency key；断线不当成功 | 通过 | Trigger pinned replay + A1 e2e B15/C1–C12；runtime Team Run 使用 stable idempotency key，Run 只有 1 个 |
| 高风险只能进 owner Decision；Trigger 无提权 | 通过 | 场景 5 permission Decision + `allow_once`；Plan/Lead 不能自批 |
| 真实多 Bot 场景 1–5 | 5/5 通过 | 场景 1/2/3 完整；场景 4 ACP error + 字面 `unverifiable` 两条真实路径均闭合；场景 5 本地 Trigger replay + A1 paired runtime Team Task 均闭合 |

**Gate 0B 结论**：S4c 已证明 Team Lite 的 DAG、Handoff、Evidence、Review、预算硬停、失败不自动重试、Trigger 幂等与高风险审批主路径；字面 `unverifiable` 与 A1 paired runtime Team Task 均有真实运行证据。Gate 0B 通过，Gate 0 可记为通过；ADR-0020/0021 可转 Accepted。S5 Team UI 仍未实现，beta 宣称仍需 S5 完成。

## 9. 复跑入口

1. 使用本报告同一分支构建 host，前台启动：`host.exe serve --state-dir <state> --heartbeat-ms 60000 --trigger-enabled true`。
2. 按 `docs/dogfood-team-lite-fix-ci.md` 创建 local machine/workspace/project，再以 `team.create` → `plan.propose` → `decision.respond approve` 创建场景 1/2。
3. 预算场景必须使用 `team.create` 的 `budget.wall_ms` 与 Plan node `budget`；top-up 只通过 `decision.respond` 的 `top_up`，不要直接改 Team 记录。
4. Trigger 重放必须固定同一个 `client_request_id` 和完全相同的参数；改变 id 会创建新 Task，不能拿来证明幂等。
5. 任何未通过的场景保持 `blocked`/`waiting_owner`，不要用聊天消息或手工 Evidence 把 Task 改成 done。
