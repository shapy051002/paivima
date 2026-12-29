class_name PV
extends RefCounted
## Shared constants and helpers for the Paivima rules engine.
##
## A SQUARE is one int:  dim * 64 + rank * 8 + file   (0..191)
##   dim 0 = X (white pocket, red), 1 = Y (neutral host plane), 2 = Z (black pocket, blue)
## A PIECE is one int (0 = empty):
##   bits 0-2 type, bit 3 colour (1 = black), then flag bits below.
## A MOVE is one int:  from | to << 8 | promotion << 16 | flags << 20

const WHITE := 0
const BLACK := 1

const DIM_X := 0
const DIM_Y := 1
const DIM_Z := 2

const PAWN := 1
const KNIGHT := 2
const BISHOP := 3
const ROOK := 4
const QUEEN := 5
const KING := 6

const COLOR_BIT := 8
const F_MOVED := 16
const F_TT := 32            # still has time-travel power
const F_SP := 64            # still has spatial potency
const FROZEN_SHIFT := 7
const FROZEN_MASK := 0x7F80 # 8 bits: own turns left frozen

const SQUARES := 192

const MF_EP := 1
const MF_CASTLE_K := 2
const MF_CASTLE_Q := 4

const TYPE_KEYS := ["", "PIECE_PAWN", "PIECE_KNIGHT", "PIECE_BISHOP", "PIECE_ROOK", "PIECE_QUEEN", "PIECE_KING"]
const TYPE_LETTERS := " PNBRQK"

static var _knight_targets: Array = []


# ---------------------------------------------------------------- squares
static func sq(d: int, f: int, r: int) -> int:
	return d * 64 + r * 8 + f


static func sq_name(i: int) -> String:
	return "%s%s%d" % ["XYZ"[i >> 6], "abcdefgh"[i & 7], ((i >> 3) & 7) + 1]


static func sq_parse(s: String) -> int:
	if s.length() != 3:
		return -1
	var d := "XYZ".find(s[0].to_upper())
	var f := "abcdefgh".find(s[1].to_lower())
	var r := "12345678".find(s[2])
	if d < 0 or f < 0 or r < 0:
		return -1
	return sq(d, f, r)


# ----------------------------------------------------------------- pieces
static func make(type: int, color: int) -> int:
	return type | (color << 3) | F_TT | F_SP


static func ptype(p: int) -> int:
	return p & 7


static func pcolor(p: int) -> int:
	return (p >> 3) & 1


static func frozen_turns(p: int) -> int:
	return (p & FROZEN_MASK) >> FROZEN_SHIFT


static func color_name(c: int) -> String:
	return Loc.t("COLOR_WHITE" if c == WHITE else "COLOR_BLACK")


static func type_name(t: int) -> String:
	if t <= 0 or t >= TYPE_KEYS.size():
		return ""
	return Loc.t(TYPE_KEYS[t])


static func own_pocket(color: int) -> int:
	return color * 2


static func enemy_pocket(color: int) -> int:
	return 2 - color * 2


# ------------------------------------------------------------------ moves
static func mv(from_sq: int, to_sq: int, promo := 0, flags := 0) -> int:
	return from_sq | (to_sq << 8) | (promo << 16) | (flags << 20)


static func mv_from(m: int) -> int:
	return m & 255


static func mv_to(m: int) -> int:
	return (m >> 8) & 255


static func mv_promo(m: int) -> int:
	return (m >> 16) & 15


static func mv_flags(m: int) -> int:
	return (m >> 20) & 15


## Square the castling rook lands on (or -1 if the move is not castling).
static func castle_rook_to(m: int) -> int:
	var fl := mv_flags(m)
	if fl & MF_CASTLE_K:
		return mv_from(m) + 1
	if fl & MF_CASTLE_Q:
		return mv_from(m) - 1
	return -1


static func castle_rook_from(m: int) -> int:
	var fl := mv_flags(m)
	if fl & MF_CASTLE_K:
		return mv_from(m) + 3
	if fl & MF_CASTLE_Q:
		return mv_from(m) - 4
	return -1


static func mv_uci(m: int) -> String:
	var s := sq_name(mv_from(m)) + sq_name(mv_to(m))
	var pr := mv_promo(m)
	if pr != 0:
		s += "=" + TYPE_LETTERS[pr]
	return s


# ---------------------------------------------------------------- tables
## For every square, every square a knight could jump to (three axes: dim, file, rank).
static func knight_targets() -> Array:
	if _knight_targets.is_empty():
		var table: Array = []
		for i in SQUARES:
			var list := PackedInt32Array()
			var base := [i >> 6, i & 7, (i >> 3) & 7]
			for a in 3:
				for b in 3:
					if a == b:
						continue
					for sa in [-2, 2]:
						for sb in [-1, 1]:
							var c := base.duplicate()
							c[a] += sa
							c[b] += sb
							if c[0] >= 0 and c[0] < 3 and c[1] >= 0 and c[1] < 8 and c[2] >= 0 and c[2] < 8:
								list.append(c[0] * 64 + c[2] * 8 + c[1])
			table.append(list)
		_knight_targets = table
	return _knight_targets
