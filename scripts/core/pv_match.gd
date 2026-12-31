class_name PVMatch
extends RefCounted
## The whole multiverse of one match: every parallel board (PVGame), the global log,
## spatial splits, cross-game moves, and the result (win, draw, timeout, resignation).

signal changed
signal rift_felt(game: PVGame, squares: PackedInt32Array, alerted: int)
signal finished

var rules: PVRules
var games: Array = []        # PVGame, in display order
var log_entries: Array = []        # {"text", "hidden", "vis": [white_sees, black_sees]}
var global_turn := 1
var over := false
var winner := -1             # colour, or -1 for a draw / still running
var result_text := ""
var illegal_attempts := [0, 0]
var _next_uid := 2
var undo_stack: Array[Dictionary] = []
# Pending spatial split (between creating the two boards and choosing the Rook's move on
# each of them): {} when none, else uid / fork_uid / sq / before / m1 / m2 / mover.
var split_pending: Dictionary = {}
var search_mode := false      # set on bot search clones: skip undo/log/UI work during search


func _init(p_rules: PVRules) -> void:
	rules = p_rules
	games.append(PVGame.new(rules, 1))


func game_by_uid(uid: int) -> PVGame:
	for g in games:
		if g.uid == uid:
			return g
	return null


func _renumber() -> void:
	for i in games.size():
		var g: PVGame = games[i]
		g.name = "g%d" % (i + 1)


func _capture_state() -> Dictionary:
	var saved_games: Array[Dictionary] = []
	for g in games:
		var saved_clocks: PackedFloat64Array = g.clocks.duplicate()
		if rules.timed and g.status == PVGame.ACTIVE and g.clock_running:
			saved_clocks[g.board.turn] = maxf(0.0, saved_clocks[g.board.turn] - g.elapsed())
		saved_games.append({
			"uid": g.uid, "board": g.board.clone(), "clocks": saved_clocks, "label": g.label,
			"chain_prefix": g.chain_prefix, "history": g.history.duplicate(), "rep": g.rep.duplicate(),
			"status": g.status, "winner": g.winner, "end_reason": g.end_reason,
			"last_from": g.last_from, "last_to": g.last_to, "rift_squares": g.rift_squares.duplicate(),
			"rift_alerted": g.rift_alerted, "clock_running": g.clock_running,
		})
	return {"games": saved_games, "log_entries": log_entries.duplicate(true), "global_turn": global_turn,
		"over": over, "winner": winner, "result_text": result_text,
		"illegal_attempts": illegal_attempts.duplicate(), "next_uid": _next_uid,
		"split_pending": split_pending.duplicate()}


func _restore_state(state: Dictionary) -> void:
	games.clear()
	for saved in state["games"]:
		var g := PVGame.new(rules, saved["uid"], saved["board"].clone())
		g.clocks = saved["clocks"].duplicate()
		g.label = saved["label"]
		g.chain_prefix = saved["chain_prefix"]
		g.history = saved["history"].duplicate()
		g.rep = saved["rep"].duplicate()
		g.status = saved["status"]
		g.winner = saved["winner"]
		g.end_reason = saved["end_reason"]
		g.last_from = saved["last_from"]
		g.last_to = saved["last_to"]
		g.rift_squares = saved["rift_squares"].duplicate()
		g.rift_alerted = saved["rift_alerted"]
		g.clock_running = saved["clock_running"]
		g.turn_started = g._now()
		games.append(g)
	log_entries = state["log_entries"].duplicate(true)
	global_turn = state["global_turn"]
	over = state["over"]
	winner = state["winner"]
	result_text = state["result_text"]
	illegal_attempts = state["illegal_attempts"].duplicate()
	_next_uid = state["next_uid"]
	split_pending = (state["split_pending"] as Dictionary).duplicate() if state.has("split_pending") else {}


func undo() -> bool:
	if undo_stack.is_empty():
		return false
	_restore_state(undo_stack.pop_back())
	changed.emit()
	return true


# ------------------------------------------------------- network snapshots
## Plain-data snapshot of the complete match for host -> guest resync.
func to_net_dict() -> Dictionary:
	var saved_games: Array = []
	for g in games:
		saved_games.append((g as PVGame).to_net_dict())
	return {
		"rules": rules.to_dict(), "games": saved_games,
		"log_entries": log_entries.duplicate(true), "global_turn": global_turn,
		"over": over, "winner": winner, "result_text": result_text,
		"illegal_attempts": illegal_attempts.duplicate(), "next_uid": _next_uid,
		"split_pending": split_pending.duplicate(true),
	}


## Replaces this match with an authoritative snapshot. Undo history is local-only,
## so the online guest keeps an empty undo stack.
func load_net_dict(d: Dictionary) -> bool:
	var gs: Variant = d.get("games", null)
	if not (gs is Array) or (gs as Array).is_empty():
		return false
	var rule_data: Variant = d.get("rules", null)
	if rule_data is Dictionary:
		rules = PVRules.from_dict(rule_data as Dictionary)
	var loaded: Array = []
	for entry in gs as Array:
		if not (entry is Dictionary):
			return false
		loaded.append(PVGame.from_net_dict(rules, entry as Dictionary))
	games = loaded
	var logs: Variant = d.get("log_entries", [])
	log_entries = (logs as Array).duplicate(true) if logs is Array else []
	global_turn = int(d.get("global_turn", 1))
	over = bool(d.get("over", false))
	winner = int(d.get("winner", -1))
	result_text = String(d.get("result_text", ""))
	var ill: Variant = d.get("illegal_attempts", [0, 0])
	illegal_attempts = (ill as Array).duplicate() if ill is Array else [0, 0]
	_next_uid = int(d.get("next_uid", 2))
	var sp: Variant = d.get("split_pending", {})
	split_pending = (sp as Dictionary).duplicate(true) if sp is Dictionary else {}
	undo_stack.clear()
	return true


# ------------------------------------------------------------------ results
func _finish(p_winner: int, text: String) -> void:
	if over:
		return
	over = true
	winner = p_winner
	result_text = text
	split_pending = {}
	for g in games:
		g.clock_running = false
	finished.emit()


func _check_search_result() -> void:
	if over:
		return
	for g in games:
		if g.status == PVGame.DECIDED:
			over = true
			winner = g.winner
			return
	for g in games:
		if g.status != PVGame.DRAWN:
			return
	over = true
	winner = -1


## Called every frame by the UI. Returns true if a clock just ran out.
func check_timeouts() -> bool:
	if over or not rules.timed:
		return false
	for g in games:
		if g.status != PVGame.ACTIVE:
			continue
		var side: int = g.board.turn
		if g.remaining(side) <= 0.0:
			_finish(1 - side, Loc.t("RESULT_TIMEOUT", [PV.color_name(side), g.name, PV.color_name(1 - side)]))
			changed.emit()
			return true
	return false


func resign(color: int) -> void:
	var undo_before := _capture_state()
	_finish(1 - color, Loc.t("RESULT_RESIGN", [PV.color_name(color), PV.color_name(1 - color)]))
	undo_stack.append(undo_before)
	changed.emit()


func agree_draw() -> void:
	var undo_before := _capture_state()
	_finish(-1, Loc.t("RESULT_DRAW_AGREEMENT"))
	undo_stack.append(undo_before)
	changed.emit()


## Count an illegal attempt. Returns true if the player just lost because of it.
func register_illegal(color: int) -> bool:
	if rules.max_illegal_attempts <= 0 or over:
		return false
	illegal_attempts[color] += 1
	if illegal_attempts[color] >= rules.max_illegal_attempts:
		_finish(1 - color, Loc.t("RESULT_ILLEGAL", [PV.color_name(color), rules.max_illegal_attempts, PV.color_name(1 - color)]))
		changed.emit()
		return true
	return false


func _evaluate_games(touched: Array) -> void:
	for g in touched:
		g.evaluate()
	for g in games:
		if g.status == PVGame.DECIDED:
			_finish(g.winner, Loc.t("RESULT_BOARD_WIN", [g.name, g.end_reason, PV.color_name(g.winner)]))
			return
	var all_drawn := true
	for g in games:
		if g.status != PVGame.DRAWN:
			all_drawn = false
	if all_drawn:
		var reasons: Array = []
		for g in games:
			reasons.append("%s: %s" % [g.name, g.end_reason])
		_finish(-1, Loc.t("RESULT_DRAW", [", ".join(reasons)]))


func _guard() -> String:
	if over:
		return Loc.t("MATCH_OVER")
	if check_timeouts():
		return Loc.t("MATCH_TIME_RUN_OUT")
	return ""


## Copy used by the heuristic bot: timed clocks are disabled so search never depends on
## wall-clock remaining time, and the log/undo history is cleared to keep cloning cheap.
## Board timelines (history) are kept intact because time travel needs them.
func clone_for_search() -> PVMatch:
	var d := to_net_dict()
	var rd: Dictionary = (d.get("rules", {}) as Dictionary).duplicate(true)
	rd["timed"] = false
	d["rules"] = rd
	d["log_entries"] = []
	var copy := PVMatch.new(PVRules.from_dict(rd))
	copy.load_net_dict(d)
	copy.log_entries = []
	copy.undo_stack.clear()
	copy.search_mode = true
	for g in copy.games:
		(g as PVGame).search_mode = true
	return copy


## Lightweight snapshot used inside the bot search (no logs/clocks; search clone only).
func _capture_search_state() -> Dictionary:
	var saved_games: Array = []
	for g in games:
		saved_games.append({
			"uid": g.uid, "board": g.board.clone(), "label": g.label,
			"chain_prefix": g.chain_prefix, "history": g.history.duplicate(),
			"rep": g.rep, "status": g.status, "winner": g.winner,
			"end_reason": g.end_reason, "last_from": g.last_from, "last_to": g.last_to,
			"rift_squares": g.rift_squares, "rift_alerted": g.rift_alerted,
			"clock_running": g.clock_running,
		})
	return {
		"games": saved_games, "global_turn": global_turn, "over": over,
		"winner": winner, "illegal_attempts": illegal_attempts,
		"next_uid": _next_uid, "split_pending": split_pending.duplicate(),
	}


## The saved snapshot is consumed once per restore (apply only mutates the live state).
func _restore_search_state(state: Dictionary) -> void:
	games.clear()
	var clocks := PackedFloat64Array([1.0, 1.0])
	for saved in state["games"]:
		var g := PVGame.new(rules, saved["uid"], saved["board"], true)
		g.search_mode = true
		g.clocks = clocks
		g.label = saved["label"]
		g.chain_prefix = saved["chain_prefix"]
		g.history = saved["history"]
		g.rep = saved["rep"]
		g.status = saved["status"]
		g.winner = saved["winner"]
		g.end_reason = saved["end_reason"]
		g.last_from = saved["last_from"]
		g.last_to = saved["last_to"]
		g.rift_squares = saved["rift_squares"]
		g.rift_alerted = saved["rift_alerted"]
		g.clock_running = saved["clock_running"]
		g.turn_started = g._now()
		games.append(g)
	global_turn = state["global_turn"]
	over = state["over"]
	winner = state["winner"]
	illegal_attempts = state["illegal_attempts"]
	_next_uid = state["next_uid"]
	split_pending = state["split_pending"]


## Non-empty while a spatial split is waiting for its two Rook moves: other actions wait.
func _split_lock() -> String:
	if split_pending.is_empty():
		return ""
	return Loc.t("SPLIT_PENDING_LOCKED")


# ---------------------------------------------------------------------- log
func _vis_for(touched_squares: Array) -> Array:
	# touched_squares: [[game, square], ...]. Is any of it visible to each player?
	var out := [true, true]
	if not rules.flag("fog_of_war"):
		return out
	for c in 2:
		var seen := false
		for pair in touched_squares:
			var g: PVGame = pair[0]
			if g.board.visible_mask(c)[pair[1]] == 1:
				seen = true
				break
		out[c] = seen
	return out


func _add_log(text: String, mover: int, game_names: String, squares: Array) -> void:
	if search_mode:
		global_turn += 1
		return
	log_entries.append({
		"text": text,
		"hidden": Loc.t("LOG_HIDDEN", [global_turn, game_names, PV.color_name(mover)]),
		"vis": _vis_for(squares),
	})
	global_turn += 1


func _move_text(game: PVGame, info: Dictionary, label_before: String) -> String:
	var m: int = info["move"]
	var p: int = info["piece"]
	var x := "x" if info["captured"] != 0 else "-"
	var promo := ""
	if PV.mv_promo(m) != 0:
		promo = "=" + PV.TYPE_LETTERS[PV.mv_promo(m)]
	var tag := " O-O" if (PV.mv_flags(m) & PV.MF_CASTLE_K) else (" O-O-O" if (PV.mv_flags(m) & PV.MF_CASTLE_Q) else "")
	return Loc.t("LOG_MOVE", [global_turn, game.name, label_before, PV.TYPE_LETTERS[p & 7].strip_edges(),
		PV.sq_name(PV.mv_from(m)), x, PV.sq_name(PV.mv_to(m)), promo, tag, _clock_text(game)])


func _clock_text(game: PVGame) -> String:
	if not rules.timed:
		return ""
	return Loc.t("LOG_CLOCK", [fmt_time(game.clocks[0]), fmt_time(game.clocks[1])])


static func fmt_time(secs: float) -> String:
	if is_inf(secs):
		return "--:--"
	var s := maxi(0, int(ceil(secs)))
	return "%d:%02d" % [s / 60, s % 60]


# ------------------------------------------------------------ plain moves
func apply_move(game: PVGame, m: int, elapsed_secs := -1.0) -> Dictionary:
	var g := _guard()
	if g != "":
		return {"ok": false, "err": g}
	var lock := _split_lock()
	if lock != "":
		return {"ok": false, "err": lock}
	var before := game.chain()
	var undo_before := {} if search_mode else _capture_state()
	var res := game.apply_move(m, elapsed_secs)
	if not res["ok"]:
		return res
	if search_mode:
		_add_log("", res["mover"], game.name, [])
		_check_search_result()
		return res
	undo_stack.append(undo_before)
	_add_log(_move_text(game, res, before), res["mover"], game.name, [[game, PV.mv_from(m)], [game, PV.mv_to(m)]])
	if not (res["rift"] as PackedInt32Array).is_empty():
		rift_felt.emit(game, res["rift"], res["alerted"])
	_evaluate_games([game])
	changed.emit()
	return res


func apply_time_travel(game: PVGame, sq: int, target: int, elapsed_secs := -1.0) -> Dictionary:
	if not search_mode:
		var g := _guard()
		if g != "":
			return {"ok": false, "err": g}
		var lock := _split_lock()
		if lock != "":
			return {"ok": false, "err": lock}
	var undo_before := {} if search_mode else _capture_state()
	var res := game.apply_time_travel(sq, target, elapsed_secs)
	if not res["ok"]:
		return res
	if search_mode:
		global_turn += 1
		_check_search_result()
		return res
	undo_stack.append(undo_before)
	var text := Loc.t("LOG_TIMETRAVEL", [global_turn, game.name,
		PV.TYPE_LETTERS[res["piece"] & 7].strip_edges(), PV.sq_name(sq), res["from_label"], target,
		res["freeze"], "" if res["freeze"] == 1 else Loc.t("LOG_PLURAL_S"), _clock_text(game)])
	_add_log(text, res["mover"], game.name, [[game, sq]])
	_evaluate_games([game])
	changed.emit()
	return res


# ------------------------------------------------------------- cross-game
## "" if the piece may cross into another board, else why not.
func cross_block_reason(game: PVGame, sq: int) -> String:
	if game.status != PVGame.ACTIVE:
		return Loc.t("GAME_BOARD_FINISHED")
	var p := game.board.cells[sq]
	if p == 0:
		return Loc.t("ERR_NO_PIECE")
	if ((p >> 3) & 1) != game.board.turn:
		return Loc.t("CROSS_BLOCK_NOT_TURN", [PV.color_name(game.board.turn)])
	var t := p & 7
	if t != PV.ROOK and t != PV.BISHOP:
		return Loc.t("CROSS_BLOCK_ONLY_RB")
	if (sq >> 6) != 1:
		return Loc.t("CROSS_BLOCK_Y_ONLY")
	if (p & PV.FROZEN_MASK) != 0:
		return Loc.t("CROSS_BLOCK_FROZEN")
	if (p & PV.F_SP) == 0:
		return Loc.t("CROSS_BLOCK_SPENT")
	if games.size() < 2:
		return Loc.t("CROSS_BLOCK_ONE_BOARD")
	if cross_targets(game, sq).is_empty():
		return Loc.t("CROSS_BLOCK_NO_TARGET")
	return ""


## Reachable squares on other boards: Array of [PVGame, square].
## A spatially potent Rook or Bishop in Y slides across the seams between touching boards as
## if their ranks were continuous. Rooks move orthogonally across seams; Bishops move
## diagonally across seams. Queens never cross boards (they keep spatial score/potency for
## splits and the spatial heuristic). Rays pass empty squares and stop at the first piece;
## an enemy piece can be captured. A destination on the source board is handled as an
## ordinary move and keeps SP.
func cross_targets(game: PVGame, sq: int) -> Array:
	var out: Array = []
	var p := game.board.cells[sq]
	var t := p & 7
	if (sq >> 6) != 1 or (t != PV.ROOK and t != PV.BISHOP) or (p & PV.F_SP) == 0 or (p & PV.FROZEN_MASK) != 0:
		return out
	var c := (p >> 3) & 1
	# leaving the board must not expose your own king
	var probe := game.board.clone()
	probe.cells[sq] = 0
	if probe.is_check(c):
		return out
	var idx := games.find(game)
	if idx < 0:
		return out
	var r0 := (sq >> 3) & 7
	var total_files := games.size() * 8
	var start_gx := idx * 8 + (sq & 7)
	# Rooks continue orthogonally; Bishops continue diagonally. On the unrolled strip a
	# horizontal Rook ray or a diagonal Bishop ray can cross into adjacent boards.
	var dirs: Array = []
	if t == PV.ROOK:
		dirs.append_array([[-1, 0], [1, 0], [0, -1], [0, 1]])
	else:
		dirs.append_array([[-1, -1], [-1, 1], [1, -1], [1, 1]])
	for dir in dirs:
		var df: int = dir[0]
		var dr: int = dir[1]
		var gx := start_gx
		var r := r0
		while true:
			gx += df
			r += dr
			if gx < 0 or gx >= total_files or r < 0 or r >= 8:
				break
			@warning_ignore("integer_division")
			var gi: int = gx / 8
			var f: int = gx % 8
			var dst := 64 + r * 8 + f
			var cand: PVGame = games[gi]
			var occ := cand.board.cells[dst]
			if gi == idx:
				if occ != 0:
					break
				continue
			if cand.status == PVGame.ACTIVE and (occ == 0 or ((occ >> 3) & 1) != c):
				out.append([cand, dst])
			if occ != 0:
				break
	return out


func apply_cross(game: PVGame, sq: int, dst_game: PVGame, dst_sq: int, elapsed_secs := -1.0) -> Dictionary:
	if not search_mode:
		var g := _guard()
		if g != "":
			return {"ok": false, "err": g}
		var lock := _split_lock()
		if lock != "":
			return {"ok": false, "err": lock}
		var why := cross_block_reason(game, sq)
		if why != "":
			return {"ok": false, "err": why}
		var found := false
		for tgt in cross_targets(game, sq):
			if tgt[0] == dst_game and tgt[1] == dst_sq:
				found = true
				break
		if not found:
			return {"ok": false, "err": Loc.t("CROSS_TARGET_INVALID")}
	var undo_before := {} if search_mode else _capture_state()
	var p := game.board.cells[sq]
	var mover := (p >> 3) & 1
	var captured := dst_game.board.cells[dst_sq]
	var before := ""
	if not search_mode:
		var el := elapsed_secs if elapsed_secs >= 0.0 else game.elapsed()
		game._spend(mover, el)
		before = game.chain()
	game.board.cells[sq] = 0
	dst_game.board.cells[dst_sq] = (p | PV.F_MOVED) & ~PV.F_SP
	dst_game.board.ep = -1
	game.board.ep = -1
	game.board.tick_freeze(mover)
	if not search_mode:
		game._add_increment(mover, captured != 0)
	game.board.halfmove = 0 if captured != 0 else game.board.halfmove + 1
	if captured != 0:
		dst_game.board.halfmove = 0
	if mover == PV.BLACK:
		game.board.fullmove += 1
	game.board.turn = 1 - mover   # the turn passes on the board the piece left
	game.label += 1
	game.last_from = sq
	game.last_to = -1
	game.rift_squares = PackedInt32Array()
	game.rift_alerted = -1
	game._push_snapshot()
	if not search_mode:
		game._record_position()
	game.turn_started = game._now()
	dst_game.label += 1
	dst_game.last_from = -1
	dst_game.last_to = dst_sq
	dst_game._push_snapshot()
	if search_mode:
		global_turn += 1
		game.evaluate()
		dst_game.evaluate()
		_check_search_result()
		return {"ok": true, "mover": mover, "captured": captured}
	dst_game._record_position()
	var text := Loc.t("LOG_CROSS", [global_turn, game.name, before, PV.TYPE_LETTERS[p & 7].strip_edges(),
		PV.sq_name(sq), "x" if captured != 0 else "->", dst_game.name, PV.sq_name(dst_sq), "", _clock_text(game)])
	_add_log(text, mover, game.name + "->" + dst_game.name, [[game, sq], [dst_game, dst_sq]])
	undo_stack.append(undo_before)
	_evaluate_games([game, dst_game])
	changed.emit()
	return {"ok": true, "mover": mover, "captured": captured}


# ---------------------------------------------------------- spatial split
func split_candidates(game: PVGame, sq: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var p := game.board.cells[sq]
	if p == 0 or (p & 7) != PV.ROOK:
		return out
	for m in game.legal_from(sq):
		out.append(m)
	# castling with this rook is also allowed as a split move
	var c := (p >> 3) & 1
	var king := 64 + 7 * c * 8 + 4
	if (game.board.cells[king] & 15) == (PV.KING | (c << 3)):
		for m in game.legal_from(king):
			if PV.castle_rook_from(m) == sq:
				out.append(m)
	return out


## "" if the rook may split reality now, else why not.
func split_block_reason(game: PVGame, sq: int) -> String:
	if game.status != PVGame.ACTIVE:
		return Loc.t("GAME_BOARD_FINISHED")
	var p := game.board.cells[sq]
	if p == 0:
		return Loc.t("ERR_NO_PIECE")
	var c := (p >> 3) & 1
	if c != game.board.turn:
		return Loc.t("SPLIT_BLOCK_NOT_TURN", [PV.color_name(game.board.turn)])
	if (p & 7) != PV.ROOK:
		return Loc.t("SPLIT_BLOCK_ONLY_ROOK")
	if (sq >> 6) != 1:
		return Loc.t("SPLIT_BLOCK_Y_ONLY")
	if (p & PV.FROZEN_MASK) != 0:
		return Loc.t("SPLIT_BLOCK_FROZEN")
	if (p & PV.F_SP) == 0:
		return Loc.t("SPLIT_BLOCK_SPENT")
	var mine := game.board.spatial_score(c)
	var theirs := game.board.spatial_score(1 - c)
	if mine <= theirs:
		return Loc.t("SPLIT_BLOCK_NO_ADVANTAGE", [mine, theirs])
	if split_candidates(game, sq).is_empty():
		return Loc.t("SPLIT_BLOCK_NO_MOVES")
	return ""


## First half of a spatial split (item: create the two boards first, then ask for a move on
## each board). Creates the parallel board right away - both boards show the same position
## and the same side to move - and records the pending split for apply_split_move(). Nothing
## is logged and no board is evaluated until both split moves are chosen.
func begin_split(game: PVGame, sq: int) -> Dictionary:
	if not search_mode:
		var g := _guard()
		if g != "":
			return {"ok": false, "err": g}
		var lock := _split_lock()
		if lock != "":
			return {"ok": false, "err": lock}
		var why := split_block_reason(game, sq)
		if why != "":
			return {"ok": false, "err": why}
		if split_candidates(game, sq).is_empty():
			return {"ok": false, "err": Loc.t("SPLIT_BLOCK_NO_MOVES")}
	var undo_before := {} if search_mode else _capture_state()
	var before := "" if search_mode else game.chain()
	var fork := game.fork(_next_uid)
	_next_uid += 1
	if search_mode:
		fork.search_mode = true
	games.insert(games.find(game) + 1, fork)
	if not search_mode:
		_renumber()
	split_pending = {"uid": game.uid, "fork_uid": fork.uid, "sq": sq, "before": before,
		"m1": -1, "m2": -1, "mover": -1}
	if not search_mode:
		undo_stack.append(undo_before)
		changed.emit()
	return {"ok": true, "game": game, "fork": fork}


## Plays the Rook's split move on one of the two pending boards. When both boards have their
## move the split is finalized (one SPLIT log entry, rift alerts, evaluation).
func apply_split_move(game: PVGame, m: int, elapsed_secs := -1.0) -> Dictionary:
	if not search_mode:
		var g := _guard()
		if g != "":
			return {"ok": false, "err": g}
	if split_pending.is_empty():
		return {"ok": false, "err": Loc.t("SPLIT_NOT_PENDING")}
	var is_first: bool = game.uid == int(split_pending["uid"])
	var is_second: bool = game.uid == int(split_pending["fork_uid"])
	if not is_first and not is_second:
		return {"ok": false, "err": Loc.t("SPLIT_WRONG_BOARD")}
	if (is_first and int(split_pending["m1"]) >= 0) or (is_second and int(split_pending["m2"]) >= 0):
		return {"ok": false, "err": Loc.t("SPLIT_MOVE_ALREADY_DONE")}
	var sq: int = split_pending["sq"]
	var p := game.board.cells[sq]
	if p == 0 or (p & PV.FROZEN_MASK) != 0:
		return {"ok": false, "err": Loc.t("SPLIT_MOVE_NOT_POSSIBLE")}
	if not search_mode and not split_candidates(game, sq).has(m):
		return {"ok": false, "err": Loc.t("SPLIT_MOVES_ILLEGAL")}
	var rook_to := PV.castle_rook_to(m) if PV.castle_rook_to(m) >= 0 else PV.mv_to(m)
	var res := game.apply_move(m, elapsed_secs, rook_to)
	if not res.get("ok", false):
		return res
	split_pending["mover"] = int(res.get("mover", 0))
	if is_first:
		split_pending["m1"] = m
	else:
		split_pending["m2"] = m
	var done: bool = int(split_pending["m1"]) >= 0 and int(split_pending["m2"]) >= 0
	if done:
		_finish_split()
	elif not search_mode:
		changed.emit()
	return {"ok": true, "done": done, "mover": int(res.get("mover", 0))}


func _finish_split() -> void:
	var g1: PVGame = game_by_uid(int(split_pending["uid"]))
	var g2: PVGame = game_by_uid(int(split_pending["fork_uid"]))
	var sq: int = split_pending["sq"]
	var m1: int = split_pending["m1"]
	var m2: int = split_pending["m2"]
	var before: String = split_pending["before"]
	var mover: int = int(split_pending["mover"])
	split_pending = {}
	if g1 == null or g2 == null:
		return
	if search_mode:
		global_turn += 1
		g1.evaluate()
		g2.evaluate()
		_check_search_result()
		return
	var text := Loc.t("LOG_SPLIT", [global_turn, g1.name, before, PV.sq_name(sq),
		g1.name, PV.mv_uci(m1), g2.name, PV.mv_uci(m2), _clock_text(g1)])
	_add_log(text, mover, "%s/%s" % [g1.name, g2.name],
		[[g1, PV.mv_from(m1)], [g1, PV.mv_to(m1)], [g2, PV.mv_from(m2)], [g2, PV.mv_to(m2)]])
	for g in [g1, g2]:
		if not g.rift_squares.is_empty():
			rift_felt.emit(g, g.rift_squares, g.rift_alerted)
	for mod in rules.active_mods():
		mod.on_split_applied(self, {"game": g1, "fork": g2, "square": sq})
	_evaluate_games([g1, g2])
	changed.emit()


## Aborts a pending split (after the boards were created, before both moves are chosen):
## restores the single board the split started from.
func cancel_split() -> bool:
	if split_pending.is_empty():
		return false
	return undo()


## Convenience one-call split for tests/tools: creates the two boards and applies both moves
## immediately. The match UI uses begin_split() + apply_split_move() so the boards appear
## before the player is asked for each move.
func apply_split(game: PVGame, sq: int, m1: int, m2: int, _elapsed_secs := -1.0) -> Dictionary:
	var start := begin_split(game, sq)
	if not start.get("ok", false):
		return start
	var fork: PVGame = start["fork"]
	var r1 := apply_split_move(game, m1)
	if not r1.get("ok", false):
		if not search_mode:
			undo()
		return r1
	var r2 := apply_split_move(fork, m2)
	if not r2.get("ok", false):
		if not search_mode:
			undo()
		return r2
	return {"ok": true, "mover": r1.get("mover", 0), "fork": fork}
