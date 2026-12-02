///|
/// Team Lite UI projection. The cockpit reads only host RPC results: Team,
/// Plan, Task, Handoff, Review, budget and run status. Nothing here invents a
/// second Team store or a Review record.

#derive(Eq)
pub(all) enum TeamTab {
  TeamPlan
  TeamWorkReview
}

///|
pub fn TeamTab::label(self : TeamTab, lang : Lang) -> String {
  match self {
    TeamPlan => tr(lang, "Plan", "计划")
    TeamWorkReview => tr(lang, "Work & Review", "工作与审阅")
  }
}

#derive(Eq)
pub(all) enum TeamViewMode {
  TeamBoard
  TeamDag
}

///|
pub fn TeamViewMode::label(self : TeamViewMode, lang : Lang) -> String {
  match self {
    TeamBoard => tr(lang, "Board", "看板")
    TeamDag => tr(lang, "DAG", "依赖图")
  }
}

///|
/// Create form state. Budget starts at the S3 dogfood baseline (30 minutes /
/// 120k tokens / $6) so creating a Team never needs a hidden default budget.
pub(all) struct TeamDraft {
  name : String
  goal : String
  project_id : String
  workspace_id : String
  lead_bot_id : String
  member_bot_ids : Array[String]
  project_picker_open : Bool
  lead_picker_open : Bool
  message : String
  busy : Bool
}

///|
pub fn TeamDraft::new() -> TeamDraft {
  {
    name: "",
    goal: "",
    project_id: "",
    workspace_id: "",
    lead_bot_id: "",
    member_bot_ids: [],
    project_picker_open: false,
    lead_picker_open: false,
    message: "",
    busy: false,
  }
}

///|
pub(all) struct TeamBudgetView {
  cap : @contracts.BudgetUsage
  reserved : @contracts.BudgetUsage
  spent : @contracts.BudgetUsage
  remaining : @contracts.BudgetUsage
  warning_percent : Int
}

///|
pub fn TeamBudgetView::used(self : TeamBudgetView) -> @contracts.BudgetUsage {
  @contracts.BudgetUsage::new(
    wall_ms=self.reserved.wall_ms + self.spent.wall_ms,
    model_tokens=self.reserved.model_tokens + self.spent.model_tokens,
    cost_micros=self.reserved.cost_micros + self.spent.cost_micros,
  )
}

///|
/// Highest used/cap ratio across the three dimensions. A zero cap means that
/// dimension is unbounded and does not contribute.
pub fn TeamBudgetView::percent(self : TeamBudgetView) -> Int {
  let used = self.used()
  let mut percent = 0
  if self.cap.wall_ms > 0L {
    percent = percent.max(
      (used.wall_ms * 100L / self.cap.wall_ms).to_int(),
    )
  }
  if self.cap.model_tokens > 0L {
    percent = percent.max(
      (used.model_tokens * 100L / self.cap.model_tokens).to_int(),
    )
  }
  if self.cap.cost_micros > 0L {
    percent = percent.max(
      (used.cost_micros * 100L / self.cap.cost_micros).to_int(),
    )
  }
  percent
}

///|
/// A Team with no budget registered is distinct from 0% used.
pub fn TeamBudgetView::registered(self : TeamBudgetView) -> Bool {
  self.cap.wall_ms > 0L ||
  self.cap.model_tokens > 0L ||
  self.cap.cost_micros > 0L
}

///|
pub(all) struct TeamRunStatusView {
  plan_id : String
  plan_version : Int
  status : String
  hash : String
  ready : Array[String]
  running : Array[String]
  blocked : Map[String, String]
}

///|
pub(all) struct TeamEvidenceView {
  task_id : String
  run_id : String
  id : String
  name : String
  kind : String
  command : String
  exit_code : Int
  passed : Bool
  waived : Bool
  artifact_id : String
  excerpt : String
}

///|
pub(all) struct TeamWorktreeView {
  task_id : String
  run_id : String
  id : String
  branch : String
  path : String
  base : String
  state : String
}

///|
pub(all) struct TeamRunDiffView {
  run_id : String
  task_id : String
  diff : String
}

///|
pub(all) struct TeamBlockerView {
  kind : String
  task_id : String
  message : String
}

///|
pub(all) struct TeamReviewView {
  team_id : String
  plan_id : String
  plan_version : Int
  plan_hash : String
  review_hash : String
  state : String
  stale : Bool
  review_decision_id : String
  team : @contracts.TeamRecord
  plan : @contracts.PlanRecord?
  tasks : Array[@contracts.TaskRecord]
  runs : Array[@contracts.RunRecord]
  handoffs : Array[@contracts.HandoffRecord]
  decisions : Array[@contracts.DecisionRecord]
  evidence : Array[TeamEvidenceView]
  worktrees : Array[TeamWorktreeView]
  diffs : Array[TeamRunDiffView]
  budget : TeamBudgetView?
  blockers : Array[TeamBlockerView]
}

///|
pub(all) struct TeamState {
  teams : Array[@contracts.TeamRecord]
  teams_loaded : Bool
  teams_error : String
  selected : String
  plans : Array[@contracts.PlanRecord]
  plans_team : String
  plans_error : String
  plan_version : Int
  run_status : TeamRunStatusView?
  run_status_error : String
  budget : TeamBudgetView?
  budget_error : String
  handoffs : Array[@contracts.HandoffRecord]
  handoffs_team : String
  /// Pending Team-scoped Decisions from `decision.list`. The immutable Plan
  /// record does not store the approval Decision id, so the cockpit resolves
  /// approval and budget actions from this projection.
  decisions : Array[@contracts.DecisionRecord]
  review : TeamReviewView?
  review_loading : Bool
  review_error : String
  /// Deep link requested from Inbox/Tasks: once `plan.list` arrives, select
  /// the requested Plan and open its Review projection. Review remains a
  /// projection; the pending intent only survives until `review.get` runs.
  review_when_ready : Bool
  review_plan_id : String
  tab : TeamTab
  view : TeamViewMode
  selected_task : String
  review_open : Bool
  action_text : String
  action_error : String
  action_notice : String
  draft : TeamDraft
}

///|
pub fn TeamState::new() -> TeamState {
  {
    teams: [],
    teams_loaded: false,
    teams_error: "",
    selected: "",
    plans: [],
    plans_team: "",
    plans_error: "",
    plan_version: 0,
    run_status: None,
    run_status_error: "",
    budget: None,
    budget_error: "",
    handoffs: [],
    handoffs_team: "",
    decisions: [],
    review: None,
    review_loading: false,
    review_error: "",
    review_when_ready: false,
    review_plan_id: "",
    tab: TeamWorkReview,
    view: TeamBoard,
    selected_task: "",
    review_open: false,
    action_text: "",
    action_error: "",
    action_notice: "",
    draft: TeamDraft::new(),
  }
}

// ---------------------------------------------------------------------------
// Pure projections
// ---------------------------------------------------------------------------

///|
pub fn team_by_id(
  teams : Array[@contracts.TeamRecord],
  team_id : String,
) -> @contracts.TeamRecord? {
  for record in teams {
    if record.id == team_id {
      return Some(record)
    }
  }
  None
}

///|
fn team_before(left : @contracts.TeamRecord, right : @contracts.TeamRecord) -> Bool {
  if left.updated_at == right.updated_at {
    left.id < right.id
  } else {
    left.updated_at > right.updated_at
  }
}

///|
pub fn teams_sorted(
  teams : Array[@contracts.TeamRecord],
) -> Array[@contracts.TeamRecord] {
  let sorted = teams.copy()
  let mut index = 1
  while index < sorted.length() {
    let current = sorted[index]
    let mut position = index
    while position > 0 && team_before(current, sorted[position - 1]) {
      sorted[position] = sorted[position - 1]
      position = position - 1
    }
    sorted[position] = current
    index = index + 1
  }
  sorted
}

///|
pub fn teams_for_bot(
  teams : Array[@contracts.TeamRecord],
  bot_id : String,
) -> Array[@contracts.TeamRecord] {
  let filtered : Array[@contracts.TeamRecord] = []
  if bot_id == "" {
    return filtered
  }
  for team in teams_sorted(teams) {
    let mut is_member = team.lead_bot_id == bot_id
    if !is_member {
      for candidate in team.member_bot_ids {
        if candidate == bot_id {
          is_member = true
          break
        }
      }
    }
    if is_member {
      filtered.push(team)
    }
  }
  filtered
}

///|
pub fn team_role_for_bot(team : @contracts.TeamRecord, bot_id : String) -> String {
  if team.lead_bot_id == bot_id {
    "Lead"
  } else {
    "Worker"
  }
}

///|
pub fn team_name_or_id(
  teams : Array[@contracts.TeamRecord],
  team_id : String,
) -> String {
  for team in teams {
    if team.id == team_id {
      return team.name
    }
  }
  team_id
}

///|
pub fn team_tasks_for(
  tasks : Array[@contracts.TaskRecord],
  team_id : String,
) -> Array[@contracts.TaskRecord] {
  let filtered : Array[@contracts.TaskRecord] = []
  for task in tasks {
    if task.team_id == team_id {
      filtered.push(task)
    }
  }
  filtered
}

///|
/// Tasks page filter sentinel. Empty means "all"; this sentinel means Tasks
/// without a Team. A concrete Team id shows only that Team's materialized
/// Tasks.
pub const TASK_TEAM_FILTER_UNASSIGNED : String = "__unassigned__"

///|
pub fn task_matches_team_filter(
  task : @contracts.TaskRecord,
  filter : String,
) -> Bool {
  if filter == "" {
    true
  } else if filter == TASK_TEAM_FILTER_UNASSIGNED {
    task.team_id == ""
  } else {
    task.team_id == filter
  }
}

///|
pub fn tasks_for_team_filter(
  tasks : Array[@contracts.TaskRecord],
  filter : String,
) -> Array[@contracts.TaskRecord] {
  let filtered : Array[@contracts.TaskRecord] = []
  for task in tasks {
    if task_matches_team_filter(task, filter) {
      filtered.push(task)
    }
  }
  filtered
}

///|
fn team_task_rank(status : String) -> Int {
  match status {
    @contracts.TASK_STATUS_WAITING_OWNER
    | @contracts.TASK_STATUS_WAITING_APPROVAL
    | @contracts.TASK_STATUS_BLOCKED => 0
    @contracts.TASK_STATUS_RUNNING | @contracts.TASK_STATUS_READY => 1
    @contracts.TASK_STATUS_PLANNED | @contracts.TASK_STATUS_DRAFT => 2
    _ => 3
  }
}

///|
pub fn team_tasks_sorted(
  tasks : Array[@contracts.TaskRecord],
) -> Array[@contracts.TaskRecord] {
  let sorted = tasks.copy()
  let mut index = 1
  while index < sorted.length() {
    let current = sorted[index]
    let mut position = index
    while position > 0 {
      let previous = sorted[position - 1]
      let current_rank = team_task_rank(current.status)
      let previous_rank = team_task_rank(previous.status)
      let before = current_rank < previous_rank ||
        (current_rank == previous_rank &&
          (current.updated_at > previous.updated_at ||
            (current.updated_at == previous.updated_at &&
              current.id < previous.id)))
      if !before {
        break
      }
      sorted[position] = previous
      position = position - 1
    }
    sorted[position] = current
    index = index + 1
  }
  sorted
}

///|
pub fn team_selected_team(state : TeamState) -> @contracts.TeamRecord? {
  team_by_id(state.teams, state.selected)
}

///|
pub fn team_selected_plan(state : TeamState) -> @contracts.PlanRecord? {
  let mut found : @contracts.PlanRecord? = None
  for plan in state.plans {
    let eligible = state.plan_version == 0 || plan.version == state.plan_version
    if eligible {
      let newer = match found {
        None => true
        Some(previous) => plan.version > previous.version
      }
      if newer {
        found = Some(plan)
      }
    }
  }
  found
}

///|
pub fn team_latest_plan(
  plans : Array[@contracts.PlanRecord],
) -> @contracts.PlanRecord? {
  let mut found : @contracts.PlanRecord? = None
  for plan in plans {
    let newer = match found {
      None => true
      Some(previous) => plan.version > previous.version
    }
    if newer {
      found = Some(plan)
    }
  }
  found
}

///|
/// The pending `plan_approval` Decision that belongs to a Plan. It is looked
/// up from `decision.list` because `plan.propose` does not write the decision
/// id back into the immutable Plan record.
pub fn team_plan_decision(
  decisions : Array[@contracts.DecisionRecord],
  team_id : String,
  plan_id : String,
) -> @contracts.DecisionRecord? {
  let mut found : @contracts.DecisionRecord? = None
  for decision in decisions {
    if decision.kind == @contracts.DECISION_KIND_PLAN_APPROVAL &&
      decision.status == @contracts.DECISION_STATUS_PENDING &&
      decision.team_id == team_id &&
      decision.plan_id == plan_id {
      found = Some(decision)
    }
  }
  found
}

///|
pub fn team_budget_decision(
  decisions : Array[@contracts.DecisionRecord],
  team_id : String,
) -> @contracts.DecisionRecord? {
  let mut found : @contracts.DecisionRecord? = None
  for decision in decisions {
    if decision.kind == @contracts.DECISION_KIND_BUDGET &&
      decision.status == @contracts.DECISION_STATUS_PENDING &&
      decision.team_id == team_id {
      found = Some(decision)
    }
  }
  found
}

///|
pub fn team_merge_decision(
  decisions : Array[@contracts.DecisionRecord],
  team_id : String,
) -> @contracts.DecisionRecord? {
  let mut found : @contracts.DecisionRecord? = None
  for decision in decisions {
    if decision.kind == @contracts.DECISION_KIND_MERGE_CONFLICT &&
      decision.status == @contracts.DECISION_STATUS_PENDING &&
      decision.team_id == team_id {
      found = Some(decision)
    }
  }
  found
}

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------

///|
fn team_pad2(value : Int) -> String {
  if value < 10 {
    "0" + value.to_string()
  } else {
    value.to_string()
  }
}

///|
pub fn team_format_wall(ms : Int64) -> String {
  if ms >= 60_000L {
    (ms / 60_000L).to_string() + "m"
  } else {
    (ms / 1_000L).to_string() + "s"
  }
}

///|
pub fn team_format_tokens(tokens : Int64) -> String {
  if tokens >= 1_000_000L {
    (tokens / 1_000_000L).to_string() + "M"
  } else if tokens >= 1_000L {
    (tokens / 1_000L).to_string() + "k"
  } else {
    tokens.to_string()
  }
}

///|
pub fn team_format_cost(micros : Int64) -> String {
  let dollars = micros / 1_000_000L
  let cents = (micros % 1_000_000L) / 10_000L
  "$" + dollars.to_string() + "." + team_pad2(cents.to_int())
}

///|
pub fn team_budget_numbers(view : TeamBudgetView, lang : Lang) -> String {
  if !view.registered() {
    return tr(lang, "Budget not registered", "预算未登记")
  }
  let used = view.used()
  team_format_wall(used.wall_ms) +
  " / " +
  team_format_wall(view.cap.wall_ms) +
  " wall   ·   " +
  team_format_tokens(used.model_tokens) +
  " / " +
  team_format_tokens(view.cap.model_tokens) +
  " tok   ·   " +
  team_format_cost(used.cost_micros) +
  " / " +
  team_format_cost(view.cap.cost_micros)
}

// ---------------------------------------------------------------------------
// JSON parsing
// ---------------------------------------------------------------------------

///|
pub fn parse_team_result(
  json : @json.Json,
) -> Result[@contracts.TeamRecord, String] {
  let object = match @contracts.as_object(json) {
    Some(value) => value
    None => return Err("team.get result is not an object")
  }
  let value = match object.get("team") {
    Some(found) => found
    None => return Err("team.get result has no team")
  }
  match @contracts.team_from_json(value) {
    Some(record) => Ok(record)
    None => Err("corrupt team record")
  }
}

///|
fn parse_budget_object(json : @json.Json) -> TeamBudgetView? {
  let object = match @contracts.as_object(json) {
    Some(value) => value
    None => return None
  }
  let cap = match object.get("cap") {
    Some(value) =>
      match @contracts.budget_usage_from_json(value) {
        Some(parsed) => parsed
        None => @contracts.BudgetUsage::new()
      }
    None => @contracts.BudgetUsage::new()
  }
  let reserved = match object.get("reserved") {
    Some(value) =>
      match @contracts.budget_usage_from_json(value) {
        Some(parsed) => parsed
        None => @contracts.BudgetUsage::new()
      }
    None => @contracts.BudgetUsage::new()
  }
  let spent = match object.get("spent") {
    Some(value) =>
      match @contracts.budget_usage_from_json(value) {
        Some(parsed) => parsed
        None => @contracts.BudgetUsage::new()
      }
    None => @contracts.BudgetUsage::new()
  }
  let remaining = match object.get("remaining") {
    Some(value) =>
      match @contracts.budget_usage_from_json(value) {
        Some(parsed) => parsed
        None => @contracts.BudgetUsage::new()
      }
    None => @contracts.BudgetUsage::new()
  }
  Some({
    cap,
    reserved,
    spent,
    remaining,
    warning_percent: @contracts.int_field_or(object, "warning_percent", 80),
  })
}

///|
pub fn parse_team_budget_result(
  json : @json.Json,
) -> Result[TeamBudgetView, String] {
  match parse_budget_object(json) {
    Some(view) => Ok(view)
    None => Err("budget.get result is not an object")
  }
}

///|
pub fn parse_team_run_status_result(
  json : @json.Json,
) -> Result[TeamRunStatusView, String] {
  let object = match @contracts.as_object(json) {
    Some(value) => value
    None => return Err("team.run.status result is not an object")
  }
  let plan = match object.get("plan") {
    Some(value) =>
      match @contracts.as_object(value) {
        Some(parsed) => parsed
        None => return Err("team.run.status plan is not an object")
      }
    None => return Err("team.run.status result has no plan")
  }
  let blocked : Map[String, String] = Map([])
  match object.get("blocked") {
    Some(@json.Json::Array(values)) =>
      for value in values {
        match @contracts.as_object(value) {
          Some(item) =>
            blocked.set(
              @contracts.string_field_or(item, "task_id", ""),
              @contracts.string_field_or(item, "reason", ""),
            )
          None => ()
        }
      }
    _ => ()
  }
  Ok({
    plan_id: @contracts.string_field_or(plan, "plan_id", ""),
    plan_version: @contracts.int_field_or(plan, "plan_version", 0),
    status: @contracts.string_field_or(plan, "status", ""),
    hash: @contracts.string_field_or(plan, "hash", ""),
    ready: match object.get("ready") {
      Some(@json.Json::Array(values)) => {
        let out : Array[String] = []
        for value in values {
          match @contracts.as_string(value) {
            Some(text) => out.push(text)
            None => ()
          }
        }
        out
      }
      _ => []
    },
    running: match object.get("running") {
      Some(@json.Json::Array(values)) => {
        let out : Array[String] = []
        for value in values {
          match @contracts.as_string(value) {
            Some(text) => out.push(text)
            None => ()
          }
        }
        out
      }
      _ => []
    },
    blocked,
  })
}

///|
fn parse_evidence_item(json : @json.Json) -> TeamEvidenceView? {
  let object = match @contracts.as_object(json) {
    Some(value) => value
    None => return None
  }
  Some({
    task_id: @contracts.string_field_or(object, "task_id", ""),
    run_id: @contracts.string_field_or(object, "run_id", ""),
    id: @contracts.string_field_or(object, "id", ""),
    name: @contracts.string_field_or(object, "name", ""),
    kind: @contracts.string_field_or(object, "kind", ""),
    command: @contracts.string_field_or(object, "command", ""),
    exit_code: @contracts.int_field_or(object, "exit_code", -1),
    passed: @contracts.bool_field_or(object, "passed", false),
    waived: @contracts.bool_field_or(object, "waived", false),
    artifact_id: @contracts.string_field_or(object, "artifact_id", ""),
    excerpt: @contracts.string_field_or(object, "excerpt", ""),
  })
}

///|
fn parse_worktree_item(json : @json.Json) -> TeamWorktreeView? {
  let object = match @contracts.as_object(json) {
    Some(value) => value
    None => return None
  }
  Some({
    task_id: @contracts.string_field_or(object, "task_id", ""),
    run_id: @contracts.string_field_or(object, "run_id", ""),
    id: @contracts.string_field_or(object, "id", ""),
    branch: @contracts.string_field_or(object, "branch", ""),
    path: @contracts.string_field_or(object, "path", ""),
    base: @contracts.string_field_or(object, "base", ""),
    state: @contracts.string_field_or(object, "state", ""),
  })
}

///|
fn parse_blocker(json : @json.Json) -> TeamBlockerView? {
  let object = match @contracts.as_object(json) {
    Some(value) => value
    None => return None
  }
  Some({
    kind: @contracts.string_field_or(object, "kind", ""),
    task_id: @contracts.string_field_or(object, "task_id", ""),
    message: @contracts.string_field_or(object, "message", ""),
  })
}

///|
/// Parse `review.get` / `review.request` output. The host returns the durable
/// records plus an evidence/artifact/worktree/budget snapshot; the UI renders
/// that snapshot instead of treating a green Run exit as evidence.
pub fn parse_team_review_result(
  json : @json.Json,
) -> Result[TeamReviewView, String] {
  let outer = match @contracts.as_object(json) {
    Some(value) => value
    None => return Err("review.get result is not an object")
  }
  let review_json = match outer.get("review") {
    Some(value) => value
    None => return Err("review.get result has no review")
  }
  let review = match @contracts.as_object(review_json) {
    Some(value) => value
    None => return Err("review is not an object")
  }
  let team = match review.get("team") {
    Some(value) =>
      match @contracts.team_from_json(value) {
        Some(record) => record
        None => return Err("review has a corrupt team")
      }
    None => return Err("review has no team")
  }
  let plan = match review.get("plan") {
    None => None
    Some(value) =>
      match @contracts.plan_from_json(value) {
        Some(record) => Some(record)
        None => None
      }
  }
  let tasks : Array[@contracts.TaskRecord] = []
  match review.get("tasks") {
    Some(@json.Json::Array(values)) =>
      for value in values {
        match @contracts.task_from_json(value) {
          Some(record) => tasks.push(record)
          None => return Err("review has a corrupt task")
        }
      }
    _ => ()
  }
  let runs : Array[@contracts.RunRecord] = []
  match review.get("runs") {
    Some(@json.Json::Array(values)) =>
      for value in values {
        match @contracts.run_from_json(value) {
          Some(record) => runs.push(record)
          None => return Err("review has a corrupt run")
        }
      }
    _ => ()
  }
  let handoffs : Array[@contracts.HandoffRecord] = []
  match review.get("handoffs") {
    Some(@json.Json::Array(values)) =>
      for value in values {
        match @contracts.handoff_from_json(value) {
          Some(record) => handoffs.push(record)
          None => return Err("review has a corrupt handoff")
        }
      }
    _ => ()
  }
  let decisions : Array[@contracts.DecisionRecord] = []
  match review.get("decisions") {
    Some(@json.Json::Array(values)) =>
      for value in values {
        match @contracts.decision_from_json(value) {
          Some(record) => decisions.push(record)
          None => return Err("review has a corrupt decision")
        }
      }
    _ => ()
  }
  let evidence : Array[TeamEvidenceView] = []
  let worktrees : Array[TeamWorktreeView] = []
  let diffs : Array[TeamRunDiffView] = []
  let mut budget : TeamBudgetView? = None
  let blockers : Array[TeamBlockerView] = []
  match review.get("sections") {
    Some(value) =>
      match @contracts.as_object(value) {
        Some(sections) => {
          match sections.get("evidence") {
            Some(@json.Json::Array(values)) =>
              for value in values {
                match parse_evidence_item(value) {
                  Some(item) => evidence.push(item)
                  None => ()
                }
              }
            _ => ()
          }
          match sections.get("worktrees") {
            Some(@json.Json::Array(values)) =>
              for value in values {
                match parse_worktree_item(value) {
                  Some(item) => worktrees.push(item)
                  None => ()
                }
              }
            _ => ()
          }
          match sections.get("budget") {
            Some(value) => budget = parse_budget_object(value)
            None => ()
          }
          match sections.get("runs") {
            Some(@json.Json::Array(values)) =>
              for value in values {
                match @contracts.as_object(value) {
                  Some(item) => {
                    let run_id = match item.get("run") {
                      Some(run_json) =>
                        match @contracts.run_from_json(run_json) {
                          Some(run) => run.id
                          None => ""
                        }
                      None => ""
                    }
                    let task_id = match item.get("run") {
                      Some(run_json) =>
                        match @contracts.run_from_json(run_json) {
                          Some(run) => run.task_id
                          None => ""
                        }
                      None => ""
                    }
                    diffs.push({
                      run_id,
                      task_id,
                      diff: @contracts.string_field_or(item, "diff", ""),
                    })
                  }
                  None => ()
                }
              }
            _ => ()
          }
        }
        None => ()
      }
    None => ()
  }
  match review.get("blockers") {
    Some(@json.Json::Array(values)) =>
      for value in values {
        match parse_blocker(value) {
          Some(item) => blockers.push(item)
          None => ()
        }
      }
    _ => ()
  }
  Ok({
    team_id: @contracts.string_field_or(review, "team_id", ""),
    plan_id: @contracts.string_field_or(review, "plan_id", ""),
    plan_version: @contracts.int_field_or(review, "plan_version", 0),
    plan_hash: @contracts.string_field_or(review, "plan_hash", ""),
    review_hash: @contracts.string_field_or(review, "review_hash", ""),
    state: @contracts.string_field_or(review, "state", ""),
    stale: @contracts.bool_field_or(review, "stale", false),
    review_decision_id: @contracts.string_field_or(
      review,
      "review_decision_id",
      "",
    ),
    team,
    plan,
    tasks,
    runs,
    handoffs,
    decisions,
    evidence,
    worktrees,
    diffs,
    budget,
    blockers,
  })
}

// ---------------------------------------------------------------------------
// Review summary helpers
// ---------------------------------------------------------------------------

///|
pub fn team_review_succeeded(review : TeamReviewView) -> Int {
  let mut count = 0
  for task in review.tasks {
    if task.status == @contracts.TASK_STATUS_SUCCEEDED {
      count = count + 1
    }
  }
  count
}

///|
pub fn team_review_verified(review : TeamReviewView) -> Int {
  let mut count = 0
  for item in review.evidence {
    if item.passed || item.waived {
      count = count + 1
    }
  }
  count
}

///|
pub fn team_review_handoffs_accepted(review : TeamReviewView) -> Int {
  let mut count = 0
  for handoff in review.handoffs {
    if handoff.status == @contracts.HANDOFF_STATUS_ACCEPTED {
      count = count + 1
    }
  }
  count
}

///|
pub fn team_review_blocking_questions(review : TeamReviewView) -> Int {
  let mut count = 0
  for handoff in review.handoffs {
    for question in handoff.open_questions {
      if question.blocking {
        count = count + 1
      }
    }
  }
  count
}

///|
pub fn team_review_can_submit(review : TeamReviewView) -> Bool {
  review.stale == false &&
  (review.state == "ready" || review.state == "changes_requested")
}

// ---------------------------------------------------------------------------
// Scene data for screenshots and widget tests
// ---------------------------------------------------------------------------

fn scene_team_bot(
  id : String,
  name : String,
) -> @contracts.BotRecord {
  @contracts.BotRecord::new(
    id~,
    org_id=@contracts.ORG_LOCAL,
    name~,
    created_at="2026-01-01T00:00:00Z",
  )
}

fn scene_team_task(
  id : String,
  title : String,
  status : String,
  node_id : String,
  assignee : String,
  depends_on : Array[String],
  failure_kind : String,
  updated_at : String,
) -> @contracts.TaskRecord {
  let record = @contracts.TaskRecord::new(
    id~,
    title~,
    goal=title,
    parent_id="",
    project_id="prj_scene",
    agent_id="",
    workspace_id="wsp_scene",
    verify=["moon test"],
    created_at="2026-01-02T00:00:00Z",
    status~,
    team_id="tm_scene",
    plan_id="pln_scene",
    plan_node_id=node_id,
    assignee_bot_id=assignee,
    depends_on~,
    acceptance=["CI is green"],
    evidence_required=["test output"],
    handoff_required=depends_on.length() > 0,
    risk=@contracts.TEAM_RISK_LOW,
    plan_version=2,
    failure_kind~,
  )
  { ..record, updated_at: updated_at }
}

///|
/// `MONEXUS_SCENE_TEAM=demo` seeds a deterministic cockpit; `plan` opens the
/// Plan tab and `review` seeds terminal Tasks plus the Review sheet. No scene
/// writes to the host.
pub fn scene_team_state(variant : String) -> TeamState {
  let lead = scene_team_bot("bot_scene_lead", "Planner")
  let builder = scene_team_bot("bot_scene_builder", "Builder")
  let reviewer = scene_team_bot("bot_scene_reviewer", "Reviewer")
  let budget = @contracts.BudgetPolicy::new(
    wall_ms=1_800_000L,
    model_tokens=120_000L,
    cost_micros=6_000_000L,
  )
  let policy = @contracts.TeamPolicy::new()
  let team = @contracts.TeamRecord::new(
    id="tm_scene",
    org_id=@contracts.ORG_LOCAL,
    project_id="prj_scene",
    workspace_id="wsp_scene",
    name="Fix CI",
    goal="Reproduce the red CI, fix it, and verify the fix independently.",
    lead_bot_id=lead.id,
    member_bot_ids=[lead.id, builder.id, reviewer.id],
    budget~,
    policy~,
    created_at="2026-01-01T00:00:00Z",
  )
  let node_budget = @contracts.BudgetPolicy::new(
    wall_ms=600_000L,
    model_tokens=40_000L,
    cost_micros=2_000_000L,
  )
  let nodes = [
    @contracts.PlanNode::new(
      node_id="n1",
      title="Reproduce CI failure",
      goal="Run the failing job and capture the log.",
      assignee_bot_id=builder.id,
      depends_on=[],
      acceptance=["failure log captured"],
      evidence_required=["repro log"],
      budget=node_budget,
      risk=@contracts.TEAM_RISK_LOW,
    ),
    @contracts.PlanNode::new(
      node_id="n2",
      title="Fix the failing test",
      goal="Patch the regression and keep the suite green.",
      assignee_bot_id=builder.id,
      depends_on=["n1"],
      acceptance=["CI green"],
      evidence_required=["test output"],
      budget=node_budget,
      risk=@contracts.TEAM_RISK_LOW,
      handoff_required=true,
    ),
    @contracts.PlanNode::new(
      node_id="n3",
      title="Verify independently",
      goal="Re-run the suite in a clean worktree.",
      assignee_bot_id=reviewer.id,
      depends_on=["n2"],
      acceptance=["independent verify passes"],
      evidence_required=["verify output"],
      budget=node_budget,
      risk=@contracts.TEAM_RISK_MEDIUM,
      handoff_required=true,
    ),
  ]
  let edges = [
    @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2"),
    @contracts.PlanEdge::new(from_node_id="n2", to_node_id="n3"),
  ]
  let plan_budget = @contracts.BudgetPolicy::new(
    wall_ms=1_800_000L,
    model_tokens=120_000L,
    cost_micros=6_000_000L,
  )
  let base_plan = @contracts.PlanRecord::new(
    id="pln_scene",
    team_id=team.id,
    version=2,
    goal=team.goal,
    nodes~,
    edges~,
    budget=plan_budget,
    risk=@contracts.TEAM_RISK_LOW,
    created_by_bot_id=lead.id,
    created_at="2026-01-02T00:00:00Z",
    status=@contracts.PLAN_STATUS_APPROVED,
    approved_by="owner",
    decision_id="dec_scene_approve",
    approved_at="2026-01-02T00:01:00Z",
  )
  let plan = { ..base_plan, hash: @contracts.plan_compute_hash(base_plan), }
  let review_mode = variant == "review"
  let tasks = [
    scene_team_task(
      "tsk_scene_n1",
      "Reproduce CI failure",
      @contracts.TASK_STATUS_SUCCEEDED,
      "n1",
      builder.id,
      [],
      "",
      "2026-01-02T00:10:00Z",
    ),
    scene_team_task(
      "tsk_scene_n2",
      "Fix the failing test",
      if review_mode {
        @contracts.TASK_STATUS_SUCCEEDED
      } else {
        @contracts.TASK_STATUS_BLOCKED
      },
      "n2",
      builder.id,
      ["n1"],
      if review_mode { "" } else { "handoff_missing" },
      "2026-01-02T00:20:00Z",
    ),
    scene_team_task(
      "tsk_scene_n3",
      "Verify independently",
      if review_mode {
        @contracts.TASK_STATUS_SUCCEEDED
      } else {
        @contracts.TASK_STATUS_PLANNED
      },
      "n3",
      reviewer.id,
      ["n2"],
      "",
      "2026-01-02T00:30:00Z",
    ),
  ]
  let evidence = [
    {
      task_id: "tsk_scene_n1",
      run_id: "run_scene_n1",
      id: "evd_scene_n1",
      name: "repro",
      kind: "verify",
      command: "moon test --target native",
      exit_code: 1,
      passed: true,
      waived: false,
      artifact_id: "art_scene_n1",
      excerpt: "expected failure reproduced",
    },
    {
      task_id: "tsk_scene_n2",
      run_id: "run_scene_n2",
      id: "evd_scene_n2",
      name: "tests",
      kind: "verify",
      command: "moon test --target native",
      exit_code: 0,
      passed: true,
      waived: false,
      artifact_id: "art_scene_n2",
      excerpt: "48 tests passed",
    },
    {
      task_id: "tsk_scene_n3",
      run_id: "run_scene_n3",
      id: "evd_scene_n3",
      name: "independent verify",
      kind: "verify",
      command: "moon test --target native",
      exit_code: 0,
      passed: true,
      waived: false,
      artifact_id: "art_scene_n3",
      excerpt: "48 tests passed in a clean worktree",
    },
  ]
  let handoffs = [
    @contracts.HandoffRecord::new(
      id="hnd_scene_1",
      team_id=team.id,
      plan_id=plan.id,
      from_task_id="tsk_scene_n1",
      to_task_id="tsk_scene_n2",
      from_bot_id=builder.id,
      to_bot_id=builder.id,
      summary="Repro log and failing test captured.",
      verification=@contracts.HandoffVerification::new(
        status=@contracts.HANDOFF_VERIFICATION_VERIFIED,
        evidence_ids=["evd_scene_n1"],
        commands=["moon test --target native"],
      ),
      created_at="2026-01-02T00:11:00Z",
      status=@contracts.HANDOFF_STATUS_ACCEPTED,
      accepted_at="2026-01-02T00:12:00Z",
      accepted_by="owner",
      hash="sha256:scene1",
    ),
    @contracts.HandoffRecord::new(
      id="hnd_scene_2",
      team_id=team.id,
      plan_id=plan.id,
      from_task_id="tsk_scene_n2",
      to_task_id="tsk_scene_n3",
      from_bot_id=builder.id,
      to_bot_id=reviewer.id,
      summary="Fix patch and green test output.",
      verification=@contracts.HandoffVerification::new(
        status=@contracts.HANDOFF_VERIFICATION_VERIFIED,
        evidence_ids=["evd_scene_n2"],
        commands=["moon test --target native"],
      ),
      created_at="2026-01-02T00:21:00Z",
      status=@contracts.HANDOFF_STATUS_ACCEPTED,
      accepted_at="2026-01-02T00:22:00Z",
      accepted_by="owner",
      hash="sha256:scene2",
    ),
  ]
  let decisions = [
    @contracts.DecisionRecord::new(
      id="dec_scene_plan",
      kind=@contracts.DECISION_KIND_PLAN_APPROVAL,
      title="Approve Plan v2: Fix CI",
      detail="nodes=3 edges=2 risk=low",
      session_id="",
      agent_id="",
      options=[
        @contracts.DecisionOption::new(
          option_id="approve",
          name="Approve",
          kind="allow_once",
        ),
        @contracts.DecisionOption::new(
          option_id="request_changes",
          name="Request changes",
          kind="allow_once",
        ),
        @contracts.DecisionOption::new(
          option_id="reject",
          name="Reject",
          kind="reject_once",
        ),
      ],
      created_at="2026-01-02T00:01:00Z",
    ).with_team_scope(
      team_id=team.id,
      plan_id=plan.id,
      plan_hash=plan.hash,
    ),
  ]
  let budget_view = {
    cap: @contracts.BudgetUsage::new(
      wall_ms=1_800_000L,
      model_tokens=120_000L,
      cost_micros=6_000_000L,
    ),
    reserved: @contracts.BudgetUsage::new(),
    spent: @contracts.BudgetUsage::new(
      wall_ms=1_296_000L,
      model_tokens=50_400L,
      cost_micros=1_840_000L,
    ),
    remaining: @contracts.BudgetUsage::new(
      wall_ms=504_000L,
      model_tokens=69_600L,
      cost_micros=4_160_000L,
    ),
    warning_percent: 80,
  }
  let run_status = {
    plan_id: plan.id,
    plan_version: plan.version,
    status: plan.status,
    hash: plan.hash,
    ready: [],
    running: if review_mode { [] } else { ["tsk_scene_n2"] },
    blocked: if review_mode {
      Map([])
    } else {
      Map([("tsk_scene_n2", "handoff_missing")])
    },
  }
  let review = {
    team_id: team.id,
    plan_id: plan.id,
    plan_version: plan.version,
    plan_hash: plan.hash,
    review_hash: "sha256:scene",
    state: if review_mode { "ready" } else { "not_ready" },
    stale: false,
    review_decision_id: "",
    team,
    plan: Some(plan),
    tasks,
    runs: [],
    handoffs,
    decisions,
    evidence: if review_mode { evidence } else { [evidence[0], evidence[1]] },
    worktrees: [
      {
        task_id: "tsk_scene_n1",
        run_id: "run_scene_n1",
        id: "wt_scene_1",
        branch: "monexus/run_scene_n1",
        path: "/tmp/monexus/run_scene_n1",
        base: "e610874",
        state: "active",
      },
      {
        task_id: "tsk_scene_n2",
        run_id: "run_scene_n2",
        id: "wt_scene_2",
        branch: "monexus/run_scene_n2",
        path: "/tmp/monexus/run_scene_n2",
        base: "e610874",
        state: "active",
      },
      {
        task_id: "tsk_scene_n3",
        run_id: "run_scene_n3",
        id: "wt_scene_n3",
        branch: "monexus/run_scene_n3",
        path: "/tmp/monexus/run_scene_n3",
        base: "e610874",
        state: "active",
      },
    ],
    diffs: [
      {
        run_id: "run_scene_n1",
        task_id: "tsk_scene_n1",
        diff: "",
      },
      {
        run_id: "run_scene_n2",
        task_id: "tsk_scene_n2",
        diff: "@@ -12,6 +12,8 @@\n-  assert_eq(total, 3)\n+  assert_eq(total, 4)\n",
      },
      {
        run_id: "run_scene_n3",
        task_id: "tsk_scene_n3",
        diff: "",
      },
    ],
    budget: Some(budget_view),
    blockers: if review_mode { [] } else { [
      {
        kind: "handoff_missing",
        task_id: "tsk_scene_n2",
        message: "Handoff from n1 is not accepted",
      },
    ] },
  }
  {
    teams: [team],
    teams_loaded: true,
    teams_error: "",
    selected: team.id,
    plans: [plan],
    plans_team: team.id,
    plans_error: "",
    plan_version: 2,
    run_status: Some(run_status),
    run_status_error: "",
    budget: Some(budget_view),
    budget_error: "",
    handoffs: handoffs,
    handoffs_team: team.id,
    decisions,
    review: if variant == "review" || variant == "demo" {
      Some(review)
    } else {
      None
    },
    review_loading: false,
    review_error: "",
    tab: if variant == "plan" { TeamPlan } else { TeamWorkReview },
    view: TeamBoard,
    selected_task: if variant == "plan" { "" } else { "tsk_scene_n2" },
    review_open: variant == "review",
    action_text: "",
    action_error: "",
    action_notice: "",
    review_when_ready: false,
    review_plan_id: "",
    draft: TeamDraft::new(),
  }
}

///|
/// Scene bots for the Team cockpit. Kept here so a Team screenshot does not
/// depend on `MONEXUS_SCENE_BOTS` also being set.
pub fn scene_team_bots() -> Array[@contracts.BotRecord] {
  [
    scene_team_bot("bot_scene_lead", "Planner"),
    scene_team_bot("bot_scene_builder", "Builder"),
    scene_team_bot("bot_scene_reviewer", "Reviewer"),
  ]
}

///|
/// Scene Project used by the cockpit's Team header.
pub fn scene_team_project() -> @contracts.ProjectRecord {
  @contracts.ProjectRecord::new(
    id="prj_scene",
    name="MoNexus",
    repo_url="https://github.com/wzzc-dev/MoNexus",
    default_branch="main",
    verify=["moon test --target native"],
    created_at="2026-01-01T00:00:00Z",
  )
}

///|
/// Scene workspace matching the cockpit Team. Local and git-backed so the
/// header can paint a real execution target without a host.
pub fn scene_team_workspace() -> @contracts.WorkspaceRecord {
  {
    id: "wsp_scene",
    machine_id: "",
    kind: "local",
    root: "/Users/scene/Code/MoNexus",
    name: "monexus",
    git_root: "/Users/scene/Code/MoNexus",
    is_git: true,
    state: "open",
    created_at: "2026-01-01T00:00:00Z",
    updated_at: "2026-01-01T00:00:00Z",
  }
}

