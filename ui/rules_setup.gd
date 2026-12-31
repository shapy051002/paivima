extends Control
## The rules-determining stage: pick clocks, clock mode and mods, then start the match.

var rules: PVRules

var _timed: CheckButton
var _minutes: SpinBox
var _inc: SpinBox
var _inc_mode: OptionButton
var _clock_opt: OptionButton
var _clock_desc: Label
var _clock_ids: Array = []
var _flag_checks := {}
var _freeze: SpinBox
var _freeze_mode: OptionButton
var _illegal: SpinBox
var _auto_draws: CheckButton
var _network_status: Label
var _start_button: Button
var _host_color_option: OptionButton
var _opponent_opt: OptionButton
var _bot_diff_opt: OptionButton
var _bot_color_opt: OptionButton
var _bot_diff_row: Control
var _bot_color_row: Control
var _bot_hint: Label
var _bot_diff_ids: Array = []
var _loading := true
var _compact := false
var _page_margin: MarginContainer


func _ready() -> void:
	_compact = App.compact_ui
	theme = UITheme.build(App.font_scale())
	rules = App.rules.clone()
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
		title.text = Loc.t("RULES_TITLE")
		title.theme_type_variation = "ScreenTitle"
		title.add_theme_font_size_override("font_size", 30)
		head.add_child(title)
		var subtitle := Label.new()
		subtitle.text = Loc.t("RULES_SUBTITLE")
		subtitle.theme_type_variation = "Muted"
		subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		head.add_child(subtitle)
		if Net.online and Net.is_host:
			var color_row := HBoxContainer.new()
			color_row.add_theme_constant_override("separation", 8)
			head.add_child(color_row)
			var color_label := Label.new()
			color_label.text = Loc.t("MULTI_HOST_COLOR")
			color_label.theme_type_variation = "Muted"
			color_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			color_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			color_row.add_child(color_label)
			_host_color_option = OptionButton.new()
			_host_color_option.custom_minimum_size.y = 42
			_host_color_option.add_item(Loc.t("COLOR_WHITE"), PV.WHITE)
			_host_color_option.add_item(Loc.t("COLOR_BLACK"), PV.BLACK)
			_host_color_option.add_item(Loc.t("MULTI_RANDOM"), 2)
			_host_color_option.select(2)
			color_row.add_child(_host_color_option)
	else:
		var head_row := HBoxContainer.new()
		head_row.add_theme_constant_override("separation", 16)
		root.add_child(head_row)
		var title := Label.new()
		title.text = Loc.t("RULES_TITLE")
		title.theme_type_variation = "ScreenTitle"
		head_row.add_child(title)
		var subtitle := Label.new()
		subtitle.text = Loc.t("RULES_SUBTITLE")
		subtitle.theme_type_variation = "Muted"
		subtitle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head_row.add_child(subtitle)
		if Net.online and Net.is_host:
			var header_spacer := Control.new()
			header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			head_row.add_child(header_spacer)
			var color_label := Label.new()
			color_label.text = Loc.t("MULTI_HOST_COLOR")
			color_label.theme_type_variation = "Muted"
			head_row.add_child(color_label)
			_host_color_option = OptionButton.new()
			_host_color_option.add_item(Loc.t("COLOR_WHITE"), PV.WHITE)
			_host_color_option.add_item(Loc.t("COLOR_BLACK"), PV.BLACK)
			_host_color_option.add_item(Loc.t("MULTI_RANDOM"), 2)
			_host_color_option.select(2)
			head_row.add_child(_host_color_option)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)

	# Settings only: the rules themselves live on the home screen under "Learn to play".
	var left := PanelContainer.new()
	if _compact:
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		left.custom_minimum_size = Vector2(820, 0)
		left.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(left)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	UITheme.style_scrollbar(scroll.get_v_scroll_bar(), 6 if _compact else 8)
	# Keep the option controls clear of the vertical scrollbar drawn over the scroll area.
	var pad := MarginContainer.new()
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 4)
	pad.add_theme_constant_override("margin_right", 12 if _compact else 18)
	pad.add_theme_constant_override("margin_top", 2)
	pad.add_theme_constant_override("margin_bottom", 4)
	scroll.add_child(pad)
	var opts := VBoxContainer.new()
	opts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opts.add_theme_constant_override("separation", 10)
	pad.add_child(opts)
	_build_options(opts)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	root.add_child(bar)
	var back := Button.new()
	back.text = Loc.t("RULES_BACK")
	back.custom_minimum_size = Vector2(0 if _compact else 110, 48 if _compact else 44)
	back.pressed.connect(func() -> void:
		if Net.online:
			Net.stop()
		App.goto(App.MENU))
	bar.add_child(back)
	if not _compact:
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(spacer)
	var start := Button.new()
	_start_button = start
	start.text = Loc.t("RULES_START")
	start.theme_type_variation = "AccentButton"
	start.custom_minimum_size = Vector2(0 if _compact else 190, 48 if _compact else 44)
	start.pressed.connect(_start)
	bar.add_child(start)
	if _compact:
		back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if Net.online:
		_network_status = Label.new()
		_network_status.theme_type_variation = "Muted"
		_network_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		root.add_child(_network_status)
		Net.connection_changed.connect(_update_network_status)
		_update_network_status()

	_load_controls()
	_loading = false
	_changed()


func _section(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text.to_upper()
	l.theme_type_variation = "Caption"
	l.add_theme_color_override("font_color", UITheme.ACCENT)
	parent.add_child(l)


func _heading(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Heading"
	parent.add_child(l)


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
	if w > 960.0:
		side = floorf((w - 960.0) * 0.5)
	_page_margin.add_theme_constant_override("margin_left", int(side))
	_page_margin.add_theme_constant_override("margin_right", int(side))
	_page_margin.add_theme_constant_override("margin_top", 12)
	_page_margin.add_theme_constant_override("margin_bottom", 12)


func _row(parent: Control, text: String, ctrl: Control) -> Control:
	if _compact:
		# Stack label above control on phones so labels never squeeze the inputs.
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		var l := Label.new()
		l.text = text
		l.theme_type_variation = "ValueLabel"
		box.add_child(l)
		ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ctrl.custom_minimum_size.y = maxf(ctrl.custom_minimum_size.y, 40.0)
		box.add_child(ctrl)
		parent.add_child(box)
		return box
	var h := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(210, 0)
	l.theme_type_variation = "ValueLabel"
	h.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctrl)
	parent.add_child(h)
	return h


func _spin(lo: float, hi: float, step: float, suffix: String) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.suffix = suffix
	s.value_changed.connect(func(_v: float) -> void: _changed())
	return s


func _build_options(opts: VBoxContainer) -> void:
	_section(opts, Loc.t("RULES_SECTION_PRESETS"))
	var presets: BoxContainer = VBoxContainer.new() if _compact else HBoxContainer.new()
	presets.add_theme_constant_override("separation", 8)
	opts.add_child(presets)
	var preset_defs := [
		["RULES_PRESET_CLASSICAL", true, 10.0, 15.0, PVRules.INC_CAPTURE],
		["RULES_PRESET_BLITZ", true, 3.0, 2.0, PVRules.INC_EVERY_MOVE],
		["RULES_PRESET_UNTIMED", false, 10.0, 0.0, PVRules.INC_NONE],
	]
	for p in preset_defs:
		var b := Button.new()
		b.text = Loc.t(p[0])
		b.pressed.connect(_preset.bind(p[1], p[2], p[3], p[4]))
		if _compact:
			b.custom_minimum_size.y = 44
		presets.add_child(b)

	if not Net.online:
		_heading(opts, Loc.t("RULES_SECTION_OPPONENT"))
		_opponent_opt = OptionButton.new()
		_opponent_opt.add_item(Loc.t("RULES_OPPONENT_HUMAN"), 0)
		_opponent_opt.add_item(Loc.t("RULES_OPPONENT_BOT"), 1)
		_opponent_opt.item_selected.connect(func(_i: int) -> void: _on_opponent_changed())
		_row(opts, Loc.t("RULES_OPPONENT"), _opponent_opt)

		_bot_diff_opt = OptionButton.new()
		var custom: Variant = App.settings.get("custom_difficulties", [])
		for entry in PVBot.all_difficulties(custom):
			var cfg: Dictionary = entry
			_bot_diff_ids.append(String(cfg.get("id", "normal")))
			_bot_diff_opt.add_item(PVBot.difficulty_title(cfg))
		_bot_diff_opt.item_selected.connect(func(i: int) -> void:
			if i >= 0 and i < _bot_diff_ids.size():
				App.set_setting("bot_difficulty", String(_bot_diff_ids[i])))
		_bot_diff_row = _row(opts, Loc.t("RULES_BOT_DIFFICULTY"), _bot_diff_opt)

		_bot_color_opt = OptionButton.new()
		_bot_color_opt.add_item(Loc.t("COLOR_WHITE"), PV.WHITE)
		_bot_color_opt.add_item(Loc.t("COLOR_BLACK"), PV.BLACK)
		_bot_color_opt.item_selected.connect(func(_i: int) -> void:
			App.set_setting("bot_player_color", "black" if _bot_color_opt.get_selected_id() == PV.BLACK else "white"))
		_bot_color_row = _row(opts, Loc.t("RULES_BOT_PLAY_AS"), _bot_color_opt)
		_bot_hint = Label.new()
		_bot_hint.text = Loc.t("RULES_BOT_HINT")
		_bot_hint.theme_type_variation = "Muted"
		_bot_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		opts.add_child(_bot_hint)

	_heading(opts, Loc.t("RULES_SECTION_CLOCKS"))
	_timed = CheckButton.new()
	_timed.text = Loc.t("RULES_TIMED")
	if _compact:
		_timed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_timed.custom_minimum_size.y = 40
	_timed.toggled.connect(func(_on: bool) -> void: _changed())
	opts.add_child(_timed)
	_minutes = _spin(1, 180, 1, Loc.t("RULES_MINUTES_SUFFIX"))
	_row(opts, Loc.t("RULES_TIME_PER_SIDE"), _minutes)
	_inc = _spin(0, 120, 1, Loc.t("RULES_SECONDS_SUFFIX"))
	_row(opts, Loc.t("RULES_INCREMENT"), _inc)
	_inc_mode = OptionButton.new()
	_inc_mode.add_item(Loc.t("RULES_INC_NONE"), PVRules.INC_NONE)
	_inc_mode.add_item(Loc.t("RULES_INC_CAPTURE"), PVRules.INC_CAPTURE)
	_inc_mode.add_item(Loc.t("RULES_INC_EVERY_MOVE"), PVRules.INC_EVERY_MOVE)
	_inc_mode.item_selected.connect(func(_i: int) -> void: _changed())
	_row(opts, Loc.t("RULES_INC_APPLIES"), _inc_mode)

	_clock_opt = OptionButton.new()
	for m in PVMods.of_kind("clock"):
		_clock_opt.add_item(m.title)
		_clock_ids.append(m.id)
	_clock_opt.item_selected.connect(func(_i: int) -> void: _changed())
	_row(opts, Loc.t("RULES_CLOCK_MODE"), _clock_opt)
	_clock_desc = Label.new()
	_clock_desc.theme_type_variation = "Muted"
	_clock_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	opts.add_child(_clock_desc)

	_heading(opts, Loc.t("RULES_SECTION_MODS"))
	for m in PVMods.of_kind("flag"):
		var c := CheckButton.new()
		c.text = m.title
		if _compact:
			c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			c.custom_minimum_size.y = 40
		c.toggled.connect(func(_on: bool) -> void: _changed())
		opts.add_child(c)
		_flag_checks[m.id] = c
		var d := Label.new()
		d.text = m.description
		d.theme_type_variation = "Muted"
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		opts.add_child(d)

	_heading(opts, Loc.t("RULES_SECTION_OTHER"))
	_freeze_mode = OptionButton.new()
	_freeze_mode.add_item(Loc.t("RULES_FREEZE_SCALED"), 1)
	_freeze_mode.add_item(Loc.t("RULES_FREEZE_FIXED"), 0)
	_freeze_mode.item_selected.connect(func(_i: int) -> void: _changed())
	_row(opts, Loc.t("RULES_FREEZE_MODE"), _freeze_mode)
	_freeze = _spin(1, 3, 1, Loc.t("RULES_TURNS_SUFFIX"))
	_row(opts, Loc.t("RULES_FREEZE_DURATION"), _freeze)
	_illegal = _spin(0, 20, 1, Loc.t("RULES_ILLEGAL_SUFFIX"))
	_row(opts, Loc.t("RULES_ILLEGAL_LIMIT"), _illegal)
	_auto_draws = CheckButton.new()
	_auto_draws.text = Loc.t("RULES_AUTO_DRAWS")
	if _compact:
		_auto_draws.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_auto_draws.custom_minimum_size.y = 40
	_auto_draws.toggled.connect(func(_on: bool) -> void: _changed())
	opts.add_child(_auto_draws)
	_on_resized()


func _on_opponent_changed() -> void:
	if _opponent_opt == null:
		return
	App.set_setting("bot_enabled", _opponent_opt.get_selected_id() == 1)
	_update_bot_visibility()


func _update_bot_visibility() -> void:
	if _opponent_opt == null:
		return
	var show_bot := _opponent_opt.get_selected_id() == 1
	if _bot_diff_row != null:
		_bot_diff_row.visible = show_bot
	if _bot_color_row != null:
		_bot_color_row.visible = show_bot
	if _bot_hint != null:
		_bot_hint.visible = show_bot


func _load_controls() -> void:
	if _opponent_opt != null:
		_opponent_opt.select(1 if bool(App.settings.get("bot_enabled", false)) else 0)
		if _bot_diff_opt != null:
			var current_id := String(App.settings.get("bot_difficulty", "normal"))
			var idx := _bot_diff_ids.find(current_id)
			if idx < 0:
				idx = _bot_diff_ids.find("normal")
			_bot_diff_opt.select(maxi(0, idx))
		if _bot_color_opt != null:
			var human_black := String(App.settings.get("bot_player_color", "white")) == "black"
			_bot_color_opt.select(1 if human_black else 0)
		_update_bot_visibility()
	_timed.button_pressed = rules.timed
	_minutes.value = rules.start_time / 60.0
	_inc.value = rules.increment
	_inc_mode.select(maxi(0, _inc_mode.get_item_index(rules.increment_mode)))
	_clock_opt.select(maxi(0, _clock_ids.find(rules.clock_mode)))
	for id in _flag_checks:
		(_flag_checks[id] as CheckButton).button_pressed = rules.flag(id)
	_freeze.value = rules.freeze_turns
	_freeze_mode.select(0 if rules.freeze_distance else 1)
	_illegal.value = rules.max_illegal_attempts
	_auto_draws.button_pressed = rules.draw_move_limit > 0


func _preset(timed: bool, minutes: float, inc: float, mode: int) -> void:
	_loading = true
	_timed.button_pressed = timed
	_minutes.value = minutes
	_inc.value = inc
	_inc_mode.select(maxi(0, _inc_mode.get_item_index(mode)))
	_loading = false
	_changed()


func _changed() -> void:
	if _loading:
		return
	rules.timed = _timed.button_pressed
	rules.start_time = _minutes.value * 60.0
	rules.increment = _inc.value
	rules.increment_mode = _inc_mode.get_selected_id()
	rules.clock_mode = _clock_ids[maxi(0, _clock_opt.selected)]
	for id in _flag_checks:
		rules.flags[id] = (_flag_checks[id] as CheckButton).button_pressed
	rules.freeze_turns = int(_freeze.value)
	rules.freeze_distance = _freeze_mode.get_selected_id() == 1
	_freeze.editable = not rules.freeze_distance
	rules.max_illegal_attempts = int(_illegal.value)
	rules.draw_move_limit = 150 if _auto_draws.button_pressed else 0
	rules.repetition_limit = 5 if _auto_draws.button_pressed else 0
	_minutes.editable = rules.timed
	_inc.editable = rules.timed
	_inc_mode.disabled = not rules.timed
	_clock_desc.text = rules.clock_mod().description


func _start() -> void:
	App.rules = rules.clone()
	App.save_settings()
	if Net.online:
		var host_color := _host_color_option.get_selected_id() if _host_color_option != null else -1
		if not Net.start_match(rules.to_dict(), host_color):
			_update_network_status()
		return
	App.goto(App.GAME)


func _update_network_status() -> void:
	if _network_status == null or _start_button == null or not Net.online:
		return
	if Net.is_host:
		_network_status.text = Loc.t("MULTI_SHARE_ID", [Net.connection_id, Loc.t("MULTI_CONNECTED") if Net.connected else Loc.t("MULTI_WAITING")])
		_start_button.disabled = not Net.connected
	else:
		_network_status.text = Loc.t("MULTI_WAIT_HOST")
		_start_button.disabled = true
