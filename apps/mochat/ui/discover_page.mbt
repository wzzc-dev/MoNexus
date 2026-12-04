///|
/// Discover hosts the work surfaces that are not conversations: tasks,
/// inbox and machines. The 336pt nav selects the active work board.

///|
fn discover_page(model : Model) -> @moui.View[Msg] {
  @views.container(
    @views.row(
      [discover_nav(model), vline(ui_window_height.val), discover_work(model)],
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
fn discover_nav(model : Model) -> @moui.View[Msg] {
  @views.container(
    @views.column(
      [
        @views.container(
          @views.padding_edges(
            wd_fill_width(
              (ui_list_width - 40.0).max(0.0),
              wd_text("发现", 14.5, 600, ui_text()),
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
              wd_section("工作台"),
              discover_entry(
                model,
                DiscoverTab::Overview,
                "grid-3x3",
                ui_accent(),
                "任务 · 收件箱 · 机器",
              ),
              discover_entry(
                model,
                DiscoverTab::Tasks,
                "list",
                ui_accent(),
                model.tasks.length().to_string() + " 项任务",
              ),
              discover_entry(
                model,
                DiscoverTab::Inbox,
                "mail",
                rgb8(76, 141, 246),
                inbox_unread_total(model).to_string() + " 条未读",
              ),
              discover_entry(
                model,
                DiscoverTab::Machines,
                "server",
                rgb8(154, 120, 230),
                online_machines(model).to_string() + " 台在线",
              ),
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
fn discover_entry(
  model : Model,
  tab : DiscoverTab,
  icon : String,
  color : @core.Color,
  subtitle : String,
) -> @moui.View[Msg] {
  let active = model.discover_tab == tab
  let key = "discover-" + tab.label()
  let hovered = model.hovered_row == key && !active
  let background = if active {
    ui_selection()
  } else if hovered {
    ui_list_hover()
  } else {
    clear_color()
  }
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (ui_list_width - 30.0).max(0.0),
        @views.row(
          [
            wd_icon_tile(
              icon,
              17.0,
              ui_tile_sm,
              if active {
                ui_selection_text()
              } else {
                color
              },
              if active {
                @core.Color::white().with_alpha(0.18)
              } else {
                color.mix(ui_list_bg(), 0.84)
              },
              7.0,
            ),
            @views.expanded(
              @views.padding_edges(
                @views.column(
                  [
                    wd_text(
                      tab.label(),
                      13.5,
                      600,
                      if active {
                        ui_selection_text()
                      } else {
                        ui_text()
                      },
                    ),
                    wd_text(
                      subtitle,
                      10.5,
                      400,
                      if active {
                        ui_selection_muted()
                      } else {
                        ui_dim()
                      },
                    ),
                  ],
                  spacing=3.0,
                  align=@style.CrossAlign::Start,
                ),
                left=10.0,
              ),
            ),
            if active {
              wd_icon("chevron-right", 14.0, ui_selection_dim())
            } else {
              @views.spacer()
            },
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=10.0,
      right=14.0,
      bottom=10.0,
      left=16.0,
    ),
    width=ui_list_width,
    height=56.0,
    background~,
    padding=0.0,
  )
  .on_tap(Msg::SelectDiscover(tab))
  .on_hover(fn(value) { Msg::HoverRow(key, value) })
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(tab.label())
}

///|
fn online_machines(model : Model) -> Int32 {
  let mut online = 0
  for machine in model.machines {
    if machine.state == "online" {
      online = online + 1
    }
  }
  online
}

///|
fn discover_work(model : Model) -> @moui.View[Msg] {
  let title = model.discover_tab.label()
  let subtitle = match model.discover_tab {
    DiscoverTab::Overview =>
      model.tasks.length().to_string() +
      " 项任务 · " +
      inbox_unread_total(model).to_string() +
      " 条未读"
    DiscoverTab::Tasks => task_subtitle(model)
    DiscoverTab::Inbox => inbox_unread_total(model).to_string() + " 条未读"
    DiscoverTab::Machines => online_machines(model).to_string() + " 台在线"
  }
  let trailing = match model.discover_tab {
    DiscoverTab::Inbox =>
      if inbox_unread_total(model) > 0 {
        wd_text_action("全部已读", Msg::MarkAllRead)
      } else {
        @views.spacer(weight=0.0)
      }
    DiscoverTab::Tasks => task_actions(model)
    _ => @views.spacer(weight=0.0)
  }
  let card_width = (work_width() - 48.0).max(320.0)
  let cards : Array[@moui.View[Msg]] = []
  match model.discover_tab {
    DiscoverTab::Overview => {
      cards.push(
        overview_card(
          "list",
          ui_accent(),
          "任务",
          model.tasks.length().to_string() +
          " 项 · " +
          (model.tasks.length() - tasks_done(model)).to_string() +
          " 项进行中",
          "打开任务",
          Msg::SelectDiscover(DiscoverTab::Tasks),
          card_width,
        ),
      )
      cards.push(
        overview_card(
          "mail",
          rgb8(76, 141, 246),
          "收件箱",
          inbox_unread_total(model).to_string() + " 条未读",
          "查看消息",
          Msg::SelectDiscover(DiscoverTab::Inbox),
          card_width,
        ),
      )
      cards.push(
        overview_card(
          "server",
          rgb8(154, 120, 230),
          "机器",
          online_machines(model).to_string() +
          " 台在线 · " +
          model.machines.length().to_string() +
          " 台已登记",
          "管理机器",
          Msg::SelectDiscover(DiscoverTab::Machines),
          card_width,
        ),
      )
    }
    DiscoverTab::Tasks => {
      if model.task_menu_open {
        cards.push(task_sort_menu(model, card_width))
      }
      for task in visible_tasks(model) {
        cards.push(task_card(task, card_width))
      }
    }
    DiscoverTab::Inbox =>
      for item in model.inbox {
        cards.push(inbox_card(model, item, card_width))
      }
    DiscoverTab::Machines =>
      for machine in model.machines {
        cards.push(machine_card(machine, card_width))
      }
  }
  if cards.is_empty() {
    let empty_label = if model.discover_tab == DiscoverTab::Tasks {
      "无匹配任务"
    } else {
      "暂时没有内容"
    }
    cards.push(
      @views.padding_edges(
        wd_text(empty_label, 12.0, 400, ui_dim()),
        top=24.0,
        left=4.0,
      ),
    )
  }
  let header = if model.discover_tab == DiscoverTab::Tasks {
    work_header_with_left(task_header_left(model), trailing)
  } else {
    work_header(title, subtitle, trailing)
  }
  work_surface(
    header,
    work_scroll_below_header(
      @views.padding_edges(
        @views.column(
          cards,
          spacing=ui_card_gap,
          align=@style.CrossAlign::Start,
        ),
        top=20.0,
        right=24.0,
        bottom=24.0,
        left=24.0,
      ),
    ),
  )
}

///|
fn overview_card(
  icon : String,
  color : @core.Color,
  title : String,
  subtitle : String,
  action : String,
  msg : Msg,
  width : Double,
) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - ui_card_pad_x * 2.0).max(0.0),
        @views.row(
          [
            wd_icon_tile(
              icon,
              19.0,
              ui_tile_lg,
              color,
              color.mix(ui_surface(), 0.84),
              9.0,
            ),
            @views.expanded(
              @views.padding_edges(
                @views.column(
                  [
                    wd_text(title, 14.0, 600, ui_text()),
                    wd_text(subtitle, 10.5, 400, ui_dim()),
                    @views.padding_edges(
                      wd_text(action, 11.0, 500, ui_accent()),
                      top=5.0,
                    ),
                  ],
                  spacing=3.0,
                  align=@style.CrossAlign::Start,
                ),
                left=12.0,
              ),
            ),
            wd_icon("chevron-right", 15.0, ui_dim()),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=15.0,
      right=ui_card_pad_x,
      bottom=15.0,
      left=ui_card_pad_x,
    ),
    width~,
    background=ui_surface(),
    corner_radius=ui_card_radius,
    border=Some(edge(ui_line(), 1.0)),
    padding=0.0,
  )
  .shadow(ui_card_shadow())
  .on_tap(msg)
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(title)
}
