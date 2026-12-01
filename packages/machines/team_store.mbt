///|
/// Team Lite persistence (ADR-0020 §11).
///
/// Same projection pattern as the rest of the store: every state change
/// appends one event and upserts its projection in a single transaction.
/// Review has no table; it is rebuilt from these rows at read time.

fn team_store_migrate(
  conn : @sqlite3.Connection,
) -> Unit raise @sqlite3.SqliteError {
  exec_raise(
    conn,
    "CREATE TABLE IF NOT EXISTS teams (" +
    "id TEXT PRIMARY KEY, org_id TEXT NOT NULL, project_id TEXT NOT NULL, " +
    "name TEXT NOT NULL, status TEXT NOT NULL, lead_bot_id TEXT NOT NULL, " +
    "version INTEGER NOT NULL, record_json TEXT NOT NULL, " +
    "created_at TEXT NOT NULL, updated_at TEXT NOT NULL)",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS teams_project_idx ON teams(project_id)",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS teams_status_idx ON teams(status)",
  )
  exec_raise(
    conn,
    "CREATE TABLE IF NOT EXISTS team_members (" +
    "team_id TEXT NOT NULL, bot_id TEXT NOT NULL, state TEXT NOT NULL, " +
    "added_at TEXT NOT NULL, removed_at TEXT NOT NULL DEFAULT '', " +
    "PRIMARY KEY (team_id, bot_id))",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS team_members_bot_idx ON team_members(bot_id)",
  )
  exec_raise(
    conn,
    "CREATE TABLE IF NOT EXISTS team_plans (" +
    "id TEXT PRIMARY KEY, team_id TEXT NOT NULL, version INTEGER NOT NULL, " +
    "status TEXT NOT NULL, hash TEXT NOT NULL, record_json TEXT NOT NULL, " +
    "created_at TEXT NOT NULL, updated_at TEXT NOT NULL, " +
    "UNIQUE(team_id, version))",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS team_plans_team_idx " +
    "ON team_plans(team_id, version)",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS team_plans_status_idx ON team_plans(status)",
  )
  exec_raise(
    conn,
    "CREATE TABLE IF NOT EXISTS handoffs (" +
    "id TEXT PRIMARY KEY, team_id TEXT NOT NULL, plan_id TEXT NOT NULL, " +
    "from_task_id TEXT NOT NULL, to_task_id TEXT NOT NULL, " +
    "status TEXT NOT NULL, version INTEGER NOT NULL, " +
    "record_json TEXT NOT NULL, created_at TEXT NOT NULL, " +
    "updated_at TEXT NOT NULL, " +
    "UNIQUE(from_task_id, to_task_id, version))",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS handoffs_team_idx ON handoffs(team_id)",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS handoffs_to_task_idx ON handoffs(to_task_id)",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS handoffs_from_task_idx " +
    "ON handoffs(from_task_id)",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS handoffs_status_idx ON handoffs(status)",
  )
  exec_raise(
    conn,
    "CREATE TABLE IF NOT EXISTS budget_reservations (" +
    "id TEXT PRIMARY KEY, team_id TEXT NOT NULL, plan_id TEXT NOT NULL, " +
    "plan_version INTEGER NOT NULL, plan_node_id TEXT NOT NULL, " +
    "task_id TEXT NOT NULL, run_id TEXT NOT NULL, " +
    "stable_key TEXT NOT NULL, status TEXT NOT NULL, " +
    "cost_unknown INTEGER NOT NULL DEFAULT 0, " +
    "settled_at TEXT NOT NULL DEFAULT '', record_json TEXT NOT NULL, " +
    "created_at TEXT NOT NULL, updated_at TEXT NOT NULL, " +
    "UNIQUE(stable_key))",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS budget_reservations_team_status_idx " +
    "ON budget_reservations(team_id,status)",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS budget_reservations_run_idx " +
    "ON budget_reservations(run_id)",
  )
  exec_raise(
    conn,
    "CREATE INDEX IF NOT EXISTS budget_reservations_task_idx " +
    "ON budget_reservations(task_id)",
  )
}

// ---------------------------------------------------------------------------
// Projection writes
// ---------------------------------------------------------------------------

fn team_put_raw(
  conn : @sqlite3.Connection,
  record : @contracts.TeamRecord,
) -> Unit raise @sqlite3.SqliteError {
  let stmt = conn.prepare(
    "INSERT INTO teams (id,org_id,project_id,name,status,lead_bot_id," +
    "version,record_json,created_at,updated_at) " +
    "VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10) " +
    "ON CONFLICT(id) DO UPDATE SET org_id=excluded.org_id," +
    "project_id=excluded.project_id,name=excluded.name," +
    "status=excluded.status,lead_bot_id=excluded.lead_bot_id," +
    "version=excluded.version,record_json=excluded.record_json," +
    "created_at=excluded.created_at,updated_at=excluded.updated_at",
  )
  stmt.bind(index=1, record.id)
  stmt.bind(index=2, record.org_id)
  stmt.bind(index=3, record.project_id)
  stmt.bind(index=4, record.name)
  stmt.bind(index=5, record.status)
  stmt.bind(index=6, record.lead_bot_id)
  stmt.bind(index=7, record.version.to_int64())
  stmt.bind(index=8, record.to_json().stringify())
  stmt.bind(index=9, record.created_at)
  stmt.bind(index=10, record.updated_at)
  let _ = stmt.step()
  stmt.finalize()
}

///|
/// Reconcile the `team_members` projection with the authoritative Team
/// record. Removed members stay as `removed` rows; they are never deleted.
fn team_members_sync_raw(
  conn : @sqlite3.Connection,
  record : @contracts.TeamRecord,
) -> Unit raise @sqlite3.SqliteError {
  let wanted : Map[String, Bool] = Map([])
  for bot_id in record.member_bot_ids {
    wanted.set(bot_id, true)
  }
  let existing = conn.prepare(
    "SELECT bot_id FROM team_members WHERE team_id=?1 AND state=?2",
  )
  existing.bind(index=1, record.id)
  existing.bind(index=2, @contracts.TEAM_MEMBER_STATE_ACTIVE)
  let removed : Array[String] = []
  while existing.step() {
    let bot_id : String = existing.column(index=0)
    if wanted.get(bot_id) != Some(true) {
      removed.push(bot_id)
    }
  }
  existing.finalize()
  for bot_id in removed {
    let stmt = conn.prepare(
      "UPDATE team_members SET state=?2,removed_at=?3 " +
      "WHERE team_id=?1 AND bot_id=?4",
    )
    stmt.bind(index=1, record.id)
    stmt.bind(index=2, @contracts.TEAM_MEMBER_STATE_REMOVED)
    stmt.bind(index=3, record.updated_at)
    stmt.bind(index=4, bot_id)
    let _ = stmt.step()
    stmt.finalize()
  }
  for bot_id in record.member_bot_ids {
    let stmt = conn.prepare(
      "INSERT INTO team_members (team_id,bot_id,state,added_at,removed_at) " +
      "VALUES (?1,?2,?3,?4,'') ON CONFLICT(team_id,bot_id) DO UPDATE SET " +
      "state=excluded.state,removed_at=''",
    )
    stmt.bind(index=1, record.id)
    stmt.bind(index=2, bot_id)
    stmt.bind(index=3, @contracts.TEAM_MEMBER_STATE_ACTIVE)
    stmt.bind(index=4, record.updated_at)
    let _ = stmt.step()
    stmt.finalize()
  }
}

fn plan_put_raw(
  conn : @sqlite3.Connection,
  record : @contracts.PlanRecord,
) -> Unit raise @sqlite3.SqliteError {
  let stmt = conn.prepare(
    "INSERT INTO team_plans (id,team_id,version,status,hash,record_json," +
    "created_at,updated_at) VALUES (?1,?2,?3,?4,?5,?6,?7,?8) " +
    "ON CONFLICT(id) DO UPDATE SET team_id=excluded.team_id," +
    "version=excluded.version,status=excluded.status,hash=excluded.hash," +
    "record_json=excluded.record_json,created_at=excluded.created_at," +
    "updated_at=excluded.updated_at",
  )
  stmt.bind(index=1, record.id)
  stmt.bind(index=2, record.team_id)
  stmt.bind(index=3, record.version.to_int64())
  stmt.bind(index=4, record.status)
  stmt.bind(index=5, record.hash)
  stmt.bind(index=6, record.to_json().stringify())
  stmt.bind(index=7, record.created_at)
  stmt.bind(index=8, record.updated_at)
  let _ = stmt.step()
  stmt.finalize()
}

fn handoff_put_raw(
  conn : @sqlite3.Connection,
  record : @contracts.HandoffRecord,
) -> Unit raise @sqlite3.SqliteError {
  let stmt = conn.prepare(
    "INSERT INTO handoffs (id,team_id,plan_id,from_task_id,to_task_id," +
    "status,version,record_json,created_at,updated_at) " +
    "VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10) " +
    "ON CONFLICT(id) DO UPDATE SET team_id=excluded.team_id," +
    "plan_id=excluded.plan_id,from_task_id=excluded.from_task_id," +
    "to_task_id=excluded.to_task_id,status=excluded.status," +
    "version=excluded.version,record_json=excluded.record_json," +
    "created_at=excluded.created_at,updated_at=excluded.updated_at",
  )
  stmt.bind(index=1, record.id)
  stmt.bind(index=2, record.team_id)
  stmt.bind(index=3, record.plan_id)
  stmt.bind(index=4, record.from_task_id)
  stmt.bind(index=5, record.to_task_id)
  stmt.bind(index=6, record.status)
  stmt.bind(index=7, record.version.to_int64())
  stmt.bind(index=8, record.to_json().stringify())
  stmt.bind(index=9, record.created_at)
  stmt.bind(index=10, record.updated_at)
  let _ = stmt.step()
  stmt.finalize()
}

fn budget_reservation_put_raw(
  conn : @sqlite3.Connection,
  record : @contracts.BudgetReservation,
) -> Unit raise @sqlite3.SqliteError {
  let stmt = conn.prepare(
    "INSERT INTO budget_reservations (id,team_id,plan_id,plan_version," +
    "plan_node_id,task_id,run_id,stable_key,status,cost_unknown," +
    "settled_at,record_json,created_at,updated_at) " +
    "VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14) " +
    "ON CONFLICT(id) DO UPDATE SET team_id=excluded.team_id," +
    "plan_id=excluded.plan_id,plan_version=excluded.plan_version," +
    "plan_node_id=excluded.plan_node_id,task_id=excluded.task_id," +
    "run_id=excluded.run_id,stable_key=excluded.stable_key," +
    "status=excluded.status,cost_unknown=excluded.cost_unknown," +
    "settled_at=excluded.settled_at,record_json=excluded.record_json," +
    "created_at=excluded.created_at,updated_at=excluded.updated_at",
  )
  stmt.bind(index=1, record.id)
  stmt.bind(index=2, record.team_id)
  stmt.bind(index=3, record.plan_id)
  stmt.bind(index=4, record.plan_version.to_int64())
  stmt.bind(index=5, record.plan_node_id)
  stmt.bind(index=6, record.task_id)
  stmt.bind(index=7, record.run_id)
  stmt.bind(index=8, record.stable_key)
  stmt.bind(index=9, record.status)
  stmt.bind(index=10, if record.cost_unknown { 1L } else { 0L })
  stmt.bind(index=11, record.settled_at)
  stmt.bind(index=12, record.to_json().stringify())
  stmt.bind(index=13, record.created_at)
  stmt.bind(index=14, record.updated_at)
  let _ = stmt.step()
  stmt.finalize()
}

// ---------------------------------------------------------------------------
// Event + projection transactions
// ---------------------------------------------------------------------------

pub fn MachineStore::record_team_event(
  self : MachineStore,
  event : @contracts.EventEnvelope,
  record : @contracts.TeamRecord,
) -> Result[Unit, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    bump_last_seq_raw(self.conn, event.seq)
    insert_event_raw(self.conn, event)
    team_put_raw(self.conn, record)
    team_members_sync_raw(self.conn, record)
    exec_raise(self.conn, "COMMIT")
    Ok(())
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}
///|
/// Update a Team with optimistic concurrency. A stale expected version writes
/// neither an event nor a row.
pub fn MachineStore::record_team_update_event(
  self : MachineStore,
  event : @contracts.EventEnvelope,
  record : @contracts.TeamRecord,
  expected_version : Int,
) -> Result[@contracts.TeamWriteOutcome, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    let current = self.conn.prepare(
      "SELECT version FROM teams WHERE id=?1",
    )
    current.bind(index=1, record.id)
    let mut version = -1
    if current.step() {
      let value : Int64 = current.column(index=0)
      version = value.to_int()
    }
    current.finalize()
    if version < 0 {
      exec_raise(self.conn, "ROLLBACK")
      return Ok(@contracts.TeamNotFound)
    }
    if version != expected_version {
      exec_raise(self.conn, "ROLLBACK")
      return Ok(@contracts.TeamVersionConflict)
    }
    bump_last_seq_raw(self.conn, event.seq)
    insert_event_raw(self.conn, event)
    team_put_raw(self.conn, record)
    team_members_sync_raw(self.conn, record)
    exec_raise(self.conn, "COMMIT")
    Ok(@contracts.TeamApplied)
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}

///|
/// Budget top-up writes the Team update and the answering Decision in one
/// transaction. A stale version or a failed insert leaves neither applied.
pub fn MachineStore::record_team_budget_top_up(
  self : MachineStore,
  event : @contracts.EventEnvelope,
  record : @contracts.TeamRecord,
  expected_version : Int,
  decision_event : @contracts.EventEnvelope,
  decision : @contracts.DecisionRecord,
) -> Result[@contracts.TeamWriteOutcome, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    let current = self.conn.prepare(
      "SELECT version FROM teams WHERE id=?1",
    )
    current.bind(index=1, record.id)
    let mut version = -1
    if current.step() {
      let value : Int64 = current.column(index=0)
      version = value.to_int()
    }
    current.finalize()
    if version < 0 {
      exec_raise(self.conn, "ROLLBACK")
      return Ok(@contracts.TeamNotFound)
    }
    if version != expected_version {
      exec_raise(self.conn, "ROLLBACK")
      return Ok(@contracts.TeamVersionConflict)
    }
    bump_last_seq_raw(self.conn, event.seq)
    insert_event_raw(self.conn, event)
    team_put_raw(self.conn, record)
    team_members_sync_raw(self.conn, record)
    bump_last_seq_raw(self.conn, decision_event.seq)
    insert_event_raw(self.conn, decision_event)
    put_decision_raw(self.conn, decision)
    exec_raise(self.conn, "COMMIT")
    Ok(@contracts.TeamApplied)
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}
///|
pub fn MachineStore::record_plan_event(
  self : MachineStore,
  event : @contracts.EventEnvelope,
  record : @contracts.PlanRecord,
) -> Result[Unit, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    bump_last_seq_raw(self.conn, event.seq)
    insert_event_raw(self.conn, event)
    plan_put_raw(self.conn, record)
    exec_raise(self.conn, "COMMIT")
    Ok(())
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}

///|
/// Persist a Plan proposal and its plan_approval Decision in one transaction.
/// Either both rows exist or neither does; the host never returns a proposal
/// that has no approval Decision.
pub fn MachineStore::record_plan_proposal(
  self : MachineStore,
  plan_event : @contracts.EventEnvelope,
  plan : @contracts.PlanRecord,
  decision_event : @contracts.EventEnvelope,
  decision : @contracts.DecisionRecord,
) -> Result[Unit, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    bump_last_seq_raw(self.conn, plan_event.seq)
    insert_event_raw(self.conn, plan_event)
    plan_put_raw(self.conn, plan)
    bump_last_seq_raw(self.conn, decision_event.seq)
    insert_event_raw(self.conn, decision_event)
    put_decision_raw(self.conn, decision)
    exec_raise(self.conn, "COMMIT")
    Ok(())
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}

///|
/// Persist an approved/rejected Plan, its materialized Tasks (approval only)
/// and the answering Decision in one transaction. Approval may also supersede
/// the previously approved Plan in the same transaction. A partial Task DAG or
/// half-superseded chain is never visible. Event and record arrays are
/// index-aligned.
pub fn MachineStore::record_plan_decision(
  self : MachineStore,
  plan_event : @contracts.EventEnvelope,
  plan : @contracts.PlanRecord,
  task_events : Array[@contracts.EventEnvelope],
  tasks : Array[@contracts.TaskRecord],
  run_events : Array[@contracts.EventEnvelope],
  runs : Array[@contracts.RunRecord],
  superseded_events : Array[@contracts.EventEnvelope],
  superseded_plans : Array[@contracts.PlanRecord],
  decision_event : @contracts.EventEnvelope,
  decision : @contracts.DecisionRecord,
) -> Result[Unit, String] {
  if task_events.length() != tasks.length() {
    return Err("task events and Task records must be index-aligned")
  }
  if run_events.length() != runs.length() {
    return Err("run events and Run records must be index-aligned")
  }
  if superseded_events.length() != superseded_plans.length() {
    return Err("superseded events and Plan records must be index-aligned")
  }
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    let mut superseded_index = 0
    while superseded_index < superseded_plans.length() {
      let superseded_event = superseded_events[superseded_index]
      let superseded_plan = superseded_plans[superseded_index]
      bump_last_seq_raw(self.conn, superseded_event.seq)
      insert_event_raw(self.conn, superseded_event)
      plan_put_raw(self.conn, superseded_plan)
      superseded_index = superseded_index + 1
    }
    bump_last_seq_raw(self.conn, plan_event.seq)
    insert_event_raw(self.conn, plan_event)
    plan_put_raw(self.conn, plan)
    let mut index = 0
    while index < tasks.length() {
      let task_event = task_events[index]
      let task = tasks[index]
      bump_last_seq_raw(self.conn, task_event.seq)
      insert_event_raw(self.conn, task_event)
      task_put_raw(self.conn, task)
      index = index + 1
    }
    let mut run_index = 0
    while run_index < runs.length() {
      let run_event = run_events[run_index]
      let run = runs[run_index]
      bump_last_seq_raw(self.conn, run_event.seq)
      insert_event_raw(self.conn, run_event)
      run_put_raw(self.conn, run)
      run_index = run_index + 1
    }
    bump_last_seq_raw(self.conn, decision_event.seq)
    insert_event_raw(self.conn, decision_event)
    put_decision_raw(self.conn, decision)
    exec_raise(self.conn, "COMMIT")
    Ok(())
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}

///|
pub fn MachineStore::record_handoff_event(
  self : MachineStore,
  event : @contracts.EventEnvelope,
  record : @contracts.HandoffRecord,
) -> Result[Unit, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    bump_last_seq_raw(self.conn, event.seq)
    insert_event_raw(self.conn, event)
    handoff_put_raw(self.conn, record)
    exec_raise(self.conn, "COMMIT")
    Ok(())
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}

///|
/// Persist one budget reservation change and its event atomically. S3a only
/// stores the reservation; the scheduler that reserves/settles it is S3.
pub fn MachineStore::record_budget_reservation_event(
  self : MachineStore,
  event : @contracts.EventEnvelope,
  record : @contracts.BudgetReservation,
) -> Result[Unit, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    bump_last_seq_raw(self.conn, event.seq)
    insert_event_raw(self.conn, event)
    budget_reservation_put_raw(self.conn, record)
    exec_raise(self.conn, "COMMIT")
    Ok(())
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}

///|
/// Scheduler/settlement transaction: Task projection, budget reservation,
/// Run projection and every accompanying event commit together. A failed
/// insert rolls all of them back, so a Run can never exist without its hold.
pub fn MachineStore::record_team_run_transaction(
  self : MachineStore,
  events : Array[@contracts.EventEnvelope],
  task : @contracts.TaskRecord,
  reservation : @contracts.BudgetReservation,
  run : @contracts.RunRecord,
) -> Result[Unit, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    for event in events {
      bump_last_seq_raw(self.conn, event.seq)
      insert_event_raw(self.conn, event)
    }
    task_put_raw(self.conn, task)
    budget_reservation_put_raw(self.conn, reservation)
    run_put_raw(self.conn, run)
    exec_raise(self.conn, "COMMIT")
    Ok(())
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}

///|
/// Persist `review.requested` and its `review` Decision in one transaction.
/// Review itself stays a projection: only the Decision is durable.
pub fn MachineStore::record_review_request(
  self : MachineStore,
  review_event : @contracts.EventEnvelope,
  decision_event : @contracts.EventEnvelope,
  decision : @contracts.DecisionRecord,
) -> Result[Unit, String] {
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    bump_last_seq_raw(self.conn, review_event.seq)
    insert_event_raw(self.conn, review_event)
    bump_last_seq_raw(self.conn, decision_event.seq)
    insert_event_raw(self.conn, decision_event)
    put_decision_raw(self.conn, decision)
    exec_raise(self.conn, "COMMIT")
    Ok(())
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}

// ---------------------------------------------------------------------------
// Reads
// ---------------------------------------------------------------------------

fn MachineStore::team_record_json(
  self : MachineStore,
  sql : String,
  bind_one : String?,
) -> Result[Array[String], String] {
  let out : Array[String] = []
  try {
    let stmt = self.conn.prepare(sql)
    match bind_one {
      Some(value) => stmt.bind(index=1, value)
      None => ()
    }
    while stmt.step() {
      let text : String = stmt.column(index=0)
      out.push(text)
    }
    stmt.finalize()
    Ok(out)
  } catch {
    error => Err(sqlite_text(error))
  }
}

fn team_json_parse(text : String) -> @json.Json {
  @json.parse(text) catch {
    _ => @json.Json::empty_object()
  }
}

fn team_parse_record(text : String) -> @contracts.TeamRecord? {
  @contracts.team_from_json(team_json_parse(text))
}

fn plan_parse_record(text : String) -> @contracts.PlanRecord? {
  @contracts.plan_from_json(team_json_parse(text))
}

fn handoff_parse_record(text : String) -> @contracts.HandoffRecord? {
  @contracts.handoff_from_json(team_json_parse(text))
}

pub fn MachineStore::get_team(
  self : MachineStore,
  team_id : String,
) -> Result[@contracts.TeamRecord?, String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM teams WHERE id=?1",
      Some(team_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if rows.is_empty() {
    return Ok(None)
  }
  Ok(team_parse_record(rows[0]))
}

pub fn MachineStore::list_teams(
  self : MachineStore,
  status : String,
) -> Result[Array[@contracts.TeamRecord], String] {
  let rows = if status == "" {
    match
      self.team_record_json(
        "SELECT record_json FROM teams ORDER BY created_at ASC",
        None,
      ) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
  } else {
    match
      self.team_record_json(
        "SELECT record_json FROM teams WHERE status=?1 " +
        "ORDER BY created_at ASC",
        Some(status),
      ) {
      Ok(value) => value
      Err(message) => return Err(message)
    }
  }
  let out : Array[@contracts.TeamRecord] = []
  for row in rows {
    match team_parse_record(row) {
      Some(record) => out.push(record)
      None => ()
    }
  }
  Ok(out)
}

pub fn MachineStore::get_plan(
  self : MachineStore,
  plan_id : String,
) -> Result[@contracts.PlanRecord?, String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM team_plans WHERE id=?1",
      Some(plan_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if rows.is_empty() {
    return Ok(None)
  }
  Ok(plan_parse_record(rows[0]))
}

pub fn MachineStore::get_plan_version(
  self : MachineStore,
  team_id : String,
  version : Int,
) -> Result[@contracts.PlanRecord?, String] {
  try {
    let stmt = self.conn.prepare(
      "SELECT record_json FROM team_plans WHERE team_id=?1 AND version=?2",
    )
    stmt.bind(index=1, team_id)
    stmt.bind(index=2, version.to_int64())
    let mut text = ""
    let mut found = false
    if stmt.step() {
      text = stmt.column(index=0)
      found = true
    }
    stmt.finalize()
    if !found {
      return Ok(None)
    }
    Ok(plan_parse_record(text))
  } catch {
    error => Err(sqlite_text(error))
  }
}

pub fn MachineStore::get_latest_approved_plan(
  self : MachineStore,
  team_id : String,
) -> Result[@contracts.PlanRecord?, String] {
  try {
    let stmt = self.conn.prepare(
      "SELECT record_json FROM team_plans WHERE team_id=?1 AND status=?2 " +
      "ORDER BY version DESC LIMIT 1",
    )
    stmt.bind(index=1, team_id)
    stmt.bind(index=2, @contracts.PLAN_STATUS_APPROVED)
    let mut text = ""
    let mut found = false
    if stmt.step() {
      text = stmt.column(index=0)
      found = true
    }
    stmt.finalize()
    if !found {
      return Ok(None)
    }
    Ok(plan_parse_record(text))
  } catch {
    error => Err(sqlite_text(error))
  }
}

pub fn MachineStore::list_plans(
  self : MachineStore,
  team_id : String,
) -> Result[Array[@contracts.PlanRecord], String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM team_plans WHERE team_id=?1 " +
      "ORDER BY version ASC",
      Some(team_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let out : Array[@contracts.PlanRecord] = []
  for row in rows {
    match plan_parse_record(row) {
      Some(record) => out.push(record)
      None => ()
    }
  }
  Ok(out)
}

pub fn MachineStore::next_plan_version(
  self : MachineStore,
  team_id : String,
) -> Result[Int, String] {
  try {
    let stmt = self.conn.prepare(
      "SELECT COALESCE(MAX(version),0) FROM team_plans WHERE team_id=?1",
    )
    stmt.bind(index=1, team_id)
    let mut version = 0
    if stmt.step() {
      let value : Int64 = stmt.column(index=0)
      version = value.to_int()
    }
    stmt.finalize()
    Ok(version + 1)
  } catch {
    error => Err(sqlite_text(error))
  }
}

pub fn MachineStore::get_handoff(
  self : MachineStore,
  handoff_id : String,
) -> Result[@contracts.HandoffRecord?, String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM handoffs WHERE id=?1",
      Some(handoff_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if rows.is_empty() {
    return Ok(None)
  }
  Ok(handoff_parse_record(rows[0]))
}

///|
/// List Handoffs touching one Task, newest first. Used by both Task cards and
/// the Review projection.
pub fn MachineStore::list_handoffs_for_task(
  self : MachineStore,
  task_id : String,
) -> Result[Array[@contracts.HandoffRecord], String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM handoffs " +
      "WHERE from_task_id=?1 OR to_task_id=?1 " +
      "ORDER BY created_at DESC",
      Some(task_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let out : Array[@contracts.HandoffRecord] = []
  for row in rows {
    match handoff_parse_record(row) {
      Some(record) => out.push(record)
      None => ()
    }
  }
  Ok(out)
}

pub fn MachineStore::list_team_handoffs(
  self : MachineStore,
  team_id : String,
) -> Result[Array[@contracts.HandoffRecord], String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM handoffs WHERE team_id=?1 " +
      "ORDER BY created_at ASC",
      Some(team_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let out : Array[@contracts.HandoffRecord] = []
  for row in rows {
    match handoff_parse_record(row) {
      Some(record) => out.push(record)
      None => ()
    }
  }
  Ok(out)
}

pub fn MachineStore::next_handoff_version(
  self : MachineStore,
  from_task_id : String,
  to_task_id : String,
) -> Result[Int, String] {
  try {
    let stmt = self.conn.prepare(
      "SELECT COALESCE(MAX(version),0) FROM handoffs " +
      "WHERE from_task_id=?1 AND to_task_id=?2",
    )
    stmt.bind(index=1, from_task_id)
    stmt.bind(index=2, to_task_id)
    let mut version = 0
    if stmt.step() {
      let value : Int64 = stmt.column(index=0)
      version = value.to_int()
    }
    stmt.finalize()
    Ok(version + 1)
  } catch {
    error => Err(sqlite_text(error))
  }
}

fn budget_reservation_parse_record(
  text : String,
) -> @contracts.BudgetReservation? {
  @contracts.budget_reservation_from_json(team_json_parse(text))
}

pub fn MachineStore::get_budget_reservation(
  self : MachineStore,
  reservation_id : String,
) -> Result[@contracts.BudgetReservation?, String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM budget_reservations WHERE id=?1",
      Some(reservation_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if rows.is_empty() {
    return Ok(None)
  }
  Ok(budget_reservation_parse_record(rows[0]))
}

pub fn MachineStore::get_budget_reservation_by_stable_key(
  self : MachineStore,
  stable_key : String,
) -> Result[@contracts.BudgetReservation?, String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM budget_reservations WHERE stable_key=?1",
      Some(stable_key),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  if rows.is_empty() {
    return Ok(None)
  }
  Ok(budget_reservation_parse_record(rows[0]))
}

pub fn MachineStore::list_team_budget_reservations(
  self : MachineStore,
  team_id : String,
) -> Result[Array[@contracts.BudgetReservation], String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM budget_reservations WHERE team_id=?1 " +
      "ORDER BY created_at ASC, id ASC",
      Some(team_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let out : Array[@contracts.BudgetReservation] = []
  for row in rows {
    match budget_reservation_parse_record(row) {
      Some(record) => out.push(record)
      None => ()
    }
  }
  Ok(out)
}

///|
pub fn MachineStore::list_team_tasks(
  self : MachineStore,
  team_id : String,
) -> Result[Array[@contracts.TaskRecord], String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM tasks WHERE team_id=?1 " +
      "ORDER BY created_at ASC",
      Some(team_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let out : Array[@contracts.TaskRecord] = []
  for row in rows {
    let parsed = @json.parse(row) catch {
      _ => @json.Json::empty_object()
    }
    match @contracts.task_from_json(parsed) {
      Some(record) => out.push(record)
      None => ()
    }
  }
  Ok(out)
}

pub fn MachineStore::list_team_runs(
  self : MachineStore,
  team_id : String,
) -> Result[Array[@contracts.RunRecord], String] {
  let rows = match
    self.team_record_json(
      "SELECT record_json FROM runs WHERE team_id=?1 " +
      "ORDER BY created_at ASC",
      Some(team_id),
    ) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  let out : Array[@contracts.RunRecord] = []
  for row in rows {
    let parsed = @json.parse(row) catch {
      _ => @json.Json::empty_object()
    }
    match @contracts.run_from_json(parsed) {
      Some(record) => out.push(record)
      None => ()
    }
  }
  Ok(out)
}

pub fn MachineStore::count_active_team_tasks(
  self : MachineStore,
  team_id : String,
) -> Result[Int, String] {
  try {
    let stmt = self.conn.prepare(
      "SELECT COUNT(*) FROM tasks WHERE team_id=?1 AND status IN " +
      "('planned','ready','running','waiting_approval','waiting_owner','blocked')",
    )
    stmt.bind(index=1, team_id)
    let mut count = 0
    if stmt.step() {
      let value : Int64 = stmt.column(index=0)
      count = value.to_int()
    }
    stmt.finalize()
    Ok(count)
  } catch {
    error => Err(sqlite_text(error))
  }
}

pub fn MachineStore::count_active_team_runs(
  self : MachineStore,
  team_id : String,
) -> Result[Int, String] {
  try {
    let stmt = self.conn.prepare(
      "SELECT COUNT(*) FROM runs WHERE team_id=?1 AND status IN " +
      "('queued','running','verifying','waiting_approval','waiting_input','lost')",
    )
    stmt.bind(index=1, team_id)
    let mut count = 0
    if stmt.step() {
      let value : Int64 = stmt.column(index=0)
      count = value.to_int()
    }
    stmt.finalize()
    Ok(count)
  } catch {
    error => Err(sqlite_text(error))
  }
}

///|
/// Count the Tasks that actually occupy a Bot: ready/running/waiting. Planned
/// and blocked Tasks are candidates, not work in flight, so they must not
/// count against the one-active-Task limit. `exclude_task_id` is the candidate
/// currently being scheduled.
pub fn MachineStore::count_active_bot_tasks_excluding(
  self : MachineStore,
  bot_id : String,
  exclude_task_id : String,
) -> Result[Int, String] {
  try {
    let stmt = self.conn.prepare(
      "SELECT COUNT(*) FROM tasks WHERE assignee_bot_id=?1 AND id<>?2 " +
      "AND status IN ('ready','running','waiting_approval','waiting_owner')",
    )
    stmt.bind(index=1, bot_id)
    stmt.bind(index=2, exclude_task_id)
    let mut count = 0
    if stmt.step() {
      let value : Int64 = stmt.column(index=0)
      count = value.to_int()
    }
    stmt.finalize()
    Ok(count)
  } catch {
    error => Err(sqlite_text(error))
  }
}

// ---------------------------------------------------------------------------
// Projection replay
// ---------------------------------------------------------------------------

///|
/// Rebuild Team/Plan/Handoff projections from the append-only event log.
/// Called at startup after the event log is authoritative again.
pub fn MachineStore::reconcile_team_projection(
  self : MachineStore,
) -> Result[(Int, Int, Int), String] {
  let events = match self.load_events_since(0L, 100_000) {
    Ok(value) => value
    Err(message) => return Err(message)
  }
  try {
    exec_raise(self.conn, "BEGIN IMMEDIATE")
    let mut teams = 0
    let mut plans = 0
    let mut handoffs = 0
    for event in events {
      if event.event_type == @contracts.EVENT_TEAM_CREATED ||
        event.event_type == @contracts.EVENT_TEAM_UPDATED ||
        event.event_type == @contracts.EVENT_TEAM_ARCHIVED ||
        event.event_type == @contracts.EVENT_TEAM_MEMBER_ADDED ||
        event.event_type == @contracts.EVENT_TEAM_MEMBER_REMOVED {
        match @contracts.team_from_json(event.payload) {
          Some(record) => {
            team_put_raw(self.conn, record)
            team_members_sync_raw(self.conn, record)
            teams = teams + 1
          }
          None => ()
        }
      } else if event.event_type == @contracts.EVENT_PLAN_PROPOSED ||
        event.event_type == @contracts.EVENT_PLAN_APPROVED ||
        event.event_type == @contracts.EVENT_PLAN_REJECTED ||
        event.event_type == @contracts.EVENT_PLAN_WITHDRAWN ||
        event.event_type == @contracts.EVENT_PLAN_SUPERSEDED {
        match @contracts.plan_from_json(event.payload) {
          Some(record) => {
            plan_put_raw(self.conn, record)
            plans = plans + 1
          }
          None => ()
        }
      } else if event.event_type == @contracts.EVENT_HANDOFF_SUBMITTED ||
        event.event_type == @contracts.EVENT_HANDOFF_ACCEPTED ||
        event.event_type == @contracts.EVENT_HANDOFF_REJECTED ||
        event.event_type == @contracts.EVENT_HANDOFF_SUPERSEDED {
        match @contracts.handoff_from_json(event.payload) {
          Some(record) => {
            handoff_put_raw(self.conn, record)
            handoffs = handoffs + 1
          }
          None => ()
        }
      } else if event.event_type == @contracts.EVENT_BUDGET_RESERVED ||
        event.event_type == @contracts.EVENT_BUDGET_RECONCILED ||
        event.event_type == @contracts.EVENT_BUDGET_RELEASED {
        match @contracts.budget_reservation_from_json(event.payload) {
          Some(record) => budget_reservation_put_raw(self.conn, record)
          None => ()
        }
      }
    }
    exec_raise(self.conn, "COMMIT")
    Ok((teams, plans, handoffs))
  } catch {
    error => {
      let _ = try { exec_raise(self.conn, "ROLLBACK") } catch { _ => () }
      Err(sqlite_text(error))
    }
  }
}
