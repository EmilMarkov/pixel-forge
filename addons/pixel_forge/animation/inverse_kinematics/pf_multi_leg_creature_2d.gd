@tool
class_name PFMultiLegCreature2D
extends Node2D
## Продвинутая процедурная система многоногих пиксельных существ (Pixel Forge v4 — Модуль 2.2 Pixel IK System):
## - 3 походки: TRIPOD (синхронные 2 треноги паука), TETRAPOD (тяжёлое устойчивое существо), WAVE (волна сколопендры);
## - Анатомически согласованная раскладка ближнего и дальнего рядов лап строго внутри зоны досягаемости;
## - Стабильный изгиб колена ВВЕРХ (без выворачивания под пол при проходе лапы под корпусом!);
## - Плавное переступание по ступеням, разворот корпуса по направлению движения и реакции (alert_crouch / recoil).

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
@export_range(3.0, 18.0, 1.0) var step_trigger_dist: float = 8.0
@export_range(2.0, 16.0, 1.0) var step_height_px: float = 5.5
@export_range(0.06, 0.5, 0.02) var step_duration: float = 0.13
@export_range(0.55, 1.35, 0.05) var swing_arc_exponent: float = 0.85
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
var _facing_sign: float = 1.0
var _smooth_vel_x: float = 0.0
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
	_body_adapt_y = 0.0
	_body_pitch_rad = 0.0
	for i in total:
		var ideal: Vector2 = _ideal_foot_world(i)
		_feet_world[i] = ideal
		_step_from[i] = ideal
		_step_to[i] = ideal
		_stepping[i] = false
		_step_t[i] = 0.0
		_grounded[i] = true
	queue_redraw()


## Геометрия крепления лапы на теле (в локальных координатах узла).
## Для паука (leg_pairs <= 3): 2 ряда по 3 лапы (дальние = side 0, ближние = side 1), веером от брюшка к головогруди.
## Для многоножки (leg_pairs >= 4): по 2 лапы (дальняя/ближняя) строго под каждым сегментом позвоночника.
func _leg_hip_offset_x(idx: int) -> float:
	var pair_i: int = idx / 2
	var is_near: bool = (idx % 2) == 1
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	if leg_pairs >= 4:
		return t_pair * (leg_spread_px * 1.10) * _facing_sign + (1.0 if is_near else -1.0)
	# Паук: все 6 лап растут из центральной головогруди (не из кончика брюшка!)
	var base_cx: float = 1.5 * _facing_sign
	return base_cx + t_pair * 5.2 * _facing_sign


func _leg_ideal_offset_x(idx: int) -> float:
	var pair_i: int = idx / 2
	var is_near: bool = (idx % 2) == 1
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	var max_leg: float = (upper_length + lower_length) * 0.88
	var safe_h_reach: float = sqrt(maxf(16.0, max_leg * max_leg - ground_y_offset * ground_y_offset))
	var eff_spread: float = minf(leg_spread_px, safe_h_reach * 0.88)

	if leg_pairs >= 4:
		var seg_x: float = t_pair * (leg_spread_px * 1.10) * _facing_sign
		var row_shift: float = (2.6 if is_near else -2.6) * _facing_sign
		return seg_x + row_shift

	# Паук (3 пары в 2D-профиле): чёткий естественный веер без перерастяжения!
	# Задние (-0.98 / -0.74), средние (-0.20 / +0.26), передние (+0.74 / +0.98)
	var norm_slot: float = t_pair * 1.92  # -0.96, 0.0, +0.96
	if absf(t_pair) < 0.15:
		norm_slot = 0.24 if is_near else -0.22
	else:
		norm_slot *= (1.0 if is_near else 0.78)
	return (1.0 + norm_slot * eff_spread) * _facing_sign


func _ideal_foot_world(idx: int) -> Vector2:
	var gpos: Vector2 = global_position if is_inside_tree() else position
	var wx: float = gpos.x + _leg_ideal_offset_x(idx)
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


func _tripod_group(idx: int) -> int:
	# Чёткие чередующиеся треноги (0 = ближняя задняя + дальняя средняя + ближняя передняя; 1 = остальные 3)
	var pair_i: int = idx / 2
	var side_i: int = idx % 2
	return (pair_i + side_i) % 2


func _can_leg_lift(idx: int, total: int, emergency: bool) -> bool:
	if emergency:
		return true
	var pair_i: int = idx / 2
	var side_i: int = idx % 2

	if gait_type == GaitType.TRIPOD:
		var my_grp: int = _tripod_group(idx)
		# В Tripod ВСЕ 3 лапы одной треноги могут шагать одновременно, если вторая тренога стоит на земле!
		for j in total:
			if _stepping[j] and _tripod_group(j) != my_grp:
				return false
		return true
	elif gait_type == GaitType.TETRAPOD:
		var grounded_cnt: int = 0
		for j in total:
			if _grounded[j]:
				grounded_cnt += 1
		if grounded_cnt <= maxi(3, total - 2):
			return false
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
		return wave_v < 0.48


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_time += dt
	var total: int = leg_pairs * 2
	if _feet_world.size() != total:
		rebuild_legs()

	var delta_p: Vector2 = global_position - _prev_pos
	var vel_x: float = delta_p.x / maxf(0.001, dt)
	if delta_p.length() > 48.0:
		rebuild_legs()
		return
	_prev_pos = global_position

	_smooth_vel_x = PFGrid.damp_float(_smooth_vel_x, vel_x, 12.0, dt)
	if absf(_smooth_vel_x) > 6.0:
		_facing_sign = -1.0 if _smooth_vel_x < 0.0 else 1.0

	if _reaction_t > 0.0:
		_reaction_t = maxf(0.0, _reaction_t - dt)
	else:
		_reaction_crouch = PFGrid.damp_float(_reaction_crouch, 0.0, 10.0, dt)
	_reaction_recoil_x = PFGrid.damp_float(_reaction_recoil_x, 0.0, 12.0, dt)

	var max_reach: float = (upper_length + lower_length) * 0.94
	var eff_trigger: float = minf(step_trigger_dist, max_reach * 0.44)

	# 1. Продвижение шагающих лап (дуга строго ВЫШЕ обеих точек опоры -> не цепляет край ступени!)
	for i in total:
		if _stepping[i]:
			_step_t[i] = minf(1.0, _step_t[i] + dt / maxf(0.05, step_duration))
			var t: float = _step_t[i]
			var ease_t: float = t * t * (3.0 - 2.0 * t)
			var base_p: Vector2 = _step_from[i].lerp(_step_to[i], ease_t)
			var top_y: float = minf(_step_from[i].y, _step_to[i].y)
			var step_h: float = step_height_px + maxf(0.0, absf(_step_to[i].y - _step_from[i].y) * 0.25)
			var arc: float = sin(pow(t, swing_arc_exponent) * PI)
			# На пике дуги поднимаемся над верхней точкой ступеньки!
			var lifted_y: float = minf(base_p.y, top_y) - arc * step_h
			_feet_world[i] = Vector2(base_p.x, lerpf(base_p.y, lifted_y, arc))
			if t >= 1.0:
				_stepping[i] = false
				_feet_world[i] = _step_to[i]
				_grounded[i] = true

	# 2. Запуск новых шагов с учётом реального hip_world, досягаемости и походки!
	var lead_x: float = clampf(_smooth_vel_x * step_duration * 0.55, -eff_trigger * 0.65, eff_trigger * 0.65)
	for i in total:
		if _stepping[i]:
			continue
		var ideal: Vector2 = _ideal_foot_world(i)
		ideal.x += lead_x
		ideal.y = _sample_ground_y(ideal.x, ideal.y)

		var hip_w: Vector2 = global_position + Vector2(_leg_hip_offset_x(i), _body_adapt_y)
		# Ограничиваем идеальную точку, чтобы лапа не пыталась шагнуть в недостижимую пропасть
		var ideal_diff: Vector2 = ideal - hip_w
		if ideal_diff.length() > max_reach * 0.92:
			ideal.x = hip_w.x + clampf(ideal.x - hip_w.x, -max_reach * 0.72, max_reach * 0.72)
			ideal.y = _sample_ground_y(ideal.x, hip_w.y + ground_y_offset)

		var dist_ideal: float = _feet_world[i].distance_to(ideal)
		var dist_hip: float = _feet_world[i].distance_to(hip_w)
		var emergency: bool = dist_hip > max_reach * 1.02 or dist_ideal > eff_trigger * 1.85
		var settle_needed: bool = absf(_smooth_vel_x) < 4.0 and dist_ideal > eff_trigger * 0.62
		if (dist_ideal >= eff_trigger or emergency or settle_needed) and _can_leg_lift(i, total, emergency):
			_stepping[i] = true
			_grounded[i] = false
			_step_t[i] = 0.0
			_step_from[i] = _feet_world[i]
			_step_to[i] = ideal

	# 3. Плавная адаптация высоты и наклона корпуса к ОПОРНЫМ лапам (убирает рывки на ступенях!)
	if adapt_body_to_feet and total > 0:
		var sum_y: float = 0.0
		var cnt: int = 0
		var back_y: float = 0.0
		var back_n: int = 0
		var front_y: float = 0.0
		var front_n: int = 0
		for i in total:
			if not _grounded[i] and cnt > 0:
				continue
			var fy: float = _feet_world[i].y
			sum_y += fy
			cnt += 1
			var rel_x: float = (_feet_world[i].x - global_position.x) * _facing_sign
			if rel_x < -1.0:
				back_y += fy
				back_n += 1
			elif rel_x > 1.0:
				front_y += fy
				front_n += 1
		if cnt > 0:
			var avg_foot_y: float = sum_y / float(cnt)
			var desired_off_y: float = clampf((avg_foot_y - ground_y_offset) - global_position.y, -9.0, 9.0)
			_body_adapt_y = PFGrid.damp_float(_body_adapt_y, desired_off_y, 12.0, dt)
		if back_n > 0 and front_n > 0:
			var slope: float = atan2((front_y / float(front_n)) - (back_y / float(back_n)), maxf(8.0, leg_spread_px * 1.4))
			_body_pitch_rad = PFGrid.damp_float(_body_pitch_rad, clampf(slope, -0.32, 0.32), 10.0, dt)

		for s in _spine_y.size():
			var t_s: float = float(s) / float(maxi(1, _spine_y.size() - 1)) - 0.5
			var sample_x: float = global_position.x + t_s * (leg_spread_px * 1.10) * _facing_sign
			var sy: float = _sample_ground_y(sample_x, global_position.y + ground_y_offset) - ground_y_offset - global_position.y
			_spine_y[s] = PFGrid.damp_float(_spine_y[s], clampf(sy, -9.0, 9.0), 10.0, dt)

	queue_redraw()


func _draw_leg_pass(want_near: bool, body_y: float, breath: float) -> void:
	var total: int = leg_pairs * 2
	var upper_col: Color = limb_color if want_near else limb_color.darkened(0.36)
	var lower_col: Color = limb_color.darkened(0.16) if want_near else limb_color.darkened(0.46)
	var out_col: Color = outline_color if want_near else outline_color.lerp(body_color, 0.25)

	for i in total:
		if i >= _feet_world.size():
			break
		var is_near: bool = (i % 2) == 1
		if is_near != want_near:
			continue
		var pair_i: int = i / 2
		var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
		var hip_x: float = _reaction_recoil_x + _leg_hip_offset_x(i)
		var hip_y: float
		if leg_pairs >= 4 and not _spine_y.is_empty():
			hip_y = _spine_y[clampi(pair_i, 0, _spine_y.size() - 1)] + _reaction_crouch + breath * 0.5 + 1.0
		else:
			hip_y = body_y + sin(_body_pitch_rad) * (t_pair * 4.0) + 0.8 + (0.4 if is_near else -0.4)
		var hip := Vector2(hip_x, hip_y)
		var foot_loc: Vector2 = to_local(_feet_world[i])

		# Колено паука ВСЕГДА сгибается ВВЕРХ над телом (без перещёлкивания вниз под пол!):
		# в solve_two_bone bend=+1 поднимает колено вверх при foot.x >= hip.x, bend=-1 — при foot.x < hip.x.
		var ideal_dx: float = _leg_ideal_offset_x(i) - _leg_hip_offset_x(i)
		var bend: float = 1.0 if ideal_dx >= 0.0 else -1.0
		var sol: Dictionary = PFIKSolver2D.solve_two_bone(hip, foot_loc, upper_length, lower_length, bend, 14.0, 144.0)
		var hip_p: Vector2 = PFGrid.snap_vec2(hip)
		var knee: Vector2 = PFGrid.snap_vec2(sol["joint"] as Vector2)
		var foot_p: Vector2 = PFGrid.snap_vec2(sol["end"] as Vector2)
		PFDrawUtil.draw_pixel_outlined_limb(self, hip_p, knee, upper_col, out_col, limb_thickness)
		PFDrawUtil.draw_pixel_outlined_limb(self, knee, foot_p, lower_col, out_col, maxi(1, limb_thickness - 1))
		if debug_draw_ik:
			var col_d: Color = Color("#2ed573") if _grounded[i] else Color("#ffa502")
			draw_rect(Rect2(foot_p - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), col_d)


func _draw() -> void:
	var breath: float = sin(_time * (3.4 if gait_type == GaitType.TETRAPOD else 4.6)) * 0.65
	var body_y: float = _body_adapt_y + _reaction_crouch + breath

	# 1. Дальние лапы (рисуются ПОЗАДИ корпуса и темнее — чёткая читаемость глубины!)
	_draw_leg_pass(false, body_y, breath)

	# 2. Гибкий корпус с разворотом по направлению движения (_facing_sign)!
	var ox: float = PFGrid.snap_float(_reaction_recoil_x)
	var oy: float = PFGrid.snap_float(body_y)
	if leg_pairs >= 4:
		var segs: int = _spine_y.size()
		for s in segs:
			var t_s: float = float(s) / float(maxi(1, segs - 1)) - 0.5
			var sx: float = PFGrid.snap_float(ox + t_s * (leg_spread_px * 1.10) * _facing_sign)
			var sy: float = PFGrid.snap_float(_spine_y[s] + _reaction_crouch + sin(_time * 4.4 + float(s) * 0.9) * 0.65)
			var rad: int = 4 if (s == segs / 2 or s == segs - 1) else 3
			PFDrawUtil.draw_pixel_circle(self, Vector2(sx, sy), rad, body_color if s % 2 == 0 else body_color.darkened(0.1), outline_color)
		var hx: float = PFGrid.snap_float(ox + (leg_spread_px * 0.55) * _facing_sign)
		var hy: float = PFGrid.snap_float(_spine_y[segs - 1] + _reaction_crouch)
		draw_rect(Rect2(Vector2(hx + _facing_sign, hy - 1.0), Vector2(2.0, 1.0)), eye_color)
	else:
		var pitch_y: float = sin(_body_pitch_rad) * 3.5
		# Брюшко позади, головогрудь и светящиеся глаза спереди по ходу движения!
		PFDrawUtil.draw_pixel_circle(self, Vector2(ox - 4.5 * _facing_sign, PFGrid.snap_float(oy - 1.2 - pitch_y)), 5, body_color.darkened(0.12), outline_color)
		PFDrawUtil.draw_pixel_circle(self, Vector2(ox + 2.5 * _facing_sign, PFGrid.snap_float(oy + pitch_y)), 4, body_color, outline_color)
		draw_rect(Rect2(Vector2(ox + 3.5 * _facing_sign, PFGrid.snap_float(oy - 1.0 + pitch_y)), Vector2(1.0, 1.0)), eye_color)
		draw_rect(Rect2(Vector2(ox + 5.0 * _facing_sign, PFGrid.snap_float(oy - 1.0 + pitch_y)), Vector2(1.0, 1.0)), eye_color)
		draw_rect(Rect2(Vector2(ox + 4.2 * _facing_sign, PFGrid.snap_float(oy - 2.0 + pitch_y)), Vector2(1.0, 1.0)), eye_color)

	# 3. Ближние лапы (светлее, ПЕРЕД корпусом!)
	_draw_leg_pass(true, body_y, breath)
