extends Control
## "Learn to play": the rules of Paivima on one scrollable page, opened from the home
## screen between Play and Campaign. The Play screen only holds match settings.
##
## The rule paragraphs are the shared RULES_DESC_* / MOD_* texts from
## localization/translations.csv (the same ones PVRules.describe() builds on).

const CONTENT_W := 1040.0

var _compact := false
var _page_margin: MarginContainer


func _ready() -> void:
	_compact = App.compact_ui
	theme = UITheme.build(App.font_scale())
	resized.connect(_on_resized)
	add_child(UITheme.make_background())

	_page_margin = MarginContainer.new()
	_page_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_page_margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10 if _compact else 14)
	_page_margin.add_child(root)

	if _compact:
		var head := VBoxContainer.new()
		head.add_theme_constant_override("separation", 2)
		root.add_child(head)
		var title := Label.new()
		title.text = Loc.t("MENU_LEARN")
		title.theme_type_variation = "ScreenTitle"
		title.add_theme_font_size_override("font_size", 30)
		head.add_child(title)
		var subtitle := Label.new()
		subtitle.text = Loc.t("LEARN_SUBTITLE")
		subtitle.theme_type_variation = "Muted"
		subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		head.add_child(subtitle)
	else:
		var head_row := HBoxContainer.new()
		head_row.add_theme_constant_override("separation", 16)
		root.add_child(head_row)
		var title := Label.new()
		title.text = Loc.t("MENU_LEARN")
		title.theme_type_variation = "ScreenTitle"
		head_row.add_child(title)
		var subtitle := Label.new()
		subtitle.text = Loc.t("LEARN_SUBTITLE")
		subtitle.theme_type_variation = "Muted"
		subtitle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head_row.add_child(subtitle)

	var panel := PanelContainer.new()
	if _compact:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		panel.custom_minimum_size = Vector2(CONTENT_W, 0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	UITheme.style_scrollbar(scroll.get_v_scroll_bar(), 6 if _compact else 8)
	# Keep the text clear of the vertical scrollbar drawn over the scroll area.
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 4 if _compact else 6)
	pad.add_theme_constant_override("margin_right", 12 if _compact else 20)
	pad.add_theme_constant_override("margin_top", 2)
	pad.add_theme_constant_override("margin_bottom", 6)
	scroll.add_child(pad)
	var body := RichTextLabel.new()
	body.name = "LearnBody"
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _compact:
		body.add_theme_font_size_override("normal_font_size", 17)
		body.add_theme_font_size_override("bold_font_size", 18)
		body.add_theme_constant_override("line_separation", 6)
	else:
		body.add_theme_font_size_override("normal_font_size", 15)
		body.add_theme_font_size_override("bold_font_size", 16)
		body.add_theme_constant_override("line_separation", 5)
	body.text = _rules_text()
	pad.add_child(body)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	root.add_child(bar)
	var back := Button.new()
	back.text = Loc.t("RULES_BACK")
	back.custom_minimum_size = Vector2(0 if _compact else 170, 48 if _compact else 44)
	back.pressed.connect(func() -> void: App.goto(App.MENU))
	bar.add_child(back)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	var play := Button.new()
	play.text = Loc.t("MENU_PLAY")
	play.theme_type_variation = "AccentButton"
	play.custom_minimum_size = Vector2(0 if _compact else 190, 48 if _compact else 44)
	play.pressed.connect(func() -> void: App.goto(App.RULES))
	bar.add_child(play)
	if _compact:
		back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_on_resized()


func _on_resized() -> void:
	if _page_margin == null:
		return
	if not _compact:
		for side in ["left", "right", "top", "bottom"]:
			_page_margin.add_theme_constant_override("margin_" + side, 28)
		return
	var w := size.x
	if w <= 0.0:
		w = get_viewport_rect().size.x
	var side := 12.0
	if w > 760.0:
		side = floorf((w - 760.0) * 0.5)
	_page_margin.add_theme_constant_override("margin_left", int(side))
	_page_margin.add_theme_constant_override("margin_right", int(side))
	_page_margin.add_theme_constant_override("margin_top", 12)
	_page_margin.add_theme_constant_override("margin_bottom", 12)


func _rules_text() -> String:
	# Use the same complete rule description displayed on the former right-hand rules
	# panel. It includes board/win conditions, time travel, clocks, spatial split,
	# cross-board movement, time controls and enabled mods.
	return "[b]%s[/b]\n\n%s" % [Loc.t("RULES_EXPLANATION_HEADING"), App.rules.describe()]
