///|
/// The 300pt chat detail column: profile, shared projects, agents, members,
/// plan progress, files, tasks and the profile action.

///|
fn chat_detail_panel(model : Model) -> @moui.View[Msg] {
  match selected_chat(model) {
    Some(chat) => chat_detail_panel_for(model, chat)
    None =>
      @views.padding_edges(
        wd_text("未选择对话", 12.0, 400, ui_dim()),
        top=24.0,
        left=14.0,
      )
  }
}

///|
fn chat_detail_panel_for(model : Model, chat : Chat) -> @moui.View[Msg] {
  let body = chat_detail_body(model, chat)
  @views.container(
    @views.column(
      [
        chat_detail_header(),
        hline(ui_detail_width),
        @views.scroll_view(
          body,
          width=ui_detail_width,
          height=(ui_window_height.val - ui_header_height - 1.0).max(200.0),
          shows_indicator=false,
        ),
      ],
      spacing=0.0,
      align=@style.CrossAlign::Start,
    ),
    width=ui_detail_width,
    height=ui_window_height.val,
    background=ui_detail_bg(),
    padding=0.0,
  )
}

///|
fn chat_detail_header() -> @moui.View[Msg] {
  @views.container(
    @views.padding_edges(
      wd_fill_width(
        (ui_detail_width - 22.0).max(0.0),
        @views.row(
          [
            @views.expanded(wd_text("聊天信息", 14.0, 600, ui_text())),
            wd_icon_button("x", Msg::CloseDetail, false, 28.0),
          ],
          spacing=6.0,
          align=@style.CrossAlign::Center,
        ),
      ),
      top=0.0,
      right=8.0,
      bottom=0.0,
      left=14.0,
    ),
    width=ui_detail_width,
    height=ui_header_height,
    background=ui_detail_bg(),
    padding=0.0,
  )
}

///|
fn chat_detail_body(model : Model, chat : Chat) -> @moui.View[Msg] {
  let blocks : Array[@moui.View[Msg]] = []
  blocks.push(detail_profile_card(model, chat))
  blocks.push(detail_action_row(model, chat))
  if chat.kind == ChatKind::Direct {
    blocks.push(
      detail_card(
        "共同项目",
        project_detail_rows(model, chat_projects(model, chat)),
      ),
    )
    match chat_bot(model, chat) {
      Some(bot) =>
        blocks.push(detail_card("Agents", agent_detail_rows(bot.agents)))
      None => ()
    }
  } else {
    blocks.push(detail_card("成员", member_detail_rows(model, chat)))
    blocks.push(detail_card("计划进度", plan_detail_rows(model, chat)))
  }
  blocks.push(
    detail_card("共享文件", file_detail_rows(files_for_chat(chat))),
  )
  blocks.push(
    detail_card("相关任务", task_detail_rows(tasks_for_chat(model, chat))),
  )
  @views.padding_edges(
    @views.column(blocks, spacing=8.0, align=@style.CrossAlign::Start),
    top=12.0,
    right=12.0,
    bottom=16.0,
    left=12.0,
  )
}

///|
fn detail_profile_card(model : Model, chat : Chat) -> @moui.View[Msg] {
  let avatar = if chat.kind == ChatKind::Group {
    wd_group_avatar(model, chat, 56.0)
  } else {
    wd_avatar(chat.title, chat.avatar_tone, 56.0)
  }
  @views.container(
    @views.padding_edges(
      @views.column(
        [
          avatar,
          @views.padding_edges(
            @views.column(
              [
                wd_text_ellipsis(chat.title, 14.0, 600, ui_text()),
                wd_text_ellipsis(
                  chat_status(model, chat),
                  10.5,
                  400,
                  ui_muted(),
                ),
              ],
              spacing=4.0,
              align=@style.CrossAlign::Center,
            ),
            top=9.0,
          ),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Center,
      ),
      top=18.0,
      right=14.0,
      bottom=16.0,
      left=14.0,
    ),
    width=ui_detail_width - 24.0,
    background=ui_surface(),
    corner_radius=10.0,
    padding=0.0,
  ).shadow(ui_card_shadow())
}

///|
fn detail_card(
  title : String,
  rows : Array[@moui.View[Msg]],
) -> @moui.View[Msg] {
  let width = ui_detail_width - 24.0
  let content : Array[@moui.View[Msg]] = []
  for index, row in rows {
    if index > 0 {
      content.push(hline(width))
    }
    content.push(row)
  }
  if rows.is_empty() {
    content.push(
      @views.padding_edges(
        wd_text("暂无", 11.0, 400, ui_dim()),
        top=4.0,
        right=12.0,
        bottom=10.0,
        left=12.0,
      ),
    )
  }
  @views.container(
    wd_fill_width(
      width,
      @views.column(
        [
          card_heading(title),
          @views.column(content, spacing=0.0, align=@style.CrossAlign::Stretch),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Stretch,
      ),
    ),
    width~,
    background=ui_surface(),
    corner_radius=10.0,
    padding=0.0,
  ).shadow(ui_card_shadow())
}

///|
fn project_detail_rows(
  model : Model,
  projects : Array[Project],
) -> Array[@moui.View[Msg]] {
  let rows : Array[@moui.View[Msg]] = []
  let _ = model
  for project in projects {
    rows.push(
      @views.padding_edges(
        @views.row(
          [
            @views.container(
              wd_icon("folder", 13.0, ui_accent()),
              width=26.0,
              height=26.0,
              background=ui_chip_bg(),
              corner_radius=4.0,
              padding=0.0,
            ),
            @views.padding_edges(
              @views.column(
                [
                  wd_text_ellipsis(project.name, 11.5, 500, ui_text()),
                  wd_text_ellipsis(project.repo, 9.5, 400, ui_dim()),
                ],
                spacing=2.0,
                align=@style.CrossAlign::Start,
              ),
              left=8.0,
            ),
            @views.spacer(weight=1.0),
            wd_text(project.progress.to_string() + "%", 10.0, 500, ui_accent()),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
        top=5.0,
        right=12.0,
        bottom=5.0,
        left=12.0,
      ),
    )
  }
  rows
}

///|
fn agent_detail_rows(agents : Array[AgentInfo]) -> Array[@moui.View[Msg]] {
  let rows : Array[@moui.View[Msg]] = []
  for agent in agents {
    rows.push(
      @views.padding_edges(
        @views.row(
          [
            wd_avatar(agent.name, 0, 26.0),
            @views.padding_edges(
              @views.column(
                [
                  wd_text_ellipsis(agent.name, 11.5, 500, ui_text()),
                  wd_text_ellipsis(agent.role, 9.5, 400, ui_dim()),
                ],
                spacing=2.0,
                align=@style.CrossAlign::Start,
              ),
              left=8.0,
            ),
            @views.spacer(weight=1.0),
            wd_status_dot(state_color(agent.state), 7.0),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
        top=5.0,
        right=12.0,
        bottom=5.0,
        left=12.0,
      ),
    )
  }
  rows
}

///|
fn member_detail_rows(model : Model, chat : Chat) -> Array[@moui.View[Msg]] {
  let rows : Array[@moui.View[Msg]] = []
  for member_id in chat.members {
    match find_bot(model, member_id) {
      Some(bot) =>
        rows.push(
          @views.padding_edges(
            @views.row(
              [
                wd_avatar(bot.name, bot.avatar_tone, 26.0),
                @views.padding_edges(
                  @views.column(
                    [
                      wd_text_ellipsis(bot.name, 11.5, 500, ui_text()),
                      wd_text_ellipsis(bot.role, 9.5, 400, ui_dim()),
                    ],
                    spacing=2.0,
                    align=@style.CrossAlign::Start,
                  ),
                  left=8.0,
                ),
                @views.spacer(weight=1.0),
                wd_state_chip(bot.state),
              ],
              spacing=0.0,
              align=@style.CrossAlign::Center,
            ),
            top=5.0,
            right=12.0,
            bottom=5.0,
            left=12.0,
          ),
        )
      None => ()
    }
  }
  rows
}

///|
fn plan_detail_rows(model : Model, chat : Chat) -> Array[@moui.View[Msg]] {
  let _ = chat
  let done = tasks_done(model)
  let total = model.tasks.length()
  let percent = if total == 0 { 0 } else { done * 100 / total }
  [
    @views.padding_edges(
      @views.column(
        [
          @views.row(
            [
              wd_text("本周计划", 11.5, 500, ui_text()),
              @views.spacer(weight=1.0),
              wd_text(
                done.to_string() + "/" + total.to_string(),
                10.0,
                400,
                ui_dim(),
              ),
            ],
            spacing=6.0,
            align=@style.CrossAlign::Center,
          ),
          @views.padding_edges(
            wd_progress_bar(percent, ui_detail_width - 48.0),
            top=7.0,
          ),
        ],
        spacing=0.0,
        align=@style.CrossAlign::Start,
      ),
      top=6.0,
      right=12.0,
      bottom=10.0,
      left=12.0,
    ),
  ]
}

///|
fn tasks_done(model : Model) -> Int32 {
  let mut done = 0
  for task in model.tasks {
    if task.state == "done" || task.state == "verified" {
      done = done + 1
    }
  }
  done
}

///|
fn file_detail_rows(files : Array[Message]) -> Array[@moui.View[Msg]] {
  let rows : Array[@moui.View[Msg]] = []
  for message in files {
    rows.push(
      @views.padding_edges(
        @views.row(
          [
            @views.container(
              wd_icon("file-text", 12.0, ui_muted()),
              width=24.0,
              height=24.0,
              background=ui_chip_bg(),
              corner_radius=4.0,
              padding=0.0,
            ),
            @views.padding_edges(
              @views.column(
                [
                  wd_text_ellipsis(message.file_name, 11.0, 500, ui_text()),
                  wd_text_ellipsis(message.file_meta, 9.5, 400, ui_dim()),
                ],
                spacing=2.0,
                align=@style.CrossAlign::Start,
              ),
              left=8.0,
            ),
            @views.spacer(weight=1.0),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Center,
        ),
        top=5.0,
        right=12.0,
        bottom=5.0,
        left=12.0,
      ),
    )
  }
  rows
}

///|
fn task_detail_rows(tasks : Array[TaskRow]) -> Array[@moui.View[Msg]] {
  let rows : Array[@moui.View[Msg]] = []
  for task in tasks {
    rows.push(
      @views.padding_edges(
        @views.column(
          [
            @views.row(
              [
                wd_status_dot(state_color(task.state), 6.0),
                @views.padding_edges(
                  wd_text_ellipsis(task.title, 11.0, 500, ui_text()),
                  left=7.0,
                ),
                @views.spacer(weight=1.0),
              ],
              spacing=0.0,
              align=@style.CrossAlign::Center,
            ),
            @views.padding_edges(
              @views.row(
                [
                  wd_text(state_label(task.state), 9.5, 400, ui_dim()),
                  @views.spacer(weight=1.0),
                  wd_text(task.owner, 9.5, 400, ui_dim()),
                ],
                spacing=6.0,
                align=@style.CrossAlign::Center,
              ),
              top=4.0,
              left=13.0,
            ),
          ],
          spacing=0.0,
          align=@style.CrossAlign::Start,
        ),
        top=6.0,
        right=12.0,
        bottom=6.0,
        left=12.0,
      ),
    )
  }
  rows
}

///|
fn detail_action_row(model : Model, chat : Chat) -> @moui.View[Msg] {
  let action = if chat.kind == ChatKind::Group {
    wd_primary_button("查看协作组", Msg::SelectPage(Page::Team))
  } else {
    match chat_bot(model, chat) {
      Some(bot) =>
        wd_primary_button("查看完整资料", Msg::OpenBotProfile(bot.id))
      None =>
        wd_primary_button("打开通讯录", Msg::SelectPage(Page::Contacts))
    }
  }
  @views.padding_edges(action, top=2.0, left=4.0, bottom=2.0, right=12.0)
}

///|
fn chat_projects(model : Model, chat : Chat) -> Array[Project] {
  let seen : Array[String] = []
  let projects : Array[Project] = []
  let bot_ids = if chat.kind == ChatKind::Group {
    chat.members
  } else {
    [chat.bot_id]
  }
  for bot_id in bot_ids {
    match find_bot(model, bot_id) {
      Some(bot) =>
        for project_id in bot.projects {
          let mut known = false
          for seen_id in seen {
            if seen_id == project_id {
              known = true
            }
          }
          if !known {
            seen.push(project_id)
            match find_project(model, project_id) {
              Some(project) => projects.push(project)
              None => ()
            }
          }
        }
      None => ()
    }
  }
  projects
}

///|
fn files_for_chat(chat : Chat) -> Array[Message] {
  let files : Array[Message] = []
  for message in chat.messages {
    if message.kind == MessageKind::File {
      files.push(message)
    }
  }
  files
}

///|
fn tasks_for_chat(model : Model, chat : Chat) -> Array[TaskRow] {
  let tasks : Array[TaskRow] = []
  if chat.kind == ChatKind::Group {
    for task in model.tasks {
      tasks.push(task)
    }
  } else {
    match chat_bot(model, chat) {
      Some(bot) =>
        for task in model.tasks {
          if task.owner == bot.name {
            tasks.push(task)
          }
        }
      None => ()
    }
  }
  tasks
}
