class_name SpotlightArt
extends Control
## Full-bleed illustration with a drifting square "reveal window".
##
## A bright square slides across the image in one straight random direction at a time until
## it reaches an edge (or corner), then picks a fresh direction. Everything outside it is
## muted. Hovering the image makes the square grow slowly until the whole picture is clear;
## taking the cursor off the image makes it shrink back faster.

const SHADER := preload("res://ui/spotlight.gdshader")

@export var min_fraction := 0.17          ## smallest window side, as a fraction of the shorter region side
@export var grow_per_second := 0.06       ## growth speed while hovered, fraction of the shorter side per second
@export var shrink_multiplier := 2.0      ## leaving shrinks the window this many times faster
@export var move_speed_min := 78.0        ## straight-line speed range, logical px per second
@export var move_speed_max := 128.0
@export var edge_margin := 26.0           ## how far past the image edge the window grows to clear the gold frame
@export var feather := 1.6

var hovered := false                      ## true while the cursor is over the artwork

var _tex: Texture2D
var _tex_size := Vector2(2000.0, 2000.0)
var _mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var _center := Vector2.ZERO
var _dir := Vector2.RIGHT
var _speed := 100.0
var _side := 0.0


## Give the control its texture before (or after) it enters the tree.
func setup(tex: Texture2D) -> void:
	_tex = tex
	_tex_size = Vector2(tex.get_size())
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter("feather", feather)
	material = _mat
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_rng.randomize()
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(_on_resized)
	_on_resized()


func _on_mouse_entered() -> void:
	hovered = true


func _on_mouse_exited() -> void:
	hovered = false


func _on_resized() -> void:
	queue_redraw()
	if _mat == null or size.x <= 0.0 or size.y <= 0.0:
		return
	_mat.set_shader_parameter("region_size", size)
	if _side <= 0.0:
		# first layout: open at the minimum size, somewhere near the middle
		_side = _min_side()
		_center = Vector2(
			_rng.randf_range(size.x * 0.34, size.x * 0.66),
			_rng.randf_range(size.y * 0.34, size.y * 0.66))
		_clamp_center()
		_pick_direction(Vector2.ZERO)
	_push()


func _min_side() -> float:
	return minf(size.x, size.y) * min_fraction


func _max_side() -> float:
	return maxf(size.x, size.y) + edge_margin * 2.0


## Allowed centre range: keeps the whole square inside the image while it is smaller than
## the image, and eases it to the middle as the square outgrows either dimension.
func _center_bounds() -> Array:
	var half := _side * 0.5
	var cx := size.x * 0.5
	var cy := size.y * 0.5
	return [minf(half, cx), maxf(size.x - half, cx), minf(half, cy), maxf(size.y - half, cy)]


## Clamp the window inside the image. Returns true if it touched an edge/corner.
func _clamp_center() -> bool:
	var b := _center_bounds()
	var nx := clampf(_center.x, b[0], b[1])
	var ny := clampf(_center.y, b[2], b[3])
	var hit := nx != _center.x or ny != _center.y
	_center = Vector2(nx, ny)
	return hit


## Pick a fresh straight-line heading. `inward` (if non-zero) is a hint away from the edge
## that was just hit, so the next leg heads back into the image instead of hugging the edge.
func _pick_direction(inward: Vector2) -> void:
	var angle := 0.0
	for attempt in 12:
		angle = _rng.randf_range(0.0, TAU)
		var d := Vector2(cos(angle), sin(angle))
		if inward == Vector2.ZERO or d.dot(inward) > 0.15:
			_dir = d
			_speed = _rng.randf_range(move_speed_min, move_speed_max)
			return
	_dir = Vector2.from_angle(angle)
	_speed = _rng.randf_range(move_speed_min, move_speed_max)


func _process(delta: float) -> void:
	if _mat == null or _tex == null or size.x <= 0.0 or size.y <= 0.0 or _side <= 0.0:
		return
	var step := minf(delta, 0.1)
	var mn := minf(size.x, size.y)

	# grow slowly while hovered, shrink faster once the cursor leaves
	var goal := _max_side() if hovered else _min_side()
	var rate := grow_per_second * mn * (1.0 if hovered else shrink_multiplier)
	_side = move_toward(_side, goal, rate * step)
	_clamp_center()

	# one straight direction until the window reaches an edge or corner of the image
	_center += _dir * _speed * step
	var b := _center_bounds()
	var hit_inward := Vector2.ZERO
	if _center.x <= b[0]:
		_center.x = b[0]
		hit_inward.x = 1.0
	elif _center.x >= b[1]:
		_center.x = b[1]
		hit_inward.x = -1.0
	if _center.y <= b[2]:
		_center.y = b[2]
		hit_inward.y = 1.0
	elif _center.y >= b[3]:
		_center.y = b[3]
		hit_inward.y = -1.0
	if hit_inward != Vector2.ZERO:
		_pick_direction(hit_inward)
	_push()


func _push() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("spot_center", _center)
	_mat.set_shader_parameter("spot_half", _side * 0.5)


func _draw() -> void:
	if _tex == null or size.x <= 0.0 or size.y <= 0.0:
		return
	# centre-crop the illustration into the region (object-fit: cover)
	var ts := _tex_size
	var region_aspect := size.x / size.y
	var src := Rect2(Vector2.ZERO, ts)
	if ts.x / ts.y > region_aspect:
		var w := ts.y * region_aspect
		src = Rect2((ts.x - w) * 0.5, 0.0, w, ts.y)
	elif ts.x / ts.y < region_aspect:
		var h := ts.x / region_aspect
		src = Rect2(0.0, (ts.y - h) * 0.5, ts.x, h)
	draw_texture_rect_region(_tex, Rect2(Vector2.ZERO, size), src)
