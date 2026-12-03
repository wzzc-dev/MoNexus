///|
/// Dispatch captured during init so the host-link worker can feed messages
/// into the TEA loop from a background async task. The desktop is a single
/// window per process, so one module-level cell is sufficient for M1.
let dispatch_cell : Ref[((Msg) -> Unit)?] = Ref(None)

///|
pub fn dispatch_ready() -> Bool {
  match dispatch_cell.val {
    Some(_) => true
    None => false
  }
}

///|
/// Program built from environment preferences only. Tests and screenshot
/// scenes use this; the desktop entry point uses `program_with_preferences`
/// with the resolved saved choices.
pub fn program() -> @moui.Program[Model, Msg] {
  program_with_preferences(
    startup_theme_from_env(),
    startup_language_from_env(),
  )
}

///|
pub fn program_with_startup(startup : StartupTheme) -> @moui.Program[Model, Msg] {
  program_with_preferences(startup, startup_language_from_env())
}

///|
pub fn program_with_preferences(
  startup : StartupTheme,
  language : StartupLanguage,
) -> @moui.Program[Model, Msg] {
  @moui.Program::new_with_environment(
    init=() => {
      (
        Model::new_with_preferences(startup, language),
        @moui.Effect::batch([
          @moui.Effect::run(
            key="host-link-dispatch",
            kind="host-link",
            label="Capture UI dispatch for the host link",
            run=dispatch => dispatch_cell.val = Some(dispatch),
          ),
          @moui.Effect::run(
            key="float-workspace-restore",
            kind="float-workspace",
            label="Restore the floating workspace notes",
            run=dispatch => float_capture_dispatch(dispatch),
          ),
        ]),
      )
    },
    update=(model, msg) => {
      let (next, commands) = update_full(model, msg)
      let effects : Array[@moui.Effect[Msg]] = []
      if !commands.is_empty() {
        effects.push(
          @moui.Effect::run(
            key="machine-commands",
            kind="machine-command",
            label="Queue machine command",
            run= _dispatch => {
              for command in commands {
                enqueue_machine_command(command)
              }
            },
          ),
        )
      }
      match msg {
        SetTheme(mode) =>
          effects.push(
            @moui.Effect::run(
              key="theme-preference",
              kind="theme-preference",
              label="Persist appearance choice",
              run= _dispatch => enqueue_theme_choice(mode),
            ),
          )
        SetLanguage(lang) =>
          effects.push(
            @moui.Effect::run(
              key="language-preference",
              kind="language-preference",
              label="Persist language choice",
              run= _dispatch => enqueue_language_choice(lang),
            ),
          )
        FloatNoteContentDraft(_)
        | FloatNoteTitleDraft(_)
        | FloatNoteEdit(_, _)
        | FloatNoteCommand(_, _)
        | FloatNewNote
        | ToggleFloatWorkspace
        | CloseFloatWorkspace
        | FloatSelectTab(_)
        | FloatCloseTab(_)
        | FloatNewAgent
        | FloatNewTerminal
        | FloatMenu(_)
        | FloatHeaderDrag(_, _, _)
        | FloatResizeDrag(_, _, _) => {
          let requests = float_persist_requests(next.float, msg)
          if !requests.is_empty() {
            effects.push(
              @moui.Effect::run(
                key="float-workspace-persist",
                kind="float-workspace",
                label="Persist floating workspace state",
                run= _dispatch => {
                  for request in requests {
                    match request {
                      FloatNoteRequest(write) => enqueue_float_note(write)
                      FloatStateRequest(text) => enqueue_float_state(text)
                      FloatRestoreRequest => enqueue_float_restore()
                    }
                  }
                },
              ),
            )
          }
        }
        _ => ()
      }
      let effect = if effects.is_empty() {
        @moui.Effect::none()
      } else if effects.length() == 1 {
        effects[0]
      } else {
        @moui.Effect::batch(effects)
      }
      (next, effect)
    },
    view=(model, environment) => view(model, environment),
    subscriptions=fn(model) {
      @moui.Subscription::batch([
        terminal_poll_subscription(model),
        chat_poll_subscription(model),
        chat_reveal_subscription(model),
      ])
    },
  ).with_commands(commands=model => {
    let commands : Array[@core.ProgramCommand[Msg]] = []
    if terminal_surface_focused(model) {
      commands.push(
        @core.ProgramCommand::new(
          command=@core.ActionCommand::new(
            intent=@core.Interrupt,
            label=tr(model.lang, "Interrupt terminal", "中断终端"),
            shortcut=Some(
              @core.KeyboardShortcut::new(
                key="c",
                modifiers=@core.KeyModifiers::new(control=true),
              ),
            ),
            description=tr(
              model.lang,
              "Send Ctrl+C to the focused terminal.",
              "向当前终端发送 Ctrl+C。",
            ),
          ),
          message=ProjectTerminalStop,
        ),
      )
    }
    for command in float_note_formatting_commands(model) {
      commands.push(command)
    }
    for command in team_cockpit_commands(model) {
      commands.push(command)
    }
    for command in shell_shortcut_commands(model) {
      commands.push(command)
    }
    commands
  })
}

///|
/// Shell shortcuts advertised in the top bar. Both the macOS meta chord and
/// the Windows/Linux control chord dispatch the same action, matching the
/// other global commands in this package.
pub fn shell_shortcut_commands(
  model : Model,
) -> Array[@core.ProgramCommand[Msg]] {
  let commands : Array[@core.ProgramCommand[Msg]] = []
  let shortcuts : Array[@core.KeyModifiers] = [
    @core.KeyModifiers::new(meta=true),
  ]
  if !terminal_surface_focused(model) {
    // Ctrl+N and Ctrl+K are terminal control bytes. Keep the Windows/Linux
    // chords for the shell, but let a focused PTY receive them unchanged.
    shortcuts.push(@core.KeyModifiers::new(control=true))
  }
  for modifiers in shortcuts {
    commands.push(
      @core.ProgramCommand::new(
        command=@core.ActionCommand::new(
          intent=@core.Activate,
          label=tr(model.lang, "New Chat", "新对话"),
          shortcut=Some(@core.KeyboardShortcut::new(key="n", modifiers~)),
          group=tr(model.lang, "Navigation", "导航"),
          description=tr(
            model.lang,
            "Start a new chat.",
            "开始一段新对话。",
          ),
        ),
        message=NewChat,
      ),
    )
    commands.push(
      @core.ProgramCommand::new(
        command=@core.ActionCommand::new(
          intent=@core.Activate,
          label=tr(model.lang, "Search", "搜索"),
          shortcut=Some(@core.KeyboardShortcut::new(key="k", modifiers~)),
          group=tr(model.lang, "Navigation", "导航"),
          description=tr(
            model.lang,
            "Open search.",
            "打开搜索。",
          ),
        ),
        message=SelectPage(Search),
      ),
    )
  }
  commands.push(
    @core.ProgramCommand::new(
      command=@core.ActionCommand::new(
        intent=@core.Activate,
        label=tr(model.lang, "Toggle Floating Workspace", "切换浮岛"),
        shortcut=Some(
          @core.KeyboardShortcut::new(
            key="Space",
            modifiers=@core.KeyModifiers::new(alt=true),
          ),
        ),
        group=tr(model.lang, "Navigation", "导航"),
        description=tr(
          model.lang,
          "Open or close the floating workspace.",
          "打开或关闭浮岛工作区。",
        ),
      ),
      message=ToggleFloatWorkspace,
    ),
  )
  commands
}

///|
/// Keyboard path for the Team cockpit: Cmd/Ctrl+1 and Cmd/Ctrl+2 switch
/// Plan / Work & Review, and Escape closes the Review sheet. Commands are
/// scoped to the Team cockpit so they never shadow the rest of the shell.
pub fn team_cockpit_commands(
  model : Model,
) -> Array[@core.ProgramCommand[Msg]] {
  let commands : Array[@core.ProgramCommand[Msg]] = []
  if model.page != Manage ||
    model.manage_tab != ManageTeams ||
    model.team.selected == "" {
    return commands
  }
  if model.team.review_open {
    commands.push(
      @core.ProgramCommand::new(
        command=@core.ActionCommand::new(
          intent=@core.Activate,
          label=tr(model.lang, "Close Review", "关闭审阅"),
          shortcut=Some(
            @core.KeyboardShortcut::new(key="Escape"),
          ),
          description=tr(
            model.lang,
            "Close the Team Review sheet and return to the cockpit.",
            "关闭协作组审阅面板并返回工作台。",
          ),
        ),
        message=TeamReviewOpen(false),
      ),
    )
  }
  let shortcuts : Array[@core.KeyModifiers] = [
    @core.KeyModifiers::new(meta=true),
    @core.KeyModifiers::new(control=true),
  ]
  for modifiers in shortcuts {
    commands.push(
      @core.ProgramCommand::new(
        command=@core.ActionCommand::new(
          intent=@core.Activate,
          label=tr(model.lang, "Team Plan tab", "协作组计划页"),
          shortcut=Some(@core.KeyboardShortcut::new(key="1", modifiers~)),
          description=tr(
            model.lang,
            "Switch the Team cockpit to Plan.",
            "切换到协作组计划页。",
          ),
        ),
        message=TeamTabSelect(TeamPlan),
      ),
    )
    commands.push(
      @core.ProgramCommand::new(
        command=@core.ActionCommand::new(
          intent=@core.Activate,
          label=tr(model.lang, "Team Work & Review tab", "协作组工作与审阅页"),
          shortcut=Some(@core.KeyboardShortcut::new(key="2", modifiers~)),
          description=tr(
            model.lang,
            "Switch the Team cockpit to Work & Review.",
            "切换到协作组工作与审阅页。",
          ),
        ),
        message=TeamTabSelect(TeamWorkReview),
      ),
    )
  }
  commands
}

///|
/// Bold and italic shortcuts stay scoped to the visible Note tab. Both the
/// macOS meta chord and the Windows/Linux control chord dispatch the same
/// formatting transaction.
pub fn float_note_formatting_commands(
  model : Model,
) -> Array[@core.ProgramCommand[Msg]] {
  let commands : Array[@core.ProgramCommand[Msg]] = []
  if model.float.open && float_active_kind(model.float) is Some(FloatNote) {
    match float_active_note(model.float) {
      Some(note) => {
        let shortcuts : Array[@core.KeyModifiers] = [
          @core.KeyModifiers::new(meta=true),
          @core.KeyModifiers::new(control=true),
        ]
        let formatting : Array[
          (String, String, @richtext.MarkdownEditorCommand),
        ] = [
          (
            tr(model.lang, "Bold", "粗体"),
            "b",
            @richtext.MarkdownEditorCommand::Bold,
          ),
          (
            tr(model.lang, "Italic", "斜体"),
            "i",
            @richtext.MarkdownEditorCommand::Italic,
          ),
        ]
        for item in formatting {
          let (label, key, command) = item
          for modifiers in shortcuts {
            commands.push(
              @core.ProgramCommand::new(
                command=@core.ActionCommand::new(
                  intent=@core.Activate,
                  label~,
                  shortcut=Some(@core.KeyboardShortcut::new(key~, modifiers~)),
                  group=tr(model.lang, "Note formatting", "笔记格式"),
                ),
                message=FloatNoteCommand(note.id, command),
              ),
            )
          }
        }
      }
      None => ()
    }
  }
  commands
}
