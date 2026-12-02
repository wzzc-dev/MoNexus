///|
/// Team Lite RPC surface (ADR-0020 §10).
///
/// Team/Plan/Handoff are authoritative records backed by one append-only
/// event and one projection transaction. Review is read-only: `review.get`
/// composes the current snapshot and never writes. A Plan approval is the one
/// place where the host materializes a whole DAG: Plan + Tasks + answering
/// Decision commit together or not at all.

// ---------------------------------------------------------------------------
// Errors and shared helpers
// ---------------------------------------------------------------------------

fn team_invalid(message : String) -> @contracts.RpcError {
  @contracts.workspace_error(@contracts.WORKSPACE_ERR_INVALID, message)
}

fn team_not_found(message : String) -> @contracts.RpcError {
  @contracts.workspace_error(@contracts.WORKSPACE_ERR_NOT_FOUND, message)
}

fn team_conflict(message : String) -> @contracts.RpcError {
  @contracts.workspace_error(@contracts.WORKSPACE_ERR_CONFLICT, message)
}

async fn team_rpc_error(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
  error : @contracts.RpcError,
) -> Unit {
  send_machine_error(state, sink, request, client_request_id, error)
}

fn team_issue_text(issues : Array[String]) -> String {
  if issues.is_empty() {
    "invalid Team request"
  } else {
    issues.join("; ")
  }
}

fn team_bot_is_active(
  state : HostState,
  bot_id : String,
) -> Result[Bool, String] {
  match state.store.get_bot(bot_id) {
    Ok(Some(bot)) => Ok(bot.state == @contracts.BOT_STATE_ACTIVE)
    Ok(None) => Ok(false)
    Err(message) => Err(message)
  }
}

fn team_validate_member_bots(
  state : HostState,
  member_bot_ids : Array[String],
) -> Result[Unit, String] {
  for bot_id in member_bot_ids {
    match team_bot_is_active(state, bot_id) {
      Ok(true) => ()
      Ok(false) => return Err("Bot is not active or does not exist: " + bot_id)
      Err(message) => return Err(message)
    }
  }
  Ok(())
}

///|
/// Re-check the references a Team depends on. Bot state and Project
/// membership can change after Team creation, so both proposal and approval
/// run this instead of trusting the snapshot taken when the Team was created.
fn team_runtime_refs_error(
  state : HostState,
  team : @contracts.TeamRecord,
) -> @contracts.RpcError? {
  match state.store.get_project(team.project_id) {
    Ok(Some(_)) => ()
    Ok(None) => return Some(team_not_found("project not found"))
    Err(message) => return Some(team_invalid("cannot read project: " + message))
  }
  match team_validate_member_bots(state, team.member_bot_ids) {
    Ok(_) => ()
    Err(message) => return Some(team_not_found(message))
  }
  if team.workspace_id != "" {
    match state.store.get_workspace(team.workspace_id) {
      Ok(Some(_)) => ()
      Ok(None) => return Some(team_not_found("workspace not found"))
      Err(message) =>
        return Some(team_invalid("cannot read workspace: " + message))
    }
  }
  None
}

fn team_decision_options() -> Array[@contracts.DecisionOption] {
  [
    @contracts.DecisionOption::new(
      option_id="approve",
      name="Approve",
      kind="allow_once",
    ),
    @contracts.DecisionOption::new(
      option_id=@contracts.DECISION_OPTION_REQUEST_CHANGES,
      name="Request changes",
      kind="allow_once",
    ),
    @contracts.DecisionOption::new(
      option_id=@contracts.DECISION_OPTION_REJECT,
      name="Reject",
      kind="reject_once",
    ),
  ]
}

fn team_option_is_known(
  options : Array[@contracts.DecisionOption],
  option_id : String,
) -> Bool {
  let mut known = false
  for option in options {
    if option.option_id == option_id {
      known = true
    }
  }
  known
}

fn team_param_array(
  params : Map[String, @json.Json],
  primary : String,
  fallback : String,
) -> Array[String] {
  match params.get(primary) {
    Some(_) => @contracts.string_array_param(params, primary)
    None => @contracts.string_array_param(params, fallback)
  }
}

// ---------------------------------------------------------------------------
// Team
// ---------------------------------------------------------------------------

async fn handle_team_create(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let name = @contracts.string_field_or(request.params, "name", "").trim().to_owned()
  let goal = @contracts.string_field_or(request.params, "goal", "").trim().to_owned()
  let project_id = @contracts.string_field_or(
    request.params,
    "project_id",
    "",
  ).trim().to_owned()
  let workspace_id = @contracts.string_field_or(
    request.params,
    "workspace_id",
    "",
  ).trim().to_owned()
  let lead_bot_id = @contracts.string_field_or(
    request.params,
    "lead_bot_id",
    "",
  ).trim().to_owned()
  let member_bot_ids = @contracts.string_array_param(
    request.params,
    "member_bot_ids",
  )
  let budget = match request.params.get("budget") {
    Some(value) =>
      match @contracts.team_budget_from_json(value) {
        Some(parsed) => parsed
        None => {
          team_rpc_error(
            state,
            sink,
            request,
            client_request_id,
            team_invalid("malformed budget"),
          )
          return
        }
      }
    None => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("missing budget"),
      )
      return
    }
  }
  let policy = match request.params.get("policy") {
    Some(value) =>
      match @contracts.team_policy_from_json(value) {
        Some(parsed) => parsed
        None => {
          team_rpc_error(
            state,
            sink,
            request,
            client_request_id,
            team_invalid("malformed policy"),
          )
          return
        }
      }
    None => @contracts.TeamPolicy::new()
  }
  let now = @async.now()
  let record = @contracts.TeamRecord::new(
    id=@contracts.new_team_id(now),
    org_id=@contracts.ORG_LOCAL,
    project_id~,
    workspace_id~,
    name~,
    goal~,
    lead_bot_id~,
    member_bot_ids~,
    budget~,
    policy~,
    created_at=@contracts.format_rfc3339(now),
  )
  let issues = @contracts.team_validate(record)
  if !issues.is_empty() {
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(issues)),
    )
    return
  }
  state.mutex.acquire()
  match state.store.get_project(project_id) {
    Ok(Some(_)) => ()
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("project not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read project: " + message),
      )
      return
    }
  }
  match team_validate_member_bots(state, member_bot_ids) {
    Ok(_) => ()
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found(message),
      )
      return
    }
  }
  if workspace_id != "" {
    match state.store.get_workspace(workspace_id) {
      Ok(Some(_)) => ()
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("workspace not found"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read workspace: " + message),
        )
        return
      }
    }
  }
  let appended = state.append_team_event(
    @contracts.EVENT_TEAM_CREATED,
    "team/" + record.id,
    record.to_json(),
    record,
  )
  state.mutex.release()
  match appended {
    Ok(_) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.team_result(record),
      )
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot persist team: " + message),
      )
  }
}

///|
async fn handle_team_get(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  state.mutex.acquire()
  let record = match state.store.get_team(team_id) {
    Ok(Some(value)) => Some(value)
    Ok(None) => None
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  state.mutex.release()
  match record {
    Some(value) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.team_result(value),
      )
    None =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
  }
}

///|
async fn handle_team_list(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let status = @contracts.string_field_or(request.params, "status", "")
  state.mutex.acquire()
  let records = match state.store.list_teams(status) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list teams: " + message),
      )
      return
    }
  }
  state.mutex.release()
  send_machine_result(
    state,
    sink,
    request,
    client_request_id,
    @contracts.teams_result(records),
  )
}

///|
async fn handle_team_update(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let expected_version = match @contracts.team_expected_version_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let patch_budget = @contracts.budget_param(request.params, "budget")
  let patch_policy = match request.params.get("policy") {
    Some(value) => @contracts.team_policy_from_json(value)
    None => None
  }
  let patch_workspace = request.params.get("workspace_id")
  state.mutex.acquire()
  let current = match state.store.get_team(team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  if current.status != @contracts.TEAM_STATUS_ACTIVE {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("archived teams cannot be updated"),
    )
    return
  }
  if current.version != expected_version {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("team version is stale"),
    )
    return
  }
  let now = @async.now()
  let updated = {
    ..current,
    name: @contracts.string_field_or(request.params, "name", current.name),
    goal: @contracts.string_field_or(request.params, "goal", current.goal),
    workspace_id: match patch_workspace {
      Some(_) =>
        @contracts.string_field_or(request.params, "workspace_id", "").trim().to_owned()
      None => current.workspace_id
    },
    lead_bot_id: @contracts.string_field_or(
      request.params,
      "lead_bot_id",
      current.lead_bot_id,
    ),
    member_bot_ids: match request.params.get("member_bot_ids") {
      Some(_) => @contracts.string_array_param(request.params, "member_bot_ids")
      None => current.member_bot_ids
    },
    budget: match patch_budget {
      Some(value) => value
      None => current.budget
    },
    policy: match patch_policy {
      Some(value) => value
      None => current.policy
    },
    version: current.version + 1,
    updated_at: @contracts.format_rfc3339(now),
  }
  let issues = @contracts.team_validate(updated)
  if !issues.is_empty() {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(issues)),
    )
    return
  }
  match team_validate_member_bots(state, updated.member_bot_ids) {
    Ok(_) => ()
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found(message),
      )
      return
    }
  }
  if updated.workspace_id != "" {
    match state.store.get_workspace(updated.workspace_id) {
      Ok(Some(_)) => ()
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("workspace not found"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read workspace: " + message),
        )
        return
      }
    }
  }
  let outcome = state.append_team_update_event(
    @contracts.EVENT_TEAM_UPDATED,
    "team/" + team_id,
    updated.to_json(),
    updated,
    expected_version,
  )
  state.mutex.release()
  match outcome {
    Ok(@contracts.TeamApplied) => {
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.team_result(updated),
      )
      // Attaching/replacing the execution workspace is the last missing
      // precondition for an approved Plan. Wake the scheduler so Tasks move
      // planned/blocked -> ready without waiting for an unrelated event.
      dispatch_queued(state)
    }
    Ok(@contracts.TeamVersionConflict) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("team version is stale"),
      )
    Ok(@contracts.TeamNotFound) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot update team: " + message),
      )
  }
}

///|
async fn handle_team_archive(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  state.mutex.acquire()
  let current = match state.store.get_team(team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  if current.status == @contracts.TEAM_STATUS_ARCHIVED {
    state.mutex.release()
    send_machine_result(
      state,
      sink,
      request,
      client_request_id,
      @contracts.team_result(current),
    )
    return
  }
  let active_tasks = match state.store.count_active_team_tasks(team_id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot count team tasks: " + message),
      )
      return
    }
  }
  let active_runs = match state.store.count_active_team_runs(team_id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot count team runs: " + message),
      )
      return
    }
  }
  if active_tasks > 0 || active_runs > 0 {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict(
        "team still has active tasks or runs (" +
        active_tasks.to_string() +
        "/" +
        active_runs.to_string() +
        ")",
      ),
    )
    return
  }
  let now = @async.now()
  let archived = {
    ..current,
    status: @contracts.TEAM_STATUS_ARCHIVED,
    version: current.version + 1,
    updated_at: @contracts.format_rfc3339(now),
  }
  let outcome = state.append_team_update_event(
    @contracts.EVENT_TEAM_ARCHIVED,
    "team/" + team_id,
    archived.to_json(),
    archived,
    current.version,
  )
  state.mutex.release()
  match outcome {
    Ok(@contracts.TeamApplied) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.team_result(archived),
      )
    Ok(@contracts.TeamVersionConflict) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("team version is stale"),
      )
    Ok(@contracts.TeamNotFound) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot archive team: " + message),
      )
  }
}

// ---------------------------------------------------------------------------
// Plan
// ---------------------------------------------------------------------------

async fn handle_plan_propose(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let goal = @contracts.string_field_or(request.params, "goal", "").trim().to_owned()
  let nodes = match @contracts.plan_nodes_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let edges = match @contracts.plan_edges_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let risk = @contracts.string_field_or(
    request.params,
    "risk",
    @contracts.TEAM_RISK_LOW,
  )
  let expected_team_version = @contracts.int_field(
    request.params,
    "expected_team_version",
  )
  state.mutex.acquire()
  let team = match state.store.get_team(team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  if team.status != @contracts.TEAM_STATUS_ACTIVE {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("archived teams cannot propose plans"),
    )
    return
  }
  match team_runtime_refs_error(state, team) {
    Some(error) => {
      state.mutex.release()
      team_rpc_error(state, sink, request, client_request_id, error)
      return
    }
    None => ()
  }
  match expected_team_version {
    Some(value) =>
      if value != team.version {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_conflict("team version is stale"),
        )
        return
      }
    None => ()
  }
  let version = match state.store.next_plan_version(team_id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot allocate plan version: " + message),
      )
      return
    }
  }
  let previous = match state.store.get_plan_version(team_id, version - 1) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read previous plan: " + message),
      )
      return
    }
  }
  match previous {
    None =>
      if version > 1 {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_conflict("previous Plan version is missing"),
        )
        return
      }
    Some(_) => ()
  }
  let supersedes = match previous {
    Some(prior) => prior.id
    None => ""
  }
  let budget = match @contracts.budget_param(request.params, "budget") {
    Some(value) => value
    None => team.budget
  }
  let provided_replan_from_plan_id = @contracts.string_field_or(
    request.params,
    "replan_from_plan_id",
    "",
  )
  let provided_replan_from_version = @contracts.int_field(
    request.params,
    "replan_from_version",
  )
  let replan_from_plan_id = if provided_replan_from_plan_id != "" {
    provided_replan_from_plan_id
  } else {
    match previous {
      Some(prior) => prior.id
      None => ""
    }
  }
  let replan_from_version = match provided_replan_from_version {
    Some(value) => value
    None =>
      match previous {
        Some(prior) => prior.version
        None => 0
      }
  }
  let replan_dispositions = match
    @contracts.plan_replan_dispositions_param(request.params) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let now = @async.now()
  let created_at = @contracts.format_rfc3339(now)
  let base = @contracts.PlanRecord::new(
    id=@contracts.new_team_plan_id(now),
    team_id~,
    version~,
    goal~,
    nodes~,
    edges~,
    budget~,
    risk~,
    created_by_bot_id=@contracts.string_field_or(
      request.params,
      "created_by_bot_id",
      team.lead_bot_id,
    ),
    supersedes~,
    created_at~,
    replan_from_plan_id~,
    replan_from_version~,
    replan_dispositions~,
  )
  let plan = { ..base, hash: @contracts.plan_compute_hash(base) }
  let issues = @contracts.plan_validate(plan, team)
  for issue in @contracts.plan_validate_version_chain(plan, previous) {
    issues.push(issue)
  }
  let previous_tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list team tasks: " + message),
      )
      return
    }
  }
  for issue in @contracts.plan_validate_replan(
    plan,
    previous,
    previous_tasks,
  ) {
    issues.push(issue)
  }
  if !issues.is_empty() {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(issues)),
    )
    return
  }
  let decision = @contracts.DecisionRecord::new(
    id=@contracts.new_id("dec", now),
    kind=@contracts.DECISION_KIND_PLAN_APPROVAL,
    title="Approve Plan v" + version.to_string() + ": " + team.name,
    detail="nodes=" +
    plan.nodes.length().to_string() +
    " edges=" +
    plan.edges.length().to_string() +
    " risk=" +
    plan.risk +
    " hash=" +
    plan.hash,
    session_id="",
    agent_id="",
    options=team_decision_options(),
    created_at~,
  ).with_team_scope(
    team_id=team.id,
    plan_id=plan.id,
    plan_hash=plan.hash,
  )
  let appended = state.append_plan_proposal(plan, decision)
  state.mutex.release()
  match appended {
    Ok(_) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.json_object([
          ("plan", plan.to_json()),
          ("decision", decision.to_json()),
        ]),
      )
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot persist plan proposal: " + message),
      )
  }
}

///|
async fn handle_plan_get(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let plan_id = match @contracts.plan_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  state.mutex.acquire()
  let plan = match state.store.get_plan(plan_id) {
    Ok(Some(value)) => Some(value)
    Ok(None) => None
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read plan: " + message),
      )
      return
    }
  }
  state.mutex.release()
  match plan {
    Some(value) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.plan_result(value),
      )
    None =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("plan not found"),
      )
  }
}

///|
async fn handle_plan_list(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let version = @contracts.int_field(request.params, "version")
  state.mutex.acquire()
  let plans = match state.store.list_plans(team_id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list plans: " + message),
      )
      return
    }
  }
  state.mutex.release()
  let filtered : Array[@contracts.PlanRecord] = []
  for plan in plans {
    match version {
      Some(expected) =>
        if plan.version == expected {
          filtered.push(plan)
        }
      None => filtered.push(plan)
    }
  }
  send_machine_result(
    state,
    sink,
    request,
    client_request_id,
    @contracts.plans_result(filtered),
  )
}

///|
async fn handle_plan_withdraw(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let plan_id = match @contracts.plan_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let expected_hash = match @contracts.expected_hash_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  state.mutex.acquire()
  let current = match state.store.get_plan(plan_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("plan not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read plan: " + message),
      )
      return
    }
  }
  if current.status != @contracts.PLAN_STATUS_PROPOSED {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("only a proposed plan can be withdrawn"),
    )
    return
  }
  if current.hash != expected_hash {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("plan hash does not match; the plan has changed"),
    )
    return
  }
  let withdrawn = {
    ..current,
    status: @contracts.PLAN_STATUS_WITHDRAWN,
    updated_at: @contracts.format_rfc3339(@async.now()),
  }
  let appended = state.append_plan_event(
    @contracts.EVENT_PLAN_WITHDRAWN,
    "plan/" + plan_id,
    withdrawn.to_json(),
    withdrawn,
  )
  state.mutex.release()
  match appended {
    Ok(_) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.plan_result(withdrawn),
      )
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot withdraw plan: " + message),
      )
  }
}

// ---------------------------------------------------------------------------
// Handoff
// ---------------------------------------------------------------------------

///|
/// A Handoff may only cite records produced by its source Task's Runs. This
/// is a host-side ownership check; the pure contract can validate shape,
/// bounds and secrets but cannot know which Task owns an Artifact/Evidence or
/// Decision.
fn team_handoff_source_reference_issues_locked(
  state : HostState,
  source : @contracts.TaskRecord,
  artifact_refs : Array[String],
  evidence_ids : Array[String],
  decision_refs : Array[String],
) -> Result[Array[String], String] {
  let issues : Array[String] = []
  let runs = match state.store.list_runs(source.id, "") {
    Ok(value) => value
    Err(message) => return Err("cannot list source Runs: " + message)
  }
  let source_run_ids : Map[String, Bool] = Map([])
  let source_artifact_ids : Map[String, Bool] = Map([])
  let source_evidence_ids : Map[String, Bool] = Map([])
  for run in runs {
    source_run_ids.set(run.id, true)
    let artifacts = match state.store.list_run_artifacts(run.id) {
      Ok(value) => value
      Err(message) =>
        return Err("cannot list source Run artifacts: " + message)
    }
    for artifact in artifacts {
      source_artifact_ids.set(artifact.id, true)
    }
    let evidence = match state.store.list_evidence(run.id) {
      Ok(value) => value
      Err(message) =>
        return Err("cannot list source Run evidence: " + message)
    }
    for item in evidence {
      source_evidence_ids.set(item.id, true)
    }
  }
  for artifact_id in artifact_refs {
    if source_artifact_ids.get(artifact_id) != Some(true) {
      issues.push(
        "artifact_refs contains a record outside the source Task: " +
        artifact_id,
      )
    }
  }
  for evidence_id in evidence_ids {
    if source_evidence_ids.get(evidence_id) != Some(true) {
      issues.push(
        "verification.evidence_ids contains a record outside the source Task: " +
        evidence_id,
      )
    }
  }
  for decision_id in decision_refs {
    let decision = match state.store.get_decision(decision_id) {
      Ok(Some(value)) => value
      Ok(None) => {
        issues.push(
          "decision_refs contains an unknown Decision: " + decision_id,
        )
        continue
      }
      Err(message) => return Err("cannot read Decision: " + message)
    }
    if decision.team_id != source.team_id ||
      decision.plan_id != source.plan_id {
      issues.push(
        "decision_refs contains a Decision outside the source Plan: " +
        decision_id,
      )
      continue
    }
    if decision.run_id != "" &&
      source_run_ids.get(decision.run_id) != Some(true) {
      issues.push(
        "decision_refs contains a Decision outside the source Task: " +
        decision_id,
      )
      continue
    }
    if decision.plan_node_id != "" &&
      decision.plan_node_id != source.plan_node_id {
      issues.push(
        "decision_refs contains a Decision outside the source Plan node: " +
        decision_id,
      )
    }
  }
  Ok(issues)
}

///|
async fn handle_handoff_submit(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let from_task_id = @contracts.string_field_or(
    request.params,
    "from_task_id",
    "",
  ).trim().to_owned()
  let to_task_id = @contracts.string_field_or(
    request.params,
    "to_task_id",
    "",
  ).trim().to_owned()
  if from_task_id == "" || to_task_id == "" {
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("from_task_id and to_task_id are required"),
    )
    return
  }
  let summary = @contracts.string_field_or(
    request.params,
    "summary",
    "",
  ).trim().to_owned()
  let artifact_refs = team_param_array(
    request.params,
    "artifact_refs",
    "artifacts",
  )
  let decision_refs = team_param_array(
    request.params,
    "decision_refs",
    "decisions",
  )
  let constraints = @contracts.string_array_param(request.params, "constraints")
  let verification = match @contracts.handoff_verification_param(
    request.params,
  ) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let open_questions = match @contracts.handoff_open_questions_param(
    request.params,
  ) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let commit_ref = match @contracts.commit_ref_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  state.mutex.acquire()
  let from_task = match state.store.get_task(from_task_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("from_task not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read from_task: " + message),
      )
      return
    }
  }
  let to_task = match state.store.get_task(to_task_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("to_task not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read to_task: " + message),
      )
      return
    }
  }
  if from_task.team_id == "" ||
    from_task.team_id != to_task.team_id ||
    from_task.plan_id == "" ||
    from_task.plan_id != to_task.plan_id {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("both Tasks must belong to the same Team and Plan"),
    )
    return
  }
  if !to_task.depends_on.contains(from_task.id) {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("to_task does not depend on from_task"),
    )
    return
  }
  if !to_task.handoff_required {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("to_task does not require a Handoff"),
    )
    return
  }
  let requested_from_bot = @contracts.string_field_or(
    request.params,
    "from_bot_id",
    "",
  )
  let requested_to_bot = @contracts.string_field_or(
    request.params,
    "to_bot_id",
    "",
  )
  if (requested_from_bot != "" && requested_from_bot != from_task.assignee_bot_id) ||
    (requested_to_bot != "" && requested_to_bot != to_task.assignee_bot_id) {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("from_bot_id/to_bot_id must match the Task assignees"),
    )
    return
  }
  let version = match
    state.store.next_handoff_version(from_task.id, to_task.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot allocate handoff version: " + message),
      )
      return
    }
  }
  let now = @async.now()
  let timestamp = @contracts.format_rfc3339(now)
  let base = @contracts.HandoffRecord::new(
    id=@contracts.new_handoff_id(now),
    team_id=from_task.team_id,
    plan_id=from_task.plan_id,
    from_task_id=from_task.id,
    to_task_id=to_task.id,
    from_bot_id=from_task.assignee_bot_id,
    to_bot_id=to_task.assignee_bot_id,
    summary~,
    verification~,
    version~,
    artifact_refs~,
    commit_ref~,
    decision_refs~,
    constraints~,
    open_questions~,
    submitted_at=timestamp,
    created_at=timestamp,
  )
  let record = { ..base, hash: @contracts.handoff_compute_hash(base) }
  let issues = @contracts.handoff_validate(record)
  if !issues.is_empty() {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(issues)),
    )
    return
  }
  let reference_issues = match
    team_handoff_source_reference_issues_locked(
      state,
      from_task,
      record.artifact_refs,
      record.verification.evidence_ids,
      record.decision_refs,
    ) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot verify Handoff references: " + message),
      )
      return
    }
  }
  if !reference_issues.is_empty() {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(reference_issues)),
    )
    return
  }
  let appended = state.append_handoff_event(
    @contracts.EVENT_HANDOFF_SUBMITTED,
    "handoff/" + record.id,
    record.to_json(),
    record,
  )
  state.mutex.release()
  match appended {
    Ok(_) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.handoff_result(record),
      )
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot persist handoff: " + message),
      )
  }
}

///|
async fn handle_handoff_get(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let handoff_id = match @contracts.handoff_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  state.mutex.acquire()
  let record = match state.store.get_handoff(handoff_id) {
    Ok(Some(value)) => Some(value)
    Ok(None) => None
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read handoff: " + message),
      )
      return
    }
  }
  state.mutex.release()
  match record {
    Some(value) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.handoff_result(value),
      )
    None =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("handoff not found"),
      )
  }
}

///|
async fn handle_handoff_list(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let task_id = @contracts.string_field_or(
    request.params,
    "task_id",
    "",
  ).trim().to_owned()
  let team_id = @contracts.string_field_or(
    request.params,
    "team_id",
    "",
  ).trim().to_owned()
  if task_id == "" && team_id == "" {
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("task_id or team_id is required"),
    )
    return
  }
  state.mutex.acquire()
  let listed = if task_id != "" {
    state.store.list_handoffs_for_task(task_id)
  } else {
    state.store.list_team_handoffs(team_id)
  }
  state.mutex.release()
  match listed {
    Ok(records) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.handoffs_result(records),
      )
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list handoffs: " + message),
      )
  }
}

///|
async fn handle_handoff_accept(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let handoff_id = match @contracts.handoff_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let expected_hash = match @contracts.expected_hash_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let accepted_by = @contracts.string_field_or(
    request.params,
    "accepted_by",
    "owner",
  )
  state.mutex.acquire()
  let record = match state.store.get_handoff(handoff_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("handoff not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read handoff: " + message),
      )
      return
    }
  }
  if record.hash == "" || record.hash != expected_hash {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("handoff hash does not match; the snapshot has changed"),
    )
    return
  }
  if !@contracts.handoff_can_accept(record) {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict(
        "handoff is not acceptable: it must be submitted, verified or waived, and have no blocking question",
      ),
    )
    return
  }
  let timestamp = @contracts.format_rfc3339(@async.now())
  let accepted = {
    ..record,
    status: @contracts.HANDOFF_STATUS_ACCEPTED,
    accepted_at: timestamp,
    accepted_by,
    updated_at: timestamp,
  }
  let appended = state.append_handoff_event(
    @contracts.EVENT_HANDOFF_ACCEPTED,
    "handoff/" + accepted.id,
    accepted.to_json(),
    accepted,
  )
  state.mutex.release()
  match appended {
    Ok(_) => {
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.handoff_result(accepted),
      )
      // T6: an accepted Handoff is the last missing dependency edge for the
      // downstream Task. Wake the scheduler here; otherwise the Task stays
      // blocked until an unrelated Run or Task event triggers a pass.
      dispatch_queued(state)
    }
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot accept handoff: " + message),
      )
  }
}

///|
async fn handle_handoff_reject(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let handoff_id = match @contracts.handoff_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let reason = @contracts.string_field_or(
    request.params,
    "reason",
    "",
  ).trim().to_owned()
  if reason == "" {
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("reason is required"),
    )
    return
  }
  let rejected_by = @contracts.string_field_or(
    request.params,
    "rejected_by",
    "owner",
  )
  state.mutex.acquire()
  let record = match state.store.get_handoff(handoff_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("handoff not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read handoff: " + message),
      )
      return
    }
  }
  if record.status != @contracts.HANDOFF_STATUS_SUBMITTED {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("only a submitted handoff can be rejected"),
    )
    return
  }
  let timestamp = @contracts.format_rfc3339(@async.now())
  let rejected = {
    ..record,
    status: @contracts.HANDOFF_STATUS_REJECTED,
    rejected_at: timestamp,
    rejected_by,
    reject_reason: reason,
    updated_at: timestamp,
  }
  let issues = @contracts.handoff_validate(rejected)
  if !issues.is_empty() {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(issues)),
    )
    return
  }
  let appended = state.append_handoff_event(
    @contracts.EVENT_HANDOFF_REJECTED,
    "handoff/" + rejected.id,
    rejected.to_json(),
    rejected,
  )
  state.mutex.release()
  match appended {
    Ok(_) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.handoff_result(rejected),
      )
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot reject handoff: " + message),
      )
  }
}

// ---------------------------------------------------------------------------
// Review
// ---------------------------------------------------------------------------

///|
fn team_review_components_locked(
  state : HostState,
  team : @contracts.TeamRecord,
  plan_id : String,
) -> Result[
  (
    Array[@contracts.TaskRecord],
    Array[@contracts.RunRecord],
    Array[@contracts.HandoffRecord],
    Array[@contracts.DecisionRecord],
  ),
  String,
] {
  let tasks_all = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => return Err("cannot list team tasks: " + message)
  }
  let runs_all = match state.store.list_team_runs(team.id) {
    Ok(value) => value
    Err(message) => return Err("cannot list team runs: " + message)
  }
  let handoffs_all = match state.store.list_team_handoffs(team.id) {
    Ok(value) => value
    Err(message) => return Err("cannot list team handoffs: " + message)
  }
  let decisions_all = match state.store.list_decisions("", "") {
    Ok(value) => value
    Err(message) => return Err("cannot list team decisions: " + message)
  }
  let tasks : Array[@contracts.TaskRecord] = []
  for task in tasks_all {
    if plan_id == "" || task.plan_id == plan_id {
      tasks.push(task)
    }
  }
  let runs : Array[@contracts.RunRecord] = []
  for run in runs_all {
    if plan_id == "" || run.plan_id == plan_id {
      runs.push(run)
    }
  }
  let handoffs : Array[@contracts.HandoffRecord] = []
  for handoff in handoffs_all {
    if plan_id == "" || handoff.plan_id == plan_id {
      handoffs.push(handoff)
    }
  }
  let decisions : Array[@contracts.DecisionRecord] = []
  for decision in decisions_all {
    if decision.team_id == team.id &&
      (plan_id == "" || decision.plan_id == plan_id) {
      decisions.push(decision)
    }
  }
  Ok((tasks, runs, handoffs, decisions))
}

///|
/// Build the durable host-owned part of the Review projection. Review is
/// read-only: this function only reads Evidence, Artifacts, Worktrees and
/// budget reservations and folds them into a canonical snapshot for hashing.
fn team_review_snapshot_locked(
  state : HostState,
  team : @contracts.TeamRecord,
  plan : @contracts.PlanRecord,
  runs : Array[@contracts.RunRecord],
) -> Result[(@json.Json, Int), String] {
  let evidence_items : Array[@json.Json] = []
  let artifact_items : Array[@json.Json] = []
  let worktree_items : Array[@json.Json] = []
  let seen_worktrees : Map[String, Bool] = Map([])
  for run in runs {
    let evidence = match state.store.list_evidence(run.id) {
      Ok(value) => value
      Err(message) => return Err("cannot list Run evidence: " + message)
    }
    for item in evidence {
      evidence_items.push(
        @contracts.json_object([
          ("task_id", @contracts.json_string(run.task_id)),
          ("run_id", @contracts.json_string(run.id)),
          ("id", @contracts.json_string(item.id)),
          ("name", @contracts.json_string(item.name)),
          ("kind", @contracts.json_string(item.kind)),
          ("command", @contracts.json_string(item.command)),
          ("exit_code", @contracts.json_int(item.exit_code)),
          ("passed", @contracts.json_bool(item.passed)),
          ("waived", @contracts.json_bool(item.waived)),
          ("timed_out", @contracts.json_bool(item.timed_out)),
          ("artifact_id", @contracts.json_string(item.artifact_id)),
          ("excerpt", @contracts.json_string(item.excerpt)),
          ("started_at", @contracts.json_string(item.started_at)),
          ("finished_at", @contracts.json_string(item.finished_at)),
        ]),
      )
    }
    let artifacts = match state.store.list_run_artifacts(run.id) {
      Ok(value) => value
      Err(message) => return Err("cannot list Run artifacts: " + message)
    }
    for item in artifacts {
      artifact_items.push(
        @contracts.json_object([
          ("task_id", @contracts.json_string(run.task_id)),
          ("run_id", @contracts.json_string(run.id)),
          ("id", @contracts.json_string(item.id)),
          ("session_id", @contracts.json_string(item.session_id)),
          ("kind", @contracts.json_string(item.kind)),
          ("uri", @contracts.json_string(item.uri)),
          ("digest", @contracts.json_string(item.digest)),
          ("size", @contracts.json_int(item.size)),
          ("media_type", @contracts.json_string(item.media_type)),
          ("created_at", @contracts.json_string(item.created_at)),
        ]),
      )
    }
    if run.worktree_id != "" &&
      seen_worktrees.get(run.worktree_id) != Some(true) {
      let worktree = match state.store.get_worktree(run.worktree_id) {
        Ok(Some(value)) => Some(value)
        Ok(None) => None
        Err(message) => return Err("cannot read Worktree: " + message)
      }
      match worktree {
        Some(item) => {
          seen_worktrees.set(run.worktree_id, true)
          worktree_items.push(
            @contracts.json_object([
              ("task_id", @contracts.json_string(run.task_id)),
              ("run_id", @contracts.json_string(run.id)),
              ("id", @contracts.json_string(item.id)),
              ("workspace_id", @contracts.json_string(item.workspace_id)),
              ("machine_id", @contracts.json_string(item.machine_id)),
              ("branch", @contracts.json_string(item.branch)),
              ("path", @contracts.json_string(item.path)),
              ("base", @contracts.json_string(item.base)),
              ("state", @contracts.json_string(item.state)),
              ("created_at", @contracts.json_string(item.created_at)),
              ("updated_at", @contracts.json_string(item.updated_at)),
            ]),
          )
        }
        None => ()
      }
    }
  }
  let reservations = match state.store.list_team_budget_reservations(team.id) {
    Ok(value) => value
    Err(message) =>
      return Err("cannot list budget reservations: " + message)
  }
  let plan_reservations = team_reservations_for_scope(
    reservations,
    "plan",
    plan.id,
  )
  let (reserved, spent) = team_budget_components(plan_reservations)
  let threshold = team_budget_threshold(plan.budget, reserved, spent)
  let snapshot = @contracts.json_object([
    ("evidence", @contracts.json_array(evidence_items)),
    ("artifacts", @contracts.json_array(artifact_items)),
    ("worktrees", @contracts.json_array(worktree_items)),
    (
      "budget",
      team_budget_block_json(
        plan.budget,
        plan_reservations,
        team.budget.warning_percent,
      ),
    ),
  ])
  Ok((snapshot, threshold))
}

///|
/// Read-only Review state and blockers derived from the same Task/Run/
/// Decision snapshot. It never mutates Task/Run/Plan.
fn team_review_state_and_blockers(
  tasks : Array[@contracts.TaskRecord],
  decisions : Array[@contracts.DecisionRecord],
  budget_threshold : Int,
) -> (String, Array[@json.Json], String) {
  let blockers : Array[@json.Json] = []
  let mut all_terminal = true
  let mut failed = false
  for task in tasks {
    if task.status != @contracts.TASK_STATUS_SUCCEEDED &&
      task.status != @contracts.TASK_STATUS_FAILED &&
      task.status != @contracts.TASK_STATUS_CANCELLED {
      all_terminal = false
    }
    if task.status == @contracts.TASK_STATUS_FAILED ||
      task.status == @contracts.TASK_STATUS_CANCELLED ||
      task.status == @contracts.TASK_STATUS_BLOCKED ||
      task.status == @contracts.TASK_STATUS_WAITING_OWNER ||
      task.status == @contracts.TASK_STATUS_WAITING_APPROVAL {
      if task.status == @contracts.TASK_STATUS_FAILED ||
        task.status == @contracts.TASK_STATUS_CANCELLED {
        failed = true
      }
      blockers.push(
        @contracts.json_object([
          ("kind", @contracts.json_string(
            if task.failure_kind != "" { task.failure_kind } else { task.status },
          )),
          ("task_id", @contracts.json_string(task.id)),
          ("message", @contracts.json_string(
            if task.result_summary != "" {
              task.result_summary
            } else {
              "Task is " + task.status
            },
          )),
        ]),
      )
    }
    if task.dead_lettered {
      blockers.push(
        @contracts.json_object([
          ("kind", @contracts.json_string("dead_letter")),
          ("task_id", @contracts.json_string(task.id)),
          ("message", @contracts.json_string("Task exhausted retries")),
        ]),
      )
    }
  }
  if budget_threshold >= 100 {
    blockers.push(
      @contracts.json_object([
        ("kind", @contracts.json_string("budget_exceeded")),
        ("message", @contracts.json_string("Plan budget is exhausted")),
      ]),
    )
  }
  let mut review_decision_id = ""
  let mut pending_review_hash = ""
  let mut latest_review_option = ""
  for decision in decisions {
    if decision.kind == @contracts.DECISION_KIND_REVIEW {
      review_decision_id = decision.id
      if decision.status == @contracts.DECISION_STATUS_PENDING {
        pending_review_hash = decision.review_hash
      } else {
        latest_review_option = decision.option_id
      }
    }
    if decision.status == @contracts.DECISION_STATUS_PENDING {
      blockers.push(
        @contracts.json_object([
          ("kind", @contracts.json_string("decision_pending")),
          ("decision_id", @contracts.json_string(decision.id)),
          (
            "decision_kind",
            @contracts.json_string(decision.kind),
          ),
          ("message", @contracts.json_string(decision.title)),
        ]),
      )
    }
  }
  let state = if failed {
    "blocked"
  } else if !all_terminal {
    "not_ready"
  } else if budget_threshold >= 100 {
    "blocked"
  } else if pending_review_hash != "" {
    "ready"
  } else if latest_review_option == @contracts.DECISION_OPTION_APPROVE {
    "approved"
  } else if latest_review_option ==
    @contracts.DECISION_OPTION_REQUEST_CHANGES {
    "changes_requested"
  } else if latest_review_option == @contracts.DECISION_OPTION_REJECT {
    "blocked"
  } else {
    "ready"
  }
  (state, blockers, review_decision_id)
}

///|
/// A Review Decision is the request itself, not part of the data being
/// reviewed. Excluding it keeps `review.request` and `review.get` on the same
/// hash before and after the Decision is persisted.
fn team_review_hash_decisions(
  decisions : Array[@contracts.DecisionRecord],
) -> Array[@contracts.DecisionRecord] {
  decisions.filter(fn(decision) {
    decision.kind != @contracts.DECISION_KIND_REVIEW
  })
}

///|
async fn handle_review_get(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let requested_plan = @contracts.string_field_or(
    request.params,
    "plan_id",
    "",
  ).trim().to_owned()
  state.mutex.acquire()
  let team = match state.store.get_team(team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  let plan : @contracts.PlanRecord? = if requested_plan != "" {
    match state.store.get_plan(requested_plan) {
      Ok(Some(value)) =>
        if value.team_id == team.id {
          Some(value)
        } else {
          None
        }
      Ok(None) => None
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read plan: " + message),
        )
        return
      }
    }
  } else {
    match state.store.list_plans(team.id) {
      Ok(plans) if plans.length() > 0 => Some(plans[plans.length() - 1])
      Ok(_) => None
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot list plans: " + message),
        )
        return
      }
    }
  }
  let plan_id = match plan {
    Some(value) => value.id
    None => ""
  }
  if requested_plan != "" && plan_id == "" {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_not_found("plan not found"),
    )
    return
  }
  let components = match team_review_components_locked(state, team, plan_id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let (tasks, runs, handoffs, decisions) = components
  let snapshot_result = match plan {
    Some(value) => team_review_snapshot_locked(state, team, value, runs)
    None =>
      Ok(
        (
          @contracts.json_object([
            ("evidence", @contracts.json_array([])),
            ("artifacts", @contracts.json_array([])),
            ("worktrees", @contracts.json_array([])),
            (
              "budget",
              @contracts.json_object([
                ("cap", @contracts.json_object([])),
                ("reserved", @contracts.json_object([])),
                ("spent", @contracts.json_object([])),
                ("remaining", @contracts.json_object([])),
                ("warning_percent", @contracts.json_int(80)),
              ]),
            ),
          ]),
          0,
        ),
      )
  }
  let (snapshot, budget_threshold) = match snapshot_result {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let review_hash = @contracts.review_compute_hash_with_snapshot(
    team,
    plan,
    tasks,
    runs,
    handoffs,
    team_review_hash_decisions(decisions),
    snapshot,
  )
  let (state_name, blockers, review_decision_id) =
    team_review_state_and_blockers(tasks, decisions, budget_threshold)
  let mut stale = false
  for decision in decisions {
    if decision.kind == @contracts.DECISION_KIND_REVIEW &&
      decision.status == @contracts.DECISION_STATUS_PENDING &&
      decision.review_hash != "" &&
      decision.review_hash != review_hash {
      stale = true
    }
  }
  state.mutex.release()
  let run_items : Array[@json.Json] = []
  for run in runs {
    let diff = run_diff_text(state, run)
    run_items.push(
      @contracts.json_object([
        ("run", run.to_json()),
        ("diff", @contracts.json_string(diff)),
      ]),
    )
  }
  let workers : Array[@json.Json] = []
  for bot_id in team.member_bot_ids {
    let mut active_task_id = ""
    let mut worker_state = "idle"
    for task in tasks {
      if task.assignee_bot_id == bot_id {
        if task.status == @contracts.TASK_STATUS_RUNNING ||
          task.status == @contracts.TASK_STATUS_READY {
          active_task_id = task.id
          worker_state = "running"
        } else if task.status == @contracts.TASK_STATUS_BLOCKED ||
          task.status == @contracts.TASK_STATUS_WAITING_APPROVAL ||
          task.status == @contracts.TASK_STATUS_WAITING_OWNER {
          if active_task_id == "" {
            active_task_id = task.id
            worker_state = "blocked"
          }
        }
      }
    }
    workers.push(
      @contracts.json_object([
        ("bot_id", @contracts.json_string(bot_id)),
        (
          "role",
          @contracts.json_string(
            if bot_id == team.lead_bot_id { "lead" } else { "worker" },
          ),
        ),
        ("state", @contracts.json_string(worker_state)),
        ("active_task_id", @contracts.json_string(active_task_id)),
      ]),
    )
  }
  let dag_nodes : Array[@json.Json] = []
  let plan_nodes = match plan {
    Some(value) => value.nodes
    None => []
  }
  for node in plan_nodes {
    let mut task_status = "task_missing"
    let mut task_id = node.task_id
    for task in tasks {
      if task.plan_node_id == node.node_id {
        task_status = task.status
        task_id = task.id
      }
    }
    dag_nodes.push(
      @contracts.json_object([
        ("node_id", @contracts.json_string(node.node_id)),
        ("task_id", @contracts.json_string(task_id)),
        ("title", @contracts.json_string(node.title)),
        ("status", @contracts.json_string(task_status)),
        ("assignee_bot_id", @contracts.json_string(node.assignee_bot_id)),
        ("depends_on", @contracts.json_string_array(node.depends_on)),
        ("risk", @contracts.json_string(node.risk)),
      ]),
    )
  }
  let dag_edges : Array[@json.Json] = []
  let plan_edges = match plan {
    Some(value) => value.edges
    None => []
  }
  for edge in plan_edges {
    dag_edges.push(
      @contracts.json_object([
        ("from_node_id", @contracts.json_string(edge.from_node_id)),
        ("to_node_id", @contracts.json_string(edge.to_node_id)),
      ]),
    )
  }
  let generated_at = @contracts.format_rfc3339(@async.now())
  let plan_id_out = match plan {
    Some(value) => value.id
    None => ""
  }
  let plan_version_out = match plan {
    Some(value) => value.version
    None => 0
  }
  let plan_hash_out = match plan {
    Some(value) => value.hash
    None => ""
  }
  let sections = @contracts.json_object([
    (
      "plan",
      match plan {
        Some(value) => value.to_json()
        None => @contracts.json_null()
      },
    ),
    (
      "dag",
      @contracts.json_object([
        ("nodes", @contracts.json_array(dag_nodes)),
        ("edges", @contracts.json_array(dag_edges)),
      ]),
    ),
    ("workers", @contracts.json_array(workers)),
    (
      "evidence",
      match @contracts.as_object(snapshot) {
        Some(object) =>
          match object.get("evidence") {
            Some(value) => value
            None => @contracts.json_array([])
          }
        None => @contracts.json_array([])
      },
    ),
    (
      "artifacts",
      match @contracts.as_object(snapshot) {
        Some(object) =>
          match object.get("artifacts") {
            Some(value) => value
            None => @contracts.json_array([])
          }
        None => @contracts.json_array([])
      },
    ),
    (
      "worktrees",
      match @contracts.as_object(snapshot) {
        Some(object) =>
          match object.get("worktrees") {
            Some(value) => value
            None => @contracts.json_array([])
          }
        None => @contracts.json_array([])
      },
    ),
    ("handoffs", @contracts.json_array(
      handoffs.map(fn(record) { record.to_json() }),
    )),
    ("decisions", @contracts.json_array(
      decisions.map(fn(record) { record.to_json() }),
    )),
    (
      "budget",
      match @contracts.as_object(snapshot) {
        Some(object) =>
          match object.get("budget") {
            Some(value) => value
            None => @contracts.json_object([])
          }
        None => @contracts.json_object([])
      },
    ),
    ("runs", @contracts.json_array(run_items)),
  ])
  let review = @contracts.json_object([
    ("team_id", @contracts.json_string(team.id)),
    ("plan_id", @contracts.json_string(plan_id_out)),
    ("plan_version", @contracts.json_int(plan_version_out)),
    ("plan_hash", @contracts.json_string(plan_hash_out)),
    ("review_hash", @contracts.json_string(review_hash)),
    ("generated_at", @contracts.json_string(generated_at)),
    ("state", @contracts.json_string(state_name)),
    ("sections", sections),
    ("blockers", @contracts.json_array(blockers)),
    ("review_decision_id", @contracts.json_string(review_decision_id)),
    ("stale", @contracts.json_bool(stale)),
    ("team", team.to_json()),
    (
      "plan",
      match plan {
        Some(value) => value.to_json()
        None => @contracts.json_null()
      },
    ),
    ("tasks", @contracts.json_array(
      tasks.map(fn(record) { record.to_json() }),
    )),
    ("runs", @contracts.json_array(
      runs.map(fn(record) { record.to_json() }),
    )),
    ("handoffs", @contracts.json_array(
      handoffs.map(fn(record) { record.to_json() }),
    )),
    ("decisions", @contracts.json_array(
      decisions.map(fn(record) { record.to_json() }),
    )),
  ])
  send_machine_result(
    state,
    sink,
    request,
    client_request_id,
    @contracts.json_object([("review", review)]),
  )
}

///|
async fn handle_review_request(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let plan_id = match @contracts.plan_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  state.mutex.acquire()
  let team = match state.store.get_team(team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  let plan = match state.store.get_plan(plan_id) {
    Ok(Some(value)) =>
      if value.team_id == team.id {
        value
      } else {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("plan not found"),
        )
        return
      }
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("plan not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read plan: " + message),
      )
      return
    }
  }
  if plan.status != @contracts.PLAN_STATUS_APPROVED {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("only an approved plan can be reviewed"),
    )
    return
  }
  let components = match team_review_components_locked(state, team, plan.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let (tasks, runs, handoffs, decisions) = components
  let (snapshot, _) = match
    team_review_snapshot_locked(state, team, plan, runs) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let review_hash = @contracts.review_compute_hash_with_snapshot(
    team,
    Some(plan),
    tasks,
    runs,
    handoffs,
    team_review_hash_decisions(decisions),
    snapshot,
  )
  let pending = match state.store.list_decisions("pending", "") {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list pending decisions: " + message),
      )
      return
    }
  }
  let mut existing : @contracts.DecisionRecord? = None
  for decision in pending {
    if decision.kind == @contracts.DECISION_KIND_REVIEW &&
      decision.team_id == team.id &&
      decision.plan_id == plan.id {
      existing = Some(decision)
    }
  }
  match existing {
    Some(decision) => {
      state.mutex.release()
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.json_object([
          ("decision", decision.to_json()),
          (
            "review_hash",
            @contracts.json_string(
              if decision.review_hash == "" {
                review_hash
              } else {
                decision.review_hash
              },
            ),
          ),
          ("created", @contracts.json_bool(false)),
        ]),
      )
    }
    None => {
      let now = @async.now()
      let created_at = @contracts.format_rfc3339(now)
      let decision = @contracts.DecisionRecord::new(
        id=@contracts.new_id("dec", now),
        kind=@contracts.DECISION_KIND_REVIEW,
        title="Review Plan v" + plan.version.to_string() + ": " + team.name,
        detail="plan=" +
        plan.id +
        " review_hash=" +
        review_hash +
        " tasks=" +
        tasks.length().to_string(),
        session_id="",
        agent_id="",
        options=team_decision_options(),
        created_at~,
      ).with_team_scope(
        team_id=team.id,
        plan_id=plan.id,
        plan_hash=plan.hash,
        review_hash~,
      )
      let appended = state.append_review_request(
        team.id,
        plan.id,
        review_hash,
        decision,
      )
      state.mutex.release()
      match appended {
        Ok(_) =>
          send_machine_result(
            state,
            sink,
            request,
            client_request_id,
            @contracts.json_object([
              ("decision", decision.to_json()),
              ("review_hash", @contracts.json_string(review_hash)),
              ("created", @contracts.json_bool(true)),
            ]),
          )
        Err(message) =>
          team_rpc_error(
            state,
            sink,
            request,
            client_request_id,
            team_conflict("cannot persist review request: " + message),
          )
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Plan approval decision
// ---------------------------------------------------------------------------

///|
/// Answer a `plan_approval` Decision. Approval materializes the whole DAG and
/// commits Plan + Tasks + Decision in one transaction; rejection materializes
/// nothing. Caller has already released the dispatch mutex.
async fn handle_plan_approval_respond(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
  record : @contracts.DecisionRecord,
  option_id : String,
  answer_text : String,
  answered_by : String,
) -> Unit {
  if !team_option_is_known(team_decision_options(), option_id) {
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("option_id must be approve, request_changes or reject"),
    )
    return
  }
  state.mutex.acquire()
  let team = match state.store.get_team(record.team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  let plan = match state.store.get_plan(record.plan_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("plan not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read plan: " + message),
      )
      return
    }
  }
  if plan.team_id != team.id || plan.id != record.plan_id {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("decision does not match this plan"),
    )
    return
  }
  if plan.status != @contracts.PLAN_STATUS_PROPOSED {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("plan is already " + plan.status),
    )
    return
  }
  if record.plan_hash != "" && record.plan_hash != plan.hash {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("plan hash does not match the decision snapshot"),
    )
    return
  }
  let timestamp = @contracts.format_rfc3339(@async.now())
  let answered = {
    ..record,
    status: @contracts.DECISION_STATUS_ANSWERED,
    option_id,
    answer_text,
    answered_by,
    delivery_error: "",
    answered_at: timestamp,
  }
  if option_id != "approve" {
    let rejected = {
      ..plan,
      status: @contracts.PLAN_STATUS_REJECTED,
      updated_at: timestamp,
    }
    let empty_tasks : Array[@contracts.TaskRecord] = []
    let no_superseded : Array[@contracts.PlanRecord] = []
    let appended = state.append_plan_decision(
      rejected,
      empty_tasks,
      [],
      [],
      no_superseded,
      answered,
    )
    state.mutex.release()
    match appended {
      Ok(_) => {
        audit(
          state,
          "plan.rejected",
          answered_by,
          "plan/" + plan.id,
          option_id,
          target=team.id,
          policy=record.kind,
          detail=answer_text,
          decision_id=record.id,
        )
        send_machine_result(
          state,
          sink,
          request,
          client_request_id,
          @contracts.json_object([
            ("plan", rejected.to_json()),
            ("decision", answered.to_json()),
            ("tasks", @contracts.json_array(empty_tasks.map(fn(task) { task.to_json() }))),
          ]),
        )
      }
      Err(message) =>
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_conflict("cannot persist plan rejection: " + message),
        )
    }
    return
  }
  if team.status != @contracts.TEAM_STATUS_ACTIVE {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("archived teams cannot decide plans"),
    )
    return
  }
  match team_runtime_refs_error(state, team) {
    Some(error) => {
      state.mutex.release()
      team_rpc_error(state, sink, request, client_request_id, error)
      return
    }
    None => ()
  }
  if answered_by == team.lead_bot_id {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("the Lead Bot cannot approve its own Plan"),
    )
    return
  }
  let approval_issues = @contracts.plan_validate(plan, team)
  if !approval_issues.is_empty() {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(approval_issues)),
    )
    return
  }
  let previous = match state.store.get_plan_version(team.id, plan.version - 1) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read previous plan: " + message),
      )
      return
    }
  }
  let chain_issues = @contracts.plan_validate_version_chain(plan, previous)
  if !chain_issues.is_empty() {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(chain_issues)),
    )
    return
  }
  let previous_tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list team tasks: " + message),
      )
      return
    }
  }
  let replan_issues = @contracts.plan_validate_replan(
    plan,
    previous,
    previous_tasks,
  )
  if !replan_issues.is_empty() {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(team_issue_text(replan_issues)),
    )
    return
  }
  let superseded_plans : Array[@contracts.PlanRecord] = []
  let currently_approved = match
    state.store.get_latest_approved_plan(team.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read the approved plan: " + message),
      )
      return
    }
  }
  match currently_approved {
    Some(prior) =>
      superseded_plans.push({
        ..prior,
        status: @contracts.PLAN_STATUS_SUPERSEDED,
        superseded_by: plan.id,
        updated_at: timestamp,
      })
    None => ()
  }
  let now = @async.now()
  let project_verify = match state.store.get_project(team.project_id) {
    Ok(Some(project)) => project.verify
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("project not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read project: " + message),
      )
      return
    }
  }
  let task_by_id : Map[String, @contracts.TaskRecord] = Map([])
  for task in previous_tasks {
    task_by_id.set(task.id, task)
  }
  let carried_node_to_task : Map[String, String] = Map([])
  for disposition in plan.replan_dispositions {
    if disposition.action != @contracts.REPLAN_ACTION_CANCEL {
      carried_node_to_task.set(disposition.to_node_id, disposition.task_id)
    }
  }
  let task_ids : Map[String, String] = Map([])
  for node in plan.nodes {
    match carried_node_to_task.get(node.node_id) {
      Some(task_id) => task_ids.set(node.node_id, task_id)
      None => task_ids.set(node.node_id, @contracts.new_id("tsk", now))
    }
  }
  let tasks : Array[@contracts.TaskRecord] = []
  let task_event_types : Array[String] = []
  let runs_to_cancel : Array[@contracts.RunRecord] = []
  for disposition in plan.replan_dispositions {
    let old_task = match task_by_id.get(disposition.task_id) {
      Some(value) => value
      None => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_conflict(
            "cannot replan missing Task: " + disposition.task_id,
          ),
        )
        return
      }
    }
    if disposition.action == @contracts.REPLAN_ACTION_CANCEL {
      tasks.push({
        ..old_task,
        status: @contracts.TASK_STATUS_CANCELLED,
        cancel_reason: "replan: " + plan.id,
        updated_at: timestamp,
      })
      task_event_types.push(@contracts.EVENT_TASK_STATUS_CHANGED)
      let runs = match state.store.list_runs(old_task.id, "") {
        Ok(value) => value
        Err(message) => {
          state.mutex.release()
          team_rpc_error(
            state,
            sink,
            request,
            client_request_id,
            team_invalid("cannot list task runs: " + message),
          )
          return
        }
      }
      for run in runs {
        if @contracts.run_status_is_active(run.status) {
          runs_to_cancel.push({
            ..run,
            status: @contracts.RUN_STATUS_CANCELLED,
            stop_reason: "cancelled",
            output_summary: "cancelled by replan " + plan.id,
            finished_at: timestamp,
            updated_at: timestamp,
          })
        }
      }
    } else {
      tasks.push({
        ..old_task,
        plan_id: plan.id,
        plan_version: plan.version,
        plan_node_id: disposition.to_node_id,
        updated_at: timestamp,
      })
      task_event_types.push(@contracts.EVENT_TASK_STATUS_CHANGED)
    }
  }
  for node in plan.nodes {
    if carried_node_to_task.get(node.node_id) == None {
      let task_id = match task_ids.get(node.node_id) {
        Some(value) => value
        None => {
          state.mutex.release()
          team_rpc_error(
            state,
            sink,
            request,
            client_request_id,
            team_conflict("cannot materialize plan: missing node id"),
          )
          return
        }
      }
      let depends_on : Array[String] = []
      for dependency in node.depends_on {
        match task_ids.get(dependency) {
          Some(value) => depends_on.push(value)
          None => ()
        }
      }
      let verify = if !node.verify.is_empty() {
        node.verify
      } else {
        project_verify
      }
      tasks.push(
        @contracts.TaskRecord::new(
          id=task_id,
          title=node.title,
          goal=node.goal,
          parent_id="",
          project_id=team.project_id,
          agent_id="",
          workspace_id="",
          verify~,
          status=@contracts.TASK_STATUS_PLANNED,
          team_id=team.id,
          plan_id=plan.id,
          plan_version=plan.version,
          plan_node_id=node.node_id,
          assignee_bot_id=node.assignee_bot_id,
          depends_on~,
          acceptance=node.acceptance,
          evidence_required=node.evidence_required,
          handoff_required=node.handoff_required,
          risk=node.risk,
          budget=node.budget,
          created_at=timestamp,
        ),
      )
      task_event_types.push(@contracts.EVENT_TASK_PLAN_MATERIALIZED)
    }
  }
  let nodes : Array[@contracts.PlanNode] = []
  for node in plan.nodes {
    match task_ids.get(node.node_id) {
      Some(value) => nodes.push({ ..node, task_id: value })
      None => nodes.push(node)
    }
  }
  let approved = {
    ..plan,
    status: @contracts.PLAN_STATUS_APPROVED,
    nodes,
    approved_by: answered_by,
    approved_at: timestamp,
    updated_at: timestamp,
    decision_id: record.id,
  }
  let appended = state.append_plan_decision(
    approved,
    tasks,
    task_event_types,
    runs_to_cancel,
    superseded_plans,
    answered,
  )
  state.mutex.release()
  match appended {
    Ok(_) => {
      // Replan cancellation writes the Run terminal state in the same
      // transaction as the Task update. Reconcile its budget hold afterwards;
      // settlement is idempotent, so a crashed response cannot double-charge.
      for run in runs_to_cancel {
        settle_team_run_budget(state, run)
      }
      for prior in superseded_plans {
        audit(
          state,
          "plan.superseded",
          answered_by,
          "plan/" + prior.id,
          "approve",
          target=team.id,
          policy=record.kind,
          detail="superseded_by=" + approved.id,
          decision_id=record.id,
        )
      }
      audit(
        state,
        "plan.approved",
        answered_by,
        "plan/" + plan.id,
        "approve",
        target=team.id,
        policy=record.kind,
        detail="tasks=" + tasks.length().to_string(),
        decision_id=record.id,
      )
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.json_object([
          ("plan", approved.to_json()),
          ("decision", answered.to_json()),
          ("tasks", @contracts.json_array(tasks.map(fn(task) { task.to_json() }))),
        ]),
      )
      dispatch_queued(state)
    }
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot persist plan approval: " + message),
      )
  }
}

///|
/// Parse an optional top-up payload. The owner must state an amount; an empty
/// or zero payload is rejected so `top_up` cannot silently no-op.
fn budget_top_up_from_text(text : String) -> @contracts.BudgetUsage? {
  let parsed = @json.parse(text) catch { _ => return None }
  let object = match @contracts.as_object(parsed) {
    Some(value) => value
    None => return None
  }
  let wall_ms = @contracts.int64_field(object, "wall_ms")
  let model_tokens = @contracts.int64_field(object, "model_tokens")
  let cost_micros = @contracts.int64_field(object, "cost_micros")
  let usage = @contracts.BudgetUsage::new(
    wall_ms=match wall_ms {
      Some(value) => value
      None => 0L
    },
    model_tokens=match model_tokens {
      Some(value) => value
      None => 0L
    },
    cost_micros=match cost_micros {
      Some(value) => value
      None => 0L
    },
  )
  if !usage.is_non_negative() || usage.is_zero() {
    return None
  }
  Some(usage)
}

///|
fn budget_policy_add(
  budget : @contracts.BudgetPolicy,
  usage : @contracts.BudgetUsage,
) -> @contracts.BudgetPolicy {
  @contracts.BudgetPolicy::new(
    wall_ms=budget.wall_ms + usage.wall_ms,
    model_tokens=budget.model_tokens + usage.model_tokens,
    cost_micros=budget.cost_micros + usage.cost_micros,
  )
}

///|
async fn handle_budget_decision_respond(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
  record : @contracts.DecisionRecord,
  option_id : String,
  answer_text : String,
  answered_by : String,
) -> Unit {
  if option_id != @contracts.DECISION_OPTION_TOP_UP &&
    option_id != @contracts.DECISION_OPTION_CANCEL {
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("budget options are top_up or cancel"),
    )
    return
  }
  let top_up = if option_id == @contracts.DECISION_OPTION_TOP_UP {
    match budget_top_up_from_text(answer_text) {
      Some(value) => value
      None => {
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid(
            "top_up requires answer_text JSON with wall_ms, model_tokens or cost_micros",
          ),
        )
        return
      }
    }
  } else {
    @contracts.BudgetUsage::new()
  }
  state.mutex.acquire()
  let team = match state.store.get_team(record.team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  let timestamp = @contracts.format_rfc3339(@async.now())
  let answered = {
    ..record,
    status: @contracts.DECISION_STATUS_ANSWERED,
    option_id,
    answer_text,
    answered_by: if answered_by == "" { "owner" } else { answered_by },
    answered_at: timestamp,
  }
  if option_id == @contracts.DECISION_OPTION_TOP_UP {
    let updated = {
      ..team,
      budget: budget_policy_add(team.budget, top_up),
      version: team.version + 1,
      updated_at: timestamp,
    }
    let team_event = state.next_envelope(
      @contracts.EVENT_TEAM_UPDATED,
      "team/" + team.id,
      updated.to_json(),
    )
    let decision_event = state.next_envelope(
      @contracts.EVENT_DECISION_RESPONDED,
      answered.id,
      @contracts.decision_payload(answered),
    )
    let appended = state.store.record_team_budget_top_up(
      team_event,
      updated,
      team.version,
      decision_event,
      answered,
    )
    match appended {
      Ok(@contracts.TeamApplied) => {
        state.budget_halted.remove(team.id)
        state.mutex.release()
        state.publish(team_event)
        state.publish(decision_event)
        state.mutex.acquire()
        let _ = state.store.search_index(
          "decision/" + answered.id,
          "decision",
          answered.id,
          answered.title,
          answered.title + "\n" + answered.detail + "\n" + answered.answer_text,
          answered.created_at,
        )
        state.mutex.release()
        send_machine_result(
          state,
          sink,
          request,
          client_request_id,
          @contracts.decision_result(answered),
        )
        dispatch_queued(state)
        return
      }
      Ok(_) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_conflict("team budget update conflicted"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_conflict("cannot update team budget: " + message),
        )
        return
      }
    }
  }
  // cancel: cancel the Task bound to this Decision's node.
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list team tasks: " + message),
      )
      return
    }
  }
  let mut cancelled : @contracts.TaskRecord? = None
  for task in tasks {
    if task.plan_id == record.plan_id &&
      task.plan_node_id == record.plan_node_id &&
      !@contracts.task_status_is_terminal(task.status) {
      cancelled = Some({
        ..task,
        status: @contracts.TASK_STATUS_CANCELLED,
        cancel_reason: "owner budget cancel: " + record.id,
        updated_at: timestamp,
      })
    }
  }
  match cancelled {
    Some(task) => {
      let _ = state.append_task_event(
        @contracts.EVENT_TASK_STATUS_CHANGED,
        "task/" + task.id,
        task.to_json(),
        task,
      )
    }
    None => ()
  }
  let persisted = state.append_decision_event(
    @contracts.EVENT_DECISION_RESPONDED,
    answered.id,
    @contracts.decision_payload(answered),
    answered,
  )
  state.mutex.release()
  match persisted {
    Ok(_) => {
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.decision_result(answered),
      )
      dispatch_queued(state)
    }
    Err(message) =>
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_conflict("cannot persist decision answer: " + message),
      )
  }
}

// ---------------------------------------------------------------------------
// S3a read models and merge retry
// ---------------------------------------------------------------------------

fn team_usage_zero() -> @contracts.BudgetUsage {
  @contracts.BudgetUsage::new()
}

fn team_usage_remaining(
  cap : @contracts.BudgetPolicy,
  reserved : @contracts.BudgetUsage,
  spent : @contracts.BudgetUsage,
) -> @contracts.BudgetUsage {
  let remaining = fn(
    cap_value : Int64,
    reserved_value : Int64,
    spent_value : Int64,
  ) -> Int64 {
    if cap_value == 0L {
      0L
    } else {
      let left = cap_value - reserved_value - spent_value
      if left < 0L { 0L } else { left }
    }
  }
  @contracts.BudgetUsage::new(
    wall_ms=remaining(cap.wall_ms, reserved.wall_ms, spent.wall_ms),
    model_tokens=remaining(
      cap.model_tokens,
      reserved.model_tokens,
      spent.model_tokens,
    ),
    cost_micros=remaining(
      cap.cost_micros,
      reserved.cost_micros,
      spent.cost_micros,
    ),
  )
}

fn team_budget_cap_json(cap : @contracts.BudgetPolicy) -> @json.Json {
  @contracts.json_object([
    ("wall_ms", @contracts.json_int64(cap.wall_ms)),
    ("model_tokens", @contracts.json_int64(cap.model_tokens)),
    ("cost_micros", @contracts.json_int64(cap.cost_micros)),
  ])
}

fn team_reservations_for_scope(
  records : Array[@contracts.BudgetReservation],
  scope : String,
  scope_id : String,
) -> Array[@contracts.BudgetReservation] {
  let out : Array[@contracts.BudgetReservation] = []
  for record in records {
    let matches = if scope == "run" {
      record.run_id == scope_id
    } else if scope == "task" {
      record.task_id == scope_id
    } else if scope == "plan" {
      record.plan_id == scope_id
    } else {
      record.team_id == scope_id
    }
    if matches {
      out.push(record)
    }
  }
  out
}

fn team_budget_components(
  records : Array[@contracts.BudgetReservation],
) -> (@contracts.BudgetUsage, @contracts.BudgetUsage) {
  let mut reserved = team_usage_zero()
  let mut spent = team_usage_zero()
  for record in records {
    if record.status == @contracts.BUDGET_RESERVATION_STATUS_RESERVED {
      reserved = reserved.add(record.reserved)
    } else if record.status == @contracts.BUDGET_RESERVATION_STATUS_SETTLED {
      spent = spent.add(record.actual)
    }
  }
  (reserved, spent)
}

fn team_budget_block_json(
  cap : @contracts.BudgetPolicy,
  records : Array[@contracts.BudgetReservation],
  warning_percent : Int,
) -> @json.Json {
  let (reserved, spent) = team_budget_components(records)
  let remaining = team_usage_remaining(cap, reserved, spent)
  @contracts.json_object([
    ("cap", team_budget_cap_json(cap)),
    ("reserved", reserved.to_json()),
    ("spent", spent.to_json()),
    ("remaining", remaining.to_json()),
    ("warning_percent", @contracts.json_int(warning_percent)),
  ])
}

fn team_reservation_projection_json(
  record : @contracts.BudgetReservation,
) -> @json.Json {
  @contracts.json_object([
    ("id", @contracts.json_string(record.id)),
    ("status", @contracts.json_string(record.status)),
    ("reserved", record.reserved.to_json()),
    ("actual", record.actual.to_json()),
    ("cost_unknown", @contracts.json_bool(record.cost_unknown)),
  ])
}

///|
/// Read-only DAG status. It never appends an event and never mutates a Task.
async fn handle_team_run_status(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let requested_plan_id = @contracts.string_field_or(
    request.params,
    "plan_id",
    "",
  ).trim().to_owned()
  let requested_plan_version = @contracts.int_field(
    request.params,
    "plan_version",
  )
  state.mutex.acquire()
  let team = match state.store.get_team(team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  let plan = if requested_plan_id != "" {
    match state.store.get_plan(requested_plan_id) {
      Ok(Some(value)) =>
        if value.team_id == team.id {
          value
        } else {
          state.mutex.release()
          team_rpc_error(
            state,
            sink,
            request,
            client_request_id,
            team_not_found("plan not found"),
          )
          return
        }
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("plan not found"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read plan: " + message),
        )
        return
      }
    }
  } else {
    match state.store.get_latest_approved_plan(team.id) {
      Ok(Some(value)) => value
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("no approved plan"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read plan: " + message),
        )
        return
      }
    }
  }
  match requested_plan_version {
    Some(value) =>
      if value != plan.version {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("plan_version does not match the Plan"),
        )
        return
      }
    None => ()
  }
  if plan.status != @contracts.PLAN_STATUS_APPROVED {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_conflict("plan is not approved"),
    )
    return
  }
  let tasks = match state.store.list_team_tasks(team.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list team tasks: " + message),
      )
      return
    }
  }
  let task_by_id : Map[String, @contracts.TaskRecord] = Map([])
  for task in tasks {
    task_by_id.set(task.id, task)
  }
  let nodes : Array[@json.Json] = []
  let ready : Array[String] = []
  let running : Array[String] = []
  let blocked : Array[@json.Json] = []
  for node in plan.nodes {
    let mut status = "blocked"
    let mut blocked_reason = "task_missing"
    let node_task_id = node.task_id
    match task_by_id.get(node_task_id) {
      Some(task) => {
        status = task.status
        blocked_reason = ""
        if task.status == @contracts.TASK_STATUS_BLOCKED {
          blocked_reason = if task.failure_kind != "" {
            task.failure_kind
          } else {
            "blocked"
          }
        }
        if task.status == @contracts.TASK_STATUS_READY {
          ready.push(task.id)
        } else if task.status == @contracts.TASK_STATUS_RUNNING {
          running.push(task.id)
        } else if task.status == @contracts.TASK_STATUS_BLOCKED {
          blocked.push(
            @contracts.json_object([
              ("task_id", @contracts.json_string(task.id)),
              ("reason", @contracts.json_string(blocked_reason)),
            ]),
          )
        }
      }
      None => {
        blocked.push(
          @contracts.json_object([
            ("task_id", @contracts.json_string(node_task_id)),
            ("reason", @contracts.json_string("task_missing")),
          ]),
        )
      }
    }
    nodes.push(
      @contracts.json_object([
        ("node_id", @contracts.json_string(node.node_id)),
        ("task_id", @contracts.json_string(node_task_id)),
        ("status", @contracts.json_string(status)),
        (
          "assignee_bot_id",
          @contracts.json_string(node.assignee_bot_id),
        ),
        ("blocked_reason", @contracts.json_string(blocked_reason)),
      ]),
    )
  }
  let edges : Array[@json.Json] = []
  for edge in plan.edges {
    edges.push(
      @contracts.json_object([
        ("from_node_id", @contracts.json_string(edge.from_node_id)),
        ("to_node_id", @contracts.json_string(edge.to_node_id)),
      ]),
    )
  }
  let reservations = match state.store.list_team_budget_reservations(team.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list budget reservations: " + message),
      )
      return
    }
  }
  let plan_reservations = team_reservations_for_scope(
    reservations,
    "plan",
    plan.id,
  )
  let generated_at = @contracts.format_rfc3339(@async.now())
  let result = @contracts.json_object([
    ("team_id", @contracts.json_string(team.id)),
    (
      "plan",
      @contracts.json_object([
        ("plan_id", @contracts.json_string(plan.id)),
        ("plan_version", @contracts.json_int(plan.version)),
        ("status", @contracts.json_string(plan.status)),
        ("hash", @contracts.json_string(plan.hash)),
      ]),
    ),
    (
      "dag",
      @contracts.json_object([
        ("nodes", @contracts.json_array(nodes)),
        ("edges", @contracts.json_array(edges)),
      ]),
    ),
    ("ready", @contracts.json_string_array(ready)),
    ("running", @contracts.json_string_array(running)),
    ("blocked", @contracts.json_array(blocked)),
    (
      "budget",
      team_budget_block_json(
        plan.budget,
        plan_reservations,
        team.budget.warning_percent,
      ),
    ),
    ("generated_at", @contracts.json_string(generated_at)),
  ])
  state.mutex.release()
  send_machine_result(state, sink, request, client_request_id, result)
}

///|
/// Read-only budget projection. Scope precedence is run > task > plan > team;
/// every supplied scope must agree with the resolved chain.
async fn handle_budget_get(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = @contracts.string_field_or(request.params, "team_id", "").trim().to_owned()
  let plan_id = @contracts.string_field_or(request.params, "plan_id", "").trim().to_owned()
  let task_id = @contracts.string_field_or(request.params, "task_id", "").trim().to_owned()
  let run_id = @contracts.string_field_or(request.params, "run_id", "").trim().to_owned()
  if team_id == "" && plan_id == "" && task_id == "" && run_id == "" {
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("budget.get requires at least one scope id"),
    )
    return
  }
  state.mutex.acquire()
  let loaded_team = if team_id != "" {
    match state.store.get_team(team_id) {
      Ok(Some(value)) => Some(value)
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("team not found"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read team: " + message),
        )
        return
      }
    }
  } else {
    None
  }
  let loaded_plan = if plan_id != "" {
    match state.store.get_plan(plan_id) {
      Ok(Some(value)) => Some(value)
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("plan not found"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read plan: " + message),
        )
        return
      }
    }
  } else {
    None
  }
  let loaded_task = if task_id != "" {
    match state.store.get_task(task_id) {
      Ok(Some(value)) => Some(value)
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("task not found"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read task: " + message),
        )
        return
      }
    }
  } else {
    None
  }
  let loaded_run = if run_id != "" {
    match state.store.get_run(run_id) {
      Ok(Some(value)) => Some(value)
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_not_found("run not found"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read run: " + message),
        )
        return
      }
    }
  } else {
    None
  }
  let scope = if run_id != "" {
    "run"
  } else if task_id != "" {
    "task"
  } else if plan_id != "" {
    "plan"
  } else {
    "team"
  }
  let scope_id = if scope == "run" {
    run_id
  } else if scope == "task" {
    task_id
  } else if scope == "plan" {
    plan_id
  } else {
    team_id
  }
  // Resolve the Task chain where a Run/Task scope was requested, and check
  // every supplied scope against it rather than silently picking one.
  let resolved_task = if scope == "run" {
    let run = match loaded_run {
      Some(value) => value
      None => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("run scope is missing"),
        )
        return
      }
    }
    if task_id != "" && task_id != run.task_id {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("run.task_id does not match task_id"),
      )
      return
    }
    match state.store.get_task(run.task_id) {
      Ok(Some(value)) => Some(value)
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("run has no Task"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read run task: " + message),
        )
        return
      }
    }
  } else {
    loaded_task
  }
  let resolved_plan = if scope == "run" || scope == "task" {
    let task = match resolved_task {
      Some(value) => value
      None => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("scope has no Task"),
        )
        return
      }
    }
    if task.plan_id == "" {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("Task is not bound to a Plan"),
      )
      return
    }
    if plan_id != "" && plan_id != task.plan_id {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("task.plan_id does not match plan_id"),
      )
      return
    }
    match state.store.get_plan(task.plan_id) {
      Ok(Some(value)) => Some(value)
      Ok(None) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("Task Plan is missing"),
        )
        return
      }
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("cannot read Task Plan: " + message),
        )
        return
      }
    }
  } else {
    loaded_plan
  }
  let resolved_team_id = if scope == "run" || scope == "task" {
    let task = match resolved_task {
      Some(value) => value
      None => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("scope has no Task"),
        )
        return
      }
    }
    task.team_id
  } else if scope == "plan" {
    match resolved_plan {
      Some(value) => value.team_id
      None => ""
    }
  } else {
    team_id
  }
  if resolved_team_id == "" {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("budget scope is not bound to a Team"),
    )
    return
  }
  if team_id != "" && team_id != resolved_team_id {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("scope Team ids do not agree"),
    )
    return
  }
  let team = match loaded_team {
    Some(value) =>
      if value.id == resolved_team_id {
        value
      } else {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("scope Team ids do not agree"),
        )
        return
      }
    None =>
      match state.store.get_team(resolved_team_id) {
        Ok(Some(value)) => value
        Ok(None) => {
          state.mutex.release()
          team_rpc_error(
            state,
            sink,
            request,
            client_request_id,
            team_not_found("team not found"),
          )
          return
        }
        Err(message) => {
          state.mutex.release()
          team_rpc_error(
            state,
            sink,
            request,
            client_request_id,
            team_invalid("cannot read team: " + message),
          )
          return
        }
      }
  }
  if scope == "run" {
    let run = match loaded_run {
      Some(value) => value
      None => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_invalid("run scope is missing"),
        )
        return
      }
    }
    if run.team_id != team.id {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("run is not bound to the resolved Team"),
      )
      return
    }
  }
  let cap = if scope == "plan" {
    match resolved_plan {
      Some(value) => value.budget
      None => team.budget
    }
  } else if scope == "run" || scope == "task" {
    match resolved_task {
      Some(value) => value.budget
      None => team.budget
    }
  } else {
    team.budget
  }
  let reservations = match state.store.list_team_budget_reservations(team.id) {
    Ok(value) => value
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot list budget reservations: " + message),
      )
      return
    }
  }
  let scoped = team_reservations_for_scope(reservations, scope, scope_id)
  let (reserved, spent) = team_budget_components(scoped)
  let remaining = team_usage_remaining(cap, reserved, spent)
  let reservation_json : Array[@json.Json] = []
  for reservation in scoped {
    reservation_json.push(team_reservation_projection_json(reservation))
  }
  let result = @contracts.json_object([
    ("scope", @contracts.json_string(scope)),
    ("scope_id", @contracts.json_string(scope_id)),
    ("cap", team_budget_cap_json(cap)),
    ("reserved", reserved.to_json()),
    ("spent", spent.to_json()),
    ("remaining", remaining.to_json()),
    ("warning_percent", @contracts.json_int(team.budget.warning_percent)),
    ("reservations", @contracts.json_array(reservation_json)),
  ])
  state.mutex.release()
  send_machine_result(state, sink, request, client_request_id, result)
}

///|
/// Consume one answered `merge_conflict` Decision. S3a has no merge queue;
/// the first call consumes the Decision and registers the correlation id, and
/// repeats return the same id without a second event.
async fn handle_team_merge_retry(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  let team_id = match @contracts.team_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let plan_id = match @contracts.plan_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let plan_version = match @contracts.plan_version_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let node_id = match @contracts.node_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  let decision_id = match @contracts.decision_id_param(request.params) {
    Ok(value) => value
    Err(message) => {
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid(message),
      )
      return
    }
  }
  state.mutex.acquire()
  let team = match state.store.get_team(team_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("team not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read team: " + message),
      )
      return
    }
  }
  let plan = match state.store.get_plan(plan_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("plan not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read plan: " + message),
      )
      return
    }
  }
  if plan.team_id != team.id || plan.version != plan_version {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("plan scope does not match"),
    )
    return
  }
  let node = match @contracts.plan_node_by_id(plan, node_id) {
    Some(value) => value
    None => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("plan node not found"),
      )
      return
    }
  }
  if node.task_id == "" {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("plan node has no Task"),
    )
    return
  }
  let task = match state.store.get_task(node.task_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("task not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read task: " + message),
      )
      return
    }
  }
  if task.team_id != team.id || task.plan_id != plan.id {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("task scope does not match"),
    )
    return
  }
  let decision = match state.store.get_decision(decision_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_not_found("decision not found"),
      )
      return
    }
    Err(message) => {
      state.mutex.release()
      team_rpc_error(
        state,
        sink,
        request,
        client_request_id,
        team_invalid("cannot read decision: " + message),
      )
      return
    }
  }
  if decision.kind != @contracts.DECISION_KIND_MERGE_CONFLICT ||
    decision.status != @contracts.DECISION_STATUS_ANSWERED ||
    decision.option_id != @contracts.DECISION_OPTION_RETRY {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid(
        "decision must be an answered merge_conflict retry Decision",
      ),
    )
    return
  }
  if decision.team_id != team.id ||
    decision.plan_id != plan.id ||
    decision.plan_version != plan.version ||
    decision.plan_node_id != node.node_id {
    state.mutex.release()
    team_rpc_error(
      state,
      sink,
      request,
      client_request_id,
      team_invalid("decision scope does not match Team/Plan/node"),
    )
    return
  }
  let merge_id = "mrg_" + decision.id
  if decision.consumed_at == "" {
    let consumed_at = @contracts.format_rfc3339(@async.now())
    let consumed = { ..decision, consumed_at }
    let appended = state.append_decision_event(
      @contracts.EVENT_DECISION_CONSUMED,
      decision.id,
      @contracts.decision_payload(consumed),
      consumed,
    )
    match appended {
      Ok(_) => ()
      Err(message) => {
        state.mutex.release()
        team_rpc_error(
          state,
          sink,
          request,
          client_request_id,
          team_conflict("cannot consume decision: " + message),
        )
        return
      }
    }
  }
  let result = @contracts.json_object([
    ("task_id", @contracts.json_string(task.id)),
    ("merge_id", @contracts.json_string(merge_id)),
    ("state", @contracts.json_string("queued")),
  ])
  state.mutex.release()
  send_machine_result(state, sink, request, client_request_id, result)
}

// ---------------------------------------------------------------------------
// Dispatch
// ---------------------------------------------------------------------------

///|
/// Route one Team/Plan/Handoff/Review RPC. The caller has released the
/// dispatch mutex; each handler takes it for its own critical section.
async fn handle_team_rpc(
  state : HostState,
  sink : Sink,
  request : @contracts.RpcRequest,
  client_request_id : String,
) -> Unit {
  match request.method_name {
    @contracts.METHOD_TEAM_CREATE =>
      handle_team_create(state, sink, request, client_request_id)
    @contracts.METHOD_TEAM_GET =>
      handle_team_get(state, sink, request, client_request_id)
    @contracts.METHOD_TEAM_LIST =>
      handle_team_list(state, sink, request, client_request_id)
    @contracts.METHOD_TEAM_UPDATE =>
      handle_team_update(state, sink, request, client_request_id)
    @contracts.METHOD_TEAM_ARCHIVE =>
      handle_team_archive(state, sink, request, client_request_id)
    @contracts.METHOD_PLAN_PROPOSE =>
      handle_plan_propose(state, sink, request, client_request_id)
    @contracts.METHOD_PLAN_GET =>
      handle_plan_get(state, sink, request, client_request_id)
    @contracts.METHOD_PLAN_LIST =>
      handle_plan_list(state, sink, request, client_request_id)
    @contracts.METHOD_PLAN_WITHDRAW =>
      handle_plan_withdraw(state, sink, request, client_request_id)
    @contracts.METHOD_HANDOFF_SUBMIT =>
      handle_handoff_submit(state, sink, request, client_request_id)
    @contracts.METHOD_HANDOFF_GET =>
      handle_handoff_get(state, sink, request, client_request_id)
    @contracts.METHOD_HANDOFF_LIST =>
      handle_handoff_list(state, sink, request, client_request_id)
    @contracts.METHOD_HANDOFF_ACCEPT =>
      handle_handoff_accept(state, sink, request, client_request_id)
    @contracts.METHOD_HANDOFF_REJECT =>
      handle_handoff_reject(state, sink, request, client_request_id)
    @contracts.METHOD_REVIEW_GET =>
      handle_review_get(state, sink, request, client_request_id)
    @contracts.METHOD_REVIEW_REQUEST =>
      handle_review_request(state, sink, request, client_request_id)
    @contracts.METHOD_TEAM_RUN_STATUS =>
      handle_team_run_status(state, sink, request, client_request_id)
    @contracts.METHOD_BUDGET_GET =>
      handle_budget_get(state, sink, request, client_request_id)
    @contracts.METHOD_TEAM_MERGE_RETRY =>
      handle_team_merge_retry(state, sink, request, client_request_id)
    _ =>
      send_machine_error(
        state,
        sink,
        request,
        client_request_id,
        @contracts.method_not_found_error(request.method_name),
      )
  }
}
