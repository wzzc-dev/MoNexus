///|
/// Transcript content height measured during the last layout pass. The
/// transcript scroll view needs it to request its bottom offset; MoUI computes
/// scroll geometry during layout, so the value is published here for the next
/// view build instead of being estimated from text metrics.
let chat_measure_chat : Ref[String] = Ref("")

///|
let chat_measure_height : Ref[Double] = Ref(0.0)

///|
pub fn chat_measured_content_height(chat_id : String) -> Double {
  if chat_id == "" || chat_measure_chat.val != chat_id {
    0.0
  } else {
    chat_measure_height.val
  }
}

///|
pub fn chat_publish_measured_content(
  chat_id : String,
  height : Double,
) -> Unit {
  chat_measure_chat.val = chat_id
  chat_measure_height.val = height
}

///|
/// Passthrough wrapper that records the measured height of the Chat
/// transcript. It has no visual effect; the scroll view above it owns clipping
/// and the viewport offset.
priv struct ChatThreadMeasure {
  chat_id : String
}

///|
impl @core.ViewNode for ChatThreadMeasure with fn identity(self) {
  @core.ViewIdentity::new(
    kind="monexus.chat.thread-measure",
    key=Some(self.chat_id),
  )
}

///|
impl @core.ViewNode for ChatThreadMeasure with fn layout(self, context) {
  let child_size = match context.child_sizes.get(0) {
    Some(size) => size
    None => @core.Size::new(width=0.0, height=0.0)
  }
  chat_publish_measured_content(self.chat_id, child_size.height)
  @core.ViewLayoutResult::new(
    size=child_size,
    child_frames=[
      @core.Rect::new(
        x=0.0,
        y=0.0,
        width=child_size.width,
        height=child_size.height,
      ),
    ],
  )
}
