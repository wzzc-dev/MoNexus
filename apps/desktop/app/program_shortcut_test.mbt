///|
test "shell shortcut declarations cover both platforms and Alt+Space" {
  let commands = @app.shell_shortcut_commands(Model::new())
  assert_eq(commands.length(), 5)
  let mut new_chat = 0
  let mut search = 0
  let mut float_toggle = 0
  for program_command in commands {
    let action = program_command.command()
    guard action.shortcut is Some(shortcut) else {
      fail("every shell shortcut must advertise its chord")
    }
    match program_command.message() {
      NewChat => {
        assert_eq(shortcut.key, "n")
        assert_true(shortcut.modifiers.meta || shortcut.modifiers.control)
        assert_false(shortcut.modifiers.alt || shortcut.modifiers.shift)
        new_chat = new_chat + 1
      }
      SelectPage(page) => {
        assert_true(page == Search)
        assert_eq(shortcut.key, "k")
        assert_true(shortcut.modifiers.meta || shortcut.modifiers.control)
        assert_false(shortcut.modifiers.alt || shortcut.modifiers.shift)
        search = search + 1
      }
      ToggleFloatWorkspace => {
        assert_eq(shortcut.key, "Space")
        assert_true(shortcut.modifiers.alt)
        assert_false(
          shortcut.modifiers.meta ||
          shortcut.modifiers.control ||
          shortcut.modifiers.shift,
        )
        float_toggle = float_toggle + 1
      }
      _ => fail("unexpected shell shortcut message")
    }
  }
  assert_eq(new_chat, 2)
  assert_eq(search, 2)
  assert_eq(float_toggle, 1)
}

///|
test "shell shortcuts dispatch through the runtime" {
  let state : Ref[Model] = Ref(Model::new())
  let harness = @test_support.WidgetHarness::from_program(
    program=@moui.Program::new_with_environment(
      init=() => (state.val, @moui.Effect::none()),
      update=(current, msg) => {
        let next = update(current, msg)
        state.val = next
        (next, @moui.Effect::none())
      },
      view=(model, environment) => view(model, environment),
    ).with_commands(commands=model => @app.shell_shortcut_commands(model)),
    width=1280.0,
    height=800.0,
  )
  harness.dispatch(
    @core.Keyboard(
      @core.KeyboardEvent::new(
        key="n",
        modifiers=@core.KeyModifiers::new(meta=true),
      ),
    ),
  )
  assert_true(state.val.composing_new_chat)
  assert_true(state.val.page == Workroom)
  harness.dispatch(
    @core.Keyboard(
      @core.KeyboardEvent::new(
        key="k",
        modifiers=@core.KeyModifiers::new(control=true),
      ),
    ),
  )
  assert_true(state.val.page == Search)
  harness.dispatch(
    @core.Keyboard(
      @core.KeyboardEvent::new(
        key="Space",
        modifiers=@core.KeyModifiers::new(alt=true),
      ),
    ),
  )
  assert_true(state.val.float.open)
}

///|
test "focused terminal keeps Ctrl+N and Ctrl+K for the PTY" {
  let model = terminal_input_runtime_model()
  assert_true(terminal_surface_focused(model))
  let commands = @app.shell_shortcut_commands(model)
  let mut meta_chords = 0
  for program_command in commands {
    let action = program_command.command()
    guard action.shortcut is Some(shortcut) else {
      fail("every shell shortcut must advertise its chord")
    }
    assert_false(shortcut.modifiers.control)
    if shortcut.modifiers.meta {
      meta_chords = meta_chords + 1
    }
  }
  assert_eq(meta_chords, 2)
}
