class_name PieceIcons
extends RefCounted
## Resolves the 2D piece art drawn by BoardView from the 2D piece style chosen in Settings.
##
## Sets:
##  - "standard" (default): res://assets/standard/standard_2d_icons.jpg, a 6 x 2 sheet
##    (columns King, Queen, Bishop, Knight, Rook, Pawn; top row White outline, bottom row
##    Black filled) with a baked checkerboard background. The background is keyed out when
##    the sheet is loaded: the outline row gets a marble fill, the filled row keeps its
##    marble details, and every piece keeps its relative size and baseline.
##  - "indic": the 22 hand-drawn icons under res://assets/pieces/minimal/indic/.
##  - "custom": a user image laid out as 11 columns x 4 rows (the layout of the original
##    sprites r0..r3): columns c0..c10 = pawn, knight, bishop (temporal), bishop, rook
##    (spatial), rook, queen (both), queen (temporal), queen (spatial), queen, king;
##    rows 1-2 are the two Black views, rows 3-4 the two White views. The game uses row 1
##    for Black and row 3 for White. Opaque images have their plain background keyed out.
##
## Textures are cached; `invalidate()` (called by App.apply_settings()) makes the next
## `texture()` call rebuild them.

const SET_STANDARD := "standard"
const SET_INDIC := "indic"
const SET_CUSTOM := "custom"
const SETS := [SET_STANDARD, SET_INDIC, SET_CUSTOM]

const STANDARD_SHEET := "res://assets/standard/standard_2d_icons.jpg"
const INDIC_DIR := "res://assets/pieces/minimal/indic/"
const INDIC_BLACK_DIR := "brown"
const INDIC_WHITE_DIR := "marble"
const INDIC_FILES := [
	"c0_pawn.png", "c1_knight.png", "c2_bishop_temporal.png", "c3_bishop.png",
	"c4_rook_spatial.png", "c5_rook.png", "c6_queen_both.png", "c7_queen_temporal.png",
	"c8_queen_spatial.png", "c9_queen.png", "c10_king.png",
]

const COLS := 11                   # playable columns c0..c10 of a sprite / indic / custom set
const ROWS := 4                    # custom sheet rows: 2 Black views + 2 White views
const CUSTOM_ROW_BLACK := 0
const CUSTOM_ROW_WHITE := 2
const CUSTOM_MAX_CELL := 256       # custom cells are downscaled to this many px

# Semantic column (0..10) -> column of the 6 x 2 standard sheet.
const _STD_COLUMN := [5, 3, 2, 2, 4, 4, 1, 1, 1, 1, 0]
const _STD_COLS := 6
const _STD_ROWS := 2
const _STD_MERGE_GAP := 8
const _BG_LUMA := 0.62             # standard sheet: brighter pixels are checker background
const _OUTLINE_PAD := 2
const _CANVAS_PAD := 10

const _INK := Color(0.110, 0.082, 0.071)
const _MARBLE := Color(0.961, 0.929, 0.875)
const _BG_TOL := 0.13              # custom opaque sheets: border colour key tolerance

static var _loaded_key := ""
static var _textures := {}
static var _last_error := ""
static var _built_with := ""


# ------------------------------------------------------------------ runtime API
## Forget the cached textures; the next `texture()` call rebuilds them from Settings.
static func invalidate() -> void:
	_loaded_key = ""
	_textures = {}


static func ensure_loaded() -> void:
	var set_id := _setting("piece_set", SET_STANDARD)
	var custom_path := _setting("piece_custom_path", "")
	var key := set_id + "|" + custom_path
	if key == _loaded_key and not _textures.is_empty():
		return
	_loaded_key = key
	var res := build_set(set_id, custom_path)
	_textures = {
		"black": res.get("black", []),
		"white": res.get("white", []),
	}
	_last_error = String(res.get("error", ""))
	_built_with = String(res.get("used", ""))


## Texture for one piece: `is_black` picks the colour, `col` is the semantic sprite column
## 0..10 (see BoardView._piece_sprite_column). Returns null only if no art loads at all.
static func texture(is_black: bool, col: int) -> Texture2D:
	ensure_loaded()
	var arr: Array = _textures.get("black" if is_black else "white", [])
	if arr.is_empty():
		return null
	return arr[clampi(col, 0, arr.size() - 1)] as Texture2D


## Empty when the piece art currently in use loaded from the selected set; otherwise a
## short English reason (the set fell back to the standard sheet).
static func last_error() -> String:
	ensure_loaded()
	return _last_error


static func built_with() -> String:
	ensure_loaded()
	return _built_with


static func _setting(key: String, fallback: String) -> String:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return fallback
	var app := tree.root.get_node_or_null("App")
	if app == null:
		return fallback
	var s: Dictionary = app.settings
	return String(s.get(key, fallback))


# ------------------------------------------------------------------ sheet builders
## Builds the textures for `set_id` without touching the cache. Returns
## {"black": Array[Texture2D] (11), "white": Array[Texture2D] (11), "error": String,
##  "used": String}. A failed custom sheet reports its error and falls back to standard.
static func build_set(set_id: String, custom_path: String = "") -> Dictionary:
	if set_id == SET_INDIC:
		var ind := _build_indic()
		if not (ind.get("black", []) as Array).is_empty():
			return {"black": ind["black"], "white": ind["white"], "error": "", "used": SET_INDIC}
		return _fallback("Indic icons could not be loaded.")
	if set_id == SET_CUSTOM:
		var cus := _build_custom(custom_path)
		if String(cus.get("error", "")) == "":
			return {"black": cus["black"], "white": cus["white"], "error": "", "used": SET_CUSTOM}
		return _fallback(String(cus.get("error", "Custom sheet unavailable.")))
	var std := _build_standard()
	if String(std.get("error", "")) == "":
		return {"black": std["black"], "white": std["white"], "error": "", "used": SET_STANDARD}
	return _fallback(String(std.get("error", "Standard sheet unavailable.")))


static func _fallback(reason: String) -> Dictionary:
	var ind := _build_indic()
	if not (ind.get("black", []) as Array).is_empty():
		return {"black": ind["black"], "white": ind["white"], "error": reason, "used": SET_INDIC}
	return {"black": [], "white": [], "error": "No 2D piece art could be loaded.", "used": ""}


static func _build_indic() -> Dictionary:
	var black: Array = []
	var white: Array = []
	for i in COLS:
		black.append(load(INDIC_DIR + INDIC_BLACK_DIR + "/" + INDIC_FILES[i]))
		white.append(load(INDIC_DIR + INDIC_WHITE_DIR + "/" + INDIC_FILES[i]))
	return {"black": black, "white": white}


## The default 6 x 2 sheet. Pieces are found by scanning the artwork (not fixed pixel
## boxes), cut out with a transparent background, and centred on a common square canvas
## with a shared baseline so every piece keeps its designed size.
static func _build_standard() -> Dictionary:
	var img := _load_image(STANDARD_SHEET)
	if img == null:
		return {"black": [], "white": [], "error": "Standard sheet could not be loaded."}
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	if w < _STD_COLS or h < _STD_ROWS * 2:
		return {"black": [], "white": [], "error": "Standard sheet is too small."}
	var lum := PackedFloat32Array()
	lum.resize(w * h)
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			lum[y * w + x] = c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
	var half := h / _STD_ROWS
	var cells: Array = []   # row 0 = White (outline) cells, row 1 = Black (filled) cells
	var max_dim := 0
	for row in _STD_ROWS:
		var y_lo := 0 if row == 0 else half
		var y_hi := half if row == 0 else h
		var spans := _find_spans(lum, w, y_lo, y_hi)
		if spans.size() != _STD_COLS:
			return {"black": [], "white": [], "error": "Standard sheet layout not recognised."}
		for sp in spans:
			var cell := _cut_outline_cell(img, lum, w, h, sp as Vector2i, y_lo, y_hi)
			max_dim = maxi(max_dim, maxi(cell.get_width(), cell.get_height()))
			cells.append(cell)
	var side := max_dim + _CANVAS_PAD
	var white_row: Array = []
	var black_row: Array = []
	for i in cells.size():
		var cell: Image = cells[i]
		var canvas := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
		var px := (side - cell.get_width()) / 2
		var py := side - _CANVAS_PAD - cell.get_height()
		canvas.blit_rect(cell, Rect2i(0, 0, cell.get_width(), cell.get_height()), Vector2i(px, py))
		canvas.generate_mipmaps()
		var tex := ImageTexture.create_from_image(canvas)
		if i < _STD_COLS:
			white_row.append(tex)
		else:
			black_row.append(tex)
	# Expand to semantic columns 0..10: bishop / rook / queen variants share the plain icon.
	var out_black: Array = []
	var out_white: Array = []
	for i in COLS:
		out_black.append(black_row[_STD_COLUMN[i]])
		out_white.append(white_row[_STD_COLUMN[i]])
	return {"black": out_black, "white": out_white, "error": ""}


static func _find_spans(lum: PackedFloat32Array, w: int, y_lo: int, y_hi: int) -> Array:
	var cols := PackedByteArray()
	cols.resize(w)
	for x in w:
		for y in range(y_lo, y_hi):
			if lum[y * w + x] < _BG_LUMA:
				cols[x] = 1
				break
	var raw: Array = []
	var start := -1
	for x in w:
		if cols[x] == 1:
			if start < 0:
				start = x
		elif start >= 0:
			raw.append(Vector2i(start, x))
			start = -1
	if start >= 0:
		raw.append(Vector2i(start, w))
	var merged: Array = []
	for sp in raw:
		if not merged.is_empty() and (sp as Vector2i).x - (merged[-1] as Vector2i).y < _STD_MERGE_GAP:
			var prev: Vector2i = merged[-1]
			merged[-1] = Vector2i(prev.x, (sp as Vector2i).y)
		else:
			merged.append(sp)
	return merged


## Crops one piece of the standard sheet and removes its checkerboard background:
## light pixels reachable from the cell border become transparent, ink stays ink (with a
## soft antialiased edge) and enclosed light pixels become marble (the body of the
## outline row, the detail lines of the filled row).
static func _cut_outline_cell(img: Image, lum: PackedFloat32Array, w: int, h: int, span: Vector2i, y_lo: int, y_hi: int) -> Image:
	var top := h
	var bottom := -1
	for x in range(span.x, span.y):
		for y in range(y_lo, y_hi):
			if lum[y * w + x] < _BG_LUMA:
				top = mini(top, y)
				bottom = maxi(bottom, y)
	if bottom < top:
		bottom = top
	var x0 := maxi(0, span.x - _OUTLINE_PAD)
	var x1 := mini(w, span.y + _OUTLINE_PAD)
	var y0 := maxi(0, top - _OUTLINE_PAD)
	var y1 := mini(h, bottom + 1 + _OUTLINE_PAD)
	var cw := x1 - x0
	var ch := y1 - y0
	var ext := PackedByteArray()
	ext.resize(cw * ch)
	var stack := PackedInt32Array()
	for xx in cw:
		for yy in [0, ch - 1]:
			var idx: int = yy * cw + xx
			if ext[idx] == 0 and lum[(y0 + yy) * w + (x0 + xx)] > _BG_LUMA:
				ext[idx] = 1
				stack.append(idx)
	for yy in ch:
		for xx in [0, cw - 1]:
			var idx2: int = yy * cw + xx
			if ext[idx2] == 0 and lum[(y0 + yy) * w + (x0 + xx)] > _BG_LUMA:
				ext[idx2] = 1
				stack.append(idx2)
	while not stack.is_empty():
		var i: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		var px := i % cw
		var py := i / cw
		if px > 0:
			var ni := i - 1
			if ext[ni] == 0 and lum[(y0 + py) * w + (x0 + px - 1)] > _BG_LUMA:
				ext[ni] = 1
				stack.append(ni)
		if px < cw - 1:
			var ni2 := i + 1
			if ext[ni2] == 0 and lum[(y0 + py) * w + (x0 + px + 1)] > _BG_LUMA:
				ext[ni2] = 1
				stack.append(ni2)
		if py > 0:
			var ni3 := i - cw
			if ext[ni3] == 0 and lum[(y0 + py - 1) * w + (x0 + px)] > _BG_LUMA:
				ext[ni3] = 1
				stack.append(ni3)
		if py < ch - 1:
			var ni4 := i + cw
			if ext[ni4] == 0 and lum[(y0 + py + 1) * w + (x0 + px)] > _BG_LUMA:
				ext[ni4] = 1
				stack.append(ni4)
	var data := PackedByteArray()
	data.resize(cw * ch * 4)
	var ink_r := int(roundf(_INK.r * 255.0))
	var ink_g := int(roundf(_INK.g * 255.0))
	var ink_b := int(roundf(_INK.b * 255.0))
	var mar_r := int(roundf(_MARBLE.r * 255.0))
	var mar_g := int(roundf(_MARBLE.g * 255.0))
	var mar_b := int(roundf(_MARBLE.b * 255.0))
	for yy in ch:
		for xx in cw:
			var i := yy * cw + xx
			if ext[i] == 1:
				continue   # transparent background
			var o := i * 4
			var l := lum[(y0 + yy) * w + (x0 + xx)]
			if l <= _BG_LUMA:
				var a := clampf((0.80 - l) / (0.80 - 0.35), 0.0, 1.0)
				data[o] = ink_r
				data[o + 1] = ink_g
				data[o + 2] = ink_b
				data[o + 3] = int(roundf(a * 255.0))
			else:
				data[o] = mar_r
				data[o + 1] = mar_g
				data[o + 2] = mar_b
				data[o + 3] = 255
	var out := Image.create_empty(cw, ch, false, Image.FORMAT_RGBA8)
	out.set_data(cw, ch, false, Image.FORMAT_RGBA8, data)
	return out


## User-provided 11 x 4 sheet: equal columns and rows, row 1 (Black) and row 3 (White).
static func _build_custom(path: String) -> Dictionary:
	if path.strip_edges() == "":
		return {"black": [], "white": [], "error": "No custom piece image chosen."}
	var img := _load_image(path)
	if img == null:
		return {"black": [], "white": [], "error": "Custom piece image could not be loaded."}
	if img.is_compressed():
		img.decompress()
	var w := img.get_width()
	var h := img.get_height()
	if w < COLS or h < ROWS:
		return {"black": [], "white": [], "error": "Custom piece image needs 11 columns and 4 rows."}
	var opaque := img.detect_alpha() == Image.ALPHA_NONE
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var white: Array = []
	var black: Array = []
	for col in COLS:
		black.append(_custom_cell(img, col, CUSTOM_ROW_BLACK, opaque))
		white.append(_custom_cell(img, col, CUSTOM_ROW_WHITE, opaque))
	return {"black": black, "white": white, "error": ""}


static func _custom_cell(img: Image, col: int, row: int, opaque: bool) -> Texture2D:
	var w := img.get_width()
	var h := img.get_height()
	var x0 := col * w / COLS
	var x1 := (col + 1) * w / COLS
	var y0 := row * h / ROWS
	var y1 := (row + 1) * h / ROWS
	var cell := img.get_region(Rect2i(x0, y0, x1 - x0, y1 - y0))
	if opaque:
		_key_cell_bg(cell)
	var cw := cell.get_width()
	var ch := cell.get_height()
	var side := maxi(cw, ch)
	var canvas: Image
	if cw == ch:
		canvas = cell
	else:
		canvas = Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
		canvas.blit_rect(cell, Rect2i(0, 0, cw, ch), Vector2i((side - cw) / 2, (side - ch) / 2))
	if side > CUSTOM_MAX_CELL:
		canvas.resize(CUSTOM_MAX_CELL, CUSTOM_MAX_CELL, Image.INTERPOLATE_LANCZOS)
	canvas.generate_mipmaps()
	return ImageTexture.create_from_image(canvas)


## Removes the plain background of an opaque (JPEG-like) cell: flood-fills from the cell
## border over pixels close to the four-corner average colour and makes them transparent.
static func _key_cell_bg(cell: Image) -> void:
	var w := cell.get_width()
	var h := cell.get_height()
	if w < 2 or h < 2:
		return
	var data := cell.get_data()
	var n := w * h
	if data.size() < n * 4:
		return
	var last := (n - 1) * 4
	var low := (n - w) * 4
	var br := (float(data[0]) + float(data[(w - 1) * 4]) + float(data[low]) + float(data[last])) / (4.0 * 255.0)
	var bg := (float(data[1]) + float(data[(w - 1) * 4 + 1]) + float(data[low + 1]) + float(data[last + 1])) / (4.0 * 255.0)
	var bb := (float(data[2]) + float(data[(w - 1) * 4 + 2]) + float(data[low + 2]) + float(data[last + 2])) / (4.0 * 255.0)
	var tol2 := _BG_TOL * _BG_TOL
	var mask := PackedByteArray()
	mask.resize(n)
	var stack := PackedInt32Array()
	for x in w:
		for y in [0, h - 1]:
			var i: int = y * w + x
			if mask[i] != 0:
				continue
			var o := i * 4
			var dr := float(data[o]) / 255.0 - br
			var dg := float(data[o + 1]) / 255.0 - bg
			var db := float(data[o + 2]) / 255.0 - bb
			if dr * dr + dg * dg + db * db <= tol2:
				mask[i] = 1
				stack.append(i)
	for y in h:
		for x in [0, w - 1]:
			var i2: int = y * w + x
			if mask[i2] != 0:
				continue
			var o2 := i2 * 4
			var dr2 := float(data[o2]) / 255.0 - br
			var dg2 := float(data[o2 + 1]) / 255.0 - bg
			var db2 := float(data[o2 + 2]) / 255.0 - bb
			if dr2 * dr2 + dg2 * dg2 + db2 * db2 <= tol2:
				mask[i2] = 1
				stack.append(i2)
	while not stack.is_empty():
		var i3: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		var px := i3 % w
		var py := i3 / w
		for d in 4:
			var nx := px + (1 if d == 0 else (-1 if d == 1 else 0))
			var ny := py + (1 if d == 2 else (-1 if d == 3 else 0))
			if nx < 0 or nx >= w or ny < 0 or ny >= h:
				continue
			var ni := ny * w + nx
			if mask[ni] != 0:
				continue
			var o3 := ni * 4
			var dr3 := float(data[o3]) / 255.0 - br
			var dg3 := float(data[o3 + 1]) / 255.0 - bg
			var db3 := float(data[o3 + 2]) / 255.0 - bb
			if dr3 * dr3 + dg3 * dg3 + db3 * db3 <= tol2:
				mask[ni] = 1
				stack.append(ni)
	var changed := false
	for i4 in n:
		if mask[i4] != 0:
			data[i4 * 4 + 3] = 0
			changed = true
	if changed:
		cell.set_data(w, h, false, Image.FORMAT_RGBA8, data)


# ------------------------------------------------------------------ image helpers
## Empty string when `path` can be used as a custom 11 x 4 sheet, else a short reason.
static func validate_custom(path: String) -> String:
	if path.strip_edges() == "":
		return "No custom piece image chosen."
	var img := _load_image(path)
	if img == null:
		return "Custom piece image could not be loaded."
	if img.get_width() < COLS or img.get_height() < ROWS:
		return "Custom piece image needs 11 columns and 4 rows."
	return ""


## Loads an image from a res:// resource (through its imported texture) or from a file
## path on disk (absolute, user:// or another supported path).
static func _load_image(path: String) -> Image:
	if path.begins_with("res://"):
		return _image_from_resource(path)
	var img := Image.new()
	if img.load(path) == OK:
		if img.is_compressed():
			img.decompress()
		return img
	if path.begins_with("user://"):
		return _image_from_resource(path)
	return null


static func _image_from_resource(path: String) -> Image:
	var res: Resource = load(path)
	if res is Texture2D:
		var img: Image = (res as Texture2D).get_image()
		if img != null:
			if img.is_compressed():
				img.decompress()
			return img
	return null
