class_name BotDirector
extends RefCounted
## Local bot opponent driver. Reads the opponent/difficulty settings once per match,
## schedules a short think delay for the bot's side, then picks and applies one legal
## action through PVBot. It never acts online and never touches a pending split until
## the human has finished it.

const THINK_DELAY_MS := 180

var enabled := false
var bot_color := PV.BLACK
var config: Dictionary = {}
var last_error := ""
var _scheduled := false
var _due_ms := 0
var _delay_ms := THINK_DELAY_MS


func setup_from_settings(delay_ms := THINK_DELAY_MS) -> void:
	# Resolve the App autoload through the scene tree so this class stays testable in
	# plain SceneTree scripts where autoload identifiers are not registered.
	var settings: Dictionary = {}
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var app := (loop as SceneTree).root.get_node_or_null("App")
		if app != null:
			var s: Variant = app.get("settings")
			if s is Dictionary:
				settings = s
	setup(settings, delay_ms)


func setup(settings: Dictionary, delay_ms := THINK_DELAY_MS) -> void:
	_delay_ms = maxi(0, delay_ms)
	enabled = bool(settings.get("bot_enabled", false))
	var human := PV.BLACK if String(settings.get("bot_player_color", "white")) == "black" else PV.WHITE
	bot_color = 1 - human
	var custom: Variant = settings.get("custom_difficulties", [])
	config = PVBot.find_difficulty(String(settings.get("bot_difficulty", "normal")), custom)
	_scheduled = false
	_due_ms = 0
	last_error = ""


func human_color() -> int:
	return 1 - bot_color


func difficulty_title() -> String:
	return PVBot.difficulty_title(config)


func has_turn(mt: PVMatch) -> bool:
	if not enabled or mt == null or mt.over or not mt.split_pending.is_empty():
		return false
	for g in mt.games:
		if g.status == PVGame.ACTIVE and g.board.turn == bot_color:
			return true
	return false


func is_scheduled() -> bool:
	return _scheduled


func cancel() -> void:
	_scheduled = false
	_due_ms = 0


## Arms the think timer when it is the bot's turn on any active board. Returns true when
## a new timer was armed.
func schedule(mt: PVMatch) -> bool:
	if _scheduled:
		return false
	if not has_turn(mt):
		return false
	_scheduled = true
	_due_ms = Time.get_ticks_msec() + _delay_ms
	return true


## Call every frame. Once the think delay has elapsed, chooses and applies one action for
## the bot. Returns the clean action dictionary when something was played, else {}.
func tick(mt: PVMatch) -> Dictionary:
	if not _scheduled:
		return {}
	if Time.get_ticks_msec() < _due_ms:
		return {}
	_scheduled = false
	if not has_turn(mt):
		return {}
	var action := PVBot.choose_action(mt, config, bot_color)
	if action.is_empty():
		last_error = "no_action"
		return {}
	if not PVBot.apply_action(mt, action):
		last_error = "apply_failed"
		return {}
	return action
