///|
/// Focused terminal surface. It replaces the Projects body while active, so
/// the terminal owns a stable viewport instead of sharing the project card
/// scroll. PTY rows and columns are derived from the same pixel box that the
/// VT canvas paints into.
let terminal_page_padding : Double = 16.0

///|
let terminal_header_height : Double = 44.0

///|
let terminal_toolbar_height : Double = 30.0

///|
let terminal_hint_height : Double = 16.0

///|
let terminal_divider_height : Double = 1.0

///|
let terminal_error_height : Double = 32.0

///|
let terminal_page_gap : Double = 8.0

///|
let terminal_min_canvas_height : Double = 108.0

///|
let terminal_page_min_width : Double = 320.0

///|
let terminal_page_min_height : Double = 280.0

///|
let terminal_line_height : Double = 18.0

///|
/// Pixel box of the focused terminal card. `main_island` gives the focused
/// body the full main-island viewport minus the page padding, so deriving the
/// card from those same metrics keeps every route fluid down to the owner's
/// compact window instead of pinning the 992pt design width.
fn terminal_page_width() -> Double {
  (ui_main_width.val - 2.0 * ui_body_padding.val).max(terminal_page_min_width)
}

///|
fn terminal_page_height() -> Double {
  (ui_scroll_height.val - 2.0 * ui_body_padding.val).max(
    terminal_page_min_height,
  )
}

///|
fn terminal_content_width() -> Double {
  (terminal_page_width() - 2.0 * terminal_page_padding).max(0.0)
}

///|
fn terminal_content_height() -> Double {
  (terminal_page_height() - 2.0 * terminal_page_padding).max(0.0)
}

///|
fn terminal_canvas_height(error_visible : Bool) -> Double {
  let gap_count = if error_visible { 5.0 } else { 4.0 }
  let reserved = terminal_header_height +
    terminal_divider_height +
    terminal_toolbar_height +
    terminal_hint_height +
    (if error_visible { terminal_error_height } else { 0.0 }) +
    terminal_page_gap * gap_count
  (terminal_content_height() - reserved).max(terminal_min_canvas_height)
}

///|
fn terminal_focus_active(model : Model) -> Bool {
  model.page == Manage &&
  model.project.terminal_focus &&
  model.project.workspace is Some(_)
}

///|
fn terminal_state_tone(state : TerminalState) -> @core.Color {
  match state {
    TerminalClosed => ui_dim()
    TerminalOpening => ui_warning()
    TerminalRunning => ui_success()
    TerminalEnded => ui_warning()
    TerminalFailed => ui_danger()
  }
}

///|
fn terminal_session_label(session_id : String) -> String {
  if session_id.length() > 12 {
    session_id[:8].to_owned() + "…"
  } else {
    session_id
  }
}

///|
fn terminal_header(
  model : Model,
  record : @contracts.WorkspaceRecord,
) -> @moui.View[Msg] {
  let project = model.project
  let content_width = terminal_content_width()
  row(
    [
      ui_ghost_small(
        tr(model.lang, "Back to projects", "返回项目"),
        ProjectTerminalBack,
      ),
      column(
        [
          ui_section(tr(model.lang, "Terminal", "终端")),
          ui_row_title(record.name),
          ui_mono(record.root, 10.5),
        ],
        spacing=2.0,
        align=@style.CrossAlign::Start,
      ),
      spacer(weight=1.0),
      column(
        [
          ui_state_pill(
            terminal_state_label(project.terminal_state, model.lang),
            terminal_state_tone(project.terminal_state),
          ),
          ui_meta(
            tr(model.lang, "session ", "会话 ") +
            (if project.terminal_id == "" {
              tr(model.lang, "(none)", "（无）")
            } else {
              terminal_session_label(project.terminal_id)
            }),
          ),
        ],
        spacing=4.0,
        align=@style.CrossAlign::End,
      ),
    ],
    spacing=12.0,
    align=@style.CrossAlign::Center,
  ).frame(width=content_width, height=terminal_header_height)
}

///|
fn terminal_hint(model : Model) -> @moui.View[Msg] {
  let width = terminal_content_width()
  let text = if width >= 880.0 {
    tr(
      model.lang,
      "Click to focus · type directly · Ctrl+C interrupts · Cmd+C copies · Cmd/Ctrl+V pastes · wheel/Shift+PageUp/PageDown scrolls history",
      "点击聚焦 · 直接输入 · Ctrl+C 中断 · Cmd+C 复制 · Cmd/Ctrl+V 粘贴 · 滚轮/Shift+PageUp/PageDown 浏览历史",
    )
  } else {
    tr(
      model.lang,
      "Click to type · Ctrl+C interrupt · Shift+wheel history",
      "点击输入 · Ctrl+C 中断 · Shift+滚轮浏览历史",
    )
  }
  ui_meta(text).frame(width~, height=terminal_hint_height)
}

///|
fn terminal_toolbar(model : Model) -> @moui.View[Msg] {
  let children : Array[@moui.View[Msg]] = []
  let content_width = terminal_content_width()
  match model.project.terminal_state {
    TerminalClosed =>
      children.push(
        ui_primary(
          tr(model.lang, "Open terminal", "打开终端"),
          ProjectTerminalReconnect,
        ),
      )
    TerminalOpening =>
      children.push(
        @views.text(
          tr(model.lang, "Opening…", "正在打开…"),
          align=@core.TextAlign::TextStart,
        )
        .font(ui_font(10.0, 500))
        .foreground(ui_warning()),
      )
    TerminalRunning =>
      children.push(
        ui_danger_ghost(tr(model.lang, "Stop", "停止"), ProjectTerminalStop),
      )
    TerminalEnded | TerminalFailed =>
      children.push(
        ui_primary(
          tr(model.lang, "Reconnect", "重新连接"),
          ProjectTerminalReconnect,
        ),
      )
  }
  children.push(
    ui_ghost_small(tr(model.lang, "Clear", "清空"), ProjectTerminalClear),
  )
  children.push(
    ui_ghost_small(tr(model.lang, "Close", "关闭"), ProjectTerminalClose),
  )
  children.push(spacer(weight=1.0))
  let screen = model.project.terminal_emulator.screen()
  let title = screen.title()
  if title != "" {
    children.push(ui_meta(title))
  }
  row(children, spacing=8.0, align=@style.CrossAlign::Center).frame(
    width=content_width,
    height=terminal_toolbar_height,
  )
}

///|
fn terminal_error_view(model : Model) -> @moui.View[Msg]? {
  if model.project.terminal_error == "" {
    None
  } else {
    let content_width = terminal_content_width()
    Some(
      text(
        model.project.terminal_error,
        width=content_width,
        align=@core.TextAlign::TextStart,
        wrap=true,
      )
      .font(ui_font(11.0, 400))
      .foreground(ui_danger())
      .frame(width=content_width, height=terminal_error_height),
    )
  }
}

///|
/// The only body content in focused mode. Its card exactly fills the body
/// viewport after `main_island` applies page padding. The transcript gets the
/// remaining height after the fixed header/status rows, which keeps the canvas
/// and its PTY geometry matched at every supported window size.
fn terminal_page(model : Model) -> @moui.View[Msg] {
  match model.project.workspace {
    Some(record) => {
      let page_width = terminal_page_width()
      let page_height = terminal_page_height()
      let content_width = terminal_content_width()
      let error_visible = model.project.terminal_error != ""
      let children : Array[@moui.View[Msg]] = [
        terminal_header(model, record),
        ui_divider_soft(),
        terminal_canvas_surface(
          model,
          width=content_width,
          height=terminal_canvas_height(error_visible),
          label=tr(model.lang, "Project terminal", "项目终端"),
        ),
      ]
      match terminal_error_view(model) {
        Some(view) => children.push(view)
        None => ()
      }
      children.push(terminal_toolbar(model))
      children.push(terminal_hint(model))
      @views.container(
        @views.padding(
          @views.column(children, spacing=8.0).frame(
            width=content_width,
            height=terminal_content_height(),
          ),
          terminal_page_padding,
        ),
        width=page_width,
        height=page_height,
        background=ui_surface(),
        corner_radius=10.0,
        border=Some(ui_edge(ui_border_soft())),
        padding=0.0,
      )
    }
    None =>
      ui_card(
        [
          ui_section(tr(model.lang, "Terminal", "终端")),
          ui_muted_wrapped(
            tr(
              model.lang,
              "Open a project first, then open its terminal.",
              "请先打开项目，然后打开其终端。",
            ),
            terminal_content_width(),
          ),
        ],
        width=terminal_page_width(),
      )
  }
}
