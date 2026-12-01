# Team Lite 场景 1 执行记录：修 CI（2026-12-01）

- **状态**：manual baseline 已完成；Team/Plan/Handoff/Review runtime 尚未实现（S1 仅有 contracts/schema/RPC skeleton）
- **目标**：只用现有 Project/Task/Run/Evidence/Decision/Audit primitives，串一次“复现 → 修复 → 独立验证”的完整证据链
- **结论**：现有执行与证据底座可用；Team 层、预算、DAG、Handoff、强制 Worktree 隔离仍缺失。Gate 0 未通过，不得据此宣称 Team Lite 已实现

## 1. 选定的真实失败

- GitHub Actions run：`46010401004`
- 分支：`wzzc-dev/bots-p02`
- 失败 commit：`e610874baabbbe70c46a8c69d82aa491aa9c4799`（2026-11-27）
- 失败任务：Linux 与 macOS 的 `Test`
- 失败文件：`packages/machines/bots_store_test.mbt`

在干净 worktree 中复现出与 CI 完全一致的两个编译错误：

```text
Error: [4015] packages/machines/bots_store_test.mbt:116
Type @moonbit-community/sqlite3.SqliteError has no method to_string.

Error: [4021] packages/machines/bots_store_test.mbt:126
The value identifier exec_raise is unbound.
```

上游历史后来已经用等价方式修复了这两个问题；本次是在坏 commit 上重放失败并独立做最小修复，用于验证 MoNexus 的证据链，不是声称发现了新缺陷。

## 2. 环境与可复现性

| 项 | 值 |
|---|---|
| host binary | `float-note-wysiwyg/_build/.../host.exe`，构建于 `91202f3`（2026-11-28） |
| 当前 docs baseline | `origin/main` `4313a0c` |
| state dir | `/tmp/monexus-team-phase0-dogfood3` |
| host endpoint | `ws://127.0.0.1:50389/ws` |
| host version | `0.1.0`，`event_seq=1110`（证据采集时） |
| machine | `mch_01M8R2R5T95WWPDSYF00000004` |
| project | `prj_01M8R3ANKP5WWPDSYF000000K7` |
| workspace | `wsp_01M8R3ABGR5WWPDSYF000000JV`（`/tmp/monexus-dogfood-repo2`） |

**重要限制**：host binary 早于当前 docs baseline 约 50 个 commit。Task/Run/Evidence 路径与文档一致，但本记录不能证明 `4313a0c` 的完整 RPC 面；Gate 0 的实现验收必须用当前基线重建的 host 重跑。

`scripts/monexus.sh start --headless` 在本环境会留下 `pid:0` 并退出，RPC 随即 connection refused。本次改用前台 TTY：

```sh
host.exe serve --state-dir /tmp/monexus-team-phase0-dogfood3
```

这是宿主生命周期缺口，不是 dogfood 的预期行为，已列入 §6。

## 3. 证据链

### 3.1 Task 1：复现红 CI

```json
{
  "title": "Reproduce red CI at e610874b",
  "project_id": "prj_01M8R3ANKP5WWPDSYF000000K7",
  "workspace_id": "wsp_01M8R3ABGR5WWPDSYF000000JV",
  "status": "ready",
  "verify": [
    "sh -c \"cd /tmp/monexus-dogfood-repo2 && grep -q \\\"SqliteError has no method to_string\\\" ci.log && grep -q \\\"exec_raise is unbound\\\" ci.log\""
  ]
}
```

Run command 重跑失败测试并把原始输出写入 `ci.log`，然后断言失败特征存在；verify 通过才证明“失败被成功复现”。

| 字段 | 值 |
|---|---|
| task | `tsk_01M8R3AXTK5WWPDSYF000000KJ` |
| run | `run_01M8R3B5TJ5WWPDSYF000000KY` |
| worktree | `wt_01M8R3B5XA5WWPDSYF000000M2` |
| status | `succeeded` / `verified` |
| evidence | `evd_01M8R3B6W25WWPDSYF000000MB`（exit 0） |
| artifact | `art_01M8R3B6W85WWPDSYF000000MC` |
| task rollup | `1/1 runs succeeded` |

### 3.2 Task 2：修复

在 scratch worktree 中做最小修复：

1. 用 `bots_test_sqlite_text(error : Error)` 包一层，避免对 `SqliteError` 直接调用 `to_string`；
2. 用 `conn.prepare(...) / stmt.step() / stmt.finalize()` 替换不存在的 `exec_raise`。

scratch commit：`a0402f6 fix(machines): repair bots store test reset helper`。

| 字段 | 值 |
|---|---|
| task | `tsk_01M8R3DH6S5WWPDSYF000000PX` |
| run | `run_01M8R3DH7G5WWPDSYF000000Q1` |
| worktree | `wt_01M8R3DHA35WWPDSYF000000Q5` |
| status | `succeeded` / `verified` |
| evidence | `evd_01M8R3JFDT5WWPDSYF000000WF`（exit 0） |
| artifact | `art_01M8R3JGSK5WWPDSYF000000WH` |
| excerpt | `Total tests: 48, passed: 48, failed: 0.` |
| task rollup | `1/1 runs succeeded` |

### 3.3 Task 3：独立验证

同一 Task 不继承前一个 Run 的结论：新建 Run、新建 Worktree，重新跑全套 48 个测试，并额外断言修复代码存在。

| 字段 | 值 |
|---|---|
| task | `tsk_01M8R3JVA45WWPDSYF000000X1` |
| run | `run_01M8R3JVAS5WWPDSYF000000X5` |
| worktree | `wt_01M8R3JVDA5WWPDSYF000000XH` |
| status | `succeeded` / `verified` |
| evidence | `evd_01M8R3JVFE5WWPDSYF000000XY`（exit 0） |
| artifact | `art_01M8R3Q8525WWPDSYF0000012V` |
| excerpt | `Total tests: 48, passed: 48, failed: 0.` |
| task rollup | `1/1 runs succeeded` |

### 3.4 Task 4：负向证据门

故意让 verify 返回非零，确认“失败证据不能变成 done”：

| 字段 | 值 |
|---|---|
| task | `tsk_01M8R3JVBD5WWPDSYF000000X9` |
| run | `run_01M8R3JVBZ5WWPDSYF000000XD` |
| worktree | `wt_01M8R3JVEK5WWPDSYF000000XP` |
| run 状态 | `waiting_approval` / `verify_failed` |
| evidence | `evd_01M8R3JVG55WWPDSYF000000Y2`（exit 1, passed=false） |
| Decision | `dec_01M8R3JVG85WWPDSYF000000Y7`，kind=`verify` |

Owner 选择 `fail`：

```json
{"decision_id":"dec_01M8R3JVG85WWPDSYF000000Y7","option_id":"fail","text":"negative check must not pass; fail the run"}
```

结果：Run `failed` / `verify_failed`，Task `failed`，rollup `0/1 runs succeeded, 1 failed`；audit 记录 `decision.respond` 与 `policy.verdict`。证据门、Decision 与审计链路成立。

## 4. 已验证可用

- `project.create` / `task.create(status=ready)` / `run.create` / `run.get` / `task.get` / `artifact.read` / `decision.list` / `decision.respond` / `audit.list` 均可执行。
- 每个 Run 自动创建独立 git worktree；Fix 与 Verify 确实在各自 worktree 中运行。
- verify 通过才 `succeeded`；verify 失败进入 `waiting_approval` 并创建 Decision，不会静默成功。
- Evidence 保存 verify 输出、exit code 和 artifact 引用；Task 正确汇总 Run 结果。
- `idempotency_key` 可用于防重复创建：用同一 key 重放 `run.create` 返回原 Run `run_01M8R3B5TJ5WWPDSYF000000KY`，没有产生第二个 Run。

## 5. 与 Phase 0 计划的缺口

| # | 缺口 | 本次证据 | Phase 0 对应 |
|---|---|---|---|
| 1 | Team/Plan/Handoff/Review RPC 不存在 | 本次执行时 `team.list` 返回 `method not found`；S1 已补 contracts/schema/RPC skeleton，runtime 仍未实现 | ADR-0020 |
| 2 | 没有预算字段、预占、80% 警告、100% 硬停 | `run.create` 无 `wall_ms`/token/cost 参数 | ADR-0021 §4 |
| 3 | 没有 DAG、depends_on、assignee、Worker 并发上限 | 四个 Task 由人工按顺序编排 | ADR-0021 §2 |
| 4 | Worktree 隔离未强制 | Repro Run 用 `cd /tmp/monexus-dogfood-repo2` 绕出了自己的 worktree | ADR-0021 §6 |
| 5 | 新 Run 的 worktree 没有共享依赖缓存 | Fresh worktree 需重新下载 55 MB Skia，单次约 2.5 分钟 | ADR-0021 §2 容量/启动成本 |
| 6 | `run.exit_code` 对 durable Run 不可信 | 三个 `verified` Run 的 `exit_code` 都是 `-1`，run.log 可能为空 | ADR-0021 §3/§5 |
| 7 | headless 启动不保活 | `pid:0`，RPC 立即失败，只能前台 `serve` | 运维/宿主生命周期 |
| 8 | 没有跨 Bot Handoff | Repair 步骤由同一人/Agent 手工完成，未产生 `hnd_` | ADR-0020 |

这些缺口与 ADR-0020/0021 的假设一致，不需要推翻模型；但必须在 S1–S5 的实现验收中逐项关闭，不能把本次 dogfood 当成 Team 已自动化。

## 6. Gate 0 判定

**场景 1：manual baseline 已产出真实证据；S1 契约基础已完成；Team Lite runtime 尚未实现。**

- 可以打勾：场景 1 有失败复现、修复 diff、独立 verify、负向证据门、Decision 与 audit。
- 可以打勾：S1 contracts/schema/migration/RPC 已完成（Draft PR #58，CI 双绿）。
- 不可以打勾：Team/Plan/Handoff/Review runtime、DAG 调度、预算硬停、强制 Worktree 隔离、跨 Bot 协作。
- Gate 0 结论：**文档与 S1 契约基础已就绪，但 §5.4 决策 2–7 与运行门槛尚未满足；S2 待 owner 明确授权，且现有 dogfood 仍需用当前构建重跑。**

## 7. 复跑方式（给下一个 Agent）

1. 用当前 baseline 构建 host，不要复用 `91202f3` 的 binary：

   ```sh
   export PATH="$HOME/.moon/bin:$HOME/.nvm/versions/node/v26.13.0/bin:$PATH"
   moon build --target native --release services/host
   ```

2. 前台启动 host，并添加本地 machine：

   ```sh
   host.exe serve --state-dir /tmp/monexus-dogfood
   host.exe machine add --state-dir /tmp/monexus-dogfood --name dogfood --target localhost
   ```

3. 在坏 commit 上建 detached worktree，复现失败：

   ```sh
   git worktree add --detach /tmp/monexus-dogfood-repo e610874b
   cd /tmp/monexus-dogfood-repo
   moon test --target native packages/machines > ci.log 2>&1 || true
   grep -q "exec_raise is unbound" ci.log
   ```

4. 按 §3 的 verify 断言创建 Project/Task/Run；固定 `idempotency_key`，每一步用 `run.get` 等到终态后再开下一个 Run。
5. 修复后必须另起 Task 和 Run 做独立 verify；不要复用前一个 Run 的结论。

**不要**：把 CI 日志贴进 chat 当 Evidence；不要把 `waiting_approval` 说成 done；不要在 verify 未通过时写 Team 已完成。
