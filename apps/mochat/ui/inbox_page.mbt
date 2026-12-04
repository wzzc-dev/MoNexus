///|
/// Inbox rows reused across Discover. The row language stays a card so the
/// existing message projection is untouched.

///|
fn inbox_card(item : InboxRow, width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - ui_card_pad_x * 2.0).max(0.0),
        @views.row(
          [
            @views.container(
              @views.spacer(),
              width=7.0,
              height=7.0,
              background=if item.unread { ui_danger() } else { clear_color() },
              corner_radius=4.0,
              padding=0.0,
            ),
            @views.expanded(
              @views.padding_edges(
                @views.column(
                  [
                    wd_text_ellipsis(
                      item.title,
                      13.0,
                      if item.unread {
                        500
                      } else {
                        400
                      },
                      ui_text(),
                    ),
                    @views.padding_edges(
                      wd_text(item.source, 10.0, 400, ui_dim()),
                      top=4.0,
                    ),
                  ],
                  spacing=0.0,
                  align=@style.CrossAlign::Start,
                ),
                left=8.0,
              ),
            ),
            wd_text(item.time, 10.0, 400, ui_dim()),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=13.0,
      right=ui_card_pad_x,
      bottom=13.0,
      left=ui_card_pad_x,
    ),
    width~,
    background=ui_surface(),
    corner_radius=ui_card_radius,
    padding=0.0,
  ).shadow(ui_card_shadow())
}
