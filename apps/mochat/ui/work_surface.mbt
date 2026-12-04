///|
/// Shared work-surface scaffolding for Discover boards and settings. The
/// header stays a fixed 64pt row; only the body scrolls.

///|
fn work_header(
  title : String,
  subtitle : String,
  trailing : @moui.View[Msg],
) -> @moui.View[Msg] {
  work_header_with_left(
    @views.column(
      [
        wd_text(title, 16.0, 600, ui_text()),
        wd_text(subtitle, 10.5, 400, ui_dim()),
      ],
      spacing=3.0,
      align=@style.CrossAlign::Start,
    ),
    trailing,
  )
}

///|
fn work_header_with_left(
  left : @moui.View[Msg],
  trailing : @moui.View[Msg],
) -> @moui.View[Msg] {
  let inner_width = (work_width() - 44.0).max(0.0)
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        inner_width,
        @views.row(
          [@views.expanded(left), trailing],
          spacing=12.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=0.0,
      right=20.0,
      bottom=0.0,
      left=24.0,
    ),
    width=work_width(),
    height=ui_header_height,
    background=ui_header_bg(),
    border=Some(edge(ui_line(), 1.0)),
    padding=0.0,
  )
}

///|
fn work_scroll(body : @moui.View[Msg], height : Double) -> @moui.View[Msg] {
  @views.scroll_view(
    body,
    width=work_width(),
    height=height.max(200.0),
    shows_indicator=false,
  )
}

///|
fn work_scroll_below_header(body : @moui.View[Msg]) -> @moui.View[Msg] {
  work_scroll(body, ui_window_height.val - ui_header_height - 1.0)
}

///|
fn work_surface(
  header : @moui.View[Msg],
  body : @moui.View[Msg],
) -> @moui.View[Msg] {
  @views.container(
    @views.column([header, body], spacing=0.0, align=@style.CrossAlign::Start),
    width=work_width(),
    height=ui_window_height.val,
    background=ui_main_bg(),
    padding=0.0,
  )
}
