///|
/// S3 Evidence gate: a Team Task with no verify[] commands never settles
/// itself. It writes a failed synthetic Evidence row, waits for the owner and
/// only offers waive/fail (no silent success, no unbounded retry).

async test "Team Task without verify commands waits for an owner waiver" {
  let state = host_test_state("/tmp/monexus-host-team-evidence-gate-test", false)
    catch {
    error => fail(error.to_string())
  }
  let (project_id, lead, builder, reviewer) = teams_host_seed_org(
    state,
    auto=true,
    verify=["moon check"],
  ) catch {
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
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let materialized = teams_host_task_for_node(tasks, "node_a")
  // A materialized Team Task inherits the project's verify commands.
  assert_eq(materialized.verify.length(), 1)
  assert_eq(materialized.verify[0], "moon check")
  // A project that declares nothing leaves the Task gate-less; that case must
  // still require an explicit owner answer.
  let cleared : @contracts.TaskRecord = {
    ..materialized,
    verify: [],
    status: @contracts.TASK_STATUS_RUNNING,
    updated_at: "2026-12-01T00:30:00Z",
  }
  state.mutex.acquire()
  let cleared_ok = state.append_task_event(
    @contracts.EVENT_TASK_STATUS_CHANGED,
    "task/" + cleared.id,
    cleared.to_json(),
    cleared,
  )
  state.mutex.release()
  match cleared_ok {
    Ok(_) => ()
    Err(message) => fail("cannot clear verify: " + message)
  }
  let base = @contracts.RunRecord::new(
    id="run_01TEST00000000000000000003",
    task_id=cleared.id,
    agent_id="",
    machine_id="",
    workspace_id="",
    worktree_id="wt_01TEST00000000000000000000",
    mode=@contracts.RUN_MODE_COMMAND,
    command="true",
    prompt="",
    idempotency_key="evidence-gate/" + team.id,
    created_at="2026-12-01T00:30:00Z",
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id="node_a",
    plan_version=plan.version,
  )
  let running : @contracts.RunRecord = {
    ..base,
    status: @contracts.RUN_STATUS_RUNNING,
    started_at: "2026-12-01T00:30:00Z",
  }
  state.mutex.acquire()
  let run_ok = state.append_run_event(
    @contracts.EVENT_RUN_STARTED,
    "run/" + running.id,
    running.to_json(),
    running,
  )
  state.mutex.release()
  match run_ok {
    Ok(_) => ()
    Err(message) => fail("cannot seed running Run: " + message)
  }
  run_verification(state, running.id, "/tmp/monexus-evidence-gate")
  let run_after = match state.store.get_run(running.id) {
    Ok(Some(value)) => value
    _ => fail("Run disappeared after the evidence gate")
  }
  assert_eq(run_after.status, @contracts.RUN_STATUS_WAITING_APPROVAL)
  assert_eq(run_after.stop_reason, "verify_missing")
  let evidence = match state.store.list_evidence(running.id) {
    Ok(value) => value
    Err(message) => fail(message)
  }
  assert_eq(evidence.length(), 1)
  assert_eq(evidence[0].kind, "manual")
  assert_eq(evidence[0].passed, false)
  let task_after = match state.store.get_task(cleared.id) {
    Ok(Some(value)) => value
    _ => fail("Task disappeared after the evidence gate")
  }
  assert_eq(task_after.status, @contracts.TASK_STATUS_WAITING_APPROVAL)
  let decisions = match state.store.list_decisions("pending", "") {
    Ok(value) => value
    Err(message) => fail(message)
  }
  let verify_decisions = decisions.filter(fn(item) {
    item.kind == @contracts.DECISION_KIND_VERIFY &&
    item.run_id == running.id
  })
  assert_eq(verify_decisions.length(), 1)
  let gate = verify_decisions[0]
  assert_eq(gate.options.length(), 2)
  let mut has_waive = false
  let mut has_fail = false
  for option in gate.options {
    if option.option_id == @contracts.DECISION_OPTION_WAIVE {
      has_waive = true
    }
    if option.option_id == @contracts.DECISION_OPTION_FAIL {
      has_fail = true
    }
    assert_true(option.option_id != @contracts.DECISION_OPTION_RETRY)
  }
  assert_true(has_waive)
  assert_true(has_fail)
  // Even if a client asks for retry, a gate-less Team Task cannot re-run it.
  let params : Map[String, @json.Json] = Map([])
  params.set("client_request_id", @contracts.json_string("cid_evidence_retry"))
  params.set("decision_id", @contracts.json_string(gate.id))
  params.set(
    "option_id",
    @contracts.json_string(@contracts.DECISION_OPTION_RETRY),
  )
  params.set("answered_by", @contracts.json_string("owner"))
  let retry_text = teams_host_call(
    state,
    @contracts.RpcRequest::new(
      "req_evidence_retry",
      @contracts.METHOD_DECISION_RESPOND,
      params,
    ),
  ) catch {
    error => fail(error.to_string())
  }
  let retry_error = teams_host_error(retry_text)
  assert_true(retry_error.message.contains("cannot retry verification"))
  state.store.close()
}

///|
/// Retrying a failed verification must settle the Run *and* roll the Team Task
/// up to succeeded; otherwise the Task stays runnable and downstream DAG nodes
/// remain blocked even though the retry passed.
async test "verify retry rolls the Team Task up and releases the scheduler" {
  if !bwrap_available() {
    println("verify retry e2e skipped: bwrap is not available")
    return
  }
  let dir = @fs.tmpdir(prefix="monexus-team-verify-retry-")
  defer @fs.rmdir(dir, recursive=true)
  let workspace_root = dir + "/workspace"
  @fs.mkdir(workspace_root, permission=0o700, recursive=true, allow_exist=true) catch {
    _ => fail("cannot create the retry workspace")
  }
  @async.with_task_group(async fn(group) {
    let state = host_test_state(dir + "/state", false) catch {
      error => fail(error.to_string())
    }
    state.group.val = Some(group)
    let (project_id, lead, builder, reviewer) = teams_host_seed_org(
      state,
      auto=true,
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
    let now = "2026-12-01T03:00:00Z"
    let workspace : @contracts.WorkspaceRecord = {
      id: @contracts.new_id("wsp", 9_200L),
      machine_id: "",
      kind: @contracts.WORKSPACE_KIND_LOCAL,
      root: workspace_root,
      name: "retry-workspace",
      git_root: "",
      is_git: false,
      state: @contracts.WORKSPACE_STATE_AVAILABLE,
      created_at: now,
      updated_at: now,
    }
    state.mutex.acquire()
    let workspace_ok = state.append_workspace_event(
      @contracts.EVENT_WORKSPACE_OPENED,
      "workspace/" + workspace.id,
      @contracts.workspace_event_payload(workspace),
      Some(workspace),
      None,
    )
    state.mutex.release()
    match workspace_ok {
      Ok(_) => ()
      Err(message) => fail("cannot seed workspace: " + message)
    }
    let task = @contracts.TaskRecord::new(
      id=@contracts.new_id("tsk", 9_201L),
      title="Retry verification task",
      goal="prove retry settles the Team Task",
      parent_id="",
      project_id~,
      agent_id="",
      workspace_id=workspace.id,
      verify=["sh -c 'test -f pass.txt'"],
      created_at=now,
      status=@contracts.TASK_STATUS_RUNNING,
      team_id=team.id,
      assignee_bot_id=builder,
      acceptance=["pass.txt exists"],
      evidence_required=["verify output"],
    )
    state.mutex.acquire()
    let task_ok = state.append_task_event(
      @contracts.EVENT_TASK_CREATED,
      task.id,
      task.to_json(),
      task,
    )
    state.mutex.release()
    match task_ok {
      Ok(_) => ()
      Err(message) => fail("cannot seed Task: " + message)
    }
    let base = @contracts.RunRecord::new(
      id=@contracts.new_id("run", 9_202L),
      task_id=task.id,
      agent_id="",
      machine_id="",
      workspace_id=workspace.id,
      worktree_id="",
      mode=@contracts.RUN_MODE_COMMAND,
      command="true",
      prompt="",
      idempotency_key="verify-retry/" + team.id,
      created_at=now,
      team_id=team.id,
    )
    let running : @contracts.RunRecord = {
      ..base,
      status: @contracts.RUN_STATUS_RUNNING,
      started_at: now,
    }
    state.mutex.acquire()
    let run_ok = state.append_run_event(
      @contracts.EVENT_RUN_STARTED,
      "run/" + running.id,
      running.to_json(),
      running,
    )
    state.mutex.release()
    match run_ok {
      Ok(_) => ()
      Err(message) => fail("cannot seed Run: " + message)
    }
    run_verification(state, running.id, workspace_root)
    let first = match state.store.get_run(running.id) {
      Ok(Some(value)) => value
      _ => fail("Run disappeared after the first verify")
    }
    assert_eq(first.status, @contracts.RUN_STATUS_WAITING_APPROVAL)
    let decisions = match state.store.list_decisions("pending", "") {
      Ok(value) => value
      Err(message) => fail(message)
    }
    let gates = decisions.filter(fn(item) {
      item.kind == @contracts.DECISION_KIND_VERIFY &&
      item.run_id == running.id
    })
    assert_eq(gates.length(), 1)
    let mut retry_option = false
    for option in gates[0].options {
      if option.option_id == @contracts.DECISION_OPTION_RETRY {
        retry_option = true
      }
    }
    assert_true(retry_option)
    @fs.write_file(
      workspace_root + "/pass.txt",
      "ready\n",
      permission=0o600,
    ) catch {
      _ => fail("cannot write pass.txt")
    }
    let _ = teams_host_respond(state, gates[0].id, "retry") catch {
      error => fail(error.to_string())
    }
    let mut settled = false
    for _ in 0..<100 {
      let current = match state.store.get_run(running.id) {
        Ok(Some(value)) => value
        _ => fail("Run disappeared during verify retry")
      }
      if current.status == @contracts.RUN_STATUS_SUCCEEDED {
        settled = true
        break
      }
      @async.sleep(50)
    }
    assert_true(settled)
    let task_after = match state.store.get_task(task.id) {
      Ok(Some(value)) => value
      _ => fail("Task disappeared after the verify retry")
    }
    assert_eq(task_after.status, @contracts.TASK_STATUS_SUCCEEDED)
    state.store.close()
  })
}
