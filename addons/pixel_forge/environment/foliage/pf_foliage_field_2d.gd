@tool
class_name PFFoliageField2D
extends Node2D
## 4.2 Interactive Foliage — Интерактивная полоса пиксельной травы, камыша и цветов:
## - Пружинно-демпферное отклонение каждого стебля от проходящих персонажей и рывков;
## - Распространяющиеся волны ветра (синхронизируются с PFWeatherController2D);
## - Реагирующие на прикосновение цветки с осыпающимися пиксельными лепестками;
## - Жёсткая посадка корней по ground_sampler или горизонтальной кромке (нуль парящих травинок).

@export_enum("custom", "harbor_reeds", "dark_forest_grass", "autumn_meadow", "courtyard_willow") var preset_name: String = "harbor_reeds":
	set(v):
		preset_name = v
		if v != "custom":
			PFFoliagePreset.builtin(v).apply_to(self)

@export_range(16.0, 720.0, 4.0) var field_width_px: float = 120.0:
	set(v):
		field_width_px = maxf(16.0, v)
		rebuild_field()

@export_range(4, 96, 2) var blade_count: int = 32:
	set(v):
		blade_count = clampi(v, 4, 96)
		rebuild_field()

@export_range(3.0, 24.0, 1.0) var blade_height_min: float = 6.0
@export_range(4.0, 32.0, 1.0) var blade_height_max: float = 13.0
@export_range(0.0, 0.8, 0.02) var flower_ratio: float = 0.22
@export var layout_seed: int = 42:
	set(v):
		layout_seed = v
		rebuild_field()

@export_group("Wind & Spring Physics")
@export_range(5.0, 80.0, 1.0) var spring_stiffness: float = 26.0
@export_range(1.0, 12.0, 0.2) var spring_damping: float = 4.0
@export_range(-80.0, 80.0, 1.0) var base_wind_x: float = 14.0
@export_range(0.01, 0.2, 0.005) var wind_wave_freq: float = 0.055
@export_range(0.5, 8.0, 0.1) var wind_wave_speed: float = 2.6
@export_range(8.0, 36.0, 1.0) var push_radius_px: float = 16.0
@export_range(0.2, 3.0, 0.1) var push_strength: float = 1.45
@export var use_weather_wind: bool = true

@export_group("Palette")
@export var color_base: Color = Color("#1b2a30")
@export var color_mid: Color = Color("#314d52")
@export var color_tip: Color = Color("#638f8a")
@export var flower_color: Color = Color("#9ce8dc")

@export var interactor_paths: Array[NodePath] = []

# Плоские массивы состояния травинок
var _bx := PackedFloat32Array()
var _by := PackedFloat32Array()
var _bh := PackedFloat32Array()
var _bthick := PackedFloat32Array()
var _bphase := PackedFloat32Array()
var _bangle := PackedFloat32Array()
var _bvel := PackedFloat32Array()
var _bflower := PackedByteArray()

var _petals: Array[Dictionary] = []
var _interactors: Array[Node2D] = []
var _prev_interactor_x: Dictionary = {}
var _ground_sampler: Callable = Callable()
var _time: float = 0.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFFoliagePreset.builtin(preset_name).apply_to(self)
	else:
		rebuild_field()
	_resolve_interactors()


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb
	rebuild_field()


func add_interactor(node: Node2D) -> void:
	if node != null and not _interactors.has(node):
		_interactors.append(node)


func _resolve_interactors() -> void:
	for p in interactor_paths:
		if p != NodePath("") and has_node(p):
			var n: Node2D = get_node(p) as Node2D
			if n != null and not _interactors.has(n):
				_interactors.append(n)


func rebuild_field() -> void:
	var n: int = clampi(blade_count, 4, 96)
	_bx.resize(n)
	_by.resize(n)
	_bh.resize(n)
	_bthick.resize(n)
	_bphase.resize(n)
	_bangle.resize(n)
	_bvel.resize(n)
	_bflower.resize(n)

	var rng := RandomNumberGenerator.new()
	rng.seed = layout_seed
	var step: float = field_width_px / float(maxi(1, n))
	for i in n:
		var lx: float = clampf((float(i) + 0.5) * step + rng.randf_range(-step * 0.42, step * 0.42), 1.0, field_width_px - 1.0)
		var ly: float = 0.0
		if _ground_sampler.is_valid() and is_inside_tree():
			var wx: float = global_position.x + lx
			var r: Variant = _ground_sampler.call(wx)
			var gy: float = float((r as Dictionary).get("y", global_position.y)) if r is Dictionary else float(r)
			ly = gy - global_position.y
		_bx[i] = PFGrid.snap_float(lx)
		_by[i] = PFGrid.snap_float(ly)
		_bh[i] = roundf(rng.randf_range(blade_height_min, maxf(blade_height_min, blade_height_max)))
		_bthick[i] = 2.0 if _bh[i] >= 10.0 and (i % 3 == 0) else 1.0
		_bphase[i] = rng.randf_range(0.0, TAU)
		_bangle[i] = 0.0
		_bvel[i] = 0.0
		_bflower[i] = 1 if (rng.randf() < flower_ratio and _bh[i] >= blade_height_min + 2.0) else 0
	queue_redraw()


func get_max_deflection_rad() -> float:
	var mx: float = 0.0
	for a in _bangle:
		mx = maxf(mx, absf(a))
	return mx


func apply_gust_impulse(force_x: float) -> void:
	for i in _bvel.size():
		_bvel[i] += force_x * randf_range(0.025, 0.055)


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.033)
	if dt <= 0.0001 or _bx.is_empty():
		return

	_time += dt
	var weather: PFWeatherController2D = PFWeatherController2D.find(get_tree()) if (use_weather_wind and not Engine.is_editor_hint()) else null

	# Собираем позиции и скорости интеракторов в локальном пространстве поля
	var actor_pts: Array[Vector3] = []  # (local_x, local_y, vel_x)
	if not Engine.is_editor_hint():
		_resolve_interactors()
		for act in _interactors:
			if not is_instance_valid(act):
				continue
			var lp: Vector2 = to_local(act.global_position)
			var aid: int = act.get_instance_id()
			var prev_x: float = float(_prev_interactor_x.get(aid, lp.x))
			var vx: float = clampf((lp.x - prev_x) / dt, -260.0, 260.0)
			_prev_interactor_x[aid] = lp.x
			actor_pts.append(Vector3(lp.x, lp.y, vx))

	var n: int = _bx.size()
	for i in n:
		var bx: float = _bx[i]
		var by: float = _by[i]
		var wx_world: float = global_position.x + bx

		# Бегущая пространственная волна ветра (travelling wind wave)
		var wind_val: float = base_wind_x
		if weather != null:
			wind_val = weather.get_wind_vector(wx_world).x
		var wave: float = sin(wx_world * wind_wave_freq - _time * wind_wave_speed + _bphase[i] * 0.25)
		var target_ang: float = clampf((wind_val * 0.011) + wave * (0.14 + absf(wind_val) * 0.004), -0.82, 0.82)

		# Отклонение от проходящих персонажей (трава и цветы мягко расступаются)
		for ap in actor_pts:
			var dx: float = bx - ap.x
			var dy: float = absf(by - ap.y)
			if absf(dx) < push_radius_px and dy < 26.0:
				var prox: float = 1.0 - absf(dx) / maxf(1.0, push_radius_px)
				var push_dir: float = signf(ap.z) if absf(ap.z) > 16.0 else (1.0 if dx >= 0.0 else -1.0)
				var bend_impulse: float = push_dir * prox * push_strength * (1.0 + absf(ap.z) * 0.008)
				target_ang = clampf(target_ang + bend_impulse * 0.65, -1.18, 1.18)
				_bvel[i] += bend_impulse * 4.5 * dt
				# Осыпание редких лепестков цветка при быстром касании
				if _bflower[i] == 1 and absf(ap.z) > 55.0 and _petals.size() < 24 and randf() < 0.05:
					var h: float = _bh[i]
					var tip: Vector2 = Vector2(bx + sin(_bangle[i]) * h, by - cos(_bangle[i]) * h)
					_petals.append({
						"pos": tip,
						"vel": Vector2(push_dir * randf_range(12.0, 32.0), randf_range(-18.0, -4.0)),
						"age": 0.0,
						"life": randf_range(0.55, 1.05),
						"seed": randf_range(0.0, 10.0),
					})

		# Затухающая пружина возврата стебля
		var acc: float = spring_stiffness * (target_ang - _bangle[i]) - spring_damping * _bvel[i]
		_bvel[i] += acc * dt
		_bangle[i] = clampf(_bangle[i] + _bvel[i] * dt, -1.25, 1.25)

	# Обновление осыпающихся лепестков
	if not _petals.is_empty():
		var alive_p: Array[Dictionary] = []
		for pt in _petals:
			var a: float = float(pt["age"]) + dt
			if a < float(pt["life"]):
				pt["age"] = a
				var v: Vector2 = pt["vel"] as Vector2
				v.x += sin(_time * 5.0 + float(pt["seed"])) * 14.0 * dt
				v.y = minf(26.0, v.y + 38.0 * dt)
				pt["vel"] = v
				pt["pos"] = (pt["pos"] as Vector2) + v * dt
				alive_p.append(pt)
		_petals = alive_p

	queue_redraw()


func _draw() -> void:
	var n: int = _bx.size()
	for i in n:
		var root := Vector2(_bx[i], _by[i])
		var h: float = _bh[i]
		var ang: float = _bangle[i]
		var mid: Vector2 = PFGrid.snap_vec2(root + Vector2(sin(ang * 0.55) * (h * 0.52), -cos(ang * 0.55) * (h * 0.52)))
		var tip: Vector2 = PFGrid.snap_vec2(root + Vector2(sin(ang) * h, -cos(ang) * h))
		var thick: float = _bthick[i]

		# Трёхтоновая пиксельная травинка (тёмный корень -> средняя часть -> подсвеченный кончик)
		draw_line(root, mid, color_base, thick)
		draw_line(mid, tip, color_mid, 1.0)
		draw_rect(Rect2(tip, Vector2(1.0, 1.0)), color_tip)

		# Интерактивный пиксельный цветок на верхушке
		if _bflower[i] == 1:
			draw_rect(Rect2(tip + Vector2(-1.0, -1.0), Vector2(2.0, 2.0)), flower_color)
			draw_rect(Rect2(tip + Vector2(0.0, -1.0), Vector2(1.0, 1.0)), flower_color.lightened(0.32))

	for pt in _petals:
		var p: Vector2 = PFGrid.snap_vec2(pt["pos"] as Vector2)
		var u: float = clampf(float(pt["age"]) / maxf(0.05, float(pt["life"])), 0.0, 1.0)
		draw_rect(Rect2(p, Vector2(1.0, 1.0)), Color(flower_color.r, flower_color.g, flower_color.b, clampf(1.0 - u, 0.0, 1.0)))
