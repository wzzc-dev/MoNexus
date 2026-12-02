///|
fn tm_test_json(text : String) -> @json.Json {
  @json.parse(text) catch {
    _ => abort("invalid test JSON")
  }
}

///|
fn tm_test_budget(
  cap_wall : Int64,
  cap_tokens : Int64,
  cap_cost : Int64,
  used_wall : Int64,
  used_tokens : Int64,
  used_cost : Int64,
) -> TeamBudgetView {
  {
    cap: @contracts.BudgetUsage::new(
      wall_ms=cap_wall,
      model_tokens=cap_tokens,
      cost_micros=cap_cost,
    ),
    reserved: @contracts.BudgetUsage::new(),
    spent: @contracts.BudgetUsage::new(
      wall_ms=used_wall,
      model_tokens=used_tokens,
      cost_micros=used_cost,
    ),
    remaining: @contracts.BudgetUsage::new(),
    warning_percent: 80,
  }
}

///|
fn tm_test_task(
  id : String,
  team_id : String,
  status : String,
  updated_at : String,
) -> @contracts.TaskRecord {
  let record = @contracts.TaskRecord::new(
    id~,
    title=id,
    goal=id,
    parent_id="",
    project_id="prj",
    agent_id="",
    workspace_id="wsp",
    verify=[],
    created_at="2026-01-01T00:00:00Z",
    status~,
    team_id~,
  )
  { ..record, updated_at, }
}

///|
fn tm_test_model(state : TeamState) -> Model {
  {
    ..Model::new(),
    page: Manage,
    manage_tab: ManageTeams,
    team: state,
  }
}

///|
test "Team budget percent covers all dimensions and unregistered is not zero" {
  let view = tm_test_budget(
    1_800_000L,
    120_000L,
    6_000_000L,
    1_296_000L,
    50_400L,
    1_840_000L,
  )
  assert_eq(view.percent(), 72)
  assert_true(view.registered())
  assert_eq(
    team_budget_numbers(view, English),
    "21m / 30m wall   ·   50k / 120k tok   ·   $1.84 / $6.00",
  )
  let unregistered = tm_test_budget(0L, 0L, 0L, 0L, 0L, 0L)
  assert_false(unregistered.registered())
  assert_eq(unregistered.percent(), 0)
  assert_eq(team_budget_numbers(unregistered, English), "Budget not registered")
}

///|
test "Team budget warns on each dimension independently" {
  let wall_only = tm_test_budget(
    100_000L,
    100_000L,
    100_000L,
    81_000L,
    0L,
    0L,
  )
  assert_eq(wall_only.percent(), 81)
  let token_only = tm_test_budget(
    100_000L,
    100_000L,
    100_000L,
    0L,
    85_000L,
    0L,
  )
  assert_eq(token_only.percent(), 85)
  let over = tm_test_budget(
    100_000L,
    100_000L,
    100_000L,
    120_000L,
    0L,
    0L,
  )
  assert_eq(over.percent(), 120)
}

///|
test "budget.get and team.run.status JSON stay honest on missing fields" {
  let budget_json = tm_test_json(
    "{\"cap\":{\"wall_ms\":1800000,\"model_tokens\":120000,\"cost_micros\":6000000},\"reserved\":{\"wall_ms\":0,\"model_tokens\":0,\"cost_micros\":0},\"spent\":{\"wall_ms\":1296000,\"model_tokens\":50400,\"cost_micros\":1840000},\"remaining\":{\"wall_ms\":504000,\"model_tokens\":69600,\"cost_micros\":4160000},\"warning_percent\":80}",
  )
  match parse_team_budget_result(budget_json) {
    Ok(view) => {
      assert_true(view.registered())
      assert_eq(view.percent(), 72)
      assert_eq(view.warning_percent, 80)
    }
    Err(message) => fail(message)
  }
  let status_json = tm_test_json(
    "{\"plan\":{\"plan_id\":\"pln_1\",\"plan_version\":2,\"status\":\"approved\",\"hash\":\"sha256:x\"},\"ready\":[\"tsk_1\"],\"running\":[\"tsk_2\"],\"blocked\":[{\"task_id\":\"tsk_3\",\"reason\":\"handoff_missing\"}]}",
  )
  match parse_team_run_status_result(status_json) {
    Ok(view) => {
      assert_eq(view.plan_id, "pln_1")
      assert_eq(view.plan_version, 2)
      assert_eq(view.ready, ["tsk_1"])
      assert_eq(view.running, ["tsk_2"])
      assert_eq(view.blocked.get("tsk_3"), Some("handoff_missing"))
    }
    Err(message) => fail(message)
  }
  match parse_team_run_status_result(tm_test_json("[]")) {
    Ok(_) => fail("an array is not a team.run.status result")
    Err(_) => ()
  }
}

///|
test "review.get parses its team projection without inventing a Review record" {
  let team = scene_team_state("demo").teams[0]
  let review_json = tm_test_json(
    "{\"review\":{\"team\":" +
    team.to_json().stringify() +
    ",\"tasks\":[],\"sections\":{}}}",
  )
  match parse_team_review_result(review_json) {
    Ok(review) => {
      assert_eq(review.team_id, "")
      assert_eq(review.team.name, "Fix CI")
      assert_true(review.plan is None)
      assert_eq(review.tasks.length(), 0)
      assert_false(review.stale)
    }
    Err(message) => fail(message)
  }
  match parse_team_review_result(tm_test_json("[]")) {
    Ok(_) => fail("an array is not a review.get result")
    Err(_) => ()
  }
}

///|
test "Plan approval resolves the Team-scoped pending Decision only" {
  let state = scene_team_state("plan")
  let plan = if state.plans.is_empty() {
    fail("scene Plan missing")
  } else {
    state.plans[0]
  }
  let proposed = {
    ..plan,
    status: @contracts.PLAN_STATUS_PROPOSED,
  }
  let state = {
    ..state,
    plans: [proposed],
    plan_version: proposed.version,
    decisions: scene_team_state("plan").decisions,
  }
  let model = tm_test_model(state)
  let pending = team_plan_decision(
    model.team.decisions,
    model.team.selected,
    proposed.id,
  )
  assert_true(pending is Some(_))
  assert_true(
    team_plan_decision(model.team.decisions, "tm_other", proposed.id) is None,
  )
  let (empty_reason, empty_commands) = update_full(model, TeamPlanApprove)
  assert_eq(empty_commands.length(), 0)
  assert_true(
    empty_reason.team.action_error.contains("confirmation"),
  )
  let confirmed = update(model, TeamActionText("approved after review"))
  let (approved, commands) = update_full(confirmed, TeamPlanApprove)
  assert_eq(commands.length(), 1)
  match commands[0] {
    TeamDecision(team_id, plan_id, decision_id, option_id, text) => {
      assert_eq(team_id, model.team.selected)
      assert_eq(plan_id, proposed.id)
      assert_eq(decision_id, match pending {
        Some(record) => record.id
        None => ""
      })
      assert_eq(option_id, "approve")
      assert_eq(text, "approved after review")
    }
    _ => fail("expected TeamDecision for Plan approval")
  }
  assert_true(approved.team.action_notice.contains("Approving"))
  let no_decision = tm_test_model({ ..state, decisions: [] })
  let (missing, missing_commands) = update_full(no_decision, TeamPlanApprove)
  assert_eq(missing_commands.length(), 0)
  assert_true(missing.team.action_error.contains("No pending"))
}

///|
test "Review Decision actions need a review_decision_id and text where required" {
  let state = scene_team_state("review")
  let review = match state.review {
    Some(value) => value
    None => fail("scene Review missing")
  }
  let model = tm_test_model(state)
  let (no_decision, no_commands) = update_full(model, TeamReviewApprove)
  assert_eq(no_commands.length(), 0)
  assert_true(no_decision.team.action_error.contains("Request Review"))
  let with_decision = tm_test_model({
    ..state,
    review: Some({ ..review, review_decision_id: "dec_review" }),
  })
  let (needs_text, needs_commands) = update_full(
    with_decision,
    TeamReviewRequestChanges,
  )
  assert_eq(needs_commands.length(), 0)
  assert_true(needs_text.team.action_error.contains("note"))
  let noted = update(with_decision, TeamActionText("please adjust"))
  let (changes, change_commands) = update_full(noted, TeamReviewRequestChanges)
  assert_eq(change_commands.length(), 1)
  match change_commands[0] {
    TeamDecision(team_id, plan_id, decision_id, option_id, text) => {
      assert_eq(team_id, state.selected)
      assert_eq(plan_id, review.plan_id)
      assert_eq(decision_id, "dec_review")
      assert_eq(option_id, "request_changes")
      assert_eq(text, "please adjust")
    }
    _ => fail("expected TeamDecision for Review")
  }
  assert_true(changes.team.action_notice.contains("Submitting"))
}

///|
test "Team selection clears cockpit-scoped projections and intents" {
  let state = scene_team_state("review")
  let model = tm_test_model(state)
  let (cleared, commands) = update_full(model, TeamSelect(""))
  assert_eq(commands.length(), 0)
  assert_eq(cleared.team.selected, "")
  assert_eq(cleared.team.plans.length(), 0)
  assert_eq(cleared.team.plan_version, 0)
  assert_true(cleared.team.review is None)
  assert_false(cleared.team.review_when_ready)
  assert_eq(cleared.team.review_plan_id, "")
  assert_false(cleared.team.review_open)
  assert_eq(cleared.team.selected_task, "")
  assert_eq(cleared.team.action_text, "")
}

///|
test "Team cockpit deep links navigate without creating a seventh route" {
  let model = Model::new()
  let (opened, commands) = update_full(
    model,
    TeamOpenNow("tm_1", TeamPlan, true, "pln_1"),
  )
  assert_true(opened.page == Manage)
  assert_true(opened.manage_tab == ManageTeams)
  assert_true(opened.team.tab == TeamPlan)
  assert_eq(opened.team.selected, "tm_1")
  assert_true(opened.team.review_when_ready)
  assert_eq(opened.team.review_plan_id, "pln_1")
  assert_eq(commands.length(), 6)
  let (task_opened, task_commands) = update_full(
    model,
    TeamOpenTask("tm_1", "tsk_1"),
  )
  assert_true(task_opened.page == Manage)
  assert_true(task_opened.team.tab == TeamWorkReview)
  assert_eq(task_opened.team.selected_task, "tsk_1")
  assert_eq(task_commands.length(), 6)
}

///|
test "Team Plan loading selects a requested version and opens Review once" {
  let state = scene_team_state("demo")
  let plan = if state.plans.is_empty() {
    fail("scene Plan missing")
  } else {
    state.plans[0]
  }
  let model = tm_test_model({
    ..state,
    plans: [],
    plan_version: 0,
    review_when_ready: true,
    review_plan_id: plan.id,
  })
  let (loaded, commands) = update_full(model, TeamPlansLoaded(plan.team_id, [plan]))
  assert_eq(loaded.team.plan_version, plan.version)
  assert_false(loaded.team.review_when_ready)
  assert_eq(loaded.team.review_plan_id, "")
  assert_true(loaded.team.review_open)
  assert_true(loaded.team.review_loading)
  assert_eq(commands.length(), 1)
  match commands[0] {
    TeamReviewGet(team_id, plan_id) => {
      assert_eq(team_id, plan.team_id)
      assert_eq(plan_id, plan.id)
    }
    _ => fail("expected TeamReviewGet")
  }
}

///|
test "Work tab prefetches Review evidence without opening the sheet" {
  let state = scene_team_state("plan")
  assert_true(state.review is None)
  let model = tm_test_model(state)
  let (opened, commands) = update_full(model, TeamTabSelect(TeamWorkReview))
  assert_true(opened.team.review_loading)
  assert_false(opened.team.review_open)
  assert_eq(commands.length(), 1)
  match commands[0] {
    TeamReviewPrefetch(team_id, plan_id) => {
      assert_eq(team_id, "tm_scene")
      assert_eq(plan_id, "pln_scene")
    }
    _ => fail("expected TeamReviewPrefetch")
  }
  let review = match scene_team_state("review").review {
    Some(value) => value
    None => fail("scene Review missing")
  }
  let (loaded, more) = update_full(opened, TeamReviewPrefetched(review))
  assert_true(loaded.team.review is Some(_))
  assert_false(loaded.team.review_open)
  assert_false(loaded.team.review_loading)
  assert_eq(more.length(), 0)
}

///|
test "Work-tab Plan load prefetches Review but does not open it" {
  let state = scene_team_state("plan")
  let plan = if state.plans.is_empty() {
    fail("scene Plan missing")
  } else {
    state.plans[0]
  }
  let model = tm_test_model({
    ..state,
    plans: [],
    plan_version: 0,
    review: None,
    tab: TeamWorkReview,
  })
  let (loaded, commands) = update_full(model, TeamPlansLoaded(plan.team_id, [plan]))
  assert_false(loaded.team.review_open)
  assert_true(loaded.team.review_loading)
  assert_eq(commands.length(), 1)
  match commands[0] {
    TeamReviewPrefetch(team_id, plan_id) => {
      assert_eq(team_id, plan.team_id)
      assert_eq(plan_id, plan.id)
    }
    _ => fail("expected TeamReviewPrefetch")
  }
}

///|
test "stale Review projections do not overwrite another Team" {
  let model = tm_test_model(scene_team_state("plan"))
  let review = match scene_team_state("review").review {
    Some(value) => value
    None => fail("scene Review missing")
  }
  let stale = { ..review, team_id: "tm_other", }
  let (loaded, _) = update_full(model, TeamReviewLoaded(stale))
  assert_true(loaded.team.review is None)
  let (prefetched, _) = update_full(model, TeamReviewPrefetched(stale))
  assert_true(prefetched.team.review is None)
}

///|
test "Ask Bot pre-fills one existing single-Bot Chat" {
  let bot = scene_team_bots()[0]
  let chat_record = @contracts.ChatRecord::new(
    id="chat_team",
    org_id="org_local",
    title="Planner chat",
    created_at="2026-01-01T00:00:00Z",
  )
  let chat = @contracts.ChatDetail::new(
    chat={ ..chat_record, updated_at: "2026-01-02T00:00:00Z" },
    participants=[
      @contracts.ChatParticipant::new(
        chat_id="chat_team",
        bot_id=bot.id,
        added_at="2026-01-01T00:00:00Z",
      ),
    ],
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([chat]),
  )
  let (next, commands) = update_full(
    model,
    TeamAskBot(bot.id, "Team context\nTask tsk_1"),
  )
  assert_true(next.page == Workroom)
  assert_eq(next.selected_chat, "chat_team")
  assert_true(next.agent.input.contains("Team context"))
  assert_eq(commands.length(), 1)
  match commands[0] {
    ChatGet(chat_id) => assert_eq(chat_id, "chat_team")
    _ => fail("expected ChatGet")
  }
}

///|
test "Ask Bot without a Chat opens the single-Bot new Chat composer" {
  let bot = scene_team_bots()[1]
  let model = update(Model::new(), BotsLoaded([bot]))
  let (next, commands) = update_full(
    model,
    TeamAskBot(bot.id, "Team context\nHandoff hnd_1"),
  )
  assert_true(next.page == Workroom)
  assert_true(next.composing_new_chat)
  assert_eq(next.chat_draft.bot_id, bot.id)
  assert_true(next.agent.input.contains("Handoff hnd_1"))
  assert_eq(commands.length(), 5)
}

///|
test "Tasks can be filtered by Team and by unassigned" {
  let a = tm_test_task(
    "tsk_a",
    "tm_a",
    @contracts.TASK_STATUS_READY,
    "2026-01-01T00:00:00Z",
  )
  let b = tm_test_task(
    "tsk_b",
    "",
    @contracts.TASK_STATUS_RUNNING,
    "2026-01-02T00:00:00Z",
  )
  let c = tm_test_task(
    "tsk_c",
    "tm_b",
    @contracts.TASK_STATUS_BLOCKED,
    "2026-01-03T00:00:00Z",
  )
  assert_eq(tasks_for_team_filter([a, b, c], "").length(), 3)
  assert_eq(
    tasks_for_team_filter([a, b, c], "tm_a").map(fn(task) { task.id }),
    ["tsk_a"],
  )
  assert_eq(
    tasks_for_team_filter([a, b, c], TASK_TEAM_FILTER_UNASSIGNED)
    .map(fn(task) { task.id }),
    ["tsk_b"],
  )
  assert_true(task_matches_team_filter(a, "tm_a"))
  assert_false(task_matches_team_filter(a, "tm_b"))
}

///|
test "Team task sorting puts attention before active before planned" {
  let planned = tm_test_task(
    "tsk_planned",
    "tm_a",
    @contracts.TASK_STATUS_PLANNED,
    "2026-01-03T00:00:00Z",
  )
  let ready = tm_test_task(
    "tsk_ready",
    "tm_a",
    @contracts.TASK_STATUS_READY,
    "2026-01-01T00:00:00Z",
  )
  let blocked = tm_test_task(
    "tsk_blocked",
    "tm_a",
    @contracts.TASK_STATUS_BLOCKED,
    "2026-01-02T00:00:00Z",
  )
  let done = tm_test_task(
    "tsk_done",
    "tm_a",
    @contracts.TASK_STATUS_SUCCEEDED,
    "2026-01-04T00:00:00Z",
  )
  assert_eq(
    team_tasks_sorted([planned, done, ready, blocked])
    .map(fn(task) { task.id }),
    ["tsk_blocked", "tsk_ready", "tsk_planned", "tsk_done"],
  )
}

///|
test "Team membership is Bot-only and role labels stay display-only" {
  let state = scene_team_state("demo")
  let team = state.teams[0]
  let lead = scene_team_bots()[0]
  let worker = scene_team_bots()[1]
  assert_eq(teams_for_bot([team], lead.id).length(), 1)
  assert_eq(teams_for_bot([team], worker.id).length(), 1)
  assert_eq(teams_for_bot([team], "bot_missing").length(), 0)
  assert_eq(team_role_for_bot(team, lead.id), "Lead")
  assert_eq(team_role_for_bot(team, worker.id), "Worker")
  assert_eq(teams_for_bot([team], "").length(), 0)
}

///|
test "Team lists sort by updated time and Task helpers preserve Team scope" {
  let team = scene_team_state("demo").teams[0]
  let older = { ..team, id: "tm_old", updated_at: "2026-01-01T00:00:00Z" }
  let newer = { ..team, id: "tm_new", updated_at: "2026-01-03T00:00:00Z" }
  assert_eq(
    teams_sorted([older, newer]).map(fn(record) { record.id }),
    ["tm_new", "tm_old"],
  )
  let task = tm_test_task(
    "tsk_1",
    "tm_new",
    @contracts.TASK_STATUS_READY,
    "2026-01-01T00:00:00Z",
  )
  assert_eq(team_tasks_for([task], "tm_new").length(), 1)
  assert_eq(team_tasks_for([task], "tm_old").length(), 0)
  assert_eq(team_name_or_id([team], team.id), "Fix CI")
  assert_eq(team_name_or_id([team], "tm_missing"), "tm_missing")
}

///|
test "Review summary helpers count verified Evidence and accepted Handoff" {
  let review = match scene_team_state("review").review {
    Some(value) => value
    None => fail("scene Review missing")
  }
  assert_eq(team_review_succeeded(review), 3)
  assert_eq(team_review_verified(review), 3)
  assert_eq(team_review_handoffs_accepted(review), 2)
  assert_eq(team_review_blocking_questions(review), 0)
  assert_true(team_review_can_submit(review))
  let stale = { ..review, stale: true }
  assert_false(team_review_can_submit(stale))
  let not_ready = { ..review, state: "not_ready" }
  assert_false(team_review_can_submit(not_ready))
}

///|
test "Team cockpit keyboard commands are scoped to the cockpit" {
  let state = scene_team_state("demo")
  let cockpit = tm_test_model(state)
  assert_eq(team_cockpit_commands(cockpit).length(), 4)
  let review_open = tm_test_model({ ..state, review_open: true })
  assert_eq(team_cockpit_commands(review_open).length(), 5)
  let elsewhere = { ..Model::new(), page: Tasks, manage_tab: ManageTeams }
  assert_eq(team_cockpit_commands(elsewhere).length(), 0)
  let directory = tm_test_model({ ..TeamState::new(), selected: "" })
  assert_eq(team_cockpit_commands(directory).length(), 0)
}
