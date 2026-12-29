extends Control
## Direct host/join screen for two-player ENet matches.

var _connection_id: LineEdit
var _status: Label
var _signal_box: TextEdit
var _last_signal := ""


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
	note.text = Loc.t("MULTI_NOTE") if not OS.has_feature("web") else "WebRTC uses manual signaling: create an offer, send it to the other device, then exchange the answer. Both devices must stay on this page while connecting."
	note.theme_type_variation = "Muted"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(note)
	var host := Button.new()
	host.text = Loc.t("MULTI_HOST") if not OS.has_feature("web") else "Create WebRTC offer"
	host.custom_minimum_size.y = 48
	host.pressed.connect(_host_game)
	body.add_child(host)
	if OS.has_feature("web"):
		_signal_box = TextEdit.new()
		_signal_box.custom_minimum_size = Vector2(0, 150)
		_signal_box.placeholder_text = "Paste the other device's offer or answer here. Generated signals appear here too."
		body.add_child(_signal_box)
	else:
		_connection_id = LineEdit.new()
		_connection_id.placeholder_text = Loc.t("MULTI_ID_PLACEHOLDER")
		_connection_id.text = "127.0.0.1:%d" % Net.DEFAULT_PORT
		body.add_child(_connection_id)
	var join := Button.new()
	join.text = Loc.t("MULTI_JOIN") if not OS.has_feature("web") else "Apply signal / create answer"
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
	if not OS.has_feature("web"):
		App.goto(App.RULES)
	else:
		_status.text = "Offer created. Share the signal below. When the other device sends back an answer, paste it here and press Apply signal."


func _join_game() -> void:
	var err: Error = Net.apply_webrtc_signal(_signal_box.text) if OS.has_feature("web") else Net.join(_connection_id.text)
	if err != OK:
		_status.text = Loc.t("MULTI_ERROR", [Net.last_error])
		return
	_status.text = "Signal applied. Wait for ICE gathering, then send the generated signal to the other device." if OS.has_feature("web") else Loc.t("MULTI_CONNECTING")


func _on_connection_changed() -> void:
	if OS.has_feature("web") and Net.connected and Net.is_host:
		App.goto(App.RULES)
		return
	if Net.connected and not Net.is_host:
		_status.text = Loc.t("MULTI_WAIT_HOST")
	elif Net.last_error != "":
		_status.text = Loc.t("MULTI_ERROR", [Net.last_error])


func _process(_delta: float) -> void:
	if not OS.has_feature("web") or _signal_box == null:
		return
	var signal_text := Net.get_webrtc_signal()
	if not signal_text.is_empty() and signal_text != _last_signal:
		_last_signal = signal_text
		_signal_box.text = signal_text
		_status.text = "Signal ready. Copy it to the other device. After the peer replies, paste that reply here and press Apply signal."
