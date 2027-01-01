extends Control
## Main menu with the settings panel built in.

const SpotlightArtScript := preload("res://ui/spotlight_art.gd")
const POVS := ["white", "black"]

var _overlay: Control
var _settings_panel: PanelContainer
var _deco: Control
var _art: SpotlightArtScript
var _art_spacer: Control
var _piece_file_dialog: FileDialog
var _piece_sample_dialog: AcceptDialog
var _compact := false
var _page_margin: MarginContainer
var _dev_only_row: Control
var _diff_overlay: Control
var _diff_fields: Dictionary = {}
var _diff_predicted: Label
var _diff_message: Label
var _diff_list: VBoxContainer


func _ready() -> void:
	_compact = App.compact_ui
	theme = UITheme.build(App.font_scale())
	resized.connect(_on_resized)

	add_child(UITheme.make_background())
	_deco = Control.new()
	_deco.set_anchors_preset(Control.PRESET_FULL_RECT)
	_deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deco.draw.connect(_draw_backdrop.bind(_deco))
	add_child(_deco)

	# ---- right: full-height illustration with the drifting reveal window
	_art = SpotlightArtScript.new()
	_art.name = "MenuArt"
	_art.setup(preload("res://IMG_0619.png"))
	if _compact:
		# Touch screens have no hover reveal: use a uniformly dimmed full-bleed backdrop.
		_art.visible = false
		var backdrop := TextureRect.new()
		backdrop.name = "MenuBackdrop"
		backdrop.texture = preload("res://IMG_0619.png")
		backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.modulate = Color(1.0, 1.0, 1.0, 0.24)
		add_child(backdrop)
	else:
		_art.tooltip_text = Loc.t("MENU_HERO_TIP")
	add_child(_art)

	if _compact:
		_build_compact_menu()
	else:
		_build_desktop_menu()

	_build_settings()
	_build_diff_editor()
	_overlay.visible = false
	_layout_art()
	call_deferred("_layout_art")


func _add_menu_buttons(buttons: VBoxContainer) -> void:
	_menu_button(buttons, Loc.t("MENU_PLAY"), func() -> void: App.goto(App.RULES), true)
	_menu_button(buttons, Loc.t("MENU_LEARN"), func() -> void: App.goto(App.LEARN))
	_menu_button(buttons, Loc.t("MENU_MULTIPLAYER"), func() -> void: App.goto(App.MULTIPLAYER))
	_menu_button(buttons, Loc.t("MENU_CAMPAIGN"), func() -> void: App.goto(App.CAMPAIGN))
	_menu_button(buttons, Loc.t("MENU_SETTINGS"), func() -> void: _overlay.visible = true)
	if not OS.has_feature("web"):
		_menu_button(buttons, Loc.t("MENU_QUIT"), func() -> void: get_tree().quit())


func _build_desktop_menu() -> void:
	# ---- left: wordmark, tagline and menu buttons
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 34)
	margin.add_theme_constant_override("margin_right", 0)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 0)
	margin.add_child(row)

	var left := VBoxContainer.new()
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 2)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left)

	var title := Label.new()
	title.text = Loc.t("MENU_TITLE")
	title.theme_type_variation = "TitleLabel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(title)

	var sub := Label.new()
	sub.text = Loc.t("MENU_SUBTITLE")
	sub.theme_type_variation = "AccentValue"
	sub.add_theme_font_size_override("font_size", 22)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(sub)

	var gap1 := Control.new()
	gap1.custom_minimum_size = Vector2(0, 12)
	gap1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(gap1)

	var tag := Label.new()
	tag.text = Loc.t("MENU_TAGLINE")
	tag.theme_type_variation = "Muted"
	tag.add_theme_font_size_override("font_size", 16)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(tag)

	var tag_deva := Label.new()
	tag_deva.text = Loc.t("MENU_TAGLINE_DEVA")
	tag_deva.theme_type_variation = "AccentValue"
	tag_deva.add_theme_font_size_override("font_size", 27)
	tag_deva.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(tag_deva)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 34)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(gap)

	var buttons := VBoxContainer.new()
	buttons.custom_minimum_size = Vector2(324, 0)
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	buttons.add_theme_constant_override("separation", 12)
	left.add_child(buttons)
	_add_menu_buttons(buttons)

	# reserves the width taken by the artwork so the left column stays clear of it
	_art_spacer = Control.new()
	_art_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_art_spacer)


func _build_compact_menu() -> void:
	# Scrollable single-column layout over the dimmed artwork, sized for phone screens.
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_page_margin = MarginContainer.new()
	_page_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_page_margin)
	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 2)
	_page_margin.add_child(content)

	var title := Label.new()
	title.text = Loc.t("MENU_TITLE")
	title.theme_type_variation = "TitleLabel"
	title.add_theme_font_size_override("font_size", 52)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(title)

	var sub := Label.new()
	sub.text = Loc.t("MENU_SUBTITLE")
	sub.theme_type_variation = "AccentValue"
	sub.add_theme_font_size_override("font_size", 19)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(sub)

	var gap1 := Control.new()
	gap1.custom_minimum_size = Vector2(0, 6)
	gap1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(gap1)

	var tag := Label.new()
	tag.text = Loc.t("MENU_TAGLINE")
	tag.theme_type_variation = "Muted"
	tag.add_theme_font_size_override("font_size", 15)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(tag)

	var tag_deva := Label.new()
	tag_deva.text = Loc.t("MENU_TAGLINE_DEVA")
	tag_deva.theme_type_variation = "AccentValue"
	tag_deva.add_theme_font_size_override("font_size", 22)
	tag_deva.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag_deva.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(tag_deva)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 16)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(gap)

	var buttons := VBoxContainer.new()
	buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_theme_constant_override("separation", 10)
	content.add_child(buttons)
	_add_menu_buttons(buttons)


## Side of the full-height square illustration, anchored to the right edge. On a 16:9
## screen it equals the viewport height, so the whole image fills the right side.
func _art_side() -> float:
	var s := size
	if s.x <= 0.0 or s.y <= 0.0:
		s = get_viewport_rect().size
	return minf(s.y, s.x / 1.72)


func _layout_art() -> void:
	if _art == null:
		return
	var s := size
	if s.x <= 0.0 or s.y <= 0.0:
		s = get_viewport_rect().size
	if _compact:
		_art.position = Vector2.ZERO
		_art.size = s
		return
	var side := _art_side()
	_art.position = Vector2(s.x - side, (s.y - side) * 0.5)
	_art.size = Vector2(side, side)
	if _art_spacer != null:
		_art_spacer.custom_minimum_size = Vector2(side, 0.0)


func _update_compact_margins() -> void:
	if _page_margin == null:
		return
	var w := size.x
	if w <= 0.0:
		w = get_viewport_rect().size.x
	var side := 16.0
	if w > 480.0:
		side = floorf((w - 448.0) * 0.5)
	_page_margin.add_theme_constant_override("margin_left", int(side))
	_page_margin.add_theme_constant_override("margin_right", int(side))
	_page_margin.add_theme_constant_override("margin_top", 16)
	_page_margin.add_theme_constant_override("margin_bottom", 16)


func _on_resized() -> void:
	_layout_art()
	_update_compact_margins()
	if _deco != null:
		_deco.queue_redraw()


func _menu_button(parent: Control, text: String, action: Callable, accent := false) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 48 if _compact else 52)
	b.add_theme_font_size_override("font_size", 17 if _compact else 19)
	if accent:
		b.theme_type_variation = "AccentButton"
	b.pressed.connect(action)
	parent.add_child(b)


func _section(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text.to_upper()
	l.theme_type_variation = "Caption"
	l.add_theme_color_override("font_color", UITheme.ACCENT)
	l.add_theme_font_size_override("font_size", 14)
	parent.add_child(l)


func _build_settings() -> void:
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(dim)

	var v: VBoxContainer
	if _compact:
		# Full-screen scrollable sheet so every setting stays reachable on a phone.
		var margin := MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 10)
		margin.add_theme_constant_override("margin_right", 10)
		margin.add_theme_constant_override("margin_top", 10)
		margin.add_theme_constant_override("margin_bottom", 10)
		_overlay.add_child(margin)
		_settings_panel = PanelContainer.new()
		_settings_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_settings_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		margin.add_child(_settings_panel)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_settings_panel.add_child(scroll)
		UITheme.style_scrollbar(scroll.get_v_scroll_bar(), 6)
		var pad := MarginContainer.new()
		pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pad.add_theme_constant_override("margin_left", 4)
		pad.add_theme_constant_override("margin_right", 12)
		pad.add_theme_constant_override("margin_top", 2)
		pad.add_theme_constant_override("margin_bottom", 6)
		scroll.add_child(pad)
		v = VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 10)
		pad.add_child(v)
	else:
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		_overlay.add_child(center)
		_settings_panel = PanelContainer.new()
		_settings_panel.custom_minimum_size = Vector2(500, 0)
		center.add_child(_settings_panel)
		v = VBoxContainer.new()
		v.add_theme_constant_override("separation", 10)
		_settings_panel.add_child(v)

	var head := Label.new()
	head.text = Loc.t("SETTINGS_TITLE")
	head.theme_type_variation = "ScreenTitle"
	head.add_theme_font_size_override("font_size", 28 if _compact else 30)
	v.add_child(head)

	_section(v, Loc.t("SETTINGS_SECTION_AUDIO_VIDEO"))
	_slider_row(v, Loc.t("SETTINGS_VOLUME"), "volume", 0.0, 1.0, 0.01)
	if not OS.has_feature("web"):
		_toggle(v, Loc.t("SETTINGS_FULLSCREEN"), "fullscreen")

	_section(v, Loc.t("SETTINGS_SECTION_GAMEPLAY"))
	_toggle(v, Loc.t("SETTINGS_SHOW_LOG"), "show_log")
	_toggle(v, Loc.t("SETTINGS_ANIMATIONS"), "animations")
	var dev_check := CheckButton.new()
	dev_check.text = Loc.t("SETTINGS_DEV_TOOLS")
	if _compact:
		dev_check.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dev_check.custom_minimum_size.y = 40
	dev_check.button_pressed = bool(App.settings["dev_tools"])
	v.add_child(dev_check)
	var dev_row := HBoxContainer.new()
	dev_row.add_theme_constant_override("separation", 8)
	v.add_child(dev_row)
	var diff_btn := Button.new()
	diff_btn.text = Loc.t("SETTINGS_CUSTOM_DIFF_OPEN")
	diff_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_btn.custom_minimum_size.y = 44 if _compact else 0
	diff_btn.pressed.connect(_open_diff_editor)
	dev_row.add_child(diff_btn)
	_dev_only_row = dev_row
	dev_row.visible = bool(App.settings["dev_tools"])
	dev_check.toggled.connect(func(on: bool) -> void:
		App.set_setting("dev_tools", on)
		if _dev_only_row != null:
			_dev_only_row.visible = on)

	_section(v, Loc.t("SETTINGS_PIECE_ART"))
	var piece_set := OptionButton.new()
	piece_set.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var piece_set_ids: Array = PieceIcons.SETS
	var piece_set_keys := ["PIECE_SET_STANDARD", "PIECE_SET_ORIGINAL", "PIECE_SET_INDIC", "PIECE_SET_CUSTOM"]
	for i in piece_set_ids.size():
		piece_set.add_item(Loc.t(piece_set_keys[i]) if i < piece_set_keys.size() else str(piece_set_ids[i]), i)
	piece_set.select(maxi(0, piece_set_ids.find(String(App.settings["piece_set"]))))
	piece_set.item_selected.connect(func(i: int) -> void: App.set_setting("piece_set", piece_set_ids[i]))
	_add_option_row(v, Loc.t("SETTINGS_PIECE_SET"), piece_set)

	var piece_actions := HBoxContainer.new()
	piece_actions.add_theme_constant_override("separation", 8)
	var choose_piece := Button.new()
	choose_piece.text = Loc.t("SETTINGS_PIECE_CHOOSE")
	choose_piece.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choose_piece.custom_minimum_size.y = 44 if _compact else 0
	choose_piece.pressed.connect(_open_piece_file_dialog)
	piece_actions.add_child(choose_piece)
	var sample_piece := Button.new()
	sample_piece.text = Loc.t("SETTINGS_PIECE_SAMPLE")
	sample_piece.custom_minimum_size.y = 44 if _compact else 0
	sample_piece.pressed.connect(_show_piece_sample)
	piece_actions.add_child(sample_piece)
	v.add_child(piece_actions)
	var piece_hint := Label.new()
	piece_hint.text = Loc.t("SETTINGS_PIECE_HINT")
	piece_hint.theme_type_variation = "Muted"
	piece_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(piece_hint)

	_piece_file_dialog = FileDialog.new()
	_piece_file_dialog.title = Loc.t("SETTINGS_PIECE_FILE_TITLE")
	_piece_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_piece_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_piece_file_dialog.add_filter("*.png,*.PNG,*.jpg,*.JPG,*.jpeg,*.JPEG,*.webp,*.WEBP", "Piece sheet images")
	_piece_file_dialog.file_selected.connect(func(path: String) -> void:
		App.set_setting("piece_custom_path", path)
		App.set_setting("piece_set", PieceIcons.SET_CUSTOM))
	add_child(_piece_file_dialog)

	_piece_sample_dialog = AcceptDialog.new()
	_piece_sample_dialog.title = Loc.t("SETTINGS_PIECE_SAMPLE_TITLE")
	var sample_body := VBoxContainer.new()
	sample_body.add_theme_constant_override("separation", 8)
	_piece_sample_dialog.add_child(sample_body)
	var sample_note := Label.new()
	sample_note.text = Loc.t("SETTINGS_PIECE_SAMPLE_NOTE")
	sample_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sample_body.add_child(sample_note)
	var sample_image := TextureRect.new()
	sample_image.texture = load("res://sprite_sheet_no_gradient.PNG")
	sample_image.custom_minimum_size = Vector2(260, 118) if _compact else Vector2(660, 240)
	sample_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sample_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sample_body.add_child(sample_image)
	add_child(_piece_sample_dialog)
	sample_piece.pressed.connect(_piece_sample_dialog.popup_centered)

	var pov := OptionButton.new()
	pov.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# One global orientation for every board; legacy values ("auto", "all") fall back to White.
	var pov_keys := ["SETTINGS_POV_WHITE", "SETTINGS_POV_BLACK"]
	for i in POVS.size():
		pov.add_item(Loc.t(pov_keys[i]), i)
	pov.select(maxi(0, POVS.find(String(App.settings["pov"]))))
	pov.item_selected.connect(func(i: int) -> void: App.set_setting("pov", POVS[i]))
	pov.tooltip_text = Loc.t("SETTINGS_VIEW_ONLY")
	_add_option_row(v, Loc.t("SETTINGS_BOARD_VIEW"), pov)

	_section(v, Loc.t("SETTINGS_SECTION_LANGUAGE"))
	var lang := OptionButton.new()
	lang.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lang.name = "LanguageOption"
	var codes := Loc.locales()
	for i in codes.size():
		lang.add_item(Loc.locale_label(codes[i]), i)
	lang.select(maxi(0, codes.find(String(App.settings["language"]))))
	lang.item_selected.connect(func(i: int) -> void:
		App.set_language(codes[i]))
	_add_option_row(v, Loc.t("SETTINGS_LANGUAGE"), lang)

	var hint := Label.new()
	hint.text = Loc.t("SETTINGS_LANGUAGE_HINT")
	hint.theme_type_variation = "Muted"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)

	var close := Button.new()
	close.text = Loc.t("SETTINGS_CLOSE")
	close.theme_type_variation = "AccentButton"
	close.custom_minimum_size = Vector2(0, 46 if _compact else 44)
	close.pressed.connect(func() -> void: _overlay.visible = false)
	v.add_child(close)


func _open_piece_file_dialog() -> void:
	if _piece_file_dialog != null:
		_piece_file_dialog.popup_centered_ratio(0.75)


func _show_piece_sample() -> void:
	if _piece_sample_dialog != null:
		_piece_sample_dialog.popup_centered()


# --------------------------------------------------- custom bot difficulty editor
func _build_diff_editor() -> void:
	_diff_overlay = Control.new()
	_diff_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_diff_overlay.visible = false
	add_child(_diff_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.78)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_diff_overlay.add_child(dim)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	var m := 10 if _compact else 24
	margin.add_theme_constant_override("margin_left", m)
	margin.add_theme_constant_override("margin_right", m)
	margin.add_theme_constant_override("margin_top", m)
	margin.add_theme_constant_override("margin_bottom", m)
	_diff_overlay.add_child(margin)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not _compact:
		panel.custom_minimum_size = Vector2(680, 0)
		margin.add_child(panel)
	else:
		margin.add_child(panel)
	# Desktop: center a fixed-width panel instead of stretching across the whole screen.
	var holder := CenterContainer.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	if not _compact:
		margin.remove_child(panel)
		holder.add_child(panel)
		panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		panel.custom_minimum_size = Vector2(680, 640)
		_diff_overlay.add_child(holder)
		var dim_index := _diff_overlay.get_children().find(dim)
		_diff_overlay.move_child(holder, dim_index + 1)
	else:
		# Compact: panel fills the margin and scrolls inside.
		pass
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if not _compact:
		scroll.custom_minimum_size = Vector2(680, 640)
	panel.add_child(scroll)
	UITheme.style_scrollbar(scroll.get_v_scroll_bar(), 6 if _compact else 8)
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 16)
	pad.add_theme_constant_override("margin_top", 12)
	pad.add_theme_constant_override("margin_bottom", 12)
	scroll.add_child(pad)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	pad.add_child(v)
	var head := Label.new()
	head.text = Loc.t("SETTINGS_CUSTOM_DIFF_TITLE")
	head.theme_type_variation = "ScreenTitle"
	head.add_theme_font_size_override("font_size", 26)
	v.add_child(head)
	var note := Label.new()
	note.text = Loc.t("SETTINGS_CUSTOM_DIFF_NOTE")
	note.theme_type_variation = "Muted"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)

	var name_edit := LineEdit.new()
	name_edit.placeholder_text = Loc.t("DEV_DIFF_NAME_PLACEHOLDER")
	name_edit.max_length = 32
	name_edit.text_changed.connect(func(_t: String) -> void: _show_diff_message("", false))
	_diff_fields["name"] = name_edit
	_add_option_row(v, Loc.t("DEV_DIFF_NAME"), name_edit)

	_section(v, Loc.t("DEV_DIFF_HEURISTIC"))
	var weight_defs := [
		["material", "DEV_DIFF_WEIGHT_MATERIAL", 1.0],
		["center", "DEV_DIFF_WEIGHT_CENTER", PVBot.DEFAULT_CENTER_WEIGHT],
		["king_safety", "DEV_DIFF_WEIGHT_KING", PVBot.DEFAULT_KING_SAFETY_WEIGHT],
		["mobility", "DEV_DIFF_WEIGHT_MOBILITY", 0.12],
	]
	for wd in weight_defs:
		_diff_spin_row(v, String(wd[1]), "w_" + String(wd[0]), 0.0, 5.0, 0.01, float(wd[2]))

	_section(v, Loc.t("DEV_DIFF_EVAL_PARAMS"))
	for def in PVBot.EVAL_PARAM_DEFS:
		var d: Dictionary = def
		var key := String(d["key"])
		_diff_spin_row(v, String(d["label"]), "p_" + key,
			float(d["min"]), float(d["max"]), float(d.get("step", 0.05)), float(d["default"]))

	_section(v, Loc.t("DEV_DIFF_SEARCH"))
	_diff_spin_row(v, "DEV_DIFF_MAX_DEPTH", "max_depth", 1, PVBot.MAX_DEPTH, 1, 2)
	_diff_spin_row(v, "DEV_DIFF_TIME_MS", "time_ms", 50, PVBot.MAX_TIME_MS, 50, 300)
	_diff_spin_row(v, "DEV_DIFF_MAX_NODES", "max_nodes", 200, PVBot.MAX_NODES, 1000, 5000)
	_diff_spin_row(v, "DEV_DIFF_RANDOMNESS", "randomness", 0.0, 1.0, 0.05, 0.0)
	_diff_check_row(v, "DEV_DIFF_QUIESCENCE", "quiescence", true)
	_diff_spin_row(v, "DEV_DIFF_QUIESCENCE_DEPTH", "quiescence_depth", 0, 3, 1, 2)
	_diff_spin_row(v, "DEV_DIFF_CHECK_EXTENSION", "check_extension", 0, 4, 1, 2)
	_diff_check_row(v, "DEV_DIFF_MULTIBOARD", "multiboard", true)

	_diff_predicted = Label.new()
	_diff_predicted.theme_type_variation = "ValueLabel"
	v.add_child(_diff_predicted)
	_diff_message = Label.new()
	_diff_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_diff_message)
	var save_btn := Button.new()
	save_btn.text = Loc.t("DEV_DIFF_SAVE")
	save_btn.theme_type_variation = "AccentButton"
	save_btn.custom_minimum_size.y = 44
	save_btn.pressed.connect(_save_diff)
	v.add_child(save_btn)

	_section(v, Loc.t("DEV_DIFF_SAVED_LIST"))
	_diff_list = VBoxContainer.new()
	_diff_list.add_theme_constant_override("separation", 6)
	v.add_child(_diff_list)
	var close_row := HBoxContainer.new()
	close_row.add_theme_constant_override("separation", 8)
	v.add_child(close_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_row.add_child(spacer)
	var close_btn := Button.new()
	close_btn.text = Loc.t("SETTINGS_CLOSE")
	close_btn.pressed.connect(func() -> void: _diff_overlay.visible = false)
	close_row.add_child(close_btn)


func _diff_spin_row(parent: Control, label_key: String, field: String, lo: float, hi: float, step: float, value: float) -> void:
	var sb := SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = step
	sb.value = value
	sb.custom_minimum_size.x = 110 if not _compact else 0
	sb.value_changed.connect(func(_v: float) -> void: _update_diff_predicted())
	_diff_fields[field] = sb
	_add_option_row(parent, Loc.t(label_key), sb)


func _diff_check_row(parent: Control, label_key: String, field: String, value: bool) -> void:
	var cb := CheckButton.new()
	cb.text = Loc.t(label_key)
	cb.button_pressed = value
	cb.toggled.connect(func(_on: bool) -> void: _update_diff_predicted())
	_diff_fields[field] = cb
	parent.add_child(cb)


func _open_diff_editor() -> void:
	if _diff_overlay == null:
		return
	var template: Dictionary = PVBot.base_difficulties()[1]
	for key in ["max_depth", "time_ms", "max_nodes", "randomness", "quiescence_depth", "check_extension"]:
		if _diff_fields.has(key):
			(_diff_fields[key] as SpinBox).set_value_no_signal(float(template.get(key, 0)))
	for key in ["quiescence", "multiboard"]:
		if _diff_fields.has(key):
			(_diff_fields[key] as CheckButton).set_pressed_no_signal(bool(template.get(key, false)))
	var weights: Dictionary = template.get("weights", PVBot.default_weights())
	for wk in PVBot.WEIGHT_KEYS:
		if _diff_fields.has("w_" + String(wk)):
			(_diff_fields["w_" + String(wk)] as SpinBox).set_value_no_signal(float(weights.get(wk, 0.0)))
	var eval_params: Dictionary = template.get("eval_params", PVBot.default_eval_params())
	for def in PVBot.EVAL_PARAM_DEFS:
		var pk := "p_" + String((def as Dictionary)["key"])
		if _diff_fields.has(pk):
			(_diff_fields[pk] as SpinBox).set_value_no_signal(float(eval_params.get(String((def as Dictionary)["key"]), 0.0)))
	if _diff_fields.has("name"):
		(_diff_fields["name"] as LineEdit).text = ""
	_show_diff_message("", false)
	_update_diff_predicted()
	_rebuild_diff_list()
	_diff_overlay.visible = true


func _collect_diff_config() -> Dictionary:
	var weights := {}
	for key in PVBot.WEIGHT_KEYS:
		var sb: SpinBox = _diff_fields.get("w_" + String(key), null)
		weights[key] = sb.value if sb != null else 0.0
	var eval_params := {}
	for def in PVBot.EVAL_PARAM_DEFS:
		var pkey := String((def as Dictionary)["key"])
		var psb: SpinBox = _diff_fields.get("p_" + pkey, null)
		eval_params[pkey] = psb.value if psb != null else float((def as Dictionary)["default"])
	return {
		"name": (_diff_fields["name"] as LineEdit).text if _diff_fields.has("name") else "",
		"max_depth": int((_diff_fields["max_depth"] as SpinBox).value),
		"time_ms": int((_diff_fields["time_ms"] as SpinBox).value),
		"max_nodes": int((_diff_fields["max_nodes"] as SpinBox).value),
		"randomness": float((_diff_fields["randomness"] as SpinBox).value),
		"quiescence": (_diff_fields["quiescence"] as CheckButton).button_pressed,
		"quiescence_depth": int((_diff_fields["quiescence_depth"] as SpinBox).value),
		"check_extension": int((_diff_fields["check_extension"] as SpinBox).value),
		"multiboard": (_diff_fields["multiboard"] as CheckButton).button_pressed,
		"weights": weights,
		"eval_params": eval_params,
	}


func _update_diff_predicted() -> void:
	if _diff_predicted == null or _diff_fields.is_empty():
		return
	var predicted: int = PVBot.estimate_compute_ms(_collect_diff_config())
	_diff_predicted.text = Loc.t("DEV_DIFF_PREDICTED", [predicted, PVBot.MAX_PREDICTED_MS])
	_diff_predicted.add_theme_color_override("font_color",
		Color("#ff8a8a") if predicted > PVBot.MAX_PREDICTED_MS else Color("#b9a88f"))


func _show_diff_message(text: String, bad: bool) -> void:
	if _diff_message == null:
		return
	_diff_message.text = text
	_diff_message.add_theme_color_override("font_color",
		Color("#ff8a8a") if bad else Color("#8fd3ff"))


func _save_diff() -> void:
	var cfg := _collect_diff_config()
	var res: Dictionary = PVBot.validate_config(cfg)
	if not bool(res.get("ok", false)):
		var key := String(res.get("error_key", ""))
		var msg := Loc.t(key)
		if key == "DEV_DIFF_ERR_TIME_HIGH":
			msg = Loc.t(key, [int(res.get("predicted_ms", 0)), PVBot.MAX_PREDICTED_MS])
		_show_diff_message(msg, true)
		return
	var name_text := String(cfg["name"]).strip_edges()
	cfg["name"] = name_text
	var slug := ""
	var lowered := name_text.to_lower()
	for i in lowered.length():
		var ch := lowered[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			slug += ch
		elif ch == " " or ch == "-" or ch == "_":
			slug += "_"
	if slug == "":
		slug = "custom"
	var base_id := "custom_" + slug
	var existing: Array = App.settings.get("custom_difficulties", [])
	var custom_id := base_id
	var suffix := 2
	while PVBot.DIFFICULTY_IDS.has(custom_id) or _custom_id_exists(existing, custom_id):
		custom_id = "%s_%d" % [base_id, suffix]
		suffix += 1
	cfg["id"] = custom_id
	cfg["title_key"] = ""
	var list: Array = existing.duplicate(true)
	list.append(cfg)
	App.set_setting("custom_difficulties", list)
	App.set_setting("bot_difficulty", custom_id)
	_show_diff_message(Loc.t("DEV_DIFF_SAVED", [name_text]), false)
	_rebuild_diff_list()


func _custom_id_exists(list: Array, id: String) -> bool:
	for entry in list:
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == id:
			return true
	return false


func _use_custom_diff(id: String) -> void:
	if not PVBot.is_selectable(id, App.settings.get("custom_difficulties", [])):
		return
	App.set_setting("bot_difficulty", id)
	_show_diff_message(Loc.t("DEV_DIFF_USING", [PVBot.difficulty_title(PVBot.find_difficulty(id, App.settings.get("custom_difficulties", [])))]), false)
	_rebuild_diff_list()


func _delete_custom_diff(id: String) -> void:
	var list: Array = []
	for entry in App.settings.get("custom_difficulties", []):
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == id:
			continue
		list.append((entry as Dictionary).duplicate(true))
	App.set_setting("custom_difficulties", list)
	if String(App.settings.get("bot_difficulty", "normal")) == id:
		App.set_setting("bot_difficulty", "normal")
	_show_diff_message(Loc.t("DEV_DIFF_DELETED"), false)
	_rebuild_diff_list()


func _rebuild_diff_list() -> void:
	if _diff_list == null:
		return
	for c in _diff_list.get_children():
		_diff_list.remove_child(c)
		c.queue_free()
	var entries: Array = PVBot.sanitize_custom_list(App.settings.get("custom_difficulties", []))
	var current := String(App.settings.get("bot_difficulty", "normal"))
	if entries.is_empty():
		var none := Label.new()
		none.text = Loc.t("DEV_DIFF_SAVED_NONE")
		none.theme_type_variation = "Muted"
		_diff_list.add_child(none)
		return
	for entry in entries:
		var cfg: Dictionary = entry
		var id := String(cfg.get("id", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var lbl := Label.new()
		var mark := " *" if id == current else ""
		lbl.text = Loc.t("DEV_DIFF_ROW", [String(cfg.get("name", "")), mark,
			int(cfg.get("max_depth", 1)), int(cfg.get("time_ms", 300)), int(cfg.get("max_nodes", 1000))])
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.clip_text = true
		row.add_child(lbl)
		var use_btn := Button.new()
		use_btn.text = Loc.t("DEV_DIFF_USE")
		use_btn.pressed.connect(_use_custom_diff.bind(id))
		row.add_child(use_btn)
		var del_btn := Button.new()
		del_btn.text = Loc.t("DEV_DIFF_DELETE")
		del_btn.pressed.connect(_delete_custom_diff.bind(id))
		row.add_child(del_btn)
		_diff_list.add_child(row)


func _add_option_row(parent: Control, text: String, option: Control) -> void:
	if _compact:
		# Stack the caption above the control on phones so long labels never clip.
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		var lbl := Label.new()
		lbl.text = text
		lbl.theme_type_variation = "ValueLabel"
		box.add_child(lbl)
		option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		option.custom_minimum_size.y = 44
		box.add_child(option)
		parent.add_child(box)
		return
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(190, 0)
	row.add_child(lbl)
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(option)
	parent.add_child(row)


func _slider_row(parent: Control, text: String, key: String, lo: float, hi: float, step: float) -> void:
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = float(App.settings[key])
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(func(x: float) -> void: App.set_setting(key, x))
	if _compact:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 4)
		var lbl := Label.new()
		lbl.text = text
		lbl.theme_type_variation = "ValueLabel"
		box.add_child(lbl)
		slider.custom_minimum_size.y = 40
		box.add_child(slider)
		parent.add_child(box)
		return
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(190, 0)
	row.add_child(lbl)
	row.add_child(slider)
	parent.add_child(row)


func _toggle(parent: Control, text: String, key: String) -> void:
	var c := CheckButton.new()
	c.text = text
	if _compact:
		c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c.custom_minimum_size.y = 40
	c.button_pressed = bool(App.settings[key])
	c.toggled.connect(func(on: bool) -> void: App.set_setting(key, on))
	parent.add_child(c)


# ------------------------------------------------------------- backdrop art
## Faint checker planes behind the wordmark, echoing the stacked boards of the artwork.
func _draw_backdrop(ctrl: Control) -> void:
	var s := ctrl.size
	var lw := maxf(280.0, s.x - _art_side())
	_plane(ctrl, Vector2(lw * 0.06, s.y * 0.16), 250.0, UITheme.X_GLOW, 0.10)
	_plane(ctrl, Vector2(lw * 0.64, s.y * 0.60), 310.0, UITheme.Z_GLOW, 0.09)
	_plane(ctrl, Vector2(lw * 0.36, s.y * 0.85), 180.0, UITheme.Y_GLOW, 0.06)


func _plane(ctrl: Control, c: Vector2, s: float, col: Color, a: float) -> void:
	var u := s / 8.0
	for r in 8:
		for f in 8:
			if (r + f) % 2 != 0:
				continue
			var p := func(ff: float, rr: float) -> Vector2:
				return c + Vector2((ff - 4.0) * u + (rr - 4.0) * u * 0.5, (rr - 4.0) * u * 0.55)
			var pts := PackedVector2Array([p.call(f, r), p.call(f + 1, r), p.call(f + 1, r + 1), p.call(f, r + 1)])
			ctrl.draw_colored_polygon(pts, Color(col.r, col.g, col.b, a))
