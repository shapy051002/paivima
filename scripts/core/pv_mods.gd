class_name PVMods
extends RefCounted
## Library of clock modes and rule mods. Register new ones in registry().

class ClockStandard extends PVMod:
	func _init() -> void:
		id = "clock_standard"
		title = Loc.t("MOD_CLOCK_STANDARD_TITLE")
		kind = "clock"
		description = Loc.t("MOD_CLOCK_STANDARD_DESC")


class ClockRewind extends PVMod:
	func _init() -> void:
		id = "clock_rewind"
		title = Loc.t("MOD_CLOCK_REWIND_TITLE")
		kind = "clock"
		description = Loc.t("MOD_CLOCK_REWIND_DESC")

	func clocks_after_time_travel(_current: PackedFloat64Array, snapshot: PackedFloat64Array, mover: int, elapsed: float) -> PackedFloat64Array:
		var out := snapshot.duplicate()
		out[mover] = maxf(0.0, out[mover] - elapsed)
		return out


## A simple on/off rule that other code reads with rules.flag(id).
class FlagMod extends PVMod:
	## `p_title` and `p_description` are translation keys (see localization/translations.csv).
	func _init(p_id: String, p_title: String, p_description: String, p_default := true) -> void:
		id = p_id
		title = Loc.t(p_title)
		description = Loc.t(p_description)
		default_on = p_default
		kind = "flag"


static var _registry: Dictionary = {}


static func registry() -> Dictionary:
	if _registry.is_empty():
		var all: Array = [
			ClockStandard.new(),
			ClockRewind.new(),
			FlagMod.new("rift_alerts", "MOD_RIFT_ALERTS_TITLE", "MOD_RIFT_ALERTS_DESC"),
			FlagMod.new("fog_of_war", "MOD_FOG_TITLE", "MOD_FOG_DESC"),
		]
		for m in all:
			_registry[m.id] = m
	return _registry


static func get_mod(id: String) -> PVMod:
	return registry().get(id)


static func of_kind(kind: String) -> Array:
	var out: Array = []
	for m in registry().values():
		if m.kind == kind:
			out.append(m)
	return out
