///|
fn wd_text(
  value : String,
  size : Double,
  weight : Int32,
  color : @core.Color,
) -> @moui.View[Msg] {
  @views.text(
    value,
    align=@core.TextAlign::TextStart,
    wrap=false,
    ellipsis=true,
  )
  .font(ui_font(size, weight))
  .foreground(color)
}

///|
/// Anchor a subtree to the leading edge of its parent. MoUI's flex rows and
/// columns measure their natural content width first; a fixed-width container
/// then centres that content. The zero-height guide below makes the wrapper
/// report the full width, so the column stretches its child and the child's
/// own row/column layout can re-wrap against the real available width.
fn wd_fill_width(width : Double, child : @moui.View[Msg]) -> @moui.View[Msg] {
  @views.column(
    [
      child,
      @views.container(
        @views.spacer(weight=0.0),
        width~,
        height=0.0,
        padding=0.0,
      ),
    ],
    spacing=0.0,
    align=@style.CrossAlign::Stretch,
  )
}

///|
fn wd_text_ellipsis(
  value : String,
  size : Double,
  weight : Int32,
  color : @core.Color,
) -> @moui.View[Msg] {
  @views.text(
    value,
    align=@core.TextAlign::TextStart,
    wrap=false,
    ellipsis=true,
  )
  .font(ui_font(size, weight))
  .foreground(color)
}

///|
fn wd_text_wrap(
  value : String,
  size : Double,
  weight : Int32,
  color : @core.Color,
  width : Double,
) -> @moui.View[Msg] {
  @views.text(value, width~, align=@core.TextAlign::TextStart, wrap=true)
  .font(ui_font_lh(size, weight, size + 6.0))
  .foreground(color)
}

///|
fn wd_mono(
  value : String,
  size : Double,
  color : @core.Color,
) -> @moui.View[Msg] {
  @views.text(value, align=@core.TextAlign::TextStart, wrap=false)
  .font(mono_font(size, 400))
  .foreground(color)
}

///|
fn wd_avatar(name : String, tone : Int32, size : Double) -> @moui.View[Msg] {
  @views.container(
    @views.text(
      avatar_initial(name),
      width=size,
      height=size,
      align=@core.TextAlign::TextCenter,
    )
    .font(ui_font((size * 0.4).max(12.0), 600))
    .foreground(@core.Color::white()),
    width=size,
    height=size,
    background=avatar_tone(tone),
    corner_radius=(size * 0.16).clamp(min=4.0, max=9.0),
    padding=0.0,
  ).accessibility_label(name)
}

///|
fn wd_group_avatar(
  model : Model,
  chat : Chat,
  size : Double,
) -> @moui.View[Msg] {
  let cells : Array[@moui.View[Msg]] = []
  let cell_size = (size - 4.0) / 2.0
  let visible = chat.members.length().min(4)
  for index in 0..<visible {
    let bot = match find_bot(model, chat.members[index]) {
      Some(record) => record
      None =>
        {
          id: "missing",
          name: "?",
          handle: "",
          role: "",
          signature: "",
          state: "offline",
          avatar_tone: 0,
          projects: [],
          agents: [],
          last_active: "",
        }
    }
    cells.push(
      @views.container(
        @views.text(
          avatar_initial(bot.name),
          width=cell_size,
          height=cell_size,
          align=@core.TextAlign::TextCenter,
        )
        .font(ui_font(cell_size * 0.42, 600))
        .foreground(@core.Color::white()),
        width=cell_size,
        height=cell_size,
        background=avatar_tone(bot.avatar_tone),
        corner_radius=2.0,
        padding=0.0,
      ),
    )
  }
  @views.container(
    @views.grid(cells, columns=2, row_spacing=2.0, column_spacing=2.0),
    width=size,
    height=size,
    background=ui_surface(),
    corner_radius=(size * 0.16).clamp(min=4.0, max=9.0),
    padding=2.0,
  )
}

///|
fn wd_status_dot(color : @core.Color, size : Double) -> @moui.View[Msg] {
  @views.container(
    @views.spacer(),
    width=size,
    height=size,
    background=color,
    corner_radius=size / 2.0,
    padding=0.0,
  )
}

///|
fn wd_unread_dot(unread : Bool) -> @moui.View[Msg] {
  @views.container(
    @views.spacer(),
    width=ui_unread_dot,
    height=ui_unread_dot,
    background=if unread { ui_danger() } else { clear_color() },
    corner_radius=ui_unread_dot / 2.0,
    padding=0.0,
  )
}

///|
fn wd_unread_badge(count : Int32) -> @moui.View[Msg] {
  let label = if count > 99 { "99+" } else { count.to_string() }
  @views.container(
    @views.padding_xy(
      @views.text(label, height=18.0, align=@core.TextAlign::TextCenter)
      .font(ui_font(10.0, 600))
      .foreground(@core.Color::white()),
      horizontal=5.5,
      vertical=0.0,
    ),
    height=18.0,
    background=ui_danger(),
    corner_radius=9.0,
    padding=0.0,
  )
}

///|
fn wd_icon(
  name : String,
  size : Double,
  color : @core.Color,
) -> @moui.View[Msg] {
  @views.lucide_icon(name, size~, color~, stroke_width=2.0)
}

///|
/// The emoji entry is a WeChat toolbar staple; Lucide has no smiley in the
/// vendored subset, so draw the same 24pt vocabulary as a small SVG path.
fn wd_smile_icon(size : Double, color : @core.Color) -> @moui.View[Msg] {
  @views.icon_svg(
    "<svg viewBox=\"0 0 24 24\"><path d=\"M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z\"/><path d=\"M8 14s1.5 2 4 2 4-2 4-2\"/><path d=\"M9 9h.01\"/><path d=\"M15 9h.01\"/></svg>",
    size~,
    color~,
    stroke_width=2.0,
    label="表情",
  )
}

///|
/// WeChat's composer carries a voice-input entry; the vendored Lucide subset
/// has no microphone, so carry a matching 24pt stroke path here.
fn wd_mic_icon(size : Double, color : @core.Color) -> @moui.View[Msg] {
  @views.icon_svg(
    "<svg viewBox=\"0 0 24 24\"><path d=\"M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z\"/><path d=\"M19 10v2a7 7 0 0 1-14 0v-2\"/><path d=\"M12 19v3\"/></svg>",
    size~,
    color~,
    stroke_width=2.0,
    label="语音输入",
  )
}

///|
fn wd_tinted_tile(
  icon : String,
  color : @core.Color,
  size : Double,
  radius : Double,
) -> @moui.View[Msg] {
  @views.container(
    wd_icon(icon, size * 0.46, color),
    width=size,
    height=size,
    background=color.mix(ui_list_bg(), 0.84),
    corner_radius=radius,
    padding=0.0,
  )
}

///|
/// A neutral tile for overview and machine rows. Background and radius are
/// explicit so list tint and work-surface tint can share one component.
fn wd_icon_tile(
  icon : String,
  icon_size : Double,
  size : Double,
  color : @core.Color,
  background : @core.Color,
  radius : Double,
) -> @moui.View[Msg] {
  @views.container(
    wd_icon(icon, icon_size, color),
    width=size,
    height=size,
    background~,
    corner_radius=radius,
    padding=0.0,
  )
}

///|
fn wd_icon_button(
  icon : String,
  msg : Msg,
  active : Bool,
  size : Double,
) -> @moui.View[Msg] {
  @views.container(
    wd_icon(icon, 18.0, if active { ui_text() } else { ui_muted() }),
    width=size,
    height=size,
    background=if active { ui_list_selected() } else { clear_color() },
    corner_radius=5.0,
    padding=0.0,
  )
  .on_tap(msg)
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(icon)
}

///|
fn wd_send_button(enabled : Bool) -> @moui.View[Msg] {
  let bg = if enabled { ui_accent() } else { ui_line() }
  @views.container(
    @views.center(
      @views.text("发送", wrap=false)
      .font(ui_font(12.5, 500))
      .foreground(ui_on_accent()),
      width=58.0,
      height=32.0,
    ),
    width=58.0,
    height=32.0,
    background=bg,
    corner_radius=4.0,
    padding=0.0,
  )
  .on_tap(Msg::Send)
  .cursor(
    if enabled {
      @core.CursorStyle::Icon(@core.CursorIcon::CursorPointer)
    } else {
      @core.CursorStyle::Icon(@core.CursorIcon::CursorDefault)
    },
  )
  .accessibility_label("发送")
}

///|
fn wd_primary_button(label : String, msg : Msg) -> @moui.View[Msg] {
  @views.container(
    @views.padding_xy(
      @views.text(label, wrap=false)
      .font(ui_font(13.0, 500))
      .foreground(ui_on_accent()),
      horizontal=16.0,
      vertical=0.0,
    ),
    height=32.0,
    background=ui_accent(),
    corner_radius=4.0,
    padding=0.0,
  )
  .on_tap(msg)
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
}

///|
fn wd_text_action(label : String, msg : Msg) -> @moui.View[Msg] {
  @views.container(
    @views.padding_xy(
      @views.text(label, wrap=false)
      .font(ui_font(13.0, 500))
      .foreground(ui_accent()),
      horizontal=16.0,
      vertical=0.0,
    ),
    height=ui_header_action,
    background=clear_color(),
    corner_radius=4.0,
    padding=0.0,
  )
  .on_tap(msg)
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(label)
}

///|
fn wd_chip(
  label : String,
  color : @core.Color,
  background : @core.Color,
) -> @moui.View[Msg] {
  @views.container(
    @views.padding_xy(
      @views.text(label, wrap=false).font(ui_font(10.5, 500)).foreground(color),
      horizontal=7.0,
      vertical=0.0,
    ),
    height=20.0,
    background~,
    corner_radius=3.0,
    padding=0.0,
  )
}

///|
fn wd_state_chip(state : String) -> @moui.View[Msg] {
  let color = state_color(state)
  wd_chip(state_label(state), color, color.mix(ui_surface(), 0.86))
}

///|
fn wd_status_chip(state : String, width : Double) -> @moui.View[Msg] {
  let color = state_color(state)
  @views.container(
    @views.padding_edges(
      @views.row(
        [
          wd_status_dot(color, 6.0),
          @views.padding_edges(
            wd_text(state_label(state), 10.5, 500, color),
            left=4.0,
          ),
        ],
        spacing=0.0,
        justify=@style.MainAlign::End,
        align=@style.CrossAlign::Center,
      ).frame(width=width - ui_status_inset, height=20.0),
      right=ui_status_inset,
    ),
    width~,
    height=20.0,
    padding=0.0,
  )
}

///|
fn wd_section(label : String) -> @moui.View[Msg] {
  @views.padding_edges(
    @views.text(label, align=@core.TextAlign::TextStart, wrap=false)
    .font(ui_font(11.0, 500))
    .foreground(ui_dim()),
    top=10.0,
    bottom=6.0,
    left=12.0,
    right=12.0,
  )
}

///|
fn wd_search_field(
  value : String,
  placeholder : String,
  on_input : (String) -> Msg,
  on_cancel : Msg,
  key : String,
  width : Double,
) -> @moui.View[Msg] {
  @views.padding_edges(
    @views.row(
      [
        wd_icon("search", 13.0, ui_dim()),
        @views.text_field(
          value,
          on_input~,
          on_cancel~,
          key~,
          placeholder~,
          variant=@style.TextFieldVariant::Plain,
          theme=app_theme(),
          style=search_field_style(),
          width=width - 34.0,
          height=28.0,
        ),
      ],
      spacing=4.0,
      align=@style.CrossAlign::Center,
    ),
    top=5.0,
    bottom=5.0,
    left=10.0,
    right=4.0,
  )
  .frame(width~, height=38.0)
  .background(ui_search_bg())
  .corner_radius(8.0)
  .border(edge(ui_line(), 1.0))
}

///|
fn search_field_style() -> @views.TextFieldStyle {
  let normal = @views.new_control_state_style(
    foreground=ui_text(),
    background=@core.Brush::solid(ui_search_bg()),
    radius=4.0,
  )
  let focused = @views.new_control_state_style(
    foreground=ui_text(),
    background=@core.Brush::solid(ui_search_bg()),
    border=edge(ui_accent(), 1.0),
    radius=4.0,
  )
  @views.TextFieldStyle::new(
    normal~,
    focused~,
    disabled=normal,
    placeholder_color=ui_dim(),
    cursor_color=ui_accent(),
    font=ui_font(12.5, 400),
  )
}

///|
fn wd_tail(color : @core.Color, pointing_left : Bool) -> @moui.View[Msg] {
  let verbs = if pointing_left {
    [
      @core.PathVerb::MoveTo(@core.Point::new(x=8.0, y=0.0)),
      @core.PathVerb::LineTo(@core.Point::new(x=0.0, y=8.0)),
      @core.PathVerb::LineTo(@core.Point::new(x=8.0, y=16.0)),
      @core.PathVerb::Close,
    ]
  } else {
    [
      @core.PathVerb::MoveTo(@core.Point::new(x=0.0, y=0.0)),
      @core.PathVerb::LineTo(@core.Point::new(x=8.0, y=8.0)),
      @core.PathVerb::LineTo(@core.Point::new(x=0.0, y=16.0)),
      @core.PathVerb::Close,
    ]
  }
  @views.padding_edges(
    @views.canvas(measure=fn(_) { @core.Size::new(width=8.0, height=16.0) }, draw=fn(
      context,
      _rect,
    ) {
      @views.draw_path(
        context,
        @core.PathSpec::new(verbs~, fill=Some(@core.Brush::solid(color))),
      )
    }),
    top=12.0,
  )
}

///|
fn wd_time_chip(label : String) -> @moui.View[Msg] {
  @views.row(
    [wd_text(label, 11.0, 400, ui_dim())],
    spacing=0.0,
    justify=@style.MainAlign::Center,
  )
  .frame(width=ui_conversation_width.val, height=26.0)
  .align(alignment=@core.Alignment::center())
}

///|
fn wd_progress_bar(progress : Int32, width : Double) -> @moui.View[Msg] {
  let ratio = progress.to_double() / 100.0
  @views.stack([
    @views.container(
      @views.spacer(),
      width~,
      height=4.0,
      background=ui_line(),
      corner_radius=2.0,
      padding=0.0,
    ),
    @views.container(
      @views.spacer(),
      width=(width * ratio).max(2.0),
      height=4.0,
      background=ui_accent(),
      corner_radius=2.0,
      padding=0.0,
    ).offset(dx=-((width - width * ratio) / 2.0)),
  ])
}
