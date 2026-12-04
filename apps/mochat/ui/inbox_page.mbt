///|
/// Inbox rows reused across Discover. The row language stays a card so the
/// existing message projection is untouched.

///|
fn inbox_card(
  model : Model,
  item : InboxRow,
  width : Double,
) -> @moui.View[Msg] {
  let key = "inbox-" + item.id
  let hovered = model.hovered_row == key
  let inner_width = (width - ui_card_pad_x * 2.0).max(0.0)
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        inner_width,
        @views.row(
          [
            wd_unread_dot(item.unread),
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
            @views.text(
              item.time,
              width=ui_time_column,
              align=@core.TextAlign::TextEnd,
              wrap=false,
            )
            .font(ui_font(10.0, 400))
            .foreground(ui_dim()),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ).frame(
          width=inner_width,
          height=ui_inbox_row_height - ui_inbox_pad_y * 2.0,
        ),
      ),
      top=ui_inbox_pad_y,
      right=ui_card_pad_x,
      bottom=ui_inbox_pad_y,
      left=ui_card_pad_x,
    ),
    width~,
    height=ui_inbox_row_height,
    background=if hovered { ui_list_hover() } else { ui_surface() },
    corner_radius=ui_card_radius,
    padding=0.0,
  )
  .shadow(ui_card_shadow())
  .on_hover(fn(value) { Msg::HoverRow(key, value) })
  .accessibility_label(item.title)
}
