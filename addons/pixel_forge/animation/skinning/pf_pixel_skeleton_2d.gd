@tool
class_name PFPixelSkeleton2D
extends Node2D
## Анатомический 2D-скелет Hybrid Pixel Animation System (Pixel Forge v3):
## - Двухпроходный детерминированный расчёт:
##   1) solve_fk_pass() -> строит чистую авторскую FK-позу (fk_joints);
##   2) solve_pelvis_and_ik_pass() -> адаптирует высоту таза под опоры (Stage 8), применяет
##      ИНДИВИДУАЛЬНУЮ 2-костную Contact IK с ограничениями суставов для каждой ноги (Stage 11),
##      и вторичную физику плаща/волос с настраиваемым весом secondary_weight (Stage 12);
## - Исправлены все критические ошибки:
##   * set_foot_ik_world(..., weight = -1.0) корректно использует вес позы (не обнуляется в 0.0!);
##   * solve_pose_ik() вычисляет обе кости строго по ограниченной цели через PFIKSolver2D.solve_vertical_ik();
##   * Отсутствует принудительное двойное сглаживание поверх crossfade микшера;
##   * Реиспользуемые буферы joints / fk_joints без лишних аллокаций на кадр.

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
## По умолчанию false: настоящий crossfade делает PFLayeredAnimator2D (без двойного мыла!).
## Включайте только при ручной прямой подаче дискретных поз без микшера.
@export var enable_direct_smoothing: bool = false
@export_range(2.0, 40.0, 0.5) var pose_smooth_speed: float = 22.0
@export var manual_pipeline_mode: bool = false
@export var preview_idle_in_editor: bool = true

@export_group("Pelvis & Joint Limits")
@export var pelvis_adaptation_enabled: bool = true
@export_range(0.0, 10.0, 0.5) var max_pelvis_drop_px: float = 6.5
@export_range(0.0, 6.0, 0.5) var max_pelvis_lift_px: float = 2.5
@export_range(1.0, 35.0, 1.0) var knee_min_bend_deg: float = 4.0
@export_range(80.0, 165.0, 1.0) var knee_max_bend_deg: float = 140.0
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

# Индивидуальные каналы Contact IK для ближней (near) и дальней (far) стоп
var foot_ik_enabled: bool = false
var foot_ik_weight_override: float = -1.0  # < 0.0 означает «брать вес из позы»!
var foot_target_near_world: Vector2 = Vector2.ZERO
var foot_target_far_world: Vector2 = Vector2.ZERO

var near_ik_enabled: bool = false
var near_ik_weight_override: float = -1.0
var near_slope_deg: float = 0.0
var near_locked: bool = false

var far_ik_enabled: bool = false
var far_ik_weight_override: float = -1.0
var far_slope_deg: float = 0.0
var far_locked: bool = false

## Повторно используемые буферы суставов (в каноническом правом пространстве холста 96x80)
var fk_joints: Dictionary = {}
var joints: Dictionary = {}

## Диагностические метрики последнего расчёта (для Debug Overlay и QA!)
var diag_pelvis_adapt_y: float = 0.0
var diag_near_ik_weight: float = 0.0
var diag_far_ik_weight: float = 0.0
var diag_near_clamped: bool = false
var diag_far_clamped: bool = false
var diag_near_error_px: float = 0.0
var diag_far_error_px: float = 0.0
var diag_near_target_canvas: Vector2 = Vector2.ZERO
var diag_far_target_canvas: Vector2 = Vector2.ZERO

var _coat_pts: PackedVector2Array = PackedVector2Array()
var _hair_lag_smooth: Vector2 = Vector2.ZERO
var _pelvis_adapt_smooth: float = 0.0
var _prev_world_pos: Vector2 = Vector2.ZERO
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


## ИСПРАВЛЕНИЕ 3.1: передача weight < 0.0 (например -1.0) сохраняет режим «брать вес из позы»,
## а не зажимается в 0.0!
func set_foot_ik_world(near_world: Vector2, far_world: Vector2, weight: float = -1.0) -> void:
	foot_ik_enabled = true
	near_ik_enabled = true
	far_ik_enabled = true
	foot_target_near_world = near_world
	foot_target_far_world = far_world
	foot_ik_weight_override = -1.0 if weight < 0.0 else clampf(weight, 0.0, 1.0)
	near_ik_weight_override = foot_ik_weight_override
	far_ik_weight_override = foot_ik_weight_override


## Независимое управление контактом КАЖДОЙ стопы (для гибридной Contact IK и Foot Locking!).
func set_foot_contact(
	is_near: bool,
	enabled: bool,
	world_pos: Vector2,
	weight_override: float = -1.0,
	slope_deg: float = 0.0,
	locked: bool = false
) -> void:
	var w: float = -1.0 if weight_override < 0.0 else clampf(weight_override, 0.0, 1.0)
	if is_near:
		near_ik_enabled = enabled
		foot_target_near_world = world_pos
		near_ik_weight_override = w
		near_slope_deg = clampf(slope_deg, -38.0, 38.0)
		near_locked = locked
	else:
		far_ik_enabled = enabled
		foot_target_far_world = world_pos
		far_ik_weight_override = w
		far_slope_deg = clampf(slope_deg, -38.0, 38.0)
		far_locked = locked
	foot_ik_enabled = near_ik_enabled or far_ik_enabled


func clear_foot_ik() -> void:
	foot_ik_enabled = false
	near_ik_enabled = false
	far_ik_enabled = false
	foot_ik_weight_override = -1.0
	near_ik_weight_override = -1.0
	far_ik_weight_override = -1.0
	near_locked = false
	far_locked = false
	near_slope_deg = 0.0
	far_slope_deg = 0.0


func reset_secondary_motion() -> void:
	_init_coat_chain()
	_hair_lag_smooth = Vector2.ZERO
	_pelvis_adapt_smooth = 0.0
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


static func adir(angle_deg: float) -> Vector2:
	var r: float = deg_to_rad(angle_deg)
	return Vector2(sin(r), cos(r))


## ИСПРАВЛЕНИЕ 3.6: использует PFIKSolver2D.solve_vertical_ik() с ограниченной целью и лимитами сустава!
static func solve_pose_ik(
	root: Vector2,
	target: Vector2,
	l1: float,
	l2: float,
	bend: float = 1.0,
	min_bend: float = 4.0,
	max_bend: float = 140.0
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
		# Защита от телепортации: рывок > 48px за кадр сбрасывает инерцию вместо взрыва плаща!
		if delta_p.length_squared() > 2304.0:
			reset_secondary_motion()
			return Vector2.ZERO
		world_vel = delta_p / maxf(0.001, dt)
	var lx: float = -world_vel.x if facing_left else world_vel.x
	return Vector2(lx, world_vel.y)


## ПРОХОД 1 (Этап 9 конвейера): строит чистую авторскую FK-позу без IK.
## Заполняет `fk_joints`, чтобы Contact IK знал точные авторские позиции лодыжек и бёдер!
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

	# Руки (FK от угла наклона корпуса)
	var arm_n_sh: float = p.arm_near.x - eff_lean
	var elbow_n: Vector2 = shoulder_n + adir(arm_n_sh) * profile.upper_arm_len
	var hand_n: Vector2 = elbow_n + adir(arm_n_sh + p.arm_near.y) * profile.forearm_len

	var arm_f_sh: float = p.arm_far.x - eff_lean
	var elbow_f: Vector2 = shoulder_f + adir(arm_f_sh) * profile.upper_arm_len
	var hand_f: Vector2 = elbow_f + adir(arm_f_sh + p.arm_far.y) * profile.forearm_len

	# Ноги (чистый FK)
	var hip_n := pelvis + Vector2(-0.8, 0.5)
	var hip_f := pelvis + Vector2(1.0, 0.5)
	var knee_n: Vector2 = hip_n + adir(p.leg_near.x) * profile.thigh_len
	var ankle_n: Vector2 = knee_n + adir(p.leg_near.x - p.leg_near.y) * profile.shin_len
	var knee_f: Vector2 = hip_f + adir(p.leg_far.x) * profile.thigh_len
	var ankle_f: Vector2 = knee_f + adir(p.leg_far.x - p.leg_far.y) * profile.shin_len

	# Предмет в руке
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
	out_d["hip_f"] = hip_f
	out_d["knee_f"] = knee_f
	out_d["ankle_f"] = ankle_f
	out_d["foot_deg_f"] = p.leg_far.z
	out_d["item_anchor"] = item_anchor
	out_d["item_root"] = item_root
	out_d["item_tip"] = item_tip
	out_d["item_angle_deg"] = p.item_angle_deg
	out_d["hair_lag"] = _hair_lag_smooth
	out_d["ground_y"] = ground_y


## ПРОХОД 2 (Этапы 8, 11, 12 конвейера):
## 1) Вычисляет адаптацию таза по высоте опор и досягаемости ног;
## 2) Решает индивидуальную Contact IK для каждой ноги с ограничениями колена и наклоном стопы;
## 3) Обновляет вторичную физику плаща и волос (не ломая контакты стоп!).
func solve_pelvis_and_ik_pass(
	dt: float = 0.016,
	local_vel: Vector2 = Vector2.ZERO,
	apply_ik: bool = true,
	apply_secondary: bool = true
) -> void:
	_ensure_profile()
	if current_pose == null:
		current_pose = PFPixelPose.preset_idle(0.0)
	if fk_joints.is_empty():
		solve_fk_pass(current_pose)
	if _coat_pts.size() != 4:
		_init_coat_chain()

	_time += dt
	var p: PFPixelPose = current_pose
	var orig: Vector2 = profile.origin_px
	var ground_y: float = orig.y - 2.0

	# Индивидуальные веса IK для ближней и дальней стоп (ИСПРАВЛЕНИЕ 3.1: <0 берёт из позы!)
	var w_near: float = 0.0
	var w_far: float = 0.0
	if apply_ik:
		if near_ik_enabled:
			w_near = near_ik_weight_override if near_ik_weight_override >= 0.0 else p.foot_ik_weight_near
		elif not foot_ik_enabled:
			# Автономный режим скелета без FootStepper: уважаем вес позы только в покое
			w_near = p.foot_ik_weight_near * 0.0
		if far_ik_enabled:
			w_far = far_ik_weight_override if far_ik_weight_override >= 0.0 else p.foot_ik_weight_far
		elif not foot_ik_enabled:
			w_far = p.foot_ik_weight_far * 0.0

	diag_near_ik_weight = w_near
	diag_far_ik_weight = w_far

	# Целевые позиции лодыжек в каноническом пространстве холста
	var fk_hip_n: Vector2 = fk_joints["hip_n"] as Vector2
	var fk_hip_f: Vector2 = fk_joints["hip_f"] as Vector2
	var fk_ankle_n: Vector2 = fk_joints["ankle_n"] as Vector2
	var fk_ankle_f: Vector2 = fk_joints["ankle_f"] as Vector2

	var tgt_n: Vector2 = fk_ankle_n
	var tgt_f: Vector2 = fk_ankle_f
	if w_near > 0.01 and near_ik_enabled and is_inside_tree():
		var c_n: Vector2 = world_to_canvas(foot_target_near_world)
		tgt_n = Vector2(c_n.x, c_n.y - profile.ankle_up - 0.6)
	if w_far > 0.01 and far_ik_enabled and is_inside_tree():
		var c_f: Vector2 = world_to_canvas(foot_target_far_world)
		tgt_f = Vector2(c_f.x, c_f.y - profile.ankle_up - 0.6)

	diag_near_target_canvas = tgt_n
	diag_far_target_canvas = tgt_f

	# ЭТАП 8: Адаптация таза ДО финального IK ног (чтобы обе опорные ноги оставались в зоне досягаемости!)
	var desired_pelvis_y: float = 0.0
	if apply_ik and pelvis_adaptation_enabled and (w_near > 0.1 or w_far > 0.1):
		var safe_reach: float = (profile.thigh_len + profile.shin_len) * 0.965
		var drop_req: float = 0.0
		var lift_req: float = 0.0

		if w_near > 0.1:
			var dx_n: float = tgt_n.x - fk_hip_n.x
			var dy_n: float = tgt_n.y - fk_hip_n.y
			var max_dy_n: float = sqrt(maxf(4.0, safe_reach * safe_reach - dx_n * dx_n))
			if dy_n > max_dy_n:
				drop_req = maxf(drop_req, (dy_n - max_dy_n) * w_near)
			# На высокой ступени слегка приподнимаем таз, если нога слишком сильно сжата
			elif dy_n < profile.pelvis_height * 0.52 and w_far < 0.25:
				lift_req = minf(lift_req, (dy_n - profile.pelvis_height * 0.52) * 0.45 * w_near)

		if w_far > 0.1:
			var dx_f: float = tgt_f.x - fk_hip_f.x
			var dy_f: float = tgt_f.y - fk_hip_f.y
			var max_dy_f: float = sqrt(maxf(4.0, safe_reach * safe_reach - dx_f * dx_f))
			if dy_f > max_dy_f:
				drop_req = maxf(drop_req, (dy_f - max_dy_f) * w_far)
			elif dy_f < profile.pelvis_height * 0.52 and w_near < 0.25:
				lift_req = minf(lift_req, (dy_f - profile.pelvis_height * 0.52) * 0.45 * w_far)

		desired_pelvis_y = clampf(drop_req + lift_req, -max_pelvis_lift_px, max_pelvis_drop_px)

	_pelvis_adapt_smooth = PFGrid.damp_float(_pelvis_adapt_smooth, desired_pelvis_y, 24.0, dt)
	diag_pelvis_adapt_y = _pelvis_adapt_smooth

	# Пересобираем корпус и руки на адаптированном тазе в буфер `joints`
	_fill_fk_dict(p, _pelvis_adapt_smooth, joints)

	var hip_n: Vector2 = joints["hip_n"] as Vector2
	var hip_f: Vector2 = joints["hip_f"] as Vector2
	var cur_fk_ankle_n: Vector2 = joints["ankle_n"] as Vector2
	var cur_fk_ankle_f: Vector2 = joints["ankle_f"] as Vector2

	# ЭТАП 11: Индивидуальная Contact IK для ближней и дальней ног с ограничениями суставов
	diag_near_clamped = false
	diag_far_clamped = false
	diag_near_error_px = 0.0
	diag_far_error_px = 0.0

	if w_near > 0.01:
		var blend_n: Vector2 = cur_fk_ankle_n.lerp(tgt_n, w_near)
		var sol_n: Vector4 = PFIKSolver2D.solve_vertical_ik(
			hip_n, blend_n, profile.thigh_len, profile.shin_len, 1.0, knee_min_bend_deg, knee_max_bend_deg
		)
		var kn_n: Vector2 = hip_n + adir(sol_n.x) * profile.thigh_len
		var an_n: Vector2 = kn_n + adir(sol_n.y) * profile.shin_len
		joints["knee_n"] = kn_n
		joints["ankle_n"] = an_n
		diag_near_clamped = sol_n.z > 0.5
		diag_near_error_px = an_n.distance_to(tgt_n) if near_locked else sol_n.w
		# Наклон стопы: склон рельефа + перекат пятка/носок (heel/toe pivot)
		var slope_signed_n: float = -near_slope_deg if facing_left else near_slope_deg
		var pivot_tilt_n: float = p.foot_pivot_near * 14.0
		joints["foot_deg_n"] = lerpf(p.leg_near.z, slope_signed_n + pivot_tilt_n, w_near)

	if w_far > 0.01:
		var blend_f: Vector2 = cur_fk_ankle_f.lerp(tgt_f, w_far)
		var sol_f: Vector4 = PFIKSolver2D.solve_vertical_ik(
			hip_f, blend_f, profile.thigh_len, profile.shin_len, 1.0, knee_min_bend_deg, knee_max_bend_deg
		)
		var kn_f: Vector2 = hip_f + adir(sol_f.x) * profile.thigh_len
		var an_f: Vector2 = kn_f + adir(sol_f.y) * profile.shin_len
		joints["knee_f"] = kn_f
		joints["ankle_f"] = an_f
		diag_far_clamped = sol_f.z > 0.5
		diag_far_error_px = an_f.distance_to(tgt_f) if far_locked else sol_f.w
		var slope_signed_f: float = -far_slope_deg if facing_left else far_slope_deg
		var pivot_tilt_f: float = p.foot_pivot_far * 14.0
		joints["foot_deg_f"] = lerpf(p.leg_far.z, slope_signed_f + pivot_tilt_f, w_far)

	# ЭТАП 12: Вторичные движения (волосы + 4-звенная пола плаща с весом secondary_weight!)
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


## Полный автономный расчёт (когда скелет используется сам по себе без PFAnimationController2D).
func solve(dt: float = 0.016, local_vel: Vector2 = Vector2.ZERO) -> void:
	solve_fk_pass(current_pose)
	solve_pelvis_and_ik_pass(dt, local_vel, true, true)


func _step_coat_chain(root_p: Vector2, dt: float, p: PFPixelPose, local_vel: Vector2, sec_w: float) -> void:
	var seg_len: float = maxf(2.5, profile.coat_tail_length / 3.0)
	var vel_flare: float = clampf(local_vel.x * 0.055, -4.5, 11.0) * sec_w
	var vel_lift: float = clampf(local_vel.y * 0.022, -3.0, 6.5) * sec_w
	var flare: float = p.cloth_flare + vel_flare
	var lift: float = p.cloth_lift + vel_lift
	_coat_pts[0] = root_p

	for i in range(1, 4):
		var t_i: float = float(i) / 3.0
		var sway_x: float = sin(_time * 4.4 - float(i) * 0.95) * (0.9 + absf(p.cloth_sway) * 1.4) * sec_w
		var target := root_p + Vector2(
			-1.8 * float(i) - flare * t_i * 0.85 + sway_x,
			seg_len * float(i) * (1.0 - clampf(lift * 0.04, -0.25, 0.45)) - lift * t_i * 0.65
		)
		if sec_w <= 0.02:
			_coat_pts[i] = target
		else:
			var rate: float = lerpf(32.0, 15.0 - float(i) * 2.2, sec_w)
			_coat_pts[i] = PFGrid.damp_vec2(_coat_pts[i], target, rate, dt)

	for _it in 3:
		_coat_pts[0] = root_p
		for i in range(3):
			var d_vec: Vector2 = _coat_pts[i + 1] - _coat_pts[i]
			var dist: float = d_vec.length()
			if dist > 0.01:
				_coat_pts[i + 1] = _coat_pts[i] + (d_vec / dist) * seg_len
