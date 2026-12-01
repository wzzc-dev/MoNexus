///|
/// Reconcile one Team Run's budget hold exactly once. A released hold (the Run
/// never started) returns the full reservation; a settled unknown-cost Agent
/// Run accounts conservatively at its reserved amount.

fn budget_usage_subtract_floor(
  usage : @contracts.BudgetUsage,
  amount : @contracts.BudgetUsage,
) -> @contracts.BudgetUsage {
  @contracts.BudgetUsage::new(
    wall_ms=if usage.wall_ms > amount.wall_ms {
      usage.wall_ms - amount.wall_ms
    } else {
      0L
    },
    model_tokens=if usage.model_tokens > amount.model_tokens {
      usage.model_tokens - amount.model_tokens
    } else {
      0L
    },
    cost_micros=if usage.cost_micros > amount.cost_micros {
      usage.cost_micros - amount.cost_micros
    } else {
      0L
    },
  )
}

///|
fn team_actual_usage(run : @contracts.RunRecord) -> @contracts.BudgetUsage {
  let started = match @contracts.parse_rfc3339_ms(run.started_at) {
    Some(value) => value
    None => 0L
  }
  let finished = match @contracts.parse_rfc3339_ms(run.finished_at) {
    Some(value) => value
    None => started
  }
  let wall_ms = if finished > started { finished - started } else { 0L }
  if run.mode == @contracts.RUN_MODE_AGENT {
    // ACP does not expose token/cost usage in this runtime yet. Accounting at
    // the reserved amount is the conservative ADR-0021 rule and avoids a
    // silent zero-cost success.
    @contracts.BudgetUsage::new(
      wall_ms=wall_ms,
      model_tokens=0L,
      cost_micros=0L,
    )
  } else {
    @contracts.BudgetUsage::new(wall_ms=wall_ms)
  }
}

///|
async fn settle_team_run_budget(
  state : HostState,
  run : @contracts.RunRecord,
) -> Unit {
  if run.team_id == "" || run.budget_reservation_id == "" {
    return
  }
  state.mutex.acquire()
  let loaded = match state.store.get_budget_reservation(
    run.budget_reservation_id,
  ) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      return
    }
    Err(message) => {
      state.mutex.release()
      println("monexus-host: cannot read budget reservation: " + message)
      return
    }
  }
  if loaded.status != @contracts.BUDGET_RESERVATION_STATUS_RESERVED {
    state.mutex.release()
    return
  }
  let current = match state.store.get_run(run.id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      return
    }
    Err(message) => {
      state.mutex.release()
      println("monexus-host: cannot read Run for budget settlement: " + message)
      return
    }
  }
  if current.fencing_token != "" &&
    current.fencing_token != run.fencing_token {
    // Late remote result: audit only. Do not release/reconcile the hold, mark
    // the Task, or advance the DAG.
    let event = state.next_envelope(
      @contracts.EVENT_RUN_RECOVERED,
      run.id,
      @contracts.json_object([
        ("run_id", @contracts.json_string(run.id)),
        ("action", @contracts.json_string("run.settle.stale_fence")),
        (
          "detail",
          @contracts.json_string(
            "settlement fence " + run.fencing_token + " does not match live fence " +
            current.fencing_token,
          ),
        ),
      ]),
    )
    match state.store.append_event(event) {
      Ok(_) => state.publish(event)
      Err(message) =>
        println("monexus-host: cannot persist stale-fence audit: " + message)
    }
    state.mutex.release()
    return
  }
  if !@contracts.run_status_is_terminal(current.status) {
    state.mutex.release()
    return
  }
  let task = match state.store.get_task(run.task_id) {
    Ok(Some(value)) => value
    Ok(None) => {
      state.mutex.release()
      return
    }
    Err(message) => {
      state.mutex.release()
      println("monexus-host: cannot read Task for budget settlement: " + message)
      return
    }
  }
  let timestamp = @contracts.format_rfc3339(@async.now())
  let started = match @contracts.parse_rfc3339_ms(current.started_at) {
    Some(_) => true
    None => false
  }
  let actual_base = if started {
    let measured = team_actual_usage(current)
    if current.mode == @contracts.RUN_MODE_AGENT {
      @contracts.BudgetUsage::new(
        wall_ms=measured.wall_ms,
        model_tokens=loaded.reserved.model_tokens,
        cost_micros=loaded.reserved.cost_micros,
      )
    } else {
      measured
    }
  } else {
    @contracts.BudgetUsage::new()
  }
  let exceeded = budget_usage_exceeds(actual_base, loaded.reserved)
  let settled = {
    ..loaded,
    status: if started {
      @contracts.BUDGET_RESERVATION_STATUS_SETTLED
    } else {
      @contracts.BUDGET_RESERVATION_STATUS_RELEASED
    },
    actual: actual_base,
    cost_unknown: current.mode == @contracts.RUN_MODE_AGENT && started,
    release_reason: if started {
      ""
    } else {
      @contracts.BUDGET_RELEASE_REASON_ABORTED
    },
    settled_at: timestamp,
    updated_at: timestamp,
  }
  let updated_task = {
    ..task,
    budget_reserved: budget_usage_subtract_floor(
      task.budget_reserved,
      loaded.reserved,
    ),
    budget_spent: task.budget_spent.add(actual_base),
    updated_at: timestamp,
  }
  let reconciled_event = state.next_envelope(
    if started {
      @contracts.EVENT_BUDGET_RECONCILED
    } else {
      @contracts.EVENT_BUDGET_RELEASED
    },
    "budget/" + settled.id,
    settled.to_json(),
  )
  let task_event = state.next_envelope(
    @contracts.EVENT_TASK_STATUS_CHANGED,
    "task/" + task.id,
    updated_task.to_json(),
  )
  let events : Array[@contracts.EventEnvelope] = [reconciled_event, task_event]
  if exceeded {
    let exceeded_event = state.next_envelope(
      @contracts.EVENT_BUDGET_EXCEEDED,
      "budget/" + settled.id,
      @contracts.json_object([
        ("team_id", @contracts.json_string(run.team_id)),
        ("plan_id", @contracts.json_string(run.plan_id)),
        ("plan_version", @contracts.json_int(run.plan_version)),
        ("node_id", @contracts.json_string(run.plan_node_id)),
        ("task_id", @contracts.json_string(run.task_id)),
        ("run_id", @contracts.json_string(run.id)),
        ("reserved", loaded.reserved.to_json()),
        ("actual", actual_base.to_json()),
      ]),
    )
    events.push(exceeded_event)
  }
  let stored = state.store.record_team_run_transaction(
    events,
    updated_task,
    settled,
    run,
  )
  let team = match state.store.get_team(run.team_id) {
    Ok(value) => value
    Err(_) => None
  }
  let plan = if run.plan_id == "" {
    None
  } else {
    match state.store.get_plan(run.plan_id) {
      Ok(value) => value
      Err(_) => None
    }
  }
  state.mutex.release()
  match stored {
    Ok(_) => {
      state.mutex.acquire()
      for event in events {
        state.publish(event)
      }
      if exceeded {
        state.budget_halted.set(run.team_id, true)
      }
      state.mutex.release()
      if exceeded {
        match (team, plan) {
          (Some(team_record), Some(plan_record)) => {
            state.mutex.acquire()
            let _ = team_budget_decision(
              state,
              team_record,
              plan_record,
              task,
              "A Run exceeded its reserved budget; the Team is halted until top-up.",
            )
            state.mutex.release()
          }
          _ => ()
        }
      }
    }
    Err(message) =>
      println("monexus-host: cannot settle budget: " + message)
  }
}
