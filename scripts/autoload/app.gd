extends Node
## Global app state: settings (saved to disk), current rules, language, scene changes.

signal settings_changed
signal language_changed

const SAVE_PATH := "user://paivima_settings.cfg"
const MENU := "res://scenes/main_menu.tscn"
const RULES := "res://scenes/rules_setup.tscn"
const GAME := "res://scenes/game.tscn"
const CAMPAIGN := "res://scenes/campaign.tscn"
const LEARN := "res://scenes/learn.tscn"
const MULTIPLAYER := "res://scenes/multiplayer.tscn"

var settings := {
	"volume": 0.8,
	"fullscreen": true,
	"show_log": true,       # the move log panel on the game screen
	"pov": "white",         # global board orientation for every board: white | black
	"animations": true,
	"dev_tools": false,     # shows test buttons such as "Random move"
	"piece_set": "standard",  # 2D piece art: standard | indic | custom
	"piece_custom_path": "",  # image chosen for the custom 11 x 4 sheet
	"language": "en",       # locale code (columns of localization/translations.csv)
}
var rules := PVRules.new()


func _ready() -> void:
	load_settings()
	_apply_language()
	apply_settings()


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
