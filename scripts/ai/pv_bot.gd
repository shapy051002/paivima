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
# Search-only material safety: prevents the positional terms from outweighing a lost
# piece. The public evaluate_board/evaluate_match formula stays unchanged.
const SEARCH_MAT_RATIO_WEIGHT := 4.0
const SEARCH_MAT_PAWN_WEIGHT := 0.15
# randomness 0..1 maps to a score window around the best root score.
const RANDOM_WINDOW_SCALE := 0.10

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
			"max_depth": 2, "time_ms": 350, "max_nodes": 3000,
			"quiescence": true, "quiescence_depth": 2, "randomness": 0.35,
			"multiboard": false, "weights": easy_weights(),
		},
		{
			"id": "normal", "title_key": "BOT_DIFF_NORMAL", "name": "Normal",
			"max_depth": 3, "time_ms": 800, "max_nodes": 10000,
			"quiescence": true, "quiescence_depth": 2, "randomness": 0.15,
			"multiboard": true, "weights": default_weights(),
		},
		{
			"id": "hard", "title_key": "BOT_DIFF_HARD", "name": "Hard",
			"max_depth": 4, "time_ms": 1600, "max_nodes": 30000,
			"quiescence": true, "quiescence_depth": 2, "randomness": 0.05,
			"multiboard": true, "weights": default_weights(),
		},
		{
			"id": "expert", "title_key": "BOT_DIFF_EXPERT", "name": "Expert",
			"max_depth": 5, "time_ms": 2400, "max_nodes": 60000,
			"quiescence": true, "quiescence_depth": 3, "randomness": 0.0,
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
	var want := color << 3
	var count := 0
	for csq in centers:
		var occupant := board.cells[csq]
		if (occupant != 0 and (occupant & 8) == want) or board.is_attacked(color, csq):
			count += 1
	return float(count) / float(centers.size())


static func _king_safety(board: PVBoard, color: int) -> float:
	var ksq := board.king_square(color)
	if ksq < 0:
		return -1.0
	var kf := ksq & 7
	var kr := (ksq >> 3) & 7
	var score := 0.0
	if board.is_attacked(1 - color, ksq):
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
static func _mobility_pair(board: PVBoard) -> Array:
	if not _move_tables_built:
		_build_move_tables()
	var cells := board.cells
	if board.fog:
		var tmp := PackedInt32Array()
		var slow := [0, 0]
		for i in PV.SQUARES:
			var pf := cells[i]
			if pf == 0 or (pf & PV.FROZEN_MASK) != 0:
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
	# One pass gathers both sides' material, power and pocket terms.
	var mat := [0.0, 0.0]
	var temp := [0.0, 0.0]
	var spat := [0.0, 0.0]
	var pocket_adv := 0.0
	var cells := board.cells
	for i in PV.SQUARES:
		var p := cells[i]
		if p == 0:
			continue
		var c := (p >> 3) & 1
		var t := p & 7
		if t == PV.KING:
			continue
		mat[c] += piece_value(t)
		if t == PV.BISHOP or t == PV.QUEEN:
			var live_t := (p & PV.F_TT) != 0
			if t == PV.BISHOP:
				temp[c] += 1.5 if live_t else 0.2
			else:
				temp[c] += 2.0 if live_t else 0.25
		if t == PV.ROOK or t == PV.QUEEN:
			var live_s := (p & PV.F_SP) != 0
			if t == PV.ROOK:
				spat[c] += 1.5 if live_s else 0.2
			else:
				spat[c] += 2.0 if live_s else 0.25
		if (i >> 6) == PV.enemy_pocket(c):
			pocket_adv += 1.0 if c == for_color else -1.0
	var mat_for: float = mat[for_color]
	var mat_opp: float = mat[opp]
	var total_mat := mat_for + mat_opp
	var material_ratio := 0.0 if total_mat <= 0.0 else clampf((mat_for - mat_opp) / total_mat, -1.0, 1.0)
	var center_control := _center_value(board, for_color) - _center_value(board, opp)
	var king_safety := clampf(_king_safety(board, for_color) - _king_safety(board, opp), -1.0, 1.0)
	var mob_pair := _mobility_pair(board)
	var mobility := _normalized_diff(float(mob_pair[for_color]), float(mob_pair[opp]))
	var temporal := _normalized_diff(float(temp[for_color]), float(temp[opp]))
	var spatial := _normalized_diff(float(spat[for_color]), float(spat[opp]))
	var pocket := clampf(pocket_adv / 4.0, -1.0, 1.0)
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


## Search-only variant of evaluate_board: same heuristic plus a strong material safety
## term so positional bonuses cannot outweigh a lost piece unless search proves it.
static func _evaluate_board_search(board: PVBoard, for_color: int, weights: Dictionary) -> float:
	var opp := 1 - for_color
	var mat := [0.0, 0.0]
	var temp := [0.0, 0.0]
	var spat := [0.0, 0.0]
	var pocket_adv := 0.0
	var cells := board.cells
	for i in PV.SQUARES:
		var p := cells[i]
		if p == 0:
			continue
		var c := (p >> 3) & 1
		var t := p & 7
		if t == PV.KING:
			continue
		mat[c] += piece_value(t)
		if t == PV.BISHOP or t == PV.QUEEN:
			var live_t := (p & PV.F_TT) != 0
			if t == PV.BISHOP:
				temp[c] += 1.5 if live_t else 0.2
			else:
				temp[c] += 2.0 if live_t else 0.25
		if t == PV.ROOK or t == PV.QUEEN:
			var live_s := (p & PV.F_SP) != 0
			if t == PV.ROOK:
				spat[c] += 1.5 if live_s else 0.2
			else:
				spat[c] += 2.0 if live_s else 0.25
		if (i >> 6) == PV.enemy_pocket(c):
			pocket_adv += 1.0 if c == for_color else -1.0
	var mat_for: float = mat[for_color]
	var mat_opp: float = mat[opp]
	var total_mat := mat_for + mat_opp
	var material_ratio := 0.0 if total_mat <= 0.0 else clampf((mat_for - mat_opp) / total_mat, -1.0, 1.0)
	var center_control := _center_value(board, for_color) - _center_value(board, opp)
	var king_safety := clampf(_king_safety(board, for_color) - _king_safety(board, opp), -1.0, 1.0)
	var mob_pair := _mobility_pair(board)
	var mobility := _normalized_diff(float(mob_pair[for_color]), float(mob_pair[opp]))
	var temporal := _normalized_diff(float(temp[for_color]), float(temp[opp]))
	var spatial := _normalized_diff(float(spat[for_color]), float(spat[opp]))
	var pocket := clampf(pocket_adv / 4.0, -1.0, 1.0)
	var center_weight := float(weights.get("center", DEFAULT_CENTER_WEIGHT)) * (1.0 + 0.75 * (1.0 - absf(material_ratio)))
	var base := (float(weights.get("material", 1.0)) * material_ratio
		+ center_weight * center_control
		+ float(weights.get("king_safety", 0.25)) * king_safety
		+ float(weights.get("mobility", 0.12)) * mobility
		+ float(weights.get("temporal", 0.12)) * temporal
		+ float(weights.get("spatial", 0.12)) * spatial
		+ float(weights.get("pocket", 0.08)) * pocket)
	return base + SEARCH_MAT_RATIO_WEIGHT * material_ratio + SEARCH_MAT_PAWN_WEIGHT * (mat_for - mat_opp)


## Search-only extension of evaluate_match: keeps strong material safety so positional
## bonuses cannot justify giving away queens/minors unless search proves compensation.
static func _evaluate_search(mt: PVMatch, for_color: int, cfg: Dictionary) -> float:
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
		total += _evaluate_board_search(g.board, for_color, weights)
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
	if (ctx.nodes & 31) == 0 and Time.get_ticks_msec() > ctx.deadline_ms:
		ctx.aborted = true
		return false
	return true


## Capture / promotion actions for quiescence (no time travel or splits needed).
static func _generate_tactics(mt: PVMatch, color: int) -> Array:
	var out: Array = []
	if mt.over or not mt.split_pending.is_empty():
		return out
	for gi in mt.games.size():
		var g: PVGame = mt.games[gi]
		if g.status != PVGame.ACTIVE or g.board.turn != color:
			continue
		var board := g.board
		# Cheap check: if there is no enemy piece attacked, no promotion or EP,
		# this board has no local tactical continuation to search.
		var maybe_tactic := board.ep >= 0
		if not maybe_tactic:
			var cells0 := board.cells
			var promo_from_rank := 6 if color == PV.WHITE else 1
			for sq0 in PV.SQUARES:
				var pp := cells0[sq0]
				if pp == 0:
					continue
				if ((pp >> 3) & 1) == color:
					if (pp & 7) == PV.PAWN and (sq0 >> 6) == 1 and ((sq0 >> 3) & 7) == promo_from_rank:
						maybe_tactic = true
						break
					continue
				if board.is_attacked(color, sq0):
					maybe_tactic = true
					break
		if maybe_tactic:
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


static func _quiescence(state: PVMatch, alpha: float, beta: float, side: int, ctx: SearchCtx, qdepth: int) -> float:
	if not _check_budget(ctx):
		return 0.0
	if state.over:
		return _result_score(state.winner, ctx.for_color)
	var stand := _evaluate_search(state, ctx.for_color, ctx.cfg)
	if qdepth >= ctx.quiescence_depth:
		return stand
	if side == ctx.for_color:
		if stand >= beta:
			return stand
	else:
		if stand <= alpha:
			return stand
	var tactics := _generate_tactics(state, side)
	if tactics.is_empty():
		return stand
	_order_actions(tactics, "")
	var other := 1 - side
	if side == ctx.for_color:
		var best := stand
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
	if stand <= alpha:
		return stand
	var worst := stand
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
		return _evaluate_search(state, ctx.for_color, ctx.cfg)
	var actions := generate_actions(state, side)
	if actions.is_empty():
		var other := 1 - side
		var other_actions := generate_actions(state, other)
		if other_actions.is_empty():
			return _evaluate_search(state, ctx.for_color, ctx.cfg)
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
	# Always keep at least a one-ply capture quiescence even when a custom
	# difficulty disabled it, so no difficulty hangs pieces to a recapture.
	ctx.quiescence = true
	ctx.quiescence_depth = maxi(1, int(config.get("quiescence_depth", 1))) if bool(config.get("quiescence", false)) else 1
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
	var randomness := clampf(float(config.get("randomness", 0.0)), 0.0, 1.0)
	var window := randomness * RANDOM_WINDOW_SCALE
	var max_depth := maxi(1, int(config.get("max_depth", 2)))
	var best_action: Dictionary = {}
	var partial_best: Dictionary = {}
	var partial_score := -INF
	var iteration := 1
	while iteration <= max_depth:
		if Time.get_ticks_msec() > ctx.deadline_ms or ctx.nodes > ctx.max_nodes:
			break
		var iter_scores := {}
		var iter_best_score := -INF
		var aborted_here := false
		for a in root_actions:
			if ctx.aborted or Time.get_ticks_msec() > ctx.deadline_ms:
				aborted_here = true
				break
			var key := action_key(a)
			var threshold := -INF
			if iter_best_score > -INF:
				threshold = iter_best_score - window - 1e-6
			var snap := _snapshot(state)
			var ul := state.undo_stack.size()
			var ok := apply_action(state, a)
			var score := -INF
			if ok:
				score = _search(state, iteration - 1, threshold, INF, 1 - for_color, ctx, 0)
			_restore(state, snap, ul)
			if ctx.aborted:
				aborted_here = true
				break
			if not ok:
				continue
			if threshold > -INF and score <= threshold:
				# Failed low against the candidate-window threshold: not a candidate.
				continue
			iter_scores[key] = score
			if score > iter_best_score:
				iter_best_score = score
			if score > partial_score:
				partial_score = score
				partial_best = a
		if aborted_here:
			break
		if iter_scores.is_empty():
			break
		var cands: Array = []
		for a in root_actions:
			var key2 := action_key(a)
			if iter_scores.has(key2) and float(iter_scores[key2]) >= iter_best_score - window - 1e-6:
				cands.append(a)
		if cands.is_empty():
			for a in root_actions:
				if action_key(a) == action_key(partial_best):
					cands.append(a)
					break
		best_action = cands[ctx.rng.randi_range(0, cands.size() - 1)] if cands.size() > 1 else cands[0]
		# Next iteration: best-scoring moves first (fail-low pruning gets much stronger).
		var order_scores := iter_scores
		root_actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var sa := float(order_scores.get(action_key(a), -INF))
			var sb := float(order_scores.get(action_key(b), -INF))
			if absf(sa - sb) > 1e-9:
				return sa > sb
			return float(a.get("_ord", 0.0)) > float(b.get("_ord", 0.0)))
		if absf(iter_best_score) >= 500.0:
			break
		iteration += 1
	if best_action.is_empty():
		best_action = partial_best if not partial_best.is_empty() else root_actions[0]
	return _clean_action(best_action)
