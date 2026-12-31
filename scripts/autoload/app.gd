extends Node
## Global app state: settings (saved to disk), current rules, language, scene changes.
## Also detects compact/mobile displays and sets a readable logical canvas scale for them.

signal settings_changed
signal language_changed
signal display_mode_changed

const SAVE_PATH := "user://paivima_settings.cfg"
const MENU := "res://scenes/main_menu.tscn"
const RULES := "res://scenes/rules_setup.tscn"
const GAME := "res://scenes/game.tscn"
const CAMPAIGN := "res://scenes/campaign.tscn"
const LEARN := "res://scenes/learn.tscn"
const MULTIPLAYER := "res://scenes/multiplayer.tscn"

const BASE_W := 1280.0
const BASE_H := 720.0
const COMPACT_FONT_SCALE := 1.2    # extra theme font boost on compact screens
const COMPACT_CSS_SCALE := 1.05   # logical unit -> CSS pixel scale on phones

var settings := {
	"volume": 0.8,
	"fullscreen": true,
	"show_log": true,       # the move log panel on the game screen
	"pov": "white",         # global board orientation for every board: white | black
	"animations": true,
	"dev_tools": false,     # shows test buttons and the custom bot difficulty editor
	"piece_set": "standard",  # 2D piece art: standard | original | indic | custom
	"piece_custom_path": "",  # image chosen for the custom 11 x 4 / 11 x 2 sheet
	"language": "en",       # locale code (columns of localization/translations.csv)
	"panel_zoom": 1.0,      # compact game details panel text zoom
	"bot_enabled": false,   # local match against the heuristic bot (never used online)
	"bot_player_color": "white",  # human colour in a local bot match: white | black
	"bot_difficulty": "normal",   # selected bot difficulty id (base or custom)
	"custom_difficulties": [],    # developer-created bot difficulty configs
}
var rules := PVRules.new()
var compact_ui := false
var ui_scale_factor := 1.0

var _applying_display := false


func _ready() -> void:
	load_settings()
	_apply_language()
	apply_settings()
	refresh_display_mode()
	if not get_window().size_changed.is_connected(_on_window_size_changed):
		get_window().size_changed.connect(_on_window_size_changed)


func _on_window_size_changed() -> void:
	if _applying_display:
		return
	refresh_display_mode()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	for k in settings:
		settings[k] = cfg.get_value("settings", k, settings[k])
	var rd = cfg.get_value("rules", "last", null)
	if rd is Dictionary:
		rules = PVRules.from_dict(rd)
	if not Loc.locales().has(String(settings["language"])):
		settings["language"] = Loc.DEFAULT_LOCALE
	# Single global board orientation; old saves with "auto"/"all" fall back to White.
	if String(settings["pov"]) != "black":
		settings["pov"] = "white"
	if not PieceIcons.SETS.has(String(settings["piece_set"])):
		settings["piece_set"] = PieceIcons.SET_STANDARD
	if not (settings["piece_custom_path"] is String):
		settings["piece_custom_path"] = ""
	if not (settings["panel_zoom"] is float or settings["panel_zoom"] is int):
		settings["panel_zoom"] = 1.0
	settings["panel_zoom"] = clampf(float(settings["panel_zoom"]), 0.85, 1.6)
	settings["bot_enabled"] = bool(settings["bot_enabled"])
	if String(settings["bot_player_color"]) != "black":
		settings["bot_player_color"] = "white"
	settings["custom_difficulties"] = PVBot.sanitize_custom_list(settings["custom_difficulties"])
	var diff_id := String(settings["bot_difficulty"])
	if not PVBot.is_selectable(diff_id, settings["custom_difficulties"]):
		settings["bot_difficulty"] = "normal"


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for k in settings:
		cfg.set_value("settings", k, settings[k])
	cfg.set_value("rules", "last", rules.to_dict())
	cfg.save(SAVE_PATH)


func _apply_language() -> void:
	Loc.set_locale(String(settings["language"]))


## Switch language and refresh the current screen. Player-facing text comes from translation keys,
## so a screen in another locale needs to be rebuilt: the current scene reloads once.
func set_language(code: String) -> void:
	if not Loc.locales().has(code):
		code = Loc.DEFAULT_LOCALE
	if String(settings["language"]) == code:
		return
	settings["language"] = code
	_apply_language()
	save_settings()
	language_changed.emit()
	settings_changed.emit()
	get_tree().reload_current_scene()


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(float(settings["volume"]), 0.0001)))
	if not OS.has_feature("web"):
		var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if settings["fullscreen"] else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode:
			DisplayServer.window_set_mode(mode)
	PieceIcons.invalidate()   # the 2D piece style may have changed
	settings_changed.emit()


func set_setting(key: String, value: Variant) -> void:
	settings[key] = value
	apply_settings()
	save_settings()


func goto(path: String) -> void:
	get_tree().change_scene_to_file(path)


# ------------------------------------------------------------ display mode
func is_compact() -> bool:
	return compact_ui


func font_scale() -> float:
	return COMPACT_FONT_SCALE if compact_ui else 1.0


func _is_mobile_web() -> bool:
	if not OS.has_feature("web"):
		return false
	if OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return true
	if Engine.has_singleton("JavaScriptBridge"):
		var v: Variant = JavaScriptBridge.eval("(function(){var u=(navigator.userAgent||'').toLowerCase();var m=navigator.maxTouchPoints||0;return /android|iphone|ipad|ipod|mobile/.test(u)||(u.indexOf('macintosh')>=0&&m>1);})()")
		if v is bool:
			return v
	return false


## CSS viewport size on web (window.innerWidth/Height), otherwise the window size.
func _css_viewport_size() -> Vector2:
	var ds := DisplayServer.window_get_size()
	var w := float(ds.x)
	var h := float(ds.y)
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var jw: Variant = JavaScriptBridge.eval("window.innerWidth || 0")
		var jh: Variant = JavaScriptBridge.eval("window.innerHeight || 0")
		if (jw is float or jw is int) and float(jw) > 0.0:
			w = float(jw)
		if (jh is float or jh is int) and float(jh) > 0.0:
			h = float(jh)
	return Vector2(w, h)


## Detects phones/portrait/narrow screens. On compact displays the logical canvas is made
## smaller (content_scale_factor) so fonts, buttons and touch targets stay readable, and
## screens switch to compact layouts. Emits `display_mode_changed` when anything changes.
func refresh_display_mode() -> void:
	var win := get_window()
	if win == null or _applying_display:
		return
	var css := _css_viewport_size()
	if css.x < 1.0 or css.y < 1.0:
		return
	var mobile_web := _is_mobile_web()
	var portrait := css.y > css.x * 1.05
	var compact := mobile_web or portrait or css.x < 700.0 or css.y < 460.0
	var factor := 1.0
	if compact:
		var aspect := css.x / maxf(css.y, 1.0)
		# Natural logical size with 1280x720 + stretch aspect "expand": the base is
		# widened or heightened so it covers the window, so the short side varies.
		var nat_w := maxf(BASE_W, BASE_H * aspect)
		var nat_h := maxf(BASE_H, BASE_W / aspect)
		var nat_short := minf(nat_w, nat_h)
		var css_short := minf(css.x, css.y)
		# Keep logical-to-CSS scale near COMPACT_CSS_SCALE regardless of device size,
		# so 15 logical px text renders around 16 CSS px on phones and tablets alike.
		var desired_logical_short := clampf(css_short / COMPACT_CSS_SCALE, 320.0, 920.0)
		factor = clampf(nat_short / desired_logical_short, 1.0, 4.5)
	var changed := compact != compact_ui or absf(factor - ui_scale_factor) > 0.002
	if not changed:
		return
	_applying_display = true
	compact_ui = compact
	ui_scale_factor = factor
	if absf(win.content_scale_factor - factor) > 0.002:
		win.content_scale_factor = factor
	_applying_display = false
	display_mode_changed.emit()
