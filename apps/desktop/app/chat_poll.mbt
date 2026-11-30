///|
/// The Chat surface polls `chat.messages` and `chat.read` at 100ms so ACP
/// token chunks paint as a stream instead of four coarse updates per second.
/// The subscription is model-driven, so a route change or a new-Chat draft
/// cancels the timer instead of leaking host reads into another page.
let chat_poll_interval_ms : Int32 = 100

///|
let chat_poll_dispatch : Ref[((Msg) -> Unit)?] = Ref(None)

///|
let chat_poll_generation : Ref[Int32] = Ref(0)

///|
pub fn chat_should_poll(model : Model) -> Bool {
  (model.page == Workroom || float_agent_visible(model)) &&
  !model.composing_new_chat &&
  model.selected_chat != "" &&
  model.chat_messages_chat == model.selected_chat &&
  model.chat_get_chat == "" &&
  model.chat_messages_loaded
}

///|
pub async fn chat_poll_loop() -> Unit {
  for ;; {
    @async.sleep(chat_poll_interval_ms)
    match chat_poll_dispatch.val {
      Some(dispatch) => dispatch(ChatPoll)
      None => ()
    }
  }
}

///|
/// The typewriter reveal repaints at 50ms while the newest answer or its
/// reasoning still has characters left to show. This keeps a host that batches
/// its output visually streaming, and it stops once both are fully on screen.
let chat_reveal_interval_ms : Int32 = 50

///|
let chat_reveal_dispatch : Ref[((Msg) -> Unit)?] = Ref(None)

///|
let chat_reveal_generation : Ref[Int32] = Ref(0)

///|
pub fn chat_should_reveal(model : Model) -> Bool {
  (model.page == Workroom || float_agent_visible(model)) &&
  !model.composing_new_chat &&
  (chat_reveal_incomplete(model) || chat_thinking_reveal_incomplete(model))
}

///|
pub async fn chat_reveal_loop() -> Unit {
  for ;; {
    @async.sleep(chat_reveal_interval_ms)
    match chat_reveal_dispatch.val {
      Some(dispatch) => dispatch(ChatRevealTick)
      None => ()
    }
  }
}

///|
fn chat_poll_subscription(model : Model) -> @moui.Subscription[Msg] {
  if !chat_should_poll(model) {
    return @moui.Subscription::none()
  }
  @moui.Subscription::timer(
    key="chat-cursor-poll",
    label="Poll selected Chat transcript",
    start=dispatch => {
      let generation = chat_poll_generation.val + 1
      chat_poll_generation.val = generation
      chat_poll_dispatch.val = Some(dispatch)
      Some(fn() {
        // A stale unmount must not clear the dispatch owned by the next Chat.
        if chat_poll_generation.val == generation {
          chat_poll_dispatch.val = None
        }
      })
    },
  )
}

///|
fn chat_reveal_subscription(model : Model) -> @moui.Subscription[Msg] {
  if !chat_should_reveal(model) {
    return @moui.Subscription::none()
  }
  @moui.Subscription::timer(
    key="chat-reveal",
    label="Reveal the streaming Chat answer",
    start=dispatch => {
      let generation = chat_reveal_generation.val + 1
      chat_reveal_generation.val = generation
      chat_reveal_dispatch.val = Some(dispatch)
      Some(fn() {
        // A stale unmount must not clear the dispatch owned by the next Chat.
        if chat_reveal_generation.val == generation {
          chat_reveal_dispatch.val = None
        }
      })
    },
  )
}
