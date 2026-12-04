///|
/// Me mirrors WeChat's settings column: profile and settings on the left,
/// account, appearance, workspace and host status on the work surface.

///|
fn me_page(model : Model) -> @moui.View[Msg] {
  @views.container(
    @views.row(
      [me_nav(model), vline(ui_window_height.val), me_work(model)],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    ),
    width=ui_window_width.val - ui_rail_width,
    height=ui_window_height.val,
    background=ui_main_bg(),
    padding=0.0,
  )
}

///|
fn me_nav(model : Model) -> @moui.View[Msg] {
  @views.container(
    @views.column(
      [
        @views.container(
          @views.padding_edges(
            wd_fill_width(
              (ui_list_width - 40.0).max(0.0),
              wd_text("我", 14.5, 600, ui_text()),
            ),
            top=0.0,
            right=20.0,
            bottom=0.0,
            left=20.0,
          ),
          width=ui_list_width,
          height=ui_list_header_height,
          background=ui_list_header(),
          padding=0.0,
        ),
        hline(ui_list_width),
        @views.scroll_view(
          @views.column(
            [
              @views.padding_edges(
                wd_fill_width(
                  (ui_list_width - 40.0).max(0.0),
                  @views.row(
                    [
                      wd_avatar("王自成", 4, 48.0),
                      @views.padding_edges(
                        @views.column(
                          [
                            wd_text("王自成", 14.5, 600, ui_text()),
                            @views.padding_edges(
                              wd_text("Owner · 本机", 10.0, 400, ui_dim()),
                              top=4.0,
                            ),
                          ],
                          spacing=0.0,
                          align=@style.CrossAlign::Start,
                        ),
                        left=12.0,
                      ),
                      @views.spacer(weight=1.0),
                    ],
                    spacing=0.0,
                    align=@style.CrossAlign::Center,
                  ),
                ),
                top=18.0,
                right=20.0,
                bottom=18.0,
                left=20.0,
              ),
              hline(ui_list_width),
              wd_section("设置"),
              me_nav_row("外观", model.theme.label()),
              me_nav_row("主机连接", "未连接"),
              me_nav_row("关于", "MoChat 0.1.0"),
            ],
            spacing=0.0,
            align=@style.CrossAlign::Start,
          ),
          width=ui_list_width,
          height=(ui_window_height.val - ui_list_header_height - 1.0).max(200.0),
          shows_indicator=false,
        ),
      ],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    ),
    width=ui_list_width,
    height=ui_window_height.val,
    background=ui_list_bg(),
    padding=0.0,
  )
}

///|
fn me_nav_row(label : String, value : String) -> @moui.View[Msg] {
  @views.padding_edges(
    wd_fill_width(
      (ui_list_width - 32.0).max(0.0),
      @views.row(
        [
          wd_text(label, 12.5, 400, ui_text()),
          @views.spacer(weight=1.0),
          wd_text(value, 11.0, 400, ui_dim()),
          @views.padding_edges(
            wd_icon("chevron-right", 13.0, ui_dim()),
            left=5.0,
          ),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Center,
      ),
    ),
    top=12.0,
    right=16.0,
    bottom=12.0,
    left=16.0,
  )
}

///|
fn me_work(model : Model) -> @moui.View[Msg] {
  let width = work_width() - 56.0
  let cards : Array[@moui.View[Msg]] = [
    info_card(
      [
        @views.padding_edges(
          wd_fill_width(
            (width - 36.0).max(0.0),
            @views.row(
              [
                wd_avatar("王自成", 4, 64.0),
                @views.padding_edges(
                  @views.column(
                    [
                      wd_text("王自成", 20.0, 600, ui_text()),
                      wd_mono("wangzc9804@gmail.com", 11.0, ui_dim()),
                    ],
                    spacing=5.0,
                    align=@style.CrossAlign::Start,
                  ),
                  left=16.0,
                ),
                @views.spacer(weight=1.0),
                wd_chip("Owner", ui_muted(), ui_chip_bg()),
              ],
              spacing=0.0,
              align=@style.CrossAlign::Center,
            ),
          ),
          top=18.0,
          right=18.0,
          bottom=18.0,
          left=18.0,
        ),
      ],
      width,
    ),
    info_card(
      [
        card_heading("外观"),
        theme_option(model, ThemeMode::Light, width),
        hline(width),
        theme_option(model, ThemeMode::Dark, width),
        spacer_row(),
      ],
      width,
    ),
    info_card(
      [
        card_heading("工作区"),
        kv_row("项目", model.projects.length().to_string()),
        hline(width),
        kv_row("Agents", model.bots.length().to_string()),
        hline(width),
        kv_row(
          "机器",
          online_machines(model).to_string() +
          " / " +
          model.machines.length().to_string(),
        ),
        spacer_row(),
      ],
      width,
    ),
    info_card(
      [
        card_heading("主机连接"),
        kv_row("monexus-host", "未连接"),
        hline(width),
        @views.padding_edges(
          @views.column(
            [
              wd_text(
                "当前是 MoUI 演示数据。接入 monexus-host 的 RPC 后，Chat、Team、任务与机器状态都从这里读取。",
                11.5,
                400,
                ui_muted(),
              ),
              @views.padding_edges(
                wd_chip(
                  "演示模式",
                  ui_warning(),
                  ui_warning().mix(ui_surface(), 0.86),
                ),
                top=9.0,
              ),
            ],
            spacing=0.0,
            align=@style.CrossAlign::Start,
          ),
          top=10.0,
          right=14.0,
          bottom=14.0,
          left=14.0,
        ),
      ],
      width,
    ),
    info_card(
      [
        card_heading("关于"),
        kv_row("MoChat", "0.1.0 · 实验分支"),
        hline(width),
        kv_row("MoUI", "0.10.5"),
        hline(width),
        kv_row("界面", "微信风重写"),
        spacer_row(),
      ],
      width,
    ),
  ]
  @views.scroll_view(
    @views.padding_edges(
      @views.column(cards, spacing=12.0, align=@style.CrossAlign::Start),
      top=24.0,
      right=28.0,
      bottom=24.0,
      left=28.0,
    ),
    width=work_width(),
    height=ui_window_height.val,
    shows_indicator=false,
  )
}

///|
fn theme_option(
  model : Model,
  mode : ThemeMode,
  width : Double,
) -> @moui.View[Msg] {
  let active = model.theme == mode
  @views.padding_edges(
    wd_fill_width(
      (width - 28.0).max(0.0),
      @views.row(
        [
          wd_icon(
            if mode == ThemeMode::Light {
              "sun"
            } else {
              "moon"
            },
            15.0,
            if active {
              ui_accent()
            } else {
              ui_muted()
            },
          ),
          @views.padding_edges(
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
            left=9.0,
          ),
          @views.spacer(weight=1.0),
          if active {
            wd_icon("check", 14.0, ui_accent())
          } else {
            @views.spacer()
          },
        ],
        spacing=0.0,
        align=@style.CrossAlign::Center,
      ),
    ),
    top=8.0,
    right=14.0,
    bottom=8.0,
    left=14.0,
  )
  .on_tap(Msg::SetTheme(mode))
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(mode.label())
}
