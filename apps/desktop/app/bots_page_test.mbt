///|
test "Bot directory creates a Bot and merges it into the projection" {
  let model = update(Model::new(), SelectManageTab(ManageBots))
  assert_true(model.page == Manage)
  assert_true(model.manage_tab == ManageBots)
  let (named, _) = update_full(model, BotDraftName("Research"))
  let (filled, _) = update_full(named, BotDraftHome("/tmp/research"))
  let (submitting, commands) = update_full(filled, BotDraftSubmit)
  assert_true(submitting.bot_draft.busy)
  assert_eq(commands.length(), 1)
  match commands[0] {
    BotCreate(record) => {
      assert_eq(record.name, "Research")
      assert_eq(record.home, "/tmp/research")
      assert_eq(record.org_id, @contracts.ORG_LOCAL)
      assert_true(record.id.has_prefix("bot_"))
      let (created, next) = update_full(submitting, BotCreated(record))
      assert_true(created.bots_loaded)
      assert_eq(created.bots.length(), 1)
      assert_eq(created.selected_bot, record.id)
      assert_eq(next.length(), 1)
      assert_true(created.bot_draft.name == "")
    }
    _ => fail("expected bot.create")
  }
}

///|
test "an empty Bot name stays in the directory with a visible message" {
  let model = update(Model::new(), SelectManageTab(ManageBots))
  let (rejected, commands) = update_full(model, BotDraftSubmit)
  assert_eq(commands.length(), 0)
  assert_true(rejected.bot_draft.message != "")
}

///|
test "bot.create failures are surfaced on the Bot draft" {
  let model = update(Model::new(), SelectManageTab(ManageBots))
  let (failed, _) = update_full(
    model,
    BotCreateError("bot.create: host refused"),
  )
  assert_true(failed.bot_draft.message.contains("host refused"))
  assert_true(failed.bot_draft.busy == false)
}
