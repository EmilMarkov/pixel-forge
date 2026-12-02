@tool
class_name PFFootStepper2D
extends Node2D
## Контактная система IK ног и Foot Locking (Pixel Forge v3 — Модуль 2.2 Pixel IK System):
## Два явных режима работы:
## 1) HYBRID_CONTACT_LOCK (режим по умолчанию для гибридных персонажей):
##    - Фазы опоры/переноса задаёт АНИМАЦИОННЫЙ КЛИП (contact_near / contact_far), без конкурирующей походки!
##    - В момент постановки стопы фиксирует мировую позицию контакта (Foot Locking — нулевое скольжение!);
##    - Поддерживает движущиеся платформы (привязка к локальной точке платформы), наклон рельефа (terrain normal),
##      проверку досягаемости (Reachability Validation), обход ступеней при переносе, снятие при прыжке и обрыве;
##    - Сигнал foot_planted срабатывает ТОЛЬКО при фактическом достижимом контакте с поверхностью!
## 2) PROCEDURAL_STEPPER:
##    - Автономный процедурный шаг для существ, мехов и standalone-ригов без клипов.

signal foot_planted(foot_index: int, world_pos: Vector2)
signal foot_released(foot_index: int)

enum StepperMode { HYBRID_CONTACT_LOCK, PROCEDURAL_STEPPER }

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

@export_group("Contact IK & Foot Locking")
@export_range(0.1, 0.9, 0.05) var contact_lock_threshold: float = 0.50
@export_range(0.02, 0.25, 0.01) var lock_release_sec: float = 0.06
@export_range(1.0, 14.0, 0.5) var step_clearance_px: float = 4.0
@export_range(0.85, 1.15, 0.02) var reach_tolerance: float = 1.06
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

@export_group("Stepping & Terrain")
@export_range(2.0, 24.0, 1.0) var step_trigger_dist: float = 8.0
@export_range(2.0, 18.0, 1.0) var step_height_px: float = 5.0
@export_range(0.06, 0.5, 0.02) var step_duration: float = 0.14
@export_range(0.0, 0.4, 0.02) var stride_lead: float = 0.12
@export var fallback_floor_y: float = 200.0
@export var use_physics_raycast: bool = false
@export_range(1, 32, 1) var raycast_mask: int = 1
@export_range(12.0, 96.0, 4.0) var raycast_depth: float = 40.0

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

# Колбэки рельефа:
# _ground_sampler(world_x) -> float (или Dictionary{"y": float, "valid": bool, "slope_deg": float, "platform": Node2D})
var _ground_sampler: Callable = Callable()
var _normal_sampler: Callable = Callable()
var _platform_sampler: Callable = Callable()

# Состояние обеих стоп: индекс 0 = near (ближняя), индекс 1 = far (дальняя)
var _foot_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _locked: Array[bool] = [false, false]
var _lock_world: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _lock_platform: Array[Node2D] = [null, null]
var _lock_platform_local: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _slope_deg: Array[float] = [0.0, 0.0]
var _foot_ik_w: Array[float] = [0.0, 0.0]
var _foot_grounded: Array[bool] = [false, false]
var _lock_drift_px: Array[float] = [0.0, 0.0]

# Состояние процедурного режима
var _stepping: Array[bool] = [false, false]
var _step_t: Array[float] = [0.0, 0.0]
var _step_from: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _step_to: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _prev_global_x: float = 0.0
var _initialized: bool = false
var _applying_preset: bool = false
var _preset_applied: bool = false
var _cached_skeleton: PFPixelSkeleton2D = null


func _ready() -> void:
	PFGrid.apply_nearest(self)
	if preset_name != "custom" and not _preset_applied:
		_applying_preset = true
		_preset_applied = true
		PFIKPreset.builtin(preset_name).apply_to(self)
		_applying_preset = false
	snap_feet_to_ground()


func set_ground_sampler(cb: Callable) -> void:
	_ground_sampler = cb
	snap_feet_to_ground()


func set_normal_sampler(cb: Callable) -> void:
	_normal_sampler = cb


func set_platform_sampler(cb: Callable) -> void:
	_platform_sampler = cb


func release_all_locks() -> void:
	for i in 2:
		if _locked[i]:
			_locked[i] = false
			_lock_platform[i] = null
			foot_released.emit(i)
		_foot_ik_w[i] = 0.0
		_foot_grounded[i] = false
		_slope_deg[i] = 0.0
		_lock_drift_px[i] = 0.0


func snap_feet_to_ground() -> void:
	if not is_inside_tree():
		return
	var gx: float = global_position.x
	_prev_global_x = gx
	release_all_locks()
	for i in 2:
		var rest_x: float = gx + (foot_rest_offset_x.x if i == 0 else foot_rest_offset_x.y)
		var hit: Dictionary = query_surface(rest_x, global_position.y)
		var gy: float = float(hit["y"]) if bool(hit["valid"]) else global_position.y
		_foot_world[i] = Vector2(rest_x, gy)
		_lock_world[i] = _foot_world[i]
		_step_from[i] = _foot_world[i]
		_step_to[i] = _foot_world[i]
		_stepping[i] = false
		_step_t[i] = 0.0
		_foot_grounded[i] = bool(hit["valid"])
		_slope_deg[i] = float(hit["slope_deg"])
	_initialized = true
	queue_redraw()


func get_foot_world_positions() -> Array[Vector2]:
	return _foot_world.duplicate()


func get_foot_diagnostics() -> Dictionary:
	return {
		"near_world": _foot_world[0],
		"far_world": _foot_world[1],
		"near_locked": _locked[0],
		"far_locked": _locked[1],
		"near_grounded": _foot_grounded[0],
		"far_grounded": _foot_grounded[1],
		"near_ik_w": _foot_ik_w[0],
		"far_ik_w": _foot_ik_w[1],
		"near_slope": _slope_deg[0],
		"far_slope": _slope_deg[1],
		"near_drift_px": _lock_drift_px[0],
		"far_drift_px": _lock_drift_px[1],
	}


func get_recommended_body_offset_y() -> float:
	if not _initialized or not is_inside_tree():
		return 0.0
	var max_foot_y: float = maxf(_foot_world[0].y, _foot_world[1].y)
	var min_foot_y: float = minf(_foot_world[0].y, _foot_world[1].y)
	var mid_y: float = (max_foot_y + min_foot_y) * 0.5
	return clampf(mid_y - global_position.y, -8.0, 8.0)


## Единый запрос поверхности: возвращает {valid, y, slope_deg, platform}.
## Поддерживает пустоты/обрывы (INF/NAN или valid=false), склоны и движущиеся платформы!
func query_surface(world_x: float, ref_y: float) -> Dictionary:
	if _ground_sampler.is_valid():
		var res: Variant = _ground_sampler.call(world_x)
		if res is Dictionary:
			var d: Dictionary = res as Dictionary
			return {
				"valid": bool(d.get("valid", true)),
				"y": float(d.get("y", ref_y)),
				"slope_deg": float(d.get("slope_deg", 0.0)),
				"platform": d.get("platform", null) as Node2D,
			}
		var gy: float = float(res)
		if is_nan(gy) or is_inf(gy) or gy > 9000.0:
			return {"valid": false, "y": ref_y, "slope_deg": 0.0, "platform": null}
		var slope: float = 0.0
		if enable_slope_alignment:
			if _normal_sampler.is_valid():
				slope = float(_normal_sampler.call(world_x))
			else:
				# Численная производная по +-3px для автоматического определения наклона склона (без рывка на вертикальной ступеньке!)
				var y_l: float = float(_ground_sampler.call(world_x - 3.0))
				var y_r: float = float(_ground_sampler.call(world_x + 3.0))
				if absf(y_r - y_l) < 5.5:
					slope = clampf(rad_to_deg(atan2(y_r - y_l, 6.0)), -34.0, 34.0)
		var plat: Node2D = null
		if _platform_sampler.is_valid():
			plat = _platform_sampler.call(world_x) as Node2D
		return {"valid": true, "y": gy, "slope_deg": slope, "platform": plat}

	if use_physics_raycast and is_inside_tree() and get_world_2d() != null and not Engine.is_editor_hint():
		var dss: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
		if dss != null:
			var q := PhysicsRayQueryParameters2D.create(
				Vector2(world_x, ref_y - 24.0),
				Vector2(world_x, ref_y + raycast_depth),
				raycast_mask
			)
			var hit: Dictionary = dss.intersect_ray(q)
			if not hit.is_empty():
				var n: Vector2 = hit.get("normal", Vector2.UP) as Vector2
				var sl: float = clampf(rad_to_deg(atan2(n.x, -n.y)), -36.0, 36.0) if enable_slope_alignment else 0.0
				var col_node: Node2D = hit.get("collider", null) as Node2D
				return {"valid": true, "y": (hit["position"] as Vector2).y, "slope_deg": sl, "platform": col_node}
			return {"valid": false, "y": ref_y, "slope_deg": 0.0, "platform": null}

	if fallback_floor_y > 1.0:
		return {"valid": true, "y": fallback_floor_y, "slope_deg": 0.0, "platform": null}
	return {"valid": true, "y": ref_y, "slope_deg": 0.0, "platform": null}


func _resolve_skeleton() -> PFPixelSkeleton2D:
	if _cached_skeleton != null and is_instance_valid(_cached_skeleton):
		return _cached_skeleton
	if skeleton_path != NodePath("") and has_node(skeleton_path):
		_cached_skeleton = get_node(skeleton_path) as PFPixelSkeleton2D
	return _cached_skeleton


## ЭТАП 10 КОНВЕЙЕРА: Вычисляет гибридные Contact IK цели и Foot Locking на основе FK-позы скелета!
func step_hybrid_contacts(
	sk: PFPixelSkeleton2D,
	pose: PFPixelPose,
	dt: float,
	character_on_floor: bool,
	ik_master_weight: float = 1.0
) -> void:
	if sk == null or pose == null:
		return
	if not _initialized:
		snap_feet_to_ground()

	# Приоритет 1: В воздухе / прыжке / рывке — мгновенно снимаем контакты и отключаем IK!
	if not character_on_floor or ik_master_weight <= 0.01:
		release_all_locks()
		sk.clear_foot_ik()
		return

	var max_reach: float = sk.get_max_leg_reach() * reach_tolerance
	var ankle_h: float = sk.profile.ankle_up + 0.6

	for i in 2:
		var is_near: bool = (i == 0)
		var hip_w: Vector2 = sk.get_fk_joint_world("hip_n" if is_near else "hip_f")
		var fk_ankle_w: Vector2 = sk.get_fk_joint_world("ankle_n" if is_near else "ankle_f")
		var fk_sole_w := Vector2(fk_ankle_w.x, fk_ankle_w.y + ankle_h)

		var contact_c: float = pose.contact_near if is_near else pose.contact_far
		var pose_ik_w: float = (pose.foot_ik_weight_near if is_near else pose.foot_ik_weight_far) * clampf(ik_master_weight, 0.0, 1.0)
		var want_lock: bool = enable_foot_locking and contact_c >= contact_lock_threshold and pose_ik_w > 0.15

		if want_lock:
			var target_sole: Vector2 = fk_sole_w
			var surf: Dictionary = query_surface(fk_sole_w.x, global_position.y)

			if _locked[i]:
				# Обновляем привязку на движущейся платформе (если стопа стоит на ней!)
				var plat: Node2D = _lock_platform[i]
				if plat != null and is_instance_valid(plat):
					_lock_world[i] = plat.to_global(_lock_platform_local[i])
				else:
					_lock_platform[i] = null

				# Проверяем, не вышла ли зафиксированная стопа за анатомическую досягаемость ноги!
				var lock_ankle := Vector2(_lock_world[i].x, _lock_world[i].y - ankle_h)
				var dist_lock: float = hip_w.distance_to(lock_ankle)
				var lock_surf: Dictionary = query_surface(_lock_world[i].x, global_position.y)
				var still_valid: bool = bool(lock_surf["valid"]) and dist_lock <= max_reach * 1.05 and absf(_lock_world[i].y - global_position.y) <= max_ground_snap_px
				if still_valid:
					target_sole = _lock_world[i]
					_slope_deg[i] = float(lock_surf["slope_deg"])
					_foot_grounded[i] = true
					_lock_drift_px[i] = _foot_world[i].distance_to(_lock_world[i])
				else:
					# Мягко освобождаем недостижимую точку контакта (Приоритет 2: анатомия выше фиксации!)
					_locked[i] = false
					_lock_platform[i] = null
					foot_released.emit(i)
					_lock_drift_px[i] = 0.0

			if not _locked[i]:
				# Попытка захвата новой опоры под FK-стопой
				if bool(surf["valid"]):
					var cand_sole := Vector2(fk_sole_w.x, float(surf["y"]))
					var cand_ankle := Vector2(cand_sole.x, cand_sole.y - ankle_h)
					var dist_cand: float = hip_w.distance_to(cand_ankle)
					if dist_cand <= max_reach and absf(cand_sole.y - global_position.y) <= max_ground_snap_px:
						_locked[i] = true
						_lock_world[i] = cand_sole
						_lock_platform[i] = surf["platform"] as Node2D
						if _lock_platform[i] != null and is_instance_valid(_lock_platform[i]):
							_lock_platform_local[i] = _lock_platform[i].to_local(cand_sole)
						target_sole = cand_sole
						_slope_deg[i] = float(surf["slope_deg"])
						_foot_grounded[i] = true
						_lock_drift_px[i] = 0.0
						foot_planted.emit(i, cand_sole)
					else:
						# Цель недостижима — честный отказ без ложного события контакта и без растяжения ноги!
						_foot_grounded[i] = false
						pose_ik_w = 0.0
				else:
					# Под ногой обрыв / край платформы — нога естественно свешивается по FK!
					_foot_grounded[i] = false
					pose_ik_w = 0.0

			_foot_world[i] = target_sole
			_foot_ik_w[i] = pose_ik_w
			sk.set_foot_contact(is_near, pose_ik_w > 0.01, _foot_world[i], pose_ik_w, _slope_deg[i], _locked[i])
		else:
			# ФАЗА ПЕРЕНОСА (Swing): освобождаем замок и возвращаем управление художественной FK-анимации,
			# добавляя мягкий клиренс только если переносимая стопа задевает высокую ступеньку!
			if _locked[i]:
				_locked[i] = false
				_lock_platform[i] = null
				foot_released.emit(i)
			_foot_grounded[i] = false
			_lock_drift_px[i] = 0.0

			var swing_surf: Dictionary = query_surface(fk_sole_w.x, global_position.y)
			var clearance_w: float = 0.0
			var swing_target: Vector2 = fk_sole_w
			if bool(swing_surf["valid"]):
				var ground_y: float = float(swing_surf["y"])
				if fk_sole_w.y > ground_y - 1.5:
					# Стопа пересекла бы ступеньку — мягко приподнимаем её над кромкой!
					swing_target = Vector2(fk_sole_w.x, ground_y - step_clearance_px * (1.0 - contact_c))
					clearance_w = clampf(0.75 * ik_master_weight, 0.0, 1.0)

			var release_rate: float = 1.0 / maxf(0.02, lock_release_sec)
			var target_w: float = maxf(clearance_w, pose_ik_w * contact_c)
			_foot_ik_w[i] = move_toward(_foot_ik_w[i], target_w, release_rate * dt)
			_foot_world[i] = _foot_world[i].lerp(swing_target, clampf(dt * 24.0, 0.0, 1.0))
			_slope_deg[i] = move_toward(_slope_deg[i], 0.0, 180.0 * dt)
			sk.set_foot_contact(is_near, _foot_ik_w[i] > 0.01, _foot_world[i], _foot_ik_w[i], _slope_deg[i], false)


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
			if t >= 1.0:
				_stepping[i] = false
				_foot_world[i] = _step_to[i]
				_foot_grounded[i] = true
				foot_planted.emit(i, _foot_world[i])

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

	var sk: PFPixelSkeleton2D = _resolve_skeleton()
	if sk != null:
		sk.set_foot_ik_world(_foot_world[0], _foot_world[1], -1.0)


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
