///|
/// Contacts is WeChat's address book: Agents and the shared Team entry in a
/// 336pt list, with the selected agent's profile on the work surface.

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
      [contact_list(model, bots), vline(ui_window_height.val), profile],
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
  rows.push(
    contact_function_row(
      "user",
      ui_accent(),
      "新的朋友",
      "邀请 Agent 加入工作区",
    ),
  )
  rows.push(
    contact_function_row(
      "message-circle",
      ui_accent(),
      "群聊",
      "Team Lite 交付组",
    )
    .on_tap(Msg::SelectPage(Page::Team))
    .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer)),
  )
  rows.push(
    contact_function_row(
      "server",
      rgb8(76, 141, 246),
      "机器",
      online_machines(model).to_string() +
      " 台在线 · " +
      model.machines.length().to_string() +
      " 台已登记",
    ),
  )
  rows.push(wd_section("联系人"))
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
  @views.container(
    @views.column(
      [
        @views.container(
          @views.padding_edges(
            wd_fill_width(
              (ui_list_width - 24.0).max(0.0),
              @views.row(
                [
                  wd_search_field(
                    model.contact_search,
                    "搜索联系人",
                    fn(value) { Msg::ContactSearchChanged(value) },
                    Msg::ClearSearch,
                    "contact-search",
                    252.0,
                  ),
                  @views.spacer(weight=1.0),
                ],
                spacing=0.0,
                align=@style.CrossAlign::Center,
              ),
            ),
            top=13.0,
            right=10.0,
            bottom=13.0,
            left=14.0,
          ),
          width=ui_list_width,
          height=ui_list_header_height,
          background=ui_list_header(),
          padding=0.0,
        ),
        hline(ui_list_width),
        @views.scroll_view(
          @views.column(rows, spacing=0.0, align=@style.CrossAlign::Start),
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
fn contact_function_row(
  icon : String,
  color : @core.Color,
  label : String,
  subtitle : String,
) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (ui_list_width - 30.0).max(0.0),
        @views.row(
          [
            wd_tinted_tile(icon, color, 34.0, 7.0),
            @views.expanded(
              @views.padding_edges(
                @views.column(
                  [
                    wd_text(label, 13.5, 500, ui_text()),
                    wd_text_ellipsis(subtitle, 10.5, 400, ui_dim()),
                  ],
                  spacing=3.0,
                  align=@style.CrossAlign::Start,
                ),
                left=10.0,
              ),
            ),
            wd_icon("chevron-right", 14.0, ui_dim()),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=8.0,
      right=14.0,
      bottom=8.0,
      left=16.0,
    ),
    width=ui_list_width,
    height=56.0,
    background=clear_color(),
    padding=0.0,
  )
}

///|
fn contact_row(model : Model, bot : Bot) -> @moui.View[Msg] {
  let selected = bot.id == model.selected_bot
  let key = "contact-" + bot.id
  let hovered = model.hovered_row == key && !selected
  let background = if selected {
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
            wd_avatar(bot.name, bot.avatar_tone, 38.0),
            @views.expanded(
              @views.padding_edges(
                @views.column(
                  [
                    wd_text_ellipsis(
                      bot.name,
                      13.5,
                      600,
                      if selected {
                        ui_selection_text()
                      } else {
                        ui_text()
                      },
                    ),
                    wd_text_ellipsis(
                      bot.role,
                      10.5,
                      400,
                      if selected {
                        ui_selection_muted()
                      } else {
                        ui_muted()
                      },
                    ),
                  ],
                  spacing=3.0,
                  align=@style.CrossAlign::Start,
                ),
                left=10.0,
              ),
              weight=1.0,
            ),
            @views.row(
              [
                wd_status_dot(state_color(bot.state), 7.0),
                @views.padding_edges(
                  wd_text(
                    state_label(bot.state),
                    9.5,
                    400,
                    if selected {
                      ui_selection_dim()
                    } else {
                      ui_dim()
                    },
                  ),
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
      ),
      top=9.0,
      right=14.0,
      bottom=9.0,
      left=16.0,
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
fn contact_profile(model : Model, bot : Bot) -> @moui.View[Msg] {
  let pane_width = work_width()
  let width = (pane_width - 56.0).max(360.0)
  let cards : Array[@moui.View[Msg]] = []
  cards.push(contact_hero(model, bot, width))
  cards.push(contact_project_card(model, bot, width))
  cards.push(contact_agent_card(bot, width))
  cards.push(
    setting_group(
      [
        setting_heading("状态", width),
        setting_row("最近活跃", bot.last_active, width),
        setting_divider(width),
        setting_row("主机连接", "未连接", width),
        setting_divider(width),
        setting_row("Handle", bot.handle, width),
        spacer_row(),
      ],
      width,
    ),
  )
  @views.scroll_view(
    @views.padding_edges(
      @views.column(cards, spacing=ui_group_gap, align=@style.CrossAlign::Start),
      top=24.0,
      right=28.0,
      bottom=24.0,
      left=28.0,
    ),
    width=pane_width,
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
          wd_fill_width(
            width,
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
    corner_radius=ui_card_radius,
    padding=0.0,
  ).shadow(ui_card_shadow())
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
  setting_group(
    [
      setting_heading("参与项目", width),
      @views.column(
        project_detail_rows(model, projects),
        spacing=0.0,
        align=@style.CrossAlign::Stretch,
      ),
      spacer_row(),
    ],
    width,
  )
}

///|
fn contact_agent_card(bot : Bot, width : Double) -> @moui.View[Msg] {
  setting_group(
    [
      setting_heading("Agents", width),
      @views.column(
        agent_detail_rows(bot.agents),
        spacing=0.0,
        align=@style.CrossAlign::Stretch,
      ),
      spacer_row(),
    ],
    width,
  )
}
