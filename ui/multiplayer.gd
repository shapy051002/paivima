extends Control
## Two-player host/join screen. Desktop builds use ENet (IP:port). Web builds use a
## one-code WebRTC handshake: the host creates a short code, the guest enters it, and the
## browsers exchange offers/answers automatically. Text fields get explicit Copy/Paste/Clear
## buttons with a JavaScript clipboard fallback because long-press editing inside the canvas
## is unreliable on mobile browsers.

var _connection_id: LineEdit
var _code_field: LineEdit
var _host_code_field: LineEdit
var _host_code_box: Control
var _status: Label
var _host_btn: Button
var _join_btn: Button
var _paste_btn: Button
var _clear_join_btn: Button
var _copy_btn: Button
var _clear_host_btn: Button
var _back_btn: Button
var _note: Label
var _compact := false
var _page_margin: MarginContainer
var _panel: PanelContainer
var _clipboard_callbacks: Array = []


func _ready() -> void:
	_compact = App.compact_ui
	theme = UITheme.build(App.font_scale())
	resized.connect(_on_resized)
	add_child(UITheme.make_background())

	if _compact:
		var scroll := ScrollContainer.new()
		scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		add_child(scroll)
		_page_margin = MarginContainer.new()
		_page_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_page_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_page_margin.add_theme_constant_override("margin_top", 12)
		_page_margin.add_theme_constant_override("margin_bottom", 12)
		scroll.add_child(_page_margin)
		_panel = PanelContainer.new()
		_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		_page_margin.add_child(_panel)
	else:
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(center)
		_panel = PanelContainer.new()
		_panel.custom_minimum_size = Vector2(600, 0)
		center.add_child(_panel)

	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14 if _compact else 12)
	_panel.add_child(body)

	var title := Label.new()
	title.text = Loc.t("MULTI_TITLE")
	title.theme_type_variation = "ScreenTitle"
	if _compact:
		title.add_theme_font_size_override("font_size", 30)
	body.add_child(title)

	var web := OS.has_feature("web")
	_note = Label.new()
	_note.text = Loc.t("MULTI_WEB_NOTE") if web else Loc.t("MULTI_NOTE")
	_note.theme_type_variation = "Muted"
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_note)

	_host_btn = _make_button(Loc.t("MULTI_CREATE_CODE") if web else Loc.t("MULTI_HOST"), _host_game, true)
	body.add_child(_host_btn)

	if web:
		_build_web_code_ui(body)
	else:
		_connection_id = LineEdit.new()
		_connection_id.placeholder_text = Loc.t("MULTI_ID_PLACEHOLDER")
		_connection_id.text = "127.0.0.1:%d" % Net.DEFAULT_PORT
		_connection_id.selecting_enabled = true
		_connection_id.context_menu_enabled = true
		_connection_id.virtual_keyboard_enabled = true
		_connection_id.custom_minimum_size.y = 48 if _compact else 40
		_connection_id.add_theme_font_size_override("font_size", 18 if _compact else 15)
		body.add_child(_connection_id)
		_join_btn = _make_button(Loc.t("MULTI_JOIN"), _join_game, false)
		body.add_child(_join_btn)

	_status = Label.new()
	_status.theme_type_variation = "Muted"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 24)
	body.add_child(_status)

	_back_btn = _make_button(Loc.t("RULES_BACK"), _back)
	body.add_child(_back_btn)
	Net.connection_changed.connect(_on_connection_changed)
	_on_resized()


func _make_button(text: String, action: Callable, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 48 if _compact else 44
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if accent:
		b.theme_type_variation = "AccentButton"
	b.pressed.connect(action)
	return b


func _section_label(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Caption"
	l.add_theme_color_override("font_color", UITheme.ACCENT)
	parent.add_child(l)
	return l


func _code_edit(placeholder: String, read_only := false) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.editable = not read_only
	field.selecting_enabled = true
	field.context_menu_enabled = true
	field.virtual_keyboard_enabled = not read_only
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.custom_minimum_size.y = 50 if _compact else 40
	field.add_theme_font_size_override("font_size", 22 if _compact else 17)
	if read_only:
		field.alignment = HORIZONTAL_ALIGNMENT_CENTER
		field.caret_blink = false
	return field


func _build_web_code_ui(body: VBoxContainer) -> void:
	# Host code (hidden until a code is created): large selectable read-only field.
	_host_code_box = VBoxContainer.new()
	_host_code_box.add_theme_constant_override("separation", 6)
	_host_code_box.visible = false
	body.add_child(_host_code_box)
	_section_label(_host_code_box, Loc.t("MULTI_YOUR_CODE"))
	_host_code_field = _code_edit("", true)
	_host_code_box.add_child(_host_code_field)
	var host_actions := HBoxContainer.new()
	host_actions.add_theme_constant_override("separation", 8)
	_host_code_box.add_child(host_actions)
	_copy_btn = _make_button(Loc.t("MULTI_COPY"), _copy_host_code)
	host_actions.add_child(_copy_btn)
	_clear_host_btn = _make_button(Loc.t("MULTI_CLEAR"), _clear_host_code)
	host_actions.add_child(_clear_host_btn)

	# Guest join code field + explicit mobile-friendly controls.
	_section_label(body, Loc.t("MULTI_JOIN_SECTION"))
	_code_field = _code_edit(Loc.t("MULTI_CODE_PLACEHOLDER"))
	_code_field.max_length = 24
	_code_field.text_submitted.connect(func(_t: String) -> void: _join_game())
	body.add_child(_code_field)
	var join_actions := HBoxContainer.new()
	join_actions.add_theme_constant_override("separation", 8)
	body.add_child(join_actions)
	_paste_btn = _make_button(Loc.t("MULTI_PASTE"), _paste_into_code)
	join_actions.add_child(_paste_btn)
	_clear_join_btn = _make_button(Loc.t("MULTI_CLEAR"), _clear_join_code)
	join_actions.add_child(_clear_join_btn)
	_join_btn = _make_button(Loc.t("MULTI_JOIN"), _join_game, true)
	join_actions.add_child(_join_btn)


func _on_resized() -> void:
	if _page_margin == null:
		return
	var w := size.x
	if w <= 0.0:
		w = get_viewport_rect().size.x
	var side := 12.0
	if w > 520.0:
		side = floorf((w - 520.0) * 0.5)
	_page_margin.add_theme_constant_override("margin_left", int(side))
	_page_margin.add_theme_constant_override("margin_right", int(side))


func _host_game() -> void:
	var err: Error = Net.host()
	if err != OK:
		_status.text = Loc.t("MULTI_ERROR", [Net.last_error])
		return
	if not OS.has_feature("web"):
		App.goto(App.RULES)
		return
	var code := Net.connection_id
	if _host_code_field != null:
		_host_code_field.text = code
	if _host_code_box != null:
		_host_code_box.visible = true
	if _host_btn != null:
		_host_btn.text = Loc.t("MULTI_NEW_CODE")
	if _join_btn != null:
		_join_btn.disabled = false
	_status.text = Loc.t("MULTI_HOST_CODE_READY")


func _join_game() -> void:
	var err: Error
	if OS.has_feature("web"):
		err = Net.join(_code_field.text)
	else:
		err = Net.join(_connection_id.text)
	if err != OK:
		_status.text = Loc.t("MULTI_ERROR", [Net.last_error])
		if _join_btn != null:
			_join_btn.disabled = false
		return
	if OS.has_feature("web"):
		_code_field.text = Net.connection_id
		_status.text = Loc.t("MULTI_LOOKING_HOST")
		if _join_btn != null:
			_join_btn.disabled = true
	else:
		_status.text = Loc.t("MULTI_CONNECTING")


func _on_connection_changed() -> void:
	if not is_inside_tree():
		return
	if _join_btn != null:
		var waiting_guest := OS.has_feature("web") and Net.online and not Net.is_host and not Net.connected and Net.last_error == ""
		_join_btn.disabled = waiting_guest
	if not OS.has_feature("web"):
		if Net.connected and not Net.is_host:
			_status.text = Loc.t("MULTI_WAIT_HOST")
		elif Net.last_error != "":
			_status.text = Loc.t("MULTI_ERROR", [Net.last_error])
		return
	if Net.connected:
		if Net.is_host:
			App.goto(App.RULES)
			return
		_status.text = Loc.t("MULTI_WAIT_HOST")
	elif Net.last_error != "":
		_status.text = Loc.t("MULTI_ERROR", [Net.last_error])


func _back() -> void:
	Net.stop()
	App.goto(App.MENU)


# ------------------------------------------------------------- clipboard helpers
func _copy_host_code() -> void:
	if _host_code_field == null:
		return
	var text := _host_code_field.text.strip_edges()
	if text == "":
		return
	_host_code_field.select_all()
	_host_code_field.grab_focus()
	_copy_text(text)


func _copy_text(text: String) -> void:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		_copy_web_async(text)
	else:
		DisplayServer.clipboard_set(text)
		_status.text = Loc.t("MULTI_COPIED")


func _copy_web_async(text: String) -> void:
	var window = JavaScriptBridge.get_interface("window")
	if window == null:
		DisplayServer.clipboard_set(text)
		_status.text = Loc.t("MULTI_COPIED")
		return
	var cb := JavaScriptBridge.create_callback(_on_web_copy)
	_clipboard_callbacks.append(cb)
	window.paivimaCopyCallback = cb
	var js := "(function(t, cb) { function fallback() { try { var a = document.createElement('textarea'); a.value = t; a.style.position = 'fixed'; a.style.left = '-9999px'; document.body.appendChild(a); a.focus(); a.select(); var ok = document.execCommand('copy'); document.body.removeChild(a); cb(!!ok); } catch (e) { cb(false); } } if (navigator.clipboard && navigator.clipboard.writeText) { navigator.clipboard.writeText(t).then(function() { cb(true); }).catch(fallback); } else { fallback(); } })(" + JSON.stringify(text) + ", window.paivimaCopyCallback);"
	JavaScriptBridge.eval(js)


func _on_web_copy(args: Array) -> void:
	if not is_inside_tree():
		return
	var ok := args.size() > 0 and bool(args[0])
	_status.text = Loc.t("MULTI_COPIED") if ok else Loc.t("MULTI_COPY_FAILED")


func _paste_into_code() -> void:
	if _code_field == null:
		return
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		_paste_web_async()
		return
	var text := DisplayServer.clipboard_get().strip_edges()
	_apply_pasted_code(text)


func _paste_web_async() -> void:
	var window = JavaScriptBridge.get_interface("window")
	if window == null:
		_apply_pasted_code("")
		return
	var cb := JavaScriptBridge.create_callback(_on_web_paste)
	_clipboard_callbacks.append(cb)
	window.paivimaPasteCallback = cb
	JavaScriptBridge.eval("(function(cb) { if (navigator.clipboard && navigator.clipboard.readText) { navigator.clipboard.readText().then(function(t) { cb(t || ''); }).catch(function() { cb(''); }); } else { cb(''); } })(window.paivimaPasteCallback);")


func _on_web_paste(args: Array) -> void:
	if not is_inside_tree():
		return
	var text := ""
	if args.size() > 0:
		text = String(args[0]).strip_edges()
	_apply_pasted_code(text)


func _apply_pasted_code(text: String) -> void:
	if text == "":
		_status.text = Loc.t("MULTI_PASTE_FAILED")
		if _code_field != null:
			_code_field.grab_focus()
		return
	if _code_field != null:
		_code_field.text = text
		_code_field.caret_column = text.length()
	_status.text = ""
	if _join_btn != null:
		_join_btn.disabled = false


func _clear_join_code() -> void:
	if _code_field != null:
		_code_field.text = ""
		_code_field.grab_focus()
	_status.text = ""
	if _join_btn != null:
		_join_btn.disabled = false


func _clear_host_code() -> void:
	if OS.has_feature("web") and Net.online and Net.is_host:
		Net.stop()
	if _host_code_field != null:
		_host_code_field.text = ""
	if _host_code_box != null:
		_host_code_box.visible = false
	if _host_btn != null:
		_host_btn.text = Loc.t("MULTI_CREATE_CODE")
	_status.text = ""


func _exit_tree() -> void:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		JavaScriptBridge.eval("window.paivimaCopyCallback = null; window.paivimaPasteCallback = null;")
	_clipboard_callbacks.clear()
