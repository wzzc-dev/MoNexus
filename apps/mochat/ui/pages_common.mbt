///|
/// Shared page scaffolding: work-surface width, hairlines, headers, cards and
/// label/value rows used by chat detail, contacts, discover and me.

///|
fn work_width() -> Double {
  (ui_content_width.val - ui_list_width - 1.0).max(360.0)
}

///|
fn hline(width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.spacer(),
    width~,
    height=1.0,
    background=ui_line(),
    padding=0.0,
  )
}

///|
fn info_card(
  children : Array[@moui.View[Msg]],
  width : Double,
) -> @moui.View[Msg] {
  @views.container(
    wd_fill_width(
      width,
      @views.column(children, spacing=0.0, align=@style.CrossAlign::Stretch),
    ),
    width~,
    background=ui_surface(),
    corner_radius=ui_card_radius,
    padding=0.0,
  ).shadow(ui_card_shadow())
}

///|
fn card_heading(label : String) -> @moui.View[Msg] {
  @views.padding_edges(
    wd_text(label, 10.5, 500, ui_dim()),
    top=13.0,
    right=14.0,
    bottom=7.0,
    left=14.0,
  )
}

///|
fn kv_row(label : String, value : String) -> @moui.View[Msg] {
  @views.padding_edges(
    @views.row(
      [
        wd_text(label, 12.0, 400, ui_muted()),
        @views.spacer(weight=1.0),
        wd_text(value, 12.0, 500, ui_text()),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ),
    top=6.0,
    right=14.0,
    bottom=6.0,
    left=14.0,
  )
}

///|
fn spacer_row() -> @moui.View[Msg] {
  @views.spacer(min_length=6.0, weight=0.0)
}
