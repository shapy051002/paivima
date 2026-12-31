class_name PVGame
extends RefCounted
## One local game (one board with its X/Y/Z planes), its clocks and its timeline.
## PVMatch holds several of these once reality has been split.

const ACTIVE := 0
const DRAWN := 1
const DECIDED := 2


## One entry of the timeline. Snapshots are never modified after creation, so they can be shared.
class Snap extends RefCounted:
	var label: int
	var board: PVBoard
	var clocks: PackedFloat64Array

	func _init(p_label: int, p_board: PVBoard, p_clocks: PackedFloat64Array) -> void:
		label = p_label
		board = p_board
		clocks = p_clocks


var uid := 1
var name := "g1"
var rules: PVRules
var board: PVBoard
var clocks := PackedFloat64Array([600.0, 600.0])
var label := 1                 # current turn label t1, t2, ...
var chain_prefix := ""         # "t11." after jumping back from t11
var history: Array = []        # Array of Snap; last one is the present
var rep: Dictionary = {}       # position key -> times seen

var status := ACTIVE
var winner := -1
var end_reason := ""

var last_from := -1            # highlight of the last action
var last_to := -1
var rift_squares := PackedInt32Array()   # Y squares alerted by the last move
var rift_alerted := -1                    # colour that received the alert

var turn_started := 0.0
var clock_running := true
var search_mode := false      # set on bot search clones: skip UI/clocks/bookkeeping not needed by search


func _init(p_rules: PVRules, p_uid := 1, p_board: PVBoard = null, p_light := false) -> void:
	rules = p_rules
	uid = p_uid
	name = "g%d" % p_uid
	if p_board == null:
		board = PVBoard.new()
		board.setup_start()
	else:
		board = p_board
	board.fog = rules.flag("fog_of_war")
	clocks = PackedFloat64Array([rules.start_time, rules.start_time])
	if not p_light:
		_push_snapshot()
		_record_position()
	turn_started = _now()


func fork(new_uid: int) -> PVGame:
	var g := PVGame.new(rules, new_uid, board.clone())
	g.clocks = clocks.duplicate()
	g.label = label
	g.chain_prefix = chain_prefix
	g.history = history.duplicate()
	g.rep = rep.duplicate()
	g.turn_started = turn_started
	g.clock_running = clock_running
	return g


# ----------------------------------------------------------------- clocks
func _now() -> float:
	return Time.get_ticks_msec() * 0.001


func chain() -> String:
	return chain_prefix + "t%d" % label


func elapsed() -> float:
	return maxf(0.0, _now() - turn_started)


## Seconds left for `color`, live (the side to move is counting down).
func remaining(color: int) -> float:
	if not rules.timed:
		return INF
	var r := clocks[color]
	if status == ACTIVE and clock_running and board.turn == color:
		r -= elapsed()
	return r


func _spend(mover: int, secs: float) -> void:
	clocks[mover] = maxf(0.0, clocks[mover] - secs)


func _add_increment(mover: int, captured: bool) -> void:
	if not rules.timed:
		return
	if rules.increment_mode == PVRules.INC_EVERY_MOVE or (rules.increment_mode == PVRules.INC_CAPTURE and captured):
		clocks[mover] += rules.increment


# --------------------------------------------------------------- bookkeeping
func _push_snapshot() -> void:
	history.append(Snap.new(label, board.clone(), clocks.duplicate()))


func _record_position() -> void:
	var k := board.key()
	rep[k] = rep.get(k, 0) + 1


# ------------------------------------------------------- network snapshots
static func _to_f64(raw: Variant, fallback: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	if raw is PackedFloat64Array:
		for v in raw:
			out.append(float(v))
	elif raw is Array:
		for v in raw:
			out.append(float(v))
	else:
		out.append(fallback)
		out.append(fallback)
	return out


## Plain-data form of this game (no RefCounted/Resource objects) suitable for
## serialising an authoritative host snapshot over RPC.
func to_net_dict() -> Dictionary:
	var snaps: Array = []
	for s in history:
		var snap: Snap = s
		snaps.append({
			"label": snap.label,
			"board": (snap.board as PVBoard).to_dict(),
			"clocks": (snap.clocks as PackedFloat64Array).duplicate(),
		})
	return {
		"uid": uid, "name": name, "board": board.to_dict(),
		"clocks": clocks.duplicate(), "label": label, "chain_prefix": chain_prefix,
		"history": snaps, "rep": rep.duplicate(true), "status": status,
		"winner": winner, "end_reason": end_reason, "last_from": last_from,
		"last_to": last_to, "rift_squares": rift_squares.duplicate(),
		"rift_alerted": rift_alerted, "clock_running": clock_running,
		"elapsed": elapsed(),
	}


static func from_net_dict(p_rules: PVRules, d: Dictionary) -> PVGame:
	var b := PVBoard.from_dict(d.get("board", {}) as Dictionary)
	var g := PVGame.new(p_rules, int(d.get("uid", 1)), b)
	g.name = String(d.get("name", g.name))
	g.clocks = _to_f64(d.get("clocks", [p_rules.start_time, p_rules.start_time]), p_rules.start_time)
	g.label = int(d.get("label", 1))
	g.chain_prefix = String(d.get("chain_prefix", ""))
	g.history = []
	for entry in d.get("history", []):
		if not (entry is Dictionary):
			continue
		var ed: Dictionary = entry
		var sb := PVBoard.from_dict(ed.get("board", {}) as Dictionary)
		var sc := _to_f64(ed.get("clocks", [p_rules.start_time, p_rules.start_time]), p_rules.start_time)
		g.history.append(Snap.new(int(ed.get("label", 1)), sb, sc))
	if g.history.is_empty():
		g.history.append(Snap.new(g.label, g.board.clone(), g.clocks.duplicate()))
	var saved_rep: Variant = d.get("rep", {})
	g.rep = (saved_rep as Dictionary).duplicate(true) if saved_rep is Dictionary else {}
	g.status = int(d.get("status", ACTIVE))
	g.winner = int(d.get("winner", -1))
	g.end_reason = String(d.get("end_reason", ""))
	g.last_from = int(d.get("last_from", -1))
	g.last_to = int(d.get("last_to", -1))
	g.rift_squares = PackedInt32Array(d.get("rift_squares", PackedInt32Array()))
	g.rift_alerted = int(d.get("rift_alerted", -1))
	g.clock_running = bool(d.get("clock_running", true))
	g.turn_started = g._now() - maxf(0.0, float(d.get("elapsed", 0.0)))
	return g


func _snap_for(target: int) -> Snap:
	for i in range(history.size() - 1, -1, -1):
		var s: Snap = history[i]
		if s.label == target:
			return s
	return null


func legal_from(sq: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var p := board.cells[sq]
	if p != 0 and ((p >> 3) & 1) == board.turn:
		board.legal_from(sq, out)
	return out


## Decide whether this board is over (checkmate, king captured, draws). Call after every change.
func evaluate() -> void:
	if status != ACTIVE:
		return
	for c in 2:
		if board.king_square(c) < 0:
			status = DECIDED
			winner = 1 - c
			end_reason = Loc.t("REASON_KING_CAPTURED", [PV.color_name(c)])
			return
	var side := board.turn
	if not board.has_legal_move(side):
		if board.is_check(side):
			status = DECIDED
			winner = 1 - side
			end_reason = Loc.t("REASON_CHECKMATE", [PV.color_name(side)])
		else:
			status = DRAWN
			end_reason = Loc.t("REASON_STALEMATE")
		return
	if rules.draw_move_limit > 0 and board.halfmove >= rules.draw_move_limit:
		status = DRAWN
		end_reason = Loc.t("REASON_75MOVE")
	elif not search_mode and rules.repetition_limit > 0 and rep.get(board.key(), 0) >= rules.repetition_limit:
		status = DRAWN
		end_reason = Loc.t("REASON_REPETITION")
	elif board.insufficient_material():
		status = DRAWN
		end_reason = Loc.t("REASON_MATERIAL")


# ---------------------------------------------------------------- moves
## Rift alert: which enemy pieces on the Y plane feel this move?
## Every square on the path counts; knights only alert at their start and end squares.
func _rift_squares(piece: int, from: int, to: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if (from >> 6) == 1 and (to >> 6) == 1:
		return out
	var mover := (piece >> 3) & 1
	var ff := from & 7
	var fr := (from >> 3) & 7
	var tf := to & 7
	var to_rank := (to >> 3) & 7
	var pts: Array[int] = []
	if (piece & 7) == PV.KNIGHT:
		pts = [64 + fr * 8 + ff, 64 + to_rank * 8 + tf]
	else:
		var steps := maxi(absi(tf - ff), absi(to_rank - fr))
		var sf := signi(tf - ff)
		var sr := signi(to_rank - fr)
		for i in range(steps + 1):
			pts.append(64 + (fr + i * sr) * 8 + ff + i * sf)
	for s in pts:
		var q := board.cells[s]
		if q != 0 and ((q >> 3) & 1) != mover and not out.has(s):
			out.append(s)
	return out


## Play a legal move. `strip_sp_sq` removes spatial potency from the piece that lands there (spatial split).
func apply_move(m: int, elapsed_secs := -1.0, strip_sp_sq := -1) -> Dictionary:
	if status != ACTIVE:
		return {"ok": false, "err": Loc.t("GAME_BOARD_FINISHED")}
	var from := PV.mv_from(m)
	var p := board.cells[from]
	if p == 0 or ((p >> 3) & 1) != board.turn:
		return {"ok": false, "err": Loc.t("GAME_NOT_PIECE_TURN")}
	if not search_mode:
		var legal := PackedInt32Array()
		board.legal_from(from, legal)
		if not legal.has(m):
			return {"ok": false, "err": Loc.t("GAME_ILLEGAL_MOVE")}
	var mover := board.turn
	if not search_mode:
		var el := elapsed_secs if elapsed_secs >= 0.0 else elapsed()
		_spend(mover, el)
	var captured := board.apply_raw(m)
	if strip_sp_sq >= 0:
		board.cells[strip_sp_sq] &= ~PV.F_SP
	board.tick_freeze(mover)
	if not search_mode:
		_add_increment(mover, captured != 0)
	if (p & 7) == PV.PAWN or captured != 0:
		board.halfmove = 0
	else:
		board.halfmove += 1
	if mover == PV.BLACK:
		board.fullmove += 1
	board.turn = 1 - mover
	label += 1
	last_from = from
	last_to = PV.mv_to(m)
	rift_squares = PackedInt32Array()
	rift_alerted = -1
	if not search_mode:
		if rules.flag("rift_alerts"):
			rift_squares = _rift_squares(p, from, last_to)
			if not rift_squares.is_empty():
				rift_alerted = 1 - mover
	_push_snapshot()
	if not search_mode:
		_record_position()
	turn_started = _now()
	var info := {"ok": true, "mover": mover, "captured": captured, "piece": p, "move": m,
		"rift": rift_squares, "alerted": rift_alerted}
	if not search_mode:
		for mod in rules.active_mods():
			mod.on_move_applied(self, info)
	evaluate()
	return info


# ----------------------------------------------------------- time travel
func time_travel_targets(sq: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var p := board.cells[sq]
	if p == 0:
		return out
	var mover := (p >> 3) & 1
	for i in range(history.size() - 1):
		var s: Snap = history[i]
		if s.label < label and s.board.cells[sq] == 0 and s.board.temporal_score(0) == s.board.temporal_score(1):
			# the jump must not leave the traveller's own king in check
			if not _jump_board(s, sq, p).is_check(mover):
				out.append(s.label)
	return out


## "" if the piece on `sq` may time travel now, otherwise the reason it may not.
func time_travel_block(sq: int) -> String:
	if status != ACTIVE:
		return Loc.t("GAME_BOARD_FINISHED")
	var p := board.cells[sq]
	if p == 0:
		return Loc.t("ERR_NO_PIECE")
	var c := (p >> 3) & 1
	if c != board.turn:
		return Loc.t("TT_BLOCK_NOT_TURN", [PV.color_name(board.turn)])
	var t := p & 7
	if t != PV.BISHOP and t != PV.QUEEN:
		return Loc.t("TT_BLOCK_ONLY_BQ")
	if (sq >> 6) != 1:
		return Loc.t("TT_BLOCK_ONLY_Y")
	if (p & PV.FROZEN_MASK) != 0:
		return Loc.t("TT_BLOCK_FROZEN")
	if (p & PV.F_TT) == 0:
		return Loc.t("TT_BLOCK_SPENT")
	if board.is_check(c):
		return Loc.t("TT_BLOCK_CHECK")
	var mine := board.temporal_score(c)
	var theirs := board.temporal_score(1 - c)
	if mine <= theirs:
		return Loc.t("TT_BLOCK_ADVANTAGE", [mine, theirs])
	if time_travel_targets(sq).is_empty():
		return Loc.t("TT_BLOCK_NO_TARGET", [PV.sq_name(sq)])
	return ""


func _jump_board(snap: Snap, sq: int, p: int) -> PVBoard:
	var mover := (p >> 3) & 1
	var b := snap.board.clone()
	b.tick_freeze(mover)   # the jump uses up the mover's turn
	var freeze := _freeze_for(snap.label)
	b.cells[sq] = (p & ~(PV.F_TT | PV.FROZEN_MASK)) | (freeze << PV.FROZEN_SHIFT)
	b.turn = 1 - mover
	b.ep = -1
	b.halfmove = 0
	return b


func _freeze_for(target_label: int, from_label := -1) -> int:
	if not rules.freeze_distance:
		return mini(rules.freeze_turns, 255)
	var current := label if from_label < 0 else from_label
	return mini(maxi(1, ceili(float(absi(current - target_label)) / 2.0)), 255)


## The board a jump would produce. Does not change the game (used for the preview).
func time_travel_preview(sq: int, target: int) -> PVBoard:
	return _jump_board(_snap_for(target), sq, board.cells[sq])


func apply_time_travel(sq: int, target: int, elapsed_secs := -1.0) -> Dictionary:
	if not search_mode:
		var why := time_travel_block(sq)
		if why != "":
			return {"ok": false, "err": why}
		if not time_travel_targets(sq).has(target):
			return {"ok": false, "err": Loc.t("TT_INVALID_TARGET")}
	var p := board.cells[sq]
	var mover := (p >> 3) & 1
	var el := elapsed_secs if elapsed_secs >= 0.0 else elapsed()
	var snap := _snap_for(target)
	var current := clocks.duplicate()
	current[mover] = maxf(0.0, current[mover] - el)
	var new_clocks := rules.clock_mod().clocks_after_time_travel(current, snap.clocks, mover, el)
	var from_label := label
	var nb := _jump_board(snap, sq, p)
	var keep := 0
	for i in history.size():
		var s: Snap = history[i]
		if s.label == target:
			keep = i + 1
			break
	history.resize(keep)
	chain_prefix += "t%d." % from_label
	label = target + 1
	board = nb
	clocks = new_clocks
	_push_snapshot()
	if not search_mode:
		rep = {}
		_record_position()
	last_from = -1
	last_to = sq
	rift_squares = PackedInt32Array()
	rift_alerted = -1
	turn_started = _now()
	var info := {"ok": true, "mover": mover, "from_label": from_label, "target": target,
		"square": sq, "piece": p, "freeze": _freeze_for(target, from_label)}
	if not search_mode:
		for mod in rules.active_mods():
			mod.on_time_travel_applied(self, info)
	evaluate()
	return info
