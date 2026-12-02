# Team Lite UI P0：Team cockpit、Plan 批准与 Review packet

- 状态：已实现；S5 由 PR #66 合并（squash `f2843a1`）；Gate 1 已于 2026-12-02 通过（3 个 DAG / 11 个 verified Task，证据见 [`gate1-team-lite-beta.md`](gate1-team-lite-beta.md)）
- 日期：2026-12-01
- 依据：ADR-0020、ADR-0021、[`design-ui.md`](design-ui.md)
- 线框：[`wireframes/team-cockpit.html`](wireframes/team-cockpit.html)、[`wireframes/plan-approval.html`](wireframes/plan-approval.html)、[`wireframes/review-packet.html`](wireframes/review-packet.html)

## 1. 目标与硬约束

Team UI 不是新的产品面，而是把现有的 Task/Run/Evidence/Decision 工作流组织成**一个协作组的工作上下文**。

必须保留：

- 1280×800 参考窗口；左侧 224pt 身份岛，主岛上限 1032pt；8pt 外边距、8pt 岛间距、10px 岛圆角；
- `paper / ink / stone` 视觉系统、1px hairline、8pt 节奏、3–6px 控件圆角；
- 现有七个顶级路由：Chat、Bot、Inbox、Tasks、Manage、Search、Settings；
- Chat 仍是主工作表面；Team 不替代 Chat，也不做多 Bot 群聊。

必须拒绝：

- 第七个顶级导航、Team 仪表盘、圆角卡片网格；
- 渐变、发光、玻璃、霓虹、超大阴影、emoji 装饰；
- Review 独立持久页、Budget 独立页、Evidence 独立页；
- 把聊天消息当 Handoff 或 Evidence；
- 在 UI 里展示 secret、token、未脱敏日志。

## 2. 导航模型：Team 是上下文，不是第七个入口

Team cockpit 从五个现有位置进入，均保持当前路由不变：

| 入口 | 形式 | 落点 |
|---|---|---|
| Inbox | `plan_approval` / `review` / `budget` / `handoff` Decision 行 | 直接打开对应 Plan 或 Review packet |
| Workroom 详情 rail | 当前 Chat 属于 Team Task 时显示 `Team / <name>` 上下文行 | 打开 Team cockpit |
| Tasks | Board 顶部 Team 过滤 chip；Task 行显示 Team 来源 | 打开 Team cockpit 的 Work & Review |
| Manage | Projects / Machines / **Teams** 三个 quiet tab | Team 列表；选中进入 cockpit |
| Bot page | Bot 的 `Teams` 小节（只读成员关系） | 打开该 Bot 所在 Team cockpit |

不新增 `Teams` 顶级路由。`Manage` 仍是唯一“管理”目的地；Team 列表只是其第三个 tab，和 Projects/Machines 同级。

### 2.1 Attention 合并 Home/Inbox

没有独立的 Home 页。需要 owner 注意的事项统一由 **Inbox 的 Needs you** 承载，并在主岛顶栏显示一个紧凑计数 chip：

- Plan 待批准；
- Handoff 缺失/被拒导致下游 blocked；
- Review 可开始；
- 预算 80% / 100%；
- `unverifiable` / dead-letter；
- merge conflict。

同一 Team 的多个事项合并为一行，最多显示 3 行；`查看全部` 打开 Inbox。Workroom 不新开注意力面板。

## 3. 布局

### 3.1 Team cockpit 几何（1280×800）

Cockpit 在主岛内，复用 Workroom 的两栏比例：

| 区域 | 尺寸 |
|---|---|
| 主岛 | 1032×784 |
| Top bar | 1032×44（面包屑 `管理 / Teams / <Team>`） |
| Team header | 1032×104（名称、Goal 一行、Budget 三段、状态） |
| Tab row | 1032×36（`Plan` / `Work & Review`） |
| Content | 1032×574 |
| 左工作列 | 739pt（DAG/Board） |
| 1px rule + 右详情栏 | 292pt |
| Status bar | 1032×26 |

右详情栏承载 Team 元数据、Worker roster、当前选中 Task 的 Handoff/Decision/Artifact 摘要；不与左列抢主视觉。

### 3.2 Header 必含 Budget

Budget 固定在 Team header，不放到 tab 或详情栏：

```text
Budget   18m / 30m wall   ·   42k / 120k tok   ·   $1.84 / $6.00      72%
[==============--------------------------------------]   amber tick at 80%
```

- 三段等宽，数字用 mono；分母来自 `budget.get`；
- 达到 80%：amber tick + `接近上限` 文案，不弹窗；
- 达到 100%：oxide 满条 + `已硬停`，右上出现 `预算处理` 按钮（打开 `budget` Decision）；
- 无预算数据时显示 `预算未登记` 与 `设置` 链接，不显示 0/0 假进度。

### 3.3 Tabs

只有两个：

1. `Plan`：版本化 DAG、预算申请、风险、批准动作；默认显示最新 approved/proposed 版本。
2. `Work & Review`：Task board、Worker 状态、Handoff 阻塞、Evidence 摘要、Review 入口。

Review 不单独占 tab；它是 Work & Review 之上的 **review sheet**，可从 `Review ready` 行或 Inbox 打开。

## 4. Team cockpit：Work & Review

### 4.1 顶栏与身份

- 面包屑：`管理 / Teams / 修 CI`；
- Team 名 18/650；Goal 13/400，最多一行，溢出省略；
- 状态 tag：`active` moss / `archived` muted / `blocked` amber；
- 右侧 actions：`打开 Chat`（仅当选中 Task 有 Chat）、`Review`（有可审项时 ink）、overflow `归档`；
- 不显示 Bot 头像墙；身份信息在右栏 Worker roster。

### 4.2 Task board

左列按状态分组，不使用卡片网格：

```text
进行中 2         Waiting 1        已计划 3        已关闭 1
```

每行 44pt：

- 左：状态点 + Task 标题（11/620）+ `#tsk_` mono 9pt；
- 中：assignee Bot 名、attempt、elapsed；
- 右：Evidence 状态（`verified` moss / `failed` oxide / `waived` amber / `pending` muted）；
- 阻塞行下方 18pt 注释：`blocked · handoff_missing` / `blocked · upstream_failed`，带 `打开 Handoff` 或 `查看上游` 链接。

排序：`needs_you` > `blocked` > `running/verifying` > `ready` > `planned` > done；同状态按 `updated_at` 倒序。

DAG 视图是 Board 的一个切换（右上 quiet segment `Board / DAG`）。DAG 只画 finish-to-start 边，节点 120×54；依赖边 1px `line`，阻塞边 dashed amber；点击节点在右栏显示详情。不做缩放画布、不做自由拖拽。

### 4.3 Handoff 阻塞

跨 Bot 依赖的 Task 行必须显式显示：

- `handoff_missing`：amber 文案 + `请求 Handoff`（只对上游 Bot 可用；owner 只读）；
- `handoff_pending`：amber + `审阅 Handoff`；
- `handoff_rejected`：oxide + `查看拒绝原因`；
- `handoff_accepted`：moss 小标记，不抢主状态。

打开后在右栏显示 Handoff 摘要：from/to、summary、artifacts、decisions、constraints、open questions、verification。`接受` / `拒绝` 是 Decision 动作，不能只改 UI 本地状态。

### 4.4 Worker roster（右栏）

标题 `Workers 3 / 5`，每行：

- Bot 名 + 角色（Lead / Builder / Reviewer，仅展示，不是权限）；
- 状态 `running` / `idle` / `blocked` / `offline`；
- `当前 Task` 或 `无 active Task`；
- 权限上限摘要（`workspace write`、`no network`）+ `能力卡` 链接到 Bot page；
- Lead 行固定第一，带 `Lead` 标签；不显示“招聘/添加 Bot”按钮（V0.3 不做动态成员）。

底部一行 `Team 权限 = Bot 上限 ∩ Project policy`，说明不可提权。

### 4.5 Review 入口

右栏或 board 顶部在以下条件显示 ink `Review`：

- 所有 Task 有 Evidence 或明确失败；
- 至少一个 Handoff 已 accepted；
- 预算已结算或接近上限；
- 无未解决 high-risk Decision。

点击打开 **Review packet**（§6）。Review 不是新 tab，也不写入新的 Review 表；动作落 `review` Decision。

### 4.6 Ask Bot / Open Task Chat

每个可见对象都必须能回到现有 Chat，而不是新增 Team 群聊：

- 选中 Task：右栏固定显示 `Ask <assignee>` 与 `打开 Task Chat`；前者复用该 Task 绑定的 Chat 并发送问题，后者打开该 Chat；没有 Chat 时先通过 `chat.create` 创建一个单 Bot Chat 再进入；
- 选中 Plan：显示 `Ask <Lead>`，只向 Lead Bot 提问，不创建 Plan 聊天或多 Bot 线程；
- 选中 Handoff / Evidence：显示 `Ask <相关 Bot>` 与 `打开 Task Chat`，上下文仍绑定原 Task；
- Team header 的 `打开 Chat` 只打开当前选中 Task 的 Chat；没有选中 Task 时 disabled 并显示原因。

这些动作不改变 Team 成员关系、不新增 Team 消息对象，也不能把多个 Bot 拉进同一个 Chat。UI 只负责导航和预填上下文，实际消息走现有 `chat.get` / `chat.create` / `chat.send`。

## 5. Plan 批准

Plan tab 是 **只读版本 + 一个批准动作**。默认展开最新版本；旧版本在版本选择器中标记 `superseded`。

### 5.1 结构

```text
Plan v2 · proposed        hash 9f2c…  ·  Lead: Planner
Goal 一行
[DAG 左侧 739pt]                    [右栏 292pt]
                                    预算申请
                                    风险分级
                                    Handoff 要求
                                    验收/证据要求
                                    版本历史
```

- DAG 节点显示 Task 标题、assignee、依赖、预算 cap、风险标记；
- 循环依赖/缺 assignee/缺验收/缺证据/超预算，在节点上直接 oxide 标注，底部 `Plan 无效` 阻止批准；
- 右栏显示 `批准`（ink）、`拒绝`（oxide ghost）、`撤回`（仅 Lead Bot 可用）；
- `批准` 需要 Decision 文本确认，提交 `decision.respond` 的 `plan_approval`，不能直接改 Plan 状态；
- 批准前 Task 不物化：board 只有 plan preview，不显示 `running`；
- 批准后显示 `已批准 · 正在物化`，失败则显示错误与 `重新物化`（幂等，不重复建 DAG）。

### 5.2 计划审批的注意力

Inbox 行摘要：

```text
修 CI · Plan v2 待批准
3 个 Task · 30 分钟 · 2 个 Worker · 风险 low
[审阅] [批准] [拒绝]
```

`批准` 在 Inbox 内联也必须带确认文本；不能一键无确认批准高风险 Plan。

## 6. Review packet

Review packet 是从 Work & Review 打开的 **全宽 sheet**（覆盖主岛内容区，不新路由），顶部固定 `Review · 修 CI` 和关闭按钮。

### 6.1 内容顺序

1. **结论区**：`3/3 Task succeeded`、`Evidence 3/3 verified`、`Budget 72%`、`Handoff 2/2 accepted`；
2. **Diff**：文件列表 + 统一 diff，左 60% / 右 40% 证据；
3. **Evidence**：每行 verify 命令、退出码、artifact 链接、状态、时间；
4. **Handoff chain**：from → to、summary、accepted 时间、open questions（应显示 `0 blocking`）；
5. **Budget**：reserved/spent/remaining，异常高亮；
6. **Decision**：`review` Decision 的 `approve` / `request_changes` / `reject`，带文本输入。

Evidence 不单独做页；diff 和 evidence 并排是 Review 的核心。

### 6.2 动作

- `Approve`：ink；写 `decision.respond`（kind `review`, option `approve`）；
- `Request changes`：amber ghost；写 `review` Decision，Task 回 `blocked`，创建新 Plan 版本；
- `Reject`：oxide ghost；写 `review` Decision，Team 不 done；
- `Waive evidence`：只在证据行 overflow；必须 `decision.respond`（kind `verify`/`review`），带文本，不能本地标记；
- `Retry merge`：仅 merge conflict 时出现；写 `team.merge.retry`，必须绑定现有 owner Decision。

Review 通过后 Team 才可 `done`；UI 不自行改 Team 状态。

## 7. 注意力与优先级

Inbox Needs you 的排序（高到低）：

1. `budget_exceeded` / 100% 硬停；
2. `unverifiable` / dead-letter；
3. `merge_conflict`；
4. `plan_approval`；
5. `review` ready；
6. `handoff` 阻塞下游；
7. 80% 预算警告。

每行最多 2 个内联动作；其余进 Review/Plan 详情。`waiting` 和 `handled` 分桶沿用现有 Inbox。没有事项时显示一行 `没有需要你处理的事项`，不显示假计数。

## 8. 状态、空态与错误

| 场景 | 表现 |
|---|---|
| 没有 Team | Manage → Teams 显示 `还没有协作组` + `新建 Team` 说明；不显示空 board |
| Team 已归档 | Header muted `archived`；所有写动作 disabled；保留只读 Review |
| 没有 Plan | Plan tab `Lead 还没有提议 Plan` + `等待 Lead`；owner 不能代提 |
| Plan 无效 | 节点 oxide 标注 + 底部原因列表；批准 disabled |
| 没有 Task | Work tab `Plan 已批准，正在物化` 或 `尚无 Task`；不伪造进度 |
| Handoff 缺失 | 下游行 amber `blocked · handoff_missing`；右栏解释与上游链接 |
| Evidence 缺失 | 行尾 `pending` muted；Review 不可 approve |
| 预算未登记 | header `预算未登记`；不显示 0% |
| 数据加载失败 | 一行 oxide 错误 + `重试`；保留已加载部分，不整页清空 |
| 无权限 | 动作 disabled + `需要 owner` 文案；不隐藏事实 |

所有空态必须有一句事实说明和一个可执行下一步；不能用装饰图或“即将上线”。

## 9. 键盘与可访问性

- Tab 顺序：Top bar → Team header actions → tabs → board 行 → 右栏 → status bar；
- `Cmd/Ctrl+1` / `Cmd/Ctrl+2` 切换 Plan / Work & Review；
- Board 行 `Enter` 打开详情，`Space` 选中；`J/K` 移动选中行；
- `Esc` 关闭 Review sheet 并回到触发它的行；
- 所有 icon-only 按钮有 `aria-label`，状态不只靠颜色（文字 + 形状/边框）；
- focus ring 使用 blue `#5A7183`，2px，不依赖 shadow；
- Review diff 支持键盘逐 hunk 导航；
- 字号不低于 9pt；正文 13pt；中文回退 PingFang SC / Noto Sans CJK SC。

S5 实现状态（2026-12-02）：`Cmd/Ctrl+1`、`Cmd/Ctrl+2`、`Esc` 和 quiet segment 的 Enter/Space 已落地；Board 行 `J/K` 移动与 Review diff 逐 hunk 导航仍为后续项，详见 `v0.3-team-lite-plan.md` §6.4。

## 10. 组件清单

| 组件 | 用法 | 约束 |
|---|---|---|
| Team header | 名称、Goal、Budget、状态 | 104pt 高，Budget 固定右侧 |
| Budget meter | 三段 wall/token/cost | mono 数字；80% amber tick；100% oxide |
| Quiet tabs | Plan / Work & Review | 36pt，底部 2px ink 选中线 |
| Task row | 44pt，状态点、标题、assignee、evidence | 不使用卡片阴影 |
| Blocked note | 18pt 注释 + 链接 | amber 文案，不折叠原因 |
| DAG node | 120×54，finish-to-start 边 | 无自由拖拽，无缩放 |
| Worker row | Bot 名、角色、状态、能力 | 角色不是权限 |
| Handoff card | from/to、summary、artifacts、questions | 只读 + accept/reject |
| Review sheet | 全宽覆盖，固定头 | 不新增路由 |
| Evidence row | 命令、exit code、artifact、状态 | artifact 链接可打开 |
| Decision action | ink/amber/oxide ghost | 必须提交 RPC，不本地生效 |
| Attention row | 一行 Team + 事项 + 2 动作 | 合并同 Team 多项 |

复用现有 `design-ui.md` 的按钮、输入、状态 tag、分隔线、Lucide 图标；不新增控件风格。

## 11. 每个 UI 动作对应的 RPC

| UI 动作 | RPC | 说明 |
|---|---|---|
| 打开 Team cockpit | `team.get` + `team.run.status` + `budget.get` | 并行读；失败局部降级 |
| 切换 Plan 版本 | `plan.get` / `plan.list` | 只读 |
| 批准 Plan | `decision.respond`（`plan_approval` / `approve`） | 必须带 decision id + 文本 |
| 拒绝 Plan | `decision.respond`（`plan_approval` / `reject`） | 不直接改 Plan |
| 撤回 Plan | `plan.withdraw` | 仅 Lead Bot |
| 打开 Task 详情 | `task.get` + `run.list` + `artifact.read` | 右栏 |
| 打开 Handoff | `handoff.get` / `handoff.list` | 只读 |
| 接受 Handoff | `handoff.accept` | 下游 Bot/owner 权限 |
| 拒绝 Handoff | `handoff.reject` | 必须写原因 |
| Ask Bot（Task / Plan / Handoff / Evidence） | 现有 `chat.get`；无 Chat 时 `chat.create`，再 `chat.send` | 单 Bot Chat，预填对象上下文 |
| 打开 Task Chat | 现有 `chat.get`；无 Chat 时 `chat.create` | 只绑定该 Task 的 assignee Bot |
| 打开 Review | `review.get` | 投影，不写表 |
| 提交 Review | `decision.respond`（`review`） | approve/request_changes/reject |
| 预算追加 | `decision.respond`（`budget` / `top_up`） | 绑定 Team/Plan |
| 取消超预算 | `decision.respond`（`budget` / `cancel`） | 停止新 Run |
| 重试 merge | `team.merge.retry` | 需现有 owner Decision |
| 归档 Team | `team.archive` | 仅无 active Task |
| 打开 Bot 能力卡 | `bot.get` + `bot.agent.list` | 只读 |
| 打开 Chat | 现有 `chat.get` / Workroom 路由 | 不新建聊天 |

所有写动作必须等待 RPC 成功响应再更新 UI；失败保留原状态并显示错误。禁止 optimistic 把 `blocked` 改成 `ready` 或把 `pending` 改成 `verified`。

## 12. 数据与实现边界

- Phase 0 当时只交付本设计稿和 3 张 HTML 线框；S5 已在 PR #66 实现并合并，后续变更仍需先对齐契约。
- 线框是静态样例，必须标注 `WIREFRAME · SAMPLE DATA`；不连接真实 host。
- Team cockpit 的数据源是 ADR-0020/0021 定义的投影/RPC；没有数据时显示空态，不 hardcode 假 Team。
- Review 永远是投影；不新增 `reviews` 表、`team_messages` 表或 `dispatch` 对象。
- V0.3 不显示多 Bot 群聊入口、不显示“添加成员”或“招聘 Bot”。
- Team 不做组织架构、HR、绩效；Worker 角色只是 Plan 节点归属的展示标签。

### 12.1 Dogfood 后的 UI 约束（2026-12-01）

场景 1 的 manual baseline 证明现有 Task/Run/Evidence 可用，但 Team 数据与预算尚不存在。UI 必须据此守三条线：

- **不伪造 Team 数据**：`team.get` 不可用时显示“Team 尚未物化”，不把手工 Task 列表包装成 Team 看板；Budget header 在 `budget.get` 缺失时显示 `—` 与“预算未启用”，不能显示 0%。
- **以证据而非 Run 退出码为准**：durable Run 的 `run.exit_code` 可能是 `-1`，Review packet 必须展示每条 Evidence 的 exit code、passed/waived 与 artifact 链接，不能用一个 Run 绿色勾代替。
- **隔离要可见**：Task 卡显示 Run 的 worktree 与 commit；命令绕过 worktree 时，Review 明确标红“工作树未受控”，不隐藏为普通成功。

## 13. 验收清单

- [ ] 3 张线框在 1280×800 下可直接打开，标注 `WIREFRAME · SAMPLE DATA`。
- [ ] 左侧 224pt、主岛 1032pt、8pt 间距、10px 岛圆角保持一致。
- [ ] 无第七个顶级导航；Team 从 Inbox/Tasks/Manage/Workroom/Bot 进入。
- [ ] Team header 固定显示 Budget；80%/100% 状态正确。
- [ ] Team 详情只有 `Plan` / `Work & Review` 两个 tab；Evidence 在 Review packet 内。
- [ ] Handoff 缺失时下游显式 blocked，不自动 ready。
- [ ] Plan 批准必须经 Decision；批准前无 Task 物化。
- [ ] Review 动作落 Decision；没有独立 Review 持久页。
- [ ] Task / Plan / Handoff / Evidence 都能 Ask Bot 或 Open Task Chat；没有多 Bot Chat。
- [ ] 空态、错误态、无权限态均有事实说明和下一步。
- [ ] 每个动作都能在 §11 找到 RPC；没有只能靠 UI 本地状态完成的动作。
- [ ] 键盘路径、focus ring、状态非纯颜色符合 §9。

## 14. 线框文件

| 文件 | 场景 |
|---|---|
| `wireframes/team-cockpit.html` | Work & Review：Budget header、Task board、blocked Handoff、Worker roster |
| `wireframes/plan-approval.html` | Plan v2 待批准：DAG、风险、预算、批准/拒绝 |
| `wireframes/review-packet.html` | Review sheet：diff、Evidence、Handoff chain、Budget、Decision |
