@tool
class_name PFMultiLegCreature2D
extends Node2D
## Процедурное многоногое пиксельное существо (паук / сколопендра / краулер) модуля 2.2 Pixel IK System.
## Автоматически адаптирует 4–10 лап к рельефу, анимирует чередующуюся походку и корпус на пиксельной сетке.

@export_enum("custom", "spider_crawler", "centipede_stalker") var preset_name: String = "spider_crawler":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFIKPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export_range(2, 5, 1) var leg_pairs: int = 3:
	set(v):
		leg_pairs = v
		rebuild_legs()

@export_range(4.0, 28.0, 1.0) var upper_length: float = 12.0
@export_range(4.0, 28.0, 1.0) var lower_length: float = 14.0
@export_range(10.0, 40.0, 1.0) var leg_spread_px: float = 20.0
@export_range(3.0, 16.0, 1.0) var step_trigger_dist: float = 9.0
@export_range(2.0, 14.0, 1.0) var step_height_px: float = 6.0
@export_range(0.06, 0.4, 0.02) var step_duration: float = 0.14
@export var ground_y_offset: float = 14.0

@export_group("Appearance")
@export_range(1, 4, 1) var limb_thickness: int = 2
@export var body_color: Color = Color("#29324d")
@export var limb_color: Color = Color("#5f749c")
@export var outline_color: Color = Color("#0c0f1a")
@export var eye_color: Color = Color("#ff4d7a")

var _ground_sampler: Callable = Callable()
var _feet_world: Array[Vector2] = []
var _stepping: Array[bool] = []
var _step_t: Array[float] = []
var _step_from: Array[Vector2] = []
var _step_to: Array[Vector2] = []
var _prev_pos: Vector2 = Vector2.ZERO
var _time: float = 0.0
var _applying_preset: bool = false
var _preset_applied: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and not _preset_applied:
		_applying_preset = true
		_preset_applied = true
		PFIKPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	rebuild_legs()


func apply_preset_by_id(id: String) -> void:
	preset_name = id
	PFIKPreset.builtin(id).apply_to(self)


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb
	rebuild_legs()


func get_foot_positions() -> Array[Vector2]:
	return _feet_world.duplicate()


func rebuild_legs() -> void:
	var total: int = leg_pairs * 2
	_feet_world.resize(total)
	_stepping.resize(total)
	_step_t.resize(total)
	_step_from.resize(total)
	_step_to.resize(total)
	_prev_pos = global_position if is_inside_tree() else position
	for i in total:
		var ideal: Vector2 = _ideal_foot_world(i)
		_feet_world[i] = ideal
		_step_from[i] = ideal
		_step_to[i] = ideal
		_stepping[i] = false
		_step_t[i] = 0.0
	queue_redraw()


func _ideal_foot_world(idx: int) -> Vector2:
	var pair_i: int = idx / 2
	var side: float = -1.0 if (idx % 2) == 0 else 1.0
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	var dx: float = side * leg_spread_px * (0.85 + absf(t_pair) * 0.45) + t_pair * 12.0 * side
	var gpos: Vector2 = global_position if is_inside_tree() else position
	var wx: float = gpos.x + dx
	var wy: float = _sample_ground_y(wx, gpos.y + ground_y_offset)
	return Vector2(wx, wy)


func _sample_ground_y(wx: float, fallback_y: float) -> float:
	if _ground_sampler.is_valid():
		return float(_ground_sampler.call(wx))
	return fallback_y


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_time += dt
	var total: int = leg_pairs * 2
	if _feet_world.size() != total:
		rebuild_legs()

	var vel_x: float = (global_position.x - _prev_pos.x) / maxf(0.001, dt)
	_prev_pos = global_position

	for i in total:
		if _stepping[i]:
			_step_t[i] = minf(1.0, _step_t[i] + dt / maxf(0.04, step_duration))
			var t: float = _step_t[i]
			var ease_t: float = t * t * (3.0 - 2.0 * t)
			var arc: float = sin(pow(t, 0.85) * PI) * step_height_px
			_feet_world[i] = _step_from[i].lerp(_step_to[i], ease_t) - Vector2(0.0, arc)
			if t >= 1.0:
				_stepping[i] = false
				_feet_world[i] = _step_to[i]

	for i in total:
		if _stepping[i]:
			continue
		# Поочерёдная походка (нечётная/чётная группа не шагает одновременно с соседом)
		var pair_i: int = i / 2
		var group_a: bool = ((pair_i + (i % 2)) % 2) == 0
		var neighbor_stepping: bool = false
		for j in total:
			if _stepping[j]:
				var jp: int = j / 2
				var j_group_a: bool = ((jp + (j % 2)) % 2) == 0
				if j_group_a != group_a:
					neighbor_stepping = true
					break
		if neighbor_stepping:
			continue

		var ideal: Vector2 = _ideal_foot_world(i)
		ideal.x += clampf(vel_x * 0.08, -7.0, 7.0)
		ideal.y = _sample_ground_y(ideal.x, ideal.y)
		if _feet_world[i].distance_to(ideal) >= step_trigger_dist:
			_stepping[i] = true
			_step_t[i] = 0.0
			_step_from[i] = _feet_world[i]
			_step_to[i] = ideal

	queue_redraw()


func _draw() -> void:
	var bob_y: float = PFGrid.snap_float(sin(_time * 4.5) * 1.0)
	var total: int = leg_pairs * 2

	# 1. Лапы (через 2-костный IK в пиксельной сетке)
	for i in total:
		if i >= _feet_world.size():
			break
		var pair_i: int = i / 2
		var side: float = -1.0 if (i % 2) == 0 else 1.0
		var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
		var hip := PFGrid.snap_vec2(Vector2(side * (4.0 + absf(t_pair) * 2.0), bob_y + t_pair * 2.0))
		var foot_loc: Vector2 = to_local(_feet_world[i])
		var bend: float = 1.0 if side > 0.0 else -1.0
		var sol: Dictionary = PFIKSolver2D.solve_two_bone(hip, foot_loc, upper_length, lower_length, bend)
		var knee: Vector2 = PFGrid.snap_vec2(sol["joint"] as Vector2)
		var foot_p: Vector2 = PFGrid.snap_vec2(sol["end"] as Vector2)
		PFDrawUtil.draw_pixel_outlined_limb(self, hip, knee, limb_color, outline_color, limb_thickness)
		PFDrawUtil.draw_pixel_outlined_limb(self, knee, foot_p, limb_color.darkened(0.15), outline_color, maxi(1, limb_thickness - 1))

	# 2. Панцирь существа + светящиеся глаза
	if leg_pairs >= 4:
		# Сколопендра: сегментированный панцирь
		for s in leg_pairs:
			var t_s: float = float(s) / float(leg_pairs - 1) - 0.5
			var sx: float = PFGrid.snap_float(t_s * 18.0)
			var sy: float = bob_y + PFGrid.snap_float(sin(_time * 5.0 + float(s) * 0.9) * 1.0)
			PFDrawUtil.draw_pixel_circle(self, Vector2(sx, sy), 4 if s == leg_pairs / 2 else 3, body_color, outline_color)
	else:
		# Паук: брюшко и головогрудь
		PFDrawUtil.draw_pixel_circle(self, Vector2(-5.0, bob_y - 1.0), 6, body_color.darkened(0.12), outline_color)
		PFDrawUtil.draw_pixel_circle(self, Vector2(3.0, bob_y), 4, body_color, outline_color)

	# Глаза (unshaded/яркие)
	draw_rect(Rect2(Vector2(4.0, bob_y - 1.0), Vector2(1.0, 1.0)), eye_color)
	draw_rect(Rect2(Vector2(6.0, bob_y - 1.0), Vector2(1.0, 1.0)), eye_color)
	if leg_pairs <= 3:
		draw_rect(Rect2(Vector2(5.0, bob_y - 2.0), Vector2(1.0, 1.0)), eye_color)
