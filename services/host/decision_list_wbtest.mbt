///|
/// `decision.list` must honor the run_id filter. A failure-policy Decision for
/// one Run must not mask a permission Decision for another Run in the Inbox.
async test "decision.list filters pending decisions by run_id" {
  let state = host_test_state("/tmp/monexus-decision-list-test", false) catch {
    error => fail(error.to_string())
  }
  let now = "2026-12-02T00:00:00Z"
  let recovery = @contracts.DecisionRecord::new(
    id=@contracts.new_id("dec", 9_300L),
    kind=@contracts.DECISION_KIND_RECOVERY,
    title="Run stopped: first",
    detail="failure policy",
    session_id="",
    agent_id="mock",
    options=[],
    created_at=now,
    run_id="run_first",
  )
  let permission = @contracts.DecisionRecord::new(
    id=@contracts.new_id("dec", 9_301L),
    kind=@contracts.DECISION_KIND_PERMISSION,
    title="permission",
    detail="second run",
    session_id="agt_second",
    agent_id="mock",
    options=[],
    created_at=now,
    run_id="run_second",
  )
  state.mutex.acquire()
  for decision in [recovery, permission] {
    match
      state.append_decision_event(
        @contracts.EVENT_DECISION_REQUESTED,
        decision.id,
        @contracts.decision_payload(decision),
        decision,
      ) {
      Ok(_) => ()
      Err(message) => {
        state.mutex.release()
        fail("cannot append Decision: " + message)
      }
    }
  }
  state.mutex.release()
  let sink = host_test_sink()
  let params : Map[String, @json.Json] = Map([
    ("status", @contracts.json_string("pending")),
    ("run_id", @contracts.json_string("run_second")),
  ])
  let request = @contracts.RpcRequest::new(
    "req_decision_list",
    @contracts.METHOD_DECISION_LIST,
    params,
  )
  handle_decision_list(state, sink, request, "cid_decision_list")
  let text = sink.queue.get() catch { _ => fail("no RPC response") }
  let result = bots_host_result(text)
  let decisions = match result {
    @json.Json::Object(fields) =>
      match fields.get("decisions") {
        Some(@json.Json::Array(items)) => items
        _ => fail("decision.list result has no decisions array")
      }
    _ => fail("decision.list result has no decisions array")
  }
  assert_eq(decisions.length(), 1)
  let listed = match @contracts.decision_from_json(decisions[0]) {
    Some(value) => value
    None => fail("decision.list returned a malformed Decision")
  }
  assert_eq(listed.id, permission.id)
  assert_eq(listed.run_id, "run_second")
  state.store.close()
}
