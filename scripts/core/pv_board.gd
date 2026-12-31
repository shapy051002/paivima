class_name PVBoard
extends RefCounted
## One local board: three 8x8 planes (X, Y, Z) held in a flat int array.
## Pure rules: move generation, legality, check, vision. No clocks or history here.

const DX := [1, -1, 0, 0, 1, 1, -1, -1]   # 0-3 rook directions, 4-7 bishop directions
const DY := [0, 0, 1, -1, 1, -1, 1, -1]
const DF2 := [-1, 1]
## Pawn promotion by file: a/h rook, b/g knight, c/f bishop, d queen, e any minor or queen.
const PROMO_BY_FILE := [[4], [2], [3], [5], [5, 4, 3, 2], [3], [2], [4]]

var cells := PackedInt32Array()
var turn := PV.WHITE
var ep := -1            # en-passant target square, -1 if none
var halfmove := 0
var fullmove := 1
var fog := false        # fog of war: enemy-pocket pawns may only capture on visible squares

var _undo := PackedInt32Array()
var _undo_ep := -1


func _init() -> void:
	cells.resize(PV.SQUARES)


func setup_start() -> void:
	cells.fill(0)
	var back := [PV.ROOK, PV.KNIGHT, PV.BISHOP, PV.QUEEN, PV.KING, PV.BISHOP, PV.KNIGHT, PV.ROOK]
	for f in 8:
		cells[PV.sq(1, f, 0)] = PV.make(back[f], PV.WHITE)
		cells[PV.sq(1, f, 1)] = PV.make(PV.PAWN, PV.WHITE)
		cells[PV.sq(1, f, 6)] = PV.make(PV.PAWN, PV.BLACK)
		cells[PV.sq(1, f, 7)] = PV.make(back[f], PV.BLACK)
	turn = PV.WHITE
	ep = -1
	halfmove = 0
	fullmove = 1


func clone() -> PVBoard:
	var b := PVBoard.new()
	b.cells = cells.duplicate()
	b.turn = turn
	b.ep = ep
	b.halfmove = halfmove
	b.fullmove = fullmove
	b.fog = fog
	return b


func key() -> String:
	return str(turn) + Marshalls.raw_to_base64(cells.to_byte_array())


# ------------------------------------------------------------- snapshots
func to_dict() -> Dictionary:
	return {
		"cells": cells.duplicate(), "turn": turn, "ep": ep,
		"halfmove": halfmove, "fullmove": fullmove, "fog": fog,
	}


static func from_dict(d: Dictionary) -> PVBoard:
	var b := PVBoard.new()
	var raw: Variant = d.get("cells", null)
	if raw is PackedInt32Array and (raw as PackedInt32Array).size() == PV.SQUARES:
		b.cells = (raw as PackedInt32Array).duplicate()
	else:
		b.setup_start()
	b.turn = int(d.get("turn", PV.WHITE))
	b.ep = int(d.get("ep", -1))
	b.halfmove = int(d.get("halfmove", 0))
	b.fullmove = int(d.get("fullmove", 1))
	b.fog = bool(d.get("fog", false))
	return b


# ------------------------------------------------------------- scoring
func temporal_score(color: int) -> int:
	var n := 0
	var want := color << 3
	for i in PV.SQUARES:
		var p := cells[i]
		if p != 0 and (p & 8) == want:
			var t := p & 7
			if t == PV.BISHOP or t == PV.QUEEN:
				n += 1
	return n


func spatial_score(color: int) -> int:
	var n := 0
	var want := color << 3
	for i in PV.SQUARES:
		var p := cells[i]
		if p != 0 and (p & 8) == want and (p & PV.F_SP) != 0:
			var t := p & 7
			if t == PV.ROOK or t == PV.QUEEN:
				n += 1
	return n


func insufficient_material() -> bool:
	var count := 0
	var last := 0
	for i in PV.SQUARES:
		var p := cells[i]
		if p != 0 and (p & 7) != PV.KING:
			count += 1
			last = p & 7
	return count == 0 or (count == 1 and (last == PV.BISHOP or last == PV.KNIGHT))


## After a player finishes a turn, their frozen pieces thaw by one turn.
func tick_freeze(color: int) -> void:
	var want := color << 3
	for i in PV.SQUARES:
		var p := cells[i]
		if p != 0 and (p & 8) == want and (p & PV.FROZEN_MASK) != 0:
			cells[i] = p - (1 << PV.FROZEN_SHIFT)


# --------------------------------------------------------------- attacks
func king_square(color: int) -> int:
	var want := PV.KING | (color << 3)
	for i in range(64, 128):   # kings never leave the Y plane
		if (cells[i] & 15) == want:
			return i
	return -1


func is_check(color: int) -> bool:
	var ks := king_square(color)
	return ks < 0 or is_attacked(1 - color, ks)


func is_attacked(by_color: int, target: int) -> bool:
	if target < 0 or target >= PV.SQUARES:
		return false
	var want := by_color << 3
	var td := target >> 6
	var tf := target & 7
	var tr := (target >> 3) & 7
	# Knights (same 5D offset geometry as piece_hits; the table is symmetric).
	for i in PV.knight_targets()[target]:
		var pk := cells[i]
		if pk != 0 and (pk & 8) == want and (pk & 7) == PV.KNIGHT:
			return true
	# Kings only attack on the neutral Y plane.
	if td == 1:
		var ktag := PV.KING | want
		for dr in range(-1, 2):
			var nr := tr + dr
			if nr < 0 or nr > 7:
				continue
			for df in range(-1, 2):
				if dr == 0 and df == 0:
					continue
				var nf := tf + df
				if nf < 0 or nf > 7:
					continue
				if (cells[64 | (nr << 3) | nf] & 15) == ktag:
					return true
	# Pawns: probe the squares a pawn of by_color would have to stand on.
	var prank := tr + 2 * by_color - 1
	if prank >= 0 and prank < 8:
		var ptag := PV.PAWN | want
		var base := (td << 6) | (prank << 3)
		if tf > 0 and (cells[base | (tf - 1)] & 15) == ptag:
			return true
		if tf < 7 and (cells[base | (tf + 1)] & 15) == ptag:
			return true
		if td != 1:
			# A pawn on Y steps straight forward into either pocket.
			if (cells[64 | (prank << 3) | tf] & 15) == ptag:
				return true
		else:
			# A pawn in its own pocket steps straight forward back to Y.
			var own_base := ((by_color * 2) << 6) | (prank << 3)
			if (cells[own_base | tf] & 15) == ptag:
				return true
	# Sliders on the same plane (first blocker stops the ray).
	for k in 8:
		var dx: int = DX[k]
		var dy: int = DY[k]
		var nf2 := tf + dx
		var nr2 := tr + dy
		while nf2 >= 0 and nf2 < 8 and nr2 >= 0 and nr2 < 8:
			var ps := cells[(td << 6) | (nr2 << 3) | nf2]
			if ps != 0:
				if (ps & 8) == want:
					var ts := ps & 7
					if k < 4:
						if ts == PV.ROOK or ts == PV.QUEEN:
							return true
					elif ts == PV.BISHOP or ts == PV.QUEEN:
						return true
				break
			nf2 += dx
			nr2 += dy
	# Sliders crossing between Y and the attacker's own pocket.
	var src_plane := 1 if td != 1 else by_color * 2
	var straight := cells[(src_plane << 6) | (tr << 3) | tf]
	if straight != 0 and (straight & 8) == want:
		var st := straight & 7
		if st == PV.ROOK or st == PV.QUEEN:
			return true
	for nb in [[-1, 0], [1, 0], [0, -1], [0, 1]]:
		var nf3: int = tf + int(nb[0])
		var nr3: int = tr + int(nb[1])
		if nf3 < 0 or nf3 > 7 or nr3 < 0 or nr3 > 7:
			continue
		var pd := cells[(src_plane << 6) | (nr3 << 3) | nf3]
		if pd != 0 and (pd & 8) == want:
			var dt := pd & 7
			if dt == PV.BISHOP or dt == PV.QUEEN:
				return true
	return false


## Could the piece on `src` capture something standing on `tgt` (geometry only)?
func piece_hits(src: int, tgt: int) -> bool:
	var p := cells[src]
	var t := p & 7
	var sd := src >> 6
	var td := tgt >> 6
	var sf := src & 7
	var tf := tgt & 7
	var sr := (src >> 3) & 7
	var target_rank := (tgt >> 3) & 7
	var c := (p >> 3) & 1
	if t == PV.KNIGHT:
		var a := absi(td - sd)
		var b := absi(tf - sf)
		var d := absi(target_rank - sr)
		return maxi(a, maxi(b, d)) == 2 and a + b + d == 3
	if t == PV.KING:
		return sd == 1 and td == 1 and maxi(absi(tf - sf), absi(target_rank - sr)) == 1
	if t == PV.PAWN:
		var enemy := 2 - c * 2
		var nr1 := sr + 1 - 2 * c
		if target_rank != nr1:
			return false
		if sd == enemy:
			# a pawn in the enemy pocket attacks diagonally ahead inside that pocket
			return td == enemy and absi(tf - sf) == 1
		if td == sd:
			return absi(tf - sf) == 1
		if tf != sf:
			return false
		if sd == 1:
			return td != 1
		return td == 1
	var hit := false
	if t == PV.ROOK or t == PV.QUEEN:
		hit = _rook_hits(src, tgt, sd, sf, sr, td, tf, target_rank, c)
	if not hit and (t == PV.BISHOP or t == PV.QUEEN):
		hit = _bishop_hits(src, tgt, sd, sf, sr, td, tf, target_rank, c)
	return hit


func _dim_jump_ok(sd: int, td: int, c: int) -> bool:
	if sd == 1:
		return td != 1
	if sd == c * 2:
		return td == 1
	return false


func _rook_hits(src: int, tgt: int, sd: int, sf: int, sr: int, td: int, tf: int, target_rank: int, c: int) -> bool:
	if sd == td:
		var step := 0
		if sr == target_rank and sf != tf:
			step = 1 if tf > sf else -1
		elif sf == tf and sr != target_rank:
			step = 8 if target_rank > sr else -8
		else:
			return false
		var i := src + step
		while i != tgt:
			if cells[i] != 0:
				return false
			i += step
		return true
	return sf == tf and sr == target_rank and _dim_jump_ok(sd, td, c)


func _bishop_hits(src: int, tgt: int, sd: int, sf: int, sr: int, td: int, tf: int, target_rank: int, c: int) -> bool:
	var df := tf - sf
	var dr := target_rank - sr
	if sd == td:
		if df == 0 or absi(df) != absi(dr):
			return false
		var step := (8 if dr > 0 else -8) + (1 if df > 0 else -1)
		var i := src + step
		while i != tgt:
			if cells[i] != 0:
				return false
			i += step
		return true
	return absi(df) + absi(dr) == 1 and _dim_jump_ok(sd, td, c)


# -------------------------------------------------------- move generation
## Pseudo-legal moves of the piece on `src` (ignores check and freezing).
func gen_moves(src: int, out: PackedInt32Array) -> void:
	var p := cells[src]
	match p & 7:
		PV.PAWN:
			_gen_pawn(src, out)
		PV.KNIGHT:
			_gen_knight(src, out)
		PV.BISHOP:
			_gen_slider(src, false, true, out)
		PV.ROOK:
			_gen_slider(src, true, false, out)
		PV.QUEEN:
			_gen_slider(src, true, true, out)
		PV.KING:
			_gen_king(src, out)


func _add_pawn_move(src: int, dst: int, c: int, flags: int, out: PackedInt32Array) -> void:
	var back := 7 - 7 * c
	if (dst >> 6) == 1 and ((dst >> 3) & 7) == back:
		for promo in PROMO_BY_FILE[dst & 7]:
			out.append(PV.mv(src, dst, promo, flags))
	else:
		out.append(PV.mv(src, dst, 0, flags))


func _pawn_cross_capture(src: int, dst: int, c: int, out: PackedInt32Array) -> void:
	var occ := cells[dst]
	if occ != 0 and ((occ >> 3) & 1) != c:
		_add_pawn_move(src, dst, c, 0, out)


func _gen_pawn(src: int, out: PackedInt32Array) -> void:
	var p := cells[src]
	var c := (p >> 3) & 1
	var d := src >> 6
	var f := src & 7
	var r := (src >> 3) & 7
	var pocket := c * 2
	var enemy := 2 - pocket
	var dir := 1 - 2 * c
	var start := 1 + 5 * c
	var unmoved := (p & PV.F_MOVED) == 0
	var nr1 := r + dir
	var nr1_ok := nr1 >= 0 and nr1 < 8
	if d == enemy:
		# A pawn in the enemy pocket can only creep one square forward inside that pocket
		# (the one square it can see), plus diagonal captures on squares revealed to it
		# through other friendly pieces' line of sight when fog of war is on.
		if nr1_ok:
			var fwd := (d << 6) | (nr1 << 3) | f
			if cells[fwd] == 0:
				_add_pawn_move(src, fwd, c, 0, out)
			var vis: PackedByteArray = visible_mask(c) if fog else PackedByteArray()
			for df in DF2:
				var nf: int = f + df
				if nf < 0 or nf >= 8:
					continue
				var diag := (d << 6) | (nr1 << 3) | nf
				var occ := cells[diag]
				if occ != 0 and ((occ >> 3) & 1) != c and (not fog or vis[diag] == 1):
					_add_pawn_move(src, diag, c, 0, out)
		return
	if nr1_ok:
		var one := (d << 6) | (nr1 << 3) | f
		if cells[one] == 0:
			_add_pawn_move(src, one, c, 0, out)
			var nr2 := r + 2 * dir
			if unmoved and r == start and nr2 >= 0 and nr2 < 8:
				var two := (d << 6) | (nr2 << 3) | f
				if cells[two] == 0:
					_add_pawn_move(src, two, c, 0, out)
		for df in DF2:
			var nf: int = f + df
			if nf >= 0 and nf < 8:
				var diag := (d << 6) | (nr1 << 3) | nf
				var occ := cells[diag]
				if occ != 0:
					if ((occ >> 3) & 1) != c:
						_add_pawn_move(src, diag, c, 0, out)
				elif ep == diag:
					_add_pawn_move(src, diag, c, PV.MF_EP, out)
		if d == 1:
			_pawn_cross_capture(src, (pocket << 6) | (nr1 << 3) | f, c, out)
			_pawn_cross_capture(src, (enemy << 6) | (nr1 << 3) | f, c, out)
		else:
			_pawn_cross_capture(src, (1 << 6) | (nr1 << 3) | f, c, out)
	# stepping sideways through the dimensions
	if d == 1:
		for td in [pocket, enemy]:
			var s1: int = (td << 6) | (r << 3) | f
			if cells[s1] == 0:
				out.append(PV.mv(src, s1))
				if unmoved and r == start and nr1_ok:
					var s2: int = (td << 6) | (nr1 << 3) | f
					if cells[s2] == 0:
						out.append(PV.mv(src, s2))
	elif d == pocket:
		var ys := (1 << 6) | (r << 3) | f
		if cells[ys] == 0:
			_add_pawn_move(src, ys, c, 0, out)
			if unmoved and r == start and nr1_ok:
				var ys2 := (1 << 6) | (nr1 << 3) | f
				if cells[ys2] == 0:
					_add_pawn_move(src, ys2, c, 0, out)


func _gen_knight(src: int, out: PackedInt32Array) -> void:
	var c := (cells[src] >> 3) & 1
	var targets: PackedInt32Array = PV.knight_targets()[src]
	for dst in targets:
		var occ := cells[dst]
		if occ == 0 or ((occ >> 3) & 1) != c:
			out.append(PV.mv(src, dst))


func _gen_king(src: int, out: PackedInt32Array) -> void:
	if (src >> 6) != 1:
		return
	var p := cells[src]
	var c := (p >> 3) & 1
	var f := src & 7
	var r := (src >> 3) & 7
	for df in range(-1, 2):
		for dr in range(-1, 2):
			if df == 0 and dr == 0:
				continue
			var nf := f + df
			var nr := r + dr
			if nf < 0 or nf > 7 or nr < 0 or nr > 7:
				continue
			var dst := 64 + nr * 8 + nf
			var occ := cells[dst]
			if occ == 0 or ((occ >> 3) & 1) != c:
				out.append(PV.mv(src, dst))
	var home := 7 * c
	if (p & PV.F_MOVED) == 0 and f == 4 and r == home:
		var base := 64 + home * 8
		var rook_tag := PV.ROOK | (c << 3)
		var kr := cells[base + 7]
		if (kr & 15) == rook_tag and (kr & PV.F_MOVED) == 0 and cells[base + 5] == 0 and cells[base + 6] == 0:
			out.append(PV.mv(src, base + 6, 0, PV.MF_CASTLE_K))
		var qr := cells[base]
		if (qr & 15) == rook_tag and (qr & PV.F_MOVED) == 0 and cells[base + 1] == 0 and cells[base + 2] == 0 and cells[base + 3] == 0:
			out.append(PV.mv(src, base + 2, 0, PV.MF_CASTLE_Q))


func _gen_slider(src: int, rook: bool, bishop: bool, out: PackedInt32Array) -> void:
	var p := cells[src]
	var c := (p >> 3) & 1
	var d := src >> 6
	var f := src & 7
	var r := (src >> 3) & 7
	var lo := 0 if rook else 4
	var hi := 8 if bishop else 4
	for k in range(lo, hi):
		var stepf: int = DX[k]
		var stepr: int = DY[k]
		var nf := f + stepf
		var nr := r + stepr
		while nf >= 0 and nf < 8 and nr >= 0 and nr < 8:
			var dst := (d << 6) | (nr << 3) | nf
			var occ := cells[dst]
			if occ == 0:
				out.append(PV.mv(src, dst))
			else:
				if ((occ >> 3) & 1) != c:
					out.append(PV.mv(src, dst))
				break
			nf += stepf
			nr += stepr
	# Step between planes. Y reaches both pockets; an own-pocket piece only goes back to Y;
	# a piece in the enemy pocket is stuck there; X and Z never connect directly.
	var own := c * 2
	var t1 := -1
	var t2 := -1
	if d == 1:
		t1 = own
		t2 = 2 - own
	elif d == own:
		t1 = 1
	for td in [t1, t2]:
		if td < 0:
			continue
		if rook:
			var dst: int = (td << 6) | (r << 3) | f
			var occ := cells[dst]
			if occ == 0 or ((occ >> 3) & 1) != c:
				out.append(PV.mv(src, dst))
		if bishop:
			for k in 4:
				var nf: int = f + DX[k]
				var nr: int = r + DY[k]
				if nf < 0 or nf > 7 or nr < 0 or nr > 7:
					continue
				var dst2: int = (td << 6) | (nr << 3) | nf
				var occ2 := cells[dst2]
				if occ2 == 0 or ((occ2 >> 3) & 1) != c:
					out.append(PV.mv(src, dst2))


# ------------------------------------------------------------ apply/undo
func _save(i: int) -> void:
	_undo.append(i)
	_undo.append(cells[i])


## Applies a move without checking it. Does NOT flip the turn. Returns the captured piece (0 = none).
## Call undo() to take it back (only the most recent apply_raw can be undone).
func apply_raw(m: int) -> int:
	var from := m & 255
	var to := (m >> 8) & 255
	var promo := (m >> 16) & 15
	var fl := (m >> 20) & 15
	var p := cells[from]
	var c := (p >> 3) & 1
	_undo.clear()
	_undo_ep = ep
	_save(from)
	_save(to)
	var captured := cells[to]
	if fl & PV.MF_EP:
		var cap_sq := to - (8 - 16 * c)
		_save(cap_sq)
		captured = cells[cap_sq]
		cells[cap_sq] = 0
	var np := p | PV.F_MOVED
	if promo != 0:
		np = PV.make(promo, c) | PV.F_MOVED
	cells[from] = 0
	cells[to] = np
	if fl & (PV.MF_CASTLE_K | PV.MF_CASTLE_Q):
		var rf := PV.castle_rook_from(m)
		var rt := PV.castle_rook_to(m)
		_save(rf)
		_save(rt)
		var rp := cells[rf]
		cells[rf] = 0
		cells[rt] = rp | PV.F_MOVED
	ep = -1
	if (p & 7) == PV.PAWN and absi(to - from) == 16:
		ep = (from + to) >> 1
	return captured


func undo() -> void:
	var i := _undo.size() - 2
	while i >= 0:
		cells[_undo[i]] = _undo[i + 1]
		i -= 2
	ep = _undo_ep


# ---------------------------------------------------------------- legality
func _is_legal(m: int, me: int) -> bool:
	var fl := (m >> 20) & 15
	var opp := 1 - me
	if fl & (PV.MF_CASTLE_K | PV.MF_CASTLE_Q):
		# Castling: not out of check, not through check (landing square is tested below).
		var from := m & 255
		if is_attacked(opp, from):
			return false
		var mid := from + 1 if (fl & PV.MF_CASTLE_K) else from - 1
		if is_attacked(opp, mid):
			return false
	var cap := apply_raw(m)
	var ok := true
	if (cap & 7) != PV.KING:   # capturing the king always ends the game
		var ks := king_square(me)
		ok = ks >= 0 and not is_attacked(opp, ks)
	undo()
	return ok


## Legal moves for the piece on `src` (any colour; frozen pieces return nothing).
func legal_from(src: int, out: PackedInt32Array) -> void:
	var p := cells[src]
	if p == 0 or (p & PV.FROZEN_MASK) != 0:
		return
	var me := (p >> 3) & 1
	var tmp := PackedInt32Array()
	gen_moves(src, tmp)
	for m in tmp:
		if _is_legal(m, me):
			out.append(m)


func legal_moves(color: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var want := color << 3
	var ks := king_square(color)
	if ks < 0:
		for i in PV.SQUARES:
			var p0 := cells[i]
			if p0 != 0 and (p0 & 8) == want:
				legal_from(i, out)
		return out
	var in_check := is_attacked(1 - color, ks)
	# When not in check, a non-king move can only expose the king by moving the first
	# friendly blocker on a ray to an enemy slider (or by en passant, handled below).
	var shield := {}
	if not in_check:
		for k in 8:
			var dx: int = DX[k]
			var dy: int = DY[k]
			var nf: int = (ks & 7) + dx
			var nr: int = ((ks >> 3) & 7) + dy
			var first_own := -1
			while nf >= 0 and nf < 8 and nr >= 0 and nr < 8:
				var sq := 64 | (nr << 3) | nf
				var pc := cells[sq]
				if pc != 0:
					if first_own < 0:
						if (pc & 8) == want:
							first_own = sq
						else:
							break
					else:
						if (pc & 8) != want:
							var pt := pc & 7
							if k < 4:
								if pt == PV.ROOK or pt == PV.QUEEN:
									shield[first_own] = true
							elif pt == PV.BISHOP or pt == PV.QUEEN:
								shield[first_own] = true
						break
				nf += dx
				nr += dy
	var tmp := PackedInt32Array()
	for i in PV.SQUARES:
		var p := cells[i]
		if p == 0 or (p & 8) != want or (p & PV.FROZEN_MASK) != 0:
			continue
		var t := p & 7
		tmp.clear()
		gen_moves(i, tmp)
		if t == PV.KING or in_check or shield.has(i):
			for m in tmp:
				if _is_legal(m, color):
					out.append(m)
		else:
			for m in tmp:
				if (PV.mv_flags(m) & PV.MF_EP) != 0:
					if _is_legal(m, color):
						out.append(m)
				else:
					out.append(m)
	return out


func has_legal_move(color: int) -> bool:
	var want := color << 3
	var tmp := PackedInt32Array()
	for i in PV.SQUARES:
		var p := cells[i]
		if p != 0 and (p & 8) == want and (p & PV.FROZEN_MASK) == 0:
			tmp.clear()
			gen_moves(i, tmp)
			for m in tmp:
				if _is_legal(m, color):
					return true
	return false


## Why can't the piece on `src` go to `dst`? Returns a human readable reason.
func explain_illegal(src: int, dst: int) -> String:
	var p := cells[src]
	if p == 0:
		return Loc.t("ERR_NO_PIECE")
	var me := (p >> 3) & 1
	var t := p & 7
	if (p & PV.FROZEN_MASK) != 0:
		return Loc.t("ERR_FROZEN", [PV.type_name(t)])
	var occ := cells[dst]
	if occ != 0 and ((occ >> 3) & 1) == me:
		return Loc.t("ERR_OWN_PIECE")
	var sd := src >> 6
	var td := dst >> 6
	if t != PV.KNIGHT and sd != td:
		if (sd == 0 and td == 2) or (sd == 2 and td == 0):
			return Loc.t("ERR_XZ_JUMP")
		if sd == PV.enemy_pocket(me):
			return Loc.t("ERR_STUCK_ENEMY_POCKET")
	if t == PV.PAWN and sd == PV.enemy_pocket(me) and td == sd and fog:
		var dir := 1 - 2 * me
		var f_ok := absi((dst & 7) - (src & 7)) == 1 and ((dst >> 3) & 7) == ((src >> 3) & 7) + dir
		if f_ok and cells[dst] != 0 and ((cells[dst] >> 3) & 1) != me and visible_mask(me)[dst] == 0:
			return Loc.t("ERR_PAWN_ENEMY_FOG")
	var tmp := PackedInt32Array()
	gen_moves(src, tmp)
	for m in tmp:
		if PV.mv_to(m) == dst:
			if is_check(me):
				return Loc.t("ERR_KING_IN_CHECK")
			return Loc.t("ERR_EXPOSE_KING")
	if t == PV.KING and (src >> 6) == 1 and (dst >> 6) == 1 and absi((dst & 7) - (src & 7)) == 2 and ((dst >> 3) & 7) == ((src >> 3) & 7):
		if is_check(me):
			return Loc.t("ERR_CASTLE_OUT_OF_CHECK")
		return Loc.t("ERR_CASTLE_PATH")
	return Loc.t("ERR_CANT_MOVE", [PV.type_name(t)])


# ------------------------------------------------------------------ vision
## 1 for every square the `viewer` can see, 0 for hidden squares (fog of war).
func visible_mask(viewer: int) -> PackedByteArray:
	var vis := PackedByteArray()
	vis.resize(PV.SQUARES)
	var own := viewer * 2
	var enemy := 2 - own
	for i in range(64, 128):
		vis[i] = 1
	for i in range(own * 64, own * 64 + 64):
		vis[i] = 1
	var has_knight := false
	for i in range(enemy * 64, enemy * 64 + 64):
		var p := cells[i]
		if p != 0 and ((p >> 3) & 1) == viewer and (p & 7) == PV.KNIGHT:
			has_knight = true
			break
	if has_knight:
		for i in range(enemy * 64, enemy * 64 + 64):
			vis[i] = 1
	else:
		var kt := PV.knight_targets()
		for i in PV.SQUARES:
			var p := cells[i]
			if p == 0 or ((p >> 3) & 1) != viewer:
				continue
			var t := p & 7
			if t == PV.KNIGHT:
				var targets: PackedInt32Array = kt[i]
				for dst in targets:
					if (dst >> 6) == enemy:
						var occ := cells[dst]
						if occ == 0 or ((occ >> 3) & 1) != viewer:
							vis[dst] = 1
			elif (i >> 6) == enemy:
				vis[i] = 1
				if t == PV.PAWN:
					# a pawn in the enemy pocket sees the square straight ahead of it
					var pawn_r := (i >> 3) & 7
					var pawn_nr := pawn_r + 1 - 2 * viewer
					if pawn_nr >= 0 and pawn_nr < 8:
						vis[(enemy << 6) | (pawn_nr << 3) | (i & 7)] = 1
				if t == PV.ROOK or t == PV.QUEEN or t == PV.BISHOP:
					var lo := 4 if t == PV.BISHOP else 0
					var hi := 4 if t == PV.ROOK else 8
					var f := i & 7
					var r := (i >> 3) & 7
					for k in range(lo, hi):
						var nf: int = f + DX[k]
						var nr: int = r + DY[k]
						while nf >= 0 and nf < 8 and nr >= 0 and nr < 8:
							var dst2 := (enemy << 6) | (nr << 3) | nf
							vis[dst2] = 1
							if cells[dst2] != 0:
								break
							nf += DX[k]
							nr += DY[k]
		# From the neutral plane, every enemy-pocket square a piece can legally
		# move into is revealed to its owner.
		for i in range(64, 128):
			var p3 := cells[i]
			if p3 == 0 or ((p3 >> 3) & 1) != viewer or (p3 & PV.FROZEN_MASK) != 0:
				continue
			var moves := PackedInt32Array()
			gen_moves(i, moves)
			for m in moves:
				var dst3 := PV.mv_to(m)
				if (dst3 >> 6) == enemy and _is_legal(m, viewer):
					vis[dst3] = 1
	# Whatever is giving check is always visible.
	var ks := king_square(viewer)
	if ks >= 0:
		var want := (1 - viewer) << 3
		for i in PV.SQUARES:
			var p2 := cells[i]
			if p2 != 0 and (p2 & 8) == want and piece_hits(i, ks):
				vis[i] = 1
	return vis
