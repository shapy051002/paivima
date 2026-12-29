extends Control
## Placeholder for the story campaign and the 2.5D free-roam exploration.


func _ready() -> void:
	theme = UITheme.build()
	add_child(UITheme.make_background())

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)

	var head := Label.new()
	head.text = Loc.t("CAMPAIGN_TITLE")
	head.theme_type_variation = "ScreenTitle"
	v.add_child(head)

	var body := Label.new()
	body.text = Loc.t("CAMPAIGN_BODY")
	body.theme_type_variation = "ValueLabel"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body)

	var back := Button.new()
	back.text = Loc.t("CAMPAIGN_BACK")
	back.theme_type_variation = "AccentButton"
	back.custom_minimum_size = Vector2(0, 44)
	back.pressed.connect(func() -> void: App.goto(App.MENU))
	v.add_child(back)
