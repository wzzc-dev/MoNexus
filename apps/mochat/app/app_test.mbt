///|
test "widget harness renders the shell and navigates pages" {
  @env.unset_env_var("MOCHAT_SCENE")
  let harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  assert_true(harness.has_text("墨枢小助手"))
  assert_true(harness.has_text("Team Lite 交付组"))
  assert_true(harness.has_text("发送"))
  assert_true(harness.has_text("共同项目"))
  // The rail is icon-only by design; tap the Contacts slot directly.
  harness.tap_at(x=32.0, y=165.0)
  assert_true(harness.has_text("参与项目"))
  assert_true(harness.has_text("搜索联系人"))
  harness.tap_text("Team Lite 交付组")
  assert_true(harness.has_text("计划进度"))
  assert_true(
    harness.has_text(
      "今天的计划是收敛 S4c 证据，然后把 Gate 0B 的阻断项清零。",
    ),
  )
}
