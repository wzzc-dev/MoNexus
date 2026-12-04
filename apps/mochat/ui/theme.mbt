///|
/// MoChat visual system: a WeChat 4.x shell for MoNexus.
///
/// The structure follows WeChat desktop: a light grey 76pt utility rail, a
/// 336pt conversation/contact column, and a flexible work surface. Selection
/// is a full green row, as in recent WeChat 4.x builds. Every colour used by a
/// view comes from the resolved `Palette`; no view names a hex value.

///|
fn rgb8(r : Int32, g : Int32, b : Int32) -> @core.Color {
  @core.Color::rgba(
    r=r.to_double() / 255.0,
    g=g.to_double() / 255.0,
    b=b.to_double() / 255.0,
    a=1.0,
  )
}

///|
priv struct Palette {
  frame : @core.Color
  rail : @core.Color
  rail_hover : @core.Color
  rail_icon : @core.Color
  rail_icon_active : @core.Color
  list_bg : @core.Color
  list_header : @core.Color
  list_hover : @core.Color
  list_selected : @core.Color
  selection : @core.Color
  main_bg : @core.Color
  chat_bg : @core.Color
  header_bg : @core.Color
  surface : @core.Color
  surface_alt : @core.Color
  detail_bg : @core.Color
  bubble_in : @core.Color
  bubble_out : @core.Color
  bubble_out_text : @core.Color
  text : @core.Color
  muted : @core.Color
  dim : @core.Color
  line : @core.Color
  accent : @core.Color
  on_accent : @core.Color
  danger : @core.Color
  warning : @core.Color
  success : @core.Color
  search_bg : @core.Color
  chip_bg : @core.Color
  is_dark : Bool
}

///|
fn palette_for(mode : ThemeMode) -> Palette {
  match mode {
    ThemeMode::Light => {
      let text = rgb8(24, 24, 24)
      {
        frame: rgb8(242, 242, 242),
        rail: rgb8(235, 236, 238),
        rail_hover: rgb8(224, 225, 228),
        rail_icon: rgb8(104, 106, 110),
        rail_icon_active: rgb8(7, 193, 96),
        list_bg: rgb8(242, 242, 242),
        list_header: rgb8(247, 247, 247),
        list_hover: rgb8(232, 232, 232),
        list_selected: rgb8(226, 226, 226),
        selection: rgb8(7, 193, 96),
        main_bg: rgb8(247, 247, 247),
        chat_bg: rgb8(255, 255, 255),
        header_bg: rgb8(247, 247, 247),
        surface: rgb8(255, 255, 255),
        surface_alt: rgb8(250, 250, 250),
        detail_bg: rgb8(242, 242, 242),
        bubble_in: rgb8(242, 242, 244),
        bubble_out: rgb8(149, 236, 105),
        bubble_out_text: rgb8(18, 24, 14),
        text,
        muted: rgb8(104, 104, 106),
        dim: rgb8(154, 154, 156),
        line: rgb8(227, 227, 229),
        accent: rgb8(7, 193, 96),
        on_accent: rgb8(255, 255, 255),
        danger: rgb8(250, 81, 81),
        warning: rgb8(250, 157, 59),
        success: rgb8(7, 193, 96),
        search_bg: rgb8(255, 255, 255),
        chip_bg: rgb8(235, 235, 237),
        is_dark: false,
      }
    }
    ThemeMode::Dark => {
      let text = rgb8(232, 232, 232)
      {
        frame: rgb8(26, 26, 28),
        rail: rgb8(27, 27, 29),
        rail_hover: rgb8(42, 42, 44),
        rail_icon: rgb8(145, 145, 148),
        rail_icon_active: rgb8(25, 199, 119),
        list_bg: rgb8(36, 36, 38),
        list_header: rgb8(36, 36, 38),
        list_hover: rgb8(46, 46, 48),
        list_selected: rgb8(58, 58, 60),
        selection: rgb8(25, 199, 119),
        main_bg: rgb8(25, 25, 27),
        chat_bg: rgb8(25, 25, 27),
        header_bg: rgb8(29, 29, 31),
        surface: rgb8(43, 43, 45),
        surface_alt: rgb8(49, 49, 51),
        detail_bg: rgb8(33, 33, 35),
        bubble_in: rgb8(49, 49, 51),
        bubble_out: rgb8(62, 181, 117),
        bubble_out_text: rgb8(8, 26, 16),
        text,
        muted: rgb8(164, 164, 168),
        dim: rgb8(120, 120, 124),
        line: rgb8(53, 53, 56),
        accent: rgb8(25, 199, 119),
        on_accent: rgb8(255, 255, 255),
        danger: rgb8(255, 104, 104),
        warning: rgb8(255, 176, 84),
        success: rgb8(25, 199, 119),
        search_bg: rgb8(43, 43, 45),
        chip_bg: rgb8(56, 56, 59),
        is_dark: true,
      }
    }
  }
}

///|
let palette_state : Ref[Palette] = Ref(palette_for(ThemeMode::Light))

///|
fn apply_theme_mode(mode : ThemeMode) -> Unit {
  palette_state.val = palette_for(mode)
}

///|
fn ui_frame() -> @core.Color {
  palette_state.val.frame
}

///|
fn ui_rail() -> @core.Color {
  palette_state.val.rail
}

///|
fn ui_rail_hover() -> @core.Color {
  palette_state.val.rail_hover
}

///|
fn ui_rail_icon() -> @core.Color {
  palette_state.val.rail_icon
}

///|
fn ui_rail_icon_active() -> @core.Color {
  palette_state.val.rail_icon_active
}

///|
fn ui_list_bg() -> @core.Color {
  palette_state.val.list_bg
}

///|
fn ui_list_header() -> @core.Color {
  palette_state.val.list_header
}

///|
fn ui_list_hover() -> @core.Color {
  palette_state.val.list_hover
}

///|
fn ui_list_selected() -> @core.Color {
  palette_state.val.list_selected
}

///|
fn ui_selection() -> @core.Color {
  palette_state.val.selection
}

///|
fn ui_selection_hover() -> @core.Color {
  ui_selection().darken(0.06)
}

///|
fn ui_selection_soft() -> @core.Color {
  ui_selection().mix(ui_rail(), 0.86)
}

///|
fn ui_selection_text() -> @core.Color {
  @core.Color::white()
}

///|
fn ui_selection_muted() -> @core.Color {
  @core.Color::white().with_alpha(0.82)
}

///|
fn ui_selection_dim() -> @core.Color {
  @core.Color::white().with_alpha(0.62)
}

///|
fn ui_main_bg() -> @core.Color {
  palette_state.val.main_bg
}

///|
fn ui_chat_bg() -> @core.Color {
  palette_state.val.chat_bg
}

///|
fn ui_header_bg() -> @core.Color {
  palette_state.val.header_bg
}

///|
fn ui_surface() -> @core.Color {
  palette_state.val.surface
}

///|
fn ui_detail_bg() -> @core.Color {
  palette_state.val.detail_bg
}

///|
fn ui_bubble_in() -> @core.Color {
  palette_state.val.bubble_in
}

///|
fn ui_bubble_out() -> @core.Color {
  palette_state.val.bubble_out
}

///|
fn ui_bubble_out_text() -> @core.Color {
  palette_state.val.bubble_out_text
}

///|
fn ui_text() -> @core.Color {
  palette_state.val.text
}

///|
fn ui_muted() -> @core.Color {
  palette_state.val.muted
}

///|
fn ui_dim() -> @core.Color {
  palette_state.val.dim
}

///|
fn ui_line() -> @core.Color {
  palette_state.val.line
}

///|
fn ui_accent() -> @core.Color {
  palette_state.val.accent
}

///|
fn ui_on_accent() -> @core.Color {
  palette_state.val.on_accent
}

///|
fn ui_danger() -> @core.Color {
  palette_state.val.danger
}

///|
fn ui_warning() -> @core.Color {
  palette_state.val.warning
}

///|
fn ui_success() -> @core.Color {
  palette_state.val.success
}

///|
fn ui_search_bg() -> @core.Color {
  palette_state.val.search_bg
}

///|
fn ui_chip_bg() -> @core.Color {
  palette_state.val.chip_bg
}

///|
/// WeChat 4.x lifts cards with a very soft neutral shadow; dark mode keeps the
/// surface flat and relies on its lighter fill instead.
fn ui_card_shadow() -> @core.ShadowStyle {
  @core.ShadowStyle::new(
    color=@core.Color::rgba(
      r=0.0,
      g=0.0,
      b=0.0,
      a=if palette_state.val.is_dark { 0.0 } else { 0.06 },
    ),
    offset=@core.Point::new(x=0.0, y=1.0),
    blur_radius=4.0,
    spread=0.0,
  )
}

///|
fn state_color(state : String) -> @core.Color {
  match state {
    "online" | "active" | "idle" | "done" | "verified" => ui_success()
    "working" | "running" | "waiting" => ui_warning()
    "blocked" | "failed" => ui_danger()
    _ => ui_dim()
  }
}

///|
fn ui_family() -> @core.FontFamilyStack {
  @core.FontFamilyStack::new([
    @core.FontFamily::Name("PingFang SC"),
    @core.FontFamily::Name("Microsoft YaHei"),
    @core.FontFamily::Name("Noto Sans CJK SC"),
    @core.FontFamily::Name("Noto Sans SC"),
    @core.FontFamily::Name("Inter"),
    @core.FontFamily::SystemUi,
    @core.FontFamily::SansSerif,
  ])
}

///|
fn ui_font(size : Double, weight : Int32) -> @core.FontSpec {
  @core.FontSpec::new(families=ui_family(), size~, weight~)
}

///|
fn ui_font_lh(
  size : Double,
  weight : Int32,
  line_height : Double,
) -> @core.FontSpec {
  @core.FontSpec::new(families=ui_family(), size~, weight~, line_height~)
}

///|
fn mono_font(size : Double, weight : Int32) -> @core.FontSpec {
  @core.FontSpec::new(
    families=@core.FontFamilyStack::new([
      @core.FontFamily::Name("SF Mono"),
      @core.FontFamily::Name("Menlo"),
      @core.FontFamily::Name("DejaVu Sans Mono"),
      @core.FontFamily::Monospace,
    ]),
    size~,
    weight~,
  )
}

///|
fn app_typography() -> @core.TypographyScale {
  {
    display: ui_font(24.0, 600),
    headline: ui_font(20.0, 600),
    title: ui_font(16.5, 600),
    subtitle: ui_font(14.5, 500),
    body: ui_font(14.0, 400),
    label: ui_font(14.0, 500),
    caption: ui_font(11.5, 400),
    overline: ui_font(10.5, 600),
    control: ui_font(13.5, 500),
  }
}

///|
fn app_theme() -> @core.Theme {
  let p = palette_state.val
  let scheme = if p.is_dark {
    @core.ColorScheme::Dark
  } else {
    @core.ColorScheme::Light
  }
  let base = if p.is_dark {
    @views.desktop_dark_theme()
  } else {
    @views.desktop_light_theme()
  }
  let seed = @core.ColorPalette::from_seed(
    primary=p.accent,
    scheme,
    foreground=p.text,
    background=p.main_bg,
    surface=p.surface,
    surface_variant=p.surface_alt,
    outline=p.line,
    muted=p.muted,
  )
  let palette = {
    ..seed,
    success: p.success,
    warning: p.warning,
    danger: p.danger,
    error: p.danger,
    info: p.accent,
    focus: p.accent,
  }
  @views.theme(
    base~,
    scheme~,
    palette~,
    radius_scale=@core.RadiusScale::{ sm: 3.0, md: 5.0, lg: 10.0, pill: 999.0, },
    layout_scale=@core.LayoutScale::{
      control_height: 32.0,
      control_padding_x: 12.0,
      row_height: 34.0,
      card_padding: 16.0,
      overlay_padding: 16.0,
      dialog_padding: 20.0,
    },
    typography=app_typography(),
  )
}

///|
fn composer_theme() -> @core.Theme {
  let base = app_theme()
  let p = palette_state.val
  base.with_palette({
    ..base.palette,
    surface: p.surface,
    surface_variant: p.surface,
  })
}

///|
fn edge(color : @core.Color, width : Double) -> @core.BorderStyle {
  @core.BorderStyle::new(brush=@core.Brush::solid(color), width~)
}

///|
fn clear_color() -> @core.Color {
  @core.Color::rgba(r=0.0, g=0.0, b=0.0, a=0.0)
}

///|
/// WeChat square-ish avatar: a 5pt radius tile with the first character of
/// the display name on a deterministic muted tone.
fn avatar_tone(index : Int32) -> @core.Color {
  let tones : Array[@core.Color] = [
    rgb8(96, 160, 137),
    rgb8(94, 132, 180),
    rgb8(190, 128, 94),
    rgb8(139, 120, 181),
    rgb8(84, 158, 118),
    rgb8(188, 110, 122),
  ]
  tones[index % tones.length()]
}

///|
fn avatar_initial(name : String) -> String {
  let chars = name.to_array()
  if chars.length() == 0 {
    "?"
  } else {
    chars[0].to_string()
  }
}
