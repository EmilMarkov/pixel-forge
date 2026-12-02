@tool
class_name PFMultiLegCreature2D
extends Node2D
## Органичная процедурная система многоногих пиксельных существ (Pixel Forge v4.1 — Модуль 2.2 Pixel IK System):
## - 4 походки: TRIPOD (2 чередующиеся треноги), TETRAPOD, WAVE (метахрональная волна) и CUSTOM (настраиваемые фазы);
## - Контролируемый планировщик аварийных шагов (НИКОГДА не поднимает все лапы одновременно при штатном движении!);
## - Полная 2D-проверка достижимости (min/max reach + наклон корпуса + смещение за время шага) после ресемплинга рельефа;
## - Явное разделение физического режима (allow_fallback_floor = false -> нет невидимого пола над пропастью!)
##   и декоративного режима (allow_fallback_floor = true);
## - Модель визуального баланса корпуса по фактическому диапазону опорных лап (Support Span) + органичная анатомия паука!

enum GaitType { TRIPOD, TETRAPOD, WAVE, CUSTOM }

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
@export_range(0.25, 0.85, 0.05) var custom_duty_factor: float = 0.62
@export var adapt_body_to_feet: bool = true
@export_range(0.5, 6.0, 0.25) var wave_gait_speed: float = 2.6

@export_group("Surface & Simulation Mode")
## false = физически честный режим (нет невидимого пола над пропастью!); true = декоративный виртуальный пол
@export var allow_fallback_floor: bool = false
@export var manual_step_mode: bool = false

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
var _leg_has_surface: Array[bool] = []
var _spine_y: PackedFloat32Array = PackedFloat32Array()

var _body_adapt_y: float = 0.0
var _body_pitch_rad: float = 0.0
var _balance_shift_x: float = 0.0
var _balance_dip_y: float = 0.0
var _abdomen_lag_y: float = 0.0
var _facing_sign: float = 1.0
var _smooth_vel_x: float = 0.0
var _prev_vel_x: float = 0.0
var _airborne: bool = false
var _reaction_crouch: float = 0.0
var _reaction_recoil_x: float = 0.0
var _reaction_t: float = 0.0
var _prev_pos: Vector2 = Vector2.ZERO
var _time: float = 0.0
var _applying_preset: bool = false
var _preset_applied: bool = false

# Честная диагностика поведения существа (Часть IV.22–27 & VIII.38)
var diag_simultaneous_all_lift_events: int = 0
var diag_unreachable_targets_rejected: int = 0
var diag_missing_surface_legs: int = 0
var diag_emergency_steps_planned: int = 0
var diag_grounded_count: int = 0
var diag_support_min_x: float = 0.0
var diag_support_max_x: float = 0.0
var diag_support_center_x: float = 0.0
var diag_is_airborne: bool = false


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


func reset_diagnostics() -> void:
	diag_simultaneous_all_lift_events = 0
	diag_unreachable_targets_rejected = 0
	diag_missing_surface_legs = 0
	diag_emergency_steps_planned = 0


func get_diagnostics() -> Dictionary:
	return {
		"grounded_count": diag_grounded_count,
		"missing_surface_legs": diag_missing_surface_legs,
		"is_airborne": diag_is_airborne,
		"simultaneous_all_lift_events": diag_simultaneous_all_lift_events,
		"unreachable_targets_rejected": diag_unreachable_targets_rejected,
		"emergency_steps_planned": diag_emergency_steps_planned,
		"support_min_x": diag_support_min_x,
		"support_max_x": diag_support_max_x,
		"support_center_x": diag_support_center_x,
		"balance_shift_x": _balance_shift_x,
		"body_adapt_y": _body_adapt_y,
		"body_pitch_deg": rad_to_deg(_body_pitch_rad),
	}


func trigger_alert_crouch(duration_sec: float = 0.35) -> void:
	_reaction_crouch = 4.2
	_reaction_t = maxf(_reaction_t, duration_sec)


func trigger_recoil(dir_x: float, strength: float = 5.0) -> void:
	_reaction_recoil_x = signf(dir_x) * strength
	_reaction_crouch = 2.6
	_reaction_t = maxf(_reaction_t, 0.28)


## Дифференциация длины передних, средних и задних лап паука для органичного силуэта (Часть IV.27).
func _leg_segment_scale(idx: int) -> float:
	if leg_pairs >= 4:
		return 1.0
	var pair_i: int = idx / 2
	if pair_i == leg_pairs - 1:
		return 1.06  # Передние направляющие лапы — длиннее и выразительнее
	if pair_i == 0:
		return 1.03  # Задние толчковые лапы — мощные и устойчивые
	return 0.94      # Средние опорные лапы — компактные, держат вес


func _leg_upper_len(idx: int) -> float:
	return upper_length * _leg_segment_scale(idx)


func _leg_lower_len(idx: int) -> float:
	return lower_length * _leg_segment_scale(idx)


func _leg_min_reach(idx: int) -> float:
	var lu: float = _leg_upper_len(idx)
	var ll: float = _leg_lower_len(idx)
	return maxf(absf(lu - ll) + 1.2, (lu + ll) * 0.26)


func _leg_max_reach(idx: int) -> float:
	# Строго с учётом суставного предела колена (14°..144°)!
	var lu: float = _leg_upper_len(idx)
	var ll: float = _leg_lower_len(idx)
	var ang_max: float = sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(14.0))))
	return minf((lu + ll) * 0.93, ang_max * 0.97)


func rebuild_legs() -> void:
	var total: int = leg_pairs * 2
	_feet_world.resize(total)
	_stepping.resize(total)
	_step_t.resize(total)
	_step_from.resize(total)
	_step_to.resize(total)
	_grounded.resize(total)
	_leg_has_surface.resize(total)
	_spine_y.resize(maxi(3, leg_pairs))
	for s in _spine_y.size():
		_spine_y[s] = 0.0
	_prev_pos = global_position if is_inside_tree() else position
	_body_adapt_y = 0.0
	_body_pitch_rad = 0.0
	_balance_shift_x = 0.0
	_balance_dip_y = 0.0
	_abdomen_lag_y = 0.0
	_airborne = false
	var gpos: Vector2 = _prev_pos
	var valid_cnt: int = 0
	for i in total:
		var hip_w: Vector2 = _compute_hip_world(i, gpos)
		var ideal_x: float = gpos.x + _leg_ideal_offset_x(i)
		var res: Dictionary = _find_reachable_foot_target(i, ideal_x, hip_w, 0.0)
		_feet_world[i] = res["pos"] as Vector2
		_step_from[i] = _feet_world[i]
		_step_to[i] = _feet_world[i]
		_stepping[i] = false
		_step_t[i] = 0.0
		_grounded[i] = bool(res["valid"])
		_leg_has_surface[i] = bool(res["valid"])
		if _grounded[i]:
			valid_cnt += 1
	_airborne = (valid_cnt == 0 and _ground_sampler.is_valid() and not allow_fallback_floor)
	diag_grounded_count = valid_cnt
	diag_is_airborne = _airborne
	queue_redraw()


func _leg_hip_offset_x(idx: int) -> float:
	var pair_i: int = idx / 2
	var is_near: bool = (idx % 2) == 1
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	if leg_pairs >= 4:
		return t_pair * (leg_spread_px * 1.10) * _facing_sign + (1.0 if is_near else -1.0)
	var base_cx: float = 1.6 * _facing_sign
	return base_cx + t_pair * 5.4 * _facing_sign


func _compute_hip_world(idx: int, base_gpos: Vector2) -> Vector2:
	var pair_i: int = idx / 2
	var is_near: bool = (idx % 2) == 1
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	var hx: float = _reaction_recoil_x + _balance_shift_x + _leg_hip_offset_x(idx)
	var hy: float
	if leg_pairs >= 4 and not _spine_y.is_empty():
		hy = _spine_y[clampi(pair_i, 0, _spine_y.size() - 1)] + _reaction_crouch + 1.0
	else:
		hy = _body_adapt_y + _balance_dip_y + _reaction_crouch + sin(_body_pitch_rad) * (t_pair * 4.5) + 0.8 + (0.4 if is_near else -0.4)
	return base_gpos + Vector2(hx, hy)


func _leg_ideal_offset_x(idx: int) -> float:
	var pair_i: int = idx / 2
	var is_near: bool = (idx % 2) == 1
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	var max_leg: float = _leg_max_reach(idx) * 0.90
	var safe_h_reach: float = sqrt(maxf(16.0, max_leg * max_leg - ground_y_offset * ground_y_offset))
	var eff_spread: float = minf(leg_spread_px, safe_h_reach * 0.88)

	if leg_pairs >= 4:
		var seg_x: float = t_pair * (leg_spread_px * 1.10) * _facing_sign
		var row_shift: float = (2.6 if is_near else -2.6) * _facing_sign
		return seg_x + row_shift

	# Органичный веер лап паука с лёгкой естественной асимметрией передней/средней/задней пар
	var norm_slot: float = t_pair * 1.94
	if absf(t_pair) < 0.15:
		norm_slot = 0.25 if is_near else -0.23
	else:
		norm_slot *= (1.02 if is_near else 0.77)
	return (1.2 + norm_slot * eff_spread) * _facing_sign


## Единый запрос поверхности с явным различением валидной опоры и пропасти (Часть IV.24)!
func _query_ground(wx: float, ref_y: float) -> Dictionary:
	if _ground_sampler.is_valid():
		var res: Variant = _ground_sampler.call(wx)
		if res is Dictionary:
			var d: Dictionary = res as Dictionary
			var valid_b: bool = bool(d.get("valid", true))
			var gy_d: float = float(d.get("y", ref_y))
			if valid_b and not is_nan(gy_d) and not is_inf(gy_d) and gy_d < 9000.0:
				return {"valid": true, "y": gy_d, "mode": "surface"}
			if allow_fallback_floor:
				return {"valid": true, "y": ref_y, "mode": "virtual_fallback"}
			return {"valid": false, "y": ref_y, "mode": "missing_surface"}
		var gy: float = float(res)
		if not is_nan(gy) and not is_inf(gy) and gy < 9000.0:
			return {"valid": true, "y": gy, "mode": "surface"}
		if allow_fallback_floor:
			return {"valid": true, "y": ref_y, "mode": "virtual_fallback"}
		return {"valid": false, "y": ref_y, "mode": "missing_surface"}
	# Без ground_sampler (декоративный предпросмотр в редакторе): виртуальный пол на ground_y_offset
	return {"valid": true, "y": ref_y, "mode": "virtual_fallback"}


## Полная 2D-проверка достижимости с учётом min_reach, max_reach и прогнозируемого движения корпуса (Часть IV.23)!
func _is_target_reachable_2d(idx: int, hip_w: Vector2, target_w: Vector2, future_dx: float) -> bool:
	var min_r: float = _leg_min_reach(idx)
	var max_r: float = _leg_max_reach(idx)
	# Точка должна быть ниже или на уровне крепления (паук не ставит ноги на потолок в обычном режиме)
	if target_w.y < hip_w.y - 3.5:
		return false
	var d_now: float = hip_w.distance_to(target_w)
	if d_now < min_r or d_now > max_r:
		return false
	if absf(future_dx) > 0.25:
		var hip_future := hip_w + Vector2(future_dx, 0.0)
		var d_fut: float = hip_future.distance_to(target_w)
		if d_fut < min_r * 0.92 or d_fut > max_r * 1.03:
			return false
	return true


## Поиск достижимой точки опоры: проверяет полную 2D-достижимость ПОСЛЕ ресемплинга высоты,
## при недостижимости ищет ближайшую альтернативную валидную опору, а над пропастью честно возвращает valid=false!
func _find_reachable_foot_target(idx: int, desired_x: float, hip_w: Vector2, future_dx: float) -> Dictionary:
	var gpos: Vector2 = global_position if is_inside_tree() else position
	var ref_y: float = gpos.y + ground_y_offset

	var q0: Dictionary = _query_ground(desired_x, ref_y)
	if bool(q0["valid"]):
		var p0 := Vector2(desired_x, float(q0["y"]))
		if _is_target_reachable_2d(idx, hip_w, p0, future_dx):
			return {"valid": true, "pos": p0, "mode": q0["mode"]}

	# Поиск альтернативной опоры в сторону корпуса и вокруг идеальной точки
	var dir_to_hip: float = signf(hip_w.x - desired_x)
	if absf(dir_to_hip) < 0.1:
		dir_to_hip = -_facing_sign
	var offsets: Array[float] = [
		dir_to_hip * 3.0, -dir_to_hip * 2.5,
		dir_to_hip * 6.0, dir_to_hip * 9.0,
		-dir_to_hip * 5.0, dir_to_hip * 12.0,
	]
	for off in offsets:
		var cx: float = desired_x + off
		var qc: Dictionary = _query_ground(cx, ref_y)
		if not bool(qc["valid"]):
			continue
		var pc := Vector2(cx, float(qc["y"]))
		if _is_target_reachable_2d(idx, hip_w, pc, future_dx):
			return {"valid": true, "pos": pc, "mode": qc["mode"]}

	diag_unreachable_targets_rejected += 1
	# Нет валидной достижимой поверхности -> лапа естественно поджата/свободна, НЕ стоит на воздухе!
	var tuck_dx: float = clampf(_leg_ideal_offset_x(idx) * 0.52, -10.0, 10.0)
	return {"valid": false, "pos": hip_w + Vector2(tuck_dx, ground_y_offset * 0.72), "mode": "unreachable"}


func _tripod_group(idx: int) -> int:
	var pair_i: int = idx / 2
	var side_i: int = idx % 2
	return (pair_i + side_i) % 2


func _count_grounded() -> int:
	var n: int = 0
	for g in _grounded:
		if g:
			n += 1
	return n


func _min_required_supports(total: int) -> int:
	if gait_type == GaitType.TETRAPOD:
		return maxi(3, total - 2)
	if gait_type == GaitType.TRIPOD:
		return maxi(2, total / 2)
	return maxi(2, total / 2)


func _can_gait_lift(idx: int, total: int) -> bool:
	var pair_i: int = idx / 2
	var side_i: int = idx % 2
	var grounded_now: int = _count_grounded()
	if grounded_now <= _min_required_supports(total) and _grounded[idx]:
		return false

	if gait_type == GaitType.TRIPOD:
		var my_grp: int = _tripod_group(idx)
		for j in total:
			if _stepping[j] and _tripod_group(j) != my_grp:
				return false
		return true
	elif gait_type == GaitType.TETRAPOD:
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
	elif gait_type == GaitType.CUSTOM:
		var opp_c: int = pair_i * 2 + (1 - side_i)
		if opp_c < total and _stepping[opp_c]:
			return false
		var ph_c: float = leg_phase_offsets[idx] if idx < leg_phase_offsets.size() else (float(pair_i) / float(maxi(1, leg_pairs)) + float(side_i) * 0.5)
		var w_c: float = fposmod(_time * wave_gait_speed - ph_c, 1.0)
		return w_c < (1.0 - clampf(custom_duty_factor, 0.25, 0.85))
	else:
		# WAVE: метахрональная волна
		var opp_w: int = pair_i * 2 + (1 - side_i)
		if opp_w < total and _stepping[opp_w]:
			return false
		var ph_off: float = leg_phase_offsets[idx] if idx < leg_phase_offsets.size() else (float(pair_i) / float(maxi(1, leg_pairs)) + float(side_i) * 0.5)
		var wave_v: float = fposmod(_time * wave_gait_speed - ph_off, 1.0)
		return wave_v < 0.46


func _process(delta: float) -> void:
	if manual_step_mode:
		return
	step_creature(delta)


## Детерминированный шаг многоногого существа (вызывается из _process или напрямую в тестах!)
func step_creature(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	if dt <= 0.0001:
		return
	_time += dt
	var total: int = leg_pairs * 2
	if _feet_world.size() != total:
		rebuild_legs()

	var gpos: Vector2 = global_position if is_inside_tree() else position
	var delta_p: Vector2 = gpos - _prev_pos
	var vel_x: float = delta_p.x / maxf(0.001, dt)
	if delta_p.length() > 48.0:
		rebuild_legs()
		return
	_prev_pos = gpos

	var accel_x: float = (vel_x - _prev_vel_x) / maxf(0.008, dt)
	_prev_vel_x = vel_x
	_smooth_vel_x = PFGrid.damp_float(_smooth_vel_x, vel_x, 12.0, dt)
	if absf(_smooth_vel_x) > 6.0:
		_facing_sign = -1.0 if _smooth_vel_x < 0.0 else 1.0

	if _reaction_t > 0.0:
		_reaction_t = maxf(0.0, _reaction_t - dt)
	else:
		_reaction_crouch = PFGrid.damp_float(_reaction_crouch, 0.0, 10.0, dt)
	_reaction_recoil_x = PFGrid.damp_float(_reaction_recoil_x, 0.0, 12.0, dt)

	# 1. Продвижение шагающих лап и проверка валидности опоры на приземлении
	for i in total:
		if _stepping[i]:
			_step_t[i] = minf(1.0, _step_t[i] + dt / maxf(0.05, step_duration))
			var t: float = _step_t[i]
			var ease_t: float = t * t * (3.0 - 2.0 * t)
			var base_p: Vector2 = _step_from[i].lerp(_step_to[i], ease_t)
			var top_y: float = minf(_step_from[i].y, _step_to[i].y)
			var step_h: float = step_height_px + maxf(0.0, absf(_step_to[i].y - _step_from[i].y) * 0.25)
			var arc: float = sin(pow(t, swing_arc_exponent) * PI)
			var lifted_y: float = minf(base_p.y, top_y) - arc * step_h
			_feet_world[i] = Vector2(base_p.x, lerpf(base_p.y, lifted_y, arc))
			if t >= 1.0:
				_stepping[i] = false
				_feet_world[i] = _step_to[i]
				var land_q: Dictionary = _query_ground(_step_to[i].x, gpos.y + ground_y_offset)
				_grounded[i] = bool(land_q["valid"]) and absf(float(land_q["y"]) - _step_to[i].y) <= 4.5
				_leg_has_surface[i] = _grounded[i]

	# 2. Валидация текущих опор и КОНТРОЛИРУЕМЫЙ ПЛАНИРОВЩИК ШАГОВ (Часть IV.22–24!)
	var candidates: Array[Dictionary] = []
	var missing_surf_cnt: int = 0
	var any_valid_ground_under_creature: bool = false

	for i in total:
		var hip_w: Vector2 = _compute_hip_world(i, gpos)
		var max_r: float = _leg_max_reach(i)
		var eff_trigger: float = minf(step_trigger_dist, max_r * 0.42)
		# Лёгкая органическая асимметрия порога переступания (избавляет от стерильной роботизированности!)
		var asym_trigger: float = eff_trigger * (0.94 + 0.12 * float((i * 3) % 4) / 3.0)
		var lead_x: float = clampf(_smooth_vel_x * step_duration * 0.55, -eff_trigger * 0.65, eff_trigger * 0.65)
		var future_dx: float = _smooth_vel_x * step_duration * 0.5
		var desired_x: float = gpos.x + _leg_ideal_offset_x(i) + lead_x
		var target_res: Dictionary = _find_reachable_foot_target(i, desired_x, hip_w, future_dx)
		var has_valid_target: bool = bool(target_res["valid"])
		if has_valid_target:
			any_valid_ground_under_creature = true
		else:
			missing_surf_cnt += 1

		if _stepping[i]:
			continue

		# Проверяем, осталась ли валидная опора под уже стоящей лапой
		if _grounded[i]:
			var cur_q: Dictionary = _query_ground(_feet_world[i].x, gpos.y + ground_y_offset)
			if not bool(cur_q["valid"]) or absf(float(cur_q["y"]) - _feet_world[i].y) > 5.0:
				_grounded[i] = false
				_leg_has_surface[i] = false

		if not has_valid_target:
			# Над пропастью в физическом режиме: если лапа не на опоре — мягко подтягиваем её, НЕ ставим на невидимый пол!
			if not _grounded[i]:
				_feet_world[i] = _feet_world[i].lerp(target_res["pos"] as Vector2, clampf(dt * 10.0, 0.0, 1.0))
			continue

		var ideal: Vector2 = target_res["pos"] as Vector2
		var dist_ideal: float = _feet_world[i].distance_to(ideal)
		var dist_hip: float = _feet_world[i].distance_to(hip_w)
		var stretch_ratio: float = dist_hip / maxf(1.0, max_r)
		var emergency: bool = (stretch_ratio > 1.01) or (dist_ideal > eff_trigger * 1.80) or (not _grounded[i])
		var settle_needed: bool = absf(_smooth_vel_x) < 4.0 and dist_ideal > asym_trigger * 0.62

		if dist_ideal >= asym_trigger or emergency or settle_needed:
			var urgency: float = stretch_ratio * 2.2 + (dist_ideal / maxf(1.0, eff_trigger)) + (2.5 if not _grounded[i] else 0.0)
			candidates.append({
				"idx": i,
				"ideal": ideal,
				"emergency": emergency,
				"urgency": urgency,
				"was_grounded": _grounded[i],
			})

	# Сортируем кандидатов строго по убыванию срочности (наиболее растянутая/потерявшая опору лапа — первой!)
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["urgency"]) > float(b["urgency"])
	)

	var emergency_budget: int = 1  # За один тик разрешаем не более 1 контролируемого аварийного переступания!
	var min_emerg_supports: int = maxi(2, total / 3)
	for cand in candidates:
		var i: int = int(cand["idx"])
		var is_emerg: bool = bool(cand["emergency"])
		var was_g: bool = bool(cand["was_grounded"])
		var grounded_now: int = _count_grounded()
		var after_g: int = grounded_now - (1 if was_g else 0)

		var allow: bool = false
		if not was_g:
			# Неопорная лапа (например, вернувшаяся с края пропасти) всегда может шагнуть на найденную валидную опору!
			allow = true
		elif _can_gait_lift(i, total):
			allow = true
		elif is_emerg and emergency_budget > 0 and after_g >= min_emerg_supports:
			# Контролируемый аварийный шаг: сохраняем минимум опорных лап (НИКОГДА не роняем все опоры!)
			allow = true
			emergency_budget -= 1
			diag_emergency_steps_planned += 1

		if allow:
			_stepping[i] = true
			_grounded[i] = false
			_step_t[i] = 0.0
			_step_from[i] = _feet_world[i]
			_step_to[i] = cand["ideal"] as Vector2

	# Диагностика и явное состояние полёта (airborne только когда под существом действительно нет поверхности!)
	var grounded_final: int = _count_grounded()
	diag_grounded_count = grounded_final
	diag_missing_surface_legs = missing_surf_cnt
	if not any_valid_ground_under_creature and grounded_final == 0:
		_airborne = true
	else:
		_airborne = false
		if grounded_final == 0 and any_valid_ground_under_creature:
			diag_simultaneous_all_lift_events += 1
	diag_is_airborne = _airborne

	# 3. Баланс корпуса по фактическому диапазону опорных лап (Support Span — визуальная 2D-модель баланса, Часть IV.25!)
	if adapt_body_to_feet and total > 0:
		var sum_y: float = 0.0
		var sum_x: float = 0.0
		var min_sx: float = 999999.0
		var max_sx: float = -999999.0
		var cnt: int = 0
		var back_y: float = 0.0
		var back_n: int = 0
		var front_y: float = 0.0
		var front_n: int = 0
		for i in total:
			if not _grounded[i]:
				continue
			var fp: Vector2 = _feet_world[i]
			sum_y += fp.y
			sum_x += fp.x
			min_sx = minf(min_sx, fp.x)
			max_sx = maxf(max_sx, fp.x)
			cnt += 1
			var rel_x: float = (fp.x - gpos.x) * _facing_sign
			if rel_x < -1.0:
				back_y += fp.y
				back_n += 1
			elif rel_x > 1.0:
				front_y += fp.y
				front_n += 1

		if cnt > 0:
			var avg_foot_y: float = sum_y / float(cnt)
			var sup_cx: float = sum_x / float(cnt)
			diag_support_min_x = min_sx
			diag_support_max_x = max_sx
			diag_support_center_x = sup_cx
			var desired_off_y: float = clampf((avg_foot_y - ground_y_offset) - gpos.y, -9.0, 9.0)
			_body_adapt_y = PFGrid.damp_float(_body_adapt_y, desired_off_y, 12.0, dt)
			# Реакция переноса веса: корпус мягко тянется к центру активных опор и слегка проседает при малой опоре!
			var com_err: float = clampf((sup_cx - gpos.x) * 0.24 - clampf(accel_x * 0.004, -1.6, 1.6), -2.8, 2.8)
			_balance_shift_x = PFGrid.damp_float(_balance_shift_x, com_err, 11.0, dt)
			var support_ratio: float = float(cnt) / float(maxi(1, total))
			var load_dip: float = (1.0 - support_ratio) * 1.45
			_balance_dip_y = PFGrid.damp_float(_balance_dip_y, load_dip, 14.0, dt)
		else:
			diag_support_min_x = gpos.x
			diag_support_max_x = gpos.x
			diag_support_center_x = gpos.x
			_balance_shift_x = PFGrid.damp_float(_balance_shift_x, 0.0, 8.0, dt)
			_balance_dip_y = PFGrid.damp_float(_balance_dip_y, -1.0 if _airborne else 0.0, 8.0, dt)

		var target_pitch: float = 0.0
		if back_n > 0 and front_n > 0:
			target_pitch = atan2((front_y / float(front_n)) - (back_y / float(back_n)), maxf(8.0, leg_spread_px * 1.4))
		target_pitch = clampf(target_pitch + clampf(accel_x * 0.0004, -0.08, 0.08), -0.34, 0.34)
		_body_pitch_rad = PFGrid.damp_float(_body_pitch_rad, target_pitch, 10.0, dt)
		_abdomen_lag_y = PFGrid.damp_float(_abdomen_lag_y, _body_adapt_y + _balance_dip_y, 7.5, dt)

		for s in _spine_y.size():
			var t_s: float = float(s) / float(maxi(1, _spine_y.size() - 1)) - 0.5
			var sample_x: float = gpos.x + t_s * (leg_spread_px * 1.10) * _facing_sign
			var qs: Dictionary = _query_ground(sample_x, gpos.y + ground_y_offset)
			var sy: float = (float(qs["y"]) - ground_y_offset - gpos.y) if bool(qs["valid"]) else _body_adapt_y
			_spine_y[s] = PFGrid.damp_float(_spine_y[s], clampf(sy, -9.0, 9.0), 10.0, dt)

	queue_redraw()


func _draw_leg_pass(want_near: bool, body_y: float, breath: float) -> void:
	var total: int = leg_pairs * 2
	var upper_col: Color = limb_color if want_near else limb_color.darkened(0.38)
	var lower_col: Color = limb_color.darkened(0.16) if want_near else limb_color.darkened(0.48)
	var hi_col: Color = limb_color.lightened(0.24) if want_near else Color(0, 0, 0, 0)
	var out_col: Color = outline_color if want_near else outline_color.lerp(body_color, 0.28)

	for i in total:
		if i >= _feet_world.size():
			break
		var is_near: bool = (i % 2) == 1
		if is_near != want_near:
			continue
		var pair_i: int = i / 2
		var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
		var hip_x: float = _reaction_recoil_x + _balance_shift_x + _leg_hip_offset_x(i)
		var hip_y: float
		if leg_pairs >= 4 and not _spine_y.is_empty():
			hip_y = _spine_y[clampi(pair_i, 0, _spine_y.size() - 1)] + _reaction_crouch + breath * 0.4 + 1.0
		else:
			hip_y = body_y + sin(_body_pitch_rad) * (t_pair * 4.5) + 0.8 + (0.4 if is_near else -0.4)
		var hip := Vector2(hip_x, hip_y)
		var foot_loc: Vector2 = to_local(_feet_world[i])

		var lu: float = _leg_upper_len(i)
		var ll: float = _leg_lower_len(i)
		var ideal_dx: float = _leg_ideal_offset_x(i) - _leg_hip_offset_x(i)
		var bend: float = 1.0 if ideal_dx >= 0.0 else -1.0
		var sol: Dictionary = PFIKSolver2D.solve_two_bone(hip, foot_loc, lu, ll, bend, 14.0, 144.0)
		var hip_p: Vector2 = PFGrid.snap_vec2(hip)
		var knee: Vector2 = PFGrid.snap_vec2(sol["joint"] as Vector2)
		var foot_p: Vector2 = PFGrid.snap_vec2(sol["end"] as Vector2)
		# Выразительные членистые лапы: бедро с бликом -> тонкая голень -> острая лапка-тарзус
		PFDrawUtil.draw_pixel_outlined_limb(self, hip_p, knee, upper_col, out_col, limb_thickness, hi_col)
		PFDrawUtil.draw_pixel_outlined_limb(self, knee, foot_p, lower_col, out_col, maxi(1, limb_thickness - 1))
		if want_near:
			draw_rect(Rect2(knee - Vector2(0.5, 0.5), Vector2(1.0, 1.0)), hi_col)
		if debug_draw_ik:
			var col_d: Color = Color("#2ed573") if _grounded[i] else (Color("#ff4757") if not _leg_has_surface[i] else Color("#ffa502"))
			draw_rect(Rect2(foot_p - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), col_d)


func _draw() -> void:
	var breath: float = sin(_time * (3.2 if gait_type == GaitType.TETRAPOD else 4.2)) * 0.45
	var body_y: float = _body_adapt_y + _balance_dip_y + _reaction_crouch + breath

	# 1. Дальние лапы (темнее, позади корпуса)
	_draw_leg_pass(false, body_y, breath)

	# 2. Органичный силуэт тела (ориентир выразительности: гибкий перенос веса, запаздывание брюшка!)
	var ox: float = PFGrid.snap_float(_reaction_recoil_x + _balance_shift_x)
	var oy: float = PFGrid.snap_float(body_y)
	if leg_pairs >= 4:
		var segs: int = _spine_y.size()
		for s in segs:
			var t_s: float = float(s) / float(maxi(1, segs - 1)) - 0.5
			var sx: float = PFGrid.snap_float(ox + t_s * (leg_spread_px * 1.10) * _facing_sign)
			var sy: float = PFGrid.snap_float(_spine_y[s] + _reaction_crouch + sin(_time * 4.2 + float(s) * 0.9) * 0.5)
			var rad: int = 4 if (s == segs / 2 or s == segs - 1) else 3
			var scol: Color = body_color if s % 2 == 0 else body_color.darkened(0.12)
			PFDrawUtil.draw_pixel_circle(self, Vector2(sx, sy), rad, scol, outline_color)
			draw_rect(Rect2(Vector2(sx - 1.0, sy - float(rad) + 1.0), Vector2(2.0, 1.0)), body_color.lightened(0.18))
		var hx: float = PFGrid.snap_float(ox + (leg_spread_px * 0.55) * _facing_sign)
		var hy: float = PFGrid.snap_float(_spine_y[segs - 1] + _reaction_crouch)
		draw_rect(Rect2(Vector2(hx + _facing_sign, hy - 1.0), Vector2(2.0, 1.0)), eye_color)
	else:
		var pitch_y: float = sin(_body_pitch_rad) * 3.6
		var abd_y: float = PFGrid.snap_float(_abdomen_lag_y + _reaction_crouch - 1.5 - pitch_y + breath * 0.7)
		var abd_c := Vector2(ox - 5.2 * _facing_sign, abd_y)
		var ceph_c := Vector2(ox + 2.4 * _facing_sign, PFGrid.snap_float(oy + pitch_y))
		# Заднее брюшко с запаздывающей инерцией, тёмными полосами хитина и бликом сверху
		PFDrawUtil.draw_pixel_circle(self, abd_c, 5, body_color.darkened(0.14), outline_color)
		draw_rect(Rect2(abd_c + Vector2(-2.0, -4.0), Vector2(4.0, 1.0)), body_color.lightened(0.16))
		draw_rect(Rect2(abd_c + Vector2(-3.0 * _facing_sign, -1.0), Vector2(3.0, 1.0)), body_color.darkened(0.32))
		# Головогрудь + миниатюрные педипальпы + гроздь глаз
		PFDrawUtil.draw_pixel_circle(self, ceph_c, 4, body_color, outline_color)
		draw_rect(Rect2(ceph_c + Vector2(-1.0, -3.0), Vector2(3.0, 1.0)), body_color.lightened(0.22))
		# Педипальпы (шевелятся тонко в такт дыханию)
		var palp_y: float = ceph_c.y + 1.5 + sin(_time * 6.5) * 0.5
		draw_rect(Rect2(Vector2(ceph_c.x + 4.0 * _facing_sign, PFGrid.snap_float(palp_y)), Vector2(2.0, 1.0)), limb_color.darkened(0.2))
		# Кластер светящихся глаз паука
		draw_rect(Rect2(Vector2(ceph_c.x + 1.2 * _facing_sign, ceph_c.y - 1.0), Vector2(1.0, 1.0)), eye_color)
		draw_rect(Rect2(Vector2(ceph_c.x + 2.6 * _facing_sign, ceph_c.y - 1.0), Vector2(1.0, 1.0)), eye_color)
		draw_rect(Rect2(Vector2(ceph_c.x + 1.8 * _facing_sign, ceph_c.y - 2.0), Vector2(1.0, 1.0)), eye_color.lightened(0.25))

	# 3. Ближние лапы (светлее, поверх корпуса)
	_draw_leg_pass(true, body_y, breath)
