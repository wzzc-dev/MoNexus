///|
fn chats_page(model : Model) -> @moui.View[Msg] {
  let chats = visible_chats(model)
  let conversation = match selected_chat(model) {
    Some(chat) => conversation_panel(model, chat)
    None => empty_conversation(model)
  }
  let columns : Array[@moui.View[Msg]] = [
    chat_list(model, chats),
    vline(ui_window_height.val),
    conversation,
  ]
  if ui_detail_visible.val {
    columns.push(vline(ui_window_height.val))
    columns.push(chat_detail_panel(model))
  }
  @views.container(
    @views.row(columns, spacing=0.0, align=@style.CrossAlign::Start),
    width=ui_window_width.val - ui_rail_width,
    height=ui_window_height.val,
    background=ui_main_bg(),
    padding=0.0,
  )
}

///|
fn vline(height : Double) -> @moui.View[Msg] {
  @views.container(
    @views.spacer(),
    width=1.0,
    height~,
    background=ui_line(),
    padding=0.0,
  )
}

///|
fn chat_list(model : Model, chats : Array[Chat]) -> @moui.View[Msg] {
  let rows : Array[@moui.View[Msg]] = []
  let mut in_pinned = false
  let mut in_all = false
  for chat in chats {
    if chat.pinned && !in_pinned {
      rows.push(wd_section("置顶"))
      in_pinned = true
    }
    if !chat.pinned && !in_all {
      rows.push(wd_section("全部消息"))
      in_all = true
    }
    rows.push(chat_row(model, chat))
  }
  if chats.is_empty() {
    rows.push(chat_list_empty(model.search))
  }
  @views.container(
    @views.column(
      [
        chat_list_top(model),
        @views.container(
          @views.spacer(),
          width=ui_list_width,
          height=1.0,
          background=ui_line(),
          padding=0.0,
        ),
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
fn chat_list_top(model : Model) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      @views.row(
        [
          wd_search_field(
            model.search,
            "搜索",
            fn(value) { Msg::SearchChanged(value) },
            "chat-search",
            238.0,
          ),
          @views.container(
            wd_icon("plus", 16.0, ui_muted()),
            width=32.0,
            height=32.0,
            background=clear_color(),
            corner_radius=4.0,
            padding=0.0,
          )
          .on_tap(Msg::SelectPage(Page::Chats))
          .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
          .accessibility_label("新对话"),
        ],
        spacing=4.0,
        align=@style.CrossAlign::Center,
      ),
      top=9.0,
      right=9.0,
      bottom=9.0,
      left=6.0,
    ),
    width=ui_list_width,
    height=56.0,
    background=ui_list_header(),
    padding=0.0,
  )
}

///|
fn chat_row(model : Model, chat : Chat) -> @moui.View[Msg] {
  let selected = chat.id == model.selected_chat
  let key = "chat-" + chat.id
  let hovered = model.hovered_row == key && !selected
  let background = if selected {
    ui_list_selected()
  } else if hovered {
    ui_list_hover()
  } else {
    clear_color()
  }
  let avatar = if chat.kind == ChatKind::Group {
    wd_group_avatar(model, chat, 42.0)
  } else {
    wd_avatar(chat.title, chat.avatar_tone, 42.0)
  }
  @views.container(
    @views.padding_edges(
      @views.row(
        [
          avatar,
          @views.padding_edges(
            @views.expanded(
              @views.column(
                [
                  wd_text_ellipsis(chat.title, 14.0, 500, ui_text()),
                  wd_text_ellipsis(chat.last_message, 11.5, 400, ui_muted()),
                ],
                spacing=4.0,
                align=@style.CrossAlign::Start,
              ),
              weight=1.0,
            ),
            left=10.0,
          ),
          @views.column(
            [
              wd_text(chat.last_time, 10.0, 400, ui_dim()),
              @views.spacer(weight=1.0),
              if chat.unread > 0 {
                wd_unread_badge(chat.unread)
              } else {
                @views.spacer()
              },
            ],
            spacing=3.0,
            align=@style.CrossAlign::End,
          ),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Center,
      ),
      top=10.0,
      right=12.0,
      bottom=10.0,
      left=14.0,
    ),
    width=ui_list_width,
    height=66.0,
    background~,
    padding=0.0,
  )
  .on_tap(Msg::SelectChat(chat.id))
  .on_hover(fn(value) { Msg::HoverRow(key, value) })
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
  .accessibility_label(chat.title)
}

///|
fn chat_list_empty(query : String) -> @moui.View[Msg] {
  let text = if query == "" {
    "还没有对话"
  } else {
    "没有匹配“" + query + "”的对话"
  }
  @views.padding_edges(
    @views.column(
      [
        wd_icon("message-circle", 26.0, ui_dim()),
        wd_text(text, 12.0, 400, ui_dim()),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ),
    top=60.0,
    left=16.0,
    right=16.0,
  )
}

///|
fn conversation_panel(model : Model, chat : Chat) -> @moui.View[Msg] {
  @views.container(
    @views.column(
      [
        conversation_header(model, chat),
        transcript(model, chat),
        @views.container(
          @views.spacer(),
          width=ui_conversation_width.val,
          height=1.0,
          background=ui_line(),
          padding=0.0,
        ),
        composer(model),
      ],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    ),
    width=ui_conversation_width.val,
    height=ui_window_height.val,
    background=ui_main_bg(),
    padding=0.0,
  )
}

///|
fn conversation_header(model : Model, chat : Chat) -> @moui.View[Msg] {
  let bot_id = if chat.kind == ChatKind::Group { "" } else { chat.bot_id }
  @views.container(
    @views.padding_edges(
      @views.row(
        [
          @views.expanded(
            @views.column(
              [
                wd_text(chat.title, 16.0, 600, ui_text()),
                @views.row(
                  [
                    wd_status_dot(
                      match selected_bot_color(model, chat) {
                        Some(color) => color
                        None => ui_dim()
                      },
                      7.0,
                    ),
                    @views.padding_edges(
                      wd_text(chat_status(model, chat), 11.0, 400, ui_muted()),
                      left=6.0,
                    ),
                  ],
                  spacing=0.0,
                  align=@style.CrossAlign::Center,
                ),
              ],
              spacing=4.0,
              align=@style.CrossAlign::Start,
            ),
            weight=1.0,
          ),
          @views.row(
            [
              if bot_id != "" {
                wd_icon_button("user", Msg::OpenBotProfile(bot_id), false, 32.0)
              } else {
                wd_icon_button("users", Msg::ToggleDetail, false, 32.0)
              },
              wd_icon_button("panel-right", Msg::ToggleDetail, false, 32.0),
            ],
            spacing=4.0,
            align=@style.CrossAlign::Center,
          ),
        ],
        spacing=12.0,
        align=@style.CrossAlign::Center,
      ),
      top=0.0,
      right=16.0,
      bottom=0.0,
      left=20.0,
    ),
    width=ui_conversation_width.val,
    height=ui_header_height,
    background=ui_header_bg(),
    border=Some(edge(ui_line(), 1.0)),
    padding=0.0,
  )
}

///|
fn selected_bot_color(model : Model, chat : Chat) -> @core.Color? {
  let bot = if chat.kind == ChatKind::Group {
    if chat.members.is_empty() {
      None
    } else {
      find_bot(model, chat.members[0])
    }
  } else {
    find_bot(model, chat.bot_id)
  }
  match bot {
    Some(record) => Some(state_color(record.state))
    None => None
  }
}

///|
fn transcript(model : Model, chat : Chat) -> @moui.View[Msg] {
  let entries : Array[@moui.View[Msg]] = []
  for message in chat.messages {
    if message.time != "" {
      entries.push(wd_time_chip(message.time))
    }
    match message.from {
      MessageFrom::System => entries.push(system_bubble(message))
      MessageFrom::Bot => entries.push(incoming_message(model, chat, message))
      MessageFrom::Owner => entries.push(outgoing_message(model, message))
    }
  }
  if entries.is_empty() {
    entries.push(empty_thread(chat))
  }
  @views.scroll_view(
    @views.padding_edges(
      @views.column(entries, spacing=2.0, align=@style.CrossAlign::Start),
      top=8.0,
      right=0.0,
      bottom=12.0,
      left=0.0,
    ),
    width=ui_conversation_width.val,
    height=ui_transcript_height(),
    on_scroll=Some(fn(position) { Msg::ChatScrolled(position.y) }),
    request=chat_scroll_request(model),
    shows_indicator=false,
  )
}

///|
fn chat_scroll_request(model : Model) -> @core.ScrollRequest {
  @core.ScrollRequest::new(
    id=model.scroll_request_id,
    offset=@core.Point::new(x=0.0, y=100000.0),
  )
}

///|
fn empty_thread(chat : Chat) -> @moui.View[Msg] {
  @views.center(
    @views.column(
      [
        wd_icon("message-circle", 28.0, ui_dim()),
        wd_text("开始和 " + chat.title + " 聊天", 12.5, 400, ui_dim()),
      ],
      spacing=8.0,
      align=@style.CrossAlign::Center,
    ),
    width=ui_conversation_width.val,
    height=ui_transcript_height(),
  )
}

///|
fn incoming_message(
  model : Model,
  chat : Chat,
  message : Message,
) -> @moui.View[Msg] {
  let bot_id = if chat.kind == ChatKind::Group && chat.members.length() > 0 {
    bot_id_by_name(model, message.sender)
  } else {
    chat.bot_id
  }
  let bot = find_bot(model, bot_id)
  let avatar = match bot {
    Some(record) => wd_avatar(record.name, record.avatar_tone, 36.0)
    None => wd_avatar(message.sender, 0, 36.0)
  }
  let bubble = message_bubble(message, false)
  let block = @views.column(
    [
      if chat.kind == ChatKind::Group {
        @views.padding_edges(
          wd_text(message.sender, 10.5, 400, ui_dim()),
          bottom=4.0,
          left=2.0,
        )
      } else {
        @views.spacer(min_length=0.0, weight=0.0)
      },
      bubble,
    ],
    spacing=0.0,
    align=@style.CrossAlign::Start,
  )
  @views.padding_edges(
    @views.row(
      [avatar, @views.padding_edges(block, left=8.0)],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    ),
    top=3.0,
    right=72.0,
    bottom=3.0,
    left=18.0,
  ).frame(width=ui_conversation_width.val)
}

///|
fn bot_id_by_name(model : Model, name : String) -> String {
  for bot in model.bots {
    if bot.name == name {
      return bot.id
    }
  }
  ""
}

///|
fn outgoing_message(model : Model, message : Message) -> @moui.View[Msg] {
  let _ = model
  let bubble = message_bubble(message, true)
  @views.padding_edges(
    @views.row(
      [
        @views.spacer(weight=1.0),
        @views.padding_edges(bubble, right=8.0),
        wd_avatar("王自成", 4, 36.0),
      ],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    ),
    top=3.0,
    right=18.0,
    bottom=3.0,
    left=72.0,
  ).frame(width=ui_conversation_width.val)
}

///|
fn message_bubble(message : Message, outgoing : Bool) -> @moui.View[Msg] {
  let content = match message.kind {
    MessageKind::File => file_card(message, outgoing)
    MessageKind::Task => task_message_card(message, outgoing)
    MessageKind::Plain => plain_bubble(message, outgoing)
  }
  if outgoing {
    @views.row(
      [content, wd_tail(ui_bubble_out(), false)],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    )
  } else {
    @views.row(
      [wd_tail(ui_bubble_in(), true), content],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    )
  }
}

///|
fn plain_bubble(message : Message, outgoing : Bool) -> @moui.View[Msg] {
  let text_color = if outgoing { ui_bubble_out_text() } else { ui_text() }
  @views.container(
    @views.padding_xy(
      @views.text(
        message.text,
        width=ui_bubble_max_width() - 26.0,
        align=@core.TextAlign::TextStart,
        wrap=true,
      )
      .font(ui_font_lh(14.0, 400, 21.0))
      .foreground(text_color),
      horizontal=13.0,
      vertical=9.0,
    ),
    background=if outgoing { ui_bubble_out() } else { ui_bubble_in() },
    corner_radius=5.0,
    padding=0.0,
  )
}

///|
fn file_card(message : Message, outgoing : Bool) -> @moui.View[Msg] {
  let bg = if outgoing { ui_bubble_out() } else { ui_bubble_in() }
  let text_color = if outgoing { ui_bubble_out_text() } else { ui_text() }
  @views.container(
    @views.padding_edges(
      @views.row(
        [
          @views.container(
            wd_icon("file-text", 18.0, ui_accent()),
            width=38.0,
            height=38.0,
            background=ui_accent().mix(bg, 0.82),
            corner_radius=4.0,
            padding=0.0,
          ),
          @views.padding_edges(
            @views.column(
              [
                wd_text(message.file_name, 13.0, 500, text_color),
                wd_text(
                  message.file_meta,
                  10.5,
                  400,
                  if outgoing {
                    ui_bubble_out_text().mix(bg, 0.35)
                  } else {
                    ui_dim()
                  },
                ),
              ],
              spacing=4.0,
              align=@style.CrossAlign::Start,
            ),
            left=10.0,
          ),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Center,
      ),
      top=10.0,
      right=14.0,
      bottom=10.0,
      left=10.0,
    ),
    background=bg,
    corner_radius=5.0,
    padding=0.0,
  )
}

///|
fn task_message_card(message : Message, outgoing : Bool) -> @moui.View[Msg] {
  let bg = if outgoing { ui_bubble_out() } else { ui_bubble_in() }
  @views.container(
    @views.padding_edges(
      @views.column(
        [
          @views.row(
            [
              wd_icon("list", 14.0, ui_accent()),
              @views.padding_edges(
                wd_text("任务", 10.5, 500, ui_muted()),
                left=5.0,
              ),
            ],
            spacing=0.0,
            align=@style.CrossAlign::Center,
          ),
          wd_text(message.text, 13.0, 500, ui_text()),
        ],
        spacing=6.0,
        align=@style.CrossAlign::Start,
      ),
      top=10.0,
      right=14.0,
      bottom=10.0,
      left=12.0,
    ),
    background=bg,
    corner_radius=5.0,
    padding=0.0,
  )
}

///|
fn system_bubble(message : Message) -> @moui.View[Msg] {
  @views.center(
    @views.container(
      @views.padding_xy(
        wd_text(message.text, 11.0, 400, ui_muted()),
        horizontal=8.0,
        vertical=4.0,
      ),
      background=ui_system_bg(),
      corner_radius=3.0,
      padding=0.0,
    ),
    width=ui_conversation_width.val,
    height=30.0,
  )
}

///|
fn composer(model : Model) -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      @views.column(
        [
          @views.container(
            @views.padding_edges(
              @views.row(
                [
                  wd_icon("paperclip", 15.0, ui_muted()),
                  wd_icon("image", 15.0, ui_muted()),
                  wd_icon("list", 15.0, ui_muted()),
                  @views.spacer(weight=1.0),
                  wd_text(
                    "Enter 发送 · Shift+Enter 换行",
                    10.0,
                    400,
                    ui_dim(),
                  ),
                ],
                spacing=12.0,
                align=@style.CrossAlign::Center,
              ),
              top=0.0,
              right=4.0,
              bottom=0.0,
              left=4.0,
            ),
            width=ui_conversation_width.val - 32.0,
            height=28.0,
            background=clear_color(),
            padding=0.0,
          ),
          @views.container(
            @views.padding_edges(
              @views.text_area(
                model.draft,
                on_input=fn(value) { Msg::DraftChanged(value) },
                placeholder="输入消息…",
                lines=3,
                variant=@style.TextFieldVariant::Plain,
                theme=composer_theme(),
                width=ui_conversation_width.val - 56.0,
                line_height=21.0,
                on_submit=Some(Msg::Send),
              ),
              top=8.0,
              right=12.0,
              bottom=8.0,
              left=12.0,
            ),
            width=ui_conversation_width.val - 32.0,
            height=82.0,
            background=ui_surface(),
            corner_radius=6.0,
            border=Some(edge(ui_line(), 1.0)),
            padding=0.0,
          ),
          @views.row(
            [
              wd_text(
                if model.toast == "" {
                  "MoNexus 演示数据 · 未连接主机"
                } else {
                  model.toast
                },
                10.0,
                400,
                ui_dim(),
              ),
              @views.spacer(weight=1.0),
              wd_send_button(model.draft.trim() != ""),
            ],
            spacing=8.0,
            align=@style.CrossAlign::Center,
          ).frame(width=ui_conversation_width.val - 32.0, height=30.0),
        ],
        spacing=7.0,
        align=@style.CrossAlign::Center,
      ),
      top=10.0,
      right=16.0,
      bottom=8.0,
      left=16.0,
    ),
    width=ui_conversation_width.val,
    height=ui_composer_height,
    background=ui_header_bg(),
    padding=0.0,
  )
}

///|
fn empty_conversation(model : Model) -> @moui.View[Msg] {
  let _ = model
  @views.center(
    @views.column(
      [
        wd_icon("message-circle", 36.0, ui_dim()),
        wd_text("选择一个对话", 13.0, 400, ui_dim()),
      ],
      spacing=10.0,
      align=@style.CrossAlign::Center,
    ),
    width=ui_conversation_width.val,
    height=ui_window_height.val,
    background=ui_main_bg(),
  )
}
