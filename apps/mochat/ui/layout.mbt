///|
/// Shell metrics installed from the runtime viewport before a page builds.
/// WeChat desktop is edge-to-edge: a dark rail, a fixed conversation column
/// and a flexible work surface. No island margins.

///|
let ui_window_width : Ref[Double] = Ref(1280.0)

///|
let ui_window_height : Ref[Double] = Ref(800.0)

///|
let ui_rail_width : Double = 64.0

///|
let ui_list_width : Double = 288.0

///|
let ui_header_height : Double = 60.0

///|
let ui_composer_height : Double = 172.0

///|
let ui_detail_width : Double = 280.0

///|
let ui_content_width : Ref[Double] = Ref(928.0)

///|
let ui_conversation_width : Ref[Double] = Ref(648.0)

///|
let ui_detail_visible : Ref[Bool] = Ref(true)

///|
fn ui_apply_shell(width : Double, height : Double, detail_open : Bool) -> Unit {
  let window_width = width.max(960.0)
  let window_height = height.max(600.0)
  let content = (window_width - ui_rail_width).max(480.0)
  let show_detail = detail_open && window_width >= 1120.0
  let detail_extra = if show_detail { 1.0 + ui_detail_width } else { 0.0 }
  ui_window_width.val = window_width
  ui_window_height.val = window_height
  ui_content_width.val = content
  ui_detail_visible.val = show_detail
  ui_conversation_width.val = (content - ui_list_width - 1.0 - detail_extra).max(
    360.0,
  )
}

///|
fn ui_transcript_height() -> Double {
  (ui_window_height.val - ui_header_height - ui_composer_height - 1.0).max(
    200.0,
  )
}

///|
fn ui_bubble_max_width() -> Double {
  (ui_conversation_width.val - 168.0).clamp(min=220.0, max=520.0)
}
