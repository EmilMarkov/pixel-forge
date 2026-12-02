@tool
class_name PFGridFluid2D
extends Node2D
## Модуль Д9: Pixel Fluid Simulation — Эйлерова 2D-симуляция дыма, пара и газов в пиксельной сетке (Stable Fluids):
## - Поля скорости (vx, vy) + проекция несжимаемости (реальные завихрения и клубы!);
## - Полулагранжева адвекция плотности и скорости на плоских PackedFloat32Array без аллокаций;
## - Квантованный 3-ступенчатый пиксельный рендер с Bayer 4x4 дизерингом в ImageTexture (NEAREST);
## - Физическое взаимодействие с проходящими персонажами (вихри следа) и импульсами ударов!

const _BAYER4: Array[int] = [
	0, 8, 2, 10,
	12, 4, 14, 6,
	3, 11, 1, 9,
	15, 7, 13, 5,
]

@export_enum("custom", "incense_smoke", "arcane_jade_mist", "boiler_steam", "crimson_miasma") var preset_name: String = "incense_smoke":
	set(v):
		preset_name = v
		if v != "custom":
			PFFluidPreset.builtin(v).apply_to(self)

@export var grid_size: Vector2i = Vector2i(32, 28):
	set(v):
		grid_size = Vector2i(clampi(v.x, 10, 64), clampi(v.y, 10, 64))
		_allocate_grid()

@export_range(1, 6, 1) var cell_px: int = 2:
	set(v):
		cell_px = clampi(v, 1, 6)
		_sync_sprite_scale()

@export_group("Simulation Physics")
@export_range(-80.0, 40.0, 1.0) var buoyancy_y: float = -22.0
@export_range(-40.0, 40.0, 1.0) var base_wind_x: float = 3.0
@export_range(0.85, 0.995, 0.005) var dissipation: float = 0.968
@export_range(0.85, 0.998, 0.002) var velocity_damp: float = 0.98
@export_range(2, 8, 1) var solver_iterations: int = 4
@export_range(10.0, 60.0, 2.0) var sim_fps: float = 30.0
@export var use_weather_wind: bool = true

@export_group("Continuous Emitter")
@export var emitter_enabled: bool = true
@export var emitter_uv: Vector2 = Vector2(0.5, 0.88)
@export_range(0.0, 8.0, 0.1) var emitter_rate: float = 2.2
@export_range(1, 4, 1) var emitter_radius_cells: int = 2

@export_group("Pixel Palette")
@export var color_edge: Color = Color(0.28, 0.32, 0.44, 0.34)
@export var color_mid: Color = Color(0.54, 0.60, 0.72, 0.56)
@export var color_core: Color = Color(0.84, 0.88, 0.95, 0.74)
@export_range(0.0, 1.0, 0.05) var dither_strength: float = 0.65
@export var unshaded: bool = true
@export var editor_preview: bool = true
@export var interactor_paths: Array[NodePath] = []

var _w: int = 32
var _h: int = 28
var _vx := PackedFloat32Array()
var _vy := PackedFloat32Array()
var _vx0 := PackedFloat32Array()
var _vy0 := PackedFloat32Array()
var _dens := PackedFloat32Array()
var _dens0 := PackedFloat32Array()
var _div := PackedFloat32Array()
var _p := PackedFloat32Array()

var _img: Image = null
var _tex: ImageTexture = null
var _sprite: Sprite2D = null
var _accum: float = 0.0
var _time: float = 0.0
var _interactors: Array[Node2D] = []
var _prev_actor_pos: Dictionary = {}


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFFluidPreset.builtin(preset_name).apply_to(self)
	_allocate_grid()
	_resolve_interactors()


func _allocate_grid() -> void:
	_w = clampi(grid_size.x, 10, 64)
	_h = clampi(grid_size.y, 10, 64)
	var n: int = _w * _h
	_vx.resize(n)
	_vy.resize(n)
	_vx0.resize(n)
	_vy0.resize(n)
	_dens.resize(n)
	_dens0.resize(n)
	_div.resize(n)
	_p.resize(n)
	clear_fluid()

	_img = Image.create(_w, _h, false, Image.FORMAT_RGBA8)
	_img.fill(Color(0.0, 0.0, 0.0, 0.0))
	_tex = ImageTexture.create_from_image(_img)

	if _sprite == null:
		_sprite = Sprite2D.new()
		_sprite.name = "_FluidCanvas"
		_sprite.centered = false
		PFGrid.apply_nearest(_sprite)
		if unshaded:
			var m := CanvasItemMaterial.new()
			m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
			_sprite.material = m
		add_child(_sprite)
	_sprite.texture = _tex
	_sync_sprite_scale()


func _sync_sprite_scale() -> void:
	if _sprite != null:
		_sprite.scale = Vector2(float(cell_px), float(cell_px))


func clear_fluid() -> void:
	var n: int = _w * _h
	for i in n:
		_vx[i] = 0.0
		_vy[i] = 0.0
		_dens[i] = 0.0


func add_interactor(node: Node2D) -> void:
	if node != null and not _interactors.has(node):
		_interactors.append(node)


func _resolve_interactors() -> void:
	for p in interactor_paths:
		if p != NodePath("") and has_node(p):
			var n: Node2D = get_node(p) as Node2D
			if n != null and not _interactors.has(n):
				_interactors.append(n)


func add_density_world(world_pos: Vector2, amount: float, vel_cells: Vector2 = Vector2.ZERO, radius_cells: int = 2) -> void:
	var lp: Vector2 = to_local(world_pos)
	var cx: int = int(floorf(lp.x / float(cell_px)))
	var cy: int = int(floorf(lp.y / float(cell_px)))
	_inject_cell(cx, cy, amount, vel_cells, radius_cells)


func add_velocity_impulse_world(world_pos: Vector2, vel_px_s: Vector2, radius_cells: int = 3) -> void:
	var lp: Vector2 = to_local(world_pos)
	var cx: int = int(floorf(lp.x / float(cell_px)))
	var cy: int = int(floorf(lp.y / float(cell_px)))
	_inject_cell(cx, cy, 0.0, vel_px_s / maxf(1.0, float(cell_px)), radius_cells)


func get_total_density() -> float:
	var s: float = 0.0
	for v in _dens:
		s += v
	return s


func _inject_cell(cx: int, cy: int, amount: float, vel: Vector2, rad: int) -> void:
	if cx < -rad or cx >= _w + rad or cy < -rad or cy >= _h + rad:
		return
	var r: int = maxi(1, rad)
	for oy in range(-r, r + 1):
		var y: int = cy + oy
		if y <= 0 or y >= _h - 1:
			continue
		for ox in range(-r, r + 1):
			var x: int = cx + ox
			if x <= 0 or x >= _w - 1:
				continue
			var d2: float = float(ox * ox + oy * oy)
			var fall: float = clampf(1.0 - d2 / float(r * r + 1), 0.0, 1.0)
			if fall <= 0.0:
				continue
			var idx: int = y * _w + x
			_dens[idx] = clampf(_dens[idx] + amount * fall, 0.0, 2.5)
			_vx[idx] = clampf(_vx[idx] + vel.x * fall, -45.0, 45.0)
			_vy[idx] = clampf(_vy[idx] + vel.y * fall, -45.0, 45.0)


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001 or _dens.is_empty():
		return
	if Engine.is_editor_hint() and not editor_preview:
		return

	_time += dt
	var step_dt: float = 1.0 / clampf(sim_fps, 10.0, 60.0)
	_accum += dt
	var steps: int = 0
	while _accum >= step_dt and steps < 2:
		_accum -= step_dt
		_step_fluid(step_dt)
		steps += 1
	if steps > 0:
		_upload_quantized_texture()


func _step_fluid(dt: float) -> void:
	var weather: PFWeatherController2D = PFWeatherController2D.find(get_tree()) if (use_weather_wind and not Engine.is_editor_hint()) else null
	var wind_x: float = (weather.get_wind_vector(global_position.x).x * 0.22) if weather != null else base_wind_x

	# 1. Источник дыма/пара
	if emitter_enabled and emitter_rate > 0.0:
		var ex: int = clampi(int(roundf(emitter_uv.x * float(_w - 1))), 2, _w - 3)
		var ey: int = clampi(int(roundf(emitter_uv.y * float(_h - 1))), 2, _h - 3)
		var swirl_x: float = sin(_time * 3.1) * 4.5 + wind_x * 0.4
		_inject_cell(ex, ey, emitter_rate * dt * 10.0, Vector2(swirl_x, buoyancy_y * 0.35), emitter_radius_cells)

	# 2. Вихри от проходящих персонажей
	if not Engine.is_editor_hint():
		_resolve_interactors()
		var box_w: float = float(_w * cell_px)
		var box_h: float = float(_h * cell_px)
		for act in _interactors:
			if not is_instance_valid(act):
				continue
			var lp: Vector2 = to_local(act.global_position + Vector2(0.0, -20.0))
			var aid: int = act.get_instance_id()
			var prev: Vector2 = _prev_actor_pos.get(aid, lp) as Vector2
			var vel: Vector2 = (lp - prev) / dt
			_prev_actor_pos[aid] = lp
			if lp.x >= -8.0 and lp.x <= box_w + 8.0 and lp.y >= -8.0 and lp.y <= box_h + 8.0 and vel.length() > 14.0:
				var cx: int = int(floorf(lp.x / float(cell_px)))
				var cy: int = int(floorf(lp.y / float(cell_px)))
				_inject_cell(cx, cy, 0.0, (vel / float(cell_px)) * 0.22, 3)

	# 3. Силы плавучести, ветра и затухания скорости
	var n: int = _w * _h
	for i in n:
		var d: float = _dens[i]
		if d > 0.01:
			_vy[i] += buoyancy_y * minf(1.2, d) * dt
			_vx[i] += wind_x * minf(1.0, d) * dt
		_vx[i] *= velocity_damp
		_vy[i] *= velocity_damp

	# 4. Проекция несжимаемости (формирует реальные завихрения и клубы)
	_project(_vx, _vy)

	# 5. Адвекция скорости
	for i in n:
		_vx0[i] = _vx[i]
		_vy0[i] = _vy[i]
	_advect(_vx, _vx0, _vx0, _vy0, dt)
	_advect(_vy, _vy0, _vx0, _vy0, dt)
	_project(_vx, _vy)

	# 6. Адвекция плотности и плавное рассеивание
	for i in n:
		_dens0[i] = _dens[i]
	_advect(_dens, _dens0, _vx, _vy, dt)
	for i in n:
		_dens[i] *= dissipation
		if _dens[i] < 0.008:
			_dens[i] = 0.0


func _project(u: PackedFloat32Array, v: PackedFloat32Array) -> void:
	for y in range(1, _h - 1):
		var row: int = y * _w
		for x in range(1, _w - 1):
			var i: int = row + x
			_div[i] = -0.5 * (u[i + 1] - u[i - 1] + v[i + _w] - v[i - _w])
			_p[i] = 0.0

	for _k in solver_iterations:
		for y in range(1, _h - 1):
			var row: int = y * _w
			for x in range(1, _w - 1):
				var i: int = row + x
				_p[i] = (_div[i] + _p[i - 1] + _p[i + 1] + _p[i - _w] + _p[i + _w]) * 0.25

	for y in range(1, _h - 1):
		var row: int = y * _w
		for x in range(1, _w - 1):
			var i: int = row + x
			u[i] -= 0.5 * (_p[i + 1] - _p[i - 1])
			v[i] -= 0.5 * (_p[i + _w] - _p[i - _w])


func _advect(dst: PackedFloat32Array, src: PackedFloat32Array, u: PackedFloat32Array, v: PackedFloat32Array, dt: float) -> void:
	var max_x: float = float(_w) - 1.5
	var max_y: float = float(_h) - 1.5
	for y in range(1, _h - 1):
		var row: int = y * _w
		for x in range(1, _w - 1):
			var i: int = row + x
			var bx: float = clampf(float(x) - dt * u[i], 0.5, max_x)
			var by: float = clampf(float(y) - dt * v[i], 0.5, max_y)
			var i0: int = int(floorf(bx))
			var j0: int = int(floorf(by))
			var s1: float = bx - float(i0)
			var s0: float = 1.0 - s1
			var t1: float = by - float(j0)
			var t0: float = 1.0 - t1
			var r0: int = j0 * _w
			var r1: int = (j0 + 1) * _w
			dst[i] = s0 * (t0 * src[r0 + i0] + t1 * src[r1 + i0]) + s1 * (t0 * src[r0 + i0 + 1] + t1 * src[r1 + i0 + 1])


func _upload_quantized_texture() -> void:
	if _img == null or _tex == null:
		return
	var empty := Color(0.0, 0.0, 0.0, 0.0)
	for y in _h:
		var row: int = y * _w
		var by: int = (y & 3) * 4
		for x in _w:
			var raw: float = clampf(_dens[row + x], 0.0, 1.0)
			if raw < 0.06:
				_img.set_pixel(x, y, empty)
				continue
			var b: float = (float(_BAYER4[by + (x & 3)]) + 0.5) / 16.0 - 0.5
			var q: float = clampf(raw + b * dither_strength * 0.28, 0.0, 1.0)
			if q < 0.14:
				_img.set_pixel(x, y, empty)
			elif q < 0.36:
				_img.set_pixel(x, y, color_edge)
			elif q < 0.68:
				_img.set_pixel(x, y, color_mid)
			else:
				_img.set_pixel(x, y, color_core)
	_tex.update(_img)
