///|
/// Visible lifecycle of the selected project's PTY session. The host owns the
/// process; this enum only describes what the focused terminal surface can do
/// right now.
#derive(Eq, Debug)
pub(all) enum TerminalState {
  TerminalClosed
  TerminalOpening
  TerminalRunning
  TerminalEnded
  TerminalFailed
}

///|
fn terminal_state_label(state : TerminalState, lang : Lang) -> String {
  match state {
    TerminalClosed => tr(lang, "closed", "已关闭")
    TerminalOpening => tr(lang, "opening", "正在打开")
    TerminalRunning => tr(lang, "running", "运行中")
    TerminalEnded => tr(lang, "ended", "已结束")
    TerminalFailed => tr(lang, "error", "错误")
  }
}

///|
/// True while a terminal surface owns input: the focused Projects terminal or
/// a visible floating terminal tab. Program-level Interrupt commands use this
/// so plain Ctrl+C never stops a terminal the owner is not looking at.
pub fn terminal_surface_focused(model : Model) -> Bool {
  let focused_manage = model.page == Manage &&
    model.manage_tab == ManageProjects &&
    model.project.terminal_focus
  let overlay_terminal = float_terminal_visible(model) &&
    model.project.terminal_focus
  focused_manage || overlay_terminal
}

///|
/// The poll subscription lives only while the focused terminal is visible and
/// the session can still produce output. Page navigation and the back action
/// therefore stop host reads; the protocol cursor lets the next visit resume
/// from the last byte instead of replaying the transcript.
pub fn terminal_should_poll(model : Model) -> Bool {
  terminal_surface_focused(model) &&
  model.project.terminal_id != "" &&
  model.project.terminal_state == TerminalRunning &&
  !model.project.terminal_eof
}

///|
/// Terminal output is delta text keyed by the host cursor. A stale session or
/// a cursor that did not advance is ignored, so polling cannot duplicate a
/// chunk that an overlapping read already applied.
fn terminal_text_after_read(
  current : String,
  cursor : Int64,
  next_cursor : Int64,
  text : String,
) -> String {
  if next_cursor > cursor {
    current + text
  } else {
    current
  }
}

///|
/// The timer worker dispatches only while a subscription is installed; the
/// subscription itself is model-driven, so closing the session, reaching EOF,
/// leaving Projects or returning to the project browse view cancels it.
let terminal_poll_interval_ms : Int32 = 250

///|
let terminal_poll_dispatch : Ref[((Msg) -> Unit)?] = Ref(None)

///|
let terminal_poll_generation : Ref[Int32] = Ref(0)

///|
pub async fn terminal_poll_loop() -> Unit {
  for ;; {
    @async.sleep(terminal_poll_interval_ms)
    match terminal_poll_dispatch.val {
      Some(dispatch) => dispatch(ProjectTerminalPoll)
      None => ()
    }
  }
}

///|
fn terminal_poll_subscription(model : Model) -> @moui.Subscription[Msg] {
  if !terminal_should_poll(model) {
    return @moui.Subscription::none()
  }
  @moui.Subscription::timer(
    key="project-terminal-poll",
    label="Poll project terminal output",
    start=dispatch => {
      let generation = terminal_poll_generation.val + 1
      terminal_poll_generation.val = generation
      terminal_poll_dispatch.val = Some(dispatch)
      Some(fn() {
        // A cancellation for an older mount must not clear the dispatch owned
        // by the next terminal mount.
        if terminal_poll_generation.val == generation {
          terminal_poll_dispatch.val = None
        }
      })
    },
  )
}
