@tool
class_name PFWaterBody2D
extends Node2D
## 4.3 Pixel Water Engine — Интерактивная 1D симуляция водной поверхности (shallow-water spring columns):
## - Распространяющиеся физические волны от движения объектов, падения, водопадов и дождя;
## - Брызги, пена на гребнях волн и расширяющиеся круги на воде;
## - Квантованное преломление изображения и подводные каустики (pf_pixel_water.gdshader + BackBufferCopy)
##   ИЛИ режим surface_overlay_only = true для наложения прямо поверх PFReflectionSurface2D;
## - Подводные восходящие пузырьки.

signal splashed(world_x: float, strength: float)

const WATER_SHADER := "res://addons/pixel_forge/shaders/pf_pixel_water.gdshader"

@export_enum("custom", "harbor_canal", "clear_mountain_pool", "underground_cistern", "mire_bog") var preset_name: String = "harbor_canal":
	set(v):
		preset_name = v
		if v != "custom":
			PFWaterPreset.builtin(v).apply_to(self)

@export_enum("Side-View", "Top-Down") var projection_mode: int = 0
@export var water_size: Vector2 = Vector2(280.0, 48.0):
	set(v):
		water_size = Vector2(maxf(16.0, v.x), maxf(8.0, v.y))
		_rebuild_columns()
		_layout_gpu_layer()

@export_range(2.0, 8.0, 1.0) var column_spacing_px: float = 4.0:
	set(v):
		column_spacing_px = clampf(v, 2.0, 8.0)
		_rebuild_columns()

## Если true — не перекрывает нижележащий PFReflectionSurface2D, рисует только физические волны, пену, брызги, круги и пузырьки!
@export var surface_overlay_only: bool = false:
	set(v):
		surface_overlay_only = v
		_layout_gpu_layer()

@export_group("Wave Simulation")
@export_range(40.0, 400.0, 5.0) var spring_tension: float = 175.0
@export_range(0.5, 10.0, 0.2) var spring_damping: float = 3.0
@export_range(0.05, 0.35, 0.01) var wave_spread: float = 0.24
@export_range(0.0, 4.0, 0.1) var ambient_swell_px: float = 0.85

@export_group("Refraction, Foam & Bubbles")
@export var enable_refraction: bool = true
@export_range(0.0, 5.0, 0.5) var refraction_px: float = 2.0
@export_range(0.0, 1.0, 0.05) var caustic_strength: float = 0.32
@export_range(0.0, 16.0, 0.5) var bubble_rate: float = 2.8
@export var shallow_color: Color = Color(0.12, 0.24, 0.36, 0.52)
@export var deep_color: Color = Color(0.05, 0.09, 0.18, 0.85)
@export var foam_color: Color = Color("#9ad6ea")
@export var caustic_color: Color = Color(0.46, 0.76, 0.88, 0.24)
@export var virtual_resolution: Vector2 = Vector2(480.0, 270.0)
@export var interactor_paths: Array[NodePath] = []

var _heights := PackedFloat32Array()
var _vels := PackedFloat32Array()
var _left_deltas := PackedFloat32Array()
var _right_deltas := PackedFloat32Array()

var _droplets: Array[Dictionary] = []
var _ripples: Array[Dictionary] = []
var _bubbles: Array[Dictionary] = []
var _interactors: Array[Node2D] = []
var _prev_actor_pos: Dictionary = {}

var _back_buf: BackBufferCopy = null
var _underwater_quad: Sprite2D = null
var _mat: ShaderMaterial = null

var _accum: float = 0.0
var _bubble_accum: float = 0.0
var _time: float = 0.0

static var _white_tex: ImageTexture = null


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if not is_in_group(&"pf_water_bodies"):
		add_to_group(&"pf_water_bodies")
	_ensure_gpu_nodes()
	_rebuild_columns()
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFWaterPreset.builtin(preset_name).apply_to(self)
	_layout_gpu_layer()
	_resolve_interactors()


func _ensure_gpu_nodes() -> void:
	if _white_tex == null:
		var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_white_tex = ImageTexture.create_from_image(img)
	if _back_buf == null:
		_back_buf = BackBufferCopy.new()
		_back_buf.name = "_WaterBackBuffer"
		_back_buf.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		add_child(_back_buf)
	if _underwater_quad == null:
		_underwater_quad = Sprite2D.new()
		_underwater_quad.name = "_WaterRefractionBody"
		_underwater_quad.centered = false
		_underwater_quad.texture = _white_tex
		PFGrid.apply_nearest(_underwater_quad)
		_mat = PFShaderUtil.make_material(WATER_SHADER)
		_underwater_quad.material = _mat
		add_child(_underwater_quad)


func _layout_gpu_layer() -> void:
	if _underwater_quad == null or _back_buf == null:
		return
	var show_gpu: bool = not surface_overlay_only
	_back_buf.visible = show_gpu and enable_refraction
	_underwater_quad.visible = show_gpu
	_underwater_quad.position = Vector2.ZERO
	_underwater_quad.scale = Vector2(water_size.x * 0.5, water_size.y * 0.5)
	sync_shader()


func sync_shader() -> void:
	if _mat == null:
		return
	_mat.set_shader_parameter("virtual_resolution", virtual_resolution)
	_mat.set_shader_parameter("water_size_px", water_size)
	_mat.set_shader_parameter("refraction_px", refraction_px)
	_mat.set_shader_parameter("shallow_color", shallow_color)
	_mat.set_shader_parameter("deep_color", deep_color)
	_mat.set_shader_parameter("caustic_color", caustic_color)
	_mat.set_shader_parameter("caustic_strength", caustic_strength)
	_mat.set_shader_parameter("enable_refraction", enable_refraction)


func _rebuild_columns() -> void:
	var n: int = maxi(5, int(ceilf(water_size.x / maxf(2.0, column_spacing_px))) + 1)
	_heights.resize(n)
	_vels.resize(n)
	_left_deltas.resize(n)
	_right_deltas.resize(n)
	for i in n:
		_heights[i] = 0.0
		_vels[i] = 0.0


func add_interactor(node: Node2D) -> void:
	if node != null and not _interactors.has(node):
		_interactors.append(node)


func _resolve_interactors() -> void:
	for p in interactor_paths:
		if p != NodePath("") and has_node(p):
			var n: Node2D = get_node(p) as Node2D
			if n != null and not _interactors.has(n):
				_interactors.append(n)


## Создаёт реальный всплеск волны, брызги и расширяющийся круг в точке world_x.
func splash_at(world_x: float, force: float = 65.0, spawn_droplets: bool = true) -> void:
	if _heights.is_empty():
		return
	var lx: float = to_local(Vector2(world_x, global_position.y)).x
	if lx < -6.0 or lx > water_size.x + 6.0:
		return
	var col_idx: int = clampi(int(roundf(lx / maxf(2.0, column_spacing_px))), 1, _heights.size() - 2)
	var imp: float = clampf(force, -180.0, 180.0)
	_vels[col_idx] += imp
	_vels[col_idx - 1] += imp * 0.55
	_vels[col_idx + 1] += imp * 0.55

	if _ripples.size() < 24:
		_ripples.append({
			"x": clampf(lx, 4.0, water_size.x - 4.0),
			"y": randf_range(3.0, minf(16.0, water_size.y * 0.42)),
			"age": 0.0,
			"life": randf_range(0.45, 0.78),
			"max_rx": clampf(8.0 + absf(imp) * 0.16, 8.0, 26.0),
		})

	if spawn_droplets:
		var cnt: int = clampi(int(absf(imp) * 0.12), 3, 14)
		for _i in cnt:
			if _droplets.size() >= 48:
				break
			_droplets.append({
				"pos": Vector2(clampf(lx + randf_range(-4.0, 4.0), 2.0, water_size.x - 2.0), -1.0),
				"vel": Vector2(randf_range(-42.0, 42.0), -randf_range(34.0, 78.0 + absf(imp) * 0.35)),
				"age": 0.0,
				"life": randf_range(0.28, 0.58),
			})

	splashed.emit(world_x, absf(imp))


func raindrop_at(world_x: float) -> void:
	splash_at(world_x, randf_range(14.0, 26.0), false)


## Top-Down 2D splash / wading ripple anywhere inside the water rectangle.
func splash_at_2d(world_pos: Vector2, force: float = 50.0, spawn_droplets: bool = false) -> void:
	var lp: Vector2 = to_local(world_pos)
	if lp.x < 0.0 or lp.x > water_size.x or lp.y < 0.0 or lp.y > water_size.y:
		return
	var imp: float = clampf(force, -180.0, 180.0)
	if _ripples.size() < 32:
		_ripples.append({
			"x": clampf(lp.x, 4.0, water_size.x - 4.0),
			"y": clampf(lp.y, 4.0, water_size.y - 4.0),
			"age": 0.0,
			"life": randf_range(0.42, 0.72),
			"max_rx": clampf(6.0 + absf(imp) * 0.14, 6.0, 20.0),
			"topdown": true,
		})
	if spawn_droplets:
		for _i in clampi(int(absf(imp) * 0.08), 2, 8):
			if _droplets.size() >= 48:
				break
			_droplets.append({
				"pos": lp + Vector2(randf_range(-3.0, 3.0), randf_range(-2.0, 2.0)),
				"vel": Vector2(randf_range(-28.0, 28.0), randf_range(-24.0, 12.0)),
				"age": 0.0,
				"life": randf_range(0.18, 0.36),
				"topdown": true,
			})
	splashed.emit(world_pos.x, absf(imp))


func get_max_wave_amplitude() -> float:
	var mx: float = 0.0
	for h in _heights:
		mx = maxf(mx, absf(h))
	return mx


func get_active_ripple_count() -> int:
	return _ripples.size()


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001 or _heights.is_empty():
		return

	_time += dt

	# 1. Фиксированный шаг 1/60s для стабильности 1D-уравнения мелкой воды на любой частоте кадров
	_accum += dt
	var step_dt: float = 1.0 / 60.0
	var substeps: int = 0
	while _accum >= step_dt and substeps < 3:
		_accum -= step_dt
		_step_water_columns(step_dt)
		substeps += 1

	# 2. Реакция на движение интеракторов рядом с водой или внутри неё
	if not Engine.is_editor_hint():
		_resolve_interactors()
		for act in _interactors:
			if not is_instance_valid(act):
				continue
			var lp: Vector2 = to_local(act.global_position)
			var aid: int = act.get_instance_id()
			var prev: Vector2 = _prev_actor_pos.get(aid, lp) as Vector2
			var vel: Vector2 = (lp - prev) / dt
			_prev_actor_pos[aid] = lp
			if projection_mode == 1:
				if lp.x >= 0.0 and lp.x <= water_size.x and lp.y >= 0.0 and lp.y <= water_size.y and vel.length() > 18.0:
					if randf() < 0.30:
						splash_at_2d(act.global_position, clampf(vel.length() * 0.35, 16.0, 72.0), vel.length() > 90.0)
			elif lp.x >= 0.0 and lp.x <= water_size.x:
				# Проход прямо в воде или энергичный бег/прыжок у кромки причала над водой
				if lp.y >= -6.0 and lp.y <= water_size.y + 8.0 and vel.length() > 35.0:
					if randf() < 0.25:
						splash_at(act.global_position.x, clampf(vel.length() * 0.45, 22.0, 90.0), vel.y > 40.0)
				elif lp.y < -6.0 and lp.y > -24.0 and absf(vel.x) > 130.0 and randf() < 0.16:
					# Ударный порыв рывка над каналом гонит рябь по поверхности!
					raindrop_at(act.global_position.x)

	# 3. Брызги
	var alive_d: Array[Dictionary] = []
	for dr in _droplets:
		var a: float = float(dr["age"]) + dt
		var p: Vector2 = dr["pos"] as Vector2
		var is_td: bool = bool(dr.get("topdown", false))
		if a < float(dr["life"]) and (is_td or p.y <= 4.0):
			dr["age"] = a
			var v: Vector2 = dr["vel"] as Vector2
			if not is_td:
				v.y += 240.0 * dt
			else:
				v = v.move_toward(Vector2.ZERO, 95.0 * dt)
			dr["vel"] = v
			dr["pos"] = p + v * dt
			alive_d.append(dr)
	_droplets = alive_d

	# 4. Круги на воде
	var alive_r: Array[Dictionary] = []
	for rp in _ripples:
		var a: float = float(rp["age"]) + dt
		if a < float(rp["life"]):
			rp["age"] = a
			alive_r.append(rp)
	_ripples = alive_r

	# 5. Подводные пузырьки
	if bubble_rate > 0.05:
		_bubble_accum += bubble_rate * dt
		if _bubble_accum >= 1.0 and _bubbles.size() < 18:
			_bubble_accum -= 1.0
			_bubbles.append({
				"pos": Vector2(randf_range(8.0, water_size.x - 8.0), randf_range(water_size.y * 0.55, water_size.y - 4.0)),
				"vy": randf_range(10.0, 22.0),
				"seed": randf_range(0.0, 100.0),
			})
	var alive_b: Array[Dictionary] = []
	for bb in _bubbles:
		var p: Vector2 = bb["pos"] as Vector2
		p.y -= float(bb["vy"]) * dt
		p.x += sin(_time * 4.5 + float(bb["seed"])) * 5.0 * dt
		if p.y > 2.0:
			bb["pos"] = p
			alive_b.append(bb)
	_bubbles = alive_b

	queue_redraw()


func _step_water_columns(dt: float) -> void:
	var n: int = _heights.size()
	for i in n:
		var acc: float = -spring_tension * _heights[i] - spring_damping * _vels[i]
		_vels[i] += acc * dt
		_heights[i] = clampf(_heights[i] + _vels[i] * dt, -10.0, 10.0)

	# 2 прохода распространения волны по соседним столбцам
	for _pass in 2:
		for i in n:
			if i > 0:
				_left_deltas[i] = wave_spread * (_heights[i] - _heights[i - 1])
				_vels[i - 1] += _left_deltas[i]
			if i < n - 1:
				_right_deltas[i] = wave_spread * (_heights[i] - _heights[i + 1])
				_vels[i + 1] += _right_deltas[i]
		for i in n:
			if i > 0:
				_heights[i - 1] += _left_deltas[i] * 0.25
			if i < n - 1:
				_heights[i + 1] += _right_deltas[i] * 0.25


func _draw() -> void:
	var n: int = _heights.size()
	if n < 2:
		return

	# 1. Физическая линия гребня волн (Side-View) или мягкая кромка берега (Top-Down)
	if projection_mode == 1:
		var border_c := Color(foam_color.r, foam_color.g, foam_color.b, 0.45)
		draw_rect(Rect2(Vector2.ZERO, water_size), border_c, false, 1.0)
	else:
		var prev_pt := Vector2.ZERO
		for i in n:
			var lx: float = minf(water_size.x, float(i) * column_spacing_px)
			var swell: float = sin(lx * 0.075 - _time * 2.2) * ambient_swell_px
			var ly: float = clampf(_heights[i] + swell, -8.0, 8.0)
			var pt := PFGrid.snap_vec2(Vector2(lx, ly))
			if i > 0:
				var crest_energy: float = clampf(absf(_heights[i]) * 0.35 + absf(_vels[i]) * 0.012, 0.0, 1.0)
				var line_c: Color = foam_color.lerp(Color("#e8fbff"), crest_energy * 0.65)
				line_c.a = clampf(0.55 + crest_energy * 0.42, 0.0, 0.95)
				draw_line(prev_pt, pt, line_c, 1.0)
				if crest_energy > 0.32:
					draw_rect(Rect2(pt + Vector2(0.0, 1.0), Vector2(2.0, 1.0)), Color(foam_color.r, foam_color.g, foam_color.b, crest_energy * 0.72))
			prev_pt = pt

	# 2. Расширяющиеся пиксельные круги на поверхности воды
	for rp in _ripples:
		var u: float = clampf(float(rp["age"]) / maxf(0.05, float(rp["life"])), 0.0, 1.0)
		var rx: float = roundf(lerpf(2.0, float(rp["max_rx"]), u))
		var aspect: float = 0.62 if bool(rp.get("topdown", projection_mode == 1)) else 0.24
		var ry: float = maxf(1.0, roundf(rx * aspect))
		var cx: float = PFGrid.snap_float(float(rp["x"]))
		var cy: float = PFGrid.snap_float(float(rp["y"]))
		var a: float = clampf((1.0 - u) * 0.72, 0.0, 1.0)
		var rc := Color(foam_color.r, foam_color.g, foam_color.b, a)
		draw_line(Vector2(cx - rx, cy), Vector2(cx - rx * 0.4, cy - ry), rc, 1.0)
		draw_line(Vector2(cx + rx * 0.4, cy - ry), Vector2(cx + rx, cy), rc, 1.0)
		draw_line(Vector2(cx - rx * 0.7, cy + ry), Vector2(cx + rx * 0.7, cy + ry), Color(rc.r, rc.g, rc.b, a * 0.65), 1.0)

	# 3. Брызги капель
	for dr in _droplets:
		var p: Vector2 = PFGrid.snap_vec2(dr["pos"] as Vector2)
		var u: float = clampf(float(dr["age"]) / maxf(0.05, float(dr["life"])), 0.0, 1.0)
		var col := Color(foam_color.r, foam_color.g, foam_color.b, clampf(1.0 - u * 0.85, 0.0, 1.0))
		draw_rect(Rect2(p, Vector2(2.0 if u < 0.45 else 1.0, 1.0)), col)

	# 4. Подводные пузырьки
	for bb in _bubbles:
		var p: Vector2 = PFGrid.snap_vec2(bb["pos"] as Vector2)
		draw_rect(Rect2(p, Vector2(1.0, 1.0)), Color(caustic_color.r, caustic_color.g, caustic_color.b, 0.58))
