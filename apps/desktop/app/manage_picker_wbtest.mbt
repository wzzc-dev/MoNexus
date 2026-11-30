///|
fn manage_picker_test_machine(
  id : String,
  name : String,
  status : String,
) -> @contracts.MachineRecord {
  {
    id,
    kind: @contracts.MACHINE_KIND_SSH,
    name,
    host: "127.0.0.1",
    port: 2222,
    user: "tester",
    identity: "/tmp/key",
    use_ssh_config: false,
    host_key_policy: @contracts.MACHINE_HOST_KEY_POLICY_ACCEPT_NEW,
    known_hosts_file: "",
    status,
    profile: None,
    ssh_effective: Map([]),
    ssh_effective_error: "",
    last_seen: "",
    last_error: "",
    created_at: "2026-01-01T00:00:00Z",
    updated_at: "2026-01-01T00:00:00Z",
  }
}

///|
fn manage_picker_test_count_text(
  commands : Array[@core.DrawCommand],
  text : String,
) -> Int32 {
  let mut count = 0
  for command in commands {
    match command {
      DrawText({ text: value, .. }) if value == text => count = count + 1
      _ => ()
    }
  }
  count
}

///|
fn manage_picker_test_settle(
  harness : @test_support.WidgetHarness,
  time_ms~ : Double,
) -> Unit {
  ignore(harness.runtime().draw_frame())
  harness.runtime().advance_time(time_ms)
  ignore(harness.runtime().draw_frame())
}

///|
test "Manage machine picker closes after a real pointer selection and outside tap" {
  let (manage, _) = update_full(Model::new(), SelectPage(Manage))
  let manage = update(
    manage,
    MachinesLoaded([
      manage_picker_test_machine("mch_remote", "Build box", "online"),
    ]),
  )
  let cell : Ref[Model] = Ref(manage)
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::new_with_environment(
      init=() => (cell.val, @moui.Effect::none()),
      update=(current, msg) => {
        let next = update(current, msg)
        cell.val = next
        (next, @moui.Effect::none())
      },
      view=(model, environment) => {
        let _ = environment
        @views.column(
          [
            ui_select_field(
              tr(model.lang, "Machine", "机器"),
              machine_menu_items(model, fn(value) {
                ProjectMachineSelect(value)
              }),
              model.project.machine_id,
              model.project.machine_picker_open,
              fn(open) { ProjectMachinePicker(open) },
              tr(model.lang, "Select a machine", "选择机器"),
              240.0,
            ),
          ],
          spacing=8.0,
        ).padding(20.0)
      },
    ),
    width=640.0,
    height=320.0,
  )
  assert_eq(
    manage_picker_test_count_text(harness.commands(), "Local machine"),
    1,
  )
  harness.tap_text("Local machine")
  assert_eq(
    manage_picker_test_count_text(harness.commands(), "Local machine"),
    2,
  )
  harness.tap_text("Build box")
  assert_false(cell.val.project.machine_picker_open)
  assert_eq(cell.val.project.machine_id, "mch_remote")
  manage_picker_test_settle(harness, time_ms=400.0)
  assert_eq(
    manage_picker_test_count_text(harness.commands(), "Build box"),
    1,
  )
  harness.tap_text("Build box")
  assert_eq(manage_picker_test_count_text(harness.commands(), "Build box"), 2)
  harness.tap_at(x=620.0, y=310.0)
  assert_false(cell.val.project.machine_picker_open)
  manage_picker_test_settle(harness, time_ms=800.0)
  assert_eq(manage_picker_test_count_text(harness.commands(), "Build box"), 1)
  harness.tap_text("Build box")
  assert_eq(manage_picker_test_count_text(harness.commands(), "Build box"), 2)
  ignore(harness.runtime().dispatch_presentation_escape())
  assert_false(cell.val.project.machine_picker_open)
  manage_picker_test_settle(harness, time_ms=1200.0)
  assert_eq(manage_picker_test_count_text(harness.commands(), "Build box"), 1)
}

///|
test "Long select option truncates on the trigger and stays whole when open" {
  let long_name = "Build box for the remote staging cluster with a deliberately long name"
  let (manage, _) = update_full(Model::new(), SelectPage(Manage))
  let manage = update(
    manage,
    MachinesLoaded([
      manage_picker_test_machine("mch_long", long_name, "online"),
    ]),
  )
  let manage = update(manage, ProjectMachineSelect("mch_long"))
  let cell : Ref[Model] = Ref(manage)
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::new_with_environment(
      init=() => (cell.val, @moui.Effect::none()),
      update=(current, msg) => {
        let next = update(current, msg)
        cell.val = next
        (next, @moui.Effect::none())
      },
      view=(model, environment) => {
        let _ = environment
        @views.column(
          [
            ui_select_field(
              tr(model.lang, "Machine", "机器"),
              machine_menu_items(model, fn(value) {
                ProjectMachineSelect(value)
              }),
              model.project.machine_id,
              model.project.machine_picker_open,
              fn(open) { ProjectMachinePicker(open) },
              tr(model.lang, "Select a machine", "选择机器"),
              240.0,
            ),
          ],
          spacing=8.0,
        ).padding(20.0)
      },
    ),
    width=640.0,
    height=320.0,
  )
  let trigger_label = ui_truncate(long_name, 196.0, 13.0)
  assert_true(harness.has_text(trigger_label))
  assert_false(harness.has_text(long_name))
  harness.tap_text(trigger_label)
  assert_true(cell.val.project.machine_picker_open)
  manage_picker_test_settle(harness, time_ms=400.0)
  assert_true(harness.has_text(long_name))
  let frame = match harness.text_frame(long_name) {
    Some(frame) => frame
    None => fail("expected the full machine option")
  }
  assert_true(frame.size.width >= ui_advance(long_name, 13.0))
}

///|
test "Manage machine picker closes when its trigger is tapped again" {
  let (manage, _) = update_full(Model::new(), SelectPage(Manage))
  let manage = update(
    manage,
    MachinesLoaded([
      manage_picker_test_machine("mch_remote", "Build box", "online"),
    ]),
  )
  let cell : Ref[Model] = Ref(manage)
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::new_with_environment(
      init=() => (cell.val, @moui.Effect::none()),
      update=(current, msg) => {
        let next = update(current, msg)
        cell.val = next
        (next, @moui.Effect::none())
      },
      view=(model, environment) => {
        let _ = environment
        @views.column(
          [
            ui_select_field(
              tr(model.lang, "Machine", "机器"),
              machine_menu_items(model, fn(value) {
                ProjectMachineSelect(value)
              }),
              model.project.machine_id,
              model.project.machine_picker_open,
              fn(open) { ProjectMachinePicker(open) },
              tr(model.lang, "Select a machine", "选择机器"),
              240.0,
            ),
          ],
          spacing=8.0,
        ).padding(20.0)
      },
    ),
    width=640.0,
    height=320.0,
  )
  let trigger = match harness.text_frame("Local machine") {
    Some(frame) => frame
    None => fail("expected machine picker trigger")
  }
  let x = trigger.origin.x + trigger.size.width / 2.0
  let y = trigger.origin.y + trigger.size.height / 2.0
  harness.tap_at(x~, y~)
  assert_true(cell.val.project.machine_picker_open)
  manage_picker_test_settle(harness, time_ms=200.0)
  harness.tap_at(x~, y~)
  assert_false(cell.val.project.machine_picker_open)
  manage_picker_test_settle(harness, time_ms=500.0)
  assert_eq(
    manage_picker_test_count_text(harness.commands(), "Local machine"),
    1,
  )
}

///|
test "Manage machine picker scrolls to every machine and closes on selection" {
  let (manage, _) = update_full(Model::new(), SelectPage(Manage))
  let machines : Array[@contracts.MachineRecord] = []
  for index in 1..=12 {
    let label = if index < 10 {
      "Machine 0" + index.to_string()
    } else {
      "Machine " + index.to_string()
    }
    machines.push(
      manage_picker_test_machine("mch_\{index}", label, "online"),
    )
  }
  let manage = update(manage, MachinesLoaded(machines))
  let cell : Ref[Model] = Ref(manage)
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::new_with_environment(
      init=() => (cell.val, @moui.Effect::none()),
      update=(current, msg) => {
        let next = update(current, msg)
        cell.val = next
        (next, @moui.Effect::none())
      },
      view=(model, environment) => {
        let _ = environment
        @views.column(
          [
            ui_select_field(
              tr(model.lang, "Machine", "机器"),
              machine_menu_items(model, fn(value) {
                ProjectMachineSelect(value)
              }),
              model.project.machine_id,
              model.project.machine_picker_open,
              fn(open) { ProjectMachinePicker(open) },
              tr(model.lang, "Select a machine", "选择机器"),
              240.0,
            ),
          ],
          spacing=8.0,
        ).padding(20.0)
      },
    ),
    width=640.0,
    height=480.0,
  )
  harness.tap_text("Local machine")
  assert_true(cell.val.project.machine_picker_open)
  assert_true(harness.has_text("Machine 01"))
  let frame = match harness.text_frame("Machine 01") {
    Some(frame) => frame
    None => fail("expected first machine row")
  }
  let x = frame.origin.x + frame.size.width / 2.0
  let y = frame.origin.y + frame.size.height / 2.0
  harness.dispatch(
    @core.Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x~, y~),
        phase=@core.PointerPhase::Move,
        wheel_delta=@core.Point::new(x=0.0, y=-500.0),
      ),
    ),
  )
  assert_true(harness.has_text("Machine 12"))
  harness.tap_text("Machine 12")
  assert_eq(cell.val.project.machine_id, "mch_12")
  assert_false(cell.val.project.machine_picker_open)
}

///|
test "Manage page pickers open in the full shell layout" {
  let (manage, _) = update_full(Model::new(), SelectPage(Manage))
  let cell : Ref[Model] = Ref(manage)
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::new_with_environment(
      init=() => (cell.val, @moui.Effect::none()),
      update=(current, msg) => {
        let next = update(current, msg)
        cell.val = next
        (next, @moui.Effect::none())
      },
      view=(model, environment) => view(model, environment),
    ),
    width=1280.0,
    height=800.0,
  )
  ignore(harness.runtime().draw_frame())

  harness.tap_text("Loading projects...")
  assert_true(cell.val.project.project_picker_open)
  ignore(harness.runtime().draw_frame())
  harness.tap_at(x=1240.0, y=780.0)
  assert_false(cell.val.project.project_picker_open)
  manage_picker_test_settle(harness, time_ms=400.0)

  harness.tap_text("All Bots")
  assert_true(cell.val.project.chat_bot_picker_open)
  ignore(harness.runtime().draw_frame())
  ignore(harness.runtime().dispatch_presentation_escape())
  assert_false(cell.val.project.chat_bot_picker_open)
  manage_picker_test_settle(harness, time_ms=800.0)

  let machine_trigger = match harness.text_frame("Local machine") {
    Some(frame) => frame
    None => fail("expected machine picker trigger")
  }
  let machine_x = machine_trigger.origin.x + machine_trigger.size.width / 2.0
  let machine_y = machine_trigger.origin.y + machine_trigger.size.height / 2.0
  harness.tap_at(x=machine_x, y=machine_y)
  assert_true(cell.val.project.machine_picker_open)
  ignore(harness.runtime().draw_frame())
  harness.tap_at(x=machine_x, y=machine_y)
  assert_false(cell.val.project.machine_picker_open)
  manage_picker_test_settle(harness, time_ms=1200.0)
}
