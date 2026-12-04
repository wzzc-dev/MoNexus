///|
pub(all) enum Msg {
  SelectPage(Page)
  SelectChat(String)
  SelectBot(String)
  OpenBotProfile(String)
  OpenChatWithBot(String)
  SearchChanged(String)
  ContactSearchChanged(String)
  DraftChanged(String)
  Send
  ToggleDetail
  CloseDetail
  CallVoice
  CallVideo
  ToggleTheme
  SetTheme(ThemeMode)
  HoverRow(String, Bool)
  SelectDiscover(DiscoverTab)
  ClearSearch
  MarkAllRead
  ChatScrolled(Double)
  ClearToast
}

///|
fn trim_text(value : String) -> String {
  value.trim().to_owned()
}

///|
pub fn update(model : Model, msg : Msg) -> Model {
  match msg {
    SelectPage(page) => {
      let current_is_direct = match selected_chat(model) {
        Some(chat) => chat.kind == Direct
        None => true
      }
      let next_selected = if page == Team && current_is_direct {
        "cht_team"
      } else {
        model.selected_chat
      }
      {
        ..model,
        page,
        selected_chat: next_selected,
        search: "",
        detail_open: if page == Chats {
          model.detail_open
        } else {
          true
        },
        toast: "",
      }
    }
    SelectChat(id) => {
      let chats : Array[Chat] = []
      for chat in model.chats {
        if chat.id == id {
          chats.push({ ..chat, unread: 0, })
        } else {
          chats.push(chat)
        }
      }
      {
        ..model,
        chats,
        selected_chat: id,
        scroll_offset: 100000.0,
        scroll_request_id: model.scroll_request_id + 1,
      }
    }
    SelectBot(id) => { ..model, selected_bot: id, toast: "", }
    OpenBotProfile(id) =>
      { ..model, selected_bot: id, page: Contacts, toast: "", }
    OpenChatWithBot(bot_id) =>
      match bot_chat(model, bot_id) {
        Some(chat) =>
          update(update(model, SelectChat(chat.id)), SelectPage(Chats))
        None => {
          let name = match find_bot(model, bot_id) {
            Some(bot) => bot.name
            None => "新对话"
          }
          let new_chat : Chat = {
            id: "cht_" + bot_id,
            bot_id,
            title: name,
            subtitle: "",
            kind: Direct,
            unread: 0,
            pinned: false,
            last_message: "开始一段新的对话",
            last_time: "刚刚",
            avatar_tone: 0,
            members: [],
            messages: [],
          }
          let model = {
            ..model,
            chats: [new_chat, ..model.chats],
            selected_chat: new_chat.id,
            page: Chats,
            toast: "已发起新对话",
          }
          model
        }
      }
    SearchChanged(value) => { ..model, search: value, page: model.page, }
    ContactSearchChanged(value) => { ..model, contact_search: value, }
    DraftChanged(value) => { ..model, draft: value, }
    Send => {
      let text = trim_text(model.draft)
      if text == "" {
        model
      } else {
        let chats : Array[Chat] = []
        for chat in model.chats {
          if chat.id == model.selected_chat {
            let message : Message = {
              id: chat.id + "-out-" + chat.messages.length().to_string(),
              from: Owner,
              sender: "王自成",
              text,
              time: "刚刚",
              kind: Plain,
              file_name: "",
              file_meta: "",
            }
            let messages = chat.messages.copy()
            messages.push(message)
            chats.push({
              ..chat,
              messages,
              last_message: text,
              last_time: "刚刚",
            })
          } else {
            chats.push(chat)
          }
        }
        {
          ..model,
          chats,
          draft: "",
          scroll_offset: 100000.0,
          scroll_request_id: model.scroll_request_id + 1,
          toast: "已发送",
        }
      }
    }
    ToggleDetail => { ..model, detail_open: !model.detail_open, }
    CloseDetail => { ..model, detail_open: false, }
    CallVoice => { ..model, toast: "语音通话尚未接入", }
    CallVideo => { ..model, toast: "视频通话尚未接入", }
    ToggleTheme =>
      { ..model, theme: if model.theme == Light { Dark } else { Light }, }
    SetTheme(mode) => { ..model, theme: mode, }
    HoverRow(id, hovered) =>
      if hovered {
        { ..model, hovered_row: id, }
      } else if model.hovered_row == id {
        { ..model, hovered_row: "", }
      } else {
        model
      }
    SelectDiscover(tab) => { ..model, discover_tab: tab, }
    ClearSearch => { ..model, search: "", contact_search: "", }
    MarkAllRead => {
      let chats : Array[Chat] = []
      for chat in model.chats {
        chats.push({ ..chat, unread: 0, })
      }
      let inbox : Array[InboxRow] = []
      for item in model.inbox {
        inbox.push({ ..item, unread: false, })
      }
      { ..model, chats, inbox, }
    }
    ChatScrolled(offset) => { ..model, scroll_offset: offset, }
    ClearToast => { ..model, toast: "", }
  }
}
