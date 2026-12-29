class_name BoardView
extends Control
## Draws one local game: the red X pocket, the neutral Y plane and the blue Z pocket stacked
## top to bottom, with every highlight (selection, reachable squares, captures, cross-board
## targets, rift alerts, fog). It only draws and answers square hit-tests; BoardViewport
## routes clicks, hover and view gestures to it.

## Piece art comes from PieceIcons (the 2D piece style picked in Settings).
const FONT_DISPLAY: FontFile = preload("res://assets/fonts/YatraOne-Regular.ttf")
const FONT_BOLD: FontFile = FONT_DISPLAY
const FONT_SEMI: FontFile = FONT_DISPLAY

const FRAME_W := 6.0              # border drawn around each 8x8 plane
const GAP := 4.0                 # visual gap between the stacked planes
const EDGE_PAD := 2.0            # gap between the outer frames and the panel edge
const SLAB_H := 4.0              # visible slab thickness under each plane
const MIN_CELL := 10.0
const PLANE_LETTERS := ["X", "Y", "Z"]
const PLANE_NAME_KEYS := ["PLANE_X_NAME", "PLANE_Y_NAME", "PLANE_Z_NAME"]
const INK := Color("#140c0a")
const PLANE_NAME_SECONDS := 10.0
const STRIP_GUTTER := 46.0         # left gutter of a multi-board strip holding the one X/Y/Z badge column

# ---- state, set by game.gd then refresh() ----
var game: PVGame
var board_override: PVBoard = null     # a preview board (time travel) instead of the live one
var viewer := 0                         # colour whose fog applies; -1 sees everything
var flip := false                       # true = Black's point of view
var compact := false                    # multi-board strip: boards touch, only badges in the strip gutter
var strip_gutter := 0.0                 # compact only: left gutter reserved for the strip's one badge column
var selected := -1
var focused := -1
var targets := PackedByteArray()        # per square: 0 none, 1 reachable, 2 capture
var rift := PackedInt32Array()          # Y squares alerted by a rift
var hover := -1

var _show_plane_names := true
var _names_reserved := false
var _vis := PackedByteArray()
var _fog := false
var _rects: Array[Rect2] = [Rect2(), Rect2(), Rect2()]
var _cells: Array[float] = [0.0, 0.0, 0.0]
var _frame_styles := {}
var bottom_reserve := 0.0   # optional space kept clear below the boards (0 in the zoomable stage)


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # BoardViewport handles all pointer/touch input
	resized.connect(_on_resized)
	set_process(false)
	# The plane names ("White's pocket", "Neutral plane", "Black's pocket") are an
	# orientation aid: show them for ten seconds after the board opens, then hide them.
	var timer := get_tree().create_timer(PLANE_NAME_SECONDS)
	timer.timeout.connect(_hide_plane_names)


func _hide_plane_names() -> void:
	if not _show_plane_names:
		return
	_show_plane_names = false
	queue_redraw()


## Width of one touching board column for a multi-board strip, given the panel height
## and the space reserved at the bottom. Keeps every board at the same cell size.
static func compact_width_for(panel_h: float, p_bottom_reserve: float) -> float:
	var pad := FRAME_W
	var g := 2.0 * FRAME_W + GAP
	var h := panel_h - p_bottom_reserve
	var u := floorf(maxf(MIN_CELL, (h - 2.0 * pad - 2.0 * g - SLAB_H) / 24.0))
	var plane := 8.0 * u
	return plane + 2.0 * pad


func _on_resized() -> void:
	queue_redraw()


## Stacks the red X pocket, neutral Y plane and blue Z pocket in one vertical column,
## using the full height of the panel to make the squares as large as possible.
func _compute() -> void:
	var w := maxf(0.0, size.x)
	var h := maxf(0.0, size.y - bottom_reserve)
	if w <= 0.0 or h <= 0.0:
		return
	var g := 2.0 * FRAME_W + GAP
	var pad := FRAME_W if compact else FRAME_W + EDGE_PAD + 2.0
	# In a multi-board strip only the leftmost board has a gutter on its left; it holds the
	# strip's single permanent X/Y/Z badge column and the other boards touch it directly.
	var ox := strip_gutter if compact else 0.0
	var avail_w := maxf(0.0, w - ox)
	var u := floorf(maxf(MIN_CELL, minf((avail_w - 2.0 * pad) / 8.0, (h - 2.0 * pad - 2.0 * g - SLAB_H) / 24.0)))
	var plane := 8.0 * u
	var foot_w := plane + 2.0 * pad
	var foot_h := 3.0 * plane + 2.0 * g + 2.0 * pad + SLAB_H
	var bx: float
	if compact:
		bx = ox + floorf((avail_w - foot_w) * 0.5) + pad
		_names_reserved = false
	else:
		# Single board: the X/Y/Z badges sit permanently at the left of the board. The plane
		# names (orientation aid for the first 10 s) share that column; centre the whole
		# group (names + badges + board) in the stage, keeping the badges fully on screen.
		var names_w := 0.0
		for key in PLANE_NAME_KEYS:
			names_w = maxf(names_w, FONT_SEMI.get_string_size(Loc.t(key), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
		_names_reserved = w >= 480.0
		var name_span := (names_w + 8.0) if _names_reserved else 0.0
		var badge_span := 28.0 + 10.0
		var group_w := name_span + badge_span + foot_w
		var badge_x := maxf(4.0, floorf((w - group_w) * 0.5) + name_span)
		bx = badge_x + badge_span + FRAME_W
	var by := floorf((h - foot_h) * 0.5) + pad
	var step := plane + g
	for d in 3:
		_cells[d] = u
		_rects[d] = Rect2(bx, by + d * step, plane, plane)


func refresh() -> void:
	if game == null:
		return
	var b := board_override if board_override != null else game.board
	_fog = viewer >= 0 and game.rules.flag("fog_of_war")
	if _fog:
		_vis = b.visible_mask(viewer)
	set_process(not rift.is_empty() and bool(App.settings.get("animations", true)))
	queue_redraw()


func _process(_delta: float) -> void:
	queue_redraw()   # only runs while a rift alert is pulsing


func sq_visible(sq: int) -> bool:
	return not _fog or _vis[sq] == 1


# --------------------------------------------------------------- geometry
func _cell_pos(d: int, f: int, r: int) -> Vector2:
	var col := 7 - f if flip else f
	var row := r if flip else 7 - r
	var cs: float = _cells[d]
	var rect: Rect2 = _rects[d]
	return rect.position + Vector2(col * cs, row * cs)


func _square_at(p: Vector2) -> int:
	for d in 3:
		var rect: Rect2 = _rects[d]
		if rect.has_point(p):
			var cs: float = _cells[d]
			var col := int((p.x - rect.position.x) / cs)
			var row := int((p.y - rect.position.y) / cs)
			var f := 7 - col if flip else col
			var r := row if flip else 7 - row
			return PV.sq(d, clampi(f, 0, 7), clampi(r, 0, 7))
	return -1


## Square under a point given in this BoardView's local coordinates (-1 when none).
## Public entry point for BoardViewport, which maps the pointer through the zoom/pan transform.
func square_at(p: Vector2) -> int:
	_compute()
	return _square_at(p)


## Highlighted hover square, driven by BoardViewport (not by the view's own input handling).
func set_hover(sq: int) -> void:
	if hover == sq:
		return
	hover = sq
	queue_redraw()


# ---------------------------------------------------------------- drawing
func _draw() -> void:
	if game == null:
		return
	_compute()
	var b := board_override if board_override != null else game.board
	var t := Time.get_ticks_msec() * 0.001
	for d in 3:
		_draw_plane(d, b, t)


func _frame_style(d: int) -> StyleBoxFlat:
	if not _frame_styles.has(d):
		var glow: Color = UITheme.GLOW[d]
		var s := StyleBoxFlat.new()
		s.bg_color = UITheme.FRAME[d]
		s.set_corner_radius_all(11)
		s.border_color = Color(glow.r, glow.g, glow.b, 0.85)
		s.set_border_width_all(2)
		s.shadow_color = Color(glow.r, glow.g, glow.b, 0.42)
		s.shadow_size = 9
		_frame_styles[d] = s
	return _frame_styles[d]


func _draw_plane(d: int, b: PVBoard, t: float) -> void:
	var rect: Rect2 = _rects[d]
	var cs: float = _cells[d]
	if cs <= 0.0:
		return
	var glow: Color = UITheme.GLOW[d]
	var frame_rect := rect.grow(FRAME_W)
	# slab thickness under the plane, like the raised boards in the artwork
	var slab_rect := Rect2(frame_rect.position + Vector2(0.0, SLAB_H), frame_rect.size)
	draw_style_box(UITheme.box(UITheme.SLAB[d], 11, Color(glow.r, glow.g, glow.b, 0.35), 1, 0, 0), slab_rect)
	# dark frame with a soft glow in the plane's colour
	draw_style_box(_frame_style(d), frame_rect)

	var preview := board_override != null
	var anim_on := bool(App.settings.get("animations", true))
	for r in 8:
		for f in 8:
			var sq := PV.sq(d, f, r)
			var pos := _cell_pos(d, f, r)
			var cr := Rect2(pos, Vector2(cs, cs))
			var center := pos + Vector2(cs, cs) * 0.5
			var hidden := _fog and _vis[sq] == 0
			var col: Color = UITheme.LIGHT[d] if ((f + r) & 1) == 1 else UITheme.DARK[d]
			if hidden:
				col = col.darkened(0.66)
			draw_rect(cr, col)
			# thin ink grid line, like the painted boards
			draw_rect(cr, Color(INK.r, INK.g, INK.b, 0.34), false, 1.0)
			if hidden:
				draw_line(pos + Vector2(cs * 0.2, cs * 0.8), pos + Vector2(cs * 0.8, cs * 0.2), Color(1, 1, 1, 0.09), 1.5)
			# ---- translucent fills under the piece
			if not preview and (sq == game.last_from or sq == game.last_to):
				draw_rect(cr, Color(UITheme.HL_LAST.r, UITheme.HL_LAST.g, UITheme.HL_LAST.b, 0.20))
			if sq == hover:
				draw_rect(cr, Color(1, 1, 1, 0.11))
			if sq < targets.size():
				var k := targets[sq]
				if k == 1:
					draw_rect(cr, Color(1.0, 0.82, 0.5, 0.20))
				elif k == 2:
					draw_rect(cr, Color(1.0, 0.42, 0.48, 0.18))
			if d == 1 and rift.has(sq):
				var a := 0.5 + 0.5 * sin(t * 5.0) if anim_on else 0.8
				draw_rect(cr, Color(UITheme.HL_RIFT.r, UITheme.HL_RIFT.g, UITheme.HL_RIFT.b, 0.12 + 0.12 * a))
			if sq == selected:
				draw_rect(cr, Color(UITheme.HL_SELECT.r, UITheme.HL_SELECT.g, UITheme.HL_SELECT.b, 0.26))
			# ---- the piece
			if not hidden:
				var p := b.cells[sq]
				if p != 0:
					_draw_piece(center, cs, p)
			# ---- markers above the piece so captures and targets stay readable
			if sq < targets.size():
				var k2 := targets[sq]
				if k2 == 1:
					var rad := cs * 0.165
					draw_circle(center, rad + cs * 0.055, INK)
					draw_circle(center, rad, UITheme.HL_MOVE)
				elif k2 == 2:
					var rr := cs * 0.40
					draw_arc(center, rr, 0.0, TAU, 32, INK, maxf(3.0, cs * 0.13), true)
					draw_arc(center, rr, 0.0, TAU, 32, UITheme.HL_CAPTURE, maxf(1.8, cs * 0.065), true)
			if sq == selected:
				var sr := cr.grow(-cs * 0.055)
				draw_rect(sr, INK, false, maxf(4.0, cs * 0.13))
				draw_rect(sr, UITheme.HL_SELECT, false, maxf(2.0, cs * 0.065))
			if d == 1 and rift.has(sq):
				var a2 := 0.55 + 0.45 * sin(t * 5.0) if anim_on else 1.0
				var rr2 := cr.grow(-cs * 0.08)
				draw_rect(rr2, INK, false, maxf(3.5, cs * 0.10))
				draw_rect(rr2, Color(UITheme.HL_RIFT.r, UITheme.HL_RIFT.g, UITheme.HL_RIFT.b, a2), false, maxf(2.0, cs * 0.055))
			if sq == focused and sq != selected:
				var fr := cr.grow(-cs * 0.09)
				draw_rect(fr, INK, false, maxf(3.5, cs * 0.10))
				draw_rect(fr, UITheme.HL_FOCUS, false, maxf(2.0, cs * 0.055))
	_draw_plane_badge(d, frame_rect, glow)


## Glowing letter badge (X / Y / Z), permanent in the column left of the leftmost board;
## the plane name beside it is an orientation aid shown only for the first 10 s.
func _draw_plane_badge(d: int, frame_rect: Rect2, glow: Color) -> void:
	var bs := 28.0
	var bx := frame_rect.position.x - bs - 10.0
	if bx < 4.0:
		return
	var by := frame_rect.position.y + (frame_rect.size.y - bs) * 0.5
	var badge := Rect2(bx, by, bs, bs)
	draw_style_box(UITheme.box(UITheme.FRAME[d], 8, Color(glow.r, glow.g, glow.b, 0.9), 1.5, 0, 0), badge)
	var letter: String = PLANE_LETTERS[d]
	var fs := 17
	var lw := FONT_DISPLAY.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var asc := FONT_DISPLAY.get_ascent(fs)
	var desc := FONT_DISPLAY.get_descent(fs)
	draw_string(FONT_DISPLAY, Vector2(bx + (bs - lw) * 0.5, by + (bs + asc - desc) * 0.5), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, glow)
	if compact or not _names_reserved or not _show_plane_names:
		return
	var label := Loc.t(PLANE_NAME_KEYS[d])
	var max_w := bx - 8.0
	if max_w > 60.0:
		var lfs := 13
		draw_string(FONT_SEMI, Vector2(0.0, by + bs * 0.5 + 5.0), label, HORIZONTAL_ALIGNMENT_RIGHT, max_w, lfs, Color(UITheme.MUTED.r, UITheme.MUTED.g, UITheme.MUTED.b, 0.92))


func _piece_sprite_column(p: int) -> int:
	match p & 7:
		PV.PAWN:
			return 0
		PV.KNIGHT:
			return 1
		PV.BISHOP:
			return 2 if (p & PV.F_TT) != 0 else 3
		PV.ROOK:
			return 4 if (p & PV.F_SP) != 0 else 5
		PV.QUEEN:
			var temporal := (p & PV.F_TT) != 0
			var spatial := (p & PV.F_SP) != 0
			if temporal and spatial:
				return 6
			if temporal:
				return 7
			if spatial:
				return 8
			return 9
		PV.KING:
			return 10
	return 0


func _draw_piece(center: Vector2, cs: float, p: int) -> void:
	var color := (p >> 3) & 1
	var col := _piece_sprite_column(p)
	var sprite: Texture2D = PieceIcons.texture(color == PV.BLACK, col)
	var draw_size := Vector2(cs * 0.98, cs * 0.98)
	if sprite != null:
		draw_texture_rect(sprite, Rect2(center - draw_size * 0.5, draw_size), false)
	if (p & PV.FROZEN_MASK) != 0:
		draw_circle(center, cs * 0.44, Color(0.56, 0.83, 1.0, 0.26))
		draw_arc(center, cs * 0.44, 0.0, TAU, 28, Color(0.7, 0.92, 1.0, 0.95), maxf(2.0, cs * 0.06), true)
