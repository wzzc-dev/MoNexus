///|
/// Primary destinations. Chats is the opening surface; Contacts, Team,
/// Discover and Me follow WeChat's information architecture rather than the
/// old MoNexus islands.
#derive(Eq)
pub(all) enum Page {
  Chats
  Contacts
  Team
  Discover
  Me
}

///|
pub fn Page::label(self : Page) -> String {
  match self {
    Chats => "聊天"
    Contacts => "通讯录"
    Team => "协作组"
    Discover => "发现"
    Me => "我"
  }
}

///|
pub fn Page::icon(self : Page) -> String {
  match self {
    Chats => "message-circle"
    Contacts => "users"
    Team => "columns-3"
    Discover => "compass"
    Me => "user"
  }
}

///|
#derive(Eq)
pub(all) enum ThemeMode {
  Light
  Dark
}

///|
pub fn ThemeMode::label(self : ThemeMode) -> String {
  match self {
    Light => "浅色"
    Dark => "深色"
  }
}

///|
#derive(Eq)
pub(all) enum ChatKind {
  Direct
  Group
}

///|
#derive(Eq)
pub(all) enum MessageFrom {
  Owner
  Bot
  System
}

///|
#derive(Eq)
pub(all) enum MessageKind {
  Plain
  File
  Task
}

///|
pub(all) struct Message {
  id : String
  from : MessageFrom
  sender : String
  text : String
  time : String
  kind : MessageKind
  file_name : String
  file_meta : String
}

///|
pub(all) struct AgentInfo {
  id : String
  name : String
  role : String
  state : String
}

///|
pub(all) struct Bot {
  id : String
  name : String
  handle : String
  role : String
  signature : String
  state : String
  avatar_tone : Int32
  projects : Array[String]
  agents : Array[AgentInfo]
  last_active : String
}

///|
pub(all) struct Chat {
  id : String
  bot_id : String
  title : String
  subtitle : String
  kind : ChatKind
  unread : Int32
  pinned : Bool
  last_message : String
  last_time : String
  messages : Array[Message]
  members : Array[String]
  avatar_tone : Int32
}

///|
pub(all) struct Project {
  id : String
  name : String
  description : String
  repo : String
  state : String
  progress : Int32
}

///|
pub(all) struct TaskRow {
  id : String
  title : String
  state : String
  owner : String
  priority : String
  due : String
}

///|
pub(all) struct InboxRow {
  id : String
  title : String
  source : String
  time : String
  unread : Bool
}

///|
pub(all) struct MachineRow {
  id : String
  name : String
  platform : String
  state : String
  detail : String
}

///|
#derive(Eq)
pub(all) enum DiscoverTab {
  Overview
  Tasks
  Inbox
  Machines
}

///|
pub fn DiscoverTab::label(self : DiscoverTab) -> String {
  match self {
    Overview => "工作台"
    Tasks => "任务"
    Inbox => "收件箱"
    Machines => "机器"
  }
}

///|
#derive(Eq)
pub(all) enum TaskFilter {
  All
  Active
  Done
}

///|
pub fn TaskFilter::label(self : TaskFilter) -> String {
  match self {
    All => "全部任务"
    Active => "进行中"
    Done => "已完成"
  }
}

///|
#derive(Eq)
pub(all) enum TaskSort {
  Due
  Priority
}

///|
pub fn TaskSort::label(self : TaskSort) -> String {
  match self {
    Due => "按截止时间"
    Priority => "按优先级"
  }
}

///|
pub(all) struct Model {
  page : Page
  theme : ThemeMode
  chats : Array[Chat]
  bots : Array[Bot]
  projects : Array[Project]
  tasks : Array[TaskRow]
  task_search : String
  task_filter : TaskFilter
  task_sort : TaskSort
  task_search_open : Bool
  task_menu_open : Bool
  inbox : Array[InboxRow]
  machines : Array[MachineRow]
  selected_chat : String
  selected_bot : String
  search : String
  contact_search : String
  draft : String
  detail_open : Bool
  hovered_row : String
  discover_tab : DiscoverTab
  toast : String
  host_online : Bool
  scroll_offset : Double
  scroll_request_id : Int32
}

///|
pub fn Model::new() -> Model {
  let model = demo_model()
  match @env.get_env_var("MOCHAT_SCENE") {
    Some(scene) => apply_scene(model, scene)
    None => model
  }
}

///|
fn apply_scene(model : Model, scene : String) -> Model {
  let theme = if scene.has_prefix("dark-") { Dark } else { model.theme }
  let dark = scene.has_prefix("dark-")
  let tab = if dark {
    match scene {
      "dark-discover" => Overview
      "dark-tasks" => Tasks
      "dark-inbox" => Inbox
      "dark-machines" => Machines
      _ => model.discover_tab
    }
  } else {
    match scene {
      "discover" => Overview
      "tasks" => Tasks
      "inbox" => Inbox
      "machines" => Machines
      _ => model.discover_tab
    }
  }
  let page = match scene {
    "contacts" | "dark-contacts" => Contacts
    "team" | "dark-team" => Team
    "discover" | "dark-discover" | "tasks" | "dark-tasks" => Discover
    "inbox" | "dark-inbox" => Discover
    "machines" | "dark-machines" => Discover
    "me" | "dark-me" | "settings" | "dark-settings" => Me
    _ => Chats
  }
  {
    ..model,
    page,
    theme,
    discover_tab: tab,
    detail_open: if page == Chats {
      model.detail_open
    } else {
      true
    },
  }
}

///|
pub fn find_chat(model : Model, id : String) -> Chat? {
  for chat in model.chats {
    if chat.id == id {
      return Some(chat)
    }
  }
  None
}

///|
pub fn find_bot(model : Model, id : String) -> Bot? {
  for bot in model.bots {
    if bot.id == id {
      return Some(bot)
    }
  }
  None
}

///|
pub fn find_project(model : Model, id : String) -> Project? {
  for project in model.projects {
    if project.id == id {
      return Some(project)
    }
  }
  None
}

///|
pub fn selected_chat(model : Model) -> Chat? {
  find_chat(model, model.selected_chat)
}

///|
pub fn selected_bot(model : Model) -> Bot? {
  find_bot(model, model.selected_bot)
}

///|
pub fn chat_bot(model : Model, chat : Chat) -> Bot? {
  if chat.kind == Group && !chat.members.is_empty() {
    find_bot(model, chat.members[0])
  } else {
    find_bot(model, chat.bot_id)
  }
}

///|
fn chat_matches(chat : Chat, query : String) -> Bool {
  let q = query.trim().to_lower()
  if q == "" {
    return true
  }
  chat.title.to_lower().contains(q) ||
  chat.subtitle.to_lower().contains(q) ||
  chat.last_message.to_lower().contains(q)
}

///|
pub fn visible_chats(model : Model) -> Array[Chat] {
  let chats : Array[Chat] = []
  for chat in model.chats {
    let page_matches = match model.page {
      Team => chat.kind == Group
      Chats => true
      _ => chat.kind == Group
    }
    if page_matches && chat_matches(chat, model.search) {
      chats.push(chat)
    }
  }
  chats
}

///|
fn task_matches(task : TaskRow, query : String) -> Bool {
  let q = query.trim().to_lower()
  if q == "" {
    return true
  }
  task.title.to_lower().contains(q) ||
  task.id.to_lower().contains(q) ||
  task.owner.to_lower().contains(q)
}

///|
fn task_due_rank(due : String) -> Int32 {
  match due {
    "今天" => 0
    "明天" => 1
    "周五" => 2
    _ => 3
  }
}

///|
fn task_priority_rank(priority : String) -> Int32 {
  match priority {
    "high" => 0
    "medium" => 1
    _ => 2
  }
}

///|
pub fn visible_tasks(model : Model) -> Array[TaskRow] {
  let tasks : Array[TaskRow] = []
  for task in model.tasks {
    let state_matches = match model.task_filter {
      All => true
      Active => task.state != "done"
      Done => task.state == "done"
    }
    if state_matches && task_matches(task, model.task_search) {
      tasks.push(task)
    }
  }
  match model.task_sort {
    Due =>
      tasks.sort_by(fn(left : TaskRow, right : TaskRow) -> Int32 {
        let by_due = task_due_rank(left.due) - task_due_rank(right.due)
        if by_due != 0 {
          by_due
        } else {
          task_priority_rank(left.priority) - task_priority_rank(right.priority)
        }
      })
    Priority =>
      tasks.sort_by(fn(left : TaskRow, right : TaskRow) -> Int32 {
        let by_priority = task_priority_rank(left.priority) -
          task_priority_rank(right.priority)
        if by_priority != 0 {
          by_priority
        } else {
          task_due_rank(left.due) - task_due_rank(right.due)
        }
      })
  }
  tasks
}

///|
pub fn filtered_bots(model : Model) -> Array[Bot] {
  let bots : Array[Bot] = []
  let q = model.contact_search.trim().to_lower()
  for bot in model.bots {
    if q == "" ||
      bot.name.to_lower().contains(q) ||
      bot.role.to_lower().contains(q) ||
      bot.handle.to_lower().contains(q) {
      bots.push(bot)
    }
  }
  bots
}

///|
pub fn unread_total(model : Model) -> Int32 {
  let mut count = 0
  for chat in model.chats {
    count = count + chat.unread
  }
  count
}

///|
pub fn team_unread_total(model : Model) -> Int32 {
  let mut count = 0
  for chat in model.chats {
    if chat.kind == Group {
      count = count + chat.unread
    }
  }
  count
}

///|
pub fn inbox_unread_total(model : Model) -> Int32 {
  let mut count = 0
  for item in model.inbox {
    if item.unread {
      count = count + 1
    }
  }
  count
}

///|
pub fn state_label(state : String) -> String {
  match state {
    "online" | "active" | "idle" => "在线"
    "working" | "running" => "工作中"
    "waiting" => "等待中"
    "offline" | "lost" => "离线"
    "done" | "verified" => "已完成"
    "blocked" | "failed" => "受阻"
    _ => state
  }
}

///|
pub fn chat_status(model : Model, chat : Chat) -> String {
  match chat.kind {
    Group => "协作组 · " + chat.members.length().to_string() + " 位成员"
    Direct =>
      match find_bot(model, chat.bot_id) {
        Some(bot) => state_label(bot.state) + " · " + chat.subtitle
        None => chat.subtitle
      }
  }
}

///|
pub fn bot_chat(model : Model, bot_id : String) -> Chat? {
  for chat in model.chats {
    if chat.kind == Direct && chat.bot_id == bot_id {
      return Some(chat)
    }
  }
  None
}

///|
pub fn chat_messages_of(model : Model, id : String) -> Array[Message] {
  match find_chat(model, id) {
    Some(chat) => chat.messages
    None => []
  }
}
