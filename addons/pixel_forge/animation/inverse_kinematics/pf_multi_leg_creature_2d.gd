@tool
class_name PFMultiLegCreature2D
extends Node2D
## Продвинутая процедурная система многоногих пиксельных существ (Pixel Forge v3 — Модуль 2.2 Pixel IK System):
## - 3 походки: TRIPOD (быстрый паук), TETRAPOD (тяжёлое устойчивое существо), WAVE (метахрональная волна сколопендры);
## - Индивидуальные фазовые смещения лап и проверка устойчивости/досягаемости;
## - Гибкий сегментированный корпус, подстраивающий высоту и наклон (pitch) к опорным лапам;
## - Восстановление потерянных контактов + гибридные реакции (alert_crouch, recoil, idle breath).

enum GaitType { TRIPOD, TETRAPOD, WAVE }

@export_enum("custom", "spider_crawler", "centipede_stalker") var preset_name: String = "spider_crawler":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFIKPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export_group("Gait & Anatomy")
@export var gait_type: GaitType = GaitType.TRIPOD
@export_range(2, 6, 1) var leg_pairs: int = 3:
	set(v):
		leg_pairs = clampi(v, 2, 6)
		rebuild_legs()

@export_range(4.0, 28.0, 1.0) var upper_length: float = 12.0
@export_range(4.0, 28.0, 1.0) var lower_length: float = 14.0
@export_range(10.0, 44.0, 1.0) var leg_spread_px: float = 20.0
@export_range(3.0, 18.0, 1.0) var step_trigger_dist: float = 9.0
@export_range(2.0, 16.0, 1.0) var step_height_px: float = 6.0
@export_range(0.06, 0.5, 0.02) var step_duration: float = 0.14
@export_range(0.55, 1.35, 0.05) var swing_arc_exponent: float = 0.80
@export var ground_y_offset: float = 14.0
@export var leg_phase_offsets: PackedFloat32Array = PackedFloat32Array()
@export var adapt_body_to_feet: bool = true
@export_range(0.5, 6.0, 0.25) var wave_gait_speed: float = 2.6

@export_group("Appearance")
@export_range(1, 4, 1) var limb_thickness: int = 2
@export var body_color: Color = Color("#29324d")
@export var limb_color: Color = Color("#5f749c")
@export var outline_color: Color = Color("#0c0f1a")
@export var eye_color: Color = Color("#ff4d7a")
@export var debug_draw_ik: bool = false

var _ground_sampler: Callable = Callable()
var _feet_world: Array[Vector2] = []
var _stepping: Array[bool] = []
var _step_t: Array[float] = []
var _step_from: Array[Vector2] = []
var _step_to: Array[Vector2] = []
var _grounded: Array[bool] = []
var _spine_y: PackedFloat32Array = PackedFloat32Array()

var _body_adapt_y: float = 0.0
var _body_pitch_rad: float = 0.0
var _reaction_crouch: float = 0.0
var _reaction_recoil_x: float = 0.0
var _reaction_t: float = 0.0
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
	if preset_name == "centipede_stalker" and gait_type == GaitType.TRIPOD:
		gait_type = GaitType.WAVE
	rebuild_legs()


func apply_preset_by_id(id: String) -> void:
	preset_name = id
	PFIKPreset.builtin(id).apply_to(self)
	if id == "centipede_stalker":
		gait_type = GaitType.WAVE


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb
	rebuild_legs()


func get_foot_positions() -> Array[Vector2]:
	return _feet_world.duplicate()


## Гибридные выразительные реакции существа (приседание тревоги / отдача от удара!)
func trigger_alert_crouch(duration_sec: float = 0.35) -> void:
	_reaction_crouch = 4.2
	_reaction_t = maxf(_reaction_t, duration_sec)


func trigger_recoil(dir_x: float, strength: float = 5.0) -> void:
	_reaction_recoil_x = signf(dir_x) * strength
	_reaction_crouch = 2.6
	_reaction_t = maxf(_reaction_t, 0.28)


func rebuild_legs() -> void:
	var total: int = leg_pairs * 2
	_feet_world.resize(total)
	_stepping.resize(total)
	_step_t.resize(total)
	_step_from.resize(total)
	_step_to.resize(total)
	_grounded.resize(total)
	_spine_y.resize(maxi(3, leg_pairs))
	for s in _spine_y.size():
		_spine_y[s] = 0.0
	_prev_pos = global_position if is_inside_tree() else position
	for i in total:
		var ideal: Vector2 = _ideal_foot_world(i)
		_feet_world[i] = ideal
		_step_from[i] = ideal
		_step_to[i] = ideal
		_stepping[i] = false
		_step_t[i] = 0.0
		_grounded[i] = true
	queue_redraw()


func _ideal_foot_world(idx: int) -> Vector2:
	var pair_i: int = idx / 2
	var side: float = -1.0 if (idx % 2) == 0 else 1.0
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	var span: float = leg_spread_px * (0.82 + absf(t_pair) * 0.44)
	var dx: float = side * span + t_pair * 14.0 * side
	var gpos: Vector2 = global_position if is_inside_tree() else position
	var wx: float = gpos.x + dx
	var wy: float = _sample_ground_y(wx, gpos.y + ground_y_offset)
	return Vector2(wx, wy)


func _sample_ground_y(wx: float, fallback_y: float) -> float:
	if _ground_sampler.is_valid():
		var res: Variant = _ground_sampler.call(wx)
		if res is Dictionary:
			var d: Dictionary = res as Dictionary
			return float(d.get("y", fallback_y)) if bool(d.get("valid", true)) else fallback_y
		var gy: float = float(res)
		if not is_nan(gy) and not is_inf(gy) and gy < 9000.0:
			return gy
	return fallback_y


func _can_leg_lift(idx: int, total: int, emergency: bool) -> bool:
	if emergency:
		return true
	# Проверка минимальной устойчивости: не поднимаем лапу, если меньше половины лап стоят на земле!
	var grounded_cnt: int = 0
	for j in total:
		if _grounded[j]:
			grounded_cnt += 1
	var min_grounded: int = maxi(2, total / 2) if gait_type == GaitType.TRIPOD else maxi(3, total - 2)
	if grounded_cnt <= min_grounded:
		return false

	var pair_i: int = idx / 2
	var side_i: int = idx % 2

	if gait_type == GaitType.TRIPOD:
		var group_a: bool = ((pair_i + side_i) % 2) == 0
		for j in total:
			if _stepping[j]:
				var j_group_a: bool = (((j / 2) + (j % 2)) % 2) == 0
				if j_group_a != group_a:
					return false
		return true
	elif gait_type == GaitType.TETRAPOD:
		# Тяжёлая устойчивая походка: максимум 1 лапа в паре и соседняя пара на той же стороне не в воздухе
		var opp: int = pair_i * 2 + (1 - side_i)
		if opp < total and _stepping[opp]:
			return false
		for dp in [-1, 1]:
			var np: int = pair_i + dp
			if np >= 0 and np < leg_pairs:
				var adj: int = np * 2 + side_i
				if adj < total and _stepping[adj]:
					return false
		return true
	else:
		# WAVE: метахрональная волна — каждая пара запускается в своей фазе волны!
		var opp_w: int = pair_i * 2 + (1 - side_i)
		if opp_w < total and _stepping[opp_w]:
			return false
		var ph_off: float = leg_phase_offsets[idx] if idx < leg_phase_offsets.size() else (float(pair_i) / float(maxi(1, leg_pairs)) + float(side_i) * 0.5)
		var wave_v: float = fposmod(_time * wave_gait_speed - ph_off, 1.0)
		return wave_v < 0.42


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_time += dt
	var total: int = leg_pairs * 2
	if _feet_world.size() != total:
		rebuild_legs()

	var vel_x: float = (global_position.x - _prev_pos.x) / maxf(0.001, dt)
	if absf(global_position.x - _prev_pos.x) > 48.0:
		rebuild_legs()
		return
	_prev_pos = global_position

	# Затухание гибридных реакций (alert / recoil)
	if _reaction_t > 0.0:
		_reaction_t = maxf(0.0, _reaction_t - dt)
	else:
		_reaction_crouch = PFGrid.damp_float(_reaction_crouch, 0.0, 10.0, dt)
	_reaction_recoil_x = PFGrid.damp_float(_reaction_recoil_x, 0.0, 12.0, dt)

	var max_reach: float = (upper_length + lower_length) * 0.96

	# 1. Продвижение шагающих лап
	for i in total:
		if _stepping[i]:
			_step_t[i] = minf(1.0, _step_t[i] + dt / maxf(0.04, step_duration))
			var t: float = _step_t[i]
			var ease_t: float = t * t * (3.0 - 2.0 * t)
			var arc: float = sin(pow(t, swing_arc_exponent) * PI) * step_height_px
			_feet_world[i] = _step_from[i].lerp(_step_to[i], ease_t) - Vector2(0.0, arc)
			if t >= 1.0:
				_stepping[i] = false
				_feet_world[i] = _step_to[i]
				_grounded[i] = true

	# 2. Запуск новых шагов с учётом походки, устойчивости и восстановления потерянной досягаемости
	for i in total:
		if _stepping[i]:
			continue
		var ideal: Vector2 = _ideal_foot_world(i)
		ideal.x += clampf(vel_x * 0.09, -8.0, 8.0)
		ideal.y = _sample_ground_y(ideal.x, ideal.y)
		var dist_ideal: float = _feet_world[i].distance_to(ideal)
		var dist_body: float = _feet_world[i].distance_to(global_position)
		var emergency: bool = dist_body > max_reach * 1.08 or dist_ideal > step_trigger_dist * 1.75
		if (dist_ideal >= step_trigger_dist or emergency) and _can_leg_lift(i, total, emergency):
			_stepping[i] = true
			_grounded[i] = false
			_step_t[i] = 0.0
			_step_from[i] = _feet_world[i]
			_step_to[i] = ideal

	# 3. Адаптация высоты, наклона (pitch) и гибкого позвоночника корпуса к опорным лапам!
	if adapt_body_to_feet and total > 0:
		var sum_y: float = 0.0
		var cnt: int = 0
		var left_y: float = 0.0
		var left_n: int = 0
		var right_y: float = 0.0
		var right_n: int = 0
		for i in total:
			var fy: float = _feet_world[i].y
			sum_y += fy
			cnt += 1
			if (i % 2) == 0:
				left_y += fy
				left_n += 1
			else:
				right_y += fy
				right_n += 1
		var avg_foot_y: float = sum_y / float(maxi(1, cnt))
		var desired_off_y: float = clampf((avg_foot_y - ground_y_offset) - global_position.y, -7.0, 7.0)
		_body_adapt_y = PFGrid.damp_float(_body_adapt_y, desired_off_y, 14.0, dt)
		if left_n > 0 and right_n > 0:
			var slope: float = atan2((right_y / float(right_n)) - (left_y / float(left_n)), leg_spread_px * 1.8)
			_body_pitch_rad = PFGrid.damp_float(_body_pitch_rad, clampf(slope, -0.35, 0.35), 10.0, dt)

		for s in _spine_y.size():
			var t_s: float = float(s) / float(maxi(1, _spine_y.size() - 1)) - 0.5
			var sample_x: float = global_position.x + t_s * (leg_spread_px * 1.15)
			var sy: float = _sample_ground_y(sample_x, global_position.y + ground_y_offset) - ground_y_offset - global_position.y
			_spine_y[s] = PFGrid.damp_float(_spine_y[s], clampf(sy, -7.0, 7.0), 12.0, dt)

	queue_redraw()


func _draw() -> void:
	var breath: float = sin(_time * (3.6 if gait_type == GaitType.TETRAPOD else 5.2)) * 0.85
	var body_y: float = _body_adapt_y + _reaction_crouch + breath
	var total: int = leg_pairs * 2

	# 1. Лапы (2-костная IK с ограничениями сустава и проверкой досягаемости)
	for i in total:
		if i >= _feet_world.size():
			break
		var pair_i: int = i / 2
		var side: float = -1.0 if (i % 2) == 0 else 1.0
		var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
		var seg_y: float = _spine_y[clampi(pair_i, 0, _spine_y.size() - 1)] if not _spine_y.is_empty() else body_y
		var hip := Vector2(_reaction_recoil_x + side * (4.0 + absf(t_pair) * 2.5), seg_y + _reaction_crouch + breath * 0.6 + t_pair * 2.0)
		var foot_loc: Vector2 = to_local(_feet_world[i])
		var bend: float = 1.0 if side > 0.0 else -1.0
		var sol: Dictionary = PFIKSolver2D.solve_two_bone(hip, foot_loc, upper_length, lower_length, bend, 6.0, 152.0)
		var hip_p: Vector2 = PFGrid.snap_vec2(hip)
		var knee: Vector2 = PFGrid.snap_vec2(sol["joint"] as Vector2)
		var foot_p: Vector2 = PFGrid.snap_vec2(sol["end"] as Vector2)
		PFDrawUtil.draw_pixel_outlined_limb(self, hip_p, knee, limb_color, outline_color, limb_thickness)
		PFDrawUtil.draw_pixel_outlined_limb(self, knee, foot_p, limb_color.darkened(0.15), outline_color, maxi(1, limb_thickness - 1))
		if debug_draw_ik:
			var col_d: Color = Color("#2ed573") if _grounded[i] else Color("#ffa502")
			draw_rect(Rect2(foot_p - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), col_d)

	# 2. Гибкий сегментированный корпус
	var ox: float = PFGrid.snap_float(_reaction_recoil_x)
	var oy: float = PFGrid.snap_float(body_y)
	if leg_pairs >= 4:
		var segs: int = _spine_y.size()
		for s in segs:
			var t_s: float = float(s) / float(maxi(1, segs - 1)) - 0.5
			var sx: float = PFGrid.snap_float(ox + t_s * (leg_spread_px * 1.1))
			var sy: float = PFGrid.snap_float(_spine_y[s] + _reaction_crouch + sin(_time * 4.6 + float(s) * 0.9) * 0.8)
			var rad: int = 4 if (s == segs / 2 or s == segs - 1) else 3
			PFDrawUtil.draw_pixel_circle(self, Vector2(sx, sy), rad, body_color if s % 2 == 0 else body_color.darkened(0.1), outline_color)
		# Глаза на переднем сегменте
		var hx: float = PFGrid.snap_float(ox + (leg_spread_px * 0.55))
		var hy: float = PFGrid.snap_float(_spine_y[segs - 1] + _reaction_crouch)
		draw_rect(Rect2(Vector2(hx + 1.0, hy - 1.0), Vector2(2.0, 1.0)), eye_color)
	else:
		var pitch_y: float = sin(_body_pitch_rad) * 4.0
		PFDrawUtil.draw_pixel_circle(self, Vector2(ox - 5.0, PFGrid.snap_float(oy - 1.0 - pitch_y)), 6, body_color.darkened(0.12), outline_color)
		PFDrawUtil.draw_pixel_circle(self, Vector2(ox + 3.0, PFGrid.snap_float(oy + pitch_y)), 4, body_color, outline_color)
		draw_rect(Rect2(Vector2(ox + 4.0, PFGrid.snap_float(oy - 1.0 + pitch_y)), Vector2(1.0, 1.0)), eye_color)
		draw_rect(Rect2(Vector2(ox + 6.0, PFGrid.snap_float(oy - 1.0 + pitch_y)), Vector2(1.0, 1.0)), eye_color)
		draw_rect(Rect2(Vector2(ox + 5.0, PFGrid.snap_float(oy - 2.0 + pitch_y)), Vector2(1.0, 1.0)), eye_color)
