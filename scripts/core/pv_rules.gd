class_name PVRules
extends RefCounted
## Everything that can be chosen on the rules screen.

const INC_NONE := 0
const INC_CAPTURE := 1
const INC_EVERY_MOVE := 2

var timed := true
var start_time := 600.0       # seconds per side, per board
var increment := 15.0         # seconds
var increment_mode := INC_CAPTURE
var clock_mode := "clock_standard"
var flags := {}               # mod id -> bool
var freeze_turns := 1         # own turns a time traveller stays frozen
var freeze_distance := true   # freeze for half the number of turns travelled, rounded up
var max_illegal_attempts := 0 # 0 = unlimited; otherwise this many illegal attempts lose the game
var draw_move_limit := 150    # half-moves without capture or pawn move (75-move rule); 0 = off
var repetition_limit := 5     # fivefold repetition; 0 = off


func _init() -> void:
	for m in PVMods.of_kind("flag"):
		flags[m.id] = m.default_on


func flag(id: String) -> bool:
	return flags.get(id, false)


func clock_mod() -> PVMod:
	var m := PVMods.get_mod(clock_mode)
	if m == null:
		m = PVMods.get_mod("clock_standard")
	return m


func active_mods() -> Array:
	var out: Array = [clock_mod()]
	for id in flags:
		if flags[id]:
			out.append(PVMods.get_mod(id))
	return out


func to_dict() -> Dictionary:
	return {
		"timed": timed, "start_time": start_time, "increment": increment,
		"increment_mode": increment_mode, "clock_mode": clock_mode, "flags": flags.duplicate(),
		"freeze_turns": freeze_turns, "freeze_distance": freeze_distance, "max_illegal_attempts": max_illegal_attempts,
		"draw_move_limit": draw_move_limit, "repetition_limit": repetition_limit,
	}


static func from_dict(d: Dictionary) -> PVRules:
	var r := PVRules.new()
	r.timed = d.get("timed", r.timed)
	r.start_time = d.get("start_time", r.start_time)
	r.increment = d.get("increment", r.increment)
	r.increment_mode = d.get("increment_mode", r.increment_mode)
	r.clock_mode = d.get("clock_mode", r.clock_mode)
	r.freeze_turns = d.get("freeze_turns", r.freeze_turns)
	r.freeze_distance = d.get("freeze_distance", r.freeze_distance)
	r.max_illegal_attempts = d.get("max_illegal_attempts", r.max_illegal_attempts)
	r.draw_move_limit = d.get("draw_move_limit", r.draw_move_limit)
	r.repetition_limit = d.get("repetition_limit", r.repetition_limit)
	var f: Dictionary = d.get("flags", {})
	for k in f:
		r.flags[k] = f[k]
	return r


func clone() -> PVRules:
	return PVRules.from_dict(to_dict())


## BBCode text explaining the ruleset, shown on the rules screen.
## Each paragraph is a translated template (keys in localization/translations.csv).
func describe() -> String:
	var parts: Array = []
	parts.append(Loc.t("RULES_DESC_BOARD"))
	var freeze_text: String = Loc.t("RULES_DESC_FREEZE_DIST") if freeze_distance else Loc.t("RULES_DESC_FREEZE_FIXED", [freeze_turns])
	parts.append(Loc.t("RULES_DESC_TIMETRAVEL", [freeze_text]))
	parts.append(Loc.t("RULES_DESC_CLOCKS", [clock_mod().title, clock_mod().description]))
	parts.append(Loc.t("RULES_DESC_SPLIT"))
	parts.append(Loc.t("RULES_DESC_CROSS"))
	if timed:
		var inc := ""
		match increment_mode:
			INC_CAPTURE:
				inc = Loc.t("RULES_DESC_INC_CAPTURE", [int(increment)])
			INC_EVERY_MOVE:
				inc = Loc.t("RULES_DESC_INC_MOVE", [int(increment)])
		parts.append(Loc.t("RULES_DESC_TIME_TIMED", [int(start_time / 60.0), inc]))
	else:
		parts.append(Loc.t("RULES_DESC_TIME_UNTIMED"))
	if max_illegal_attempts > 0:
		parts.append(Loc.t("RULES_DESC_ILLEGAL", [max_illegal_attempts]))
	var on: Array = []
	for id in flags:
		if flags[id]:
			on.append(PVMods.get_mod(id).title)
	if not on.is_empty():
		parts.append(Loc.t("RULES_DESC_MODS", [", ".join(on)]))
	return "\n\n".join(parts)
