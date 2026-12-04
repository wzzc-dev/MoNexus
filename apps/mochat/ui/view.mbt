///|
/// Root shell. The rail is always present; each destination composes its own
/// columns so WeChat's list/work-surface split stays stable across pages.

///|
pub fn view(
  model : Model,
  environment : @core.ViewEnvironment,
) -> @moui.View[Msg] {
  let viewport = environment.viewport_size()
  ui_apply_shell(viewport.width, viewport.height, model.detail_open)
  apply_theme_mode(model.theme)
  let content = match model.page {
    Page::Chats => chats_page(model)
    Page::Contacts => contacts_page(model)
    Page::Team => team_page(model)
    Page::Discover => discover_page(model)
    Page::Me => me_page(model)
  }
  @views.container(
    @views.row(
      [rail(model), content],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    ),
    width=ui_window_width.val,
    height=ui_window_height.val,
    background=ui_frame(),
    padding=0.0,
  ).theme(app_theme())
}

///|
fn rail(model : Model) -> @moui.View[Msg] {
  @views.container(
    @views.frame(
      @views.padding_edges(
        @views.column(
          [
            rail_profile(),
            @views.spacer(min_length=18.0, weight=0.0),
            rail_nav(model, Page::Chats, unread_total(model)),
            rail_nav(model, Page::Contacts, 0),
            rail_nav(model, Page::Team, team_unread_total(model)),
            rail_nav(model, Page::Discover, inbox_unread_total(model)),
            @views.spacer(min_length=rail_bottom_gap(), weight=0.0),
            rail_utility("more-horizontal", Msg::SelectPage(Page::Discover)),
            rail_utility("settings", Msg::SelectPage(Page::Me)),
          ],
          spacing=6.0,
          align=@style.CrossAlign::Center,
        ),
        top=22.0,
        bottom=16.0,
        left=0.0,
        right=0.0,
      ),
      width=ui_rail_width,
      height=ui_window_height.val,
    ),
    width=ui_rail_width,
    height=ui_window_height.val,
    background=ui_rail(),
    padding=0.0,
  )
}

///|
/// Push the theme and settings utility buttons to the bottom of the rail.
/// A weighted spacer collapses inside a single-child container, so compute
/// the free space from the fixed rail content instead.
fn rail_bottom_gap() -> Double {
  let fixed = 22.0 + 40.0 + 18.0 + 44.0 * 4.0 + 40.0 * 2.0 + 6.0 * 8.0
  (ui_window_height.val - 16.0 - fixed).max(24.0)
}

///|
fn rail_profile() -> @moui.View[Msg] {
  @views.stack([
    @views.container(wd_avatar("王自成", 4, 40.0), padding=0.0)
    .on_tap(Msg::SelectPage(Page::Me))
    .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
    .accessibility_label("王自成"),
    @views.container(
      @views.spacer(),
      width=10.0,
      height=10.0,
      background=ui_success(),
      corner_radius=5.0,
      border=Some(edge(ui_rail(), 2.0)),
      padding=0.0,
    ).offset(dx=15.0, dy=15.0),
  ])
}

///|
fn rail_nav(model : Model, page : Page, badge : Int32) -> @moui.View[Msg] {
  let key = "rail-" + page.label()
  let active = model.page == page
  let hovered = model.hovered_row == key
  let icon = if page == Page::Me { "settings" } else { page.icon() }
  let base = @views.container(
      wd_icon(
        icon,
        22.0,
        if active || hovered {
          ui_rail_icon_active()
        } else {
          ui_rail_icon()
        },
      ),
      width=44.0,
      height=44.0,
      background=if active {
        ui_selection_soft()
      } else if hovered {
        ui_rail_hover()
      } else {
        clear_color()
      },
      corner_radius=11.0,
      padding=0.0,
    )
    .on_tap(Msg::SelectPage(page))
    .on_hover(fn(value) { Msg::HoverRow(key, value) })
    .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
    .accessibility_label(page.label())
  if badge > 0 {
    @views.stack([base, wd_unread_badge(badge).offset(dx=16.0, dy=-13.0)])
  } else {
    base
  }
}

///|
fn rail_utility(icon : String, msg : Msg) -> @moui.View[Msg] {
  @views.container(
    wd_icon(icon, 19.0, ui_rail_icon()),
    width=40.0,
    height=40.0,
    background=clear_color(),
    corner_radius=10.0,
    padding=0.0,
  )
  .on_tap(msg)
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(icon)
}
