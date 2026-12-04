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
  assert_false(harness.has_text("共同项目"))
  // Open the right-side chat detail panel.
  harness.tap_at(x=1250.0, y=32.0)
  assert_true(harness.has_text("共同项目"))
  // The rail is icon-only by design; tap the Contacts slot directly.
  harness.tap_at(x=38.0, y=164.0)
  assert_true(harness.has_text("参与项目"))
  assert_true(harness.has_text("搜索联系人"))
  harness.tap_text("Team Lite 交付组")
  assert_true(harness.has_text("计划进度"))
  assert_true(harness.has_text("计划已更新 · 3/5 完成"))
}

///|
test "tasks board filters and sorts through header actions" {
  @env.set_env_var("MOCHAT_SCENE", "tasks")
  let harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  @env.unset_env_var("MOCHAT_SCENE")
  assert_true(harness.has_text("任务"))
  assert_true(harness.has_text("5 项 · 4 项进行中"))
  assert_true(harness.has_text("T-121"))
  // Filter cycles All -> Active -> Done from the 28pt header action.
  harness.tap_at(x=1212.0, y=32.0)
  assert_true(harness.has_text("4 项 · 进行中"))
  harness.tap_at(x=1212.0, y=32.0)
  assert_true(harness.has_text("1 项 · 已完成"))
  assert_true(harness.has_text("T-132"))
  assert_false(harness.has_text("T-121"))
  // The more action opens the sort menu; picking priority reorders rows.
  harness.tap_at(x=1246.0, y=32.0)
  assert_true(harness.has_text("按优先级"))
  harness.tap_text("按优先级")
  assert_false(harness.has_text("按优先级"))
  // The search action swaps the title block for an inline field.
  harness.tap_at(x=1178.0, y=32.0)
  assert_true(harness.has_text("搜索任务"))
  harness.tap_at(x=1178.0, y=32.0)
  assert_false(harness.has_text("搜索任务"))
}

///|
test "inbox mark all read clears the unread header action" {
  @env.set_env_var("MOCHAT_SCENE", "inbox")
  let harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  @env.unset_env_var("MOCHAT_SCENE")
  assert_true(harness.has_text("2 条未读"))
  assert_true(harness.has_text("全部已读"))
  harness.tap_text("全部已读")
  assert_true(harness.has_text("0 条未读"))
  assert_false(harness.has_text("全部已读"))
}

///|
test "machines board keeps a fixed status column" {
  @env.set_env_var("MOCHAT_SCENE", "machines")
  let harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  @env.unset_env_var("MOCHAT_SCENE")
  assert_true(harness.has_text("本地机器"))
  assert_true(harness.has_text("在线"))
  assert_true(harness.has_text("离线"))
  let right_edge = fn(text : String) -> Double {
    match harness.text_frame(text) {
      Some(frame) => frame.origin.x + frame.size.width
      None => -1.0
    }
  }
  assert_eq(right_edge("在线"), right_edge("离线"))
  assert_true(right_edge("在线") > 1232.0 && right_edge("在线") < 1234.0)
}

///|
test "settings rows keep WeChat rhythm and theme radios stay in the right column" {
  @env.set_env_var("MOCHAT_SCENE", "me")
  let harness = @test_support.WidgetHarness::from_program(
    program=program(),
    width=1280.0,
    height=800.0,
  )
  @env.unset_env_var("MOCHAT_SCENE")
  assert_true(harness.has_text("外观"))
  assert_true(harness.has_text("主机连接"))
  let work_text_y = fn(text : String) -> Double {
    let mut y = -1.0
    for command in harness.commands() {
      match command {
        @core.DrawCommand::DrawText(run) =>
          if run.text == text && run.frame.origin.x > 400.0 {
            y = run.frame.origin.y
          }
        _ => ()
      }
    }
    y
  }
  let light_y = work_text_y("浅色")
  let dark_y = work_text_y("深色")
  assert_true((dark_y - light_y - 45.0).abs() <= 0.5)
  let dot_right = fn() -> Double {
    let mut right = -1.0
    for command in harness.commands() {
      match command {
        @core.DrawCommand::FillRoundedRectBrush({ rect, radius: _, }, _) =>
          if rect.size.width >= 9.5 &&
            rect.size.width <= 10.5 &&
            rect.size.height >= 9.5 &&
            rect.size.height <= 10.5 &&
            rect.origin.x > 1000.0 {
            right = right.max(rect.origin.x + rect.size.width)
          }
        _ => ()
      }
    }
    right
  }
  let light_dot_right = dot_right()
  assert_true(light_dot_right > 1226.0 && light_dot_right < 1235.0)
  harness.tap_text("深色")
  assert_true(harness.has_text("工作区"))
  assert_true(
    (work_text_y("深色") - work_text_y("浅色") - 45.0).abs() <= 0.5,
  )
  let dark_dot_right = dot_right()
  assert_true(dark_dot_right > 1226.0 && dark_dot_right < 1235.0)
}
