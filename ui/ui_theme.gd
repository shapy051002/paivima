class_name UITheme
extends RefCounted
## Palette, fonts and the shared theme used by every screen.
##
## Palette is taken from the project artwork (IMG_0617): neutral brown and marble for the
## chrome, dark and glowing reds for the X pocket, warm amber/brown for the neutral Y plane,
## and dark and glowing blues for the Z pocket.

# --- neutral chrome (ink, brown, marble)
const BG := Color("#0c0d11")
const BG_TOP := Color("#123240")        # teal-ink lifted from the artwork sky
const BG_MID := Color("#131016")        # deep brown-violet ink
const BG_BOTTOM := Color("#0a1420")     # night blue
const PANEL := Color("#17120f")
const PANEL2 := Color("#231a15")
const PANEL3 := Color("#2f231b")
const CARD := Color("#1d1612")
const BORDER := Color("#4a382a")
const BORDER_HI := Color("#8b6944")
const TEXT := Color("#f2e7d5")          # marble
const MUTED := Color("#b9a88f")
const ACCENT := Color("#e6b876")        # warm marble-gold
const MARBLE := Color("#f2e7d5")
const BROWN := Color("#7c3c2d")
const INK := Color("#23140b")

# --- temporal / spatial accents (match the green and violet icon glow)
const TEMPORAL := Color("#5fe08a")
const SPATIAL := Color("#9f66d8")
const DANGER := Color("#ff7a86")
const WARN := Color("#f0b05a")
const OK := Color("#7fe0a0")

# --- the three planes: glow (accent line/label), light and dark square, frame slab
const X_GLOW := Color("#ff5f8a")        # glowing red (White's pocket, top)
const X_LIGHT := Color("#f4708f")
const X_DARK := Color("#bb2e52")
const X_FRAME := Color("#2b0c17")
const X_SLAB := Color("#521226")

const Y_GLOW := Color("#f0b46a")        # neutral amber / marble
const Y_LIGHT := Color("#f0e2c8")
const Y_DARK := Color("#9a623c")
const Y_FRAME := Color("#22160f")
const Y_SLAB := Color("#3f2817")

const Z_GLOW := Color("#4fb7ff")        # glowing blue (Black's pocket, bottom)
const Z_LIGHT := Color("#5cb4f6")
const Z_DARK := Color("#2a62cc")
const Z_FRAME := Color("#0a1730")
const Z_SLAB := Color("#11306e")

const GLOW := [X_GLOW, Y_GLOW, Z_GLOW]
const LIGHT := [X_LIGHT, Y_LIGHT, Z_LIGHT]
const DARK := [X_DARK, Y_DARK, Z_DARK]
const FRAME := [X_FRAME, Y_FRAME, Z_FRAME]
const SLAB := [X_SLAB, Y_SLAB, Z_SLAB]

const X_COL := X_GLOW
const Z_COL := Z_GLOW

# highlight colours used on the boards
const HL_SELECT := Color("#ffe7b8")
const HL_MOVE := Color("#f6c87a")
const HL_CAPTURE := Color("#fff1d4")
const HL_CROSS := Color("#b184e6")
const HL_RIFT := Color("#a36fdd")
const HL_FOCUS := Color("#f6c87a")
const HL_LAST := Color("#ffe7b8")
const HL_FROZEN := Color("#8fd3ff")


static func box(color: Color, radius := 10, border := Color(0, 0, 0, 0), border_w := 0, pad_h := 12, pad_v := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(border_w)
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	return s


## Thin dark scrollbar matching the panel palette; `thickness` is its height (H) or width (V).
static func style_scrollbar(bar: ScrollBar, thickness := 10) -> void:
	if bar is VScrollBar:
		bar.custom_minimum_size = Vector2(thickness, 0)
	else:
		bar.custom_minimum_size = Vector2(0, thickness)
	var radius := int(thickness * 0.5)
	# Brown leather-like track with a raised wooden grabber, so the parallel-board
	# scrollbar reads clearly against the dark board area.
	var track := box(Color("#1b120c"), radius, Color("#3b281a"), 1, 0, 0)
	var grab := box(Color("#8a4b2a"), radius, Color("#bd7440"), 1, 0, 0)
	var grab_hi := box(Color("#a65c32"), radius, Color("#e0a060"), 1, 0, 0)
	var grab_pr := box(Color("#6f3a20"), radius, ACCENT, 1, 0, 0)
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("scroll_focus", track)
	bar.add_theme_stylebox_override("grabber", grab)
	bar.add_theme_stylebox_override("grabber_highlight", grab_hi)
	bar.add_theme_stylebox_override("grabber_pressed", grab_pr)


# ------------------------------------------------------------------ fonts
static func _font(file: String) -> Font:
	var f := load("res://assets/fonts/" + file) as FontFile
	if f == null:
		return ThemeDB.fallback_font
	if f.fallbacks.is_empty() and ThemeDB.fallback_font != null:
		var fb: Array[Font] = [ThemeDB.fallback_font]
		f.fallbacks = fb
	return f


## Every weight now maps to the curvy display face (Yatra One), which also carries
## Devanagari, so the whole UI speaks with the same voice. The Hind files stay on disk
## in assets/fonts/ in case a quieter body face is ever wanted again.
static func font_regular() -> Font:
	return font_display()


static func font_medium() -> Font:
	return font_display()


static func font_semibold() -> Font:
	return font_display()


static func font_bold() -> Font:
	return font_display()


static func font_display() -> Font:
	return _font("YatraOne-Regular.ttf")


# ------------------------------------------------------------- backgrounds
## Vertical ink gradient used behind every screen (teal sky fading to night blue).
static func make_background() -> TextureRect:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.42, 1.0])
	g.colors = PackedColorArray([BG_TOP, BG_MID, BG_BOTTOM])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.width = 8
	tex.height = 256
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(0.0, 1.0)
	var rect := TextureRect.new()
	rect.texture = tex
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


# ------------------------------------------------------------------ theme
## `font_scale` multiplies every theme font size; compact/mobile screens pass a value
## slightly above 1 so text stays readable on phones without changing desktop layout.
static func build(font_scale := 1.0) -> Theme:
	var t := Theme.new()
	var regular := font_regular()
	var medium := font_medium()
	var semibold := font_semibold()
	var bold := font_bold()
	var display := font_display()
	var fs := maxf(0.5, font_scale)
	t.default_font = regular
	t.default_font_size = roundi(15 * fs)

	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_font("normal_font", "RichTextLabel", regular)
	t.set_font("bold_font", "RichTextLabel", semibold)
	t.set_font("italics_font", "RichTextLabel", regular)
	t.set_font("mono_font", "RichTextLabel", medium)
	t.set_font("normal_font", "LineEdit", medium)
	t.set_font("font", "SpinBox", medium)
	t.set_color("font_color", "SpinBox", TEXT)

	for ty in ["Button", "OptionButton", "MenuButton"]:
		t.set_font("font", ty, medium)
		t.set_stylebox("normal", ty, box(PANEL2, 9, BORDER, 1, 14, 8))
		t.set_stylebox("hover", ty, box(PANEL3, 9, BORDER_HI, 1, 14, 8))
		t.set_stylebox("pressed", ty, box(Color("#17100d"), 9, ACCENT, 1, 14, 8))
		t.set_stylebox("disabled", ty, box(Color("#1a1512"), 9, Color("#2c241d"), 1, 14, 8))
		t.set_stylebox("focus", ty, box(Color(0, 0, 0, 0), 9, ACCENT, 2, 14, 8))
		t.set_color("font_color", ty, TEXT)
		t.set_color("font_hover_color", ty, Color.WHITE)
		t.set_color("font_pressed_color", ty, ACCENT)
		t.set_color("font_disabled_color", ty, Color("#6f6152"))
		t.set_color("font_focus_color", ty, TEXT)

	t.set_type_variation("AccentButton", "Button")
	t.set_font("font", "AccentButton", bold)
	t.set_stylebox("normal", "AccentButton", box(ACCENT, 9, Color("#f6d8a4"), 1, 18, 9))
	t.set_stylebox("hover", "AccentButton", box(Color("#f4cf96"), 9, Color("#fff0d0"), 1, 18, 9))
	t.set_stylebox("pressed", "AccentButton", box(Color("#c9995a"), 9, ACCENT, 1, 18, 9))
	t.set_stylebox("disabled", "AccentButton", box(Color("#3a2f24"), 9, Color("#4a3c2e"), 1, 18, 9))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		t.set_color(c, "AccentButton", INK)
	t.set_color("font_disabled_color", "AccentButton", Color("#8a7a66"))

	# Narrower padding for dense toolbars (top bar, board pager) so they fit the sidebar.
	t.set_type_variation("CompactButton", "Button")
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var compact: StyleBoxFlat = (t.get_stylebox(st, "Button") as StyleBoxFlat).duplicate()
		compact.content_margin_left = 8
		compact.content_margin_right = 8
		compact.content_margin_top = 6
		compact.content_margin_bottom = 6
		t.set_stylebox(st, "CompactButton", compact)

	# Compact primary action for the match sidebar (time travel, split, cross, confirm...).
	t.set_type_variation("ActionButton", "Button")
	t.set_font("font", "ActionButton", medium)
	t.set_font_size("font_size", "ActionButton", roundi(14 * fs))
	t.set_stylebox("normal", "ActionButton", box(PANEL2, 8, BORDER, 1, 10, 2))
	t.set_stylebox("hover", "ActionButton", box(PANEL3, 8, BORDER_HI, 1, 10, 2))
	t.set_stylebox("pressed", "ActionButton", box(Color("#17100d"), 8, ACCENT, 1, 10, 2))
	t.set_stylebox("disabled", "ActionButton", box(Color("#1a1512"), 8, Color("#2c241d"), 1, 10, 2))
	t.set_stylebox("focus", "ActionButton", box(Color(0, 0, 0, 0), 8, ACCENT, 2, 10, 2))
	t.set_color("font_color", "ActionButton", TEXT)
	t.set_color("font_hover_color", "ActionButton", Color.WHITE)
	t.set_color("font_pressed_color", "ActionButton", ACCENT)
	t.set_color("font_disabled_color", "ActionButton", Color("#6f6152"))
	t.set_color("font_focus_color", "ActionButton", TEXT)

	# Quiet button for secondary actions (undo, random move, log expand, hover legend).
	t.set_type_variation("GhostButton", "Button")
	t.set_font("font", "GhostButton", medium)
	t.set_font_size("font_size", "GhostButton", roundi(13 * fs))
	t.set_stylebox("normal", "GhostButton", box(Color("#1b1512"), 8, Color("#38291f"), 1, 9, 4))
	t.set_stylebox("hover", "GhostButton", box(Color("#2a2019"), 8, BORDER_HI, 1, 9, 4))
	t.set_stylebox("pressed", "GhostButton", box(Color("#15100d"), 8, ACCENT, 1, 9, 4))
	t.set_stylebox("disabled", "GhostButton", box(Color("#15110f"), 8, Color("#241d18"), 1, 9, 4))
	t.set_stylebox("focus", "GhostButton", box(Color(0, 0, 0, 0), 8, ACCENT, 2, 9, 4))
	t.set_color("font_color", "GhostButton", MUTED)
	t.set_color("font_hover_color", "GhostButton", TEXT)
	t.set_color("font_pressed_color", "GhostButton", ACCENT)
	t.set_color("font_disabled_color", "GhostButton", Color("#5e5245"))
	t.set_color("font_focus_color", "GhostButton", TEXT)

	for ty in ["CheckBox", "CheckButton"]:
		t.set_font("font", ty, regular)
		t.set_color("font_color", ty, TEXT)
		t.set_color("font_hover_color", ty, Color.WHITE)
		t.set_color("font_pressed_color", ty, TEXT)
		t.set_color("font_hover_pressed_color", ty, Color.WHITE)
		t.set_stylebox("focus", ty, box(Color(0, 0, 0, 0), 6, ACCENT, 1, 4, 2))

	t.set_stylebox("panel", "PanelContainer", box(PANEL, 14, BORDER, 1, 14, 12))
	t.set_type_variation("CardPanel", "PanelContainer")
	t.set_stylebox("panel", "CardPanel", box(CARD, 12, Color("#382a20"), 1, 12, 10))
	t.set_type_variation("HeaderPanel", "PanelContainer")
	t.set_stylebox("panel", "HeaderPanel", box(Color("#140f0d"), 12, BORDER, 1, 14, 10))

	t.set_font("font", "PopupMenu", medium)
	t.set_stylebox("panel", "PopupMenu", box(PANEL2, 10, BORDER_HI, 1, 6, 6))
	t.set_stylebox("hover", "PopupMenu", box(Color("#3a2a1e"), 7, Color(0, 0, 0, 0), 0, 8, 5))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_disabled_color", "PopupMenu", Color("#6f6152"))
	t.set_stylebox("separator", "PopupMenu", box(BORDER, 0, Color(0, 0, 0, 0), 0, 0, 2))

	t.set_stylebox("normal", "LineEdit", box(Color("#110d0b"), 7, BORDER, 1, 8, 6))
	t.set_stylebox("focus", "LineEdit", box(Color("#15100d"), 7, ACCENT, 1, 8, 6))
	t.set_stylebox("read_only", "LineEdit", box(Color("#15110f"), 7, Color("#2e251e"), 1, 8, 6))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_uneditable_color", "LineEdit", Color("#7d6f5f"))
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_color("selection_color", "LineEdit", Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.35))

	t.set_stylebox("slider", "HSlider", box(Color("#120d0b"), 5, BORDER, 1, 0, 5))
	t.set_stylebox("grabber_area", "HSlider", box(ACCENT.darkened(0.25), 5, Color(0, 0, 0, 0), 0, 0, 5))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, 5, Color(0, 0, 0, 0), 0, 0, 5))

	t.set_stylebox("panel", "AcceptDialog", box(PANEL, 14, BORDER_HI, 1, 16, 14))
	t.set_stylebox("embedded_border", "Window", box(PANEL, 14, BORDER_HI, 1, 14, 14))
	t.set_font("title_font", "Window", semibold)
	t.set_color("title_color", "Window", ACCENT)
	t.set_font_size("title_font_size", "Window", roundi(16 * fs))

	t.set_stylebox("panel", "TooltipPanel", box(PANEL2, 8, BORDER_HI, 1, 10, 6))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font("font", "TooltipLabel", regular)
	t.set_font_size("font_size", "TooltipLabel", roundi(13 * fs))

	# --- text variations
	t.set_type_variation("TitleLabel", "Label")
	t.set_font("font", "TitleLabel", display)
	t.set_font_size("font_size", "TitleLabel", roundi(76 * fs))
	t.set_color("font_color", "TitleLabel", TEXT)
	t.set_color("font_shadow_color", "TitleLabel", Color(0, 0, 0, 0.55))
	t.set_constant("shadow_offset_x", "TitleLabel", 3)
	t.set_constant("shadow_offset_y", "TitleLabel", 4)

	t.set_type_variation("BrandLabel", "Label")
	t.set_font("font", "BrandLabel", display)
	t.set_font_size("font_size", "BrandLabel", roundi(38 * fs))
	t.set_color("font_color", "BrandLabel", TEXT)
	t.set_color("font_shadow_color", "BrandLabel", Color(0, 0, 0, 0.5))
	t.set_constant("shadow_offset_x", "BrandLabel", 2)
	t.set_constant("shadow_offset_y", "BrandLabel", 2)

	t.set_type_variation("ScreenTitle", "Label")
	t.set_font("font", "ScreenTitle", display)
	t.set_font_size("font_size", "ScreenTitle", roundi(36 * fs))
	t.set_color("font_color", "ScreenTitle", TEXT)
	t.set_color("font_shadow_color", "ScreenTitle", Color(0, 0, 0, 0.5))
	t.set_constant("shadow_offset_x", "ScreenTitle", 2)
	t.set_constant("shadow_offset_y", "ScreenTitle", 2)

	t.set_type_variation("Heading", "Label")
	t.set_font("font", "Heading", semibold)
	t.set_font_size("font_size", "Heading", roundi(17 * fs))
	t.set_color("font_color", "Heading", ACCENT)

	t.set_type_variation("Caption", "Label")
	t.set_font("font", "Caption", semibold)
	t.set_font_size("font_size", "Caption", roundi(12 * fs))
	t.set_color("font_color", "Caption", MUTED)

	t.set_type_variation("Muted", "Label")
	t.set_font("font", "Muted", regular)
	t.set_font_size("font_size", "Muted", roundi(13 * fs))
	t.set_color("font_color", "Muted", MUTED)

	t.set_type_variation("ClockLabel", "Label")
	t.set_font("font", "ClockLabel", semibold)
	t.set_font_size("font_size", "ClockLabel", roundi(30 * fs))
	t.set_color("font_color", "ClockLabel", TEXT)

	t.set_type_variation("ValueLabel", "Label")
	t.set_font("font", "ValueLabel", medium)
	t.set_font_size("font_size", "ValueLabel", roundi(15 * fs))
	t.set_color("font_color", "ValueLabel", TEXT)

	t.set_type_variation("AccentValue", "Label")
	t.set_font("font", "AccentValue", semibold)
	t.set_font_size("font_size", "AccentValue", roundi(15 * fs))
	t.set_color("font_color", "AccentValue", ACCENT)
	return t
