///|
test "ACP prompt error fails the Run boundary" {
  let session = @contracts.AgentSessionRecord::new(
    id="ags_test",
    agent_id="agw_test",
    mode=@contracts.AGENT_MODE_ACP,
    cwd="/tmp",
    started_at="2026-12-02T00:00:00Z",
  )
  let completed : @contracts.AgentSessionRecord = {
    ..session,
    state: @contracts.AGENT_STATE_IDLE,
    stop_reason: @contracts.AGENT_STOP_END_TURN,
  }
  assert_eq(agent_turn_failure(completed), None)
  let failed : @contracts.AgentSessionRecord = {
    ..completed,
    stop_reason: @contracts.AGENT_STOP_ERROR,
    last_error: "mock exec-file failed",
  }
  match agent_turn_failure(failed) {
    Some(message) => assert_true(message.contains("agent turn failed"))
    None => fail("ACP prompt error was treated as a successful turn")
  }
}
