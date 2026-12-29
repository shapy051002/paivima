extends Node3D
## Visual QA stage for the 3D piece models.
## PAIVIMA_MODELS: comma-separated res:// paths (defaults to every GLB under assets/pieces/models).
## PAIVIMA_COLS (grid columns), PAIVIMA_ROT (extra Y rotation in degrees), PAIVIMA_LABELS=0.
## Capture it with the normal screenshot harness, e.g.
##   PAIVIMA_SCENE=res://tools/preview_models.tscn PAIVIMA_SHOT=out.png godot --path . -s shot.gd

const BG := Color("#2a2521")


func _ready() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 0.95, 0.9)
	env.ambient_light_energy = 0.25
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	we.environment = env
	add_child(we)

	_add_light(Vector3(-38, 30, 0), 0.66, Color(1.0, 0.96, 0.9), true)
	_add_light(Vector3(-12, -62, 0), 0.19, Color(0.78, 0.86, 1.0), false)
	_add_light(Vector3(-22, 158, 0), 0.30, Color(1.0, 0.9, 0.82), false)

	var list_text := OS.get_environment("PAIVIMA_MODELS")
	var paths: PackedStringArray = list_text.split(",", false) if list_text != "" else _discover()
	var n := paths.size()
	if n == 0:
		push_error("preview_models: no models found")
		return
	var cols_env := OS.get_environment("PAIVIMA_COLS")
	var cols := int(cols_env) if cols_env != "" else int(ceil(sqrt(float(n) * 1.9)))
	cols = clampi(cols, 1, n)
	var rows := int(ceil(float(n) / float(cols)))
	var extra_rot := float(OS.get_environment("PAIVIMA_ROT")) if OS.get_environment("PAIVIMA_ROT") != "" else 0.0
	var show_labels := OS.get_environment("PAIVIMA_LABELS") != "0"
	var cell_w := 1.3
	var cell_h := 1.86
	var tan_half := tan(deg_to_rad(13.0))
	var aspect := 16.0 / 9.0
	var view := get_viewport()
	if view != null:
		var vp := view.get_visible_rect().size
		if vp.y > 0.0:
			aspect = vp.x / vp.y
	var half_w := cols * cell_w * 0.5 + 0.12
	var half_h := rows * cell_h * 0.5 + 0.12
	var dist := maxf(half_h / tan_half, half_w / (tan_half * aspect)) * 1.05 + 0.35

	var cam := Camera3D.new()
	cam.fov = 26.0
	cam.near = 0.1
	cam.far = 50.0
	add_child(cam)
	cam.position = Vector3(0.0, dist * 0.16, dist)
	cam.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)
	cam.current = true

	var ped_mesh := CylinderMesh.new()
	ped_mesh.top_radius = 0.30
	ped_mesh.bottom_radius = 0.34
	ped_mesh.height = 0.035
	ped_mesh.radial_segments = 16
	ped_mesh.rings = 0
	var ped_mat := StandardMaterial3D.new()
	ped_mat.albedo_color = Color("#3a312a")
	ped_mat.roughness = 0.9
	ped_mesh.material = ped_mat

	var loaded := 0
	for i in n:
		var path := paths[i].strip_edges()
		var ps: PackedScene = load(path)
		if ps == null:
			push_warning("preview_models: could not load " + path)
			continue
		var col := i % cols
		var row := i / cols
		var cx := (float(col) - float(cols - 1) * 0.5) * cell_w
		var cy := (float(rows - 1) * 0.5 - float(row)) * cell_h
		var base_y := cy - 0.62
		var cell := Node3D.new()
		cell.position = Vector3(cx, base_y, 0.0)
		cell.rotation_degrees.y = extra_rot
		add_child(cell)
		cell.add_child(ps.instantiate())
		var ped := MeshInstance3D.new()
		ped.mesh = ped_mesh
		ped.position = Vector3(0.0, -0.018, 0.0)
		cell.add_child(ped)
		if show_labels:
			var lab := Label3D.new()
			lab.text = path.get_file().get_basename()
			lab.font_size = 40
			lab.pixel_size = 0.0024
			lab.modulate = Color("#d8c9b4")
			lab.shaded = false
			lab.position = Vector3(0.0, -0.2, 0.1)
			cell.add_child(lab)
		loaded += 1
	print("preview_models: showing ", loaded, " models in ", cols, "x", rows, " grid")


func _add_light(rot_deg: Vector3, energy: float, color: Color, shadows: bool) -> void:
	var l := DirectionalLight3D.new()
	l.rotation_degrees = rot_deg
	l.light_energy = energy
	l.light_color = color
	l.shadow_enabled = shadows
	if shadows:
		l.shadow_blur = 1.5
	add_child(l)


func _discover() -> PackedStringArray:
	var out := PackedStringArray()
	for color in ["black", "white"]:
		var dir_path: String = "res://assets/pieces/models/" + str(color)
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		var files: Array = []
		for f in d.get_files():
			if f.ends_with(".glb"):
				files.append(f)
		files.sort()
		for f in files:
			out.append(dir_path + "/" + f)
	return out
