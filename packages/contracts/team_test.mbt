///|
/// Team Lite contract tests: pure validation, DAG safety, Handoff gates and
/// byte-compatible Task/Run JSON when no Team fields are present.

fn team_test_budget() -> BudgetPolicy {
  BudgetPolicy::new(
    wall_ms=1_800_000L,
    model_tokens=100_000L,
    cost_micros=2_000_000L,
  )
}

fn team_test_team() -> TeamRecord {
  TeamRecord::new(
    id="tm_01TEST00000000000000000000",
    org_id=ORG_LOCAL,
    project_id="prj_01TEST00000000000000000000",
    name="Fix CI",
    goal="Reproduce, fix and verify the failing CI job.",
    lead_bot_id="bot_lead",
    member_bot_ids=["bot_lead", "bot_builder", "bot_reviewer"],
    budget=team_test_budget(),
    policy=TeamPolicy::new(),
    created_at="2026-12-01T00:00:00Z",
  )
}

fn team_test_nodes() -> Array[PlanNode] {
  [
    PlanNode::new(
      node_id="n1",
      title="Reproduce",
      goal="Capture the failing test output.",
      assignee_bot_id="bot_lead",
      depends_on=[],
      acceptance=["failure log attached"],
      evidence_required=["repro command output"],
      budget=BudgetPolicy::new(
        wall_ms=300_000L,
        model_tokens=10_000L,
        cost_micros=200_000L,
      ),
    ),
    PlanNode::new(
      node_id="n2",
      title="Fix",
      goal="Repair the failing helper.",
      assignee_bot_id="bot_builder",
      depends_on=["n1"],
      acceptance=["48 tests pass"],
      evidence_required=["moon test output"],
      budget=BudgetPolicy::new(
        wall_ms=900_000L,
        model_tokens=50_000L,
        cost_micros=1_000_000L,
      ),
      handoff_required=true,
    ),
    PlanNode::new(
      node_id="n3",
      title="Verify",
      goal="Independently re-run the suite.",
      assignee_bot_id="bot_reviewer",
      depends_on=["n2"],
      acceptance=["independent 48/48"],
      evidence_required=["independent test output"],
      budget=BudgetPolicy::new(
        wall_ms=300_000L,
        model_tokens=10_000L,
        cost_micros=200_000L,
      ),
      handoff_required=true,
    ),
  ]
}

fn team_test_plan() -> PlanRecord {
  let plan = PlanRecord::new(
    id="pln_01TEST00000000000000000000",
    team_id="tm_01TEST00000000000000000000",
    version=1,
    goal="Reproduce, fix and verify.",
    nodes=team_test_nodes(),
    edges=[
      PlanEdge::new(from_node_id="n1", to_node_id="n2"),
      PlanEdge::new(from_node_id="n2", to_node_id="n3"),
    ],
    budget=team_test_budget(),
    risk=TEAM_RISK_MEDIUM,
    created_by_bot_id="bot_lead",
    created_at="2026-12-01T00:00:01Z",
  )
  { ..plan, hash: plan_compute_hash(plan) }
}

fn team_test_handoff(status : String) -> HandoffRecord {
  let handoff = HandoffRecord::new(
    id="hnd_01TEST00000000000000000000",
    team_id="tm_01TEST00000000000000000000",
    plan_id="pln_01TEST00000000000000000000",
    from_task_id="tsk_repro",
    to_task_id="tsk_fix",
    from_bot_id="bot_lead",
    to_bot_id="bot_builder",
    summary="Captured the red CI log and the two compiler errors.",
    verification=HandoffVerification::new(
      status=HANDOFF_VERIFICATION_VERIFIED,
      evidence_ids=["evd_repro"],
      commands=["moon test"],
      verified_at="2026-12-01T00:01:00Z",
    ),
    artifact_refs=["art_ci_log"],
    constraints=["do not change unrelated tests"],
    status~,
    created_at="2026-12-01T00:02:00Z",
  )
  { ..handoff, hash: handoff_compute_hash(handoff) }
}

///|
test "team contract has stable prefixes and round-trips" {
  assert_true(new_team_id(0L).has_prefix("tm_"))
  assert_true(new_team_plan_id(0L).has_prefix("pln_"))
  assert_true(new_handoff_id(0L).has_prefix("hnd_"))
  assert_true(new_budget_reservation_id(0L).has_prefix("brs_"))
  let team = team_test_team()
  assert_true(team_validate_ok(team))
  let parsed_team = team_from_json(team.to_json())
  match parsed_team {
    Some(value) => {
      assert_eq(value.id, team.id)
      assert_eq(value.member_bot_ids.length(), 3)
      assert_eq(value.budget.wall_ms, 1_800_000L)
      assert_eq(value.policy.max_workers, 4)
    }
    None => fail("team JSON did not round-trip")
  }
  let plan = team_test_plan()
  assert_true(plan_validate_ok(plan, team))
  let parsed_plan = plan_from_json(plan.to_json())
  match parsed_plan {
    Some(value) => {
      assert_eq(value.nodes.length(), 3)
      assert_eq(value.hash, plan.hash)
      assert_eq(value.nodes[1].depends_on[0], "n1")
    }
    None => fail("plan JSON did not round-trip")
  }
}

///|
fn team_test_plan_with_verify(commands : Array[String]) -> PlanRecord {
  let plan = team_test_plan()
  let nodes = plan.nodes.map(fn(node) {
    if node.node_id == "n1" {
      { ..node, verify: commands }
    } else {
      node
    }
  })
  let unhashed = { ..plan, nodes, hash: "" }
  { ..unhashed, hash: plan_compute_hash(unhashed) }
}

///|
test "plan node verify round-trips and is omitted when empty" {
  let plan = team_test_plan()
  let plain_node_json = plan.nodes[0].to_json().stringify()
  assert_true(!plain_node_json.contains("\"verify\""))
  match plan_from_json(plan.to_json()) {
    Some(value) => assert_eq(value.nodes[0].verify.length(), 0)
    None => fail("plan without verify did not round-trip")
  }
  let verified = team_test_plan_with_verify(["moon test", "sh -c 'grep -q red ci.log'"])
  assert_true(verified.nodes[0].to_json().stringify().contains("\"verify\""))
  match plan_from_json(verified.to_json()) {
    Some(value) => {
      assert_eq(value.nodes[0].verify.length(), 2)
      assert_eq(value.nodes[0].verify[1], "sh -c 'grep -q red ci.log'")
      assert_eq(value.hash, verified.hash)
    }
    None => fail("plan with verify did not round-trip")
  }
}

///|
test "legacy plan without verify keeps its canonical hash" {
  let legacy = team_test_plan()
  let parsed = match plan_from_json(legacy.to_json()) {
    Some(value) => value
    None => fail("legacy plan did not parse")
  }
  assert_eq(parsed.nodes[0].verify.length(), 0)
  assert_eq(
    plan_compute_hash(parsed),
    "sha256:6a19337a00365f58cc5b6420c10c9a5b18fde241d5de0da2a9ba7941cab25497",
  )
  let verified = team_test_plan_with_verify(["moon test"])
  assert_true(plan_compute_hash(verified) != plan_compute_hash(legacy))
}

///|
test "plan rejects blank, oversized and credential verify commands" {
  let team = team_test_team()
  let blank = team_test_plan_with_verify(["  "])
  let mut blank_seen = false
  for issue in plan_validate(blank, team) {
    if issue.contains("verify contains an empty entry") {
      blank_seen = true
    }
  }
  assert_true(blank_seen)

  let too_many_commands : Array[String] = []
  for _ in 0..<9 {
    too_many_commands.push("true")
  }
  let too_many = team_test_plan_with_verify(too_many_commands)
  let mut too_many_seen = false
  for issue in plan_validate(too_many, team) {
    if issue.contains("verify exceeds") {
      too_many_seen = true
    }
  }
  assert_true(too_many_seen)

  let too_long = team_test_plan_with_verify([webhook_test_repeat('x', 1001)])
  let mut too_long_seen = false
  for issue in plan_validate(too_long, team) {
    if issue.contains("verify command is too long") {
      too_long_seen = true
    }
  }
  assert_true(too_long_seen)

  let secret = team_test_plan_with_verify(["curl -H 'token=sk-live-secret-value'"])
  let mut secret_seen = false
  for issue in plan_validate(secret, team) {
    if issue.contains("credential-shaped") {
      secret_seen = true
    }
  }
  assert_true(secret_seen)
}

///|
test "plan node parser rejects malformed verify JSON" {
  let missing = json_object([("node_id", json_string("n1"))])
  match plan_node_from_json(missing) {
    Some(value) => assert_eq(value.verify.length(), 0)
    None => fail("missing verify must default to an empty array")
  }
  let wrong_type = json_object([
    ("node_id", json_string("n1")),
    ("verify", json_string("moon test")),
  ])
  assert_true(
    match plan_node_from_json(wrong_type) {
      None => true
      Some(_) => false
    },
  )
  let wrong_item = json_object([
    ("node_id", json_string("n1")),
    ("verify", json_array([json_int(1)])),
  ])
  assert_true(
    match plan_node_from_json(wrong_item) {
      None => true
      Some(_) => false
    },
  )
}

///|
test "plan rejects cycles and cross-Bot dependencies without Handoff" {
  let team = team_test_team()
  let cyclic = PlanRecord::new(
    id="pln_01TEST00000000000000000001",
    team_id=team.id,
    version=1,
    goal="cycle",
    nodes=[
      PlanNode::new(
        node_id="n1",
        title="a",
        goal="a",
        assignee_bot_id="bot_lead",
        depends_on=["n2"],
        acceptance=["a"],
        evidence_required=["a"],
        budget=BudgetPolicy::new(
          wall_ms=10L,
          model_tokens=0L,
          cost_micros=0L,
        ),
      ),
      PlanNode::new(
        node_id="n2",
        title="b",
        goal="b",
        assignee_bot_id="bot_lead",
        depends_on=["n1"],
        acceptance=["b"],
        evidence_required=["b"],
        budget=BudgetPolicy::new(
          wall_ms=10L,
          model_tokens=0L,
          cost_micros=0L,
        ),
      ),
    ],
    edges=[
      PlanEdge::new(from_node_id="n1", to_node_id="n2"),
      PlanEdge::new(from_node_id="n2", to_node_id="n1"),
    ],
    budget=team_test_budget(),
    risk=TEAM_RISK_LOW,
    created_by_bot_id="bot_lead",
    created_at="2026-12-01T00:00:00Z",
  )
  let issues = plan_validate(cyclic, team)
  assert_true(!issues.is_empty())
  let mut cycle_seen = false
  for issue in issues {
    if issue.contains("cycle") {
      cycle_seen = true
    }
  }
  assert_true(cycle_seen)
  let plan = team_test_plan()
  let no_handoff = PlanRecord::new(
    id=plan.id,
    team_id=plan.team_id,
    version=1,
    goal=plan.goal,
    nodes=plan.nodes.map(fn(node) { { ..node, handoff_required: false } }),
    edges=plan.edges,
    budget=plan.budget,
    risk=plan.risk,
    created_by_bot_id=plan.created_by_bot_id,
    created_at=plan.created_at,
  )
  let mut cross_bot_seen = false
  for issue in plan_validate(no_handoff, team) {
    if issue.contains("cross-Bot") {
      cross_bot_seen = true
    }
  }
  assert_true(cross_bot_seen)
}

///|
test "plan rejects missing acceptance, evidence and oversize budgets" {
  let team = team_test_team()
  let node = PlanNode::new(
    node_id="n1",
    title="only node",
    goal="work",
    assignee_bot_id="bot_lead",
    depends_on=[],
    acceptance=[],
    evidence_required=[],
    budget=BudgetPolicy::new(
      wall_ms=3_000_000L,
      model_tokens=10L,
      cost_micros=10L,
    ),
  )
  let plan = PlanRecord::new(
    id="pln_01TEST00000000000000000002",
    team_id=team.id,
    version=1,
    goal="work",
    nodes=[node],
    edges=[],
    budget=BudgetPolicy::new(
      wall_ms=100_000L,
      model_tokens=10L,
      cost_micros=10L,
    ),
    risk=TEAM_RISK_LOW,
    created_by_bot_id="bot_lead",
    created_at="2026-12-01T00:00:00Z",
  )
  let issues = plan_validate(plan, team)
  let mut acceptance_seen = false
  let mut evidence_seen = false
  let mut budget_seen = false
  for issue in issues {
    if issue.contains("acceptance") {
      acceptance_seen = true
    }
    if issue.contains("evidence_required") {
      evidence_seen = true
    }
    if issue.contains("budget") {
      budget_seen = true
    }
  }
  assert_true(acceptance_seen)
  assert_true(evidence_seen)
  assert_true(budget_seen)
}

///|
test "plan rejects blank acceptance and evidence entries" {
  let team = team_test_team()
  let plan = team_test_plan()
  let nodes = plan.nodes.map(fn(node) {
    if node.node_id == "n1" {
      { ..node, acceptance: ["  "], evidence_required: [""] }
    } else {
      node
    }
  })
  let unhashed = { ..plan, nodes, hash: "" }
  let blank = { ..unhashed, hash: plan_compute_hash(unhashed) }
  let issues = plan_validate(blank, team)
  let mut acceptance_seen = false
  let mut evidence_seen = false
  for issue in issues {
    if issue.contains("acceptance contains an empty entry") {
      acceptance_seen = true
    }
    if issue.contains("evidence_required contains an empty entry") {
      evidence_seen = true
    }
  }
  assert_true(acceptance_seen)
  assert_true(evidence_seen)
}

///|
test "handoff gates blocking questions, secrets and verification" {
  let verified = team_test_handoff(HANDOFF_STATUS_SUBMITTED)
  assert_true(handoff_validate_ok(verified))
  assert_true(handoff_can_accept(verified))
  let blocking = {
    ..verified,
    open_questions: [
      HandoffOpenQuestion::new(
        text="Which test owns this helper?",
        blocking=true,
      ),
    ],
  }
  let blocking = { ..blocking, hash: handoff_compute_hash(blocking) }
  assert_true(handoff_validate_ok(blocking))
  assert_true(!handoff_can_accept(blocking))
  let unverified = {
    ..verified,
    verification: HandoffVerification::new(
      status=HANDOFF_VERIFICATION_UNVERIFIED,
      evidence_ids=[],
      commands=[],
    ),
  }
  let unverified = {
    ..unverified,
    hash: handoff_compute_hash(unverified),
  }
  assert_true(!handoff_can_accept(unverified))
  let secret = { ..verified, summary: "token=sk-live-secret-value" }
  let secret = { ..secret, hash: handoff_compute_hash(secret) }
  assert_true(!handoff_validate_ok(secret))
}

///|
test "ordinary task and run JSON stay free of Team-only keys" {
  let task = TaskRecord::new(
    id="tsk_plain",
    title="plain",
    goal="plain",
    parent_id="",
    project_id="prj_plain",
    agent_id="",
    workspace_id="",
    verify=[],
    created_at="2026-12-01T00:00:00Z",
  )
  assert_true(!task.to_json().stringify().contains("team_id"))
  let team_task = {
    ..task,
    team_id: "tm_01TEST00000000000000000000",
    plan_id: "pln_01TEST00000000000000000000",
    plan_node_id: "n1",
    assignee_bot_id: "bot_lead",
  }
  assert_true(team_task.to_json().stringify().contains("\"team_id\""))
  let parsed = task_from_json(team_task.to_json())
  match parsed {
    Some(value) => {
      assert_eq(value.team_id, team_task.team_id)
      assert_eq(value.plan_node_id, "n1")
    }
    None => fail("team task did not round-trip")
  }
  let run = RunRecord::new(
    id="run_plain",
    task_id="tsk_plain",
    agent_id="",
    machine_id="",
    workspace_id="",
    worktree_id="",
    mode=RUN_MODE_COMMAND,
    command="true",
    prompt="",
    idempotency_key="plain",
    created_at="2026-12-01T00:00:00Z",
  )
  assert_true(!run.to_json().stringify().contains("team_id"))
  let team_run = {
    ..run,
    team_id: "tm_01TEST00000000000000000000",
    plan_id: "pln_01TEST00000000000000000000",
    plan_node_id: "n1",
    budget_reservation_id: "brs_01TEST00000000000000000000",
  }
  assert_true(team_run.to_json().stringify().contains("budget_reservation_id"))
  let parsed_run = run_from_json(team_run.to_json())
  match parsed_run {
    Some(value) => assert_eq(value.budget_reservation_id, "brs_01TEST00000000000000000000")
    None => fail("team run did not round-trip")
  }
}

///|
test "plan hash is stable when node task ids are materialized" {
  let plan = team_test_plan()
  let approved = {
    ..plan,
    status: PLAN_STATUS_APPROVED,
    nodes: plan.nodes.map(
      fn(node) { { ..node, task_id: "tsk_" + node.node_id } },
    ),
  }
  assert_eq(plan_compute_hash(approved), plan.hash)
  assert_true(plan_validate_ok(approved, team_test_team()))
}

///|
test "decision team scope round-trips without changing old JSON" {
  let plain = DecisionRecord::new(
    id="dec_plain",
    kind=DECISION_KIND_QUESTION,
    title="plain",
    detail="plain",
    session_id="",
    agent_id="",
    options=[],
    created_at="2026-12-01T00:00:00Z",
  )
  assert_true(!plain.to_json().stringify().contains("team_id"))
  let scoped = plain.with_team_scope(
    team_id="tm_01TEST00000000000000000000",
    plan_id="pln_01TEST00000000000000000000",
    plan_hash="sha256:plan",
    review_hash="sha256:review",
    plan_version=2,
    plan_node_id="n1",
  )
  assert_true(scoped.to_json().stringify().contains("\"plan_hash\""))
  assert_true(scoped.to_json().stringify().contains("\"plan_node_id\""))
  match decision_from_json(scoped.to_json()) {
    Some(value) => {
      assert_eq(value.team_id, scoped.team_id)
      assert_eq(value.plan_id, scoped.plan_id)
      assert_eq(value.review_hash, scoped.review_hash)
      assert_eq(value.plan_version, 2)
      assert_eq(value.plan_node_id, "n1")
    }
    None => fail("scoped Decision did not round-trip")
  }
}

///|
test "review hash binds the exact projection snapshot" {
  let team = team_test_team()
  let plan = team_test_plan()
  let empty_hash = review_compute_hash(team, Some(plan), [], [], [], [])
  let same_hash = review_compute_hash(team, Some(plan), [], [], [], [])
  assert_eq(empty_hash, same_hash)
  let snapshot = json_object([
    ("evidence", json_array([])),
    ("artifacts", json_array([])),
    ("worktrees", json_array([])),
    (
      "budget",
      json_object([
        ("cap", json_object([])),
        ("reserved", json_object([])),
        ("spent", json_object([])),
        ("remaining", json_object([])),
        ("warning_percent", json_int(80)),
      ]),
    ),
  ])
  let snapshot_hash = review_compute_hash_with_snapshot(
    team,
    Some(plan),
    [],
    [],
    [],
    [],
    snapshot,
  )
  let same_snapshot_hash = review_compute_hash_with_snapshot(
    team,
    Some(plan),
    [],
    [],
    [],
    [],
    snapshot,
  )
  assert_eq(snapshot_hash, same_snapshot_hash)
  assert_true(snapshot_hash != empty_hash)
  let task = TaskRecord::new(
    id="tsk_review",
    title="review",
    goal="review",
    parent_id="",
    project_id=team.project_id,
    agent_id="",
    workspace_id="",
    verify=[],
    created_at="2026-12-01T00:00:00Z",
    team_id=team.id,
    plan_id=plan.id,
    plan_node_id="n1",
    assignee_bot_id="bot_lead",
  )
  let with_task = review_compute_hash(team, Some(plan), [task], [], [], [])
  assert_true(empty_hash != with_task)
}

///|
test "handoff verification requires evidence or an owner waiver" {
  let verified = team_test_handoff(HANDOFF_STATUS_SUBMITTED)
  let no_evidence = {
    ..verified,
    verification: HandoffVerification::new(
      status=HANDOFF_VERIFICATION_VERIFIED,
      evidence_ids=[],
      commands=[],
    ),
  }
  let no_evidence = {
    ..no_evidence,
    hash: handoff_compute_hash(no_evidence),
  }
  assert_true(!handoff_validate_ok(no_evidence))
  let waived = {
    ..verified,
    verification: HandoffVerification::new(
      status=HANDOFF_VERIFICATION_WAIVED,
      evidence_ids=[],
      commands=[],
    ),
    decision_refs: [],
  }
  let waived = { ..waived, hash: handoff_compute_hash(waived) }
  assert_true(!handoff_validate_ok(waived))
}

///|
test "plan version chain requires the immediate terminal predecessor" {
  let v1 = team_test_plan()
  assert_true(plan_validate_version_chain(v1, None).is_empty())

  let v2 = {
    ..v1,
    id: "pln_01TEST00000000000000000002",
    version: 2,
    supersedes: v1.id,
  }
  let approved_v1 = { ..v1, status: PLAN_STATUS_APPROVED }
  assert_true(plan_validate_version_chain(v2, Some(approved_v1)).is_empty())
  let withdrawn_v1 = { ..v1, status: PLAN_STATUS_WITHDRAWN }
  assert_true(plan_validate_version_chain(v2, Some(withdrawn_v1)).is_empty())

  let previous_still_proposed = plan_validate_version_chain(
    v2,
    Some({ ..v1, status: PLAN_STATUS_PROPOSED }),
  )
  assert_true(previous_still_proposed.length() > 0)

  let missing_supersedes = plan_validate_version_chain(
    { ..v2, supersedes: "" },
    Some(approved_v1),
  )
  assert_true(missing_supersedes.length() > 0)

  let skipped_version = plan_validate_version_chain(
    { ..v2, version: 3 },
    Some(approved_v1),
  )
  assert_true(skipped_version.length() > 0)

  let first_version_with_predecessor = plan_validate_version_chain(
    { ..v1, supersedes: "pln_01TEST00000000000000000009" },
    None,
  )
  assert_true(first_version_with_predecessor.length() > 0)
}

///|
test "budget usage and reservation round-trip with strict states" {
  let usage = @contracts.BudgetUsage::new(
    wall_ms=10L,
    model_tokens=20L,
    cost_micros=30L,
  )
  let parsed_usage = match @contracts.budget_usage_from_json(usage.to_json()) {
    Some(value) => value
    None => fail("budget usage did not round-trip")
  }
  assert_eq(parsed_usage.wall_ms, 10L)
  assert_eq(parsed_usage.model_tokens, 20L)
  assert_eq(parsed_usage.cost_micros, 30L)
  let summed = usage.add(
    @contracts.BudgetUsage::new(
      wall_ms=1L,
      model_tokens=2L,
      cost_micros=3L,
    ),
  )
  assert_eq(summed.wall_ms, 11L)
  assert_eq(summed.model_tokens, 22L)
  assert_eq(summed.cost_micros, 33L)
  assert_true(usage.is_non_negative())
  assert_true(!@contracts.BudgetUsage::new(wall_ms=-1L).is_non_negative())
  assert_true(@contracts.BudgetUsage::new().is_zero())

  let reservation = @contracts.BudgetReservation::new(
    id="brs_01TEST00000000000000000000",
    team_id="tm_01TEST00000000000000000000",
    plan_id="pln_01TEST00000000000000000000",
    plan_version=1,
    plan_node_id="n1",
    task_id="tsk_01TEST00000000000000000000",
    run_id="run_01TEST00000000000000000000",
    stable_key="run/run_01TEST00000000000000000000",
    reserved=usage,
    created_at="2026-12-01T00:00:00Z",
  )
  assert_true(@contracts.budget_reservation_validate_ok(reservation))
  let parsed_reservation = match
    @contracts.budget_reservation_from_json(reservation.to_json()) {
    Some(value) => value
    None => fail("budget reservation did not round-trip")
  }
  assert_eq(parsed_reservation.stable_key, reservation.stable_key)
  assert_eq(parsed_reservation.reserved.model_tokens, 20L)
  assert_eq(parsed_reservation.status, @contracts.BUDGET_RESERVATION_STATUS_RESERVED)

  let reserved_with_actual = { ..reservation, actual: usage }
  assert_true(
    !@contracts.budget_reservation_validate_ok(reserved_with_actual),
  )
  let bad_status = { ..reservation, status: "pending" }
  assert_true(!@contracts.budget_reservation_validate_ok(bad_status))
  let settled_without_time = {
    ..reservation,
    status: @contracts.BUDGET_RESERVATION_STATUS_SETTLED,
    actual: usage,
  }
  assert_true(
    !@contracts.budget_reservation_validate_ok(settled_without_time),
  )
  let released_without_reason = {
    ..reservation,
    status: @contracts.BUDGET_RESERVATION_STATUS_RELEASED,
  }
  assert_true(
    !@contracts.budget_reservation_validate_ok(released_without_reason),
  )
  let released = {
    ..released_without_reason,
    release_reason: @contracts.BUDGET_RELEASE_REASON_EXPIRED,
  }
  assert_true(@contracts.budget_reservation_validate_ok(released))
  let negative = {
    ..reservation,
    reserved: @contracts.BudgetUsage::new(wall_ms=-1L),
  }
  assert_true(!@contracts.budget_reservation_validate_ok(negative))
}

///|
test "failure kinds accept eleven persisted values and reject invalid_plan" {
  let kinds = [
    @contracts.FAILURE_KIND_TRANSIENT_EXIT,
    @contracts.FAILURE_KIND_TIMEOUT,
    @contracts.FAILURE_KIND_LOST,
    @contracts.FAILURE_KIND_UNVERIFIABLE,
    @contracts.FAILURE_KIND_POLICY_DENIED,
    @contracts.FAILURE_KIND_APPROVAL_DENIED,
    @contracts.FAILURE_KIND_BUDGET_EXCEEDED,
    @contracts.FAILURE_KIND_DEPENDENCY_FAILED,
    @contracts.FAILURE_KIND_HANDOFF_REJECTED,
    @contracts.FAILURE_KIND_MERGE_CONFLICT,
    @contracts.FAILURE_KIND_READINESS_FAILED,
  ]
  assert_eq(kinds.length(), 11)
  for kind in kinds {
    assert_true(@contracts.failure_kind_is_known(kind))
  }
  assert_true(@contracts.failure_kind_is_known(""))
  assert_true(!@contracts.failure_kind_is_known("invalid_plan"))
}

///|
test "S3a Task and Run fields round-trip but stay out of legacy JSON" {
  let task = @contracts.TaskRecord::new(
    id="tsk_s3a",
    title="s3a",
    goal="s3a",
    parent_id="",
    project_id="prj_s3a",
    agent_id="",
    workspace_id="",
    verify=[],
    status=@contracts.TASK_STATUS_BLOCKED,
    created_at="2026-12-01T00:00:00Z",
    team_id="tm_01TEST00000000000000000000",
    plan_id="pln_01TEST00000000000000000000",
    plan_node_id="n1",
    assignee_bot_id="bot_lead",
    plan_version=2,
    failure_kind=@contracts.FAILURE_KIND_TIMEOUT,
    dead_lettered=true,
    budget_reserved=@contracts.BudgetUsage::new(
      wall_ms=10L,
      model_tokens=20L,
      cost_micros=30L,
    ),
    budget_spent=@contracts.BudgetUsage::new(
      wall_ms=5L,
      model_tokens=6L,
      cost_micros=7L,
    ),
  )
  let task_json = task.to_json().stringify()
  for key in [
    "plan_version", "failure_kind", "dead_lettered", "budget_reserved",
    "budget_spent",
  ] {
    assert_true(task_json.contains("\"" + key + "\""))
  }
  let parsed_task = match @contracts.task_from_json(task.to_json()) {
    Some(value) => value
    None => fail("S3a Task did not round-trip")
  }
  assert_eq(parsed_task.plan_version, 2)
  assert_eq(parsed_task.failure_kind, @contracts.FAILURE_KIND_TIMEOUT)
  assert_true(parsed_task.dead_lettered)
  assert_eq(parsed_task.budget_reserved.wall_ms, 10L)
  assert_eq(parsed_task.budget_spent.cost_micros, 7L)

  let plain_task = @contracts.TaskRecord::new(
    id="tsk_plain_s3a",
    title="plain",
    goal="plain",
    parent_id="",
    project_id="prj_plain",
    agent_id="",
    workspace_id="",
    verify=[],
    created_at="2026-12-01T00:00:00Z",
  )
  let plain_task_json = plain_task.to_json().stringify()
  for key in [
    "plan_version", "failure_kind", "dead_lettered", "budget_reserved",
    "budget_spent",
  ] {
    assert_true(!plain_task_json.contains("\"" + key + "\""))
  }

  let run = @contracts.RunRecord::new(
    id="run_s3a",
    task_id=task.id,
    agent_id="",
    machine_id="mch_s3a",
    workspace_id="wsp_s3a",
    worktree_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="true",
    prompt="",
    idempotency_key="s3a",
    created_at="2026-12-01T00:00:00Z",
    team_id=task.team_id,
    plan_id=task.plan_id,
    plan_node_id="n1",
    budget_reservation_id="brs_01TEST00000000000000000000",
    plan_version=2,
    fencing_token="fence-1",
    cost_unknown=true,
    settled_at="2026-12-01T00:01:00Z",
  )
  let run_json = run.to_json().stringify()
  for key in ["plan_version", "fencing_token", "cost_unknown", "settled_at"] {
    assert_true(run_json.contains("\"" + key + "\""))
  }
  let parsed_run = match @contracts.run_from_json(run.to_json()) {
    Some(value) => value
    None => fail("S3a Run did not round-trip")
  }
  assert_eq(parsed_run.plan_version, 2)
  assert_eq(parsed_run.fencing_token, "fence-1")
  assert_true(parsed_run.cost_unknown)
  assert_eq(parsed_run.settled_at, "2026-12-01T00:01:00Z")
  assert_eq(
    parsed_run.budget_reservation_id,
    "brs_01TEST00000000000000000000",
  )

  let plain_run = @contracts.RunRecord::new(
    id="run_plain_s3a",
    task_id=plain_task.id,
    agent_id="",
    machine_id="",
    workspace_id="",
    worktree_id="",
    mode=@contracts.RUN_MODE_COMMAND,
    command="true",
    prompt="",
    idempotency_key="plain-s3a",
    created_at="2026-12-01T00:00:00Z",
  )
  let plain_run_json = plain_run.to_json().stringify()
  for key in ["plan_version", "fencing_token", "cost_unknown", "settled_at"] {
    assert_true(!plain_run_json.contains("\"" + key + "\""))
  }
}

///|
fn team_test_previous_plan() -> @contracts.PlanRecord {
  let plan = team_test_plan()
  let nodes = plan.nodes.map(fn(node) {
    { ..node, task_id: "tsk_" + node.node_id }
  })
  {
    ..plan,
    status: @contracts.PLAN_STATUS_APPROVED,
    nodes,
  }
}

///|
fn team_test_node_task(
  node_id : String,
  plan : @contracts.PlanRecord,
  status : String,
) -> @contracts.TaskRecord {
  @contracts.TaskRecord::new(
    id="tsk_" + node_id,
    title=node_id,
    goal="goal of " + node_id,
    parent_id="",
    project_id="prj_01TEST00000000000000000000",
    agent_id="",
    workspace_id="",
    verify=[],
    status~,
    created_at="2026-12-01T00:00:02Z",
    team_id=plan.team_id,
    plan_id=plan.id,
    plan_node_id=node_id,
    assignee_bot_id="bot_lead",
  )
}

///|
fn team_test_replan_plan(
  previous : @contracts.PlanRecord,
  dispositions : Array[@contracts.ReplanDisposition],
) -> @contracts.PlanRecord {
  let nodes = previous.nodes.map(fn(node) { { ..node, task_id: "" } })
  @contracts.PlanRecord::new(
    id="pln_01TEST00000000000000000010",
    team_id=previous.team_id,
    version=2,
    goal=previous.goal,
    nodes~,
    edges=previous.edges,
    budget=previous.budget,
    risk=previous.risk,
    created_by_bot_id=previous.created_by_bot_id,
    created_at="2026-12-01T00:00:03Z",
    replan_from_plan_id=previous.id,
    replan_from_version=previous.version,
    replan_dispositions=dispositions,
  )
}

///|
fn team_test_validate_replan_issues(
  plan : @contracts.PlanRecord,
  previous : @contracts.PlanRecord,
  tasks : Array[@contracts.TaskRecord],
) -> Array[String] {
  @contracts.plan_validate_replan(plan, Some(previous), tasks)
}

///|
test "replan dispositions reject missing, duplicate and unrelated Tasks" {
  let previous = team_test_previous_plan()
  let tasks = [
    team_test_node_task("n1", previous, @contracts.TASK_STATUS_PLANNED),
    team_test_node_task("n2", previous, @contracts.TASK_STATUS_PLANNED),
    team_test_node_task("n3", previous, @contracts.TASK_STATUS_PLANNED),
  ]
  let no_dispositions = team_test_replan_plan(previous, [])
  let missing = team_test_validate_replan_issues(
    no_dispositions,
    previous,
    tasks,
  )
  let mut missing_seen = false
  for issue in missing {
    if issue.contains("no disposition") {
      missing_seen = true
    }
  }
  assert_true(missing_seen)

  let duplicate_disposition = @contracts.ReplanDisposition::new(
    task_id="tsk_n1",
    action=@contracts.REPLAN_ACTION_KEEP,
    to_node_id="n1",
  )
  let duplicate = team_test_validate_replan_issues(
    team_test_replan_plan(
      previous,
      [duplicate_disposition, duplicate_disposition],
    ),
    previous,
    tasks,
  )
  let mut duplicate_seen = false
  for issue in duplicate {
    if issue.contains("more than once") {
      duplicate_seen = true
    }
  }
  assert_true(duplicate_seen)

  let unrelated = team_test_validate_replan_issues(
    team_test_replan_plan(
      previous,
      [
        @contracts.ReplanDisposition::new(
          task_id="tsk_other",
          action=@contracts.REPLAN_ACTION_CANCEL,
          to_node_id="",
        ),
      ],
    ),
    previous,
    tasks,
  )
  let mut unrelated_seen = false
  for issue in unrelated {
    if issue.contains("not part of the previous Plan") {
      unrelated_seen = true
    }
  }
  assert_true(unrelated_seen)

  let mut missing_record_seen = false
  for issue in team_test_validate_replan_issues(
    team_test_replan_plan(
      previous,
      [
        @contracts.ReplanDisposition::new(
          task_id="tsk_n1",
          action=@contracts.REPLAN_ACTION_KEEP,
          to_node_id="n1",
        ),
      ],
    ),
    previous,
    [tasks[1], tasks[2]],
  ) {
    if issue.contains("Task record is missing") {
      missing_record_seen = true
    }
  }
  assert_true(missing_record_seen)
}

///|
test "replan dispositions reject cancel targets and keep mismatches" {
  let previous = team_test_previous_plan()
  let tasks = [
    team_test_node_task("n1", previous, @contracts.TASK_STATUS_PLANNED),
    team_test_node_task("n2", previous, @contracts.TASK_STATUS_PLANNED),
    team_test_node_task("n3", previous, @contracts.TASK_STATUS_PLANNED),
  ]
  let cancel_with_target = team_test_validate_replan_issues(
    team_test_replan_plan(
      previous,
      [
        @contracts.ReplanDisposition::new(
          task_id="tsk_n1",
          action=@contracts.REPLAN_ACTION_CANCEL,
          to_node_id="n1",
        ),
      ],
    ),
    previous,
    tasks,
  )
  let mut cancel_target_seen = false
  for issue in cancel_with_target {
    if issue.contains("cancel disposition must not have a to_node_id") {
      cancel_target_seen = true
    }
  }
  assert_true(cancel_target_seen)

  let changed_plan = team_test_replan_plan(
    previous,
    [
      @contracts.ReplanDisposition::new(
        task_id="tsk_n1",
        action=@contracts.REPLAN_ACTION_KEEP,
        to_node_id="n1",
      ),
    ],
  )
  let changed_nodes = changed_plan.nodes.map(fn(node) {
    if node.node_id == "n1" {
      { ..node, assignee_bot_id: "bot_other" }
    } else {
      node
    }
  })
  let keep_mismatch = team_test_validate_replan_issues(
    { ..changed_plan, nodes: changed_nodes },
    previous,
    tasks,
  )
  let mut keep_mismatch_seen = false
  for issue in keep_mismatch {
    if issue.contains("keep target changed") {
      keep_mismatch_seen = true
    }
  }
  assert_true(keep_mismatch_seen)

  let verify_changed_nodes = changed_plan.nodes.map(fn(node) {
    if node.node_id == "n1" {
      { ..node, verify: ["moon test --target native"] }
    } else {
      node
    }
  })
  let keep_verify_mismatch = team_test_validate_replan_issues(
    { ..changed_plan, nodes: verify_changed_nodes },
    previous,
    tasks,
  )
  let mut keep_verify_seen = false
  for issue in keep_verify_mismatch {
    if issue.contains("keep target changed") {
      keep_verify_seen = true
    }
  }
  assert_true(keep_verify_seen)

  let rebase_conflict_plan = team_test_replan_plan(
    previous,
    [
      @contracts.ReplanDisposition::new(
        task_id="tsk_n1",
        action=@contracts.REPLAN_ACTION_REBASE,
        to_node_id="n2",
      ),
    ],
  )
  let conflicted_nodes = rebase_conflict_plan.nodes.map(fn(node) {
    if node.node_id == "n2" {
      { ..node, task_id: "tsk_other" }
    } else {
      node
    }
  })
  let rebase_conflict = team_test_validate_replan_issues(
    { ..rebase_conflict_plan, nodes: conflicted_nodes },
    previous,
    tasks,
  )
  let mut rebase_conflict_seen = false
  for issue in rebase_conflict {
    if issue.contains("already has another Task") {
      rebase_conflict_seen = true
    }
  }
  assert_true(rebase_conflict_seen)
}

///|
test "replan rejects proposed predecessors and terminal Task disposition" {
  let previous = team_test_previous_plan()
  let proposed = {
    ..previous,
    status: @contracts.PLAN_STATUS_PROPOSED,
  }
  let tasks = [
    team_test_node_task("n1", proposed, @contracts.TASK_STATUS_PLANNED),
    team_test_node_task("n2", proposed, @contracts.TASK_STATUS_PLANNED),
    team_test_node_task("n3", proposed, @contracts.TASK_STATUS_SUCCEEDED),
  ]
  let dispositions = [
    @contracts.ReplanDisposition::new(
      task_id="tsk_n1",
      action=@contracts.REPLAN_ACTION_CANCEL,
      to_node_id="",
    ),
    @contracts.ReplanDisposition::new(
      task_id="tsk_n2",
      action=@contracts.REPLAN_ACTION_CANCEL,
      to_node_id="",
    ),
    @contracts.ReplanDisposition::new(
      task_id="tsk_n3",
      action=@contracts.REPLAN_ACTION_CANCEL,
      to_node_id="",
    ),
  ]
  let issues = team_test_validate_replan_issues(
    team_test_replan_plan(proposed, dispositions),
    proposed,
    tasks,
  )
  let mut proposed_seen = false
  let mut terminal_seen = false
  for issue in issues {
    if issue.contains("still proposed") {
      proposed_seen = true
    }
    if issue.contains("terminal Task cannot be replanned") {
      terminal_seen = true
    }
  }
  assert_true(proposed_seen)
  assert_true(terminal_seen)
}

///|
test "empty replan fields leave the Plan hash unchanged" {
  let plan = team_test_plan()
  let empty = {
    ..plan,
    replan_from_plan_id: "",
    replan_from_version: 0,
    replan_dispositions: [],
  }
  assert_eq(@contracts.plan_compute_hash(empty), plan.hash)
  let declared = {
    ..plan,
    version: 2,
    replan_from_plan_id: plan.id,
    replan_from_version: 1,
    replan_dispositions: [
      @contracts.ReplanDisposition::new(
        task_id="tsk_n1",
        action=@contracts.REPLAN_ACTION_KEEP,
        to_node_id="n1",
      ),
    ],
  }
  assert_true(@contracts.plan_compute_hash(declared) != plan.hash)
  match @contracts.plan_from_json(declared.to_json()) {
    Some(value) => {
      assert_eq(value.replan_from_plan_id, plan.id)
      assert_eq(value.replan_dispositions.length(), 1)
      assert_eq(
        value.replan_dispositions[0].action,
        @contracts.REPLAN_ACTION_KEEP,
      )
    }
    None => fail("replan Plan did not round-trip")
  }
}

///|
test "team without a workspace keeps the pre-S3 JSON shape" {
  let team = team_test_team()
  let object = match @contracts.as_object(team.to_json()) {
    Some(value) => value
    None => fail("Team JSON is not an object")
  }
  assert_true(object.get("workspace_id") == None)
  match @contracts.team_from_json(team.to_json()) {
    Some(value) => assert_eq(value.workspace_id, "")
    None => fail("Team without workspace did not round-trip")
  }
}

///|
test "team workspace round-trips without changing other fields" {
  let team = {
    ..team_test_team(),
    workspace_id: "wsp_01TEST00000000000000000000",
  }
  let parsed = match @contracts.team_from_json(team.to_json()) {
    Some(value) => value
    None => fail("Team with workspace did not round-trip")
  }
  assert_eq(parsed.workspace_id, team.workspace_id)
  assert_eq(parsed.project_id, team.project_id)
  assert_eq(parsed.budget.wall_ms, team.budget.wall_ms)
}
