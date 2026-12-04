///|
/// Contacts is WeChat's address book: Agents and the shared Team entry in a
/// 288pt list, with the selected agent's profile on the work surface.

///|
fn contacts_page(model : Model) -> @moui.View[Msg] {
  let bots = filtered_bots(model)
  let profile = match selected_bot(model) {
    Some(bot) => contact_profile(model, bot)
    None =>
      if bots.is_empty() {
        empty_pane("没有匹配的联系人")
      } else {
        contact_profile(model, bots[0])
      }
  }
  @views.container(
    @views.row(
      [contact_list(model, bots), hline(ui_window_height.val), profile],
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
fn empty_pane(message : String) -> @moui.View[Msg] {
  @views.center(
    @views.column(
      [wd_icon("users", 30.0, ui_dim()), wd_text(message, 12.0, 400, ui_dim())],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ),
    width=work_width(),
    height=ui_window_height.val,
  )
}

///|
fn contact_list(model : Model, bots : Array[Bot]) -> @moui.View[Msg] {
  let rows : Array[@moui.View[Msg]] = []
  rows.push(wd_section("Agents"))
  for bot in bots {
    rows.push(contact_row(model, bot))
  }
  if bots.is_empty() {
    rows.push(
      @views.padding_edges(
        wd_text("没有匹配的联系人", 11.5, 400, ui_dim()),
        top=18.0,
        left=16.0,
      ),
    )
  }
  rows.push(wd_section("协作组"))
  rows.push(team_entry_row(model))
  @views.container(
    @views.column(
      [
        @views.container(
          @views.padding_edges(
            wd_search_field(
              model.contact_search,
              "搜索联系人",
              fn(value) { Msg::ContactSearchChanged(value) },
              "contact-search",
              276.0,
            ),
            top=9.0,
            right=6.0,
            bottom=9.0,
            left=6.0,
          ),
          width=ui_list_width,
          height=56.0,
          background=ui_list_header(),
          padding=0.0,
        ),
        hline(ui_list_width),
        @views.scroll_view(
          @views.column(rows, spacing=0.0, align=@style.CrossAlign::Start),
          width=ui_list_width,
          height=(ui_window_height.val - 57.0).max(200.0),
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
fn contact_row(model : Model, bot : Bot) -> @moui.View[Msg] {
  let selected = bot.id == model.selected_bot
  let key = "contact-" + bot.id
  let hovered = model.hovered_row == key && !selected
  let background = if selected {
    ui_list_selected()
  } else if hovered {
    ui_list_hover()
  } else {
    clear_color()
  }
  @views.container(
    @views.padding_edges(
      @views.row(
        [
          wd_avatar(bot.name, bot.avatar_tone, 38.0),
          @views.padding_edges(
            @views.expanded(
              @views.column(
                [
                  wd_text_ellipsis(bot.name, 13.5, 500, ui_text()),
                  wd_text_ellipsis(bot.role, 10.5, 400, ui_muted()),
                ],
                spacing=3.0,
                align=@style.CrossAlign::Start,
              ),
              weight=1.0,
            ),
            left=10.0,
          ),
          @views.row(
            [
              wd_status_dot(state_color(bot.state), 7.0),
              @views.padding_edges(
                wd_text(state_label(bot.state), 9.5, 400, ui_dim()),
                left=5.0,
              ),
            ],
            spacing=0.0,
            align=@style.CrossAlign::Center,
          ),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Center,
      ),
      top=8.0,
      right=12.0,
      bottom=8.0,
      left=14.0,
    ),
    width=ui_list_width,
    height=58.0,
    background~,
    padding=0.0,
  )
  .on_tap(Msg::SelectBot(bot.id))
  .on_hover(fn(value) { Msg::HoverRow(key, value) })
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(bot.name)
}

///|
fn team_entry_row(model : Model) -> @moui.View[Msg] {
  let groups = visible_chats({ ..model, page: Page::Team, })
  @views.container(
    @views.padding_edges(
      @views.row(
        [
          @views.container(
            wd_icon("users", 16.0, ui_accent()),
            width=38.0,
            height=38.0,
            background=ui_accent().mix(ui_list_bg(), 0.84),
            corner_radius=6.0,
            padding=0.0,
          ),
          @views.padding_edges(
            @views.expanded(
              @views.column(
                [
                  wd_text("Team Lite 交付组", 12.5, 500, ui_text()),
                  wd_text(
                    groups.length().to_string() + " 个协作组",
                    10.0,
                    400,
                    ui_dim(),
                  ),
                ],
                spacing=3.0,
                align=@style.CrossAlign::Start,
              ),
            ),
            left=10.0,
          ),
          wd_icon("chevron-right", 14.0, ui_dim()),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Center,
      ),
      top=8.0,
      right=12.0,
      bottom=8.0,
      left=14.0,
    ),
    width=ui_list_width,
    height=56.0,
    background=clear_color(),
    padding=0.0,
  )
  .on_tap(Msg::SelectPage(Page::Team))
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label("Team Lite 交付组")
}

///|
fn contact_profile(model : Model, bot : Bot) -> @moui.View[Msg] {
  let width = work_width()
  let cards : Array[@moui.View[Msg]] = []
  cards.push(contact_hero(model, bot, width))
  cards.push(contact_project_card(model, bot, width))
  cards.push(contact_agent_card(bot, width))
  cards.push(
    info_card(
      [
        card_heading("状态"),
        kv_row("最近活跃", bot.last_active),
        hline(width),
        kv_row("主机连接", "未连接"),
        hline(width),
        kv_row("Handle", bot.handle),
        spacer_row(),
      ],
      width,
    ),
  )
  @views.scroll_view(
    @views.padding_edges(
      @views.column(cards, spacing=12.0, align=@style.CrossAlign::Start),
      top=24.0,
      right=28.0,
      bottom=24.0,
      left=28.0,
    ),
    width~,
    height=ui_window_height.val,
    shows_indicator=false,
  )
}

///|
fn contact_hero(model : Model, bot : Bot, width : Double) -> @moui.View[Msg] {
  let _ = model
  @views.container(
    @views.padding_edges(
      @views.column(
        [
          @views.row(
            [
              wd_avatar(bot.name, bot.avatar_tone, 68.0),
              @views.padding_edges(
                @views.column(
                  [
                    wd_text(bot.name, 21.0, 600, ui_text()),
                    wd_mono(bot.handle, 11.0, ui_dim()),
                    @views.padding_edges(
                      @views.row(
                        [
                          wd_state_chip(bot.state),
                          @views.padding_edges(
                            wd_chip(bot.role, ui_muted(), ui_chip_bg()),
                            left=6.0,
                          ),
                        ],
                        spacing=0.0,
                        align=@style.CrossAlign::Center,
                      ),
                      top=7.0,
                    ),
                  ],
                  spacing=5.0,
                  align=@style.CrossAlign::Start,
                ),
                left=16.0,
              ),
              @views.spacer(weight=1.0),
              wd_primary_button("发消息", Msg::OpenChatWithBot(bot.id)),
            ],
            spacing=12.0,
            align=@style.CrossAlign::Center,
          ),
          hline(width),
          @views.padding_edges(
            @views.column(
              [
                wd_text("签名", 10.5, 500, ui_dim()),
                @views.padding_edges(
                  wd_text_wrap(
                    bot.signature,
                    13.5,
                    400,
                    ui_text(),
                    width - 32.0,
                  ),
                  top=6.0,
                ),
              ],
              spacing=0.0,
              align=@style.CrossAlign::Start,
            ),
            top=14.0,
            right=16.0,
            bottom=16.0,
            left=16.0,
          ),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Start,
      ),
      top=20.0,
      right=0.0,
      bottom=0.0,
      left=0.0,
    ),
    width~,
    background=ui_surface(),
    corner_radius=8.0,
    padding=0.0,
  )
}

///|
fn contact_project_card(
  model : Model,
  bot : Bot,
  width : Double,
) -> @moui.View[Msg] {
  let projects : Array[Project] = []
  for project_id in bot.projects {
    match find_project(model, project_id) {
      Some(project) => projects.push(project)
      None => ()
    }
  }
  info_card(
    [
      card_heading("参与项目"),
      @views.column(
        project_detail_rows(model, projects),
        spacing=0.0,
        align=@style.CrossAlign::Start,
      ),
      spacer_row(),
    ],
    width,
  )
}

///|
fn contact_agent_card(bot : Bot, width : Double) -> @moui.View[Msg] {
  info_card(
    [
      card_heading("Agents"),
      @views.column(
        agent_detail_rows(bot.agents),
        spacing=0.0,
        align=@style.CrossAlign::Start,
      ),
      spacer_row(),
    ],
    width,
  )
}
