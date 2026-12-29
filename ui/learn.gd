extends Control
## "Learn to play": the rules of Paivima on one scrollable page, opened from the home
## screen between Play and Campaign. The Play screen only holds match settings.
##
## The rule paragraphs are the shared RULES_DESC_* / MOD_* texts from
## localization/translations.csv (the same ones PVRules.describe() builds on).

const CONTENT_W := 1040.0


func _ready() -> void:
	theme = UITheme.build()
	add_child(UITheme.make_background())

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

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
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(CONTENT_W, 0)
	root.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	UITheme.style_scrollbar(scroll.get_v_scroll_bar(), 8)
	# Keep the text clear of the vertical scrollbar drawn over the scroll area.
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 6)
	pad.add_theme_constant_override("margin_right", 20)
	pad.add_theme_constant_override("margin_top", 2)
	pad.add_theme_constant_override("margin_bottom", 6)
	scroll.add_child(pad)
	var body := RichTextLabel.new()
	body.name = "LearnBody"
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
	back.custom_minimum_size = Vector2(170, 44)
	back.pressed.connect(func() -> void: App.goto(App.MENU))
	bar.add_child(back)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	var play := Button.new()
	play.text = Loc.t("MENU_PLAY")
	play.theme_type_variation = "AccentButton"
	play.custom_minimum_size = Vector2(190, 44)
	play.pressed.connect(func() -> void: App.goto(App.RULES))
	bar.add_child(play)


func _rules_text() -> String:
	# Use the same complete rule description displayed on the former right-hand rules
	# panel. It includes board/win conditions, time travel, clocks, spatial split,
	# cross-board movement, time controls and enabled mods.
	return "[b]%s[/b]\n\n%s" % [Loc.t("RULES_EXPLANATION_HEADING"), App.rules.describe()]
