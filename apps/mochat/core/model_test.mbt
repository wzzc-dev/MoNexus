///|
test "demo model seeds the WeChat shell" {
  let model = demo_model()
  assert_eq(model.chats.length(), 5)
  assert_eq(model.bots.length(), 4)
  assert_eq(model.projects.length(), 3)
  assert_eq(model.tasks.length(), 5)
  assert_eq(model.machines.length(), 3)
  assert_eq(model.selected_chat, "cht_assistant")
  assert_true(selected_chat(model) is Some(_))
  assert_eq(unread_total(model), 4)
}

///|
test "send appends an owner message and clears the draft" {
  let model = { ..demo_model(), draft: "  今晚复核 Gate 0B  ", }
  let next = update(model, Send)
  assert_eq(next.draft, "")
  let chat = match selected_chat(next) {
    Some(chat) => chat
    None => fail("expected the selected chat")
  }
  assert_eq(chat.messages.length(), 8)
  let last = chat.messages[7]
  assert_true(last.from == Owner)
  assert_eq(last.text, "今晚复核 Gate 0B")
  assert_eq(chat.last_message, "今晚复核 Gate 0B")
  assert_eq(next.toast, "已发送")
}

///|
test "send ignores an empty draft" {
  let model = demo_model()
  let next = update(model, Send)
  assert_eq(next.draft, "")
  assert_eq(next.toast, "")
  assert_eq(chat_messages_of(next, model.selected_chat).length(), 7)
}

///|
test "team page switches a direct selection to the group chat" {
  let model = demo_model()
  let next = update(model, SelectPage(Team))
  assert_true(next.page == Team)
  assert_eq(next.selected_chat, "cht_team")
  let chats = visible_chats(next)
  assert_eq(chats.length(), 1)
  assert_true(chats[0].kind == Group)
}

///|
test "chat search filters by title, subtitle and last message" {
  let model = { ..demo_model(), search: "代码", }
  let chats = visible_chats(model)
  assert_eq(chats.length(), 1)
  assert_eq(chats[0].id, "cht_coder")
  let team = { ..demo_model(), page: Team, search: "Team", }
  assert_eq(visible_chats(team).length(), 1)
}

///|
test "contact search is case-insensitive" {
  let model = { ..demo_model(), contact_search: "COD", }
  let bots = filtered_bots(model)
  assert_eq(bots.length(), 1)
  assert_eq(bots[0].name, "代码官")
  let empty = { ..demo_model(), contact_search: "nobody", }
  assert_eq(filtered_bots(empty).length(), 0)
}

///|
test "task filter and search operate on the existing task rows" {
  let done = { ..demo_model(), task_filter: Done, }
  let done_tasks = visible_tasks(done)
  assert_eq(done_tasks.length(), 1)
  assert_eq(done_tasks[0].id, "T-132")
  let active = { ..demo_model(), task_filter: Active, }
  assert_eq(visible_tasks(active).length(), 4)
  let searched = { ..demo_model(), task_search: "代码", }
  let matches = visible_tasks(searched)
  assert_eq(matches.length(), 1)
  assert_eq(matches[0].id, "T-121")
  let no_match = { ..demo_model(), task_search: "nobody", }
  assert_eq(visible_tasks(no_match).length(), 0)
}

///|
test "task sorting orders by due date or priority" {
  let by_due = visible_tasks(demo_model())
  assert_eq(by_due[0].due, "今天")
  assert_eq(by_due[by_due.length() - 1].due, "周五")
  let by_priority = { ..demo_model(), task_sort: Priority, }
  let tasks = visible_tasks(by_priority)
  assert_eq(tasks[0].priority, "high")
  assert_eq(tasks[tasks.length() - 1].priority, "low")
}

///|
test "task filter cycles through all active and done" {
  let model = demo_model()
  let active = update(model, CycleTaskFilter)
  assert_true(active.task_filter == Active)
  let done = update(active, CycleTaskFilter)
  assert_true(done.task_filter == Done)
  assert_true(update(done, CycleTaskFilter).task_filter == All)
}

///|
test "mark all read clears chat and inbox unread state" {
  let model = demo_model()
  assert_true(unread_total(model) > 0)
  assert_eq(inbox_unread_total(model), 2)
  let read = update(model, MarkAllRead)
  assert_eq(unread_total(read), 0)
  assert_eq(inbox_unread_total(read), 0)
  for item in read.inbox {
    assert_false(item.unread)
  }
}

///|
test "theme toggles and explicit theme selection" {
  let model = demo_model()
  assert_true(model.theme == Light)
  assert_true(update(model, ToggleTheme).theme == Dark)
  assert_true(update(update(model, ToggleTheme), ToggleTheme).theme == Light)
  assert_true(update(model, SetTheme(Dark)).theme == Dark)
}

///|
test "opening a bot without a chat creates one" {
  let model = { ..demo_model(), chats: [], }
  let next = update(model, OpenChatWithBot("bot_coder"))
  assert_eq(next.chats.length(), 1)
  assert_eq(next.chats[0].bot_id, "bot_coder")
  assert_true(next.page == Chats)
  assert_eq(next.selected_chat, "cht_bot_coder")
}
