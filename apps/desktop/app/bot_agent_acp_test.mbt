///|
test "ACP launch exposes command and arguments for custom ACP agents" {
  let bot = @contracts.BotRecord::new(
    id="bot_a",
    org_id="org_1",
    name="Ada",
    created_at="2026-01-01T00:00:00Z",
    software_allowlist=["claude-code"],
  )
  let model = update(Model::new(), BotsLoaded([bot]))
  let (opened, _) = update_full(model, OpenBotAgents("bot_a"))
  let harness = test_harness_for_model(opened)
  assert_true(harness.has_text("Arguments"))
}
