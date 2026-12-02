///|
/// S1 whitebox tests: Team/Plan/Handoff/Review RPCs and the one atomic
/// materialization path (Plan + Tasks + answering Decision).

fn teams_host_sink() -> Sink {
  let queue : @aqueue.Queue[String] = @aqueue.Queue(kind=Unbounded)
  { queue, subscribed: Ref(false), closed: Ref(false) }
}

fn teams_host_response(text : String) -> @contracts.RpcResponse raise {
  let json = @json.parse(text) catch {
    _ => fail("RPC response is not JSON: " + text)
  }
  match @contracts.parse_response(json) {
    Ok(value) => value
    Err(message) => fail("RPC response is malformed: " + message)
  }
}

fn teams_host_result(text : String) -> @json.Json raise {
  let response = teams_host_response(text)
  match response.error {
    Some(error) => fail("RPC error: " + error.message)
    None => ()
  }
  match response.result {
    Some(value) => value
    None => fail("RPC response has no result")
  }
}

fn teams_host_error(text : String) -> @contracts.RpcError raise {
  let response = teams_host_response(text)
  match response.error {
    Some(error) => error
    None => fail("RPC response has no error")
  }
}

fn teams_host_field(json : @json.Json, key : String) -> @json.Json raise {
  match @contracts.as_object(json) {
    Some(object) =>
      match object.get(key) {
        Some(value) => value
        None => fail("result has no field: " + key)
      }
    None => fail("result is not a JSON object")
  }
}

fn teams_host_json_string(json : @json.Json, key : String) -> String? {
  match @contracts.as_object(json) {
    Some(object) => @contracts.string_field(object, key)
    None => None
  }
}

fn teams_host_json_int(json : @json.Json, key : String) -> Int? {
  match @contracts.as_object(json) {
    Some(object) => @contracts.int_field(object, key)
    None => None
  }
}

fn teams_host_json_int64(json : @json.Json, key : String) -> Int64? {
  match @contracts.as_object(json) {
    Some(object) => @contracts.int64_field(object, key)
    None => None
  }
}

fn teams_host_array_field(
  json : @json.Json,
  key : String,
) -> Array[@json.Json] raise {
  match @contracts.as_object(json) {
    Some(object) =>
      match object.get(key) {
        Some(@json.Json::Array(items)) => items
        _ => fail("object has no array field: " + key)
      }
    None => fail("value is not a JSON object")
  }
}

async fn teams_host_call(
  state : HostState,
  request : @contracts.RpcRequest,
) -> String raise {
  let sink = teams_host_sink()
  handle_request(state, sink, request)
  sink.queue.get() catch { _ => fail("no RPC response") }
}

fn teams_host_events(
  state : HostState,
  event_type : String,
) -> Array[@contracts.EventEnvelope] raise {
  let events = match state.store.load_events_since(0L, 1_000) {
    Ok(value) => value
    Err(message) => fail("load_events_since failed: " + message)
  }
  events.filter(fn(event) { event.event_type == event_type })
}

async fn teams_host_seed_org(
  state : HostState,
  auto~ : Bool = false,
  verify~ : Array[String] = [],
) -> (String, String, String, String) raise {
  let now = "2026-12-01T00:00:00Z"
  let project_id = @contracts.new_project_id(8_000L)
  let project = @contracts.ProjectRecord::new(
    id=project_id,
    name="Team Lite project",
    repo_url="",
    default_branch="main",
    verify~,
    created_at=now,
  )
  state.mutex.acquire()
  let appended = state.append_project_event(
    @contracts.EVENT_PROJECT_CREATED,
    "project/" + project_id,
    project.to_json(),
    project,
  )
  state.mutex.release()
  match appended {
    Ok(_) => ()
    Err(message) => fail("cannot seed project: " + message)
  }
  let lead = @contracts.new_bot_id(8_001L)
  let builder = @contracts.new_bot_id(8_002L)
  let reviewer = @contracts.new_bot_id(8_003L)
  let seeded : Array[@contracts.BotRecord] = [
    @contracts.BotRecord::new(
      id=lead,
      org_id=@contracts.ORG_LOCAL,
      name="Team Lead",
      created_at=now,
      create_policy=if auto {
        @contracts.BOT_CREATE_POLICY_AUTO
      } else {
        @contracts.BOT_CREATE_POLICY_ASK
      },
    ),
    @contracts.BotRecord::new(
      id=builder,
      org_id=@contracts.ORG_LOCAL,
      name="Team Builder",
      created_at=now,
      create_policy=if auto {
        @contracts.BOT_CREATE_POLICY_AUTO
      } else {
        @contracts.BOT_CREATE_POLICY_ASK
      },
    ),
    @contracts.BotRecord::new(
      id=reviewer,
      org_id=@contracts.ORG_LOCAL,
      name="Team Reviewer",
      created_at=now,
      create_policy=if auto {
        @contracts.BOT_CREATE_POLICY_AUTO
      } else {
        @contracts.BOT_CREATE_POLICY_ASK
      },
    ),
  ]
  state.mutex.acquire()
  for bot in seeded {
    match state.store.create_bot(bot, "owner", "test", now) {
      Ok(_) => ()
      Err(message) => {
        state.mutex.release()
        fail("cannot seed bot: " + message)
      }
    }
  }
  state.mutex.release()
  (project_id, lead, builder, reviewer)
}

fn teams_host_team_params(
  cid : String,
  project_id : String,
  lead : String,
  members : Array[String],
) -> Map[String, @json.Json] {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  params.set("name", @contracts.json_string("Fix CI Team"))
  params.set("goal", @contracts.json_string("Reproduce, repair and verify CI"))
  params.set("project_id", @contracts.json_string(project_id))
  params.set("lead_bot_id", @contracts.json_string(lead))
  params.set(
    "budget",
    @contracts.BudgetPolicy::new(
      wall_ms=1_800_000L,
      model_tokens=4_000_000L,
      cost_micros=0L,
    ).to_json(),
  )
  params.set(
    "member_bot_ids",
    @contracts.json_array(members.map(fn(id) { @contracts.json_string(id) })),
  )
  params
}

async fn teams_host_create_team(
  state : HostState,
  project_id : String,
  lead : String,
  members : Array[String],
) -> @contracts.TeamRecord raise {
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_team_create",
      @contracts.METHOD_TEAM_CREATE,
      teams_host_team_params("cid_team_create", project_id, lead, members),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match @contracts.team_from_json(teams_host_field(teams_host_result(text), "team")) {
    Some(value) => value
    None => fail("malformed team result")
  }
}

fn teams_host_node(
  node_id : String,
  title : String,
  assignee : String,
  deps : Array[String],
  handoff : Bool,
) -> @contracts.PlanNode {
  @contracts.PlanNode::new(
    node_id~,
    title~,
    goal="goal of " + title,
    assignee_bot_id=assignee,
    depends_on=deps,
    acceptance=["reproduced and tested"],
    evidence_required=["command output"],
    budget=@contracts.BudgetPolicy::new(
      wall_ms=0L,
      model_tokens=0L,
      cost_micros=0L,
    ),
    handoff_required=handoff,
  )
}

fn teams_host_plan_params(
  cid : String,
  team_id : String,
  nodes : Array[@contracts.PlanNode],
  edges : Array[@contracts.PlanEdge],
  replan_dispositions~ : Array[@contracts.ReplanDisposition] = [],
) -> Map[String, @json.Json] {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  params.set("team_id", @contracts.json_string(team_id))
  params.set("goal", @contracts.json_string("Fix the failing CI pipeline"))
  params.set(
    "nodes",
    @contracts.json_array(nodes.map(fn(node) { node.to_json() })),
  )
  params.set(
    "edges",
    @contracts.json_array(edges.map(fn(edge) { edge.to_json() })),
  )
  if !replan_dispositions.is_empty() {
    params.set(
      "replan_dispositions",
      @contracts.json_array(
        replan_dispositions.map(fn(disposition) {
          disposition.to_json()
        }),
      ),
    )
  }
  params
}

async fn teams_host_propose(
  state : HostState,
  team_id : String,
  nodes : Array[@contracts.PlanNode],
  edges : Array[@contracts.PlanEdge],
) -> (@contracts.PlanRecord, @contracts.DecisionRecord) raise {
  teams_host_propose_cid(
    state,
    "cid_plan_propose",
    team_id,
    nodes,
    edges,
  )
}

async fn teams_host_propose_cid(
  state : HostState,
  cid : String,
  team_id : String,
  nodes : Array[@contracts.PlanNode],
  edges : Array[@contracts.PlanEdge],
  replan_dispositions~ : Array[@contracts.ReplanDisposition] = [],
) -> (@contracts.PlanRecord, @contracts.DecisionRecord) raise {
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_" + cid,
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params(
        cid,
        team_id,
        nodes,
        edges,
        replan_dispositions=replan_dispositions,
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let result = teams_host_result(text)
  let plan = match
    @contracts.plan_from_json(teams_host_field(result, "plan")) {
    Some(value) => value
    None => fail("malformed plan result")
  }
  let decision = match
    @contracts.decision_from_json(teams_host_field(result, "decision")) {
    Some(value) => value
    None => fail("malformed decision result")
  }
  (plan, decision)
}

async fn teams_host_respond(
  state : HostState,
  decision_id : String,
  option_id : String,
) -> @json.Json raise {
  let text = teams_host_respond_cid(
    state,
    "cid_respond_" + decision_id,
    decision_id,
    option_id,
    "owner",
  ) catch {
    error => fail(error.to_string())
  }
  teams_host_result(text)
}

async fn teams_host_respond_cid(
  state : HostState,
  cid : String,
  decision_id : String,
  option_id : String,
  answered_by : String,
) -> String raise {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  params.set("decision_id", @contracts.json_string(decision_id))
  params.set("option_id", @contracts.json_string(option_id))
  params.set("text", @contracts.json_string("owner " + option_id))
  params.set("answered_by", @contracts.json_string(answered_by))
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_" + cid,
      @contracts.METHOD_DECISION_RESPOND,
      params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  text
}

async fn teams_host_respond_as(
  state : HostState,
  cid : String,
  decision_id : String,
  option_id : String,
  answered_by : String,
) -> String raise {
  teams_host_respond_cid(state, cid, decision_id, option_id, answered_by)
}

async fn teams_host_archive_bot(
  state : HostState,
  bot_id : String,
) -> @contracts.BotRecord raise {
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_archive_" + bot_id,
      @contracts.METHOD_BOT_ARCHIVE,
      @contracts.bot_archive_params("cid_archive_" + bot_id, bot_id, "test"),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match @contracts.bot_from_result(teams_host_result(text)) {
    Ok(value) => value
    Err(message) => fail("bot.archive result: " + message)
  }
}

async fn teams_host_archive_team(
  state : HostState,
  team_id : String,
  expected_version : Int,
) -> @contracts.TeamRecord raise {
  let params : Map[String, @json.Json] = Map([])
  params.set(
    "client_request_id",
    @contracts.json_string("cid_archive_team_" + team_id),
  )
  params.set("team_id", @contracts.json_string(team_id))
  params.set("expected_version", @contracts.json_int(expected_version))
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_archive_team_" + team_id,
      @contracts.METHOD_TEAM_ARCHIVE,
      params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match
    @contracts.team_from_json(
      teams_host_field(teams_host_result(text), "team"),
    ) {
    Some(value) => value
    None => fail("team.archive result: malformed team")
  }
}

fn teams_host_task_for_node(
  tasks : Array[@contracts.TaskRecord],
  node_id : String,
) -> @contracts.TaskRecord raise {
  for task in tasks {
    if task.plan_node_id == node_id {
      return task
    }
  }
  fail("no Task materialized for node " + node_id)
}

///|
fn teams_host_event_count(state : HostState) -> Int raise {
  let events = match state.store.load_events_since(0L, 10_000) {
    Ok(value) => value
    Err(message) => fail("load_events_since failed: " + message)
  }
  events.length()
}

///|
fn teams_host_run_status_params(
  cid : String,
  team_id : String,
  plan_id : String,
  plan_version : Int,
) -> Map[String, @json.Json] {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  params.set("team_id", @contracts.json_string(team_id))
  if plan_id != "" {
    params.set("plan_id", @contracts.json_string(plan_id))
  }
  if plan_version != 0 {
    params.set("plan_version", @contracts.json_int(plan_version))
  }
  params
}

///|
fn teams_host_budget_params(
  cid : String,
  team_id : String,
  plan_id : String,
  task_id : String,
  run_id : String,
) -> Map[String, @json.Json] {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  if team_id != "" {
    params.set("team_id", @contracts.json_string(team_id))
  }
  if plan_id != "" {
    params.set("plan_id", @contracts.json_string(plan_id))
  }
  if task_id != "" {
    params.set("task_id", @contracts.json_string(task_id))
  }
  if run_id != "" {
    params.set("run_id", @contracts.json_string(run_id))
  }
  params
}

///|
fn teams_host_merge_retry_params(
  team_id : String,
  plan_id : String,
  plan_version : Int,
  node_id : String,
  decision_id : String,
  cid : String,
) -> Map[String, @json.Json] {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  params.set("team_id", @contracts.json_string(team_id))
  params.set("plan_id", @contracts.json_string(plan_id))
  params.set("plan_version", @contracts.json_int(plan_version))
  params.set("node_id", @contracts.json_string(node_id))
  params.set("decision_id", @contracts.json_string(decision_id))
  params
}

///|
async fn teams_host_seed_reservation(
  state : HostState,
  team : @contracts.TeamRecord,
  plan : @contracts.PlanRecord,
  task : @contracts.TaskRecord,
  run_id : String,
) -> @contracts.BudgetReservation raise {
  let reservation = @contracts.BudgetReservation::new(
    id="brs_01TEST00000000000000000000",
    team_id=team.id,
    plan_id=plan.id,
    plan_version=plan.version,
    plan_node_id=task.plan_node_id,
    task_id=task.id,
    run_id~,
    stable_key="run/" + run_id,
    reserved=@contracts.BudgetUsage::new(
      wall_ms=300_000L,
      model_tokens=10_000L,
      cost_micros=200_000L,
    ),
    created_at="2026-12-01T00:10:00Z",
  )
  state.mutex.acquire()
  let event = state.next_envelope(
    @contracts.EVENT_BUDGET_RESERVED,
    "budget/" + reservation.id,
    reservation.to_json(),
  )
  let stored = state.store.record_budget_reservation_event(
    event,
    reservation,
  )
  state.mutex.release()
  match stored {
    Ok(_) => ()
    Err(message) => fail("cannot seed reservation: " + message)
  }
  reservation
}

///|
async fn teams_host_seed_merge_decision(
  state : HostState,
  team : @contracts.TeamRecord,
  plan : @contracts.PlanRecord,
  node_id : String,
  decision_id : String,
  option_id : String,
) -> @contracts.DecisionRecord raise {
  let pending = @contracts.DecisionRecord::new(
    id=decision_id,
    kind=@contracts.DECISION_KIND_MERGE_CONFLICT,
    title="Merge conflict",
    detail="The worker branch conflicts with the base branch.",
    session_id="",
    agent_id="",
    options=[
      @contracts.DecisionOption::new(
        option_id=@contracts.DECISION_OPTION_RETRY,
        name="Retry merge",
        kind="allow_once",
      ),
      @contracts.DecisionOption::new(
        option_id=@contracts.DECISION_OPTION_CANCEL,
        name="Cancel",
        kind="reject_once",
      ),
    ],
    created_at="2026-12-01T00:11:00Z",
  ).with_team_scope(
    team_id=team.id,
    plan_id=plan.id,
    plan_hash=plan.hash,
    plan_version=plan.version,
    plan_node_id=node_id,
  )
  let answered = {
    ..pending,
    status: @contracts.DECISION_STATUS_ANSWERED,
    option_id: option_id,
    answered_by: "owner",
    answered_at: "2026-12-01T00:12:00Z",
  }
  state.mutex.acquire()
  let appended = state.append_decision_event(
    @contracts.EVENT_DECISION_RESPONDED,
    answered.id,
    @contracts.decision_payload(answered),
    answered,
  )
  state.mutex.release()
  match appended {
    Ok(_) => ()
    Err(message) => fail("cannot seed merge Decision: " + message)
  }
  answered
}

async test "Plan approval materializes the whole DAG and rejects stale teams" {
  let state = host_test_state("/tmp/monexus-host-team-approval-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  assert_eq(team.version, 1)
  assert_eq(team.member_bot_ids.length(), 3)

  let stale_params : Map[String, @json.Json] = Map([])
  stale_params.set("client_request_id", @contracts.json_string("cid_team_stale"))
  stale_params.set("team_id", @contracts.json_string(team.id))
  stale_params.set("expected_version", @contracts.json_int(99))
  stale_params.set("name", @contracts.json_string("Stale rename"))
  let stale_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_team_stale",
      @contracts.METHOD_TEAM_UPDATE,
      stale_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let stale_error = teams_host_error(stale_text)
  assert_true(stale_error.message.contains("stale"))

  let node_one = teams_host_node("n1", "Reproduce", builder, [], false)
  let node_two = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (plan, decision) = teams_host_propose(
    state,
    team.id,
    [node_one, node_two],
    [edge],
  ) catch {
    error => fail(error.to_string())
  }
  assert_eq(plan.status, @contracts.PLAN_STATUS_PROPOSED)
  assert_eq(decision.status, @contracts.DECISION_STATUS_PENDING)
  assert_eq(decision.kind, @contracts.DECISION_KIND_PLAN_APPROVAL)

  let before = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(before.length(), 0)

  let approved_result = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let approved = match
    @contracts.plan_from_json(teams_host_field(approved_result, "plan")) {
    Some(value) => value
    None => fail("malformed approved plan")
  }
  assert_eq(approved.status, @contracts.PLAN_STATUS_APPROVED)
  assert_eq(approved.decision_id, decision.id)
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks.length(), 2)
  let first = teams_host_task_for_node(tasks, "n1")
  let second = teams_host_task_for_node(tasks, "n2")
  assert_eq(first.status, @contracts.TASK_STATUS_PLANNED)
  assert_eq(second.depends_on.length(), 1)
  assert_eq(second.depends_on[0], first.id)
  assert_eq(second.assignee_bot_id, reviewer)
  assert_eq(second.handoff_required, true)
  assert_eq(teams_host_events(state, @contracts.EVENT_PLAN_APPROVED).length(), 1)
  assert_eq(
    teams_host_events(state, @contracts.EVENT_TASK_PLAN_MATERIALIZED).length(),
    2,
  )

  let duplicate = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_respond_again",
      @contracts.METHOD_DECISION_RESPOND,
      teams_host_respond_params("cid_respond_again", decision.id, "approve"),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let duplicate_error = teams_host_error(duplicate)
  assert_true(duplicate_error.message.contains("already"))
  let after_duplicate = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(after_duplicate.length(), 2)
  state.store.close()
}

///|
fn teams_host_respond_params(
  cid : String,
  decision_id : String,
  option_id : String,
) -> Map[String, @json.Json] {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  params.set("decision_id", @contracts.json_string(decision_id))
  params.set("option_id", @contracts.json_string(option_id))
  params
}

async test "Plan proposal rejects a cycle without persisting anything" {
  let state = host_test_state("/tmp/monexus-host-team-cycle-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "One", builder, ["n2"], false)
  let second = teams_host_node("n2", "Two", builder, ["n1"], false)
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_cycle",
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params("cid_cycle", team.id, [first, second], []),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let error = teams_host_error(text)
  assert_true(error.message.contains("cycle"))
  let plans = match state.store.list_plans(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(plans.length(), 0)
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks.length(), 0)
  state.store.close()
}

///|
async test "Plan materialization prefers node verify over project verify" {
  let state = host_test_state("/tmp/monexus-host-team-node-verify-test", false)
    catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(
    state,
    verify=["moon check --target native"],
  ) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let node_one = {
    ..teams_host_node("n1", "Reproduce", builder, [], false),
    verify: ["sh -c 'grep -q failure ci.log'"],
  }
  let node_two = teams_host_node("n2", "Fix", builder, ["n1"], false)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (_, decision) = teams_host_propose(
    state,
    team.id,
    [node_one, node_two],
    [edge],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let first = teams_host_task_for_node(tasks, "n1")
  let second = teams_host_task_for_node(tasks, "n2")
  assert_eq(first.verify.length(), 1)
  assert_eq(first.verify[0], "sh -c 'grep -q failure ci.log'")
  assert_eq(second.verify.length(), 1)
  assert_eq(second.verify[0], "moon check --target native")
  state.store.close()
}

///|
async test "Plan proposal rejects invalid verify without persisting anything" {
  let state = host_test_state("/tmp/monexus-host-team-invalid-verify-test", false)
    catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let node = {
    ..teams_host_node("n1", "One", builder, [], false),
    verify: ["  "],
  }
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_invalid_verify",
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params("cid_invalid_verify", team.id, [node], []),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let error = teams_host_error(text)
  assert_true(error.message.contains("verify contains an empty entry"))
  let plans = match state.store.list_plans(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(plans.length(), 0)
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks.length(), 0)
  let decisions = match state.store.list_decisions("", "") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let approvals = decisions.filter(fn(item) {
    item.kind == @contracts.DECISION_KIND_PLAN_APPROVAL &&
    item.team_id == team.id
  })
  assert_eq(approvals.length(), 0)
  state.store.close()
}

async test "Handoff accept requires verification, hash and submitted status" {
  let state = host_test_state("/tmp/monexus-host-team-handoff-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let (_, decision) = teams_host_propose(
    state,
    team.id,
    [first, second],
    [@contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let source = teams_host_task_for_node(tasks, "n1")
  let target = teams_host_task_for_node(tasks, "n2")
  let now = "2026-12-01T00:00:00Z"
  let source_run = @contracts.RunRecord::new(
    id="run_01TEST000000000000000000H1",
    task_id=source.id,
    agent_id="",
    machine_id="",
    workspace_id="",
    worktree_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="moon test",
    prompt="",
    idempotency_key="handoff-ref/" + source.id,
    created_at=now,
    team_id=team.id,
    plan_id=source.plan_id,
    plan_node_id=source.plan_node_id,
    plan_version=source.plan_version,
  )
  let source_run = {
    ..source_run,
    status: @contracts.RUN_STATUS_SUCCEEDED,
    stop_reason: @contracts.STOP_REASON_VERIFIED,
    started_at: now,
    finished_at: now,
    updated_at: now,
  }
  state.mutex.acquire()
  let run_ok = state.append_run_event(
    @contracts.EVENT_RUN_SUCCEEDED,
    "run/" + source_run.id,
    source_run.to_json(),
    source_run,
  )
  state.mutex.release()
  match run_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed source Run: " + message)
  }
  let source_evidence = {
    ..@contracts.EvidenceRecord::new(
      id="evd_01TEST000000000000000000H1",
      run_id=source_run.id,
      name="source proof",
      kind="test",
      command="moon test",
      started_at=now,
    ),
    exit_code: 0,
    passed: true,
    finished_at: now,
  }
  state.mutex.acquire()
  let evidence_ok = state.append_evidence_event(
    @contracts.EVENT_RUN_EVIDENCE,
    source_evidence.id,
    source_evidence.to_json(),
    source_evidence,
    source_run,
  )
  state.mutex.release()
  match evidence_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed source Evidence: " + message)
  }
  let source_artifact = @contracts.ArtifactRecord::new(
    id="art_01TEST000000000000000000H1",
    session_id="",
    run_id=source_run.id,
    kind="output",
    uri="/tmp/source-proof.txt",
    digest="sha256:source-proof",
    size=12,
    media_type="text/plain",
    created_at=now,
  )
  state.mutex.acquire()
  let artifact_ok = state.append_artifact_event(
    @contracts.EVENT_ARTIFACT_CREATED,
    source_artifact.id,
    @contracts.artifact_payload(source_artifact),
    source_artifact,
  )
  state.mutex.release()
  match artifact_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed source Artifact: " + message)
  }
  let source_decision = @contracts.DecisionRecord::new(
    id="dec_01TEST000000000000000000H1",
    kind=@contracts.DECISION_KIND_VERIFY,
    title="Source proof accepted",
    detail="handoff reference fixture",
    session_id="",
    agent_id="",
    options=[
      @contracts.DecisionOption::new(
        option_id=@contracts.DECISION_OPTION_WAIVE,
        name="Waive",
        kind="allow_once",
      ),
      @contracts.DecisionOption::new(
        option_id=@contracts.DECISION_OPTION_FAIL,
        name="Fail",
        kind="deny",
      ),
    ],
    created_at=now,
    run_id=source_run.id,
  ).with_team_scope(
    team_id=team.id,
    plan_id=source.plan_id,
    plan_version=source.plan_version,
    plan_node_id=source.plan_node_id,
  )
  let source_decision = {
    ..source_decision,
    status: @contracts.DECISION_STATUS_ANSWERED,
    option_id: @contracts.DECISION_OPTION_WAIVE,
    answered_by: "owner",
    answered_at: now,
  }
  state.mutex.acquire()
  let decision_ok = state.append_decision_event(
    @contracts.EVENT_DECISION_REQUESTED,
    "decision/" + source_decision.id,
    @contracts.decision_payload(source_decision),
    source_decision,
  )
  state.mutex.release()
  match decision_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed source Decision: " + message)
  }

  let unverified = teams_host_handoff_submit(
    state,
    source.id,
    target.id,
    @contracts.HandoffVerification::new(
      status=@contracts.HANDOFF_VERIFICATION_UNVERIFIED,
      evidence_ids=[],
      commands=[],
    ),
    "cid_handoff_v1",
    "req_handoff_v1",
  ) catch {
    error => fail(error.to_string())
  }
  assert_eq(unverified.version, 1)
  let accept_v1 = teams_host_handoff_accept(
    state, unverified.id, unverified.hash, "cid_accept_v1",
  ) catch {
    error => fail(error.to_string())
  }
  assert_true(teams_host_error(accept_v1).message.contains("not acceptable"))

  let reject_params : Map[String, @json.Json] = Map([])
  reject_params.set("client_request_id", @contracts.json_string("cid_reject_v1"))
  reject_params.set("handoff_id", @contracts.json_string(unverified.id))
  reject_params.set("reason", @contracts.json_string("no proof"))
  let rejected_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_reject_v1",
      @contracts.METHOD_HANDOFF_REJECT,
      reject_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let rejected = match
    @contracts.handoff_from_json(teams_host_field(teams_host_result(rejected_text), "handoff")) {
    Some(value) => value
    None => fail("malformed rejected handoff")
  }
  assert_eq(rejected.status, @contracts.HANDOFF_STATUS_REJECTED)
  assert_eq(rejected.reject_reason, "no proof")

  let bad_params : Map[String, @json.Json] = Map([])
  bad_params.set("client_request_id", @contracts.json_string("cid_handoff_bad_refs"))
  bad_params.set("from_task_id", @contracts.json_string(source.id))
  bad_params.set("to_task_id", @contracts.json_string(target.id))
  bad_params.set("summary", @contracts.json_string("bad references"))
  bad_params.set(
    "artifact_refs",
    @contracts.json_string_array(["art_outside"]),
  )
  bad_params.set(
    "decision_refs",
    @contracts.json_string_array(["dec_outside"]),
  )
  bad_params.set(
    "verification",
    @contracts.HandoffVerification::new(
      status=@contracts.HANDOFF_VERIFICATION_VERIFIED,
      evidence_ids=["evd_outside"],
      commands=["moon test"],
    ).to_json(),
  )
  let bad_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_handoff_bad_refs",
      @contracts.METHOD_HANDOFF_SUBMIT,
      bad_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let bad_error = teams_host_error(bad_text)
  assert_true(bad_error.message.contains("artifact_refs contains"))
  assert_true(bad_error.message.contains("verification.evidence_ids contains"))
  assert_true(bad_error.message.contains("decision_refs contains"))

  let verified = teams_host_handoff_submit(
    state,
    source.id,
    target.id,
    @contracts.HandoffVerification::new(
      status=@contracts.HANDOFF_VERIFICATION_VERIFIED,
      evidence_ids=[source_evidence.id],
      commands=["moon test"],
    ),
    "cid_handoff_v2",
    "req_handoff_v2",
    artifact_refs=[source_artifact.id],
    decision_refs=[source_decision.id],
  ) catch {
    error => fail(error.to_string())
  }
  assert_eq(verified.version, 2)
  let accepted_text = teams_host_handoff_accept(
    state, verified.id, verified.hash, "cid_accept_v2",
  ) catch {
    error => fail(error.to_string())
  }
  let accepted = match
    @contracts.handoff_from_json(teams_host_field(teams_host_result(accepted_text), "handoff")) {
    Some(value) => value
    None => fail("malformed accepted handoff")
  }
  assert_eq(accepted.status, @contracts.HANDOFF_STATUS_ACCEPTED)
  assert_eq(accepted.accepted_by, "owner")
  let accept_again = teams_host_handoff_accept(
    state, verified.id, verified.hash, "cid_accept_again",
  ) catch {
    error => fail(error.to_string())
  }
  assert_true(teams_host_error(accept_again).message.contains("not acceptable"))

  let list_params : Map[String, @json.Json] = Map([])
  list_params.set("client_request_id", @contracts.json_string("cid_handoff_list"))
  list_params.set("task_id", @contracts.json_string(target.id))
  let list_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_handoff_list",
      @contracts.METHOD_HANDOFF_LIST,
      list_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let listed = match @contracts.as_object(teams_host_result(list_text)) {
    Some(object) =>
      match object.get("handoffs") {
        Some(@json.Json::Array(items)) => items
        _ => fail("handoff.list has no handoffs array")
      }
    None => fail("handoff.list result is not an object")
  }
  assert_eq(listed.length(), 2)
  state.store.close()
}

async fn teams_host_handoff_submit(
  state : HostState,
  from_task_id : String,
  to_task_id : String,
  verification : @contracts.HandoffVerification,
  cid : String,
  request_id : String,
  artifact_refs~ : Array[String] = [],
  decision_refs~ : Array[String] = [],
) -> @contracts.HandoffRecord raise {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  params.set("from_task_id", @contracts.json_string(from_task_id))
  params.set("to_task_id", @contracts.json_string(to_task_id))
  params.set("summary", @contracts.json_string("reproduction log and diff"))
  params.set("verification", verification.to_json())
  if !artifact_refs.is_empty() {
    params.set("artifact_refs", @contracts.json_string_array(artifact_refs))
  }
  if !decision_refs.is_empty() {
    params.set("decision_refs", @contracts.json_string_array(decision_refs))
  }
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      request_id,
      @contracts.METHOD_HANDOFF_SUBMIT,
      params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match
    @contracts.handoff_from_json(
      teams_host_field(teams_host_result(text), "handoff"),
    ) {
    Some(value) => value
    None => fail("malformed handoff result")
  }
}

async fn teams_host_handoff_accept(
  state : HostState,
  handoff_id : String,
  hash : String,
  cid : String,
) -> String raise {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string(cid))
  params.set("handoff_id", @contracts.json_string(handoff_id))
  params.set("expected_hash", @contracts.json_string(hash))
  teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_" + cid,
      @contracts.METHOD_HANDOFF_ACCEPT,
      params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
}

async test "Review is a read-only projection and review.request is idempotent" {
  let state = host_test_state("/tmp/monexus-host-team-review-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let (plan, decision) = teams_host_propose(
    state,
    team.id,
    [first, second],
    [@contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }

  let before = teams_host_events(state, @contracts.EVENT_REVIEW_REQUESTED).length()
  let review_params : Map[String, @json.Json] = Map([])
  review_params.set("client_request_id", @contracts.json_string("cid_review_get"))
  review_params.set("team_id", @contracts.json_string(team.id))
  let review_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_review_get",
      @contracts.METHOD_REVIEW_GET,
      review_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let review = teams_host_field(teams_host_result(review_text), "review")
  let review_tasks = match @contracts.as_object(review) {
    Some(object) =>
      match object.get("tasks") {
        Some(@json.Json::Array(items)) => items
        _ => fail("review has no tasks array")
      }
    None => fail("review is not an object")
  }
  assert_eq(review_tasks.length(), 2)
  assert_eq(
    @contracts.string_field_or(
      match @contracts.as_object(review) {
        Some(object) => object
        None => fail("review is not an object")
      },
      "state",
      "",
    ),
    "not_ready",
  )
  assert_eq(teams_host_array_field(review, "blockers").length(), 0)
  let sections = teams_host_field(review, "sections")
  let dag = teams_host_field(sections, "dag")
  assert_eq(teams_host_array_field(dag, "nodes").length(), 2)
  assert_eq(teams_host_array_field(dag, "edges").length(), 1)
  assert_eq(teams_host_array_field(sections, "workers").length(), 3)
  assert_eq(teams_host_array_field(sections, "evidence").length(), 0)
  assert_eq(teams_host_array_field(sections, "artifacts").length(), 0)
  assert_eq(teams_host_array_field(sections, "worktrees").length(), 0)
  assert_eq(teams_host_array_field(sections, "runs").length(), 0)
  let budget = teams_host_field(sections, "budget")
  match @contracts.as_object(budget) {
    Some(object) => {
      match object.get("cap") {
        Some(_) => ()
        None => fail("review budget has no cap")
      }
      match object.get("reserved") {
        Some(_) => ()
        None => fail("review budget has no reserved usage")
      }
      match object.get("spent") {
        Some(_) => ()
        None => fail("review budget has no spent usage")
      }
      match object.get("remaining") {
        Some(_) => ()
        None => fail("review budget has no remaining usage")
      }
    }
    None => fail("review budget is not an object")
  }
  let review_hash = @contracts.string_field_or(
    match @contracts.as_object(review) {
      Some(object) => object
      None => fail("review is not an object")
    },
    "review_hash",
    "",
  )
  assert_true(review_hash.has_prefix("sha256:"))
  let after = teams_host_events(state, @contracts.EVENT_REVIEW_REQUESTED).length()
  assert_eq(before, after)

  let request_params : Map[String, @json.Json] = Map([])
  request_params.set("client_request_id", @contracts.json_string("cid_review_request"))
  request_params.set("team_id", @contracts.json_string(team.id))
  request_params.set("plan_id", @contracts.json_string(plan.id))
  let first_request = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_review_request",
      @contracts.METHOD_REVIEW_REQUEST,
      request_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let first_decision = match
    @contracts.decision_from_result(teams_host_result(first_request)) {
    Ok(value) => value
    Err(message) => fail("review.request: " + message)
  }
  assert_eq(first_decision.kind, @contracts.DECISION_KIND_REVIEW)
  assert_eq(first_decision.team_id, team.id)
  assert_eq(first_decision.plan_id, plan.id)
  assert_true(first_decision.review_hash.has_prefix("sha256:"))
  assert_eq(first_decision.review_hash, review_hash)
  let created_first = @contracts.bool_field_or(
    match @contracts.as_object(teams_host_result(first_request)) {
      Some(object) => object
      None => fail("review.request result is not an object")
    },
    "created",
    false,
  )
  assert_eq(created_first, true)

  let review_params_after : Map[String, @json.Json] = Map([])
  review_params_after.set(
    "client_request_id",
    @contracts.json_string("cid_review_get_after_request"),
  )
  review_params_after.set("team_id", @contracts.json_string(team.id))
  let review_after_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_review_get_after_request",
      @contracts.METHOD_REVIEW_GET,
      review_params_after,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let review_after = teams_host_field(
    teams_host_result(review_after_text),
    "review",
  )
  let review_hash_after = @contracts.string_field_or(
    match @contracts.as_object(review_after) {
      Some(object) => object
      None => fail("review is not an object")
    },
    "review_hash",
    "",
  )
  assert_eq(review_hash_after, review_hash)
  assert_eq(
    @contracts.bool_field_or(
      match @contracts.as_object(review_after) {
        Some(object) => object
        None => fail("review is not an object")
      },
      "stale",
      true,
    ),
    false,
  )
  let blockers_after = teams_host_array_field(review_after, "blockers")
  assert_eq(blockers_after.length(), 1)
  assert_eq(
    @contracts.string_field_or(
      match @contracts.as_object(blockers_after[0]) {
        Some(object) => object
        None => fail("review blocker is not an object")
      },
      "kind",
      "",
    ),
    "decision_pending",
  )

  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail("cannot list team tasks: " + message)
  }
  let source = teams_host_task_for_node(tasks, "n1")
  let now = "2026-12-01T00:00:00Z"
  let worktree : @contracts.WorktreeRecord = {
    id: "wt_01TEST000000000000000000R1",
    workspace_id: "",
    machine_id: "",
    branch: "monexus/review-proof",
    path: "/tmp/monexus-review-proof",
    base: "main",
    state: @contracts.WORKTREE_STATE_READY,
    created_at: now,
    updated_at: now,
  }
  state.mutex.acquire()
  let worktree_ok = state.append_worktree_event(
    @contracts.EVENT_WORKTREE_READY,
    worktree.id,
    @contracts.worktree_event_payload(worktree),
    Some(worktree),
    None,
  )
  state.mutex.release()
  match worktree_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed Worktree: " + message)
  }
  let run_base = @contracts.RunRecord::new(
    id="run_01TEST000000000000000000R1",
    task_id=source.id,
    agent_id="",
    machine_id="",
    workspace_id="",
    worktree_id=worktree.id,
    mode=@contracts.RUN_MODE_COMMAND,
    command="moon test",
    prompt="",
    idempotency_key="review-proof/" + source.id,
    created_at=now,
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id=source.plan_node_id,
    plan_version=source.plan_version,
  )
  let run = {
    ..run_base,
    status: @contracts.RUN_STATUS_SUCCEEDED,
    stop_reason: @contracts.STOP_REASON_VERIFIED,
    started_at: now,
    finished_at: now,
    updated_at: now,
  }
  state.mutex.acquire()
  let run_ok = state.append_run_event(
    @contracts.EVENT_RUN_SUCCEEDED,
    "run/" + run.id,
    run.to_json(),
    run,
  )
  state.mutex.release()
  match run_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed review Run: " + message)
  }
  let evidence = {
    ..@contracts.EvidenceRecord::new(
      id="evd_01TEST000000000000000000R1",
      run_id=run.id,
      name="review proof",
      kind="test",
      command="moon test",
      started_at=now,
    ),
    exit_code: 0,
    passed: true,
    finished_at: now,
  }
  state.mutex.acquire()
  let evidence_ok = state.append_evidence_event(
    @contracts.EVENT_RUN_EVIDENCE,
    evidence.id,
    evidence.to_json(),
    evidence,
    run,
  )
  state.mutex.release()
  match evidence_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed review Evidence: " + message)
  }
  let artifact = @contracts.ArtifactRecord::new(
    id="art_01TEST000000000000000000R1",
    session_id="",
    run_id=run.id,
    kind="output",
    uri="/tmp/review-proof.txt",
    digest="sha256:review-proof",
    size=12,
    media_type="text/plain",
    created_at=now,
  )
  state.mutex.acquire()
  let artifact_ok = state.append_artifact_event(
    @contracts.EVENT_ARTIFACT_CREATED,
    artifact.id,
    @contracts.artifact_payload(artifact),
    artifact,
  )
  state.mutex.release()
  match artifact_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed review Artifact: " + message)
  }
  let _ = teams_host_seed_reservation(state, team, plan, source, run.id) catch {
    error => fail(error.to_string())
  }

  let stale_params : Map[String, @json.Json] = Map([])
  stale_params.set(
    "client_request_id",
    @contracts.json_string("cid_review_get_after_evidence"),
  )
  stale_params.set("team_id", @contracts.json_string(team.id))
  let stale_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_review_get_after_evidence",
      @contracts.METHOD_REVIEW_GET,
      stale_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let stale_review = teams_host_field(teams_host_result(stale_text), "review")
  let stale_hash = @contracts.string_field_or(
    match @contracts.as_object(stale_review) {
      Some(object) => object
      None => fail("review is not an object")
    },
    "review_hash",
    "",
  )
  assert_true(stale_hash != review_hash)
  assert_eq(
    @contracts.bool_field_or(
      match @contracts.as_object(stale_review) {
        Some(object) => object
        None => fail("review is not an object")
      },
      "stale",
      false,
    ),
    true,
  )
  let stale_sections = teams_host_field(stale_review, "sections")
  assert_eq(teams_host_array_field(stale_sections, "evidence").length(), 1)
  assert_eq(teams_host_array_field(stale_sections, "artifacts").length(), 1)
  assert_eq(teams_host_array_field(stale_sections, "worktrees").length(), 1)
  assert_eq(teams_host_array_field(stale_sections, "runs").length(), 1)
  let stale_budget = teams_host_field(stale_sections, "budget")
  let reserved = teams_host_field(stale_budget, "reserved")
  assert_eq(teams_host_json_int64(reserved, "wall_ms"), Some(300_000L))

  let second_params : Map[String, @json.Json] = Map([])
  second_params.set("client_request_id", @contracts.json_string("cid_review_request_2"))
  second_params.set("team_id", @contracts.json_string(team.id))
  second_params.set("plan_id", @contracts.json_string(plan.id))
  let second_request = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_review_request_2",
      @contracts.METHOD_REVIEW_REQUEST,
      second_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let second_decision = match
    @contracts.decision_from_result(teams_host_result(second_request)) {
    Ok(value) => value
    Err(message) => fail("review.request: " + message)
  }
  assert_eq(second_decision.id, first_decision.id)
  let created_second = @contracts.bool_field_or(
    match @contracts.as_object(teams_host_result(second_request)) {
      Some(object) => object
      None => fail("review.request result is not an object")
    },
    "created",
    true,
  )
  assert_eq(created_second, false)
  assert_eq(teams_host_events(state, @contracts.EVENT_REVIEW_REQUESTED).length(), 1)
  state.store.close()
}

///|
async test "Plan approval rechecks member Bot state before materializing" {
  let state = host_test_state("/tmp/monexus-host-team-approval-recheck-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let (_plan, decision) = teams_host_propose(
    state,
    team.id,
    [first, second],
    [@contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_archive_bot(state, builder) catch {
    error => fail(error.to_string())
  }
  let text = teams_host_respond_as(
    state,
    "cid_approve_inactive_member",
    decision.id,
    "approve",
    "owner",
  ) catch {
    error => fail(error.to_string())
  }
  let error = teams_host_error(text)
  assert_true(error.message.contains("not active"))
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks.length(), 0)
  let plans = match state.store.list_plans(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(plans.length(), 1)
  assert_eq(plans[0].status, @contracts.PLAN_STATUS_PROPOSED)
  match state.store.get_decision(decision.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.DECISION_STATUS_PENDING)
    _ => fail("failed approval changed the Decision")
  }
  state.store.close()
}

///|
async test "Lead Bot cannot approve its own Plan" {
  let state = host_test_state("/tmp/monexus-host-team-lead-self-approval-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let (plan, decision) = teams_host_propose(
    state,
    team.id,
    [first, second],
    [@contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")],
  ) catch {
    error => fail(error.to_string())
  }
  let lead_text = teams_host_respond_as(
    state,
    "cid_lead_self_approval",
    decision.id,
    "approve",
    lead,
  ) catch {
    error => fail(error.to_string())
  }
  let lead_error = teams_host_error(lead_text)
  assert_true(lead_error.message.contains("Lead Bot"))
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks.length(), 0)
  match state.store.get_plan(plan.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.PLAN_STATUS_PROPOSED)
    _ => fail("self-approval changed the Plan")
  }
  match state.store.get_decision(decision.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.DECISION_STATUS_PENDING)
    _ => fail("self-approval changed the Decision")
  }
  let owner_text = teams_host_respond_as(
    state,
    "cid_owner_approval",
    decision.id,
    "approve",
    "owner",
  ) catch {
    error => fail(error.to_string())
  }
  let approved = match
    @contracts.plan_from_json(
      teams_host_field(teams_host_result(owner_text), "plan"),
    ) {
    Some(value) => value
    None => fail("malformed approved plan")
  }
  assert_eq(approved.status, @contracts.PLAN_STATUS_APPROVED)
  let after = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(after.length(), 2)
  state.store.close()
}

///|
async test "new Plan versions supersede the previous approved Plan" {
  let state = host_test_state("/tmp/monexus-host-team-plan-version-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (v1, decision_v1) = teams_host_propose_cid(
    state, "cid_plan_v1", team.id, [first, second], [edge],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond_cid(
    state, "cid_approve_v1", decision_v1.id, "approve", "owner",
  ) catch {
    error => fail(error.to_string())
  }
  let v1_tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let keep_v1_tasks = v1_tasks.map(fn(task) {
    @contracts.ReplanDisposition::new(
      task_id=task.id,
      action=@contracts.REPLAN_ACTION_KEEP,
      to_node_id=task.plan_node_id,
    )
  })
  let (v2, decision_v2) = teams_host_propose_cid(
    state,
    "cid_plan_v2",
    team.id,
    [first, second],
    [edge],
    replan_dispositions=keep_v1_tasks,
  ) catch {
    error => fail(error.to_string())
  }
  assert_eq(v2.version, 2)
  assert_eq(v2.supersedes, v1.id)
  let rejected_text = teams_host_respond_cid(
    state, "cid_changes_v2", decision_v2.id, "request_changes", "owner",
  ) catch {
    error => fail(error.to_string())
  }
  let rejected = match
    @contracts.plan_from_json(
      teams_host_field(teams_host_result(rejected_text), "plan"),
    ) {
    Some(value) => value
    None => fail("malformed rejected plan")
  }
  assert_eq(rejected.status, @contracts.PLAN_STATUS_REJECTED)
  match state.store.get_plan(v1.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.PLAN_STATUS_APPROVED)
    _ => fail("rejection of v2 changed the approved v1")
  }
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks.length(), 2)
  assert_eq(
    teams_host_events(state, @contracts.EVENT_PLAN_SUPERSEDED).length(),
    0,
  )

  let (v3, decision_v3) = teams_host_propose_cid(
    state, "cid_plan_v3", team.id, [first, second], [edge],
  ) catch {
    error => fail(error.to_string())
  }
  assert_eq(v3.version, 3)
  assert_eq(v3.supersedes, v2.id)
  let _ = teams_host_respond_cid(
    state, "cid_approve_v3", decision_v3.id, "approve", "owner",
  ) catch {
    error => fail(error.to_string())
  }
  match state.store.get_plan(v1.id) {
    Ok(Some(value)) => {
      assert_eq(value.status, @contracts.PLAN_STATUS_SUPERSEDED)
      assert_eq(value.superseded_by, v3.id)
    }
    _ => fail("approving v3 did not supersede the latest approved Plan")
  }
  let tasks_after_approval = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks_after_approval.length(), 4)
  assert_eq(
    teams_host_events(state, @contracts.EVENT_PLAN_SUPERSEDED).length(),
    1,
  )
  assert_eq(teams_host_events(state, @contracts.EVENT_PLAN_APPROVED).length(), 2)

  let over_revision_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_plan_v4",
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params("cid_plan_v4", team.id, [first, second], [edge]),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let over_revision = teams_host_error(over_revision_text)
  assert_true(over_revision.message.contains("max_plan_revisions"))
  let plans = match state.store.list_plans(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(plans.length(), 3)
  state.store.close()
}

///|
async test "invalid Plan proposals persist nothing" {
  let state = host_test_state("/tmp/monexus-host-team-invalid-plan-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let outsider = teams_host_node("n1", "One", "bot_outsider", [], false)
  let outsider_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_invalid_assignee",
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params("cid_invalid_assignee", team.id, [outsider], []),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  assert_true(teams_host_error(outsider_text).message.contains("not a Team member"))

  let no_evidence = @contracts.PlanNode::new(
    node_id="n1",
    title="One",
    goal="Do the work.",
    assignee_bot_id=builder,
    depends_on=[],
    acceptance=["done"],
    evidence_required=[],
    budget=@contracts.BudgetPolicy::new(
      wall_ms=0L,
      model_tokens=0L,
      cost_micros=0L,
    ),
  )
  let no_evidence_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_no_evidence",
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params("cid_no_evidence", team.id, [no_evidence], []),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  assert_true(
    teams_host_error(no_evidence_text).message.contains("evidence_required"),
  )

  let over_budget = teams_host_node("n1", "One", builder, [], false)
  let over_budget = {
    ..over_budget,
    budget: @contracts.BudgetPolicy::new(
      wall_ms=2_000_000L,
      model_tokens=0L,
      cost_micros=0L,
    ),
  }
  let over_budget_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_over_budget",
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params("cid_over_budget", team.id, [over_budget], []),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  assert_true(teams_host_error(over_budget_text).message.contains("budget"))
  let plans = match state.store.list_plans(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(plans.length(), 0)
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks.length(), 0)
  state.store.close()
}

///|
async test "Plan proposal rechecks Bot state before persisting" {
  let state = host_test_state("/tmp/monexus-host-team-proposal-recheck-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_archive_bot(state, builder) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_proposal_inactive",
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params("cid_proposal_inactive", team.id, [first], []),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  assert_true(teams_host_error(text).message.contains("not active"))
  let plans = match state.store.list_plans(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(plans.length(), 0)
  state.store.close()
}

///|
async test "archived Team blocks approval but still allows rejection" {
  let state = host_test_state("/tmp/monexus-host-team-archive-decision-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let (plan, decision) = teams_host_propose(
    state,
    team.id,
    [first, second],
    [@contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")],
  ) catch {
    error => fail(error.to_string())
  }
  let archived = teams_host_archive_team(state, team.id, team.version) catch {
    error => fail(error.to_string())
  }
  assert_eq(archived.status, @contracts.TEAM_STATUS_ARCHIVED)
  let approve_text = teams_host_respond_cid(
    state, "cid_approve_archived", decision.id, "approve", "owner",
  ) catch {
    error => fail(error.to_string())
  }
  let approve_error = teams_host_error(approve_text)
  assert_true(approve_error.message.contains("archived"))
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks.length(), 0)
  match state.store.get_plan(plan.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.PLAN_STATUS_PROPOSED)
    _ => fail("blocked approval changed the Plan")
  }
  match state.store.get_decision(decision.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.DECISION_STATUS_PENDING)
    _ => fail("blocked approval changed the Decision")
  }
  let reject_text = teams_host_respond_cid(
    state, "cid_reject_archived", decision.id, "reject", "owner",
  ) catch {
    error => fail(error.to_string())
  }
  let rejected = match
    @contracts.plan_from_json(
      teams_host_field(teams_host_result(reject_text), "plan"),
    ) {
    Some(value) => value
    None => fail("malformed rejected plan")
  }
  assert_eq(rejected.status, @contracts.PLAN_STATUS_REJECTED)
  let tasks_after_rejection = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks_after_rejection.length(), 0)
  state.store.close()
}

///|
async test "team.run.status reads the latest approved Plan without writing" {
  let state = host_test_state(
    "/tmp/monexus-host-team-run-status-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (plan, decision) = teams_host_propose(
    state, team.id, [first, second], [edge],
  ) catch {
    error => fail(error.to_string())
  }
  let approved_result = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let approved = match
    @contracts.plan_from_json(teams_host_field(approved_result, "plan")) {
    Some(value) => value
    None => fail("malformed approved Plan")
  }
  assert_eq(approved.status, @contracts.PLAN_STATUS_APPROVED)

  let before = teams_host_event_count(state)
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_team_run_status",
      @contracts.METHOD_TEAM_RUN_STATUS,
      teams_host_run_status_params(
        "cid_run_status_latest", team.id, "", 0,
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let result = teams_host_result(text)
  let plan_result = teams_host_field(result, "plan")
  match teams_host_json_string(plan_result, "plan_id") {
    Some(value) => assert_eq(value, plan.id)
    None => fail("team.run.status has no plan_id")
  }
  match teams_host_json_int(plan_result, "plan_version") {
    Some(value) => assert_eq(value, 1)
    None => fail("team.run.status has no plan_version")
  }
  match teams_host_json_string(plan_result, "status") {
    Some(value) => assert_eq(value, @contracts.PLAN_STATUS_APPROVED)
    None => fail("team.run.status has no plan status")
  }
  let dag = teams_host_field(result, "dag")
  match teams_host_field(dag, "nodes") {
    @json.Json::Array(nodes) => assert_eq(nodes.length(), 2)
    _ => fail("team.run.status dag.nodes is not an array")
  }
  match teams_host_field(dag, "edges") {
    @json.Json::Array(edges) => assert_eq(edges.length(), 1)
    _ => fail("team.run.status dag.edges is not an array")
  }
  let after = teams_host_event_count(state)
  assert_eq(before, after)

  let mismatch_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_team_run_status_bad_version",
      @contracts.METHOD_TEAM_RUN_STATUS,
      teams_host_run_status_params(
        "cid_run_status_bad_version", team.id, plan.id, 99,
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let mismatch = teams_host_error(mismatch_text)
  assert_true(mismatch.message.contains("plan_version does not match"))
  assert_eq(teams_host_event_count(state), after)
  state.store.close()
}

///|
async test "budget.get applies scope precedence and rejects disagreements" {
  let state = host_test_state(
    "/tmp/monexus-host-team-budget-get-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (plan, decision) = teams_host_propose(
    state, team.id, [first, second], [edge],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let task_one = teams_host_task_for_node(tasks, "n1")
  let task_two = teams_host_task_for_node(tasks, "n2")
  let run = @contracts.RunRecord::new(
    id="run_01TEST00000000000000000000",
    task_id=task_one.id,
    agent_id="",
    machine_id="",
    workspace_id="",
    worktree_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="true",
    prompt="",
    idempotency_key="budget-get",
    created_at="2026-12-01T00:10:00Z",
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id="n1",
    plan_version=plan.version,
  )
  state.mutex.acquire()
  let run_event = state.append_run_event(
    @contracts.EVENT_RUN_QUEUED,
    "run/" + run.id,
    run.to_json(),
    run,
  )
  state.mutex.release()
  match run_event {
    Ok(_) => ()
    Err(message) => fail("cannot seed Run: " + message)
  }
  let _reservation = teams_host_seed_reservation(
    state, team, plan, task_one, run.id,
  ) catch {
    error => fail(error.to_string())
  }

  let all_scope_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_budget_all",
      @contracts.METHOD_BUDGET_GET,
      teams_host_budget_params(
        "cid_budget_all", team.id, plan.id, task_one.id, run.id,
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let all_scope = teams_host_result(all_scope_text)
  match teams_host_json_string(all_scope, "scope") {
    Some(value) => assert_eq(value, "run")
    None => fail("budget.get has no scope")
  }
  match teams_host_json_string(all_scope, "scope_id") {
    Some(value) => assert_eq(value, run.id)
    None => fail("budget.get has no scope_id")
  }
  let reserved = teams_host_field(all_scope, "reserved")
  match teams_host_json_int64(reserved, "wall_ms") {
    Some(value) => assert_eq(value, 300_000L)
    None => fail("budget.get has no reserved.wall_ms")
  }

  let team_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_budget_team",
      @contracts.METHOD_BUDGET_GET,
      teams_host_budget_params("cid_budget_team", team.id, "", "", ""),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match teams_host_json_string(teams_host_result(team_text), "scope") {
    Some(value) => assert_eq(value, "team")
    None => fail("team budget.get has no scope")
  }
  let plan_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_budget_plan",
      @contracts.METHOD_BUDGET_GET,
      teams_host_budget_params("cid_budget_plan", "", plan.id, "", ""),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match teams_host_json_string(teams_host_result(plan_text), "scope") {
    Some(value) => assert_eq(value, "plan")
    None => fail("Plan budget.get has no scope")
  }
  let task_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_budget_task",
      @contracts.METHOD_BUDGET_GET,
      teams_host_budget_params(
        "cid_budget_task", "", "", task_one.id, "",
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match teams_host_json_string(teams_host_result(task_text), "scope") {
    Some(value) => assert_eq(value, "task")
    None => fail("Task budget.get has no scope")
  }

  let mismatch_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_budget_mismatch",
      @contracts.METHOD_BUDGET_GET,
      teams_host_budget_params(
        "cid_budget_mismatch", "", "", task_two.id, run.id,
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let mismatch = teams_host_error(mismatch_text)
  assert_true(mismatch.message.contains("run.task_id does not match"))
  state.store.close()
}

///|
async test "team.merge.retry consumes one answered merge_conflict Decision" {
  let state = host_test_state(
    "/tmp/monexus-host-team-merge-retry-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (plan, decision) = teams_host_propose(
    state, team.id, [first, second], [edge],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let task_one = teams_host_task_for_node(tasks, "n1")
  let merge_decision = teams_host_seed_merge_decision(
    state,
    team,
    plan,
    "n1",
    "dec_01TEST00000000000000000010",
    @contracts.DECISION_OPTION_RETRY,
  ) catch {
    error => fail(error.to_string())
  }
  let first_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_merge_retry_first",
      @contracts.METHOD_TEAM_MERGE_RETRY,
      teams_host_merge_retry_params(
        team.id, plan.id, plan.version, "n1", merge_decision.id,
        "cid_merge_retry_first",
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let first_result = teams_host_result(first_text)
  match teams_host_json_string(first_result, "task_id") {
    Some(value) => assert_eq(value, task_one.id)
    None => fail("merge.retry has no task_id")
  }
  match teams_host_json_string(first_result, "state") {
    Some(value) => assert_eq(value, "queued")
    None => fail("merge.retry has no state")
  }
  let expected_merge_id = "mrg_" + merge_decision.id
  match teams_host_json_string(first_result, "merge_id") {
    Some(value) => assert_eq(value, expected_merge_id)
    None => fail("merge.retry has no merge_id")
  }
  match state.store.get_decision(merge_decision.id) {
    Ok(Some(value)) => assert_true(value.consumed_at != "")
    _ => fail("merge.retry did not consume the Decision")
  }
  assert_eq(
    teams_host_events(state, @contracts.EVENT_DECISION_CONSUMED).length(),
    1,
  )
  let second_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_merge_retry_second",
      @contracts.METHOD_TEAM_MERGE_RETRY,
      teams_host_merge_retry_params(
        team.id, plan.id, plan.version, "n1", merge_decision.id,
        "cid_merge_retry_second",
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match teams_host_json_string(teams_host_result(second_text), "merge_id") {
    Some(value) => assert_eq(value, expected_merge_id)
    None => fail("repeated merge.retry has no merge_id")
  }
  assert_eq(
    teams_host_events(state, @contracts.EVENT_DECISION_CONSUMED).length(),
    1,
  )
  let cancel_decision = teams_host_seed_merge_decision(
    state,
    team,
    plan,
    "n1",
    "dec_01TEST00000000000000000011",
    @contracts.DECISION_OPTION_CANCEL,
  ) catch {
    error => fail(error.to_string())
  }
  let cancel_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_merge_retry_cancel",
      @contracts.METHOD_TEAM_MERGE_RETRY,
      teams_host_merge_retry_params(
        team.id, plan.id, plan.version, "n1", cancel_decision.id,
        "cid_merge_retry_cancel",
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let cancel_error = teams_host_error(cancel_text)
  assert_true(
    cancel_error.message.contains("merge_conflict retry Decision"),
  )
  let wrong_node_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_merge_retry_wrong_node",
      @contracts.METHOD_TEAM_MERGE_RETRY,
      teams_host_merge_retry_params(
        team.id, plan.id, plan.version, "n2", merge_decision.id,
        "cid_merge_retry_wrong_node",
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let wrong_node = teams_host_error(wrong_node_text)
  assert_true(
    wrong_node.message.contains("decision scope does not match"),
  )
  state.store.close()
}

///|
async test "Plan approval cancels and keeps Tasks in one transaction" {
  let state = host_test_state(
    "/tmp/monexus-host-team-replan-cancel-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (v1, decision_v1) = teams_host_propose(
    state, team.id, [first, second], [edge],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision_v1.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let keep_task = teams_host_task_for_node(tasks, "n1")
  let cancel_task = teams_host_task_for_node(tasks, "n2")
  let run_base = @contracts.RunRecord::new(
    id="run_01TEST00000000000000000002",
    task_id=cancel_task.id,
    agent_id="",
    machine_id="",
    workspace_id="",
    worktree_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="sleep 1",
    prompt="",
    idempotency_key="replan-cancel",
    created_at="2026-12-01T00:20:00Z",
    team_id=team.id,
    plan_id=v1.id,
    plan_node_id="n2",
    budget_reservation_id="brs_01TEST00000000000000000002",
    plan_version=v1.version,
  )
  let run = {
    ..run_base,
    status: @contracts.RUN_STATUS_RUNNING,
    // Start one second in the past so the immediate replan cancellation
    // always settles with a non-zero measured wall time.
    started_at: @contracts.format_rfc3339(@async.now() - 1_000L),
  }
  state.mutex.acquire()
  let run_event = state.append_run_event(
    @contracts.EVENT_RUN_STARTED,
    "run/" + run.id,
    run.to_json(),
    run,
  )
  state.mutex.release()
  match run_event {
    Ok(_) => ()
    Err(message) => fail("cannot seed active Run: " + message)
  }
  let reservation = @contracts.BudgetReservation::new(
    id="brs_01TEST00000000000000000002",
    team_id=team.id,
    plan_id=v1.id,
    plan_version=v1.version,
    plan_node_id="n2",
    task_id=cancel_task.id,
    run_id=run.id,
    stable_key="replan-cancel/" + run.id,
    reserved=@contracts.BudgetUsage::new(wall_ms=120_000L),
    created_at="2026-12-01T00:20:00Z",
  )
  state.mutex.acquire()
  let reservation_ok = state.store.record_budget_reservation_event(
    state.next_envelope(
      @contracts.EVENT_BUDGET_RESERVED,
      "budget/" + reservation.id,
      reservation.to_json(),
    ),
    reservation,
  )
  state.mutex.release()
  match reservation_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed reservation: " + message)
  }
  let (v2, decision_v2) = teams_host_propose_cid(
    state,
    "cid_replan_cancel",
    team.id,
    [first],
    [],
    replan_dispositions=[
      @contracts.ReplanDisposition::new(
        task_id=keep_task.id,
        action=@contracts.REPLAN_ACTION_KEEP,
        to_node_id="n1",
      ),
      @contracts.ReplanDisposition::new(
        task_id=cancel_task.id,
        action=@contracts.REPLAN_ACTION_CANCEL,
        to_node_id="",
      ),
    ],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision_v2.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks_after = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks_after.length(), 2)
  let retained = teams_host_task_for_node(tasks_after, "n1")
  assert_eq(retained.id, keep_task.id)
  assert_eq(retained.plan_id, v2.id)
  assert_eq(retained.plan_version, 2)
  match state.store.get_task(cancel_task.id) {
    Ok(Some(value)) => {
      assert_eq(value.status, @contracts.TASK_STATUS_CANCELLED)
      assert_eq(value.plan_id, v1.id)
    }
    _ => fail("cancelled Task disappeared")
  }
  match state.store.get_run(run.id) {
    Ok(Some(value)) => {
      assert_eq(value.status, @contracts.RUN_STATUS_CANCELLED)
      assert_eq(value.stop_reason, "cancelled")
    }
    _ => fail("active Run was not cancelled by replan")
  }
  let settled = match state.store.get_budget_reservation(reservation.id) {
    Ok(Some(value)) => value
    _ => fail("cancelled Run's reservation disappeared")
  }
  assert_eq(settled.status, @contracts.BUDGET_RESERVATION_STATUS_SETTLED)
  assert_true(settled.actual.wall_ms > 0L)
  assert_true(settled.actual.wall_ms <= reservation.reserved.wall_ms)
  // Replan settlement is idempotent: a second pass keeps the same actual.
  let cancelled_run = match state.store.get_run(run.id) {
    Ok(Some(value)) => value
    _ => fail("cancelled Run disappeared")
  }
  settle_team_run_budget(state, cancelled_run)
  let settled_again = match state.store.get_budget_reservation(reservation.id) {
    Ok(Some(value)) => value
    _ => fail("settled reservation disappeared")
  }
  assert_eq(settled_again.actual.wall_ms, settled.actual.wall_ms)
  match state.store.get_plan(v1.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.PLAN_STATUS_SUPERSEDED)
    _ => fail("previous Plan was not superseded")
  }
  state.store.close()
}

///|
async test "Plan approval rebases a Task onto a new node" {
  let state = host_test_state(
    "/tmp/monexus-host-team-replan-rebase-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (v1, decision_v1) = teams_host_propose(
    state, team.id, [first, second], [edge],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision_v1.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let keep_task = teams_host_task_for_node(tasks, "n1")
  let rebase_task = teams_host_task_for_node(tasks, "n2")
  let moved = teams_host_node("n2b", "Verify again", reviewer, ["n1"], true)
  let moved_edge = @contracts.PlanEdge::new(
    from_node_id="n1",
    to_node_id="n2b",
  )
  let (v2, decision_v2) = teams_host_propose_cid(
    state,
    "cid_replan_rebase",
    team.id,
    [first, moved],
    [moved_edge],
    replan_dispositions=[
      @contracts.ReplanDisposition::new(
        task_id=keep_task.id,
        action=@contracts.REPLAN_ACTION_KEEP,
        to_node_id="n1",
      ),
      @contracts.ReplanDisposition::new(
        task_id=rebase_task.id,
        action=@contracts.REPLAN_ACTION_REBASE,
        to_node_id="n2b",
      ),
    ],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision_v2.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks_after = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks_after.length(), 2)
  let rebased = teams_host_task_for_node(tasks_after, "n2b")
  assert_eq(rebased.id, rebase_task.id)
  assert_eq(rebased.plan_id, v2.id)
  assert_eq(rebased.plan_version, 2)
  match state.store.get_plan(v1.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.PLAN_STATUS_SUPERSEDED)
    _ => fail("previous Plan was not superseded")
  }
  state.store.close()
}

///|
async test "incomplete replan is rejected with zero writes" {
  let state = host_test_state(
    "/tmp/monexus-host-team-replan-invalid-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state) catch {
    error => fail(error.to_string())
  }
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let first = teams_host_node("n1", "Reproduce", builder, [], false)
  let second = teams_host_node("n2", "Verify", reviewer, ["n1"], true)
  let edge = @contracts.PlanEdge::new(from_node_id="n1", to_node_id="n2")
  let (v1, decision_v1) = teams_host_propose(
    state, team.id, [first, second], [edge],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision_v1.id, "approve") catch {
    error => fail(error.to_string())
  }
  let tasks_before = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let plans_before = match state.store.list_plans(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let events_before = teams_host_event_count(state)
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_replan_invalid",
      @contracts.METHOD_PLAN_PROPOSE,
      teams_host_plan_params(
        "cid_replan_invalid", team.id, [first, second], [edge],
      ),
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let error = teams_host_error(text)
  assert_true(error.message.contains("no disposition"))
  assert_eq(teams_host_event_count(state), events_before)
  let plans_after = match state.store.list_plans(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(plans_after.length(), plans_before.length())
  let tasks_after = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(tasks_after.length(), tasks_before.length())
  match state.store.get_plan(v1.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.PLAN_STATUS_APPROVED)
    _ => fail("invalid replan changed the approved Plan")
  }
  state.store.close()
}
