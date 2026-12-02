///|
/// Team Lite schema v2 tests: Team/Plan/Handoff projections, optimistic
/// writes, transaction rollback, replay determinism and migration from a
/// pre-Team database.

fn team_store_test_team(version : Int, members : Array[String]) -> @contracts.TeamRecord {
  let base = @contracts.TeamRecord::new(
    id="tm_01TEST00000000000000000000",
    org_id=@contracts.ORG_LOCAL,
    project_id="prj_01TEST00000000000000000000",
    name="Fix CI",
    goal="Reproduce, fix and verify the failing CI job.",
    lead_bot_id="bot_lead",
    member_bot_ids=members,
    budget=@contracts.BudgetPolicy::new(
      wall_ms=1_800_000L,
      model_tokens=100_000L,
      cost_micros=2_000_000L,
    ),
    policy=@contracts.TeamPolicy::new(),
    created_at="2026-12-01T00:00:00Z",
    version~,
  )
  { ..base, updated_at: "2026-12-01T00:00:0" + version.to_string() + "Z" }
}

fn team_store_test_plan(
  id : String,
  version : Int,
) -> @contracts.PlanRecord {
  let plan = @contracts.PlanRecord::new(
    id~,
    team_id="tm_01TEST00000000000000000000",
    version~,
    goal="Reproduce and fix.",
    nodes=[
      @contracts.PlanNode::new(
        node_id="n1",
        title="Reproduce",
        goal="Capture the failure.",
        assignee_bot_id="bot_lead",
        depends_on=[],
        acceptance=["log attached"],
        evidence_required=["output"],
        budget=@contracts.BudgetPolicy::new(
          wall_ms=300_000L,
          model_tokens=10_000L,
          cost_micros=200_000L,
        ),
      ),
    ],
    edges=[],
    budget=@contracts.BudgetPolicy::new(
      wall_ms=1_800_000L,
      model_tokens=100_000L,
      cost_micros=2_000_000L,
    ),
    risk=@contracts.TEAM_RISK_LOW,
    created_by_bot_id="bot_lead",
    created_at="2026-12-01T00:00:01Z",
  )
  { ..plan, hash: @contracts.plan_compute_hash(plan) }
}

fn team_store_test_plan_with_verify(
  id : String,
  version : Int,
  commands : Array[String],
) -> @contracts.PlanRecord {
  let plan = team_store_test_plan(id, version)
  let nodes = plan.nodes.map(fn(node) { { ..node, verify: commands } })
  let unhashed = { ..plan, nodes, hash: "" }
  { ..unhashed, hash: @contracts.plan_compute_hash(unhashed) }
}

fn team_store_test_decision(id : String) -> @contracts.DecisionRecord {
  @contracts.DecisionRecord::new(
    id~,
    kind=@contracts.DECISION_KIND_PLAN_APPROVAL,
    title="Approve Plan",
    detail="plan v1",
    session_id="",
    agent_id="",
    options=[],
    created_at="2026-12-01T00:00:01Z",
  ).with_team_scope(
    team_id="tm_01TEST00000000000000000000",
    plan_id="pln_01TEST00000000000000000000",
    plan_hash="sha256:plan",
  )
}

fn team_store_test_handoff(status : String) -> @contracts.HandoffRecord {
  let handoff = @contracts.HandoffRecord::new(
    id="hnd_01TEST00000000000000000000",
    team_id="tm_01TEST00000000000000000000",
    plan_id="pln_01TEST00000000000000000000",
    from_task_id="tsk_from",
    to_task_id="tsk_to",
    from_bot_id="bot_lead",
    to_bot_id="bot_builder",
    summary="Captured the failure log.",
    verification=@contracts.HandoffVerification::new(
      status=@contracts.HANDOFF_VERIFICATION_VERIFIED,
      evidence_ids=["evd_repro"],
      commands=["moon test"],
    ),
    status~,
    created_at="2026-12-01T00:00:02Z",
  )
  { ..handoff, hash: @contracts.handoff_compute_hash(handoff) }
}

fn team_store_test_event(
  seq : Int64,
  event_type : String,
  subject : String,
  payload : @json.Json,
) -> @contracts.EventEnvelope {
  @contracts.EventEnvelope::new(
    id="evt-team-" + seq.to_string(),
    org_id=@contracts.ORG_LOCAL,
    event_type~,
    ts="2026-12-01T00:00:00Z",
    subject~,
    seq~,
    payload~,
    idempotency_key="evt/team/" + seq.to_string(),
  )
}

fn team_store_test_open() -> MachineStore raise {
  match MachineStore::open(":memory:") {
    Ok(value) => value
    Err(message) => fail("cannot open in-memory store: " + message)
  }
}

fn team_store_test_current_team(
  store : MachineStore,
) -> @contracts.TeamRecord raise {
  match store.get_team("tm_01TEST00000000000000000000") {
    Ok(Some(value)) => value
    Ok(None) => fail("team projection is missing")
    Err(message) => fail("cannot read team: " + message)
  }
}

test "team projection round-trips and keeps removed members as history" {
  let store = team_store_test_open()
  let team = team_store_test_team(1, ["bot_lead", "bot_builder", "bot_reviewer"])
  let created = team_store_test_event(
    1L,
    @contracts.EVENT_TEAM_CREATED,
    "team/" + team.id,
    team.to_json(),
  )
  match store.record_team_event(created, team) {
    Ok(_) => ()
    Err(message) => fail("record_team_event failed: " + message)
  }
  let loaded = team_store_test_current_team(store)
  assert_eq(loaded.id, team.id)
  assert_eq(loaded.member_bot_ids.length(), 3)
  let active = store.conn.prepare(
    "SELECT COUNT(*) FROM team_members WHERE team_id=?1 AND state='active'",
  )
  active.bind(index=1, team.id)
  let mut active_count = 0
  if active.step() {
    let value : Int64 = active.column(index=0)
    active_count = value.to_int()
  }
  active.finalize()
  assert_eq(active_count, 3)
  let updated = {
    ..team,
    member_bot_ids: ["bot_lead", "bot_builder"],
    version: 2,
    updated_at: "2026-12-01T00:00:02Z",
  }
  let update_event = team_store_test_event(
    2L,
    @contracts.EVENT_TEAM_UPDATED,
    "team/" + team.id,
    updated.to_json(),
  )
  match store.record_team_update_event(update_event, updated, 1) {
    Ok(@contracts.TeamApplied) => ()
    Ok(_) => fail("team update was not applied")
    Err(message) => fail("team update failed: " + message)
  }
  let after = team_store_test_current_team(store)
  assert_eq(after.version, 2)
  assert_eq(after.member_bot_ids.length(), 2)
  let removed = store.conn.prepare(
    "SELECT COUNT(*) FROM team_members WHERE team_id=?1 AND state='removed'",
  )
  removed.bind(index=1, team.id)
  let mut removed_count = 0
  if removed.step() {
    let value : Int64 = removed.column(index=0)
    removed_count = value.to_int()
  }
  removed.finalize()
  assert_eq(removed_count, 1)
  store.close()
}

///|
test "stale team update writes no event and no projection change" {
  let store = team_store_test_open()
  let team = team_store_test_team(1, ["bot_lead"])
  let created = team_store_test_event(
    1L,
    @contracts.EVENT_TEAM_CREATED,
    "team/" + team.id,
    team.to_json(),
  )
  match store.record_team_event(created, team) {
    Ok(_) => ()
    Err(message) => fail("record_team_event failed: " + message)
  }
  let stale = { ..team, name: "Stale", version: 2 }
  let stale_event = team_store_test_event(
    2L,
    @contracts.EVENT_TEAM_UPDATED,
    "team/" + team.id,
    stale.to_json(),
  )
  match store.record_team_update_event(stale_event, stale, 9) {
    Ok(@contracts.TeamVersionConflict) => ()
    Ok(_) => fail("stale update did not report a version conflict")
    Err(message) => fail("stale update failed unexpectedly: " + message)
  }
  let current = team_store_test_current_team(store)
  assert_eq(current.name, "Fix CI")
  assert_eq(current.version, 1)
  match store.last_seq() {
    Ok(value) => assert_eq(value, 1L)
    Err(message) => fail("last_seq failed: " + message)
  }
  let missing_team = { ..team, id: "tm_01TEST00000000000000000001" }
  let missing = team_store_test_event(
    3L,
    @contracts.EVENT_TEAM_UPDATED,
    "team/" + missing_team.id,
    missing_team.to_json(),
  )
  match store.record_team_update_event(missing, missing_team, 1) {
    Ok(@contracts.TeamNotFound) => ()
    Ok(_) => fail("unknown team update was not rejected")
    Err(message) => fail("unknown team update failed unexpectedly: " + message)
  }
  store.close()
}

///|
test "plan proposal and approval Decision commit or roll back together" {
  let store = team_store_test_open()
  let team = team_store_test_team(1, ["bot_lead"])
  let team_event = team_store_test_event(
    1L,
    @contracts.EVENT_TEAM_CREATED,
    "team/" + team.id,
    team.to_json(),
  )
  match store.record_team_event(team_event, team) {
    Ok(_) => ()
    Err(message) => fail("team seed failed: " + message)
  }
  let plan = team_store_test_plan("pln_01TEST00000000000000000000", 1)
  let decision = team_store_test_decision("dec_01TEST00000000000000000000")
  let plan_event = team_store_test_event(
    2L,
    @contracts.EVENT_PLAN_PROPOSED,
    "plan/" + plan.id,
    plan.to_json(),
  )
  let decision_event = team_store_test_event(
    3L,
    @contracts.EVENT_DECISION_REQUESTED,
    decision.id,
    @contracts.decision_payload(decision),
  )
  match store.record_plan_proposal(plan_event, plan, decision_event, decision) {
    Ok(_) => ()
    Err(message) => fail("plan proposal failed: " + message)
  }
  match store.get_plan(plan.id) {
    Ok(Some(value)) => assert_eq(value.hash, plan.hash)
    _ => fail("plan proposal was not persisted")
  }
  match store.get_decision(decision.id) {
    Ok(Some(value)) => assert_eq(value.plan_id, plan.id)
    _ => fail("plan approval Decision was not persisted")
  }
  // A second Plan with the same (team_id, version) violates the unique
  // projection constraint after its event row was already inserted.
  let conflicting = team_store_test_plan("pln_01TEST00000000000000000001", 1)
  let conflicting_event = team_store_test_event(
    4L,
    @contracts.EVENT_PLAN_PROPOSED,
    "plan/" + conflicting.id,
    conflicting.to_json(),
  )
  let second_decision = team_store_test_decision("dec_01TEST00000000000000000001")
  let second_decision_event = team_store_test_event(
    5L,
    @contracts.EVENT_DECISION_REQUESTED,
    second_decision.id,
    @contracts.decision_payload(second_decision),
  )
  match
    store.record_plan_proposal(
      conflicting_event,
      conflicting,
      second_decision_event,
      second_decision,
    ) {
    Ok(_) => fail("conflicting Plan version was accepted")
    Err(_) => ()
  }
  match store.get_plan(conflicting.id) {
    Ok(None) => ()
    _ => fail("failed plan proposal left a projection row")
  }
  match store.get_decision(second_decision.id) {
    Ok(None) => ()
    _ => fail("failed plan proposal left a Decision row")
  }
  match store.last_seq() {
    Ok(value) => assert_eq(value, 3L)
    Err(message) => fail("last_seq failed: " + message)
  }
  store.close()
}

///|
test "plan decision rolls back superseded Plan, Tasks and Decision together" {
  let store = team_store_test_open()
  let team = team_store_test_team(1, ["bot_lead"])
  let team_event = team_store_test_event(
    1L,
    @contracts.EVENT_TEAM_CREATED,
    "team/" + team.id,
    team.to_json(),
  )
  match store.record_team_event(team_event, team) {
    Ok(_) => ()
    Err(message) => fail("team seed failed: " + message)
  }
  let approved_v1 = {
    ..team_store_test_plan("pln_01TEST00000000000000000000", 1),
    status: @contracts.PLAN_STATUS_APPROVED,
  }
  let approved_event = team_store_test_event(
    2L,
    @contracts.EVENT_PLAN_APPROVED,
    "plan/" + approved_v1.id,
    approved_v1.to_json(),
  )
  match store.record_plan_event(approved_event, approved_v1) {
    Ok(_) => ()
    Err(message) => fail("approved Plan seed failed: " + message)
  }
  // The superseded row claims v2 as well, so the main v2 insert violates the
  // UNIQUE(team_id, version) constraint after the supersede row was written.
  let conflicting_superseded = {
    ..approved_v1,
    id: "pln_01TEST00000000000000000002",
    version: 2,
    status: @contracts.PLAN_STATUS_SUPERSEDED,
  }
  let approved_v2 = {
    ..team_store_test_plan("pln_01TEST00000000000000000001", 2),
    supersedes: approved_v1.id,
  }
  let task = @contracts.TaskRecord::new(
    id="tsk_01TEST00000000000000000000",
    title="Reproduce",
    goal="Capture the failure.",
    parent_id="",
    project_id=team.project_id,
    agent_id="",
    workspace_id="",
    verify=[],
    status=@contracts.TASK_STATUS_PLANNED,
    created_at="2026-12-01T00:00:02Z",
    team_id=team.id,
    plan_id=approved_v2.id,
    plan_node_id="n1",
    assignee_bot_id="bot_lead",
    acceptance=["log attached"],
    evidence_required=["output"],
  )
  let superseded_event = team_store_test_event(
    3L,
    @contracts.EVENT_PLAN_SUPERSEDED,
    "plan/" + conflicting_superseded.id,
    conflicting_superseded.to_json(),
  )
  let plan_event = team_store_test_event(
    4L,
    @contracts.EVENT_PLAN_APPROVED,
    "plan/" + approved_v2.id,
    approved_v2.to_json(),
  )
  let task_event = team_store_test_event(
    5L,
    @contracts.EVENT_TASK_PLAN_MATERIALIZED,
    "task/" + task.id,
    task.to_json(),
  )
  let decision = @contracts.DecisionRecord::new(
    id="dec_01TEST00000000000000000002",
    kind=@contracts.DECISION_KIND_PLAN_APPROVAL,
    title="Approve Plan v2",
    detail="plan v2",
    session_id="",
    agent_id="",
    options=[],
    created_at="2026-12-01T00:00:02Z",
  )
  let decision_event = team_store_test_event(
    6L,
    @contracts.EVENT_DECISION_RESPONDED,
    decision.id,
    @contracts.decision_payload(decision),
  )
  match
    store.record_plan_decision(
      plan_event,
      approved_v2,
      [task_event],
      [task],
      [],
      [],
      [superseded_event],
      [conflicting_superseded],
      decision_event,
      decision,
    ) {
    Ok(_) => fail("conflicting Plan decision was accepted")
    Err(_) => ()
  }
  match store.get_plan(conflicting_superseded.id) {
    Ok(None) => ()
    _ => fail("failed decision left a superseded Plan row")
  }
  match store.get_plan(approved_v2.id) {
    Ok(None) => ()
    _ => fail("failed decision left an approved Plan row")
  }
  match store.get_plan(approved_v1.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.PLAN_STATUS_APPROVED)
    _ => fail("failed decision changed the previous Plan")
  }
  match store.list_team_tasks(team.id) {
    Ok(value) => assert_eq(value.length(), 0)
    Err(message) => fail("list_team_tasks failed: " + message)
  }
  match store.get_decision(decision.id) {
    Ok(None) => ()
    _ => fail("failed decision left a Decision row")
  }
  match store.last_seq() {
    Ok(value) => assert_eq(value, 2L)
    Err(message) => fail("last_seq failed: " + message)
  }
  store.close()
}

///|
test "handoff projection updates in place and advances its version" {
  let store = team_store_test_open()
  let handoff = team_store_test_handoff(@contracts.HANDOFF_STATUS_SUBMITTED)
  let submitted = team_store_test_event(
    1L,
    @contracts.EVENT_HANDOFF_SUBMITTED,
    "handoff/" + handoff.id,
    handoff.to_json(),
  )
  match store.record_handoff_event(submitted, handoff) {
    Ok(_) => ()
    Err(message) => fail("handoff submit failed: " + message)
  }
  match store.get_handoff(handoff.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.HANDOFF_STATUS_SUBMITTED)
    _ => fail("handoff projection is missing")
  }
  let accepted = {
    ..handoff,
    status: @contracts.HANDOFF_STATUS_ACCEPTED,
    accepted_at: "2026-12-01T00:00:03Z",
    accepted_by: "bot_builder",
    updated_at: "2026-12-01T00:00:03Z",
  }
  let accepted_event = team_store_test_event(
    2L,
    @contracts.EVENT_HANDOFF_ACCEPTED,
    "handoff/" + handoff.id,
    accepted.to_json(),
  )
  match store.record_handoff_event(accepted_event, accepted) {
    Ok(_) => ()
    Err(message) => fail("handoff accept failed: " + message)
  }
  match store.get_handoff(handoff.id) {
    Ok(Some(value)) => {
      assert_eq(value.status, @contracts.HANDOFF_STATUS_ACCEPTED)
      assert_eq(value.accepted_by, "bot_builder")
    }
    _ => fail("handoff accept was not projected")
  }
  match store.list_handoffs_for_task("tsk_from") {
    Ok(values) => assert_eq(values.length(), 1)
    Err(message) => fail("list_handoffs_for_task failed: " + message)
  }
  match store.next_handoff_version("tsk_from", "tsk_to") {
    Ok(value) => assert_eq(value, 2)
    Err(message) => fail("next_handoff_version failed: " + message)
  }
  store.close()
}

///|
test "team projection replay is deterministic and idempotent" {
  let store = team_store_test_open()
  let team = team_store_test_team(1, ["bot_lead"])
  let plan = team_store_test_plan("pln_01TEST00000000000000000000", 1)
  let handoff = team_store_test_handoff(@contracts.HANDOFF_STATUS_SUBMITTED)
  let team_event = team_store_test_event(
    1L,
    @contracts.EVENT_TEAM_CREATED,
    "team/" + team.id,
    team.to_json(),
  )
  let plan_event = team_store_test_event(
    2L,
    @contracts.EVENT_PLAN_PROPOSED,
    "plan/" + plan.id,
    plan.to_json(),
  )
  let handoff_event = team_store_test_event(
    3L,
    @contracts.EVENT_HANDOFF_SUBMITTED,
    "handoff/" + handoff.id,
    handoff.to_json(),
  )
  for event in [team_event, plan_event, handoff_event] {
    match store.append_event(event) {
      Ok(_) => ()
      Err(message) => fail("cannot append event: " + message)
    }
  }
  match store.reconcile_team_projection() {
    Ok(counts) => {
      assert_eq(counts.0, 1)
      assert_eq(counts.1, 1)
      assert_eq(counts.2, 1)
    }
    Err(message) => fail("team replay failed: " + message)
  }
  match store.reconcile_team_projection() {
    Ok(counts) => {
      assert_eq(counts.0, 1)
      assert_eq(counts.1, 1)
      assert_eq(counts.2, 1)
    }
    Err(message) => fail("second team replay failed: " + message)
  }
  match store.get_team(team.id) {
    Ok(Some(value)) => assert_eq(value.version, 1)
    _ => fail("replayed team is missing")
  }
  match store.get_plan(plan.id) {
    Ok(Some(value)) => assert_eq(value.hash, plan.hash)
    _ => fail("replayed plan is missing")
  }
  match store.get_handoff(handoff.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.HANDOFF_STATUS_SUBMITTED)
    _ => fail("replayed handoff is missing")
  }
  store.close()
}

///|
fn team_store_test_sqlite_text(error : Error) -> String {
  error.to_string()
}

///|
fn reset_team_migrate_db(path : String) -> Unit raise {
  let conn = @sqlite3.Connection::open(path) catch {
    error => fail("cannot open test database: " + team_store_test_sqlite_text(error))
  }
  try {
    for table in [
      "budget_reservations", "handoffs", "team_plans", "team_members",
      "teams", "search_fts",
      "search_docs", "webhook_nonces", "webhook_keys", "trigger_fires",
      "triggers", "leases", "decisions", "artifacts", "evidence", "runs",
      "tasks", "projects", "worktrees", "workspaces", "agent_sessions",
      "machines", "events", "meta",
    ] {
      let stmt = conn.prepare("DROP TABLE IF EXISTS " + table)
      let _ = stmt.step()
      stmt.finalize()
    }
  } catch {
    error => {
      conn.close() catch { _ => () }
      fail("cannot reset test database: " + team_store_test_sqlite_text(error))
    }
  }
  conn.close() catch { _ => () }
}

///|
test "pre-Team task and run rows migrate without changing their JSON" {
  let path = "/tmp/monexus-team-migrate-test.db"
  reset_team_migrate_db(path)
  let task = @contracts.TaskRecord::new(
    id="tsk_legacy",
    title="legacy",
    goal="stay readable",
    parent_id="",
    project_id="prj_legacy",
    agent_id="",
    workspace_id="wsp_legacy",
    verify=["moon test"],
    created_at="2026-01-01T00:00:00Z",
    status=@contracts.TASK_STATUS_PLANNED,
  )
  let run = @contracts.RunRecord::new(
    id="run_legacy",
    task_id=task.id,
    agent_id="",
    machine_id="mch_legacy",
    workspace_id="wsp_legacy",
    worktree_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="true",
    prompt="",
    idempotency_key="legacy",
    created_at="2026-01-01T00:00:00Z",
  )
  let task_json = task.to_json().stringify()
  let run_json = run.to_json().stringify()
  let conn = @sqlite3.Connection::open(path) catch {
    error => fail("cannot create legacy database: " + team_store_test_sqlite_text(error))
  }
  try {
    let create_tasks = conn.prepare(
      "CREATE TABLE tasks (id TEXT PRIMARY KEY, title TEXT NOT NULL, " +
      "status TEXT NOT NULL, parent_id TEXT NOT NULL, " +
      "project_id TEXT NOT NULL, record_json TEXT NOT NULL, " +
      "created_at TEXT NOT NULL, updated_at TEXT NOT NULL)",
    )
    let _ = create_tasks.step()
    create_tasks.finalize()
    let create_runs = conn.prepare(
      "CREATE TABLE runs (id TEXT PRIMARY KEY, task_id TEXT NOT NULL, " +
      "machine_id TEXT NOT NULL, status TEXT NOT NULL, " +
      "idempotency_key TEXT NOT NULL, record_json TEXT NOT NULL, " +
      "created_at TEXT NOT NULL, updated_at TEXT NOT NULL)",
    )
    let _ = create_runs.step()
    create_runs.finalize()
    let insert_task = conn.prepare(
      "INSERT INTO tasks (id,title,status,parent_id,project_id,record_json," +
      "created_at,updated_at) VALUES (?1,?2,?3,?4,?5,?6,?7,?8)",
    )
    insert_task.bind(index=1, task.id)
    insert_task.bind(index=2, task.title)
    insert_task.bind(index=3, task.status)
    insert_task.bind(index=4, task.parent_id)
    insert_task.bind(index=5, task.project_id)
    insert_task.bind(index=6, task_json)
    insert_task.bind(index=7, task.created_at)
    insert_task.bind(index=8, task.updated_at)
    let _ = insert_task.step()
    insert_task.finalize()
    let insert_run = conn.prepare(
      "INSERT INTO runs (id,task_id,machine_id,status,idempotency_key," +
      "record_json,created_at,updated_at) VALUES (?1,?2,?3,?4,?5,?6,?7,?8)",
    )
    insert_run.bind(index=1, run.id)
    insert_run.bind(index=2, run.task_id)
    insert_run.bind(index=3, run.machine_id)
    insert_run.bind(index=4, run.status)
    insert_run.bind(index=5, run.idempotency_key)
    insert_run.bind(index=6, run_json)
    insert_run.bind(index=7, run.created_at)
    insert_run.bind(index=8, run.updated_at)
    let _ = insert_run.step()
    insert_run.finalize()
  } catch {
    error => {
      conn.close() catch { _ => () }
      fail("cannot seed legacy database: " + team_store_test_sqlite_text(error))
    }
  }
  conn.close() catch { _ => () }
  let store = match @machines.MachineStore::open(path) {
    Ok(value) => value
    Err(message) => fail("cannot migrate legacy database: " + message)
  }
  match store.get_task(task.id) {
    Ok(Some(value)) => {
      assert_eq(value.team_id, "")
      assert_eq(value.to_json().stringify(), task_json)
    }
    _ => fail("legacy task was lost during migration")
  }
  match store.get_run(run.id) {
    Ok(Some(value)) => {
      assert_eq(value.team_id, "")
      assert_eq(value.to_json().stringify(), run_json)
    }
    _ => fail("legacy run was lost during migration")
  }
  let check = store.conn.prepare("SELECT team_id FROM tasks WHERE id=?1")
  check.bind(index=1, task.id)
  let mut defaulted = false
  if check.step() {
    let value : String = check.column(index=0)
    defaulted = value == ""
  }
  check.finalize()
  assert_true(defaulted)
  store.close()
  let reopened = match @machines.MachineStore::open(path) {
    Ok(value) => value
    Err(message) => fail("cannot reopen migrated database: " + message)
  }
  match reopened.get_task(task.id) {
    Ok(Some(value)) => assert_eq(value.id, task.id)
    _ => fail("migrated task disappeared after an idempotent reopen")
  }
  reopened.close()
}

///|
fn team_store_test_reservation(
  status : String,
  actual : @contracts.BudgetUsage,
  release_reason : String,
  settled_at : String,
) -> @contracts.BudgetReservation {
  @contracts.BudgetReservation::new(
    id="brs_01TEST00000000000000000000",
    team_id="tm_01TEST00000000000000000000",
    plan_id="pln_01TEST00000000000000000000",
    plan_version=1,
    plan_node_id="n1",
    task_id="tsk_01TEST00000000000000000000",
    run_id="run_01TEST00000000000000000000",
    stable_key="run/run_01TEST00000000000000000000",
    reserved=@contracts.BudgetUsage::new(
      wall_ms=300_000L,
      model_tokens=10_000L,
      cost_micros=200_000L,
    ),
    actual~,
    status~,
    release_reason~,
    settled_at~,
    created_at="2026-12-01T00:00:00Z",
  )
}

///|
fn team_store_test_has_column(
  conn : @sqlite3.Connection,
  table : String,
  column : String,
) -> Bool raise {
  let stmt = conn.prepare("PRAGMA table_info(" + table + ")")
  let mut found = false
  while stmt.step() {
    let name : String = stmt.column(index=1)
    if name == column {
      found = true
    }
  }
  stmt.finalize()
  found
}

///|
fn team_store_test_meta_version(path : String) -> String raise {
  let conn = @sqlite3.Connection::open(path) catch {
    error => fail("cannot open test database: " + team_store_test_sqlite_text(error))
  }
  let stmt = conn.prepare(
    "SELECT value FROM meta WHERE key='schema_version'",
  )
  let mut version = ""
  if stmt.step() {
    version = stmt.column(index=0)
  }
  stmt.finalize()
  conn.close() catch { _ => () }
  version
}

///|
test "v2 to v3 migration adds budget reservations and keeps old rows" {
  let path = "/tmp/monexus-team-v2-v3-migrate-test.db"
  reset_team_migrate_db(path)
  let store = match @machines.MachineStore::open(path) {
    Ok(value) => value
    Err(message) => fail("cannot open first store: " + message)
  }
  let team = team_store_test_team(1, ["bot_lead"])
  let team_event = team_store_test_event(
    1L,
    @contracts.EVENT_TEAM_CREATED,
    "team/" + team.id,
    team.to_json(),
  )
  match store.record_team_event(team_event, team) {
    Ok(_) => ()
    Err(message) => fail("team seed failed: " + message)
  }
  let plan = team_store_test_plan("pln_01TEST00000000000000000000", 1)
  let plan_event = team_store_test_event(
    2L,
    @contracts.EVENT_PLAN_PROPOSED,
    "plan/" + plan.id,
    plan.to_json(),
  )
  match store.record_plan_event(plan_event, plan) {
    Ok(_) => ()
    Err(message) => fail("plan seed failed: " + message)
  }
  let handoff = team_store_test_handoff(@contracts.HANDOFF_STATUS_SUBMITTED)
  let handoff_event = team_store_test_event(
    3L,
    @contracts.EVENT_HANDOFF_SUBMITTED,
    "handoff/" + handoff.id,
    handoff.to_json(),
  )
  match store.record_handoff_event(handoff_event, handoff) {
    Ok(_) => ()
    Err(message) => fail("handoff seed failed: " + message)
  }
  store.close()
  let conn = @sqlite3.Connection::open(path) catch {
    error => fail("cannot reopen raw database: " + team_store_test_sqlite_text(error))
  }
  try {
    let drop = conn.prepare("DROP TABLE budget_reservations")
    let _ = drop.step()
    drop.finalize()
    let stamp = conn.prepare(
      "INSERT INTO meta(key,value) VALUES('schema_version','2') " +
      "ON CONFLICT(key) DO UPDATE SET value=excluded.value",
    )
    let _ = stamp.step()
    stamp.finalize()
  } catch {
    error => {
      conn.close() catch { _ => () }
      fail("cannot simulate v2: " + team_store_test_sqlite_text(error))
    }
  }
  conn.close() catch { _ => () }
  let migrated = match @machines.MachineStore::open(path) {
    Ok(value) => value
    Err(message) => fail("v2 to v3 migration failed: " + message)
  }
  match migrated.schema_version() {
    Ok(Some(value)) => assert_eq(value, 3)
    _ => fail("migration did not stamp schema v3")
  }
  match migrated.get_team(team.id) {
    Ok(Some(value)) => assert_eq(value.version, 1)
    _ => fail("Team row was lost during v3 migration")
  }
  match migrated.get_plan(plan.id) {
    Ok(Some(value)) => assert_eq(value.hash, plan.hash)
    _ => fail("Plan row was lost during v3 migration")
  }
  match migrated.get_handoff(handoff.id) {
    Ok(Some(value)) => assert_eq(value.status, @contracts.HANDOFF_STATUS_SUBMITTED)
    _ => fail("Handoff row was lost during v3 migration")
  }
  for column in [
    "plan_version", "failure_kind", "dead_lettered", "budget_reserved_json",
    "budget_spent_json",
  ] {
    assert_true(
      team_store_test_has_column(migrated.conn, "tasks", column),
    )
  }
  for column in ["plan_version", "fencing_token", "cost_unknown", "settled_at"] {
    assert_true(team_store_test_has_column(migrated.conn, "runs", column))
  }
  assert_true(
    team_store_test_has_column(
      migrated.conn,
      "budget_reservations",
      "stable_key",
    ),
  )
  migrated.close()
  let reopened = match @machines.MachineStore::open(path) {
    Ok(value) => value
    Err(message) => fail("idempotent v3 reopen failed: " + message)
  }
  match reopened.schema_version() {
    Ok(Some(value)) => assert_eq(value, 3)
    _ => fail("schema version disappeared after idempotent reopen")
  }
  match reopened.get_team(team.id) {
    Ok(Some(value)) => assert_eq(value.id, team.id)
    _ => fail("Team disappeared after idempotent reopen")
  }
  reopened.close()
}

///|
test "a failed migration leaves schema v2 unstamped and can be retried" {
  let path = "/tmp/monexus-team-v3-failure-test.db"
  reset_team_migrate_db(path)
  let conn = @sqlite3.Connection::open(path) catch {
    error => fail("cannot create test database: " + team_store_test_sqlite_text(error))
  }
  try {
    let meta = conn.prepare(
      "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)",
    )
    let _ = meta.step()
    meta.finalize()
    let stamp = conn.prepare(
      "INSERT INTO meta(key,value) VALUES('schema_version','2')",
    )
    let _ = stamp.step()
    stamp.finalize()
    let bad = conn.prepare(
      "CREATE TABLE budget_reservations (id TEXT PRIMARY KEY)",
    )
    let _ = bad.step()
    bad.finalize()
  } catch {
    error => {
      conn.close() catch { _ => () }
      fail("cannot seed broken v2 database: " + team_store_test_sqlite_text(error))
    }
  }
  conn.close() catch { _ => () }
  match @machines.MachineStore::open(path) {
    Ok(_) => fail("a broken v2 migration was accepted")
    Err(_) => ()
  }
  assert_eq(team_store_test_meta_version(path), "2")
  let repair = @sqlite3.Connection::open(path) catch {
    error => fail("cannot reopen broken database: " + team_store_test_sqlite_text(error))
  }
  try {
    let drop = repair.prepare("DROP TABLE budget_reservations")
    let _ = drop.step()
    drop.finalize()
  } catch {
    error => {
      repair.close() catch { _ => () }
      fail("cannot repair test database: " + team_store_test_sqlite_text(error))
    }
  }
  repair.close() catch { _ => () }
  let retried = match @machines.MachineStore::open(path) {
    Ok(value) => value
    Err(message) => fail("retried migration failed: " + message)
  }
  match retried.schema_version() {
    Ok(Some(value)) => assert_eq(value, 3)
    _ => fail("retried migration did not stamp v3")
  }
  assert_true(
    team_store_test_has_column(
      retried.conn,
      "budget_reservations",
      "stable_key",
    ),
  )
  retried.close()
}

///|
test "budget reservation reserve settle release and stable_key uniqueness" {
  let store = team_store_test_open()
  let team = team_store_test_team(1, ["bot_lead"])
  let team_event = team_store_test_event(
    1L,
    @contracts.EVENT_TEAM_CREATED,
    "team/" + team.id,
    team.to_json(),
  )
  match store.record_team_event(team_event, team) {
    Ok(_) => ()
    Err(message) => fail("team seed failed: " + message)
  }
  let reserved = team_store_test_reservation(
    @contracts.BUDGET_RESERVATION_STATUS_RESERVED,
    @contracts.BudgetUsage::new(),
    "",
    "",
  )
  let reserved_event = team_store_test_event(
    2L,
    @contracts.EVENT_BUDGET_RESERVED,
    "budget/" + reserved.id,
    reserved.to_json(),
  )
  match store.record_budget_reservation_event(reserved_event, reserved) {
    Ok(_) => ()
    Err(message) => fail("reserve failed: " + message)
  }
  match store.get_budget_reservation(reserved.id) {
    Ok(Some(value)) => {
      assert_eq(value.status, @contracts.BUDGET_RESERVATION_STATUS_RESERVED)
      assert_eq(value.reserved.wall_ms, 300_000L)
    }
    _ => fail("reservation was not persisted")
  }
  match store.get_budget_reservation_by_stable_key(reserved.stable_key) {
    Ok(Some(value)) => assert_eq(value.id, reserved.id)
    _ => fail("reservation was not readable by stable key")
  }
  let settled = {
    ..reserved,
    status: @contracts.BUDGET_RESERVATION_STATUS_SETTLED,
    actual: @contracts.BudgetUsage::new(
      wall_ms=120_000L,
      model_tokens=4_000L,
      cost_micros=50_000L,
    ),
    settled_at: "2026-12-01T00:02:00Z",
    updated_at: "2026-12-01T00:02:00Z",
  }
  let settled_event = team_store_test_event(
    3L,
    @contracts.EVENT_BUDGET_RECONCILED,
    "budget/" + settled.id,
    settled.to_json(),
  )
  match store.record_budget_reservation_event(settled_event, settled) {
    Ok(_) => ()
    Err(message) => fail("settle failed: " + message)
  }
  match store.get_budget_reservation(reserved.id) {
    Ok(Some(value)) => {
      assert_eq(value.status, @contracts.BUDGET_RESERVATION_STATUS_SETTLED)
      assert_eq(value.actual.model_tokens, 4_000L)
      assert_eq(value.settled_at, "2026-12-01T00:02:00Z")
    }
    _ => fail("settled reservation was not persisted")
  }
  let conflict = {
    ..reserved,
    id: "brs_01TEST00000000000000000001",
  }
  let conflict_event = team_store_test_event(
    4L,
    @contracts.EVENT_BUDGET_RESERVED,
    "budget/" + conflict.id,
    conflict.to_json(),
  )
  match store.record_budget_reservation_event(conflict_event, conflict) {
    Ok(_) => fail("duplicate stable_key was accepted")
    Err(_) => ()
  }
  match store.last_seq() {
    Ok(value) => assert_eq(value, 3L)
    Err(message) => fail("last_seq failed: " + message)
  }
  let released = {
    ..settled,
    status: @contracts.BUDGET_RESERVATION_STATUS_RELEASED,
    release_reason: @contracts.BUDGET_RELEASE_REASON_ABORTED,
    updated_at: "2026-12-01T00:03:00Z",
  }
  let released_event = team_store_test_event(
    4L,
    @contracts.EVENT_BUDGET_RELEASED,
    "budget/" + released.id,
    released.to_json(),
  )
  match store.record_budget_reservation_event(released_event, released) {
    Ok(_) => ()
    Err(message) => fail("release failed: " + message)
  }
  match store.list_team_budget_reservations(team.id) {
    Ok(value) => {
      assert_eq(value.length(), 1)
      assert_eq(value[0].status, @contracts.BUDGET_RESERVATION_STATUS_RELEASED)
      assert_eq(
        value[0].release_reason,
        @contracts.BUDGET_RELEASE_REASON_ABORTED,
      )
    }
    Err(message) => fail("list reservations failed: " + message)
  }
  // Replay rebuilds the reservation from the append-only events.
  match store.reconcile_team_projection() {
    Ok(_) => ()
    Err(message) => fail("reservation replay failed: " + message)
  }
  match store.get_budget_reservation(reserved.id) {
    Ok(Some(value)) => {
      assert_eq(value.status, @contracts.BUDGET_RESERVATION_STATUS_RELEASED)
      assert_eq(value.release_reason, @contracts.BUDGET_RELEASE_REASON_ABORTED)
    }
    _ => fail("replayed reservation is missing")
  }
  store.close()
}

///|
test "legacy Plan JSON loads without verify and new verify round-trips" {
  let store = team_store_test_open()
  let team = team_store_test_team(1, ["bot_lead"])
  let team_event = team_store_test_event(
    1L,
    @contracts.EVENT_TEAM_CREATED,
    "team/" + team.id,
    team.to_json(),
  )
  match store.record_team_event(team_event, team) {
    Ok(_) => ()
    Err(message) => fail("team seed failed: " + message)
  }
  let legacy = team_store_test_plan("pln_01TEST00000000000000000000", 1)
  let legacy_event = team_store_test_event(
    2L,
    @contracts.EVENT_PLAN_PROPOSED,
    "plan/" + legacy.id,
    legacy.to_json(),
  )
  match store.record_plan_event(legacy_event, legacy) {
    Ok(_) => ()
    Err(message) => fail("legacy plan write failed: " + message)
  }
  let legacy_stmt = store.conn.prepare(
    "SELECT record_json FROM team_plans WHERE id=?1",
  )
  legacy_stmt.bind(index=1, legacy.id)
  let mut legacy_json = ""
  if legacy_stmt.step() {
    legacy_json = legacy_stmt.column(index=0)
  }
  legacy_stmt.finalize()
  assert_true(!legacy_json.contains("\"verify\""))
  match store.get_plan(legacy.id) {
    Ok(Some(value)) => {
      assert_eq(value.nodes[0].verify.length(), 0)
      assert_eq(value.hash, legacy.hash)
      assert_eq(@contracts.plan_compute_hash(value), value.hash)
    }
    _ => fail("legacy plan did not load")
  }

  let verified = team_store_test_plan_with_verify(
    "pln_01TEST00000000000000000001",
    2,
    ["moon test --target native packages/machines"],
  )
  let verified_event = team_store_test_event(
    3L,
    @contracts.EVENT_PLAN_PROPOSED,
    "plan/" + verified.id,
    verified.to_json(),
  )
  match store.record_plan_event(verified_event, verified) {
    Ok(_) => ()
    Err(message) => fail("verified plan write failed: " + message)
  }
  match store.get_plan(verified.id) {
    Ok(Some(value)) => {
      assert_eq(value.nodes[0].verify.length(), 1)
      assert_eq(
        value.nodes[0].verify[0],
        "moon test --target native packages/machines",
      )
      assert_eq(value.hash, verified.hash)
    }
    _ => fail("verified plan did not load")
  }
  store.close()
}
