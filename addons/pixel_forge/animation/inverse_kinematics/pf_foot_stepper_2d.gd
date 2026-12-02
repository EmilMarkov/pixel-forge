@tool
class_name PFFootStepper2D
extends Node2D
## Контактная система IK ног и Foot Locking с явной 7-состоятельной машиной контактов (Pixel Forge v4):
## Состояния каждой конечности:
##   SWING -> CONTACT_ACQUIRE -> LOCKED -> RELEASING -> SWING
##   LOCKED -> RECOVERY (при потере досягаемости/опоры — ЗАПРЕЩЁН мгновенный повторный захват до нового SWING!)
##   AIRBORNE / DISABLED
## Гарантии:
## - Гистерезис захвата/освобождения (contact_enter_threshold vs contact_exit_threshold);
## - Событие foot_planted подтверждается ПОСЛЕ решения IK (confirm_post_ik_contacts) по фактической ошибке подошвы;
## - Честные разделённые метрики: target_error_px, ik_endpoint_error_px, sole_contact_error_px,
##   visual_contact_error_px, platform_drift_px;
## - Корректная физическая битовая маска (@export_flags_2d_physics), исключение собственных коллайдеров и валидация нормалей!

signal foot_planted(foot_index: int, world_pos: Vector2)
signal foot_released(foot_index: int)

enum StepperMode { HYBRID_CONTACT_LOCK, PROCEDURAL_STEPPER }
enum ContactState { SWING, CONTACT_ACQUIRE, LOCKED, RELEASING, RECOVERY, AIRBORNE, DISABLED }

const STATE_NAMES: PackedStringArray = [
	"SWING", "ACQUIRE", "LOCKED", "RELEASING", "RECOVERY", "AIRBORNE", "DISABLED"
]

@export_enum("custom", "biped_walker", "heavy_mech", "agile_archer") var preset_name: String = "biped_walker":
	set(v):
		preset_name = v
		if v != "custom" and not _applying_preset:
			_applying_preset = true
			_preset_applied = true
			PFIKPreset.builtin(v).apply_to(self)
			_applying_preset = false

@export var mode: StepperMode = StepperMode.HYBRID_CONTACT_LOCK
@export var manual_pipeline_mode: bool = false

@export_group("Contact FSM & Foot Locking")
@export_range(0.2, 0.9, 0.05) var contact_lock_threshold: float = 0.52
@export_range(0.1, 0.7, 0.05) var contact_exit_threshold: float = 0.34
@export_range(0.01, 0.15, 0.005) var contact_acquire_sec: float = 0.03
@export_range(0.02, 0.25, 0.01) var lock_release_sec: float = 0.06
@export_range(0.03, 0.25, 0.01) var recovery_blend_sec: float = 0.09
@export_range(1.0, 14.0, 0.5) var step_clearance_px: float = 4.0
@export_range(0.90, 1.12, 0.02) var reach_tolerance: float = 1.03
@export_range(0.95, 1.18, 0.02) var release_reach_tolerance: float = 1.08
@export_range(2.0, 28.0, 1.0) var max_ground_snap_px: float = 14.0
@export var enable_foot_locking: bool = true
@export var enable_slope_alignment: bool = true

@export_group("Leg Geometry (Procedural Mode)")
@export_range(4.0, 48.0, 1.0) var upper_length: float = 11.0
@export_range(4.0, 48.0, 1.0) var lower_length: float = 12.0
@export var bend_direction: float = 1.0
@export var hip_offset: Vector2 = Vector2(0.0, -18.0)
@export_range(0.0, 12.0, 1.0) var hip_spread_x: float = 3.0
@export var foot_rest_offset_x: Vector2 = Vector2(-5.0, 5.0)

@export_group("Stepping & Physics Surface")
@export_range(2.0, 24.0, 1.0) var step_trigger_dist: float = 8.0
@export_range(2.0, 18.0, 1.0) var step_height_px: float = 5.0
@export_range(0.06, 0.5, 0.02) var step_duration: float = 0.14
@export_range(0.0, 0.4, 0.02) var stride_lead: float = 0.12
@export var fallback_floor_y: float = 200.0
@export var use_physics_raycast: bool = false
@export_flags_2d_physics var raycast_mask: int = 1
@export_range(12.0, 96.0, 4.0) var raycast_depth: float = 40.0
@export_range(0.2, 0.95, 0.05) var min_floor_normal_up: float = 0.55

@export_group("Pixel Skinning Integration")
@export var skeleton_path: NodePath = NodePath("")
@export var draw_standalone_legs: bool = true:
	set(v):
		draw_standalone_legs = v
		queue_redraw()

@export_group("Pixel Render")
@export var facing_left: bool = false:
	set(v):
		facing_left = v
		queue_redraw()
@export_range(1, 5, 1) var limb_thickness: int = 3
@export var limb_color: Color = Color("#7e96c7")
@export var limb_highlight: Color = Color("#d8e8ff")
@export var back_limb_tint: Color = Color("#4d5d82")
@export var outline_color: Color = Color("#121626")
@export var boot_color: Color = Color("#343c54")

var _ground_sampler: Callable = Callable()
var _normal_sampler: Callable = Callable()
var _platform_sampler: Callable = Callable()
var _exclude_rids: Array[RID] = []

# Состояние обеих стоп (0 = near, 1 = far)
var _contact_state: Array[int] = [ContactState.SWING, ContactState.SWING]
var _state_time: Array[float] = [0.0, 0.0]
var _stance_lock_burned: Array[bool] = [false, false]  # Запрещает повторный захват в той же опорной фазе!
var _release_reason: Array[String] = ["none", "none"]
var _pending_plant: Array[bool] = [false, false]
var _plant_emitted_in_stance: Array[bool] = [false, false]

var _foot_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _locked: Array[bool] = [false, false]
var _lock_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _lock_platform: Array[Node2D] = [null, null]
var _lock_platform_local: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _slope_deg: Array[float] = [0.0, 0.0]
var _foot_ik_w: Array[float] = [0.0, 0.0]
var _lock_strength: Array[float] = [0.0, 0.0]
var _foot_grounded: Array[bool] = [false, false]

# Честные разделённые метрики после решения IK (Часть VII.25 & IX.31)!
var _target_err_px: Array[float] = [0.0, 0.0]
var _ik_endpoint_err_px: Array[float] = [0.0, 0.0]
var _sole_contact_err_px: Array[float] = [0.0, 0.0]
var _visual_contact_err_px: Array[float] = [0.0, 0.0]
var _platform_drift_px: Array[float] = [0.0, 0.0]
var _solved_sole_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]

# Счётчики диагностики поведения (для регрессионных тестов!)
var diag_unexpected_releases: int = 0
var diag_mid_stance_relocks: int = 0
var diag_false_plants: int = 0
var diag_confirmed_plants: int = 0
var diag_last_platform_delta: Vector2 = Vector2.ZERO

# Процедурный режим
var _stepping: Array[bool] = [false, false]
var _step_t: Array[float] = [0.0, 0.0]
var _step_from: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _step_to: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _prev_global_x: float = 0.0
var _prev_facing_left: bool = false
var _initialized: bool = false
var _applying_preset: bool = false
var _preset_applied: bool = false
var _cached_skeleton: PFPixelSkeleton2D = null


func _ready() -> void:
	PFGrid.apply_nearest(self)
	_collect_self_rids()
	if preset_name != "custom" and not _preset_applied:
		_applying_preset = true
		_preset_applied = true
		PFIKPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	_prev_facing_left = facing_left
	snap_feet_to_ground()


func _collect_self_rids() -> void:
	_exclude_rids.clear()
	var n: Node = self
	while n != null:
		if n is CollisionObject2D:
			_exclude_rids.append((n as CollisionObject2D).get_rid())
		n = n.get_parent()


func add_exclude_collider(obj: CollisionObject2D) -> void:
	if obj != null and not _exclude_rids.has(obj.get_rid()):
		_exclude_rids.append(obj.get_rid())


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb
	snap_feet_to_ground()


func set_normal_sampler(cb: Callable) -> void:
	_normal_sampler = cb


func set_platform_sampler(cb: Callable) -> void:
	_platform_sampler = cb


func reset_diagnostic_counters() -> void:
	diag_unexpected_releases = 0
	diag_mid_stance_relocks = 0
	diag_false_plants = 0
	diag_confirmed_plants = 0


func reset_diagnostics() -> void:
	reset_diagnostic_counters()


func release_all_locks(reason: String = "manual") -> void:
	for i in 2:
		if _locked[i]:
			_locked[i] = false
			_lock_platform[i] = null
			_release_reason[i] = reason
			foot_released.emit(i)
		_contact_state[i] = ContactState.AIRBORNE if reason == "airborne" else (ContactState.DISABLED if reason in ["disabled", "full_sprite"] else ContactState.SWING)
		_state_time[i] = 0.0
		_stance_lock_burned[i] = false
		_pending_plant[i] = false
		_plant_emitted_in_stance[i] = false
		_foot_ik_w[i] = 0.0
		_lock_strength[i] = 0.0
		_foot_grounded[i] = false
		_slope_deg[i] = 0.0
		_target_err_px[i] = 0.0
		_ik_endpoint_err_px[i] = 0.0
		_sole_contact_err_px[i] = 0.0
		_visual_contact_err_px[i] = 0.0
		_platform_drift_px[i] = 0.0
	diag_last_platform_delta = Vector2.ZERO


func snap_feet_to_ground() -> void:
	if not is_inside_tree():
		return
	var gx: float = global_position.x
	_prev_global_x = gx
	release_all_locks("teleport")
	for i in 2:
		var rest_x: float = gx + (foot_rest_offset_x.x if i == 0 else foot_rest_offset_x.y)
		var hit: Dictionary = query_surface(rest_x, global_position.y)
		var gy: float = float(hit["y"]) if bool(hit["valid"]) else global_position.y
		_foot_world[i] = Vector2(rest_x, gy)
		_lock_world[i] = _foot_world[i]
		_solved_sole_world[i] = _foot_world[i]
		_step_from[i] = _foot_world[i]
		_step_to[i] = _foot_world[i]
		_stepping[i] = false
		_step_t[i] = 0.0
		_foot_grounded[i] = bool(hit["valid"])
		_slope_deg[i] = float(hit["slope_deg"])
		_contact_state[i] = ContactState.SWING
	_initialized = true
	queue_redraw()


func get_foot_world_positions() -> Array[Vector2]:
	return _solved_sole_world.duplicate()


func get_active_platform_delta() -> Vector2:
	return diag_last_platform_delta


func get_foot_diagnostics() -> Dictionary:
	return {
		"near_world": _solved_sole_world[0],
		"far_world": _solved_sole_world[1],
		"near_lock_world": _lock_world[0],
		"far_lock_world": _lock_world[1],
		"near_state": STATE_NAMES[clampi(_contact_state[0], 0, STATE_NAMES.size() - 1)],
		"far_state": STATE_NAMES[clampi(_contact_state[1], 0, STATE_NAMES.size() - 1)],
		"near_release_reason": _release_reason[0],
		"far_release_reason": _release_reason[1],
		"near_locked": _locked[0],
		"far_locked": _locked[1],
		"near_grounded": _foot_grounded[0],
		"far_grounded": _foot_grounded[1],
		"near_ik_w": _foot_ik_w[0],
		"far_ik_w": _foot_ik_w[1],
		"near_lock_strength": _lock_strength[0],
		"far_lock_strength": _lock_strength[1],
		"near_slope": _slope_deg[0],
		"far_slope": _slope_deg[1],
		# ЧЕСТНЫЕ разделённые ошибки (вычислены ПОСЛЕ IK по реальной решённой подошве!)
		"near_target_err_px": _target_err_px[0],
		"far_target_err_px": _target_err_px[1],
		"near_ik_endpoint_err_px": _ik_endpoint_err_px[0],
		"far_ik_endpoint_err_px": _ik_endpoint_err_px[1],
		"near_sole_err_px": _sole_contact_err_px[0],
		"far_sole_err_px": _sole_contact_err_px[1],
		"near_visual_err_px": _visual_contact_err_px[0],
		"far_visual_err_px": _visual_contact_err_px[1],
		"near_platform_drift_px": _platform_drift_px[0],
		"far_platform_drift_px": _platform_drift_px[1],
		# Совместимый псевдоним: теперь честно возвращает реальную ошибку подошвы, а не target-vs-lock!
		"near_drift_px": _sole_contact_err_px[0],
		"far_drift_px": _sole_contact_err_px[1],
		"unexpected_releases": diag_unexpected_releases,
		"mid_stance_relocks": diag_mid_stance_relocks,
		"false_plants": diag_false_plants,
		"confirmed_plants": diag_confirmed_plants,
	}


func get_recommended_body_offset_y() -> float:
	if not _initialized or not is_inside_tree():
		return 0.0
	var mid_y: float = (_solved_sole_world[0].y + _solved_sole_world[1].y) * 0.5
	return clampf(mid_y - global_position.y, -8.0, 8.0)


## Единый запрос поверхности (Часть II.11): корректная физическая маска, исключение своих коллайдеров,
## валидация нормали пола и поддержка движущихся/вращающихся платформ!
func query_surface(world_x: float, ref_y: float) -> Dictionary:
	if _ground_sampler.is_valid():
		var res: Variant = _ground_sampler.call(world_x)
		if res is Dictionary:
			var d: Dictionary = res as Dictionary
			var valid_b: bool = bool(d.get("valid", true))
			var gy_d: float = float(d.get("y", ref_y))
			if not valid_b or is_nan(gy_d) or is_inf(gy_d) or gy_d > 9000.0:
				return {"valid": false, "y": ref_y, "slope_deg": 0.0, "platform": null, "normal": Vector2.UP}
			var sl_d: float = float(d.get("slope_deg", 0.0))
			var n_d: Vector2 = d.get("normal", Vector2(sin(deg_to_rad(sl_d)), -cos(deg_to_rad(sl_d)))) as Vector2
			return {
				"valid": true,
				"y": gy_d,
				"slope_deg": clampf(sl_d, -38.0, 38.0),
				"platform": d.get("platform", null) as Node2D,
				"normal": n_d,
			}
		var gy: float = float(res)
		if is_nan(gy) or is_inf(gy) or gy > 9000.0:
			return {"valid": false, "y": ref_y, "slope_deg": 0.0, "platform": null, "normal": Vector2.UP}
		var slope: float = 0.0
		if enable_slope_alignment:
			if _normal_sampler.is_valid():
				slope = float(_normal_sampler.call(world_x))
			else:
				var y_l: float = float(_ground_sampler.call(world_x - 3.0))
				var y_r: float = float(_ground_sampler.call(world_x + 3.0))
				if not is_nan(y_l) and not is_nan(y_r) and y_l < 9000.0 and y_r < 9000.0 and absf(y_r - y_l) < 5.5:
					slope = clampf(rad_to_deg(atan2(y_r - y_l, 6.0)), -34.0, 34.0)
		var plat: Node2D = null
		if _platform_sampler.is_valid():
			plat = _platform_sampler.call(world_x) as Node2D
		return {"valid": true, "y": gy, "slope_deg": slope, "platform": plat, "normal": Vector2(sin(deg_to_rad(slope)), -cos(deg_to_rad(slope)))}

	if use_physics_raycast and is_inside_tree() and get_world_2d() != null and not Engine.is_editor_hint():
		var dss: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
		if dss != null:
			var q := PhysicsRayQueryParameters2D.create(
				Vector2(world_x, ref_y - 24.0),
				Vector2(world_x, ref_y + raycast_depth),
				raycast_mask
			)
			if not _exclude_rids.is_empty():
				q.exclude = _exclude_rids
			q.collide_with_areas = false
			q.collide_with_bodies = true
			var hit: Dictionary = dss.intersect_ray(q)
			if not hit.is_empty():
				var n: Vector2 = hit.get("normal", Vector2.UP) as Vector2
				# Отбраковываем вертикальные стены и потолки как опору!
				if -n.y >= min_floor_normal_up:
					var sl: float = clampf(rad_to_deg(atan2(n.x, -n.y)), -36.0, 36.0) if enable_slope_alignment else 0.0
					var col_node: Node2D = hit.get("collider", null) as Node2D
					return {"valid": true, "y": (hit["position"] as Vector2).y, "slope_deg": sl, "platform": col_node, "normal": n}
			return {"valid": false, "y": ref_y, "slope_deg": 0.0, "platform": null, "normal": Vector2.UP}

	if fallback_floor_y > 1.0:
		return {"valid": true, "y": fallback_floor_y, "slope_deg": 0.0, "platform": null, "normal": Vector2.UP}
	return {"valid": true, "y": ref_y, "slope_deg": 0.0, "platform": null, "normal": Vector2.UP}


func _is_ankle_reachable_with_pelvis(sk: PFPixelSkeleton2D, hip_w: Vector2, ankle_w: Vector2, max_r: float) -> bool:
	var dx: float = absf(ankle_w.x - hip_w.x)
	if dx > max_r:
		return false
	var drop_allow: float = sk.max_pelvis_drop_px if (sk != null and sk.pelvis_adaptation_enabled) else 0.0
	var lift_allow: float = sk.max_pelvis_lift_px if (sk != null and sk.pelvis_adaptation_enabled) else 0.0
	var closest_hip_y: float = clampf(ankle_w.y, hip_w.y - lift_allow, hip_w.y + drop_allow)
	var dy: float = ankle_w.y - closest_hip_y
	return (dx * dx + dy * dy) <= max_r * max_r


func _resolve_skeleton() -> PFPixelSkeleton2D:
	if _cached_skeleton != null and is_instance_valid(_cached_skeleton):
		return _cached_skeleton
	if skeleton_path != NodePath("") and has_node(skeleton_path):
		_cached_skeleton = get_node(skeleton_path) as PFPixelSkeleton2D
	return _cached_skeleton


## ЭТАП 10 КОНВЕЙЕРА: 7-состоятельная машина контактов без повторных захватов в середине опорной фазы!
func step_hybrid_contacts(
	sk: PFPixelSkeleton2D,
	pose: PFPixelPose,
	dt: float,
	character_on_floor: bool,
	ik_master_weight: float = 1.0,
	allow_ik_near: bool = true,
	allow_ik_far: bool = true
) -> void:
	if sk == null or pose == null:
		return
	if not _initialized:
		snap_feet_to_ground()

	if ik_master_weight <= 0.01:
		release_all_locks("disabled")
		sk.clear_foot_ik()
		return

	if not character_on_floor:
		release_all_locks("airborne")
		sk.clear_foot_ik()
		return

	# Смена направления взгляда: аккуратно снимаем замки без выкручивания ног!
	if facing_left != _prev_facing_left:
		_prev_facing_left = facing_left
		release_all_locks("direction_flip")

	var safe_reach: float = sk.get_safe_leg_reach()
	var acquire_reach: float = safe_reach * reach_tolerance
	var keep_reach: float = safe_reach * release_reach_tolerance
	var acq_rate: float = 1.0 / maxf(0.01, contact_acquire_sec)
	var rel_rate: float = 1.0 / maxf(0.02, lock_release_sec)
	var rec_rate: float = 1.0 / maxf(0.02, recovery_blend_sec)

	diag_last_platform_delta = Vector2.ZERO

	for i in 2:
		var is_near: bool = (i == 0)
		var foot_allowed: bool = allow_ik_near if is_near else allow_ik_far
		if not foot_allowed:
			if _locked[i]:
				_locked[i] = false
				_lock_platform[i] = null
				_release_reason[i] = "disabled"
				foot_released.emit(i)
			_contact_state[i] = ContactState.DISABLED
			_foot_ik_w[i] = 0.0
			_lock_strength[i] = 0.0
			sk.set_foot_contact(is_near, false, _foot_world[i], 0.0, 0.0, false, 0.0)
			continue

		_state_time[i] += dt
		var hip_w: Vector2 = sk.get_fk_joint_world("hip_n" if is_near else "hip_f")
		var fk_piv_w: Vector2 = sk.get_fk_joint_world("active_pivot_n" if is_near else "active_pivot_f")
		var piv_val: float = pose.foot_pivot_near if is_near else pose.foot_pivot_far

		var contact_c: float = pose.contact_near if is_near else pose.contact_far
		var pose_ik_w: float = (pose.foot_ik_weight_near if is_near else pose.foot_ik_weight_far) * clampf(ik_master_weight, 0.0, 1.0)
		var st: int = _contact_state[i]
		if st == ContactState.AIRBORNE or st == ContactState.DISABLED:
			st = ContactState.SWING
			_contact_state[i] = st
			_state_time[i] = 0.0

		# Гистерезис входа и выхода из опорной фазы клипа
		var in_stance_enter: bool = enable_foot_locking and contact_c >= contact_lock_threshold and pose_ik_w > 0.15
		var still_in_stance: bool = enable_foot_locking and contact_c >= contact_exit_threshold and pose_ik_w > 0.10

		# Как только клип вышел из опоры (< contact_exit_threshold), разрешаем новый захват в следующем шаге!
		if contact_c < contact_exit_threshold:
			_stance_lock_burned[i] = false
			_plant_emitted_in_stance[i] = false

		match st:
			ContactState.SWING:
				_locked[i] = false
				_lock_platform[i] = null
				_foot_grounded[i] = false
				_pending_plant[i] = false
				if in_stance_enter and not _stance_lock_burned[i]:
					# Попытка захвата новой опоры под FK-стопой
					var surf: Dictionary = query_surface(fk_piv_w.x, global_position.y)
					if bool(surf["valid"]):
						var cand_sole := Vector2(fk_piv_w.x, float(surf["y"]))
						var sl_deg: float = float(surf["slope_deg"])
						var sl_signed: float = -sl_deg if facing_left else sl_deg
						var cand_ankle_c: Vector2 = PFPixelSkeleton2D.compute_ankle_for_ground_pivot(
							sk.world_to_canvas(cand_sole), sl_signed + piv_val * 15.0, piv_val, sk.profile
						)
						var cand_ankle_w: Vector2 = sk.canvas_to_world(cand_ankle_c)
						if _is_ankle_reachable_with_pelvis(sk, hip_w, cand_ankle_w, acquire_reach) and absf(cand_sole.y - global_position.y) <= max_ground_snap_px:
							_lock_world[i] = cand_sole
							_lock_platform[i] = surf["platform"] as Node2D
							if _lock_platform[i] != null and is_instance_valid(_lock_platform[i]):
								_lock_platform_local[i] = _lock_platform[i].to_local(cand_sole)
							_slope_deg[i] = sl_deg
							_foot_world[i] = cand_sole
							_contact_state[i] = ContactState.CONTACT_ACQUIRE
							_state_time[i] = 0.0
							_locked[i] = true
							_foot_grounded[i] = true
							_lock_strength[i] = minf(1.0, maxf(_lock_strength[i], 0.45) + acq_rate * dt)
							_foot_ik_w[i] = maxf(pose_ik_w, _lock_strength[i])
							_pending_plant[i] = true
							_release_reason[i] = "none"
						else:
							_apply_swing_clearance(i, fk_piv_w, contact_c, pose_ik_w, ik_master_weight, rel_rate, dt)
					else:
						_apply_swing_clearance(i, fk_piv_w, contact_c, pose_ik_w, ik_master_weight, rel_rate, dt)
				else:
					_apply_swing_clearance(i, fk_piv_w, contact_c, pose_ik_w, ik_master_weight, rel_rate, dt)

			ContactState.CONTACT_ACQUIRE, ContactState.LOCKED:
				if not still_in_stance:
					# Плановый выход из опоры в конце контактного окна клипа!
					_locked[i] = false
					_lock_platform[i] = null
					_foot_grounded[i] = false
					_pending_plant[i] = false
					_contact_state[i] = ContactState.RELEASING
					_state_time[i] = 0.0
					_release_reason[i] = "swing_phase"
					foot_released.emit(i)
					_lock_strength[i] = move_toward(_lock_strength[i], 0.0, rel_rate * dt)
					_foot_ik_w[i] = move_toward(_foot_ik_w[i], pose_ik_w * contact_c, rel_rate * dt)
				else:
					# Обновляем привязку на движущейся/вращающейся платформе и проверяем её валидность!
					var plat: Node2D = _lock_platform[i]
					var plat_lost: bool = false
					var prev_lw: Vector2 = _lock_world[i]
					if plat != null:
						if is_instance_valid(plat):
							_lock_world[i] = plat.to_global(_lock_platform_local[i])
							diag_last_platform_delta = _lock_world[i] - prev_lw
						else:
							_lock_platform[i] = null
							plat_lost = true

					var lock_surf: Dictionary = query_surface(_lock_world[i].x, global_position.y)
					var surf_valid: bool = bool(lock_surf["valid"]) and not plat_lost
					if surf_valid and plat != null:
						# Проверяем, что точка всё ещё принадлежит этой платформе (не съехала за край!)
						var surf_plat: Node2D = lock_surf["platform"] as Node2D
						if surf_plat != plat or absf(float(lock_surf["y"]) - _lock_world[i].y) > 8.0:
							surf_valid = false
					var sl_cur: float = float(lock_surf["slope_deg"]) if surf_valid else _slope_deg[i]
					if plat != null and is_instance_valid(plat) and absf(sl_cur) < 0.01:
						sl_cur = clampf(rad_to_deg(plat.global_rotation), -36.0, 36.0)
					var sl_signed_l: float = -sl_cur if facing_left else sl_cur
					var lock_ankle_c: Vector2 = PFPixelSkeleton2D.compute_ankle_for_ground_pivot(
						sk.world_to_canvas(_lock_world[i]), sl_signed_l + piv_val * 15.0, piv_val, sk.profile
					)
					var lock_ankle_w: Vector2 = sk.canvas_to_world(lock_ankle_c)
					var reach_ok: bool = _is_ankle_reachable_with_pelvis(sk, hip_w, lock_ankle_w, keep_reach) and absf(_lock_world[i].y - global_position.y) <= max_ground_snap_px
					var pelvis_conflict_drop: bool = sk.diag_pelvis_conflict and sk.diag_pelvis_priority_foot != i

					if surf_valid and reach_ok and not pelvis_conflict_drop:
						_slope_deg[i] = sl_cur
						_foot_world[i] = _lock_world[i]
						_foot_grounded[i] = true
						_locked[i] = true
						if st == ContactState.CONTACT_ACQUIRE:
							_lock_strength[i] = move_toward(_lock_strength[i], 1.0, acq_rate * dt)
							if _lock_strength[i] >= 0.99 or _state_time[i] >= contact_acquire_sec:
								_lock_strength[i] = 1.0
								_contact_state[i] = ContactState.LOCKED
								_state_time[i] = 0.0
						else:
							_lock_strength[i] = 1.0
						_foot_ik_w[i] = 1.0
					else:
						# Управляемое освобождение в RECOVERY: ЗАПРЕЩАЕМ повторный захват до нового SWING!
						_locked[i] = false
						_lock_platform[i] = null
						_foot_grounded[i] = false
						_pending_plant[i] = false
						_stance_lock_burned[i] = true
						_contact_state[i] = ContactState.RECOVERY
						_state_time[i] = 0.0
						_release_reason[i] = "pelvis_conflict" if pelvis_conflict_drop else ("platform_lost" if plat_lost else ("surface_lost" if not surf_valid else "reach_exceeded"))
						diag_unexpected_releases += 1
						foot_released.emit(i)
						_lock_strength[i] = move_toward(_lock_strength[i], 0.0, rec_rate * dt)
						_foot_ik_w[i] = move_toward(_foot_ik_w[i], 0.0, rec_rate * dt)

			ContactState.RELEASING:
				_locked[i] = false
				_foot_grounded[i] = false
				_lock_strength[i] = move_toward(_lock_strength[i], 0.0, rel_rate * dt)
				_apply_swing_clearance(i, fk_piv_w, contact_c, pose_ik_w, ik_master_weight, rel_rate, dt)
				if _lock_strength[i] <= 0.02 or _state_time[i] >= lock_release_sec:
					_contact_state[i] = ContactState.SWING
					_state_time[i] = 0.0

			ContactState.RECOVERY:
				# Восстановление после потерянной опоры: плавно возвращаемся к FK, НЕ перезахватываем до SWING!
				_locked[i] = false
				_foot_grounded[i] = false
				_lock_strength[i] = move_toward(_lock_strength[i], 0.0, rec_rate * dt)
				_foot_ik_w[i] = move_toward(_foot_ik_w[i], 0.0, rec_rate * dt)
				_foot_world[i] = _foot_world[i].lerp(fk_piv_w, clampf(dt * 18.0, 0.0, 1.0))
				_slope_deg[i] = move_toward(_slope_deg[i], 0.0, 180.0 * dt)
				if contact_c < contact_exit_threshold and _foot_ik_w[i] <= 0.05:
					_contact_state[i] = ContactState.SWING
					_state_time[i] = 0.0

		sk.set_foot_contact(
			is_near,
			_foot_ik_w[i] > 0.01 or _lock_strength[i] > 0.01,
			_foot_world[i],
			_foot_ik_w[i],
			_slope_deg[i],
			_locked[i],
			_lock_strength[i],
			piv_val
		)


func _apply_swing_clearance(i: int, fk_piv_w: Vector2, contact_c: float, pose_ik_w: float, ik_master_weight: float, rel_rate: float, dt: float) -> void:
	var swing_surf: Dictionary = query_surface(fk_piv_w.x, global_position.y)
	var clearance_w: float = 0.0
	var swing_target: Vector2 = fk_piv_w
	if bool(swing_surf["valid"]):
		var ground_y: float = float(swing_surf["y"])
		if fk_piv_w.y > ground_y - 1.5:
			swing_target = Vector2(fk_piv_w.x, ground_y - step_clearance_px * (1.0 - contact_c))
			clearance_w = clampf(0.75 * ik_master_weight, 0.0, 1.0)
	var target_w: float = maxf(clearance_w, pose_ik_w * contact_c)
	_lock_strength[i] = move_toward(_lock_strength[i], 0.0, rel_rate * dt)
	_foot_ik_w[i] = move_toward(_foot_ik_w[i], target_w, rel_rate * dt)
	_foot_world[i] = _foot_world[i].lerp(swing_target, clampf(dt * 24.0, 0.0, 1.0))
	_slope_deg[i] = move_toward(_slope_deg[i], 0.0, 180.0 * dt)


## ПОСТ-IK ПОДТВЕРЖДЕНИЕ КОНТАКТОВ (Часть II.6 & VII.25):
## Вызывается строго ПОСЛЕ sk.solve_pelvis_and_ik_pass()!
## Измеряет фактическое положение решённой стопы, проверяет реальные ошибки и подтверждает foot_planted!
func confirm_post_ik_contacts(sk: PFPixelSkeleton2D) -> Array[Dictionary]:
	var confirmed_events: Array[Dictionary] = []
	if sk == null or sk.joints.is_empty():
		return confirmed_events

	for i in 2:
		var is_near: bool = (i == 0)
		var solved_piv_c: Vector2 = sk.get_joint_canvas("active_pivot_n" if is_near else "active_pivot_f")
		var solved_piv_w: Vector2 = sk.canvas_to_world(solved_piv_c)
		_solved_sole_world[i] = solved_piv_w

		_ik_endpoint_err_px[i] = sk.diag_near_error_px if is_near else sk.diag_far_error_px
		_sole_contact_err_px[i] = sk.diag_near_sole_error_px if is_near else sk.diag_far_sole_error_px
		_visual_contact_err_px[i] = sk.diag_near_visual_error_px if is_near else sk.diag_far_visual_error_px
		_target_err_px[i] = _foot_world[i].distance_to(_lock_world[i]) if _locked[i] else 0.0

		if _locked[i] and _lock_platform[i] != null and is_instance_valid(_lock_platform[i]):
			var expected_w: Vector2 = _lock_platform[i].to_global(_lock_platform_local[i])
			_platform_drift_px[i] = solved_piv_w.distance_to(expected_w)
		else:
			_platform_drift_px[i] = 0.0

		var clamped_i: bool = sk.diag_near_clamped if is_near else sk.diag_far_clamped
		if _pending_plant[i]:
			_pending_plant[i] = false
			# Подтверждаем постановку ноги ТОЛЬКО если фактический IK действительно достиг поверхности!
			if _locked[i] and not clamped_i and _sole_contact_err_px[i] <= 1.5 and not _plant_emitted_in_stance[i]:
				_plant_emitted_in_stance[i] = true
				diag_confirmed_plants += 1
				foot_planted.emit(i, solved_piv_w)
				confirmed_events.append({"foot": i, "world_pos": solved_piv_w})
			else:
				diag_false_plants += 1
	return confirmed_events


func _step_procedural(dt: float) -> void:
	var gx: float = global_position.x
	var vx: float = (gx - _prev_global_x) / maxf(0.001, dt)
	_prev_global_x = gx

	for i in 2:
		if _stepping[i]:
			_step_t[i] = minf(1.0, _step_t[i] + dt / maxf(0.04, step_duration))
			var t: float = _step_t[i]
			var ease_t: float = t * t * (3.0 - 2.0 * t)
			var arc: float = sin(pow(t, 0.82) * PI) * step_height_px
			_foot_world[i] = _step_from[i].lerp(_step_to[i], ease_t) - Vector2(0.0, arc)
			_contact_state[i] = ContactState.SWING
			_locked[i] = false
			if t >= 1.0:
				_stepping[i] = false
				_foot_world[i] = _step_to[i]
				_lock_world[i] = _step_to[i]
				_foot_grounded[i] = true
				_locked[i] = true
				_contact_state[i] = ContactState.LOCKED
				_pending_plant[i] = true

	for i in 2:
		if _stepping[i] or _stepping[1 - i]:
			continue
		var ideal_x: float = gx + (foot_rest_offset_x.x if i == 0 else foot_rest_offset_x.y)
		if absf(vx) > 8.0:
			ideal_x += clampf(vx * stride_lead, -10.0, 10.0)
		var hit: Dictionary = query_surface(ideal_x, global_position.y)
		if not bool(hit["valid"]):
			continue
		var ideal_y: float = float(hit["y"])
		var dx: float = absf(_foot_world[i].x - ideal_x)
		var dy: float = absf(_foot_world[i].y - ideal_y)
		if dx >= step_trigger_dist or dy >= step_trigger_dist * 0.75:
			_stepping[i] = true
			_step_t[i] = 0.0
			_step_from[i] = _foot_world[i]
			_step_to[i] = Vector2(ideal_x, ideal_y)
			_slope_deg[i] = float(hit["slope_deg"])
			_foot_grounded[i] = false
			_locked[i] = false
			_contact_state[i] = ContactState.SWING

	var sk: PFPixelSkeleton2D = _resolve_skeleton()
	if sk != null:
		for i in 2:
			sk.set_foot_contact(i == 0, true, _foot_world[i], 1.0, _slope_deg[i], _locked[i], 1.0 if _locked[i] else 0.85)


func _process(delta: float) -> void:
	if manual_pipeline_mode:
		return
	if not _initialized:
		snap_feet_to_ground()
		return
	var dt: float = minf(delta, 0.05)
	var sk: PFPixelSkeleton2D = _resolve_skeleton()
	if mode == StepperMode.HYBRID_CONTACT_LOCK and sk != null:
		step_hybrid_contacts(sk, sk.current_pose, dt, true, 1.0)
	else:
		_step_procedural(dt)
	if draw_standalone_legs and sk == null:
		queue_redraw()


func _draw() -> void:
	if not draw_standalone_legs:
		return
	if _resolve_skeleton() != null:
		return
	var dir_sign: float = -1.0 if facing_left else 1.0
	var b_dir: float = bend_direction * dir_sign
	for i in 2:
		var hip_local := hip_offset + Vector2((-hip_spread_x if i == 0 else hip_spread_x) * dir_sign, 0.0)
		var foot_local: Vector2 = to_local(_foot_world[i])
		var sol: Dictionary = PFIKSolver2D.solve_two_bone(hip_local, foot_local, upper_length, lower_length, b_dir)
		var hip_p: Vector2 = PFGrid.snap_vec2(hip_local)
		var knee_p: Vector2 = PFGrid.snap_vec2(sol["joint"] as Vector2)
		var foot_p: Vector2 = PFGrid.snap_vec2(sol["end"] as Vector2)

		var col: Color = back_limb_tint if i == 0 else limb_color
		var hl: Color = Color(0, 0, 0, 0) if i == 0 else limb_highlight
		PFDrawUtil.draw_pixel_outlined_limb(self, hip_p, knee_p, col, outline_color, limb_thickness, hl)
		PFDrawUtil.draw_pixel_outlined_limb(self, knee_p, foot_p, col, outline_color, maxi(2, limb_thickness - 1), hl)
		var toe_dx: float = 2.0 * dir_sign
		PFDrawUtil.draw_pixel_line(self, foot_p, foot_p + Vector2(toe_dx, 0.0), outline_color, 3)
		PFDrawUtil.draw_pixel_line(self, foot_p, foot_p + Vector2(toe_dx, 0.0), boot_color, 1)
