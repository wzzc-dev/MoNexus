///|
/// Translate a keyboard event into the byte sequence a VT-compatible shell
/// expects. Modifier-only and unknown modified keys return `None`; printable
/// text and IME text are forwarded verbatim.
fn terminal_ctrl_char(code : Int32) -> Int32 {
  if code >= 0x61 && code <= 0x7A {
    code - 0x60
  } else if code >= 0x41 && code <= 0x5A {
    code - 0x40
  } else {
    match code {
      0x40 => 0
      0x5B => 0x1B
      0x5C => 0x1C
      0x5D => 0x1D
      0x5E => 0x1E
      0x5F => 0x1F
      0x3F => 0x7F
      _ => -1
    }
  }
}

///|
fn terminal_char_string(code : Int32) -> String {
  String::make(1, Int32::unsafe_to_char(code))
}

///|
fn terminal_key_modifier_parameter(modifiers : @core.KeyModifiers) -> Int32 {
  let mut parameter = 1
  if modifiers.shift {
    parameter = parameter + 1
  }
  if modifiers.alt {
    parameter = parameter + 2
  }
  if modifiers.control {
    parameter = parameter + 4
  }
  parameter
}

///|
fn terminal_cursor_sequence(
  suffix : String,
  modifiers : @core.KeyModifiers,
  application_cursor : Bool,
) -> String {
  let parameter = terminal_key_modifier_parameter(modifiers)
  if parameter == 1 {
    if application_cursor {
      "\u{1b}O" + suffix
    } else {
      "\u{1b}[" + suffix
    }
  } else {
    "\u{1b}[1;" + parameter.to_string() + suffix
  }
}

///|
fn terminal_tilde_sequence(
  code : Int32,
  modifiers : @core.KeyModifiers,
) -> String {
  let parameter = terminal_key_modifier_parameter(modifiers)
  if parameter == 1 {
    "\u{1b}[" + code.to_string() + "~"
  } else {
    "\u{1b}[" + code.to_string() + ";" + parameter.to_string() + "~"
  }
}

///|
fn terminal_function_key_sequence(
  suffix : String,
  modifiers : @core.KeyModifiers,
) -> String {
  let parameter = terminal_key_modifier_parameter(modifiers)
  if parameter == 1 {
    "\u{1b}O" + suffix
  } else {
    "\u{1b}[1;" + parameter.to_string() + suffix
  }
}

///|
pub fn terminal_encode_key(event : @core.KeyboardEvent) -> String? {
  terminal_encode_key_mode(event, false)
}

///|
/// Encode a key using the terminal's DECCKM application-cursor mode. xterm
/// switches arrows and Home/End from CSI to SS3 while a full-screen editor
/// such as vim owns the alternate screen.
pub fn terminal_encode_key_mode(
  event : @core.KeyboardEvent,
  application_cursor : Bool,
) -> String? {
  if !event.pressed {
    return None
  }
  let modifiers = event.modifiers
  if modifiers.meta {
    // Meta chords belong to the host (copy, scroll, menu). Never leak them
    // into the PTY as plain characters.
    return None
  }
  if modifiers.control &&
    modifiers.shift &&
    (event.key == "c" || event.key == "C") {
    // The host maps this chord to Copy. If it reaches here without a text
    // command target, it still must not become Ctrl+C.
    return None
  }
  if modifiers.control && modifiers.alt {
    // AltGr is reported as Ctrl+Alt on some platforms. Its printable result
    // arrives as a text-input event; do not synthesize a second control byte
    // from the keyboard event as well.
    match event.text {
      Some(text) => if text == "" { None } else { Some(text) }
      None => None
    }
  } else {
    terminal_encode_key_without_altgr(event, modifiers, application_cursor)
  }
}

///|
fn terminal_encode_key_without_altgr(
  event : @core.KeyboardEvent,
  modifiers : @core.KeyModifiers,
  application_cursor : Bool,
) -> String? {
  if modifiers.control && event.key.length() == 1 {
    let control = terminal_ctrl_char(event.key[0].to_int())
    if control >= 0 {
      return Some(terminal_char_string(control))
    }
  }
  if modifiers.control && event.key == "Space" {
    return Some(terminal_char_string(0))
  }
  let sequence = match event.key {
    "Enter" => Some("\r")
    "Backspace" => Some(terminal_char_string(0x7F))
    "Tab" => if modifiers.shift { Some("\u{1b}[Z") } else { Some("\t") }
    "Escape" => Some(terminal_char_string(0x1B))
    "ArrowUp" =>
      Some(terminal_cursor_sequence("A", modifiers, application_cursor))
    "ArrowDown" =>
      Some(terminal_cursor_sequence("B", modifiers, application_cursor))
    "ArrowRight" =>
      Some(terminal_cursor_sequence("C", modifiers, application_cursor))
    "ArrowLeft" =>
      Some(terminal_cursor_sequence("D", modifiers, application_cursor))
    "Home" => Some(terminal_cursor_sequence("H", modifiers, application_cursor))
    "End" => Some(terminal_cursor_sequence("F", modifiers, application_cursor))
    "PageUp" => Some(terminal_tilde_sequence(5, modifiers))
    "PageDown" => Some(terminal_tilde_sequence(6, modifiers))
    "Delete" => Some(terminal_tilde_sequence(3, modifiers))
    "Insert" => Some(terminal_tilde_sequence(2, modifiers))
    "F1" => Some(terminal_function_key_sequence("P", modifiers))
    "F2" => Some(terminal_function_key_sequence("Q", modifiers))
    "F3" => Some(terminal_function_key_sequence("R", modifiers))
    "F4" => Some(terminal_function_key_sequence("S", modifiers))
    "F5" => Some(terminal_tilde_sequence(15, modifiers))
    "F6" => Some(terminal_tilde_sequence(17, modifiers))
    "F7" => Some(terminal_tilde_sequence(18, modifiers))
    "F8" => Some(terminal_tilde_sequence(19, modifiers))
    "F9" => Some(terminal_tilde_sequence(20, modifiers))
    "F10" => Some(terminal_tilde_sequence(21, modifiers))
    "F11" => Some(terminal_tilde_sequence(23, modifiers))
    "F12" => Some(terminal_tilde_sequence(24, modifiers))
    _ => None
  }
  match sequence {
    Some(bytes) =>
      if modifiers.alt &&
        (
          event.key == "Enter" ||
          event.key == "Backspace" ||
          event.key == "Escape"
        ) {
        Some(terminal_char_string(0x1B) + bytes)
      } else {
        Some(bytes)
      }
    None =>
      match event.text {
        Some(text) =>
          if text == "" {
            None
          } else if modifiers.alt {
            Some(terminal_char_string(0x1B) + text)
          } else {
            Some(text)
          }
        None =>
          // A printable key without a text payload is a keyDown half of a
          // character pair on Windows: WM_CHAR follows as a text-input event.
          // Emitting the logical character here would type it twice. Alt is
          // the exception because it is a terminal chord rather than text.
          if modifiers.alt && event.key.length() == 1 {
            Some(terminal_char_string(0x1B) + event.key)
          } else {
            None
          }
      }
  }
}
