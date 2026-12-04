///|
/// Task cards shown by Discover. The task model stays in core; this file only
/// owns the card language.

///|
fn task_card(task : TaskRow, width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - ui_card_pad_x * 2.0).max(0.0),
        @views.column(
          [
            @views.row(
              [
                wd_state_chip(task.state),
                @views.padding_edges(
                  wd_text(task.id, 10.0, 400, ui_dim()),
                  left=8.0,
                ),
                @views.spacer(weight=1.0),
                wd_chip(
                  priority_label(task.priority),
                  priority_color(task.priority),
                  priority_color(task.priority).mix(ui_surface(), 0.86),
                ),
              ],
              spacing=0.0,
              align=@style.CrossAlign::Center,
            ),
            @views.padding_edges(
              wd_text(task.title, 14.0, 500, ui_text()),
              top=9.0,
            ),
            @views.padding_edges(
              @views.row(
                [
                  wd_text("负责人 " + task.owner, 10.5, 400, ui_muted()),
                  @views.spacer(weight=1.0),
                  wd_icon("calendar", 11.0, ui_dim()),
                  @views.padding_edges(
                    wd_text(task.due, 10.5, 400, ui_dim()),
                    left=4.0,
                  ),
                ],
                spacing=0.0,
                align=@style.CrossAlign::Center,
              ),
              top=9.0,
            ),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Stretch,
        ),
      ),
      top=ui_card_pad_y,
      right=ui_card_pad_x,
      bottom=ui_card_pad_y,
      left=ui_card_pad_x,
    ),
    width~,
    background=ui_surface(),
    corner_radius=ui_card_radius,
    padding=0.0,
  ).shadow(ui_card_shadow())
}

///|
fn priority_label(priority : String) -> String {
  match priority {
    "high" => "高"
    "medium" => "中"
    _ => "低"
  }
}

///|
fn priority_color(priority : String) -> @core.Color {
  match priority {
    "high" => ui_danger()
    "medium" => ui_warning()
    _ => ui_dim()
  }
}
