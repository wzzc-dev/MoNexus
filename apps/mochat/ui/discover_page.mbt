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
            @views.container(
              wd_icon(
                icon,
                17.0,
                if active {
                  ui_selection_text()
                } else {
                  color
                },
              ),
              width=34.0,
              height=34.0,
              background=if active {
                @core.Color::white().with_alpha(0.18)
              } else {
                color.mix(ui_list_bg(), 0.84)
              },
              corner_radius=7.0,
              padding=0.0,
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
    DiscoverTab::Tasks =>
      model.tasks.length().to_string() +
      " 项 · " +
      (model.tasks.length() - tasks_done(model)).to_string() +
      " 项进行中"
    DiscoverTab::Inbox => inbox_unread_total(model).to_string() + " 条未读"
    DiscoverTab::Machines => online_machines(model).to_string() + " 台在线"
  }
  let trailing = if model.discover_tab == DiscoverTab::Inbox &&
    inbox_unread_total(model) > 0 {
    wd_primary_button("全部已读", Msg::MarkAllRead)
  } else {
    @views.spacer(weight=0.0)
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
    DiscoverTab::Tasks =>
      for task in model.tasks {
        cards.push(task_card(task, card_width))
      }
    DiscoverTab::Inbox =>
      for item in model.inbox {
        cards.push(inbox_card(item, card_width))
      }
    DiscoverTab::Machines =>
      for machine in model.machines {
        cards.push(machine_card(machine, card_width))
      }
  }
  if cards.is_empty() {
    cards.push(
      @views.padding_edges(
        wd_text("暂时没有内容", 12.0, 400, ui_dim()),
        top=24.0,
        left=4.0,
      ),
    )
  }
  @views.container(
    @views.column(
      [
        work_header(title, subtitle, trailing),
        @views.scroll_view(
          @views.padding_edges(
            @views.column(cards, spacing=10.0, align=@style.CrossAlign::Start),
            top=20.0,
            right=24.0,
            bottom=24.0,
            left=24.0,
          ),
          width=work_width(),
          height=(ui_window_height.val - ui_header_height - 1.0).max(200.0),
          shows_indicator=false,
        ),
      ],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    ),
    width=work_width(),
    height=ui_window_height.val,
    background=ui_main_bg(),
    padding=0.0,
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
        (width - 32.0).max(0.0),
        @views.row(
          [
            @views.container(
              wd_icon(icon, 19.0, color),
              width=42.0,
              height=42.0,
              background=color.mix(ui_surface(), 0.84),
              corner_radius=9.0,
              padding=0.0,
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
      right=16.0,
      bottom=15.0,
      left=16.0,
    ),
    width~,
    background=ui_surface(),
    corner_radius=10.0,
    padding=0.0,
  )
  .shadow(ui_card_shadow())
  .on_tap(msg)
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(title)
}

///|
fn task_card(task : TaskRow, width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - 32.0).max(0.0),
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
      top=14.0,
      right=16.0,
      bottom=14.0,
      left=16.0,
    ),
    width~,
    background=ui_surface(),
    corner_radius=10.0,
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

///|
fn inbox_card(item : InboxRow, width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - 32.0).max(0.0),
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
      right=16.0,
      bottom=13.0,
      left=16.0,
    ),
    width~,
    background=ui_surface(),
    corner_radius=10.0,
    padding=0.0,
  ).shadow(ui_card_shadow())
}

///|
fn machine_card(machine : MachineRow, width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (width - 32.0).max(0.0),
        @views.row(
          [
            @views.container(
              wd_icon("server", 17.0, ui_muted()),
              width=38.0,
              height=38.0,
              background=ui_chip_bg(),
              corner_radius=7.0,
              padding=0.0,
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
            wd_state_chip(machine.state),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=14.0,
      right=16.0,
      bottom=14.0,
      left=16.0,
    ),
    width~,
    background=ui_surface(),
    corner_radius=10.0,
    padding=0.0,
  ).shadow(ui_card_shadow())
}
