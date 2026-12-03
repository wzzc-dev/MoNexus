///|
/// One terminal cell span ready for a single text draw. Consecutive cells with
/// the same foreground/background/weight are merged so a full viewport costs a
/// handful of text runs instead of one draw per character.
priv struct TerminalPaintSpan {
  text : String
  width : Int32
  fg : @core.Color
  bg : @core.Color
  bold : Bool
  underline : Bool
  /// Last cell appended to this span. A wide cell must stay in its own draw
  /// run: its advance is not 2x the narrow one, so merging a following narrow
  /// glyph into the same run would shift it off the cell grid.
  last_cell_width : Int32
}

///|
fn terminal_ansi_base16() -> Array[@core.Color] {
  [
    @core.Color::rgba(r=0.0, g=0.0, b=0.0),
    @core.Color::rgba(r=0.80, g=0.0, b=0.0),
    @core.Color::rgba(r=0.0, g=0.80, b=0.0),
    @core.Color::rgba(r=0.80, g=0.80, b=0.0),
    @core.Color::rgba(r=0.0, g=0.0, b=0.93),
    @core.Color::rgba(r=0.80, g=0.0, b=0.80),
    @core.Color::rgba(r=0.0, g=0.80, b=0.80),
    @core.Color::rgba(r=0.90, g=0.90, b=0.90),
    @core.Color::rgba(r=0.50, g=0.50, b=0.50),
    @core.Color::rgba(r=1.0, g=0.0, b=0.0),
    @core.Color::rgba(r=0.0, g=1.0, b=0.0),
    @core.Color::rgba(r=1.0, g=1.0, b=0.0),
    @core.Color::rgba(r=0.36, g=0.36, b=1.0),
    @core.Color::rgba(r=1.0, g=0.0, b=1.0),
    @core.Color::rgba(r=0.0, g=1.0, b=1.0),
    @core.Color::rgba(r=1.0, g=1.0, b=1.0),
  ]
}

///|
fn terminal_indexed_color(index : Int32) -> @core.Color {
  if index < 0 || index > 255 {
    ui_text_color()
  } else if index < 16 {
    terminal_ansi_base16()[index]
  } else if index < 232 {
    let value = index - 16
    let component = fn(c : Int32) -> Double {
      if c == 0 {
        0.0
      } else {
        (55.0 + 40.0 * c.to_double()) / 255.0
      }
    }
    @core.Color::rgba(
      r=component(value / 36),
      g=component(value / 6 % 6),
      b=component(value % 6),
    )
  } else {
    let level = (8.0 + 10.0 * (index - 232).to_double()) / 255.0
    @core.Color::rgba(r=level, g=level, b=level)
  }
}

///|
fn terminal_fg_color(color : @terminal.TermColor) -> @core.Color {
  match color {
    @terminal.TermColor::Default => ui_text_color()
    @terminal.TermColor::Indexed(index) => terminal_indexed_color(index)
    @terminal.TermColor::Rgb(r, g, b) =>
      @core.Color::rgba(
        r=r.clamp(min=0, max=255).to_double() / 255.0,
        g=g.clamp(min=0, max=255).to_double() / 255.0,
        b=b.clamp(min=0, max=255).to_double() / 255.0,
      )
  }
}

///|
fn terminal_cell_colors(
  attrs : @terminal.CellAttrs,
  selected : Bool,
) -> (@core.Color, @core.Color) {
  let mut fg = terminal_fg_color(attrs.fg)
  let mut bg = match attrs.bg {
    @terminal.TermColor::Default => ui_code_bg()
    _ => terminal_fg_color(attrs.bg)
  }
  if attrs.reverse {
    let swap = fg
    fg = bg
    bg = swap
  }
  if attrs.dim {
    fg = fg.multiply_alpha(0.72)
  }
  if selected {
    bg = ui_accent().multiply_alpha(0.34)
  }
  (fg, bg)
}

///|
fn terminal_cell_selected(
  range : (Int32, Int32)?,
  col : Int32,
  width : Int32,
) -> Bool {
  match range {
    Some((start, end)) => col + width > start && col < end
    None => false
  }
}

///|
/// Columns covered by the cell under a cursor column (wide glyphs cover 2).
fn terminal_cursor_cell_width(
  row : @terminal.TermRow,
  cursor_col : Int32,
) -> Int32 {
  let mut col : Int32 = 0
  for cell in row.cells {
    if cell.width == 0 {
      continue
    }
    let end = col + cell.width
    if cursor_col >= col && cursor_col < end {
      return cell.width
    }
    col = end
  }
  1
}

///|
/// Render one screen row into spans. Background fills are emitted first so
/// text never needs an expensive per-cell clipping pass.
fn terminal_paint_row(
  ctx : @views.PaintContext,
  row : @terminal.TermRow,
  selection : (Int32, Int32)?,
  x : Double,
  y : Double,
  cell_width : Double,
  cell_height : Double,
) -> Unit {
  let spans : Array[TerminalPaintSpan] = []
  let mut col : Int32 = 0
  for cell in row.cells {
    if cell.width == 0 {
      continue
    }
    let width = cell.width.max(1)
    let selected = terminal_cell_selected(selection, col, width)
    let (fg, bg) = terminal_cell_colors(cell.attrs, selected)
    if bg != ui_code_bg() {
      @views.fill_rect(
        ctx,
        @core.Rect::new(
          x=x + col.to_double() * cell_width,
          y~,
          width=width.to_double() * cell_width,
          height=cell_height,
        ),
        bg,
      )
    }
    let bold = cell.attrs.bold
    let underline = cell.attrs.underline
    let continues = match spans.last() {
      Some(span) =>
        span.fg == fg &&
        span.bg == bg &&
        span.bold == bold &&
        span.underline == underline &&
        (cell.ch == "" || (span.last_cell_width == 1 && width == 1))
      None => false
    }
    if continues {
      let last = spans.length() - 1
      spans[last] = {
        ..spans[last],
        text: spans[last].text + cell.ch,
        width: spans[last].width + width,
        last_cell_width: width,
      }
    } else {
      spans.push({
        text: cell.ch,
        width,
        fg,
        bg,
        bold,
        underline,
        last_cell_width: width,
      })
    }
    col = col + width
  }
  // A terminal row is a fixed-width grid. Blank cells after the last visible
  // glyph should not become an expensive DrawText run (and would make copied
  // semantics/test text include the whole trailing viewport width).
  let mut visible = spans.length()
  while visible > 0 {
    let span = spans[visible - 1]
    if span.bg != ui_code_bg() {
      break
    }
    let trimmed = @terminal.trim_trailing_spaces(span.text)
    let removed = span.text.length() - trimmed.length()
    if removed == 0 {
      break
    }
    if trimmed == "" {
      visible = visible - 1
    } else {
      spans[visible - 1] = {
        ..span,
        text: trimmed,
        width: span.width - removed,
      }
      break
    }
  }
  let mut span_col : Int32 = 0
  let mut span_index = 0
  while span_index < visible {
    let span = spans[span_index]
    if span.text != "" {
      let span_x = x + span_col.to_double() * cell_width
      // The grid stays cell-exact, but the glyph run needs a little right-side
      // slack: Skia clips a TextRun to its frame, and antialiased side bearings
      // can extend past the nominal advance of the last cell.
      let span_width = span.width.to_double() * cell_width + 2.0
      @views.draw_text(
        ctx,
        @core.TextRun::new(
          text=span.text,
          frame=@core.Rect::new(
            x=span_x,
            y~,
            width=span_width,
            height=cell_height,
          ),
          font=mono_font(11.5, if span.bold { 620 } else { 400 }),
          color=span.fg,
          align=@core.TextAlign::TextStart,
        ),
      )
      if span.underline {
        @views.fill_rect(
          ctx,
          @core.Rect::new(
            x=span_x,
            y=y + cell_height - 1.0,
            width=span_width,
            height=1.0,
          ),
          span.fg,
        )
      }
    }
    span_col = span_col + span.width
    span_index = span_index + 1
  }
}

///|
/// A real terminal viewport. It owns no process or protocol state: the model's
/// PTY session and the `TerminalVtParser` screen are the source of truth, while
/// this node turns them into cells, focus, pointer selection and raw key bytes.
pub struct TerminalCanvasNode {
  emulator : @terminal.TerminalEmulator
  label : String
  cell_width : Double
  cell_height : Double
  width : Double
  height : Double
}

///|
fn TerminalCanvasNode::new(
  emulator~ : @terminal.TerminalEmulator,
  label~ : String,
  cell_width~ : Double,
  cell_height~ : Double,
  width~ : Double,
  height~ : Double,
) -> TerminalCanvasNode {
  {
    emulator,
    label,
    cell_width: cell_width.max(1.0),
    cell_height: cell_height.max(1.0),
    width,
    height,
  }
}

///|
impl @core.ViewNode for TerminalCanvasNode with fn identity(self) {
  @core.ViewIdentity::new(kind="TerminalCanvas", key=Some(self.label))
}

///|
impl @core.ViewNode for TerminalCanvasNode with fn layout(self, context) {
  @core.ViewLayoutResult::new(
    size=context.constraints.constrain(
      @core.Size::new(width=self.width, height=self.height),
    ),
    clips_children=true,
  )
}

///|
impl @core.ViewNode for TerminalCanvasNode with fn paint(self, context) {
  let ctx = @views.PaintContext::new()
  let frame = @core.Rect::new(
    x=0.0,
    y=0.0,
    width=context.frame.size.width,
    height=context.frame.size.height,
  )
  @views.fill_rect(ctx, frame, ui_code_bg())
  @views.push_clip(ctx, frame)
  let emulator = self.emulator
  let screen = emulator.screen()
  let rows = screen.rows()
  let cols = screen.cols()
  let pad_x = terminal_text_padding_x / 2.0
  let pad_y = terminal_text_padding_y / 2.0
  let first_visible = screen.total_lines() - rows - emulator.scroll_offset()
  let selection = emulator.selection()
  for row_on_screen in 0..<rows {
    let row_index = first_visible + row_on_screen
    let range = match selection {
      Some(value) => value.col_range_at(row_index)
      None => None
    }
    terminal_paint_row(
      ctx,
      screen.line_at(row_index),
      range,
      pad_x,
      pad_y + row_on_screen.to_double() * self.cell_height,
      self.cell_width,
      self.cell_height,
    )
  }
  if context.focused && emulator.scroll_offset() == 0 && screen.cursor_visible() {
    let cursor_row = screen.cursor_row().clamp(min=0, max=rows - 1)
    let cursor_col = screen.cursor_col().clamp(min=0, max=cols - 1)
    let cursor_line = screen.line_at(first_visible + cursor_row)
    let cursor_cells = terminal_cursor_cell_width(cursor_line, cursor_col)
    let cursor_width = self.cell_width * cursor_cells.to_double()
    let cursor_x = pad_x + cursor_col.to_double() * self.cell_width
    let cursor_y = pad_y + cursor_row.to_double() * self.cell_height
    @views.fill_rect(
      ctx,
      @core.Rect::new(
        x=cursor_x,
        y=cursor_y,
        width=cursor_width,
        height=self.cell_height,
      ),
      ui_accent().multiply_alpha(0.68),
    )
    if cursor_col < cursor_line.cells.length() {
      let cell = cursor_line.cells[cursor_col]
      if cell.ch != "" && cell.width > 0 {
        @views.draw_text(
          ctx,
          @core.TextRun::new(
            text=cell.ch,
            frame=@core.Rect::new(
              x=cursor_x,
              y=cursor_y,
              width=cursor_width,
              height=self.cell_height,
            ),
            font=mono_font(11.5, 400),
            color=ui_code_bg(),
            align=@core.TextAlign::TextStart,
          ),
        )
      }
    }
  }
  if context.focused {
    let ring = ui_accent().multiply_alpha(0.72)
    @views.fill_rect(
      ctx,
      @core.Rect::new(x=0.0, y=0.0, width=frame.size.width, height=1.5),
      ring,
    )
    @views.fill_rect(
      ctx,
      @core.Rect::new(
        x=0.0,
        y=frame.size.height - 1.5,
        width=frame.size.width,
        height=1.5,
      ),
      ring,
    )
    @views.fill_rect(
      ctx,
      @core.Rect::new(x=0.0, y=0.0, width=1.5, height=frame.size.height),
      ring,
    )
    @views.fill_rect(
      ctx,
      @core.Rect::new(
        x=frame.size.width - 1.5,
        y=0.0,
        width=1.5,
        height=frame.size.height,
      ),
      ring,
    )
  }
  let scroll_offset = emulator.scroll_offset()
  if scroll_offset > 0 {
    let badge_width = 76.0
    @views.draw_text(
      ctx,
      @core.TextRun::new(
        text="↑ " + scroll_offset.to_string() + " lines",
        frame=@core.Rect::new(
          x=frame.size.width - badge_width - 8.0,
          y=frame.size.height - 22.0,
          width=badge_width,
          height=18.0,
        ),
        font=mono_font(9.5, 600),
        color=ui_muted(),
        align=@core.TextAlign::TextEnd,
      ),
    )
  }
  @views.pop_clip(ctx)
  @core.ViewPaintPlan::commands(@views.PaintContext::finish(ctx))
}

///|
impl @core.ViewNode for TerminalCanvasNode with fn semantics(self) {
  @core.ViewSemanticsInfo::text_field(
    label=self.label,
    value="",
    multiline=true,
    editable=true,
  )
}

///|
impl @core.ViewNode for TerminalCanvasNode with fn focusable(_self) {
  true
}

///|
impl @core.ViewNode for TerminalCanvasNode with fn pointer_cursor(_self) {
  @core.CursorStyle::Icon(@core.CursorIcon::CursorText)
}

///|
impl @core.ViewNode for TerminalCanvasNode with fn text_input_state(
  self,
  context,
) {
  let screen = self.emulator.screen()
  let row = screen.cursor_row().clamp(min=0, max=screen.rows() - 1)
  let col = screen.cursor_col().clamp(min=0, max=screen.cols() - 1)
  let pad_x = terminal_text_padding_x / 2.0
  let pad_y = terminal_text_padding_y / 2.0
  let caret = @core.Rect::new(
    x=context.frame.origin.x + pad_x + col.to_double() * self.cell_width,
    y=context.frame.origin.y + pad_y + row.to_double() * self.cell_height,
    width=self.cell_width,
    height=self.cell_height,
  )
  Some({
    focused: context.focused,
    text: "",
    caret: 0,
    selection: None,
    composition: None,
    composition_cursor: None,
    frame: context.frame,
    caret_rect: caret,
  })
}

///|
fn terminal_canvas_cell_at(
  node : TerminalCanvasNode,
  position : @core.Point,
  frame : @core.Rect,
) -> (Int32, Int32) {
  let screen = node.emulator.screen()
  let pad_x = terminal_text_padding_x / 2.0
  let pad_y = terminal_text_padding_y / 2.0
  let x = position.x - frame.origin.x - pad_x
  let y = position.y - frame.origin.y - pad_y
  let row_on_screen = (y / node.cell_height).floor().to_int()
  let col = (x / node.cell_width).floor().to_int()
  let first_visible = screen.total_lines() -
    screen.rows() -
    node.emulator.scroll_offset()
  let row = first_visible + row_on_screen
  (
    row.clamp(min=0, max=(screen.total_lines() - 1).max(0)),
    col.clamp(min=0, max=(screen.cols() - 1).max(0)),
  )
}

///|
fn terminal_scroll_from_wheel(
  node : TerminalCanvasNode,
  delta : Double,
) -> Int32 {
  if delta == 0.0 {
    0
  } else {
    let magnitude = if delta > 0.0 { delta } else { -delta }
    let lines = (magnitude / node.cell_height).floor().to_int().max(1)
    if delta > 0.0 {
      lines
    } else {
      -lines
    }
  }
}

///|
/// Canvas events change the terminal model, but they are not button
/// activations. Keeping `activated` false prevents pointer selection and
/// keyboard input from triggering an unrelated activation rebuild.
fn terminal_canvas_message(message : Msg) -> @core.ViewEventResult[Msg] {
  {
    ..@core.ViewEventResult::ignored(),
    changed: true,
    captured: true,
    dirty: @core.ViewPaintDirty,
    messages: [message],
  }
}

///|
fn terminal_click_time_slot() -> @core.ViewStateSlot[Double] {
  @core.ViewStateSlot::new(
    key=@core.DeclarationKey::string("monexus.terminal.click-time.v1"),
    initial=0.0,
  )
}

///|
fn terminal_click_count_slot() -> @core.ViewStateSlot[Int32] {
  @core.ViewStateSlot::new(
    key=@core.DeclarationKey::string("monexus.terminal.click-count.v1"),
    initial=0,
  )
}

///|
fn terminal_click_x_slot() -> @core.ViewStateSlot[Double] {
  @core.ViewStateSlot::new(
    key=@core.DeclarationKey::string("monexus.terminal.click-x.v1"),
    initial=0.0,
  )
}

///|
fn terminal_click_y_slot() -> @core.ViewStateSlot[Double] {
  @core.ViewStateSlot::new(
    key=@core.DeclarationKey::string("monexus.terminal.click-y.v1"),
    initial=0.0,
  )
}

///|
fn terminal_click_at_down(
  context : @core.ViewEventContext,
  position : @core.Point,
) -> (Int32, @core.ViewStateContext) {
  let previous_time = context.state.read_slot(terminal_click_time_slot())
  let previous_count = context.state.read_slot(terminal_click_count_slot())
  let previous_x = context.state.read_slot(terminal_click_x_slot())
  let previous_y = context.state.read_slot(terminal_click_y_slot())
  let repeats = previous_count >= 1 &&
    context.now_ms - previous_time <= 300.0 &&
    (position.x - previous_x).abs() <= 10.0 &&
    (position.y - previous_y).abs() <= 10.0
  let next_count = if repeats {
    if previous_count >= 3 {
      3
    } else {
      previous_count + 1
    }
  } else {
    1
  }
  let state = context.state
    .with_slot(terminal_click_time_slot(), context.now_ms)
    .with_slot(terminal_click_count_slot(), next_count)
    .with_slot(terminal_click_x_slot(), position.x)
    .with_slot(terminal_click_y_slot(), position.y)
  (next_count, state)
}

///|
fn terminal_canvas_selection_message(
  message : Msg,
  state : @core.ViewStateContext,
) -> @core.ViewEventResult[Msg] {
  { ..terminal_canvas_message(message), state: Some(state), }
}

///|
fn terminal_canvas_event(
  node : TerminalCanvasNode,
  context : @core.ViewEventContext,
) -> @core.ViewEventResult[Msg] {
  match context.event {
    Pointer(pointer) =>
      if pointer.wheel_delta.x != 0.0 || pointer.wheel_delta.y != 0.0 {
        let delta = terminal_scroll_from_wheel(node, pointer.wheel_delta.y)
        if delta == 0 {
          @core.ViewEventResult::ignored()
        } else {
          terminal_canvas_message(ProjectTerminalScroll(delta))
        }
      } else {
        match pointer.phase {
          Down =>
            if pointer.button == 0 {
              let (row, col) = terminal_canvas_cell_at(
                node,
                pointer.position,
                context.frame,
              )
              let (click_count, click_state) = terminal_click_at_down(
                context,
                pointer.position,
              )
              match node.emulator.selection() {
                Some(selection) if pointer.modifiers.shift =>
                  terminal_canvas_selection_message(
                    ProjectTerminalSelectRange(
                      selection.anchor_row,
                      selection.anchor_col,
                      row,
                      col,
                    ),
                    click_state,
                  )
                _ =>
                  if click_count >= 3 {
                    match node.emulator.line_range_at(row) {
                      Some((start_col, end_col)) =>
                        terminal_canvas_selection_message(
                          ProjectTerminalSelectRange(
                            row, start_col, row, end_col,
                          ),
                          click_state,
                        )
                      None =>
                        terminal_canvas_selection_message(
                          ProjectTerminalSelectBegin(row, col),
                          click_state,
                        )
                    }
                  } else if click_count == 2 {
                    match node.emulator.word_range_at(row, col) {
                      Some((start_col, end_col)) =>
                        terminal_canvas_selection_message(
                          ProjectTerminalSelectRange(
                            row, start_col, row, end_col,
                          ),
                          click_state,
                        )
                      None =>
                        terminal_canvas_selection_message(
                          ProjectTerminalSelectBegin(row, col),
                          click_state,
                        )
                    }
                  } else {
                    terminal_canvas_selection_message(
                      ProjectTerminalSelectBegin(row, col),
                      click_state,
                    )
                  }
              }
            } else {
              @core.ViewEventResult::ignored()
            }
          Move =>
            if node.emulator.selection_dragging() {
              let (row, col) = terminal_canvas_cell_at(
                node,
                pointer.position,
                context.frame,
              )
              terminal_canvas_message(ProjectTerminalSelectMove(row, col))
            } else {
              @core.ViewEventResult::ignored()
            }
          Up | Cancel =>
            if node.emulator.selection_dragging() {
              terminal_canvas_message(ProjectTerminalSelectEnd)
            } else {
              @core.ViewEventResult::ignored()
            }
          Exit => @core.ViewEventResult::ignored()
        }
      }
    Keyboard(event) => {
      let modifiers = event.modifiers
      if event.pressed &&
        modifiers.meta &&
        !modifiers.control &&
        !modifiers.alt &&
        (event.key == "a" || event.key == "A") {
        terminal_canvas_message(ProjectTerminalSelectAll)
      } else if event.pressed &&
        (
          modifiers.meta ||
          (modifiers.shift &&
            (event.key == "PageUp" || event.key == "PageDown"))
        ) {
        let rows = context.frame.size.height / node.cell_height
        let page = rows.floor().to_int().max(1)
        let amount = match event.key {
          "PageUp" => page
          "PageDown" => -page
          "ArrowUp" => 1
          "ArrowDown" => -1
          "Home" => node.emulator.scroll_max()
          "End" => -node.emulator.scroll_max()
          _ => 0
        }
        if amount != 0 {
          terminal_canvas_message(ProjectTerminalScroll(amount))
        } else {
          @core.ViewEventResult::ignored()
        }
      } else {
        match
          terminal_encode_key_mode(
            event,
            node.emulator.application_cursor_mode(),
          ) {
          Some(bytes) => terminal_canvas_message(ProjectTerminalKey(bytes))
          None => @core.ViewEventResult::ignored()
        }
      }
    }
    TextInput(event) =>
      match event {
        @core.InsertText(text) =>
          if text == "" {
            @core.ViewEventResult::ignored()
          } else {
            terminal_canvas_message(ProjectTerminalKey(text))
          }
        @core.ReplaceText(_, text) =>
          if text == "" {
            @core.ViewEventResult::ignored()
          } else {
            terminal_canvas_message(ProjectTerminalKey(text))
          }
        @core.CompositionEnd(text) =>
          if text == "" {
            @core.ViewEventResult::ignored()
          } else {
            terminal_canvas_message(ProjectTerminalKey(text))
          }
        _ => @core.ViewEventResult::ignored()
      }
    _ => @core.ViewEventResult::ignored()
  }
}

///|
fn terminal_canvas_text_command(
  node : TerminalCanvasNode,
  _context : @core.ViewEventContext,
  intent : @core.CommandIntent,
  paste_text : String?,
) -> @core.ViewTextCommandResult[Msg] {
  match intent {
    @core.CommandIntent::Interrupt =>
      @core.ViewTextCommandResult::new(
        result=@core.TextCommandResult::handled(),
        messages=[ProjectTerminalStop],
      )
    @core.CommandIntent::Copy => {
      let text = node.emulator.selected_text()
      @core.ViewTextCommandResult::new(
        result=if text == "" {
          @core.TextCommandResult::handled()
        } else {
          @core.TextCommandResult::handled(clipboard_text=Some(text))
        },
      )
    }
    @core.CommandIntent::Paste =>
      match paste_text {
        Some(text) =>
          if text == "" {
            @core.ViewTextCommandResult::new(
              result=@core.TextCommandResult::handled(),
            )
          } else {
            // A pasted sequence that closes bracket-paste mode would let the
            // clipboard inject commands outside the paste payload.
            let safe = text.replace(old="\u{1b}[201~", new="")
            let payload = if node.emulator.bracketed_paste_mode() {
              "\u{1b}[200~" + safe + "\u{1b}[201~"
            } else {
              safe
            }
            @core.ViewTextCommandResult::new(
              result=@core.TextCommandResult::handled(changed=true),
              messages=[ProjectTerminalKey(payload)],
            )
          }
        None =>
          @core.ViewTextCommandResult::new(
            result=@core.TextCommandResult::handled(),
          )
      }
    @core.CommandIntent::SelectAll =>
      @core.ViewTextCommandResult::new(
        result=@core.TextCommandResult::handled(changed=true),
        messages=[ProjectTerminalSelectAll],
      )
    @core.CommandIntent::Cut =>
      @core.ViewTextCommandResult::new(
        result=@core.TextCommandResult::handled(changed=true),
        messages=[ProjectTerminalKey("\u{18}")],
      )
    _ => @core.ViewTextCommandResult::ignored()
  }
}

///|
fn terminal_canvas_view(
  model : Model,
  width~ : Double,
  height~ : Double,
  label? : String,
) -> @moui.View[Msg] {
  let node = TerminalCanvasNode::new(
    emulator=model.project.terminal_emulator,
    label=label.unwrap_or(tr(model.lang, "Terminal", "终端")),
    cell_width=terminal_cell_width(),
    cell_height=terminal_line_height,
    width~,
    height~,
  )
  @core.View::from_node(
    node,
    event=(node, context) => terminal_canvas_event(node, context),
    text_command=(node, context, intent, paste_text) => {
      terminal_canvas_text_command(node, context, intent, paste_text)
    },
  )
}

///|
/// A framed terminal surface shared by the focused Projects view and the
/// floating workspace. The border makes keyboard ownership visible even when
/// the shell has not produced output yet.
fn terminal_canvas_surface(
  model : Model,
  width~ : Double,
  height~ : Double,
  label? : String,
) -> @moui.View[Msg] {
  let resolved_label = label.unwrap_or(tr(model.lang, "Terminal", "终端"))
  @views.container(
    terminal_canvas_view(model, width~, height~, label=resolved_label),
    width~,
    height~,
    background=ui_code_bg(),
    corner_radius=6.0,
    border=Some(ui_edge(ui_border())),
    padding=0.0,
  )
}
