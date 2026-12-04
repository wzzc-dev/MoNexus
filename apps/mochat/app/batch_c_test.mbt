///|
/// Batch C evidence is reproducible: every shipped scene is rendered at the
/// reference size and checked for zero-width text, horizontal overflow and the
/// right-edge anchors frozen by C2-C5.

///|
test "batch C scenes keep text bounds and right-edge anchors" {
  let scenes : Array[String] = [
    "chats", "contacts", "team", "discover", "tasks", "inbox", "machines", "me",
    "dark-chats", "dark-contacts", "dark-team", "dark-tasks", "dark-inbox", "dark-machines",
    "dark-me",
  ]
  let frame_of = fn(
    harness : @test_support.WidgetHarness,
    text : String,
  ) -> @core.Rect raise {
    match harness.text_frame(text) {
      Some(frame) => frame
      None => fail("missing text frame: " + text)
    }
  }
  let right_edge = fn(
    harness : @test_support.WidgetHarness,
    text : String,
  ) -> Double raise {
    let frame = frame_of(harness, text)
    frame.origin.x + frame.size.width
  }
  for scene in scenes {
    @env.set_env_var("MOCHAT_SCENE", scene)
    let harness = @test_support.WidgetHarness::from_program(
      program=program(),
      width=1280.0,
      height=800.0,
    )
    @env.unset_env_var("MOCHAT_SCENE")
    for command in harness.commands() {
      match command {
        @core.DrawCommand::DrawText(run) => {
          if run.text != "" {
            assert_true(run.frame.size.width > 0.0)
          }
          assert_true(run.frame.origin.x >= -0.5)
          assert_true(run.frame.origin.x + run.frame.size.width <= 1280.5)
        }
        _ => ()
      }
    }
    if scene == "tasks" || scene == "dark-tasks" {
      let title = frame_of(harness, "Gate 0B 阻断项复核")
      assert_true((title.origin.x - 453.0).abs() <= 0.5)
      assert_true((right_edge(harness, "高") - 1233.0).abs() <= 0.5)
    }
    if scene == "inbox" || scene == "dark-inbox" {
      assert_true((right_edge(harness, "全部已读") - 1244.0).abs() <= 0.5)
    }
    if scene == "machines" || scene == "dark-machines" {
      let name = frame_of(harness, "本地机器")
      assert_true((name.origin.x - 503.0).abs() <= 0.5)
      assert_true((right_edge(harness, "在线") - 1233.0).abs() <= 0.5)
    }
    if scene == "me" || scene == "dark-me" {
      let mut dot_right = -1.0
      for command in harness.commands() {
        match command {
          @core.DrawCommand::FillRoundedRectBrush({ rect, radius: _, }, _) =>
            if rect.size.width >= 9.5 &&
              rect.size.width <= 10.5 &&
              rect.size.height >= 9.5 &&
              rect.size.height <= 10.5 &&
              rect.origin.x > 1000.0 {
              dot_right = dot_right.max(rect.origin.x + rect.size.width)
            }
          _ => ()
        }
      }
      assert_true(dot_right > 1226.0 && dot_right < 1235.0)
    }
  }
}
