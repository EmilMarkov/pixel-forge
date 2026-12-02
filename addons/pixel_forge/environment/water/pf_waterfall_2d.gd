@tool
class_name PFWaterfall2D
extends Node2D
## 4.3 Pixel Water Engine — Пиксельный водопад / водосток:
## - Многополосный ниспадающий поток с бегущими полосами пены и квантованными брызгами;
## - Кипящее облако пены и тумана у подножия;
## - Автоматическая подача волн и брызг в связанный PFWaterBody2D.

@export_enum("custom", "harbor_canal", "clear_mountain_pool", "underground_cistern", "mire_bog") var preset_name: String = "harbor_canal":
	set(v):
		preset_name = v
		if v != "custom":
			PFWaterPreset.builtin(v).apply_to(self)

@export_range(4.0, 96.0, 2.0) var width_px: float = 12.0
@export_range(16.0, 240.0, 2.0) var height_px: float = 64.0
@export_range(20.0, 220.0, 5.0) var flow_speed_px: float = 84.0
@export var water_color: Color = Color(0.18, 0.36, 0.48, 0.74)
@export var deep_stream_color: Color = Color(0.09, 0.19, 0.30, 0.80)
@export var foam_color: Color = Color("#b8eaf8")
@export var target_water_body_path: NodePath = NodePath("")

var _water_body: PFWaterBody2D = null
var _time: float = 0.0
var _splash_t: float = 0.0
var _mist: Array[Dictionary] = []


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and owner == null and scene_file_path == "":
		PFWaterPreset.builtin(preset_name).apply_to(self)
	_bind_water_body()


func bind_water_body(wb: PFWaterBody2D) -> void:
	_water_body = wb


func _bind_water_body() -> void:
	if (_water_body == null or not is_instance_valid(_water_body)) and target_water_body_path != NodePath("") and has_node(target_water_body_path):
		_water_body = get_node(target_water_body_path) as PFWaterBody2D


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0001:
		return
	_time += dt

	# Периодически гонит волны в связанный PFWaterBody2D
	_splash_t += dt
	if _splash_t >= 0.22:
		_splash_t = 0.0
		_bind_water_body()
		if _water_body != null and is_instance_valid(_water_body):
			_water_body.splash_at(global_position.x + width_px * 0.5, randf_range(18.0, 32.0), false)

	# Брызги и пар у подножия водопада
	if _mist.size() < 16 and randf() < 0.45:
		_mist.append({
			"pos": Vector2(randf_range(-2.0, width_px + 2.0), height_px - randf_range(0.0, 3.0)),
			"vel": Vector2(randf_range(-16.0, 16.0), -randf_range(10.0, 26.0)),
			"age": 0.0,
			"life": randf_range(0.28, 0.55),
		})
	var alive: Array[Dictionary] = []
	for m in _mist:
		var a: float = float(m["age"]) + dt
		if a < float(m["life"]):
			m["age"] = a
			var v: Vector2 = m["vel"] as Vector2
			v.y += 45.0 * dt
			m["vel"] = v
			m["pos"] = (m["pos"] as Vector2) + v * dt
			alive.append(m)
	_mist = alive
	queue_redraw()


func _draw() -> void:
	var w: float = roundf(width_px)
	var h: float = roundf(height_px)
	# Основная толща падающего потока
	draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), deep_stream_color)
	if w >= 6.0:
		draw_rect(Rect2(Vector2(1.0, 0.0), Vector2(w - 2.0, h)), water_color)

	# Вертикальные бегущие пиксельные полосы пены (квантованы на целую сетку)
	var lanes: int = maxi(2, int(w / 3.0))
	for i in lanes:
		var lx: float = PFGrid.snap_float(1.0 + (float(i) + 0.3) * ((w - 2.0) / float(lanes)))
		var phase: float = fposmod(_time * flow_speed_px + float(i) * 19.0, h)
		var seg_len: float = 7.0 + float(i % 3) * 4.0
		var y0: float = PFGrid.snap_float(phase)
		var y1: float = minf(h, y0 + seg_len)
		draw_line(Vector2(lx, y0), Vector2(lx, y1), Color(foam_color.r, foam_color.g, foam_color.b, 0.72), 1.0)
		if y0 + seg_len > h:
			draw_line(Vector2(lx, 0.0), Vector2(lx, (y0 + seg_len) - h), Color(foam_color.r, foam_color.g, foam_color.b, 0.72), 1.0)

	# Кромка слива сверху и кипящая пена у подножия
	draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(w, 2.0)), Color(foam_color.r, foam_color.g, foam_color.b, 0.82))
	var boil_w: float = w + 4.0 + roundf(sin(_time * 12.0))
	draw_rect(Rect2(Vector2(-2.0, h - 2.0), Vector2(boil_w, 3.0)), Color(foam_color.r, foam_color.g, foam_color.b, 0.85))

	for m in _mist:
		var p: Vector2 = PFGrid.snap_vec2(m["pos"] as Vector2)
		var u: float = clampf(float(m["age"]) / maxf(0.05, float(m["life"])), 0.0, 1.0)
		var sz: float = 2.0 if u < 0.45 else 1.0
		draw_rect(Rect2(p, Vector2(sz, sz)), Color(foam_color.r, foam_color.g, foam_color.b, clampf((1.0 - u) * 0.78, 0.0, 1.0)))
