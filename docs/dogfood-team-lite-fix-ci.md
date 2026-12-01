# Team Lite 场景 1 执行记录：修 CI（2026-12-01）

- **状态**：manual baseline 已完成，并在当前 S1 构建 `d200527` 上重跑；Team/Plan/Handoff/Review runtime 尚未实现（S1 仅有 contracts/schema/RPC skeleton）
- **目标**：只用现有 Project/Task/Run/Evidence/Decision/Audit primitives，串一次“复现 → 修复 → 独立验证”的完整证据链
- **结论**：现有执行与证据底座可用；Team 层、预算、DAG、Handoff、强制 Worktree 隔离仍缺失。G0A 的 baseline 证据成立，但 Gate 0 整体未通过，不得据此宣称 Team Lite 已实现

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
| host binary | `team-s1-contracts/_build/native/release/build/monexus/host/host.exe`，构建于当前 S1 基线 `d200527`（2026-12-01） |
| 当前 docs baseline | `4313a0c`（`docs/team-lite-phase0` 基于此主线文档） |
| state dir | `/tmp/monexus-team-phase0-current-20261201` |
| host endpoint | `ws://127.0.0.1:45173/ws` |
| host version | `0.1.0`，`event_seq=885`（证据采集时） |
| machine | `mch_01M8R8QG2X5WWPDSYF00000004` |
| project | `prj_01M8R8QPF65WWPDSYF0000000E` |
| workspace | `wsp_01M8R8QJAR5WWPDSYF00000008`，root `/tmp/monexus-dogfood-current-20261201`（detached `e610874b`） |

**本轮意义**：这次不是复用旧 binary。host 从当前 S1 分支 `d200527` 重新构建，并重跑了 Repro、Fix、独立 Verify 和负向证据门；因此 Task/Run/Evidence/Decision 的结论与当前 S1 构建一致。S1 runtime 仍未实现，G0B 的 Team 运行门槛仍不能打勾。

**环境限制**：fresh worktree 直连下载 55 MB Skia 速度过慢（约 17 KB/s）；本轮 Run 显式设置 `HTTPS_PROXY/HTTP_PROXY/ALL_PROXY=http://127.0.0.1:7890` 后完成。该代理是当前机器环境条件，不是产品能力，报告不把它当成 Team Lite 的验收项。

`scripts/monexus.sh start --headless` 在本环境会留下 `pid:0` 并退出，RPC 随即 connection refused。本次改用前台 TTY：

```sh
host.exe serve --state-dir /tmp/monexus-team-phase0-current-20261201
```

这是宿主生命周期缺口，不是 dogfood 的预期行为，已列入 §6。

## 3. 证据链

### 3.1 Task 1：复现红 CI

```json
{
  "title": "Reproduce red CI at e610874b (current build, final)",
  "project_id": "prj_01M8R8QPF65WWPDSYF0000000E",
  "workspace_id": "wsp_01M8R8QJAR5WWPDSYF00000008",
  "status": "ready",
  "verify": [
    "sh -c \"grep -q \\\"exec_raise is unbound\\\" ci.log && grep -q \\\"SqliteError has no method to_string\\\" ci.log\""
  ]
}
```

Run command 在 detached `e610874b` 的 fresh Run worktree 中重跑 `packages/machines`，把失败的原始输出写入 `ci.log`，再断言两个编译错误都存在；verify 通过才证明“失败被成功复现”。命令显式使用本机 `127.0.0.1:7890` 代理，绕过 fresh worktree 的 Skia 下载慢问题。

| 字段 | 值 |
|---|---|
| task | `tsk_01M8R92BT35WWPDSYF000000D5` |
| run | `run_01M8R92E2Q5WWPDSYF000000DB` |
| worktree | `wt_01M8R92E5D5WWPDSYF000000DF` |
| status | `succeeded` / `verified` |
| evidence | `evd_01M8R94A8W5WWPDSYF000000FN`（exit 0） |
| artifact | `art_01M8R94A925WWPDSYF000000FP` |
| task rollup | `1/1 runs succeeded` |

### 3.2 Task 2：修复

在 Run worktree 中做最小修复：

1. 用 `bots_test_sqlite_text(error : Error)` 包一层，避免对 `SqliteError` 直接调用 `to_string`；
2. 用 `conn.prepare(...) / stmt.step() / stmt.finalize()` 替换不存在的 `exec_raise`。

fix commit：`3030168e0cc1023efb5dbcb3c7ab99596483e6dc`（`fix(machines): repair bots store test reset helper`）。

当前 Run 通过 `git apply /tmp/team-lite-fix.patch` 读取 Run worktree 外的补丁文件；这也暴露了 Worktree confinement 尚未强制（见 §5 #4）。

| 字段 | 值 |
|---|---|
| task | `tsk_01M8R94Q4A5WWPDSYF000000G8` |
| run | `run_01M8R94SFD5WWPDSYF000000GE` |
| worktree | `wt_01M8R94SJ45WWPDSYF000000GJ` |
| status | `succeeded` / `verified` |
| evidence | `evd_01M8R96SN25WWPDSYF000000JW`（exit 0） |
| artifact | `art_01M8R96V095WWPDSYF000000JY` |
| excerpt | `Total tests: 48, passed: 48, failed: 0.` |
| task rollup | `1/1 runs succeeded` |

### 3.3 Task 3：独立验证

同一 Task 不继承前一个 Run 的结论：新建 Run、新建 Worktree，重新跑全套 48 个测试，并额外断言修复代码存在。

| 字段 | 值 |
|---|---|
| task | `tsk_01M8R9790S5WWPDSYF000000KM` |
| run | `run_01M8R97CV15WWPDSYF000000KV` |
| worktree | `wt_01M8R97CXY5WWPDSYF000000M0` |
| status | `succeeded` / `verified` |
| evidence | `evd_01M8R99D0M5WWPDSYF000000P9`（exit 0） |
| artifact | `art_01M8R99EBG5WWPDSYF000000PB` |
| excerpt | `Total tests: 48, passed: 48, failed: 0.` |
| task rollup | `1/1 runs succeeded` |

### 3.4 Task 4：负向证据门

故意让 verify 返回非零，确认“失败证据不能变成 done”：

| 字段 | 值 |
|---|---|
| task | `tsk_01M8R9DV5W5WWPDSYF000000V0` |
| run | `run_01M8R9DX5N5WWPDSYF000000V6` |
| worktree | `wt_01M8R9DX8A5WWPDSYF000000VB` |
| run 状态 | `waiting_approval` / `verify_failed` |
| evidence | `evd_01M8R9DX9V5WWPDSYF000000VK`（exit 1, passed=false） |
| Decision | `dec_01M8R9DX9Y5WWPDSYF000000VR`，kind=`verify` |

Owner 选择 `fail`：

```json
{"decision_id":"dec_01M8R9DX9Y5WWPDSYF000000VR","option_id":"fail","text":"negative check must not pass; fail the run"}
```

结果：Run `failed` / `verify_failed`，Task `failed`，rollup `0/1 runs succeeded, 1 failed`；失败证据仍为 `passed=false`、`waived=false`，没有被静默改成 done。证据门、Decision 与审计链路在当前构建上成立。

## 4. 已验证可用

- `project.create` / `task.create(status=ready)` / `run.create` / `run.get` / `task.get` / `artifact.read` / `decision.list` / `decision.respond` / `audit.list` 均可执行。
- 每个 Run 自动创建独立 git worktree；Fix 与 Verify 确实在各自 worktree 中运行。
- verify 通过才 `succeeded`；verify 失败进入 `waiting_approval` 并创建 Decision，不会静默成功。
- Evidence 保存 verify 输出、exit code 和 artifact 引用；Task 正确汇总 Run 结果。
- `idempotency_key` 可用于防重复创建：用同一 key `current-dogfood/repro/3` 重放 `run.create` 返回原 Run `run_01M8R92E2Q5WWPDSYF000000DB`，没有产生第二个 Run。

## 5. 与 Phase 0 计划的缺口

| # | 缺口 | 本次证据 | Phase 0 对应 |
|---|---|---|---|
| 1 | Team/Plan/Handoff/Review runtime 不存在 | S1 已补 contracts/schema/RPC skeleton；本轮没有可执行的 Plan 批准、Handoff 接受或 Review 投影 runtime | ADR-0020 |
| 2 | 没有预算字段、预占、80% 警告、100% 硬停 | `run.create` 无 `wall_ms`/token/cost 参数 | ADR-0021 §4 |
| 3 | 没有 DAG、depends_on、assignee、Worker 并发上限 | 四个 Task 由人工按顺序编排 | ADR-0021 §2 |
| 4 | Worktree 隔离未强制 | Fix Run 通过 `git apply /tmp/team-lite-fix.patch` 读取 Run worktree 外的文件；host 未阻止 | ADR-0021 §6 |
| 5 | 新 Run 的 worktree 没有共享依赖缓存 | Fresh worktree 直连下载 55 MB Skia 速度约 17 KB/s，本轮用本机代理才完成 | ADR-0021 §2 容量/启动成本 |
| 6 | `run.exit_code` 对 durable Run 不可信 | Repro/Fix/Verify/负向 Run 的 `exit_code` 都是 `-1`，即使 Run `verified` 或其 evidence `exit_code=1` | ADR-0021 §3/§5 |
| 7 | headless 启动不保活 | `pid:0`，RPC 立即失败，只能前台 `serve` | 运维/宿主生命周期 |
| 8 | 没有跨 Bot Handoff | Repair 步骤由同一人/Agent 手工完成，未产生 `hnd_` | ADR-0020 |

这些缺口与 ADR-0020/0021 的假设一致，不需要推翻模型；但必须在 S1–S5 的实现验收中逐项关闭，不能把本次 dogfood 当成 Team 已自动化。

## 6. G0A / G0B 判定

**场景 1（G0A）：当前 S1 构建 `d200527` 已产出真实证据；S1 契约基础已完成；Team Lite runtime 尚未实现。**

- 可以打勾：场景 1 用当前构建重跑了失败复现、修复、独立 verify、负向证据门、Decision 与 audit。
- 可以打勾：S1 contracts/schema/migration/RPC 已完成（Draft PR #58，CI 双绿）。
- 可以打勾：S2 Plan compiler/approval 已完成（Draft PR #59，`b0389e7`，768/768 测试、CI 双绿）。
- 不可以打勾：Team/Plan/Handoff/Review runtime、DAG 调度、预算硬停、强制 Worktree 隔离、跨 Bot 协作（G0B）。
- G0A 结论：**文档、S1/S2 契约与编译基础、当前构建的 fix-CI 证据已就绪；owner 对 ADR/UI 的逐项审阅、§5.4 决策 8–9 与 S3a 授权仍待确认。**
- G0B 结论：**Team 运行门槛尚未满足；S3 先补 S3a 契约增量，S3/S4 再产出真实运行证据。**

## 7. 复跑方式（给下一个 Agent）

1. 用当前 S1 baseline `d200527` 构建 host，不要复用旧 binary：

   ```sh
   export PATH="$HOME/.moon/bin:$HOME/.nvm/versions/node/v26.13.0/bin:$PATH"
   moon build --target native --release services/host
   ```

2. 前台启动 host，并添加本地 machine：

   ```sh
   host.exe serve --state-dir /tmp/monexus-team-phase0-current-20261201
   host.exe machine add --state-dir /tmp/monexus-team-phase0-current-20261201 --name dogfood --target localhost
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
