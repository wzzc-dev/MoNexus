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
  )
  assert_true(scoped.to_json().stringify().contains("\"plan_hash\""))
  match decision_from_json(scoped.to_json()) {
    Some(value) => {
      assert_eq(value.team_id, scoped.team_id)
      assert_eq(value.plan_id, scoped.plan_id)
      assert_eq(value.review_hash, scoped.review_hash)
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
