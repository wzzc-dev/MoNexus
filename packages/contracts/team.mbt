///|
/// Team Lite contracts (ADR-0020 / ADR-0021).
///
/// A Team is a collaboration group of Bots. A Plan is an immutable, versioned
/// DAG proposal. A Handoff is the structured, verifiable transfer across two
/// Bot-owned Tasks. Review is a projection and deliberately has no record here.
///
/// All validation in this file is pure. The host is responsible for checking
/// that referenced Projects/Bots/Tasks actually exist and are active before it
/// persists a record.

// ---------------------------------------------------------------------------
// State labels and limits
// ---------------------------------------------------------------------------

pub const TEAM_STATUS_ACTIVE : String = "active"

pub const TEAM_STATUS_ARCHIVED : String = "archived"

///|
/// Optimistic write outcome for Team updates. A version conflict writes no
/// event and no projection change.
pub(all) enum TeamWriteOutcome {
  TeamApplied
  TeamNotFound
  TeamVersionConflict
}

pub const TEAM_MEMBER_STATE_ACTIVE : String = "active"

pub const TEAM_MEMBER_STATE_REMOVED : String = "removed"

pub const PLAN_STATUS_PROPOSED : String = "proposed"

pub const PLAN_STATUS_APPROVED : String = "approved"

pub const PLAN_STATUS_REJECTED : String = "rejected"

pub const PLAN_STATUS_SUPERSEDED : String = "superseded"

pub const PLAN_STATUS_WITHDRAWN : String = "withdrawn"

pub const HANDOFF_STATUS_DRAFT : String = "draft"

pub const HANDOFF_STATUS_SUBMITTED : String = "submitted"

pub const HANDOFF_STATUS_ACCEPTED : String = "accepted"

pub const HANDOFF_STATUS_REJECTED : String = "rejected"

pub const HANDOFF_STATUS_SUPERSEDED : String = "superseded"

pub const HANDOFF_VERIFICATION_UNVERIFIED : String = "unverified"

pub const HANDOFF_VERIFICATION_VERIFIED : String = "verified"

pub const HANDOFF_VERIFICATION_FAILED : String = "failed"

pub const HANDOFF_VERIFICATION_WAIVED : String = "waived"

pub const TEAM_RISK_LOW : String = "low"

pub const TEAM_RISK_MEDIUM : String = "medium"

pub const TEAM_RISK_HIGH : String = "high"

pub const DECISION_OPTION_REQUEST_CHANGES : String = "request_changes"

pub const DECISION_OPTION_REJECT : String = "reject"

pub const DECISION_OPTION_TOP_UP : String = "top_up"

pub const DECISION_OPTION_CANCEL : String = "cancel"

pub const DECISION_OPTION_TERMINATE : String = "terminate"

pub const TEAM_MERGE_MODE_HOST : String = "host_merge"

pub const TEAM_MERGE_MODE_MANUAL : String = "manual"

pub const TEAM_MEMBER_LIMIT : Int = 8

pub const TEAM_TASK_LIMIT : Int = 20

pub const TEAM_PLAN_NODE_LIMIT : Int = 20

pub const TEAM_PLAN_EDGE_LIMIT : Int = 64

pub const TEAM_NODE_DEPENDENCY_LIMIT : Int = 8

pub const TEAM_NODE_VERIFY_LIMIT : Int = 8

pub const TEAM_NODE_VERIFY_COMMAND_LIMIT : Int = 1000

pub const TEAM_HANDOFF_TEXT_LIMIT : Int = 32_768

pub const TEAM_HANDOFF_SUMMARY_LIMIT : Int = 8_000

pub const TEAM_NAME_LIMIT : Int = 80

pub const TEAM_GOAL_LIMIT : Int = 4_000

// ---------------------------------------------------------------------------
// Budget
// ---------------------------------------------------------------------------

///|
/// Budget caps in the three ADR-0021 dimensions. A zero cap means "not
/// bounded in this dimension"; `warning_percent` is the single warning
/// threshold (default 80).
pub(all) struct BudgetPolicy {
  wall_ms : Int64
  model_tokens : Int64
  cost_micros : Int64
  warning_percent : Int
}

///|
pub fn BudgetPolicy::new(
  wall_ms~ : Int64,
  model_tokens~ : Int64,
  cost_micros~ : Int64,
  warning_percent~ : Int = 80,
) -> BudgetPolicy {
  { wall_ms, model_tokens, cost_micros, warning_percent }
}

///|
pub fn BudgetPolicy::to_json(self : BudgetPolicy) -> @json.Json {
  json_object([
    ("wall_ms", json_int64(self.wall_ms)),
    ("model_tokens", json_int64(self.model_tokens)),
    ("cost_micros", json_int64(self.cost_micros)),
    ("warning_percent", json_int(self.warning_percent)),
  ])
}

///|
pub fn team_budget_from_json(json : @json.Json) -> BudgetPolicy? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  Some({
    wall_ms: int64_field_or(object, "wall_ms", 0L),
    model_tokens: int64_field_or(object, "model_tokens", 0L),
    cost_micros: int64_field_or(object, "cost_micros", 0L),
    warning_percent: int_field_or(object, "warning_percent", 80),
  })
}

///|
pub fn BudgetPolicy::is_non_negative(self : BudgetPolicy) -> Bool {
  self.wall_ms >= 0L &&
  self.model_tokens >= 0L &&
  self.cost_micros >= 0L
}

///|
pub fn BudgetPolicy::is_zero(self : BudgetPolicy) -> Bool {
  self.wall_ms == 0L &&
  self.model_tokens == 0L &&
  self.cost_micros == 0L
}

///|
/// A measured/aggregated amount in the same three ADR-0021 dimensions.
/// Unlike `BudgetPolicy`, a usage carries no warning threshold.
pub(all) struct BudgetUsage {
  wall_ms : Int64
  model_tokens : Int64
  cost_micros : Int64
}

///|
pub fn BudgetUsage::new(
  wall_ms~ : Int64 = 0L,
  model_tokens~ : Int64 = 0L,
  cost_micros~ : Int64 = 0L,
) -> BudgetUsage {
  { wall_ms, model_tokens, cost_micros }
}

///|
pub fn BudgetUsage::to_json(self : BudgetUsage) -> @json.Json {
  json_object([
    ("wall_ms", json_int64(self.wall_ms)),
    ("model_tokens", json_int64(self.model_tokens)),
    ("cost_micros", json_int64(self.cost_micros)),
  ])
}

///|
pub fn budget_usage_from_json(json : @json.Json) -> BudgetUsage? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  Some({
    wall_ms: int64_field_or(object, "wall_ms", 0L),
    model_tokens: int64_field_or(object, "model_tokens", 0L),
    cost_micros: int64_field_or(object, "cost_micros", 0L),
  })
}

///|
pub fn BudgetUsage::is_non_negative(self : BudgetUsage) -> Bool {
  self.wall_ms >= 0L &&
  self.model_tokens >= 0L &&
  self.cost_micros >= 0L
}

///|
pub fn BudgetUsage::is_zero(self : BudgetUsage) -> Bool {
  self.wall_ms == 0L &&
  self.model_tokens == 0L &&
  self.cost_micros == 0L
}

///|
pub fn BudgetUsage::add(
  self : BudgetUsage,
  other : BudgetUsage,
) -> BudgetUsage {
  {
    wall_ms: self.wall_ms + other.wall_ms,
    model_tokens: self.model_tokens + other.model_tokens,
    cost_micros: self.cost_micros + other.cost_micros,
  }
}

// ---------------------------------------------------------------------------
// Budget reservations
// ---------------------------------------------------------------------------

pub const BUDGET_RESERVATION_STATUS_RESERVED : String = "reserved"

pub const BUDGET_RESERVATION_STATUS_SETTLED : String = "settled"

pub const BUDGET_RESERVATION_STATUS_RELEASED : String = "released"

pub const BUDGET_RELEASE_REASON_EXPIRED : String = "expired"

pub const BUDGET_RELEASE_REASON_ABORTED : String = "aborted"

///|
/// One stable-key budget hold. `reserved` is the conservative cap written
/// before a Run starts; `actual` is the reconciled amount. A `reserved`
/// reservation must not carry actual usage.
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

///|
pub fn BudgetReservation::new(
  id~ : String,
  team_id~ : String,
  plan_id~ : String,
  plan_version~ : Int,
  plan_node_id~ : String,
  task_id~ : String,
  run_id~ : String,
  stable_key~ : String,
  reserved~ : BudgetUsage,
  created_at~ : String,
  actual~ : BudgetUsage = BudgetUsage::new(),
  cost_unknown~ : Bool = false,
  status~ : String = BUDGET_RESERVATION_STATUS_RESERVED,
  release_reason~ : String = "",
  settled_at~ : String = "",
  updated_at~ : String = "",
) -> BudgetReservation {
  {
    id,
    team_id,
    plan_id,
    plan_version,
    plan_node_id,
    task_id,
    run_id,
    stable_key,
    reserved,
    actual,
    cost_unknown,
    status,
    release_reason,
    settled_at,
    created_at,
    updated_at: if updated_at == "" { created_at } else { updated_at },
  }
}

///|
pub fn BudgetReservation::to_json(self : BudgetReservation) -> @json.Json {
  json_object([
    ("id", json_string(self.id)),
    ("team_id", json_string(self.team_id)),
    ("plan_id", json_string(self.plan_id)),
    ("plan_version", json_int(self.plan_version)),
    ("plan_node_id", json_string(self.plan_node_id)),
    ("task_id", json_string(self.task_id)),
    ("run_id", json_string(self.run_id)),
    ("stable_key", json_string(self.stable_key)),
    ("reserved", self.reserved.to_json()),
    ("actual", self.actual.to_json()),
    ("cost_unknown", json_bool(self.cost_unknown)),
    ("status", json_string(self.status)),
    ("release_reason", json_string(self.release_reason)),
    ("settled_at", json_string(self.settled_at)),
    ("created_at", json_string(self.created_at)),
    ("updated_at", json_string(self.updated_at)),
  ])
}

///|
pub fn budget_reservation_from_json(
  json : @json.Json,
) -> BudgetReservation? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  let id = match string_field(object, "id") {
    Some(value) => value
    None => return None
  }
  let reserved = match object.get("reserved") {
    Some(value) =>
      match budget_usage_from_json(value) {
        Some(parsed) => parsed
        None => return None
      }
    None => return None
  }
  let actual = match object.get("actual") {
    Some(value) =>
      match budget_usage_from_json(value) {
        Some(parsed) => parsed
        None => return None
      }
    None => BudgetUsage::new()
  }
  Some({
    id,
    team_id: string_field_or(object, "team_id", ""),
    plan_id: string_field_or(object, "plan_id", ""),
    plan_version: int_field_or(object, "plan_version", 0),
    plan_node_id: string_field_or(object, "plan_node_id", ""),
    task_id: string_field_or(object, "task_id", ""),
    run_id: string_field_or(object, "run_id", ""),
    stable_key: string_field_or(object, "stable_key", ""),
    reserved,
    actual,
    cost_unknown: bool_field_or(object, "cost_unknown", false),
    status: string_field_or(
      object,
      "status",
      BUDGET_RESERVATION_STATUS_RESERVED,
    ),
    release_reason: string_field_or(object, "release_reason", ""),
    settled_at: string_field_or(object, "settled_at", ""),
    created_at: string_field_or(object, "created_at", ""),
    updated_at: string_field_or(object, "updated_at", ""),
  })
}

///|
pub fn budget_reservation_status_is_known(status : String) -> Bool {
  status == BUDGET_RESERVATION_STATUS_RESERVED ||
  status == BUDGET_RESERVATION_STATUS_SETTLED ||
  status == BUDGET_RESERVATION_STATUS_RELEASED
}

///|
pub fn budget_release_reason_is_known(reason : String) -> Bool {
  reason == "" ||
  reason == BUDGET_RELEASE_REASON_EXPIRED ||
  reason == BUDGET_RELEASE_REASON_ABORTED
}

///|
pub fn budget_reservation_validate(
  record : BudgetReservation,
) -> Array[String] {
  let issues : Array[String] = []
  if record.id.trim() == "" || !record.id.has_prefix("brs_") {
    issues.push("id must be a brs_ id")
  }
  if record.team_id.trim() == "" || !record.team_id.has_prefix("tm_") {
    issues.push("team_id must be a tm_ id")
  }
  if record.plan_id.trim() == "" || !record.plan_id.has_prefix("pln_") {
    issues.push("plan_id must be a pln_ id")
  }
  if record.plan_version < 1 {
    issues.push("plan_version must be at least 1")
  }
  if record.plan_node_id.trim() == "" {
    issues.push("plan_node_id is required")
  }
  if record.task_id.trim() == "" || !record.task_id.has_prefix("tsk_") {
    issues.push("task_id must be a tsk_ id")
  }
  if record.run_id.trim() == "" || !record.run_id.has_prefix("run_") {
    issues.push("run_id must be a run_ id")
  }
  if record.stable_key.trim() == "" {
    issues.push("stable_key is required")
  }
  if !record.reserved.is_non_negative() {
    issues.push("reserved usage must be non-negative")
  }
  if !record.actual.is_non_negative() {
    issues.push("actual usage must be non-negative")
  }
  if !budget_reservation_status_is_known(record.status) {
    issues.push("status must be reserved, settled or released")
  }
  if !budget_release_reason_is_known(record.release_reason) {
    issues.push("release_reason must be empty, expired or aborted")
  }
  if record.status == BUDGET_RESERVATION_STATUS_RESERVED {
    if !record.actual.is_zero() {
      issues.push("a reserved reservation must have zero actual usage")
    }
    if record.release_reason != "" || record.settled_at != "" {
      issues.push("a reserved reservation has no release reason or settled_at")
    }
  }
  if record.status == BUDGET_RESERVATION_STATUS_SETTLED &&
    record.settled_at.trim() == "" {
    issues.push("a settled reservation requires settled_at")
  }
  if record.status == BUDGET_RESERVATION_STATUS_RELEASED &&
    record.release_reason == "" {
    issues.push("a released reservation requires release_reason")
  }
  if record.created_at.trim() == "" || record.updated_at.trim() == "" {
    issues.push("created_at and updated_at are required")
  }
  issues
}

///|
pub fn budget_reservation_validate_ok(
  record : BudgetReservation,
) -> Bool {
  budget_reservation_validate(record).is_empty()
}

///|
/// True when every non-zero cap in `self` fits under the matching cap in
/// `outer`. A zero outer cap means unbounded.
pub fn BudgetPolicy::fits_within(
  self : BudgetPolicy,
  outer : BudgetPolicy,
) -> Bool {
  (outer.wall_ms == 0L || self.wall_ms <= outer.wall_ms) &&
  (outer.model_tokens == 0L || self.model_tokens <= outer.model_tokens) &&
  (outer.cost_micros == 0L || self.cost_micros <= outer.cost_micros)
}

///|
fn team_budget_sum(
  values : Array[BudgetPolicy],
) -> BudgetPolicy {
  let mut wall_ms = 0L
  let mut model_tokens = 0L
  let mut cost_micros = 0L
  for value in values {
    wall_ms = wall_ms + value.wall_ms
    model_tokens = model_tokens + value.model_tokens
    cost_micros = cost_micros + value.cost_micros
  }
  BudgetPolicy::new(
    wall_ms~,
    model_tokens~,
    cost_micros~,
    warning_percent=80,
  )
}

// ---------------------------------------------------------------------------
// Team policy
// ---------------------------------------------------------------------------

pub(all) struct TeamPolicy {
  max_workers : Int
  max_tasks : Int
  max_plan_revisions : Int
  max_retries : Int
  merge_mode : String
}

///|
pub fn TeamPolicy::new(
  max_workers~ : Int = 4,
  max_tasks~ : Int = 20,
  max_plan_revisions~ : Int = 2,
  max_retries~ : Int = 2,
  merge_mode~ : String = TEAM_MERGE_MODE_HOST,
) -> TeamPolicy {
  { max_workers, max_tasks, max_plan_revisions, max_retries, merge_mode }
}

///|
pub fn TeamPolicy::to_json(self : TeamPolicy) -> @json.Json {
  json_object([
    ("max_workers", json_int(self.max_workers)),
    ("max_tasks", json_int(self.max_tasks)),
    ("max_plan_revisions", json_int(self.max_plan_revisions)),
    ("max_retries", json_int(self.max_retries)),
    ("merge_mode", json_string(self.merge_mode)),
  ])
}

///|
pub fn team_policy_from_json(json : @json.Json) -> TeamPolicy? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  Some({
    max_workers: int_field_or(object, "max_workers", 4),
    max_tasks: int_field_or(object, "max_tasks", 20),
    max_plan_revisions: int_field_or(object, "max_plan_revisions", 2),
    max_retries: int_field_or(object, "max_retries", 2),
    merge_mode: string_field_or(
      object,
      "merge_mode",
      TEAM_MERGE_MODE_HOST,
    ),
  })
}

///|
pub fn TeamPolicy::is_valid(self : TeamPolicy) -> Bool {
  self.max_workers >= 1 &&
  self.max_workers <= TEAM_MEMBER_LIMIT &&
  self.max_tasks >= 1 &&
  self.max_tasks <= TEAM_TASK_LIMIT &&
  self.max_plan_revisions >= 0 &&
  self.max_plan_revisions <= 10 &&
  self.max_retries >= 0 &&
  self.max_retries <= 5 &&
  (self.merge_mode == TEAM_MERGE_MODE_HOST ||
    self.merge_mode == TEAM_MERGE_MODE_MANUAL)
}

// ---------------------------------------------------------------------------
// Team
// ---------------------------------------------------------------------------

pub(all) struct TeamRecord {
  id : String
  org_id : String
  project_id : String
  /// Optional execution workspace for every Task this Team schedules. Empty
  /// keeps the pre-S3 Team JSON byte-identical; a non-empty value must name an
  /// existing Workspace at create/update time.
  workspace_id : String
  name : String
  goal : String
  lead_bot_id : String
  member_bot_ids : Array[String]
  budget : BudgetPolicy
  policy : TeamPolicy
  status : String
  version : Int
  created_at : String
  updated_at : String
}

///|
pub fn TeamRecord::new(
  id~ : String,
  org_id~ : String,
  project_id~ : String,
  name~ : String,
  goal~ : String,
  lead_bot_id~ : String,
  member_bot_ids~ : Array[String],
  budget~ : BudgetPolicy,
  policy~ : TeamPolicy,
  created_at~ : String,
  workspace_id~ : String = "",
  status~ : String = TEAM_STATUS_ACTIVE,
  version~ : Int = 1,
) -> TeamRecord {
  {
    id,
    org_id,
    project_id,
    workspace_id,
    name,
    goal,
    lead_bot_id,
    member_bot_ids,
    budget,
    policy,
    status,
    version,
    created_at,
    updated_at: created_at,
  }
}

///|
pub fn TeamRecord::to_json(self : TeamRecord) -> @json.Json {
  let entries : Array[(String, @json.Json)] = [
    ("id", json_string(self.id)),
    ("org_id", json_string(self.org_id)),
    ("project_id", json_string(self.project_id)),
    ("name", json_string(self.name)),
    ("goal", json_string(self.goal)),
    ("lead_bot_id", json_string(self.lead_bot_id)),
    ("member_bot_ids", json_string_array(self.member_bot_ids)),
    ("budget", self.budget.to_json()),
    ("policy", self.policy.to_json()),
    ("status", json_string(self.status)),
    ("version", json_int(self.version)),
    ("created_at", json_string(self.created_at)),
    ("updated_at", json_string(self.updated_at)),
  ]
  if self.workspace_id != "" {
    entries.push(("workspace_id", json_string(self.workspace_id)))
  }
  json_object(entries)
}

///|
pub fn team_from_json(json : @json.Json) -> TeamRecord? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  let id = match string_field(object, "id") {
    Some(value) => value
    None => return None
  }
  let budget = match object.get("budget") {
    Some(value) =>
      match team_budget_from_json(value) {
        Some(parsed) => parsed
        None => BudgetPolicy::new(
          wall_ms=0L,
          model_tokens=0L,
          cost_micros=0L,
        )
      }
    None =>
      BudgetPolicy::new(wall_ms=0L, model_tokens=0L, cost_micros=0L)
  }
  let policy = match object.get("policy") {
    Some(value) =>
      match team_policy_from_json(value) {
        Some(parsed) => parsed
        None => TeamPolicy::new()
      }
    None => TeamPolicy::new()
  }
  Some({
    id,
    org_id: string_field_or(object, "org_id", ORG_LOCAL),
    project_id: string_field_or(object, "project_id", ""),
    workspace_id: string_field_or(object, "workspace_id", ""),
    name: string_field_or(object, "name", ""),
    goal: string_field_or(object, "goal", ""),
    lead_bot_id: string_field_or(object, "lead_bot_id", ""),
    member_bot_ids: string_array_field(object, "member_bot_ids"),
    budget,
    policy,
    status: string_field_or(object, "status", TEAM_STATUS_ACTIVE),
    version: int_field_or(object, "version", 1),
    created_at: string_field_or(object, "created_at", ""),
    updated_at: string_field_or(object, "updated_at", ""),
  })
}

///|
pub fn team_status_is_known(status : String) -> Bool {
  status == TEAM_STATUS_ACTIVE || status == TEAM_STATUS_ARCHIVED
}

///|
pub fn team_member_ids_are_unique(ids : Array[String]) -> Bool {
  let seen : Map[String, Bool] = Map([])
  for id in ids {
    if seen.get(id) == Some(true) {
      return false
    }
    seen.set(id, true)
  }
  true
}

///|
pub fn team_has_member(team : TeamRecord, bot_id : String) -> Bool {
  let mut found = false
  for member_id in team.member_bot_ids {
    if member_id == bot_id {
      found = true
    }
  }
  found
}

///|
/// Content-level Team validation. Bot/Project existence and Bot state are
/// host-side checks because contracts do not read the store.
pub fn team_validate(record : TeamRecord) -> Array[String] {
  let issues : Array[String] = []
  if record.id.trim() == "" || !record.id.has_prefix(TEAM_ID_PREFIX + "_") {
    issues.push("id must be a tm_ id")
  }
  if record.org_id != ORG_LOCAL {
    issues.push("org_id must be org_local")
  }
  if record.project_id.trim() == "" {
    issues.push("project_id is required")
  }
  if record.name.trim() == "" || record.name.length() > TEAM_NAME_LIMIT {
    issues.push("name must be 1..80 characters")
  }
  if record.goal.trim() == "" || record.goal.length() > TEAM_GOAL_LIMIT {
    issues.push("goal must be 1..4000 characters")
  }
  if record.lead_bot_id.trim() == "" {
    issues.push("lead_bot_id is required")
  }
  if record.member_bot_ids.is_empty() {
    issues.push("at least one member_bot_id is required")
  }
  if record.member_bot_ids.length() > TEAM_MEMBER_LIMIT {
    issues.push("member_bot_ids exceeds the team member limit")
  }
  if !team_member_ids_are_unique(record.member_bot_ids) {
    issues.push("member_bot_ids must be unique")
  }
  if !team_has_member(record, record.lead_bot_id) {
    issues.push("lead_bot_id must be a member")
  }
  if !record.budget.is_non_negative() {
    issues.push("budget caps must be non-negative")
  }
  if record.budget.wall_ms <= 0L {
    issues.push("budget.wall_ms must be positive")
  }
  if record.budget.warning_percent < 1 ||
    record.budget.warning_percent > 100 {
    issues.push("budget.warning_percent must be 1..100")
  }
  if !record.policy.is_valid() {
    issues.push("team policy is outside the supported bounds")
  }
  if !team_status_is_known(record.status) {
    issues.push("status must be active or archived")
  }
  if record.version < 1 {
    issues.push("version must be at least 1")
  }
  if team_contains_secret(record.name) || team_contains_secret(record.goal) {
    issues.push("team name/goal contains a credential-shaped value")
  }
  issues
}

///|
pub fn team_validate_ok(record : TeamRecord) -> Bool {
  team_validate(record).is_empty()
}

///|
pub fn team_result(record : TeamRecord) -> @json.Json {
  json_object([("team", record.to_json())])
}

///|
pub fn teams_result(records : Array[TeamRecord]) -> @json.Json {
  json_object([
    ("teams", json_array(records.map(fn(record) { record.to_json() }))),
  ])
}

///|
pub fn parse_team_list(
  json : @json.Json,
) -> Result[Array[TeamRecord], String] {
  let object = match as_object(json) {
    Some(value) => value
    None => return Err("team.list result is not an object")
  }
  let items = match object.get("teams") {
    Some(@json.Json::Array(values)) => values
    _ => return Err("team.list result has no teams array")
  }
  let out : Array[TeamRecord] = []
  for item in items {
    match team_from_json(item) {
      Some(record) => out.push(record)
      None => return Err("corrupt team record")
    }
  }
  Ok(out)
}

// ---------------------------------------------------------------------------
// Plan
// ---------------------------------------------------------------------------

pub(all) struct PlanNode {
  node_id : String
  title : String
  goal : String
  assignee_bot_id : String
  depends_on : Array[String]
  acceptance : Array[String]
  evidence_required : Array[String]
  verify : Array[String]
  risk : String
  budget : BudgetPolicy
  handoff_required : Bool
  task_id : String
}

///|
pub fn PlanNode::new(
  node_id~ : String,
  title~ : String,
  goal~ : String,
  assignee_bot_id~ : String,
  depends_on~ : Array[String],
  acceptance~ : Array[String],
  evidence_required~ : Array[String],
  verify~ : Array[String] = [],
  budget~ : BudgetPolicy,
  risk~ : String = TEAM_RISK_LOW,
  handoff_required~ : Bool = false,
  task_id~ : String = "",
) -> PlanNode {
  {
    node_id,
    title,
    goal,
    assignee_bot_id,
    depends_on,
    acceptance,
    evidence_required,
    verify,
    risk,
    budget,
    handoff_required,
    task_id,
  }
}

///|
pub fn PlanNode::to_json(self : PlanNode) -> @json.Json {
  let entries : Array[(String, @json.Json)] = [
    ("node_id", json_string(self.node_id)),
    ("title", json_string(self.title)),
    ("goal", json_string(self.goal)),
    ("assignee_bot_id", json_string(self.assignee_bot_id)),
    ("depends_on", json_string_array(self.depends_on)),
    ("acceptance", json_string_array(self.acceptance)),
    ("evidence_required", json_string_array(self.evidence_required)),
    ("risk", json_string(self.risk)),
    ("budget", self.budget.to_json()),
    ("handoff_required", json_bool(self.handoff_required)),
    ("task_id", json_string(self.task_id)),
  ]
  if !self.verify.is_empty() {
    entries.push(("verify", json_string_array(self.verify)))
  }
  json_object(entries)
}

///|
pub fn plan_node_from_json(json : @json.Json) -> PlanNode? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  let node_id = match string_field(object, "node_id") {
    Some(value) => value
    None => return None
  }
  let budget = match object.get("budget") {
    Some(value) =>
      match team_budget_from_json(value) {
        Some(parsed) => parsed
        None =>
          BudgetPolicy::new(wall_ms=0L, model_tokens=0L, cost_micros=0L)
      }
    None =>
      BudgetPolicy::new(wall_ms=0L, model_tokens=0L, cost_micros=0L)
  }
  let verify = match object.get("verify") {
    None => []
    Some(@json.Json::Array(items)) => {
      let commands : Array[String] = []
      for item in items {
        match as_string(item) {
          Some(value) => commands.push(value)
          None => return None
        }
      }
      commands
    }
    Some(_) => return None
  }
  Some({
    node_id,
    title: string_field_or(object, "title", ""),
    goal: string_field_or(object, "goal", ""),
    assignee_bot_id: string_field_or(object, "assignee_bot_id", ""),
    depends_on: string_array_field(object, "depends_on"),
    acceptance: string_array_field(object, "acceptance"),
    evidence_required: string_array_field(object, "evidence_required"),
    verify,
    risk: string_field_or(object, "risk", TEAM_RISK_LOW),
    budget,
    handoff_required: bool_field_or(object, "handoff_required", false),
    task_id: string_field_or(object, "task_id", ""),
  })
}

pub(all) struct PlanEdge {
  from_node_id : String
  to_node_id : String
}

///|
pub fn PlanEdge::new(
  from_node_id~ : String,
  to_node_id~ : String,
) -> PlanEdge {
  { from_node_id, to_node_id }
}

///|
pub fn PlanEdge::to_json(self : PlanEdge) -> @json.Json {
  json_object([
    ("from", json_string(self.from_node_id)),
    ("to", json_string(self.to_node_id)),
  ])
}

///|
pub fn plan_edge_from_json(json : @json.Json) -> PlanEdge? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  let from_node_id = match string_field(object, "from") {
    Some(value) => value
    None => return None
  }
  let to_node_id = match string_field(object, "to") {
    Some(value) => value
    None => return None
  }
  Some({ from_node_id, to_node_id })
}

pub const REPLAN_ACTION_CANCEL : String = "cancel"

pub const REPLAN_ACTION_KEEP : String = "keep"

pub const REPLAN_ACTION_REBASE : String = "rebase"

///|
/// How one non-terminal Task from the previous Plan version is carried into
/// the next one. `cancel` has no target node; `keep` targets the same node;
/// `rebase` targets another node in the new Plan.
pub(all) struct ReplanDisposition {
  task_id : String
  action : String
  to_node_id : String
}

///|
pub fn ReplanDisposition::new(
  task_id~ : String,
  action~ : String,
  to_node_id~ : String,
) -> ReplanDisposition {
  { task_id, action, to_node_id }
}

///|
pub fn ReplanDisposition::to_json(
  self : ReplanDisposition,
) -> @json.Json {
  json_object([
    ("task_id", json_string(self.task_id)),
    ("action", json_string(self.action)),
    ("to_node_id", json_string(self.to_node_id)),
  ])
}

///|
pub fn replan_disposition_from_json(
  json : @json.Json,
) -> ReplanDisposition? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  let task_id = match string_field(object, "task_id") {
    Some(value) => value
    None => return None
  }
  Some({
    task_id,
    action: string_field_or(object, "action", REPLAN_ACTION_KEEP),
    to_node_id: string_field_or(object, "to_node_id", ""),
  })
}

///|
pub fn replan_action_is_known(action : String) -> Bool {
  action == REPLAN_ACTION_CANCEL ||
  action == REPLAN_ACTION_KEEP ||
  action == REPLAN_ACTION_REBASE
}

pub(all) struct PlanRecord {
  id : String
  team_id : String
  version : Int
  status : String
  goal : String
  nodes : Array[PlanNode]
  edges : Array[PlanEdge]
  budget : BudgetPolicy
  risk : String
  hash : String
  created_by_bot_id : String
  approved_by : String
  decision_id : String
  supersedes : String
  superseded_by : String
  created_at : String
  updated_at : String
  approved_at : String
  /// S3a replan linkage. All three are empty/zero on v1 and on every Plan
  /// that does not carry a replan; they only enter JSON and the Plan hash
  /// when non-default.
  replan_from_plan_id : String
  replan_from_version : Int
  replan_dispositions : Array[ReplanDisposition]
}

///|
pub fn PlanRecord::new(
  id~ : String,
  team_id~ : String,
  version~ : Int,
  goal~ : String,
  nodes~ : Array[PlanNode],
  edges~ : Array[PlanEdge],
  budget~ : BudgetPolicy,
  risk~ : String,
  created_by_bot_id~ : String,
  created_at~ : String,
  status~ : String = PLAN_STATUS_PROPOSED,
  hash~ : String = "",
  approved_by~ : String = "",
  decision_id~ : String = "",
  supersedes~ : String = "",
  superseded_by~ : String = "",
  approved_at~ : String = "",
  updated_at~ : String = "",
  replan_from_plan_id~ : String = "",
  replan_from_version~ : Int = 0,
  replan_dispositions~ : Array[ReplanDisposition] = [],
) -> PlanRecord {
  {
    id,
    team_id,
    version,
    status,
    goal,
    nodes,
    edges,
    budget,
    risk,
    hash,
    created_by_bot_id,
    approved_by,
    decision_id,
    supersedes,
    superseded_by,
    created_at,
    updated_at: if updated_at == "" { created_at } else { updated_at },
    approved_at,
    replan_from_plan_id,
    replan_from_version,
    replan_dispositions,
  }
}

///|
pub fn PlanRecord::to_json(self : PlanRecord) -> @json.Json {
  let entries : Array[(String, @json.Json)] = [
    ("id", json_string(self.id)),
    ("team_id", json_string(self.team_id)),
    ("version", json_int(self.version)),
    ("status", json_string(self.status)),
    ("goal", json_string(self.goal)),
    ("nodes", json_array(self.nodes.map(fn(node) { node.to_json() }))),
    ("edges", json_array(self.edges.map(fn(edge) { edge.to_json() }))),
    ("budget", self.budget.to_json()),
    ("risk", json_string(self.risk)),
    ("hash", json_string(self.hash)),
    ("created_by_bot_id", json_string(self.created_by_bot_id)),
    ("approved_by", json_string(self.approved_by)),
    ("decision_id", json_string(self.decision_id)),
    ("supersedes", json_string(self.supersedes)),
    ("superseded_by", json_string(self.superseded_by)),
    ("created_at", json_string(self.created_at)),
    ("updated_at", json_string(self.updated_at)),
    ("approved_at", json_string(self.approved_at)),
  ]
  if self.replan_from_plan_id != "" ||
    self.replan_from_version != 0 ||
    self.replan_dispositions.length() > 0 {
    entries.push(
      ("replan_from_plan_id", json_string(self.replan_from_plan_id)),
    )
    entries.push(("replan_from_version", json_int(self.replan_from_version)))
    entries.push(
      (
        "replan_dispositions",
        json_array(
          self.replan_dispositions.map(fn(item) { item.to_json() }),
        ),
      ),
    )
  }
  json_object(entries)
}

///|
pub fn plan_from_json(json : @json.Json) -> PlanRecord? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  let id = match string_field(object, "id") {
    Some(value) => value
    None => return None
  }
  let nodes : Array[PlanNode] = []
  match object.get("nodes") {
    Some(@json.Json::Array(items)) =>
      for item in items {
        match plan_node_from_json(item) {
          Some(node) => nodes.push(node)
          None => return None
        }
      }
    _ => return None
  }
  let edges : Array[PlanEdge] = []
  match object.get("edges") {
    Some(@json.Json::Array(items)) =>
      for item in items {
        match plan_edge_from_json(item) {
          Some(edge) => edges.push(edge)
          None => return None
        }
      }
    _ => ()
  }
  let budget = match object.get("budget") {
    Some(value) =>
      match team_budget_from_json(value) {
        Some(parsed) => parsed
        None =>
          BudgetPolicy::new(wall_ms=0L, model_tokens=0L, cost_micros=0L)
      }
    None =>
      BudgetPolicy::new(wall_ms=0L, model_tokens=0L, cost_micros=0L)
  }
  let created_at = string_field_or(object, "created_at", "")
  let replan_dispositions : Array[ReplanDisposition] = []
  match object.get("replan_dispositions") {
    Some(@json.Json::Array(items)) =>
      for item in items {
        match replan_disposition_from_json(item) {
          Some(disposition) => replan_dispositions.push(disposition)
          None => return None
        }
      }
    Some(_) => return None
    None => ()
  }
  Some({
    id,
    team_id: string_field_or(object, "team_id", ""),
    version: int_field_or(object, "version", 1),
    status: string_field_or(object, "status", PLAN_STATUS_PROPOSED),
    goal: string_field_or(object, "goal", ""),
    nodes,
    edges,
    budget,
    risk: string_field_or(object, "risk", TEAM_RISK_LOW),
    hash: string_field_or(object, "hash", ""),
    created_by_bot_id: string_field_or(object, "created_by_bot_id", ""),
    approved_by: string_field_or(object, "approved_by", ""),
    decision_id: string_field_or(object, "decision_id", ""),
    supersedes: string_field_or(object, "supersedes", ""),
    superseded_by: string_field_or(object, "superseded_by", ""),
    created_at,
    updated_at: string_field_or(object, "updated_at", created_at),
    approved_at: string_field_or(object, "approved_at", ""),
    replan_from_plan_id: string_field_or(
      object,
      "replan_from_plan_id",
      "",
    ),
    replan_from_version: int_field_or(object, "replan_from_version", 0),
    replan_dispositions,
  })
}

///|
pub fn plan_status_is_known(status : String) -> Bool {
  status == PLAN_STATUS_PROPOSED ||
  status == PLAN_STATUS_APPROVED ||
  status == PLAN_STATUS_REJECTED ||
  status == PLAN_STATUS_SUPERSEDED ||
  status == PLAN_STATUS_WITHDRAWN
}

///|
pub fn plan_status_is_terminal(status : String) -> Bool {
  status == PLAN_STATUS_REJECTED ||
  status == PLAN_STATUS_SUPERSEDED ||
  status == PLAN_STATUS_WITHDRAWN
}

///|
pub fn team_risk_is_known(risk : String) -> Bool {
  risk == TEAM_RISK_LOW || risk == TEAM_RISK_MEDIUM || risk == TEAM_RISK_HIGH
}

///|
pub fn plan_node_by_id(
  plan : PlanRecord,
  node_id : String,
) -> PlanNode? {
  let mut found : PlanNode? = None
  for node in plan.nodes {
    if node.node_id == node_id {
      found = Some(node)
    }
  }
  found
}

///|
pub fn plan_dag_is_acyclic(nodes : Array[PlanNode]) -> Bool {
  let indegree : Map[String, Int] = Map([])
  let children : Map[String, Array[String]] = Map([])
  for node in nodes {
    if indegree.get(node.node_id) == None {
      indegree.set(node.node_id, 0)
    }
  }
  for node in nodes {
    let seen : Map[String, Bool] = Map([])
    for dependency in node.depends_on {
      if seen.get(dependency) == Some(true) {
        return false
      }
      seen.set(dependency, true)
      if indegree.get(dependency) == None {
        return false
      }
      let current = match indegree.get(node.node_id) {
        Some(value) => value
        None => 0
      }
      indegree.set(node.node_id, current + 1)
      match children.get(dependency) {
        Some(list) => list.push(node.node_id)
        None => children.set(dependency, [node.node_id])
      }
    }
  }
  let queue : Array[String] = []
  for node in nodes {
    if indegree.get(node.node_id) == Some(0) {
      queue.push(node.node_id)
    }
  }
  let mut head = 0
  let mut processed = 0
  while head < queue.length() {
    let current = queue[head]
    head = head + 1
    processed = processed + 1
    match children.get(current) {
      Some(list) =>
        for child in list {
          let value = match indegree.get(child) {
            Some(found) => found
            None => 0
          }
          let next = value - 1
          indegree.set(child, next)
          if next == 0 {
            queue.push(child)
          }
        }
      None => ()
    }
  }
  processed == nodes.length()
}

///|
pub fn plan_edge_is_declared(
  plan : PlanRecord,
  edge : PlanEdge,
) -> Bool {
  match plan_node_by_id(plan, edge.to_node_id) {
    Some(node) => {
      let mut found = false
      for dependency in node.depends_on {
        if dependency == edge.from_node_id {
          found = true
        }
      }
      found
    }
    None => false
  }
}

///|
fn plan_node_hash_payload(node : PlanNode) -> @json.Json {
  let entries : Array[(String, @json.Json)] = [
    ("node_id", json_string(node.node_id)),
    ("title", json_string(node.title)),
    ("goal", json_string(node.goal)),
    ("assignee_bot_id", json_string(node.assignee_bot_id)),
    ("depends_on", json_string_array(node.depends_on)),
    ("acceptance", json_string_array(node.acceptance)),
    ("evidence_required", json_string_array(node.evidence_required)),
    ("risk", json_string(node.risk)),
    ("budget", node.budget.to_json()),
    ("handoff_required", json_bool(node.handoff_required)),
  ]
  if !node.verify.is_empty() {
    entries.push(("verify", json_string_array(node.verify)))
  }
  json_object(entries)
}

///|
/// Canonical Plan hash. `task_id` is materialization metadata, not proposal
/// content: approving a Plan must not change the hash the owner signed.
pub fn plan_hash_payload(plan : PlanRecord) -> @json.Json {
  let entries : Array[(String, @json.Json)] = [
    ("team_id", json_string(plan.team_id)),
    ("version", json_int(plan.version)),
    ("goal", json_string(plan.goal)),
    (
      "nodes",
      json_array(plan.nodes.map(fn(node) { plan_node_hash_payload(node) })),
    ),
    ("edges", json_array(plan.edges.map(fn(edge) { edge.to_json() }))),
    ("budget", plan.budget.to_json()),
    ("risk", json_string(plan.risk)),
    ("created_by_bot_id", json_string(plan.created_by_bot_id)),
  ]
  if plan.replan_from_plan_id != "" ||
    plan.replan_from_version != 0 ||
    plan.replan_dispositions.length() > 0 {
    entries.push(
      ("replan_from_plan_id", json_string(plan.replan_from_plan_id)),
    )
    entries.push(("replan_from_version", json_int(plan.replan_from_version)))
    entries.push(
      (
        "replan_dispositions",
        json_array(
          plan.replan_dispositions.map(fn(item) { item.to_json() }),
        ),
      ),
    )
  }
  json_object(entries)
}

///|
pub fn plan_compute_hash(plan : PlanRecord) -> String {
  "sha256:" + trigger_sha256_hex(trigger_canonical_json(plan_hash_payload(plan)))
}

///|
pub fn plan_validate(
  plan : PlanRecord,
  team : TeamRecord,
) -> Array[String] {
  let issues : Array[String] = []
  if plan.id.trim() == "" || !plan.id.has_prefix(TEAM_PLAN_ID_PREFIX + "_") {
    issues.push("id must be a pln_ id")
  }
  if plan.team_id != team.id {
    issues.push("team_id does not match the Team")
  }
  if plan.version < 1 || plan.version > team.policy.max_plan_revisions + 1 {
    issues.push("version exceeds max_plan_revisions")
  }
  if plan.version == 1 {
    if plan.replan_from_plan_id != "" ||
      plan.replan_from_version != 0 ||
      !plan.replan_dispositions.is_empty() {
      issues.push("version 1 cannot declare a replan")
    }
  } else if plan.replan_from_plan_id == "" ||
    plan.replan_from_version != plan.version - 1 {
    issues.push("replan must reference the immediately previous version")
  }
  for disposition in plan.replan_dispositions {
    if !replan_action_is_known(disposition.action) {
      issues.push("unknown replan action: " + disposition.action)
    }
  }
  if !plan_status_is_known(plan.status) {
    issues.push("status is not a known Plan status")
  }
  if plan.goal.trim() == "" || plan.goal.length() > TEAM_GOAL_LIMIT {
    issues.push("goal must be 1..4000 characters")
  }
  if plan.nodes.is_empty() || plan.nodes.length() > TEAM_PLAN_NODE_LIMIT {
    issues.push("nodes must be 1..20")
  }
  if plan.nodes.length() > team.policy.max_tasks {
    issues.push("node count exceeds policy.max_tasks")
  }
  if plan.edges.length() > TEAM_PLAN_EDGE_LIMIT {
    issues.push("edges exceeds the Plan edge limit")
  }
  if !team_risk_is_known(plan.risk) {
    issues.push("risk must be low, medium or high")
  }
  if !plan.budget.is_non_negative() {
    issues.push("budget caps must be non-negative")
  }
  if !plan.budget.fits_within(team.budget) {
    issues.push("plan budget exceeds the Team budget")
  }
  if plan.created_by_bot_id != team.lead_bot_id {
    issues.push("created_by_bot_id must be the Lead Bot")
  }
  if !team_contains_secret(plan.goal) {
    ()
  } else {
    issues.push("goal contains a credential-shaped value")
  }
  let node_ids : Map[String, Bool] = Map([])
  for node in plan.nodes {
    if node.node_id.trim() == "" ||
      !node.node_id.has_prefix("n") {
      issues.push("node_id must start with n")
    }
    if node_ids.get(node.node_id) == Some(true) {
      issues.push("duplicate node_id: " + node.node_id)
    }
    node_ids.set(node.node_id, true)
    if node.title.trim() == "" || node.title.length() > 200 {
      issues.push("node " + node.node_id + ": title must be 1..200 characters")
    }
    if node.goal.trim() == "" || node.goal.length() > TEAM_GOAL_LIMIT {
      issues.push("node " + node.node_id + ": goal must be 1..4000 characters")
    }
    if !team_has_member(team, node.assignee_bot_id) {
      issues.push(
        "node " + node.node_id + ": assignee is not a Team member",
      )
    }
    if node.depends_on.length() > TEAM_NODE_DEPENDENCY_LIMIT {
      issues.push("node " + node.node_id + ": too many dependencies")
    }
    let dependency_seen : Map[String, Bool] = Map([])
    for dependency in node.depends_on {
      if dependency == node.node_id {
        issues.push("node " + node.node_id + ": self dependency")
      }
      if dependency_seen.get(dependency) == Some(true) {
        issues.push("node " + node.node_id + ": duplicate dependency")
      }
      dependency_seen.set(dependency, true)
      if !node_ids_contains(plan.nodes, dependency) {
        issues.push(
          "node " + node.node_id + ": unknown dependency " + dependency,
        )
      }
    }
    if node.acceptance.is_empty() {
      issues.push("node " + node.node_id + ": acceptance is required")
    } else {
      for item in node.acceptance {
        if item.trim() == "" {
          issues.push(
            "node " + node.node_id + ": acceptance contains an empty entry",
          )
        }
      }
    }
    if node.evidence_required.is_empty() {
      issues.push("node " + node.node_id + ": evidence_required is required")
    } else {
      for item in node.evidence_required {
        if item.trim() == "" {
          issues.push(
            "node " +
            node.node_id +
            ": evidence_required contains an empty entry",
          )
        }
      }
    }
    if node.verify.length() > TEAM_NODE_VERIFY_LIMIT {
      issues.push(
        "node " + node.node_id + ": verify exceeds the command limit",
      )
    }
    for command in node.verify {
      if command.trim() == "" {
        issues.push(
          "node " + node.node_id + ": verify contains an empty entry",
        )
      }
      if command.length() > TEAM_NODE_VERIFY_COMMAND_LIMIT {
        issues.push(
          "node " + node.node_id + ": verify command is too long",
        )
      }
      if team_contains_secret(command) {
        issues.push(
          "node " +
          node.node_id +
          ": verify contains a credential-shaped value",
        )
      }
    }
    if !node.budget.is_non_negative() {
      issues.push("node " + node.node_id + ": budget is negative")
    }
    if !node.budget.fits_within(plan.budget) {
      issues.push("node " + node.node_id + ": budget exceeds the Plan budget")
    }
    if !team_risk_is_known(node.risk) {
      issues.push("node " + node.node_id + ": risk is not known")
    }
    if plan.status == PLAN_STATUS_PROPOSED && node.task_id != "" {
      issues.push("node " + node.node_id + ": task_id must be empty in a proposal")
    }
    if team_contains_secret(node.title) || team_contains_secret(node.goal) {
      issues.push("node " + node.node_id + ": text contains a credential")
    }
  }
  // Cross-Bot dependency must be explicit. Same-Bot dependencies may set it
  // too; the compiler only enforces the cross-Bot case.
  for node in plan.nodes {
    for dependency in node.depends_on {
      match plan_node_by_id(plan, dependency) {
        Some(source) =>
          if source.assignee_bot_id != node.assignee_bot_id &&
            !node.handoff_required {
            issues.push(
              "node " +
              node.node_id +
              ": cross-Bot dependency requires handoff_required=true",
            )
          }
        None => ()
      }
    }
  }
  if !plan_dag_is_acyclic(plan.nodes) {
    issues.push("Plan DAG contains a cycle or an unknown dependency")
  }
  for edge in plan.edges {
    if !plan_edge_is_declared(plan, edge) {
      issues.push(
        "edge " +
        edge.from_node_id +
        " -> " +
        edge.to_node_id +
        " is not declared by depends_on",
      )
    }
  }
  let total = team_budget_sum(
    plan.nodes.map(fn(node) { node.budget }),
  )
  if !total.fits_within(plan.budget) {
    issues.push("sum of node budgets exceeds the Plan budget")
  }
  if plan.hash != "" && plan_compute_hash(plan) != plan.hash {
    issues.push("hash does not match the canonical Plan payload")
  }
  issues
}

///|
fn node_ids_contains(nodes : Array[PlanNode], node_id : String) -> Bool {
  let mut found = false
  for node in nodes {
    if node.node_id == node_id {
      found = true
    }
  }
  found
}

///|
pub fn plan_validate_ok(plan : PlanRecord, team : TeamRecord) -> Bool {
  plan_validate(plan, team).is_empty()
}

///|
/// Check the version chain against the immediately preceding Plan. A new
/// version may only follow a terminal Plan (approved, rejected, superseded or
/// withdrawn); a still-proposed predecessor must be withdrawn or decided
/// first. `supersedes` must point at that predecessor.
pub fn plan_validate_version_chain(
  plan : PlanRecord,
  previous : PlanRecord?,
) -> Array[String] {
  let issues : Array[String] = []
  match previous {
    None => {
      if plan.version != 1 {
        issues.push("version must start at 1")
      }
      if plan.supersedes != "" {
        issues.push("supersedes must be empty for the first version")
      }
    }
    Some(prior) => {
      if prior.team_id != plan.team_id {
        issues.push("previous Plan belongs to another Team")
      }
      if prior.version + 1 != plan.version {
        issues.push("version must be the next integer after the previous Plan")
      }
      if prior.status == PLAN_STATUS_PROPOSED {
        issues.push("previous Plan is still proposed")
      }
      if plan.supersedes != prior.id {
        issues.push("supersedes must reference the previous Plan")
      }
    }
  }
  issues
}

///|
fn team_string_arrays_equal(
  left : Array[String],
  right : Array[String],
) -> Bool {
  if left.length() != right.length() {
    return false
  }
  let mut index = 0
  while index < left.length() {
    if left[index] != right[index] {
      return false
    }
    index = index + 1
  }
  true
}

///|
fn team_budgets_equal(left : BudgetPolicy, right : BudgetPolicy) -> Bool {
  left.wall_ms == right.wall_ms &&
  left.model_tokens == right.model_tokens &&
  left.cost_micros == right.cost_micros &&
  left.warning_percent == right.warning_percent
}

///|
/// `keep` may only retain a Task if the new node still expresses the same
/// assignment and acceptance contract as the old node.
fn plan_node_carry_is_unchanged(old : PlanNode, next : PlanNode) -> Bool {
  old.assignee_bot_id == next.assignee_bot_id &&
  team_string_arrays_equal(old.acceptance, next.acceptance) &&
  team_string_arrays_equal(old.evidence_required, next.evidence_required) &&
  team_string_arrays_equal(old.verify, next.verify) &&
  team_budgets_equal(old.budget, next.budget) &&
  team_string_arrays_equal(old.depends_on, next.depends_on)
}

///|
/// Validate the explicit replan disposition set against the immediately
/// previous Plan version and its materialized Task records. Any issue rejects
/// the whole Plan; the host must not partially apply dispositions.
pub fn plan_validate_replan(
  plan : PlanRecord,
  previous : PlanRecord?,
  previous_tasks : Array[TaskRecord],
) -> Array[String] {
  let issues : Array[String] = []
  match previous {
    None => {
      if plan.replan_from_plan_id != "" ||
        plan.replan_from_version != 0 ||
        !plan.replan_dispositions.is_empty() {
        issues.push("version 1 cannot declare a replan")
      }
    }
    Some(prior) => {
      if plan.replan_from_plan_id != prior.id {
        issues.push("replan_from_plan_id must reference the previous Plan")
      }
      if plan.replan_from_version != prior.version {
        issues.push("replan_from_version must reference the previous version")
      }
      if prior.status == PLAN_STATUS_PROPOSED {
        issues.push("previous Plan is still proposed")
      }
      let old_node_by_task : Map[String, String] = Map([])
      for node in prior.nodes {
        if node.task_id != "" {
          old_node_by_task.set(node.task_id, node.node_id)
        }
      }
      let task_by_id : Map[String, TaskRecord] = Map([])
      for task in previous_tasks {
        task_by_id.set(task.id, task)
      }
      let seen : Map[String, Bool] = Map([])
      let used_target : Map[String, Bool] = Map([])
      let missing_record : Map[String, Bool] = Map([])
      for disposition in plan.replan_dispositions {
        if disposition.task_id.trim() == "" {
          issues.push("replan disposition has an empty task_id")
        }
        if seen.get(disposition.task_id) == Some(true) {
          issues.push(
            "replan task appears more than once: " + disposition.task_id,
          )
        }
        seen.set(disposition.task_id, true)
        let old_node_id = match old_node_by_task.get(disposition.task_id) {
          Some(value) => value
          None => {
            issues.push(
              "replan task is not part of the previous Plan: " +
              disposition.task_id,
            )
            ""
          }
        }
        match task_by_id.get(disposition.task_id) {
          Some(task) =>
            if task_status_is_terminal(task.status) {
              issues.push(
                "terminal Task cannot be replanned: " + disposition.task_id,
              )
            }
          None =>
            if missing_record.get(disposition.task_id) != Some(true) {
              issues.push(
                "previous Plan Task record is missing: " +
                disposition.task_id,
              )
              missing_record.set(disposition.task_id, true)
            }
        }
        if !replan_action_is_known(disposition.action) {
          issues.push("unknown replan action: " + disposition.action)
        } else if disposition.action == REPLAN_ACTION_CANCEL {
          if disposition.to_node_id != "" {
            issues.push("cancel disposition must not have a to_node_id")
          }
        } else {
          if disposition.to_node_id.trim() == "" {
            issues.push(
              "replan action " +
              disposition.action +
              " requires a to_node_id",
            )
          }
          if used_target.get(disposition.to_node_id) == Some(true) {
            issues.push(
              "to_node_id is reused by two dispositions: " +
              disposition.to_node_id,
            )
          }
          used_target.set(disposition.to_node_id, true)
          match plan_node_by_id(plan, disposition.to_node_id) {
            None =>
              issues.push(
                "replan target node does not exist: " +
                disposition.to_node_id,
              )
            Some(target) => {
              if target.task_id != "" &&
                target.task_id != disposition.task_id {
                issues.push(
                  "replan target node already has another Task: " +
                  disposition.to_node_id,
                )
              }
              if disposition.action == REPLAN_ACTION_KEEP {
                if disposition.to_node_id != old_node_id {
                  issues.push(
                    "keep must target the previous plan_node_id: " +
                    disposition.task_id,
                  )
                }
                match
                  plan_node_by_id(prior, old_node_id) {
                  Some(old_node) =>
                    if !plan_node_carry_is_unchanged(old_node, target) {
                      issues.push(
                        "keep target changed assignee/acceptance/evidence/" +
                        "verify/budget/depends_on: " +
                        disposition.task_id,
                      )
                    }
                  None =>
                    issues.push(
                      "previous Plan node is missing: " + old_node_id,
                    )
                }
              }
            }
          }
        }
      }
      for node in prior.nodes {
        if node.task_id != "" {
          match task_by_id.get(node.task_id) {
            Some(_) => ()
            None =>
              if missing_record.get(node.task_id) != Some(true) {
                issues.push(
                  "previous Plan Task record is missing: " + node.task_id,
                )
                missing_record.set(node.task_id, true)
              }
          }
        }
      }
      for task in previous_tasks {
        let belongs = old_node_by_task.get(task.id) != None
        if belongs &&
          !task_status_is_terminal(task.status) &&
          seen.get(task.id) != Some(true) {
          issues.push(
            "previous non-terminal Task has no disposition: " + task.id,
          )
        }
      }
    }
  }
  issues
}

///|
pub fn plan_result(record : PlanRecord) -> @json.Json {
  json_object([("plan", record.to_json())])
}

///|
pub fn plans_result(records : Array[PlanRecord]) -> @json.Json {
  json_object([
    ("plans", json_array(records.map(fn(record) { record.to_json() }))),
  ])
}

///|
pub fn parse_plan_list(
  json : @json.Json,
) -> Result[Array[PlanRecord], String] {
  let object = match as_object(json) {
    Some(value) => value
    None => return Err("plan.list result is not an object")
  }
  let items = match object.get("plans") {
    Some(@json.Json::Array(values)) => values
    _ => return Err("plan.list result has no plans array")
  }
  let out : Array[PlanRecord] = []
  for item in items {
    match plan_from_json(item) {
      Some(record) => out.push(record)
      None => return Err("corrupt plan record")
    }
  }
  Ok(out)
}

// ---------------------------------------------------------------------------
// Handoff
// ---------------------------------------------------------------------------

pub(all) struct CommitRef {
  repo : String
  branch : String
  sha : String
}

///|
pub fn CommitRef::new(
  repo~ : String,
  branch~ : String,
  sha~ : String,
) -> CommitRef {
  { repo, branch, sha }
}

///|
pub fn CommitRef::to_json(self : CommitRef) -> @json.Json {
  json_object([
    ("repo", json_string(self.repo)),
    ("branch", json_string(self.branch)),
    ("sha", json_string(self.sha)),
  ])
}

///|
pub fn commit_ref_from_json(json : @json.Json) -> CommitRef? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  Some({
    repo: string_field_or(object, "repo", ""),
    branch: string_field_or(object, "branch", ""),
    sha: string_field_or(object, "sha", ""),
  })
}

pub(all) struct HandoffOpenQuestion {
  text : String
  blocking : Bool
}

///|
pub fn HandoffOpenQuestion::new(
  text~ : String,
  blocking~ : Bool,
) -> HandoffOpenQuestion {
  { text, blocking }
}

///|
pub fn HandoffOpenQuestion::to_json(
  self : HandoffOpenQuestion,
) -> @json.Json {
  json_object([
    ("text", json_string(self.text)),
    ("blocking", json_bool(self.blocking)),
  ])
}

///|
pub fn handoff_open_question_from_json(
  json : @json.Json,
) -> HandoffOpenQuestion? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  let text = match string_field(object, "text") {
    Some(value) => value
    None => return None
  }
  Some({ text, blocking: bool_field_or(object, "blocking", false) })
}

pub(all) struct HandoffVerification {
  status : String
  evidence_ids : Array[String]
  commands : Array[String]
  verified_at : String
}

///|
pub fn HandoffVerification::new(
  status~ : String,
  evidence_ids~ : Array[String],
  commands~ : Array[String],
  verified_at~ : String = "",
) -> HandoffVerification {
  { status, evidence_ids, commands, verified_at }
}

///|
pub fn HandoffVerification::to_json(
  self : HandoffVerification,
) -> @json.Json {
  json_object([
    ("status", json_string(self.status)),
    ("evidence_ids", json_string_array(self.evidence_ids)),
    ("commands", json_string_array(self.commands)),
    ("verified_at", json_string(self.verified_at)),
  ])
}

///|
pub fn handoff_verification_from_json(
  json : @json.Json,
) -> HandoffVerification? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  Some({
    status: string_field_or(object, "status", HANDOFF_VERIFICATION_UNVERIFIED),
    evidence_ids: string_array_field(object, "evidence_ids"),
    commands: string_array_field(object, "commands"),
    verified_at: string_field_or(object, "verified_at", ""),
  })
}

///|
pub fn handoff_verification_is_known(status : String) -> Bool {
  status == HANDOFF_VERIFICATION_UNVERIFIED ||
  status == HANDOFF_VERIFICATION_VERIFIED ||
  status == HANDOFF_VERIFICATION_FAILED ||
  status == HANDOFF_VERIFICATION_WAIVED
}

pub(all) struct HandoffRecord {
  id : String
  team_id : String
  plan_id : String
  from_task_id : String
  to_task_id : String
  from_bot_id : String
  to_bot_id : String
  status : String
  version : Int
  summary : String
  artifact_refs : Array[String]
  commit_ref : CommitRef?
  decision_refs : Array[String]
  constraints : Array[String]
  open_questions : Array[HandoffOpenQuestion]
  verification : HandoffVerification
  submitted_at : String
  accepted_at : String
  rejected_at : String
  accepted_by : String
  rejected_by : String
  reject_reason : String
  hash : String
  created_at : String
  updated_at : String
}

///|
pub fn HandoffRecord::new(
  id~ : String,
  team_id~ : String,
  plan_id~ : String,
  from_task_id~ : String,
  to_task_id~ : String,
  from_bot_id~ : String,
  to_bot_id~ : String,
  summary~ : String,
  verification~ : HandoffVerification,
  created_at~ : String,
  status~ : String = HANDOFF_STATUS_SUBMITTED,
  version~ : Int = 1,
  artifact_refs~ : Array[String] = [],
  commit_ref~ : CommitRef? = None,
  decision_refs~ : Array[String] = [],
  constraints~ : Array[String] = [],
  open_questions~ : Array[HandoffOpenQuestion] = [],
  submitted_at~ : String = "",
  accepted_at~ : String = "",
  rejected_at~ : String = "",
  accepted_by~ : String = "",
  rejected_by~ : String = "",
  reject_reason~ : String = "",
  hash~ : String = "",
) -> HandoffRecord {
  {
    id,
    team_id,
    plan_id,
    from_task_id,
    to_task_id,
    from_bot_id,
    to_bot_id,
    status,
    version,
    summary,
    artifact_refs,
    commit_ref,
    decision_refs,
    constraints,
    open_questions,
    verification,
    submitted_at,
    accepted_at,
    rejected_at,
    accepted_by,
    rejected_by,
    reject_reason,
    hash,
    created_at,
    updated_at: created_at,
  }
}

///|
pub fn HandoffRecord::to_json(self : HandoffRecord) -> @json.Json {
  let entries : Array[(String, @json.Json)] = [
    ("id", json_string(self.id)),
    ("team_id", json_string(self.team_id)),
    ("plan_id", json_string(self.plan_id)),
    ("from_task_id", json_string(self.from_task_id)),
    ("to_task_id", json_string(self.to_task_id)),
    ("from_bot_id", json_string(self.from_bot_id)),
    ("to_bot_id", json_string(self.to_bot_id)),
    ("status", json_string(self.status)),
    ("version", json_int(self.version)),
    ("summary", json_string(self.summary)),
    ("artifact_refs", json_string_array(self.artifact_refs)),
    ("decision_refs", json_string_array(self.decision_refs)),
    ("constraints", json_string_array(self.constraints)),
    (
      "open_questions",
      json_array(
        self.open_questions.map(fn(question) { question.to_json() }),
      ),
    ),
    ("verification", self.verification.to_json()),
    ("submitted_at", json_string(self.submitted_at)),
    ("accepted_at", json_string(self.accepted_at)),
    ("rejected_at", json_string(self.rejected_at)),
    ("accepted_by", json_string(self.accepted_by)),
    ("rejected_by", json_string(self.rejected_by)),
    ("reject_reason", json_string(self.reject_reason)),
    ("hash", json_string(self.hash)),
    ("created_at", json_string(self.created_at)),
    ("updated_at", json_string(self.updated_at)),
  ]
  match self.commit_ref {
    Some(value) => entries.push(("commit_ref", value.to_json()))
    None => ()
  }
  json_object(entries)
}

///|
pub fn handoff_from_json(json : @json.Json) -> HandoffRecord? {
  let object = match as_object(json) {
    Some(value) => value
    None => return None
  }
  let id = match string_field(object, "id") {
    Some(value) => value
    None => return None
  }
  let verification = match object.get("verification") {
    Some(value) =>
      match handoff_verification_from_json(value) {
        Some(parsed) => parsed
        None =>
          HandoffVerification::new(
            status=HANDOFF_VERIFICATION_UNVERIFIED,
            evidence_ids=[],
            commands=[],
          )
      }
    None =>
      HandoffVerification::new(
        status=HANDOFF_VERIFICATION_UNVERIFIED,
        evidence_ids=[],
        commands=[],
      )
  }
  let open_questions : Array[HandoffOpenQuestion] = []
  match object.get("open_questions") {
    Some(@json.Json::Array(items)) =>
      for item in items {
        match handoff_open_question_from_json(item) {
          Some(question) => open_questions.push(question)
          None => return None
        }
      }
    _ => ()
  }
  let commit_ref = match object.get("commit_ref") {
    Some(value) => commit_ref_from_json(value)
    None => None
  }
  Some({
    id,
    team_id: string_field_or(object, "team_id", ""),
    plan_id: string_field_or(object, "plan_id", ""),
    from_task_id: string_field_or(object, "from_task_id", ""),
    to_task_id: string_field_or(object, "to_task_id", ""),
    from_bot_id: string_field_or(object, "from_bot_id", ""),
    to_bot_id: string_field_or(object, "to_bot_id", ""),
    status: string_field_or(object, "status", HANDOFF_STATUS_SUBMITTED),
    version: int_field_or(object, "version", 1),
    summary: string_field_or(object, "summary", ""),
    artifact_refs: string_array_field(object, "artifact_refs"),
    commit_ref,
    decision_refs: string_array_field(object, "decision_refs"),
    constraints: string_array_field(object, "constraints"),
    open_questions,
    verification,
    submitted_at: string_field_or(object, "submitted_at", ""),
    accepted_at: string_field_or(object, "accepted_at", ""),
    rejected_at: string_field_or(object, "rejected_at", ""),
    accepted_by: string_field_or(object, "accepted_by", ""),
    rejected_by: string_field_or(object, "rejected_by", ""),
    reject_reason: string_field_or(object, "reject_reason", ""),
    hash: string_field_or(object, "hash", ""),
    created_at: string_field_or(object, "created_at", ""),
    updated_at: string_field_or(object, "updated_at", ""),
  })
}

///|
pub fn handoff_status_is_known(status : String) -> Bool {
  status == HANDOFF_STATUS_DRAFT ||
  status == HANDOFF_STATUS_SUBMITTED ||
  status == HANDOFF_STATUS_ACCEPTED ||
  status == HANDOFF_STATUS_REJECTED ||
  status == HANDOFF_STATUS_SUPERSEDED
}

///|
pub fn handoff_has_blocking_question(record : HandoffRecord) -> Bool {
  let mut blocking = false
  for question in record.open_questions {
    if question.blocking {
      blocking = true
    }
  }
  blocking
}

///|
pub fn handoff_hash_payload(record : HandoffRecord) -> @json.Json {
  let entries : Array[(String, @json.Json)] = [
    ("team_id", json_string(record.team_id)),
    ("plan_id", json_string(record.plan_id)),
    ("from_task_id", json_string(record.from_task_id)),
    ("to_task_id", json_string(record.to_task_id)),
    ("from_bot_id", json_string(record.from_bot_id)),
    ("to_bot_id", json_string(record.to_bot_id)),
    ("version", json_int(record.version)),
    ("summary", json_string(record.summary)),
    ("artifact_refs", json_string_array(record.artifact_refs)),
    ("decision_refs", json_string_array(record.decision_refs)),
    ("constraints", json_string_array(record.constraints)),
    (
      "open_questions",
      json_array(
        record.open_questions.map(fn(question) { question.to_json() }),
      ),
    ),
    ("verification", record.verification.to_json()),
  ]
  match record.commit_ref {
    Some(value) => entries.push(("commit_ref", value.to_json()))
    None => ()
  }
  json_object(entries)
}

///|
pub fn handoff_compute_hash(record : HandoffRecord) -> String {
  "sha256:" +
  trigger_sha256_hex(trigger_canonical_json(handoff_hash_payload(record)))
}

///|
pub fn handoff_validate(record : HandoffRecord) -> Array[String] {
  let issues : Array[String] = []
  if record.id.trim() == "" || !record.id.has_prefix(HANDOFF_ID_PREFIX + "_") {
    issues.push("id must be a hnd_ id")
  }
  if record.team_id.trim() == "" || record.plan_id.trim() == "" {
    issues.push("team_id and plan_id are required")
  }
  if record.from_task_id.trim() == "" || record.to_task_id.trim() == "" {
    issues.push("from_task_id and to_task_id are required")
  }
  if record.from_task_id == record.to_task_id {
    issues.push("from_task_id and to_task_id must differ")
  }
  if record.from_bot_id.trim() == "" || record.to_bot_id.trim() == "" {
    issues.push("from_bot_id and to_bot_id are required")
  }
  if record.from_bot_id == record.to_bot_id {
    issues.push("a Handoff cannot use the same Bot on both sides")
  }
  if !handoff_status_is_known(record.status) {
    issues.push("status is not a known Handoff status")
  }
  if record.version < 1 {
    issues.push("version must be at least 1")
  }
  if record.summary.trim() == "" ||
    record.summary.length() > TEAM_HANDOFF_SUMMARY_LIMIT {
    issues.push("summary must be 1..8000 characters")
  }
  if record.artifact_refs.length() > 32 {
    issues.push("artifact_refs exceeds 32 entries")
  }
  for artifact in record.artifact_refs {
    if artifact.trim() == "" {
      issues.push("artifact_refs contains an empty reference")
    }
  }
  if record.constraints.length() > 20 {
    issues.push("constraints exceeds 20 entries")
  }
  for constraint in record.constraints {
    if constraint.trim() == "" {
      issues.push("constraints contains an empty entry")
    }
  }
  if record.open_questions.length() > 20 {
    issues.push("open_questions exceeds 20 entries")
  }
  for question in record.open_questions {
    if question.text.trim() == "" {
      issues.push("open_questions contains an empty text")
    }
  }
  if !handoff_verification_is_known(record.verification.status) {
    issues.push("verification.status is not known")
  }
  if record.verification.status == HANDOFF_VERIFICATION_VERIFIED &&
    record.verification.evidence_ids.is_empty() {
    issues.push("verified Handoff requires at least one evidence id")
  }
  if record.verification.status == HANDOFF_VERIFICATION_WAIVED &&
    record.decision_refs.is_empty() {
    issues.push("waived Handoff requires a Decision reference")
  }
  if record.status == HANDOFF_STATUS_REJECTED &&
    record.reject_reason.trim() == "" {
    issues.push("rejected Handoff requires reject_reason")
  }
  let mut text = record.summary
  for constraint in record.constraints {
    text = text + "\n" + constraint
  }
  for question in record.open_questions {
    text = text + "\n" + question.text
  }
  if team_contains_secret(text) {
    issues.push("Handoff text contains a credential-shaped value")
  }
  match record.commit_ref {
    Some(commit) =>
      if commit.sha.trim() == "" {
        issues.push("commit_ref.sha is required")
      } else if team_contains_secret(commit.repo) ||
        team_contains_secret(commit.branch) {
        issues.push("commit_ref contains a credential-shaped value")
      }
    None => ()
  }
  if record.hash != "" && handoff_compute_hash(record) != record.hash {
    issues.push("hash does not match the canonical Handoff payload")
  }
  issues
}

///|
pub fn handoff_validate_ok(record : HandoffRecord) -> Bool {
  handoff_validate(record).is_empty()
}

///|
pub fn handoff_can_accept(record : HandoffRecord) -> Bool {
  record.status == HANDOFF_STATUS_SUBMITTED &&
  (record.verification.status == HANDOFF_VERIFICATION_VERIFIED ||
    record.verification.status == HANDOFF_VERIFICATION_WAIVED) &&
  !handoff_has_blocking_question(record)
}

///|
pub fn handoff_result(record : HandoffRecord) -> @json.Json {
  json_object([("handoff", record.to_json())])
}

///|
pub fn handoffs_result(records : Array[HandoffRecord]) -> @json.Json {
  json_object([
    (
      "handoffs",
      json_array(records.map(fn(record) { record.to_json() })),
    ),
  ])
}

///|
pub fn parse_handoff_list(
  json : @json.Json,
) -> Result[Array[HandoffRecord], String] {
  let object = match as_object(json) {
    Some(value) => value
    None => return Err("handoff.list result is not an object")
  }
  let items = match object.get("handoffs") {
    Some(@json.Json::Array(values)) => values
    _ => return Err("handoff.list result has no handoffs array")
  }
  let out : Array[HandoffRecord] = []
  for item in items {
    match handoff_from_json(item) {
      Some(record) => out.push(record)
      None => return Err("corrupt handoff record")
    }
  }
  Ok(out)
}

// ---------------------------------------------------------------------------
// Review projection
// ---------------------------------------------------------------------------

///|
/// Canonical payload for the durable part of the Review projection. Review
/// has no record and no lifecycle; the hash binds a Decision to the exact
/// snapshot of Plan/Tasks/Runs/Handoffs/Decisions plus the host-supplied
/// evidence/artifact/worktree/budget snapshot the owner saw.
fn review_hash_payload_internal(
  team : TeamRecord,
  plan : PlanRecord?,
  tasks : Array[TaskRecord],
  runs : Array[RunRecord],
  handoffs : Array[HandoffRecord],
  decisions : Array[DecisionRecord],
  snapshot : @json.Json?,
) -> @json.Json {
  let entries : Array[(String, @json.Json)] = [
    ("team", team.to_json()),
    (
      "plan",
      match plan {
        Some(record) => record.to_json()
        None => json_null()
      },
    ),
    ("tasks", json_array(tasks.map(fn(record) { record.to_json() }))),
    ("runs", json_array(runs.map(fn(record) { record.to_json() }))),
    (
      "handoffs",
      json_array(handoffs.map(fn(record) { record.to_json() })),
    ),
    (
      "decisions",
      json_array(decisions.map(fn(record) { record.to_json() })),
    ),
  ]
  match snapshot {
    Some(value) => entries.push(("snapshot", value))
    None => ()
  }
  json_object(entries)
}

///|
/// Legacy shape used by callers that only have durable domain records. It is
/// byte-compatible with the pre-S4 Review hash.
pub fn review_hash_payload(
  team : TeamRecord,
  plan : PlanRecord?,
  tasks : Array[TaskRecord],
  runs : Array[RunRecord],
  handoffs : Array[HandoffRecord],
  decisions : Array[DecisionRecord],
) -> @json.Json {
  review_hash_payload_internal(
    team,
    plan,
    tasks,
    runs,
    handoffs,
    decisions,
    None,
  )
}

///|
/// Canonical payload for the full read-only Review projection. The snapshot
/// contains host-owned Evidence/Artifacts/Worktrees/Budget and is folded into
/// the same hash so `review.request` and `review.get` bind the same view.
pub fn review_hash_payload_with_snapshot(
  team : TeamRecord,
  plan : PlanRecord?,
  tasks : Array[TaskRecord],
  runs : Array[RunRecord],
  handoffs : Array[HandoffRecord],
  decisions : Array[DecisionRecord],
  snapshot : @json.Json,
) -> @json.Json {
  review_hash_payload_internal(
    team,
    plan,
    tasks,
    runs,
    handoffs,
    decisions,
    Some(snapshot),
  )
}

///|
pub fn review_compute_hash(
  team : TeamRecord,
  plan : PlanRecord?,
  tasks : Array[TaskRecord],
  runs : Array[RunRecord],
  handoffs : Array[HandoffRecord],
  decisions : Array[DecisionRecord],
) -> String {
  "sha256:" +
  trigger_sha256_hex(
    trigger_canonical_json(
      review_hash_payload(team, plan, tasks, runs, handoffs, decisions),
    ),
  )
}

///|
pub fn review_compute_hash_with_snapshot(
  team : TeamRecord,
  plan : PlanRecord?,
  tasks : Array[TaskRecord],
  runs : Array[RunRecord],
  handoffs : Array[HandoffRecord],
  decisions : Array[DecisionRecord],
  snapshot : @json.Json,
) -> String {
  "sha256:" +
  trigger_sha256_hex(
    trigger_canonical_json(
      review_hash_payload_with_snapshot(
        team,
        plan,
        tasks,
        runs,
        handoffs,
        decisions,
        snapshot,
      ),
    ),
  )
}

///|
pub fn review_result(
  team : TeamRecord,
  plan : PlanRecord?,
  tasks : Array[TaskRecord],
  runs : Array[RunRecord],
  handoffs : Array[HandoffRecord],
  decisions : Array[DecisionRecord],
) -> @json.Json {
  let review_hash = review_compute_hash(
    team,
    plan,
    tasks,
    runs,
    handoffs,
    decisions,
  )
  json_object([
    (
      "review",
      json_object([
        ("team", team.to_json()),
        (
          "plan",
          match plan {
            Some(record) => record.to_json()
            None => json_null()
          },
        ),
        ("tasks", json_array(tasks.map(fn(record) { record.to_json() }))),
        ("runs", json_array(runs.map(fn(record) { record.to_json() }))),
        (
          "handoffs",
          json_array(handoffs.map(fn(record) { record.to_json() })),
        ),
        (
          "decisions",
          json_array(decisions.map(fn(record) { record.to_json() })),
        ),
        ("review_hash", json_string(review_hash)),
      ]),
    ),
  ])
}

// ---------------------------------------------------------------------------
// Secret detection and handoff text bounds
// ---------------------------------------------------------------------------

///|
/// `redact_secrets` is lossy exactly when it found a credential-shaped token;
/// a mismatch is therefore a safe rejection signal. The raw text is never
/// persisted when this returns true.
pub fn team_contains_secret(text : String) -> Bool {
  redact_secrets(text) != text
}

///|
pub fn team_text_is_bounded(text : String, limit : Int) -> Bool {
  text.length() <= limit &&
  text.length() <= TEAM_HANDOFF_TEXT_LIMIT
}
