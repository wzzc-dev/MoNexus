///|
/// Deterministic Team Lite scheduler (ADR-0021 §2). It only schedules Tasks
/// from the current approved Plan version, never invents a second queue, and
/// writes Run + reservation + Task state in one store transaction.

const SCHEDULE_BLOCK_DEPENDENCY : String = "dependency_not_ready"

const SCHEDULE_BLOCK_EVIDENCE : String = "evidence_missing"

const SCHEDULE_BLOCK_HANDOFF : String = "handoff_missing"

const SCHEDULE_BLOCK_HANDOFF_QUESTION : String = "handoff_open_question"

const SCHEDULE_BLOCK_BUDGET : String = "budget_unavailable"

const SCHEDULE_BLOCK_BUDGET_EXHAUSTED : String = "budget_exhausted"

const SCHEDULE_BLOCK_CAPACITY : String = "capacity_unavailable"

const SCHEDULE_BLOCK_DECISION : String = "decision_blocking"

///|
fn team_task_evidence_verified(
  state : HostState,
  task : @contracts.TaskRecord,
) -> Result[Bool, String] {
  let runs = match state.store.list_runs(task.id, "") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let mut latest : @contracts.RunRecord? = None
  for run in runs {
    match latest {
      Some(current) =>
        if run.attempt > current.attempt ||
          (run.attempt == current.attempt &&
            run.created_at > current.created_at) {
          latest = Some(run)
        }
      None => latest = Some(run)
    }
  }
  let run = match latest {
    Some(value) => value
    None => return Ok(false)
  }
  if run.status != @contracts.RUN_STATUS_SUCCEEDED {
    return Ok(false)
  }
  if task.evidence_required.is_empty() {
    return Ok(true)
  }
  let evidence = match state.store.list_evidence(run.id) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if evidence.is_empty() {
    return Ok(false)
  }
  for item in evidence {
    if !item.passed && !item.waived {
      return Ok(false)
    }
  }
  Ok(true)
}

///|
fn team_pending_blocking_decision(
  state : HostState,
  team_id : String,
  plan_id : String,
  node_id : String,
) -> Result[Bool, String] {
  let decisions = match state.store.list_decisions("", "") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  for decision in decisions {
    if decision.status != @contracts.DECISION_STATUS_PENDING {
      continue
    }
    if decision.team_id != team_id || decision.plan_id != plan_id {
      continue
    }
    if decision.plan_node_id != "" && decision.plan_node_id != node_id {
      continue
    }
    if decision.kind == @contracts.DECISION_KIND_BUDGET ||
      decision.kind == @contracts.DECISION_KIND_REVIEW ||
      decision.kind == @contracts.DECISION_KIND_APPROVAL ||
      decision.kind == @contracts.DECISION_KIND_MERGE_CONFLICT {
      return Ok(true)
    }
  }
  Ok(false)
}

///|
fn team_pending_budget_decision(
  state : HostState,
  team_id : String,
  plan_id : String,
  node_id : String,
) -> Result[Bool, String] {
  let decisions = match state.store.list_decisions("", "") {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  for decision in decisions {
    if decision.status == @contracts.DECISION_STATUS_PENDING &&
      decision.kind == @contracts.DECISION_KIND_BUDGET &&
      decision.team_id == team_id &&
      decision.plan_id == plan_id &&
      decision.plan_node_id == node_id {
      return Ok(true)
    }
  }
  Ok(false)
}

///|
fn team_handoff_satisfied(
  state : HostState,
  task : @contracts.TaskRecord,
  upstream : @contracts.TaskRecord,
) -> Result[Bool, String] {
  if upstream.assignee_bot_id == task.assignee_bot_id {
    return Ok(true)
  }
  let handoffs = match state.store.list_handoffs_for_task(task.id) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  for handoff in handoffs {
    if handoff.to_task_id == task.id &&
      handoff.from_task_id == upstream.id &&
      handoff.status == @contracts.HANDOFF_STATUS_ACCEPTED {
      for question in handoff.open_questions {
        if question.blocking {
          return Ok(false)
        }
      }
      return Ok(true)
    }
  }
  Ok(false)
}

///|
fn team_active_agent(
  state : HostState,
  bot_id : String,
) -> Result[@contracts.AgentRecord?, String] {
  let agents = match state.store.list_agents(bot_id) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  for agent in agents {
    if agent.state == @contracts.AGENT_LIFECYCLE_ACTIVE &&
      agent.runtime_binding.launch_kind == @contracts.RUNTIME_LAUNCH_ACP &&
      agent.runtime_binding.command != "" {
      return Ok(Some(agent))
    }
  }
  Ok(None)
}

///|
/// S4c closes the A1 boundary for Team execution: local and paired runtime
/// machines are executable, while SSH stays fail-closed until a remote Team
/// transport and confinement path exist. This checks only the machine record;
/// a runtime record without a live channel still fails at execution time.
fn machine_id_is_team_executable_locked(
  state : HostState,
  machine_id : String,
) -> Bool {
  if machine_id == "" {
    return true
  }
  match state.store.get_machine(machine_id) {
    Ok(Some(record)) =>
      record.kind == @contracts.MACHINE_KIND_LOCAL ||
      record.kind == @contracts.MACHINE_KIND_RUNTIME
    _ => false
  }
}

///|
fn team_schedule_blocked_event(
  state : HostState,
  team : @contracts.TeamRecord,
  plan : @contracts.PlanRecord,
  task : @contracts.TaskRecord,
  reason : String,
  detail : String,
) -> Unit {
  let key = task.id
  let current = state.schedule_blocked.get(key)
  let combined = reason + ":" + detail
  match current {
    Some(value) =>
      if value == combined {
        return
      }
    None => ()
  }
  state.schedule_blocked.set(key, combined)
  let event = state.next_envelope(
    @contracts.EVENT_TEAM_SCHEDULE_BLOCKED,
    "task/" + task.id,
    @contracts.json_object([
      ("team_id", @contracts.json_string(team.id)),
      ("plan_id", @contracts.json_string(plan.id)),
      ("plan_version", @contracts.json_int(plan.version)),
      ("node_id", @contracts.json_string(task.plan_node_id)),
      ("task_id", @contracts.json_string(task.id)),
      ("reason", @contracts.json_string(reason)),
      ("detail", @contracts.json_string(@contracts.redact_secrets(detail))),
    ]),
  )
  match state.store.append_event(event) {
    Ok(_) => state.publish(event)
    Err(message) =>
      println("monexus-host: cannot persist team.schedule.blocked: " + message)
  }
  // ADR-0021 §2.1: a Task that cannot become ready stays blocked rather than
  // silently remaining planned. The blocked Task is reconsidered on the next
  // scheduler pass once its dependency, Handoff or budget changes.
  if task.status == @contracts.TASK_STATUS_PLANNED {
    let timestamp = @contracts.format_rfc3339(@async.now())
    let updated = {
      ..task,
      status: @contracts.TASK_STATUS_BLOCKED,
      result_summary: "scheduler blocked: " + reason + " (" + detail + ")",
      updated_at: timestamp,
    }
    let task_event = state.next_envelope(
      @contracts.EVENT_TASK_STATUS_CHANGED,
      "task/" + task.id,
      updated.to_json(),
    )
    match state.store.record_task_event(task_event, updated) {
      Ok(_) => state.publish(task_event)
      Err(message) =>
        println("monexus-host: cannot mark Team Task blocked: " + message)
    }
  }
}

///|
fn team_budget_decision(
  state : HostState,
  team : @contracts.TeamRecord,
  plan : @contracts.PlanRecord,
  task : @contracts.TaskRecord,
  detail : String,
) -> Result[Unit, String] {
  match team_pending_budget_decision(state, team.id, plan.id, task.plan_node_id) {
    Ok(true) => return Ok(())
    Ok(false) => ()
    Err(message) => return Err(message)
  }
  let now = @async.now()
  let decision = @contracts.DecisionRecord::new(
    id=@contracts.new_id("dec", now),
    kind=@contracts.DECISION_KIND_BUDGET,
    title="Budget hard stop: " + task.title,
    detail=detail + "\nTask: " + task.id + "\nNode: " + task.plan_node_id,
    session_id="",
    agent_id="",
    options=[
      @contracts.DecisionOption::new(
        option_id=@contracts.DECISION_OPTION_TOP_UP,
        name="Top up budget",
        kind="allow_once",
      ),
      @contracts.DecisionOption::new(
        option_id=@contracts.DECISION_OPTION_CANCEL,
        name="Cancel this Task",
        kind="reject_once",
      ),
    ],
    created_at=@contracts.format_rfc3339(now),
  ).with_team_scope(
    team_id=team.id,
    plan_id=plan.id,
    plan_hash=plan.hash,
    plan_version=plan.version,
    plan_node_id=task.plan_node_id,
  )
  let event = state.next_envelope(
    @contracts.EVENT_DECISION_REQUESTED,
    decision.id,
    @contracts.decision_payload(decision),
  )
  match state.store.record_decision_event(event, decision) {
    Ok(_) => {
      state.publish(event)
      Ok(())
    }
    Err(message) => Err(message)
  }
}

///|
fn team_budget_events(
  state : HostState,
  team : @contracts.TeamRecord,
  plan : @contracts.PlanRecord,
  task : @contracts.TaskRecord,
  reservations : Array[@contracts.BudgetReservation],
) -> Result[Unit, String] {
  let (reserved, spent) = budget_usage_totals(reservations)
  let threshold = team_budget_threshold(team.budget, reserved, spent)
  if threshold >= 80 {
    let warn_key = team.id + ":" + plan.id + ":" +
      plan.version.to_string() + ":" + threshold.to_string()
    match state.budget_warned.get(warn_key) {
      Some(_) => ()
      None => {
        if threshold >= 100 {
          let event = state.next_envelope(
            @contracts.EVENT_BUDGET_EXCEEDED,
            "team/" + team.id,
            @contracts.json_object([
              ("team_id", @contracts.json_string(team.id)),
              ("plan_id", @contracts.json_string(plan.id)),
              ("plan_version", @contracts.json_int(plan.version)),
              ("task_id", @contracts.json_string(task.id)),
              ("reserved", reserved.to_json()),
              ("spent", spent.to_json()),
            ]),
          )
          match state.store.append_event(event) {
            Ok(_) => state.publish(event)
            Err(message) => return Err(message)
          }
        } else {
          let event = state.next_envelope(
            @contracts.EVENT_BUDGET_WARNING,
            "team/" + team.id,
            @contracts.json_object([
              ("team_id", @contracts.json_string(team.id)),
              ("plan_id", @contracts.json_string(plan.id)),
              ("plan_version", @contracts.json_int(plan.version)),
              ("threshold", @contracts.json_int(80)),
              ("reserved", reserved.to_json()),
              ("spent", spent.to_json()),
            ]),
          )
          match state.store.append_event(event) {
            Ok(_) => state.publish(event)
            Err(message) => return Err(message)
          }
        }
        state.budget_warned.set(warn_key, true)
      }
    }
  }
  Ok(())
}

///|
fn team_task_order(
  left : @contracts.TaskRecord,
  right : @contracts.TaskRecord,
) -> Int32 {
  let by_time = left.created_at.compare(right.created_at)
  if by_time != 0 {
    by_time
  } else {
    left.id.compare(right.id)
  }
}

///|
fn team_schedule_one(
  state : HostState,
  team : @contracts.TeamRecord,
  plan : @contracts.PlanRecord,
  task : @contracts.TaskRecord,
  all_tasks : Array[@contracts.TaskRecord],
) -> Result[Bool, String] {
  if task.plan_id != plan.id || task.plan_version != plan.version ||
    (task.status != @contracts.TASK_STATUS_PLANNED &&
      task.status != @contracts.TASK_STATUS_BLOCKED) {
    return Ok(false)
  }
  // Dependencies and evidence.
  for dependency_id in task.depends_on {
    let mut upstream : @contracts.TaskRecord? = None
    for candidate in all_tasks {
      if candidate.id == dependency_id {
        upstream = Some(candidate)
      }
    }
    let dep = match upstream {
      Some(value) => value
      None => {
        team_schedule_blocked_event(
          state,
          team,
          plan,
          task,
          SCHEDULE_BLOCK_DEPENDENCY,
          "dependency Task not found: " + dependency_id,
        )
        return Ok(false)
      }
    }
    if dep.status != @contracts.TASK_STATUS_SUCCEEDED {
      team_schedule_blocked_event(
        state,
        team,
        plan,
        task,
        SCHEDULE_BLOCK_DEPENDENCY,
        "upstream Task is " + dep.status + ": " + dep.id,
      )
      return Ok(false)
    }
    match team_task_evidence_verified(state, dep) {
      Ok(true) => ()
      Ok(false) => {
        team_schedule_blocked_event(
          state,
          team,
          plan,
          task,
          SCHEDULE_BLOCK_EVIDENCE,
          "upstream Run has no verified/waived evidence: " + dep.id,
        )
        return Ok(false)
      }
      Err(message) => return Err(message)
    }
    match team_handoff_satisfied(state, task, dep) {
      Ok(true) => ()
      Ok(false) => {
        let handoffs = match state.store.list_handoffs_for_task(task.id) {
          Ok(value) => value
          Err(_) => []
        }
        let mut blocking_question = false
        for handoff in handoffs {
          if handoff.to_task_id == task.id &&
            handoff.from_task_id == dep.id &&
            handoff.status == @contracts.HANDOFF_STATUS_ACCEPTED {
            for question in handoff.open_questions {
              if question.blocking {
                blocking_question = true
              }
            }
          }
        }
        team_schedule_blocked_event(
          state,
          team,
          plan,
          task,
          if blocking_question {
            SCHEDULE_BLOCK_HANDOFF_QUESTION
          } else {
            SCHEDULE_BLOCK_HANDOFF
          },
          "cross-Bot dependency needs an accepted Handoff: " + dep.id,
        )
        return Ok(false)
      }
      Err(message) => return Err(message)
    }
  }
  match team_pending_blocking_decision(state, team.id, plan.id, task.plan_node_id) {
    Ok(true) => {
      team_schedule_blocked_event(
        state,
        team,
        plan,
        task,
        SCHEDULE_BLOCK_DECISION,
        "a budget/review/approval Decision is pending",
      )
      return Ok(false)
    }
    Ok(false) => ()
    Err(message) => return Err(message)
  }
  // One Bot one active Task. Planned/blocked Tasks are candidates, not work
  // in flight; only ready/running/waiting Tasks owned by another Task count.
  let active_for_bot = match
    state.store.count_active_bot_tasks_excluding(
      task.assignee_bot_id,
      task.id,
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if active_for_bot >= 1 {
    team_schedule_blocked_event(
      state,
      team,
      plan,
      task,
      SCHEDULE_BLOCK_CAPACITY,
      "assignee Bot already has an active Task",
    )
    return Ok(false)
  }
  let agent = match team_active_agent(state, task.assignee_bot_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      team_schedule_blocked_event(
        state,
        team,
        plan,
        task,
        SCHEDULE_BLOCK_CAPACITY,
        "assignee Bot has no active ACP Agent",
      )
      return Ok(false)
    }
    Err(message) => return Err(message)
  }
  if team.workspace_id == "" {
    team_schedule_blocked_event(
      state,
      team,
      plan,
      task,
      SCHEDULE_BLOCK_CAPACITY,
      "Team has no execution workspace",
    )
    return Ok(false)
  }
  let workspace = match state.store.get_workspace(team.workspace_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      team_schedule_blocked_event(
        state,
        team,
        plan,
        task,
        SCHEDULE_BLOCK_CAPACITY,
        "Team workspace no longer exists",
      )
      return Ok(false)
    }
    Err(message) => return Err(message)
  }
  if !machine_available(state, workspace.machine_id) {
    team_schedule_blocked_event(
      state,
      team,
      plan,
      task,
      SCHEDULE_BLOCK_CAPACITY,
      "workspace machine is unavailable",
    )
    return Ok(false)
  }
  if !machine_id_is_team_executable_locked(state, workspace.machine_id) {
    team_schedule_blocked_event(
      state,
      team,
      plan,
      task,
      SCHEDULE_BLOCK_CAPACITY,
      "remote Team execution over SSH is not supported in S3",
    )
    return Ok(false)
  }
  let team_active_runs = match state.store.count_active_team_runs(team.id) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if team_active_runs >= team.policy.max_workers {
    team_schedule_blocked_event(
      state,
      team,
      plan,
      task,
      SCHEDULE_BLOCK_CAPACITY,
      "Team worker limit reached",
    )
    return Ok(false)
  }
  // Budget: reserve before any Run exists.
  let reservations = match state.store.list_team_budget_reservations(team.id) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  match state.budget_halted.get(team.id) {
    Some(true) => {
      team_schedule_blocked_event(
        state,
        team,
        plan,
        task,
        SCHEDULE_BLOCK_BUDGET_EXHAUSTED,
        "Team budget is halted until an owner top-up",
      )
      match team_budget_decision(
        state,
        team,
        plan,
        task,
        "The Team budget is halted after an exceeded reservation.",
      ) {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
      return Ok(false)
    }
    _ => ()
  }
  match team_budget_events(state, team, plan, task, reservations) {
    Ok(_) => ()
    Err(message) => return Err(message)
  }
  let (reserved, spent) = budget_usage_totals(reservations)
  let threshold = team_budget_threshold(team.budget, reserved, spent)
  if threshold >= 100 {
    team_schedule_blocked_event(
      state,
      team,
      plan,
      task,
      SCHEDULE_BLOCK_BUDGET_EXHAUSTED,
      "Team budget is exhausted",
    )
    match team_budget_decision(
      state,
      team,
      plan,
      task,
      "The Team budget reached 100%; no new Run may start.",
    ) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
    return Ok(false)
  }
  let node_budget = team_plan_node_budget(plan, task.plan_node_id)
  let reserve = team_run_reservation(
    team.budget,
    node_budget,
    task.budget,
    reserved,
    spent,
  )
  if !team_reservation_is_executable(team.budget, reserve) {
    team_schedule_blocked_event(
      state,
      team,
      plan,
      task,
      SCHEDULE_BLOCK_BUDGET,
      "remaining budget is below the executable floor",
    )
    match team_budget_decision(
      state,
      team,
      plan,
      task,
      "Remaining budget is below the executable floor; top up or cancel.",
    ) {
      Ok(_) => ()
      Err(message) => return Err(message)
    }
    return Ok(false)
  }
  // No second execution for the same stable key.
  let key = team_execution_key(
    team.id,
    plan.id,
    plan.version,
    task.plan_node_id,
    1,
  )
  match state.store.find_run_by_idempotency(key) {
    Ok(Some(_)) => return Ok(false)
    Ok(None) => ()
    Err(message) => return Err(message)
  }
  match state.store.get_budget_reservation_by_stable_key(key) {
    Ok(Some(_)) => return Ok(false)
    Ok(None) => ()
    Err(message) => return Err(message)
  }
  let now = @async.now()
  let timestamp = @contracts.format_rfc3339(now)
  let run_id = @contracts.new_id("run", now)
  let reservation = @contracts.BudgetReservation::new(
    id=@contracts.new_id("brs", now),
    team_id=team.id,
    plan_id=plan.id,
    plan_version=plan.version,
    plan_node_id=task.plan_node_id,
    task_id=task.id,
    run_id~,
    stable_key=key,
    reserved=reserve,
    created_at=timestamp,
  )
  let run = @contracts.RunRecord::new(
    id=run_id,
    task_id=task.id,
    agent_id=agent.id,
    machine_id=workspace.machine_id,
    workspace_id=workspace.id,
    worktree_id="",
    environment_id="",
    mode=@contracts.RUN_MODE_AGENT,
    command="",
    prompt=task.goal + "\n\nAcceptance:\n" +
      task.acceptance.join("\n"),
    agent_command=agent.runtime_binding.command,
    agent_args=agent.runtime_binding.args,
    agent_env=Map([]),
    idempotency_key=key,
    created_at=timestamp,
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id=task.plan_node_id,
    budget_reservation_id=reservation.id,
    plan_version=plan.version,
  )
  let updated_task = {
    ..task,
    status: @contracts.TASK_STATUS_READY,
    agent_id: agent.id,
    workspace_id: workspace.id,
    budget_reserved: task.budget_reserved.add(reserve),
    updated_at: timestamp,
  }
  let task_event = state.next_envelope(
    @contracts.EVENT_TASK_STATUS_CHANGED,
    "task/" + task.id,
    updated_task.to_json(),
  )
  let budget_event = state.next_envelope(
    @contracts.EVENT_BUDGET_RESERVED,
    "budget/" + reservation.id,
    reservation.to_json(),
  )
  let run_event = state.next_envelope(
    @contracts.EVENT_RUN_QUEUED,
    "run/" + run.id,
    run.to_json(),
  )
  let ready_event = state.next_envelope(
    @contracts.EVENT_TEAM_SCHEDULE_READY,
    "task/" + task.id,
    @contracts.json_object([
      ("team_id", @contracts.json_string(team.id)),
      ("plan_id", @contracts.json_string(plan.id)),
      ("plan_version", @contracts.json_int(plan.version)),
      ("node_id", @contracts.json_string(task.plan_node_id)),
      ("task_id", @contracts.json_string(task.id)),
      ("run_id", @contracts.json_string(run.id)),
      ("reservation_id", @contracts.json_string(reservation.id)),
    ]),
  )
  let events = [task_event, budget_event, run_event, ready_event]
  match
    state.store.record_team_run_transaction(
      events,
      updated_task,
      reservation,
      run,
    ) {
    Ok(_) => {
      for event in events {
        state.publish(event)
      }
      state.schedule_blocked.remove(task.id)
      Ok(true)
    }
    Err(message) => Err(message)
  }
}

///|
fn team_plan_node_budget(
  plan : @contracts.PlanRecord,
  node_id : String,
) -> @contracts.BudgetPolicy {
  for node in plan.nodes {
    if node.node_id == node_id {
      return node.budget
    }
  }
  @contracts.BudgetPolicy::new(
    wall_ms=0L,
    model_tokens=0L,
    cost_micros=0L,
  )
}

///|
async fn schedule_team_tasks(state : HostState) -> Unit {
  state.mutex.acquire()
  if state.team_scheduling.val {
    state.mutex.release()
    return
  }
  state.team_scheduling.val = true
  state.mutex.release()
  let outcome = schedule_team_tasks_locked(state) catch {
    error => Err(error.to_string())
  }
  match outcome {
    Ok(_) => ()
    Err(message) =>
      println("monexus-host: team scheduler failed: " + message)
  }
  state.mutex.acquire()
  state.team_scheduling.val = false
  state.mutex.release()
}

///|
async fn schedule_team_tasks_locked(state : HostState) -> Result[Unit, String] {
  state.mutex.acquire()
  let teams = match state.store.list_teams("") {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      return Err(message)
    }
  }
  state.mutex.release()
  for team in teams {
    if team.status != @contracts.TEAM_STATUS_ACTIVE ||
      team.workspace_id == "" {
      continue
    }
    state.mutex.acquire()
    let plan = match state.store.get_latest_approved_plan(team.id) {
      Ok(Some(value)) => value
      Ok(None) => {
        state.mutex.release()
        continue
      }
      Err(message) => {
        state.mutex.release()
        return Err(message)
      }
    }
    let tasks = match state.store.list_team_tasks(team.id) {
      Ok(value) => value
      Err(message) => {
        state.mutex.release()
        return Err(message)
      }
    }
    let candidates : Array[@contracts.TaskRecord] = []
    for task in tasks {
      if task.plan_id == plan.id &&
        task.plan_version == plan.version &&
        (task.status == @contracts.TASK_STATUS_PLANNED ||
          task.status == @contracts.TASK_STATUS_BLOCKED) {
        candidates.push(task)
      }
    }
    candidates.sort_by(team_task_order)
    // The store reads and writes happen while the host mutex is held, so a
    // concurrent RPC cannot observe a half-scheduled DAG.
    state.mutex.release()
    for task in candidates {
      state.mutex.acquire()
      let result = team_schedule_one(state, team, plan, task, tasks)
      state.mutex.release()
      match result {
        Ok(_) => ()
        Err(message) => return Err(message)
      }
    }
  }
  Ok(())
}
