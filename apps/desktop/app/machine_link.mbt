///|
/// Machine commands run on their own RPC connection, separate from the event
/// subscription. `RpcClient::request` skips notifications, so sending a
/// machine command on the event socket would silently drop machine events;
/// two connections keep the TEA loop fed.
let machine_command_queue : @aqueue.Queue[MachineCommand] = @aqueue.Queue(
  kind=Unbounded,
)

///|
/// Called from a program Effect (UI thread) and from the host-link worker
/// (after subscribe) to request machine work.
pub fn enqueue_machine_command(command : MachineCommand) -> Unit {
  ignore(machine_command_queue.try_put(command) catch { _ => false })
}

///|
fn machine_notice(command : MachineCommand, detail : String) -> String {
  match command {
    AddMachine(_) => "added: " + detail
    ProbeMachine(_) => "probe: " + detail
    RemoveMachine(_) => "removed: " + detail
    RefreshMachines => detail
    OpenProject(_, _) => "project: " + detail
    ProjectList => detail
    ProjectListFiles(_, _) => detail
    ProjectReadFile(_, path) => "read: " + path
    ProjectWriteFile(_, path, _) => "saved: " + path
    ProjectGitStatus(_) => "git status updated"
    ProjectGitDiff(_, _) => "diff updated"
    ProjectOpenTerminal(_, _, _) => "terminal: " + detail
    ProjectTerminalWrite(_, _) => "terminal input sent"
    ProjectTerminalResize(_, _, _) => "terminal resized"
    ProjectTerminalRead(_, _) => "terminal output read"
    ProjectCloseTerminal(_) => "terminal closed"
    ProjectListWorktrees(_) => detail
    ProjectCreateWorktree(_, branch, _) => "worktree " + branch + " created"
    AgentProbe(agent_id, _, _) => "probe " + agent_id + ": " + detail
    AgentStart(agent_id, _, _, _, _) => "agent " + agent_id + ": " + detail
    AgentSend(_, _) => "prompt sent"
    AgentStop(_) => "session stopped"
    AgentResume(_) => "session resumed"
    AgentRead(session_id) => "transcript loaded: " + session_id
    BotList => "bots loaded"
    BotCreate(record) => "bot created: " + record.name
    ChatList(_, _) => "chats loaded"
    ChatGet(_) => "chat loaded"
    ChatMessages(_, _, _) => "chat messages loaded"
    ChatRead(_, _) => "chat read"
    ChatCreate(_, title, _, _, _, _, _, _, _) => "chat created: " + title
    ChatAgentSessionStart(_, _, _, _) => "chat agent session started"
    ChatGitStatus(_, _) => "chat git status updated"
    ChatGitDiff(_, _, _) => "chat diff updated"
    ChatSend(_, _) => "chat message sent"
    ChatStop(_, _) => "chat stopped"
    BotAgentList(_) => "bot agents loaded"
    BotAgentCreate(_, _, name, _, _, _, _) => "agent created: " + name
    BotAgentSuspend(_, _) => "agent suspended"
    BotAgentRetire(_, _) => "agent retired"
    BotAgentDelete(_, _) => "agent deleted"
    ProjectCatalog => "projects loaded"
    ProjectMembershipList => "project memberships loaded"
    ProjectMembershipAdd(_, _) => "project membership added"
    ProjectMembershipRemove(_, _, _) => "project membership removed"
    CopyText(_, _) => "clipboard updated"
    AgentList => detail
    DecisionList(_) => detail
    DecisionRespond(_, _, _, _) => "decision answered"
    TaskRefresh(_) => detail
    TaskCreate(title, _, _, _) => "task created: " + title
    RunCreate(task_id, _, _, _) => "run dispatched for " + task_id
    TaskCancel(task_id) => "task cancelled: " + task_id
    RunList(task_id) => "runs for " + task_id
    RunGet(run_id) => "run " + run_id
    RunCancel(run_id) => "run cancelled: " + run_id
    ArtifactRead(artifact_id) => "artifact " + artifact_id
    SearchSessions(query) => "search " + query
    TeamList => "teams loaded"
    TeamCockpit(team_id) => "team loaded: " + team_id
    TeamReviewGet(_, _) => "review loaded"
    TeamReviewPrefetch(_, _) => "review prefetched"
    TeamReviewRequestRpc(_, _) => "review requested"
    TeamDecision(_, _, decision_id, _, _) => "decision " + decision_id + " answered"
    HandoffAccept(_, handoff_id, _) => "handoff accepted: " + handoff_id
    HandoffReject(_, handoff_id, _) => "handoff rejected: " + handoff_id
    TeamArchive(team_id) => "team archived: " + team_id
    TeamMergeRetry(_, _, _, node_id, _) => "merge retry: " + node_id
  }
}

///|
fn git_status_text(status : @contracts.GitStatus) -> String {
  if !status.is_git {
    return "not a git repository"
  }
  let lines : Array[String] = [
    "branch " +
    (if status.branch == "" { "(detached)" } else { status.branch }) +
    (if status.upstream == "" {
      ""
    } else {
      " -> " + status.upstream
    }) +
    (if status.ahead > 0 { " ahead " + status.ahead.to_string() } else { "" }) +
    (if status.behind > 0 { " behind " + status.behind.to_string() } else { "" }),
  ]
  if status.changes.is_empty() {
    lines.push("clean")
  } else {
    for change in status.changes {
      lines.push(change.status + " " + change.path)
    }
  }
  lines.join("\n")
}

///|
fn chat_worktree_short(chat_id : String) -> String {
  let length = chat_id.length()
  if length <= 8 {
    chat_id
  } else {
    chat_id[length - 8:].to_owned()
  }
}

///|
pub fn default_chat_worktree_branch(chat_id : String) -> String {
  "monexus/" + chat_worktree_short(chat_id)
}

///|
pub fn default_chat_worktree_path(workspace_root : String, chat_id : String) -> String {
  let trimmed = workspace_root.trim_end(chars="/").to_owned()
  let base = if trimmed == "" { workspace_root } else { trimmed }
  base + "-monexus-" + chat_worktree_short(chat_id)
}

///|
/// Params for the hand-written RPC maps in this worker. `id` doubles as the
/// idempotency key: the host rejects requests without `client_request_id`, and
/// a retry with the same id returns the first result instead of duplicating
/// work. Named builders in `@contracts` follow the same rule.
pub fn rpc_params(
  id : String,
  fields : Map[String, @json.Json],
) -> Map[String, @json.Json] {
  fields.set("id", @contracts.json_string(id))
  @contracts.with_client_request_id(fields, id)
}

///|
async fn dispatch_project_workspaces(client : @client.RpcClient) -> Unit {
  let id = request_id("cmd")
  match
    client.call_json(
      id,
      @contracts.METHOD_WORKSPACE_LIST,
      rpc_params(id, Map([])),
    ) {
    Ok(json) =>
      match @contracts.workspace_list_from_json(json) {
        Ok(records) => dispatch(ProjectWorkspaces(records))
        Err(message) => dispatch(ProjectError("workspace.list: " + message))
      }
    Err(message) => dispatch(ProjectError("workspace.list: " + message))
  }
}

///|
async fn dispatch_task_list(
  client : @client.RpcClient,
  since : Int64,
) -> Unit {
  let id = request_id("cmd")
  match
    client.call_json(
      id,
      @contracts.METHOD_TASK_LIST,
      rpc_params(id, Map([])),
    ) {
    Ok(json) =>
      match @contracts.parse_task_list(json) {
        Ok(records) => dispatch(TasksLoaded(records))
        Err(message) => dispatch(TaskError("task.list: " + message))
      }
    Err(message) => dispatch(TaskError("task.list: " + message))
  }
  let events_id = request_id("cmd")
  match
    client.call_json(
      events_id,
      @contracts.METHOD_EVENTS_LIST,
      rpc_params(events_id, Map([
        ("since", @contracts.json_int64(since)),
        ("limit", @contracts.json_int(200)),
      ])),
    ) {
    Ok(json) => {
      let object = match @contracts.as_object(json) {
        Some(value) => value
        None => {
          dispatch(TaskError("events.list: malformed result"))
          return
        }
      }
      let events : Array[@contracts.EventEnvelope] = []
      match object.get("events") {
        Some(@json.Json::Array(items)) => {
          for item in items {
            match @contracts.EventEnvelope::from_json(item) {
              Some(event) => events.push(event)
              None => ()
            }
          }
        }
        _ => ()
      }
      dispatch(
        EventsLoaded(
          events,
          @contracts.int64_field_or(object, "next_seq", 0L),
        ),
      )
    }
    Err(message) => dispatch(TaskError("events.list: " + message))
  }
}

///|
async fn dispatch_project_status(
  client : @client.RpcClient,
  workspace_id : String,
) -> Unit {
  let id = request_id("cmd")
  match
    client.call_json(
      id,
      @contracts.METHOD_WORKSPACE_GIT_STATUS,
      @contracts.workspace_git_status_params(id, workspace_id),
    ) {
    Ok(json) =>
      match @contracts.git_status_result_value(json) {
        Ok(status) => dispatch(ProjectStatus(git_status_text(status)))
        Err(message) => dispatch(ProjectError(message))
      }
    Err(message) => dispatch(ProjectError("git status: " + message))
  }
}

///|
async fn dispatch_project_entries(
  client : @client.RpcClient,
  workspace_id : String,
  path : String,
) -> Unit {
  let id = request_id("cmd")
  match
    client.call_json(
      id,
      @contracts.METHOD_WORKSPACE_LIST_FILES,
      @contracts.workspace_list_params(id, workspace_id, path),
    ) {
    Ok(json) =>
      match @contracts.workspace_entries_from_json(json) {
        Ok(entries) =>
          if path == "" {
            dispatch(ProjectEntries(entries))
          } else {
            dispatch(ProjectDirEntries(path, entries))
          }
        Err(message) => dispatch(ProjectError(message))
      }
    Err(message) => dispatch(ProjectError("list: " + message))
  }
}

///|
async fn dispatch_project_diff(
  client : @client.RpcClient,
  workspace_id : String,
  path : String,
) -> Unit {
  let id = request_id("cmd")
  match
    client.call_json(
      id,
      @contracts.METHOD_WORKSPACE_GIT_DIFF,
      @contracts.workspace_git_diff_params(id, workspace_id, path, false, ""),
    ) {
    Ok(json) =>
      match @contracts.git_diff_result_value(json) {
        Ok(diff) =>
          dispatch(
            ProjectDiff(
              if diff.text == "" {
                "(no diff for " + path + ")"
              } else if diff.truncated {
                diff.text + "\n(diff truncated)"
              } else {
                diff.text
              },
            ),
          )
        Err(message) => dispatch(ProjectError(message))
      }
    Err(message) => dispatch(ProjectError("diff: " + message))
  }
}

///|
async fn dispatch_chat_session_start(
  client : @client.RpcClient,
  chat_id : String,
  agent_id : String,
  workspace_id : String,
  worktree_id : String,
) -> Unit {
  let id = request_id("cmd")
  match
    client.call_json(
      id,
      @contracts.METHOD_CHAT_AGENT_SESSION_START,
      @contracts.chat_agent_session_start_params(
        id,
        chat_id,
        agent_id,
        workspace_id,
        "",
        worktree_id~,
      ),
    ) {
    Ok(json) =>
      match @contracts.chat_agent_session_from_result(json) {
        Ok(session) => dispatch(ChatAgentSessionStarted(session))
        Err(message) =>
          dispatch(
            ChatError(chat_id, "chat.agent_session.start: " + message),
          )
      }
    Err(message) =>
      dispatch(ChatError(chat_id, "chat.agent_session.start: " + message))
  }
}

///|
async fn copy_via_tool(program : String, args : Array[String], path : String) -> Bool {
  let input = @process.redirect_from_file(path) catch { _ => return false }
  let output = @process.redirect_to_file("/dev/null") catch { _ => return false }
  let errors = @process.redirect_to_file("/dev/null") catch { _ => return false }
  let result = @process.run(
    program,
    args,
    stdin=input,
    stdout=output,
    stderr=errors,
  ) catch {
    _ => return false
  }
  result == 0
}

///|
/// Best-effort native clipboard write without shell interpolation. The text is
/// staged in a private temp directory and piped to the platform clipboard tool.
async fn copy_to_system_clipboard(text : String) -> Bool {
  let directory = @fs.tmpdir(prefix="monexus-clipboard") catch {
    _ => return false
  }
  let path = directory + "/text"
  let staged = @fs.write_file(path, text, permission=0o600) catch {
    _ => {
      ignore(@fs.rmdir(directory, recursive=true) catch {
        _ => ()
      })
      return false
    }
  }
  let _ = staged
  let copied = if copy_via_tool("pbcopy", [], path) {
    true
  } else if copy_via_tool("wl-copy", [], path) {
    true
  } else if copy_via_tool("xsel", ["--clipboard", "--input"], path) {
    true
  } else {
    copy_via_tool("xclip", ["-selection", "clipboard", "-i"], path)
  }
  ignore(@fs.rmdir(directory, recursive=true) catch {
    _ => ()
  })
  copied
}

///|
/// A manually created Agent is usable immediately: the host has no separate
/// activation RPC, and every AgentSession start requires an active Agent.
fn bot_agent_record_for_create(
  now_ms : Int64,
  org_id : String,
  bot_id : String,
  name : String,
  runtime_binding : @contracts.RuntimeBinding,
) -> @contracts.AgentRecord {
  @contracts.AgentRecord::new(
    id=@contracts.new_agent_id(now_ms),
    org_id~,
    bot_id~,
    name~,
    runtime_binding~,
    created_at=@contracts.format_rfc3339(now_ms),
    state=@contracts.AGENT_LIFECYCLE_ACTIVE,
  )
}

///|
async fn dispatch_team_list(client : @client.RpcClient) -> Unit {
  let id = request_id("cmd")
  match
    client.call_json(
      id,
      @contracts.METHOD_TEAM_LIST,
      rpc_params(id, Map([])),
    ) {
    Ok(json) =>
      match @contracts.parse_team_list(json) {
        Ok(records) => dispatch(TeamsLoaded(records))
        Err(message) => dispatch(TeamsLoadError("team.list: " + message))
      }
    Err(message) => dispatch(TeamsLoadError("team.list: " + message))
  }
}

///|
/// Load the cockpit projection in one command so selection produces one
/// coherent refresh. Each RPC has its own error path; a missing optional
/// section does not blank the Team header.
async fn dispatch_team_cockpit(
  client : @client.RpcClient,
  team_id : String,
) -> Unit {
  let get_id = request_id("cmd")
  match
    client.call_json(
      get_id,
      @contracts.METHOD_TEAM_GET,
      rpc_params(get_id, Map([("team_id", @contracts.json_string(team_id))])),
    ) {
    Ok(json) =>
      match parse_team_result(json) {
        Ok(record) => dispatch(TeamOpened(record))
        Err(message) => {
          dispatch(TeamOpenError("team.get: " + message))
          return
        }
      }
    Err(message) => {
      dispatch(TeamOpenError("team.get: " + message))
      return
    }
  }
  let plans_id = request_id("cmd")
  let mut plan_id = ""
  let mut plan_version = 0
  match
    client.call_json(
      plans_id,
      @contracts.METHOD_PLAN_LIST,
      rpc_params(
        plans_id,
        Map([("team_id", @contracts.json_string(team_id))]),
      ),
    ) {
    Ok(json) =>
      match @contracts.parse_plan_list(json) {
        Ok(records) => {
          let latest = team_latest_plan(records)
          match latest {
            Some(plan) => {
              plan_id = plan.id
              plan_version = plan.version
            }
            None => ()
          }
          dispatch(TeamPlansLoaded(team_id, records))
        }
        Err(message) => dispatch(TeamPlansError("plan.list: " + message))
      }
    Err(message) => dispatch(TeamPlansError("plan.list: " + message))
  }
  let handoffs_id = request_id("cmd")
  match
    client.call_json(
      handoffs_id,
      @contracts.METHOD_HANDOFF_LIST,
      rpc_params(
        handoffs_id,
        Map([("team_id", @contracts.json_string(team_id))]),
      ),
    ) {
    Ok(json) =>
      match @contracts.parse_handoff_list(json) {
        Ok(records) => dispatch(TeamHandoffsLoaded(team_id, records))
        Err(message) =>
          dispatch(TeamHandoffsError("handoff.list: " + message))
      }
    Err(message) => dispatch(TeamHandoffsError("handoff.list: " + message))
  }
  if plan_id != "" {
    let status_id = request_id("cmd")
    match
      client.call_json(
        status_id,
        @contracts.METHOD_TEAM_RUN_STATUS,
        rpc_params(
          status_id,
          Map([
            ("team_id", @contracts.json_string(team_id)),
            ("plan_id", @contracts.json_string(plan_id)),
            ("plan_version", @contracts.json_int(plan_version)),
          ]),
        ),
      ) {
      Ok(json) =>
        match parse_team_run_status_result(json) {
          Ok(view) => dispatch(TeamRunStatusLoaded(team_id, Some(view)))
          Err(message) =>
            dispatch(TeamRunStatusError("team.run.status: " + message))
        }
      Err(message) =>
        dispatch(TeamRunStatusError("team.run.status: " + message))
    }
  } else {
    dispatch(TeamRunStatusLoaded(team_id, None))
  }
  let budget_id = request_id("cmd")
  match
    client.call_json(
      budget_id,
      @contracts.METHOD_BUDGET_GET,
      rpc_params(
        budget_id,
        Map([("team_id", @contracts.json_string(team_id))]),
      ),
    ) {
    Ok(json) =>
      match parse_team_budget_result(json) {
        Ok(view) => dispatch(TeamBudgetLoaded(team_id, Some(view)))
        Err(message) => dispatch(TeamBudgetError("budget.get: " + message))
      }
    Err(message) => dispatch(TeamBudgetError("budget.get: " + message))
  }
  let decisions_id = request_id("cmd")
  match
    client.call_json(
      decisions_id,
      @contracts.METHOD_DECISION_LIST,
      @contracts.decision_list_params(
        decisions_id,
        @contracts.DECISION_STATUS_PENDING,
        "",
      ),
    ) {
    Ok(json) =>
      match @contracts.decision_list_from_result(json) {
        Ok(records) => {
          let scoped : Array[@contracts.DecisionRecord] = []
          for record in records {
            if record.team_id == team_id {
              scoped.push(record)
            }
          }
          dispatch(TeamDecisionsLoaded(scoped))
        }
        Err(message) => dispatch(TeamError("decision.list: " + message))
      }
    Err(message) => dispatch(TeamError("decision.list: " + message))
  }
}

///|
async fn dispatch_team_review(
  client : @client.RpcClient,
  team_id : String,
  plan_id : String,
  request : Bool,
  prefetch : Bool,
) -> Unit {
  let id = request_id("cmd")
  let rpc_method = if request {
    @contracts.METHOD_REVIEW_REQUEST
  } else {
    @contracts.METHOD_REVIEW_GET
  }
  match
    client.call_json(
      id,
      rpc_method,
      rpc_params(
        id,
        Map([
          ("team_id", @contracts.json_string(team_id)),
          ("plan_id", @contracts.json_string(plan_id)),
        ]),
      ),
    ) {
    Ok(json) =>
      match parse_team_review_result(json) {
        Ok(view) => {
          if prefetch {
            dispatch(TeamReviewPrefetched(view))
          } else {
            dispatch(TeamReviewLoaded(view))
          }
        }
        Err(message) =>
          dispatch(TeamReviewError(rpc_method + ": " + message))
      }
    Err(message) => dispatch(TeamReviewError(rpc_method + ": " + message))
  }
}

///|
/// One command per connection. Commands are rare (user actions and one list
/// refresh per reconnect), so reconnecting is simpler and more robust than
/// keeping a second long-lived socket in sync with host restarts.
async fn execute_machine_command(
  state_dir : String,
  command : MachineCommand,
) -> Unit {
  match command {
    CopyText(label, text) => {
      let ok = copy_to_system_clipboard(text)
      dispatch(ClipboardCopied(ok, label))
      return
    }
    _ => ()
  }
  let info = match @client.read_host_info(state_dir) {
    Ok(value) => value
    Err(message) => {
      dispatch(MachineError("host offline: " + message))
      return
    }
  }
  let client = match @client.connect(info) {
    Ok(value) => value
    Err(message) => {
      dispatch(MachineError("host offline: " + message))
      return
    }
  }
  match command {
    CopyText(_, _) => ()
    AddMachine(draft) => {
      let port = @string.parse_int(draft.port.trim().to_owned()) catch {
        _ => 0
      }
      match client.call_machine_add(
        request_id("cmd"),
        name=draft.name,
        host=draft.host,
        port=port,
        user=draft.user,
        identity=draft.identity,
        use_ssh_config=draft.use_ssh_config,
        host_key_policy=draft.host_key_policy,
        known_hosts_file=draft.known_hosts_file,
      ) {
        Ok(record) => {
          dispatch(MachineUpserted(record))
          dispatch(
            MachineNotice(
              machine_notice(command, record.name + " (" + record.status + ")"),
            ),
          )
          dispatch(DraftCleared)
        }
        Err(message) => dispatch(MachineError(message))
      }
    }
    ProbeMachine(machine_id) => {
      match client.call_machine_probe(
        request_id("cmd"),
        machine_id,
        timeout_seconds=10,
      ) {
        Ok(view) => {
          dispatch(MachineUpserted(view.machine))
          dispatch(
            MachineNotice(
              machine_notice(
                command,
                view.machine.name +
                " " +
                machine_status_text(view.machine.status) +
                " · " +
                machine_profile_summary(view.machine),
              ),
            ),
          )
        }
        Err(message) => dispatch(MachineError(message))
      }
    }
    RemoveMachine(machine_id) => {
      match client.call_machine_remove(request_id("cmd"), machine_id) {
        Ok(removed) => {
          dispatch(MachineRemoved(removed))
          dispatch(MachineNotice(machine_notice(command, removed)))
        }
        Err(message) => dispatch(MachineError(message))
      }
    }
    RefreshMachines => {
      match client.call_machine_list(request_id("cmd")) {
        Ok(machines) => dispatch(MachinesLoaded(machines))
        Err(message) => dispatch(MachineError(message))
      }
    }
    OpenProject(machine_id, root) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_WORKSPACE_OPEN,
          @contracts.workspace_open_params(id, machine_id, root),
        ) {
        Ok(json) =>
          match @contracts.workspace_result_record(json) {
            Ok(record) => {
              dispatch(ProjectOpened(record))
              dispatch_project_workspaces(client)
              dispatch_project_entries(client, record.id, "")
              dispatch_project_status(client, record.id)
              let trees_id = request_id("cmd")
              match
                client.call_json(
                  trees_id,
                  @contracts.METHOD_WORKTREE_LIST,
                  @contracts.worktree_list_params(trees_id, record.id),
                ) {
                Ok(trees) =>
                  match @contracts.worktree_list_from_json(trees) {
                    Ok(records) =>
                      dispatch(ProjectWorktrees(record.id, records))
                    Err(_) => ()
                  }
                Err(_) => ()
              }
            }
            Err(message) => dispatch(ProjectError(message))
          }
        Err(message) => dispatch(ProjectError("open: " + message))
      }
    }
    ProjectList => dispatch_project_workspaces(client)
    ProjectListFiles(workspace_id, path) =>
      dispatch_project_entries(client, workspace_id, path)
    ProjectReadFile(workspace_id, path) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_WORKSPACE_READ,
          @contracts.workspace_read_params(id, workspace_id, path),
        ) {
        Ok(json) =>
          match @contracts.workspace_text_from_json(json) {
            Ok(text) => {
              dispatch(ProjectFile(path, text))
              dispatch_project_diff(client, workspace_id, path)
            }
            Err(message) => dispatch(ProjectError(message))
          }
        Err(message) => dispatch(ProjectError("read: " + message))
      }
    }
    ProjectWriteFile(workspace_id, path, content) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_WORKSPACE_WRITE,
          @contracts.workspace_write_params(id, workspace_id, path, content),
        ) {
        Ok(_) => {
          dispatch(ProjectNotice("saved " + path))
          dispatch_project_status(client, workspace_id)
          dispatch_project_diff(client, workspace_id, path)
        }
        Err(message) => dispatch(ProjectError("write: " + message))
      }
    }
    ProjectGitStatus(workspace_id) =>
      dispatch_project_status(client, workspace_id)
    ProjectGitDiff(workspace_id, path) =>
      dispatch_project_diff(client, workspace_id, path)
    ProjectOpenTerminal(workspace_id, rows, cols) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TERMINAL_OPEN,
          @contracts.terminal_open_params(
            id,
            workspace_id,
            "",
            rows.to_int(),
            cols.to_int(),
          ),
        ) {
        Ok(json) =>
          match @contracts.terminal_open_from_json(json) {
            Some(opened) =>
              dispatch(
                ProjectTerminalOpened(
                  opened.session_id,
                  opened.text,
                  opened.cursor,
                  opened.eof,
                ),
              )
            None =>
              dispatch(
                ProjectTerminalFailed("", "terminal.open: malformed result"),
              )
          }
        Err(message) =>
          dispatch(ProjectTerminalFailed("", "terminal.open: " + message))
      }
    }
    ProjectTerminalResize(session_id, rows, cols) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TERMINAL_RESIZE,
          @contracts.terminal_resize_params(
            id,
            session_id,
            rows.to_int(),
            cols.to_int(),
          ),
        ) {
        Ok(json) =>
          match @contracts.terminal_resize_from_json(json) {
            Some(_) => ()
            None =>
              dispatch(
                ProjectTerminalFailed(
                  session_id, "terminal.resize: malformed result",
                ),
              )
          }
        Err(message) =>
          dispatch(
            ProjectTerminalFailed(
              session_id, "terminal.resize: " + message,
            ),
          )
      }
    }
    ProjectTerminalWrite(session_id, data) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TERMINAL_WRITE,
          @contracts.terminal_write_params(id, session_id, data),
        ) {
        Ok(_) => ()
        Err(message) =>
          dispatch(
            ProjectTerminalFailed(session_id, "terminal.write: " + message),
          )
      }
    }
    ProjectTerminalRead(session_id, cursor) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TERMINAL_READ,
          @contracts.terminal_read_params(id, session_id, cursor),
        ) {
        Ok(json) =>
          match @contracts.terminal_read_from_json(json) {
            Some(read) =>
              dispatch(
                ProjectTerminalOutput(
                  read.session_id,
                  read.cursor,
                  read.text,
                  read.eof,
                ),
              )
            None =>
              dispatch(
                ProjectTerminalFailed(
                  session_id, "terminal.read: malformed result",
                ),
              )
          }
        Err(message) =>
          dispatch(
            ProjectTerminalFailed(session_id, "terminal.read: " + message),
          )
      }
    }
    ProjectCloseTerminal(session_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TERMINAL_CLOSE,
          @contracts.terminal_close_params(id, session_id),
        ) {
        Ok(_) => dispatch(ProjectNotice("terminal closed"))
        Err(message) => dispatch(ProjectError("terminal.close: " + message))
      }
    }
    ProjectListWorktrees(workspace_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_WORKTREE_LIST,
          @contracts.worktree_list_params(id, workspace_id),
        ) {
        Ok(json) =>
          match @contracts.worktree_list_from_json(json) {
            Ok(records) =>
              dispatch(ProjectWorktrees(workspace_id, records))
            Err(message) => dispatch(ProjectError(message))
          }
        Err(message) => dispatch(ProjectError("worktree.list: " + message))
      }
    }
    ProjectCreateWorktree(workspace_id, branch, path) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_WORKTREE_CREATE,
          @contracts.worktree_create_params(id, workspace_id, branch, path, ""),
        ) {
        Ok(json) =>
          match @contracts.worktree_result_record(json) {
            Ok(record) => dispatch(ProjectWorktreeCreated(record))
            Err(message) => dispatch(ProjectError(message))
          }
        Err(message) => dispatch(ProjectError("worktree.create: " + message))
      }
    }
    AgentProbe(agent_id, mode, command) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_AGENT_PROBE,
          @contracts.agent_probe_params(
            id,
            agent_id,
            mode,
            command,
            [],
            "",
            Map([]),
          ),
        ) {
        Ok(json) =>
          match @contracts.agent_readiness_from_result(json) {
            Ok(readiness) =>
              dispatch(
                AgentNotice(
                  if readiness.ok {
                    "ready: " +
                    readiness.agent_name +
                    " " +
                    readiness.agent_version +
                    " · loadSession " +
                    (if readiness.load_session { "yes" } else { "no" })
                  } else {
                    "not ready: " + readiness.error
                  },
                ),
              )
            Err(message) => dispatch(AgentError(message))
          }
        Err(message) => dispatch(AgentError("agent.probe: " + message))
      }
    }
    AgentStart(agent_id, mode, workspace_id, worktree_id, prompt) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_AGENT_START,
          @contracts.agent_start_params(
            id,
            agent_id,
            mode,
            "",
            [],
            "",
            workspace_id,
            worktree_id,
            prompt,
            4_096,
            Map([]),
          ),
        ) {
        Ok(json) =>
          match @contracts.agent_session_from_result(json) {
            Ok(record) => {
              dispatch(AgentStarted(record))
              enqueue_agent_stream(record.id)
            }
            Err(message) => dispatch(AgentError(message))
          }
        Err(message) => dispatch(AgentError("agent.start: " + message))
      }
    }
    AgentSend(session_id, text) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_AGENT_SEND,
          @contracts.agent_send_params(id, session_id, text),
        ) {
        Ok(_) => dispatch(AgentNotice("prompt sent"))
        Err(message) => dispatch(AgentError("agent.send: " + message))
      }
    }
    AgentStop(session_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_AGENT_STOP,
          @contracts.agent_stop_params(id, session_id),
        ) {
        Ok(_) => dispatch(AgentNotice("session stopped"))
        Err(message) => dispatch(AgentError("agent.stop: " + message))
      }
    }
    AgentResume(session_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_AGENT_RESUME,
          @contracts.agent_resume_params(id, session_id),
        ) {
        Ok(json) =>
          match @contracts.agent_session_from_result(json) {
            Ok(record) => {
              dispatch(AgentStarted(record))
              enqueue_agent_stream(record.id)
            }
            Err(message) => dispatch(AgentError(message))
          }
        Err(message) => dispatch(AgentError("agent.resume: " + message))
      }
    }
    AgentRead(session_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_AGENT_READ,
          @contracts.agent_read_params(id, session_id, 0L),
        ) {
        Ok(json) =>
          match @contracts.agent_read_from_json(json) {
            Some(read) => {
              dispatch(
                AgentStreamState(
                  session_id,
                  read.state,
                  read.stop_reason,
                  read.pending_decision,
                ),
              )
              if read.text != "" {
                dispatch(AgentStreamText(read.cursor, read.text))
              }
              if @contracts.agent_state_is_active(read.state) {
                enqueue_agent_stream(session_id)
              }
            }
            None => dispatch(AgentError("agent.read: malformed result"))
          }
        Err(message) => dispatch(AgentError("agent.read: " + message))
      }
    }
    BotList => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_BOT_LIST,
          @contracts.bot_list_params(id),
        ) {
        Ok(json) =>
          match @contracts.bots_from_result(json) {
            Ok(records) => dispatch(BotsLoaded(records))
            Err(message) => dispatch(BotLoadError("bot.list: " + message))
          }
        Err(message) => dispatch(BotLoadError("bot.list: " + message))
      }
    }
    BotCreate(record) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_BOT_CREATE,
          @contracts.bot_create_params(id, record),
        ) {
        Ok(json) =>
          match @contracts.bot_from_result(json) {
            Ok(created) => dispatch(BotCreated(created))
            Err(message) => dispatch(BotCreateError("bot.create: " + message))
          }
        Err(message) => dispatch(BotCreateError("bot.create: " + message))
      }
    }
    ChatList(project_id, bot_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_CHAT_LIST,
          @contracts.chat_list_params(id, project_id, bot_id),
        ) {
        Ok(json) =>
          match @contracts.chats_from_result(json) {
            Ok(records) => dispatch(ChatsLoaded(records))
            Err(message) => dispatch(ChatError("", "chat.list: " + message))
          }
        Err(message) => dispatch(ChatError("", "chat.list: " + message))
      }
    }
    ChatGet(chat_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_CHAT_GET,
          @contracts.chat_get_params(id, chat_id),
        ) {
        Ok(json) =>
          match @contracts.chat_from_result(json) {
            Ok(detail) => dispatch(ChatOpened(detail))
            Err(message) =>
              dispatch(ChatError(chat_id, "chat.get: " + message))
          }
        Err(message) =>
          dispatch(ChatError(chat_id, "chat.get: " + message))
      }
    }
    ChatMessages(chat_id, after, limit) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_CHAT_MESSAGES,
          @contracts.chat_messages_params(
            id,
            chat_id,
            after=after,
            limit=limit,
          ),
        ) {
        Ok(json) =>
          match @contracts.chat_messages_from_result(json) {
            Ok(records) =>
              dispatch(
                ChatMessagesLoaded(
                  chat_id,
                  records,
                  last_chat_message_id(records),
                  records.length() >= limit.to_int(),
                ),
              )
            Err(message) =>
              dispatch(ChatError(chat_id, "chat.messages: " + message))
          }
        Err(message) =>
          dispatch(ChatError(chat_id, "chat.messages: " + message))
      }
    }
    ChatRead(chat_id, cursor) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_CHAT_READ,
          @contracts.chat_read_params(id, chat_id, cursor),
        ) {
        Ok(json) =>
          match @contracts.chat_read_result_from_json(json) {
            Some(read) => dispatch(ChatReadLoaded(chat_id, read))
            None => dispatch(ChatError(chat_id, "chat.read: malformed result"))
          }
        Err(message) => dispatch(ChatError(chat_id, "chat.read: " + message))
      }
    }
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
      let now_ms = @async.now()
      let now = @contracts.format_rfc3339(now_ms)
      let chat = @contracts.ChatRecord::new(
        id=@contracts.new_chat_id(now_ms),
        org_id~,
        title~,
        created_at=now,
        project_id~,
      )
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_CHAT_CREATE,
          @contracts.chat_create_params(id, chat, bot_id),
        ) {
        Ok(json) =>
          match @contracts.chat_from_result(json) {
            Ok(detail) => {
              dispatch(ChatOpened(detail))
              let mut session_worktree_id = worktree_id
              let mut worktree_failed = false
              if create_worktree {
                if workspace_root.trim() == "" {
                  dispatch(
                    ChatError(
                      "",
                      "chat.worktree.create: workspace root is unavailable",
                    ),
                  )
                  worktree_failed = true
                } else {
                  let branch = default_chat_worktree_branch(detail.chat.id)
                  let path = default_chat_worktree_path(
                    workspace_root,
                    detail.chat.id,
                  )
                  let worktree_request_id = request_id("cmd")
                  match
                    client.call_json(
                      worktree_request_id,
                      @contracts.METHOD_WORKTREE_CREATE,
                      @contracts.worktree_create_params(
                        worktree_request_id,
                        workspace_id,
                        branch,
                        path,
                        "",
                      ),
                    ) {
                    Ok(worktree_json) =>
                      match @contracts.worktree_result_record(worktree_json) {
                        Ok(record) => {
                          session_worktree_id = record.id
                          dispatch(ProjectWorktreeCreated(record))
                        }
                        Err(message) => {
                          dispatch(
                            ChatError(
                              "",
                              "chat.worktree.create: " + message,
                            ),
                          )
                          worktree_failed = true
                        }
                      }
                    Err(message) => {
                      dispatch(
                        ChatError("", "chat.worktree.create: " + message),
                      )
                      worktree_failed = true
                    }
                  }
                }
              }
              if !worktree_failed && agent_id != "" && workspace_id != "" {
                dispatch_chat_session_start(
                  client,
                  detail.chat.id,
                  agent_id,
                  workspace_id,
                  session_worktree_id,
                )
              }
            }
            Err(message) => dispatch(ChatError("", "chat.create: " + message))
          }
        Err(message) => dispatch(ChatError("", "chat.create: " + message))
      }
    }
    ChatAgentSessionStart(chat_id, agent_id, workspace_id, worktree_id) =>
      dispatch_chat_session_start(
        client,
        chat_id,
        agent_id,
        workspace_id,
        worktree_id,
      )
    ChatGitStatus(workspace_id, worktree_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_WORKSPACE_GIT_STATUS,
          @contracts.workspace_git_status_params(
            id,
            workspace_id,
            worktree_id~,
          ),
        ) {
        Ok(json) =>
          match @contracts.git_status_result_value(json) {
            Ok(status) =>
              dispatch(
                ChatGitStatusLoaded(
                  workspace_id,
                  worktree_id,
                  git_status_text(status),
                ),
              )
            Err(message) =>
              dispatch(
                ChatGitReviewFailed(
                  workspace_id,
                  worktree_id,
                  "git status: " + message,
                ),
              )
          }
        Err(message) =>
          dispatch(
            ChatGitReviewFailed(
              workspace_id,
              worktree_id,
              "git status: " + message,
            ),
          )
      }
    }
    ChatGitDiff(workspace_id, path, worktree_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_WORKSPACE_GIT_DIFF,
          @contracts.workspace_git_diff_params(
            id,
            workspace_id,
            path,
            false,
            "",
            worktree_id~,
          ),
        ) {
        Ok(json) =>
          match @contracts.git_diff_result_value(json) {
            Ok(diff) =>
              dispatch(
                ChatGitDiffLoaded(
                  workspace_id,
                  worktree_id,
                  diff.path,
                  if diff.text == "" {
                    "(no diff)"
                  } else if diff.truncated {
                    diff.text + "\n(diff truncated)"
                  } else {
                    diff.text
                  },
                ),
              )
            Err(message) =>
              dispatch(
                ChatGitReviewFailed(workspace_id, worktree_id, "diff: " + message),
              )
          }
        Err(message) =>
          dispatch(
            ChatGitReviewFailed(workspace_id, worktree_id, "diff: " + message),
          )
      }
    }
    ChatSend(chat_id, text) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_CHAT_SEND,
          @contracts.chat_send_params(id, chat_id, text),
        ) {
        Ok(json) =>
          match @contracts.chat_send_result_from_json(json) {
            Some(result) =>
              dispatch(ChatSent(result.message, result.session))
            None => dispatch(ChatError(chat_id, "chat.send: malformed result"))
          }
        Err(message) => dispatch(ChatError(chat_id, "chat.send: " + message))
      }
    }
    ChatStop(chat_id, session_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_CHAT_STOP,
          @contracts.chat_stop_params(id, chat_id, session_id=session_id),
        ) {
        Ok(json) =>
          match @contracts.chat_stop_result_from_json(json) {
            Some(result) =>
              dispatch(ChatStopped(result.session, result.stopped))
            None => dispatch(ChatError(chat_id, "chat.stop: malformed result"))
          }
        Err(message) => dispatch(ChatError(chat_id, "chat.stop: " + message))
      }
    }
    BotAgentList(bot_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_BOT_AGENT_LIST,
          @contracts.bot_agent_list_params(id, bot_id),
        ) {
        Ok(json) =>
          match @contracts.agents_from_result(json) {
            Ok(records) => dispatch(BotAgentsLoaded(bot_id, records))
            Err(message) =>
              dispatch(ChatError("", "bot.agent.list: " + message))
          }
        Err(message) => dispatch(ChatError("", "bot.agent.list: " + message))
      }
    }
    BotAgentCreate(
      bot_id,
      org_id,
      name,
      software,
      launch_kind,
      args,
      command,
    ) => {
      let now_ms = @async.now()
      let binding = @contracts.RuntimeBinding::new(
        software_id=software,
        adapter_id="acp",
        launch_kind~,
        command~,
        args~,
        model_profile="",
        hash="",
      )
      let binding = {
        ..binding,
        hash: @contracts.bots_canonical_hash(binding.to_json()),
      }
      let agent = bot_agent_record_for_create(
        now_ms,
        org_id,
        bot_id,
        name,
        binding,
      )
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_BOT_AGENT_CREATE,
          @contracts.bot_agent_create_params(id, bot_id, agent),
        ) {
        Ok(json) =>
          match @contracts.agent_from_result(json) {
            Ok(record) => {
              dispatch(BotAgentMutated(record))
              dispatch(ChatNotice("Agent created: " + record.name))
            }
            Err(message) =>
              dispatch(ChatError("", "bot.agent.create: " + message))
          }
        Err(message) =>
          dispatch(ChatError("", "bot.agent.create: " + message))
      }
    }
    BotAgentSuspend(agent_id, reason) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_BOT_AGENT_SUSPEND,
          @contracts.bot_agent_suspend_params(id, agent_id, reason),
        ) {
        Ok(json) =>
          match @contracts.agent_from_result(json) {
            Ok(record) => dispatch(BotAgentMutated(record))
            Err(message) =>
              dispatch(ChatError("", "bot.agent.suspend: " + message))
          }
        Err(message) =>
          dispatch(ChatError("", "bot.agent.suspend: " + message))
      }
    }
    BotAgentRetire(agent_id, reason) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_BOT_AGENT_RETIRE,
          @contracts.bot_agent_retire_params(id, agent_id, reason),
        ) {
        Ok(json) =>
          match @contracts.agent_from_result(json) {
            Ok(record) => dispatch(BotAgentMutated(record))
            Err(message) =>
              dispatch(ChatError("", "bot.agent.retire: " + message))
          }
        Err(message) =>
          dispatch(ChatError("", "bot.agent.retire: " + message))
      }
    }
    BotAgentDelete(agent_id, reason) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_BOT_AGENT_DELETE,
          @contracts.bot_agent_delete_params(id, agent_id, reason),
        ) {
        Ok(json) =>
          match @contracts.agent_from_result(json) {
            Ok(record) => dispatch(BotAgentMutated(record))
            Err(message) =>
              dispatch(ChatError("", "bot.agent.delete: " + message))
          }
        Err(message) =>
          dispatch(ChatError("", "bot.agent.delete: " + message))
      }
    }
    ProjectCatalog => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_PROJECT_LIST,
          rpc_params(id, Map([])),
        ) {
        Ok(json) => {
          let object = match @contracts.as_object(json) {
            Some(value) => value
            None => {
              dispatch(ChatError("", "project.list: malformed result"))
              return
            }
          }
          let items = match object.get("projects") {
            Some(@json.Json::Array(values)) => values
            _ => {
              dispatch(ChatError("", "project.list: result has no projects"))
              return
            }
          }
          let records : Array[@contracts.ProjectRecord] = []
          for item in items {
            match @contracts.project_from_json(item) {
              Some(record) => records.push(record)
              None => ()
            }
          }
          dispatch(ProjectCatalogLoaded(records))
        }
        Err(message) => dispatch(ChatError("", "project.list: " + message))
      }
    }
    ProjectMembershipList => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_PROJECT_MEMBERSHIP_LIST,
          @contracts.project_membership_list_params(id),
        ) {
        Ok(json) =>
          match @contracts.project_memberships_from_result(json) {
            Ok(records) => dispatch(ProjectMembershipsLoaded(records))
            Err(message) =>
              dispatch(
                ProjectMembershipError(
                  "project.membership.list: " + message,
                ),
              )
          }
        Err(message) =>
          dispatch(
            ProjectMembershipError("project.membership.list: " + message),
          )
      }
    }
    ProjectMembershipAdd(project_id, bot_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_PROJECT_MEMBERSHIP_ADD,
          @contracts.project_membership_add_params(id, project_id, bot_id),
        ) {
        Ok(json) =>
          match @contracts.project_membership_from_result(json) {
            Ok(record) => dispatch(ProjectMembershipAdded(record))
            Err(message) =>
              dispatch(
                ProjectMembershipError(
                  "project.membership.add: " + message,
                ),
              )
          }
        Err(message) =>
          dispatch(
            ProjectMembershipError("project.membership.add: " + message),
          )
      }
    }
    ProjectMembershipRemove(project_id, bot_id, reason) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_PROJECT_MEMBERSHIP_REMOVE,
          @contracts.project_membership_remove_params(
            id,
            project_id,
            bot_id,
            reason~,
          ),
        ) {
        Ok(json) =>
          match @contracts.project_membership_from_result(json) {
            Ok(record) => dispatch(ProjectMembershipRemoved(record))
            Err(message) =>
              dispatch(
                ProjectMembershipError(
                  "project.membership.remove: " + message,
                ),
              )
          }
        Err(message) =>
          dispatch(
            ProjectMembershipError("project.membership.remove: " + message),
          )
      }
    }
    AgentList => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_AGENT_LIST,
          @contracts.agent_list_params(id, ""),
        ) {
        Ok(json) =>
          match @contracts.agent_sessions_from_result(json) {
            Ok(records) => dispatch(AgentSessions(records))
            Err(message) => dispatch(AgentError(message))
          }
        Err(message) => dispatch(AgentError("agent.list: " + message))
      }
    }
    DecisionList(status) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_DECISION_LIST,
          @contracts.decision_list_params(id, status, ""),
        ) {
        Ok(json) =>
          match @contracts.decision_list_from_result(json) {
            Ok(records) => dispatch(InboxDecisions(records))
            Err(message) => dispatch(AgentError(message))
          }
        Err(message) => dispatch(AgentError("decision.list: " + message))
      }
    }
    DecisionRespond(decision_id, option_id, text, answered_by) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_DECISION_RESPOND,
          @contracts.decision_respond_params(
            id,
            decision_id,
            option_id,
            text,
            answered_by,
          ),
        ) {
        Ok(json) =>
          match @contracts.decision_from_result(json) {
            Ok(record) =>
              dispatch(
                AgentNotice(
                  "decision " +
                  record.id +
                  ": " +
                  record.status +
                  (if record.delivery_error == "" {
                    ""
                  } else {
                    " · " + record.delivery_error
                  }),
                ),
              )
            Err(message) => dispatch(AgentError(message))
          }
        Err(message) => dispatch(AgentError("decision.respond: " + message))
      }
    }
    TaskRefresh(since) => dispatch_task_list(client, since)
    TaskCreate(title, goal, workspace_id, verify_text) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TASK_CREATE,
          rpc_params(id, Map([
            ("title", @contracts.json_string(title)),
            ("goal", @contracts.json_string(goal)),
            (
              "status",
              @contracts.json_string(@contracts.TASK_STATUS_READY),
            ),
            ("workspace_id", @contracts.json_string(workspace_id)),
            ("verify", @contracts.json_string(verify_text)),
          ])),
        ) {
        Ok(json) => {
          let object = match @contracts.as_object(json) {
            Some(value) => value
            None => {
              dispatch(TaskError("task.create: malformed result"))
              return
            }
          }
          match object.get("task") {
            Some(value) =>
              match @contracts.task_from_json(value) {
                Some(record) => {
                  dispatch(
                    TaskNotice("task " + record.id + " · " + record.status),
                  )
                  dispatch(TasksRefresh)
                }
                None => dispatch(TaskError("task.create: corrupt task record"))
              }
            None => dispatch(TaskError("task.create: result has no task"))
          }
        }
        Err(message) => dispatch(TaskError("task.create: " + message))
      }
    }
    RunCreate(task_id, command, machine_id, workspace_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_RUN_CREATE,
          rpc_params(id, Map([
            ("task_id", @contracts.json_string(task_id)),
            ("workspace_id", @contracts.json_string(workspace_id)),
            ("mode", @contracts.json_string(@contracts.RUN_MODE_COMMAND)),
            ("command", @contracts.json_string(command)),
            ("machine_id", @contracts.json_string(machine_id)),
          ])),
        ) {
        Ok(json) => {
          let object = match @contracts.as_object(json) {
            Some(value) => value
            None => {
              dispatch(TaskError("run.create: malformed result"))
              return
            }
          }
          match object.get("run") {
            Some(value) =>
              match @contracts.run_from_json(value) {
                Some(record) => {
                  dispatch(
                    TaskNotice("run " + record.id + " · " + record.status),
                  )
                  dispatch(RunSelect(record.id))
                  dispatch(TasksRefresh)
                }
                None => dispatch(TaskError("run.create: corrupt run record"))
              }
            None => dispatch(TaskError("run.create: result has no run"))
          }
        }
        Err(message) => dispatch(TaskError("run.create: " + message))
      }
    }
    TaskCancel(task_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TASK_CANCEL,
          rpc_params(id, Map([
            ("task_id", @contracts.json_string(task_id)),
          ])),
        ) {
        Ok(_) => {
          dispatch(TaskNotice("task cancelled: " + task_id))
          dispatch(TasksRefresh)
        }
        Err(message) => dispatch(TaskError("task.cancel: " + message))
      }
    }
    RunList(task_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_RUN_LIST,
          rpc_params(id, Map([
            ("task_id", @contracts.json_string(task_id)),
          ])),
        ) {
        Ok(json) =>
          match @contracts.parse_run_list(json) {
            Ok(records) => dispatch(RunsLoaded(records))
            Err(message) => dispatch(TaskError("run.list: " + message))
          }
        Err(message) => dispatch(TaskError("run.list: " + message))
      }
    }
    RunGet(run_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_RUN_GET,
          rpc_params(id, Map([
            ("run_id", @contracts.json_string(run_id)),
          ])),
        ) {
        Ok(json) =>
          match @contracts.parse_run_detail(json) {
            Ok(detail) => dispatch(RunDetailLoaded(detail))
            Err(message) => dispatch(TaskError("run.get: " + message))
          }
        Err(message) => dispatch(TaskError("run.get: " + message))
      }
    }
    RunCancel(run_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_RUN_CANCEL,
          rpc_params(id, Map([
            ("run_id", @contracts.json_string(run_id)),
          ])),
        ) {
        Ok(_) => {
          dispatch(TaskNotice("run cancelled: " + run_id))
          dispatch(TasksRefresh)
        }
        Err(message) => dispatch(TaskError("run.cancel: " + message))
      }
    }
    ArtifactRead(artifact_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_ARTIFACT_READ,
          rpc_params(id, Map([
            ("artifact_id", @contracts.json_string(artifact_id)),
          ])),
        ) {
        Ok(json) => {
          let object = match @contracts.as_object(json) {
            Some(value) => value
            None => {
              dispatch(TaskError("artifact.read: malformed result"))
              return
            }
          }
          let label = match object.get("artifact") {
            Some(value) =>
              match @contracts.artifact_from_json(value) {
                Some(record) => record.kind + " · " + record.uri
                None => artifact_id
              }
            None => artifact_id
          }
          dispatch(
            ArtifactLoaded(
              label,
              @contracts.string_field_or(object, "text", ""),
            ),
          )
        }
        Err(message) => dispatch(TaskError("artifact.read: " + message))
      }
    }
    SearchSessions(query) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_SEARCH_SESSIONS,
          rpc_params(id, Map([
            ("query", @contracts.json_string(query)),
            ("limit", @contracts.json_int(20)),
          ])),
        ) {
        Ok(json) => {
          let hits = match @contracts.parse_search_hits(json) {
            Ok(value) => value
            Err(message) => {
              dispatch(TaskError("search.sessions: " + message))
              return
            }
          }
          let backend = match @contracts.as_object(json) {
            Some(object) => @contracts.string_field_or(object, "backend", "")
            None => ""
          }
          dispatch(SearchLoaded(hits, backend))
        }
        Err(message) => dispatch(TaskError("search.sessions: " + message))
      }
    }
    TeamList => dispatch_team_list(client)
    TeamCockpit(team_id) => dispatch_team_cockpit(client, team_id)
    TeamReviewGet(team_id, plan_id) =>
      dispatch_team_review(client, team_id, plan_id, false, false)
    TeamReviewPrefetch(team_id, plan_id) =>
      dispatch_team_review(client, team_id, plan_id, false, true)
    TeamReviewRequestRpc(team_id, plan_id) =>
      dispatch_team_review(client, team_id, plan_id, true, false)
    TeamDecision(team_id, plan_id, decision_id, option_id, text) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_DECISION_RESPOND,
          @contracts.decision_respond_params(
            id,
            decision_id,
            option_id,
            text,
            "owner",
          ),
        ) {
        Ok(json) =>
          match @contracts.decision_from_result(json) {
            Ok(record) => {
              dispatch(
                TeamNotice(
                  "decision " +
                  record.id +
                  ": " +
                  record.status +
                  (if record.delivery_error == "" {
                    ""
                  } else {
                    " · " + record.delivery_error
                  }),
                ),
              )
              dispatch_team_cockpit(client, team_id)
              if plan_id != "" {
                dispatch_team_review(client, team_id, plan_id, false, true)
              }
            }
            Err(message) => dispatch(TeamError("decision.respond: " + message))
          }
        Err(message) => dispatch(TeamError("decision.respond: " + message))
      }
    }
    HandoffAccept(team_id, handoff_id, expected_hash) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_HANDOFF_ACCEPT,
          rpc_params(
            id,
            Map([
              ("handoff_id", @contracts.json_string(handoff_id)),
              ("expected_hash", @contracts.json_string(expected_hash)),
              ("accepted_by", @contracts.json_string("owner")),
            ]),
          ),
        ) {
        Ok(json) => {
          let label = match @contracts.as_object(json) {
            Some(object) =>
              match object.get("handoff") {
                Some(value) =>
                  match @contracts.handoff_from_json(value) {
                    Some(record) => record.id + " · " + record.status
                    None => handoff_id
                  }
                None => handoff_id
              }
            None => handoff_id
          }
          dispatch(TeamNotice("handoff accepted: " + label))
          dispatch_team_cockpit(client, team_id)
        }
        Err(message) => dispatch(TeamError("handoff.accept: " + message))
      }
    }
    HandoffReject(team_id, handoff_id, reason) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_HANDOFF_REJECT,
          rpc_params(
            id,
            Map([
              ("handoff_id", @contracts.json_string(handoff_id)),
              ("reason", @contracts.json_string(reason)),
              ("rejected_by", @contracts.json_string("owner")),
            ]),
          ),
        ) {
        Ok(json) => {
          let label = match @contracts.as_object(json) {
            Some(object) =>
              match object.get("handoff") {
                Some(value) =>
                  match @contracts.handoff_from_json(value) {
                    Some(record) => record.id + " · " + record.status
                    None => handoff_id
                  }
                None => handoff_id
              }
            None => handoff_id
          }
          dispatch(TeamNotice("handoff rejected: " + label))
          dispatch_team_cockpit(client, team_id)
        }
        Err(message) => dispatch(TeamError("handoff.reject: " + message))
      }
    }
    TeamArchive(team_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TEAM_ARCHIVE,
          rpc_params(
            id,
            Map([("team_id", @contracts.json_string(team_id))]),
          ),
        ) {
        Ok(json) =>
          match parse_team_result(json) {
            Ok(record) => {
              dispatch(TeamOpened(record))
              dispatch(TeamNotice("team archived: " + record.name))
            }
            Err(message) => dispatch(TeamError("team.archive: " + message))
          }
        Err(message) => dispatch(TeamError("team.archive: " + message))
      }
    }
    TeamMergeRetry(team_id, plan_id, plan_version, node_id, decision_id) => {
      let id = request_id("cmd")
      match
        client.call_json(
          id,
          @contracts.METHOD_TEAM_MERGE_RETRY,
          rpc_params(
            id,
            Map([
              ("team_id", @contracts.json_string(team_id)),
              ("plan_id", @contracts.json_string(plan_id)),
              ("plan_version", @contracts.json_int(plan_version)),
              ("node_id", @contracts.json_string(node_id)),
              ("decision_id", @contracts.json_string(decision_id)),
            ]),
          ),
        ) {
        Ok(_) => {
          dispatch(TeamNotice("merge retry queued: " + node_id))
          dispatch_team_cockpit(client, team_id)
        }
        Err(message) => dispatch(TeamError("team.merge.retry: " + message))
      }
    }
  }
  client.close()
}

///|
/// Session ids that need a streaming poll loop. One entry per started or
/// resumed session; the loop ends when the session reaches a terminal state.
let agent_stream_queue : @aqueue.Queue[String] = @aqueue.Queue(kind=Unbounded)

///|
fn enqueue_agent_stream(session_id : String) -> Unit {
  ignore(agent_stream_queue.try_put(session_id) catch { _ => false })
}

///|
async fn dispatch_pending_decisions(client : @client.RpcClient) -> Unit {
  let id = request_id("cmd")
  match
    client.call_json(
      id,
      @contracts.METHOD_DECISION_LIST,
      @contracts.decision_list_params(
        id,
        @contracts.DECISION_STATUS_PENDING,
        "",
      ),
    ) {
    Ok(json) =>
      match @contracts.decision_list_from_result(json) {
        Ok(records) => dispatch(InboxDecisions(records))
        Err(message) => dispatch(AgentError("decision.list: " + message))
      }
    Err(message) => dispatch(AgentError("decision.list: " + message))
  }
}

///|
/// Poll `agent.read` for one session. This is the M4 streaming path: the
/// desktop polls a cursor and appends the delta, while the host keeps the
/// transcript bounded. The loop stops as soon as the host reports a terminal
/// state (stopped/exited/failed).
pub async fn agent_stream_loop(state_dir : String) -> Unit {
  for ;; {
    let session_id = agent_stream_queue.get() catch { _ => return }
    let info = match @client.read_host_info(state_dir) {
      Ok(value) => value
      Err(message) => {
        dispatch(AgentError("host offline: " + message))
        continue
      }
    }
    let client = match @client.connect(info) {
      Ok(value) => value
      Err(message) => {
        dispatch(AgentError("host offline: " + message))
        continue
      }
    }
    let mut cursor = 0L
    let mut last_pending = ""
    let mut active = true
    while active {
      let id = request_id("stream")
      match
        client.call_json(
          id,
          @contracts.METHOD_AGENT_READ,
          @contracts.agent_read_params(id, session_id, cursor),
        ) {
        Ok(json) =>
          match @contracts.agent_read_from_json(json) {
            Some(read) => {
              cursor = read.cursor
              dispatch(
                AgentStreamState(
                  session_id,
                  read.state,
                  read.stop_reason,
                  read.pending_decision,
                ),
              )
              if read.text != "" {
                dispatch(AgentStreamText(read.cursor, read.text))
              }
              if read.pending_decision != last_pending {
                last_pending = read.pending_decision
                dispatch_pending_decisions(client)
              }
              if !@contracts.agent_state_is_active(read.state) {
                active = false
              }
            }
            None => {
              dispatch(AgentError("agent.read: malformed result"))
              active = false
            }
          }
        Err(message) => {
          dispatch(AgentError("agent.read: " + message))
          active = false
        }
      }
      if active {
        @async.sleep(300)
      }
    }
    client.close()
  }
}

///|
/// Background worker: serial command execution. Started beside the MoUI
/// window and the host-link worker; the task group cancels it on exit.
pub async fn machine_command_loop(state_dir : String) -> Unit {
  for ;; {
    let command = machine_command_queue.get() catch { _ => return }
    execute_machine_command(state_dir, command)
  }
}
