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
@export_range(0.04, 0.4, 0.01) var recovery_min_sec: float = 0.09
@export_range(0.02, 0.25, 0.01) var recovery_stable_sec: float = 0.04
@export_range(0.05, 0.5, 0.02) var recovery_reacquire_cooldown_sec: float = 0.14
@export_range(0.04, 0.3, 0.01) var plant_confirm_timeout_sec: float = 0.12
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
var _stance_lock_burned: Array[bool] = [false, false]  # Запрещает повторный захват в той же опорной фазе локомоции!
var _release_reason: Array[String] = ["none", "none"]
var _pending_plant: Array[bool] = [false, false]
var _pending_plant_timer: Array[float] = [0.0, 0.0]
var _plant_emitted_in_stance: Array[bool] = [false, false]

# Контролируемое восстановление опоры в статических позах (Idle / Crouch / Stop / Landing)
var _recovery_stable_time: Array[float] = [0.0, 0.0]
var _recovery_cooldown: Array[float] = [0.0, 0.0]
var _recovery_last_surf_y: Array[float] = [0.0, 0.0]
var _recovery_has_surf: Array[bool] = [false, false]
var _last_recovery_duration_sec: Array[float] = [0.0, 0.0]

var _foot_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _locked: Array[bool] = [false, false]
var _lock_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _lock_heel_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _lock_toe_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _lock_platform: Array[Node2D] = [null, null]
var _lock_platform_local: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _lock_heel_plat_local: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _lock_toe_plat_local: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _lock_piv_val: Array[float] = [0.0, 0.0]
var _foot_platform_delta: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _platform_sampled_this_frame: bool = false
var _root_platform: Node2D = null
var _root_platform_local: Vector2 = Vector2.ZERO
var _prev_root_world: Vector2 = Vector2.ZERO
var _has_prev_root_world: bool = false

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

# Счётчики диагностики поведения (разделены по Части I.3–I.6 & VIII.40!)
var diag_unexpected_releases: int = 0
var diag_mid_stance_relocks: int = 0
var diag_false_plants: int = 0
var diag_confirmed_plants: int = 0
var diag_contacts_initiated: int = 0
var diag_cancelled_contacts: int = 0
var diag_acquire_timeouts: int = 0
var diag_duplicate_plants: int = 0
var diag_static_recoveries: int = 0
var diag_priority_support_foot: int = -1
var diag_mixed_surfaces: bool = false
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
	if preset_name != "custom" and not _preset_applied and owner == null and scene_file_path == "":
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
	diag_contacts_initiated = 0
	diag_cancelled_contacts = 0
	diag_acquire_timeouts = 0
	diag_duplicate_plants = 0
	diag_static_recoveries = 0


func reset_diagnostics() -> void:
	reset_diagnostic_counters()


func _cancel_pending_plant(i: int) -> void:
	if _pending_plant[i]:
		_pending_plant[i] = false
		_pending_plant_timer[i] = 0.0
		diag_cancelled_contacts += 1


func release_all_locks(reason: String = "manual") -> void:
	for i in 2:
		if _pending_plant[i]:
			_cancel_pending_plant(i)
		if _locked[i]:
			_locked[i] = false
			_lock_platform[i] = null
			_release_reason[i] = reason
			foot_released.emit(i)
		_contact_state[i] = ContactState.AIRBORNE if reason == "airborne" else (ContactState.DISABLED if reason in ["disabled", "full_sprite"] else ContactState.SWING)
		_state_time[i] = 0.0
		_stance_lock_burned[i] = false
		_pending_plant[i] = false
		_pending_plant_timer[i] = 0.0
		_plant_emitted_in_stance[i] = false
		_recovery_stable_time[i] = 0.0
		_recovery_cooldown[i] = 0.0
		_recovery_has_surf[i] = false
		_foot_ik_w[i] = 0.0
		_lock_strength[i] = 0.0
		_foot_grounded[i] = false
		_slope_deg[i] = 0.0
		_target_err_px[i] = 0.0
		_ik_endpoint_err_px[i] = 0.0
		_sole_contact_err_px[i] = 0.0
		_visual_contact_err_px[i] = 0.0
		_platform_drift_px[i] = 0.0
		_foot_platform_delta[i] = Vector2.ZERO
	diag_last_platform_delta = Vector2.ZERO
	diag_priority_support_foot = -1
	diag_mixed_surfaces = false
	_platform_sampled_this_frame = false
	if reason in ["teleport", "airborne", "manual"]:
		_root_platform = null
		_has_prev_root_world = false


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
		_lock_heel_world[i] = _foot_world[i]
		_lock_toe_world[i] = _foot_world[i]
		_solved_sole_world[i] = _foot_world[i]
		_step_from[i] = _foot_world[i]
		_step_to[i] = _foot_world[i]
		_stepping[i] = false
		_step_t[i] = 0.0
		_foot_grounded[i] = bool(hit["valid"])
		_slope_deg[i] = float(hit["slope_deg"])
		_contact_state[i] = ContactState.SWING
	_root_platform = null
	_prev_root_world = global_position
	_has_prev_root_world = true
	_prev_facing_left = facing_left
	_initialized = true
	queue_redraw()


func get_foot_world_positions() -> Array[Vector2]:
	return _solved_sole_world.duplicate()


func get_active_platform_delta() -> Vector2:
	return diag_last_platform_delta


## ЭТАП 1 КОНВЕЙЕРА (Часть I.6): вычисляет АКТУАЛЬНОЕ перемещение/вращение опорной платформы ДО расчёта фазы!
## Поддерживает 1/2 ноги на одной или разных платформах (приоритетная опора без перезаписи) и FULL_SPRITE root-опору!
func sample_active_platform_motion(on_floor: bool = true) -> Vector2:
	_platform_sampled_this_frame = true
	_foot_platform_delta[0] = Vector2.ZERO
	_foot_platform_delta[1] = Vector2.ZERO
	diag_last_platform_delta = Vector2.ZERO
	diag_priority_support_foot = -1
	diag_mixed_surfaces = false

	if not is_inside_tree() or not on_floor:
		_root_platform = null
		_has_prev_root_world = false
		return Vector2.ZERO

	var plat_valid: Array[bool] = [false, false]
	var plat_nodes: Array[Node2D] = [null, null]
	for i in 2:
		if _locked[i] and _lock_platform[i] != null:
			var pl: Node2D = _lock_platform[i]
			if is_instance_valid(pl):
				var prev_anchor: Vector2 = _lock_world[i]
				var new_heel: Vector2 = pl.to_global(_lock_heel_plat_local[i])
				var new_toe: Vector2 = pl.to_global(_lock_toe_plat_local[i])
				var roll_u: float = clampf((PFPixelSkeleton2D.compute_heel_toe_roll(_lock_piv_val[i]).x + 1.0) * 0.5, 0.0, 1.0)
				var new_anchor: Vector2 = new_heel.lerp(new_toe, roll_u)
				_lock_heel_world[i] = new_heel
				_lock_toe_world[i] = new_toe
				_lock_world[i] = new_anchor
				_foot_platform_delta[i] = new_anchor - prev_anchor
				plat_valid[i] = true
				plat_nodes[i] = pl
			else:
				_lock_platform[i] = null

	# Выбираем приоритетную опору (без перезаписи второй ногой!)
	if plat_valid[0] and plat_valid[1]:
		if plat_nodes[0] == plat_nodes[1]:
			diag_last_platform_delta = (_foot_platform_delta[0] + _foot_platform_delta[1]) * 0.5
			diag_priority_support_foot = 0 if _lock_strength[0] >= _lock_strength[1] else 1
		else:
			diag_mixed_surfaces = true
			var sk_p: PFPixelSkeleton2D = _resolve_skeleton()
			var prio: int = 0
			if sk_p != null and sk_p.diag_pelvis_priority_foot in [0, 1]:
				prio = sk_p.diag_pelvis_priority_foot
			elif _lock_strength[1] > _lock_strength[0] + 0.05:
				prio = 1
			diag_priority_support_foot = prio
			diag_last_platform_delta = _foot_platform_delta[prio]
	elif plat_valid[0]:
		diag_priority_support_foot = 0
		if _locked[1] and _lock_platform[1] == null:
			diag_mixed_surfaces = true
		diag_last_platform_delta = _foot_platform_delta[0]
	elif plat_valid[1]:
		diag_priority_support_foot = 1
		if _locked[0] and _lock_platform[0] == null:
			diag_mixed_surfaces = true
		diag_last_platform_delta = _foot_platform_delta[1]
	else:
		# Fallback для FULL_SPRITE / момента до захвата замка: отслеживаем платформу прямо под корнем персонажа!
		var root_surf: Dictionary = query_surface(global_position.x, global_position.y)
		var rp: Node2D = root_surf.get("platform", null) as Node2D if bool(root_surf["valid"]) else null
		if rp != null and is_instance_valid(rp):
			if _root_platform == rp and _has_prev_root_world:
				var carried_root: Vector2 = rp.to_global(_root_platform_local)
				diag_last_platform_delta = carried_root - _prev_root_world
			_root_platform = rp
			_root_platform_local = rp.to_local(global_position)
			_prev_root_world = global_position
			_has_prev_root_world = true
		else:
			_root_platform = null
			_prev_root_world = global_position
			_has_prev_root_world = true
		return diag_last_platform_delta

	# Обновляем root-трекер согласованно с активной опорой
	var cur_p: Node2D = plat_nodes[diag_priority_support_foot] if diag_priority_support_foot in [0, 1] else null
	if cur_p != null and is_instance_valid(cur_p):
		_root_platform = cur_p
		_root_platform_local = cur_p.to_local(global_position)
		_prev_root_world = global_position
		_has_prev_root_world = true
	return diag_last_platform_delta


func get_foot_diagnostics() -> Dictionary:
	var pend_cnt: int = (1 if _pending_plant[0] else 0) + (1 if _pending_plant[1] else 0)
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
		"pending_contacts": pend_cnt,
		"contacts_initiated": diag_contacts_initiated,
		"cancelled_contacts": diag_cancelled_contacts,
		"acquire_timeouts": diag_acquire_timeouts,
		"duplicate_plants": diag_duplicate_plants,
		"static_recoveries": diag_static_recoveries,
		"last_recovery_sec": maxf(_last_recovery_duration_sec[0], _last_recovery_duration_sec[1]),
		"priority_support_foot": diag_priority_support_foot,
		"mixed_surfaces": diag_mixed_surfaces,
		"platform_delta": diag_last_platform_delta,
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


func _begin_foot_acquire(
	i: int,
	sk: PFPixelSkeleton2D,
	cand_sole: Vector2,
	sl_deg: float,
	plat: Node2D,
	piv_val: float,
	pose_ik_w: float,
	acq_rate: float,
	dt: float,
	init_strength: float = 0.0
) -> void:
	_cancel_pending_plant(i)
	var roll0: Vector2 = PFPixelSkeleton2D.compute_heel_toe_roll(piv_val)
	var u0: float = clampf((roll0.x + 1.0) * 0.5, 0.0, 1.0)
	var sole_len: float = sk.profile.foot_heel_back_px + sk.profile.foot_toe_front_px
	var dir_s: float = -1.0 if facing_left else 1.0
	var rad0: float = deg_to_rad(sl_deg)
	var t_fwd0 := Vector2(cos(rad0) * dir_s, sin(rad0) * dir_s)

	_lock_heel_world[i] = cand_sole - t_fwd0 * (u0 * sole_len)
	_lock_toe_world[i] = _lock_heel_world[i] + t_fwd0 * sole_len
	_lock_world[i] = cand_sole
	_lock_piv_val[i] = piv_val
	_lock_platform[i] = plat
	if plat != null and is_instance_valid(plat):
		_lock_platform_local[i] = plat.to_local(cand_sole)
		_lock_heel_plat_local[i] = plat.to_local(_lock_heel_world[i])
		_lock_toe_plat_local[i] = plat.to_local(_lock_toe_world[i])
	_slope_deg[i] = sl_deg
	_foot_world[i] = cand_sole
	_contact_state[i] = ContactState.CONTACT_ACQUIRE
	_state_time[i] = 0.0
	_locked[i] = true
	_foot_grounded[i] = true
	_lock_strength[i] = minf(1.0, maxf(_lock_strength[i], init_strength) + acq_rate * dt)
	_foot_ik_w[i] = _lock_strength[i] * clampf(pose_ik_w, 0.25, 1.0)
	_pending_plant[i] = true
	_pending_plant_timer[i] = 0.0
	diag_contacts_initiated += 1
	_release_reason[i] = "none"


## ЭТАП 10 КОНВЕЙЕРА: 7-состоятельная машина контактов с непрерывным Heel/Toe Pivot,
## контролируемым статическим восстановлением опоры и строгим запретом перезахвата в ходьбе/беге!
func step_hybrid_contacts(
	sk: PFPixelSkeleton2D,
	pose: PFPixelPose,
	dt: float,
	character_on_floor: bool,
	ik_master_weight: float = 1.0,
	allow_ik_near: bool = true,
	allow_ik_far: bool = true,
	is_static_stance: bool = false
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

	# Если контроллер ещё не опросил платформу в Этапе 1 (автономный вызов), делаем это сейчас
	if not _platform_sampled_this_frame:
		sample_active_platform_motion(character_on_floor)
	_platform_sampled_this_frame = false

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

	for i in 2:
		var is_near: bool = (i == 0)
		var foot_allowed: bool = allow_ik_near if is_near else allow_ik_far
		_recovery_cooldown[i] = maxf(0.0, _recovery_cooldown[i] - dt)
		if not foot_allowed:
			_cancel_pending_plant(i)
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
		var roll_cur: Vector2 = PFPixelSkeleton2D.compute_heel_toe_roll(piv_val)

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
				_cancel_pending_plant(i)
				if in_stance_enter and not _stance_lock_burned[i]:
					# Попытка захвата новой опоры под FK-стопой
					var surf: Dictionary = query_surface(fk_piv_w.x, global_position.y)
					if bool(surf["valid"]):
						var cand_sole := Vector2(fk_piv_w.x, float(surf["y"]))
						var sl_deg: float = float(surf["slope_deg"])
						var sl_signed: float = -sl_deg if facing_left else sl_deg
						var cand_ankle_c: Vector2 = PFPixelSkeleton2D.compute_ankle_for_ground_pivot(
							sk.world_to_canvas(cand_sole), sl_signed + roll_cur.y, roll_cur.x, sk.profile
						)
						var cand_ankle_w: Vector2 = sk.canvas_to_world(cand_ankle_c)
						if _is_ankle_reachable_with_pelvis(sk, hip_w, cand_ankle_w, acquire_reach) and absf(cand_sole.y - global_position.y) <= max_ground_snap_px:
							_begin_foot_acquire(i, sk, cand_sole, sl_deg, surf["platform"] as Node2D, piv_val, pose_ik_w, acq_rate, dt, 0.0)
						else:
							_apply_swing_clearance(i, fk_piv_w, contact_c, pose_ik_w, ik_master_weight, rel_rate, dt)
					else:
						_apply_swing_clearance(i, fk_piv_w, contact_c, pose_ik_w, ik_master_weight, rel_rate, dt)
				else:
					_apply_swing_clearance(i, fk_piv_w, contact_c, pose_ik_w, ik_master_weight, rel_rate, dt)

			ContactState.CONTACT_ACQUIRE, ContactState.LOCKED:
				if not still_in_stance:
					# Плановый выход из опоры в конце контактного окна клипа!
					_cancel_pending_plant(i)
					_locked[i] = false
					_lock_platform[i] = null
					_foot_grounded[i] = false
					_contact_state[i] = ContactState.RELEASING
					_state_time[i] = 0.0
					_release_reason[i] = "swing_phase"
					foot_released.emit(i)
					_lock_strength[i] = move_toward(_lock_strength[i], 0.0, rel_rate * dt)
					_foot_ik_w[i] = move_toward(_foot_ik_w[i], pose_ik_w * contact_c, rel_rate * dt)
				else:
					# Непрерывный перекат Heel -> Flat -> Toe вдоль фактически зафиксированной подошвы (Часть I.5)!
					var plat: Node2D = _lock_platform[i]
					var plat_lost: bool = false
					if plat != null and not is_instance_valid(plat):
						_lock_platform[i] = null
						plat = null
						plat_lost = true

					_lock_piv_val[i] = piv_val
					var roll_u: float = clampf((roll_cur.x + 1.0) * 0.5, 0.0, 1.0)
					_lock_world[i] = _lock_heel_world[i].lerp(_lock_toe_world[i], roll_u)

					var lock_surf: Dictionary = query_surface(_lock_world[i].x, global_position.y)
					var surf_valid: bool = bool(lock_surf["valid"]) and not plat_lost
					if surf_valid:
						var surf_y: float = float(lock_surf["y"])
						if plat != null:
							var surf_plat: Node2D = lock_surf["platform"] as Node2D
							if surf_plat != plat or absf(surf_y - _lock_world[i].y) > 8.0:
								surf_valid = false
						else:
							# На статической поверхности резкий уход пола (исчезновение/сдвиг высоты > 5 px) освобождает опору!
							if absf(surf_y - _lock_world[i].y) > 5.0:
								surf_valid = false
					var sl_cur: float = float(lock_surf["slope_deg"]) if surf_valid else _slope_deg[i]
					if plat != null and is_instance_valid(plat) and absf(sl_cur) < 0.01:
						var plat_seg: Vector2 = (_lock_toe_world[i] - _lock_heel_world[i]) * (-1.0 if facing_left else 1.0)
						if plat_seg.length_squared() > 0.01:
							sl_cur = clampf(rad_to_deg(atan2(plat_seg.y, maxf(0.1, absf(plat_seg.x)))), -36.0, 36.0)
						else:
							sl_cur = clampf(rad_to_deg(plat.global_rotation), -36.0, 36.0)
					var sl_signed_l: float = -sl_cur if facing_left else sl_cur
					var lock_ankle_c: Vector2 = PFPixelSkeleton2D.compute_ankle_for_ground_pivot(
						sk.world_to_canvas(_lock_world[i]), sl_signed_l + roll_cur.y, roll_cur.x, sk.profile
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
							_foot_ik_w[i] = _lock_strength[i]
						else:
							_lock_strength[i] = 1.0
							_foot_ik_w[i] = 1.0
					else:
						# Управляемое освобождение в RECOVERY: ЗАПРЕЩАЕМ неконтролируемый перезахват в ходьбе/беге!
						_cancel_pending_plant(i)
						_locked[i] = false
						_lock_platform[i] = null
						_foot_grounded[i] = false
						_stance_lock_burned[i] = true
						_contact_state[i] = ContactState.RECOVERY
						_state_time[i] = 0.0
						_recovery_stable_time[i] = 0.0
						_recovery_has_surf[i] = false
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
				# Восстановление после потерянной опоры: плавно возвращаемся к FK.
				# В циклической локомоции (walk/run) выход ТОЛЬКО через фазу SWING (запрет mid-stance relock!).
				# В статических позах (Idle/Crouch/Stop/Landing) — контролируемое восстановление при устойчивой опоре!
				_locked[i] = false
				_foot_grounded[i] = false
				_lock_strength[i] = move_toward(_lock_strength[i], 0.0, rec_rate * dt)
				_foot_ik_w[i] = move_toward(_foot_ik_w[i], 0.0, rec_rate * dt)
				_foot_world[i] = _foot_world[i].lerp(fk_piv_w, clampf(dt * 18.0, 0.0, 1.0))
				_slope_deg[i] = move_toward(_slope_deg[i], 0.0, 180.0 * dt)
				if contact_c < contact_exit_threshold and _foot_ik_w[i] <= 0.05:
					_contact_state[i] = ContactState.SWING
					_state_time[i] = 0.0
					_recovery_stable_time[i] = 0.0
					_recovery_has_surf[i] = false
				elif is_static_stance and enable_foot_locking and in_stance_enter and _state_time[i] >= recovery_min_sec and _recovery_cooldown[i] <= 0.0:
					var rec_surf: Dictionary = query_surface(fk_piv_w.x, global_position.y)
					if bool(rec_surf["valid"]):
						var rec_y: float = float(rec_surf["y"])
						var rec_sole := Vector2(fk_piv_w.x, rec_y)
						var rec_sl: float = float(rec_surf["slope_deg"])
						var rec_sl_s: float = -rec_sl if facing_left else rec_sl
						var rec_ankle_c: Vector2 = PFPixelSkeleton2D.compute_ankle_for_ground_pivot(
							sk.world_to_canvas(rec_sole), rec_sl_s + roll_cur.y, roll_cur.x, sk.profile
						)
						var rec_ankle_w: Vector2 = sk.canvas_to_world(rec_ankle_c)
						# Гистерезис достижимости: для повторного захвата требуем более строгое 0.96 * acquire_reach!
						var rec_reach_ok: bool = _is_ankle_reachable_with_pelvis(sk, hip_w, rec_ankle_w, acquire_reach * 0.96) and absf(rec_y - global_position.y) <= max_ground_snap_px
						if rec_reach_ok:
							if _recovery_has_surf[i] and absf(rec_y - _recovery_last_surf_y[i]) <= 1.8:
								_recovery_stable_time[i] += dt
							else:
								_recovery_stable_time[i] = 0.0
							_recovery_last_surf_y[i] = rec_y
							_recovery_has_surf[i] = true
							if _recovery_stable_time[i] >= recovery_stable_sec:
								_last_recovery_duration_sec[i] = _state_time[i]
								_stance_lock_burned[i] = false
								_plant_emitted_in_stance[i] = false
								_recovery_cooldown[i] = recovery_reacquire_cooldown_sec
								_recovery_stable_time[i] = 0.0
								_recovery_has_surf[i] = false
								diag_static_recoveries += 1
								_begin_foot_acquire(i, sk, rec_sole, rec_sl, rec_surf["platform"] as Node2D, piv_val, pose_ik_w, acq_rate, dt, 0.28)
						else:
							_recovery_stable_time[i] = 0.0
							_recovery_has_surf[i] = false
					else:
						_recovery_stable_time[i] = 0.0
						_recovery_has_surf[i] = false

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


## ОТЛОЖЕННОЕ ПОСТ-IK ПОДТВЕРЖДЕНИЕ КОНТАКТОВ (Часть I.4 & VII.25):
## Вызывается строго ПОСЛЕ sk.solve_pelvis_and_ik_pass()!
## Сохраняет _pending_plant на всём интервале CONTACT_ACQUIRE/LOCKED до достижения допустимой ошибки,
## потери опоры/досягаемости, отмены контактной фазы или истечения plant_confirm_timeout_sec!
func confirm_post_ik_contacts(sk: PFPixelSkeleton2D, dt: float = 1.0 / 60.0) -> Array[Dictionary]:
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
			var roll_u: float = clampf((PFPixelSkeleton2D.compute_heel_toe_roll(_lock_piv_val[i]).x + 1.0) * 0.5, 0.0, 1.0)
			var exp_heel: Vector2 = _lock_platform[i].to_global(_lock_heel_plat_local[i])
			var exp_toe: Vector2 = _lock_platform[i].to_global(_lock_toe_plat_local[i])
			var expected_w: Vector2 = exp_heel.lerp(exp_toe, roll_u)
			_platform_drift_px[i] = solved_piv_w.distance_to(expected_w)
		else:
			_platform_drift_px[i] = 0.0

		var clamped_i: bool = sk.diag_near_clamped if is_near else sk.diag_far_clamped
		if _pending_plant[i]:
			var in_acq_or_lock: bool = _locked[i] and (_contact_state[i] == ContactState.CONTACT_ACQUIRE or _contact_state[i] == ContactState.LOCKED)
			if not in_acq_or_lock:
				_cancel_pending_plant(i)
			elif not clamped_i and _sole_contact_err_px[i] <= 1.25:
				_pending_plant[i] = false
				_pending_plant_timer[i] = 0.0
				if not _plant_emitted_in_stance[i]:
					_plant_emitted_in_stance[i] = true
					diag_confirmed_plants += 1
					foot_planted.emit(i, solved_piv_w)
					confirmed_events.append({"foot": i, "world_pos": solved_piv_w})
				else:
					diag_duplicate_plants += 1
			else:
				# Постепенное сближение во время CONTACT_ACQUIRE — ждём до истечения plant_confirm_timeout_sec!
				_pending_plant_timer[i] += maxf(0.0001, dt)
				if _pending_plant_timer[i] >= plant_confirm_timeout_sec:
					_pending_plant[i] = false
					_pending_plant_timer[i] = 0.0
					diag_acquire_timeouts += 1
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
