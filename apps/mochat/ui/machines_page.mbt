///|
/// Machine rows shown by Discover. The tile and status language is shared
/// with contacts and settings through work tokens.

///|
fn machine_card(machine : MachineRow, width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - ui_card_pad_x * 2.0).max(0.0),
        @views.row(
          [
            wd_icon_tile(
              "server",
              17.0,
              ui_tile_md,
              ui_muted(),
              ui_chip_bg(),
              7.0,
            ),
            @views.expanded(
              @views.padding_edges(
                @views.column(
                  [
                    wd_text(machine.name, 13.5, 500, ui_text()),
                    @views.padding_edges(
                      wd_text(machine.platform, 10.5, 400, ui_muted()),
                      top=3.0,
                    ),
                    @views.padding_edges(
                      wd_text(machine.detail, 10.0, 400, ui_dim()),
                      top=3.0,
                    ),
                  ],
                  spacing=0.0,
                  align=@style.CrossAlign::Start,
                ),
                left=12.0,
              ),
            ),
            wd_status_chip(machine.state, ui_status_column),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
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
