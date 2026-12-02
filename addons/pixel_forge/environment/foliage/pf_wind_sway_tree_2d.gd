@tool
class_name PFWindSwayTree2D
extends Node2D
## 4.2 Interactive Foliage — Процедурное пиксельное дерево с покачиванием кроны на ветру
## и осыпающейся листвой. Корень жёстко посажен на локальном y = 0.

@export_enum("custom", "courtyard_willow", "dark_forest_grass", "autumn_meadow", "harbor_reeds") var preset_name: String = "courtyard_willow":
	set(v):
		preset_name = v
		if v != "custom":
			PFFoliagePreset.builtin(v).apply_to(self)

@export_range(28.0, 120.0, 2.0) var trunk_height_px: float = 52.0:
	set(v):
		trunk_height_px = v
		rebuild_tree()

@export_range(16.0, 72.0, 2.0) var crown_width_px: float = 42.0:
	set(v):
		crown_width_px = v
		rebuild_tree()

@export var tree_seed: int = 19:
	set(v):
		tree_seed = v
		rebuild_tree()

@export_group("Wind & Falling Leaves")
@export var use_weather_wind: bool = true
@export_range(-80.0, 80.0, 1.0) var base_wind_x: float = 16.0
@export_range(0.0, 8.0, 0.2) var leaf_shed_rate: float = 1.4
@export_range(4, 32, 2) var max_falling_leaves: int = 16

@export_group("Palette")
@export var trunk_dark: Color = Color("#262228")
@export var trunk_light: Color = Color("#423c46")
@export var foliage_dark: Color = Color("#18252c")
@export var foliage_mid: Color = Color("#2d474d")
@export var foliage_light: Color = Color("#57807c")
@export var leaf_particle_color: Color = Color("#88c4b8")

var _clusters: Array[Dictionary] = []  # { "offset": Vector2, "rx": float, "ry": float, "phase": float, "weight": float }
var _leaves: Array[Dictionary] = []
var _sway_angle: float = 0.0
var _sway_vel: float = 0.0
var _time: float = 0.0
var _leaf_accum: float = 0.0


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFFoliagePreset.builtin(preset_name).apply_to(self)
	else:
		rebuild_tree()


func rebuild_tree() -> void:
	_clusters.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var top_y: float = -trunk_height_px
	var hw: float = crown_width_px * 0.5
	var specs: Array = [
		[Vector2(-hw * 0.52, top_y + 10.0), hw * 0.58, hw * 0.42, 0.85],
		[Vector2(hw * 0.54, top_y + 12.0), hw * 0.55, hw * 0.40, 0.90],
		[Vector2(-hw * 0.22, top_y + 2.0), hw * 0.65, hw * 0.48, 1.05],
		[Vector2(hw * 0.24, top_y + 3.0), hw * 0.62, hw * 0.46, 1.08],
		[Vector2(0.0, top_y - 6.0), hw * 0.56, hw * 0.44, 1.20],
	]
	for s in specs:
		_clusters.append({
			"offset": s[0] as Vector2,
			"rx": float(s[1]),
			"ry": float(s[2]),
			"weight": float(s[3]),
			"phase": rng.randf_range(0.0, TAU),
		})
	queue_redraw()


func trigger_rustle(dir_x: float = 1.0, spawn_leaves: int = 5) -> void:
	_sway_vel += signf(dir_x if absf(dir_x) > 0.01 else 1.0) * 1.4
	for _i in spawn_leaves:
		_spawn_leaf(dir_x * 16.0)


func _spawn_leaf(wind_x: float) -> void:
	if _leaves.size() >= max_falling_leaves or _clusters.is_empty():
		return
	var cl: Dictionary = _clusters[randi() % _clusters.size()]
	var off: Vector2 = cl["offset"] as Vector2
	var rx: float = float(cl["rx"])
	var ry: float = float(cl["ry"])
	_leaves.append({
		"pos": off + Vector2(randf_range(-rx * 0.7, rx * 0.7), randf_range(-ry * 0.3, ry * 0.6)),
		"vel": Vector2(wind_x * 0.45 + randf_range(-8.0, 8.0), randf_range(8.0, 18.0)),
		"age": 0.0,
		"life": randf_range(1.6, 3.0),
		"seed": randf_range(0.0, 100.0),
	})


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return
	_time += dt

	var weather: PFWeatherController2D = PFWeatherController2D.find(get_tree()) if (use_weather_wind and not Engine.is_editor_hint()) else null
	var wind_x: float = weather.get_wind_vector(global_position.x).x if weather != null else base_wind_x
	var target_ang: float = clampf(wind_x * 0.0042 + sin(_time * 1.75 + global_position.x * 0.02) * 0.045, -0.26, 0.26)
	var acc: float = 14.0 * (target_ang - _sway_angle) - 2.8 * _sway_vel
	_sway_vel += acc * dt
	_sway_angle = clampf(_sway_angle + _sway_vel * dt, -0.32, 0.32)

	var eff_rate: float = leaf_shed_rate * (1.0 + absf(wind_x) * 0.04)
	if eff_rate > 0.01:
		_leaf_accum += eff_rate * dt
		if _leaf_accum >= 1.0:
			_leaf_accum -= 1.0
			_spawn_leaf(wind_x)

	var alive: Array[Dictionary] = []
	for lf in _leaves:
		var a: float = float(lf["age"]) + dt
		var p: Vector2 = lf["pos"] as Vector2
		if a < float(lf["life"]) and p.y < 1.0:
			lf["age"] = a
			var v: Vector2 = lf["vel"] as Vector2
			var flutter: float = sin(_time * 4.2 + float(lf["seed"])) * 16.0
			v.x = lerpf(v.x, wind_x * 0.52 + flutter, dt * 2.5)
			v.y = clampf(v.y + 8.0 * dt, 8.0, 24.0)
			lf["vel"] = v
			lf["pos"] = p + v * dt
			alive.append(lf)
	_leaves = alive
	queue_redraw()


func _draw() -> void:
	# 1. Корень и ствол (жёстко стоит на y = 0, верхушка мягко гнётся по _sway_angle)
	var top_shift: float = sin(_sway_angle) * trunk_height_px * 0.55
	var base_l := Vector2(-4.0, 0.0)
	var base_r := Vector2(4.0, 0.0)
	var mid_l := Vector2(-3.0 + top_shift * 0.35, -trunk_height_px * 0.5)
	var mid_r := Vector2(3.0 + top_shift * 0.35, -trunk_height_px * 0.5)
	var top_l := Vector2(-2.0 + top_shift, -trunk_height_px)
	var top_r := Vector2(2.0 + top_shift, -trunk_height_px)

	draw_colored_polygon(PackedVector2Array([base_l, base_r, mid_r, top_r, top_l, mid_l]), trunk_dark)
	draw_line(PFGrid.snap_vec2(base_r - Vector2(1.0, 0.0)), PFGrid.snap_vec2(top_r - Vector2(1.0, 0.0)), trunk_light, 1.0)
	# Корневые утолщения на земле
	draw_rect(Rect2(Vector2(-6.0, -2.0), Vector2(12.0, 2.0)), trunk_dark)

	# 2. Многослойная пиксельная крона с дифференциальным покачиванием кластеров
	for cl in _clusters:
		var w: float = float(cl["weight"])
		var ph: float = float(cl["phase"])
		var dx: float = top_shift * w + sin(_time * 2.4 + ph) * (1.2 + absf(_sway_angle) * 5.0)
		var dy: float = cos(_time * 2.1 + ph) * 0.7
		var c: Vector2 = PFGrid.snap_vec2((cl["offset"] as Vector2) + Vector2(dx, dy))
		var rx: float = roundf(float(cl["rx"]))
		var ry: float = roundf(float(cl["ry"]))
		# Пиксельный ступенчатый кластер (3 тона: тёмное подбрюшье, средний массив, верхний свет)
		draw_rect(Rect2(c - Vector2(rx, ry * 0.7), Vector2(rx * 2.0, ry * 1.4)), foliage_dark)
		draw_rect(Rect2(c - Vector2(rx * 0.82, ry), Vector2(rx * 1.64, ry * 1.6)), foliage_mid)
		draw_rect(Rect2(c - Vector2(rx * 0.62, ry * 0.95), Vector2(rx * 1.24, maxf(2.0, ry * 0.55))), foliage_light)

	# 3. Осыпающиеся пиксельные листья
	for lf in _leaves:
		var p: Vector2 = PFGrid.snap_vec2(lf["pos"] as Vector2)
		var u: float = clampf(float(lf["age"]) / maxf(0.1, float(lf["life"])), 0.0, 1.0)
		var a: float = clampf((1.0 - maxf(0.0, (u - 0.75) / 0.25)) * 0.9, 0.0, 1.0)
		draw_rect(Rect2(p, Vector2(2.0, 1.0)), Color(leaf_particle_color.r, leaf_particle_color.g, leaf_particle_color.b, a))
