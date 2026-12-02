///|
/// S3 whitebox tests: deterministic DAG scheduling, budget reservation/hard
/// stop, retry attempts and settlement. Tests that exercise an RPC wake-up go
/// through `dispatch_queued`, so a Run created there may already be running
/// even when the fixture also calls the scheduler directly.

const SCHED_TEST_WORKSPACE : String = "wsp_01TEST00000000000000000000"

///|
async fn sched_seed_workspace(
  state : HostState,
  machine_id : String,
  machine_kind~ : String = "",
) -> @contracts.WorkspaceRecord raise {
  let now = "2026-12-01T00:00:00Z"
  let record : @contracts.WorkspaceRecord = {
    id: SCHED_TEST_WORKSPACE,
    machine_id,
    kind: if machine_id == "" {
      @contracts.WORKSPACE_KIND_LOCAL
    } else if machine_kind != "" {
      machine_kind
    } else {
      @contracts.WORKSPACE_KIND_SSH
    },
    root: "/var/tmp/monexus-sched-workspace",
    name: "sched-test",
    git_root: "",
    is_git: false,
    state: @contracts.WORKSPACE_STATE_AVAILABLE,
    created_at: now,
    updated_at: now,
  }
  state.mutex.acquire()
  let appended = state.append_workspace_event(
    @contracts.EVENT_WORKSPACE_OPENED,
    "workspace/" + record.id,
    @contracts.workspace_event_payload(record),
    Some(record),
    None,
  )
  state.mutex.release()
  match appended {
    Ok(_) => ()
    Err(message) => fail("cannot seed workspace: " + message)
  }
  record
}

///|
fn sched_seed_local_machine(
  state : HostState,
  machine_id : String,
) -> Unit raise {
  let record : @contracts.MachineRecord = {
    id: machine_id,
    kind: @contracts.MACHINE_KIND_LOCAL,
    name: "scheduler local machine",
    host: "localhost",
    port: 0,
    user: "",
    identity: "",
    use_ssh_config: false,
    host_key_policy: @contracts.MACHINE_HOST_KEY_POLICY_ACCEPT_NEW,
    known_hosts_file: "",
    status: @contracts.MACHINE_STATUS_ONLINE,
    profile: None,
    ssh_effective: Map([]),
    ssh_effective_error: "",
    last_seen: "",
    last_error: "",
    created_at: "2026-12-01T00:00:00Z",
    updated_at: "2026-12-01T00:00:00Z",
  }
  match state.store.put_machine(record) {
    Ok(_) => ()
    Err(message) => fail("cannot seed local machine: " + message)
  }
}

///|
fn sched_seed_machine_of_kind(
  state : HostState,
  machine_id : String,
  kind : String,
) -> Unit raise {
  let record : @contracts.MachineRecord = {
    id: machine_id,
    kind,
    name: "scheduler " + kind + " machine",
    host: if kind == @contracts.MACHINE_KIND_LOCAL { "localhost" } else { "node" },
    port: 0,
    user: "",
    identity: "",
    use_ssh_config: false,
    host_key_policy: @contracts.MACHINE_HOST_KEY_POLICY_ACCEPT_NEW,
    known_hosts_file: "",
    status: @contracts.MACHINE_STATUS_ONLINE,
    profile: None,
    ssh_effective: Map([]),
    ssh_effective_error: "",
    last_seen: "",
    last_error: "",
    created_at: "2026-12-01T00:00:00Z",
    updated_at: "2026-12-01T00:00:00Z",
  }
  match state.store.put_machine(record) {
    Ok(_) => ()
    Err(message) => fail("cannot seed " + kind + " machine: " + message)
  }
}

///|
async fn sched_seed_agent(
  state : HostState,
  bot_id : String,
  seed : Int64,
) -> @contracts.AgentRecord raise {
  let now = "2026-12-01T00:00:00Z"
  let agent = @contracts.AgentRecord::new(
    id=@contracts.new_agent_id(seed),
    org_id=@contracts.ORG_LOCAL,
    bot_id~,
    name="Scheduler Worker " + seed.to_string(),
    runtime_binding=@contracts.RuntimeBinding::new(
      software_id="mock-acp",
      adapter_id="acp",
      launch_kind=@contracts.RUNTIME_LAUNCH_ACP,
      command="node",
      args=["tests/agent/mock_acp_agent.mjs"],
      model_profile="test",
      hash="sha256:sched-binding-" + seed.to_string(),
    ),
    created_at=now,
    permission_scope=[],
    state=@contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  state.mutex.acquire()
  let created = state.store.create_agent(agent, "", "owner", "test", now)
  state.mutex.release()
  match created {
    Ok(value) => value
    Err(message) => fail("cannot seed agent: " + message)
  }
}

///|
async fn sched_attach_workspace(
  state : HostState,
  team : @contracts.TeamRecord,
  workspace_id : String,
) -> @contracts.TeamRecord raise {
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string("cid_sched_workspace"))
  params.set("team_id", @contracts.json_string(team.id))
  params.set("expected_version", @contracts.json_int(team.version))
  params.set("workspace_id", @contracts.json_string(workspace_id))
  let text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_sched_workspace",
      @contracts.METHOD_TEAM_UPDATE,
      params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  match @contracts.team_from_json(teams_host_field(teams_host_result(text), "team")) {
    Some(value) => value
    None => fail("malformed team.update result")
  }
}

///|
fn sched_tasks(state : HostState, team_id : String) -> Array[@contracts.TaskRecord] raise {
  match state.store.list_team_tasks(team_id) {
    Ok(value) => value
    Err(message) => fail("cannot list tasks: " + message)
  }
}

///|
fn sched_task_by_node(
  state : HostState,
  team_id : String,
  node_id : String,
) -> @contracts.TaskRecord raise {
  for task in sched_tasks(state, team_id) {
    if task.plan_node_id == node_id {
      return task
    }
  }
  fail("task not found for node " + node_id)
}

///|
fn sched_runs(state : HostState, task_id : String) -> Array[@contracts.RunRecord] raise {
  match state.store.list_runs(task_id, "") {
    Ok(value) => value
    Err(message) => fail("cannot list runs: " + message)
  }
}

///|
fn sched_reservations(
  state : HostState,
  team_id : String,
) -> Array[@contracts.BudgetReservation] raise {
  match state.store.list_team_budget_reservations(team_id) {
    Ok(value) => value
    Err(message) => fail("cannot list reservations: " + message)
  }
}

///|
fn sched_pending_decisions(
  state : HostState,
  kind : String,
) -> Array[@contracts.DecisionRecord] raise {
  let decisions = match state.store.list_decisions("pending", "") {
    Ok(value) => value
    Err(message) => fail("cannot list decisions: " + message)
  }
  decisions.filter(fn(decision) { decision.kind == kind })
}

///|
async test "scheduler orders the DAG, blocks on dependencies and is idempotent" {
  let state = host_test_state("/tmp/monexus-host-team-sched-test", false) catch {
    error => fail(error.to_string())
  }
  let node_a = teams_host_node("node_a", "Reproduce", "", [], false)
  let node_b = teams_host_node("node_b", "Verify", "", ["node_a"], true)
  // Rebuild with assignees after the tuple split so each Bot is explicit.
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state, auto=true) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_001L) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, reviewer, 9_002L) catch {
    error => fail(error.to_string())
  }
  let nodes = [
    { ..node_a, assignee_bot_id: builder },
    { ..node_b, assignee_bot_id: reviewer },
  ]
  let edges = [
    @contracts.PlanEdge::new(from_node_id="node_a", to_node_id="node_b"),
  ]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (plan, decision) = teams_host_propose(state, team.id, nodes, edges) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  let scheduled = match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  ignore(scheduled)
  let task_a = sched_task_by_node(state, team.id, "node_a")
  let task_b = sched_task_by_node(state, team.id, "node_b")
  assert_eq(task_b.status, @contracts.TASK_STATUS_BLOCKED)
  let runs_a = sched_runs(state, task_a.id)
  assert_eq(runs_a.length(), 1)
  // Attaching the workspace wakes the scheduler through `dispatch_queued`,
  // which may already start the queued Run before this assertion. Starting
  // the Run also moves the Task from ready to running.
  assert_true(
    runs_a[0].status == @contracts.RUN_STATUS_QUEUED ||
    runs_a[0].status == @contracts.RUN_STATUS_RUNNING,
  )
  assert_true(
    task_a.status == @contracts.TASK_STATUS_READY ||
    task_a.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_eq(
    task_a.status == @contracts.TASK_STATUS_RUNNING,
    runs_a[0].status == @contracts.RUN_STATUS_RUNNING,
  )
  assert_eq(runs_a[0].plan_id, plan.id)
  assert_eq(runs_a[0].plan_version, plan.version)
  assert_eq(runs_a[0].attempt, 1)
  assert_eq(runs_a[0].worktree_id, "")
  let reservations = sched_reservations(state, team.id)
  assert_eq(reservations.length(), 1)
  assert_eq(reservations[0].status, @contracts.BUDGET_RESERVATION_STATUS_RESERVED)
  assert_true(reservations[0].stable_key.contains("/attempt/1"))
  let ready_events = teams_host_events(state, @contracts.EVENT_TEAM_SCHEDULE_READY)
  let blocked_events = teams_host_events(state, @contracts.EVENT_TEAM_SCHEDULE_BLOCKED)
  assert_eq(ready_events.length(), 1)
  assert_true(blocked_events.length() >= 1)
  assert_true(
    blocked_events[0].payload.stringify().contains("dependency_not_ready"),
  )
  // A second pass must not create a second Run or reservation.
  let scheduled_again = match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  ignore(scheduled_again)
  assert_eq(sched_runs(state, task_a.id).length(), 1)
  assert_eq(sched_reservations(state, team.id).length(), 1)
  assert_eq(teams_host_events(state, @contracts.EVENT_TEAM_SCHEDULE_READY).length(), 1)
  assert_eq(
    teams_host_events(state, @contracts.EVENT_TEAM_SCHEDULE_BLOCKED).length(),
    blocked_events.length(),
  )
}

///|
async test "registered local machine workspaces schedule Team Tasks" {
  let state = host_test_state(
    "/tmp/monexus-host-team-sched-local-machine-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(
    state, auto=true,
  ) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_050L) catch {
    error => fail(error.to_string())
  }
  let machine_id = "mch_01TEST00000000000000000001"
  sched_seed_local_machine(state, machine_id) catch {
    error => fail(error.to_string())
  }
  let _workspace = sched_seed_workspace(
    state, machine_id, machine_kind=@contracts.WORKSPACE_KIND_LOCAL,
  ) catch {
    error => fail(error.to_string())
  }
  let nodes = [teams_host_node("node_a", "Local Task", builder, [], false)]
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (_plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let task = sched_task_by_node(state, team.id, "node_a")
  let runs = sched_runs(state, task.id)
  assert_eq(runs.length(), 1)
  assert_eq(runs[0].machine_id, machine_id)
  assert_true(
    task.status == @contracts.TASK_STATUS_READY ||
    task.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_eq(
    task.status == @contracts.TASK_STATUS_RUNNING,
    runs[0].status == @contracts.RUN_STATUS_RUNNING,
  )
  let blocked = teams_host_events(
    state, @contracts.EVENT_TEAM_SCHEDULE_BLOCKED,
  )
  for event in blocked {
    assert_true(!event.payload.stringify().contains("remote Team execution"))
  }
  state.store.close()
}

///|
async test "runtime machines are Team-executable while SSH stays fail closed" {
  let state = host_test_state(
    "/tmp/monexus-host-team-sched-runtime-kind-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let runtime_id = "mch_01TEST00000000000000000002"
  let ssh_id = "mch_01TEST00000000000000000003"
  sched_seed_machine_of_kind(
    state, runtime_id, @contracts.MACHINE_KIND_RUNTIME,
  ) catch {
    error => fail(error.to_string())
  }
  sched_seed_machine_of_kind(state, ssh_id, @contracts.MACHINE_KIND_SSH) catch {
    error => fail(error.to_string())
  }
  assert_true(machine_id_is_team_executable_locked(state, ""))
  assert_true(machine_id_is_team_executable_locked(state, runtime_id))
  assert_true(!machine_id_is_team_executable_locked(state, ssh_id))
  state.store.close()
}

///|
/// A queued Team Run starts with a ready Task. The dispatch path must move
/// that Task to running; otherwise the success rollup attempts the illegal
/// ready -> succeeded transition and the Task stays ready forever.
async test "starting a queued Team Run lets the Task roll up to succeeded" {
  let state = host_test_state(
    "/tmp/monexus-host-team-run-start-rollup-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(
    state, auto=true,
  ) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_080L) catch {
    error => fail(error.to_string())
  }
  let nodes = [teams_host_node("node_a", "Run Task", builder, [], false)]
  let team = teams_host_create_team(
    state, project_id, lead, [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (_plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  dispatch_queued(state)
  let task = sched_task_by_node(state, team.id, "node_a")
  let runs = sched_runs(state, task.id)
  assert_eq(runs.length(), 1)
  assert_eq(runs[0].status, @contracts.RUN_STATUS_RUNNING)
  assert_eq(task.status, @contracts.TASK_STATUS_RUNNING)
  let verifying = match
    transition_run(
      state,
      runs[0].id,
      @contracts.RUN_STATUS_VERIFYING,
      summary="verification started",
    ) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(verifying.status, @contracts.RUN_STATUS_VERIFYING)
  let succeeded = match
    transition_run(
      state,
      runs[0].id,
      @contracts.RUN_STATUS_SUCCEEDED,
      stop_reason="verified",
      summary="verified by test",
    ) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(succeeded.status, @contracts.RUN_STATUS_SUCCEEDED)
  update_task_rollup_for_run(state, runs[0].id)
  let settled = sched_task_by_node(state, team.id, "node_a")
  assert_eq(settled.status, @contracts.TASK_STATUS_SUCCEEDED)
  state.store.close()
}

///|
async test "one Bot runs one Task and blocked candidates recover after capacity frees" {
  let state = host_test_state("/tmp/monexus-host-team-sched-capacity-test", false)
    catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state, auto=true) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_101L) catch {
    error => fail(error.to_string())
  }
  let nodes = [
    teams_host_node("node_a", "Task A", builder, [], false),
    teams_host_node("node_b", "Task B", builder, [], false),
  ]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (_plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let task_a = sched_task_by_node(state, team.id, "node_a")
  let task_b = sched_task_by_node(state, team.id, "node_b")
  let active_count = if
    (task_a.status == @contracts.TASK_STATUS_READY ||
      task_a.status == @contracts.TASK_STATUS_RUNNING) &&
    (task_b.status == @contracts.TASK_STATUS_READY ||
      task_b.status == @contracts.TASK_STATUS_RUNNING) {
    2
  } else if task_a.status == @contracts.TASK_STATUS_READY ||
    task_a.status == @contracts.TASK_STATUS_RUNNING ||
    task_b.status == @contracts.TASK_STATUS_READY ||
    task_b.status == @contracts.TASK_STATUS_RUNNING {
    1
  } else {
    0
  }
  assert_eq(active_count, 1)
  let blocked = if task_a.status == @contracts.TASK_STATUS_BLOCKED {
    task_a
  } else {
    task_b
  }
  assert_eq(blocked.status, @contracts.TASK_STATUS_BLOCKED)
  let ready = if task_a.status == @contracts.TASK_STATUS_READY ||
    task_a.status == @contracts.TASK_STATUS_RUNNING {
    task_a
  } else {
    task_b
  }
  let run = sched_runs(state, ready.id)[0]
  match cancel_run_internal(state, run.id, "test frees capacity") {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  update_task_rollup_for_run(state, run.id)
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let retried_blocked = sched_task_by_node(state, team.id, blocked.plan_node_id)
  assert_eq(retried_blocked.status, @contracts.TASK_STATUS_READY)
  assert_eq(sched_runs(state, blocked.id).length(), 1)
}

///|
async test "budget warns once, hard stops at 100%, and top_up resumes scheduling" {
  let state = host_test_state("/tmp/monexus-host-team-sched-budget-test", false)
    catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state, auto=true) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, lead, 9_201L) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_202L) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, reviewer, 9_203L) catch {
    error => fail(error.to_string())
  }
  let nodes = [
    teams_host_node("node_a", "Task A", lead, [], false),
    teams_host_node("node_b", "Task B", builder, [], false),
    teams_host_node("node_c", "Task C", reviewer, [], false),
  ]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  // Tight wall budget so every reserve is a visible step.
  let budget_params : Map[String, @json.Json] = Map([])
  budget_params.set("client_request_id", @contracts.json_string("cid_sched_budget"))
  budget_params.set("team_id", @contracts.json_string(team.id))
  budget_params.set("expected_version", @contracts.json_int(team.version))
  budget_params.set(
    "budget",
    @contracts.BudgetPolicy::new(
      wall_ms=1_000_000L,
      model_tokens=0L,
      cost_micros=0L,
    ).to_json(),
  )
  let budget_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_sched_budget",
      @contracts.METHOD_TEAM_UPDATE,
      budget_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let team = match
    @contracts.team_from_json(teams_host_field(teams_host_result(budget_text), "team")) {
    Some(value) => value
    None => fail("malformed budget team")
  }
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  let (plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  // A pre-existing hold consumes 30% before the scheduler starts.
  let seeded = @contracts.BudgetReservation::new(
    id="brs_01TEST00000000000000000001",
    team_id=team.id,
    plan_id=plan.id,
    plan_version=plan.version,
    plan_node_id="preload",
    task_id="tsk_preload",
    run_id="run_preload",
    stable_key="preload/" + team.id,
    reserved=@contracts.BudgetUsage::new(wall_ms=300_000L),
    created_at="2026-12-01T00:00:00Z",
  )
  state.mutex.acquire()
  let seed_event = state.next_envelope(
    @contracts.EVENT_BUDGET_RESERVED,
    "budget/" + seeded.id,
    seeded.to_json(),
  )
  let seeded_ok = state.store.record_budget_reservation_event(seed_event, seeded)
  state.mutex.release()
  match seeded_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed reservation: " + message)
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let task_a = sched_task_by_node(state, team.id, "node_a")
  let task_b = sched_task_by_node(state, team.id, "node_b")
  let task_c = sched_task_by_node(state, team.id, "node_c")
  assert_true(
    task_a.status == @contracts.TASK_STATUS_READY ||
    task_a.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_true(
    task_b.status == @contracts.TASK_STATUS_READY ||
    task_b.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_eq(task_c.status, @contracts.TASK_STATUS_BLOCKED)
  assert_eq(teams_host_events(state, @contracts.EVENT_BUDGET_WARNING).length(), 1)
  assert_eq(teams_host_events(state, @contracts.EVENT_BUDGET_EXCEEDED).length(), 1)
  let pending_budget = sched_pending_decisions(
    state,
    @contracts.DECISION_KIND_BUDGET,
  )
  assert_eq(pending_budget.length(), 1)
  assert_eq(pending_budget[0].plan_node_id, "node_c")
  // Re-running the scheduler must not duplicate the warning or the Decision.
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  assert_eq(teams_host_events(state, @contracts.EVENT_BUDGET_WARNING).length(), 1)
  assert_eq(teams_host_events(state, @contracts.EVENT_BUDGET_EXCEEDED).length(), 1)
  assert_eq(
    sched_pending_decisions(state, @contracts.DECISION_KIND_BUDGET).length(),
    1,
  )
  // Owner top-up clears the halt and lets node_c reserve.
  let top_up_params : Map[String, @json.Json] = Map([])
  top_up_params.set("client_request_id", @contracts.json_string("cid_sched_top_up"))
  top_up_params.set("decision_id", @contracts.json_string(pending_budget[0].id))
  top_up_params.set(
    "option_id",
    @contracts.json_string(@contracts.DECISION_OPTION_TOP_UP),
  )
  top_up_params.set(
    "text",
    @contracts.json_string(
      "{\"wall_ms\":2000000,\"model_tokens\":0,\"cost_micros\":0}",
    ),
  )
  top_up_params.set("answered_by", @contracts.json_string("owner"))
  let top_up_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_sched_top_up",
      @contracts.METHOD_DECISION_RESPOND,
      top_up_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_result(top_up_text)
  let task_c_after = sched_task_by_node(state, team.id, "node_c")
  assert_true(
    task_c_after.status == @contracts.TASK_STATUS_READY ||
    task_c_after.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_eq(sched_runs(state, task_c_after.id).length(), 1)
  // The pre-existing hold plus the three scheduled nodes.
  assert_eq(sched_reservations(state, team.id).length(), 4)
}

///|
async test "settlement is idempotent and an over-reserved actual halts the Team" {
  let state = host_test_state("/tmp/monexus-host-team-settle-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state, auto=true) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_301L) catch {
    error => fail(error.to_string())
  }
  let nodes = [teams_host_node("node_a", "Task A", builder, [], false)]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (_plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let task = sched_task_by_node(state, team.id, "node_a")
  let run = sched_runs(state, task.id)[0]
  // Pretend the Run started long ago so the actual wall time exceeds the hold.
  let aged = {
    ..run,
    started_at: "2026-11-30T00:00:00Z",
  }
  state.mutex.acquire()
  let age_event = state.next_envelope(
    @contracts.EVENT_RUN_QUEUED,
    "run/" + run.id,
    aged.to_json(),
  )
  let aged_ok = state.store.record_run_event(age_event, aged)
  state.mutex.release()
  match aged_ok {
    Ok(_) => ()
    Err(message) => fail("cannot age run: " + message)
  }
  let running = match transition_run(state, run.id, @contracts.RUN_STATUS_RUNNING) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(running.started_at, "2026-11-30T00:00:00Z")
  match transition_run(state, run.id, @contracts.RUN_STATUS_VERIFYING) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let settled_run = match transition_run(
    state,
    run.id,
    @contracts.RUN_STATUS_SUCCEEDED,
    stop_reason="verified",
  ) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let reservations = sched_reservations(state, team.id)
  assert_eq(reservations.length(), 1)
  assert_eq(reservations[0].status, @contracts.BUDGET_RESERVATION_STATUS_SETTLED)
  let task_after = sched_task_by_node(state, team.id, "node_a")
  assert_true(task_after.budget_spent.wall_ms > reservations[0].reserved.wall_ms)
  assert_eq(state.budget_halted.get(team.id), Some(true))
  assert_eq(teams_host_events(state, @contracts.EVENT_BUDGET_EXCEEDED).length(), 1)
  assert_eq(
    sched_pending_decisions(state, @contracts.DECISION_KIND_BUDGET).length(),
    1,
  )
  // A second settlement is a no-op, including the Task's budget_spent.
  settle_team_run_budget(state, settled_run)
  let task_again = sched_task_by_node(state, team.id, "node_a")
  assert_eq(task_again.budget_spent.wall_ms, task_after.budget_spent.wall_ms)
  assert_eq(
    sched_reservations(state, team.id)[0].status,
    @contracts.BUDGET_RESERVATION_STATUS_SETTLED,
  )
}

///|
async test "late settlement with a stale fence audits but does not reconcile" {
  let state = host_test_state("/tmp/monexus-host-team-fence-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state, auto=true) catch {
    error => fail(error.to_string())
  }
  let nodes = [teams_host_node("node_a", "Task A", builder, [], false)]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let task = sched_task_by_node(state, team.id, "node_a")
  let now = "2026-12-01T00:10:00Z"
  let reservation = @contracts.BudgetReservation::new(
    id="brs_01TEST00000000000000000002",
    team_id=team.id,
    plan_id=plan.id,
    plan_version=plan.version,
    plan_node_id="node_a",
    task_id=task.id,
    run_id="run_01TEST000000000000000000F0",
    stable_key="fence/" + team.id,
    reserved=@contracts.BudgetUsage::new(wall_ms=60_000L),
    created_at=now,
  )
  let run = @contracts.RunRecord::new(
    id=reservation.run_id,
    task_id=task.id,
    agent_id="agt_fence",
    machine_id="",
    workspace_id=SCHED_TEST_WORKSPACE,
    worktree_id="wt_fence",
    environment_id="",
    mode=@contracts.RUN_MODE_AGENT,
    command="",
    prompt="test",
    agent_command="node",
    agent_args=[],
    agent_env=Map([]),
    idempotency_key="fence/" + team.id,
    created_at=now,
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id="node_a",
    budget_reservation_id=reservation.id,
    plan_version=plan.version,
  )
  let terminal : @contracts.RunRecord = {
    ..run,
    status: @contracts.RUN_STATUS_FAILED,
    fencing_token: "fence_live",
    started_at: now,
    finished_at: now,
  }
  state.mutex.acquire()
  let reservation_event = state.next_envelope(
    @contracts.EVENT_BUDGET_RESERVED,
    "budget/" + reservation.id,
    reservation.to_json(),
  )
  let reservation_ok = state.store.record_budget_reservation_event(
    reservation_event,
    reservation,
  )
  let run_event = state.next_envelope(
    @contracts.EVENT_RUN_FAILED,
    "run/" + terminal.id,
    terminal.to_json(),
  )
  let run_ok = state.store.record_run_event(run_event, terminal)
  state.mutex.release()
  match (reservation_ok, run_ok) {
    (Ok(_), Ok(_)) => ()
    _ => fail("cannot seed fence records")
  }
  let stale = { ..terminal, fencing_token: "fence_stale" }
  settle_team_run_budget(state, stale)
  let after = sched_reservations(state, team.id)
  assert_eq(after.length(), 1)
  assert_eq(after[0].status, @contracts.BUDGET_RESERVATION_STATUS_RESERVED)
  assert_eq(sched_task_by_node(state, team.id, "node_a").budget_spent.wall_ms, 0L)
  assert_true(
    teams_host_events(state, @contracts.EVENT_RUN_RECOVERED)[0].payload.stringify().contains(
      "run.settle.stale_fence",
    ),
  )
}

///|
async test "stale queued Team Run is cancelled and its hold released" {
  let state = host_test_state("/tmp/monexus-host-team-stale-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state, auto=true) catch {
    error => fail(error.to_string())
  }
  let nodes = [teams_host_node("node_a", "Task A", builder, [], false)]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let task = sched_task_by_node(state, team.id, "node_a")
  match transition_task(state, task.id, @contracts.TASK_STATUS_RUNNING) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let now = "2026-12-01T00:20:00Z"
  let reservation = @contracts.BudgetReservation::new(
    id="brs_01TEST00000000000000000003",
    team_id=team.id,
    plan_id=plan.id,
    plan_version=plan.version,
    plan_node_id="node_a",
    task_id=task.id,
    run_id="run_01TEST000000000000000000F1",
    stable_key="stale/" + team.id,
    reserved=@contracts.BudgetUsage::new(wall_ms=60_000L),
    created_at=now,
  )
  let run = @contracts.RunRecord::new(
    id=reservation.run_id,
    task_id=task.id,
    agent_id="agt_stale",
    machine_id="",
    workspace_id=SCHED_TEST_WORKSPACE,
    worktree_id="",
    environment_id="",
    mode=@contracts.RUN_MODE_AGENT,
    command="",
    prompt="stale",
    agent_command="node",
    agent_args=[],
    agent_env=Map([]),
    idempotency_key="stale/" + team.id,
    created_at=now,
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id="node_a",
    budget_reservation_id=reservation.id,
    plan_version=plan.version + 1, // no longer the approved version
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
  let run_ok = state.store.record_run_event(
    state.next_envelope(
      @contracts.EVENT_RUN_QUEUED,
      "run/" + run.id,
      run.to_json(),
    ),
    run,
  )
  state.mutex.release()
  match (reservation_ok, run_ok) {
    (Ok(_), Ok(_)) => ()
    _ => fail("cannot seed stale run")
  }
  let stale = match team_queued_run_is_stale(state, run) {
    Ok(value) => value
    Err(_) => false
  }
  assert_true(stale)
  dispatch_queued(state)
  let stored = match state.store.get_run(run.id) {
    Ok(Some(value)) => value
    _ => fail("stale run disappeared")
  }
  assert_eq(stored.status, @contracts.RUN_STATUS_CANCELLED)
  assert_eq(
    sched_reservations(state, team.id)[0].status,
    @contracts.BUDGET_RESERVATION_STATUS_RELEASED,
  )
}

///|
async test "Team retry uses a new attempt, new Worktree and its own reservation" {
  let state = host_test_state("/tmp/monexus-host-team-retry-test", false) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state, auto=true) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_401L) catch {
    error => fail(error.to_string())
  }
  let nodes = [teams_host_node("node_a", "Task A", builder, [], false)]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  // max_retries = 1 => attempts 1 and 2 only.
  let policy_params : Map[String, @json.Json] = Map([])
  policy_params.set("client_request_id", @contracts.json_string("cid_sched_policy"))
  policy_params.set("team_id", @contracts.json_string(team.id))
  policy_params.set("expected_version", @contracts.json_int(team.version))
  policy_params.set(
    "policy",
    @contracts.TeamPolicy::new(max_retries=1).to_json(),
  )
  let policy_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_sched_policy",
      @contracts.METHOD_TEAM_UPDATE,
      policy_params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let team = match
    @contracts.team_from_json(teams_host_field(teams_host_result(policy_text), "team")) {
    Some(value) => value
    None => fail("malformed policy team")
  }
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let (plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let task = sched_task_by_node(state, team.id, "node_a")
  match transition_task(
    state,
    task.id,
    @contracts.TASK_STATUS_RUNNING,
    summary="retry fixture",
  ) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let now = "2026-12-01T00:30:00Z"
  let original = @contracts.RunRecord::new(
    id="run_01TEST000000000000000000F2",
    task_id=task.id,
    agent_id="agt_retry",
    machine_id="",
    workspace_id=SCHED_TEST_WORKSPACE,
    worktree_id="wt_old",
    environment_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="moon test",
    prompt="",
    idempotency_key="retry/" + team.id + "/1",
    created_at=now,
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id="node_a",
    budget_reservation_id="",
    plan_version=plan.version,
  )
  let failed : @contracts.RunRecord = {
    ..original,
    status: @contracts.RUN_STATUS_FAILED,
    attempt: 1,
    stop_reason: @contracts.STOP_REASON_EXITED,
    started_at: now,
    finished_at: now,
    updated_at: now,
  }
  state.mutex.acquire()
  let ok = state.store.record_run_event(
    state.next_envelope(
      @contracts.EVENT_RUN_FAILED,
      "run/" + failed.id,
      failed.to_json(),
    ),
    failed,
  )
  state.mutex.release()
  match ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed failed run: " + message)
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  let retry = match create_retry_run(state, failed, "owner", true) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(retry.attempt, 2)
  assert_eq(retry.worktree_id, "")
  assert_true(retry.budget_reservation_id != "")
  assert_true(retry.budget_reservation_id != failed.budget_reservation_id)
  assert_true(retry.idempotency_key.contains("/attempt/2"))
  let reservations = sched_reservations(state, team.id)
  assert_eq(reservations.length(), 1)
  assert_eq(reservations[0].run_id, retry.id)
  assert_eq(reservations[0].status, @contracts.BUDGET_RESERVATION_STATUS_RESERVED)
  // A duplicate owner answer returns the same Run.
  let duplicate = match create_retry_run(state, failed, "owner", true) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(duplicate.id, retry.id)
  assert_eq(sched_reservations(state, team.id).length(), 1)
  // attempt 3 is over max_retries=1.
  let beyond = match create_retry_run(state, retry, "owner", true) {
    Ok(_) => ""
    Err(message) => message
  }
  assert_true(beyond.contains("retry limit"))
  // Latest attempt wins: the old failed attempt must not keep the Task failed.
  match transition_run(state, retry.id, @contracts.RUN_STATUS_RUNNING) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match transition_run(state, retry.id, @contracts.RUN_STATUS_VERIFYING) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  match transition_run(
    state,
    retry.id,
    @contracts.RUN_STATUS_SUCCEEDED,
    stop_reason="verified",
  ) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  update_task_rollup_for_run(state, retry.id)
  let task_after = sched_task_by_node(state, team.id, "node_a")
  assert_eq(task_after.status, @contracts.TASK_STATUS_SUCCEEDED)
  assert_eq(task_after.failure_kind, "")
  assert_eq(task_after.dead_lettered, false)
}

///|
async test "unverifiable Run never auto-retries and waits for the owner" {
  let state = host_test_state("/tmp/monexus-host-team-unverifiable-test", false)
    catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(state, auto=true) catch {
    error => fail(error.to_string())
  }
  let nodes = [teams_host_node("node_a", "Task A", builder, [], false)]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let task = sched_task_by_node(state, team.id, "node_a")
  match transition_task(state, task.id, @contracts.TASK_STATUS_RUNNING) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let now = "2026-12-01T00:40:00Z"
  let lost = @contracts.RunRecord::new(
    id="run_01TEST000000000000000000F3",
    task_id=task.id,
    agent_id="agt_lost",
    machine_id="",
    workspace_id=SCHED_TEST_WORKSPACE,
    worktree_id="wt_lost",
    environment_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="moon test",
    prompt="",
    idempotency_key="lost/" + team.id,
    created_at=now,
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id="node_a",
    plan_version=plan.version,
  )
  let terminal : @contracts.RunRecord = {
    ..lost,
    status: @contracts.RUN_STATUS_LOST,
    attempt: 1,
    stop_reason: @contracts.STOP_REASON_UNVERIFIABLE,
    started_at: now,
    finished_at: now,
    updated_at: now,
  }
  state.mutex.acquire()
  let ok = state.store.record_run_event(
    state.next_envelope(
      @contracts.EVENT_RUN_LOST,
      "run/" + terminal.id,
      terminal.to_json(),
    ),
    terminal,
  )
  state.mutex.release()
  match ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed lost run: " + message)
  }
  apply_stop_policy(state, terminal.id, @contracts.STOP_REASON_UNVERIFIABLE, "cannot observe") catch {
    error => fail(error.to_string())
  }
  assert_eq(sched_runs(state, task.id).length(), 1)
  let task_after = sched_task_by_node(state, team.id, "node_a")
  assert_eq(task_after.status, @contracts.TASK_STATUS_WAITING_OWNER)
  assert_eq(task_after.failure_kind, @contracts.FAILURE_KIND_UNVERIFIABLE)
  assert_eq(task_after.dead_lettered, false)
  let pending = sched_pending_decisions(
    state,
    @contracts.DECISION_KIND_RECOVERY,
  )
  assert_eq(pending.length(), 1)
}

///|
/// G0B scenario 3 at scheduler level: an upstream Task that is succeeded with
/// verified evidence must still keep a cross-Bot downstream Task blocked until
/// a Handoff is accepted; accepting it must release the Task in the same turn.
async test "accepted Handoff releases the blocked downstream Task" {
  let state = host_test_state(
    "/tmp/monexus-host-team-handoff-sched-test",
    false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(
    state,
    auto=true,
  ) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_301L) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, reviewer, 9_302L) catch {
    error => fail(error.to_string())
  }
  let nodes = [
    teams_host_node("node_a", "Reproduce", builder, [], false),
    teams_host_node("node_b", "Verify", reviewer, ["node_a"], true),
  ]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (_plan, decision) = teams_host_propose(
    state,
    team.id,
    nodes,
    [@contracts.PlanEdge::new(from_node_id="node_a", to_node_id="node_b")],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let task_a = sched_task_by_node(state, team.id, "node_a")
  let task_b = sched_task_by_node(state, team.id, "node_b")
  assert_true(
    task_a.status == @contracts.TASK_STATUS_READY ||
    task_a.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_eq(task_b.status, @contracts.TASK_STATUS_BLOCKED)
  match transition_task(
    state,
    task_a.id,
    @contracts.TASK_STATUS_RUNNING,
    summary="handoff fixture",
  ) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let run_a = sched_runs(state, task_a.id)[0]
  for status in [
    @contracts.RUN_STATUS_RUNNING,
    @contracts.RUN_STATUS_VERIFYING,
    @contracts.RUN_STATUS_SUCCEEDED,
  ] {
    match transition_run(
      state,
      run_a.id,
      status,
      stop_reason=if status == @contracts.RUN_STATUS_SUCCEEDED {
        "verified"
      } else {
        ""
      },
    ) {
      Ok(_) => ()
      Err(message) => fail(message)
    }
  }
  let now = "2026-12-01T00:50:00Z"
  let evidence = {
    ..@contracts.EvidenceRecord::new(
      id="evd_01TEST000000000000000000H1",
      run_id=run_a.id,
      name="command output",
      kind="command",
      command="moon test",
      started_at=now,
    ),
    exit_code: 0,
    passed: true,
    finished_at: now,
  }
  state.mutex.acquire()
  let recorded = state.append_evidence_event(
    @contracts.EVENT_RUN_EVIDENCE,
    evidence.id,
    evidence.to_json(),
    evidence,
    match state.store.get_run(run_a.id) {
      Ok(Some(value)) => value
      _ => run_a
    },
  )
  state.mutex.release()
  match recorded {
    Ok(_) => ()
    Err(message) => fail("cannot record evidence: " + message)
  }
  update_task_rollup_for_run(state, run_a.id)
  assert_eq(
    sched_task_by_node(state, team.id, "node_a").status,
    @contracts.TASK_STATUS_SUCCEEDED,
  )
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let blocked_after_upstream = sched_task_by_node(state, team.id, "node_b")
  assert_eq(blocked_after_upstream.status, @contracts.TASK_STATUS_BLOCKED)
  let blocked_events = teams_host_events(
    state,
    @contracts.EVENT_TEAM_SCHEDULE_BLOCKED,
  )
  assert_true(blocked_events.length() > 0)
  let latest_blocked = blocked_events[blocked_events.length() - 1]
  assert_true(latest_blocked.payload.stringify().contains("handoff_missing"))
  let handoff = teams_host_handoff_submit(
    state,
    task_a.id,
    blocked_after_upstream.id,
    @contracts.HandoffVerification::new(
      status=@contracts.HANDOFF_VERIFICATION_VERIFIED,
      evidence_ids=[evidence.id],
      commands=["moon test"],
    ),
    "cid_handoff_sched",
    "req_handoff_sched",
  ) catch {
    error => fail(error.to_string())
  }
  let accepted = teams_host_handoff_accept(
    state,
    handoff.id,
    handoff.hash,
    "cid_accept_sched",
  ) catch {
    error => fail(error.to_string())
  }
  ignore(accepted)
  let task_b_after = sched_task_by_node(state, team.id, "node_b")
  assert_true(
    task_b_after.status == @contracts.TASK_STATUS_READY ||
    task_b_after.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_eq(sched_runs(state, task_b_after.id).length(), 1)
  let ready_events = teams_host_events(
    state,
    @contracts.EVENT_TEAM_SCHEDULE_READY,
  )
  assert_true(ready_events.length() >= 2)
  state.store.close()
}

///|
/// S4a: a succeeded Run whose verify Evidence failed is not verified
/// evidence. The downstream Task must stay blocked with `evidence_missing`.
async test "failed verify evidence never releases the downstream Task" {
  let state = host_test_state(
    "/tmp/monexus-host-team-failed-verify-sched-test",
    false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(
    state,
    auto=true,
  ) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_401L) catch {
    error => fail(error.to_string())
  }
  let nodes = [
    {
      ..teams_host_node("node_a", "Reproduce", builder, [], false),
      verify: ["sh -c 'grep -q failure ci.log'"],
    },
    teams_host_node("node_b", "Fix", builder, ["node_a"], false),
  ]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (_, decision) = teams_host_propose(
    state,
    team.id,
    nodes,
    [@contracts.PlanEdge::new(from_node_id="node_a", to_node_id="node_b")],
  ) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let task_a = sched_task_by_node(state, team.id, "node_a")
  assert_true(
    task_a.status == @contracts.TASK_STATUS_READY ||
    task_a.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_eq(task_a.verify.length(), 1)
  assert_eq(task_a.verify[0], "sh -c 'grep -q failure ci.log'")
  match transition_task(
    state,
    task_a.id,
    @contracts.TASK_STATUS_RUNNING,
    summary="failed verify fixture",
  ) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let run_a = sched_runs(state, task_a.id)[0]
  for status in [
    @contracts.RUN_STATUS_RUNNING,
    @contracts.RUN_STATUS_VERIFYING,
    @contracts.RUN_STATUS_SUCCEEDED,
  ] {
    match transition_run(
      state,
      run_a.id,
      status,
      stop_reason=if status == @contracts.RUN_STATUS_SUCCEEDED {
        "verified"
      } else {
        ""
      },
    ) {
      Ok(_) => ()
      Err(message) => fail(message)
    }
  }
  let now = "2026-12-01T01:00:00Z"
  let evidence = {
    ..@contracts.EvidenceRecord::new(
      id="evd_01TEST000000000000000000V1",
      run_id=run_a.id,
      name="failed verify",
      kind="command",
      command="sh -c 'grep -q failure ci.log'",
      started_at=now,
    ),
    exit_code: 1,
    passed: false,
    finished_at: now,
  }
  state.mutex.acquire()
  let recorded = state.append_evidence_event(
    @contracts.EVENT_RUN_EVIDENCE,
    evidence.id,
    evidence.to_json(),
    evidence,
    match state.store.get_run(run_a.id) {
      Ok(Some(value)) => value
      _ => run_a
    },
  )
  state.mutex.release()
  match recorded {
    Ok(_) => ()
    Err(message) => fail("cannot record failed evidence: " + message)
  }
  update_task_rollup_for_run(state, run_a.id)
  let task_a_after = sched_task_by_node(state, team.id, "node_a")
  assert_eq(task_a_after.status, @contracts.TASK_STATUS_SUCCEEDED)
  match team_task_evidence_verified(state, task_a_after) {
    Ok(value) => assert_true(!value)
    Err(message) => fail(message)
  }
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let task_b = sched_task_by_node(state, team.id, "node_b")
  assert_eq(task_b.status, @contracts.TASK_STATUS_BLOCKED)
  assert_eq(sched_runs(state, task_b.id).length(), 0)
  let blocked_events = teams_host_events(
    state,
    @contracts.EVENT_TEAM_SCHEDULE_BLOCKED,
  )
  assert_true(blocked_events.length() > 0)
  let latest = blocked_events[blocked_events.length() - 1]
  assert_true(latest.payload.stringify().contains("evidence_missing"))
  state.store.close()
}

///|
/// Review diffs are shell commands, so a worktree base read from an old or
/// corrupted record must never become another shell token.
test "worktree diff base accepts only safe revisions" {
  assert_true(is_safe_git_revision("e610874b"))
  assert_true(is_safe_git_revision("0123456789abcdef0123456789abcdef01234567"))
  assert_false(is_safe_git_revision(""))
  assert_false(is_safe_git_revision("HEAD; rm -rf /"))
  assert_false(is_safe_git_revision("-c"))
  assert_false(is_safe_git_revision("main"))
  assert_false(is_safe_git_revision("sha256:abc"))
}

///|
/// A Bot normally commits its work before reporting a Handoff. Review must
/// show that committed work, not only uncommitted leftovers from the index.
async test "review diff includes commits made since the worktree base" {
  let dir = @fs.tmpdir(prefix="monexus-review-diff-")
  defer @fs.rmdir(dir, recursive=true)
  let (root, worktree) = wt_git_repo(dir) catch {
    error => fail("cannot create git fixture: " + error.to_string())
  }
  let base = wt_git(worktree, ["rev-parse", "HEAD"]).trim().to_owned()
  @fs.write_file(worktree + "/tracked.txt", "committed\n", permission=0o644) catch {
    error => fail("cannot write tracked file: " + error.to_string())
  }
  let _ = wt_git(worktree, ["add", "tracked.txt"])
  let _ = wt_git(worktree, ["commit", "-m", "run commit"])

  let state = host_test_state(
    "/tmp/monexus-host-team-review-diff-test", false,
  ) catch {
    error => fail(error.to_string())
  }
  let now = "2026-12-01T00:00:00Z"
  let workspace = wt_workspace("wsp_01TEST00000000000000000099", "", root, now)
  wt_seed_workspace(state, workspace) catch {
    error => fail("cannot seed workspace: " + error.to_string())
  }
  let worktree_record = {
    ..wt_worktree(
      "wt_01TEST00000000000000000099",
      workspace.id,
      "",
      "review-diff",
      worktree,
      @contracts.WORKTREE_STATE_READY,
      now,
    ),
    base,
  }
  wt_seed_worktree(state, worktree_record) catch {
    error => fail("cannot seed worktree: " + error.to_string())
  }
  let run = @contracts.RunRecord::new(
    id="run_01TEST00000000000000000099",
    task_id="",
    agent_id="",
    machine_id="",
    workspace_id=workspace.id,
    worktree_id=worktree_record.id,
    mode="command",
    command="",
    prompt="",
    idempotency_key="review-diff-test",
    created_at=now,
  )
  let diff = run_diff_text(state, run)
  assert_true(diff.contains("tracked.txt"))
  assert_true(diff.contains("+committed"))
  assert_false(diff.contains("+base"))
  state.store.close()
}

///|
/// The workspace root bind keeps a worktree's `.git` pointer visible after
/// `--tmpfs /tmp`; without it Git cannot read the main repository metadata.
test "worktree confinement exposes workspace git metadata read-only" {
  let command = worktree_confinement_command(
    "git diff",
    "/tmp/repo-worktree",
    workspace_root="/tmp/repo",
  )
  assert_true(command.contains("--ro-bind-try '/tmp/repo' '/tmp/repo'"))
}

///|
/// Per-node caps bound one Run; they must not be subtracted from the Team
/// budget as if every node shared the tightest cap. Two independent 600s
/// nodes must both fit under a 4,000s Team budget.
test "node caps do not consume the team budget for parallel Runs" {
  let team_budget = @contracts.BudgetPolicy::new(
    wall_ms=4_000_000L,
    model_tokens=0L,
    cost_micros=0L,
  )
  let node_budget = @contracts.BudgetPolicy::new(
    wall_ms=600_000L,
    model_tokens=0L,
    cost_micros=0L,
  )
  let first = team_run_reservation(
    team_budget,
    node_budget,
    node_budget,
    @contracts.BudgetUsage::new(),
    @contracts.BudgetUsage::new(),
  )
  assert_eq(first.wall_ms, 600_000L)
  let second = team_run_reservation(
    team_budget,
    node_budget,
    node_budget,
    @contracts.BudgetUsage::new(wall_ms=600_000L),
    @contracts.BudgetUsage::new(),
  )
  assert_eq(second.wall_ms, 600_000L)
  // The Team cap still limits the third parallel reservation.
  let third = team_run_reservation(
    {
      ..team_budget,
      wall_ms: 1_300_000L,
    },
    node_budget,
    node_budget,
    @contracts.BudgetUsage::new(wall_ms=1_200_000L),
    @contracts.BudgetUsage::new(),
  )
  assert_eq(third.wall_ms, 100_000L)
}

///|
/// A Team may be approved before its execution workspace is attached. The
/// update that attaches the workspace must wake the scheduler; otherwise the
/// approved Tasks stay blocked until an unrelated event triggers a pass.
async test "attaching a workspace wakes blocked Team Tasks" {
  let state = host_test_state(
    "/tmp/monexus-host-team-workspace-wake-test",
    false,
  ) catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(
    state,
    auto=true,
  ) catch {
    error => fail(error.to_string())
  }
  let _ = sched_seed_agent(state, builder, 9_401L) catch {
    error => fail(error.to_string())
  }
  let nodes = [teams_host_node("node_a", "Task A", builder, [], false)]
  let team = teams_host_create_team(
    state,
    project_id,
    lead,
    [lead, builder, reviewer],
  ) catch {
    error => fail(error.to_string())
  }
  let (_plan, decision) = teams_host_propose(state, team.id, nodes, []) catch {
    error => fail(error.to_string())
  }
  let _ = teams_host_respond(state, decision.id, "approve") catch {
    error => fail(error.to_string())
  }
  match schedule_team_tasks_locked(state) {
    Ok(_) => ()
    Err(message) => fail(message)
  }
  let task = sched_task_by_node(state, team.id, "node_a")
  assert_eq(task.status, @contracts.TASK_STATUS_PLANNED)
  assert_eq(sched_runs(state, task.id).length(), 0)
  let _workspace = sched_seed_workspace(state, "") catch {
    error => fail(error.to_string())
  }
  let _team = sched_attach_workspace(state, team, SCHED_TEST_WORKSPACE) catch {
    error => fail(error.to_string())
  }
  let task_after = sched_task_by_node(state, team.id, "node_a")
  assert_true(
    task_after.status == @contracts.TASK_STATUS_READY ||
    task_after.status == @contracts.TASK_STATUS_RUNNING,
  )
  assert_eq(sched_runs(state, task_after.id).length(), 1)
  state.store.close()
}

