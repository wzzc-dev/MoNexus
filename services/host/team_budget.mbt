///|
/// Team Lite budget math (ADR-0021 §3). The helpers are pure so the scheduler,
/// settlement path and tests share one definition and never trust floats.

const TEAM_MIN_RUN_WALL_MS : Int64 = 60_000L

const TEAM_MIN_RUN_TOKENS : Int64 = 1_000L

const TEAM_DEFAULT_RUN_WALL_MS : Int64 = 600_000L

const TEAM_DEFAULT_RUN_TOKENS : Int64 = 100_000L

///|
fn budget_min_positive(a : Int64, b : Int64) -> Int64 {
  if a <= 0L {
    b
  } else if b <= 0L {
    a
  } else if a < b {
    a
  } else {
    b
  }
}

///|
fn budget_non_zero_min(values : Array[Int64]) -> Int64 {
  let mut found = 0L
  for value in values {
    if value > 0L {
      found = budget_min_positive(found, value)
    }
  }
  found
}

///|
fn budget_remaining(cap : Int64, reserved : Int64, spent : Int64) -> Int64 {
  if cap <= 0L {
    return 0L
  }
  let used = reserved + spent
  if used >= cap {
    0L
  } else {
    cap - used
  }
}

///|
fn budget_reserve_dimension(
  team_cap : Int64,
  node_cap : Int64,
  task_cap : Int64,
  default_cap : Int64,
  reserved : Int64,
  spent : Int64,
) -> Int64 {
  let team_enforced = team_cap > 0L
  let any_cap = team_enforced || node_cap > 0L || task_cap > 0L
  if !any_cap {
    return 0L
  }
  // Node and Task caps apply to that Run, not to the Team's whole usage.
  // Only the Team cap is reduced by reservations and settled spend.
  let mut run_cap = budget_non_zero_min([node_cap, task_cap])
  if run_cap <= 0L {
    run_cap = default_cap
  }
  if default_cap > 0L && default_cap < run_cap {
    run_cap = default_cap
  }
  if run_cap <= 0L {
    return 0L
  }
  if team_enforced {
    let remaining = budget_remaining(team_cap, reserved, spent)
    if remaining < run_cap {
      return remaining
    }
  }
  run_cap
}

///|
/// Sum active reservations and settled actuals. A settled unknown-cost
/// reservation was already reconciled to its reserved amount by settlement.
fn budget_usage_totals(
  reservations : Array[@contracts.BudgetReservation],
) -> (@contracts.BudgetUsage, @contracts.BudgetUsage) {
  let mut reserved = @contracts.BudgetUsage::new()
  let mut spent = @contracts.BudgetUsage::new()
  for reservation in reservations {
    if reservation.status == @contracts.BUDGET_RESERVATION_STATUS_RESERVED {
      reserved = reserved.add(reservation.reserved)
    } else if reservation.status ==
      @contracts.BUDGET_RESERVATION_STATUS_SETTLED {
      spent = spent.add(reservation.actual)
    }
  }
  (reserved, spent)
}

///|
/// Conservative per-Run cap. A zero dimension means "not capped at this
/// level"; if every level leaves a dimension at zero that dimension is
/// unenforced and reserves zero.
///
/// ADR-0021 §3.2 caps a Run by `team_remaining`, `team.policy.run_cap`, the
/// PlanNode cap, the Task cap and the run default. `plan.budget` is the
/// proposal-time allocation recorded on the immutable Plan, not a per-Run
/// cap: using it here would make an owner `top_up` unable to resume the
/// approved Plan, because Plan rows cannot be edited (T4).
fn team_run_reservation(
  team_budget : @contracts.BudgetPolicy,
  node_budget : @contracts.BudgetPolicy,
  task_budget : @contracts.BudgetPolicy,
  reserved : @contracts.BudgetUsage,
  spent : @contracts.BudgetUsage,
) -> @contracts.BudgetUsage {
  @contracts.BudgetUsage::new(
    wall_ms=budget_reserve_dimension(
      team_budget.wall_ms,
      node_budget.wall_ms,
      task_budget.wall_ms,
      TEAM_DEFAULT_RUN_WALL_MS,
      reserved.wall_ms,
      spent.wall_ms,
    ),
    model_tokens=budget_reserve_dimension(
      team_budget.model_tokens,
      node_budget.model_tokens,
      task_budget.model_tokens,
      TEAM_DEFAULT_RUN_TOKENS,
      reserved.model_tokens,
      spent.model_tokens,
    ),
    cost_micros=budget_reserve_dimension(
      team_budget.cost_micros,
      node_budget.cost_micros,
      task_budget.cost_micros,
      0L,
      reserved.cost_micros,
      spent.cost_micros,
    ),
  )
}

///|
/// A reservation below the executable floor must not start; the scheduler
/// asks the owner to top up or cancel instead.
fn team_reservation_is_executable(
  team_budget : @contracts.BudgetPolicy,
  reservation : @contracts.BudgetUsage,
) -> Bool {
  let wall_enforced = team_budget.wall_ms > 0L
  let tokens_enforced = team_budget.model_tokens > 0L
  if !wall_enforced && !tokens_enforced {
    return true
  }
  let wall_ok = !wall_enforced ||
    reservation.wall_ms >= TEAM_MIN_RUN_WALL_MS
  let tokens_ok = !tokens_enforced ||
    reservation.model_tokens >= TEAM_MIN_RUN_TOKENS
  wall_ok && tokens_ok
}

///|
/// Percentage thresholds are based on the tightest capped dimension. 100
/// means at/over cap; 80 means at/over the warning mark.
fn team_budget_threshold(
  cap : @contracts.BudgetPolicy,
  reserved : @contracts.BudgetUsage,
  spent : @contracts.BudgetUsage,
) -> Int {
  let mut threshold = 0
  let capped_wall = cap.wall_ms > 0L &&
    (reserved.wall_ms + spent.wall_ms) * 100L >= cap.wall_ms * 80L
  let capped_tokens = cap.model_tokens > 0L &&
    (reserved.model_tokens + spent.model_tokens) * 100L >=
    cap.model_tokens * 80L
  let capped_cost = cap.cost_micros > 0L &&
    (reserved.cost_micros + spent.cost_micros) * 100L >=
    cap.cost_micros * 80L
  if capped_wall || capped_tokens || capped_cost {
    threshold = 80
  }
  let full_wall = cap.wall_ms > 0L &&
    reserved.wall_ms + spent.wall_ms >= cap.wall_ms
  let full_tokens = cap.model_tokens > 0L &&
    reserved.model_tokens + spent.model_tokens >= cap.model_tokens
  let full_cost = cap.cost_micros > 0L &&
    reserved.cost_micros + spent.cost_micros >= cap.cost_micros
  if full_wall || full_tokens || full_cost {
    threshold = 100
  }
  threshold
}

///|
fn budget_usage_exceeds(
  actual : @contracts.BudgetUsage,
  reserved : @contracts.BudgetUsage,
) -> Bool {
  actual.wall_ms > reserved.wall_ms ||
  actual.model_tokens > reserved.model_tokens ||
  actual.cost_micros > reserved.cost_micros
}

///|
fn team_execution_key(
  team_id : String,
  plan_id : String,
  plan_version : Int,
  node_id : String,
  attempt : Int,
) -> String {
  "team/" +
  team_id +
  "/plan/" +
  plan_id +
  "/" +
  plan_version.to_string() +
  "/node/" +
  node_id +
  "/attempt/" +
  attempt.to_string()
}
