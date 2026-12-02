# Gate 1：Team Lite beta 真实运行验收（2026-12-02）

- **状态**：通过。3 个内部 DAG、11 个 verified Task、预算硬停与 top-up、并行 Worktree 隔离、Handoff 阻断和 Review 投影均在 fresh host state 上完成真实运行。
- **结论**：Gate 1 的 5 项退出条件全部满足；以本轮构建作为 V0.3 Team Lite beta 的运行基线。版本标签与发行说明仍由 owner 合并本 PR 后决定，`VERSION` 本轮不 bump。
- **代码基线**：`main` squash `f2843a1`（PR #66 合并后）；fixture repo 的 base commit 为 `7586be26c214b0e9b2e84894981516f48f223458`。
- **host**：`0.1.0`，`_build/native/release/build/monexus/host/host.exe`，endpoint `ws://127.0.0.1:39939/ws`，host id `host_01M8V7NKE85WWPDSYF00000000`。
- **state**：`/tmp/monexus-team-gate1-20261202d`；fixture `/tmp/monexus-gate1-20261202d`。本文件只引用 state d 的 ID；state a/b/c 是诊断运行，不作为 Gate 1 证据。
- **执行窗口**：`2026-12-02T11:22:46.746Z` → `2026-12-02T11:23:12.990Z`，最终 event seq `283`。

## 1. 基础实体

| 项 | ID / 值 |
|---|---|
| machine | `mch_01M8V7NGW85WWPDSYF00000001`（local，`gate1-local`，max_parallel 4） |
| Bot | Lead `bot_01M8G9T0005WWPDSYF00000101`；Builder `...102`；Reviewer `...103`；Worker4 `...104`；Worker5 `...105`；Worker6 `...106` |
| Agent | Lead `agw_01M8G9T0005WWPDSYF00000201`；Builder `...202`；Reviewer `...203`；Worker4 `...204`；Worker5 `...205`；Worker6 `...206` |
| workspace | fix-ci `wsp_01M8V7NH085WWPDSYF00000009`；parallel `wsp_01M8V7NH1J5WWPDSYF0000000D`；budget `wsp_01M8V7NH2V5WWPDSYF0000000H` |
| project | fix-ci `prj_01M8V7NH0S5WWPDSYF0000000B`；parallel `prj_01M8V7NH235WWPDSYF0000000F`；budget `prj_01M8V7NH3C5WWPDSYF0000000K` |
| Agent runner | 测试 ACP adapter `tests/agent/mock_acp_agent.mjs --exec-file /tmp/monexus-gate1-agent-20261202a.sh`；只用于确定性 dogfood，不进入生产二进制 |

## 2. 执行命令

host 以 `serve` 前台进程运行；三个场景按顺序连接同一 state，使用同一 release binary：

```sh
host.exe serve --state-dir /tmp/monexus-team-gate1-20261202d \
  --heartbeat-ms 60000 --trigger-enabled false

/tmp/monexus-gate1-scenario1-20261202a.sh
/tmp/monexus-gate1-scenario2-20261202a.sh
bash /tmp/monexus-gate1-scenario3-20261202a.sh
```

脚本通过 `host rpc --state-dir` 调用真实 RPC，并直接检查 Task/Run/Worktree/Handoff/Review/Budget 与事件；不是 mock 单元测试。场景 1 产出 `scenario1-summary.json`、`scenario1-events.json`，场景 2/3 各产出 `scenario2-summary.json`、`scenario3-summary.json`。

## 3. 场景结果

### 3.1 场景 1：修 CI 的三阶段 Handoff DAG

Team `tm_01M8V7W9H45WWPDSYF00000004`，Plan `pln_01M8V7W9HV5WWPDSYF00000006` v1，Plan Decision `dec_01M8V7W9HV5WWPDSYF00000007`，owner `approve`；Plan 批准耗时 **27 ms**。三个节点 `n1 → n2 → n3`，分别由 Lead / Builder / Reviewer 执行。

| 节点 | Task | Run | Evidence | Artifact | Worktree | commit |
|---|---|---|---|---|---|---|
| n1 Reproduce | `tsk_01M8V7W9JP5WWPDSYF0000000A` | `run_01M8V7W9JR5WWPDSYF0000000M` | `evd_01M8V7WA3K5WWPDSYF0000001A` | `art_01M8V7WA3Z5WWPDSYF0000001B` | `wt_01M8V7W9KC5WWPDSYF00000011` | `fbf30195679da04ff536196eaa6cfe78e6b31f93` |
| n2 Repair | `tsk_01M8V7W9JP5WWPDSYF0000000B` | `run_01M8V7WA9D5WWPDSYF0000001Q` | `evd_01M8V7WATP5WWPDSYF00000029` | `art_01M8V7WAV25WWPDSYF0000002A` | `wt_01M8V7WAA95WWPDSYF00000020` | `c0415b4a2376299be4f28d27ad2fc74905bd5e15` |
| n3 Verify | `tsk_01M8V7W9JP5WWPDSYF0000000C` | `run_01M8V7WBE85WWPDSYF0000002N` | `evd_01M8V7WBZ45WWPDSYF00000037` | `art_01M8V7WBZH5WWPDSYF00000038` | `wt_01M8V7WBES5WWPDSYF0000002Y` | `48a46fe788fb0a08bbd9c1e4c0c1e30fe08bab4e` |

- 三个 Run 各 1 次启动、1 次成功；每个 Task 恰好 1 个 Run，无重复执行。
- n2、n3 在依赖未满足时写 `dependency_not_ready`；上游完成后，因跨 Bot 依赖缺 Handoff 各写一次 `handoff_missing`，共 2 次。Handoff `hnd_01M8V7WA8M5WWPDSYF0000001M`（n1→n2）与 `hnd_01M8V7WBDJ5WWPDSYF0000002J`（n2→n3）提交并接受后，下游同轮 ready。
- 三个 Worktree 路径、branch（完整 `monexus/<run_id>`）和 commit 均不同；base 均为 `7586be26...`。
- Review `state=approved`、`blockers=[]`、3 Task / 3 Evidence / 3 Artifact / 3 Worktree / 2 accepted Handoff；diff 长度 `160 / 455 / 598`，均已包含 Run 期间提交的改动。Review Decision `dec_01M8V7WCJ75WWPDSYF0000003F`，`review_hash=sha256:6497a917579fce7f7b15911299d3cf3afd8b6306e190271f343d6fa31b5cad48`；Review 请求到 owner 批准 **22 ms**。
- 场景内事件 97 条（累计计数）；Handoff 拒绝 0/2。

### 3.2 场景 2：并行 Feature Team 与 Worktree 隔离

Team `tm_01M8V7WFSZ5WWPDSYF0000003N`，Plan `pln_01M8V7WFTR5WWPDSYF0000003Q` v1，Plan Decision `dec_01M8V7WFTR5WWPDSYF0000003R`，owner `approve`；Plan 批准耗时 **27 ms**。两个无依赖节点由 Builder 与 Reviewer 并行执行。

| 节点 | Task | Run | Evidence | Artifact | Worktree | commit |
|---|---|---|---|---|---|---|
| n1 Feature A | `tsk_01M8V7WFVK5WWPDSYF0000003V` | `run_01M8V7WFVN5WWPDSYF00000043` | `evd_01M8V7WJ9S5WWPDSYF00000057` | `art_01M8V7WJA65WWPDSYF0000005G` | `wt_01M8V7WFWB5WWPDSYF0000004R` | `a87ed0392c62d4883be81e07315ed9276bbddfd5` |
| n2 Feature B | `tsk_01M8V7WFVK5WWPDSYF0000003W` | `run_01M8V7WFVP5WWPDSYF00000049` | `evd_01M8V7WJ9S5WWPDSYF00000058` | `art_01M8V7WJA35WWPDSYF00000059` | `wt_01M8V7WFWB5WWPDSYF0000004N` | `a179e1281f5751f4a583934e5b2e249d8726f39d` |

- 两个 Run 的 started 只差 **1 ms**（`11:22:53.175Z` / `.176Z`），finished 只差 2 ms；实际并行，而非串行排队。
- `parallel-a.txt` 只存在于 n1 Worktree，`parallel-b.txt` 只存在于 n2 Worktree；共享 repo 未被污染。
- Review `state=ready`、`blockers=[]`、2 Task / 2 Evidence / 2 Worktree / 2 非空 diff（`145` / `144`）；无 Review Decision 请求，owner 可直接在 Work & Review sheet 发起。
- 场景内事件 143 条（累计计数）；脚本断言 `run.queued` 中重复 Run ID 为 0。

### 3.3 场景 3：预算 80% 告警、100% 硬停、owner top-up

Team `tm_01M8V7WP9F5WWPDSYF0000005X`，Plan `pln_01M8V7WPA95WWPDSYF0000005Z` v1，Plan Decision `dec_01M8V7WPA95WWPDSYF00000060`；Plan 批准耗时 **30 ms**。Team/Plan 预算 `wall_ms=800000`；n1–n5 各 `160000ms` node cap，n6 为 `0`（使用默认/剩余 Team cap）。

| 节点 | Task | Run | Evidence | Artifact | Worktree | Reservation | commit |
|---|---|---|---|---|---|---|---|
| n1 A | `tsk_01M8V7WPB85WWPDSYF00000063` | `run_01M8V7WPBK5WWPDSYF0000006K` | `evd_01M8V7WWRX5WWPDSYF0000009J` | `art_01M8V7WWSD5WWPDSYF000000AE` | `wt_01M8V7WPCH5WWPDSYF00000086` | `brs_01M8V7WPBK5WWPDSYF0000006M` | `33ceb889a478eedea92c8c83a04df8bdc1fc16d2` |
| n2 B | `tsk_01M8V7WPB85WWPDSYF00000064` | `run_01M8V7WPBM5WWPDSYF0000006S` | `evd_01M8V7WWRP5WWPDSYF0000009E` | `art_01M8V7WWS25WWPDSYF0000009K` | `wt_01M8V7WPCH5WWPDSYF00000089` | `brs_01M8V7WPBM5WWPDSYF0000006T` | `35b23a6c7d437904155caa5d48e5f5dd2a61cde9` |
| n3 C | `tsk_01M8V7WPB85WWPDSYF00000065` | `run_01M8V7WPBN5WWPDSYF0000006Z` | `evd_01M8V7WWRP5WWPDSYF0000009D` | `art_01M8V7WWS75WWPDSYF0000009X` | `wt_01M8V7WPCJ5WWPDSYF0000008C` | `brs_01M8V7WPBN5WWPDSYF00000070` | `bad4f977767ebbd35970a471a921614367a5c7c9` |
| n4 D | `tsk_01M8V7WPB85WWPDSYF00000066` | `run_01M8V7WPBP5WWPDSYF00000075` | `evd_01M8V7WWRS5WWPDSYF0000009F` | `art_01M8V7WWSB5WWPDSYF000000A7` | `wt_01M8V7WPCG5WWPDSYF00000083` | `brs_01M8V7WPBP5WWPDSYF00000076` | `2280167ab6c0627d1a45fd6feff2529026543248` |
| n5 E | `tsk_01M8V7WPB85WWPDSYF00000067` | `run_01M8V7WPBQ5WWPDSYF0000007C` | `evd_01M8V7X3665WWPDSYF000000B6` | `art_01M8V7X36G5WWPDSYF000000B9` | `wt_01M8V7WWT95WWPDSYF000000AR` | `brs_01M8V7WPBQ5WWPDSYF0000007D` | `211d1d7ff1790bc44d879c5e396292b3a296e823` |
| n6 F | `tsk_01M8V7WPB85WWPDSYF00000068` | `run_01M8V7WPG45WWPDSYF0000008S` | `evd_01M8V7X36K5WWPDSYF000000BG` | `art_01M8V7X36Y5WWPDSYF000000BH` | `wt_01M8V7WWSZ5WWPDSYF000000AN` | `brs_01M8V7WPG45WWPDSYF0000008T` | `525e778f1c9d3c05d54e88c9ec0dd7682ba4d2f2` |

关键事件序列：

| seq | 事件 | 值 |
|---|---|---|
| 178 | `budget.warning` | reserved `640000` / cap `800000`，threshold `80` |
| 183 | `budget.exceeded` | reserved `800000`，n6 `tsk_...68` 被拒 |
| 184 | `team.schedule.blocked` | `budget_exhausted` |
| 186 | `decision.requested` | kind `budget`，Decision `dec_01M8V7WPBS5WWPDSYF0000007N` |
| 208 | `decision.responded` | owner `top_up` `+2000000ms` |
| 212 | `team.schedule.ready` | n6 恢复并最终 succeeded |

- 硬停时 cap 与 reserved 均为 `800000`，没有第 7 个 Run 越过上限；top-up 后 cap 变为 `2800000`，n6 启动并 verified。
- Review `state=ready`、`blockers=[]`、6 Task / 6 Evidence / 6 Worktree / 6 非空 diff（均为 `142`）；无 Handoff。
- 场景内事件 283 条（累计计数）；`budget.warning=1`、`budget.exceeded=1`、budget Decision `=1`，脚本断言重复 Run ID 为 0。

## 4. Gate 1 指标

本轮共 3 个 Team、3 个 Plan/DAG、11 个 Task，全部 `succeeded`；11 个 Run 全部 `succeeded`，11 个 Evidence 全部 `passed`，11 个 Artifact、11 个 Worktree。

| Gate 1 / §7.1 指标 | 目标 | 实测 | 判定 |
|---|---|---|---|
| 内部 DAG 数 | 3 | 3（3 / 2 / 6 节点） | 通过 |
| Plan 批准耗时 | <10 分钟 | 27 ms / 27 ms / 30 ms | 通过 |
| Handoff rejection rate | ≤20% | 0/2 = 0%（2 accepted，0 rejected） | 通过 |
| Evidence 覆盖率 | 100% | 11/11 = 100% | 通过 |
| DAG/Task 完成率 | ≥80% | 11/11 = 100% | 通过 |
| `unverifiable` 比例 | ≤5% | 0/11 = 0% | 通过 |
| 重复执行 | 0 | 0（每个 Task 恰 1 个 Run；重复 `run.queued` ID 为 0） | 通过 |
| 静默超支 | 0 | 0（cap=reserved=800000 时硬停并生成 Decision） | 通过 |
| 密钥事件 | 0 | 0（events/host.log 的凭据键值与 `sk-/ghp_/Bearer/private key` 扫描均无命中；仅内部 budget `model_tokens` 与 Worktree lease `fence token`） | 通过 |
| 每个 verified Task 的人工介入 | ≤1.5 次 | 7/11 = 0.64（3 Plan 批准 + 2 Handoff accept + 1 Review 批准 + 1 Budget top-up） | 通过 |
| Review 周转 | <1 天 | 场景 1 请求→批准 22 ms；场景 2/3 均为 `ready`、0 blockers | 通过 |
| 每周 verified Team Task | dogfood ≥5 | 单轮 11 个 verified Task | 通过（基线） |
| 预算硬停有效 | 必须 | 80% warning 1 次、100% exceeded 1 次、top-up 后恢复 | 通过 |

**Gate 1 判定：通过。** 3 个内部 DAG 的真实运行、Plan 批准、Handoff 阻断/接受、Evidence 门、并行 Worktree 隔离、统一 Review 投影和预算硬停全部有可复现的运行证据。

## 5. 本轮发现并修复的产品缺陷

### 5.1 Review diff 为空：bwrap 的 `/tmp` tmpfs 隐藏了 Worktree 的 git 元数据

- **现象**：场景 1 三个 Run 都 succeeded、Evidence 也都 passed，但 `review.get` 的 `sections.runs[].diff` 全为空字符串；Git 在 confinement 内报 `not a git repository`，`run_diff_text` 把空输出静默当成了无 diff。
- **根因**：Team Run 的 `bwrap --tmpfs /tmp` 把 Worktree 的 `.git` 文件所指向的主仓元数据一起隐藏；Worktree 自身路径可见，但 Git 无法解析主仓。
- **修复**：`worktree_confinement_command` 增加 workspace root 的只读 bind（`--ro-bind-try <workspace_root> <workspace_root>`），`environments.mbt` 与 `tasks.mbt` 在 command/verify 路径传入 `workspace_root`；`run_diff_text` 改为从 Worktree base 到工作树做 diff，包含 Run 期间已提交的改动。
- **回归测试**：`review diff includes commits made since the worktree base`；`worktree confinement exposes workspace git metadata read-only`。
- **修复后证据**：场景 1 diff `160/455/598`，场景 2 `145/144`，场景 3 六个 `142`，均非空。

### 5.2 单节点预算被误当成 Team 总预算

- **现象**：并行场景中第二个独立 `600000ms` 节点被拒绝为 `budget_unavailable`，尽管 Team 预算是 `4000000ms`。诊断 state c 上的场景 2 因此失败。
- **根因**：`budget_reserve_dimension` 把 team/node/task cap 一起取最小值，并把该最小值作为全 Team 的可用上限；node cap 被错误地从 Team 剩余预算中扣除。
- **修复**：node/task cap 只约束当前 Run；只有 Team cap 减去已 reserved/spent 的 Team 用量。Team cap 仍限制后续并行预占。
- **回归测试**：`node caps do not consume the team budget for parallel Runs`（两个 600s 节点在 4,000s Team 预算下都能预占；第三个预占受 Team 剩余限制）。
- **修复后证据**：state d 场景 2 两个 600s 节点并行成功；场景 3 的 5 个 160s 节点 + n6 按预期在 800s Team cap 处硬停。

## 6. 验证

在 `wzzc-dev/team-gate1` 工作树、代码基线 `f2843a1` + 本轮修复上执行：

```sh
moon check packages/contracts services/host apps/desktop/app --target native
moon test --target native packages/contracts packages/machines services/host apps/desktop/app
moon test --target native $(bash scripts/native_packages.sh)
python3 scripts/check_production_warnings.py
bash scripts/check_rpc_coverage.sh
moon build --target native --release services/host
git diff --check
```

结果：

- `moon check`：0 warnings；
- 定向测试：`509/509` passed；
- 全量 native 包：`858/858` passed；
- `check_production_warnings.py`：`production warnings: none`；
- `check_rpc_coverage.sh`：`188 method constants are wired`；
- release build：成功，`monexus/host/host.exe` 已重建；
- `git diff --check`：clean。

## 7. 边界与下一步

- 本轮 host 使用本地 machine、non-SSH、non-environment Team Run；SSH Team 执行与 environment Team Run 仍按既有规则 fail closed，ACP tool calls 仍不在 bwrap 内。
- 场景 2/3 的 Review 为 `ready`（0 blockers），未额外提交 Review Decision；场景 1 的 Review `approved` 覆盖了 Decision 动作路径。
- 未新增第七个顶级路由、Review 持久对象、Dispatch 对象或多 Bot Chat；Review 仍是投影，Handoff 仍是 `hnd_` 一等对象。
- 下一步：合并本 Gate 1 PR，按 owner 决定更新 V0.3 beta 标签/发行说明；Gate 2 仍要求 5 个 DAG、10 个 alpha 用户和 0 个 P0 安全事件。
