///|
fn p1_bot(
  id : String,
  name : String,
  software_allowlist : Array[String],
) -> @contracts.BotRecord {
  @contracts.BotRecord::new(
    id~,
    org_id="org_1",
    name~,
    created_at="2026-01-01T00:00:00Z",
    software_allowlist~,
  )
}

///|
fn p1_agent(
  id : String,
  bot_id : String,
  name : String,
  software : String,
  state : String,
) -> @contracts.AgentRecord {
  let binding = @contracts.RuntimeBinding::new(
    software_id=software,
    adapter_id="acp",
    launch_kind=@contracts.RUNTIME_LAUNCH_ACP,
    command="",
    args=[],
    model_profile="",
    hash="sha256:test",
  )
  @contracts.AgentRecord::new(
    id~,
    org_id="org_1",
    bot_id~,
    name~,
    runtime_binding=binding,
    created_at="2026-01-01T00:00:00Z",
    state~,
  )
}

///|
fn p1_workspace(
  id : String,
  name : String,
) -> @contracts.WorkspaceRecord {
  {
    id,
    machine_id: "",
    kind: @contracts.WORKSPACE_KIND_LOCAL,
    root: "/tmp/" + name,
    name,
    git_root: "/tmp/" + name,
    is_git: true,
    state: @contracts.WORKSPACE_STATE_AVAILABLE,
    created_at: "2026-01-01T00:00:00Z",
    updated_at: "2026-01-01T00:00:00Z",
  }
}

///|
fn p1_project(id : String, name : String) -> @contracts.ProjectRecord {
  @contracts.ProjectRecord::new(
    id~,
    name~,
    repo_url="",
    default_branch="main",
    verify=[],
    created_at="2026-01-01T00:00:00Z",
  )
}

///|
fn p1_membership(
  project_id : String,
  bot_id : String,
  state : String,
) -> @contracts.ProjectMembership {
  @contracts.ProjectMembership::new(
    project_id~,
    bot_id~,
    added_at="2026-01-01T00:00:00Z",
    access=[],
    state~,
  )
}

///|
fn p1_session(
  chat_id : String,
  agent_id : String,
  workspace_id : String,
  state : String,
  worktree_id~ : String = "",
) -> @contracts.AgentSession {
  @contracts.AgentSession::new(
    id="asn_" + chat_id,
    chat_id~,
    agent_id~,
    permission_snapshot_hash="sha256:test",
    started_at="2026-01-01T00:00:00Z",
    workspace_id~,
    state~,
    worktree_id~,
  )
}

///|
fn p1_chat_detail(
  chat_id : String,
  bot_id : String,
  title : String,
  project_id : String,
  agent_id : String,
  session_state : String,
  worktree_id~ : String = "",
) -> @contracts.ChatDetail {
  let chat = @contracts.ChatRecord::new(
    id=chat_id,
    org_id="org_1",
    title~,
    created_at="2026-01-01T00:00:00Z",
    project_id~,
  )
  let agent = p1_agent(
    agent_id,
    bot_id,
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let session = p1_session(
    chat_id,
    agent_id,
    "ws_1",
    session_state,
    worktree_id~,
  )
  @contracts.ChatDetail::new(
    chat={ ..chat, updated_at: "2026-01-02T00:00:00Z" },
    participants=[
      @contracts.ChatParticipant::new(
        chat_id=chat_id,
        bot_id~,
        added_at="2026-01-01T00:00:00Z",
      ),
    ],
    active_agent_session=Some(session),
    agent=Some(agent),
  )
}

///|
fn p1_message(
  id : String,
  chat_id : String,
  role : String,
  body : String,
) -> @contracts.ChatMessage {
  @contracts.ChatMessage::new(
    id~,
    chat_id~,
    role~,
    body_ref="",
    digest="",
    created_at="2026-01-02T00:00:00Z",
    body~,
  )
}

///|
fn p1_chat_before_agent_session(
  chat_id : String,
  bot_id : String,
  title : String,
) -> @contracts.ChatDetail {
  let chat = @contracts.ChatRecord::new(
    id=chat_id,
    org_id="org_1",
    title~,
    created_at="2026-01-01T00:00:00Z",
  )
  @contracts.ChatDetail::new(
    chat={ ..chat, updated_at: "2026-01-02T00:00:00Z" },
    participants=[
      @contracts.ChatParticipant::new(
        chat_id=chat_id,
        bot_id~,
        added_at="2026-01-01T00:00:00Z",
      ),
    ],
  )
}

///|
test "P1 bot.list and chat.list results parse into typed projections" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let bots = match @contracts.bots_from_result(
    @contracts.bots_list_result([bot]),
  ) {
    Ok(records) => records
    Err(message) => {
      fail("bot.list parse failed: " + message)
      []
    }
  }
  let chats = match @contracts.chats_from_result(
    @contracts.chats_list_result([detail]),
  ) {
    Ok(records) => records
    Err(message) => {
      fail("chat.list parse failed: " + message)
      []
    }
  }
  let model = update(
    update(Model::new(), BotsLoaded(bots)),
    ChatsLoaded(chats),
  )
  assert_true(model.bots_loaded)
  assert_true(model.chats_loaded)
  assert_eq(model.bots.length(), 1)
  assert_eq(model.chats.length(), 1)
  assert_eq(model.chats[0].title, "Plan the release")
  assert_eq(model.chats[0].agent_name, "Ada · coding")
  assert_eq(model.chats[0].agent_session_id, "asn_chat_a")
  assert_eq(model.chat_details.length(), 1)
}

///|
test "a Bot.list refresh keeps the selected Bot tab" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let (opened, _) = update_full(
    update(Model::new(), BotsLoaded([bot])),
    SelectBotTab(BotAgents),
  )
  assert_true(opened.page == BotDetail)
  assert_true(opened.bot_tab == BotAgents)
  let refreshed = update(opened, BotsLoaded([bot]))
  assert_true(refreshed.page == BotDetail)
  assert_eq(refreshed.selected_bot, "bot_a")
  assert_true(refreshed.bot_tab == BotAgents)
}

///|
test "opening a Chat loads messages and appends chat.read cursor without duplicates" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let (opened, open_commands) = update_full(model, ChatOpened(detail))
  assert_eq(opened.selected_chat, "chat_a")
  assert_true(opened.chat_messages_loaded == false)
  assert_eq(open_commands.length(), 6)
  match open_commands[0] {
    ChatMessages(chat_id, after, limit) => {
      assert_eq(chat_id, "chat_a")
      assert_eq(after, "")
      assert_eq(limit, 50)
    }
    _ => fail("expected initial chat.messages")
  }
  match open_commands[1] {
    ChatRead(chat_id, cursor) => {
      assert_eq(chat_id, "chat_a")
      assert_eq(cursor, 0L)
    }
    _ => fail("expected initial chat.read")
  }
  match open_commands[2] {
    ProjectListWorktrees(workspace_id) => assert_eq(workspace_id, "ws_1")
    _ => fail("expected worktree.list for the Chat workspace")
  }
  match open_commands[3] {
    ChatGitStatus(workspace_id, worktree_id) => {
      assert_eq(workspace_id, "ws_1")
      assert_eq(worktree_id, "")
    }
    _ => fail("expected workspace.gitStatus for the Chat root")
  }
  match open_commands[4] {
    ChatGitDiff(workspace_id, path, worktree_id) => {
      assert_eq(workspace_id, "ws_1")
      assert_eq(path, "")
      assert_eq(worktree_id, "")
    }
    _ => fail("expected workspace.gitDiff for the Chat root")
  }
  match open_commands[5] {
    BotAgentList(bot_id) => assert_eq(bot_id, "bot_a")
    _ => fail("expected bot.agent.list for the Chat's Bot")
  }
  let first = p1_message(
    "msg_1",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_USER,
    "first",
  )
  let second = p1_message(
    "msg_2",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    "second",
  )
  let (paged, page_commands) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [first], "msg_1", true),
  )
  assert_eq(paged.chat_messages.length(), 1)
  assert_eq(page_commands.length(), 1)
  match page_commands[0] {
    ChatMessages(chat_id, after, limit) => {
      assert_eq(chat_id, "chat_a")
      assert_eq(after, "msg_1")
      assert_eq(limit, 50)
    }
    _ => fail("expected paged chat.messages")
  }
  let (complete, complete_commands) = update_full(
    paged,
    ChatMessagesLoaded("chat_a", [second], "msg_2", false),
  )
  assert_eq(complete.chat_messages.length(), 2)
  assert_eq(complete.chat_messages_after, "msg_2")
  assert_false(complete.chat_messages_in_flight)
  assert_eq(complete_commands.length(), 0)
  let (deduped, _) = update_full(
    complete,
    ChatMessagesLoaded("chat_a", [first, second], "msg_2", false),
  )
  assert_eq(deduped.chat_messages.length(), 2)
  let read_one = @contracts.ChatReadResult::new(
    session_id="asn_chat_a",
    runtime_session_id="",
    cursor=7L,
    text="live ",
    state=@contracts.AGENT_SESSION_STATE_ACTIVE,
    pending_decision="dec_1",
  )
  let (live_one, live_commands) = update_full(
    deduped,
    ChatReadLoaded("chat_a", read_one),
  )
  assert_eq(live_one.chat_live_text, "live ")
  assert_eq(live_one.chat_read_cursor, 7L)
  assert_eq(live_one.chat_pending_decision, "dec_1")
  assert_eq(live_commands.length(), 1)
  match live_commands[0] {
    DecisionList(_) => ()
    _ => fail("expected decision.list for the new pending Decision")
  }
  let read_two = @contracts.ChatReadResult::new(
    session_id="asn_chat_a",
    runtime_session_id="",
    cursor=12L,
    text="tail",
    state=@contracts.AGENT_SESSION_STATE_WAITING,
  )
  let (live_two, _) = update_full(live_one, ChatReadLoaded("chat_a", read_two))
  assert_eq(live_two.chat_live_text, "live tail")
  assert_eq(live_two.chat_read_cursor, 12L)
  assert_eq(live_two.chat_session_state, @contracts.AGENT_SESSION_STATE_WAITING)
  let (live_replay, _) = update_full(
    live_two,
    ChatReadLoaded("chat_a", read_two),
  )
  assert_eq(live_replay.chat_live_text, "live tail")
  assert_eq(live_replay.chat_read_cursor, 12L)
  let (polled, poll_commands) = update_full(live_two, ChatPoll)
  assert_eq(poll_commands.length(), 2)
  assert_true(polled.chat_poll_in_flight)
  let (overlap, overlap_commands) = update_full(polled, ChatPoll)
  assert_eq(overlap_commands.length(), 0)
  assert_eq(overlap.chat_read_cursor, 12L)
  let (away, _) = update_full(live_two, SelectPage(BotDetail))
  let (_, away_commands) = update_full(away, ChatPoll)
  assert_eq(away_commands.length(), 0)
}

///|
test "reopening the active Chat keeps its transcript and scroll position" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let (opened, _) = update_full(model, ChatOpened(detail))
  let history = p1_message(
    "msg_history",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    "the previous reply",
  )
  let loaded = update(
    opened,
    ChatMessagesLoaded("chat_a", [history], "msg_history", false),
  )
  let session = match detail.active_agent_session {
    Some(record) => record
    None => fail("fixture has no AgentSession")
  }
  let sent_message = @contracts.ChatMessage::new(
    id="msg_sent",
    chat_id="chat_a",
    role=@contracts.CHAT_MESSAGE_ROLE_USER,
    body_ref="",
    body="ship it",
    digest="",
    created_at="2026-01-02T00:10:00Z",
  )
  let (sent, _) = update_full(loaded, ChatSent(sent_message, session))
  let epoch = sent.scroll_epoch
  let cursor = sent.chat_messages_after
  // A `chat.message_appended` event refreshes the projection with chat.get;
  // that must not navigate or restart the transcript.
  let (refreshed, refresh_commands) = update_full(sent, ChatOpened(detail))
  assert_eq(refreshed.scroll_epoch, epoch)
  assert_eq(refreshed.chat_messages.length(), 2)
  assert_eq(refreshed.chat_messages[1].id, "msg_sent")
  assert_eq(refreshed.chat_messages_after, cursor)
  assert_true(refreshed.chat_messages_loaded)
  assert_eq(refresh_commands.length(), 0)
}

///|
test "a late first history page merges before the optimistic send" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let (opened, _) = update_full(model, ChatOpened(detail))
  let session = match detail.active_agent_session {
    Some(record) => record
    None => fail("fixture has no AgentSession")
  }
  let sent_message = @contracts.ChatMessage::new(
    id="msg_sent",
    chat_id="chat_a",
    role=@contracts.CHAT_MESSAGE_ROLE_USER,
    body_ref="",
    body="ship it",
    digest="",
    created_at="2026-01-02T00:10:00Z",
  )
  let (sent, _) = update_full(opened, ChatSent(sent_message, session))
  let old_user = @contracts.ChatMessage::new(
    id="msg_old_user",
    chat_id="chat_a",
    role=@contracts.CHAT_MESSAGE_ROLE_USER,
    body_ref="",
    body="hello",
    digest="",
    created_at="2026-01-02T00:00:00Z",
  )
  let old_reply = @contracts.ChatMessage::new(
    id="msg_old_reply",
    chat_id="chat_a",
    role=@contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    body_ref="",
    body="hi",
    digest="",
    created_at="2026-01-02T00:01:00Z",
  )
  let (merged, _) = update_full(
    sent,
    ChatMessagesLoaded("chat_a", [old_user, old_reply], "", false),
  )
  assert_eq(merged.chat_messages.length(), 3)
  assert_eq(merged.chat_messages[0].id, "msg_old_user")
  assert_eq(merged.chat_messages[1].id, "msg_old_reply")
  assert_eq(merged.chat_messages[2].id, "msg_sent")
  // The page cursor stays on the page the host returned so pagination can
  // still fill in the gap created by the send-before-load race.
  assert_eq(merged.chat_messages_after, "msg_old_reply")
}

///|
test "an empty transcript poll keeps the page cursor" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let (opened, _) = update_full(model, ChatOpened(detail))
  let history = p1_message(
    "msg_history",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    "the previous reply",
  )
  let (loaded, _) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [history], "msg_history", false),
  )
  assert_eq(loaded.chat_messages_after, "msg_history")
  // Most 100ms polls have nothing new to commit while a reply streams. An
  // empty page must keep the cursor: rewinding it to "" made the next poll
  // reload the history from its oldest page, so "Loading more messages..."
  // flashed once per poll cycle while the answer was still being written.
  let (idle, idle_commands) = update_full(
    loaded,
    ChatMessagesLoaded("chat_a", [], "", false),
  )
  assert_eq(idle.chat_messages_after, "msg_history")
  assert_false(idle.chat_messages_in_flight)
  assert_false(idle.chat_loading_older)
  assert_eq(idle_commands.length(), 0)
  // A page with new messages still advances the cursor.
  let reply = p1_message(
    "msg_reply",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    "world",
  )
  let (advanced, _) = update_full(
    idle,
    ChatMessagesLoaded("chat_a", [reply], "msg_reply", false),
  )
  assert_eq(advanced.chat_messages_after, "msg_reply")
}

///|
test "streaming output follows the bottom until the reader scrolls away" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let (opened, _) = update_full(model, ChatOpened(detail))
  let user = p1_message(
    "msg_user",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_USER,
    "hello",
  )
  let (loaded, _) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [user], "msg_user", false),
  )
  assert_true(loaded.chat_follow_latest)
  // Pretend the transcript measured 2000pt; the viewport is about 444pt.
  chat_publish_measured_content("chat_a", 2000.0)
  let (at_end, _) = update_full(
    loaded,
    ChatScrolled(@core.Point::new(x=0.0, y=1900.0)),
  )
  assert_true(at_end.chat_follow_latest)
  let before_read = at_end.chat_scroll_request_id
  let read = @contracts.ChatReadResult::new(
    session_id="asn_chat_a",
    runtime_session_id="",
    cursor=1L,
    text="live",
    state=@contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let (streaming, _) = update_full(at_end, ChatReadLoaded("chat_a", read))
  assert_true(streaming.chat_scroll_request_id > before_read)
  let (scrolled_away, _) = update_full(
    streaming,
    ChatScrolled(@core.Point::new(x=0.0, y=0.0)),
  )
  assert_false(scrolled_away.chat_follow_latest)
  let away_request_id = scrolled_away.chat_scroll_request_id
  let (read_away, _) = update_full(
    scrolled_away,
    ChatReadLoaded("chat_a", read),
  )
  assert_eq(read_away.chat_scroll_request_id, away_request_id)
  // Sending re-attaches the viewport even if the reader had scrolled away.
  let session = match detail.active_agent_session {
    Some(record) => record
    None => fail("fixture has no AgentSession")
  }
  let sent_message = @contracts.ChatMessage::new(
    id="msg_sent",
    chat_id="chat_a",
    role=@contracts.CHAT_MESSAGE_ROLE_USER,
    body_ref="",
    body="ship it",
    digest="",
    created_at="2026-01-02T00:10:00Z",
  )
  let (sent, _) = update_full(read_away, ChatSent(sent_message, session))
  assert_true(sent.chat_follow_latest)
  assert_true(sent.chat_scroll_request_id > away_request_id)
  chat_publish_measured_content("", 0.0)
}

///|
test "Chat streams thinking, auto-collapses it, and swaps to the final message" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let opened = update(model, ChatOpened(detail))
  let user = p1_message(
    "msg_user",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_USER,
    "hello",
  )
  let (asked, _) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [user], "msg_user", false),
  )
  assert_eq(asked.chat_thinking_phase, "thinking")
  assert_true(asked.chat_thinking_open)
  let thinking_read = @contracts.ChatReadResult::new(
    session_id="asn_chat_a",
    runtime_session_id="agt_chat_a",
    cursor=5L,
    text="[thought] checking context",
    state=@contracts.AGENT_SESSION_STATE_ACTIVE,
    thinking="checking context",
  )
  let (thinking, _) = update_full(
    asked,
    ChatReadLoaded("chat_a", thinking_read),
  )
  assert_eq(thinking.chat_live_thinking, "checking context")
  assert_eq(thinking.chat_live_answer, "")
  assert_true(thinking.chat_thinking_open)
  assert_eq(chat_visible_thinking(thinking), "")
  let (first_tick, _) = update_full(thinking, ChatRevealTick)
  assert_true(chat_visible_thinking(first_tick).char_length() > 0)
  assert_true(first_tick.chat_thinking_open)
  let mut revealed = first_tick
  for _ in 0..<6 {
    revealed = update(revealed, ChatRevealTick)
  }
  assert_eq(chat_visible_thinking(revealed), "checking context")
  assert_true(revealed.chat_thinking_open)
  let answer_read = @contracts.ChatReadResult::new(
    session_id="asn_chat_a",
    runtime_session_id="agt_chat_a",
    cursor=10L,
    text=" MOCK reply",
    state=@contracts.AGENT_SESSION_STATE_ACTIVE,
    thinking="checking context",
    answer="MOCK reply",
  )
  let (answering, _) = update_full(
    revealed,
    ChatReadLoaded("chat_a", answer_read),
  )
  assert_eq(answering.chat_live_answer, "MOCK reply")
  assert_eq(answering.chat_thinking_phase, "answering")
  assert_false(answering.chat_thinking_open)
  let assistant = p1_message(
    "msg_assistant",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    "MOCK reply done",
  )
  let (complete, _) = update_full(
    answering,
    ChatMessagesLoaded("chat_a", [assistant], "msg_assistant", false),
  )
  assert_eq(complete.chat_messages.length(), 2)
  assert_eq(complete.chat_live_answer, "")
  assert_eq(complete.chat_live_thinking, "checking context")
  assert_eq(complete.chat_thinking_phase, "done")
  assert_false(complete.chat_thinking_open)
  let expanded = update(complete, ChatThinkingToggle)
  assert_true(expanded.chat_thinking_open)
}

///|
test "a committed thought batch reveals before the reasoning collapses" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let opened = update(model, ChatOpened(detail))
  let user = p1_message(
    "msg_user",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_USER,
    "hello",
  )
  let (asked, _) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [user], "msg_user", false),
  )
  // DSH commits reasoning and answer together at the end of a model step, so
  // one poll can carry both. The thought must still reveal progressively.
  let read = @contracts.ChatReadResult::new(
    session_id="asn_chat_a",
    runtime_session_id="agt_chat_a",
    cursor=5L,
    text="[thought] plan the next step MOCK reply",
    state=@contracts.AGENT_SESSION_STATE_ACTIVE,
    thinking="plan the next step",
    answer="MOCK reply",
  )
  let (batch, _) = update_full(asked, ChatReadLoaded("chat_a", read))
  assert_eq(batch.chat_thinking_phase, "answering")
  assert_eq(chat_visible_thinking(batch), "")
  assert_true(batch.chat_thinking_open)
  assert_eq(chat_visible_body(batch, "live:chat_a", "MOCK reply"), "")
  let (typing, _) = update_full(batch, ChatRevealTick)
  assert_true(chat_visible_thinking(typing).char_length() > 0)
  assert_true(typing.chat_thinking_open)
  let mut revealed = typing
  for _ in 0..<20 {
    revealed = update(revealed, ChatRevealTick)
  }
  assert_eq(chat_visible_thinking(revealed), "plan the next step")
  assert_false(revealed.chat_thinking_open)
  assert_eq(chat_visible_body(revealed, "live:chat_a", "MOCK reply"), "MOCK reply")
}

///|
test "Chat reveal types the answer and survives the projection hand-off" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let opened = update(model, ChatOpened(detail))
  let user = p1_message(
    "msg_user",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_USER,
    "hello",
  )
  let (asked, _) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [user], "msg_user", false),
  )
  let read = @contracts.ChatReadResult::new(
    session_id="asn_chat_a",
    runtime_session_id="agt_chat_a",
    cursor=5L,
    text=" MOCK reply",
    state=@contracts.AGENT_SESSION_STATE_ACTIVE,
    answer="Hello there!",
  )
  let (streaming, _) = update_full(asked, ChatReadLoaded("chat_a", read))
  assert_eq(streaming.chat_reveal_key, "live:chat_a")
  assert_eq(streaming.chat_reveal_count, 0)
  assert_eq(
    chat_visible_body(streaming, "live:chat_a", "Hello there!"),
    "",
  )
  let (typed, _) = update_full(streaming, ChatRevealTick)
  assert_eq(typed.chat_reveal_count, 2)
  assert_eq(chat_visible_body(typed, "live:chat_a", "Hello there!"), "He")
  let assistant = p1_message(
    "msg_assistant",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    "Hello there!",
  )
  let (projected, _) = update_full(
    typed,
    ChatMessagesLoaded("chat_a", [assistant], "msg_assistant", false),
  )
  assert_eq(projected.chat_reveal_key, "msg_assistant")
  assert_eq(projected.chat_reveal_count, 2)
  assert_eq(
    chat_visible_body(projected, "msg_assistant", "Hello there!"),
    "He",
  )
  let mut done = projected
  for _ in 0..<20 {
    done = update(done, ChatRevealTick)
  }
  assert_eq(
    chat_visible_body(done, "msg_assistant", "Hello there!"),
    "Hello there!",
  )
}

///|
test "opening a finished Chat shows its reply already revealed" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let opened = update(model, ChatOpened(detail))
  let user = p1_message(
    "msg_user",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_USER,
    "hello",
  )
  let assistant = p1_message(
    "msg_assistant",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    "Already finished",
  )
  let (loaded, _) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [user, assistant], "msg_assistant", false),
  )
  assert_eq(loaded.chat_reveal_key, "msg_assistant")
  assert_eq(loaded.chat_reveal_count, "Already finished".char_length())
  assert_eq(
    chat_visible_body(loaded, "msg_assistant", "Already finished"),
    "Already finished",
  )
}

///|
test "routine Chat polling does not flash the loading-more label" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let opened = update(model, ChatOpened(detail))
  let user = p1_message(
    "msg_user",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_USER,
    "hello",
  )
  let assistant = p1_message(
    "msg_assistant",
    "chat_a",
    @contracts.CHAT_MESSAGE_ROLE_ASSISTANT,
    "hi",
  )
  let (loaded, _) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [user, assistant], "msg_assistant", false),
  )
  let read = @contracts.ChatReadResult::new(
    session_id="asn_chat_a",
    runtime_session_id="agt_chat_a",
    cursor=1L,
    text="",
    state=@contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let (idle, _) = update_full(loaded, ChatReadLoaded("chat_a", read))
  let (polled, commands) = update_full(idle, ChatPoll)
  assert_true(polled.chat_messages_in_flight)
  assert_false(polled.chat_loading_older)
  assert_eq(commands.length(), 2)
}

///|
test "composer sends to the selected Chat and stops its AgentSession" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let (opened, _) = update_full(model, ChatOpened(detail))
  let (drafted, _) = update_full(opened, AgentInputDraft("  ship it  "))
  let (sent, send_commands) = update_full(drafted, ComposerSend)
  assert_eq(sent.agent.input, "")
  assert_eq(send_commands.length(), 1)
  match send_commands[0] {
    ChatSend(chat_id, text) => {
      assert_eq(chat_id, "chat_a")
      assert_eq(text, "ship it")
    }
    _ => fail("expected chat.send")
  }
  let (stopping, stop_commands) = update_full(opened, AgentStopSession)
  assert_eq(stopping.chat_session_state, "ending")
  assert_eq(stop_commands.length(), 1)
  match stop_commands[0] {
    ChatStop(chat_id, session_id) => {
      assert_eq(chat_id, "chat_a")
      assert_eq(session_id, "asn_chat_a")
    }
    _ => fail("expected chat.stop")
  }
}

///|
test "sending from an inactive chat starts the Agent and then sends the queued prompt" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ENDED,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let opened = update(model, ChatOpened(detail))
  let model = update(opened, BotAgentsLoaded("bot_a", [agent]))
  let drafted = update(model, AgentInputDraft("  ship it  "))
  let (starting, start_commands) = update_full(drafted, ComposerSend)
  assert_eq(starting.chat_session_state, @contracts.AGENT_SESSION_STATE_STARTING)
  assert_eq(starting.chat_pending_prompt, "ship it")
  assert_eq(start_commands.length(), 1)
  match start_commands[0] {
    ChatAgentSessionStart(chat_id, agent_id, workspace_id, _) => {
      assert_eq(chat_id, "chat_a")
      assert_eq(agent_id, "agent_1")
      assert_eq(workspace_id, "ws_1")
    }
    _ => fail("expected chat.agent_session.start for the inactive Chat")
  }
  let session = match detail.active_agent_session {
    Some(record) => record
    None => fail("fixture has no AgentSession")
  }
  let active = { ..session, state: @contracts.AGENT_SESSION_STATE_ACTIVE }
  let (replied, send_commands) = update_full(
    starting,
    ChatAgentSessionStarted(active),
  )
  assert_eq(replied.chat_pending_prompt, "")
  assert_eq(replied.chat_session_state, @contracts.AGENT_SESSION_STATE_ACTIVE)
  assert_eq(send_commands.length(), 5)
  match send_commands[4] {
    ChatSend(chat_id, text) => {
      assert_eq(chat_id, "chat_a")
      assert_eq(text, "ship it")
    }
    _ => fail("expected the queued chat.send after the session starts")
  }
}

///|
test "the composer Agent choice starts the session with the chosen Agent" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let first = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let second = p1_agent(
    "agent_2",
    "bot_a",
    "Ada · review",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ENDED,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let opened = update(model, ChatOpened(detail))
  let model = update(opened, BotAgentsLoaded("bot_a", [first, second]))
  let chosen = update(model, ComposerAgent("agent_2"))
  assert_eq(chosen.chat_agent_choice, "agent_2")
  let (_, start_commands) = update_full(chosen, ChatStartSession)
  assert_eq(start_commands.length(), 1)
  match start_commands[0] {
    ChatAgentSessionStart(_, agent_id, _, _) => assert_eq(agent_id, "agent_2")
    _ => fail("expected chat.agent_session.start with the chosen Agent")
  }
}

///|
test "a failed AgentSession start returns the prompt and keeps the Agent choice" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ENDED,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let opened = update(model, ChatOpened(detail))
  let model = update(opened, BotAgentsLoaded("bot_a", [agent]))
  let chosen = update(model, ComposerAgent("agent_1"))
  let drafted = update(chosen, AgentInputDraft("ship it"))
  let (starting, _) = update_full(drafted, ComposerSend)
  assert_eq(starting.chat_pending_prompt, "ship it")
  let (failed, _) = update_full(
    starting,
    ChatError(
      "chat_a",
      "chat.agent_session.start: Internal: runtime start failed: Unsupported: agent sessions currently run only on local workspaces",
    ),
  )
  assert_eq(failed.chat_pending_prompt, "")
  assert_eq(failed.agent.input, "ship it")
  assert_eq(failed.chat_agent_choice, "agent_1")
  assert_eq(failed.chat_session_state, "")
  assert_true(failed.chat_error.contains("remote machine"))
}

///|
test "a New Chat keeps the form Agent choice after it opens" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let workspace = p1_workspace("ws_1", "demo")
  let model = update(Model::new(), NewChat)
  let model = update(model, BotsLoaded([bot]))
  let model = update(model, ProjectWorkspaces([workspace]))
  let model = update(model, BotAgentsLoaded("bot_a", [agent]))
  let (submitted, _) = update_full(model, ChatCreateSubmit)
  assert_eq(submitted.chat_agent_choice, "agent_1")
  let detail = p1_chat_before_agent_session("chat_new", "bot_a", "Chat with Ada")
  let (opened, _) = update_full(submitted, ChatOpened(detail))
  assert_eq(opened.chat_agent_choice, "agent_1")
  match opened.chat_details[0].agent {
    Some(_) => fail("fixture must not bind an Agent before the session")
    None => ()
  }
}

///|
test "a New Chat send queues the typed prompt for the first session" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let workspace = p1_workspace("ws_1", "demo")
  let model = update(Model::new(), NewChat)
  let model = update(model, BotsLoaded([bot]))
  let model = update(model, ProjectWorkspaces([workspace]))
  let model = update(model, BotAgentsLoaded("bot_a", [agent]))
  let drafted = update(model, AgentInputDraft("ship it"))
  let (sent, commands) = update_full(drafted, ComposerSend)
  assert_eq(sent.chat_pending_prompt, "ship it")
  assert_eq(sent.agent.input, "")
  assert_eq(commands.length(), 1)
  match commands[0] {
    ChatCreate(_, _, _, _, _, _, _, _, _) => ()
    _ => fail("expected chat.create from the New Chat send")
  }
}

///|
test "New Chat creates from names, starts the AgentSession, and enters the real Chat" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let workspace = p1_workspace("ws_1", "demo")
  let model = update(Model::new(), NewChat)
  assert_true(model.composing_new_chat)
  assert_eq(model.selected_chat, "")
  let model = update(model, BotsLoaded([bot]))
  let model = update(model, ProjectWorkspaces([workspace]))
  let model = update(model, BotAgentsLoaded("bot_a", [agent]))
  assert_eq(model.chat_draft.bot_id, "bot_a")
  assert_eq(model.chat_draft.agent_id, "agent_1")
  assert_eq(model.chat_draft.workspace_id, "ws_1")
  let draft_harness = test_harness_for_model(model)
  assert_true(draft_harness.has_text("Create Chat"))
  assert_true(draft_harness.has_text("Ada"))
  assert_false(draft_harness.has_text("bot_a"))
  assert_false(draft_harness.has_text("agent_1"))
  assert_false(draft_harness.has_text("ws_1"))
  let (submitted, submit_commands) = update_full(model, ChatCreateSubmit)
  assert_true(submitted.chat_draft.busy)
  assert_eq(submit_commands.length(), 1)
  match submit_commands[0] {
    ChatCreate(
      bot_id,
      title,
      project_id,
      agent_id,
      workspace_id,
      org_id,
      workspace_root,
      worktree_id,
      create_worktree,
    ) => {
      assert_eq(bot_id, "bot_a")
      assert_eq(title, "Chat with Ada")
      assert_eq(project_id, "")
      assert_eq(agent_id, "agent_1")
      assert_eq(workspace_id, "ws_1")
      assert_eq(org_id, "org_1")
      assert_eq(workspace_root, "/tmp/demo")
      assert_eq(worktree_id, "")
      assert_false(create_worktree)
    }
    _ => fail("expected chat.create")
  }
  let detail = p1_chat_detail(
    "chat_new",
    "bot_a",
    "Chat with Ada",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_STARTING,
  )
  let (opened, _) = update_full(submitted, ChatOpened(detail))
  assert_true(opened.page == Workroom)
  assert_false(opened.composing_new_chat)
  assert_eq(opened.selected_chat, "chat_new")
  assert_eq(opened.selected_bot, "bot_a")
  let session = match detail.active_agent_session {
    Some(record) => record
    None => fail("fixture has no AgentSession")
  }
  let active = { ..session, state: @contracts.AGENT_SESSION_STATE_ACTIVE }
  let (started, _) = update_full(opened, ChatAgentSessionStarted(active))
  assert_eq(started.chat_session_state, @contracts.AGENT_SESSION_STATE_ACTIVE)
  assert_eq(started.selected_chat, "chat_new")
  let open_harness = test_harness_for_model(started)
  assert_true(open_harness.has_text("Chat with Ada"))
  assert_false(open_harness.has_text("chat_new"))
}

///|
test "the first AgentSession start projects the selected Agent into a new Chat" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let workspace = p1_workspace("ws_1", "demo")
  let model = update(Model::new(), NewChat)
  let model = update(model, BotsLoaded([bot]))
  let model = update(model, ProjectWorkspaces([workspace]))
  let model = update(model, BotAgentsLoaded("bot_a", [agent]))
  let (submitted, _) = update_full(model, ChatCreateSubmit)
  let detail = p1_chat_before_agent_session(
    "chat_new",
    "bot_a",
    "Chat with Ada",
  )
  let (opened, _) = update_full(submitted, ChatOpened(detail))
  assert_eq(opened.chats[0].agent_name, "")
  let session = p1_session(
    "chat_new",
    "agent_1",
    "ws_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let (started, _) = update_full(opened, ChatAgentSessionStarted(session))
  assert_eq(started.chats[0].agent_name, "Ada · coding")
  assert_eq(started.chats[0].software_id, "claude-code")
  assert_eq(started.chats[0].agent_session_id, "asn_chat_new")
  match started.chat_details[0].agent {
    Some(record) => assert_eq(record.id, "agent_1")
    None => fail("AgentSession start did not project the Agent")
  }
  let harness = test_harness_for_model(started)
  assert_false(harness.has_text("agent_1"))
}

///|
test "late chat.get responses do not steal a newer Chat or route" {
  let bot_a = p1_bot("bot_a", "Ada", ["claude-code"])
  let bot_b = p1_bot("bot_b", "Beta", ["claude-code"])
  let detail_a = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Chat A",
    "",
    "agent_a",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let detail_b = p1_chat_detail(
    "chat_b",
    "bot_b",
    "Chat B",
    "",
    "agent_b",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot_a, bot_b])),
    ChatsLoaded([detail_a, detail_b]),
  )
  let (opened_a, _) = update_full(model, SelectChat("chat_a"))
  let (opened_b, _) = update_full(opened_a, SelectChat("chat_b"))
  let (late_a, late_commands) = update_full(opened_b, ChatOpened(detail_a))
  assert_eq(late_a.selected_chat, "chat_b")
  assert_eq(late_commands.length(), 0)
  let (away, _) = update_full(opened_a, SelectPage(BotDetail))
  let (late_away, away_commands) = update_full(away, ChatOpened(detail_a))
  assert_true(late_away.page == BotDetail)
  assert_eq(away_commands.length(), 0)
}

///|
test "Project view filters Chats by Project and Bot and excludes no-project Chats" {
  let bot_a = p1_bot("bot_a", "Ada", ["claude-code"])
  let bot_b = p1_bot("bot_b", "Beta", ["claude-code"])
  let project = p1_project("prj_1", "Release")
  let in_project = p1_chat_detail(
    "chat_p1",
    "bot_a",
    "Release chat",
    "prj_1",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let no_project = p1_chat_detail(
    "chat_none",
    "bot_a",
    "Scratch chat",
    "",
    "agent_2",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let model = update(Model::new(), BotsLoaded([bot_a, bot_b]))
  let model = update(model, ProjectCatalogLoaded([project]))
  let model = update(model, SelectProject("prj_1"))
  let model = update(model, ChatsLoaded([in_project, no_project]))
  let model = update(
    model,
    ProjectMembershipsLoaded([
      p1_membership("prj_1", "bot_a", @contracts.MEMBERSHIP_STATE_ACTIVE),
    ]),
  )
  let harness = test_harness_for_model(model)
  assert_true(harness.has_text("Chats in this Project"))
  assert_true(harness.has_text("Release chat"))
  assert_true(harness.has_text("Bot members"))
  assert_true(harness.has_text("Ada"))
  assert_false(harness.has_text("bot_a"))
  let filtered = update(model, ProjectChatBotFilter("bot_b"))
  let filtered_harness = test_harness_for_model(filtered)
  assert_true(
    filtered_harness.has_text(
      "No Chat matches this Project and Bot filter yet.",
    ),
  )
  let (new_chat, _) = update_full(model, NewChat)
  assert_true(new_chat.composing_new_chat)
  assert_eq(new_chat.chat_draft.project_id, "prj_1")
  // `bot_a` is the only Bot with active Project membership in the projection.
  assert_eq(new_chat.chat_draft.bot_id, "bot_a")
  let non_member = update(new_chat, ChatDraftBot("bot_b"))
  assert_eq(non_member.chat_draft.bot_id, "")
  assert_true(non_member.chat_draft.message.contains("no active membership"))
}

///|
test "Project page manages membership by Bot name without raw ids" {
  let bot_a = p1_bot("bot_a", "Ada", ["claude-code"])
  let bot_b = p1_bot("bot_b", "Beta", ["claude-code"])
  let project = p1_project("prj_1", "Release")
  let model = update(Model::new(), BotsLoaded([bot_a, bot_b]))
  let model = update(model, ProjectCatalogLoaded([project]))
  let model = update(model, SelectProject("prj_1"))
  let model = update(
    model,
    ProjectMembershipsLoaded([
      p1_membership("prj_1", "bot_a", @contracts.MEMBERSHIP_STATE_ACTIVE),
    ]),
  )
  let harness = test_harness_for_model(model)
  assert_true(harness.has_text("Bot members"))
  assert_true(harness.has_text("Ada"))
  assert_true(harness.has_text("Beta"))
  assert_true(harness.has_text("Add a Bot by name"))
  assert_true(harness.has_text("Remove"))
  assert_true(harness.has_text("Add"))
  assert_false(harness.has_text("bot_a"))
  assert_false(harness.has_text("bot_b"))
  assert_false(harness.has_text("prj_1"))
  let removed = update(
    model,
    ProjectMembershipRemoved(
      p1_membership("prj_1", "bot_a", @contracts.MEMBERSHIP_STATE_REMOVED),
    ),
  )
  let removed_harness = test_harness_for_model(removed)
  assert_true(
    removed_harness.has_text(
      "No Bot is a member of this Project yet. Add one below by name.",
    ),
  )
  assert_true(removed_harness.has_text("Add a Bot by name"))
}

///|
test "Bot and Chat deep links round-trip through route metadata" {
  assert_eq(route_path(RouteChat("chat_a")), "chat/chat_a")
  assert_eq(route_path(RouteBot("bot_a")), "bot/bot_a")
  assert_eq(route_path(RouteProjects("prj_1")), "project/prj_1")
  match parse_route("chat/chat_a") {
    RouteChat(id) => assert_eq(id, "chat_a")
    _ => fail("expected chat route")
  }
  match parse_route("bot/bot_a") {
    RouteBot(id) => assert_eq(id, "bot_a")
    _ => fail("expected bot route")
  }
  match parse_route("project/prj_1") {
    RouteProjects(id) => assert_eq(id, "prj_1")
    _ => fail("expected project route")
  }
  let (chat_model, _) = update_full(Model::new(), RouteArrived(RouteChat("chat_a")))
  assert_eq(model_route(chat_model), "chat/chat_a")
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  // A late chat.list must not steal a Bot route and jump to the Workroom.
  let (bot_route, _) = update_full(Model::new(), RouteArrived(RouteBot("bot_a")))
  let bot_loaded = update(update(bot_route, BotsLoaded([bot])), ChatsLoaded([detail]))
  assert_true(bot_loaded.page == BotDetail)
  assert_eq(bot_loaded.selected_bot, "bot_a")
  // A late chat.list must not steal a Project route either.
  let project = p1_project("prj_1", "Release")
  let (project_route, _) = update_full(
    Model::new(),
    RouteArrived(RouteProjects("prj_1")),
  )
  let project_loaded = update(
    update(project_route, ProjectCatalogLoaded([project])),
    ChatsLoaded([detail]),
  )
  assert_true(project_loaded.page == Manage)
  assert_eq(project_loaded.project.selected_project, "prj_1")
}

///|
test "Agent lifecycle uses bot.agent RPC commands and name-only creation" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let model = update(Model::new(), BotsLoaded([bot]))
  let model = update(model, OpenBotDetail("bot_a"))
  let model = update(model, SelectBotTab(BotAgents))
  let model = update(model, BotAgentsLoaded("bot_a", [agent]))
  let harness = test_harness_for_model(model)
  assert_true(harness.has_text("Create Agent"))
  assert_true(harness.has_text("Ada · coding"))
  assert_true(harness.has_text("claude-code"))
  assert_false(harness.has_text("agent_1"))
  let (suspend, suspend_commands) = update_full(
    model,
    SuspendBotAgent("agent_1"),
  )
  assert_eq(suspend_commands.length(), 1)
  match suspend_commands[0] {
    BotAgentSuspend(agent_id, _) => assert_eq(agent_id, "agent_1")
    _ => fail("expected bot.agent.suspend")
  }
  let suspended = {
    ..agent,
    state: @contracts.AGENT_LIFECYCLE_SUSPENDED,
    updated_at: "2026-01-03T00:00:00Z",
  }
  let (mutated, _) = update_full(suspend, BotAgentMutated(suspended))
  assert_eq(
    mutated.bot_agents[0].state,
    @contracts.AGENT_LIFECYCLE_SUSPENDED,
  )
  let (_retired, retire_commands) = update_full(
    mutated,
    RetireBotAgent("agent_1"),
  )
  assert_eq(retire_commands.length(), 1)
  match retire_commands[0] {
    BotAgentRetire(agent_id, _) => assert_eq(agent_id, "agent_1")
    _ => fail("expected bot.agent.retire")
  }
  let (drafted, _) = update_full(
    update(model, AgentDraftName("Builder")),
    AgentDraftSoftware("claude-code"),
  )
  let (creating, create_commands) = update_full(drafted, BotAgentCreateSubmit)
  assert_true(creating.agent_draft.busy)
  assert_eq(create_commands.length(), 1)
  match create_commands[0] {
    BotAgentCreate(
      bot_id,
      org_id,
      name,
      software,
      launch_kind,
      args,
      command,
    ) => {
      assert_eq(bot_id, "bot_a")
      assert_eq(org_id, "org_1")
      assert_eq(name, "Builder")
      assert_eq(software, "claude-code")
      assert_eq(launch_kind, @contracts.RUNTIME_LAUNCH_ACP)
      assert_eq(args.length(), 0)
      assert_eq(command, "")
    }
    _ => fail("expected bot.agent.create")
  }
}

///|
test "DSH Agent creation defaults to the ACP profile" {
  let bot = p1_bot("bot_a", "Ada", ["dsh"])
  let model = update(Model::new(), BotsLoaded([bot]))
  let model = update(model, OpenBotDetail("bot_a"))
  let model = update(model, AgentDraftName("AAA"))
  let model = update(model, AgentDraftSoftware("dsh"))
  let (_, commands) = update_full(model, BotAgentCreateSubmit)
  assert_eq(commands.length(), 1)
  match commands[0] {
    BotAgentCreate(_, _, _, _, launch_kind, args, command) => {
      assert_eq(launch_kind, @contracts.RUNTIME_LAUNCH_ACP)
      assert_eq(command, "dsh")
      assert_eq(args, ["--profile", "acp"])
    }
    _ => fail("expected bot.agent.create")
  }
}

///|
test "retired Agents stay visible and can be deleted" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let active = p1_agent(
    "agent_active",
    "bot_a",
    "Active Worker",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let retired = p1_agent(
    "agent_retired",
    "bot_a",
    "Retired Worker",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_RETIRED,
  )
  let base = update(Model::new(), BotsLoaded([bot]))
  let base = update(base, OpenBotDetail("bot_a"))
  let base = update(base, SelectBotTab(BotAgents))
  let model = update(base, BotAgentsLoaded("bot_a", [active, retired]))
  let harness = test_harness_for_model(model)
  assert_true(harness.has_text("Active Worker"))
  assert_true(harness.has_text("Retired Worker"))
  assert_true(harness.has_text("Delete"))
  let only_retired = update(base, BotAgentsLoaded("bot_a", [retired]))
  let retired_harness = test_harness_for_model(only_retired)
  assert_true(retired_harness.has_text("Retired Worker"))
  let (_, delete_commands) = update_full(
    model,
    DeleteBotAgent("agent_retired"),
  )
  assert_eq(delete_commands.length(), 1)
  match delete_commands[0] {
    BotAgentDelete(agent_id, _) => assert_eq(agent_id, "agent_retired")
    _ => fail("expected bot.agent.delete")
  }
  let deleted = {
    ..retired,
    state: @contracts.AGENT_LIFECYCLE_DELETED,
  }
  let after = update(model, BotAgentMutated(deleted))
  assert_eq(after.bot_agents.length(), 1)
  assert_eq(after.bot_agents[0].id, "agent_active")
  let after_harness = test_harness_for_model(after)
  assert_false(after_harness.has_text("Retired Worker"))
}

///|
test "startup route metadata round-trips for base and id routes" {
  defer @env.unset_env_var("MONEXUS_ROUTE")
  defer @env.unset_env_var("MONEXUS_SCENE_PAGE")
  @env.unset_env_var("MONEXUS_SCENE_PAGE")
  @env.set_env_var("MONEXUS_ROUTE", "bot")
  let bot_route = Model::new()
  assert_true(bot_route.page == BotDetail)
  assert_eq(model_route(bot_route), "bot")
  @env.set_env_var("MONEXUS_ROUTE", "project")
  let project_route = Model::new()
  assert_true(project_route.page == Manage)
  assert_true(project_route.manage_tab == ManageProjects)
  assert_eq(model_route(project_route), "project")
  @env.set_env_var("MONEXUS_ROUTE", "bot/bot_a")
  let bot_id_route = Model::new()
  assert_true(bot_id_route.page == BotDetail)
  assert_eq(model_route(bot_id_route), "bot/bot_a")
  @env.set_env_var("MONEXUS_ROUTE", "project/prj_1")
  let project_id_route = Model::new()
  assert_true(project_id_route.page == Manage)
  assert_eq(model_route(project_id_route), "project/prj_1")
  @env.set_env_var("MONEXUS_ROUTE", "chat/chat_a")
  let chat_route = Model::new()
  assert_true(chat_route.page == Workroom)
  assert_eq(model_route(chat_route), "chat/chat_a")
}

///|
test "interrupted Chat shows the system boundary and continuation entry" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_a",
    "bot_a",
    "Plan the release",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ENDED,
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let (opened, _) = update_full(model, ChatOpened(detail))
  let boundary = @contracts.ChatMessage::new(
    id="msg_boundary",
    chat_id="chat_a",
    role=@contracts.CHAT_MESSAGE_ROLE_SYSTEM,
    body_ref="",
    body=@contracts.CHAT_HOST_RESTART_BOUNDARY_BODY,
    digest=@contracts.chat_message_digest(
      @contracts.CHAT_HOST_RESTART_BOUNDARY_BODY,
      "",
    ),
    agent_session_id="asn_chat_a",
    actor="host",
    created_at="2026-01-02T00:00:00Z",
  )
  let (loaded, commands) = update_full(
    opened,
    ChatMessagesLoaded("chat_a", [boundary], "msg_boundary", false),
  )
  assert_eq(commands.length(), 0)
  let harness = test_harness_for_model(loaded)
  assert_true(harness.has_text(@contracts.CHAT_HOST_RESTART_BOUNDARY_BODY))
  assert_true(harness.has_text("Continue Agent session"))
  assert_true(
    harness.has_text(
      "The previous runtime was interrupted; its records were kept. " +
      "Start an Agent session to continue in this same Chat.",
    ),
  )
  assert_false(harness.has_text("Start Agent session"))
}

///|
fn p1_worktree(
  id : String,
  workspace_id : String,
  branch : String,
  path : String,
) -> @contracts.WorktreeRecord {
  {
    id,
    workspace_id,
    machine_id: "",
    branch,
    path,
    base: "",
    state: @contracts.WORKTREE_STATE_READY,
    created_at: "2026-01-01T00:00:00Z",
    updated_at: "2026-01-01T00:00:00Z",
  }
}

///|
test "New Chat selects workspace and worktree by name and carries the worktree id" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let workspace = p1_workspace("ws_1", "demo")
  let worktree = p1_worktree(
    "wt_1",
    "ws_1",
    "monexus/abcd1234",
    "/tmp/demo-monexus-abcd1234",
  )
  let model = update(Model::new(), NewChat)
  let model = update(model, BotsLoaded([bot]))
  let model = update(model, ProjectWorkspaces([workspace]))
  let model = update(model, BotAgentsLoaded("bot_a", [agent]))
  assert_eq(model.chat_draft.workspace_id, "ws_1")
  assert_eq(model.chat_draft.agent_id, "agent_1")
  let model = update(model, ProjectWorktrees("ws_1", [worktree]))
  let workspace_picker = update(model, ChatDraftPicker(ChatPickerWorkspace))
  let picker_harness = test_harness_for_model(workspace_picker)
  assert_true(picker_harness.has_text("demo"))
  assert_true(picker_harness.has_text("Workspace root"))
  let selected = update(model, ChatDraftWorktree("wt_1"))
  assert_eq(selected.chat_draft.worktree_id, "wt_1")
  assert_false(selected.chat_draft.create_worktree)
  let worktree_picker = update(selected, ChatDraftPicker(ChatPickerWorktree))
  let worktree_harness = test_harness_for_model(worktree_picker)
  assert_true(worktree_harness.has_text("monexus/abcd1234"))
  assert_true(worktree_harness.has_text("Workspace root"))
  let (submitted, submit_commands) = update_full(selected, ChatCreateSubmit)
  assert_true(submitted.chat_draft.busy)
  assert_eq(submit_commands.length(), 1)
  match submit_commands[0] {
    ChatCreate(
      bot_id,
      _title,
      _project_id,
      agent_id,
      workspace_id,
      _org_id,
      workspace_root,
      worktree_id,
      create_worktree,
    ) => {
      assert_eq(bot_id, "bot_a")
      assert_eq(agent_id, "agent_1")
      assert_eq(workspace_id, "ws_1")
      assert_eq(workspace_root, "/tmp/demo")
      assert_eq(worktree_id, "wt_1")
      assert_false(create_worktree)
    }
    _ => fail("expected chat.create with the selected worktree")
  }
}

///|
test "New Chat preselects only a sole active Agent and defaults a new worktree" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let agent_one = p1_agent(
    "agent_1",
    "bot_a",
    "Ada · coding",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let agent_two = p1_agent(
    "agent_2",
    "bot_a",
    "Ada · review",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let workspace = p1_workspace("ws_1", "demo")
  let model = update(Model::new(), NewChat)
  let model = update(model, BotsLoaded([bot]))
  let model = update(model, ProjectWorkspaces([workspace]))
  let model = update(model, BotAgentsLoaded("bot_a", [agent_one, agent_two]))
  assert_eq(model.chat_draft.agent_id, "")
  let model = update(model, ChatDraftAgent("agent_2"))
  let model = update(model, ChatDraftWorktree(CHAT_WORKTREE_NEW))
  assert_true(model.chat_draft.create_worktree)
  assert_eq(model.chat_draft.worktree_id, "")
  let (_, submit_commands) = update_full(model, ChatCreateSubmit)
  assert_eq(submit_commands.length(), 1)
  match submit_commands[0] {
    ChatCreate(_, _, _, agent_id, workspace_id, _, workspace_root, worktree_id, create_worktree) => {
      assert_eq(agent_id, "agent_2")
      assert_eq(workspace_id, "ws_1")
      assert_eq(workspace_root, "/tmp/demo")
      assert_eq(worktree_id, "")
      assert_true(create_worktree)
    }
    _ => fail("expected chat.create with a new isolated worktree")
  }
  assert_eq(
    default_chat_worktree_branch("cht_zzzz12345678"),
    "monexus/12345678",
  )
  assert_eq(
    default_chat_worktree_path("/tmp/demo", "cht_zzzz12345678"),
    "/tmp/demo-monexus-12345678",
  )
  assert_eq(
    default_chat_worktree_path("/tmp/demo/", "cht_zzzz12345678"),
    "/tmp/demo-monexus-12345678",
  )
}

///|
test "Chat right rail reviews only the selected worktree" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_wt",
    "bot_a",
    "Worktree chat",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
    worktree_id="wt_1",
  )
  let workspace = p1_workspace("ws_1", "demo")
  let worktree = p1_worktree(
    "wt_1",
    "ws_1",
    "monexus/abcd1234",
    "/tmp/demo-monexus-abcd1234",
  )
  let model = update(Model::new(), BotsLoaded([bot]))
  let model = update(model, ProjectWorkspaces([workspace]))
  let model = update(model, ChatsLoaded([detail]))
  let (opened, _) = update_full(model, ChatOpened(detail))
  assert_eq(opened.chat_worktree_id, "wt_1")
  let model = update(opened, ProjectWorktrees("ws_1", [worktree]))
  let model = update(
    model,
    ChatGitStatusLoaded(
      "ws_1",
      "wt_1",
      "branch monexus/abcd1234\nM tracked.txt",
    ),
  )
  let model = update(
    model,
    ChatGitDiffLoaded("ws_1", "wt_1", "", "+worktree-change"),
  )
  let model = update(
    model,
    ChatGitReviewFailed("ws_1", "", "stale root review failed"),
  )
  assert_false(model.chat_git_diff_text.contains("stale root review failed"))
  // A stale main-checkout response must not replace the worktree review.
  let model = update(
    model,
    ChatGitDiffLoaded("ws_1", "", "", "+main-checkout-change"),
  )
  let harness = test_harness_for_model(model)
  assert_true(harness.has_text("monexus/abcd1234"))
  assert_true(harness.has_text("/tmp/demo-monexus-abcd1234"))
  assert_true(harness.has_text("+worktree-change"))
  assert_false(harness.has_text("+main-checkout-change"))
  let root_detail = p1_chat_detail(
    "chat_root",
    "bot_a",
    "Root chat",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let root_model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([root_detail]),
  )
  let (root_opened, _) = update_full(root_model, ChatOpened(root_detail))
  let root_harness = test_harness_for_model(root_opened)
  assert_true(root_harness.has_text("Workspace root"))
  let new_chat = update(root_opened, NewChat)
  assert_eq(new_chat.chat_worktree_id, "")
  assert_eq(new_chat.chat_git_status_text, "")
  assert_eq(new_chat.chat_git_diff_text, "")
}

///|
test "ChatStartSession carries the selected worktree id" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let detail = p1_chat_detail(
    "chat_wt",
    "bot_a",
    "Worktree chat",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
    worktree_id="wt_1",
  )
  let model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([detail]),
  )
  let (opened, _) = update_full(model, ChatOpened(detail))
  let (_, start_commands) = update_full(opened, ChatStartSession)
  assert_eq(start_commands.length(), 1)
  match start_commands[0] {
    ChatAgentSessionStart(chat_id, agent_id, workspace_id, worktree_id) => {
      assert_eq(chat_id, "chat_wt")
      assert_eq(agent_id, "agent_1")
      assert_eq(workspace_id, "ws_1")
      assert_eq(worktree_id, "wt_1")
    }
    _ => fail("expected chat.agent_session.start with the worktree")
  }
  let root_detail = p1_chat_detail(
    "chat_root",
    "bot_a",
    "Root chat",
    "",
    "agent_1",
    @contracts.AGENT_SESSION_STATE_ACTIVE,
  )
  let root_model = update(
    update(Model::new(), BotsLoaded([bot])),
    ChatsLoaded([root_detail]),
  )
  let (root_opened, _) = update_full(root_model, ChatOpened(root_detail))
  let (_, root_commands) = update_full(root_opened, ChatStartSession)
  assert_eq(root_commands.length(), 1)
  match root_commands[0] {
    ChatAgentSessionStart(_, _, _, worktree_id) =>
      assert_eq(worktree_id, "")
    _ => fail("expected chat.agent_session.start at the workspace root")
  }
}

///|
fn has_bot_agent_list(commands : Array[MachineCommand]) -> Bool {
  for command in commands {
    match command {
      BotAgentList(_) => return true
      _ => ()
    }
  }
  false
}

///|
fn has_chat_create(commands : Array[MachineCommand]) -> Bool {
  for command in commands {
    match command {
      ChatCreate(_, _, _, _, _, _, _, _, _) => return true
      _ => ()
    }
  }
  false
}

///|
test "a legacy AgentSession fallback never asks the host for Bot Agents" {
  let model = update(
    Model::new(),
    AgentStarted(
      test_agent_session(
        "asn_legacy",
        "default",
        "ws_legacy",
        "2026-01-01T00:00:00Z",
      ),
    ),
  )
  let (new_chat, new_chat_commands) = update_full(model, NewChat)
  assert_eq(new_chat.chat_draft.bot_id, "")
  assert_false(has_bot_agent_list(new_chat_commands))
  let (opened, opened_commands) = update_full(model, OpenBotDetail(""))
  assert_eq(opened.selected_bot, "default")
  assert_false(has_bot_agent_list(opened_commands))
  let (_, selected_commands) = update_full(model, SelectComposerBot("default"))
  assert_false(has_bot_agent_list(selected_commands))
}

///|
test "the composer asks for a Bot when no Bot projection exists" {
  let model = update(Model::new(), BotsLoaded([]))
  let harness = test_harness_for_model(model)
  assert_true(harness.has_text("Create a Bot first"))
  assert_false(harness.has_text("Loading Agents..."))
}

///|
test "a loaded Bot still loads its Agents on New Chat" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let (_, commands) = update_full(
    update(Model::new(), NewChat),
    BotsLoaded([bot]),
  )
  assert_true(has_bot_agent_list(commands))
}

///|
test "OpenBotAgents opens the Bot Agents tab and loads its Agents" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let model = update(Model::new(), BotsLoaded([bot]))
  let (opened, commands) = update_full(model, OpenBotAgents("bot_a"))
  assert_true(opened.page == BotDetail)
  assert_true(opened.bot_tab == BotAgents)
  assert_eq(opened.selected_bot, "bot_a")
  assert_true(has_bot_agent_list(commands))
}

///|
test "a Bot without Agents points New Chat at its Agents tab" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let model = update(Model::new(), BotsLoaded([bot]))
  let model = update(model, NewChat)
  let model = update(model, BotAgentsLoaded("bot_a", []))
  let harness = test_harness_for_model(model)
  assert_true(harness.has_text("No Agents yet"))
  assert_true(harness.has_text("Create an Agent"))
}

///|
test "provisioning Agents are not offered or preselected for a Chat" {
  let bot = p1_bot("bot_a", "Ada", ["claude-code"])
  let provisioning = p1_agent(
    "agent_provisioning",
    "bot_a",
    "Provisioning worker",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_PROVISIONING,
  )
  let active = p1_agent(
    "agent_active",
    "bot_a",
    "Active worker",
    "claude-code",
    @contracts.AGENT_LIFECYCLE_ACTIVE,
  )
  let model = update(Model::new(), NewChat)
  let model = update(model, BotsLoaded([bot]))
  let model = update(
    model,
    BotAgentsLoaded("bot_a", [provisioning, active]),
  )
  assert_eq(model.chat_draft.agent_id, "agent_active")
  let picker = update(model, ChatDraftPicker(ChatPickerAgent))
  let harness = test_harness_for_model(picker)
  assert_true(harness.has_text("Active worker"))
  assert_false(harness.has_text("Provisioning worker"))
  let only_provisioning = update(
    model,
    BotAgentsLoaded("bot_a", [provisioning]),
  )
  assert_eq(only_provisioning.chat_draft.agent_id, "")
  let harness = test_harness_for_model(only_provisioning)
  assert_true(harness.has_text("No Agents yet"))
  let (submitted, commands) = update_full(only_provisioning, ChatCreateSubmit)
  assert_false(has_chat_create(commands))
  assert_true(submitted.chat_draft.message.contains("active Agent"))
}
