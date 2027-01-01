extends Control
## The Paivima match screen (2D). All rules live in PVMatch / PVGame / PVBoard;
## this script only turns clicks into actions and shows the state.

enum Mode { IDLE, SELECTED, INTEL, TT, SPLIT1, SPLIT2, CROSS }

const KIND_COLORS := {
	"info": Color("#241c17"), "warn": Color("#4a3216"), "bad": Color("#5a1f2a"),
	"rift": Color("#3a2350"), "good": Color("#1d4030"),
}
const RIGHT_W := 344.0              # sidebar ~27% of 1280; the rest of the screen is board area

var mt: PVMatch
var rules: PVRules

var mode := Mode.IDLE
var sel_game: PVGame = null
var sel_sq := -1
var sel_moves := PackedInt32Array()
var cross_list: Array = []           # [[PVGame, square], ...]
var tt_list := PackedInt32Array()
var tt_idx := 0
var split_cands := PackedInt32Array()
var pending_promos := {}
var resign_color := 0

var _rows := {}                      # game uid -> Dictionary of nodes
var _built_ids: Array = []
var _was_check := {}
var _log_sig := ""
var _log_open := true
var _clock_accum := 0.0
var _toast_tween: Tween
var _focus_squares: Dictionary = {}
var _detail_uid := 1
var _clock_cards := {}               # colour -> {card, label, note, style}
var _last_board_count := -1
var _board_view_built := false

var board_viewport: BoardViewport
var nav_row: HBoxContainer
var nav_label: Label
var btn_prev_board: Button
var btn_next_board: Button
var btn_flip: Button
var log_btn: Button
var sel_info: RichTextLabel
var status_label: Label
var illegal_label: Label
var btn_tt: Button
var btn_split: Button
var btn_cross: Button
var btn_castle_k: Button
var btn_castle_q: Button
var btn_cancel: Button
var btn_random: Button
var btn_undo: Button
var castle_row: HBoxContainer
var tt_box: VBoxContainer
var tt_label: Label
var tt_slider: HSlider
var log_panel: VBoxContainer
var log_text_frame: PanelContainer
var log_text: RichTextLabel
var log_toggle_btn: Button
var boards_status: VBoxContainer
var alerts_label: Label
var legend_trigger: Button
var legend_popup: PanelContainer
var toast_panel: PanelContainer
var toast_label: Label
var promo_menu: PopupMenu
var draw_dialog: ConfirmationDialog
var resign_dialog: ConfirmationDialog
var split_dialog: ConfirmationDialog
var result_dialog: AcceptDialog

# compact / mobile layout
var _compact := false
var _column: VBoxContainer
var _right_panel: PanelContainer
var _compact_bar: PanelContainer
var _compact_toggle: Button
var _btn_compact_legend: Button
var _btn_panel_zoom_out: Button
var _btn_panel_zoom_in: Button
var _panel_open := false
var _font_entries: Array = []

# online match sync (host is authoritative)
const NET_AWAIT_TIMEOUT_MS := 3000
var _net_seq := 0
var _awaiting_host := false
var _awaiting_since_ms := 0
var _awaiting_sig := ""
var _draw_offer_from := -1
var _draw_dialog_mode := "offer"
var _apply_err := ""
var _heartbeat_accum := 0.0
var _sync_request_ms := 0
var _host_finish_sent := false
# local bot opponent (never used online)
var _bot: BotDirector = null
var _bot_view_override := -1
var _suppress_bot := false
# Stockvish developer evaluator / debugger / custom difficulty workflow
var _stock_btn: Button = null
var _stock_overlay: Control = null
var _stock_fields: Dictionary = {}
var _stock_result: RichTextLabel = null
var _stock_message: Label = null
var _stock_predicted: Label = null
var _stock_selfplay_btn: Button = null
var _stock_selfplay := false
var _stock_selfplay_next_ms := 0


func _ready() -> void:
	if not OS.has_feature("web") and not bool(App.settings.get("fullscreen", false)):
		App.set_setting("fullscreen", true)
	if not OS.has_feature("web"):
		call_deferred("_ensure_game_fullscreen")
	_compact = App.compact_ui
	theme = UITheme.build(App.font_scale())
	rules = App.rules.clone()
	mt = PVMatch.new(rules)
	mt.changed.connect(_on_changed)
	mt.rift_felt.connect(_on_rift)
	mt.finished.connect(_on_finished)
	if not Net.online:
		var director := BotDirector.new()
		director.setup_from_settings()
		if director.enabled:
			_bot = director
	if Net.online:
		Net.action_requested.connect(_on_network_action_request)
		Net.action_received.connect(_on_network_action_received)
		Net.action_rejected.connect(_on_network_action_rejected)
		Net.heartbeat_received.connect(_on_network_heartbeat)
		Net.sync_requested.connect(_on_network_sync_requested)
		Net.state_received.connect(_on_network_state_received)
		Net.connection_changed.connect(_on_net_connection_changed)
	_build_ui()
	get_viewport().size_changed.connect(_on_viewport_resized)
	if not App.display_mode_changed.is_connected(_on_display_mode_changed):
		App.display_mode_changed.connect(_on_display_mode_changed)
	_refresh()
	_update_log()
	_schedule_bot()
	if Net.online:
		_net_seq = 0
		if Net.is_host:
			call_deferred("_host_send_snapshot")
		else:
			var pending := Net.take_pending_sync()
			if not pending.is_empty():
				call_deferred("_apply_network_snapshot", pending.get("snapshot", {}),
					int(pending.get("seq", 0)), int(pending.get("host_color", PV.WHITE)),
					int(pending.get("guest_color", PV.BLACK)))
			else:
				call_deferred("_request_network_sync")


func _on_display_mode_changed() -> void:
	if App.compact_ui == _compact:
		return
	_compact = App.compact_ui
	_rebuild_ui()


## Rebuilds the screen when the layout switches between desktop and compact (e.g. a
## desktop window narrowed below the compact threshold). Match state stays untouched.
func _rebuild_ui() -> void:
	if _toast_tween != null:
		_toast_tween.kill()
		_toast_tween = null
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_rows.clear()
	_clock_cards.clear()
	_font_entries.clear()
	_built_ids.clear()
	_board_view_built = false
	_last_board_count = -1
	_log_sig = ""
	_panel_open = false
	_stock_selfplay = false
	_suppress_bot = false
	_stock_btn = null
	_stock_overlay = null
	_stock_result = null
	_stock_message = null
	_stock_predicted = null
	_stock_selfplay_btn = null
	_stock_fields.clear()
	theme = UITheme.build(App.font_scale())
	_build_ui()
	_refresh()
	_update_log()


func _ensure_game_fullscreen() -> void:
	if not OS.has_feature("web") and get_window().mode != Window.MODE_FULLSCREEN:
		get_window().mode = Window.MODE_FULLSCREEN


# ===================================================================== UI build
func _build_ui() -> void:
	add_child(UITheme.make_background())

	var root := MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var margin := 6 if _compact else 10
	for side in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + side, margin)
	add_child(root)

	# ---- left ~75%: zoomable, pannable stage; parallel boards form one touching strip
	board_viewport = BoardViewport.new()
	board_viewport.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_viewport.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board_viewport.resized.connect(_on_board_area_resized)
	board_viewport.square_clicked.connect(_on_square)
	board_viewport.center_board_changed.connect(_on_view_center_changed)

	if _compact:
		# Phone/portrait layout: the stage fills the screen between a slim bottom bar and
		# an expandable details sheet (collapsed by default so the boards get maximum room).
		_column = VBoxContainer.new()
		_column.add_theme_constant_override("separation", 6)
		root.add_child(_column)
		_column.add_child(board_viewport)
		_compact_bar = _build_compact_bar()
		_column.add_child(_compact_bar)
		var parts := _build_right_panel()
		_right_panel = parts as PanelContainer
		_right_panel.visible = _panel_open
		_column.add_child(_right_panel)
	else:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		root.add_child(row)
		row.add_child(board_viewport)
		# ---- right: every piece of information, controls and the log
		_right_panel = _build_right_panel() as PanelContainer
		row.add_child(_right_panel)
	_build_overlays()
	_build_stockvish()
	_apply_panel_zoom()


func _side_panel(style: StyleBoxFlat) -> Array:
	## Returns [panel, vbox] for a scrollable side panel so content never clips on small screens.
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, 0)
	panel.add_theme_stylebox_override("panel", style)
	var scroll := ScrollContainer.new()
	# Compact panels can be text-zoomed past the phone width; allow horizontal panning
	# then instead of letting the panel push the whole screen wider than the viewport.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if _compact else ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	UITheme.style_scrollbar(scroll.get_v_scroll_bar(), 7)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_left", 10 if _compact else 14)
	inset.add_theme_constant_override("margin_right", 12 if _compact else 18)
	inset.add_theme_constant_override("margin_top", 6)
	inset.add_theme_constant_override("margin_bottom", 6)
	scroll.add_child(inset)
	var v := VBoxContainer.new()
	inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 3)
	inset.add_child(v)
	return [panel, v]


func _heading(parent: Control, text: String) -> Label:
	# Compact gold section label: keeps the single sidebar short enough to fit on screen.
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Caption"
	l.add_theme_color_override("font_color", UITheme.ACCENT)
	_reg_font(l, 11)
	parent.add_child(l)
	return l


# ------------------------------------------------------------- panel text zoom
func _panel_zoom() -> float:
	return clampf(float(App.settings.get("panel_zoom", 1.0)), 0.85, 1.6)


func _zoom_font_size(base: int) -> int:
	if not _compact:
		return base
	return maxi(8, roundi(float(base) * App.font_scale() * _panel_zoom()))


## Registers an explicit font-size override so the compact panel zoom buttons can rescale
## it later. Desktop keeps the exact original base sizes.
func _reg_font(ctrl: Control, base: int, key := "font_size") -> void:
	_font_entries.append({"ctrl": ctrl, "base": base, "key": key})
	ctrl.add_theme_font_size_override(key, _zoom_font_size(base))


func _apply_panel_zoom() -> void:
	if not _compact:
		return
	for e in _font_entries:
		var c: Variant = e["ctrl"]
		if is_instance_valid(c) and c is Control:
			(c as Control).add_theme_font_size_override(String(e["key"]), _zoom_font_size(int(e["base"])))
	var z := _panel_zoom()
	var panel_theme := UITheme.build(App.font_scale() * z)
	if _right_panel != null:
		_right_panel.theme = panel_theme
	if legend_popup != null:
		legend_popup.theme = panel_theme
	if _btn_panel_zoom_out != null:
		_btn_panel_zoom_out.disabled = z <= 0.851
	if _btn_panel_zoom_in != null:
		_btn_panel_zoom_in.disabled = z >= 1.599


func _change_panel_zoom(delta: float) -> void:
	var z := clampf(snappedf(_panel_zoom() + delta, 0.05), 0.85, 1.6)
	App.settings["panel_zoom"] = z
	App.save_settings()
	_apply_panel_zoom()


func _build_compact_bar() -> PanelContainer:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.box(Color("#140f0d"), 12, UITheme.BORDER, 1, 6, 5))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	bar.add_child(h)
	_compact_toggle = Button.new()
	_compact_toggle.theme_type_variation = "CompactButton"
	_compact_toggle.focus_mode = Control.FOCUS_NONE
	_compact_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_compact_toggle.custom_minimum_size = Vector2(0, 46)
	_compact_toggle.text = Loc.t("GAME_PANEL_SHOW")
	_compact_toggle.pressed.connect(_toggle_panel)
	h.add_child(_compact_toggle)
	_btn_compact_legend = Button.new()
	_btn_compact_legend.theme_type_variation = "GhostButton"
	_btn_compact_legend.focus_mode = Control.FOCUS_NONE
	_btn_compact_legend.custom_minimum_size = Vector2(0, 46)
	_btn_compact_legend.text = Loc.t("GAME_LEGEND")
	_btn_compact_legend.pressed.connect(_toggle_legend_popup)
	h.add_child(_btn_compact_legend)
	_btn_panel_zoom_out = Button.new()
	_btn_panel_zoom_out.theme_type_variation = "GhostButton"
	_btn_panel_zoom_out.focus_mode = Control.FOCUS_NONE
	_btn_panel_zoom_out.custom_minimum_size = Vector2(44, 46)
	_btn_panel_zoom_out.text = Loc.t("GAME_ZOOM_OUT_SIGN")
	_btn_panel_zoom_out.tooltip_text = Loc.t("GAME_PANEL_ZOOM_OUT_TIP")
	_btn_panel_zoom_out.pressed.connect(func() -> void: _change_panel_zoom(-0.1))
	h.add_child(_btn_panel_zoom_out)
	_btn_panel_zoom_in = Button.new()
	_btn_panel_zoom_in.theme_type_variation = "GhostButton"
	_btn_panel_zoom_in.focus_mode = Control.FOCUS_NONE
	_btn_panel_zoom_in.custom_minimum_size = Vector2(44, 46)
	_btn_panel_zoom_in.text = Loc.t("GAME_ZOOM_IN_SIGN")
	_btn_panel_zoom_in.tooltip_text = Loc.t("GAME_PANEL_ZOOM_IN_TIP")
	_btn_panel_zoom_in.pressed.connect(func() -> void: _change_panel_zoom(0.1))
	h.add_child(_btn_panel_zoom_in)
	return bar


func _toggle_panel() -> void:
	_panel_open = not _panel_open
	if _right_panel != null:
		_right_panel.visible = _panel_open
	if board_viewport != null:
		# On short landscape phones there is not enough height to show boards and the
		# details sheet together; let the sheet take the whole stage while it is open.
		board_viewport.visible = not (_panel_open and _is_short_compact())
	if _compact_toggle != null:
		_compact_toggle.text = Loc.t("GAME_PANEL_HIDE" if _panel_open else "GAME_PANEL_SHOW")
	if not _panel_open:
		_hide_legend_popup()


func _is_short_compact() -> bool:
	var h := size.y
	if h <= 0.0:
		h = get_viewport_rect().size.y
	return _compact and h < 520.0


func _action_button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = "ActionButton"
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	parent.add_child(b)
	return b


## Leaving mid-match forfeits; the Menu button refuses until the player resigns.
func _on_menu_pressed() -> void:
	if mt.over:
		App.goto(App.MENU)
	else:
		_toast(Loc.t("TOAST_MENU_NEEDS_RESIGN"), "warn")


func _build_clock_card(color: int) -> PanelContainer:
	var card := PanelContainer.new()
	var style := UITheme.box(UITheme.CARD, 8, Color("#33261d"), 1, 8, 0)
	card.add_theme_stylebox_override("panel", style)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	card.add_child(h)
	var sw := ColorRect.new()
	sw.color = UITheme.MARBLE if color == PV.WHITE else UITheme.BROWN
	sw.custom_minimum_size = Vector2(5, 22)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(sw)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var name_l := Label.new()
	name_l.text = PV.color_name(color)
	name_l.theme_type_variation = "ValueLabel"
	_reg_font(name_l, 12)
	v.add_child(name_l)
	var note := Label.new()
	note.theme_type_variation = "Muted"
	_reg_font(note, 10)
	note.text = ""
	v.add_child(note)
	h.add_child(v)
	var clk := Label.new()
	clk.theme_type_variation = "ClockLabel"
	_reg_font(clk, 24)
	clk.text = "10:00"
	clk.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(clk)
	_clock_cards[color] = {"card": card, "label": clk, "note": note, "style": style}
	return card


func _build_legend() -> Control:
	# Two compact columns of swatch + label so the whole legend fits without scrolling.
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 5)
	var items := [
		[UITheme.HL_MOVE, "LEGEND_REACHABLE"],
		[Color(1.0, 0.56, 0.6), "LEGEND_CAPTURE"],
		[UITheme.HL_RIFT, "LEGEND_RIFT"],
		[UITheme.HL_SELECT, "LEGEND_SELECTED"],
		[UITheme.Y_DARK.darkened(0.66), "LEGEND_FOG"],
		[UITheme.TEMPORAL, "LEGEND_TEMPORAL"],
		[UITheme.SPATIAL, "LEGEND_SPATIAL"],
		[UITheme.HL_FROZEN, "LEGEND_FROZEN"],
		[UITheme.HL_LAST, "LEGEND_LAST"],
	]
	for it in items:
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 6)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sw := ColorRect.new()
		sw.color = it[0]
		sw.custom_minimum_size = Vector2(11, 11)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(sw)
		var l := Label.new()
		l.text = Loc.t(it[1])
		l.theme_type_variation = "Muted"
		_reg_font(l, 12)
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(l)
		grid.add_child(cell)
	return grid


func _build_right_panel() -> Control:
	var parts := _side_panel(UITheme.box(Color("#140f0d"), 14, UITheme.BORDER, 1, 0, 0))
	var panel: PanelContainer = parts[0]
	var v: VBoxContainer = parts[1]
	if _compact:
		panel.custom_minimum_size = Vector2(0, 0)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.size_flags_stretch_ratio = 1.25
	else:
		panel.custom_minimum_size = Vector2(RIGHT_W, 0)
		panel.size_flags_horizontal = Control.SIZE_SHRINK_END

	# brand + legend hover trigger + guarded menu button
	var brand_row := HBoxContainer.new()
	brand_row.add_theme_constant_override("separation", 6)
	v.add_child(brand_row)
	var brand_box := VBoxContainer.new()
	brand_box.add_theme_constant_override("separation", -10)
	brand_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_row.add_child(brand_box)
	var brand := Label.new()
	brand.text = Loc.t("MENU_TITLE")
	brand.theme_type_variation = "BrandLabel"
	_reg_font(brand, 28)
	brand_box.add_child(brand)
	var brand_sub := Label.new()
	brand_sub.text = Loc.t("GAME_BRAND_SUB")
	brand_sub.theme_type_variation = "Muted"
	_reg_font(brand_sub, 10)
	brand_box.add_child(brand_sub)

	legend_trigger = Button.new()
	legend_trigger.text = Loc.t("GAME_LEGEND")
	legend_trigger.theme_type_variation = "GhostButton"
	_reg_font(legend_trigger, 12)
	legend_trigger.focus_mode = Control.FOCUS_NONE
	legend_trigger.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if _compact:
		legend_trigger.tooltip_text = Loc.t("GAME_LEGEND_TIP_TAP")
		legend_trigger.pressed.connect(_toggle_legend_popup)
	else:
		legend_trigger.tooltip_text = Loc.t("GAME_LEGEND_TIP")
		legend_trigger.mouse_entered.connect(_show_legend_popup)
		legend_trigger.mouse_exited.connect(_hide_legend_popup)
	brand_row.add_child(legend_trigger)

	var menu_btn := Button.new()
	menu_btn.text = Loc.t("GAME_MENU")
	menu_btn.theme_type_variation = "CompactButton"
	menu_btn.focus_mode = Control.FOCUS_NONE
	menu_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	menu_btn.tooltip_text = Loc.t("GAME_MENU_TIP")
	menu_btn.pressed.connect(_on_menu_pressed)
	brand_row.add_child(menu_btn)

	v.add_child(_build_top_bar())

	# pager for parallel boards (only visible after a spatial split)
	nav_row = HBoxContainer.new()
	nav_row.add_theme_constant_override("separation", 6)
	nav_row.visible = false
	btn_prev_board = _action_button(nav_row, Loc.t("GAME_PREV"), func() -> void: _page_board(-1))
	btn_prev_board.theme_type_variation = "CompactButton"
	btn_prev_board.tooltip_text = Loc.t("GAME_PREV_TIP")
	nav_label = Label.new()
	nav_label.theme_type_variation = "Muted"
	nav_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nav_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nav_row.add_child(nav_label)
	btn_next_board = _action_button(nav_row, Loc.t("GAME_NEXT"), func() -> void: _page_board(1))
	btn_next_board.theme_type_variation = "CompactButton"
	btn_next_board.tooltip_text = Loc.t("GAME_NEXT_TIP")
	v.add_child(nav_row)

	# clocks (selected board)
	_heading(v, Loc.t("GAME_H_CLOCKS"))
	var clocks_box := VBoxContainer.new()
	clocks_box.add_theme_constant_override("separation", 4)
	v.add_child(clocks_box)
	for c in 2:
		clocks_box.add_child(_build_clock_card(c))

	# selected board summary
	_heading(v, Loc.t("GAME_H_BOARD"))
	boards_status = VBoxContainer.new()
	boards_status.add_theme_constant_override("separation", 4)
	v.add_child(boards_status)

	# alerts
	_heading(v, Loc.t("GAME_H_ALERTS"))
	alerts_label = Label.new()
	alerts_label.theme_type_variation = "Muted"
	_reg_font(alerts_label, 13)
	alerts_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(alerts_label)

	# selection
	_heading(v, Loc.t("GAME_H_SELECTION"))
	sel_info = RichTextLabel.new()
	sel_info.bbcode_enabled = true
	sel_info.fit_content = true
	sel_info.scroll_active = false
	_reg_font(sel_info, 13, "normal_font_size")
	_reg_font(sel_info, 14, "bold_font_size")
	v.add_child(sel_info)

	status_label = Label.new()
	status_label.theme_type_variation = "Muted"
	_reg_font(status_label, 12)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(status_label)

	# actions
	_heading(v, Loc.t("GAME_H_ACTIONS"))
	btn_tt = _action_button(v, Loc.t("GAME_ACT_TT"), _on_tt_pressed)
	btn_split = _action_button(v, Loc.t("GAME_ACT_SPLIT"), _on_split_pressed)
	btn_cross = _action_button(v, Loc.t("GAME_ACT_CROSS"), _on_cross_pressed)

	castle_row = HBoxContainer.new()
	castle_row.add_theme_constant_override("separation", 6)
	btn_castle_k = _action_button(castle_row, Loc.t("GAME_ACT_CASTLE_K"), func() -> void: _split_castle(PV.MF_CASTLE_K))
	btn_castle_q = _action_button(castle_row, Loc.t("GAME_ACT_CASTLE_Q"), func() -> void: _split_castle(PV.MF_CASTLE_Q))
	btn_castle_k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_castle_q.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(castle_row)

	tt_box = VBoxContainer.new()
	tt_box.add_theme_constant_override("separation", 6)
	tt_label = Label.new()
	tt_label.theme_type_variation = "ValueLabel"
	tt_box.add_child(tt_label)
	tt_slider = HSlider.new()
	tt_slider.step = 1
	tt_slider.value_changed.connect(func(x: float) -> void:
		tt_idx = int(x)
		_refresh())
	tt_box.add_child(tt_slider)
	var steps := HBoxContainer.new()
	steps.add_theme_constant_override("separation", 6)
	var earlier := _action_button(steps, Loc.t("GAME_TT_EARLIER"), func() -> void: _tt_step(-1))
	var later := _action_button(steps, Loc.t("GAME_TT_LATER"), func() -> void: _tt_step(1))
	earlier.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	later.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tt_box.add_child(steps)
	var confirm := _action_button(tt_box, Loc.t("GAME_TT_CONFIRM"), _on_tt_confirm)
	confirm.theme_type_variation = "AccentButton"
	v.add_child(tt_box)

	btn_cancel = _action_button(v, Loc.t("GAME_ACT_CANCEL"), _cancel)

	illegal_label = Label.new()
	illegal_label.theme_type_variation = "Muted"
	_reg_font(illegal_label, 12)
	illegal_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(illegal_label)

	var tools_row := HBoxContainer.new()
	tools_row.add_theme_constant_override("separation", 6)
	btn_random = _action_button(tools_row, Loc.t("GAME_ACT_RANDOM"), _random_move)
	btn_random.theme_type_variation = "GhostButton"
	btn_random.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_random.tooltip_text = Loc.t("GAME_ACT_RANDOM_TIP")
	btn_undo = _action_button(tools_row, Loc.t("GAME_ACT_UNDO"), _undo_move)
	btn_undo.theme_type_variation = "GhostButton"
	btn_undo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock_btn = _action_button(tools_row, Loc.t("STOCKVISH_OPEN"), _open_stockvish)
	_stock_btn.theme_type_variation = "GhostButton"
	_stock_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock_btn.visible = bool(App.settings.get("dev_tools", false)) and not Net.online
	tools_row.visible = not Net.online
	v.add_child(tools_row)

	# collapsible move log (fills the remaining sidebar height while open)
	log_panel = VBoxContainer.new()
	log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_panel.add_theme_constant_override("separation", 4)
	var log_head := HBoxContainer.new()
	log_head.add_theme_constant_override("separation", 6)
	var log_title := _heading(log_head, Loc.t("GAME_H_LOG"))
	log_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_toggle_btn = Button.new()
	log_toggle_btn.theme_type_variation = "GhostButton"
	log_toggle_btn.focus_mode = Control.FOCUS_NONE
	_reg_font(log_toggle_btn, 12)
	log_toggle_btn.pressed.connect(_toggle_log_open)
	log_head.add_child(log_toggle_btn)
	log_panel.add_child(log_head)
	log_text_frame = PanelContainer.new()
	log_text_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_text_frame.add_theme_stylebox_override("panel", UITheme.box(Color("#0f0b0a"), 8, Color("#33261d"), 1, 8, 6))
	log_text = RichTextLabel.new()
	log_text.bbcode_enabled = false
	log_text.scroll_following = true
	log_text.custom_minimum_size = Vector2(0, 90 if _compact else 58)
	log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_reg_font(log_text, 12, "normal_font_size")
	log_text_frame.add_child(log_text)
	log_panel.add_child(log_text_frame)
	v.add_child(log_panel)
	return panel


func _build_top_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 5)

	# One global view orientation for every board; Flip view swaps White's and Black's side.
	btn_flip = Button.new()
	btn_flip.theme_type_variation = "CompactButton"
	btn_flip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_flip.focus_mode = Control.FOCUS_NONE
	btn_flip.text = Loc.t("GAME_FLIP_VIEW")
	btn_flip.tooltip_text = Loc.t("GAME_FLIP_VIEW_TIP")
	btn_flip.pressed.connect(_on_flip_view)
	bar.add_child(btn_flip)
	btn_flip.visible = not Net.online

	log_btn = Button.new()
	log_btn.theme_type_variation = "CompactButton"
	log_btn.focus_mode = Control.FOCUS_NONE
	log_btn.text = Loc.t("GAME_LOG")
	log_btn.tooltip_text = Loc.t("GAME_LOG_TIP")
	log_btn.toggle_mode = true
	log_btn.set_pressed_no_signal(bool(App.settings["show_log"]))
	log_btn.toggled.connect(func(on: bool) -> void:
		if on:
			_log_open = true
		App.set_setting("show_log", on)
		_update_log())
	bar.add_child(log_btn)

	var draw_btn := Button.new()
	draw_btn.theme_type_variation = "CompactButton"
	draw_btn.focus_mode = Control.FOCUS_NONE
	draw_btn.text = Loc.t("GAME_DRAW")
	draw_btn.pressed.connect(_on_draw_pressed)
	bar.add_child(draw_btn)

	var resign := MenuButton.new()
	resign.theme_type_variation = "CompactButton"
	resign.focus_mode = Control.FOCUS_NONE
	resign.flat = false
	resign.text = Loc.t("GAME_RESIGN")
	if Net.online:
		var own_resign_key := "GAME_RESIGN_WHITE" if Net.local_color == PV.WHITE else "GAME_RESIGN_BLACK"
		resign.get_popup().add_item(Loc.t(own_resign_key), Net.local_color)
	else:
		resign.get_popup().add_item(Loc.t("GAME_RESIGN_WHITE"), 0)
		resign.get_popup().add_item(Loc.t("GAME_RESIGN_BLACK"), 1)
	resign.get_popup().id_pressed.connect(func(id: int) -> void:
		if mt.over:
			return
		resign_color = id
		resign_dialog.dialog_text = Loc.t("GAME_RESIGN_CONFIRM", [PV.color_name(id)])
		resign_dialog.popup_centered())
	bar.add_child(resign)
	return bar


func _build_overlays() -> void:
	# toast: non-blocking message confined to the right-hand info column (or full width on compact)
	var tm := MarginContainer.new()
	tm.set_anchors_preset(Control.PRESET_FULL_RECT)
	tm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tm.add_theme_constant_override("margin_top", 8 if _compact else 16)
	tm.add_theme_constant_override("margin_left", 10 if _compact else 0)
	tm.add_theme_constant_override("margin_right", 10 if _compact else 20)
	add_child(tm)
	var th := HBoxContainer.new()
	th.alignment = BoxContainer.ALIGNMENT_BEGIN if _compact else BoxContainer.ALIGNMENT_END
	th.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tm.add_child(th)
	toast_panel = PanelContainer.new()
	toast_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	toast_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _compact else Control.SIZE_SHRINK_END
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.visible = false
	th.add_child(toast_panel)
	toast_label = Label.new()
	toast_label.custom_minimum_size = Vector2(0 if _compact else 292, 0)
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_label.add_theme_font_size_override("font_size", roundi(15.0 * App.font_scale()) if _compact else 15)
	toast_label.add_theme_font_override("font", UITheme.font_medium())
	toast_panel.add_child(toast_label)

	# legend key: hover popup on desktop; tap-toggle popup on compact touch screens.
	# Placed at the top-right of the board area, beside the sidebar (centred on compact).
	legend_popup = PanelContainer.new()
	legend_popup.visible = false
	legend_popup.mouse_filter = Control.MOUSE_FILTER_STOP if _compact else Control.MOUSE_FILTER_IGNORE
	legend_popup.custom_minimum_size = Vector2(300, 0)
	var legend_style := UITheme.box(Color("#17120f"), 12, UITheme.BORDER_HI, 1, 14, 12)
	legend_style.bg_color.a = 0.96
	legend_style.shadow_color = Color(0, 0, 0, 0.5)
	legend_style.shadow_size = 14
	legend_popup.add_theme_stylebox_override("panel", legend_style)
	var lv := VBoxContainer.new()
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lv.add_theme_constant_override("separation", 8)
	legend_popup.add_child(lv)
	var lh := Label.new()
	lh.text = Loc.t("GAME_H_LEGEND")
	lh.theme_type_variation = "Heading"
	_reg_font(lh, 15)
	lh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lv.add_child(lh)
	lv.add_child(_build_legend())
	add_child(legend_popup)

	promo_menu = PopupMenu.new()
	promo_menu.id_pressed.connect(_on_promo)
	add_child(promo_menu)
	draw_dialog = ConfirmationDialog.new()
	draw_dialog.title = Loc.t("DIALOG_DRAW_TITLE")
	draw_dialog.dialog_text = Loc.t("DIALOG_DRAW_TEXT")
	draw_dialog.ok_button_text = Loc.t("DIALOG_DRAW_OK")
	draw_dialog.cancel_button_text = Loc.t("DIALOG_DRAW_CANCEL")
	draw_dialog.confirmed.connect(_on_draw_dialog_confirmed)
	draw_dialog.canceled.connect(_on_draw_dialog_canceled)
	add_child(draw_dialog)

	resign_dialog = ConfirmationDialog.new()
	resign_dialog.title = Loc.t("DIALOG_RESIGN_TITLE")
	resign_dialog.ok_button_text = Loc.t("DIALOG_RESIGN_OK")
	resign_dialog.confirmed.connect(func() -> void:
		if Net.online:
			_submit_network_action({"type": "resign"})
		else:
			mt.resign(resign_color))
	add_child(resign_dialog)

	split_dialog = ConfirmationDialog.new()
	split_dialog.title = Loc.t("DIALOG_SPLIT_TITLE")
	split_dialog.dialog_text = Loc.t("DIALOG_SPLIT_TEXT")
	split_dialog.ok_button_text = Loc.t("DIALOG_SPLIT_OK")
	split_dialog.confirmed.connect(_on_split_confirmed)
	add_child(split_dialog)

	result_dialog = AcceptDialog.new()
	result_dialog.title = Loc.t("DIALOG_RESULT_TITLE")
	result_dialog.ok_button_text = Loc.t("DIALOG_RESULT_VIEW")
	if not Net.online:
		result_dialog.add_button(Loc.t("DIALOG_RESULT_REMATCH"), true, "rematch")
	result_dialog.add_button(Loc.t("DIALOG_RESULT_MENU"), true, "menu")
	result_dialog.custom_action.connect(func(action: StringName) -> void:
		if action == &"rematch":
			App.goto(App.GAME)
		elif action == &"menu":
			if Net.online:
				Net.stop()
			App.goto(App.MENU))
	add_child(result_dialog)



# ============================================================ Stockvish dev tools
## Developer evaluator/debugger accessible from the game sidebar when Dev tools is on.
## Shows both-colour Stockvish evaluations per board, suggested best moves, editable
## evaluator constants/search settings, a 15-second predicted-compute guard when saving
## a custom difficulty, and an automated self-play/debug loop.
func _build_stockvish() -> void:
	_stock_fields.clear()
	_stock_overlay = null
	_stock_result = null
	_stock_message = null
	_stock_predicted = null
	_stock_selfplay_btn = null
	if Net.online or not bool(App.settings.get("dev_tools", false)):
		return
	_stock_overlay = Control.new()
	_stock_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stock_overlay.visible = false
	add_child(_stock_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stock_overlay.add_child(dim)
	var panel := PanelContainer.new()
	if _compact:
		var margin := MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right", "top", "bottom"]:
			margin.add_theme_constant_override("margin_" + side, 8)
		_stock_overlay.add_child(margin)
		margin.add_child(panel)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		_stock_overlay.add_child(center)
		center.add_child(panel)
		panel.custom_minimum_size = Vector2(760, 660)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if not _compact:
		scroll.custom_minimum_size = Vector2(760, 660)
	panel.add_child(scroll)
	UITheme.style_scrollbar(scroll.get_v_scroll_bar(), 7)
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
	head.text = Loc.t("STOCKVISH_TITLE")
	head.theme_type_variation = "ScreenTitle"
	head.add_theme_font_size_override("font_size", 25 if _compact else 28)
	if _compact:
		head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(head)
	var note := Label.new()
	note.text = Loc.t("STOCKVISH_NOTE")
	note.theme_type_variation = "Muted"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var rerun_btn := Button.new()
	rerun_btn.text = Loc.t("STOCKVISH_RERUN")
	rerun_btn.theme_type_variation = "AccentButton"
	rerun_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rerun_btn.custom_minimum_size.y = 44
	rerun_btn.pressed.connect(_stock_rerun)
	_stock_selfplay_btn = Button.new()
	_stock_selfplay_btn.text = Loc.t("STOCKVISH_SELFPLAY")
	_stock_selfplay_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stock_selfplay_btn.custom_minimum_size.y = 44
	_stock_selfplay_btn.pressed.connect(_stock_toggle_selfplay)
	var close_btn := Button.new()
	close_btn.text = Loc.t("STOCKVISH_CLOSE")
	close_btn.custom_minimum_size = Vector2(0, 44)
	close_btn.pressed.connect(_close_stockvish)
	if _compact:
		# Narrow screens: stack the primary action and pair the other two so the
		# overlay never forces horizontal overflow.
		v.add_child(rerun_btn)
		var compact_row := HBoxContainer.new()
		compact_row.add_theme_constant_override("separation", 8)
		compact_row.add_child(_stock_selfplay_btn)
		compact_row.add_child(close_btn)
		v.add_child(compact_row)
	else:
		var action_row := HBoxContainer.new()
		action_row.add_theme_constant_override("separation", 8)
		action_row.add_child(rerun_btn)
		action_row.add_child(_stock_selfplay_btn)
		action_row.add_child(close_btn)
		v.add_child(action_row)
	_heading(v, Loc.t("STOCKVISH_RESULTS"))
	_stock_result = RichTextLabel.new()
	_stock_result.fit_content = true
	_stock_result.scroll_active = false
	_stock_result.selection_enabled = true
	_stock_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stock_result.custom_minimum_size = Vector2(0, 150)
	_stock_result.add_theme_font_size_override("normal_font_size", 14 if _compact else 13)
	v.add_child(_stock_result)
	_stock_message = Label.new()
	_stock_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_stock_message)
	_stock_predicted = Label.new()
	_stock_predicted.theme_type_variation = "ValueLabel"
	_stock_predicted.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_stock_predicted)
	_stock_line_row(v, "DEV_DIFF_NAME", "name", "")
	_heading(v, Loc.t("DEV_DIFF_HEURISTIC"))
	for wk in PVBot.WEIGHT_KEYS:
		var key := String(wk)
		_stock_spin_row(v, _stock_weight_label(key), "w_" + key, 0.0, 5.0, 0.01, 1.0)
	_heading(v, Loc.t("DEV_DIFF_EVAL_PARAMS"))
	for def in PVBot.EVAL_PARAM_DEFS:
		var d: Dictionary = def
		var pkey := String(d["key"])
		_stock_spin_row(v, String(d["label"]), "p_" + pkey,
			float(d["min"]), float(d["max"]), float(d.get("step", 0.05)), float(d["default"]))
	_heading(v, Loc.t("DEV_DIFF_SEARCH"))
	_stock_spin_row(v, "DEV_DIFF_MAX_DEPTH", "max_depth", 1, PVBot.MAX_DEPTH, 1, 2)
	_stock_spin_row(v, "DEV_DIFF_TIME_MS", "time_ms", 50, PVBot.MAX_TIME_MS, 50, 300)
	_stock_spin_row(v, "DEV_DIFF_MAX_NODES", "max_nodes", 200, PVBot.MAX_NODES, 1000, 5000)
	_stock_spin_row(v, "DEV_DIFF_RANDOMNESS", "randomness", 0.0, 1.0, 0.05, 0.0)
	_stock_check_row(v, "DEV_DIFF_QUIESCENCE", "quiescence", true)
	_stock_spin_row(v, "DEV_DIFF_QUIESCENCE_DEPTH", "quiescence_depth", 0, 3, 1, 1)
	_stock_spin_row(v, "DEV_DIFF_CHECK_EXTENSION", "check_extension", 0, 4, 1, 2)
	_stock_check_row(v, "DEV_DIFF_MULTIBOARD", "multiboard", true)
	var save_btn := Button.new()
	save_btn.text = Loc.t("STOCKVISH_SAVE_DIFFICULTY")
	save_btn.theme_type_variation = "AccentButton"
	save_btn.custom_minimum_size.y = 44
	save_btn.pressed.connect(_stock_save_difficulty)
	v.add_child(save_btn)


func _stock_weight_label(key: String) -> String:
	match key:
		"material":
			return "DEV_DIFF_WEIGHT_MATERIAL"
		"center":
			return "DEV_DIFF_WEIGHT_CENTER"
		"king_safety":
			return "DEV_DIFF_WEIGHT_KING"
		"mobility":
			return "DEV_DIFF_WEIGHT_MOBILITY"
	return key


func _stock_spin_row(parent: Control, label_key: String, field: String, lo: float, hi: float, step: float, value: float) -> void:
	var sb := SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = step
	sb.value = value
	sb.custom_minimum_size.x = 120 if not _compact else 0
	sb.value_changed.connect(func(_v: float) -> void: _update_stock_predicted())
	_stock_fields[field] = sb
	var lbl := Label.new()
	lbl.text = Loc.t(label_key)
	if _compact:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 3)
		box.add_child(lbl)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(sb)
		parent.add_child(box)
	else:
		lbl.custom_minimum_size = Vector2(250, 0)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(lbl)
		row.add_child(sb)
		parent.add_child(row)


func _stock_check_row(parent: Control, label_key: String, field: String, value: bool) -> void:
	var cb := CheckButton.new()
	cb.text = Loc.t(label_key)
	cb.button_pressed = value
	cb.toggled.connect(func(_on: bool) -> void: _update_stock_predicted())
	_stock_fields[field] = cb
	parent.add_child(cb)


func _stock_line_row(parent: Control, label_key: String, field: String, placeholder: String) -> void:
	var le := LineEdit.new()
	le.placeholder_text = Loc.t(placeholder) if placeholder != "" else ""
	le.max_length = 32
	le.text_changed.connect(func(_t: String) -> void:
		if _stock_message != null:
			_stock_message.text = "")
	_stock_fields[field] = le
	var lbl := Label.new()
	lbl.text = Loc.t(label_key)
	if _compact:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 3)
		box.add_child(lbl)
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(le)
		parent.add_child(box)
	else:
		lbl.custom_minimum_size = Vector2(250, 0)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(lbl)
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(le)
		parent.add_child(row)


func _stock_apply_config(cfg: Dictionary) -> void:
	for key in ["max_depth", "time_ms", "max_nodes", "randomness", "quiescence_depth", "check_extension"]:
		if _stock_fields.has(key):
			(_stock_fields[key] as SpinBox).set_value_no_signal(float(cfg.get(key, 0)))
	for key in ["quiescence", "multiboard"]:
		if _stock_fields.has(key):
			(_stock_fields[key] as CheckButton).set_pressed_no_signal(bool(cfg.get(key, false)))
	var weights: Dictionary = cfg.get("weights", PVBot.default_weights())
	for wk in PVBot.WEIGHT_KEYS:
		var key := "w_" + String(wk)
		if _stock_fields.has(key):
			(_stock_fields[key] as SpinBox).set_value_no_signal(float(weights.get(wk, 0.0)))
	var eval_params: Dictionary = cfg.get("eval_params", PVBot.default_eval_params())
	for def in PVBot.EVAL_PARAM_DEFS:
		var pkey := "p_" + String((def as Dictionary)["key"])
		if _stock_fields.has(pkey):
			(_stock_fields[pkey] as SpinBox).set_value_no_signal(float(eval_params.get(String((def as Dictionary)["key"]), 0.0)))


func _stock_collect_config() -> Dictionary:
	var weights := {}
	for wk in PVBot.WEIGHT_KEYS:
		var wsb: SpinBox = _stock_fields.get("w_" + String(wk), null)
		weights[String(wk)] = wsb.value if wsb != null else 0.0
	var eval_params := {}
	for def in PVBot.EVAL_PARAM_DEFS:
		var key := String((def as Dictionary)["key"])
		var psb: SpinBox = _stock_fields.get("p_" + key, null)
		eval_params[key] = psb.value if psb != null else float((def as Dictionary)["default"])
	var name_le: LineEdit = _stock_fields.get("name", null)
	var depth_sb: SpinBox = _stock_fields.get("max_depth", null)
	var time_sb: SpinBox = _stock_fields.get("time_ms", null)
	var nodes_sb: SpinBox = _stock_fields.get("max_nodes", null)
	var rnd_sb: SpinBox = _stock_fields.get("randomness", null)
	var qd_sb: SpinBox = _stock_fields.get("quiescence_depth", null)
	var ce_sb: SpinBox = _stock_fields.get("check_extension", null)
	var q_cb: CheckButton = _stock_fields.get("quiescence", null)
	var mb_cb: CheckButton = _stock_fields.get("multiboard", null)
	return {
		"id": "stockvish_debug", "title_key": "",
		"name": name_le.text if name_le != null else "",
		"max_depth": int(depth_sb.value) if depth_sb != null else 2,
		"time_ms": int(time_sb.value) if time_sb != null else 300,
		"max_nodes": int(nodes_sb.value) if nodes_sb != null else 5000,
		"randomness": float(rnd_sb.value) if rnd_sb != null else 0.0,
		"quiescence": q_cb.button_pressed if q_cb != null else true,
		"quiescence_depth": int(qd_sb.value) if qd_sb != null else 1,
		"check_extension": int(ce_sb.value) if ce_sb != null else 2,
		"multiboard": mb_cb.button_pressed if mb_cb != null else true,
		"weights": weights,
		"eval_params": eval_params,
	}


func _stock_error_text(res: Dictionary) -> String:
	var key := String(res.get("error_key", ""))
	if key == "DEV_DIFF_ERR_TIME_HIGH":
		return Loc.t(key, [int(res.get("predicted_ms", 0)), PVBot.MAX_PREDICTED_MS])
	return Loc.t(key)


func _stock_set_message(text: String, bad: bool) -> void:
	if _stock_message == null:
		return
	_stock_message.text = text
	_stock_message.add_theme_color_override("font_color", Color("#ff8a8a") if bad else Color("#8fd3ff"))


func _update_stock_predicted() -> void:
	if _stock_predicted == null or _stock_fields.is_empty():
		return
	var predicted := PVBot.estimate_compute_ms(_stock_collect_config())
	_stock_predicted.text = Loc.t("DEV_DIFF_PREDICTED", [predicted, PVBot.MAX_PREDICTED_MS])
	_stock_predicted.add_theme_color_override("font_color",
		Color("#ff8a8a") if predicted > PVBot.MAX_PREDICTED_MS else Color("#b9a88f"))


func _open_stockvish() -> void:
	if _stock_overlay == null:
		return
	var cfg: Dictionary = PVBot.find_difficulty(String(App.settings.get("bot_difficulty", "normal")),
		App.settings.get("custom_difficulties", []))
	_stock_apply_config(cfg)
	if _stock_fields.has("name"):
		(_stock_fields["name"] as LineEdit).text = ""
	_stock_set_message("", false)
	_update_stock_predicted()
	_stock_overlay.visible = true
	_stock_rerun()


func _close_stockvish() -> void:
	if _stock_selfplay:
		_stock_stop_selfplay(false)
	if _stock_overlay != null:
		_stock_overlay.visible = false


func _stock_rerun() -> void:
	if _stock_overlay == null or not _stock_overlay.visible:
		return
	var cfg := _stock_collect_config()
	if String(cfg.get("name", "")).strip_edges() == "":
		cfg["name"] = "Stockvish"
	var res := PVBot.validate_config(cfg)
	if not bool(res.get("ok", false)):
		_stock_set_message(_stock_error_text(res), true)
		return
	_stock_set_message("", false)
	_stock_render(cfg, true)


func _stock_render(cfg: Dictionary, with_suggestions: bool) -> void:
	if _stock_result == null:
		return
	var lines := PackedStringArray()
	if mt != null and not mt.games.is_empty():
		var match_w := PVBot.evaluate_match(mt, PV.WHITE, cfg)
		var match_b := PVBot.evaluate_match(mt, PV.BLACK, cfg)
		lines.append(Loc.t("STOCKVISH_MATCH_EVAL", [match_w, match_b]))
		for g in mt.games:
			var ev_w := PVBot.evaluate_board(g.board, PV.WHITE, cfg)
			var ev_b := PVBot.evaluate_board(g.board, PV.BLACK, cfg)
			lines.append(Loc.t("STOCKVISH_BOARD_EVAL", [g.name, ev_w, ev_b]))
	if with_suggestions and mt != null:
		var focus: PVGame = null
		for g in mt.games:
			if g.uid == _detail_uid:
				focus = g
				break
		if focus == null or focus.status != PVGame.ACTIVE:
			for g in mt.games:
				if g.status == PVGame.ACTIVE:
					focus = g
					break
		if focus != null:
			var side := focus.board.turn
			var who := "%s (%s)" % [focus.name, PV.color_name(side)]
			lines.append(Loc.t("STOCKVISH_BEST_HEADER", [who]))
			var sug := PVBot.suggest_actions(mt, cfg, side, 3, 1)
			if sug.is_empty():
				lines.append(Loc.t("STOCKVISH_NO_MOVES"))
			else:
				for i in sug.size():
					var item: Dictionary = sug[i]
					lines.append(Loc.t("STOCKVISH_BEST_LINE", [
						i + 1, _stock_action_text(mt, item.get("action", {})),
						float(item.get("score", 0.0)),
					]))
	_stock_result.text = "\n".join(lines)


func _stock_action_text(mt: PVMatch, a: Dictionary) -> String:
	var kind := String(a.get("type", ""))
	var g: PVGame = mt.game_by_uid(int(a.get("uid", -1)))
	var gname := g.name if g != null else "?"
	match kind:
		"move":
			var m := int(a.get("move", -1))
			return Loc.t("STOCKVISH_ACTION_MOVE", [gname, PV.sq_name(PV.mv_from(m)), PV.sq_name(PV.mv_to(m))])
		"cross":
			var dg: PVGame = mt.game_by_uid(int(a.get("dst_uid", -1)))
			var dname := dg.name if dg != null else "?"
			return Loc.t("STOCKVISH_ACTION_CROSS", [gname, PV.sq_name(int(a.get("sq", 0))),
				dname, PV.sq_name(int(a.get("dst_sq", 0)))])
		"time_travel":
			return Loc.t("STOCKVISH_ACTION_TT", [gname, PV.sq_name(int(a.get("sq", 0))),
				int(a.get("target", 0))])
		"split":
			return Loc.t("STOCKVISH_ACTION_SPLIT", [gname, PV.sq_name(int(a.get("sq", 0))),
				PV.mv_uci(int(a.get("m1", 0))), PV.mv_uci(int(a.get("m2", 0)))])
	return str(a)


func _stock_save_difficulty() -> void:
	var cfg := _stock_collect_config()
	var res := PVBot.validate_config(cfg)
	if not bool(res.get("ok", false)):
		_stock_set_message(_stock_error_text(res), true)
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
	while PVBot.DIFFICULTY_IDS.has(custom_id) or _stock_custom_id_exists(existing, custom_id):
		custom_id = "%s_%d" % [base_id, suffix]
		suffix += 1
	cfg["id"] = custom_id
	cfg["title_key"] = ""
	var list: Array = existing.duplicate(true)
	list.append(cfg)
	App.set_setting("custom_difficulties", list)
	App.set_setting("bot_difficulty", custom_id)
	_stock_set_message(Loc.t("DEV_DIFF_SAVED", [name_text]), false)


func _stock_custom_id_exists(list: Array, id: String) -> bool:
	for entry in list:
		if entry is Dictionary and String((entry as Dictionary).get("id", "")) == id:
			return true
	return false


func _stock_update_selfplay_button() -> void:
	if _stock_selfplay_btn != null:
		_stock_selfplay_btn.text = Loc.t("STOCKVISH_SELFPLAY_STOP" if _stock_selfplay else "STOCKVISH_SELFPLAY")


func _stock_stop_selfplay(show_message: bool) -> void:
	_stock_selfplay = false
	_stock_selfplay_next_ms = 0
	_suppress_bot = false
	if _stock_selfplay_btn != null:
		_stock_update_selfplay_button()
	if show_message and _stock_overlay != null and _stock_overlay.visible:
		_stock_set_message(Loc.t("STOCKVISH_SELFPLAY_OFF"), false)
	if show_message:
		_schedule_bot()


func _stock_toggle_selfplay() -> void:
	if _stock_selfplay:
		_stock_stop_selfplay(true)
		return
	var cfg := _stock_collect_config()
	if String(cfg.get("name", "")).strip_edges() == "":
		cfg["name"] = "Stockvish"
	var res := PVBot.validate_config(cfg)
	if not bool(res.get("ok", false)):
		_stock_set_message(_stock_error_text(res), true)
		return
	_stock_selfplay = true
	_stock_selfplay_next_ms = 0
	_suppress_bot = true
	if _bot != null:
		_bot.cancel()
	_stock_update_selfplay_button()
	_stock_set_message(Loc.t("STOCKVISH_SELFPLAY_ON"), false)


func _stock_tick_selfplay() -> void:
	if Net.online:
		_stock_selfplay = false
		_suppress_bot = false
		_stock_update_selfplay_button()
		return
	if mt.over:
		_stock_selfplay = false
		_suppress_bot = false
		_stock_update_selfplay_button()
		if _stock_overlay != null and _stock_overlay.visible:
			_stock_set_message(Loc.t("STOCKVISH_SELFPLAY_OFF"), false)
		return
	if not mt.split_pending.is_empty():
		return
	if Time.get_ticks_msec() < _stock_selfplay_next_ms:
		return
	var cfg := _stock_collect_config()
	if String(cfg.get("name", "")).strip_edges() == "":
		cfg["name"] = "Stockvish"
	var res := PVBot.validate_config(cfg)
	if not bool(res.get("ok", false)):
		_stock_selfplay = false
		_suppress_bot = false
		_stock_update_selfplay_button()
		_stock_set_message(Loc.t("STOCKVISH_ERR_RUN", [_stock_error_text(res)]), true)
		return
	var turn_has := [false, false]
	for g in mt.games:
		if g.status == PVGame.ACTIVE:
			turn_has[g.board.turn] = true
	var preferred := (mt.global_turn - 1) % 2
	var side := preferred if turn_has[preferred] else (1 - preferred if turn_has[1 - preferred] else -1)
	if side < 0:
		_stock_selfplay = false
		_suppress_bot = false
		_stock_update_selfplay_button()
		return
	var act := PVBot.choose_action(mt, cfg, side)
	if act.is_empty():
		_stock_selfplay = false
		_suppress_bot = false
		_stock_update_selfplay_button()
		return
	var acted_text := _stock_action_text(mt, act)
	if not PVBot.apply_action(mt, act):
		_stock_selfplay = false
		_suppress_bot = false
		_stock_update_selfplay_button()
		return
	_stock_selfplay_next_ms = Time.get_ticks_msec() + 350
	if _stock_overlay != null and _stock_overlay.visible:
		_stock_set_message(Loc.t("STOCKVISH_SELFPLAY_MOVED", [acted_text]), false)
		_stock_render(cfg, false)


## Places the legend over the top-right corner of the board area on desktop, or centred
## near the top of the board area on compact screens.
func _show_legend_popup() -> void:
	if legend_popup == null or board_viewport == null:
		return
	legend_popup.visible = true
	legend_popup.reset_size()
	var br := board_viewport.area_rect()
	br.position += board_viewport.get_global_rect().position
	var origin := get_global_rect().position
	var px := maxf(br.position.x + 8.0, br.end.x - legend_popup.size.x - 12.0)
	if _compact:
		px = maxf(br.position.x + 8.0, br.position.x + (br.size.x - legend_popup.size.x) * 0.5)
		px = minf(px, maxf(br.position.x + 8.0, br.end.x - legend_popup.size.x - 8.0))
	legend_popup.position = Vector2(px, br.position.y + (10.0 if _compact else 12.0)) - origin


func _hide_legend_popup() -> void:
	if legend_popup != null:
		legend_popup.visible = false


func _toggle_legend_popup() -> void:
	if legend_popup == null:
		return
	if legend_popup.visible:
		_hide_legend_popup()
	else:
		_show_legend_popup()


func _toggle_log_open() -> void:
	_log_open = not _log_open
	_update_log()


# ======================================================================= toasts
func _toast(text: String, kind := "info") -> void:
	toast_label.text = text
	toast_panel.add_theme_stylebox_override("panel", UITheme.box(KIND_COLORS.get(kind, KIND_COLORS["info"]), 12, UITheme.BORDER_HI, 1, 18, 9))
	toast_panel.modulate.a = 1.0
	toast_panel.visible = true
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.8)
	_toast_tween.tween_property(toast_panel, "modulate:a", 0.0, 0.4)
	_toast_tween.tween_callback(func() -> void: toast_panel.visible = false)


# ===== PART B =====

# ====================================================================== layout helpers
func _panel_min_size() -> Vector2:
	var a := board_viewport.area_size() if board_viewport != null else Vector2.ZERO
	if a.x < 8.0 or a.y < 8.0:
		# Before the first layout pass: viewport minus the sidebar and margins.
		a = Vector2(maxf(420.0, get_viewport_rect().size.x - RIGHT_W - 50.0), 280.0)
	return Vector2(maxf(1.0, floorf(a.x)), maxf(1.0, floorf(a.y)))


## Lays the boards out inside the stage: one board fills the stage; parallel boards become
## compact touching columns (same cell size) laid side by side, so the h-file of one board
## sits right next to the a-file of the next. `refit` resets zoom/pan to show the whole strip
## (used for the first layout, stage resizes and whenever the board count changes).
func _apply_panel_sizes(refit := false) -> void:
	if board_viewport == null:
		return
	var area := board_viewport.area_size()
	if area.x < 8.0 or area.y < 8.0:
		return
	var multi := mt.games.size() > 1
	var cw := BoardView.compact_width_for(area.y, 0.0)
	# A strip of parallel boards keeps one X/Y/Z badge column at its absolute left, in a
	# gutter that belongs to the strip (not to a board): the first panel is that much wider.
	var gutter := BoardView.STRIP_GUTTER if multi else 0.0
	var content := Vector2(gutter + cw * float(mt.games.size()), area.y) if multi else area
	for i in mt.games.size():
		var g: PVGame = mt.games[i]
		if not _rows.has(g.uid):
			continue
		var panel: PanelContainer = _rows[g.uid]["panel"]
		var view: BoardView = _rows[g.uid]["view"]
		var first := i == 0
		var ms := Vector2(cw + (gutter if first else 0.0), area.y) if multi else area
		if panel.custom_minimum_size != ms:
			panel.custom_minimum_size = ms
		var flag := Control.SIZE_SHRINK_BEGIN if multi else Control.SIZE_EXPAND_FILL
		if panel.size_flags_horizontal != flag:
			panel.size_flags_horizontal = flag
		var sg := gutter if (multi and first) else 0.0
		if not is_equal_approx(view.strip_gutter, sg):
			view.strip_gutter = sg
			view.queue_redraw()
		if view.compact != multi:
			view.compact = multi
			view.queue_redraw()
	board_viewport.set_content(content, refit, gutter)


func _on_board_area_resized() -> void:
	_apply_panel_sizes(true)
	call_deferred("_update_board_nav")


func _on_viewport_resized() -> void:
	_apply_panel_sizes(true)
	_update_board_nav()
	if legend_popup != null and legend_popup.visible:
		_show_legend_popup()


# ------------------------------------------------------- branch navigation
func _focus_index() -> int:
	for i in mt.games.size():
		if (mt.games[i] as PVGame).uid == _detail_uid:
			return i
	return 0


func _page_board(dir: int) -> void:
	if mt.games.size() <= 1:
		return
	var target := clampi(_focus_index() + dir, 0, mt.games.size() - 1)
	_focus_board(target)


## Makes board `idx` the focused one (sidebar summary/clocks/pager) and, when the strip is
## wider than the stage at the current zoom, pans so that board is centred.
func _focus_board(idx: int) -> void:
	if mt.games.is_empty():
		return
	idx = clampi(idx, 0, mt.games.size() - 1)
	var g: PVGame = mt.games[idx]
	if _detail_uid != g.uid:
		_detail_uid = g.uid
		_update_board_summaries()
		_update_clock_cards()
	board_viewport.focus_index(idx)
	_update_board_nav()


## Panning or zooming the stage keeps the focused board - and so the sidebar summary and
## alerts - on whichever board sits at the middle of the stage.
func _on_view_center_changed(idx: int) -> void:
	if mt == null or mt.games.size() <= 1:
		return
	idx = clampi(idx, 0, mt.games.size() - 1)
	var g: PVGame = mt.games[idx]
	if _detail_uid == g.uid:
		return
	_detail_uid = g.uid
	_update_board_summaries()
	_update_clock_cards()
	_update_board_nav()


func _update_board_nav() -> void:
	if nav_row == null:
		return
	var n := mt.games.size()
	nav_row.visible = n > 1
	if n > 1:
		var page := _focus_index()
		nav_label.text = Loc.t("GAME_BOARD_OF", [page + 1, n])
		btn_prev_board.disabled = page <= 0
		btn_next_board.disabled = page >= n - 1
		# The focused board (clicked, or chosen with Prev/Next) is the one the sidebar describes.
		var shown: PVGame = mt.games[page]
		if _detail_uid != shown.uid:
			_detail_uid = shown.uid
			_update_board_summaries()
			_update_clock_cards()
	# Alerts belong to the focused board too: keep them in sync whenever the focus moves.
	_update_alerts()


# ====================================================================== helpers
## Single global view orientation (White's or Black's side) shared by every board. Fog,
## hidden log entries, alerts and board flipping all follow it; Flip view swaps it.
func _viewer() -> int:
	if Net.online:
		return Net.local_color
	if _bot != null and _bot.enabled:
		if _bot_view_override >= 0:
			return _bot_view_override
		return _bot.human_color()
	return PV.BLACK if String(App.settings.get("pov", "white")) == "black" else PV.WHITE


func _on_flip_view() -> void:
	if Net.online:
		return
	if _bot != null and _bot.enabled:
		_bot_view_override = 1 - _viewer()
		_refresh()
		_update_log()
		return
	var next := "white" if _viewer() == PV.BLACK else "black"
	App.set_setting("pov", next)
	_refresh()
	_update_log()


func _schedule_bot() -> void:
	if _suppress_bot or _bot == null or not _bot.enabled:
		return
	if _bot.has_turn(mt):
		_bot.schedule(mt)


func _first_active() -> PVGame:
	for g in mt.games:
		if g.status == PVGame.ACTIVE:
			return g
	return null


func _has_local_turn() -> bool:
	for g in mt.games:
		if g.status == PVGame.ACTIVE and g.board.turn == Net.local_color:
			return true
	return false


func _view_of(g: PVGame) -> BoardView:
	return _rows[g.uid]["view"]


func _reset_state() -> void:
	mode = Mode.IDLE
	sel_game = null
	sel_sq = -1
	sel_moves = PackedInt32Array()
	cross_list = []
	tt_list = PackedInt32Array()
	split_cands = PackedInt32Array()


func _cancel() -> void:
	if (mode == Mode.SPLIT1 or mode == Mode.SPLIT2) and not mt.split_pending.is_empty():
		# The boards were already created: cancelling puts the single board back.
		if Net.online:
			_submit_network_action({"type": "cancel_split"})
			return
		if mt.cancel_split():
			_reset_state()
			_refresh()
			_toast(Loc.t("TOAST_SPLIT_CANCELLED"), "info")
		return
	if mode == Mode.TT:
		mode = Mode.SELECTED
	elif mode == Mode.SELECTED or mode == Mode.INTEL:
		_reset_state()
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_cancel()


# ================================================================ signal handlers
func _on_changed() -> void:
	_reset_state()
	for g in mt.games:
		var chk: bool = g.status == PVGame.ACTIVE and g.board.is_check(g.board.turn)
		if chk and not _was_check.get(g.uid, false) and not mt.over:
			_toast(Loc.t("TOAST_CHECK", [g.name, PV.color_name(g.board.turn)]), "warn")
		_was_check[g.uid] = chk
	_refresh()
	_update_log()
	# A pending split (boards created, still waiting for the Rook's move on each of them)
	# always shows its prompt, including when a pending state is restored.
	if not mt.over and not mt.split_pending.is_empty():
		_resume_split_prompt()
	_schedule_bot()


func _on_rift(game: PVGame, squares: PackedInt32Array, alerted: int) -> void:
	if _viewer() != alerted:
		return   # the alert is private to the player who feels it
	var names: Array = []
	for s in squares:
		names.append(PV.sq_name(s))
	_toast(Loc.t("TOAST_RIFT", [game.name, ", ".join(names)]), "rift")


func _on_finished() -> void:
	call_deferred("_show_result")


func _show_result() -> void:
	result_dialog.dialog_text = mt.result_text
	result_dialog.popup_centered(Vector2i(460, 160))


# ================================================================ click handling
func _on_square(game: PVGame, sq: int) -> void:
	if _compact and legend_popup != null and legend_popup.visible:
		_hide_legend_popup()
		return
	if mt.over:
		_toast(Loc.t("TOAST_MATCH_OVER"), "warn")
		return
	_detail_uid = game.uid
	_focus_squares[game.uid] = sq
	_update_board_nav()
	if _rows.has(game.uid):
		var row: Dictionary = _rows[game.uid]
		_update_board_summary(game, row)
		_update_clock_cards()
		var view: BoardView = row["view"]
		view.focused = sq
		view.queue_redraw()
	# Clicking the already-inspected enemy piece again puts the intel away.
	if mode == Mode.INTEL and game == sel_game and sq == sel_sq:
		_reset_state()
		_refresh()
		return
	if mode == Mode.TT:
		_toast(Loc.t("TOAST_CONFIRM_TT_FIRST"), "warn")
		return
	if mode == Mode.SPLIT1 or mode == Mode.SPLIT2:
		_click_split(game, sq)
		return

	# 1) a piece is selected and the click is one of its destinations
	if mode == Mode.SELECTED or mode == Mode.CROSS:
		if game == sel_game:
			var picks: Array = []
			for m in sel_moves:
				if PV.mv_to(m) == sq:
					picks.append(m)
			if picks.size() == 1:
				_do_move(picks[0])
				return
			if picks.size() > 1:
				_ask_promotion(picks)
				return
		elif mode == Mode.CROSS:
			for t in cross_list:
				if t[0] == game and t[1] == sq:
					_do_cross(t[0], t[1])
					return

	# 2) otherwise it is a selection attempt
	if not _view_of(game).sq_visible(sq):
		_toast(Loc.t("TOAST_FOG_HIDDEN"), "info")
		return
	var p := game.board.cells[sq]
	if p == 0:
		if mode == Mode.SELECTED and game == sel_game:
			_illegal_attempt(sel_game, sel_sq, sq)
		else:
			_toast(Loc.t("TOAST_EMPTY_SQUARE"), "info")
		return
	if game.status != PVGame.ACTIVE:
		_toast(Loc.t("TOAST_FINISHED", [game.name, game.end_reason]), "warn")
		return
	var c := (p >> 3) & 1
	if c == game.board.turn:
		if Net.online and c != Net.local_color:
			_toast(Loc.t("GAME_WAIT_OPPONENT"), "info")
			return
		if _bot != null and _bot.enabled and c == _bot.bot_color:
			_toast(Loc.t("TOAST_BOT_TURN"), "info")
			return
		_select(game, sq)
		return
	if mode == Mode.SELECTED and game == sel_game:
		_illegal_attempt(sel_game, sel_sq, sq)
		return
	# A visible enemy piece is never a "not your piece" error: show its intel instead.
	_inspect(game, sq)


func _illegal_attempt(game: PVGame, from: int, to: int) -> void:
	_toast(game.board.explain_illegal(from, to), "bad")
	if Net.online:
		_submit_network_action({"type": "illegal"})
		return
	if mt.register_illegal(game.board.turn):
		return
	_update_side()


func _select(game: PVGame, sq: int) -> void:
	# Clicking the already-selected square again puts the piece down.
	if mode == Mode.SELECTED and sel_game == game and sel_sq == sq:
		_reset_state()
		_refresh()
		return
	sel_game = game
	sel_sq = sq
	sel_moves = game.legal_from(sq)
	cross_list = []
	mode = Mode.SELECTED
	if sel_moves.is_empty() and mt.cross_targets(game, sq).is_empty():
		var p := game.board.cells[sq]
		if (p & PV.FROZEN_MASK) != 0:
			_toast(Loc.t("TOAST_FROZEN_PIECE", [PV.type_name(p & 7)]), "warn")
		elif game.board.is_check(game.board.turn):
			_toast(Loc.t("TOAST_CHECK_CANT_RESOLVE"), "warn")
		else:
			_toast(Loc.t("TOAST_NO_MOVES"), "warn")
	_refresh()


## Enemy-piece intel: shows what a visible enemy piece is (square, name, temporal/spatial
## status, frozen turns) in the Selection section instead of raising a toast.
func _inspect(game: PVGame, sq: int) -> void:
	sel_game = game
	sel_sq = sq
	sel_moves = PackedInt32Array()
	cross_list = []
	mode = Mode.INTEL
	_refresh()


func _do_move(m: int) -> void:
	if Net.online:
		_submit_network_action({"type": "move", "uid": sel_game.uid, "move": m})
		return
	var res := mt.apply_move(sel_game, m)
	if not res["ok"]:
		_toast(res["err"], "bad")


func _do_cross(dst_game: PVGame, dst_sq: int) -> void:
	if Net.online:
		_submit_network_action({"type": "cross", "uid": sel_game.uid, "sq": sel_sq,
			"dst_uid": dst_game.uid, "dst_sq": dst_sq})
		return
	var res := mt.apply_cross(sel_game, sel_sq, dst_game, dst_sq)
	if not res["ok"]:
		_toast(res["err"], "bad")


func _ask_promotion(picks: Array) -> void:
	pending_promos.clear()
	promo_menu.clear()
	for m in picks:
		var t := PV.mv_promo(m)
		pending_promos[t] = m
		promo_menu.add_item(Loc.t("TOAST_PROMOTE", [PV.type_name(t)]), t)
	promo_menu.popup_on_parent(Rect2i(Vector2i(get_global_mouse_position()), Vector2i(1, 1)))


func _on_promo(id: int) -> void:
	if pending_promos.has(id):
		_do_move(pending_promos[id])


# ----------------------------------------------------------------- time travel
func _on_tt_pressed() -> void:
	if sel_game == null or sel_sq < 0:
		_toast(Loc.t("TOAST_SELECT_BQ"), "info")
		return
	var why := sel_game.time_travel_block(sel_sq)
	if why != "":
		_toast(why, "bad")
		return
	tt_list = sel_game.time_travel_targets(sel_sq)
	tt_idx = tt_list.size() - 1
	tt_slider.min_value = 0
	tt_slider.max_value = maxi(0, tt_list.size() - 1)
	tt_slider.set_value_no_signal(tt_idx)
	tt_slider.editable = tt_list.size() > 1
	mode = Mode.TT
	_refresh()


func _tt_step(d: int) -> void:
	if tt_list.is_empty():
		return
	tt_idx = clampi(tt_idx + d, 0, tt_list.size() - 1)
	tt_slider.set_value_no_signal(tt_idx)
	_refresh()


func _on_tt_confirm() -> void:
	if mode != Mode.TT or tt_list.is_empty():
		return
	if Net.online:
		_submit_network_action({"type": "time_travel", "uid": sel_game.uid, "sq": sel_sq, "target": tt_list[tt_idx]})
		return
	var res := mt.apply_time_travel(sel_game, sel_sq, tt_list[tt_idx])
	if not res["ok"]:
		_toast(res["err"], "bad")
	else:
		_toast(Loc.t("TOAST_TT_DONE", [res["target"]]), "good")


# ---------------------------------------------------------------- spatial split
## Spatial split, step 1: check the Rook has at least one legal split move, then ask for
## confirmation before anything changes.
func _on_split_pressed() -> void:
	if sel_game == null or sel_sq < 0:
		_toast(Loc.t("TOAST_SELECT_ROOK"), "info")
		return
	var why := mt.split_block_reason(sel_game, sel_sq)
	if why != "":
		_toast(why, "bad")
		return
	if mt.split_candidates(sel_game, sel_sq).is_empty():
		_toast(Loc.t("SPLIT_BLOCK_NO_MOVES"), "bad")
		return
	split_dialog.popup_centered()


## Step 2 (after confirmation): create both parallel boards first; only then does
## _resume_split_prompt() ask for the Rook's destination on each board in turn.
func _on_split_confirmed() -> void:
	if sel_game == null or sel_sq < 0:
		return
	if Net.online:
		_submit_network_action({"type": "split_begin", "uid": sel_game.uid, "sq": sel_sq})
		return
	var res := mt.begin_split(sel_game, sel_sq)
	if not res.get("ok", false):
		_toast(String(res.get("err", "")), "bad")
		return
	_resume_split_prompt()


## Points the split prompt at the pending board that still needs its Rook move: the first
## board (SPLIT1) while m1 is missing, then the forked board (SPLIT2) until m2 is chosen.
func _resume_split_prompt() -> void:
	if mt.split_pending.is_empty():
		_reset_state()
		_refresh()
		return
	var first: PVGame = mt.game_by_uid(int(mt.split_pending["uid"]))
	var second: PVGame = mt.game_by_uid(int(mt.split_pending["fork_uid"]))
	if first == null or second == null:
		_reset_state()
		_refresh()
		return
	var on_second: bool = int(mt.split_pending["m1"]) >= 0
	_reset_state()
	sel_game = second if on_second else first
	sel_sq = int(mt.split_pending["sq"])
	split_cands = mt.split_candidates(sel_game, sel_sq)
	mode = Mode.SPLIT2 if on_second else Mode.SPLIT1
	_refresh()


func _click_split(game: PVGame, sq: int) -> void:
	if mt.split_pending.is_empty():
		return
	if game != sel_game:
		_toast(Loc.t("TOAST_SPLIT_PICK", [sel_game.name if sel_game != null else ""]), "warn")
		return
	var pick := -1
	for m in split_cands:
		if (PV.mv_flags(m) & (PV.MF_CASTLE_K | PV.MF_CASTLE_Q)) == 0 and PV.mv_to(m) == sq:
			pick = m
			break
	if pick < 0:
		_toast(game.board.explain_illegal(sel_sq, sq), "bad")
		return
	_split_choose(pick)


func _split_castle(flag: int) -> void:
	for m in split_cands:
		if PV.mv_flags(m) & flag:
			_split_choose(m)
			return


func _split_choose(m: int) -> void:
	if sel_game == null or mt.split_pending.is_empty():
		return
	if Net.online:
		_submit_network_action({"type": "split_move", "uid": sel_game.uid, "move": m})
		return
	var res := mt.apply_split_move(sel_game, m)
	if not res.get("ok", false):
		_toast(String(res.get("err", "")), "bad")
		return
	if bool(res.get("done", false)):
		_reset_state()
		_refresh()
		_toast(Loc.t("TOAST_SPLIT_DONE"), "good")
	else:
		_resume_split_prompt()


func _on_cross_pressed() -> void:
	if sel_game == null or sel_sq < 0:
		_toast(Loc.t("TOAST_SELECT_RB"), "info")
		return
	var why := mt.cross_block_reason(sel_game, sel_sq)
	if why != "":
		_toast(why, "bad")
	else:
		cross_list = mt.cross_targets(sel_game, sel_sq)
		mode = Mode.CROSS
		_refresh()


func _submit_network_action(action: Dictionary) -> void:
	if not Net.online:
		return
	action["color"] = Net.local_color
	if not Net.is_host:
		if not Net.connected:
			_toast(Net.last_error if Net.last_error != "" else Loc.t("MULTI_ERR_DISCONNECTED"), "bad")
			return
		var now := Time.get_ticks_msec()
		var sig := JSON.stringify(action)
		# A repeated tap on the same pending action is ignored until the host answers
		# or the await timeout resyncs us, so a double-tap never sends a duplicate move.
		if _awaiting_host and sig == _awaiting_sig:
			return
		_awaiting_host = true
		_awaiting_since_ms = now
		_awaiting_sig = sig
	if not Net.request_action(action):
		_awaiting_host = false
		if Net.is_host:
			_toast(Loc.t("GAME_ACTION_REJECTED_GENERIC"), "bad")


func _state_hash() -> String:
	var parts := PackedStringArray()
	for g in mt.games:
		parts.append("g:%d:%s:%d:%d:%d:%d:%d:%d:%d:%d:%d:%s:%d:%d:%s:%s" % [
			g.uid, g.board.key(), g.board.turn, g.board.ep, g.board.halfmove,
			g.board.fullmove, g.label, g.status, g.winner, g.last_from, g.last_to,
			g.chain_prefix, g.rift_squares.size(), g.rift_alerted,
			str(g.clock_running), g.end_reason])
	var sp: Dictionary = mt.split_pending
	parts.append("s:%d:%d:%d:%d:%d:%d" % [
		int(sp.get("uid", -1)), int(sp.get("fork_uid", -1)), int(sp.get("sq", -1)),
		int(sp.get("m1", -1)), int(sp.get("m2", -1)), int(sp.get("mover", -1))])
	parts.append("m:%d:%d:%d:%s:%d:%d:%d:%d:%d" % [
		mt.games.size(), mt.log_entries.size(), mt.global_turn, str(mt.over), mt.winner,
		mt.illegal_attempts[0], mt.illegal_attempts[1], mt._next_uid, _draw_offer_from])
	return "\n".join(parts).sha256_text()


func _on_network_action_request(action: Dictionary) -> void:
	var remote := bool(action.get("_remote", false))
	action.erase("_remote")
	var accepted := _apply_network_action(action, true)
	if accepted:
		action["hash"] = _state_hash()
		Net.broadcast_action(action)
		if mt.over:
			_host_finish_sent = true
		return
	if remote:
		Net.send_reject(_apply_err)
	else:
		_toast(_apply_err if _apply_err != "" else Loc.t("GAME_ACTION_REJECTED_GENERIC"), "bad")
	if mt.over and not _host_finish_sent:
		_host_finish_sent = true
		_broadcast_host_finish()


func _on_network_action_received(action: Dictionary) -> void:
	_awaiting_host = false
	var seq := int(action.get("seq", -1))
	if seq <= _net_seq:
		return
	if seq != _net_seq + 1:
		_request_network_sync(true)
		return
	var ok := _apply_network_action(action, false)
	if not ok:
		_toast(_reject_toast_text(), "bad")
		_request_network_sync(false)
		return
	_net_seq = seq
	var expected := String(action.get("hash", ""))
	if expected != "" and expected != _state_hash():
		_request_network_sync(true)


func _reject_toast_text() -> String:
	if _apply_err != "":
		return Loc.t("GAME_ACTION_REJECTED", [_apply_err])
	return Loc.t("GAME_ACTION_REJECTED_GENERIC")


func _on_network_action_rejected(reason: String) -> void:
	_awaiting_host = false
	if reason != "":
		_toast(Loc.t("GAME_ACTION_REJECTED", [reason]), "bad")
	else:
		_toast(Loc.t("GAME_ACTION_REJECTED_GENERIC"), "bad")
	_request_network_sync(false)


func _request_network_sync(show_toast := false) -> void:
	if not Net.online or Net.is_host or not Net.connected:
		return
	var now := Time.get_ticks_msec()
	if now - _sync_request_ms < 400:
		return
	_sync_request_ms = now
	if show_toast:
		_toast(Loc.t("GAME_SYNCING"), "info")
	Net.request_sync()


func _on_network_sync_requested() -> void:
	if Net.is_host:
		_host_send_snapshot()


func _host_send_snapshot() -> void:
	if not (Net.online and Net.is_host and Net.connected):
		return
	var snapshot := mt.to_net_dict()
	snapshot["draw_offer_from"] = _draw_offer_from
	Net.send_snapshot(snapshot, Net.action_seq, Net.local_color, 1 - Net.local_color)


func _broadcast_host_finish() -> void:
	if not (Net.online and Net.is_host and Net.connected):
		return
	var action := {"type": "finish", "winner": mt.winner, "result": mt.result_text,
		"color": -1, "hash": _state_hash()}
	Net.broadcast_action(action)


func _host_broadcast_heartbeat() -> void:
	if not (Net.online and Net.is_host and Net.connected):
		return
	var info: Array = []
	for g in mt.games:
		info.append({
			"uid": g.uid, "clocks": g.clocks.duplicate(), "elapsed": g.elapsed(),
			"clock_running": g.clock_running,
		})
	Net.broadcast_heartbeat({
		"seq": Net.action_seq, "hash": _state_hash(), "host_color": Net.local_color,
		"timed": rules.timed, "games": info,
	})


func _on_network_state_received(snapshot: Dictionary, seq: int, host_color: int, guest_color: int) -> void:
	Net.take_pending_sync()
	_apply_network_snapshot(snapshot, seq, host_color, guest_color)


func _apply_network_snapshot(snapshot: Dictionary, seq: int, host_color: int, guest_color: int) -> void:
	if Net.is_host or snapshot.is_empty() or seq < _net_seq:
		return
	var color_changed := guest_color in [PV.WHITE, PV.BLACK] and Net.local_color != guest_color
	if color_changed:
		Net.local_color = guest_color
	if not mt.load_net_dict(snapshot):
		_request_network_sync()
		return
	rules = mt.rules
	_net_seq = seq
	_awaiting_host = false
	_draw_offer_from = int(snapshot.get("draw_offer_from", -1))
	_was_check.clear()
	if color_changed:
		_rebuild_ui()
	else:
		_reset_state()
		_refresh()
		_update_log()
	if not mt.over and not mt.split_pending.is_empty():
		_resume_split_prompt()
	if not mt.over and result_dialog != null and result_dialog.visible:
		result_dialog.hide()
	if not mt.over and draw_dialog != null and draw_dialog.visible and _draw_dialog_mode == "accept":
		if _draw_offer_from < 0 or _draw_offer_from == Net.local_color:
			_draw_dialog_mode = "offer"
			draw_dialog.hide()
	if not mt.over and _draw_offer_from >= 0 and _draw_offer_from != Net.local_color:
		call_deferred("_show_draw_accept_dialog")
	if mt.over and not result_dialog.visible:
		call_deferred("_show_result")


func _on_net_connection_changed() -> void:
	if not Net.online or Net.connected or mt == null or mt.over:
		return
	_awaiting_host = false
	var text := Net.last_error if Net.last_error != "" else Loc.t("MULTI_ERR_DISCONNECTED")
	_toast(text, "bad")


func _on_network_heartbeat(payload: Dictionary) -> void:
	if not Net.online or Net.is_host:
		return
	var host_color := int(payload.get("host_color", -1))
	if host_color in [PV.WHITE, PV.BLACK] and Net.local_color != 1 - host_color:
		Net.local_color = 1 - host_color
		_sync_request_ms = 0
		_rebuild_ui()
		_request_network_sync(true)
		return
	var seq := int(payload.get("seq", -1))
	var hash := String(payload.get("hash", ""))
	if seq != _net_seq or hash != _state_hash():
		_request_network_sync(true)
		return
	if not bool(payload.get("timed", false)):
		return
	var entries: Variant = payload.get("games", [])
	if not (entries is Array):
		return
	var changed := false
	for entry in entries as Array:
		if not (entry is Dictionary):
			continue
		var ed: Dictionary = entry
		var g: PVGame = mt.game_by_uid(int(ed.get("uid", -1)))
		if g == null:
			continue
		var cl := PVGame._to_f64(ed.get("clocks", [g.clocks[0], g.clocks[1]]), g.clocks[0])
		if cl.size() != 2:
			continue
		g.clocks = cl
		g.turn_started = g._now() - maxf(0.0, float(ed.get("elapsed", 0.0)))
		g.clock_running = bool(ed.get("clock_running", g.clock_running))
		changed = true
	if changed:
		_update_clocks()


func _apply_network_action(action: Dictionary, authoritative: bool) -> bool:
	_apply_err = ""
	var kind := String(action.get("type", ""))
	var actor := int(action.get("color", -1))
	var g: PVGame = mt.game_by_uid(int(action.get("uid", -1)))
	var elapsed := float(action.get("elapsed", 0.0))
	if authoritative and g != null:
		elapsed = g.elapsed()
		action["elapsed"] = elapsed
	var res: Dictionary = {"ok": false}
	match kind:
		"move":
			if g == null:
				return false
			var m := int(action.get("move", -1))
			var from_sq := PV.mv_from(m)
			if from_sq < 0 or from_sq >= PV.SQUARES or ((g.board.cells[from_sq] >> 3) & 1) != actor:
				return false
			res = mt.apply_move(g, m, elapsed)
		"cross":
			if g == null:
				return false
			var from_cross := int(action.get("sq", -1))
			if from_cross < 0 or from_cross >= PV.SQUARES or ((g.board.cells[from_cross] >> 3) & 1) != actor:
				return false
			var dst_game := mt.game_by_uid(int(action.get("dst_uid", -1)))
			if dst_game == null:
				return false
			res = mt.apply_cross(g, from_cross, dst_game, int(action.get("dst_sq", -1)), elapsed)
		"time_travel":
			if g == null:
				return false
			var tt_sq := int(action.get("sq", -1))
			if tt_sq < 0 or tt_sq >= PV.SQUARES or ((g.board.cells[tt_sq] >> 3) & 1) != actor:
				return false
			res = mt.apply_time_travel(g, tt_sq, int(action.get("target", -1)), elapsed)
		"split_begin":
			if g == null:
				return false
			var split_sq := int(action.get("sq", -1))
			if split_sq < 0 or split_sq >= PV.SQUARES or ((g.board.cells[split_sq] >> 3) & 1) != actor:
				return false
			res = mt.begin_split(g, split_sq)
		"split_move":
			if g == null:
				return false
			var split_from := int(mt.split_pending.get("sq", -1))
			if split_from < 0 or ((g.board.cells[split_from] >> 3) & 1) != actor:
				return false
			res = mt.apply_split_move(g, int(action.get("move", -1)), elapsed)
		"cancel_split":
			if mt.split_pending.is_empty():
				return false
			var original: PVGame = mt.game_by_uid(int(mt.split_pending.get("uid", -1)))
			var original_sq := int(mt.split_pending.get("sq", -1))
			if original == null or original_sq < 0 or ((original.board.cells[original_sq] >> 3) & 1) != actor:
				return false
			res = {"ok": mt.cancel_split()}
		"illegal":
			if mt.over or actor not in [PV.WHITE, PV.BLACK]:
				return false
			var ended := mt.register_illegal(actor)
			if not ended:
				mt.changed.emit()
			res = {"ok": true}
		"draw_offer":
			if mt.over or _draw_offer_from >= 0 or actor not in [PV.WHITE, PV.BLACK]:
				return false
			_draw_offer_from = actor
			res = {"ok": true}
		"draw_accept":
			if mt.over or _draw_offer_from < 0 or actor == _draw_offer_from or actor not in [PV.WHITE, PV.BLACK]:
				return false
			_draw_offer_from = -1
			mt.agree_draw()
			res = {"ok": true}
		"draw_decline":
			if _draw_offer_from < 0 or actor == _draw_offer_from or actor not in [PV.WHITE, PV.BLACK]:
				return false
			_draw_offer_from = -1
			res = {"ok": true}
		"resign":
			if mt.over or actor not in [PV.WHITE, PV.BLACK]:
				return false
			mt.resign(actor)
			res = {"ok": true}
		"finish":
			if authoritative:
				return false
			mt.over = false
			mt._finish(int(action.get("winner", -1)), String(action.get("result", Loc.t("MATCH_OVER"))))
			mt.changed.emit()
			res = {"ok": true}
		_:
			return false
	if not bool(res.get("ok", false)):
		var err_text := String(res.get("err", ""))
		_apply_err = err_text
		return false
	if kind == "cancel_split":
		_reset_state()
		_refresh()
	elif kind == "split_move" and bool(res.get("done", false)):
		_reset_state()
		_refresh()
	elif kind == "time_travel":
		_toast(Loc.t("TOAST_TT_DONE", [res.get("target", 0)]), "good")
	elif kind == "split_move" and authoritative:
		_resume_split_prompt()
	elif kind == "draw_offer":
		if actor == Net.local_color:
			_toast(Loc.t("TOAST_DRAW_OFFERED"), "info")
		else:
			_toast(Loc.t("TOAST_DRAW_OFFER_RECEIVED"), "info")
			_show_draw_accept_dialog()
	elif kind == "draw_decline":
		_toast(Loc.t("TOAST_DRAW_DECLINED"), "info")
	return true


func _on_draw_pressed() -> void:
	if mt.over:
		return
	if Net.online:
		if _draw_offer_from >= 0 and _draw_offer_from != Net.local_color:
			_show_draw_accept_dialog()
		elif _draw_offer_from == Net.local_color:
			_toast(Loc.t("TOAST_DRAW_OFFERED"), "info")
		else:
			_show_draw_offer_dialog()
		return
	_draw_dialog_mode = "offline"
	draw_dialog.title = Loc.t("DIALOG_DRAW_TITLE")
	draw_dialog.dialog_text = Loc.t("DIALOG_DRAW_TEXT")
	draw_dialog.ok_button_text = Loc.t("DIALOG_DRAW_OK")
	draw_dialog.cancel_button_text = Loc.t("DIALOG_DRAW_CANCEL")
	draw_dialog.popup_centered()


func _show_draw_offer_dialog() -> void:
	_draw_dialog_mode = "offer"
	draw_dialog.title = Loc.t("DIALOG_DRAW_OFFER_TITLE")
	draw_dialog.dialog_text = Loc.t("DIALOG_DRAW_OFFER_TEXT")
	draw_dialog.ok_button_text = Loc.t("DIALOG_DRAW_OFFER_OK")
	draw_dialog.cancel_button_text = Loc.t("DIALOG_DRAW_CANCEL")
	draw_dialog.popup_centered()


func _show_draw_accept_dialog() -> void:
	if draw_dialog.visible and _draw_dialog_mode == "accept":
		return
	if draw_dialog.visible:
		_draw_dialog_mode = "offer"
		draw_dialog.hide()
	_draw_dialog_mode = "accept"
	draw_dialog.title = Loc.t("DIALOG_DRAW_ACCEPT_TITLE")
	draw_dialog.dialog_text = Loc.t("DIALOG_DRAW_ACCEPT_TEXT")
	draw_dialog.ok_button_text = Loc.t("DIALOG_DRAW_ACCEPT_OK")
	draw_dialog.cancel_button_text = Loc.t("DIALOG_DRAW_DECLINE")
	draw_dialog.popup_centered()


func _on_draw_dialog_confirmed() -> void:
	if _draw_dialog_mode == "offline":
		mt.agree_draw()
	elif _draw_dialog_mode == "accept":
		_submit_network_action({"type": "draw_accept"})
	else:
		_submit_network_action({"type": "draw_offer"})


func _on_draw_dialog_canceled() -> void:
	if _draw_dialog_mode == "accept" and Net.online and not mt.over:
		_submit_network_action({"type": "draw_decline"})


func _random_move() -> void:
	if Net.online or mt.over or not mt.split_pending.is_empty():
		return
	var choices: Array = []
	for g in mt.games:
		if g.status != PVGame.ACTIVE:
			continue
		for m in g.board.legal_moves(g.board.turn):
			choices.append([g, m])
	if choices.is_empty():
		_toast(Loc.t("TOAST_NO_LEGAL"), "warn")
		return
	var pick: Array = choices[randi() % choices.size()]
	mt.apply_move(pick[0], pick[1])


func _undo_move() -> void:
	if Net.online or mt.over or mt.undo_stack.is_empty():
		return
	_reset_state()
	if _bot != null and _bot.enabled:
		_suppress_bot = true
		_bot.cancel()
		mt.undo()
		# If that restored a position where the bot is to move, also undo the human move
		# that prompted the bot's reply so the player is back in control.
		while _bot.has_turn(mt) and not mt.undo_stack.is_empty():
			mt.undo()
		_suppress_bot = false
		_bot.cancel()
		_schedule_bot()
		return
	mt.undo()


# ====================================================================== refresh
func _sync_panels() -> void:
	# Track the actual PVGame objects, not just their uids: undo rebuilds every game object
	# with the same uids, so uid-only tracking left the boards bound to stale pre-undo games.
	var ids: Array = []
	for g in mt.games:
		ids.append(g.get_instance_id())
	if ids == _built_ids:
		return
	_built_ids = ids
	var count := mt.games.size()
	# Splitting (more boards) and undoing a split (fewer boards) reset the stage to the
	# overview; undo of an ordinary move keeps the current zoom and pan.
	var refit := not _board_view_built or count != _last_board_count
	_last_board_count = count
	_board_view_built = true
	# Detach before freeing so games_box/boards_status only ever list the live panels.
	for c in board_viewport.games_box.get_children():
		board_viewport.games_box.remove_child(c)
		c.queue_free()
	for c in boards_status.get_children():
		boards_status.remove_child(c)
		c.queue_free()
	_rows.clear()
	for g in mt.games:
		board_viewport.games_box.add_child(_make_game_panel(g))
		var summary := RichTextLabel.new()
		summary.bbcode_enabled = true
		summary.fit_content = true
		summary.scroll_active = false
		summary.add_theme_font_size_override("normal_font_size", 12)
		summary.add_theme_font_size_override("bold_font_size", 14)
		boards_status.add_child(summary)
		_rows[g.uid]["summary"] = summary
	board_viewport.set_games(mt.games)
	_apply_panel_sizes(refit)


func _make_game_panel(g: PVGame) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = _panel_min_size()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Transparent: the three plane slabs in BoardView are the only board chrome.
	panel.add_theme_stylebox_override("panel", UITheme.box(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0), 0, 0, 0))
	# BoardViewport owns every pointer/touch gesture; the panels must not swallow them.
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var view := BoardView.new()
	view.game = g
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(view)
	_rows[g.uid] = {"panel": panel, "view": view}
	return panel


func _targets_for(g: PVGame, view: BoardView) -> PackedByteArray:
	var t := PackedByteArray()
	var ordinary_mode := mode == Mode.SELECTED or mode == Mode.SPLIT1 or mode == Mode.SPLIT2
	var has_cross_targets := false
	if mode == Mode.CROSS:
		for target in cross_list:
			if target[0] == g:
				has_cross_targets = true
				break
	if (g != sel_game and not has_cross_targets) or not (ordinary_mode or mode == Mode.CROSS):
		return t
	t.resize(PV.SQUARES)
	if g == sel_game:
		var list := split_cands if mode == Mode.SPLIT1 or mode == Mode.SPLIT2 else sel_moves
		for m in list:
			if (mode == Mode.SPLIT1 or mode == Mode.SPLIT2) and (PV.mv_flags(m) & (PV.MF_CASTLE_K | PV.MF_CASTLE_Q)) != 0:
				continue
			var to := PV.mv_to(m)
			var cap := g.board.cells[to] != 0 or (PV.mv_flags(m) & PV.MF_EP) != 0
			t[to] = 2 if (cap and view.sq_visible(to)) else 1
	if mode == Mode.CROSS:
		for target in cross_list:
			if target[0] == g:
				var cross_sq: int = target[1]
				var capture := g.board.cells[cross_sq] != 0
				t[cross_sq] = 2 if (capture and view.sq_visible(cross_sq)) else 1
	return t


## BBCode score difference, e.g. "Temporal even" or "Spatial +1 W".
func _diff_bb(label_key: String, w: int, b: int) -> String:
	var label := "[color=#b9a88f]%s[/color]" % Loc.t(label_key)
	if w == b:
		return Loc.t("GAME_DIFF_EVEN", [label])
	return Loc.t("GAME_DIFF_EDGE", [label, absi(w - b), Loc.t("GAME_SIDE_W" if w > b else "GAME_SIDE_B")])


func _refresh() -> void:
	_sync_panels()
	_update_board_nav()
	var viewer := _viewer()
	var preview: PVBoard = null
	if mode == Mode.TT and sel_game != null and tt_idx < tt_list.size():
		preview = sel_game.time_travel_preview(sel_sq, tt_list[tt_idx])
	for g in mt.games:
		var row: Dictionary = _rows[g.uid]
		var view: BoardView = row["view"]
		# One global orientation for every board (including parallel boards from a split):
		# all boards flip together so cross-board adjacency always stays visually consistent.
		view.viewer = viewer
		view.flip = viewer == PV.BLACK
		view.board_override = preview if (preview != null and g == sel_game) else null
		view.selected = sel_sq if (g == sel_game and mode != Mode.IDLE) else -1
		view.focused = int(_focus_squares.get(g.uid, -1))
		view.rift = g.rift_squares if viewer == g.rift_alerted else PackedInt32Array()
		view.refresh()   # computes fog first, then targets use it
		view.targets = _targets_for(g, view)
		view.queue_redraw()
	_update_clocks()
	_update_side()


func _update_side() -> void:
	_update_board_summaries()
	_update_alerts()
	var has_sel := sel_game != null and sel_sq >= 0
	# The three action buttons only make sense before an action is chosen; while picking
	# a time-travel target or a split destination they are hidden so the controls for
	# that choice stay in view without scrolling the sidebar.
	var pick_mode := mode == Mode.TT or mode == Mode.SPLIT1 or mode == Mode.SPLIT2
	btn_tt.visible = not pick_mode
	btn_split.visible = not pick_mode
	btn_cross.visible = not pick_mode
	btn_tt.disabled = not has_sel or mode != Mode.SELECTED
	btn_split.disabled = not has_sel or mode != Mode.SELECTED
	btn_cross.disabled = not has_sel or mode != Mode.SELECTED
	btn_cancel.visible = mode != Mode.IDLE
	tt_box.visible = mode == Mode.TT
	castle_row.visible = mode == Mode.SPLIT1 or mode == Mode.SPLIT2
	if castle_row.visible:
		var has_k := false
		var has_q := false
		for m in split_cands:
			has_k = has_k or (PV.mv_flags(m) & PV.MF_CASTLE_K) != 0
			has_q = has_q or (PV.mv_flags(m) & PV.MF_CASTLE_Q) != 0
		btn_castle_k.visible = has_k
		btn_castle_q.visible = has_q
		castle_row.visible = has_k or has_q
	btn_random.disabled = mt.over or not mt.split_pending.is_empty()
	btn_undo.disabled = mt.over or mt.undo_stack.is_empty() or not mt.split_pending.is_empty()
	if mode == Mode.TT and not tt_list.is_empty():
		tt_label.text = Loc.t("GAME_TT_LABEL", [tt_list[tt_idx], tt_idx + 1, tt_list.size()])
	match mode:
		Mode.IDLE:
			if Net.online:
				status_label.text = Loc.t("GAME_WAIT_YOUR_TURN") if _has_local_turn() else Loc.t("GAME_WAIT_OPPONENT")
			elif _bot != null and _bot.enabled:
				if _bot.has_turn(mt):
					status_label.text = Loc.t("GAME_BOT_THINKING", [_bot.difficulty_title()])
				else:
					status_label.text = Loc.t("GAME_WAIT_YOUR_TURN")
			else:
				status_label.text = ""   # no idle hint text: keeps the sidebar quiet until a piece is selected
		Mode.SELECTED:
			status_label.text = Loc.t("GAME_STATUS_SELECTED")
		Mode.CROSS:
			status_label.text = Loc.t("GAME_STATUS_CROSS")
		Mode.INTEL:
			status_label.text = Loc.t("GAME_STATUS_INTEL")
		Mode.TT:
			status_label.text = Loc.t("GAME_STATUS_TT", [tt_list[tt_idx] if not tt_list.is_empty() else 0])
		Mode.SPLIT1:
			status_label.text = Loc.t("GAME_STATUS_SPLIT1", [sel_game.name if sel_game != null else ""])
		Mode.SPLIT2:
			status_label.text = Loc.t("GAME_STATUS_SPLIT2", [sel_game.name if sel_game != null else ""])
	illegal_label.visible = rules.max_illegal_attempts > 0
	if rules.max_illegal_attempts > 0:
		illegal_label.text = Loc.t("GAME_ILLEGAL_COUNTER", [
			mt.illegal_attempts[0], rules.max_illegal_attempts, mt.illegal_attempts[1], rules.max_illegal_attempts])
	else:
		illegal_label.text = ""
	_update_selection_info()


func _update_selection_info() -> void:
	if sel_game == null or sel_sq < 0:
		sel_info.text = ""   # nothing selected: leave the Selection section blank
		return
	var p := sel_game.board.cells[sel_sq]
	var t := p & 7
	var lines := PackedStringArray()
	lines.append(Loc.t("GAME_SEL_TITLE", [PV.color_name((p >> 3) & 1), PV.type_name(t), sel_game.name, PV.sq_name(sel_sq)]))
	if mode == Mode.INTEL:
		# Enemy piece intel: square/name in the title, then powers and freeze state.
		if t == PV.BISHOP or t == PV.QUEEN:
			lines.append(Loc.t("GAME_SEL_TEMPORAL", [Loc.t("GAME_SEL_YES") if (p & PV.F_TT) != 0 else Loc.t("GAME_SEL_USED")]))
		if t == PV.ROOK or t == PV.QUEEN:
			lines.append(Loc.t("GAME_SEL_SPATIAL", [Loc.t("GAME_SEL_YES") if (p & PV.F_SP) != 0 else Loc.t("GAME_SEL_USED")]))
		if (p & PV.FROZEN_MASK) != 0:
			lines.append(Loc.t("GAME_SEL_FROZEN", [PV.frozen_turns(p)]))
		sel_info.text = "\n".join(lines)
		return
	var move_count := split_cands.size() if (mode == Mode.SPLIT1 or mode == Mode.SPLIT2) else sel_moves.size()
	lines.append(Loc.t("GAME_SEL_MOVES", [move_count]))
	if t == PV.BISHOP or t == PV.QUEEN:
		lines.append(Loc.t("GAME_SEL_TEMPORAL", [Loc.t("GAME_SEL_YES") if (p & PV.F_TT) != 0 else Loc.t("GAME_SEL_USED")]))
	if t == PV.ROOK or t == PV.QUEEN:
		lines.append(Loc.t("GAME_SEL_SPATIAL", [Loc.t("GAME_SEL_YES") if (p & PV.F_SP) != 0 else Loc.t("GAME_SEL_USED")]))
	if not cross_list.is_empty():
		lines.append(Loc.t("GAME_SEL_CROSS", [cross_list.size()]))
	if (p & PV.FROZEN_MASK) != 0:
		lines.append(Loc.t("GAME_SEL_FROZEN", [PV.frozen_turns(p)]))
	sel_info.text = "\n".join(lines)


func _update_clocks() -> void:
	_update_board_summaries()
	_update_alerts()
	_update_clock_cards()


func _update_clock_cards() -> void:
	if _clock_cards.is_empty():
		return
	var g: PVGame = mt.game_by_uid(_detail_uid)
	for c in 2:
		var info: Dictionary = _clock_cards[c]
		var lbl: Label = info["label"]
		var note: Label = info["note"]
		var style: StyleBoxFlat = info["style"]
		if g == null:
			lbl.text = "--:--"
			note.text = ""
			continue
		var active: bool = g.status == PVGame.ACTIVE and g.board.turn == c
		lbl.text = PVMatch.fmt_time(g.remaining(c))
		if active:
			note.text = Loc.t("GAME_TURN_WHITE" if c == PV.WHITE else "GAME_TURN_BLACK")
			style.bg_color = Color("#2b2019")
			style.border_color = UITheme.ACCENT
			style.set_border_width_all(2)
		else:
			note.text = "" if g.status == PVGame.ACTIVE else g.end_reason
			style.bg_color = UITheme.CARD
			style.border_color = Color("#33261d")
			style.set_border_width_all(1)


func _update_board_summaries() -> void:
	if mt.game_by_uid(_detail_uid) == null and not mt.games.is_empty():
		_detail_uid = (mt.games[0] as PVGame).uid
	for g in mt.games:
		if _rows.has(g.uid):
			var summary: RichTextLabel = _rows[g.uid]["summary"]
			summary.visible = g.uid == _detail_uid
			if summary.visible:
				_update_board_summary(g, _rows[g.uid])


func _update_board_summary(g: PVGame, row: Dictionary) -> void:
	var summary: RichTextLabel = row["summary"]
	var turn_text: String = Loc.t("GAME_TURN_WHITE") if g.board.turn == PV.WHITE else Loc.t("GAME_TURN_BLACK")
	if g.status != PVGame.ACTIVE:
		turn_text = g.end_reason
	var focus_sq := int(_focus_squares.get(g.uid, -1))
	var focus_text: String = PV.sq_name(focus_sq) if focus_sq >= 0 else Loc.t("GAME_FOCUS_NONE")
	var line1 := "[color=#f2e7d5][b]%s[/b][/color]   [color=#e6b876]%s[/color]" % [g.name, g.chain()]
	var line2 := "[color=#f2e7d5]%s[/color]   [color=#b9a88f]%s[/color]" % [turn_text, Loc.t("GAME_SUMMARY_FOCUS", [focus_text])]
	var line3 := "%s   ·   %s" % [
		_diff_bb("GAME_SCORE_TEMPORAL", g.board.temporal_score(PV.WHITE), g.board.temporal_score(PV.BLACK)),
		_diff_bb("GAME_SCORE_SPATIAL", g.board.spatial_score(PV.WHITE), g.board.spatial_score(PV.BLACK))]
	summary.text = "\n".join(PackedStringArray([line1, line2, line3]))


## Alerts describe the focused board only (the one clicked, paged to, or centred while
## panning/zooming): check and rift alerts of other boards stay hidden until that board is
## focused. No alerts on the focused board = the section stays blank.
func _update_alerts() -> void:
	if alerts_label == null:
		return
	var lines := PackedStringArray()
	var g: PVGame = mt.game_by_uid(_detail_uid)
	if g != null:
		if g.status == PVGame.ACTIVE and g.board.is_check(g.board.turn):
			var king_sq: int = g.board.king_square(g.board.turn)
			lines.append(Loc.t("ALERT_CHECK", [g.name, PV.color_name(g.board.turn), PV.sq_name(king_sq)]))
		if not g.rift_squares.is_empty() and _viewer() == g.rift_alerted:
			var squares := PackedStringArray()
			for sq in g.rift_squares:
				squares.append(PV.sq_name(sq))
			lines.append(Loc.t("ALERT_RIFT", [", ".join(squares)]))
	alerts_label.text = "\n".join(lines)


func _update_log() -> void:
	var show := bool(App.settings.get("show_log", true)) and (not Net.online or mt.over)
	log_panel.visible = show
	log_btn.visible = not Net.online or mt.over
	log_btn.set_pressed_no_signal(show)
	log_toggle_btn.text = Loc.t("GAME_LOG_COLLAPSE" if _log_open else "GAME_LOG_EXPAND")
	log_text_frame.visible = _log_open
	log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if _log_open else Control.SIZE_SHRINK_END
	if not show:
		return
	var viewer := _viewer()
	var sig := "%d:%d" % [mt.log_entries.size(), viewer]
	if sig == _log_sig:
		return
	_log_sig = sig
	var lines := PackedStringArray()
	for i in range(maxi(0, mt.log_entries.size() - 300), mt.log_entries.size()):
		var e: Dictionary = mt.log_entries[i]
		var see: Array = e["vis"]
		if see[viewer]:
			lines.append(e["text"])
		else:
			lines.append(e["hidden"])
	log_text.text = "\n".join(lines) if not lines.is_empty() else Loc.t("LOG_EMPTY")


func _process(delta: float) -> void:
	if _stock_selfplay and not Net.online:
		_stock_tick_selfplay()
	if _bot != null and _bot.enabled and not Net.online and not _stock_selfplay and not _suppress_bot:
		if _bot.has_turn(mt):
			if not _bot.is_scheduled():
				_bot.schedule(mt)
		else:
			_bot.cancel()
		var acted: Dictionary = _bot.tick(mt)
		if acted.is_empty() and _bot.last_error != "":
			var err := _bot.last_error
			_bot.last_error = ""
			if err == "apply_failed":
				_toast(Loc.t("TOAST_BOT_MOVE_FAILED"), "bad")
	_clock_accum += delta
	if _clock_accum >= 0.1:
		_clock_accum = 0.0
		if not Net.online or Net.is_host:
			mt.check_timeouts()
			if Net.online and Net.is_host and mt.over and not _host_finish_sent:
				_host_finish_sent = true
				_broadcast_host_finish()
		_update_clocks()
	if Net.online and not Net.is_host and _awaiting_host:
		if Time.get_ticks_msec() - _awaiting_since_ms > NET_AWAIT_TIMEOUT_MS:
			_awaiting_host = false
			_request_network_sync(true)
	if Net.online and Net.is_host and Net.connected:
		_heartbeat_accum += delta
		if _heartbeat_accum >= 1.0:
			_heartbeat_accum = 0.0
			_host_broadcast_heartbeat()
