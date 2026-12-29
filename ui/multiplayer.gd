extends Control
## Direct host/join screen for two-player ENet matches.

var _connection_id: LineEdit
var _status: Label


func _ready() -> void:
	theme = UITheme.build()
	add_child(UITheme.make_background())
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 0)
	center.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	panel.add_child(body)
	var title := Label.new()
	title.text = Loc.t("MULTI_TITLE")
	title.theme_type_variation = "ScreenTitle"
	body.add_child(title)
	var note := Label.new()
	note.text = Loc.t("MULTI_NOTE")
	note.theme_type_variation = "Muted"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(note)
	var host := Button.new()
	host.text = Loc.t("MULTI_HOST")
	host.custom_minimum_size.y = 48
	host.pressed.connect(_host_game)
	body.add_child(host)
	_connection_id = LineEdit.new()
	_connection_id.placeholder_text = Loc.t("MULTI_ID_PLACEHOLDER")
	_connection_id.text = "127.0.0.1:%d" % Net.DEFAULT_PORT
	body.add_child(_connection_id)
	var join := Button.new()
	join.text = Loc.t("MULTI_JOIN")
	join.custom_minimum_size.y = 48
	join.pressed.connect(_join_game)
	body.add_child(join)
	_status = Label.new()
	_status.theme_type_variation = "Muted"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_status)
	var back := Button.new()
	back.text = Loc.t("RULES_BACK")
	back.pressed.connect(func() -> void:
		Net.stop()
		App.goto(App.MENU))
	body.add_child(back)
	Net.connection_changed.connect(_on_connection_changed)


func _host_game() -> void:
	var err: Error = Net.host()
	if err != OK:
		_status.text = Loc.t("MULTI_ERROR", [Net.last_error])
		return
	App.goto(App.RULES)


func _join_game() -> void:
	var err: Error = Net.join(_connection_id.text)
	if err != OK:
		_status.text = Loc.t("MULTI_ERROR", [Net.last_error])
		return
	_status.text = Loc.t("MULTI_CONNECTING")


func _on_connection_changed() -> void:
	if Net.connected and not Net.is_host:
		_status.text = Loc.t("MULTI_WAIT_HOST")
	elif Net.last_error != "":
		_status.text = Loc.t("MULTI_ERROR", [Net.last_error])
