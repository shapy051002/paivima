class_name BoardViewport
extends Control
## The left side of the match screen: a zoomable, pannable stage holding every board of the
## match as one touching strip (no scrolling). Mouse wheel, pinch and the Fit button (below
## the boards) control zoom; right-drag, middle-drag, trackpad pan gestures and two-finger
## touch drags pan the stage. A left click (or a single-finger tap) selects a square on
## whichever board sits under the pointer.
##
## The boards live in `games_box` at their natural, unscaled size; zoom and pan are applied
## as a transform on that container, and every pointer position is mapped back into board
## coordinates before hit-testing, so BoardView never has to know about the view transform.

signal square_clicked(game: PVGame, sq: int)
signal center_board_changed(idx: int)

const BAR_H := 44.0               # strip below the boards reserved for the Fit bar
const ZOOM_MAX := 3.0
const ZOOM_MIN_FIT := 1.0         # Fit is the reference zoom: boards never start larger than "all visible"
const ZOOM_OUT_FACTOR := 0.8      # how far below Fit the stage may zoom out (20% further)
const WHEEL_FACTOR := 1.12
const DRAG_THRESHOLD := 6.0       # logical px a press must travel before it starts panning
const PAN_GESTURE_SPEED := 12.0

enum Drag { NONE, LEFT_PENDING, LEFT_PANNING, RIGHT_PANNING, MIDDLE_PANNING }

var games: Array = []             # PVGame per column, in strip order (set by game.gd)
var games_box: HBoxContainer
var zoom := 1.0
var fit_zoom := 1.0
var pan := Vector2.ZERO           # viewport-local offset of the content's top-left corner
var content_size := Vector2.ZERO  # unscaled size of games_box
var left_gutter := 0.0            # unscaled content width left of board 0 (strip badge column)

var bar: PanelContainer
var btn_fit: Button

var _drag := Drag.NONE
var _press_pos := Vector2.ZERO
var _last_mouse := Vector2.ZERO
var _press_idx := -1
var _press_sq := -1
var _pan_tween: Tween
var _hover_view: BoardView = null
var _hover_sq := -1
# Touch state. Single-finger contact is delivered as emulated mouse events (Godot default
# `emulate_mouse_from_touch`), so only multi-finger gestures are handled from screen events;
# while two or more fingers are down, emulated mouse input is ignored.
var _touches: Dictionary = {}
var _multi_touch := false
var _suppress_mouse := false
var _touch_centroid := Vector2.ZERO
var _touch_dist := 0.0
var _touch_anchor := Vector2.ZERO


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	games_box = HBoxContainer.new()
	games_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	games_box.add_theme_constant_override("separation", 0)
	games_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	games_box.position = Vector2.ZERO
	games_box.size = Vector2.ZERO
	add_child(games_box)


func _ready() -> void:
	_build_bar()
	resized.connect(_on_resized)
	mouse_exited.connect(_clear_hover)


# ------------------------------------------------------------------ geometry
## Rectangle of the stage (everything above the Fit bar) in viewport-local coordinates.
func area_rect() -> Rect2:
	return Rect2(Vector2.ZERO, area_size())


func area_size() -> Vector2:
	return Vector2(maxf(0.0, size.x), maxf(0.0, size.y - BAR_H))


## Lowest zoom the stage allows: 20% further out than Fit. Fit itself and the starting
## zoom stay at `fit_zoom`.
func min_zoom() -> float:
	return fit_zoom * ZOOM_OUT_FACTOR


func _in_area(p: Vector2) -> bool:
	return p.x >= 0.0 and p.y >= 0.0 and p.x < size.x and p.y < size.y - BAR_H


func _to_content(p: Vector2) -> Vector2:
	return (p - pan) / maxf(zoom, 0.0001)


## Registers the strip's games (same order as the panels in games_box).
func set_games(list: Array) -> void:
	games = list
	_clear_hover()
	_reset_gestures()


## Unscaled width of one board column in the strip (everything except the left gutter).
func _col_width() -> float:
	if games.is_empty():
		return 0.0
	return maxf(0.0, (content_size.x - left_gutter) / float(games.size()))


## Called by game.gd after panels are built or the area is resized. `new_size` is the unscaled
## size of the whole strip (viewport size for one board, gutter + n * column width for a
## split). `refit` resets zoom and pan to show everything (used when the board count or area
## changes). `gutter` is the part of `new_size` at the far left that holds the strip's single
## X/Y/Z badge column and belongs to no board.
func set_content(new_size: Vector2, refit: bool, gutter := 0.0) -> void:
	var area := area_size()
	left_gutter = maxf(0.0, gutter)
	new_size = Vector2(maxf(1.0, new_size.x), maxf(1.0, new_size.y))
	var changed := absf(new_size.x - content_size.x) > 0.01 or absf(new_size.y - content_size.y) > 0.01
	content_size = new_size
	if games_box.size != content_size:
		games_box.size = content_size
	var new_fit := clampf(minf(area.x / content_size.x, area.y / content_size.y), 0.05, ZOOM_MIN_FIT)
	var fit_changed := absf(new_fit - fit_zoom) > 0.0005
	fit_zoom = new_fit
	if refit or changed or fit_changed:
		_kill_tween()
		_apply_fit()
	else:
		zoom = clampf(zoom, min_zoom(), ZOOM_MAX)
		_clamp_pan()
		_apply_transform()
	_sync_bar()


func _apply_transform() -> void:
	games_box.position = pan
	games_box.scale = Vector2(zoom, zoom)


func _clamp_pan() -> void:
	var area := area_size()
	var sz := content_size * zoom
	if sz.x <= area.x:
		pan.x = (area.x - sz.x) * 0.5
	else:
		pan.x = clampf(pan.x, area.x - sz.x, 0.0)
	if sz.y <= area.y:
		pan.y = (area.y - sz.y) * 0.5
	else:
		pan.y = clampf(pan.y, area.y - sz.y, 0.0)


func _apply_fit() -> void:
	zoom = fit_zoom
	var area := area_size()
	var sz := content_size * zoom
	pan = Vector2((area.x - sz.x) * 0.5, (area.y - sz.y) * 0.5)
	_apply_transform()


func _kill_tween() -> void:
	if _pan_tween != null and _pan_tween.is_valid():
		_pan_tween.kill()
	_pan_tween = null


## Zoom to `target`, keeping the content point under `focal` (viewport-local) fixed.
func zoom_at(target: float, focal: Vector2) -> void:
	target = clampf(target, min_zoom(), ZOOM_MAX)
	if absf(target - zoom) < 0.0005:
		return
	_kill_tween()
	var area := area_size()
	focal = Vector2(clampf(focal.x, 0.0, area.x), clampf(focal.y, 0.0, area.y))
	var ratio := target / zoom
	pan = focal - (focal - pan) * ratio
	zoom = target
	_clamp_pan()
	_apply_transform()
	_sync_bar()
	_emit_center()


## Back to the overview: every board visible, centred. Used by the Fit button and whenever the
## board count or the stage size changes.
func fit_view() -> void:
	_kill_tween()
	_apply_fit()
	_sync_bar()


## Brings board `idx` to the middle of the stage when the strip is wider than the stage at the
## current zoom (Prev/Next pager and programmatic focus). Never changes the zoom.
func focus_index(idx: int, animate := true) -> void:
	if games.is_empty():
		return
	idx = clampi(idx, 0, games.size() - 1)
	if games.size() <= 1:
		return
	var area := area_size()
	var sz := content_size * zoom
	var tx := pan.x
	if sz.x > area.x:
		var cw := _col_width()
		var board_x := (left_gutter + (float(idx) + 0.5) * cw) * zoom
		tx = clampf(area.x * 0.5 - board_x, area.x - sz.x, 0.0)
	else:
		tx = (area.x - sz.x) * 0.5
	if absf(tx - pan.x) < 0.5:
		return
	if not animate or not is_inside_tree():
		pan.x = tx
		_apply_transform()
		return
	_kill_tween()
	var p0 := pan
	var target := Vector2(tx, pan.y)
	var step := func(p: Vector2) -> void:
		pan = p
		_apply_transform()
	_pan_tween = create_tween()
	_pan_tween.tween_method(step, p0, target, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_pan_tween.finished.connect(func() -> void:
		pan = target
		_apply_transform())


## Index of the board at the middle of the stage (used to pick the board the sidebar describes
## while the player pans or zooms).
func center_index() -> int:
	if games.size() <= 1:
		return 0
	var area := area_size()
	var cw := _col_width()
	if cw <= 0.0:
		return 0
	var cx := (area.x * 0.5 - pan.x) / maxf(zoom, 0.0001)
	return clampi(int(floorf((cx - left_gutter) / cw)), 0, games.size() - 1)


## Tells game.gd which board is now in the middle of the stage. Only fires when the strip is
## wider than the stage at the current zoom: while every board is fully visible there is no
## meaningful "centre board", so the focused board simply stays as it was.
func _emit_center() -> void:
	if games.size() <= 1:
		return
	if content_size.x * zoom <= area_size().x + 0.5:
		return
	center_board_changed.emit(center_index())


func _on_resized() -> void:
	_layout_bar()


# ------------------------------------------------------------------ Fit bar
## The bar below the boards holds only the Fit button: Fit returns to the overview (every
## board visible, centred). Zooming is done with the mouse wheel, trackpad or pinch. The old
## slider / +/- buttons were removed at the user's request.
func _build_bar() -> void:
	bar = PanelContainer.new()
	var st := UITheme.box(Color("#140f0d"), 10, UITheme.BORDER, 1, 8, 3)
	st.bg_color.a = 0.94
	bar.add_theme_stylebox_override("panel", st)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	bar.add_child(h)
	btn_fit = Button.new()
	btn_fit.text = Loc.t("GAME_ZOOM_FIT")
	btn_fit.theme_type_variation = "GhostButton"
	btn_fit.add_theme_font_size_override("font_size", 13)
	btn_fit.focus_mode = Control.FOCUS_NONE
	btn_fit.custom_minimum_size = Vector2(54, 26)
	btn_fit.tooltip_text = Loc.t("GAME_ZOOM_FIT_TIP")
	btn_fit.pressed.connect(fit_view)
	h.add_child(btn_fit)
	add_child(bar)
	_layout_bar()
	_sync_bar()


func _layout_bar() -> void:
	# Compact bar: only the Fit button, so the bar stays tiny and never crowds the boards.
	if bar == null:
		return
	bar.reset_size()
	var bw := minf(bar.size.x, maxf(0.0, size.x - 8.0))
	bar.size = Vector2(bw, bar.size.y)
	bar.position = Vector2(roundf((size.x - bw) * 0.5), size.y - bar.size.y - 2.0)


func _sync_bar() -> void:
	if bar == null or btn_fit == null:
		return
	btn_fit.disabled = absf(zoom - fit_zoom) < 0.001


# ------------------------------------------------------------------ picking
func _board_index_at(p: Vector2) -> int:
	if games.is_empty() or not _in_area(p) or content_size.x <= 0.0:
		return -1
	var c := _to_content(p)
	if c.x < left_gutter or c.x < 0.0 or c.y < 0.0 or c.x >= content_size.x or c.y >= content_size.y:
		return -1
	var cw := _col_width()
	if cw <= 0.0:
		return -1
	return clampi(int(floorf((c.x - left_gutter) / cw)), 0, games.size() - 1)


func _panel_of(idx: int) -> Control:
	if idx < 0 or idx >= games_box.get_child_count():
		return null
	return games_box.get_child(idx) as Control


func _view_of(idx: int) -> BoardView:
	var panel := _panel_of(idx)
	if panel == null or panel.get_child_count() == 0:
		return null
	return panel.get_child(0) as BoardView


func _square_at(p: Vector2) -> int:
	var idx := _board_index_at(p)
	if idx < 0:
		return -1
	var view := _view_of(idx)
	var panel := _panel_of(idx)
	if view == null or panel == null:
		return -1
	return view.square_at(_to_content(p) - panel.position)


func _update_hover(p: Vector2) -> void:
	var idx := _board_index_at(p)
	var view: BoardView = null
	var sq := -1
	if idx >= 0:
		view = _view_of(idx)
		if view != null and is_instance_valid(view):
			var panel := _panel_of(idx)
			if panel != null:
				sq = view.square_at(_to_content(p) - panel.position)
			if sq < 0:
				view = null
		else:
			view = null
	if _hover_view != view or _hover_sq != sq:
		if _hover_view != null and is_instance_valid(_hover_view):
			_hover_view.set_hover(sq if _hover_view == view else -1)
		if view != null and view != _hover_view:
			view.set_hover(sq)
		_hover_view = view
		_hover_sq = sq


func _clear_hover() -> void:
	if _hover_view != null and is_instance_valid(_hover_view):
		_hover_view.set_hover(-1)
	_hover_view = null
	_hover_sq = -1


# ------------------------------------------------------------------ input
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)
	elif event is InputEventScreenTouch:
		_handle_screen_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		_handle_screen_drag(event as InputEventScreenDrag)
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		if not _in_area(mg.position):
			return
		zoom_at(zoom * mg.factor, mg.position)
		accept_event()
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		if _multi_touch or not _in_area(pg.position):
			return
		# two-finger trackpad scroll pans the stage
		_kill_tween()
		pan -= pg.delta * PAN_GESTURE_SPEED
		_clamp_pan()
		_apply_transform()
		accept_event()


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if _suppress_mouse:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		if not mb.pressed or not _in_area(mb.position):
			return
		var step := WHEEL_FACTOR if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / WHEEL_FACTOR
		zoom_at(zoom * step, mb.position)
		_update_hover(mb.position)
		accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			if not _in_area(mb.position) or _drag != Drag.NONE:
				return
			_drag = Drag.LEFT_PENDING
			_press_pos = mb.position
			_last_mouse = mb.position
			_press_idx = _board_index_at(mb.position)
			_press_sq = _square_at(mb.position)
			accept_event()
		elif _drag == Drag.LEFT_PENDING or _drag == Drag.LEFT_PANNING:
			_finish_left_press(mb.position)
			accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
		var pan_drag := Drag.RIGHT_PANNING if mb.button_index == MOUSE_BUTTON_RIGHT else Drag.MIDDLE_PANNING
		if mb.pressed:
			if not _in_area(mb.position) or _drag != Drag.NONE:
				return
			_kill_tween()
			_drag = pan_drag
			_press_pos = mb.position
			_last_mouse = mb.position
			mouse_default_cursor_shape = Control.CURSOR_MOVE
			_clear_hover()
			accept_event()
		elif _drag == pan_drag:
			_end_pan()
			accept_event()


func _finish_left_press(pos: Vector2) -> void:
	var was_panning: bool = _drag == Drag.LEFT_PANNING
	var idx := _press_idx
	var sq := _press_sq
	_drag = Drag.NONE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	if was_panning:
		_emit_center()
		return
	# A plain click: select the square that was pressed if the release is still on the stage.
	if _in_area(pos) and idx >= 0 and sq >= 0 and idx < games.size():
		square_clicked.emit(games[idx], sq)


func _end_pan() -> void:
	_drag = Drag.NONE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	_emit_center()


func _handle_mouse_motion(mm: InputEventMouseMotion) -> void:
	if _suppress_mouse:
		return
	if _drag == Drag.LEFT_PENDING:
		if mm.position.distance_to(_press_pos) >= DRAG_THRESHOLD:
			_drag = Drag.LEFT_PANNING
			_clear_hover()
	if _drag == Drag.LEFT_PANNING or _drag == Drag.RIGHT_PANNING or _drag == Drag.MIDDLE_PANNING:
		_kill_tween()
		pan += mm.position - _last_mouse
		_last_mouse = mm.position
		_clamp_pan()
		_apply_transform()
		return
	if _multi_touch:
		return
	if _in_area(mm.position):
		_update_hover(mm.position)
	else:
		_clear_hover()


# ---- touch: single finger arrives as emulated mouse events; multi-finger is handled here
func _handle_screen_touch(st: InputEventScreenTouch) -> void:
	if st.pressed:
		_touches[st.index] = st.position
		if _touches.size() >= 2:
			if not _multi_touch:
				_begin_multi_touch()
			accept_event()
	else:
		if not _touches.has(st.index) and not _multi_touch:
			return
		var before := _touches.size()
		_touches.erase(st.index)
		if before >= 2 and _touches.size() >= 1:
			_reset_touch_baseline()   # keep panning with the remaining finger(s)
		elif _touches.is_empty():
			if _multi_touch:
				_multi_touch = false
				_suppress_mouse = false
				_emit_center()
		accept_event()


func _handle_screen_drag(sd: InputEventScreenDrag) -> void:
	if not _touches.has(sd.index):
		return
	_touches[sd.index] = sd.position
	if not _multi_touch:
		return
	_kill_tween()
	var pts := _touch_points()
	if pts.size() < 2:
		var d: Vector2 = pts[0] - _touch_anchor
		_touch_anchor = pts[0]
		pan += d
		_clamp_pan()
		_apply_transform()
	else:
		var a: Vector2 = pts[0]
		var b: Vector2 = pts[1]
		var c := (a + b) * 0.5
		var dist := a.distance_to(b)
		pan += c - _touch_centroid
		_clamp_pan()
		_apply_transform()
		if _touch_dist > 8.0 and dist > 8.0 and absf(dist - _touch_dist) > 0.01:
			zoom_at(clampf(zoom * (dist / _touch_dist), min_zoom(), ZOOM_MAX), c)
		_touch_centroid = c
		_touch_dist = dist
	accept_event()


func _begin_multi_touch() -> void:
	_multi_touch = true
	_suppress_mouse = true
	_drag = Drag.NONE
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	_clear_hover()
	_reset_touch_baseline()


func _reset_touch_baseline() -> void:
	var pts := _touch_points()
	if pts.is_empty():
		_touch_centroid = Vector2.ZERO
		_touch_dist = 0.0
		_touch_anchor = Vector2.ZERO
	elif pts.size() == 1:
		_touch_anchor = pts[0]
		_touch_centroid = pts[0]
		_touch_dist = 0.0
	else:
		_touch_anchor = pts[0]
		_touch_centroid = (pts[0] + pts[1]) * 0.5
		_touch_dist = (pts[0] as Vector2).distance_to(pts[1])


func _touch_points() -> Array:
	var ks: Array = _touches.keys()
	ks.sort()
	var out: Array = []
	for k in ks:
		out.append(_touches[k])
	return out


func _reset_gestures() -> void:
	_kill_tween()
	_drag = Drag.NONE
	_touches.clear()
	_multi_touch = false
	_suppress_mouse = false
	mouse_default_cursor_shape = Control.CURSOR_ARROW
