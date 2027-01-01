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

const MAX_DEPTH := 8
const MAX_TIME_MS := 15000
const MAX_NODES := 2000000
const MAX_PREDICTED_MS := 15000
const SEARCH_TIME_MS := 6000
const DEFAULT_CENTER_WEIGHT := 0.35
const DEFAULT_KING_SAFETY_WEIGHT := 0.15
const DEFAULT_EVAL_SCALE := 1.0
const CANDIDATE_THRESHOLD := 0.95
const EVAL_LIMIT := 100.0
const PIECE_VALUES := [0.0, 1.0, 4.0, 3.5, 6.0, 9.0, 0.0]
const WEIGHT_KEYS := ["material", "center", "king_safety", "mobility"]
const EVAL_PARAM_DEFS := [
	{"key": "piece_pawn", "default": 1.0, "min": 0.0, "max": 50.0, "label": "STOCKVISH_PIECE_PAWN"},
	{"key": "piece_knight", "default": 4.0, "min": 0.0, "max": 50.0, "label": "STOCKVISH_PIECE_KNIGHT"},
	{"key": "piece_bishop", "default": 3.5, "min": 0.0, "max": 50.0, "label": "STOCKVISH_PIECE_BISHOP"},
	{"key": "piece_rook", "default": 6.0, "min": 0.0, "max": 50.0, "label": "STOCKVISH_PIECE_ROOK"},
	{"key": "piece_queen", "default": 9.0, "min": 0.0, "max": 50.0, "label": "STOCKVISH_PIECE_QUEEN"},
	{"key": "temporal_multiplier", "default": 1.5, "min": 0.0, "max": 10.0, "label": "STOCKVISH_TEMPORAL_MULT"},
	{"key": "spatial_multiplier", "default": 1.5, "min": 0.0, "max": 10.0, "label": "STOCKVISH_SPATIAL_MULT"},
	{"key": "pocket_factor", "default": 0.1, "min": 0.0, "max": 1.0, "label": "STOCKVISH_POCKET_FACTOR"},
	{"key": "center_attack_factor", "default": 0.9, "min": 0.0, "max": 2.0, "label": "STOCKVISH_CENTER_ATTACK_FACTOR"},
	{"key": "center_decay", "default": 0.6, "min": 0.0, "max": 1.0, "label": "STOCKVISH_CENTER_DECAY"},
	{"key": "center_min_factor", "default": 0.4, "min": 0.0, "max": 1.0, "label": "STOCKVISH_CENTER_MIN_FACTOR"},
	{"key": "center_horizon", "default": 50.0, "min": 1.0, "max": 200.0, "step": 1.0, "label": "STOCKVISH_CENTER_HORIZON"},
	{"key": "center_castle_weight", "default": 0.4, "min": 0.0, "max": 1.0, "label": "STOCKVISH_CENTER_CASTLE_WEIGHT"},
	{"key": "eval_scale", "default": 1.0, "min": 0.0, "max": 20.0, "label": "STOCKVISH_EVAL_SCALE"},
]
const DIFFICULTY_IDS := ["easy", "normal", "hard", "expert"]

static var _center_squares_cache := PackedInt32Array()
static var _move_tables_built := false
static var _ray_table: Array = []
static var _rook_plane_table: Array = []
static var _bishop_plane_table: Array = []
static var _king_step_table: Array = []
static var _knight_step_table: Array = []


class SearchCtx extends RefCounted:
	var for_color := 0
	var cfg: Dictionary
	var weights: Dictionary
	var eval_params: Dictionary
	var multiboard := true
	var quiescence := true
	var quiescence_depth := 1
	var check_extension := 2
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
		"king_safety": DEFAULT_KING_SAFETY_WEIGHT,
		"mobility": 0.12,
	}


static func easy_weights() -> Dictionary:
	# Simpler formula for the easiest presets: mostly material, a little center / check
	# safety and mobility, with no multiboard awareness.
	return {
		"material": 1.0,
		"center": 0.15,
		"king_safety": 0.08,
		"mobility": 0.05,
	}


static func default_eval_params() -> Dictionary:
	var out := {}
	for d in EVAL_PARAM_DEFS:
		out[String(d["key"])] = float(d["default"])
	return out


static func _eval_param_def(key: String) -> Dictionary:
	for d in EVAL_PARAM_DEFS:
		if String(d["key"]) == key:
			return d
	return {}


static func base_difficulties() -> Array:
	return [
		{
			"id": "easy", "title_key": "BOT_DIFF_EASY", "name": "Easy",
			"max_depth": 2, "time_ms": 350, "max_nodes": 5000,
			"quiescence": true, "quiescence_depth": 2, "check_extension": 2, "randomness": 0.35,
			"multiboard": false, "weights": easy_weights(), "eval_params": default_eval_params(),
		},
		{
			"id": "normal", "title_key": "BOT_DIFF_NORMAL", "name": "Normal",
			"max_depth": 3, "time_ms": 900, "max_nodes": 30000,
			"quiescence": true, "quiescence_depth": 2, "check_extension": 2, "randomness": 0.15,
			"multiboard": true, "weights": default_weights(), "eval_params": default_eval_params(),
		},
		{
			"id": "hard", "title_key": "BOT_DIFF_HARD", "name": "Hard",
			"max_depth": 4, "time_ms": 2500, "max_nodes": 120000,
			"quiescence": true, "quiescence_depth": 2, "check_extension": 2, "randomness": 0.05,
			"multiboard": true, "weights": default_weights(), "eval_params": default_eval_params(),
		},
		{
			"id": "expert", "title_key": "BOT_DIFF_EXPERT", "name": "Expert",
			"max_depth": MAX_DEPTH, "time_ms": SEARCH_TIME_MS, "max_nodes": 400000,
			"quiescence": true, "quiescence_depth": 3, "check_extension": 2, "randomness": 0.0,
			"multiboard": true, "weights": default_weights(), "eval_params": default_eval_params(),
		},
	]


static func estimate_compute_ms(cfg: Dictionary) -> int:
	var depth := int(cfg.get("max_depth", 2))
	var time_ms := float(cfg.get("time_ms", 300.0))
	var q := bool(cfg.get("quiescence", false))
	var ce := int(cfg.get("check_extension", 2))
	var est := time_ms * (1.0 + 0.08 * float(maxi(0, depth - 1)) + (0.2 if q else 0.0)
		+ 0.03 * float(maxi(0, ce - 1)))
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
	if tm < 50.0 or tm > float(MAX_TIME_MS) or floorf(tm) != tm:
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
	var ev: Variant = cfg.get("eval_params", null)
	if ev != null:
		if not (ev is Dictionary):
			return {"ok": false, "error_key": "DEV_DIFF_ERR_PARAM", "predicted_ms": predicted}
		for d in EVAL_PARAM_DEFS:
			var key := String(d["key"])
			if (ev as Dictionary).has(key):
				if not _is_num((ev as Dictionary)[key]):
					return {"ok": false, "error_key": "DEV_DIFF_ERR_PARAM", "predicted_ms": predicted}
				var val := float((ev as Dictionary)[key])
				if val < float(d["min"]) or val > float(d["max"]):
					return {"ok": false, "error_key": "DEV_DIFF_ERR_PARAM", "predicted_ms": predicted}
	var cev: Variant = cfg.get("check_extension", 2)
	if not _is_num(cev):
		return {"ok": false, "error_key": "DEV_DIFF_ERR_CHECK", "predicted_ms": predicted}
	var ce_f := float(cev)
	if ce_f < 0.0 or ce_f > 4.0 or floorf(ce_f) != ce_f:
		return {"ok": false, "error_key": "DEV_DIFF_ERR_CHECK", "predicted_ms": predicted}
	if bool(cfg.get("quiescence", false)):
		var qdv: Variant = cfg.get("quiescence_depth", 1)
		if not _is_num(qdv):
			return {"ok": false, "error_key": "DEV_DIFF_ERR_QDEPTH", "predicted_ms": predicted}
		var qdf := float(qdv)
		if qdf < 0.0 or qdf > 3.0 or floorf(qdf) != qdf:
			return {"ok": false, "error_key": "DEV_DIFF_ERR_QDEPTH", "predicted_ms": predicted}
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


static func _normalize_eval_params(raw: Variant) -> Dictionary:
	var out := default_eval_params()
	if raw is Dictionary:
		for d in EVAL_PARAM_DEFS:
			var key := String(d["key"])
			if (raw as Dictionary).has(key) and _is_num((raw as Dictionary)[key]):
				out[key] = clampf(float((raw as Dictionary)[key]), float(d["min"]), float(d["max"]))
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
		"check_extension": clampi(int(raw.get("check_extension", 2)), 0, 4),
		"randomness": clampf(float(raw.get("randomness", 0.0)), 0.0, 1.0),
		"multiboard": bool(raw.get("multiboard", true)),
		"weights": _normalize_weights(raw.get("weights", {})),
		"eval_params": _normalize_eval_params(raw.get("eval_params", {})),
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


static func _resolved_params(raw: Variant) -> Dictionary:
	var out := default_eval_params()
	if raw is Dictionary:
		for d in EVAL_PARAM_DEFS:
			var key := String(d["key"])
			if (raw as Dictionary).has(key) and _is_num((raw as Dictionary)[key]):
				out[key] = clampf(float((raw as Dictionary)[key]), float(d["min"]), float(d["max"]))
	return out


static func _split_eval_args(weights: Variant, eval_params: Variant) -> Dictionary:
	# Accept either a weights dictionary plus explicit eval params, or a full difficulty
	# config as the third argument (convenient for developer tools and tests).
	var raw_weights: Variant = weights
	var raw_params: Variant = eval_params
	if weights is Dictionary and ((weights as Dictionary).has("weights") or (weights as Dictionary).has("eval_params")):
		var cfg: Dictionary = weights
		raw_weights = cfg.get("weights", default_weights())
		if eval_params == null or (eval_params is Dictionary and (eval_params as Dictionary).is_empty()):
			raw_params = cfg.get("eval_params", null)
	return {"weights": _normalize_weights(raw_weights), "params": _resolved_params(raw_params)}


static func _center_squares() -> PackedInt32Array:
	if _center_squares_cache.is_empty():
		var out := PackedInt32Array()
		for r in range(3, 5):
			for f in range(3, 5):
				out.append(64 + r * 8 + f)
		_center_squares_cache = out
	return _center_squares_cache


## Effective value of a piece after temporal/spatial multipliers and the enemy-pocket
## factor. Knights keep their full value in an enemy pocket; everything else drops to
## `pocket_factor` there.
static func effective_piece_value(piece: int, sq: int, eval_params: Variant = null) -> float:
	var t := piece & 7
	if t <= 0 or t >= PV.KING:
		return 0.0
	var params := _resolved_params(eval_params)
	var c := (piece >> 3) & 1
	var value := float(params.get("piece_pawn", 1.0))
	match t:
		PV.KNIGHT:
			value = float(params.get("piece_knight", 4.0))
		PV.BISHOP:
			value = float(params.get("piece_bishop", 3.5))
		PV.ROOK:
			value = float(params.get("piece_rook", 6.0))
		PV.QUEEN:
			value = float(params.get("piece_queen", 9.0))
	if (t == PV.BISHOP or t == PV.QUEEN) and (piece & PV.F_TT) != 0:
		value *= float(params.get("temporal_multiplier", 1.5))
	if (t == PV.ROOK or t == PV.QUEEN) and (piece & PV.F_SP) != 0:
		value *= float(params.get("spatial_multiplier", 1.5))
	if t != PV.KNIGHT and (sq >> 6) == PV.enemy_pocket(c):
		value *= float(params.get("pocket_factor", 0.1))
	return value


static func board_material(board: PVBoard, color: int, eval_params: Variant = null, viewer := -1) -> float:
	var total := 0.0
	var want := color << 3
	var params := _resolved_params(eval_params)
	var vis: PackedByteArray = board.visible_mask(viewer) if (board.fog and viewer >= 0 and viewer < 2 and viewer != color) else PackedByteArray()
	for i in PV.SQUARES:
		var p := board.cells[i]
		if p == 0 or (p & 8) != want:
			continue
		if not vis.is_empty() and vis[i] == 0:
			continue
		total += effective_piece_value(p, i, params)
	return total


static func board_total_material(board: PVBoard, eval_params: Variant = null) -> float:
	var params := _resolved_params(eval_params)
	return board_material(board, PV.WHITE, params) + board_material(board, PV.BLACK, params)


static func _castled_count(board: PVBoard) -> int:
	var n := 0
	for c in 2:
		var ks := board.king_square(c)
		if ks < 0 or ((ks >> 3) & 7) != 7 * c:
			continue
		var f := ks & 7
		if (f == 2 or f == 6) and (board.cells[ks] & PV.F_MOVED) != 0:
			n += 1
	return n


## 1.0 in the opening, decaying with move count and castling toward center_min_factor.
static func _center_phase(board: PVBoard, eval_params: Variant = null) -> float:
	var params := _resolved_params(eval_params)
	var horizon := maxf(1.0, float(params.get("center_horizon", 50.0)))
	var castle_weight := float(params.get("center_castle_weight", 0.4))
	var moves := clampf(float(maxi(0, board.fullmove - 1)) / horizon, 0.0, 1.0)
	var castled := float(_castled_count(board)) / 2.0
	var progress := clampf(moves + castle_weight * castled, 0.0, 1.0)
	var decay := clampf(float(params.get("center_decay", 0.6)), 0.01, 1.0)
	var k := clampf(progress / decay, 0.0, 1.0)
	return lerpf(1.0, float(params.get("center_min_factor", 0.4)), k)


## Center control uses the four neutral-plane centre squares. A piece standing on one
## counts its full effective value; a piece on any dimension that attacks a centre
## square counts `center_attack_factor` (default 0.9) times its value once.
static func _center_control_values(board: PVBoard, vis: PackedByteArray, params: Dictionary) -> Array:
	var centers := _center_squares()
	var occ := [0.0, 0.0]
	for csq in centers:
		var p := board.cells[csq]
		if p == 0 or (p & 7) == PV.KING:
			continue
		var c := (p >> 3) & 1
		if not vis.is_empty() and vis[csq] == 0:
			continue
		occ[c] += effective_piece_value(p, csq, params)
	var atk := [0.0, 0.0]
	var attack_factor := float(params.get("center_attack_factor", 0.9))
	for i in PV.SQUARES:
		var p2 := board.cells[i]
		if p2 == 0 or (p2 & 7) == PV.KING:
			continue
		if not vis.is_empty() and vis[i] == 0:
			continue
		# Occupants already count at full value; do not double-count them as attackers.
		if centers.has(i):
			continue
		var hits := false
		for csq2 in centers:
			if board.piece_hits(i, csq2):
				hits = true
				break
		if hits:
			var c2 := (p2 >> 3) & 1
			atk[c2] += attack_factor * effective_piece_value(p2, i, params)
	return [occ[0] + atk[0], occ[1] + atk[1]]


static func _king_safety(board: PVBoard, _color: int) -> float:
	# King safety is deliberately only a small in-check penalty. No home-rank,
	# adjacent-piece or pawn-shield terms: the king may join endgames freely.
	return -1.0 if board.is_check(_color) else 0.0


static func _board_terminal(board: PVBoard, for_color: int) -> Variant:
	var wk := board.king_square(PV.WHITE)
	var bk := board.king_square(PV.BLACK)
	if wk < 0 or bk < 0:
		if wk < 0 and bk < 0:
			return 0.0
		var w := PV.BLACK if wk < 0 else PV.WHITE
		return 100.0 if w == for_color else -100.0
	var side := board.turn
	if not board.has_legal_move(side):
		if board.is_check(side):
			return 100.0 if (1 - side) == for_color else -100.0
		return 0.0
	return null


static func _board_score_internal(board: PVBoard, for_color: int, weights: Dictionary, params: Dictionary, check_terminal: bool) -> float:
	if for_color != PV.WHITE and for_color != PV.BLACK:
		return 0.0
	if check_terminal:
		var term: Variant = _board_terminal(board, for_color)
		if term != null:
			return clampf(float(term), -EVAL_LIMIT, EVAL_LIMIT)
	var opp := 1 - for_color
	var vis: PackedByteArray = board.visible_mask(for_color) if board.fog else PackedByteArray()
	var mat := [0.0, 0.0]
	var cells := board.cells
	for i in PV.SQUARES:
		var p := cells[i]
		if p == 0:
			continue
		var c := (p >> 3) & 1
		var t := p & 7
		if t == PV.KING:
			continue
		# With fog on, a side evaluates only the enemy pieces it can actually see
		# (including enemy-pocket intel). Own pieces are always known.
		if c == opp and not vis.is_empty() and vis[i] == 0:
			continue
		mat[c] += effective_piece_value(p, i, params)
	if float(mat[0]) == 0.0 and float(mat[1]) == 0.0:
		# Bare kings are a dead draw (e.g. K vs K): no positional term may break the
		# equality of a dead position.
		return 0.0
	var scale := float(params.get("eval_scale", DEFAULT_EVAL_SCALE))
	var material_weight := float(weights.get("material", 1.0))
	var material_term := material_weight * scale * (float(mat[for_color]) - float(mat[opp]))

	var center := _center_control_values(board, vis, params)
	var total_mat := maxf(1.0, float(mat[0]) + float(mat[1]))
	var center_diff := clampf((float(center[for_color]) - float(center[opp])) / total_mat, -1.0, 1.0)
	var center_term := float(weights.get("center", DEFAULT_CENTER_WEIGHT)) * scale * center_diff * _center_phase(board, params)

	var ks_diff := _king_safety(board, for_color) - _king_safety(board, opp)
	var king_term := float(weights.get("king_safety", DEFAULT_KING_SAFETY_WEIGHT)) * scale * ks_diff

	var mob_pair := _mobility_pair(board, vis if not vis.is_empty() else null)
	var mob_diff := _normalized_diff(float(mob_pair[for_color]), float(mob_pair[opp]))
	var mobility_term := float(weights.get("mobility", 0.12)) * scale * mob_diff

	return clampf(material_term + center_term + king_term + mobility_term, -EVAL_LIMIT, EVAL_LIMIT)


## Board evaluation from `for_color`'s point of view. Material is in pawn-based units
## (default eval_scale 1.0) and the result is clamped to [-100, +100]. Checkmate is
## exactly +100 / -100; stalemate and dead equal positions are 0.
## The third argument may be a weights dictionary (with optional eval_params fourth) or
## a full difficulty config.
static func evaluate_board(board: PVBoard, for_color: int, weights: Dictionary, eval_params: Variant = null) -> float:
	var resolved := _split_eval_args(weights, eval_params)
	return _board_score_internal(board, for_color, resolved["weights"], resolved["params"], true)


static func _result_score(winner: int, for_color: int) -> float:
	if winner == -1:
		return 0.0
	return EVAL_LIMIT if winner == for_color else -EVAL_LIMIT


static func _pawn_move_count(c: int, dst: int) -> int:
	if (dst >> 6) == 1 and ((dst >> 3) & 7) == 7 - 7 * c:
		return PVBoard.PROMO_BY_FILE[dst & 7].size()
	return 1


static func _build_move_tables() -> void:
	if _move_tables_built:
		return
	_move_tables_built = true
	_ray_table.resize(PV.SQUARES * 8)
	for sq in PV.SQUARES:
		var d := sq >> 6
		var f := sq & 7
		var r := (sq >> 3) & 7
		for k in 8:
			var list := PackedInt32Array()
			var stepf: int = PVBoard.DX[k]
			var stepr: int = PVBoard.DY[k]
			var nf := f + stepf
			var nr := r + stepr
			while nf >= 0 and nf < 8 and nr >= 0 and nr < 8:
				list.append((d << 6) | (nr << 3) | nf)
				nf += stepf
				nr += stepr
			_ray_table[sq * 8 + k] = list
	_king_step_table.resize(PV.SQUARES)
	_knight_step_table.resize(PV.SQUARES)
	var kt := PV.knight_targets()
	for sq in PV.SQUARES:
		var kd := PackedInt32Array()
		if (sq >> 6) == 1:
			var kf := sq & 7
			var kr := (sq >> 3) & 7
			for dr in range(-1, 2):
				for df in range(-1, 2):
					if df == 0 and dr == 0:
						continue
					var nf2 := kf + df
					var nr2 := kr + dr
					if nf2 >= 0 and nf2 <= 7 and nr2 >= 0 and nr2 <= 7:
						kd.append(64 + nr2 * 8 + nf2)
		_king_step_table[sq] = kd
		_knight_step_table[sq] = kt[sq]
	_rook_plane_table.resize(2 * PV.SQUARES)
	_bishop_plane_table.resize(2 * PV.SQUARES)
	for c in 2:
		for sq in PV.SQUARES:
			var rd := PackedInt32Array()
			var bd := PackedInt32Array()
			var d2 := sq >> 6
			var f2 := sq & 7
			var r2 := (sq >> 3) & 7
			var own := c * 2
			var t1 := -1
			var t2 := -1
			if d2 == 1:
				t1 = own
				t2 = 2 - own
			elif d2 == own:
				t1 = 1
			for td in [t1, t2]:
				if td < 0:
					continue
				rd.append((td << 6) | (r2 << 3) | f2)
				for k2 in 4:
					var nf3: int = f2 + PVBoard.DX[k2]
					var nr3: int = r2 + PVBoard.DY[k2]
					if nf3 >= 0 and nf3 <= 7 and nr3 >= 0 and nr3 <= 7:
						bd.append((td << 6) | (nr3 << 3) | nf3)
			_rook_plane_table[c * PV.SQUARES + sq] = rd
			_bishop_plane_table[c * PV.SQUARES + sq] = bd


## Fast pseudo-move counts for both colours, matching PVBoard.gen_moves exactly.
## When a fog visibility mask is supplied, only pieces known to that viewer contribute
## mobility, preserving the informational asymmetry of fog-of-war evaluation.
static func _mobility_pair(board: PVBoard, vis: Variant = null) -> Array:
	if not _move_tables_built:
		_build_move_tables()
	var cells := board.cells
	var fog_vis: PackedByteArray = PackedByteArray()
	if vis is PackedByteArray and (vis as PackedByteArray).size() == PV.SQUARES:
		fog_vis = vis
	if board.fog:
		var tmp := PackedInt32Array()
		var slow := [0, 0]
		for i in PV.SQUARES:
			var pf := cells[i]
			if pf == 0 or (pf & PV.FROZEN_MASK) != 0:
				continue
			if not fog_vis.is_empty() and fog_vis[i] == 0:
				continue
			tmp.clear()
			board.gen_moves(i, tmp)
			slow[(pf >> 3) & 1] += tmp.size()
		return slow
	var totals := [0, 0]
	for i in PV.SQUARES:
		var p := cells[i]
		if p == 0 or (p & PV.FROZEN_MASK) != 0:
			continue
		var c := (p >> 3) & 1
		var t := p & 7
		var total := 0
		if t == PV.KNIGHT:
			for dst in _knight_step_table[i]:
				var occ := cells[dst]
				if occ == 0 or ((occ >> 3) & 1) != c:
					total += 1
		elif t == PV.KING:
			for dst in _king_step_table[i]:
				var occ2 := cells[dst]
				if occ2 == 0 or ((occ2 >> 3) & 1) != c:
					total += 1
			var home := 7 * c
			if (p & PV.F_MOVED) == 0 and (i & 7) == 4 and ((i >> 3) & 7) == home:
				var base := 64 + home * 8
				var rook_tag := PV.ROOK | (c << 3)
				var rr := cells[base + 7]
				if (rr & 15) == rook_tag and (rr & PV.F_MOVED) == 0 and cells[base + 5] == 0 and cells[base + 6] == 0:
					total += 1
				var qr := cells[base]
				if (qr & 15) == rook_tag and (qr & PV.F_MOVED) == 0 and cells[base + 1] == 0 and cells[base + 2] == 0 and cells[base + 3] == 0:
					total += 1
		elif t == PV.PAWN:
			var d := i >> 6
			var f := i & 7
			var r := (i >> 3) & 7
			var pocket := c * 2
			var enemy := 2 - pocket
			var dir := 1 - 2 * c
			var start := 1 + 5 * c
			var unmoved := (p & PV.F_MOVED) == 0
			var nr1 := r + dir
			var nr1_ok := nr1 >= 0 and nr1 < 8
			if d == enemy:
				if nr1_ok:
					if cells[(d << 6) | (nr1 << 3) | f] == 0:
						total += _pawn_move_count(c, (d << 6) | (nr1 << 3) | f)
					for df2 in PVBoard.DF2:
						var nf2: int = f + df2
						if nf2 < 0 or nf2 >= 8:
							continue
						var diag := (d << 6) | (nr1 << 3) | nf2
						var occ3 := cells[diag]
						if occ3 != 0 and ((occ3 >> 3) & 1) != c:
							total += _pawn_move_count(c, diag)
			else:
				if nr1_ok:
					var one := (d << 6) | (nr1 << 3) | f
					if cells[one] == 0:
						total += _pawn_move_count(c, one)
						var nr2 := r + 2 * dir
						if unmoved and r == start and nr2 >= 0 and nr2 < 8:
							var two := (d << 6) | (nr2 << 3) | f
							if cells[two] == 0:
								total += _pawn_move_count(c, two)
					for df3 in PVBoard.DF2:
						var nf3: int = f + df3
						if nf3 < 0 or nf3 >= 8:
							continue
						var diag2 := (d << 6) | (nr1 << 3) | nf3
						var occ4 := cells[diag2]
						if occ4 != 0:
							if ((occ4 >> 3) & 1) != c:
								total += _pawn_move_count(c, diag2)
						elif board.ep == diag2:
							total += 1
					if d == 1:
						var cp1 := (pocket << 6) | (nr1 << 3) | f
						var oc1 := cells[cp1]
						if oc1 != 0 and ((oc1 >> 3) & 1) != c:
							total += _pawn_move_count(c, cp1)
						var cp2 := (enemy << 6) | (nr1 << 3) | f
						var oc2 := cells[cp2]
						if oc2 != 0 and ((oc2 >> 3) & 1) != c:
							total += _pawn_move_count(c, cp2)
					else:
						var cy := (1 << 6) | (nr1 << 3) | f
						var ocy := cells[cy]
						if ocy != 0 and ((ocy >> 3) & 1) != c:
							total += _pawn_move_count(c, cy)
				if d == 1:
					for td in [pocket, enemy]:
						var s1: int = (td << 6) | (r << 3) | f
						if cells[s1] == 0:
							total += 1
							if unmoved and r == start and nr1_ok:
								var s2: int = (td << 6) | (nr1 << 3) | f
								if cells[s2] == 0:
									total += 1
				elif d == pocket:
					var ys := (1 << 6) | (r << 3) | f
					if cells[ys] == 0:
						total += _pawn_move_count(c, ys)
						if unmoved and r == start and nr1_ok:
							var ys2 := (1 << 6) | (nr1 << 3) | f
							if cells[ys2] == 0:
								total += _pawn_move_count(c, ys2)
		else:
			if t == PV.ROOK or t == PV.QUEEN:
				for k in range(0, 4):
					for dst in _ray_table[i * 8 + k]:
						var occ5 := cells[dst]
						if occ5 == 0:
							total += 1
						else:
							if ((occ5 >> 3) & 1) != c:
								total += 1
							break
			if t == PV.BISHOP or t == PV.QUEEN:
				for k in range(4, 8):
					for dst in _ray_table[i * 8 + k]:
						var occ6 := cells[dst]
						if occ6 == 0:
							total += 1
						else:
							if ((occ6 >> 3) & 1) != c:
								total += 1
							break
			if t == PV.ROOK or t == PV.QUEEN:
				for dst in _rook_plane_table[c * PV.SQUARES + i]:
					var socc := cells[dst]
					if socc == 0 or ((socc >> 3) & 1) != c:
						total += 1
			if t == PV.BISHOP or t == PV.QUEEN:
				for dst in _bishop_plane_table[c * PV.SQUARES + i]:
					var socc2 := cells[dst]
					if socc2 == 0 or ((socc2 >> 3) & 1) != c:
						total += 1
		totals[c] += total
	return totals


## Fast pseudo-move count with the same semantics as PVBoard.gen_moves.
static func _pseudo_mobility(board: PVBoard, color: int) -> int:
	if color != PV.WHITE and color != PV.BLACK:
		return 0
	return int(_mobility_pair(board)[color])


static func _normalized_diff(a: float, b: float) -> float:
	return clampf((a - b) / maxf(1.0, a + b), -1.0, 1.0)


## Search-facing board score. It uses the same evaluator as the public API (no hidden
## material guard) and only skips the terminal legal-move scan because search nodes
## already inspect PVMatch.over before recursing or evaluating.
static func _evaluate_board_search(board: PVBoard, for_color: int, weights: Dictionary, eval_params: Variant = null) -> float:
	var resolved := _split_eval_args(weights, eval_params)
	return _board_score_internal(board, for_color, resolved["weights"], resolved["params"], false)


static func _evaluate_match_internal(mt: PVMatch, for_color: int, cfg: Dictionary, check_terminal: bool) -> float:
	if mt.over:
		return _result_score(mt.winner, for_color)
	var resolved := _split_eval_args(cfg, null)
	var weights: Dictionary = resolved["weights"]
	var params: Dictionary = resolved["params"]
	var multiboard := bool(cfg.get("multiboard", true))
	var n := maxi(1, mt.games.size())
	var total := 0.0
	var tempo := 0.0
	var adjacent := 0.0
	var scale := float(params.get("eval_scale", DEFAULT_EVAL_SCALE))
	for i in mt.games.size():
		var g: PVGame = mt.games[i]
		if g.status == PVGame.DECIDED:
			total += _result_score(g.winner, for_color)
			continue
		if g.status == PVGame.DRAWN:
			continue
		total += _board_score_internal(g.board, for_color, weights, params, check_terminal)
		if g.board.turn == for_color:
			tempo += 1.0
		else:
			tempo -= 1.0
		if multiboard:
			adjacent += _adjacency_value(mt, i, g, for_color, weights, params)
	var score := total / float(n)
	if multiboard:
		score += 0.005 * scale * (tempo / float(n))
		score += adjacent / float(n)
	return clampf(score, -EVAL_LIMIT, EVAL_LIMIT)


## Search evaluation used at leaves: terminal states are already detected by PVMatch,
## so the board scan does not repeat legal-move generation.
static func _evaluate_search(mt: PVMatch, for_color: int, cfg: Dictionary) -> float:
	return _evaluate_match_internal(mt, for_color, cfg, false)


## Adjacent-board awareness for one board index: spatial pieces on neighbouring boards,
## their conditions (Y plane, spatial potency, not frozen, owner's turn on that board)
## and whether a cross-board ray can actually reach this board. Low-material boards are
## more attractive targets (e.g. a Rook/Bishop entering a pawn endgame).
static func _adjacency_value(mt: PVMatch, idx: int, target_game: PVGame, for_color: int, weights: Dictionary, eval_params: Variant = null) -> float:
	var total := 0.0
	var params := _resolved_params(eval_params)
	var target_mat := board_total_material(target_game.board, params)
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
	var scale := float(params.get("eval_scale", DEFAULT_EVAL_SCALE)) / 10.0
	return total * scale


## Match evaluation from `for_color`'s perspective: average board heuristic (clamped
## to [-100, +100]) plus multiboard tempo/adjacency terms, then clamped again.
static func evaluate_match(mt: PVMatch, for_color: int, cfg: Dictionary) -> float:
	if for_color != PV.WHITE and for_color != PV.BLACK:
		return 0.0
	return _evaluate_match_internal(mt, for_color, cfg, true)


## Candidate threshold for the 95%-of-best randomness window. For positive scores this
## is literally 0.95 * best (91 -> 86.45); for losing/negative scores the same 5%
## tolerance is measured from `best` without flipping the inequality.
static func candidate_threshold(best: float) -> float:
	if best >= 0.0:
		return CANDIDATE_THRESHOLD * best
	# For a negative best score, accept moves that are at most 5% worse: a best of
	# -100 keeps candidates scoring at least -105.
	return best - (1.0 - CANDIDATE_THRESHOLD) * absf(best)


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


static func _insert_ordered(bucket: Array, action: Dictionary) -> void:
	var o := float(action.get("order", 0.0))
	var i := bucket.size()
	bucket.append(action)
	while i > 0 and float((bucket[i - 1] as Dictionary).get("order", 0.0)) < o:
		bucket[i] = bucket[i - 1]
		i -= 1
	bucket[i] = action


static func generate_actions(mt: PVMatch, color: int) -> Array:
	var tactical: Array = []
	var middle: Array = []
	var quiet: Array = []
	if mt.over or not mt.split_pending.is_empty():
		return tactical
	for gi in mt.games.size():
		var g: PVGame = mt.games[gi]
		if g.status != PVGame.ACTIVE or g.board.turn != color:
			continue
		# Ordinary legal moves (promotion variants are already separate move ints).
		for m in g.board.legal_moves(color):
			var ord := _capture_order(g.board, color, m)
			var act := {"type": "move", "uid": g.uid, "move": m, "order": ord}
			if ord > 0.0:
				_insert_ordered(tactical, act)
			else:
				quiet.append(act)
		# Time travel from Bishops/Queens with temporal power.
		var tt_checked := false
		var tt_ok := false
		for sq in range(64, 128):
			var p := g.board.cells[sq]
			if p == 0 or ((p >> 3) & 1) != color or (p & PV.FROZEN_MASK) != 0 or (p & PV.F_TT) == 0:
				continue
			var t := p & 7
			if t != PV.BISHOP and t != PV.QUEEN:
				continue
			if not tt_checked:
				tt_checked = true
				tt_ok = not g.board.is_check(color) and g.board.temporal_score(color) > g.board.temporal_score(1 - color)
			if not tt_ok:
				break
			for target in g.time_travel_targets(sq):
				middle.append({
					"type": "time_travel", "uid": g.uid, "sq": sq,
					"target": int(target), "order": 3.0,
				})
		# Cross-board moves for spatially potent Rooks and Bishops in Y.
		if mt.games.size() > 1:
			for sq in range(64, 128):
				var p2 := g.board.cells[sq]
				if p2 == 0 or ((p2 >> 3) & 1) != color or (p2 & PV.FROZEN_MASK) != 0 or (p2 & PV.F_SP) == 0:
					continue
				var t2 := p2 & 7
				if t2 != PV.ROOK and t2 != PV.BISHOP:
					continue
				for tgt in mt.cross_targets(g, sq):
					var dg: PVGame = tgt[0]
					var dsq := int(tgt[1])
					var cap := dg.board.cells[dsq]
					var order := 5.0
					var is_cap := cap != 0 and ((cap >> 3) & 1) != color
					if is_cap:
						order += piece_value(cap & 7)
					var ca := {
						"type": "cross", "uid": g.uid, "sq": sq,
						"dst_uid": dg.uid, "dst_sq": dsq, "order": order,
					}
					if is_cap:
						_insert_ordered(tactical, ca)
					else:
						middle.append(ca)
		# Spatial splits as one macro-action (begin split + both Rook moves).
		var sp_checked := false
		var sp_ok := false
		for sq in range(64, 128):
			var p3 := g.board.cells[sq]
			if p3 == 0 or ((p3 >> 3) & 1) != color or (p3 & 7) != PV.ROOK:
				continue
			if (p3 & PV.FROZEN_MASK) != 0 or (p3 & PV.F_SP) == 0:
				continue
			if not sp_checked:
				sp_checked = true
				sp_ok = g.board.spatial_score(color) > g.board.spatial_score(1 - color)
			if not sp_ok:
				break
			var cands := mt.split_candidates(g, sq)
			if cands.is_empty():
				continue
			var split_order := 8.0
			for m1 in cands:
				for m2 in cands:
					middle.append({
						"type": "split", "uid": g.uid, "sq": sq,
						"m1": int(m1), "m2": int(m2),
						"order": split_order + _capture_order(g.board, color, m1) * 0.25 + _capture_order(g.board, color, m2) * 0.25,
					})
	var out := tactical
	out.append_array(middle)
	out.append_array(quiet)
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
	if actions.size() <= 1:
		if preferred_key != "" and actions.size() == 1:
			(actions[0] as Dictionary)["_ord"] = float((actions[0] as Dictionary).get("order", 0.0)) + 100000.0
		return
	# Only used for small tactic lists / root pre-ordering; insertion sort avoids
	# allocating and calling a comparator lambda for every search node.
	for i in range(1, actions.size()):
		var cur: Dictionary = actions[i]
		var o := float(cur.get("order", 0.0))
		if preferred_key != "" and action_key(cur) == preferred_key:
			o += 100000.0
		cur["_ord"] = o
		var j := i - 1
		while j >= 0:
			var prev: Dictionary = actions[j]
			var po := float(prev.get("_ord", float(prev.get("order", 0.0))))
			if preferred_key != "" and action_key(prev) == preferred_key:
				po += 100000.0
			if po >= o:
				break
			actions[j + 1] = prev
			j -= 1
		actions[j + 1] = cur
	if actions.size() > 0:
		for a in actions:
			if not (a as Dictionary).has("_ord"):
				(a as Dictionary)["_ord"] = float((a as Dictionary).get("order", 0.0))


static func _check_budget(ctx: SearchCtx) -> bool:
	if ctx.aborted:
		return false
	ctx.nodes += 1
	if ctx.nodes > ctx.max_nodes:
		ctx.aborted = true
		return false
	if (ctx.nodes & 3) == 0 and Time.get_ticks_msec() > ctx.deadline_ms:
		ctx.aborted = true
		return false
	return true


static func _side_in_check(mt: PVMatch, color: int) -> bool:
	for g in mt.games:
		if g.status == PVGame.ACTIVE and g.board.turn == color and g.board.is_check(color):
			return true
	return false


static func _move_gives_check(board: PVBoard, color: int, m: int) -> bool:
	board.apply_raw(m)
	var gives := board.is_check(1 - color)
	board.undo()
	return gives


## Capture / promotion moves plus, when requested, quiet checking moves. This is the
## quiescence generator for non-check nodes; check nodes use full legal actions instead.
static func _generate_tactics(mt: PVMatch, color: int, include_checks := true) -> Array:
	var out: Array = []
	if mt.over or not mt.split_pending.is_empty():
		return out
	for gi in mt.games.size():
		var g: PVGame = mt.games[gi]
		if g.status != PVGame.ACTIVE or g.board.turn != color:
			continue
		var board := g.board
		for m in board.legal_moves(color):
			var flags := PV.mv_flags(m)
			var tactical := (flags & PV.MF_EP) != 0 or PV.mv_promo(m) != 0
			if not tactical:
				var cap := board.cells[PV.mv_to(m)]
				tactical = cap != 0 and ((cap >> 3) & 1) != color
			if tactical:
				out.append({
					"type": "move", "uid": g.uid, "move": m,
					"order": _capture_order(board, color, m),
				})
			elif include_checks and _move_gives_check(board, color, m):
				out.append({
					"type": "move", "uid": g.uid, "move": m,
					"order": 2.0, "gives_check": true,
				})
		# Cross-board captures are independent of local tactics on this board.
		if mt.games.size() > 1:
			for sq in range(64, 128):
				var p2 := board.cells[sq]
				if p2 == 0 or ((p2 >> 3) & 1) != color or (p2 & PV.FROZEN_MASK) != 0 or (p2 & PV.F_SP) == 0:
					continue
				var t2 := p2 & 7
				if t2 != PV.ROOK and t2 != PV.BISHOP:
					continue
				for tgt in mt.cross_targets(g, sq):
					var dg: PVGame = tgt[0]
					var dsq := int(tgt[1])
					var cap2 := dg.board.cells[dsq]
					if cap2 != 0 and ((cap2 >> 3) & 1) != color:
						out.append({
							"type": "cross", "uid": g.uid, "sq": sq,
							"dst_uid": dg.uid, "dst_sq": dsq,
							"order": 5.0 + piece_value(cap2 & 7),
						})
	return out


static func _snapshot(state: PVMatch) -> Dictionary:
	if state.search_mode:
		return state._capture_search_state()
	return state._capture_state()


static func _restore(state: PVMatch, snap: Dictionary, undo_len: int) -> void:
	if state.search_mode:
		state._restore_search_state(snap)
		return
	state._restore_state(snap)
	if state.undo_stack.size() > undo_len:
		state.undo_stack.resize(undo_len)


## Check-aware quiescence. In check there is no stand-pat: all legal evasions are
## searched (with a bounded check extension). Out of check it extends captures,
## promotions and quiet checking moves up to `quiescence_depth` and `check_extension`.
static func _quiescence(state: PVMatch, alpha: float, beta: float, side: int, ctx: SearchCtx, qdepth: int, checks_left: int) -> float:
	if not _check_budget(ctx):
		return 0.0
	if state.over:
		return _result_score(state.winner, ctx.for_color)
	var in_check := _side_in_check(state, side)
	var stand := _evaluate_search(state, ctx.for_color, ctx.cfg)
	if in_check:
		var check_cap := ctx.quiescence_depth + maxi(1, ctx.check_extension)
		if qdepth >= check_cap:
			return stand
	else:
		if qdepth >= ctx.quiescence_depth:
			return stand
		if side == ctx.for_color:
			if stand >= beta:
				return stand
		elif stand <= alpha:
			return stand
	var tactics: Array
	if in_check:
		tactics = generate_actions(state, side)
	else:
		tactics = _generate_tactics(state, side, checks_left > 0)
	if tactics.is_empty():
		if in_check:
			return _result_score(1 - side, ctx.for_color)
		return stand
	_order_actions(tactics, "")
	var other := 1 - side
	if side == ctx.for_color:
		var best := -INF if in_check else stand
		for a in tactics:
			var snap := _snapshot(state)
			var ul := state.undo_stack.size()
			var ok := apply_action(state, a)
			var val := -INF
			if ok:
				var next_checks := maxi(0, checks_left - 1) if bool((a as Dictionary).get("gives_check", false)) else checks_left
				val = _quiescence(state, alpha, beta, other, ctx, qdepth + 1, next_checks)
			_restore(state, snap, ul)
			if ctx.aborted:
				return 0.0
			if ok and val > best:
				best = val
			alpha = maxf(alpha, best)
			if alpha >= beta:
				break
		return best
	var worst := INF if in_check else stand
	for a in tactics:
		var snap2 := _snapshot(state)
		var ul2 := state.undo_stack.size()
		var ok2 := apply_action(state, a)
		var val2 := INF
		if ok2:
			var next_checks2 := maxi(0, checks_left - 1) if bool((a as Dictionary).get("gives_check", false)) else checks_left
			val2 = _quiescence(state, alpha, beta, other, ctx, qdepth + 1, next_checks2)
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
		if ctx.quiescence:
			return _quiescence(state, alpha, beta, side, ctx, 0, ctx.check_extension)
		return _evaluate_search(state, ctx.for_color, ctx.cfg)
	var actions := generate_actions(state, side)
	if actions.is_empty():
		var other := 1 - side
		var other_actions := generate_actions(state, other)
		if other_actions.is_empty():
			if _side_in_check(state, side):
				return _result_score(other, ctx.for_color)
			return 0.0
		# That side has no turn on any board; let the other side act without spending depth.
		return _search(state, depth, alpha, beta, other, ctx, qdepth)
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


static func _new_search_ctx(config: Dictionary, for_color: int, seed_value: int) -> SearchCtx:
	var ctx := SearchCtx.new()
	ctx.for_color = for_color
	ctx.cfg = config
	ctx.weights = config.get("weights", default_weights())
	ctx.eval_params = _resolved_params(config.get("eval_params", null))
	ctx.multiboard = bool(config.get("multiboard", true))
	ctx.quiescence = bool(config.get("quiescence", false))
	ctx.quiescence_depth = maxi(0, int(config.get("quiescence_depth", 1))) if ctx.quiescence else 0
	ctx.check_extension = clampi(int(config.get("check_extension", 2)), 0, 4)
	ctx.max_nodes = maxi(200, int(config.get("max_nodes", 5000)))
	ctx.deadline_ms = Time.get_ticks_msec() + maxi(50, int(config.get("time_ms", 300)))
	ctx.rng = RandomNumberGenerator.new()
	if seed_value >= 0:
		ctx.rng.seed = seed_value
	else:
		ctx.rng.randomize()
	return ctx


## Iterative-deepening root search. Every completed iteration evaluates every legal
## root action (or proves it below the 95%-of-best threshold), and an interrupted
## iteration is discarded so a timeout never yields a partial-order best move.
static func _run_root_search(mt: PVMatch, cfg: Dictionary, for_color: int, seed_value: int, collect_all: bool) -> Dictionary:
	var started_ms := Time.get_ticks_msec()
	var config := sanitize_config(cfg)
	var state := mt.clone_for_search()
	var ctx := _new_search_ctx(config, for_color, seed_value)
	# Measure the whole call (including clone/setup) against the configured budget
	# and keep a small safety margin so a 6000 ms budget returns inside 6 s.
	ctx.deadline_ms = started_ms + maxi(10, maxi(50, int(config.get("time_ms", 300))) - 25)
	var root_actions := generate_actions(state, for_color)
	if root_actions.is_empty():
		return {"actions": [], "scores": {}, "best": 0.0}
	# Seed-based shuffle so equal-priority root actions break ties reproducibly.
	for i in range(root_actions.size() - 1, 0, -1):
		var j := ctx.rng.randi_range(0, i)
		var tmp = root_actions[i]
		root_actions[i] = root_actions[j]
		root_actions[j] = tmp
	_order_actions(root_actions, "")
	var max_depth := maxi(1, int(config.get("max_depth", 2)))
	var last_scores := {}
	var last_best := -INF
	var last_complete := false
	for iteration in range(1, max_depth + 1):
		if Time.get_ticks_msec() > ctx.deadline_ms or ctx.nodes > ctx.max_nodes:
			break
		var iter_scores := {}
		var iter_best := -INF
		var aborted_here := false
		for a in root_actions:
			if ctx.aborted or Time.get_ticks_msec() > ctx.deadline_ms:
				aborted_here = true
				break
			var key := action_key(a)
			var threshold := -INF
			if not collect_all and iter_best > -INF:
				threshold = candidate_threshold(iter_best) - 1e-6
			var snap := _snapshot(state)
			var ul := state.undo_stack.size()
			var ok := apply_action(state, a)
			var score := -INF
			if ok:
				score = _search(state, iteration - 1, threshold, INF, 1 - for_color, ctx, 0)
			_restore(state, snap, ul)
			if ctx.aborted or Time.get_ticks_msec() > ctx.deadline_ms:
				aborted_here = true
				break
			if not ok:
				continue
			if threshold > -INF and score <= threshold:
				# Failed low against the 95% threshold: proven outside the candidate set.
				continue
			iter_scores[key] = score
			if score > iter_best:
				iter_best = score
		if aborted_here:
			break
		if iter_scores.is_empty():
			break
		last_scores = iter_scores.duplicate()
		last_best = iter_best
		last_complete = true
		var order_scores := iter_scores
		root_actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var sa := float(order_scores.get(action_key(a), -INF))
			var sb := float(order_scores.get(action_key(b), -INF))
			if absf(sa - sb) > 1e-9:
				return sa > sb
			return float(a.get("_ord", 0.0)) > float(b.get("_ord", 0.0)))
		if absf(iter_best) >= EVAL_LIMIT:
			break
	if not last_complete:
		# Guarantee a complete static ranking even if the first timed iteration was cut
		# short (for example an extremely slow custom split position).
		last_scores = {}
		last_best = -INF
		for a in root_actions:
			var snap2 := _snapshot(state)
			var ul2 := state.undo_stack.size()
			var ok2 := apply_action(state, a)
			var sc := -INF
			if ok2:
				sc = _evaluate_search(state, for_color, config)
			_restore(state, snap2, ul2)
			if not ok2:
				continue
			last_scores[action_key(a)] = sc
			if sc > last_best:
				last_best = sc
	return {"actions": root_actions, "scores": last_scores, "best": last_best, "cfg": config}


## Picks the bot's next action for `for_color` in `mt` without mutating `mt`.
## `seed_value >= 0` makes tie-breaking / randomness reproducible.
static func choose_action(mt: PVMatch, cfg: Dictionary, for_color: int, seed_value := -1) -> Dictionary:
	if mt.over or (for_color != PV.WHITE and for_color != PV.BLACK):
		return {}
	var res := _run_root_search(mt, cfg, for_color, seed_value, false)
	var actions: Array = res.get("actions", [])
	if actions.is_empty():
		return {}
	var scores: Dictionary = res.get("scores", {})
	var best_score := float(res.get("best", -INF))
	var config: Dictionary = res.get("cfg", sanitize_config(cfg))
	var threshold := candidate_threshold(best_score) - 1e-6
	var cands: Array = []
	var top_cands: Array = []
	for a in actions:
		var key := action_key(a)
		if not scores.has(key):
			continue
		var sc := float(scores[key])
		if sc >= best_score - 1e-6:
			top_cands.append(a)
		if sc >= threshold:
			cands.append(a)
	var rng := RandomNumberGenerator.new()
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	var randomness := clampf(float(config.get("randomness", 0.0)), 0.0, 1.0)
	var hardest := String(config.get("id", "")) == "expert"
	if hardest or randomness <= 0.0:
		if top_cands.is_empty():
			top_cands = cands
		if top_cands.is_empty():
			return _clean_action(actions[0])
		return _clean_action(top_cands[rng.randi_range(0, top_cands.size() - 1)] if top_cands.size() > 1 else top_cands[0])
	if cands.is_empty():
		cands = top_cands
	if cands.is_empty():
		return _clean_action(actions[0])
	return _clean_action(cands[rng.randi_range(0, cands.size() - 1)] if cands.size() > 1 else cands[0])


## Developer helper: returns up to `limit` best legal actions with exact scores sorted
## from best to worst (used by the Stockvish evaluator/debugger). Does not mutate `mt`.
static func suggest_actions(mt: PVMatch, cfg: Dictionary, for_color: int, limit := 3, seed_value := -1) -> Array:
	if mt.over or (for_color != PV.WHITE and for_color != PV.BLACK):
		return []
	var res := _run_root_search(mt, cfg, for_color, seed_value, true)
	var actions: Array = res.get("actions", [])
	var scores: Dictionary = res.get("scores", {})
	var out: Array = []
	for a in actions:
		var key := action_key(a)
		if scores.has(key):
			out.append({"action": _clean_action(a), "score": float(scores[key])})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return float(x.get("score", -INF)) > float(y.get("score", -INF)))
	if limit > 0 and out.size() > limit:
		out.resize(limit)
	return out
