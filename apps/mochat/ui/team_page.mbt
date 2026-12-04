///|
/// Team reuses the chat list and transcript, but keeps only group chats and
/// always opens the plan/detail column for the active group.

///|
fn team_page(model : Model) -> @moui.View[Msg] {
  let chats = visible_chats(model)
  let active = match selected_chat(model) {
    Some(chat) =>
      if chat.kind == ChatKind::Group {
        Some(chat)
      } else if chats.is_empty() {
        None
      } else {
        Some(chats[0])
      }
    None => if chats.is_empty() { None } else { Some(chats[0]) }
  }
  let conversation = match active {
    Some(chat) => conversation_panel(model, chat)
    None => empty_conversation(model)
  }
  let active_id = match active {
    Some(chat) => chat.id
    None => ""
  }
  let columns : Array[@moui.View[Msg]] = [
    chat_list(model, chats, active_id),
    vline(ui_window_height.val),
    conversation,
  ]
  let show_detail = match active {
    Some(chat) => ui_detail_visible.val && chat.kind == ChatKind::Group
    None => false
  }
  if show_detail {
    columns.push(vline(ui_window_height.val))
    match active {
      Some(chat) => columns.push(chat_detail_panel_for(model, chat))
      None => ()
    }
  }
  @views.container(
    @views.row(columns, spacing=0.0, align=@style.CrossAlign::Start),
    width=ui_window_width.val - ui_rail_width,
    height=ui_window_height.val,
    background=ui_main_bg(),
    padding=0.0,
  )
}
