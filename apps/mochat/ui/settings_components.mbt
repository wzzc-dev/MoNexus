///|
/// Settings surfaces share WeChat's group rhythm: a compact heading, 44pt
/// rows and hairlines inset from the leading edge. Theme selection uses the
/// same row height with an 18pt radio at the trailing edge.

///|
fn setting_group(
  children : Array[@moui.View[Msg]],
  width : Double,
) -> @moui.View[Msg] {
  info_card(children, width)
}

///|
fn setting_heading(label : String, width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - ui_setting_divider_inset * 2.0).max(0.0),
        wd_text(label, 10.5, 500, ui_dim()),
      ),
      top=0.0,
      right=ui_setting_divider_inset,
      bottom=0.0,
      left=ui_setting_divider_inset,
    ),
    width~,
    height=ui_setting_heading_height,
    padding=0.0,
  )
}

///|
fn setting_row(
  label : String,
  value : String,
  width : Double,
) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - ui_setting_divider_inset * 2.0).max(0.0),
        @views.row(
          [
            wd_text(label, 12.0, 400, ui_muted()),
            @views.spacer(weight=1.0),
            wd_text(value, 12.0, 500, ui_text()),
          ],
          spacing=8.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=0.0,
      right=ui_setting_divider_inset,
      bottom=0.0,
      left=ui_setting_divider_inset,
    ),
    width~,
    height=ui_setting_row_height,
    padding=0.0,
  )
}

///|
fn setting_divider(width : Double) -> @moui.View[Msg] {
  @views.padding_edges(
    hline((width - ui_setting_divider_inset).max(0.0)),
    left=ui_setting_divider_inset,
  )
}

///|
fn theme_radio(
  model : Model,
  mode : ThemeMode,
  width : Double,
) -> @moui.View[Msg] {
  let active = model.theme == mode
  let key = "theme-" + mode.label()
  let hovered = model.hovered_row == key
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - ui_setting_divider_inset - ui_setting_control_inset).max(0.0),
        @views.row(
          [
            wd_text(
              mode.label(),
              12.5,
              if active {
                500
              } else {
                400
              },
              ui_text(),
            ),
            @views.spacer(weight=1.0),
            theme_radio_mark(active),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=0.0,
      right=ui_setting_control_inset,
      bottom=0.0,
      left=ui_setting_divider_inset,
    ),
    width~,
    height=ui_setting_row_height,
    background=if hovered { ui_list_hover() } else { clear_color() },
    padding=0.0,
  )
  .on_tap(Msg::SetTheme(mode))
  .on_hover(fn(value) { Msg::HoverRow(key, value) })
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(mode.label())
}

///|
fn theme_radio_mark(active : Bool) -> @moui.View[Msg] {
  @views.container(
    if active {
      wd_status_dot(ui_accent(), ui_setting_control_dot)
    } else {
      @views.spacer()
    },
    width=ui_setting_control,
    height=ui_setting_control,
    background=ui_surface(),
    corner_radius=ui_setting_control / 2.0,
    border=Some(edge(ui_line(), 1.0)),
    padding=0.0,
  )
}
