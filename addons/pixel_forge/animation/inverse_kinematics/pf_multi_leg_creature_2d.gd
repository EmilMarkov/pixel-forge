@tool
class_name PFMultiLegCreature2D
extends Node2D
## Органичная процедурная система многоногих пиксельных существ (Pixel Forge v4.2 — Модуль 2.2 Pixel IK System):
## - Полный 11-этапный вычислительный конвейер в step_creature() — НОЛЬ решений IK внутри _draw()!
## - Пост-IK подтверждение фактических опор: лапа считается опорной ТОЛЬКО если поверхность валидна,
##   цель достижима, финальное IK-решение реально касается поверхности в пределах допуска и согласовано с корпусом;
## - Единое кеширование позы каждой лапы (hip/knee/requested/solved/rendered/contact_error/support);
## - 4 походки: TRIPOD, TETRAPOD, WAVE, CUSTOM;
## - Чёткое разделение анатомий: 6-ногие насекомые (INSECT_6), 8-ногие паукообразные (ARACHNID_8) и сороконожки (CENTIPEDE);
## - Честный физический режим (allow_fallback_floor = false -> нет невидимого пола над пропастью!) и декоративный режим.

enum GaitType { TRIPOD, TETRAPOD, WAVE, CUSTOM }
enum BodyArchetype { AUTO, INSECT_6, ARACHNID_8, CENTIPEDE }

@export_enum("custom", "spider_crawler", "arachnid_stalker", "centipede_stalker") var preset_name: String = "spider_crawler":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFIKPreset.builtin(v).apply_to(self)
			_apply_preset_archetype_defaults(v)
			_applying_preset = false

@export_group("Gait & Anatomy")
@export var body_archetype: BodyArchetype = BodyArchetype.AUTO
@export var gait_type: GaitType = GaitType.TRIPOD
@export_range(2, 8, 1) var leg_pairs: int = 3:
	set(v):
		leg_pairs = clampi(v, 2, 8)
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
@export_range(0.5, 4.0, 0.25) var support_confirm_tolerance_px: float = 1.65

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

# Реиспользуемый кеш полного состояния каждой лапы (вычисляется строго в step_creature, НЕ в _draw!)
var _leg_states: Array[Dictionary] = []
var _pose_cached: bool = false
var _cached_breath: float = 0.0
var _cached_body_y: float = 0.0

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

# Честная пост-IK диагностика поведения существа (Pixel Forge v4.2)
var diag_simultaneous_all_lift_events: int = 0
var diag_unreachable_targets_rejected: int = 0
var diag_missing_surface_legs: int = 0
var diag_emergency_steps_planned: int = 0
var diag_grounded_count: int = 0
var diag_confirmed_support_count: int = 0
var diag_false_support_count: int = 0
var diag_false_supports_prevented: int = 0
var diag_max_ik_contact_error_px: float = 0.0
var diag_ik_solves_in_step: int = 0
var diag_ik_solves_in_draw: int = 0
var diag_support_min_x: float = 0.0
var diag_support_max_x: float = 0.0
var diag_support_center_x: float = 0.0
var diag_is_airborne: bool = false


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
		_applying_preset = true
		_preset_applied = true
		PFIKPreset.builtin(preset_name).apply_to(self)
		_apply_preset_archetype_defaults(preset_name)
		_applying_preset = false
	rebuild_legs()


func _apply_preset_archetype_defaults(id: String) -> void:
	if id == "centipede_stalker":
		body_archetype = BodyArchetype.CENTIPEDE
		gait_type = GaitType.WAVE
	elif id == "arachnid_stalker":
		body_archetype = BodyArchetype.ARACHNID_8
		gait_type = GaitType.TETRAPOD
	elif id == "spider_crawler":
		body_archetype = BodyArchetype.INSECT_6
		gait_type = GaitType.TRIPOD


func apply_preset_by_id(id: String) -> void:
	preset_name = id
	_applying_preset = true
	_preset_applied = true
	PFIKPreset.builtin(id).apply_to(self)
	_apply_preset_archetype_defaults(id)
	_applying_preset = false
	rebuild_legs()


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb
	rebuild_legs()


func _is_segmented_spine() -> bool:
	if body_archetype == BodyArchetype.CENTIPEDE:
		return true
	if body_archetype == BodyArchetype.INSECT_6 or body_archetype == BodyArchetype.ARACHNID_8:
		return false
	return leg_pairs >= 5 or preset_name == "centipede_stalker"


func _world_to_local_safe(wp: Vector2) -> Vector2:
	if is_inside_tree():
		return to_local(wp)
	return wp - position


func _local_to_world_safe(lp: Vector2) -> Vector2:
	if is_inside_tree():
		return to_global(lp)
	return position + lp


## Возвращает фактически решённые пост-IK позиции стоп (обратная совместимость без перерастянутых «сырых» целей).
func get_foot_positions() -> Array[Vector2]:
	if _leg_states.size() == leg_pairs * 2:
		return get_solved_foot_positions()
	return _feet_world.duplicate()


## Возвращает фактически решённые IK-позиции стоп в мировых координатах!
func get_solved_foot_positions() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for st in _leg_states:
		out.append(st["solved_foot_world"] as Vector2)
	return out


## Возвращает копию полного пост-IK состояния всех конечностей (hip/knee/requested/solved/rendered/error/support).
func get_leg_states() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for st in _leg_states:
		out.append(st.duplicate())
	return out


func reset_diagnostics() -> void:
	diag_simultaneous_all_lift_events = 0
	diag_unreachable_targets_rejected = 0
	diag_missing_surface_legs = 0
	diag_emergency_steps_planned = 0
	diag_false_support_count = 0
	diag_false_supports_prevented = 0
	diag_max_ik_contact_error_px = 0.0
	diag_ik_solves_in_step = 0
	diag_ik_solves_in_draw = 0


func get_diagnostics() -> Dictionary:
	return {
		"grounded_count": diag_grounded_count,
		"confirmed_support_count": diag_confirmed_support_count,
		"false_support_count": diag_false_support_count,
		"false_supports_prevented": diag_false_supports_prevented,
		"max_ik_contact_error_px": diag_max_ik_contact_error_px,
		"ik_solves_in_step": diag_ik_solves_in_step,
		"ik_solves_in_draw": diag_ik_solves_in_draw,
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
		"body_archetype": body_archetype,
		"is_segmented_spine": _is_segmented_spine(),
	}


func trigger_alert_crouch(duration_sec: float = 0.35) -> void:
	_reaction_crouch = 4.2
	_reaction_t = maxf(_reaction_t, duration_sec)


func trigger_recoil(dir_x: float, strength: float = 5.0) -> void:
	_reaction_recoil_x = signf(dir_x) * strength
	_reaction_crouch = 2.6
	_reaction_t = maxf(_reaction_t, 0.28)


## Дифференциация длины лап для 6-ногих (INSECT_6), 8-ногих (ARACHNID_8) и сороконожек (CENTIPEDE).
func _leg_segment_scale(idx: int) -> float:
	if _is_segmented_spine():
		return 1.0
	var pair_i: int = idx / 2
	if leg_pairs == 4:
		# Восьминогий паукообразный: длинные передние чувствительные (1.10) и задние опорные (1.06), компактная середина
		if pair_i == 3:
			return 1.10
		if pair_i == 0:
			return 1.06
		if pair_i == 2:
			return 0.96
		return 0.93
	if pair_i == leg_pairs - 1:
		return 1.06
	if pair_i == 0:
		return 1.03
	return 0.94


func _leg_upper_len(idx: int) -> float:
	return upper_length * _leg_segment_scale(idx)


func _leg_lower_len(idx: int) -> float:
	return lower_length * _leg_segment_scale(idx)


const _LEG_MIN_BEND_DEG := 12.0
const _LEG_MAX_BEND_DEG := 160.0


func _leg_min_reach(idx: int) -> float:
	var lu: float = _leg_upper_len(idx)
	var ll: float = _leg_lower_len(idx)
	var ang_min: float = sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(_LEG_MAX_BEND_DEG))))
	return maxf(absf(lu - ll) + 0.25, ang_min * 1.04)


func _leg_max_reach(idx: int) -> float:
	var lu: float = _leg_upper_len(idx)
	var ll: float = _leg_lower_len(idx)
	var ang_max: float = sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(_LEG_MIN_BEND_DEG))))
	return minf((lu + ll) * 0.94, ang_max * 0.97)


func _make_empty_leg_state(idx: int) -> Dictionary:
	return {
		"index": idx,
		"is_near": (idx % 2) == 1,
		"hip_local": Vector2.ZERO,
		"hip_world": Vector2.ZERO,
		"knee_local": Vector2.ZERO,
		"knee_world": Vector2.ZERO,
		"requested_foot_world": Vector2.ZERO,
		"solved_foot_local": Vector2.ZERO,
		"solved_foot_world": Vector2.ZERO,
		"rendered_hip_local": Vector2.ZERO,
		"rendered_knee_local": Vector2.ZERO,
		"rendered_foot_local": Vector2.ZERO,
		"rendered_foot_world": Vector2.ZERO,
		"reachable": true,
		"clamped": false,
		"contact_state": "AIRBORNE",
		"contact_error_px": 0.0,
		"surface_error_px": 0.0,
		"surface_valid": false,
		"step_phase": 0.0,
		"joint_min_deg": 14.0,
		"joint_max_deg": 144.0,
		"is_confirmed_support": false,
	}


func rebuild_legs() -> void:
	var total: int = leg_pairs * 2
	_feet_world.resize(total)
	_stepping.resize(total)
	_step_t.resize(total)
	_step_from.resize(total)
	_step_to.resize(total)
	_grounded.resize(total)
	_leg_has_surface.resize(total)
	_leg_states.clear()
	for i in total:
		_leg_states.append(_make_empty_leg_state(i))
	_spine_y.resize(maxi(3, leg_pairs))
	for s in _spine_y.size():
		_spine_y[s] = 0.0
	_prev_pos = global_position if is_inside_tree() else position
	_body_adapt_y = 0.0
	_body_pitch_rad = 0.0
	_balance_shift_x = 0.0
	_balance_dip_y = 0.0
	_abdomen_lag_y = 0.0
	_cached_breath = 0.0
	_cached_body_y = 0.0
	_airborne = false
	var gpos: Vector2 = _prev_pos
	for i in total:
		var hip_w: Vector2 = _local_to_world_safe(_compute_hip_local(i, _cached_body_y, _cached_breath))
		var ideal_x: float = gpos.x + _leg_ideal_offset_x(i)
		var res: Dictionary = _find_reachable_foot_target(i, ideal_x, hip_w, 0.0)
		_feet_world[i] = res["pos"] as Vector2
		_step_from[i] = _feet_world[i]
		_step_to[i] = _feet_world[i]
		_stepping[i] = false
		_step_t[i] = 0.0
		_grounded[i] = bool(res["valid"])
		_leg_has_surface[i] = bool(res["valid"])
	# Сразу решаем IK и подтверждаем фактические опоры (даже до первого _draw!)
	_solve_all_legs_ik(gpos, _cached_body_y, _cached_breath)
	var valid_cnt: int = _confirm_post_ik_supports(gpos, false)
	_airborne = (valid_cnt == 0 and _ground_sampler.is_valid() and not allow_fallback_floor)
	diag_grounded_count = valid_cnt
	diag_confirmed_support_count = valid_cnt
	diag_is_airborne = _airborne
	_pose_cached = true
	queue_redraw()


func _leg_hip_offset_x(idx: int) -> float:
	var pair_i: int = idx / 2
	var is_near: bool = (idx % 2) == 1
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	if _is_segmented_spine():
		return t_pair * (leg_spread_px * 1.10) * _facing_sign + (1.0 if is_near else -1.0)
	var base_cx: float = 1.6 * _facing_sign
	var hip_span: float = 6.8 if leg_pairs == 4 else 5.4
	return base_cx + t_pair * hip_span * _facing_sign


## ЕДИНАЯ точка крепления бедра в локальных координатах — используется и для IK, и для отрисовки (0 расхождения!).
func _compute_hip_local(idx: int, body_y: float, breath: float) -> Vector2:
	var pair_i: int = idx / 2
	var is_near: bool = (idx % 2) == 1
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	var hx: float = _reaction_recoil_x + _balance_shift_x + _leg_hip_offset_x(idx)
	var hy: float
	if _is_segmented_spine() and not _spine_y.is_empty():
		hy = _spine_y[clampi(pair_i, 0, _spine_y.size() - 1)] + _reaction_crouch + breath * 0.4 + 1.0
	else:
		hy = body_y + sin(_body_pitch_rad) * (t_pair * 4.5) + 0.8 + (0.4 if is_near else -0.4)
	return Vector2(hx, hy)


func _leg_ideal_offset_x(idx: int) -> float:
	var pair_i: int = idx / 2
	var is_near: bool = (idx % 2) == 1
	var t_pair: float = 0.0 if leg_pairs <= 1 else (float(pair_i) / float(leg_pairs - 1) - 0.5)
	var max_leg: float = _leg_max_reach(idx) * 0.90
	var safe_h_reach: float = sqrt(maxf(16.0, max_leg * max_leg - ground_y_offset * ground_y_offset))
	var eff_spread: float = minf(leg_spread_px, safe_h_reach * 0.88)

	if _is_segmented_spine():
		var seg_x: float = t_pair * (leg_spread_px * 1.10) * _facing_sign
		var row_shift: float = (2.6 if is_near else -2.6) * _facing_sign
		return seg_x + row_shift

	# Органичный веер лап для 6-ногих и 8-ногих паукообразных
	var norm_slot: float = t_pair * 1.94
	if leg_pairs == 4:
		var slot_map: Array[float] = [-1.02, -0.34, 0.36, 1.06]
		norm_slot = slot_map[clampi(pair_i, 0, 3)] * (1.03 if is_near else 0.82)
	elif absf(t_pair) < 0.15:
		norm_slot = 0.25 if is_near else -0.23
	else:
		norm_slot *= (1.02 if is_near else 0.77)
	return (1.2 + norm_slot * eff_spread) * _facing_sign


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
	return {"valid": true, "y": ref_y, "mode": "virtual_fallback"}


func _is_target_reachable_2d(idx: int, hip_w: Vector2, target_w: Vector2, future_dx: float) -> bool:
	var min_r: float = _leg_min_reach(idx)
	var max_r: float = _leg_max_reach(idx)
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


func _find_reachable_foot_target(idx: int, desired_x: float, hip_w: Vector2, future_dx: float) -> Dictionary:
	var gpos: Vector2 = global_position if is_inside_tree() else position
	var ref_y: float = gpos.y + ground_y_offset

	var q0: Dictionary = _query_ground(desired_x, ref_y)
	if bool(q0["valid"]):
		var p0 := Vector2(desired_x, float(q0["y"]))
		if _is_target_reachable_2d(idx, hip_w, p0, future_dx):
			return {"valid": true, "pos": p0, "mode": q0["mode"]}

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


## Считает только те опорные лапы, которые действительно достижимы из ТЕКУЩЕГО положения корпуса (Stage 3)!
## Предотвращает подъём новой лапы, если одна из «стоящих» лап уже вышла за пределы reach на резкой ступени.
func _count_reliable_grounded() -> int:
	var n: int = 0
	for i in _grounded.size():
		if not _grounded[i]:
			continue
		var hip_w: Vector2 = _local_to_world_safe(_compute_hip_local(i, _cached_body_y, _cached_breath))
		var d: float = _feet_world[i].distance_to(hip_w)
		if d >= _leg_min_reach(i) * 0.96 and d <= _leg_max_reach(i) * 0.94:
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
	var grounded_now: int = _count_reliable_grounded()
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
		var opp_w: int = pair_i * 2 + (1 - side_i)
		if opp_w < total and _stepping[opp_w]:
			return false
		var ph_off: float = leg_phase_offsets[idx] if idx < leg_phase_offsets.size() else (float(pair_i) / float(maxi(1, leg_pairs)) + float(side_i) * 0.5)
		var wave_v: float = fposmod(_time * wave_gait_speed - ph_off, 1.0)
		return wave_v < 0.46


## ЭТАП 7 КОНВЕЙЕРА: Вычисление финального 2-bone IK ВСЕХ конечностей строго в вычислительном проходе!
func _solve_all_legs_ik(_gpos: Vector2, body_y: float, breath: float) -> void:
	var total: int = leg_pairs * 2
	for i in total:
		var st: Dictionary = _leg_states[i]
		var hip_loc: Vector2 = _compute_hip_local(i, body_y, breath)
		var hip_w: Vector2 = _local_to_world_safe(hip_loc)
		var foot_req_w: Vector2 = _feet_world[i]
		var foot_loc: Vector2 = _world_to_local_safe(foot_req_w)

		var lu: float = _leg_upper_len(i)
		var ll: float = _leg_lower_len(i)
		var ideal_dx: float = _leg_ideal_offset_x(i) - _leg_hip_offset_x(i)
		var bend: float = 1.0 if ideal_dx >= 0.0 else -1.0
		var sol: Dictionary = PFIKSolver2D.solve_two_bone(hip_loc, foot_loc, lu, ll, bend, _LEG_MIN_BEND_DEG, _LEG_MAX_BEND_DEG)
		diag_ik_solves_in_step += 1

		var knee_loc: Vector2 = sol["joint"] as Vector2
		var end_loc: Vector2 = sol["end"] as Vector2
		var end_w: Vector2 = _local_to_world_safe(end_loc)
		var hip_p: Vector2 = PFGrid.snap_vec2(hip_loc)
		var knee_p: Vector2 = PFGrid.snap_vec2(knee_loc)
		var foot_p: Vector2 = PFGrid.snap_vec2(end_loc)

		st["hip_local"] = hip_loc
		st["hip_world"] = hip_w
		st["knee_local"] = knee_loc
		st["knee_world"] = _local_to_world_safe(knee_loc)
		st["requested_foot_world"] = foot_req_w
		st["solved_foot_local"] = end_loc
		st["solved_foot_world"] = end_w
		st["rendered_hip_local"] = hip_p
		st["rendered_knee_local"] = knee_p
		st["rendered_foot_local"] = foot_p
		st["rendered_foot_world"] = _local_to_world_safe(foot_p)
		st["clamped"] = bool(sol.get("clamped", false))
		st["step_phase"] = _step_t[i] if _stepping[i] else 0.0
		st["contact_error_px"] = end_w.distance_to(foot_req_w)


## ЭТАП 8 КОНВЕЙЕРА: Строгое пост-IK подтверждение фактических опор (НИКАКИХ фиктивных опор!).
func _confirm_post_ik_supports(gpos: Vector2, track_prevented: bool = true) -> int:
	var total: int = leg_pairs * 2
	var ref_y: float = gpos.y + ground_y_offset
	var tol: float = maxf(0.5, support_confirm_tolerance_px)
	var confirmed_cnt: int = 0
	var max_err: float = 0.0

	for i in total:
		var st: Dictionary = _leg_states[i]
		var solved_w: Vector2 = st["solved_foot_world"] as Vector2
		var req_w: Vector2 = st["requested_foot_world"] as Vector2
		var hip_w: Vector2 = st["hip_world"] as Vector2
		var req_err: float = float(st["contact_error_px"])
		var sq: Dictionary = _query_ground(solved_w.x, ref_y)
		var surf_ok: bool = bool(sq["valid"])
		var surf_err: float = absf(solved_w.y - float(sq["y"])) if surf_ok else 999.0
		# Защита от 0.01px перескока через вертикальный подступенок лестницы при точном решении IK:
		if req_err <= tol and surf_err > tol + 0.85:
			var sq_req: Dictionary = _query_ground(req_w.x, ref_y)
			if bool(sq_req["valid"]):
				var req_surf_err: float = absf(solved_w.y - float(sq_req["y"]))
				if req_surf_err < surf_err:
					surf_ok = true
					surf_err = req_surf_err
		var body_ok: bool = solved_w.y >= hip_w.y - 2.5
		var reach_ok: bool = (not bool(st["clamped"])) or (req_err <= tol)
		var was_g: bool = _grounded[i]

		st["surface_valid"] = surf_ok
		st["surface_error_px"] = surf_err
		st["reachable"] = reach_ok and req_err <= tol

		if _stepping[i]:
			st["is_confirmed_support"] = false
			st["contact_state"] = "SWING"
			_grounded[i] = false
			continue

		var confirmed: bool = surf_ok and reach_ok and (req_err <= tol) and (surf_err <= tol + 0.85) and body_ok
		st["is_confirmed_support"] = confirmed
		_grounded[i] = confirmed
		_leg_has_surface[i] = surf_ok

		if confirmed:
			st["contact_state"] = "SUPPORT"
			confirmed_cnt += 1
			max_err = maxf(max_err, maxf(req_err, surf_err))
		else:
			st["contact_state"] = "UNREACHABLE" if surf_ok else "AIRBORNE"
			if track_prevented and was_g:
				diag_false_supports_prevented += 1

	diag_max_ik_contact_error_px = max_err
	return confirmed_cnt


func _update_body_adaptation_and_balance(gpos: Vector2, dt: float, accel_x: float, use_solved: bool) -> void:
	var total: int = leg_pairs * 2
	if not adapt_body_to_feet or total <= 0:
		return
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
		var is_sup: bool = bool(_leg_states[i]["is_confirmed_support"]) if use_solved else _grounded[i]
		if not is_sup:
			continue
		var fp: Vector2 = (_leg_states[i]["solved_foot_world"] as Vector2) if use_solved else _feet_world[i]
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
		var max_adapt: float = minf(8.0, (upper_length + lower_length) * 0.34)
		var desired_off_y: float = clampf((avg_foot_y - ground_y_offset) - gpos.y, -max_adapt, max_adapt)
		# Ограничение достижимости корпуса (Body CSP: и нижний, и верхний пределы!):
		# не отрывает нижние опорные лапы и не вжимает корпус в верхние ступени!
		var min_req_body_y: float = -max_adapt
		var max_req_body_y: float = max_adapt
		for i in total:
			var is_sup_c: bool = bool(_leg_states[i]["is_confirmed_support"]) if use_solved else _grounded[i]
			if not is_sup_c:
				continue
			var fp_c: Vector2 = (_leg_states[i]["solved_foot_world"] as Vector2) if use_solved else _feet_world[i]
			var max_r_c: float = _leg_max_reach(i) * 0.96
			var min_r_c: float = _leg_min_reach(i) * 1.05
			var hip_x_c: float = gpos.x + _reaction_recoil_x + _balance_shift_x + _leg_hip_offset_x(i)
			var dx_c: float = absf(fp_c.x - hip_x_c)
			if dx_c < max_r_c:
				var max_dy: float = sqrt(maxf(1.0, max_r_c * max_r_c - dx_c * dx_c))
				min_req_body_y = maxf(min_req_body_y, (fp_c.y - max_dy) - gpos.y - 0.8)
			if dx_c < min_r_c:
				var min_dy: float = sqrt(maxf(0.25, min_r_c * min_r_c - dx_c * dx_c))
				max_req_body_y = minf(max_req_body_y, (fp_c.y - min_dy) - gpos.y - 0.8)
		var damped_y: float = PFGrid.damp_float(_body_adapt_y, desired_off_y, 12.0, dt)
		if min_req_body_y <= max_req_body_y:
			damped_y = clampf(damped_y, min_req_body_y, max_req_body_y)
		# Защита клиренса корпуса: брюшко существа не проваливается сквозь угол подиума/ступеньки под gpos.x!
		var belly_q: Dictionary = _query_ground(gpos.x, gpos.y + ground_y_offset)
		if bool(belly_q["valid"]):
			var min_belly_clear: float = maxf(5.0, ground_y_offset * 0.62)
			var max_belly_adapt: float = (float(belly_q["y"]) - min_belly_clear) - gpos.y
			damped_y = minf(damped_y, max_belly_adapt)
		_body_adapt_y = clampf(damped_y, -max_adapt, max_adapt)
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


func _process(delta: float) -> void:
	if manual_step_mode:
		return
	step_creature(delta)


## 11-ЭТАПНЫЙ ДЕТЕРМИНИРОВАННЫЙ КОНВЕЙЕР МНОГОНОГОГО СУЩЕСТВА (вызывается из _process или напрямую в тестах!)
func step_creature(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	if dt <= 0.0001:
		return
	_time += dt
	var total: int = leg_pairs * 2
	if _feet_world.size() != total or _leg_states.size() != total:
		rebuild_legs()

	# ЭТАП 1: Состояние существа, скорость, ускорение, защита от телепортации и реакции
	var gpos: Vector2 = global_position if is_inside_tree() else position
	var delta_p: Vector2 = gpos - _prev_pos
	var vel_x: float = delta_p.x / maxf(0.001, dt)
	if delta_p.length() > 48.0:
		rebuild_legs()
		return
	# Плавная подвеска корпуса при резком скачке высоты (ступени 4/8/12px):
	# компенсируем скачок узла в _body_adapt_y, чтобы не вырывать опорные лапы за 1 кадр!
	var max_susp: float = minf(8.0, (upper_length + lower_length) * 0.34)
	if adapt_body_to_feet and absf(delta_p.y) > 0.4 and _count_grounded() > 0:
		_body_adapt_y = clampf(_body_adapt_y - delta_p.y, -max_susp, max_susp)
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

	_cached_breath = sin(_time * (3.2 if gait_type == GaitType.TETRAPOD else 4.2)) * 0.45
	_cached_body_y = _body_adapt_y + _balance_dip_y + _reaction_crouch + _cached_breath

	# ЭТАП 2 & 4: Траектории свободных конечностей (адаптивный темп переступания к скорости движения!)
	var speed_cadence: float = clampf(absf(_smooth_vel_x) / 55.0, 1.0, 2.2)
	var eff_step_dur: float = maxf(0.05, step_duration / speed_cadence)
	for i in total:
		if _stepping[i]:
			_step_t[i] = minf(1.0, _step_t[i] + dt / eff_step_dur)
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

	# ЭТАП 3: Планирование шагов (контролируемый аварийный планировщик + 2D-достижимость)
	var candidates: Array[Dictionary] = []
	var missing_surf_cnt: int = 0
	var valid_ground_legs: int = 0
	var any_valid_ground_under_creature: bool = false

	for i in total:
		var hip_w: Vector2 = _local_to_world_safe(_compute_hip_local(i, _cached_body_y, _cached_breath))
		var max_r: float = _leg_max_reach(i)
		var eff_trigger: float = minf(step_trigger_dist, max_r * 0.42)
		var asym_trigger: float = eff_trigger * (0.94 + 0.12 * float((i * 3) % 4) / 3.0)
		var lead_x: float = clampf(_smooth_vel_x * step_duration * 0.55, -eff_trigger * 0.65, eff_trigger * 0.65)
		var future_dx: float = _smooth_vel_x * step_duration * 0.5
		var desired_x: float = gpos.x + _leg_ideal_offset_x(i) + lead_x
		var target_res: Dictionary = _find_reachable_foot_target(i, desired_x, hip_w, future_dx)
		var has_valid_target: bool = bool(target_res["valid"])
		if has_valid_target:
			any_valid_ground_under_creature = true
			valid_ground_legs += 1
		else:
			missing_surf_cnt += 1

		if _stepping[i]:
			continue

		if _grounded[i]:
			var cur_q: Dictionary = _query_ground(_feet_world[i].x, gpos.y + ground_y_offset)
			if not bool(cur_q["valid"]) or absf(float(cur_q["y"]) - _feet_world[i].y) > 5.0:
				_grounded[i] = false
				_leg_has_surface[i] = false

		if not has_valid_target:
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

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["urgency"]) > float(b["urgency"])
	)

	var emergency_budget: int = 1
	var min_emerg_supports: int = maxi(2, total / 3)
	for cand in candidates:
		var i: int = int(cand["idx"])
		var is_emerg: bool = bool(cand["emergency"])
		var was_g: bool = bool(cand["was_grounded"])
		var grounded_now: int = _count_reliable_grounded()
		var hip_ci: Vector2 = _local_to_world_safe(_compute_hip_local(i, _cached_body_y, _cached_breath))
		var d_ci: float = _feet_world[i].distance_to(hip_ci)
		var i_was_reliable: bool = was_g and d_ci >= _leg_min_reach(i) * 0.95 and d_ci <= _leg_max_reach(i) * 0.99
		var after_g: int = grounded_now - (1 if i_was_reliable else 0)

		var allow: bool = false
		if not was_g:
			allow = true
		elif _can_gait_lift(i, total):
			allow = true
		elif is_emerg and emergency_budget > 0 and after_g >= min_emerg_supports:
			allow = true
			emergency_budget -= 1
			diag_emergency_steps_planned += 1

		if allow:
			_stepping[i] = true
			_grounded[i] = false
			_step_t[i] = 0.0
			_step_from[i] = _feet_world[i]
			_step_to[i] = cand["ideal"] as Vector2

	# ЭТАП 5 & 6: Предварительная адаптация корпуса и оценка баланса по валидным опорам
	_update_body_adaptation_and_balance(gpos, dt, accel_x, false)
	_cached_body_y = _body_adapt_y + _balance_dip_y + _reaction_crouch + _cached_breath

	# ЭТАП 7: Финальное решение IK всех конечностей (строго ДО подтверждения опор и ДО _draw!)
	_solve_all_legs_ik(gpos, _cached_body_y, _cached_breath)

	# ЭТАП 8: Подтверждение фактических пост-IK опор (исключает любые фиктивные опоры!)
	var confirmed_cnt: int = _confirm_post_ik_supports(gpos, true)

	# ЭТАП 9: Ограниченное контролируемое восстановление недостижимых опор (макс. 1 итерация — без бесконечных циклов!)
	if any_valid_ground_under_creature and confirmed_cnt < _min_required_supports(total):
		var needed_drop: float = 0.0
		var need_refit: bool = false
		for i in total:
			if _stepping[i]:
				continue
			var st_r: Dictionary = _leg_states[i]
			if not bool(st_r["is_confirmed_support"]) and bool(st_r["surface_valid"]):
				var solved_w: Vector2 = st_r["solved_foot_world"] as Vector2
				var req_w: Vector2 = st_r["requested_foot_world"] as Vector2
				if req_w.y > solved_w.y + 0.35:
					needed_drop = maxf(needed_drop, minf(8.5, req_w.y - solved_w.y + 0.4))
					need_refit = true
				else:
					var hip_w2: Vector2 = st_r["hip_world"] as Vector2
					var alt_res: Dictionary = _find_reachable_foot_target(i, gpos.x + _leg_ideal_offset_x(i), hip_w2, 0.0)
					if bool(alt_res["valid"]):
						_stepping[i] = true
						_grounded[i] = false
						_step_t[i] = 0.0
						_step_from[i] = solved_w
						_step_to[i] = alt_res["pos"] as Vector2
		if need_refit and needed_drop > 0.15:
			_body_adapt_y = clampf(_body_adapt_y + needed_drop, -max_susp, max_susp)
			_cached_body_y = _body_adapt_y + _balance_dip_y + _reaction_crouch + _cached_breath
			_solve_all_legs_ik(gpos, _cached_body_y, _cached_breath)
			confirmed_cnt = _confirm_post_ik_supports(gpos, false)
		# Рефлекторное завершение шага (Reflex Catch): если на резкой ступени опорных лап стало < минимума,
		# наиболее близкая к касанию переносимая лапа немедленно опускается на валидную опору!
		if confirmed_cnt < _min_required_supports(total):
			var caught_any: bool = false
			for i in total:
				if not _stepping[i] or _step_t[i] < 0.45:
					continue
				var cq: Dictionary = _query_ground(_step_to[i].x, gpos.y + ground_y_offset)
				if bool(cq["valid"]):
					var catch_p := Vector2(_step_to[i].x, float(cq["y"]))
					var hip_c: Vector2 = _local_to_world_safe(_compute_hip_local(i, _cached_body_y, _cached_breath))
					if _is_target_reachable_2d(i, hip_c, catch_p, 0.0):
						_stepping[i] = false
						_step_t[i] = 1.0
						_feet_world[i] = catch_p
						_grounded[i] = true
						caught_any = true
						break
			if caught_any:
				_solve_all_legs_ik(gpos, _cached_body_y, _cached_breath)
				confirmed_cnt = _confirm_post_ik_supports(gpos, false)

	# Пересчитываем финальный Support Span строго по ПОДТВЕРЖДЁННЫМ пост-IK опорам!
	if confirmed_cnt > 0:
		var smin: float = 999999.0
		var smax: float = -999999.0
		var ssum: float = 0.0
		for i in total:
			if bool(_leg_states[i]["is_confirmed_support"]):
				var fx: float = (_leg_states[i]["solved_foot_world"] as Vector2).x
				smin = minf(smin, fx)
				smax = maxf(smax, fx)
				ssum += fx
		diag_support_min_x = smin
		diag_support_max_x = smax
		diag_support_center_x = ssum / float(confirmed_cnt)
	else:
		diag_support_min_x = gpos.x
		diag_support_max_x = gpos.x
		diag_support_center_x = gpos.x

	# Честный аудит фиктивных опор (должен быть строго 0!)
	var false_sup: int = 0
	for st_v in _leg_states:
		if bool(st_v["is_confirmed_support"]):
			if not bool(st_v["surface_valid"]) or float(st_v["contact_error_px"]) > support_confirm_tolerance_px + 0.01:
				false_sup += 1
	diag_false_support_count = false_sup
	diag_grounded_count = confirmed_cnt
	diag_confirmed_support_count = confirmed_cnt
	diag_missing_surface_legs = missing_surf_cnt

	if not any_valid_ground_under_creature and confirmed_cnt == 0:
		_airborne = true
	else:
		_airborne = false
		if confirmed_cnt == 0 and valid_ground_legs >= _min_required_supports(total):
			diag_simultaneous_all_lift_events += 1
	diag_is_airborne = _airborne

	# ЭТАП 10: Кеширование готовой позы и запрос отрисовки (ЭТАП 11)
	_pose_cached = true
	queue_redraw()


## ЭТАП 11 КОНВЕЙЕРА: ЧИСТАЯ ПИКСЕЛЬНАЯ ОТРИСОВКА ПО КЕШИРОВАННОЙ ПОЗЕ — 0 РЕШЕНИЙ IK В _draw()!
func _draw_leg_pass(want_near: bool) -> void:
	var upper_col: Color = limb_color if want_near else limb_color.darkened(0.38)
	var lower_col: Color = limb_color.darkened(0.16) if want_near else limb_color.darkened(0.48)
	var hi_col: Color = limb_color.lightened(0.24) if want_near else Color(0, 0, 0, 0)
	var out_col: Color = outline_color if want_near else outline_color.lerp(body_color, 0.28)

	for st in _leg_states:
		if bool(st["is_near"]) != want_near:
			continue
		var hip_p: Vector2 = st["rendered_hip_local"] as Vector2
		var knee: Vector2 = st["rendered_knee_local"] as Vector2
		var foot_p: Vector2 = st["rendered_foot_local"] as Vector2
		PFDrawUtil.draw_pixel_outlined_limb(self, hip_p, knee, upper_col, out_col, limb_thickness, hi_col)
		PFDrawUtil.draw_pixel_outlined_limb(self, knee, foot_p, lower_col, out_col, maxi(1, limb_thickness - 1))
		if want_near:
			draw_rect(Rect2(knee - Vector2(0.5, 0.5), Vector2(1.0, 1.0)), hi_col)
		if debug_draw_ik:
			var col_d: Color = Color("#2ed573") if bool(st["is_confirmed_support"]) else (Color("#ff4757") if not bool(st["surface_valid"]) else Color("#ffa502"))
			draw_rect(Rect2(foot_p - Vector2(1.0, 1.0), Vector2(3.0, 3.0)), col_d)


func _draw() -> void:
	if not _pose_cached or _leg_states.size() != leg_pairs * 2:
		# В режиме редактора (до первого _process) единоразово кешируем стартовую позу
		if Engine.is_editor_hint():
			rebuild_legs()
		else:
			return

	var breath: float = _cached_breath
	var body_y: float = _cached_body_y

	# 1. Дальние лапы (строго из кеша _leg_states, 0 решений IK!)
	_draw_leg_pass(false)

	# 2. Органичный силуэт тела (различает INSECT_6, ARACHNID_8 и CENTIPEDE!)
	var ox: float = PFGrid.snap_float(_reaction_recoil_x + _balance_shift_x)
	var oy: float = PFGrid.snap_float(body_y)
	if _is_segmented_spine():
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
		var is_arachnid8: bool = (body_archetype == BodyArchetype.ARACHNID_8) or (body_archetype == BodyArchetype.AUTO and leg_pairs == 4)
		var pitch_y: float = sin(_body_pitch_rad) * 3.6
		var abd_rad: int = 6 if is_arachnid8 else 5
		var abd_y: float = PFGrid.snap_float(_abdomen_lag_y + _reaction_crouch - (2.0 if is_arachnid8 else 1.5) - pitch_y + breath * 0.7)
		var abd_c := Vector2(ox - (6.0 if is_arachnid8 else 5.2) * _facing_sign, abd_y)
		var ceph_c := Vector2(ox + (2.8 if is_arachnid8 else 2.4) * _facing_sign, PFGrid.snap_float(oy + pitch_y))
		PFDrawUtil.draw_pixel_circle(self, abd_c, abd_rad, body_color.darkened(0.14), outline_color)
		draw_rect(Rect2(abd_c + Vector2(-2.0, -float(abd_rad) + 1.0), Vector2(4.0, 1.0)), body_color.lightened(0.16))
		draw_rect(Rect2(abd_c + Vector2(-3.0 * _facing_sign, -1.0), Vector2(3.0, 1.0)), body_color.darkened(0.32))
		PFDrawUtil.draw_pixel_circle(self, ceph_c, 4, body_color, outline_color)
		draw_rect(Rect2(ceph_c + Vector2(-1.0, -3.0), Vector2(3.0, 1.0)), body_color.lightened(0.22))
		var palp_y: float = ceph_c.y + 1.5 + sin(_time * 6.5) * 0.5
		draw_rect(Rect2(Vector2(ceph_c.x + 4.0 * _facing_sign, PFGrid.snap_float(palp_y)), Vector2(2.0, 1.0)), limb_color.darkened(0.2))
		draw_rect(Rect2(Vector2(ceph_c.x + 1.2 * _facing_sign, ceph_c.y - 1.0), Vector2(1.0, 1.0)), eye_color)
		draw_rect(Rect2(Vector2(ceph_c.x + 2.6 * _facing_sign, ceph_c.y - 1.0), Vector2(1.0, 1.0)), eye_color)
		draw_rect(Rect2(Vector2(ceph_c.x + 1.8 * _facing_sign, ceph_c.y - 2.0), Vector2(1.0, 1.0)), eye_color.lightened(0.25))
		if is_arachnid8:
			draw_rect(Rect2(Vector2(ceph_c.x + 3.2 * _facing_sign, ceph_c.y - 2.0), Vector2(1.0, 1.0)), eye_color)

	# 3. Ближние лапы (строго из кеша _leg_states, 0 решений IK!)
	_draw_leg_pass(true)
