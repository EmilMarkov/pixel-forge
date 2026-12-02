@tool
class_name PFPixelSkeleton2D
extends Node2D
## Анатомический 2D-скелет Hybrid Pixel Animation System (Pixel Forge v4):
## - Двухпроходный детерминированный расчёт:
##   1) solve_fk_pass() -> строит чистую авторскую FK-позу (fk_joints) с точками heel/sole/toe;
##   2) solve_pelvis_and_ik_pass() ->
##      * Решает адаптацию таза как задачу удовлетворения ограничений (пересечение областей досягаемости обеих опор!);
##      * Выполняет ЧЕСТНЫЙ Foot Locking (в фазе LOCKED зафиксированная стопа НЕ смешивается с уезжающей FK-целью!);
##      * Применяет геометрически точный Heel/Sole/Toe Pivot (перекат фиксирует пятку/подошву/носок и вычисляет лодыжку!);
##      * Выдаёт честные метрики ошибок (IK Endpoint, Sole Contact, Visual Pixel Error, Bone Length Drift).

@export var profile: PFRigProfile = null:
	set(v):
		profile = v
		_ensure_profile()
		if is_inside_tree():
			solve()

@export var facing_left: bool = false:
	set(v):
		if facing_left == v:
			return
		facing_left = v
		if is_inside_tree() and not manual_pipeline_mode:
			solve()

@export_group("Smoothing & Pipeline")
@export var enable_direct_smoothing: bool = false
@export_range(2.0, 40.0, 0.5) var pose_smooth_speed: float = 22.0
@export var manual_pipeline_mode: bool = false
@export var preview_idle_in_editor: bool = true

@export_group("Pelvis Constraint Solver & Joint Limits")
@export var pelvis_adaptation_enabled: bool = true
@export_range(0.0, 10.0, 0.5) var max_pelvis_drop_px: float = 6.5
@export_range(0.0, 6.0, 0.5) var max_pelvis_lift_px: float = 3.0
@export_range(1.0, 35.0, 1.0) var knee_min_bend_deg: float = 3.0
@export_range(80.0, 165.0, 1.0) var knee_max_bend_deg: float = 142.0
@export_range(0.0, 1.0, 0.05) var secondary_motion_scale: float = 1.0

var target_pose: PFPixelPose = null
var current_pose: PFPixelPose = null

# Внешние живые каналы от PFProceduralRig2D / PFHeadLook2D
var external_lean_deg: float = 0.0
var external_bob: float = 0.0
var external_crouch: float = 0.0
var external_squash_y: float = 1.0
var head_look_override_deg: float = 0.0
var head_look_weight: float = 0.0

# Индивидуальные каналы Contact IK: разделены fk_ik_weight и lock_strength!
var foot_ik_enabled: bool = false
var foot_ik_weight_override: float = -1.0
var foot_target_near_world: Vector2 = Vector2.ZERO
var foot_target_far_world: Vector2 = Vector2.ZERO

var near_ik_enabled: bool = false
var near_ik_weight_override: float = -1.0
var near_lock_strength: float = 0.0
var near_slope_deg: float = 0.0
var near_locked: bool = false
var near_pivot_override: float = -99.0

var far_ik_enabled: bool = false
var far_ik_weight_override: float = -1.0
var far_lock_strength: float = 0.0
var far_slope_deg: float = 0.0
var far_locked: bool = false
var far_pivot_override: float = -99.0

## Реиспользуемые буферы суставов (в каноническом правом пространстве холста)
var fk_joints: Dictionary = {}
var joints: Dictionary = {}

## Честные диагностические метрики последнего прохода (разделены Target / IK Endpoint / Sole / Visual!)
var diag_pelvis_adapt_y: float = 0.0
var diag_pelvis_conflict: bool = false
var diag_pelvis_priority_foot: int = -1  # 0=near, 1=far, -1=none
var diag_near_ik_weight: float = 0.0
var diag_far_ik_weight: float = 0.0
var diag_near_clamped: bool = false
var diag_far_clamped: bool = false
var diag_near_error_px: float = 0.0            # IK endpoint error (ankle vs ankle target)
var diag_far_error_px: float = 0.0
var diag_near_sole_error_px: float = 0.0       # Фактическая ошибка активной точки подошвы vs земля!
var diag_far_sole_error_px: float = 0.0
var diag_near_visual_error_px: float = 0.0     # Ошибка после пиксельной квантизации
var diag_far_visual_error_px: float = 0.0
var diag_bone_length_error_px: float = 0.0
var diag_near_target_canvas: Vector2 = Vector2.ZERO
var diag_far_target_canvas: Vector2 = Vector2.ZERO
var diag_near_ground_canvas: Vector2 = Vector2.ZERO
var diag_far_ground_canvas: Vector2 = Vector2.ZERO
var diag_solve_count: int = 0

var _coat_pts: PackedVector2Array = PackedVector2Array()
var _hair_lag_smooth: Vector2 = Vector2.ZERO
var _pelvis_adapt_smooth: float = 0.0
var _prev_world_pos: Vector2 = Vector2.ZERO
var _prev_local_vel: Vector2 = Vector2.ZERO
var _coat_accel_impulse: Vector2 = Vector2.ZERO
var _has_prev_world: bool = false
var _time: float = 0.0


func _ready() -> void:
	_ensure_profile()
	if target_pose == null:
		target_pose = PFPixelPose.preset_idle(0.0)
	if current_pose == null:
		current_pose = target_pose.clone_pose()
	_init_coat_chain()
	if is_inside_tree():
		_prev_world_pos = global_position
		_has_prev_world = true
	solve()


func _ensure_profile() -> void:
	if profile == null:
		profile = PFRigProfile.builtin("bell_tuner")


func _init_coat_chain() -> void:
	_ensure_profile()
	_coat_pts.resize(4)
	var base_p := Vector2(profile.origin_px.x - 2.0, profile.origin_px.y - profile.pelvis_height + 2.0)
	var seg: float = profile.coat_tail_length / 3.0
	for i in 4:
		_coat_pts[i] = base_p + Vector2(-float(i) * 1.4, float(i) * seg)


func set_target_pose(pose: PFPixelPose, instant: bool = false) -> void:
	if pose == null:
		return
	if target_pose == null:
		target_pose = pose.clone_pose()
	else:
		target_pose.copy_from(pose)
	if current_pose == null:
		current_pose = pose.clone_pose()
	elif instant or not enable_direct_smoothing:
		current_pose.copy_from(pose)
	if instant and not manual_pipeline_mode:
		solve()


func set_foot_ik_world(near_world: Vector2, far_world: Vector2, weight: float = -1.0) -> void:
	foot_ik_enabled = true
	near_ik_enabled = true
	far_ik_enabled = true
	foot_target_near_world = near_world
	foot_target_far_world = far_world
	foot_ik_weight_override = -1.0 if weight < 0.0 else clampf(weight, 0.0, 1.0)
	near_ik_weight_override = foot_ik_weight_override
	far_ik_weight_override = foot_ik_weight_override
	near_lock_strength = 0.0
	far_lock_strength = 0.0


## Независимое управление контактом КАЖДОЙ стопы с явным разделением FK/IK веса и силы фиксации lock_strength!
func set_foot_contact(
	is_near: bool,
	enabled: bool,
	world_pos: Vector2,
	weight_override: float = -1.0,
	slope_deg: float = 0.0,
	locked: bool = false,
	lock_strength: float = -1.0,
	pivot_override: float = -99.0
) -> void:
	var w: float = -1.0 if weight_override < 0.0 else clampf(weight_override, 0.0, 1.0)
	var ls: float = (1.0 if locked else 0.0) if lock_strength < 0.0 else clampf(lock_strength, 0.0, 1.0)
	if is_near:
		near_ik_enabled = enabled
		foot_target_near_world = world_pos
		near_ik_weight_override = w
		near_slope_deg = clampf(slope_deg, -38.0, 38.0)
		near_locked = locked
		near_lock_strength = ls
		near_pivot_override = pivot_override
	else:
		far_ik_enabled = enabled
		foot_target_far_world = world_pos
		far_ik_weight_override = w
		far_slope_deg = clampf(slope_deg, -38.0, 38.0)
		far_locked = locked
		far_lock_strength = ls
		far_pivot_override = pivot_override
	foot_ik_enabled = near_ik_enabled or far_ik_enabled


func clear_foot_ik() -> void:
	foot_ik_enabled = false
	near_ik_enabled = false
	far_ik_enabled = false
	foot_ik_weight_override = -1.0
	near_ik_weight_override = -1.0
	far_ik_weight_override = -1.0
	near_lock_strength = 0.0
	far_lock_strength = 0.0
	near_locked = false
	far_locked = false
	near_slope_deg = 0.0
	far_slope_deg = 0.0
	near_pivot_override = -99.0
	far_pivot_override = -99.0


func reset_secondary_motion() -> void:
	_init_coat_chain()
	_hair_lag_smooth = Vector2.ZERO
	_pelvis_adapt_smooth = 0.0
	_prev_local_vel = Vector2.ZERO
	_coat_accel_impulse = Vector2.ZERO
	if is_inside_tree():
		_prev_world_pos = global_position
		_has_prev_world = true


func world_to_canvas(world_pos: Vector2) -> Vector2:
	_ensure_profile()
	var rel: Vector2 = world_pos - (global_position if is_inside_tree() else position)
	if facing_left:
		rel.x = -rel.x
	return profile.origin_px + rel


func canvas_to_world(canvas_pos: Vector2) -> Vector2:
	_ensure_profile()
	var rel: Vector2 = canvas_pos - profile.origin_px
	if facing_left:
		rel.x = -rel.x
	return (global_position if is_inside_tree() else position) + rel


func get_joint_canvas(joint_name: String) -> Vector2:
	return joints.get(joint_name, profile.origin_px if profile != null else Vector2.ZERO) as Vector2


func get_fk_joint_canvas(joint_name: String) -> Vector2:
	return fk_joints.get(joint_name, get_joint_canvas(joint_name)) as Vector2


func get_joint_world(joint_name: String) -> Vector2:
	return canvas_to_world(get_joint_canvas(joint_name))


func get_fk_joint_world(joint_name: String) -> Vector2:
	return canvas_to_world(get_fk_joint_canvas(joint_name))


func get_coat_points_canvas() -> PackedVector2Array:
	return _coat_pts


func get_max_leg_reach() -> float:
	_ensure_profile()
	return profile.thigh_len + profile.shin_len


func get_safe_leg_reach() -> float:
	_ensure_profile()
	var lu: float = profile.thigh_len
	var ll: float = profile.shin_len
	var ang_max: float = sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(knee_min_bend_deg))))
	return minf(lu + ll - 0.05, ang_max)


func get_min_leg_reach() -> float:
	_ensure_profile()
	var lu: float = profile.thigh_len
	var ll: float = profile.shin_len
	var ang_min: float = sqrt(maxf(0.01, lu * lu + ll * ll + 2.0 * lu * ll * cos(deg_to_rad(knee_max_bend_deg))))
	return maxf(absf(lu - ll) + 0.05, ang_min)


static func adir(angle_deg: float) -> Vector2:
	var r: float = deg_to_rad(angle_deg)
	return Vector2(sin(r), cos(r))


static func _rot_vec(v: Vector2, deg: float) -> Vector2:
	var r: float = deg_to_rad(deg)
	var c: float = cos(r)
	var s: float = sin(r)
	return Vector2(v.x * c - v.y * s, v.x * s + v.y * c)


## Единая непрерывная модель переката Heel -> Flat -> Toe (Часть I.5):
## Возвращает Vector2(geom_pivot_in_minus1_plus1, roll_angle_deg):
## - piv < -0.10 (касание пяткой -> перенос нагрузки): активная опора = ПЯТКА (-1.0), носок плавно опускается (-15° -> 0°);
## - -0.10 <= piv <= +0.10 (полная опора): угол переката = 0°, опора непрерывно переносится от пятки (-1) к носку (+1)
##   одновременно с продвижением мировой точки вдоль подошвы (0.000 px скачка лодыжки!);
## - piv > +0.10 (перекат на носок -> отталкивание): активная опора = НОСОК (+1.0), пятка поднимается (0° -> +16°).
static func compute_heel_toe_roll(pivot_val: float) -> Vector2:
	var pv: float = clampf(pivot_val, -1.0, 1.0)
	if pv < -0.10:
		var a: float = clampf((-pv - 0.10) / 0.90, 0.0, 1.0)
		return Vector2(-1.0, -15.0 * a)
	if pv > 0.10:
		var b: float = clampf((pv - 0.10) / 0.90, 0.0, 1.0)
		return Vector2(1.0, 16.0 * b)
	return Vector2(pv / 0.10, 0.0)


## НАСТОЯЩИЙ ГЕОМЕТРИЧЕСКИЙ HEEL/SOLE/TOE PIVOT (Часть II.10 & I.5):
## По заданной точке контакта на поверхности `ground_canvas`, финальному углу стопы `foot_deg`
## и активной геометрической точке подошвы `geom_pivot` (-1=пятка, 0=подошва, +1=носок) вычисляет точное положение лодыжки!
static func compute_ankle_for_ground_pivot(ground_canvas: Vector2, foot_deg: float, pivot_val: float, prof: PFRigProfile) -> Vector2:
	var u: float = clampf((pivot_val + 1.0) * 0.5, 0.0, 1.0)
	var local_pivot := Vector2(
		lerpf(-prof.foot_heel_back_px, prof.foot_toe_front_px, u),
		prof.foot_sole_drop_px
	)
	var rot_pivot: Vector2 = _rot_vec(local_pivot, foot_deg)
	return ground_canvas - rot_pivot


## По решённой лодыжке и углу стопы вычисляет точные координаты heel, sole, toe и активной точки опоры!
static func compute_foot_points(ankle_canvas: Vector2, foot_deg: float, pivot_val: float, prof: PFRigProfile) -> Dictionary:
	var sd: float = prof.foot_sole_drop_px
	var heel_p: Vector2 = ankle_canvas + _rot_vec(Vector2(-prof.foot_heel_back_px, sd), foot_deg)
	var sole_p: Vector2 = ankle_canvas + _rot_vec(Vector2((prof.foot_toe_front_px - prof.foot_heel_back_px) * 0.5, sd), foot_deg)
	var toe_p: Vector2 = ankle_canvas + _rot_vec(Vector2(prof.foot_toe_front_px, sd), foot_deg)
	var u: float = clampf((pivot_val + 1.0) * 0.5, 0.0, 1.0)
	var active_p: Vector2 = ankle_canvas + _rot_vec(Vector2(lerpf(-prof.foot_heel_back_px, prof.foot_toe_front_px, u), sd), foot_deg)
	return {
		"heel": heel_p,
		"sole": sole_p,
		"toe": toe_p,
		"active": active_p,
	}


static func solve_pose_ik(
	root: Vector2,
	target: Vector2,
	l1: float,
	l2: float,
	bend: float = 1.0,
	min_bend: float = 3.0,
	max_bend: float = 142.0
) -> Vector2:
	var res: Vector4 = PFIKSolver2D.solve_vertical_ik(root, target, l1, l2, bend, min_bend, max_bend)
	return Vector2(res.x, res.y)


func _process(delta: float) -> void:
	if manual_pipeline_mode:
		return
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return
	_time += dt
	_ensure_profile()

	if Engine.is_editor_hint() and preview_idle_in_editor:
		if target_pose == null:
			target_pose = PFPixelPose.preset_idle(_time * 2.4)
		else:
			target_pose.copy_from(PFPixelPose.preset_idle(_time * 2.4))

	if target_pose == null:
		target_pose = PFPixelPose.preset_idle(_time * 2.2)
	if current_pose == null:
		current_pose = target_pose.clone_pose()
	elif enable_direct_smoothing:
		var t_blend: float = 1.0 - exp(-pose_smooth_speed * dt)
		PFPixelPose.blend_into(current_pose, target_pose, t_blend, current_pose, PFPixelPose.MASK_ALL)
	else:
		current_pose.copy_from(target_pose)

	var local_vel: Vector2 = _measure_local_velocity(dt)
	solve(dt, local_vel)


func _measure_local_velocity(dt: float) -> Vector2:
	var world_vel := Vector2.ZERO
	if is_inside_tree():
		if not _has_prev_world:
			_prev_world_pos = global_position
			_has_prev_world = true
		var delta_p: Vector2 = global_position - _prev_world_pos
		_prev_world_pos = global_position
		if delta_p.length_squared() > 2304.0:
			reset_secondary_motion()
			return Vector2.ZERO
		world_vel = delta_p / maxf(0.001, dt)
	var lx: float = -world_vel.x if facing_left else world_vel.x
	return Vector2(lx, world_vel.y)


## ПРОХОД 1 (Этап 9 конвейера): строит чистую авторскую FK-позу с геометрией heel/sole/toe!
func solve_fk_pass(pose: PFPixelPose = null) -> void:
	_ensure_profile()
	if pose != null:
		if current_pose == null:
			current_pose = pose.clone_pose()
		else:
			current_pose.copy_from(pose)
	elif current_pose == null:
		current_pose = PFPixelPose.preset_idle(0.0)
	_fill_fk_dict(current_pose, 0.0, fk_joints)


## Read-only вспомогательное вычисление FK-суставов для event-time семплирования БЕЗ изменения состояния скелета/IK!
func compute_fk_joints_into(pose: PFPixelPose, out_d: Dictionary) -> void:
	_ensure_profile()
	if pose == null:
		return
	_fill_fk_dict(pose, _pelvis_adapt_smooth, out_d)


func _fill_fk_dict(p: PFPixelPose, pelvis_adapt_y: float, out_d: Dictionary) -> void:
	var orig: Vector2 = profile.origin_px
	var ground_y: float = orig.y - 2.0

	var eff_lean: float = p.lean_deg + external_lean_deg
	var eff_bob: float = p.bob + external_bob
	var eff_crouch: float = p.crouch + external_crouch + (1.0 - external_squash_y) * 5.0
	var eff_head: float = lerpf(p.head_deg, head_look_override_deg, clampf(head_look_weight, 0.0, 1.0))

	var pelvis := Vector2(
		orig.x + p.root_offset.x + p.pelvis_shift.x,
		orig.y - profile.pelvis_height + eff_crouch + p.root_offset.y + p.pelvis_shift.y + pelvis_adapt_y
	)
	var upper_pelvis := pelvis + Vector2(0.0, eff_bob)

	var l_rad: float = deg_to_rad(eff_lean)
	var up_v := Vector2(sin(l_rad), -cos(l_rad))
	var fw_v := Vector2(cos(l_rad), sin(l_rad))

	var chest: Vector2 = upper_pelvis + fw_v * 0.5 + up_v * (profile.shoulder_local.y * 0.85)
	var sh_base: Vector2 = upper_pelvis + fw_v * profile.shoulder_local.x + up_v * (profile.shoulder_local.y + p.shoulder_shrug)
	var shoulder_n: Vector2 = sh_base - fw_v * 0.6
	var shoulder_f: Vector2 = sh_base + fw_v * 1.2
	var neck: Vector2 = upper_pelvis + fw_v * profile.neck_local.x + up_v * profile.neck_local.y

	var arm_n_sh: float = p.arm_near.x - eff_lean
	var elbow_n: Vector2 = shoulder_n + adir(arm_n_sh) * profile.upper_arm_len
	var hand_n: Vector2 = elbow_n + adir(arm_n_sh + p.arm_near.y) * profile.forearm_len

	var arm_f_sh: float = p.arm_far.x - eff_lean
	var elbow_f: Vector2 = shoulder_f + adir(arm_f_sh) * profile.upper_arm_len
	var hand_f: Vector2 = elbow_f + adir(arm_f_sh + p.arm_far.y) * profile.forearm_len

	var hip_n := pelvis + Vector2(-0.8, 0.5)
	var hip_f := pelvis + Vector2(1.0, 0.5)
	var knee_n: Vector2 = hip_n + adir(p.leg_near.x) * profile.thigh_len
	var ankle_n: Vector2 = knee_n + adir(p.leg_near.x - p.leg_near.y) * profile.shin_len
	var knee_f: Vector2 = hip_f + adir(p.leg_far.x) * profile.thigh_len
	var ankle_f: Vector2 = knee_f + adir(p.leg_far.x - p.leg_far.y) * profile.shin_len

	var fp_n: Dictionary = compute_foot_points(ankle_n, p.leg_near.z, compute_heel_toe_roll(p.foot_pivot_near).x, profile)
	var fp_f: Dictionary = compute_foot_points(ankle_f, p.leg_far.z, compute_heel_toe_roll(p.foot_pivot_far).x, profile)

	var item_anchor: Vector2 = hand_n if p.item_hand == 0 else (hand_f if p.item_hand == 1 else chest + Vector2(-2.0, 2.0))
	var item_dir: Vector2 = adir(p.item_angle_deg)
	var item_root: Vector2 = item_anchor - item_dir * (profile.weapon_length * p.item_grip)
	var item_tip: Vector2 = item_root + item_dir * profile.weapon_length

	out_d["pelvis"] = pelvis
	out_d["upper_pelvis"] = upper_pelvis
	out_d["chest"] = chest
	out_d["neck"] = neck
	out_d["fw"] = fw_v
	out_d["up"] = up_v
	out_d["lean_deg"] = eff_lean
	out_d["head_deg"] = eff_head
	out_d["shoulder_n"] = shoulder_n
	out_d["elbow_n"] = elbow_n
	out_d["hand_n"] = hand_n
	out_d["shoulder_f"] = shoulder_f
	out_d["elbow_f"] = elbow_f
	out_d["hand_f"] = hand_f
	out_d["hip_n"] = hip_n
	out_d["knee_n"] = knee_n
	out_d["ankle_n"] = ankle_n
	out_d["foot_deg_n"] = p.leg_near.z
	out_d["heel_n"] = fp_n["heel"]
	out_d["sole_n"] = fp_n["sole"]
	out_d["toe_n"] = fp_n["toe"]
	out_d["active_pivot_n"] = fp_n["active"]
	out_d["hip_f"] = hip_f
	out_d["knee_f"] = knee_f
	out_d["ankle_f"] = ankle_f
	out_d["foot_deg_f"] = p.leg_far.z
	out_d["heel_f"] = fp_f["heel"]
	out_d["sole_f"] = fp_f["sole"]
	out_d["toe_f"] = fp_f["toe"]
	out_d["active_pivot_f"] = fp_f["active"]
	out_d["item_anchor"] = item_anchor
	out_d["item_root"] = item_root
	out_d["item_tip"] = item_tip
	out_d["item_angle_deg"] = p.item_angle_deg
	out_d["hair_lag"] = _hair_lag_smooth
	out_d["ground_y"] = ground_y


## Вычисляет допустимый интервал вертикального смещения таза [lo, hi] для одной опоры (CSP).
func _feasible_pelvis_interval(hip_fk: Vector2, ankle_tgt: Vector2, safe_r: float, min_r: float) -> Vector3:
	var dx: float = absf(ankle_tgt.x - hip_fk.x)
	if dx >= safe_r:
		# Горизонтально слишком далеко — возвращаем наилучшее приближение (максимальное опускание к линии опоры)
		return Vector3(ankle_tgt.y - hip_fk.y, ankle_tgt.y - hip_fk.y, 0.0)
	var max_dy: float = sqrt(maxf(0.0, safe_r * safe_r - dx * dx))
	var min_dy: float = sqrt(maxf(0.0, min_r * min_r - dx * dx)) if dx < min_r else 0.0
	# Таз (hip_y = hip_fk.y + delta) должен лежать в [ankle_tgt.y - max_dy, ankle_tgt.y - min_dy]
	var lo: float = (ankle_tgt.y - max_dy) - hip_fk.y
	var hi: float = (ankle_tgt.y - min_dy) - hip_fk.y
	return Vector3(lo, hi, 1.0)


## ПРОХОД 2 (Этапы 8, 11, 12 конвейера):
## 1) Вычисляет точный Heel/Sole/Toe Pivot и целевые лодыжки;
## 2) Решает адаптацию таза как пересечение областей достижимости обеих опор (CSP без осцилляций и срыва замка!);
## 3) Решает индивидуальную Contact IK (в LOCKED без подмешивания FK!);
## 4) Измеряет честные ошибки контакта (Endpoint, Sole, Visual, Bone Length).
func solve_pelvis_and_ik_pass(
	dt: float = 0.016,
	local_vel: Vector2 = Vector2.ZERO,
	apply_ik: bool = true,
	apply_secondary: bool = true
) -> void:
	_ensure_profile()
	diag_solve_count += 1
	if current_pose == null:
		current_pose = PFPixelPose.preset_idle(0.0)
	if fk_joints.is_empty():
		solve_fk_pass(current_pose)
	if _coat_pts.size() != 4:
		_init_coat_chain()

	_time += dt
	var p: PFPixelPose = current_pose

	var w_near: float = 0.0
	var w_far: float = 0.0
	if apply_ik:
		if near_ik_enabled:
			w_near = near_ik_weight_override if near_ik_weight_override >= 0.0 else p.foot_ik_weight_near
		if far_ik_enabled:
			w_far = far_ik_weight_override if far_ik_weight_override >= 0.0 else p.foot_ik_weight_far

	# Разделение весов (Часть II.5): в состоянии LOCKED сила фиксации = near_lock_strength (1.0),
	# НЕ ослабляется промежуточным весом процедурной поправки!
	var eff_blend_n: float = clampf(maxf(w_near, near_lock_strength) if near_locked else w_near, 0.0, 1.0)
	var eff_blend_f: float = clampf(maxf(w_far, far_lock_strength) if far_locked else w_far, 0.0, 1.0)
	diag_near_ik_weight = eff_blend_n
	diag_far_ik_weight = eff_blend_f

	var fk_hip_n: Vector2 = fk_joints["hip_n"] as Vector2
	var fk_hip_f: Vector2 = fk_joints["hip_f"] as Vector2
	var fk_ankle_n: Vector2 = fk_joints["ankle_n"] as Vector2
	var fk_ankle_f: Vector2 = fk_joints["ankle_f"] as Vector2

	# Вычисляем угол стопы и геометрическую цель лодыжки по непрерывному Heel/Sole/Toe Pivot (Часть I.5)!
	var raw_piv_n: float = p.foot_pivot_near if near_pivot_override < -50.0 else near_pivot_override
	var raw_piv_f: float = p.foot_pivot_far if far_pivot_override < -50.0 else far_pivot_override
	var roll_n: Vector2 = compute_heel_toe_roll(raw_piv_n)
	var roll_f: Vector2 = compute_heel_toe_roll(raw_piv_f)
	var piv_n: float = roll_n.x
	var piv_f: float = roll_f.x
	var slope_signed_n: float = -near_slope_deg if facing_left else near_slope_deg
	var slope_signed_f: float = -far_slope_deg if facing_left else far_slope_deg
	var target_foot_deg_n: float = clampf(slope_signed_n + roll_n.y, -36.0, 36.0)
	var target_foot_deg_f: float = clampf(slope_signed_f + roll_f.y, -36.0, 36.0)

	var ground_n: Vector2 = fk_joints["active_pivot_n"] as Vector2
	var ground_f: Vector2 = fk_joints["active_pivot_f"] as Vector2
	var tgt_n: Vector2 = fk_ankle_n
	var tgt_f: Vector2 = fk_ankle_f

	if eff_blend_n > 0.01 and near_ik_enabled and is_inside_tree():
		ground_n = world_to_canvas(foot_target_near_world)
		tgt_n = compute_ankle_for_ground_pivot(ground_n, target_foot_deg_n, piv_n, profile)
	if eff_blend_f > 0.01 and far_ik_enabled and is_inside_tree():
		ground_f = world_to_canvas(foot_target_far_world)
		tgt_f = compute_ankle_for_ground_pivot(ground_f, target_foot_deg_f, piv_f, profile)

	diag_near_ground_canvas = ground_n
	diag_far_ground_canvas = ground_f
	diag_near_target_canvas = tgt_n
	diag_far_target_canvas = tgt_f

	# ЭТАП 8 (CSP): Адаптация таза как пересечение допустимых областей досягаемости обеих опор!
	diag_pelvis_conflict = false
	diag_pelvis_priority_foot = -1
	var desired_pelvis_y: float = 0.0
	var hard_lo: float = -max_pelvis_lift_px
	var hard_hi: float = max_pelvis_drop_px
	var has_hard_bounds: bool = false

	if apply_ik and pelvis_adaptation_enabled and (eff_blend_n > 0.1 or eff_blend_f > 0.1):
		var safe_r: float = get_safe_leg_reach()
		var min_r: float = get_min_leg_reach()
		var use_n: bool = near_ik_enabled and eff_blend_n > 0.15
		var use_f: bool = far_ik_enabled and eff_blend_f > 0.15
		var iv_n := Vector3(-max_pelvis_lift_px, max_pelvis_drop_px, 0.0)
		var iv_f := Vector3(-max_pelvis_lift_px, max_pelvis_drop_px, 0.0)
		if use_n:
			iv_n = _feasible_pelvis_interval(fk_hip_n, tgt_n, safe_r, min_r)
		if use_f:
			iv_f = _feasible_pelvis_interval(fk_hip_f, tgt_f, safe_r, min_r)

		if use_n and use_f and iv_n.z > 0.5 and iv_f.z > 0.5:
			var inter_lo: float = maxf(-max_pelvis_lift_px, maxf(iv_n.x, iv_f.x))
			var inter_hi: float = minf(max_pelvis_drop_px, minf(iv_n.y, iv_f.y))
			if inter_lo <= inter_hi:
				# Пересечение найдено -> выбираем точку, ближайшую к авторской позе (0.0)!
				desired_pelvis_y = clampf(0.0, inter_lo, inter_hi)
				hard_lo = inter_lo
				hard_hi = inter_hi
				has_hard_bounds = true
			else:
				# Конфликт двух опор -> выбираем приоритетную ногу без осцилляции!
				diag_pelvis_conflict = true
				var prio_n: bool = (near_locked and not far_locked) or (near_locked == far_locked and p.contact_near >= p.contact_far)
				diag_pelvis_priority_foot = 0 if prio_n else 1
				var piv: Vector3 = iv_n if prio_n else iv_f
				var plo: float = clampf(piv.x, -max_pelvis_lift_px, max_pelvis_drop_px)
				var phi: float = clampf(piv.y, -max_pelvis_lift_px, max_pelvis_drop_px)
				desired_pelvis_y = clampf(0.0, minf(plo, phi), maxf(plo, phi))
				hard_lo = minf(plo, phi)
				hard_hi = maxf(plo, phi)
				has_hard_bounds = true
		elif use_n and iv_n.z > 0.5:
			var nlo: float = clampf(iv_n.x, -max_pelvis_lift_px, max_pelvis_drop_px)
			var nhi: float = clampf(iv_n.y, -max_pelvis_lift_px, max_pelvis_drop_px)
			desired_pelvis_y = clampf(0.0, minf(nlo, nhi), maxf(nlo, nhi))
			hard_lo = minf(nlo, nhi)
			hard_hi = maxf(nlo, nhi)
			has_hard_bounds = true
		elif use_f and iv_f.z > 0.5:
			var flo: float = clampf(iv_f.x, -max_pelvis_lift_px, max_pelvis_drop_px)
			var fhi: float = clampf(iv_f.y, -max_pelvis_lift_px, max_pelvis_drop_px)
			desired_pelvis_y = clampf(0.0, minf(flo, fhi), maxf(flo, fhi))
			hard_lo = minf(flo, fhi)
			hard_hi = maxf(flo, fhi)
			has_hard_bounds = true
		else:
			desired_pelvis_y = clampf(maxf(iv_n.x if use_n else 0.0, iv_f.x if use_f else 0.0), -max_pelvis_lift_px, max_pelvis_drop_px)

	# Критично (Часть II.9): сглаживание таза НЕ должно временно выводить его за допустимый интервал опоры!
	_pelvis_adapt_smooth = PFGrid.damp_float(_pelvis_adapt_smooth, desired_pelvis_y, 26.0, dt)
	if has_hard_bounds and (near_locked or far_locked):
		_pelvis_adapt_smooth = clampf(_pelvis_adapt_smooth, hard_lo, hard_hi)
	diag_pelvis_adapt_y = _pelvis_adapt_smooth

	# Пересобираем корпус и руки на адаптированном тазе в буфер `joints`
	_fill_fk_dict(p, _pelvis_adapt_smooth, joints)

	var hip_n: Vector2 = joints["hip_n"] as Vector2
	var hip_f: Vector2 = joints["hip_f"] as Vector2
	var cur_fk_ankle_n: Vector2 = joints["ankle_n"] as Vector2
	var cur_fk_ankle_f: Vector2 = joints["ankle_f"] as Vector2

	# ЭТАП 11: Индивидуальная Contact IK (в LOCKED: solve строго в tgt без подмешивания уезжающего FK!)
	diag_near_clamped = false
	diag_far_clamped = false
	diag_near_error_px = 0.0
	diag_far_error_px = 0.0
	diag_near_sole_error_px = 0.0
	diag_far_sole_error_px = 0.0
	diag_near_visual_error_px = 0.0
	diag_far_visual_error_px = 0.0
	diag_bone_length_error_px = 0.0

	if eff_blend_n > 0.01:
		var solve_tgt_n: Vector2 = tgt_n if (near_locked and near_lock_strength >= 0.99) else cur_fk_ankle_n.lerp(tgt_n, eff_blend_n)
		var sol_n: Vector4 = PFIKSolver2D.solve_vertical_ik(
			hip_n, solve_tgt_n, profile.thigh_len, profile.shin_len, 1.0, knee_min_bend_deg, knee_max_bend_deg
		)
		var kn_n: Vector2 = hip_n + adir(sol_n.x) * profile.thigh_len
		var an_n: Vector2 = kn_n + adir(sol_n.y) * profile.shin_len
		var fdeg_n: float = target_foot_deg_n if (near_locked and near_lock_strength >= 0.99) else lerpf(p.leg_near.z, target_foot_deg_n, eff_blend_n)
		var fpts_n: Dictionary = compute_foot_points(an_n, fdeg_n, piv_n, profile)
		joints["knee_n"] = kn_n
		joints["ankle_n"] = an_n
		joints["foot_deg_n"] = fdeg_n
		joints["heel_n"] = fpts_n["heel"]
		joints["sole_n"] = fpts_n["sole"]
		joints["toe_n"] = fpts_n["toe"]
		joints["active_pivot_n"] = fpts_n["active"]
		diag_near_clamped = sol_n.z > 0.5
		diag_near_error_px = an_n.distance_to(tgt_n)
		diag_near_sole_error_px = (fpts_n["active"] as Vector2).distance_to(ground_n)
		diag_near_visual_error_px = PFGrid.snap_vec2(fpts_n["active"] as Vector2).distance_to(ground_n)
		diag_bone_length_error_px = maxf(diag_bone_length_error_px, absf(hip_n.distance_to(kn_n) - profile.thigh_len) + absf(kn_n.distance_to(an_n) - profile.shin_len))

	if eff_blend_f > 0.01:
		var solve_tgt_f: Vector2 = tgt_f if (far_locked and far_lock_strength >= 0.99) else cur_fk_ankle_f.lerp(tgt_f, eff_blend_f)
		var sol_f: Vector4 = PFIKSolver2D.solve_vertical_ik(
			hip_f, solve_tgt_f, profile.thigh_len, profile.shin_len, 1.0, knee_min_bend_deg, knee_max_bend_deg
		)
		var kn_f: Vector2 = hip_f + adir(sol_f.x) * profile.thigh_len
		var an_f: Vector2 = kn_f + adir(sol_f.y) * profile.shin_len
		var fdeg_f: float = target_foot_deg_f if (far_locked and far_lock_strength >= 0.99) else lerpf(p.leg_far.z, target_foot_deg_f, eff_blend_f)
		var fpts_f: Dictionary = compute_foot_points(an_f, fdeg_f, piv_f, profile)
		joints["knee_f"] = kn_f
		joints["ankle_f"] = an_f
		joints["foot_deg_f"] = fdeg_f
		joints["heel_f"] = fpts_f["heel"]
		joints["sole_f"] = fpts_f["sole"]
		joints["toe_f"] = fpts_f["toe"]
		joints["active_pivot_f"] = fpts_f["active"]
		diag_far_clamped = sol_f.z > 0.5
		diag_far_error_px = an_f.distance_to(tgt_f)
		diag_far_sole_error_px = (fpts_f["active"] as Vector2).distance_to(ground_f)
		diag_far_visual_error_px = PFGrid.snap_vec2(fpts_f["active"] as Vector2).distance_to(ground_f)
		diag_bone_length_error_px = maxf(diag_bone_length_error_px, absf(hip_f.distance_to(kn_f) - profile.thigh_len) + absf(kn_f.distance_to(an_f) - profile.shin_len))

	# ЭТАП 12: Вторичные движения (волосы + 4-звенная пола плаща)
	var eff_sec_w: float = clampf(p.secondary_weight * secondary_motion_scale, 0.0, 1.0) if apply_secondary else 0.0
	var vel_hair := Vector2(clampf(local_vel.x * 0.020, -2.8, 3.8), clampf(-local_vel.y * 0.014, -2.2, 2.2))
	var desired_hair: Vector2 = p.hair_lag + vel_hair * eff_sec_w
	if apply_secondary:
		_hair_lag_smooth = PFGrid.damp_vec2(_hair_lag_smooth, desired_hair, 14.0, dt)
	else:
		_hair_lag_smooth = p.hair_lag
	joints["hair_lag"] = _hair_lag_smooth

	var pelvis_fin: Vector2 = joints["pelvis"] as Vector2
	var fw_v: Vector2 = joints["fw"] as Vector2
	var up_v: Vector2 = joints["up"] as Vector2
	var coat_root: Vector2 = pelvis_fin + fw_v * (-2.6) + up_v * 1.2
	_step_coat_chain(coat_root, dt, p, local_vel, eff_sec_w)


func solve(dt: float = 0.016, local_vel: Vector2 = Vector2.ZERO) -> void:
	solve_fk_pass(current_pose)
	solve_pelvis_and_ik_pass(dt, local_vel, true, true)


## Вторичная динамика полы плаща (Часть V.32):
## Реагирует на скорость, ускорение/торможение (dv/dt), прыжок/падение/приземление и ветер,
## смешивая авторскую форму позы (p.cloth_flare/lift) с физической инерцией по p.secondary_weight
## и не перекрывая силуэт оружия спереди при атаках!
func _step_coat_chain(root_p: Vector2, dt: float, p: PFPixelPose, local_vel: Vector2, sec_w: float) -> void:
	var seg_len: float = maxf(2.5, profile.coat_tail_length / 3.0)
	var dv: Vector2 = (local_vel - _prev_local_vel) / maxf(0.008, dt)
	_prev_local_vel = local_vel
	# Инерционный отклик на ускорение, торможение и приземление (ограничен, без перехлёста через силуэт оружия!)
	var accel_push := Vector2(clampf(dv.x * 0.0045, -3.5, 4.5), clampf(-dv.y * 0.004, -2.2, 3.2))
	_coat_accel_impulse = PFGrid.damp_vec2(_coat_accel_impulse, accel_push * sec_w, 9.0, dt)

	var vel_flare: float = clampf(local_vel.x * 0.058, -4.0, 11.5) * sec_w + _coat_accel_impulse.x
	var vel_lift: float = clampf(local_vel.y * 0.024, -3.2, 7.0) * sec_w + _coat_accel_impulse.y
	# Смешиваем авторскую форму (flare/lift позы) с физической реакцией; не допускаем выноса плаща вперёд на оружие!
	var flare: float = clampf(p.cloth_flare + vel_flare, -1.8, 15.0)
	var lift: float = clampf(p.cloth_lift + vel_lift, -4.0, 9.5)
	_coat_pts[0] = root_p

	for i in range(1, 4):
		var t_i: float = float(i) / 3.0
		var wave_amp: float = (0.75 + absf(p.cloth_sway) * 1.35 + minf(absf(local_vel.x) * 0.008, 0.85)) * sec_w
		var sway_x: float = sin(_time * 4.4 - float(i) * 1.05) * wave_amp
		var target := root_p + Vector2(
			-1.8 * float(i) - flare * t_i * 0.88 + sway_x,
			seg_len * float(i) * (1.0 - clampf(lift * 0.042, -0.25, 0.48)) - lift * t_i * 0.68
		)
		# Ограничиваем, чтобы пола плаща не залезала впереди торса на оружие во время атак
		target.x = minf(target.x, root_p.x + 1.2)
		if sec_w <= 0.02:
			_coat_pts[i] = target
		else:
			var rate: float = lerpf(34.0, 14.0 - float(i) * 2.0, sec_w)
			_coat_pts[i] = PFGrid.damp_vec2(_coat_pts[i], target, rate, dt)

	for _it in 3:
		_coat_pts[0] = root_p
		for i in range(3):
			var d_vec: Vector2 = _coat_pts[i + 1] - _coat_pts[i]
			var dist: float = d_vec.length()
			if dist > 0.01:
				_coat_pts[i + 1] = _coat_pts[i] + (d_vec / dist) * seg_len
