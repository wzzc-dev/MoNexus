///|
/// Shell metrics and shared widgets.
///
/// The design contract is an 8pt outer margin, 8pt island gap, 224pt sidebar,
/// 44pt top bar and 20pt status bar. The main island keeps the 1032pt cap on
/// wide windows and contracts to the remaining width on the owner's 1248pt
/// window, so no right-hand control or rail is lost at the window edge. Views
/// never re-derive these values; they read the metrics installed from the
/// runtime viewport by `view`.

///|
let ui_window_width : Ref[Double] = Ref(1280.0)

///|
let ui_window_height : Ref[Double] = Ref(800.0)

///|
let ui_margin : Double = 8.0

///|
let ui_gap : Double = 8.0

///|
let ui_island_radius : Double = 10.0

///|
let ui_sidebar_width : Double = 224.0

///|
let ui_sidebar_height : Ref[Double] = Ref(784.0)

///|
let ui_main_width : Ref[Double] = Ref(1032.0)

///|
let ui_main_height : Ref[Double] = Ref(784.0)

///|
let ui_topbar_height : Double = 44.0

///|
let ui_statusbar_height : Double = 20.0

///|
let ui_body_padding : Ref[Double] = Ref(20.0)

///|
let ui_body_width : Double = 992.0

///|
let ui_scroll_height : Ref[Double] = Ref(712.0)

///|
/// Install the shell metrics for one viewport. The sidebar stays at its 224pt
/// contract; the main island takes the rest of the width up to the 1032pt
/// design cap. Page content keeps its 992pt rhythm, with the horizontal gutter
/// tightening from 20pt to 8pt only when the window is narrower than 1280pt.
fn ui_apply_shell(width : Double, height : Double) -> Unit {
  let window_width = width.max(960.0)
  let window_height = height.max(640.0)
  let main_width = (window_width - ui_sidebar_width - 16.0)
    .min(1032.0)
    .max(720.0)
  let main_height = (window_height - 2.0 * ui_margin).max(560.0)
  let body_padding = ((main_width - 992.0) / 2.0).clamp(min=8.0, max=20.0)
  ui_window_width.val = window_width
  ui_window_height.val = window_height
  ui_main_width.val = main_width
  ui_main_height.val = main_height
  ui_sidebar_height.val = main_height
  ui_scroll_height.val = (main_height -
  ui_topbar_height -
  ui_statusbar_height -
  2.0).max(0.0)
  ui_body_padding.val = body_padding
}

///|
/// Top-bar control rhythm. Search, floating workspace and overflow actions
/// share one 26pt height and a 7pt cluster gap so the strip reads as one
/// deliberate action group on every route.
let ui_top_control_height : Double = 26.0

///|
let ui_top_action_gap : Double = 7.0

///|
let ui_top_search_width : Double = 184.0

///|
let ui_top_search_inner_width : Double = 168.0

///|
let ui_top_float_width : Double = 120.0

///|
let ui_top_float_inner_width : Double = 104.0

///|
let ui_top_overflow_gap : Double = 3.0

///|
let ui_top_crumb_width : Double = 430.0

///|
let ui_top_refresh_width : Double = 64.0

///|
/// One-pixel hairline border helper.
fn ui_edge(color : @core.Color) -> @core.BorderStyle {
  ui_border_style(color, 1.0)
}

///|
/// Island card: surface fill, hairline edge, shared radius.
fn ui_panel(
  child : @moui.View[Msg],
  width? : Double,
  height? : Double,
  fill? : @core.Color,
) -> @moui.View[Msg] {
  @views.container(
    child,
    width?,
    height?,
    background=fill.unwrap_or(ui_surface()),
    corner_radius=ui_island_radius,
    border=Some(ui_edge(ui_border())),
    padding=0.0,
  )
}

///|
/// Content card inside a page: surface fill, softer edge, 10pt radius.
fn ui_card(
  children : Array[@moui.View[Msg]],
  padding~ : Double = 16.0,
  width? : Double,
) -> @moui.View[Msg] {
  // Pin the inner column to the card's content width: ContainerBox centres its
  // child, so an unpinned column would drift to the middle of wide cards.
  let inner = match width {
    Some(w) =>
      @views.column(children, spacing=10.0).frame(
        width=(w - 2.0 * padding).max(0.0),
      )
    None => @views.column(children, spacing=10.0)
  }
  @views.container(
    @views.padding(inner, padding),
    width?,
    background=ui_surface(),
    corner_radius=5.0,
    border=Some(ui_edge(ui_border_soft())),
    padding=0.0,
  )
}

///|
/// Section label: 11pt semibold muted. Sits above a list or inside a card head.
fn ui_section(value : String) -> @moui.View[Msg] {
  @views.text(value, align=@core.TextAlign::TextStart)
  .font(ui_font(11.0, 600))
  .foreground(ui_muted())
}

///|
/// Small field label, 11pt muted.
fn ui_field_label(value : String) -> @moui.View[Msg] {
  @views.text(value, align=@core.TextAlign::TextStart)
  .font(ui_font(11.0, 400))
  .foreground(ui_muted())
}

///|
/// Muted supporting copy.
fn ui_meta(value : String) -> @moui.View[Msg] {
  @views.text(value, align=@core.TextAlign::TextStart)
  .font(ui_font(11.0, 400))
  .foreground(ui_muted())
}

///|
fn ui_muted_wrapped(value : String, width : Double) -> @moui.View[Msg] {
  @views.text(value, width~, align=@core.TextAlign::TextStart, wrap=true)
  .font(ui_font(12.0, 400))
  .foreground(ui_muted())
}

///|
/// List / card row title.
fn ui_row_title(value : String) -> @moui.View[Msg] {
  @views.text(value, align=@core.TextAlign::TextStart)
  .font(ui_font(14.0, 600))
  .foreground(ui_text_color())
}

///|
/// Wrapping row title pinned to a width so long names never push the row's
/// trailing actions off the island.
fn ui_row_title_wrapped(value : String, width : Double) -> @moui.View[Msg] {
  @views.text(value, width~, align=@core.TextAlign::TextStart, wrap=true)
  .font(ui_font(14.0, 600))
  .foreground(ui_text_color())
}

///|
/// Page title in the top bar.
fn ui_page_title(value : String) -> @moui.View[Msg] {
  @views.text(value, align=@core.TextAlign::TextStart)
  .font(ui_font(15.0, 600))
  .foreground(ui_text_color())
}

///|
/// Home hero.
fn ui_hero(value : String) -> @moui.View[Msg] {
  @views.text(value, align=@core.TextAlign::TextStart)
  .font(ui_font(22.0, 600))
  .foreground(ui_text_color())
}

///|
/// Monospace id/meta text. Ids never compete with the row title.
fn ui_mono(value : String, size : Double) -> @moui.View[Msg] {
  @views.text(value, align=@core.TextAlign::TextStart)
  .font(mono_font(size, 400))
  .foreground(ui_dim())
}

///|
/// Approximate one character's advance in ems. The shell cannot call the text
/// system while composing a view, so truncation uses a deliberately
/// conservative split: CJK/fullwidth glyphs take a full em, ASCII takes a
/// little over half, and the remaining scripts sit between. The result is an
/// honest ellipsis instead of the hard glyph clipping a fixed-width text box
/// would produce.
fn ui_char_em(ch : Char) -> Double {
  let code = ch.to_int()
  if code == 32 {
    0.34
  } else if code < 128 {
    0.58
  } else if code >= 0x2E80 {
    1.0
  } else {
    0.72
  }
}

///|
fn ui_truncate(value : String, width : Double, font_size : Double) -> String {
  if value == "" || width <= 0.0 || font_size <= 0.0 {
    return value
  }
  let chars = value.to_array()
  let mut total = 0.0
  for ch in chars {
    total = total + ui_char_em(ch)
  }
  let max_units = width / font_size
  if total <= max_units {
    return value
  }
  let budget = (max_units - 1.0).max(0.0)
  let mut used = 0.0
  let mut keep = 0
  for ch in chars {
    let units = ui_char_em(ch)
    if used + units > budget {
      break
    }
    used = used + units
    keep = keep + 1
  }
  let head = if keep == 0 {
    ""
  } else {
    @string.from_array(chars[0:keep]).trim_end().to_owned()
  }
  if head == "" {
    "…"
  } else {
    head + "…"
  }
}

///|
/// Approximate rendered advance of a string at a given font size. Used only
/// for content-width tabs and compact labels where the view must reserve the
/// same footprint as its text without a second measurement pass.
fn ui_advance(value : String, font_size : Double) -> Double {
  let mut total = 0.0
  for ch in value.to_array() {
    total = total + ui_char_em(ch)
  }
  total * font_size
}

///|
fn ui_mono_wrapped(
  value : String,
  size : Double,
  width : Double,
  color : @core.Color,
) -> @moui.View[Msg] {
  @views.text(value, width~, align=@core.TextAlign::TextStart, wrap=true)
  .font(mono_font(size, 400))
  .foreground(color)
}

///|
/// A code / transcript well: code background, radius 8, mono body.
fn ui_code_block(
  value : String,
  width : Double,
  height? : Double,
  size? : Double,
) -> @moui.View[Msg] {
  let inner_width = (width - 24.0).max(0.0)
  let line = @views.text(
      value.trim_end().to_owned(),
      width=inner_width,
      align=@core.TextAlign::TextStart,
      wrap=true,
    )
    .font(mono_font_lh(size.unwrap_or(12.0), 400, size.unwrap_or(12.0) * 1.5))
    .foreground(ui_muted())
  // A fixed-height well must top-align its content; ContainerBox would
  // otherwise centre a single line in the middle of the empty box.
  let body = match height {
    Some(h) =>
      @views.column([line], spacing=0.0).frame(
        width=inner_width,
        height=(h - 24.0).max(0.0),
      )
    None => line
  }
  @views.container(
    @views.padding(body, 12.0),
    width~,
    height?,
    background=ui_code_bg(),
    corner_radius=8.0,
    border=Some(ui_edge(ui_border_soft())),
    padding=0.0,
  )
}

///|
fn ui_divider() -> @moui.View[Msg] {
  @views.divider(color=ui_border(), thickness=1.0, inset=0.0)
}

///|
fn ui_divider_soft() -> @moui.View[Msg] {
  @views.divider(color=ui_border_soft(), thickness=1.0, inset=0.0)
}

///|
fn ui_vertical_rule(height : Double) -> @moui.View[Msg] {
  @views.container(
    @views.empty(),
    width=1.0,
    height~,
    background=ui_border_soft(),
    padding=0.0,
  )
}

///|
/// Six-pixel status dot.
fn ui_dot(color : @core.Color) -> @moui.View[Msg] {
  @views.container(
    @views.empty(),
    width=6.0,
    height=6.0,
    background=color,
    corner_radius=3.0,
    padding=0.0,
  )
}

///|
/// Outlined status tag sized to its label, so `waiting_approval` never clips.
fn ui_tag(label : String) -> @moui.View[Msg] {
  let tone = status_tone(label)
  @views.container(
    @views.padding_xy(
      @views.text(label, align=@core.TextAlign::TextStart)
      .font(ui_font(11.0, 500))
      .foreground(tone),
      horizontal=6.0,
    ),
    height=18.0,
    background=clear_color(),
    corner_radius=3.0,
    border=Some(ui_edge(tone.multiply_alpha(0.5))),
    padding=0.0,
  )
}

///|
/// Neutral pill for counts and metadata that should not read as a status.
fn ui_pill(label : String, active : Bool) -> @moui.View[Msg] {
  @views.container(
    @views.padding_xy(
      @views.text(label, align=@core.TextAlign::TextStart)
      .font(mono_font(10.0, 400))
      .foreground(if active { ui_accent() } else { ui_dim() }),
      horizontal=6.0,
    ),
    height=16.0,
    background=if active { ui_accent_soft() } else { ui_surface_alt() },
    corner_radius=3.0,
    padding=0.0,
  )
}

///|
/// Host-state capsule: dot + label, hairline edge, 22pt tall.
fn ui_state_pill(label : String, tone : @core.Color) -> @moui.View[Msg] {
  @views.container(
    @views.padding_xy(
      @views.row(
        [
          ui_dot(tone),
          @views.text(label, align=@core.TextAlign::TextStart)
          .font(ui_font(11.0, 500))
          .foreground(ui_muted()),
        ],
        spacing=6.0,
        align=@style.CrossAlign::Center,
      ),
      horizontal=7.0,
      vertical=0.0,
    ),
    height=20.0,
    background=clear_color(),
    corner_radius=3.0,
    border=Some(ui_edge(ui_border())),
    padding=0.0,
  )
}

///|
/// Key/value row for the Home connection card and Settings spec sheet.
fn ui_kv(key : String, value : String, width : Double) -> @moui.View[Msg] {
  @views.row(
    [
      @views.text(key, width=140.0, align=@core.TextAlign::TextStart)
      .font(ui_font(11.0, 400))
      .foreground(ui_muted()),
      @views.text(
        value,
        width=(width - 150.0).max(0.0),
        align=@core.TextAlign::TextStart,
        wrap=true,
      )
      .font(mono_font(11.0, 400))
      .foreground(ui_dim()),
    ],
    spacing=10.0,
    align=@style.CrossAlign::Center,
  )
}

///|
/// Home stat tile: label, big number, quiet footnote.
fn ui_stat_card(
  label : String,
  value : String,
  note : String,
  width : Double,
) -> @moui.View[Msg] {
  ui_card(
    [
      @views.text(label, align=@core.TextAlign::TextStart)
      .font(ui_font(11.0, 600))
      .foreground(ui_muted()),
      @views.text(value, align=@core.TextAlign::TextStart)
      .font(ui_font(24.0, 600))
      .foreground(ui_text_color()),
      @views.text(note, align=@core.TextAlign::TextStart)
      .font(ui_font(11.0, 400))
      .foreground(ui_dim()),
    ],
    padding=16.0,
    width~,
  )
}

///|
/// Filled primary action: ink fill, paper label.
fn ui_primary(label : String, msg : Msg) -> @moui.View[Msg] {
  @views.button(
    label,
    on_click=msg,
    style=primary_button_style(ui_ink()),
    height=30.0,
  )
}

///|
/// Ghost action: transparent with hairline edge.
fn ui_ghost(label : String, msg : Msg) -> @moui.View[Msg] {
  @views.button(label, on_click=msg, style=ghost_button_style(), height=30.0)
}

///|
/// Compact ghost action for the 44pt top bar.
fn ui_ghost_compact(
  label : String,
  msg : Msg,
  width : Double,
) -> @moui.View[Msg] {
  @views.button(
    label,
    on_click=msg,
    style=ghost_button_style(),
    width~,
    height=ui_top_control_height,
  )
}

///|
fn ui_danger_ghost(label : String, msg : Msg) -> @moui.View[Msg] {
  @views.button(label, on_click=msg, style=danger_button_style(), height=30.0)
}

///|
/// Small caption action (artifact reads, answer options) that still reads as a
/// control: ghost, 28pt tall.
fn ui_ghost_small(label : String, msg : Msg) -> @moui.View[Msg] {
  @views.button(label, on_click=msg, style=ghost_button_style(), height=28.0)
}

///|
/// Labelled single-line input. The label sits above a 32pt filled field.
fn ui_field(
  label : String,
  value : String,
  on_input : (String) -> Msg,
  placeholder : String,
  width : Double,
) -> @moui.View[Msg] {
  @views.column(
    [
      ui_field_label(label),
      @views.text_field(
        value,
        on_input~,
        placeholder~,
        style=ui_field_style(),
        width~,
        height=32.0,
      ),
    ],
    spacing=5.0,
    align=@style.CrossAlign::Start,
  )
}

///|
/// Labelled multi-line input, full theme-derived fill.
fn ui_text_area_field(
  label : String,
  value : String,
  on_input : (String) -> Msg,
  placeholder : String,
  width : Double,
  lines : Int32,
) -> @moui.View[Msg] {
  @views.column(
    [
      ui_field_label(label),
      @views.text_area(
        value,
        on_input~,
        placeholder~,
        lines~,
        variant=@style.TextFieldVariant::Filled,
        theme=field_theme(),
        width~,
        line_height=20.0,
      ),
    ],
    spacing=5.0,
    align=@style.CrossAlign::Start,
  )
}

///|
/// Human-name selector backed by host projections. The selected value is the
/// stable id, but the visible label is always the projection's display name.
fn ui_select_field(
  label : String,
  items : Array[@views.MenuItem[Msg]],
  selected : String,
  expanded : Bool,
  on_expanded_change : (Bool) -> Msg,
  placeholder : String,
  width : Double,
) -> @moui.View[Msg] {
  let mut selected_label = placeholder
  for item in items {
    if item.id == selected {
      selected_label = item.label
      break
    }
  }
  // A narrow trigger ellipsizes its selection, but the popup grows to fit the
  // longest option so opening the field always reveals the full name.
  let mut longest = 0.0
  for item in items {
    longest = longest.max(ui_advance(item.label, 13.0))
  }
  let menu_width = (width.max(longest + 44.0)).min(
    (ui_window_width.val - 32.0).max(width),
  )
  let trigger = @views.button(
    ui_truncate(selected_label, (width - 44.0).max(0.0), 13.0),
    on_click=on_expanded_change(!expanded),
    style=ui_select_trigger_style(),
    icon=Some(@style.IconName::ChevronDown),
    width~,
    height=32.0,
    label_align=@core.TextAlign::TextStart,
  )
    .semantics_expanded(expanded~)
    .accessibility_label(label + ": " + selected_label)
  let row_width = (menu_width - 8.0).max(0.0)
  let rows : Array[@moui.View[Msg]] = []
  for item in items {
    rows.push(
      @views.button(
        item.label,
        on_click=item.message,
        style=ui_select_option_style(item.id == selected),
        width=row_width,
        height=32.0,
        label_align=@core.TextAlign::TextStart,
      )
        .semantics_selected(selected=item.id == selected)
        .accessibility_label(item.label),
    )
  }
  let content_height = (items.length().to_double() * 34.0 - 2.0)
    .clamp(min=32.0, max=202.0)
  let menu = @views.scroll_view(
    @views.column(rows, spacing=2.0),
    width=row_width,
    height=content_height,
    shows_indicator=true,
  )
  let panel = @views.container(
    menu,
    width=menu_width,
    height=content_height + 8.0,
    background=ui_surface(),
    corner_radius=8.0,
    border=Some(ui_edge(ui_border())),
    padding=4.0,
  ).shadow(app_theme().shadow_scale.md)
  let popup = @presentation.PresentationSpec::new(
    id="select-field:\{label}:\{width.to_string()}",
    kind=@presentation.PresentationKind::Popover,
    content=panel,
    anchor=@presentation.PresentationAnchor::HostBase,
    placement=Some(
      @presentation.PresentationPlacement::new(
        candidates=[
          @presentation.PresentationPlacementCandidate::BelowStart,
          @presentation.PresentationPlacementCandidate::AboveStart,
        ],
        viewport_insets=@core.Insets::all(8.0),
      ),
    ),
    modality=@presentation.PresentationModality::NonModal,
    dismiss=@presentation.PresentationDismissPolicy::new(
      outside_tap=true,
      escape=true,
      system_back=true,
      host_close=true,
      message=Some(on_expanded_change(false)),
    ),
    transition=@presentation.PresentationTransition::Fade,
    presented=expanded,
    match_anchor_width=false,
  )
  let picker = @presentation.popup_host(trigger, [popup])
  @views.column(
    [ui_field_label(label), picker],
    spacing=5.0,
    align=@style.CrossAlign::Start,
  ).frame(width~)
}

///|
fn ui_select_trigger_style() -> @views.ButtonStyle {
  let edge = @core.BorderStyle::new(
    brush=@core.Brush::solid(ui_border()),
    width=1.0,
  )
  let normal = @views.new_control_state_style(
    foreground=ui_text_color(),
    background=@core.Brush::solid(ui_surface_alt()),
    border=edge,
    radius=4.0,
  )
  let hovered = @views.new_control_state_style(
    foreground=ui_text_color(),
    background=@core.Brush::solid(ui_hover()),
    border=edge,
    radius=4.0,
  )
  let pressed = @views.new_control_state_style(
    foreground=ui_text_color(),
    background=@core.Brush::solid(ui_surface()),
    border=@core.BorderStyle::new(
      brush=@core.Brush::solid(ui_accent()),
      width=1.0,
    ),
    radius=4.0,
  )
  let disabled = @views.new_control_state_style(
    foreground=ui_dim(),
    background=@core.Brush::solid(ui_surface()),
    border=@core.BorderStyle::new(
      brush=@core.Brush::solid(ui_border_soft()),
      width=1.0,
    ),
    radius=4.0,
  )
  @views.ButtonStyle::new(normal~, hovered~, pressed~, disabled~)
}

///|
fn ui_select_option_style(selected : Bool) -> @views.ButtonStyle {
  let transparent = @core.Brush::solid(
    @core.Color::rgba(r=0.0, g=0.0, b=0.0, a=0.0),
  )
  let normal_background = if selected {
    @core.Brush::solid(ui_accent().multiply_alpha(0.12))
  } else {
    transparent
  }
  let normal = @views.new_control_state_style(
    foreground=if selected { ui_accent() } else { ui_text_color() },
    background=normal_background,
    radius=4.0,
  )
  let hovered = @views.new_control_state_style(
    foreground=if selected { ui_accent() } else { ui_text_color() },
    background=@core.Brush::solid(ui_hover()),
    radius=4.0,
  )
  let pressed = @views.new_control_state_style(
    foreground=if selected { ui_accent() } else { ui_text_color() },
    background=@core.Brush::solid(ui_surface_alt()),
    radius=4.0,
  )
  let disabled = @views.new_control_state_style(
    foreground=ui_dim(),
    background=transparent,
    radius=4.0,
  )
  @views.ButtonStyle::new(normal~, hovered~, pressed~, disabled~)
}

///|
/// Explicit disclosure for raw-id fallback fields. The normal path stays on
/// human names; operators who need an unprojected id can reveal it here.
fn ui_advanced_control(lang : Lang, open : Bool, msg : Msg) -> @moui.View[Msg] {
  ui_choice_segment(tr(lang, "Advanced", "高级"), open, msg)
}

///|
/// Secondary id row: muted mono text plus a copy affordance. Ids are never the
/// primary control in a form.
fn ui_id_meta(lang : Lang, label : String, id : String) -> @moui.View[Msg] {
  let shown = if id == "" {
    tr(lang, "(local / default)", "（本地 / 默认）")
  } else {
    id
  }
  let children : Array[@moui.View[Msg]] = [
    ui_field_label(label),
    ui_mono_wrapped(shown, 11.0, 520.0, ui_dim()),
  ]
  if id != "" {
    children.push(ui_ghost_small(tr(lang, "Copy", "复制"), CopyId(label, id)))
  }
  @views.row(children, spacing=8.0, align=@style.CrossAlign::Center)
}

///|
/// One segment of a quiet segmented control. The active option uses the
/// selected paper wash; the other option stays transparent.
fn ui_choice_segment(
  label : String,
  active : Bool,
  msg : Msg,
) -> @moui.View[Msg] {
  let view = @views.container(
    @views.padding_xy(
      @views.text(label, align=@core.TextAlign::TextStart)
      .font(ui_font(11.0, 500))
      .foreground(if active { ui_ink() } else { ui_muted() }),
      horizontal=14.0,
    ),
    height=27.0,
    background=if active { ui_selected() } else { ui_surface() },
    corner_radius=4.0,
    border=Some(ui_edge(if active { ui_border() } else { ui_border() })),
    padding=0.0,
  )
  view
  .on_tap(msg)
  .cursor(@core.CursorStyle::Icon(@core.CursorIcon::CursorPointer))
}

///|
fn ui_segment(
  label : String,
  mode : ThemeMode,
  current : ThemeMode,
) -> @moui.View[Msg] {
  ui_choice_segment(label, mode == current, SetTheme(mode))
}

///|
fn ui_language_segment(
  label : String,
  lang : Lang,
  current : Lang,
) -> @moui.View[Msg] {
  ui_choice_segment(label, lang == current, SetLanguage(lang))
}
