///|
/// Task cards shown by Discover. The task model stays in core; this file only
/// owns the card language.

///|
fn task_subtitle(model : Model) -> String {
  let matched = visible_tasks(model).length()
  if model.task_search != "" {
    return matched.to_string() + " 项匹配"
  }
  if model.task_filter == TaskFilter::All {
    model.tasks.length().to_string() +
    " 项 · " +
    (model.tasks.length() - tasks_done(model)).to_string() +
    " 项进行中"
  } else {
    matched.to_string() + " 项 · " + model.task_filter.label()
  }
}

///|
fn task_header_left(model : Model) -> @moui.View[Msg] {
  if model.task_search_open {
    wd_search_field(
      model.task_search,
      "搜索任务",
      fn(value) { Msg::TaskSearchChanged(value) },
      Msg::ClearTaskSearch,
      "task-search",
      240.0,
    )
  } else {
    @views.column(
      [
        wd_text("任务", 16.0, 600, ui_text()),
        wd_text(task_subtitle(model), 10.5, 400, ui_dim()),
      ],
      spacing=3.0,
      align=@style.CrossAlign::Start,
    )
  }
}

///|
fn task_action(
  model : Model,
  icon : String,
  label : String,
  msg : Msg,
  active : Bool,
  key : String,
) -> @moui.View[Msg] {
  let hovered = model.hovered_row == key
  @views.container(
    wd_icon(icon, 16.0, if active { ui_accent() } else { ui_muted() }),
    width=ui_header_action,
    height=ui_header_action,
    background=if active {
      ui_list_selected()
    } else if hovered {
      ui_list_hover()
    } else {
      clear_color()
    },
    corner_radius=6.0,
    padding=0.0,
  )
  .on_tap(msg)
  .on_hover(fn(value) { Msg::HoverRow(key, value) })
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(label)
}

///|
fn task_actions(model : Model) -> @moui.View[Msg] {
  @views.row(
    [
      task_action(
        model,
        if model.task_search_open {
          "x"
        } else {
          "search"
        },
        "搜索任务",
        Msg::ToggleTaskSearch,
        model.task_search_open,
        "task-action-search",
      ),
      task_action(
        model,
        "filter",
        "筛选任务",
        Msg::CycleTaskFilter,
        model.task_filter != TaskFilter::All,
        "task-action-filter",
      ),
      task_action(
        model,
        "more-horizontal",
        "更多",
        Msg::ToggleTaskMenu,
        model.task_menu_open,
        "task-action-more",
      ),
    ],
    spacing=6.0,
    align=@style.CrossAlign::Center,
  )
}

///|
fn task_sort_option(model : Model, sort : TaskSort) -> @moui.View[Msg] {
  let active = model.task_sort == sort
  let key = "task-sort-" + sort.label()
  let hovered = model.hovered_row == key
  @views.container(
    @views.padding_xy(
      @views.text(sort.label(), wrap=false)
      .font(ui_font(11.0, 500))
      .foreground(if active { ui_accent() } else { ui_muted() }),
      horizontal=9.0,
      vertical=0.0,
    ),
    height=24.0,
    background=if active {
      ui_accent().mix(ui_surface(), 0.9)
    } else if hovered {
      ui_list_hover()
    } else {
      clear_color()
    },
    corner_radius=5.0,
    padding=0.0,
  )
  .on_tap(Msg::SetTaskSort(sort))
  .on_hover(fn(value) { Msg::HoverRow(key, value) })
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(sort.label())
}

///|
fn task_sort_menu(model : Model, width : Double) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      @views.row(
        [
          wd_text("排序", 11.0, 500, ui_dim()),
          @views.spacer(weight=1.0),
          task_sort_option(model, TaskSort::Due),
          task_sort_option(model, TaskSort::Priority),
        ],
        spacing=8.0,
        align=@style.CrossAlign::Center,
      ),
      top=8.0,
      right=12.0,
      bottom=8.0,
      left=14.0,
    ),
    width~,
    background=ui_surface(),
    corner_radius=ui_card_radius,
    border=Some(edge(ui_line(), 1.0)),
    padding=0.0,
  )
}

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
    border=Some(edge(ui_line(), 1.0)),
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
