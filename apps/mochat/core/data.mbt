///|
fn bot_msg(
  id : String,
  sender : String,
  text : String,
  time : String,
) -> Message {
  {
    id,
    from: Bot,
    sender,
    text,
    time,
    kind: Plain,
    file_name: "",
    file_meta: "",
  }
}

///|
fn owner_msg(id : String, text : String, time : String) -> Message {
  {
    id,
    from: Owner,
    sender: "王自成",
    text,
    time,
    kind: Plain,
    file_name: "",
    file_meta: "",
  }
}

///|
fn system_msg(id : String, text : String, time : String) -> Message {
  {
    id,
    from: System,
    sender: "",
    text,
    time,
    kind: Plain,
    file_name: "",
    file_meta: "",
  }
}

///|
fn file_msg(
  id : String,
  sender : String,
  file_name : String,
  file_meta : String,
  time : String,
) -> Message {
  { id, from: Bot, sender, text: "", time, kind: File, file_name, file_meta, }
}

///|
fn agent(
  id : String,
  name : String,
  role : String,
  state : String,
) -> AgentInfo {
  { id, name, role, state, }
}

///|
fn demo_bots() -> Array[Bot] {
  [
    {
      id: "bot_assistant",
      name: "墨枢小助手",
      handle: "@monexus/assistant",
      role: "团队调度员",
      signature: "把复杂的事拆成可验证的小步。",
      state: "online",
      avatar_tone: 0,
      projects: ["prj_monexus", "prj_mochat"],
      agents: [
        agent("agt_dispatch", "调度员", "team-orchestrator", "active"),
        agent("agt_review", "评审员", "review", "idle"),
      ],
      last_active: "刚刚",
    },
    {
      id: "bot_coder",
      name: "代码官",
      handle: "@monexus/coder",
      role: "工程实现",
      signature: "小步提交，先把测试跑绿。",
      state: "working",
      avatar_tone: 1,
      projects: ["prj_monexus", "prj_moui", "prj_mochat"],
      agents: [
        agent("agt_coder", "主程", "coding", "working"),
        agent("agt_reviewer", "代码审查", "review", "idle"),
      ],
      last_active: "2 分钟前",
    },
    {
      id: "bot_researcher",
      name: "研究员",
      handle: "@monexus/research",
      role: "调研与文档",
      signature: "先把事实写下来，再下结论。",
      state: "idle",
      avatar_tone: 3,
      projects: ["prj_monexus", "prj_moui"],
      agents: [
        agent("agt_reader", "资料员", "research", "idle"),
        agent("agt_analyst", "分析员", "analysis", "idle"),
      ],
      last_active: "昨天",
    },
    {
      id: "bot_ops",
      name: "运维官",
      handle: "@monexus/ops",
      role: "构建与机器",
      signature: "让每台机器都保持可复现。",
      state: "offline",
      avatar_tone: 5,
      projects: ["prj_monexus"],
      agents: [
        agent("agt_build", "构建员", "build", "idle"),
        agent("agt_probe", "机器巡检", "probe", "offline"),
      ],
      last_active: "3 小时前",
    },
  ]
}

///|
fn demo_projects() -> Array[Project] {
  [
    {
      id: "prj_monexus",
      name: "MoNexus 墨枢",
      description: "AI Organization Workspace · Team Lite",
      repo: "wzzc-dev/MoNexus",
      state: "active",
      progress: 72,
    },
    {
      id: "prj_moui",
      name: "MoUI",
      description: "多平台 MoonBit 声明式 GUI 框架",
      repo: "wzzc-dev/MoUI",
      state: "active",
      progress: 88,
    },
    {
      id: "prj_mochat",
      name: "MoChat",
      description: "微信风 MoNexus 工作台",
      repo: "wzzc-dev/MoChat",
      state: "active",
      progress: 24,
    },
  ]
}

///|
fn demo_tasks() -> Array[TaskRow] {
  [
    {
      id: "T-118",
      title: "Gate 0B 阻断项复核",
      state: "waiting",
      owner: "王自成",
      priority: "high",
      due: "今天",
    },
    {
      id: "T-121",
      title: "S4c bots store 测试复位",
      state: "working",
      owner: "代码官",
      priority: "high",
      due: "今天",
    },
    {
      id: "T-124",
      title: "远端运行时重连场景说明",
      state: "working",
      owner: "研究员",
      priority: "medium",
      due: "明天",
    },
    {
      id: "T-127",
      title: "build-box acceptance 复跑",
      state: "running",
      owner: "运维官",
      priority: "medium",
      due: "今天",
    },
    {
      id: "T-132",
      title: "MoChat 会话列表与气泡样式",
      state: "done",
      owner: "墨枢小助手",
      priority: "low",
      due: "周五",
    },
  ]
}

///|
fn demo_inbox() -> Array[InboxRow] {
  [
    {
      id: "ib_1",
      title: "Gate 0B 验收需要你批准",
      source: "墨枢小助手",
      time: "10:12",
      unread: true,
    },
    {
      id: "ib_2",
      title: "S4c 证据已更新，等待复核",
      source: "代码官",
      time: "09:48",
      unread: true,
    },
    {
      id: "ib_3",
      title: "build-box 磁盘告警已恢复",
      source: "运维官",
      time: "昨天",
      unread: false,
    },
    {
      id: "ib_4",
      title: "MoUI 0.10.7 已发布到 mooncakes",
      source: "系统",
      time: "昨天",
      unread: false,
    },
  ]
}

///|
fn demo_machines() -> Array[MachineRow] {
  [
    {
      id: "m_local",
      name: "本地机器",
      platform: "Linux x86_64",
      state: "online",
      detail: "这是 MoChat 正在运行的机器",
    },
    {
      id: "m_build",
      name: "build-box",
      platform: "Ubuntu 24.04 · 16 cores",
      state: "online",
      detail: "CI、acceptance 与打包",
    },
    {
      id: "m_mac",
      name: "mac-mini",
      platform: "macOS 15 · Apple Silicon",
      state: "offline",
      detail: "上次在线 2 小时前",
    },
  ]
}

///|
fn demo_chats() -> Array[Chat] {
  [
    {
      id: "cht_assistant",
      bot_id: "bot_assistant",
      title: "墨枢小助手",
      subtitle: "assistant",
      kind: Direct,
      unread: 2,
      pinned: true,
      last_message: "需要我现在把修复分支开出来吗？",
      last_time: "10:42",
      avatar_tone: 0,
      members: [],
      messages: [
        bot_msg(
          "m1", "墨枢小助手", "早上好，王。今天的收件箱有 3 条需要你确认的事项，我已经按项目分好了。",
          "今天 09:41",
        ),
        system_msg("m2", "你拍了拍 墨枢小助手", ""),
        bot_msg(
          "m3", "墨枢小助手", "Team Lite 的 Gate 0B 还没有严格通过。S4c 的证据已经整理到 docs/dogfood-team-lite-s4c.md。",
          "",
        ),
        owner_msg("m4", "先把阻断项列出来，晚点我看。", ""),
        file_msg(
          "m5", "墨枢小助手", "gate0b-blockers.md", "4 项 · 2.1 KB", "",
        ),
        bot_msg(
          "m6", "墨枢小助手", "已列出 4 个阻断项，最要紧的是远端运行时的重连竞态。",
          "",
        ),
        bot_msg(
          "m7", "墨枢小助手", "需要我现在把修复分支开出来吗？",
          "10:42",
        ),
      ],
    },
    {
      id: "cht_team",
      bot_id: "bot_assistant",
      title: "Team Lite 交付组",
      subtitle: "4 位成员",
      kind: Group,
      unread: 1,
      pinned: true,
      last_message: "墨枢小助手：Gate 0B 仍待 owner 复核。",
      last_time: "10:31",
      avatar_tone: 2,
      members: ["bot_assistant", "bot_coder", "bot_researcher", "bot_ops"],
      messages: [
        system_msg(
          "t1", "你邀请 代码官、研究员、运维官 加入了协作组",
          "今天 09:55",
        ),
        bot_msg(
          "t2", "墨枢小助手", "今天的计划是收敛 S4c 证据，然后把 Gate 0B 的阻断项清零。",
          "",
        ),
        bot_msg(
          "t3", "代码官", "我负责 CI 和 bots store 的测试复位。", "",
        ),
        bot_msg(
          "t4", "研究员", "我补 runtime 重连的场景说明。", "",
        ),
        bot_msg(
          "t5", "运维官", "我在 build-box 上复跑 acceptance。", "",
        ),
        system_msg("t6", "计划已更新 · 3/5 完成", "10:24"),
        bot_msg(
          "t7", "墨枢小助手", "Gate 0B 仍待 owner 复核，今天不宣称通过。",
          "10:31",
        ),
      ],
    },
    {
      id: "cht_coder",
      bot_id: "bot_coder",
      title: "代码官",
      subtitle: "coding",
      kind: Direct,
      unread: 1,
      pinned: false,
      last_message: "收到，分支 wzzc-dev/s4c-fix 已准备好。",
      last_time: "10:18",
      avatar_tone: 1,
      members: [],
      messages: [
        bot_msg(
          "c1", "代码官", "S4c 的 CI 修复已经通过本地测试，moon test 全绿。",
          "今天 10:02",
        ),
        bot_msg(
          "c2", "代码官", "PR 还没开，等你确认要不要走 Gate 0B 的验收分支。",
          "",
        ),
        owner_msg("c3", "开吧，按最小改动来。", ""),
        bot_msg(
          "c4", "代码官", "收到，分支 wzzc-dev/s4c-fix 已准备好。",
          "10:18",
        ),
      ],
    },
    {
      id: "cht_researcher",
      bot_id: "bot_researcher",
      title: "研究员",
      subtitle: "research",
      kind: Direct,
      unread: 0,
      pinned: false,
      last_message: "结论是：配对 Runtime 的持久化要等 V0.2。",
      last_time: "昨天",
      avatar_tone: 3,
      members: [],
      messages: [
        bot_msg(
          "r1", "研究员", "多机器运行时那篇笔记我放到项目文档里了。",
          "昨天 18:20",
        ),
        bot_msg(
          "r2", "研究员", "结论是：配对 Runtime 的持久化要等 V0.2，V0.1 只做重连。",
          "",
        ),
      ],
    },
    {
      id: "cht_ops",
      bot_id: "bot_ops",
      title: "运维官",
      subtitle: "ops",
      kind: Direct,
      unread: 0,
      pinned: false,
      last_message: "build-box 的磁盘清理完成，腾出 42 GB。",
      last_time: "昨天",
      avatar_tone: 5,
      members: [],
      messages: [
        bot_msg(
          "o1", "运维官", "build-box 的磁盘清理完成，腾出 42 GB。",
          "昨天 16:04",
        ),
      ],
    },
  ]
}

///|
pub fn demo_model() -> Model {
  {
    page: Chats,
    theme: Light,
    chats: demo_chats(),
    bots: demo_bots(),
    projects: demo_projects(),
    tasks: demo_tasks(),
    task_search: "",
    task_filter: All,
    task_sort: Due,
    task_search_open: false,
    task_menu_open: false,
    inbox: demo_inbox(),
    machines: demo_machines(),
    selected_chat: "cht_assistant",
    selected_bot: "bot_assistant",
    search: "",
    contact_search: "",
    draft: "",
    detail_open: false,
    hovered_row: "",
    discover_tab: Tasks,
    toast: "",
    host_online: false,
    scroll_offset: 100000.0,
    scroll_request_id: 1,
  }
}
