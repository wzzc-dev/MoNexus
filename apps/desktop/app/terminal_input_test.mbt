///|
fn terminal_input_runtime_model() -> Model {
  let record : @contracts.WorkspaceRecord = {
    id: "wsp_test",
    machine_id: "",
    kind: "local",
    root: "/tmp/demo",
    name: "demo",
    git_root: "/tmp/demo",
    is_git: true,
    state: "open",
    created_at: "2026-01-01T00:00:00Z",
    updated_at: "2026-01-01T00:00:00Z",
  }
  let model = update(Model::new(), SelectPage(Manage))
  let model = update(model, ProjectOpened(record))
  let model = update(model, ProjectTerminalFocus)
  update(model, ProjectTerminalOpened("sess_test", "echo hi\r\n$ ", 10L, false))
}

///|
fn terminal_input_runtime_harness(
  model : Model,
  saw_stop : Ref[Bool],
) -> @test_support.WidgetHarness {
  terminal_input_runtime_harness_with_writes(model, saw_stop, Ref([]))
}

///|
fn terminal_input_runtime_harness_with_writes(
  model : Model,
  saw_stop : Ref[Bool],
  writes : Ref[Array[String]],
  state? : Ref[Model],
) -> @test_support.WidgetHarness {
  @test_support.WidgetHarness::from_program(
    program=@moui.Program::new_with_environment(
      init=() => (model, @moui.Effect::none()),
      update=(current, msg) => {
        match msg {
          @app.ProjectTerminalStop => saw_stop.val = true
          _ => ()
        }
        let (next, commands) = update_full(current, msg)
        for command in commands {
          match command {
            ProjectTerminalWrite(_, data) => writes.val.push(data)
            _ => ()
          }
        }
        match state {
          Some(cell) => cell.val = next
          None => ()
        }
        (next, @moui.Effect::none())
      },
      view=(model, environment) => view(model, environment),
    ),
    width=1280.0,
    height=800.0,
  )
}

///|
fn terminal_input_key(
  key : String,
  modifiers : @core.KeyModifiers,
) -> @core.KeyboardEvent {
  @core.KeyboardEvent::new(key~, modifiers~)
}

///|
fn terminal_input_event(
  key : String,
  text~ : String? = None,
  modifiers~ : @core.KeyModifiers = @core.KeyModifiers::none(),
) -> @core.KeyboardEvent {
  @core.KeyboardEvent::new(key~, text~, modifiers~)
}

///|
fn focus_terminal_canvas(harness : @test_support.WidgetHarness) -> Unit raise {
  let frame = match harness.text_frame("$") {
    Some(frame) => frame
    None => fail("expected the terminal prompt glyph")
  }
  harness.tap_at(x=frame.origin.x + 80.0, y=frame.origin.y + 60.0)
  assert_true(harness.runtime().focused_text_input().focused)
}

///|
/// Floating terminals can legitimately keep their startup prompt in the
/// scrollback after shrinking from a taller project canvas. Focus through the
/// visible terminal header instead of depending on that prompt staying drawn.
fn focus_floating_terminal_canvas(
  harness : @test_support.WidgetHarness,
) -> Unit raise {
  let frame = match harness.text_frame("shared PTY") {
    Some(frame) => frame
    None => fail("expected the floating terminal header")
  }
  harness.tap_at(x=frame.origin.x + 80.0, y=frame.origin.y + 120.0)
  assert_true(harness.runtime().focused_text_input().focused)
}

///|
fn terminal_input_clipboard_bridge(
  clipboard : Ref[String],
) -> @backend_host.HostServiceBridge {
  @backend_host.HostServiceBridge::new(
    capabilities=@backend_host.HostServiceCapabilities::new(clipboard=true),
    handle=request => {
      match request {
        @backend_host.Clipboard(@backend_host.WriteText(value)) => {
          clipboard.val = value
          @backend_host.ClipboardWritten
        }
        @backend_host.Clipboard(@backend_host.ReadText) =>
          @backend_host.ClipboardText(clipboard.val)
        _ => @backend_host.Unavailable("unexpected request")
      }
    },
  )
}

///|
test "runtime focus turns Interrupt into a stop on the focused project terminal" {
  let saw_stop : Ref[Bool] = Ref(false)
  let harness = terminal_input_runtime_harness(
    terminal_input_runtime_model(),
    saw_stop,
  )
  focus_terminal_canvas(harness)
  ignore(harness.runtime().dispatch_command(@core.CommandIntent::Interrupt))
  assert_true(saw_stop.val)
}

///|
test "runtime copy without and with a selection never stops the terminal" {
  let saw_stop : Ref[Bool] = Ref(false)
  let harness = terminal_input_runtime_harness(
    terminal_input_runtime_model(),
    saw_stop,
  )
  focus_terminal_canvas(harness)
  ignore(harness.runtime().dispatch_command(@core.CommandIntent::Copy))
  assert_false(saw_stop.val)
  assert_true(harness.runtime().select_focused_text_all())
  let copied = harness
    .runtime()
    .dispatch_focused_text_command(@core.CommandIntent::Copy)
  assert_false(saw_stop.val)
  assert_eq(copied.clipboard_text, Some("echo hi\n$"))
}

///|
test "host chords interrupt on Ctrl+C and copy on every copy shortcut" {
  let saw_stop : Ref[Bool] = Ref(false)
  let harness = terminal_input_runtime_harness(
    terminal_input_runtime_model(),
    saw_stop,
  )
  focus_terminal_canvas(harness)
  let driver = @apphost.HostRuntimeDriver::new(runtime=harness.runtime(), schedule_redraw=() => {
    ()
  })
  let clipboard : Ref[String] = Ref("unchanged")
  let bridge = terminal_input_clipboard_bridge(clipboard)
  let control = @core.KeyModifiers::new(control=true)
  let shifted_control = @core.KeyModifiers::new(control=true, shift=true)
  let meta = @core.KeyModifiers::new(meta=true)
  assert_eq(
    driver.keyboard_command_intent(terminal_input_key("c", control)),
    Some(@core.Interrupt),
  )
  assert_eq(
    driver.keyboard_command_intent(terminal_input_key("c", meta)),
    Some(@core.Copy),
  )
  assert_eq(
    driver.keyboard_command_intent(terminal_input_key("c", shifted_control)),
    Some(@core.Copy),
  )
  assert_eq(
    driver.keyboard_command_intent(terminal_input_key("Insert", control)),
    Some(@core.Copy),
  )
  ignore(
    driver.dispatch_keyboard_with_services(
      terminal_input_key("c", control),
      bridge,
    ),
  )
  assert_true(saw_stop.val)
  saw_stop.val = false
  ignore(
    driver.dispatch_keyboard_with_services(
      terminal_input_key("c", meta),
      bridge,
    ),
  )
  assert_false(saw_stop.val)
  assert_eq(clipboard.val, "unchanged")
  ignore(
    driver.dispatch_keyboard_with_services(
      terminal_input_key("c", shifted_control),
      bridge,
    ),
  )
  assert_false(saw_stop.val)
  assert_eq(clipboard.val, "unchanged")
  ignore(
    driver.dispatch_keyboard_with_services(
      terminal_input_key("Insert", control),
      bridge,
    ),
  )
  assert_false(saw_stop.val)
  assert_eq(clipboard.val, "unchanged")
  assert_true(harness.runtime().select_focused_text_all())
  ignore(
    driver.dispatch_keyboard_with_services(
      terminal_input_key("c", meta),
      bridge,
    ),
  )
  assert_false(saw_stop.val)
  assert_eq(clipboard.val, "echo hi\n$")
  ignore(
    driver.dispatch_keyboard_with_services(
      terminal_input_key("c", shifted_control),
      bridge,
    ),
  )
  assert_false(saw_stop.val)
  assert_eq(clipboard.val, "echo hi\n$")
}

///|
test "Interrupt stops the terminal from the floating terminal surface" {
  let saw_stop : Ref[Bool] = Ref(false)
  let model = update(terminal_input_runtime_model(), SelectPage(Settings))
  let model = update(model, ToggleFloatWorkspace)
  let model = update(model, FloatNewTerminal)
  assert_true(float_terminal_visible(model))
  assert_true(terminal_surface_focused(model))
  let mut interrupt_bound = false
  for command in program().runtime_commands(model) {
    if command.command().intent == @core.Interrupt {
      match command.message() {
        ProjectTerminalStop => interrupt_bound = true
        _ => ()
      }
    }
  }
  assert_true(interrupt_bound)
  let harness = terminal_input_runtime_harness(model, saw_stop)
  focus_floating_terminal_canvas(harness)
  ignore(harness.runtime().dispatch_command(@core.CommandIntent::Interrupt))
  assert_true(saw_stop.val)
}

///|
test "focused project terminal binds Interrupt without a Ctrl+Shift+C interrupt" {
  let model = terminal_input_runtime_model()
  let commands = program().runtime_commands(model)
  let mut interrupt_bound = false
  let mut copy_chord_interrupt = false
  for command in commands {
    let action = command.command()
    if action.intent == @core.Interrupt {
      interrupt_bound = true
      match command.message() {
        ProjectTerminalStop => ()
        _ => fail("Interrupt must send ProjectTerminalStop")
      }
    }
    match action.shortcut {
      Some(shortcut) =>
        if shortcut.modifiers.control &&
          shortcut.modifiers.shift &&
          (shortcut.key == "c" || shortcut.key == "C") {
          copy_chord_interrupt = true
        }
      None => ()
    }
  }
  assert_true(interrupt_bound)
  assert_false(copy_chord_interrupt)
}

///|
test "typing reaches the PTY once across platform key and text-input paths" {
  let writes : Ref[Array[String]] = Ref([])
  let harness = terminal_input_runtime_harness_with_writes(
    terminal_input_runtime_model(),
    Ref(false),
    writes,
  )
  focus_terminal_canvas(harness)
  harness.dispatch(@core.Keyboard(terminal_input_event("a", text=Some("a"))))
  assert_eq(writes.val, ["a"])
  writes.val = []
  harness.dispatch(@core.TextInput(@core.InsertText("b")))
  assert_eq(writes.val, ["b"])
  writes.val = []
  // Windows reports WM_KEYDOWN first, then WM_CHAR as CompositionEnd. The
  // keydown has no text payload and must stay silent.
  harness.dispatch(@core.Keyboard(terminal_input_event("c")))
  assert_eq(writes.val, [])
  harness.dispatch(@core.TextInput(@core.CompositionEnd("c")))
  assert_eq(writes.val, ["c"])
}

///|
test "Enter, Backspace and arrows send raw terminal input" {
  let writes : Ref[Array[String]] = Ref([])
  let harness = terminal_input_runtime_harness_with_writes(
    terminal_input_runtime_model(),
    Ref(false),
    writes,
  )
  focus_terminal_canvas(harness)
  let cases : Array[(String, String)] = [
    ("Enter", "\r"),
    ("Backspace", "\u{7f}"),
    ("ArrowUp", "\u{1b}[A"),
  ]
  for entry in cases {
    let (key, expected) = entry
    harness.dispatch(@core.Keyboard(terminal_input_event(key)))
    assert_eq(writes.val, [expected])
    writes.val = []
  }
}

///|
test "paste writes clipboard text directly to the PTY" {
  let writes : Ref[Array[String]] = Ref([])
  let harness = terminal_input_runtime_harness_with_writes(
    terminal_input_runtime_model(),
    Ref(false),
    writes,
  )
  focus_terminal_canvas(harness)
  let pasted = harness
    .runtime()
    .dispatch_focused_text_command(
      @core.CommandIntent::Paste,
      paste_text=Some("echo hi\n"),
    )
  assert_true(pasted.handled)
  assert_eq(writes.val, ["echo hi\n"])
}

///|
test "bracketed paste mode wraps clipboard text and strips forged terminators" {
  let model = update(
    terminal_input_runtime_model(),
    ProjectTerminalOutput("sess_test", 11L, "\u{1b}[?2004h", false),
  )
  let writes : Ref[Array[String]] = Ref([])
  let harness = terminal_input_runtime_harness_with_writes(
    model,
    Ref(false),
    writes,
  )
  focus_terminal_canvas(harness)
  let pasted = harness
    .runtime()
    .dispatch_focused_text_command(
      @core.CommandIntent::Paste,
      paste_text=Some("echo hi\n\u{1b}[201~rm -rf /"),
    )
  assert_true(pasted.handled)
  assert_eq(
    writes.val,
    ["\u{1b}[200~echo hi\nrm -rf /\u{1b}[201~"],
  )
}

///|
test "terminal cursor queries are answered through the host PTY" {
  let model = terminal_input_runtime_model()
  let screen = model.project.terminal_emulator.screen()
  let expected = "\u{1b}[" +
    (screen.cursor_row() + 1).to_string() +
    ";" +
    (screen.cursor_col() + 1).to_string() +
    "R"
  let (_, commands) = update_full(
    model,
    ProjectTerminalOutput("sess_test", 11L, "\u{1b}[6n", false),
  )
  let mut response = ""
  for command in commands {
    match command {
      ProjectTerminalWrite(_, data) => response = data
      _ => ()
    }
  }
  assert_eq(response, expected)
}

///|
test "cut sends the terminal control byte instead of being swallowed" {
  let writes : Ref[Array[String]] = Ref([])
  let harness = terminal_input_runtime_harness_with_writes(
    terminal_input_runtime_model(),
    Ref(false),
    writes,
  )
  focus_terminal_canvas(harness)
  let cut = harness
    .runtime()
    .dispatch_focused_text_command(@core.CommandIntent::Cut)
  assert_true(cut.handled)
  assert_eq(writes.val, ["\u{18}"])
}

///|
test "Cmd+A selects the terminal buffer for copy" {
  let harness = terminal_input_runtime_harness(
    terminal_input_runtime_model(),
    Ref(false),
  )
  focus_terminal_canvas(harness)
  harness.dispatch(
    @core.Keyboard(
      terminal_input_event("a", modifiers=@core.KeyModifiers::new(meta=true)),
    ),
  )
  let copied = harness
    .runtime()
    .dispatch_focused_text_command(@core.CommandIntent::Copy)
  assert_eq(copied.clipboard_text, Some("echo hi\n$"))
}

///|
test "wheel and Shift+PageUp/PageDown navigate the terminal scrollback" {
  let mut output = ""
  for index in 0..<30 {
    output = output + "line " + index.to_string() + "\r\n"
  }
  let model = update(
    terminal_input_runtime_model(),
    ProjectTerminalOutput("sess_test", 1000L, output, false),
  )
  let state : Ref[Model] = Ref(model)
  let writes : Ref[Array[String]] = Ref([])
  let harness = terminal_input_runtime_harness_with_writes(
    model,
    Ref(false),
    writes,
    state~,
  )
  let frame = match harness.text_frame("line 29") {
    Some(frame) => frame
    None => fail("expected the last visible terminal line")
  }
  let x = frame.origin.x + frame.size.width / 2.0
  let y = frame.origin.y + frame.size.height / 2.0
  harness.dispatch(
    @core.Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x~, y~),
        phase=@core.PointerPhase::Move,
        wheel_delta=@core.Point::new(x=0.0, y=100.0),
      ),
    ),
  )
  assert_eq(state.val.project.terminal_emulator.scroll_offset(), 4)
  harness.dispatch(
    @core.Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x~, y~),
        phase=@core.PointerPhase::Move,
        wheel_delta=@core.Point::new(x=0.0, y=-100.0),
      ),
    ),
  )
  assert_eq(state.val.project.terminal_emulator.scroll_offset(), 0)
  harness.dispatch(
    @core.Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x~, y~),
        phase=@core.PointerPhase::Move,
        wheel_delta=@core.Point::new(x=0.0, y=100.0),
      ),
    ),
  )
  assert_eq(state.val.project.terminal_emulator.scroll_offset(), 4)
  harness.tap_at(x~, y~)
  // Plain PageDown must reach less/vim rather than being captured by the
  // viewport; Shift is the terminal's scrollback modifier.
  harness.dispatch(@core.Keyboard(terminal_input_event("PageDown")))
  assert_eq(writes.val, ["\u{1b}[6~"])
  assert_eq(state.val.project.terminal_emulator.scroll_offset(), 0)
  writes.val = []
  harness.dispatch(
    @core.Keyboard(
      terminal_input_event(
        "PageUp",
        modifiers=@core.KeyModifiers::new(shift=true),
      ),
    ),
  )
  assert_eq(
    state.val.project.terminal_emulator.scroll_offset(),
    state.val.project.terminal_emulator.scroll_max(),
  )
  harness.dispatch(
    @core.Keyboard(
      terminal_input_event(
        "PageDown",
        modifiers=@core.KeyModifiers::new(shift=true),
      ),
    ),
  )
  assert_eq(
    state.val.project.terminal_emulator.scroll_offset(),
    0,
  )
}

///|
test "dragging across terminal cells selects text for copy" {
  let harness = terminal_input_runtime_harness(
    terminal_input_runtime_model(),
    Ref(false),
  )
  let frame = match harness.text_frame("echo hi") {
    Some(frame) => frame
    None => fail("expected the echoed terminal line")
  }
  let y = frame.origin.y + frame.size.height / 2.0
  let start_x = frame.origin.x + 1.0
  let end_x = frame.origin.x + frame.size.width - 1.0
  harness.dispatch(
    @core.Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=start_x, y~),
        phase=@core.PointerPhase::Down,
      ),
    ),
  )
  harness.dispatch(
    @core.Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=end_x, y~),
        phase=@core.PointerPhase::Move,
      ),
    ),
  )
  harness.dispatch(
    @core.Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=end_x, y~),
        phase=@core.PointerPhase::Up,
      ),
    ),
  )
  let copied = harness
    .runtime()
    .dispatch_focused_text_command(@core.CommandIntent::Copy)
  assert_eq(copied.clipboard_text, Some("echo hi"))
}

///|
test "double-click selects a word and triple-click selects the row" {
  let harness = terminal_input_runtime_harness(
    terminal_input_runtime_model(),
    Ref(false),
  )
  let frame = match harness.text_frame("echo hi") {
    Some(frame) => frame
    None => fail("expected the echoed terminal line")
  }
  let x = frame.origin.x + 1.0
  let y = frame.origin.y + frame.size.height / 2.0
  harness.tap_at(x~, y~)
  harness.tap_at(x~, y~)
  let word = harness
    .runtime()
    .dispatch_focused_text_command(@core.CommandIntent::Copy)
  assert_eq(word.clipboard_text, Some("echo"))
  harness.tap_at(x~, y~)
  let line = harness
    .runtime()
    .dispatch_focused_text_command(@core.CommandIntent::Copy)
  assert_eq(line.clipboard_text, Some("echo hi"))
}

///|
test "Shift-click extends the terminal selection from its anchor" {
  let harness = terminal_input_runtime_harness(
    terminal_input_runtime_model(),
    Ref(false),
  )
  let frame = match harness.text_frame("echo hi") {
    Some(frame) => frame
    None => fail("expected the echoed terminal line")
  }
  let y = frame.origin.y + frame.size.height / 2.0
  let start_x = frame.origin.x + 1.0
  let end_x = frame.origin.x + frame.size.width - 1.0
  harness.tap_at(x=start_x, y~)
  harness.tap_at(x=start_x, y~)
  harness.dispatch(
    @core.Pointer(
      @core.PointerEvent::new(
        position=@core.Point::new(x=end_x, y~),
        phase=@core.PointerPhase::Down,
        modifiers=@core.KeyModifiers::new(shift=true),
      ),
    ),
  )
  let copied = harness
    .runtime()
    .dispatch_focused_text_command(@core.CommandIntent::Copy)
  assert_eq(copied.clipboard_text, Some("echo hi"))
}
