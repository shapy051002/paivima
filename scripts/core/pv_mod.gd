class_name PVMod
extends RefCounted
## Base class for clock modes and rule mods. To add a new one:
##   1. subclass PVMod (see scripts/core/pv_mods.gd)
##   2. override the hooks you need
##   3. add one line to PVMods.registry()
## It then appears automatically on the rules screen.

var id := ""
var title := ""
var description := ""
## "clock" = exactly one is active (radio choice); "flag" = switched on/off independently.
var kind := "flag"
var default_on := true


## Clocks after a time-travel turn.
## `current`  = the live clocks, already reduced by the mover's thinking time.
## `snapshot` = the clocks as they were on the turn being travelled back to.
func clocks_after_time_travel(current: PackedFloat64Array, _snapshot: PackedFloat64Array, _mover: int, _elapsed: float) -> PackedFloat64Array:
	return current


## Hooks for future mods. `info` carries details of the action (see PVGame / PVMatch).
func on_move_applied(_game: PVGame, _info: Dictionary) -> void:
	pass


func on_time_travel_applied(_game: PVGame, _info: Dictionary) -> void:
	pass


func on_split_applied(_match: PVMatch, _info: Dictionary) -> void:
	pass
