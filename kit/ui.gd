class_name UI
extends RefCounted
## Palette-driven widget factory. Call UI.configure() once at boot, then build
## screens from these helpers so every screen shares the same look and the same
## touch-friendly sizes (interactive targets are never smaller than 48 px).

const MIN_TOUCH := 48.0

static var pal: Dictionary = {
	"bg": Color("14213D"), "surface": Color("1F2F54"), "surface_alt": Color("2B3F6E"),
	"primary": Color("4DD5FF"), "on_primary": Color("0B1530"),
	"accent": Color("FFB45E"), "on_accent": Color("2A1700"),
	"text": Color("F7F8FC"), "text_dim": Color("A9B4CF"),
	"danger": Color("FF6B6B"), "success": Color("6FE3A5"), "outline": Color("3A4E80"),
}
static var font: Font
static var font_bold: Font
static var font_display: Font
static var text_scale: float = 1.0
static var radius: float = 18.0


static func configure(palette: Dictionary, regular: Font, bold: Font, display: Font = null, corner_radius: float = 18.0) -> void:
	for k in palette:
		pal[k] = palette[k]
	font = regular
	font_bold = bold
	font_display = display if display != null else bold
	radius = corner_radius


## Drops the font references (call before the engine quits, e.g. from test runners).
static func release() -> void:
	font = null
	font_bold = null
	font_display = null


## Builds a weight variation of a variable font (falls back to the base font).
static func weight(base: Font, wght: int) -> Font:
	if base == null:
		return ThemeDB.fallback_font
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): wght}
	return fv


## Font size in px after the accessibility text scale.
static func fs(px: float) -> int:
	return int(round(px * text_scale))


static func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = font
	t.default_font_size = fs(18)
	return t


# ---- text -----------------------------------------------------------------
static func label(text: String, size: float = 18.0, color: Variant = null, bold: bool = false, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", font_bold if bold else font)
	l.add_theme_font_size_override("font_size", fs(size))
	l.add_theme_color_override("font_color", color if color != null else pal["text"])
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func title(text: String, size: float = 40.0, color: Variant = null) -> Label:
	var l := label(text, size, color, true)
	l.add_theme_font_override("font", font_display)
	return l


## Makes a one-line label shrink its font instead of widening its parent. Headings and big numbers
## are the first things to overflow with "Larger text" on a narrow phone; a fitted label never asks
## for more width than it is given (so in an HBox it needs SIZE_EXPAND_FILL or a minimum width).
## After changing the text of a fitted label, call UI.refit(label).
static func fit(l: Label, min_px: int = 14) -> Label:
	var base_px := l.get_theme_font_size("font_size")
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	var refit_fn := func() -> void:
		var f := l.get_theme_font("font")
		if f == null or l.size.x <= 1.0:
			return
		var need := f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, base_px).x + float(l.get_theme_constant("outline_size")) + 2.0
		var px := base_px if need <= l.size.x else maxi(min_px, int(floor(float(base_px) * l.size.x / need)))
		if px != l.get_theme_font_size("font_size"):
			l.add_theme_font_size_override("font_size", px)
	l.resized.connect(refit_fn)
	l.set_meta("refit", refit_fn)
	return l


static func refit(l: Label) -> void:
	if l != null and l.has_meta("refit"):
		(l.get_meta("refit") as Callable).call()


## Fonts with tall line boxes (Baloo 2, Lilita One) make big one-line labels far taller than their
## glyphs. This keeps the text where it is but lets the layout count only `keep` of the label's height,
## so a title or a big number does not push the buttons off a small screen. Returns the box to add.
static func snug(l: Label, keep: float = 0.65) -> Control:
	var box := Control.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# from the font itself: a label that is not in the tree yet does not know its real height
	var font := l.get_theme_font("font")
	var px := l.get_theme_font_size("font_size")
	var line := font.get_height(px) if font != null else float(px) * 1.4
	box.custom_minimum_size = Vector2(0.0, line * clampf(keep, 0.2, 1.0))
	box.add_child(l)
	l.set_anchors_and_offsets_preset(Control.PRESET_HCENTER_WIDE)
	l.grow_vertical = Control.GROW_DIRECTION_BOTH
	return box


## Wrapping paragraph text.
static func body(text: String, size: float = 17.0, color: Variant = null, align: int = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := label(text, size, color if color != null else pal["text_dim"], false, align)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


# ---- buttons --------------------------------------------------------------
static func button(text: String, kind: String = "primary", icon: String = "") -> KitButton:
	return KitButton.new(text, kind, icon)


static func icon_button(icon: String, diameter: float = 52.0, kind: String = "secondary") -> KitButton:
	var b := KitButton.new("", kind, icon)
	b.is_round = true
	b.custom_minimum_size = Vector2(maxf(diameter, MIN_TOUCH), maxf(diameter, MIN_TOUCH))
	return b


# ---- containers -----------------------------------------------------------
static func vbox(separation: float = 12.0) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", int(separation))
	return v


static func hbox(separation: float = 12.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(separation))
	return h


static func spacer(expand: bool = true, min_size: Vector2 = Vector2.ZERO) -> Control:
	var s := Control.new()
	s.custom_minimum_size = min_size
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand:
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return s


static func margin(child: Control, left: float, top: float, right: float, bottom: float) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", int(left))
	m.add_theme_constant_override("margin_top", int(top))
	m.add_theme_constant_override("margin_right", int(right))
	m.add_theme_constant_override("margin_bottom", int(bottom))
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if child != null:
		m.add_child(child)
	return m


static func center(child: Control) -> CenterContainer:
	var c := CenterContainer.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(child)
	return c


static func full_rect(c: Control) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return c


static func box_style(bg: Color, corner: float = -1.0, pad: float = 20.0, border: Color = Color(0, 0, 0, 0), border_w: int = 0, shadow: bool = true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(int(radius if corner < 0.0 else corner))
	sb.corner_detail = 8
	sb.anti_aliasing = true
	sb.set_content_margin_all(pad)
	if border_w > 0:
		sb.border_color = border
		sb.set_border_width_all(border_w)
	if shadow:
		sb.shadow_color = Color(0, 0, 0, 0.25)
		sb.shadow_size = 10
		sb.shadow_offset = Vector2(0, 4)
	return sb


## Rounded surface panel. Add children to the returned PanelContainer.
static func card(pad: float = 20.0, bg: Variant = null, shadow: bool = true) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box_style(bg if bg != null else pal["surface"], -1.0, pad, Color(0, 0, 0, 0), 0, shadow))
	return p


## Small rounded tag, e.g. a "NEW BEST" or currency badge.
static func badge(text: String, bg: Variant = null, fg: Variant = null, size: float = 14.0) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := box_style(bg if bg != null else pal["accent"], 999.0, 0.0, Color(0, 0, 0, 0), 0, false)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(label(text, size, fg if fg != null else pal["on_accent"], true))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## Label + right-hand control on one line (used by settings rows).
static func row(text: String, control: Control, icon: String = "") -> HBoxContainer:
	var h := hbox(12)
	h.custom_minimum_size.y = MIN_TOUCH + 4.0
	if not icon.is_empty():
		var ic := KitIcon.new(icon, pal["text_dim"], 24)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(ic)
	var l := label(text, 18, pal["text"], false, HORIZONTAL_ALIGNMENT_LEFT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(l)
	if control != null:
		control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(control)
	return h


## Vertical scroller that follows a finger drag.
static func scroll(child: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s


## A page for summaries and menus that must always fit: the body is centred and scrolls when a
## small screen (or "Larger text") cannot show all of it, while the actions stay pinned at the
## bottom, on screen and under the thumb. Returns {"body": VBoxContainer, "actions": VBoxContainer}.
static func scroll_page(parent: Control, separation: float = 10.0) -> Dictionary:
	var page := vbox(separation)
	page.name = "Page"
	parent.add_child(page)
	var body := vbox(separation)
	body.name = "Body"
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := scroll(body)
	list.name = "BodyScroll"
	page.add_child(list)
	var actions := vbox(separation)
	actions.name = "Actions"
	page.add_child(actions)
	return {"body": body, "actions": actions}


## Full-screen container inset by the device safe area (+ optional padding).
## Pass max_width for menu pages so they stay a comfortable width on tablets.
static func safe_area(pad: float = 16.0, max_width: float = 0.0) -> SafeArea:
	return SafeArea.new(pad, max_width)
