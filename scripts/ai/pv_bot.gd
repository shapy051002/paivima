class_name PVBot
extends RefCounted
## Heuristic bot for Paivima: multiboard evaluator + alpha-beta search over the full
## PVMatch action set (moves, time travel, cross-board moves and spatial splits).
##
## The evaluator averages a per-board score (with the exact Heuristic formula requested
## for the normal/hard/expert presets) over every parallel board, then adds multiboard
## awareness: per-board tempo, adjacent spatial pieces and whether they can actually
## cross into a board that is worth exploiting. Easier difficulties use a simplified
## per-board formula and shallower search.

const MAX_DEPTH := 5
const MAX_TIME_MS := 3000
const MAX_NODES := 80000
const MAX_PREDICTED_MS := 4000
const DEFAULT_CENTER_WEIGHT := 0.35
const PIECE_VALUES := [0.0, 1.0, 3.0, 3.0, 5.0, 9.0, 0.0]
const WEIGHT_KEYS := ["material", "center", "king_safety", "mobility", "temporal", "spatial", "pocket"]
const DIFFICULTY_IDS := ["easy", "normal", "hard", "expert"]

static var _center_squares_cache := PackedInt32Array()


class SearchCtx extends RefCounted:
	var for_color := 0
	var cfg: Dictionary
	var weights: Dictionary
	var multiboard := true
	var quiescence := false
	var quiescence_depth := 1
	var deadline_ms := 0
	var max_nodes := 1000
	var nodes := 0
	var aborted := false
	var rng: RandomNumberGenerator


# ----------------------------------------------------------- difficulties / config
static func default_weights() -> Dictionary:
	return {
		"material": 1.0,
		"center": DEFAULT_CENTER_WEIGHT,
		"king_safety": 0.25,
		"mobility": 0.12,
		"temporal": 0.12,
		"spatial": 0.12,
		"pocket": 0.08,
	}


static func easy_weights() -> Dictionary:
	# Simpler formula for the easiest presets: mostly material, a little center / king
	# safety, with only faint power terms and no multiboard awareness.
	return {
		"material": 1.0,
		"center": 0.15,
		"king_safety": 0.10,
		"mobility": 0.05,
		"temporal": 0.04,
		"spatial": 0.04,
		"pocket": 0.02,
	}


static func base_difficulties() -> Array:
	return [
		{
			"id": "easy", "title_key": "BOT_DIFF_EASY", "name": "Easy",
			"max_depth": 1, "time_ms": 120, "max_nodes": 1500,
			"quiescence": false, "quiescence_depth": 0, "randomness": 0.35,
			"multiboard": false, "weights": easy_weights(),
		},
		{
			"id": "normal", "title_key": "BOT_DIFF_NORMAL", "name": "Normal",
			"max_depth": 2, "time_ms": 450, "max_nodes": 6000,
			"quiescence": false, "quiescence_depth": 0, "randomness": 0.15,
			"multiboard": true, "weights": default_weights(),
		},
		{
			"id": "hard", "title_key": "BOT_DIFF_HARD", "name": "Hard",
			"max_depth": 3, "time_ms": 1200, "max_nodes": 20000,
			"quiescence": true, "quiescence_depth": 1, "randomness": 0.05,
			"multiboard": true, "weights": default_weights(),
		},
		{
			"id": "expert", "title_key": "BOT_DIFF_EXPERT", "name": "Expert",
			"max_depth": 4, "time_ms": 2500, "max_nodes": 50000,
			"quiescence": true, "quiescence_depth": 1, "randomness": 0.0,
			"multiboard": true, "weights": default_weights(),
		},
	]


static func estimate_compute_ms(cfg: Dictionary) -> int:
	var depth := int(cfg.get("max_depth", 2))
	var time_ms := float(cfg.get("time_ms", 300.0))
	var q := bool(cfg.get("quiescence", false))
	var est := time_ms * (1.0 + 0.08 * float(maxi(0, depth - 1)) + (0.2 if q else 0.0))
	return int(roundf(est))


static func _is_num(v: Variant) -> bool:
	return v is int or v is float


## Validates developer-entered difficulty parameters. Returns
## {"ok": bool, "error_key": String, "predicted_ms": int}; all error keys are
## localization keys (DEV_DIFF_ERR_*).
static func validate_config(cfg: Dictionary) -> Dictionary:
	var predicted := estimate_compute_ms(cfg)
	var name_text := str(cfg.get("name", "")).strip_edges()
	if name_text == "" or name_text.length() > 32:
		return {"ok": false, "error_key": "DEV_DIFF_ERR_NAME", "predicted_ms": predicted}
	if not _is_num(cfg.get("max_depth", null)):
		return {"ok": false, "error_key": "DEV_DIFF_ERR_DEPTH", "predicted_ms": predicted}
	var md := float(cfg.get("max_depth", 0))
	if md < 1.0 or md > float(MAX_DEPTH) or floorf(md) != md:
		return {"ok": false, "error_key": "DEV_DIFF_ERR_DEPTH", "predicted_ms": predicted}
	if not _is_num(cfg.get("time_ms", null)):
		return {"ok": false, "error_key": "DEV_DIFF_ERR_TIME", "predicted_ms": predicted}
	var tm := float(cfg.get("time_ms", 0))
	if tm < 50.0 or tm > float(MAX_TIME_MS):
		return {"ok": false, "error_key": "DEV_DIFF_ERR_TIME", "predicted_ms": predicted}
	if not _is_num(cfg.get("max_nodes", null)):
		return {"ok": false, "error_key": "DEV_DIFF_ERR_NODES", "predicted_ms": predicted}
	var mn := float(cfg.get("max_nodes", 0))
	if mn < 200.0 or mn > float(MAX_NODES) or floorf(mn) != mn:
		return {"ok": false, "error_key": "DEV_DIFF_ERR_NODES", "predicted_ms": predicted}
	if not _is_num(cfg.get("randomness", 0.0)):
		return {"ok": false, "error_key": "DEV_DIFF_ERR_RANDOM", "predicted_ms": predicted}
	var rnd := float(cfg.get("randomness", 0.0))
	if rnd < 0.0 or rnd > 1.0:
		return {"ok": false, "error_key": "DEV_DIFF_ERR_RANDOM", "predicted_ms": predicted}
	var wv: Variant = cfg.get("weights", null)
	if not (wv is Dictionary):
		return {"ok": false, "error_key": "DEV_DIFF_ERR_WEIGHT", "predicted_ms": predicted}
	var weights: Dictionary = wv
	for key in WEIGHT_KEYS:
		if not weights.has(key) or not _is_num(weights.get(key)):
			return {"ok": false, "error_key": "DEV_DIFF_ERR_WEIGHT", "predicted_ms": predicted}
		var w := float(weights.get(key))
		if w < 0.0 or w > 5.0:
			return {"ok": false, "error_key": "DEV_DIFF_ERR_WEIGHT", "predicted_ms": predicted}
	if bool(cfg.get("quiescence", false)):
		var qd := int(cfg.get("quiescence_depth", 1))
		if qd < 0 or qd > 3:
			return {"ok": false, "error_key": "DEV_DIFF_ERR_DEPTH", "predicted_ms": predicted}
	if predicted > MAX_PREDICTED_MS:
		return {"ok": false, "error_key": "DEV_DIFF_ERR_TIME_HIGH", "predicted_ms": predicted}
	return {"ok": true, "error_key": "", "predicted_ms": predicted}


static func _normalize_weights(raw: Variant) -> Dictionary:
	var out := default_weights()
	if raw is Dictionary:
		for key in WEIGHT_KEYS:
			if (raw as Dictionary).has(key) and _is_num((raw as Dictionary)[key]):
				out[key] = clampf(float((raw as Dictionary)[key]), 0.0, 5.0)
	return out


static func sanitize_config(raw: Dictionary, fallback_id := "custom") -> Dictionary:
	var id := str(raw.get("id", fallback_id)).strip_edges()
	if id == "":
		id = fallback_id
	var name_text := str(raw.get("name", "")).strip_edges()
	if name_text == "":
		name_text = Loc.t("BOT_DIFF_CUSTOM_DEFAULT")
	return {
		"id": id,
		"title_key": str(raw.get("title_key", "")),
		"name": name_text.substr(0, 32),
		"max_depth": clampi(int(raw.get("max_depth", 2)), 1, MAX_DEPTH),
		"time_ms": clampi(int(raw.get("time_ms", 300)), 50, MAX_TIME_MS),
		"max_nodes": clampi(int(raw.get("max_nodes", 5000)), 200, MAX_NODES),
		"quiescence": bool(raw.get("quiescence", false)),
		"quiescence_depth": clampi(int(raw.get("quiescence_depth", 1)), 0, 3),
		"randomness": clampf(float(raw.get("randomness", 0.0)), 0.0, 1.0),
		"multiboard": bool(raw.get("multiboard", true)),
		"weights": _normalize_weights(raw.get("weights", {})),
	}


## Keeps only valid custom entries (used when loading settings and by the editor).
static func sanitize_custom_list(raw: Variant) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	var seen := {}
	for entry in raw as Array:
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry
		var id := str(d.get("id", "")).strip_edges()
		if id == "" or DIFFICULTY_IDS.has(id) or seen.has(id):
			continue
		var cfg := sanitize_config(d, id)
		cfg["id"] = id
		cfg["title_key"] = ""
		if String(cfg["name"]).strip_edges() == "":
			cfg["name"] = Loc.t("BOT_DIFF_CUSTOM_DEFAULT")
		# Developer-created configs must still pass the compute-time cap.
		var check := validate_config(cfg)
		if not bool(check.get("ok", false)):
			continue
		seen[id] = true
		out.append(cfg)
	return out


static func all_difficulties(custom: Variant = []) -> Array:
	var out: Array = base_difficulties()
	for entry in sanitize_custom_list(custom):
		out.append(entry)
	return out


static func find_difficulty(id: String, custom: Variant = []) -> Dictionary:
	var all := all_difficulties(custom)
	for entry in all:
		if String((entry as Dictionary).get("id", "")) == id:
			return entry as Dictionary
	for entry in all:
		if String((entry as Dictionary).get("id", "")) == "normal":
			return entry as Dictionary
	return all[0]


static func is_selectable(id: String, custom: Variant = []) -> bool:
	for entry in all_difficulties(custom):
		if String((entry as Dictionary).get("id", "")) == id:
			return true
	return false


static func difficulty_title(cfg: Dictionary) -> String:
	var key := String(cfg.get("title_key", ""))
	if key != "":
		return Loc.t(key)
	return String(cfg.get("name", "Custom"))


# ---------------------------------------------------------------------- evaluator
static func piece_value(type_id: int) -> float:
	if type_id <= 0 or type_id >= PIECE_VALUES.size():
		return 0.0
	return float(PIECE_VALUES[type_id])


static func _center_squares() -> PackedInt32Array:
	if _center_squares_cache.is_empty():
		var out := PackedInt32Array()
		for r in range(3, 5):
			for f in range(3, 5):
				out.append(64 + r * 8 + f)
		_center_squares_cache = out
	return _center_squares_cache


static func board_material(board: PVBoard, color: int) -> float:
	var total := 0.0
	var want := color << 3
	for i in PV.SQUARES:
		var p := board.cells[i]
		if p != 0 and (p & 8) == want:
			total += piece_value(p & 7)
	return total


static func board_total_material(board: PVBoard) -> float:
	return board_material(board, PV.WHITE) + board_material(board, PV.BLACK)


static func _center_value(board: PVBoard, color: int) -> float:
	var centers := _center_squares()
	var mask := 0
	var want := color << 3
	for i in PV.SQUARES:
		var p := board.cells[i]
		if p == 0 or (p & 8) != want:
			continue
		for k in centers.size():
			var bit := 1 << k
			if (mask & bit) != 0:
				continue
			var csq := centers[k]
			if i == csq or board.piece_hits(i, csq):
				mask |= bit
	var count := 0
	for k in centers.size():
		if (mask & (1 << k)) != 0:
			count += 1
	return float(count) / float(centers.size())


static func _king_safety(board: PVBoard, color: int) -> float:
	var ksq := board.king_square(color)
	if ksq < 0:
		return -1.0
	var kf := ksq & 7
	var kr := (ksq >> 3) & 7
	var score := 0.0
	if board.is_check(color):
		score -= 0.6
	if kr == 7 * color:
		score += 0.25
	# Friendly pieces around the king and pawns shielding in front.
	var own := color << 3
	for dr in range(-1, 2):
		for df in range(-1, 2):
			if dr == 0 and df == 0:
				continue
			var nf := kf + df
			var nr := kr + dr
			if nf < 0 or nf > 7 or nr < 0 or nr > 7:
				continue
			var p := board.cells[64 + nr * 8 + nf]
			if p != 0 and (p & 8) == own and (p & 7) != PV.KING:
				score += 0.10
	var front := kr + (1 if color == PV.WHITE else -1)
	if front >= 0 and front <= 7:
		for df in range(-1, 2):
			var nf2 := kf + df
			if nf2 < 0 or nf2 > 7:
				continue
			var p2 := board.cells[64 + front * 8 + nf2]
			if p2 != 0 and (p2 & 8) == own:
				score += 0.12 if (p2 & 7) == PV.PAWN else 0.04
	return clampf(score, -1.0, 1.0)


static func _pseudo_mobility(board: PVBoard, color: int) -> int:
	var want := color << 3
	var total := 0
	var tmp := PackedInt32Array()
	for i in PV.SQUARES:
		var p := board.cells[i]
		if p == 0 or (p & 8) != want or (p & PV.FROZEN_MASK) != 0:
			continue
		tmp.clear()
		board.gen_moves(i, tmp)
		total += tmp.size()
	return total


static func _temporal_value(board: PVBoard, color: int) -> float:
	var want := color << 3
	var total := 0.0
	for i in PV.SQUARES:
		var p := board.cells[i]
		if p == 0 or (p & 8) != want:
			continue
		var t := p & 7
		if t != PV.BISHOP and t != PV.QUEEN:
			continue
		var live := (p & PV.F_TT) != 0
		if t == PV.BISHOP:
			total += 1.5 if live else 0.2
		else:
			total += 2.0 if live else 0.25
	return total


static func _spatial_value(board: PVBoard, color: int) -> float:
	var want := color << 3
	var total := 0.0
	for i in PV.SQUARES:
		var p := board.cells[i]
		if p == 0 or (p & 8) != want:
			continue
		var t := p & 7
		if t != PV.ROOK and t != PV.QUEEN:
			continue
		var live := (p & PV.F_SP) != 0
		if t == PV.ROOK:
			total += 1.5 if live else 0.2
		else:
			total += 2.0 if live else 0.25
	return total


static func _pocket_value(board: PVBoard, for_color: int) -> float:
	var adv := 0.0
	for i in PV.SQUARES:
		var p := board.cells[i]
		if p == 0 or (p & 7) == PV.KING:
			continue
		var c := (p >> 3) & 1
		if (i >> 6) == PV.enemy_pocket(c):
			adv += 1.0 if c == for_color else -1.0
	return clampf(adv / 4.0, -1.0, 1.0)


static func _normalized_diff(a: float, b: float) -> float:
	return clampf((a - b) / maxf(1.0, a + b), -1.0, 1.0)


## Heuristic score of one local board from `for_color`'s point of view:
##   1.00 * material_ratio + center_weight * center_control + 0.25 * king_safety
##   + 0.12 * mobility + 0.12 * temporal + 0.12 * spatial + 0.08 * pocket_control
## with all weights supplied by the difficulty config (normal/hard/expert defaults).
static func evaluate_board(board: PVBoard, for_color: int, weights: Dictionary) -> float:
	if for_color != PV.WHITE and for_color != PV.BLACK:
		return 0.0
	var opp := 1 - for_color
	var mat_for := board_material(board, for_color)
	var mat_opp := board_material(board, opp)
	var total_mat := mat_for + mat_opp
	var material_ratio := 0.0 if total_mat <= 0.0 else clampf((mat_for - mat_opp) / total_mat, -1.0, 1.0)
	var center_control := _center_value(board, for_color) - _center_value(board, opp)
	var king_safety := clampf(_king_safety(board, for_color) - _king_safety(board, opp), -1.0, 1.0)
	var mobility := _normalized_diff(float(_pseudo_mobility(board, for_color)), float(_pseudo_mobility(board, opp)))
	var temporal := _normalized_diff(_temporal_value(board, for_color), _temporal_value(board, opp))
	var spatial := _normalized_diff(_spatial_value(board, for_color), _spatial_value(board, opp))
	var pocket := _pocket_value(board, for_color)
	# When material is balanced the centre matters much more: scale the developer's
	# center weight up by up to 1.75x as the material differential shrinks to zero.
	var center_weight := float(weights.get("center", DEFAULT_CENTER_WEIGHT)) * (1.0 + 0.75 * (1.0 - absf(material_ratio)))
	return (float(weights.get("material", 1.0)) * material_ratio
		+ center_weight * center_control
		+ float(weights.get("king_safety", 0.25)) * king_safety
		+ float(weights.get("mobility", 0.12)) * mobility
		+ float(weights.get("temporal", 0.12)) * temporal
		+ float(weights.get("spatial", 0.12)) * spatial
		+ float(weights.get("pocket", 0.08)) * pocket)


static func _result_score(winner: int, for_color: int) -> float:
	if winner == -1:
		return 0.0
	return 1000.0 if winner == for_color else -1000.0


## Adjacent-board awareness for one board index: spatial pieces on neighbouring boards,
## their conditions (Y plane, spatial potency, not frozen, owner's turn on that board)
## and whether a cross-board ray can actually reach this board. Low-material boards are
## more attractive targets (e.g. a Rook/Bishop entering a pawn endgame).
static func _adjacency_value(mt: PVMatch, idx: int, target_game: PVGame, for_color: int, weights: Dictionary) -> float:
	var total := 0.0
	var target_mat := board_total_material(target_game.board)
	var low_mat := 1.0 / (1.0 + target_mat / 8.0)
	for ni in [idx - 1, idx + 1]:
		if ni < 0 or ni >= mt.games.size():
			continue
		var ng: PVGame = mt.games[ni]
		if ng.status != PVGame.ACTIVE:
			continue
		for sq in range(64, 128):
			var p := ng.board.cells[sq]
			if p == 0 or (p & PV.F_SP) == 0 or (p & PV.FROZEN_MASK) != 0:
				continue
			var t := p & 7
			var crosses := t == PV.ROOK or t == PV.BISHOP
			var queen_spatial := t == PV.QUEEN
			if not crosses and not queen_spatial:
				continue
			var c := (p >> 3) & 1
			var value := 0.0
			if crosses:
				var targets := mt.cross_targets(ng, sq)
				var reaches := false
				for tgt in targets:
					if tgt[0] == target_game:
						reaches = true
						break
				if reaches:
					var ready := 1.0 if ng.board.turn == c else 0.35
					value += 0.18 * ready * (0.5 + low_mat)
				elif not targets.is_empty():
					value += 0.03
			else:
				var ready_q := 1.0 if ng.board.turn == c else 0.35
				value += 0.05 * ready_q * (0.5 + low_mat)
			if c == for_color:
				total += value
			else:
				total -= value
	return total * float(weights.get("spatial", 0.12))


## Match evaluation from `for_color`'s perspective: average board heuristic, plus
## multiboard terms (whose turn is on which board, adjacent spatial pieces and their
## ability to cross into exploitable boards).
static func evaluate_match(mt: PVMatch, for_color: int, cfg: Dictionary) -> float:
	if mt.over:
		return _result_score(mt.winner, for_color)
	var weights: Dictionary = cfg.get("weights", default_weights()) if cfg is Dictionary else default_weights()
	var multiboard := bool(cfg.get("multiboard", true)) if cfg is Dictionary else true
	var n := maxi(1, mt.games.size())
	var total := 0.0
	var tempo := 0.0
	var adjacent := 0.0
	for i in mt.games.size():
		var g: PVGame = mt.games[i]
		if g.status == PVGame.DECIDED:
			total += _result_score(g.winner, for_color)
			continue
		if g.status == PVGame.DRAWN:
			continue
		total += evaluate_board(g.board, for_color, weights)
		if g.board.turn == for_color:
			tempo += 1.0
		else:
			tempo -= 1.0
		if multiboard:
			adjacent += _adjacency_value(mt, i, g, for_color, weights)
	var score := total / float(n)
	if multiboard:
		score += 0.05 * (tempo / float(n))
		score += adjacent / float(n)
	return score


# --------------------------------------------------------------- action generation
static func _capture_order(board: PVBoard, color: int, m: int) -> float:
	var to := PV.mv_to(m)
	var cap := board.cells[to]
	var order := 0.0
	if (PV.mv_flags(m) & PV.MF_EP) != 0:
		order += 11.0
	elif cap != 0 and ((cap >> 3) & 1) != color:
		order += 10.0 + piece_value(cap & 7)
	if PV.mv_promo(m) != 0:
		order += 4.0
	if (PV.mv_flags(m) & (PV.MF_CASTLE_K | PV.MF_CASTLE_Q)) != 0:
		order += 1.0
	return order


static func generate_actions(mt: PVMatch, color: int) -> Array:
	var out: Array = []
	if mt.over or not mt.split_pending.is_empty():
		return out
	for gi in mt.games.size():
		var g: PVGame = mt.games[gi]
		if g.status != PVGame.ACTIVE or g.board.turn != color:
			continue
		# Ordinary legal moves (promotion variants are already separate move ints).
		for m in g.board.legal_moves(color):
			out.append({
				"type": "move", "uid": g.uid, "move": m,
				"order": _capture_order(g.board, color, m),
			})
		# Time travel from Bishops/Queens with temporal power.
		for sq in range(64, 128):
			var p := g.board.cells[sq]
			if p == 0 or ((p >> 3) & 1) != color:
				continue
			var t := p & 7
			if t != PV.BISHOP and t != PV.QUEEN:
				continue
			if g.time_travel_block(sq) != "":
				continue
			for target in g.time_travel_targets(sq):
				out.append({
					"type": "time_travel", "uid": g.uid, "sq": sq,
					"target": int(target), "order": 3.0,
				})
		# Cross-board moves for spatially potent Rooks and Bishops in Y.
		for sq in range(64, 128):
			var p2 := g.board.cells[sq]
			if p2 == 0 or ((p2 >> 3) & 1) != color:
				continue
			var t2 := p2 & 7
			if t2 != PV.ROOK and t2 != PV.BISHOP:
				continue
			if mt.cross_block_reason(g, sq) != "":
				continue
			for tgt in mt.cross_targets(g, sq):
				var dg: PVGame = tgt[0]
				var dsq := int(tgt[1])
				var cap := dg.board.cells[dsq]
				var order := 5.0
				if cap != 0 and ((cap >> 3) & 1) != color:
					order += piece_value(cap & 7)
				out.append({
					"type": "cross", "uid": g.uid, "sq": sq,
					"dst_uid": dg.uid, "dst_sq": dsq, "order": order,
				})
		# Spatial splits as one macro-action (begin split + both Rook moves).
		for sq in range(64, 128):
			var p3 := g.board.cells[sq]
			if p3 == 0 or ((p3 >> 3) & 1) != color or (p3 & 7) != PV.ROOK:
				continue
			if mt.split_block_reason(g, sq) != "":
				continue
			var cands := mt.split_candidates(g, sq)
			if cands.is_empty():
				continue
			var split_order := 8.0
			for m1 in cands:
				for m2 in cands:
					out.append({
						"type": "split", "uid": g.uid, "sq": sq,
						"m1": int(m1), "m2": int(m2),
						"order": split_order + _capture_order(g.board, color, m1) * 0.25 + _capture_order(g.board, color, m2) * 0.25,
					})
	return out


static func action_key(a: Dictionary) -> String:
	var kind := String(a.get("type", ""))
	match kind:
		"move":
			return "m:%d:%d" % [int(a.get("uid", -1)), int(a.get("move", -1))]
		"time_travel":
			return "t:%d:%d:%d" % [int(a.get("uid", -1)), int(a.get("sq", -1)), int(a.get("target", -1))]
		"cross":
			return "c:%d:%d:%d:%d" % [int(a.get("uid", -1)), int(a.get("sq", -1)),
				int(a.get("dst_uid", -1)), int(a.get("dst_sq", -1))]
		"split":
			return "s:%d:%d:%d:%d" % [int(a.get("uid", -1)), int(a.get("sq", -1)),
				int(a.get("m1", -1)), int(a.get("m2", -1))]
	return kind + ":" + str(a)


static func _clean_action(a: Dictionary) -> Dictionary:
	var out := a.duplicate()
	out.erase("_ord")
	out.erase("order")
	return out


## Applies an action dictionary to a match (used by the game screen and by search).
static func apply_action(mt: PVMatch, action: Dictionary) -> bool:
	if mt.over or not mt.split_pending.is_empty():
		return false
	var kind := String(action.get("type", ""))
	match kind:
		"move":
			var g := mt.game_by_uid(int(action.get("uid", -1)))
			if g == null:
				return false
			return bool(mt.apply_move(g, int(action.get("move", -1)), 0.0).get("ok", false))
		"time_travel":
			var g2 := mt.game_by_uid(int(action.get("uid", -1)))
			if g2 == null:
				return false
			return bool(mt.apply_time_travel(g2, int(action.get("sq", -1)), int(action.get("target", -1)), 0.0).get("ok", false))
		"cross":
			var g3 := mt.game_by_uid(int(action.get("uid", -1)))
			var dg := mt.game_by_uid(int(action.get("dst_uid", -1)))
			if g3 == null or dg == null:
				return false
			return bool(mt.apply_cross(g3, int(action.get("sq", -1)), dg, int(action.get("dst_sq", -1)), 0.0).get("ok", false))
		"split":
			var g4 := mt.game_by_uid(int(action.get("uid", -1)))
			if g4 == null:
				return false
			return bool(mt.apply_split(g4, int(action.get("sq", -1)), int(action.get("m1", -1)), int(action.get("m2", -1)), 0.0).get("ok", false))
	return false


# ------------------------------------------------------------------------ search
static func _order_actions(actions: Array, preferred_key: String) -> void:
	for a in actions:
		var o := float((a as Dictionary).get("order", 0.0))
		if preferred_key != "" and action_key(a as Dictionary) == preferred_key:
			o += 100000.0
		(a as Dictionary)["_ord"] = o
	actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("_ord", 0.0)) > float(b.get("_ord", 0.0)))


static func _check_budget(ctx: SearchCtx) -> bool:
	if ctx.aborted:
		return false
	ctx.nodes += 1
	if ctx.nodes > ctx.max_nodes:
		ctx.aborted = true
		return false
	if (ctx.nodes & 31) == 0 and Time.get_ticks_msec() > ctx.deadline_ms:
		ctx.aborted = true
		return false
	return true


static func _snapshot(state: PVMatch) -> Dictionary:
	return state._capture_state()


static func _restore(state: PVMatch, snap: Dictionary, undo_len: int) -> void:
	state._restore_state(snap)
	if state.undo_stack.size() > undo_len:
		state.undo_stack.resize(undo_len)


static func _quiescence(state: PVMatch, alpha: float, beta: float, side: int, ctx: SearchCtx, qdepth: int) -> float:
	if not _check_budget(ctx):
		return 0.0
	if state.over:
		return _result_score(state.winner, ctx.for_color)
	if qdepth >= ctx.quiescence_depth:
		return evaluate_match(state, ctx.for_color, ctx.cfg)
	var actions := generate_actions(state, side)
	var tactics: Array = []
	for a in actions:
		var kind := String((a as Dictionary).get("type", ""))
		if kind == "move":
			var m := int((a as Dictionary).get("move", 0))
			if float((a as Dictionary).get("order", 0.0)) >= 10.0 or PV.mv_promo(m) != 0:
				tactics.append(a)
		elif kind == "cross" and float((a as Dictionary).get("order", 0.0)) > 5.01:
			tactics.append(a)
	if tactics.is_empty():
		return evaluate_match(state, ctx.for_color, ctx.cfg)
	_order_actions(tactics, "")
	var other := 1 - side
	if side == ctx.for_color:
		var best := -INF
		for a in tactics:
			var snap := _snapshot(state)
			var ul := state.undo_stack.size()
			var ok := apply_action(state, a)
			var val := -INF
			if ok:
				val = _quiescence(state, alpha, beta, other, ctx, qdepth + 1)
			_restore(state, snap, ul)
			if ctx.aborted:
				return 0.0
			if ok and val > best:
				best = val
			alpha = maxf(alpha, best)
			if alpha >= beta:
				break
		return best
	var worst := INF
	for a in tactics:
		var snap2 := _snapshot(state)
		var ul2 := state.undo_stack.size()
		var ok2 := apply_action(state, a)
		var val2 := INF
		if ok2:
			val2 = _quiescence(state, alpha, beta, other, ctx, qdepth + 1)
		_restore(state, snap2, ul2)
		if ctx.aborted:
			return 0.0
		if ok2 and val2 < worst:
			worst = val2
		beta = minf(beta, worst)
		if alpha >= beta:
			break
	return worst


static func _search(state: PVMatch, depth: int, alpha: float, beta: float, side: int, ctx: SearchCtx, qdepth: int) -> float:
	if not _check_budget(ctx):
		return 0.0
	if state.over:
		return _result_score(state.winner, ctx.for_color)
	if depth <= 0:
		if ctx.quiescence and qdepth < ctx.quiescence_depth:
			return _quiescence(state, alpha, beta, side, ctx, qdepth)
		return evaluate_match(state, ctx.for_color, ctx.cfg)
	var actions := generate_actions(state, side)
	if actions.is_empty():
		var other := 1 - side
		var other_actions := generate_actions(state, other)
		if other_actions.is_empty():
			return evaluate_match(state, ctx.for_color, ctx.cfg)
		# That side has no turn on any board; let the other side act without spending depth.
		return _search(state, depth, alpha, beta, other, ctx, qdepth)
	_order_actions(actions, "")
	var opp := 1 - side
	if side == ctx.for_color:
		var best := -INF
		for a in actions:
			var snap := _snapshot(state)
			var ul := state.undo_stack.size()
			var ok := apply_action(state, a)
			var val := -INF
			if ok:
				val = _search(state, depth - 1, alpha, beta, opp, ctx, qdepth)
			_restore(state, snap, ul)
			if ctx.aborted:
				return 0.0
			if ok and val > best:
				best = val
			alpha = maxf(alpha, best)
			if alpha >= beta:
				break
		return best
	var worst := INF
	for a in actions:
		var snap2 := _snapshot(state)
		var ul2 := state.undo_stack.size()
		var ok2 := apply_action(state, a)
		var val2 := INF
		if ok2:
			val2 = _search(state, depth - 1, alpha, beta, opp, ctx, qdepth)
		_restore(state, snap2, ul2)
		if ctx.aborted:
			return 0.0
		if ok2 and val2 < worst:
			worst = val2
		beta = minf(beta, worst)
		if alpha >= beta:
			break
	return worst


## Picks the bot's next action for `for_color` in `mt` without mutating `mt`.
## `seed_value >= 0` makes tie-breaking / randomness reproducible.
static func choose_action(mt: PVMatch, cfg: Dictionary, for_color: int, seed_value := -1) -> Dictionary:
	if mt.over or (for_color != PV.WHITE and for_color != PV.BLACK):
		return {}
	var config := sanitize_config(cfg)
	var state := mt.clone_for_search()
	var ctx := SearchCtx.new()
	ctx.for_color = for_color
	ctx.cfg = config
	ctx.weights = config.get("weights", default_weights())
	ctx.multiboard = bool(config.get("multiboard", true))
	ctx.quiescence = bool(config.get("quiescence", false))
	ctx.quiescence_depth = maxi(0, int(config.get("quiescence_depth", 1)))
	ctx.max_nodes = maxi(200, int(config.get("max_nodes", 5000)))
	ctx.deadline_ms = Time.get_ticks_msec() + maxi(50, int(config.get("time_ms", 300)))
	ctx.rng = RandomNumberGenerator.new()
	if seed_value >= 0:
		ctx.rng.seed = seed_value
	else:
		ctx.rng.randomize()
	var root_actions := generate_actions(state, for_color)
	if root_actions.is_empty():
		return {}
	# Seed-based shuffle so equal-priority root actions break ties reproducibly.
	for i in range(root_actions.size() - 1, 0, -1):
		var j := ctx.rng.randi_range(0, i)
		var tmp = root_actions[i]
		root_actions[i] = root_actions[j]
		root_actions[j] = tmp
	_order_actions(root_actions, "")
	var randomness := float(config.get("randomness", 0.0))
	var max_depth := maxi(1, int(config.get("max_depth", 2)))
	var best_action: Dictionary = {}
	var best_score := -INF
	var prev_best_key := ""
	var iteration := 1
	while iteration <= max_depth:
		if Time.get_ticks_msec() > ctx.deadline_ms or ctx.nodes > ctx.max_nodes:
			break
		var alpha := -INF
		var beta := INF
		var iter_best: Dictionary = {}
		var iter_score := -INF
		var iter_best_keys: Array = []
		var aborted_here := false
		for a in root_actions:
			if ctx.aborted:
				aborted_here = true
				break
			var snap := _snapshot(state)
			var ul := state.undo_stack.size()
			var ok := apply_action(state, a)
			var score := -INF
			if ok:
				score = _search(state, iteration - 1, alpha, beta, 1 - for_color, ctx, 0)
			_restore(state, snap, ul)
			if ctx.aborted:
				aborted_here = true
				break
			if not ok:
				continue
			if score > iter_score + 1e-7:
				iter_score = score
				iter_best = a
				iter_best_keys = [action_key(a)]
				alpha = maxf(alpha, iter_score)
			elif absf(score - iter_score) <= 1e-7 and iter_best_keys.has(action_key(a)) == false and score >= alpha - 1e-6:
				# With narrowing windows ties can fail low; keep equal values that are exact enough.
				if score >= iter_score - 1e-7:
					iter_best_keys.append(action_key(a))
		if aborted_here:
			break
		if not iter_best.is_empty():
			# Randomly pick among root actions tied with the best exact value (if any).
			var tied: Array = []
			if randomness > 0.0 and iter_best_keys.size() > 1:
				for cand in root_actions:
					if iter_best_keys.has(action_key(cand)):
						tied.append(cand)
			if tied.size() > 1:
				iter_best = tied[ctx.rng.randi_range(0, tied.size() - 1)]
			best_action = iter_best
			best_score = iter_score
			prev_best_key = action_key(iter_best)
			# Keep the best action first on the next iteration.
			for i in range(root_actions.size()):
				if action_key(root_actions[i]) == prev_best_key:
					if i > 0:
						var moved = root_actions[i]
						root_actions.remove_at(i)
						root_actions.insert(0, moved)
					break
			if absf(best_score) >= 500.0:
				break
		if ctx.aborted:
			break
		iteration += 1
	if best_action.is_empty():
		best_action = root_actions[0]
	return _clean_action(best_action)
