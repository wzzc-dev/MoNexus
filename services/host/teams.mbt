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
    Ok(_) => None
    Err(message) => Some(team_not_found(message))
  }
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
  let outcome = state.append_team_update_event(
    @contracts.EVENT_TEAM_UPDATED,
    "team/" + team_id,
    updated.to_json(),
    updated,
    expected_version,
  )
  state.mutex.release()
  match outcome {
    Ok(@contracts.TeamApplied) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.team_result(updated),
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
  )
  let plan = { ..base, hash: @contracts.plan_compute_hash(base) }
  let issues = @contracts.plan_validate(plan, team)
  for issue in @contracts.plan_validate_version_chain(plan, previous) {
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
    Ok(_) =>
      send_machine_result(
        state,
        sink,
        request,
        client_request_id,
        @contracts.handoff_result(accepted),
      )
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
  let result = @contracts.review_result(
    team,
    plan,
    tasks,
    runs,
    handoffs,
    decisions,
  )
  state.mutex.release()
  send_machine_result(state, sink, request, client_request_id, result)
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
  let review_hash = @contracts.review_compute_hash(
    team,
    Some(plan),
    tasks,
    runs,
    handoffs,
    decisions,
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
  let task_ids : Map[String, String] = Map([])
  for node in plan.nodes {
    task_ids.set(node.node_id, @contracts.new_id("tsk", now))
  }
  let tasks : Array[@contracts.TaskRecord] = []
  for node in plan.nodes {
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
    tasks.push(
      @contracts.TaskRecord::new(
        id=task_id,
        title=node.title,
        goal=node.goal,
        parent_id="",
        project_id=team.project_id,
        agent_id="",
        workspace_id="",
        verify=[],
        status=@contracts.TASK_STATUS_PLANNED,
        team_id=team.id,
        plan_id=plan.id,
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
    superseded_plans,
    answered,
  )
  state.mutex.release()
  match appended {
    Ok(_) => {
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
