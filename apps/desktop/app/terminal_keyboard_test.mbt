///|
fn terminal_keyboard_test_event(
  key : String,
  text~ : String? = None,
  pressed~ : Bool = true,
  shift~ : Bool = false,
  control~ : Bool = false,
  alt~ : Bool = false,
  meta~ : Bool = false,
) -> @core.KeyboardEvent {
  @core.KeyboardEvent::new(
    key~,
    text~,
    pressed~,
    modifiers=@core.KeyModifiers::new(shift~, control~, alt~, meta~),
  )
}

///|
test "terminal keys encode the byte sequences a shell expects" {
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("Enter")),
    Some("\r"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("Backspace")),
    Some("\u{7f}"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("Tab")),
    Some("\t"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("ArrowUp")),
    Some("\u{1b}[A"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("ArrowDown")),
    Some("\u{1b}[B"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("F5")),
    Some("\u{1b}[15~"),
  )
}

///|
test "terminal control chords send control bytes without host shortcuts" {
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("c", control=true)),
    Some("\u{3}"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("Space", control=true)),
    Some("\u{0}"),
  )
  assert_eq(
    terminal_encode_key(
      terminal_keyboard_test_event("c", control=true, shift=true),
    ),
    None,
  )
  assert_eq(
    terminal_encode_key(
      terminal_keyboard_test_event("c", meta=true, text=Some("c")),
    ),
    None,
  )
}

///|
test "terminal key down never duplicates a later text-input character" {
  assert_eq(terminal_encode_key(terminal_keyboard_test_event("a")), None)
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("a", text=Some("a"))),
    Some("a"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("a", pressed=false)),
    None,
  )
  assert_eq(terminal_encode_key(terminal_keyboard_test_event("Shift")), None)
}

///|
test "Alt and AltGr keep their text semantics" {
  assert_eq(
    terminal_encode_key(
      terminal_keyboard_test_event("a", text=Some("a"), alt=true),
    ),
    Some("\u{1b}a"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("a", alt=true)),
    Some("\u{1b}a"),
  )
  assert_eq(
    terminal_encode_key(
      terminal_keyboard_test_event(
        "é",
        text=Some("é"),
        control=true,
        alt=true,
      ),
    ),
    Some("é"),
  )
  assert_eq(
    terminal_encode_key(
      terminal_keyboard_test_event("a", control=true, alt=true),
    ),
    None,
  )
}

///|
test "modified navigation keys use xterm CSI modifier parameters" {
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("ArrowUp", shift=true)),
    Some("\u{1b}[1;2A"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("ArrowLeft", control=true)),
    Some("\u{1b}[1;5D"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("ArrowRight", alt=true)),
    Some("\u{1b}[1;3C"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("Home", shift=true)),
    Some("\u{1b}[1;2H"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("PageDown", control=true)),
    Some("\u{1b}[6;5~"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("F5", shift=true)),
    Some("\u{1b}[15;2~"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("F1", control=true)),
    Some("\u{1b}[1;5P"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("Tab", shift=true)),
    Some("\u{1b}[Z"),
  )
}

///|
test "application cursor mode switches arrows and Home/End to SS3" {
  assert_eq(
    terminal_encode_key_mode(terminal_keyboard_test_event("ArrowUp"), true),
    Some("\u{1b}OA"),
  )
  assert_eq(
    terminal_encode_key_mode(terminal_keyboard_test_event("ArrowLeft"), true),
    Some("\u{1b}OD"),
  )
  assert_eq(
    terminal_encode_key_mode(terminal_keyboard_test_event("Home"), true),
    Some("\u{1b}OH"),
  )
  assert_eq(
    terminal_encode_key_mode(terminal_keyboard_test_event("End"), true),
    Some("\u{1b}OF"),
  )
  assert_eq(
    terminal_encode_key_mode(
      terminal_keyboard_test_event("ArrowUp", shift=true),
      true,
    ),
    Some("\u{1b}[1;2A"),
  )
}

///|
test "Ctrl punctuation sends the standard control bytes" {
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("[", control=true)),
    Some("\u{1b}"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("\\", control=true)),
    Some("\u{1c}"),
  )
  assert_eq(
    terminal_encode_key(terminal_keyboard_test_event("?", control=true)),
    Some("\u{7f}"),
  )
}
