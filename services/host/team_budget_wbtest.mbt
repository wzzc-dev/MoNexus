///|
/// S3 budget math tests: no float math, conservative reservation, a single
/// warning threshold, and an executable floor that fails closed.

fn budget_test_reservation(
  reserved : @contracts.BudgetUsage,
  actual : @contracts.BudgetUsage,
  status : String,
) -> @contracts.BudgetReservation {
  @contracts.BudgetReservation::new(
    id="brs_01TEST00000000000000000001",
    team_id="tm_01TEST00000000000000000000",
    plan_id="pln_01TEST00000000000000000000",
    plan_version=1,
    plan_node_id="n1",
    task_id="tsk_01TEST00000000000000000000",
    run_id="run_01TEST00000000000000000000",
    stable_key="team/tm/plan/pln/1/node/n1/attempt/1",
    reserved~,
    actual~,
    status~,
    created_at="2026-12-01T00:00:00Z",
  )
}

///|
test "budget totals ignore released and count settled actual only" {
  let reservations = [
    budget_test_reservation(
      @contracts.BudgetUsage::new(wall_ms=100L),
      @contracts.BudgetUsage::new(),
      @contracts.BUDGET_RESERVATION_STATUS_RESERVED,
    ),
    budget_test_reservation(
      @contracts.BudgetUsage::new(wall_ms=200L),
      @contracts.BudgetUsage::new(wall_ms=150L),
      @contracts.BUDGET_RESERVATION_STATUS_SETTLED,
    ),
    budget_test_reservation(
      @contracts.BudgetUsage::new(wall_ms=300L),
      @contracts.BudgetUsage::new(),
      @contracts.BUDGET_RESERVATION_STATUS_RELEASED,
    ),
  ]
  let (reserved, spent) = budget_usage_totals(reservations)
  assert_eq(reserved.wall_ms, 100L)
  assert_eq(spent.wall_ms, 150L)
}

///|
test "run reservation is bounded by the tightest cap and remaining budget" {
  let team = @contracts.BudgetPolicy::new(
    wall_ms=1_800_000L,
    model_tokens=4_000_000L,
    cost_micros=0L,
  )
  let node = @contracts.BudgetPolicy::new(
    wall_ms=300_000L,
    model_tokens=10_000L,
    cost_micros=200_000L,
  )
  let zero = @contracts.BudgetPolicy::new(
    wall_ms=0L,
    model_tokens=0L,
    cost_micros=0L,
  )
  let reservation = team_run_reservation(
    team,
    node,
    zero,
    @contracts.BudgetUsage::new(),
    @contracts.BudgetUsage::new(),
  )
  assert_eq(reservation.wall_ms, 300_000L)
  assert_eq(reservation.model_tokens, 10_000L)
  assert_eq(reservation.cost_micros, 200_000L)
  let tight = team_run_reservation(
    team,
    zero,
    zero,
    @contracts.BudgetUsage::new(wall_ms=1_500_000L),
    @contracts.BudgetUsage::new(),
  )
  assert_eq(tight.wall_ms, 300_000L)
  let nearly_spent = team_run_reservation(
    team,
    zero,
    zero,
    @contracts.BudgetUsage::new(wall_ms=1_750_000L),
    @contracts.BudgetUsage::new(),
  )
  assert_eq(nearly_spent.wall_ms, 50_000L)
}

///|
test "executable floor rejects a reservation that cannot make progress" {
  let capped = @contracts.BudgetPolicy::new(
    wall_ms=1_800_000L,
    model_tokens=4_000_000L,
    cost_micros=0L,
  )
  assert_true(
    !team_reservation_is_executable(
      capped,
      @contracts.BudgetUsage::new(wall_ms=30_000L, model_tokens=500L),
    ),
  )
  assert_true(
    team_reservation_is_executable(
      capped,
      @contracts.BudgetUsage::new(wall_ms=60_000L, model_tokens=1_000L),
    ),
  )
  let uncapped = @contracts.BudgetPolicy::new(
    wall_ms=0L,
    model_tokens=0L,
    cost_micros=0L,
  )
  assert_true(
    team_reservation_is_executable(uncapped, @contracts.BudgetUsage::new()),
  )
}

///|
test "budget threshold warns at eighty and hard stops at one hundred" {
  let cap = @contracts.BudgetPolicy::new(
    wall_ms=1_000_000L,
    model_tokens=100_000L,
    cost_micros=0L,
  )
  assert_eq(
    team_budget_threshold(
      cap,
      @contracts.BudgetUsage::new(wall_ms=799_999L),
      @contracts.BudgetUsage::new(),
    ),
    0,
  )
  assert_eq(
    team_budget_threshold(
      cap,
      @contracts.BudgetUsage::new(wall_ms=800_000L),
      @contracts.BudgetUsage::new(),
    ),
    80,
  )
  assert_eq(
    team_budget_threshold(
      cap,
      @contracts.BudgetUsage::new(),
      @contracts.BudgetUsage::new(model_tokens=100_000L),
    ),
    100,
  )
}

///|
test "actual above reservation is detected per dimension" {
  assert_true(
    budget_usage_exceeds(
      @contracts.BudgetUsage::new(wall_ms=101L),
      @contracts.BudgetUsage::new(wall_ms=100L),
    ),
  )
  assert_true(
    !budget_usage_exceeds(
      @contracts.BudgetUsage::new(wall_ms=100L, model_tokens=10L),
      @contracts.BudgetUsage::new(wall_ms=100L, model_tokens=11L),
    ),
  )
}
