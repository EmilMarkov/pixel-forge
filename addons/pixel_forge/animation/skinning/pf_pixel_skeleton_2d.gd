@tool
class_name PFPixelSkeleton2D
extends Node2D
## Анатомический 2D-скелет Pixel Skinning System:
## Решает FK + 2-костную IK ног и рук, плавно смешивает позы и внешние оверрайды
## (ступни по ступеням, поворот головы, процедурное приседание/наклон, инерцию плаща и пучка волос).

@export var profile: PFRigProfile = null:
	set(v):
		profile = v
		_ensure_profile()
		solve()

@export var facing_left: bool = false:
	set(v):
		facing_left = v
		solve()

@export_range(2.0, 35.0, 0.5) var pose_smooth_speed: float = 18.0
@export var preview_idle_in_editor: bool = true

var target_pose: PFPixelPose = null
var current_pose: PFPixelPose = null

# Внешние живые каналы от других модулей Pixel Forge
var external_lean_deg: float = 0.0
var external_bob: float = 0.0
var external_crouch: float = 0.0
var external_squash_y: float = 1.0

var head_look_override_deg: float = 0.0
var head_look_weight: float = 0.0

var foot_ik_enabled: bool = false
var foot_ik_weight_override: float = -1.0
var foot_target_near_world: Vector2 = Vector2.ZERO
var foot_target_far_world: Vector2 = Vector2.ZERO

## Решённые суставы в каноническом правом пространстве холста (96x80, origin_px)
var joints: Dictionary = {}

var _coat_pts: PackedVector2Array = PackedVector2Array()
var _coat_vel: PackedVector2Array = PackedVector2Array()
var _hair_lag_smooth: Vector2 = Vector2.ZERO
var _prev_world_pos: Vector2 = Vector2.ZERO
var _has_prev_world: bool = false
var _time: float = 0.0


func _ready() -> void:
	_ensure_profile()
	if target_pose == null:
		target_pose = PFPixelPose.preset_idle(0.0)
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
	_coat_vel.resize(4)
	var base_p := Vector2(profile.origin_px.x - 2.0, profile.origin_px.y - profile.pelvis_height + 2.0)
	var seg: float = profile.coat_tail_length / 3.0
	for i in 4:
		_coat_pts[i] = base_p + Vector2(-float(i) * 1.4, float(i) * seg)
		_coat_vel[i] = Vector2.ZERO


func set_target_pose(pose: PFPixelPose, instant: bool = false) -> void:
	if pose == null:
		return
	target_pose = pose
	if instant or current_pose == null:
		current_pose = pose.clone_pose()
		solve()


func set_foot_ik_world(near_world: Vector2, far_world: Vector2, weight: float = 1.0) -> void:
	foot_ik_enabled = true
	foot_target_near_world = near_world
	foot_target_far_world = far_world
	foot_ik_weight_override = clampf(weight, 0.0, 1.0)


func clear_foot_ik() -> void:
	foot_ik_enabled = false
	foot_ik_weight_override = -1.0


func get_joint_canvas(joint_name: String) -> Vector2:
	return joints.get(joint_name, profile.origin_px if profile != null else Vector2.ZERO) as Vector2


func get_joint_world(joint_name: String) -> Vector2:
	_ensure_profile()
	var cpos: Vector2 = get_joint_canvas(joint_name) - profile.origin_px
	if facing_left:
		cpos.x = -cpos.x
	return global_position + cpos


func get_coat_points_canvas() -> PackedVector2Array:
	return _coat_pts


static func adir(angle_deg: float) -> Vector2:
	var r: float = deg_to_rad(angle_deg)
	return Vector2(sin(r), cos(r))


static func solve_pose_ik(root: Vector2, target: Vector2, l1: float, l2: float, bend: float = 1.0) -> Vector2:
	var dx: float = target.x - root.x
	var dy: float = target.y - root.y
	var max_d: float = maxf(0.1, l1 + l2 - 0.02)
	var min_d: float = absf(l1 - l2) + 0.02
	var d: float = clampf(sqrt(dx * dx + dy * dy), min_d, max_d)
	var base: float = rad_to_deg(atan2(dx, dy))
	var cos_a: float = clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var alpha: float = rad_to_deg(acos(cos_a))
	var a1: float = base + alpha * bend
	var mid: Vector2 = root + adir(a1) * l1
	var a2: float = rad_to_deg(atan2(target.x - mid.x, target.y - mid.y))
	return Vector2(a1, a2)


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.033)
	if dt <= 0.0001:
		return
	_time += dt
	_ensure_profile()

	if Engine.is_editor_hint() and preview_idle_in_editor:
		target_pose = PFPixelPose.preset_idle(_time * 2.4)

	if target_pose == null:
		target_pose = PFPixelPose.preset_idle(_time * 2.2)
	if current_pose == null:
		current_pose = target_pose.clone_pose()
	else:
		var t_blend: float = 1.0 - exp(-pose_smooth_speed * dt)
		current_pose = PFPixelPose.blend(current_pose, target_pose, t_blend)

	# Отслеживаем мировую скорость для естественной инерции плаща и волос
	var world_vel := Vector2.ZERO
	if is_inside_tree():
		if not _has_prev_world:
			_prev_world_pos = global_position
			_has_prev_world = true
		world_vel = (global_position - _prev_world_pos) / dt
		_prev_world_pos = global_position

	var local_vel_x: float = -world_vel.x if facing_left else world_vel.x
	var desired_hair := current_pose.hair_lag + Vector2(clampf(local_vel_x * 0.018, -2.5, 3.5), clampf(-world_vel.y * 0.012, -2.0, 2.0))
	_hair_lag_smooth = _hair_lag_smooth.lerp(desired_hair, 1.0 - exp(-12.0 * dt))

	solve(dt, Vector2(local_vel_x, world_vel.y))


func solve(dt: float = 0.016, local_vel: Vector2 = Vector2.ZERO) -> void:
	_ensure_profile()
	if current_pose == null:
		current_pose = PFPixelPose.preset_idle(0.0)
	if _coat_pts.size() != 4:
		_init_coat_chain()

	var p: PFPixelPose = current_pose
	var orig: Vector2 = profile.origin_px
	var ground_y: float = orig.y - 2.0

	var eff_lean: float = p.lean_deg + external_lean_deg
	var eff_bob: float = p.bob + external_bob
	var eff_crouch: float = p.crouch + external_crouch + (1.0 - external_squash_y) * 5.0
	var eff_head: float = lerpf(p.head_deg, head_look_override_deg, clampf(head_look_weight, 0.0, 1.0))

	var pelvis := Vector2(orig.x + p.root_offset.x, orig.y - profile.pelvis_height + eff_crouch + p.root_offset.y)
	var upper_pelvis := pelvis + Vector2(0.0, eff_bob)

	var l_rad: float = deg_to_rad(eff_lean)
	var up_v := Vector2(sin(l_rad), -cos(l_rad))
	var fw_v := Vector2(cos(l_rad), sin(l_rad))

	var chest: Vector2 = upper_pelvis + fw_v * 0.5 + up_v * (profile.shoulder_local.y * 0.85)
	var sh_base: Vector2 = upper_pelvis + fw_v * profile.shoulder_local.x + up_v * profile.shoulder_local.y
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

	# Ноги: FK или живая 2-костная IK к ступеням / земле
	var hip_n := pelvis + Vector2(-0.8, 0.5)
	var hip_f := pelvis + Vector2(1.0, 0.5)

	var fk_knee_n: Vector2 = hip_n + adir(p.leg_near.x) * profile.thigh_len
	var fk_ankle_n: Vector2 = fk_knee_n + adir(p.leg_near.x - p.leg_near.y) * profile.shin_len

	var fk_knee_f: Vector2 = hip_f + adir(p.leg_far.x) * profile.thigh_len
	var fk_ankle_f: Vector2 = fk_knee_f + adir(p.leg_far.x - p.leg_far.y) * profile.shin_len

	var knee_n: Vector2 = fk_knee_n
	var ankle_n: Vector2 = fk_ankle_n
	var knee_f: Vector2 = fk_knee_f
	var ankle_f: Vector2 = fk_ankle_f

	var ik_w: float = foot_ik_weight_override if foot_ik_weight_override >= 0.0 else p.leg_ik_weight
	if ik_w > 0.02:
		var tgt_n: Vector2 = Vector2(orig.x - 2.6, ground_y - profile.ankle_up)
		var tgt_f: Vector2 = Vector2(orig.x + 3.2, ground_y - profile.ankle_up)
		if foot_ik_enabled and is_inside_tree():
			var rel_n: Vector2 = foot_target_near_world - global_position
			var rel_f: Vector2 = foot_target_far_world - global_position
			if facing_left:
				rel_n.x = -rel_n.x
				rel_f.x = -rel_f.x
			tgt_n = orig + rel_n - Vector2(0.0, profile.ankle_up + 1.5)
			tgt_f = orig + rel_f - Vector2(0.0, profile.ankle_up + 1.5)
		var blend_n: Vector2 = fk_ankle_n.lerp(tgt_n, ik_w)
		var blend_f: Vector2 = fk_ankle_f.lerp(tgt_f, ik_w)
		var ang_n: Vector2 = solve_pose_ik(hip_n, blend_n, profile.thigh_len, profile.shin_len, 1.0)
		var ang_f: Vector2 = solve_pose_ik(hip_f, blend_f, profile.thigh_len, profile.shin_len, 1.0)
		knee_n = hip_n + adir(ang_n.x) * profile.thigh_len
		ankle_n = knee_n + adir(ang_n.y) * profile.shin_len
		knee_f = hip_f + adir(ang_f.x) * profile.thigh_len
		ankle_f = knee_f + adir(ang_f.y) * profile.shin_len

	# Предмет в руке
	var item_anchor: Vector2 = hand_n if p.item_hand == 0 else (hand_f if p.item_hand == 1 else chest + Vector2(-2.0, 2.0))
	var item_dir: Vector2 = adir(p.item_angle_deg)
	var item_root: Vector2 = item_anchor - item_dir * (profile.weapon_length * p.item_grip)
	var item_tip: Vector2 = item_root + item_dir * profile.weapon_length

	# Динамическая 4-звенная пола плаща с плавной физикой и без рывков
	var coat_root: Vector2 = pelvis + fw_v * (-2.6) + up_v * 1.2
	_step_coat_chain(coat_root, dt, p, local_vel)

	joints = {
		"pelvis": pelvis,
		"upper_pelvis": upper_pelvis,
		"chest": chest,
		"neck": neck,
		"fw": fw_v,
		"up": up_v,
		"lean_deg": eff_lean,
		"head_deg": eff_head,
		"shoulder_n": shoulder_n,
		"elbow_n": elbow_n,
		"hand_n": hand_n,
		"shoulder_f": shoulder_f,
		"elbow_f": elbow_f,
		"hand_f": hand_f,
		"hip_n": hip_n,
		"knee_n": knee_n,
		"ankle_n": ankle_n,
		"foot_deg_n": p.leg_near.z,
		"hip_f": hip_f,
		"knee_f": knee_f,
		"ankle_f": ankle_f,
		"foot_deg_f": p.leg_far.z,
		"item_anchor": item_anchor,
		"item_root": item_root,
		"item_tip": item_tip,
		"item_angle_deg": p.item_angle_deg,
		"hair_lag": _hair_lag_smooth,
		"ground_y": ground_y,
	}


func _step_coat_chain(root_p: Vector2, dt: float, p: PFPixelPose, local_vel: Vector2) -> void:
	var seg_len: float = maxf(2.5, profile.coat_tail_length / 3.0)
	var flare: float = p.cloth_flare + clampf(local_vel.x * 0.055, -4.0, 10.0)
	var lift: float = p.cloth_lift + clampf(local_vel.y * 0.022, -3.0, 6.0)
	_coat_pts[0] = root_p

	for i in range(1, 4):
		var t_i: float = float(i) / 3.0
		var sway_x: float = sin(_time * 4.2 - float(i) * 0.9) * (1.1 + absf(p.cloth_sway) * 1.4)
		var target := root_p + Vector2(
			-1.8 * float(i) - flare * t_i * 0.85 + sway_x,
			seg_len * float(i) * (1.0 - clampf(lift * 0.04, -0.25, 0.45)) - lift * t_i * 0.65
		)
		# Пружинное сглаживание (не прыгает на 1 кадр при развороте)
		var rate: float = 16.0 - float(i) * 2.5
		_coat_pts[i] = _coat_pts[i].lerp(target, 1.0 - exp(-rate * dt))

	# Сохраняем длину сегментов плаща
	for _it in 3:
		_coat_pts[0] = root_p
		for i in range(3):
			var d_vec: Vector2 = _coat_pts[i + 1] - _coat_pts[i]
			var dist: float = d_vec.length()
			if dist > 0.01:
				_coat_pts[i + 1] = _coat_pts[i] + (d_vec / dist) * seg_len
