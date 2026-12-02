///|
/// Team Lite cockpit. The page lives inside Manage → Teams; it is context for
/// existing Chat/Task/Decision surfaces, not a seventh primary destination.

fn team_project_name(model : Model, project_id : String) -> String {
  for project in model.project.projects {
    if project.id == project_id {
      return project.name
    }
  }
  if project_id == "" {
    tr(model.lang, "no project", "未绑定项目")
  } else {
    project_id
  }
}

fn team_workspace_name(model : Model, workspace_id : String) -> String {
  for workspace in model.project.workspaces {
    if workspace.id == workspace_id {
      return workspace.name
    }
  }
  if workspace_id == "" {
    tr(model.lang, "no workspace", "未绑定工作区")
  } else {
    workspace_id
  }
}

fn team_bot_label(model : Model, bot_id : String) -> String {
  for record in model.bots {
    if record.id == bot_id {
      return record.name
    }
  }
  if bot_id == "" {
    tr(model.lang, "unassigned", "未分配")
  } else {
    bot_id
  }
}

fn team_plan_status_tone(status : String) -> @core.Color {
  match status {
    @contracts.PLAN_STATUS_APPROVED | @contracts.PLAN_STATUS_SUPERSEDED =>
      ui_success()
    @contracts.PLAN_STATUS_PROPOSED => ui_warning()
    @contracts.PLAN_STATUS_REJECTED | @contracts.PLAN_STATUS_WITHDRAWN =>
      ui_danger()
    _ => ui_muted()
  }
}

fn team_team_status_tone(status : String) -> @core.Color {
  match status {
    @contracts.TEAM_STATUS_ACTIVE => ui_success()
    @contracts.TEAM_STATUS_ARCHIVED => ui_muted()
    _ => ui_muted()
  }
}

fn team_task_evidence_label(model : Model, task_id : String) -> String {
  match model.team.review {
    Some(review) => {
      for item in review.evidence {
        if item.task_id == task_id {
          if item.waived {
            return "waived"
          }
          return if item.passed { "verified" } else { "failed" }
        }
      }
      "pending"
    }
    None => "pending"
  }
}

fn team_task_evidence_tone(label : String) -> @core.Color {
  match label {
    "verified" => ui_success()
    "failed" => ui_danger()
    "waived" => ui_warning()
    _ => ui_muted()
  }
}

fn team_cockpit_tasks(model : Model) -> Array[@contracts.TaskRecord] {
  let team_id = model.team.selected
  let from_task_page = team_tasks_for(model.task.tasks, team_id)
  if !from_task_page.is_empty() {
    return team_tasks_sorted(from_task_page)
  }
  match model.team.review {
    Some(review) => team_tasks_sorted(review.tasks)
    None => []
  }
}

fn team_task_by_id(
  model : Model,
  task_id : String,
) -> @contracts.TaskRecord? {
  for task in team_cockpit_tasks(model) {
    if task.id == task_id {
      return Some(task)
    }
  }
  None
}

fn team_review_task_by_id(
  review : TeamReviewView,
  task_id : String,
) -> @contracts.TaskRecord? {
  for task in review.tasks {
    if task.id == task_id {
      return Some(task)
    }
  }
  None
}

fn team_prompt_team_name(model : Model, team_id : String) -> String {
  let name = team_name_or_id(model.team.teams, team_id)
  if name == "" { team_id } else { name }
}

fn team_task_ask_prompt(
  model : Model,
  task : @contracts.TaskRecord,
) -> String {
  let plan = team_selected_plan(model.team)
  let plan_label = match plan {
    Some(record) =>
      tr(model.lang, " · Plan v", " · 计划 v") +
      record.version.to_string() +
      " (" +
      record.status +
      ")"
    None => ""
  }
  let acceptance = match plan {
    Some(record) =>
      match team_plan_node_by_id(record, task.plan_node_id) {
        Some(node) => node.acceptance.join("; ")
        None => "-"
      }
    None => "-"
  }
  let blocker = match model.team.run_status {
    Some(status) =>
      match status.blocked.get(task.id) {
        Some(reason) => reason
        None => "-"
      }
    None => "-"
  }
  tr(model.lang, "[Team] ", "[协作组] ") +
  team_prompt_team_name(model, task.team_id) +
  plan_label +
  "\n" +
  tr(model.lang, "Task ", "任务 ") +
  task.id +
  " · " +
  team_bot_label(model, task.assignee_bot_id) +
  " · " +
  task.status +
  tr(model.lang, " · Evidence ", " · 证据 ") +
  team_task_evidence_label(model, task.id) +
  tr(model.lang, " · Blocked ", " · 阻塞 ") +
  blocker +
  "\n" +
  tr(model.lang, "Title: ", "标题：") +
  task.title +
  "\n" +
  tr(model.lang, "Acceptance: ", "验收：") +
  acceptance +
  "\n" +
  tr(
    model.lang,
    "Continue this Task in this single-Bot Chat. Chat messages are not a Handoff or Evidence record.",
    "在这个单 Bot 对话里继续此任务。聊天消息不是交接或证据记录。",
  )
}

fn team_plan_ask_prompt(
  model : Model,
  plan : @contracts.PlanRecord,
) -> String {
  tr(model.lang, "[Team] ", "[协作组] ") +
  team_prompt_team_name(model, plan.team_id) +
  tr(model.lang, " · Plan v", " · 计划 v") +
  plan.version.to_string() +
  " (" +
  plan.status +
  ")" +
  "\n" +
  tr(model.lang, "Goal: ", "目标：") +
  plan.goal +
  "\n" +
  tr(model.lang, "Nodes: ", "节点：") +
  plan.nodes.length().to_string() +
  tr(model.lang, " · Risk: ", " · 风险：") +
  plan.risk +
  tr(model.lang, " · Budget: ", " · 预算：") +
  team_plan_budget_text(plan) +
  "\n" +
  tr(
    model.lang,
    "Ask the Lead about this Plan. Only the owner can approve or reject it.",
    "向 Lead 询问此计划。只有 owner 可以批准或拒绝。",
  )
}

fn team_handoff_ask_prompt(
  model : Model,
  handoff : @contracts.HandoffRecord,
) -> String {
  let questions = if handoff.open_questions.is_empty() {
    "-"
  } else {
    handoff.open_questions.map(fn(question) {
      (if question.blocking { "[blocking] " } else { "[open] " }) + question.text
    }).join("; ")
  }
  let constraints = if handoff.constraints.is_empty() {
    "-"
  } else {
    handoff.constraints.join("; ")
  }
  tr(model.lang, "[Team] ", "[协作组] ") +
  team_prompt_team_name(model, handoff.team_id) +
  tr(model.lang, " · Handoff ", " · 交接 ") +
  handoff.id +
  " (" +
  handoff.status +
  ")" +
  "\n" +
  handoff.from_task_id +
  " → " +
  handoff.to_task_id +
  tr(model.lang, " · Summary: ", " · 摘要：") +
  handoff.summary +
  "\n" +
  tr(model.lang, "Constraints: ", "约束：") +
  constraints +
  tr(model.lang, " · Questions: ", " · 问题：") +
  questions +
  "\n" +
  tr(
    model.lang,
    "Ask the receiving Bot about this Handoff. Chat messages do not accept the Handoff.",
    "向接收 Bot 询问此交接。聊天消息不会接受交接。",
  )
}

fn team_evidence_ask_prompt(
  model : Model,
  item : TeamEvidenceView,
) -> String {
  let task_label = match team_task_by_id(model, item.task_id) {
    Some(task) => task.title + " (" + task.id + ")"
    None => item.task_id
  }
  let status = if item.waived {
    "waived"
  } else if item.passed {
    "verified"
  } else {
    "failed"
  }
  tr(model.lang, "[Team] Evidence ", "[协作组] 证据 ") +
  item.name +
  tr(model.lang, " on ", "，任务 ") +
  task_label +
  "\n" +
  tr(model.lang, "Status: ", "状态：") +
  status +
  tr(model.lang, " · exit ", " · 退出码 ") +
  item.exit_code.to_string() +
  tr(model.lang, " · Command: ", " · 命令：") +
  item.command +
  "\n" +
  tr(
    model.lang,
    "Ask the Task Bot about this Evidence. Only verified or owner-waived Evidence can pass the gate.",
    "向任务 Bot 询问此证据。只有已验证或 owner 豁免的证据才能通过门禁。",
  )
}

fn team_plan_node_by_id(
  plan : @contracts.PlanRecord,
  node_id : String,
) -> @contracts.PlanNode? {
  for node in plan.nodes {
    if node.node_id == node_id {
      return Some(node)
    }
  }
  None
}

fn team_plan_decision_for(
  model : Model,
  plan : @contracts.PlanRecord,
) -> @contracts.DecisionRecord? {
  team_plan_decision(model.team.decisions, plan.team_id, plan.id)
}

fn team_plan_budget_text(plan : @contracts.PlanRecord) -> String {
  team_format_wall(plan.budget.wall_ms) +
  " · " +
  team_format_tokens(plan.budget.model_tokens) +
  " tok · " +
  team_format_cost(plan.budget.cost_micros)
}

fn team_budget_bar(
  view : TeamBudgetView,
  width : Double,
  lang : Lang,
) -> @moui.View[Msg] {
  let percent = view.percent().clamp(min=0, max=100)
  let fill_width = width * percent.to_double() / 100.0
  let tone = if percent >= 100 {
    ui_danger()
  } else if percent >= view.warning_percent {
    ui_warning()
  } else {
    ui_success()
  }
  let fill = container(
    @views.empty(),
    width=fill_width.max(1.0),
    height=4.0,
    background=tone,
    corner_radius=2.0,
    padding=0.0,
  )
  let track = container(
    row([fill, spacer(weight=1.0)], spacing=0.0),
    width~,
    height=4.0,
    background=ui_surface_alt(),
    corner_radius=2.0,
    padding=0.0,
  )
  let label = if !view.registered() {
    tr(lang, "Budget not registered", "预算未登记")
  } else if percent >= 100 {
    tr(lang, "hard stopped", "已硬停")
  } else if percent >= view.warning_percent {
    tr(lang, "near limit", "接近上限")
  } else {
    percent.to_string() + "%"
  }
  column(
    [
      row(
        [
          ui_mono(team_budget_numbers(view, lang), 10.0),
          spacer(weight=1.0),
          @views.text(label, align=@core.TextAlign::TextStart)
          .font(ui_font(10.5, 500))
          .foreground(tone),
        ],
        spacing=8.0,
        align=@style.CrossAlign::Center,
      ).frame(width~),
      track,
    ],
    spacing=6.0,
  )
}

fn team_header(model : Model, team : @contracts.TeamRecord) -> @moui.View[Msg] {
  let status_tone = team_team_status_tone(team.status)
  let budget = match model.team.budget {
    Some(view) => team_budget_bar(view, 620.0, model.lang)
    None => column(
      [
        ui_mono(
          match model.team.budget_error {
            "" => tr(model.lang, "budget not loaded", "预算未加载")
            message => message
          },
          10.0,
        ),
        container(
          @views.empty(),
          width=620.0,
          height=4.0,
          background=ui_surface_alt(),
          corner_radius=2.0,
          padding=0.0,
        ),
      ],
      spacing=6.0,
    )
  }
  let actions : Array[@moui.View[Msg]] = [
    ui_ghost_compact(
      tr(model.lang, "All Teams", "全部协作组"),
      TeamSelect(""),
      88.0,
    ),
    ui_ghost_compact(
      tr(model.lang, "Refresh", "刷新"),
      TeamRefresh,
      72.0,
    ),
  ]
  if team.status == @contracts.TEAM_STATUS_ACTIVE {
    actions.push(
      ui_danger_ghost(tr(model.lang, "Archive", "归档"), TeamArchiveNow),
    )
  }
  let header = ui_card(
    [
      row(
        [
          @views.text(team.name, align=@core.TextAlign::TextStart)
          .font(ui_font(18.0, 650))
          .foreground(ui_text_color()),
          ui_state_pill(team.status, status_tone),
          spacer(weight=1.0),
        ],
        spacing=10.0,
        align=@style.CrossAlign::Center,
      ).frame(width=960.0),
      ui_muted_wrapped(team.goal, 960.0),
      row(
        [
          ui_meta(
            tr(model.lang, "Project ", "项目 ") +
            team_project_name(model, team.project_id) +
            tr(model.lang, " · Workspace ", " · 工作区 ") +
            team_workspace_name(model, team.workspace_id) +
            tr(model.lang, " · Lead ", " · Lead ") +
            team_bot_label(model, team.lead_bot_id) +
            tr(model.lang, " · Workers ", " · Worker ") +
            team.member_bot_ids.length().to_string() +
            "/" +
            team.policy.max_workers.to_string(),
          ),
          spacer(weight=1.0),
        ],
        spacing=8.0,
        align=@style.CrossAlign::Center,
      ).frame(width=960.0),
      budget,
      row(actions, spacing=7.0, align=@style.CrossAlign::Center).frame(
        width=960.0,
      ),
    ],
    width=992.0,
  )
  header
}

fn team_crumbs(model : Model, team : @contracts.TeamRecord) -> @moui.View[Msg] {
  let here = tr(model.lang, "Manage / Teams / ", "管理 / 协作组 / ") +
    team.name
  row(
    [
      ui_page_title(here),
      spacer(weight=1.0),
      match model.team.action_notice {
        "" => ui_meta("")
        notice => ui_meta(notice)
      },
    ],
    spacing=10.0,
    align=@style.CrossAlign::Center,
  ).frame(width=960.0)
}

fn team_tab_row(model : Model) -> @moui.View[Msg] {
  row(
    [
      ui_choice_segment(
        TeamPlan.label(model.lang),
        model.team.tab == TeamPlan,
        TeamTabSelect(TeamPlan),
      ),
      ui_choice_segment(
        TeamWorkReview.label(model.lang),
        model.team.tab == TeamWorkReview,
        TeamTabSelect(TeamWorkReview),
      ),
      spacer(weight=1.0),
      match model.team.action_error {
        "" => ui_meta("")
        message => @views.text(message, align=@core.TextAlign::TextStart)
        .font(ui_font(11.0, 400))
        .foreground(ui_danger())
      },
    ],
    spacing=8.0,
    align=@style.CrossAlign::Center,
  ).frame(width=960.0)
}

fn team_plan_selector(model : Model) -> @moui.View[Msg] {
  let buttons : Array[@moui.View[Msg]] = []
  for plan in model.team.plans {
    if plan.team_id != model.team.selected {
      continue
    }
    let selected = plan.version == model.team.plan_version
    let label = "v" +
      plan.version.to_string() +
      " · " +
      plan.status
    buttons.push(
      ui_choice_segment(label, selected, TeamPlanVersionSelect(plan.version)),
    )
  }
  if buttons.is_empty() {
    ui_meta(tr(model.lang, "No Plan versions", "暂无计划版本"))
  } else {
    row(buttons, spacing=6.0, align=@style.CrossAlign::Center).frame(
      width=960.0,
    )
  }
}

fn team_task_meta(model : Model, task : @contracts.TaskRecord) -> String {
  " # " +
  team_bot_label(model, task.assignee_bot_id) +
  " · " +
  task.status +
  (if task.failure_kind == "" {
    ""
  } else {
    " · " + task.failure_kind
  }) +
  (if task.depends_on.is_empty() {
    ""
  } else {
    tr(model.lang, " · needs ", " · 依赖 ") +
    task.depends_on.join(", ")
  })
}

fn team_task_row(
  model : Model,
  task : @contracts.TaskRecord,
) -> @moui.View[Msg] {
  let selected = model.team.selected_task == task.id
  let blocker = match model.team.run_status {
    Some(status) =>
      match status.blocked.get(task.id) {
        Some(reason) => reason
        None => ""
      }
    None => ""
  }
  let evidence = team_task_evidence_label(model, task.id)
  let tone = status_tone(task.status)
  let node = match team_selected_plan(model.team) {
    Some(plan) => team_plan_node_by_id(plan, task.plan_node_id)
    None => None
  }
  let label = match node {
    Some(node) => node.title
    None => task.title
  }
  let body = column(
    [
      row(
        [
          ui_dot(tone),
          ui_row_title_wrapped(label, 430.0),
          ui_tag(task.status),
          spacer(weight=1.0),
          @views.text(evidence, align=@core.TextAlign::TextStart)
          .font(ui_font(10.5, 500))
          .foreground(team_task_evidence_tone(evidence)),
          ui_ghost_small(tr(model.lang, "Select", "选择"), TeamTaskSelect(task.id)),
        ],
        spacing=8.0,
        align=@style.CrossAlign::Center,
      ).frame(width=700.0),
      row(
        [
          ui_mono(team_task_meta(model, task), 10.0),
          spacer(weight=1.0),
          ui_mono(task.id, 10.0),
        ],
        spacing=8.0,
        align=@style.CrossAlign::Center,
      ).frame(width=700.0),
    ],
    spacing=5.0,
  )
  let rows = [body]
  if blocker != "" {
    rows.push(
      @views.text(
        tr(model.lang, "blocked · ", "已阻塞 · ") + blocker,
        align=@core.TextAlign::TextStart,
      )
      .font(ui_font(10.5, 500))
      .foreground(ui_warning()),
    )
  }
  container(
    padding(column(rows, spacing=5.0), 10.0),
    width=700.0,
    background=if selected { ui_accent_soft() } else { clear_color() },
    corner_radius=4.0,
    border=if selected { None } else { Some(ui_edge(ui_border_soft())) },
    padding=0.0,
  )
}

fn team_task_group(
  model : Model,
  title : String,
  tasks : Array[@contracts.TaskRecord],
) -> @moui.View[Msg] {
  let rows : Array[@moui.View[Msg]] = [
    row(
      [
        ui_section(title),
        spacer(weight=1.0),
        ui_meta(tasks.length().to_string()),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ).frame(width=700.0),
  ]
  for task in tasks {
    rows.push(team_task_row(model, task))
  }
  column(rows, spacing=6.0)
}

fn team_board(model : Model) -> @moui.View[Msg] {
  let tasks = team_cockpit_tasks(model)
  if tasks.is_empty() {
    return ui_card(
      [
        ui_section(tr(model.lang, "Work", "工作")),
        ui_muted_wrapped(
          tr(
            model.lang,
            "No Team Tasks yet. An approved Plan materializes them; the board does not invent progress.",
            "尚无 Team Task。计划批准后才会物化任务；看板不会伪造进度。",
          ),
          700.0,
        ),
      ],
      width=732.0,
    )
  }
  let active : Array[@contracts.TaskRecord] = []
  let waiting : Array[@contracts.TaskRecord] = []
  let planned : Array[@contracts.TaskRecord] = []
  let closed : Array[@contracts.TaskRecord] = []
  for task in tasks {
    match team_task_rank(task.status) {
      0 => waiting.push(task)
      1 => active.push(task)
      2 => planned.push(task)
      _ => closed.push(task)
    }
  }
  let groups : Array[@moui.View[Msg]] = []
  if !active.is_empty() {
    groups.push(
      team_task_group(model, tr(model.lang, "In progress", "进行中"), active),
    )
  }
  if !waiting.is_empty() {
    groups.push(
      team_task_group(model, tr(model.lang, "Waiting", "等待中"), waiting),
    )
  }
  if !planned.is_empty() {
    groups.push(
      team_task_group(model, tr(model.lang, "Planned", "已计划"), planned),
    )
  }
  if !closed.is_empty() {
    groups.push(
      team_task_group(model, tr(model.lang, "Closed", "已关闭"), closed),
    )
  }
  ui_card([column(groups, spacing=14.0)], width=732.0)
}

fn team_dag_plan(
  plan : @contracts.PlanRecord,
  lang : Lang,
) -> @moui.View[Msg] {
  let rows : Array[@moui.View[Msg]] = [
    ui_section(
      tr(lang, "Plan DAG", "计划依赖图") +
      " · " +
      plan.nodes.length().to_string() +
      tr(lang, " nodes", " 个节点"),
    ),
  ]
  for node in plan.nodes {
    rows.push(
      column(
        [
          row(
            [
              ui_mono(node.node_id, 10.0),
              ui_row_title_wrapped(node.title, 380.0),
              ui_tag(node.risk),
              spacer(weight=1.0),
              ui_meta(
                tr(lang, "budget ", "预算 ") +
                team_format_wall(node.budget.wall_ms),
              ),
            ],
            spacing=8.0,
            align=@style.CrossAlign::Center,
          ).frame(width=700.0),
          ui_mono(
            tr(lang, "assignee ", "负责人 ") +
            node.assignee_bot_id +
            (if node.depends_on.is_empty() {
              ""
            } else {
              tr(lang, " · after ", " · 依赖 ") + node.depends_on.join(", ")
            }),
            10.0,
          ),
        ],
        spacing=4.0,
      ),
    )
  }
  for edge in plan.edges {
    rows.push(
      ui_mono(
        tr(lang, "  ", "  ") + edge.from_node_id + " -> " + edge.to_node_id,
        10.0,
      ),
    )
  }
  column(rows, spacing=8.0)
}

fn team_plan_side(model : Model, plan : @contracts.PlanRecord) -> @moui.View[Msg] {
  let decision = team_plan_decision_for(model, plan)
  let pending = plan.status == @contracts.PLAN_STATUS_PROPOSED && decision is Some(_)
  let actions : Array[@moui.View[Msg]] = []
  if pending {
    actions.push(
      ui_field(
        tr(model.lang, "Confirmation", "确认说明"),
        model.team.action_text,
        fn(value) { TeamActionText(value) },
        tr(
          model.lang,
          "why this Plan is approved / rejected",
          "批准或拒绝此计划的原因",
        ),
        300.0,
      ),
    )
  }
  let action_row : Array[@moui.View[Msg]] = []
  if pending {
    action_row.push(
      ui_primary(tr(model.lang, "Approve", "批准"), TeamPlanApprove),
    )
    action_row.push(
      ui_danger_ghost(tr(model.lang, "Reject", "拒绝"), TeamPlanReject),
    )
  } else if plan.status == @contracts.PLAN_STATUS_APPROVED {
    action_row.push(ui_meta(tr(model.lang, "Approved", "已批准")))
  }
  actions.push(
    row(action_row, spacing=8.0, align=@style.CrossAlign::Center).frame(
      width=300.0,
    ),
  )
  if plan.created_by_bot_id != "" {
    actions.push(
      row(
        [
          ui_ghost_small(
            tr(model.lang, "Ask Lead", "询问 Lead"),
            TeamAskBot(
              plan.created_by_bot_id,
              team_plan_ask_prompt(model, plan),
            ),
          ),
          spacer(weight=1.0),
        ],
        spacing=6.0,
        align=@style.CrossAlign::Center,
      ).frame(width=300.0),
    )
  }
  ui_card(
    [
      ui_section(tr(model.lang, "Plan review", "计划审阅")),
      ui_meta(
        tr(model.lang, "Lead ", "Lead ") +
        team_bot_label(model, plan.created_by_bot_id),
      ),
      ui_state_pill(plan.status, team_plan_status_tone(plan.status)),
      ui_meta(
        tr(model.lang, "Budget ", "预算 ") + team_plan_budget_text(plan),
      ),
      ui_meta(tr(model.lang, "Risk ", "风险 ") + plan.risk),
      ui_meta(
        tr(model.lang, "Hash ", "哈希 ") +
        (if plan.hash.length() > 18 {
          plan.hash[:18].to_owned() + "…"
        } else {
          plan.hash
        }),
      ),
      ui_divider_soft(),
      match model.team.action_error {
        "" => ui_meta("")
        message => @views.text(message, align=@core.TextAlign::TextStart)
        .font(ui_font(11.0, 400))
        .foreground(ui_danger())
      },
      column(actions, spacing=8.0),
    ],
    width=316.0,
  )
}

fn team_plan_tab(model : Model) -> @moui.View[Msg] {
  let plan = match team_selected_plan(model.team) {
    Some(value) => value
    None => {
      return ui_card(
        [
          ui_section(tr(model.lang, "Plan", "计划")),
          ui_muted_wrapped(
            tr(
              model.lang,
              "The Lead Bot has not proposed a Plan yet. The owner cannot propose on the Lead's behalf.",
              "Lead Bot 尚未提议计划。owner 不能代 Lead 提议。",
            ),
            700.0,
          ),
          row(
            [
              ui_ghost(tr(model.lang, "Refresh", "刷新"), TeamRefresh),
              spacer(weight=1.0),
            ],
            spacing=8.0,
          ).frame(width=700.0),
        ],
        width=992.0,
      )
    }
  }
  let body = row(
    [
      ui_card([team_dag_plan(plan, model.lang)], width=652.0),
      team_plan_side(model, plan),
    ],
    spacing=16.0,
    align=@style.CrossAlign::Start,
  ).frame(width=992.0)
  column(
    [
      row(
        [
          team_plan_selector(model),
          spacer(weight=1.0),
          @views.text(plan.goal, align=@core.TextAlign::TextStart)
          .font(ui_font(11.0, 400))
          .foreground(ui_muted()),
        ],
        spacing=10.0,
        align=@style.CrossAlign::Center,
      ).frame(width=960.0),
      body,
    ],
    spacing=12.0,
  )
}

fn team_task_detail(model : Model) -> @moui.View[Msg] {
  let task = match team_task_by_id(model, model.team.selected_task) {
    Some(value) => value
    None => {
      return ui_card(
        [
          ui_section(tr(model.lang, "Task detail", "任务详情")),
          ui_muted_wrapped(
            tr(
              model.lang,
              "Select a Task to see its assignee, Handoff and Evidence.",
              "选择一个任务以查看负责人、交接与证据。",
            ),
            280.0,
          ),
        ],
        width=316.0,
      )
    }
  }
  let node = match team_selected_plan(model.team) {
    Some(plan) =>
      match team_plan_node_by_id(plan, task.plan_node_id) {
        Some(value) => Some(value)
        None => None
      }
    None => None
  }
  let handoffs : Array[@moui.View[Msg]] = []
  for handoff in model.team.handoffs {
    if handoff.to_task_id == task.id || handoff.from_task_id == task.id {
      let label = handoff.status + " · " + handoff.summary
      let actions : Array[@moui.View[Msg]] = []
      let ask_bot_id = if handoff.to_bot_id != "" {
        handoff.to_bot_id
      } else {
        handoff.from_bot_id
      }
      actions.push(
        ui_ghost_small(
          tr(model.lang, "Ask Bot", "询问 Bot"),
          TeamAskBot(
            ask_bot_id,
            team_handoff_ask_prompt(model, handoff),
          ),
        ),
      )
      if handoff.status == @contracts.HANDOFF_STATUS_SUBMITTED {
        actions.push(
          ui_ghost_small(
            tr(model.lang, "Accept", "接受"),
            TeamHandoffAccept(handoff.id, handoff.hash),
          ),
        )
        actions.push(
          ui_danger_ghost(
            tr(model.lang, "Reject", "拒绝"),
            TeamHandoffReject(handoff.id),
          ),
        )
      }
      handoffs.push(
        column(
          [
            @views.text(label, width=280.0, wrap=true, align=@core.TextAlign::TextStart)
            .font(ui_font(11.0, 500))
            .foreground(ui_text_color()),
            ui_mono(handoff.id + " · " + handoff.hash, 9.5),
            row(actions, spacing=6.0, align=@style.CrossAlign::Center).frame(
              width=280.0,
            ),
          ],
          spacing=4.0,
        ),
      )
    }
  }
  let evidence : Array[@moui.View[Msg]] = []
  match model.team.review {
    Some(review) =>
      for item in review.evidence {
        if item.task_id == task.id {
          evidence.push(
            column(
              [
                ui_mono(
                  item.name +
                  " · " +
                  (if item.waived {
                    "waived"
                  } else if item.passed {
                    "verified"
                  } else {
                    "failed"
                  }),
                  10.0,
                ),
                ui_mono(item.command, 9.5),
                row(
                  [
                    ui_ghost_small(
                      tr(model.lang, "Ask Bot", "询问 Bot"),
                      TeamAskBot(
                        task.assignee_bot_id,
                        team_evidence_ask_prompt(model, item),
                      ),
                    ),
                    spacer(weight=1.0),
                  ],
                  spacing=6.0,
                  align=@style.CrossAlign::Center,
                ).frame(width=280.0),
              ],
              spacing=2.0,
            ),
          )
        }
      }
    None => ()
  }
  let body : Array[@moui.View[Msg]] = [
    ui_section(tr(model.lang, "Task detail", "任务详情")),
    ui_row_title_wrapped(task.title, 280.0),
    ui_meta(
      tr(model.lang, "Assignee ", "负责人 ") +
      team_bot_label(model, task.assignee_bot_id) +
      " · " +
      task.status,
    ),
    match node {
      Some(value) =>
        ui_meta(
          tr(model.lang, "Acceptance ", "验收 ") +
          value.acceptance.join("; "),
        )
      None => ui_meta("")
    },
    ui_divider_soft(),
    ui_section(tr(model.lang, "Handoff", "交接")),
  ]
  if handoffs.is_empty() {
    body.push(
      ui_meta(
        if task.handoff_required {
          tr(model.lang, "required, none submitted", "需要交接，尚未提交")
        } else {
          tr(model.lang, "none required", "无需交接")
        },
      ),
    )
  } else {
    for item in handoffs {
      body.push(item)
    }
  }
  body.push(ui_divider_soft())
  body.push(ui_section(tr(model.lang, "Evidence", "证据")))
  if evidence.is_empty() {
    body.push(ui_meta(tr(model.lang, "pending", "待生成")))
  } else {
    for item in evidence {
      body.push(item)
    }
  }
  body.push(ui_divider_soft())
  body.push(
    ui_meta(
      tr(model.lang, "Chat with ", "与以下 Bot 对话：") +
      team_bot_label(model, task.assignee_bot_id),
    ),
  )
  body.push(
    row(
      [
        ui_ghost_small(
          tr(model.lang, "Ask Bot", "询问 Bot"),
          TeamAskBot(
            task.assignee_bot_id,
            team_task_ask_prompt(model, task),
          ),
        ),
        ui_ghost_small(
          tr(model.lang, "Open Bot", "打开 Bot"),
          OpenBotDetail(task.assignee_bot_id),
        ),
        ui_ghost_small(
          tr(model.lang, "Copy ID", "复制 ID"),
          CopyId(tr(model.lang, "Task ID", "任务 ID"), task.id),
        ),
        spacer(weight=1.0),
      ],
      spacing=6.0,
      align=@style.CrossAlign::Center,
    ).frame(width=280.0),
  )
  ui_card(body, width=316.0)
}

fn team_workers(model : Model) -> @moui.View[Msg] {
  let team = match team_selected_team(model.team) {
    Some(value) => value
    None => {
      return ui_card([ui_meta("")], width=316.0)
    }
  }
  let rows : Array[@moui.View[Msg]] = [
    row(
      [
        ui_section(tr(model.lang, "Workers", "Worker")),
        spacer(weight=1.0),
        ui_meta(
          team.member_bot_ids.length().to_string() +
          "/" +
          team.policy.max_workers.to_string(),
        ),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ).frame(width=280.0),
  ]
  let tasks = team_cockpit_tasks(model)
  for bot_id in team.member_bot_ids {
    let mut active = ""
    for task in tasks {
      if task.assignee_bot_id == bot_id &&
        (task.status == @contracts.TASK_STATUS_RUNNING ||
          task.status == @contracts.TASK_STATUS_READY) {
        active = task.title
        break
      }
    }
    let is_lead = bot_id == team.lead_bot_id
    rows.push(
      column(
        [
          row(
            [
              @views.text(team_bot_label(model, bot_id), align=@core.TextAlign::TextStart)
              .font(ui_font(12.0, 550))
              .foreground(ui_text_color()),
              if is_lead { ui_pill("Lead", true) } else { ui_pill("Worker", false) },
              spacer(weight=1.0),
              ui_ghost_small(
                tr(model.lang, "Bot", "Bot"),
                OpenBotDetail(bot_id),
              ),
            ],
            spacing=6.0,
            align=@style.CrossAlign::Center,
          ).frame(width=280.0),
          ui_meta(
            if active == "" {
              tr(model.lang, "no active Task", "无活跃任务")
            } else {
              tr(model.lang, "current: ", "当前：") + active
            },
          ),
        ],
        spacing=3.0,
      ),
    )
  }
  rows.push(ui_divider_soft())
  rows.push(
    ui_meta(
      tr(
        model.lang,
        "Team permission = Bot ceiling ∩ Project policy; Lead cannot elevate.",
        "Team 权限 = Bot 上限 ∩ Project policy；Lead 也不能提权。",
      ),
    ),
  )
  ui_card(rows, width=316.0)
}

fn team_work_tab(model : Model) -> @moui.View[Msg] {
  let plan = team_selected_plan(model.team)
  let header : Array[@moui.View[Msg]] = [
    row(
      [
        ui_section(tr(model.lang, "DAG / Board", "依赖图 / 看板")),
        spacer(weight=1.0),
        ui_choice_segment(
          TeamViewMode::label(TeamBoard, model.lang),
          model.team.view == TeamBoard,
          TeamViewSelect(TeamBoard),
        ),
        ui_choice_segment(
          TeamViewMode::label(TeamDag, model.lang),
          model.team.view == TeamDag,
          TeamViewSelect(TeamDag),
        ),
        ui_ghost_compact(
          tr(model.lang, "Review", "审阅"),
          TeamReviewOpen(true),
          74.0,
        ),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ).frame(width=960.0),
  ]
  let left = if model.team.view == TeamDag {
    match plan {
      Some(record) =>
        ui_card([team_dag_plan(record, model.lang)], width=652.0)
      None => ui_card([ui_meta(tr(model.lang, "No Plan", "暂无计划"))], width=652.0)
    }
  } else {
    ui_card([team_board(model)], width=652.0)
  }
  column(
    [
      row(header, spacing=8.0).frame(width=960.0),
      match model.team.run_status {
        Some(status) =>
          ui_meta(
            tr(model.lang, "ready ", "就绪 ") +
            status.ready.length().to_string() +
            tr(model.lang, " · running ", " · 运行中 ") +
            status.running.length().to_string() +
            tr(model.lang, " · blocked ", " · 阻塞 ") +
            status.blocked.length().to_string(),
          )
        None => ui_meta("")
      },
      row(
        [left, column([team_task_detail(model), team_workers(model)], spacing=16.0)],
        spacing=16.0,
        align=@style.CrossAlign::Start,
      ).frame(width=992.0),
    ],
    spacing=10.0,
  )
}

fn team_review_sheet(model : Model) -> @moui.View[Msg] {
  let review = match model.team.review {
    Some(value) => value
    None => {
      return ui_card(
        [
          row(
            [
              ui_section(tr(model.lang, "Review", "审阅")),
              spacer(weight=1.0),
              ui_ghost_small(
                tr(model.lang, "Close", "关闭"),
                TeamReviewOpen(false),
              ),
            ],
            spacing=8.0,
          ).frame(width=960.0),
          if model.team.review_loading {
            ui_meta(tr(model.lang, "Loading Review...", "正在加载审阅..."))
          } else {
            @views.text(
              if model.team.review_error == "" {
                tr(model.lang, "No Review projection yet.", "尚无审阅投影。")
              } else {
                model.team.review_error
              },
              align=@core.TextAlign::TextStart,
            )
            .font(ui_font(11.0, 400))
            .foreground(
              if model.team.review_error == "" { ui_muted() } else { ui_danger() },
            )
          },
        ],
        width=992.0,
      )
    }
  }
  let summary = [
    team_review_succeeded(review).to_string() +
    "/" +
    review.tasks.length().to_string() +
    tr(model.lang, " Task succeeded", " 个任务成功"),
    team_review_verified(review).to_string() +
    "/" +
    review.evidence.length().to_string() +
    tr(model.lang, " Evidence verified", " 条证据已验证"),
    team_review_handoffs_accepted(review).to_string() +
    "/" +
    review.handoffs.length().to_string() +
    tr(model.lang, " Handoff accepted", " 个交接已接受"),
    team_review_blocking_questions(review).to_string() +
    tr(model.lang, " blocking question(s)", " 个阻塞问题"),
  ]
  let summary_row = row(
    summary.map(fn(item) {
      @views.text(item, align=@core.TextAlign::TextStart)
      .font(ui_font(11.0, 500))
      .foreground(ui_text_color())
    }),
    spacing=14.0,
    align=@style.CrossAlign::Center,
  ).frame(width=960.0)
  let diff_rows : Array[@moui.View[Msg]] = [
    ui_section(tr(model.lang, "Diff", "改动")),
  ]
  if review.diffs.is_empty() {
    diff_rows.push(ui_meta(tr(model.lang, "No diff captured.", "未捕获改动。")))
  } else {
    for item in review.diffs {
      diff_rows.push(
        column(
          [
            ui_mono(item.run_id + " · " + item.task_id, 9.5),
            ui_code_block(
              if item.diff == "" {
                tr(model.lang, "(no changes)", "（无改动）")
              } else {
                item.diff
              },
              560.0,
              height=120.0,
              size=10.0,
            ),
          ],
          spacing=4.0,
        ),
      )
    }
  }
  let evidence_rows : Array[@moui.View[Msg]] = [
    ui_section(tr(model.lang, "Evidence", "证据")),
  ]
  if review.evidence.is_empty() {
    evidence_rows.push(ui_meta(tr(model.lang, "No Evidence yet.", "尚无证据。")))
  } else {
    for item in review.evidence {
      let tone = team_task_evidence_tone(
        if item.waived {
          "waived"
        } else if item.passed {
          "verified"
        } else {
          "failed"
        },
      )
      let ask_bot_id = match team_review_task_by_id(review, item.task_id) {
        Some(task) => task.assignee_bot_id
        None => ""
      }
      evidence_rows.push(
        column(
          [
            row(
              [
                @views.text(
                  item.name,
                  width=260.0,
                  wrap=true,
                  align=@core.TextAlign::TextStart,
                )
                .font(ui_font(11.0, 550))
                .foreground(ui_text_color()),
                spacer(weight=1.0),
                @views.text(
                  if item.waived {
                    "waived"
                  } else if item.passed {
                    "verified"
                  } else {
                    "failed"
                  },
                  align=@core.TextAlign::TextStart,
                )
                .font(ui_font(10.5, 500))
                .foreground(tone),
              ],
              spacing=6.0,
              align=@style.CrossAlign::Center,
            ).frame(width=300.0),
            ui_mono(item.command, 9.5),
            ui_mono(
              tr(model.lang, "exit ", "退出码 ") + item.exit_code.to_string(),
              9.5,
            ),
            if ask_bot_id == "" {
              ui_meta("")
            } else {
              row(
                [
                  ui_ghost_small(
                    tr(model.lang, "Ask Bot", "询问 Bot"),
                    TeamAskBot(
                      ask_bot_id,
                      team_evidence_ask_prompt(model, item),
                    ),
                  ),
                  spacer(weight=1.0),
                ],
                spacing=6.0,
                align=@style.CrossAlign::Center,
              ).frame(width=300.0)
            },
          ],
          spacing=3.0,
        ),
      )
    }
  }
  let handoff_rows : Array[@moui.View[Msg]] = [
    ui_section(tr(model.lang, "Handoff chain", "交接链")),
  ]
  if review.handoffs.is_empty() {
    handoff_rows.push(ui_meta(tr(model.lang, "No Handoff.", "无交接。")))
  } else {
    for handoff in review.handoffs {
      let ask_bot_id = if handoff.to_bot_id != "" {
        handoff.to_bot_id
      } else {
        handoff.from_bot_id
      }
      handoff_rows.push(
        column(
          [
            ui_mono(
              handoff.from_task_id + " -> " + handoff.to_task_id + " · " + handoff.status,
              10.0,
            ),
            @views.text(
              handoff.summary,
              width=300.0,
              wrap=true,
              align=@core.TextAlign::TextStart,
            )
            .font(ui_font(10.5, 400))
            .foreground(ui_muted()),
            if ask_bot_id == "" {
              ui_meta("")
            } else {
              row(
                [
                  ui_ghost_small(
                    tr(model.lang, "Ask Bot", "询问 Bot"),
                    TeamAskBot(
                      ask_bot_id,
                      team_handoff_ask_prompt(model, handoff),
                    ),
                  ),
                  spacer(weight=1.0),
                ],
                spacing=6.0,
                align=@style.CrossAlign::Center,
              ).frame(width=300.0)
            },
          ],
          spacing=2.0,
        ),
      )
    }
  }
  let actions : Array[@moui.View[Msg]] = []
  if review.review_decision_id == "" {
    actions.push(
      ui_primary(
        tr(model.lang, "Request Review", "发起审阅"),
        TeamReviewRequest,
      ),
    )
  } else {
    actions.push(
      ui_primary(tr(model.lang, "Approve", "批准"), TeamReviewApprove),
    )
    actions.push(
      ui_ghost(
        tr(model.lang, "Request changes", "请求修改"),
        TeamReviewRequestChanges,
      ),
    )
    actions.push(
      ui_danger_ghost(tr(model.lang, "Reject", "拒绝"), TeamReviewReject),
    )
  }
  let action_panel = column(
    [
      ui_field(
        tr(model.lang, "Review note", "审阅说明"),
        model.team.action_text,
        fn(value) { TeamActionText(value) },
        tr(
          model.lang,
          "required for request changes / reject",
          "请求修改 / 拒绝时必填",
        ),
        300.0,
      ),
      row(actions, spacing=8.0, align=@style.CrossAlign::Center).frame(
        width=300.0,
      ),
      match model.team.action_error {
        "" => ui_meta("")
        message => @views.text(message, align=@core.TextAlign::TextStart)
        .font(ui_font(11.0, 400))
        .foreground(ui_danger())
      },
    ],
    spacing=8.0,
  )
  ui_card(
    [
      row(
        [
          @views.text(
            tr(model.lang, "Review · ", "审阅 · ") + review.team.name,
            align=@core.TextAlign::TextStart,
          )
          .font(ui_font(16.0, 650))
          .foreground(ui_text_color()),
          ui_tag(review.state),
          if review.stale { ui_tag("stale") } else { ui_meta("") },
          spacer(weight=1.0),
          ui_ghost_small(
            tr(model.lang, "Close", "关闭"),
            TeamReviewOpen(false),
          ),
        ],
        spacing=10.0,
        align=@style.CrossAlign::Center,
      ).frame(width=960.0),
      summary_row,
      ui_divider_soft(),
      row(
        [
          ui_card(diff_rows, width=600.0),
          column([ui_card(evidence_rows, width=340.0), ui_card(handoff_rows, width=340.0)], spacing=12.0),
        ],
        spacing=16.0,
        align=@style.CrossAlign::Start,
      ).frame(width=992.0),
      ui_card(
        [
          ui_section(tr(model.lang, "Decision", "决策")),
          action_panel,
        ],
        width=992.0,
      ),
    ],
    width=992.0,
  )
}

fn team_cockpit(model : Model) -> @moui.View[Msg] {
  let team = match team_selected_team(model.team) {
    Some(value) => value
    None => {
      return column(
        [
          row(
            [
              ui_page_title(tr(model.lang, "Teams", "协作组")),
              spacer(weight=1.0),
              ui_ghost_compact(
                tr(model.lang, "All Teams", "全部协作组"),
                TeamSelect(""),
                88.0,
              ),
            ],
            spacing=8.0,
          ).frame(width=960.0),
          if model.team.teams_error == "" {
            ui_muted_wrapped(
              tr(model.lang, "Loading Team...", "正在加载协作组..."),
              960.0,
            )
          } else {
            @views.text(
              model.team.teams_error,
              align=@core.TextAlign::TextStart,
            )
            .font(ui_font(11.0, 400))
            .foreground(ui_danger())
          },
        ],
        spacing=12.0,
      )
    }
  }
  let content = if model.team.review_open {
    team_review_sheet(model)
  } else {
    match model.team.tab {
      TeamPlan => team_plan_tab(model)
      TeamWorkReview => team_work_tab(model)
    }
  }
  column(
    [
      team_crumbs(model, team),
      team_header(model, team),
      team_tab_row(model),
      content,
    ],
    spacing=12.0,
  )
}

fn team_directory_row(model : Model, team : @contracts.TeamRecord) -> @moui.View[Msg] {
  let members = team.member_bot_ids.length().to_string() +
    tr(model.lang, " Workers", " Worker")
  let body = column(
    [
      row(
        [
          @views.text(team.name, align=@core.TextAlign::TextStart)
          .font(ui_font(14.0, 600))
          .foreground(ui_text_color()),
          ui_state_pill(team.status, team_team_status_tone(team.status)),
          spacer(weight=1.0),
          ui_ghost_small(tr(model.lang, "Open", "打开"), TeamSelect(team.id)),
        ],
        spacing=8.0,
        align=@style.CrossAlign::Center,
      ).frame(width=920.0),
      ui_muted_wrapped(team.goal, 920.0),
      ui_mono(
        team_project_name(model, team.project_id) +
        " · " +
        members +
        " · Lead " +
        team_bot_label(model, team.lead_bot_id) +
        " · " +
        team.id,
        10.0,
      ),
    ],
    spacing=5.0,
  )
  container(
    padding(body, 14.0),
    width=960.0,
    background=ui_surface(),
    corner_radius=5.0,
    border=Some(ui_edge(ui_border_soft())),
    padding=0.0,
  )
}

fn teams_directory(model : Model) -> @moui.View[Msg] {
  let teams = teams_sorted(model.team.teams)
  let rows : Array[@moui.View[Msg]] = [
    row(
      [
        ui_section(tr(model.lang, "Teams", "协作组")),
        spacer(weight=1.0),
        ui_ghost_compact(tr(model.lang, "Refresh", "刷新"), TeamRefresh, 72.0),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ).frame(width=960.0),
  ]
  if model.team.teams_error != "" {
    rows.push(
      @views.text(model.team.teams_error, align=@core.TextAlign::TextStart)
      .font(ui_font(11.0, 400))
      .foreground(ui_danger()),
    )
  }
  if !model.team.teams_loaded {
    rows.push(
      ui_muted_wrapped(
        tr(model.lang, "Loading Teams from the host...", "正在从主机加载协作组..."),
        960.0,
      ),
    )
  } else if teams.is_empty() {
    rows.push(
      ui_card(
        [
          ui_section(tr(model.lang, "No Teams yet", "尚无协作组")),
          ui_muted_wrapped(
            tr(
              model.lang,
              "A Team is a Bot collaboration group. Create one from the host/CLI, then its Lead Bot can propose a Plan.",
              "协作组是 Bot 的协作单元。先从主机/CLI 创建，随后 Lead Bot 才能提议计划。",
            ),
            920.0,
          ),
        ],
        width=960.0,
      ),
    )
  } else {
    for team in teams {
      rows.push(team_directory_row(model, team))
    }
  }
  column(rows, spacing=10.0)
}

fn teams_page(model : Model) -> @moui.View[Msg] {
  if model.team.selected == "" {
    teams_directory(model)
  } else {
    team_cockpit(model)
  }
}
