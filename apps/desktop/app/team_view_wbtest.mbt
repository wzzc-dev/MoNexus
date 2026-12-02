///|
fn tv_test_harness(model : Model) -> @test_support.WidgetHarness {
  @test_support.WidgetHarness::from_program(
    program=@moui.Program::new_with_environment(
      init=() => (model, @moui.Effect::none()),
      update=(current, msg) => {
        (update(current, msg), @moui.Effect::none())
      },
      view=(model, environment) => view(model, environment),
    ),
    width=1280.0,
    height=800.0,
  )
}

///|
fn tv_has_contains(
  harness : @test_support.WidgetHarness,
  text : String,
) -> Bool {
  harness.commands().any(fn(command) {
    command is @core.DrawCommand::DrawText({ text: value, .. }) &&
    value.contains(text)
  })
}

///|
test "Team cockpit lives under Manage and exposes Plan / Work & Review" {
  @env.set_env_var("MONEXUS_LANG", "en")
  @env.set_env_var("MONEXUS_SCENE_PAGE", "teams")
  @env.set_env_var("MONEXUS_SCENE_TEAM", "demo")
  defer @env.unset_env_var("MONEXUS_LANG")
  defer @env.unset_env_var("MONEXUS_SCENE_PAGE")
  defer @env.unset_env_var("MONEXUS_SCENE_TEAM")
  let harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  assert_true(harness.has_text("Manage / Teams / Fix CI"))
  assert_true(harness.has_text("Plan"))
  assert_true(harness.has_text("Work & Review"))
  assert_true(tv_has_contains(harness, "21m / 30m wall"))
  assert_true(harness.has_text("Workers"))
  assert_true(tv_has_contains(harness, "handoff_missing"))
  assert_true(harness.has_text("Ask Bot"))
  assert_true(harness.has_text("Fix the failing test"))
  assert_false(harness.has_text("New destination"))
}

///|
test "Team Plan tab shows the immutable Plan, approval state and Ask Lead" {
  @env.set_env_var("MONEXUS_LANG", "en")
  @env.set_env_var("MONEXUS_SCENE_PAGE", "teams")
  @env.set_env_var("MONEXUS_SCENE_TEAM", "plan")
  defer @env.unset_env_var("MONEXUS_LANG")
  defer @env.unset_env_var("MONEXUS_SCENE_PAGE")
  defer @env.unset_env_var("MONEXUS_SCENE_TEAM")
  let harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  assert_true(tv_has_contains(harness, "Plan DAG"))
  assert_true(harness.has_text("Fix the failing test"))
  assert_true(harness.has_text("Approved"))
  assert_true(harness.has_text("Ask Lead"))
  assert_true(harness.has_text("Plan review"))
}

///|
test "Review sheet keeps Review as a projection with close and decision actions" {
  @env.set_env_var("MONEXUS_LANG", "en")
  @env.set_env_var("MONEXUS_SCENE_PAGE", "teams")
  @env.set_env_var("MONEXUS_SCENE_TEAM", "review")
  defer @env.unset_env_var("MONEXUS_LANG")
  defer @env.unset_env_var("MONEXUS_SCENE_PAGE")
  defer @env.unset_env_var("MONEXUS_SCENE_TEAM")
  let harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  assert_true(harness.has_text("Review · Fix CI"))
  assert_true(harness.has_text("3/3 Task succeeded"))
  assert_true(harness.has_text("3/3 Evidence verified"))
  assert_true(harness.has_text("2/2 Handoff accepted"))
  assert_true(harness.has_text("Diff"))
  assert_true(harness.has_text("Handoff chain"))
  assert_true(harness.has_text("Request Review"))
  harness.tap_text("Close")
  assert_false(harness.has_text("Review · Fix CI"))
  assert_true(harness.has_text("Work & Review"))
}

///|
test "Team directory has an honest empty state" {
  @env.set_env_var("MONEXUS_LANG", "en")
  @env.set_env_var("MONEXUS_SCENE_TEAM", "off")
  defer @env.unset_env_var("MONEXUS_LANG")
  defer @env.unset_env_var("MONEXUS_SCENE_TEAM")
  let model = {
    ..Model::new(),
    page: Manage,
    manage_tab: ManageTeams,
    team: { ..TeamState::new(), teams_loaded: true },
  }
  let harness = tv_test_harness(model)
  assert_true(harness.has_text("No Teams yet"))
  assert_true(tv_has_contains(harness, "Lead Bot"))
  assert_true(harness.has_text("Refresh"))
}

///|
test "Tasks page exposes Team filter chips and Team context on Task rows" {
  @env.set_env_var("MONEXUS_LANG", "en")
  @env.set_env_var("MONEXUS_SCENE_TEAM", "off")
  defer @env.unset_env_var("MONEXUS_LANG")
  defer @env.unset_env_var("MONEXUS_SCENE_TEAM")
  let state = scene_team_state("review")
  let tasks = match state.review {
    Some(review) => review.tasks
    None => []
  }
  let model = {
    ..Model::new(),
    page: Tasks,
    team: state,
    task: { ..TaskState::new(), tasks, },
  }
  let harness = tv_test_harness(model)
  assert_true(harness.has_text("Team filter"))
  assert_true(harness.has_text("Fix CI"))
  assert_true(harness.has_text("Unassigned"))
  assert_true(tv_has_contains(harness, "Team Fix CI"))
  assert_true(harness.has_text("Open Team"))
}

///|
test "Inbox Team Decisions link straight to the Team cockpit" {
  @env.set_env_var("MONEXUS_LANG", "en")
  @env.set_env_var("MONEXUS_SCENE_TEAM", "off")
  defer @env.unset_env_var("MONEXUS_LANG")
  defer @env.unset_env_var("MONEXUS_SCENE_TEAM")
  let state = scene_team_state("demo")
  let decision = if state.decisions.is_empty() {
    fail("scene Decision missing")
  } else {
    state.decisions[0]
  }
  let model = {
    ..Model::new(),
    page: Inbox,
    team: state,
    inbox: { ..InboxState::new(), decisions: [decision] },
  }
  let harness = tv_test_harness(model)
  assert_true(tv_has_contains(harness, " · Team Fix CI"))
  assert_true(harness.has_text("Open Team"))
}

///|
test "Bot page and Workroom show factual Team membership" {
  @env.set_env_var("MONEXUS_LANG", "en")
  @env.set_env_var("MONEXUS_SCENE_PAGE", "bot")
  @env.set_env_var("MONEXUS_SCENE_TEAM", "demo")
  defer @env.unset_env_var("MONEXUS_LANG")
  defer @env.unset_env_var("MONEXUS_SCENE_PAGE")
  defer @env.unset_env_var("MONEXUS_SCENE_TEAM")
  let bot_harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  assert_true(bot_harness.has_text("Teams"))
  assert_true(bot_harness.has_text("Fix CI"))
  assert_true(tv_has_contains(bot_harness, "Lead"))
  @env.set_env_var("MONEXUS_SCENE_PAGE", "workroom")
  let workroom_harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  assert_true(workroom_harness.has_text("Fix CI"))
  assert_true(workroom_harness.has_text("Teams"))
}
