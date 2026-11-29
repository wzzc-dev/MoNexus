///|
/// Bot directory: the one place to create a Bot and to reach every existing
/// one. Creation lives in Manage rather than a Chat draft so an empty Bot
/// projection never dead-ends the New Chat form.
fn bots_page(model : Model) -> @moui.View[Msg] {
  let draft = model.bot_draft
  let create_fields : Array[@moui.View[Msg]] = [
    ui_section(tr(model.lang, "Create a Bot", "新建 Bot")),
    @views.row(
      [
        ui_field(
          tr(model.lang, "Name", "名称"),
          draft.name,
          fn(value) { BotDraftName(value) },
          tr(model.lang, "e.g. Research", "例如：研究助手"),
          260.0,
        ),
        ui_field(
          tr(model.lang, "Home directory", "主目录"),
          draft.home,
          fn(value) { BotDraftHome(value) },
          tr(
            model.lang,
            "optional; host home by default",
            "可选；默认主机主目录",
          ),
          360.0,
        ),
        ui_primary(tr(model.lang, "Create Bot", "创建 Bot"), BotDraftSubmit),
      ],
      spacing=12.0,
      align=@style.CrossAlign::End,
    ).frame(width=960.0),
    @views.row(
      [
        ui_field_label(tr(model.lang, "Agent creation", "智能体创建")),
        ui_choice_segment(
          tr(model.lang, "Auto", "自动"),
          draft.create_policy == @contracts.BOT_CREATE_POLICY_AUTO,
          BotDraftPolicy(@contracts.BOT_CREATE_POLICY_AUTO),
        ),
        ui_choice_segment(
          tr(model.lang, "Ask", "询问"),
          draft.create_policy == @contracts.BOT_CREATE_POLICY_ASK,
          BotDraftPolicy(@contracts.BOT_CREATE_POLICY_ASK),
        ),
        ui_choice_segment(
          tr(model.lang, "Off", "关闭"),
          draft.create_policy == @contracts.BOT_CREATE_POLICY_OFF,
          BotDraftPolicy(@contracts.BOT_CREATE_POLICY_OFF),
        ),
        ui_meta(
          tr(
            model.lang,
            "Auto lets this Bot start its own Agents; Ask requires your approval.",
            "自动：此 Bot 可自行创建智能体；询问：需要你批准。",
          ),
        ),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ).frame(width=960.0),
  ]
  if draft.message != "" {
    create_fields.push(ui_muted_wrapped(draft.message, 960.0))
  }
  let directory : Array[@moui.View[Msg]] = [
    @views.row(
      [
        ui_section(tr(model.lang, "Bots", "Bot")),
        @views.spacer(weight=1.0),
        ui_ghost_small(tr(model.lang, "Refresh", "刷新"), BotRefresh),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ).frame(width=960.0),
  ]
  if model.bots_error != "" {
    let error_row = @views.row(
      [
        @views.text(
          ui_truncate(model.bots_error, 760.0, 11.5),
          width=760.0,
          align=@core.TextAlign::TextStart,
          wrap=false,
        )
        .font(ui_font(11.5, 400))
        .foreground(ui_warning()),
        ui_ghost_small(tr(model.lang, "Retry", "重试"), BotRefresh),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ).frame(width=960.0)
    directory.push(error_row)
  } else if !model.bots_loaded {
    directory.push(
      ui_muted_wrapped(
        tr(
          model.lang,
          "Loading Bots from the host...",
          "正在从主机加载 Bot...",
        ),
        960.0,
      ),
    )
  } else if model.bots.is_empty() {
    directory.push(
      ui_muted_wrapped(
        tr(
          model.lang,
          "No Bots yet. Create the first one above — a Bot is the identity a Chat talks through.",
          "尚无 Bot。请在上方创建第一个——Bot 是对话背后的身份。",
        ),
        960.0,
      ),
    )
  } else {
    for record in model.bots {
      directory.push(bot_manage_row(model, record))
    }
  }
  @views.column(
    [ui_card(create_fields, width=992.0), @views.column(directory, spacing=8.0)],
    spacing=16.0,
  )
}

///|
fn bot_policy_label(lang : Lang, policy : String) -> String {
  if policy == @contracts.BOT_CREATE_POLICY_AUTO {
    tr(lang, "agents: auto", "智能体：自动")
  } else if policy == @contracts.BOT_CREATE_POLICY_ASK {
    tr(lang, "agents: ask", "智能体：询问")
  } else if policy == @contracts.BOT_CREATE_POLICY_OFF {
    tr(lang, "agents: off", "智能体：关闭")
  } else {
    policy
  }
}

///|
fn bot_manage_row(
  model : Model,
  record : @contracts.BotRecord,
) -> @moui.View[Msg] {
  let mut chat_count = 0
  for chat in model.chats {
    if chat.bot_id == record.id {
      chat_count = chat_count + 1
    }
  }
  let name = bot_name(record)
  let meta = bot_policy_label(model.lang, record.create_policy) +
    " · " +
    chat_count.to_string() +
    tr(model.lang, " Chats", " 个 Chat") +
    (if record.home == "" { "" } else { " · " + record.home })
  let state = if record.state == "" {
    tr(model.lang, "idle", "空闲")
  } else {
    record.state
  }
  let content = @views.row(
    [
      @views.container(
        @views.text(bot_initial(name), align=@core.TextAlign::TextCenter)
        .font(ui_font(13.0, 650))
        .foreground(ui_on_ink()),
        width=34.0,
        height=34.0,
        background=ui_ink(),
        corner_radius=17.0,
        padding=0.0,
      ),
      @views.column(
        [
          @views.row(
            [
              @views.text(
                ui_truncate(name, 380.0, 14.0),
                width=380.0,
                align=@core.TextAlign::TextStart,
                wrap=false,
              )
              .font(ui_font(14.0, 600))
              .foreground(ui_text_color()),
              ui_tag(state),
            ],
            spacing=8.0,
            align=@style.CrossAlign::Center,
          ),
          @views.text(
            ui_truncate(meta, 700.0, 10.0),
            width=700.0,
            align=@core.TextAlign::TextStart,
            wrap=false,
          )
          .font(ui_font(10.0, 400))
          .foreground(ui_muted()),
        ],
        spacing=3.0,
        align=@style.CrossAlign::Start,
      ),
      @views.spacer(weight=1.0),
      ui_ghost(
        tr(model.lang, "Open Bot", "打开 Bot"),
        OpenBotDetail(record.id),
      ),
    ],
    spacing=12.0,
    align=@style.CrossAlign::Center,
  ).frame(width=964.0)
  ui_card([content], padding=14.0, width=992.0)
}
