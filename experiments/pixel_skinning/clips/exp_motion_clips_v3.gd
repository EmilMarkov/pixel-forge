@tool
class_name PFExpMotionClipsV3
extends RefCounted
## Библиотека анимаций и многовидовых проверочных тестов v3 (создана ПОСЛЕ фиксации renderer_v3/, §§50–69):
##   1) `whirling_resonance_assault` (3.20 с, 8 фаз): сложная боевая последовательность с перекрёстным шагом,
##      полноценным 360° разворотом без мгновенного флипа, выпадом камертоном на камеру (Foreshortening!),
##      задними 3/4 ракурсами, реверсом с запаздыванием плеч и завершающим широким ударом.
##   2) Слои пространственных визуальных ориентаций (Visual Orientation Layer) поверх 4 существующих клипов
##      БЕЗ изменения их логических костей (`exp_motion_clips.gd` и `exp_motion_clips_v2.gd` нетронуты!).
##   3) 360° Multi-View Rotation Test (4.00 с) — полный плавный оборот полноценной Миры через 359° -> 0°.
##   4) Independent Part Orientation Test (3.20 с) — независимый поворот головы, таза, рук, ног и камертона.
##   5) Foreshortening Comparison Test (3.20 с) — рука, нога и камертон в направлении камеры (v2 vs v3).

const MASTER_DURATION := 3.20
const ROTATION_DURATION := 4.00


static func _p(
	root_off: Vector2,
	pelvis_sh: Vector2,
	bob: float,
	lean: float,
	crouch: float,
	shrug: float,
	head: float,
	arm_n: Vector2,
	arm_f: Vector2,
	leg_n: Vector3,
	leg_f: Vector3,
	item_ang: float,
	item_front: bool = true,
	item_grip: float = 0.16,
	cloth_flare: float = 0.2,
	cloth_sway: float = 0.0,
	cloth_lift: float = 0.0,
	hair_lag: Vector2 = Vector2.ZERO,
	ct_n: float = 0.0,
	ct_f: float = 0.0,
	item_hand: int = 0
) -> PFPixelPose:
	var pose := PFPixelPose.new()
	pose.root_offset = root_off
	pose.pelvis_shift = pelvis_sh
	pose.bob = bob
	pose.lean_deg = lean
	pose.crouch = crouch
	pose.shoulder_shrug = shrug
	pose.head_deg = head
	pose.arm_near = arm_n
	pose.arm_far = arm_f
	pose.leg_near = leg_n
	pose.leg_far = leg_f
	pose.item_hand = item_hand
	pose.item_angle_deg = item_ang
	pose.item_grip = item_grip
	pose.item_front = item_front
	pose.smear_alpha = 0.0
	pose.smear_arc_deg = 0.0
	pose.cloth_flare = cloth_flare
	pose.cloth_sway = cloth_sway
	pose.cloth_lift = cloth_lift
	pose.hair_lag = hair_lag
	pose.contact_near = ct_n
	pose.contact_far = ct_f
	return pose


static func _smoothstep(a: float, b: float, x: float) -> float:
	var t: float = clampf((x - a) / maxf(0.0001, b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _sample_curve(pts: Array[Vector2], t_sec: float) -> float:
	if pts.is_empty():
		return 0.0
	if t_sec <= pts[0].x:
		return pts[0].y
	for i in range(pts.size() - 1):
		if t_sec <= pts[i + 1].x:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var u: float = clampf((t_sec - a.x) / maxf(0.0001, b.x - a.x), 0.0, 1.0)
			u = u * u * (3.0 - 2.0 * u)
			return lerpf(a.y, b.y, u)
	return pts[pts.size() - 1].y


# ============================================================================== 1. ANIMATION 05: WHIRLING RESONANCE ASSAULT (3.20s, §§50–58)
static func build_whirling_resonance_assault() -> PFPixelPoseClip:
	var clip := PFPixelPoseClip.new()
	clip.clip_name = "whirling_resonance_assault"
	clip.duration = MASTER_DURATION
	clip.loop = false

	# Phase 1: Cross-step Preparation (0.00 - 0.36s)
	var w0 := _p(
		Vector2.ZERO, Vector2.ZERO, 0.0, 8.0, 2.2, 0.0, 6.0,
		Vector2(6.0, 32.0), Vector2(-12.0, 30.0),
		Vector3(14.0, 24.0, 0.0), Vector3(-18.0, 18.0, 6.0),
		34.0, true, 0.16, 0.20, 0.0, 0.0, Vector2.ZERO, 1.0, 1.0
	)
	# 0.24s — Перекрёстный шаг, оружие уведено назад за корпус, плечи и таз скручиваются в разные стороны!
	var w1 := _p(
		Vector2(0.0, 0.8), Vector2(-0.8, 0.0), 0.4, 16.0, 5.2, -0.3, 12.0,
		Vector2(-48.0, 44.0), Vector2(42.0, 54.0),
		Vector3(-22.0, 38.0, 6.0), Vector3(32.0, 44.0, 0.0),
		-64.0, false, 0.16, 0.55, -0.25, 0.08, Vector2(-1.0, 0.3), 0.8, 1.0
	)

	# Phase 2: First Rotation (0.36 - 0.76s)
	# 0.54s — Вход в активный разворот, перенос веса на опорную ногу, широкий круговой вынос камертона!
	var w2 := _p(
		Vector2(0.0, -0.8), Vector2(0.4, 0.0), -0.2, 10.0, 3.6, 0.4, 6.0,
		Vector2(54.0, 28.0), Vector2(-56.0, 36.0),
		Vector3(26.0, 36.0, 0.0), Vector3(-28.0, 48.0, 12.0),
		42.0, true, 0.16, 1.15, 0.35, 0.22, Vector2(1.4, 0.0), 1.0, 0.3
	)

	# Phase 3: Toward-camera Strike (0.76 - 1.04s) — главный тест перспективного укорочения (§53)!
	# 0.88s — Мощный выпад/рубящий удар с выраженным движением рабочей руки и камертона НА ЗРИТЕЛЯ!
	var w3 := _p(
		Vector2(0.0, 0.6), Vector2(1.2, 0.0), 0.2, 18.0, 5.8, 0.6, 12.0,
		Vector2(86.0, 16.0), Vector2(-62.0, 42.0),
		Vector3(38.0, 46.0, 0.0), Vector3(-34.0, 34.0, 16.0),
		78.0, true, 0.16, 1.38, 0.42, 0.26, Vector2(2.0, 0.2), 1.0, 1.0
	)
	# 1.00s — Короткий читаемый акцент-удержание удара к камере!
	var w4 := _p(
		Vector2(0.0, 0.8), Vector2(1.4, 0.0), 0.3, 20.0, 6.0, 0.5, 14.0,
		Vector2(92.0, 18.0), Vector2(-66.0, 44.0),
		Vector3(40.0, 48.0, 0.0), Vector3(-36.0, 32.0, 16.0),
		84.0, true, 0.16, 1.32, 0.30, 0.22, Vector2(1.8, 0.2), 1.0, 1.0
	)

	# Phase 4: Rotational Follow-through (1.04 - 1.48s) — продолжение поворота в задние 3/4 и спину!
	# 1.28s — Инерционный оборот спиной к камере (180°/225°), оружие заходит сбоку и за корпус!
	var w5 := _p(
		Vector2(0.0, 0.2), Vector2(-0.6, 0.0), 0.0, 12.0, 4.4, 0.2, 8.0,
		Vector2(-64.0, 36.0), Vector2(64.0, 34.0),
		Vector3(-24.0, 34.0, 8.0), Vector3(30.0, 38.0, 0.0),
		-108.0, false, 0.16, 1.40, -0.45, 0.30, Vector2(-2.2, 0.0), 0.7, 1.0
	)

	# Phase 5: Reversal (1.48 - 1.88s) — торможение вращения, низкий присед, реверс с запаздыванием плеч!
	# 1.68s — Глубокий перенос веса, колени согнуты, подготовка к обратному мощному удару!
	var w6 := _p(
		Vector2(0.0, 1.6), Vector2(-1.0, 0.0), 0.6, 24.0, 8.4, -0.6, 16.0,
		Vector2(-82.0, 56.0), Vector2(54.0, 58.0),
		Vector3(-34.0, 72.0, 12.0), Vector3(42.0, 78.0, 0.0),
		-132.0, false, 0.16, 0.95, -0.20, 0.14, Vector2(-1.4, 0.6), 1.0, 1.0
	)

	# Phase 6: Finishing Sweep (1.88 - 2.24s) — мощный широкий завершающий удар с обратным разворотом!
	# 2.04s — Пик широкого обратного удара перед корпусом, смена опорной ноги!
	var w7 := _p(
		Vector2(0.0, 0.8), Vector2(2.2, 0.0), 0.3, 28.0, 6.2, 0.8, 20.0,
		Vector2(106.0, 10.0), Vector2(-68.0, 30.0),
		Vector3(46.0, 48.0, 0.0), Vector3(-44.0, 24.0, 18.0),
		98.0, true, 0.16, 1.48, 0.45, 0.28, Vector2(2.4, 0.2), 1.0, 0.9
	)
	# 2.22s — Довод широкого удара
	var w8 := _p(
		Vector2(0.0, 0.6), Vector2(1.8, 0.0), 0.2, 22.0, 5.0, 0.4, 16.0,
		Vector2(124.0, 24.0), Vector2(-46.0, 48.0),
		Vector3(40.0, 42.0, 0.0), Vector3(-36.0, 28.0, 12.0),
		128.0, true, 0.16, 1.05, -0.15, 0.14, Vector2(1.4, 0.2), 1.0, 1.0
	)

	# Phase 7: Recovery (2.24 - 2.84s)
	var w9 := _p(
		Vector2(0.0, 0.2), Vector2(0.5, 0.0), 0.1, 12.0, 3.2, 0.0, 8.0,
		Vector2(22.0, 38.0), Vector2(-18.0, 34.0),
		Vector3(20.0, 30.0, 0.0), Vector3(-22.0, 22.0, 6.0),
		48.0, true, 0.16, 0.42, 0.10, 0.04, Vector2(0.5, 0.1), 1.0, 1.0
	)

	# Phase 8: Final Stance (2.84 - 3.20s)
	var w10 := w0.clone_pose()

	clip.add_keyframe(0.0000, w0, "ease_in_out")
	clip.add_keyframe(0.0750, w1, "ease_in_out")
	clip.add_keyframe(0.1688, w2, "ease_in")
	clip.add_keyframe(0.2750, w3, "ease_out")
	clip.add_keyframe(0.3125, w4, "ease_in_out")
	clip.add_keyframe(0.4000, w5, "linear")
	clip.add_keyframe(0.5250, w6, "ease_in_out")
	clip.add_keyframe(0.6375, w7, "ease_out")
	clip.add_keyframe(0.6938, w8, "ease_in_out")
	clip.add_keyframe(0.8375, w9, "ease_out")
	clip.add_keyframe(1.0000, w10, "ease_out")
	return clip


# ============================================================================== 2. ОБЩИЕ КРИВЫЕ ПЕРЕМЕЩЕНИЯ, ПРОГИБА И VISUAL ORIENTATION LAYER
static func get_displacement_x(anim_id: String, t_sec: float) -> float:
	if anim_id == "whirling_resonance_assault":
		var p1: float = _smoothstep(0.12, 0.44, t_sec) * 8.0
		var p2: float = _smoothstep(0.60, 1.08, t_sec) * 14.0
		var p3: float = _smoothstep(1.64, 2.20, t_sec) * 16.0
		return -19.0 + p1 + p2 + p3
	return PFExpMotionClipsV2.get_displacement_x(anim_id, t_sec)


static func get_spine_arch_px(anim_id: String, t_sec: float) -> float:
	if anim_id == "whirling_resonance_assault":
		var strike_a: float = _smoothstep(0.72, 0.92, t_sec) * (1.0 - _smoothstep(1.02, 1.24, t_sec))
		var rev_curl: float = _smoothstep(1.48, 1.68, t_sec) * (1.0 - _smoothstep(1.80, 2.00, t_sec))
		var fin_a: float = _smoothstep(1.90, 2.06, t_sec) * (1.0 - _smoothstep(2.16, 2.40, t_sec))
		return strike_a * 1.4 - rev_curl * 1.6 + fin_a * 1.5
	return PFExpMotionClipsV2.get_spine_arch_px(anim_id, t_sec)


## Legacy body_yaw_deg для сопоставимого воспроизведения на Mira A (v2 Orig) и Mira B (v2 Improved Art)!
static func get_legacy_body_yaw_deg(anim_id: String, t_sec: float) -> float:
	if anim_id == "whirling_resonance_assault":
		# Преобразуется из непрерывного atlas_yaw обратно в legacy-конвенцию (90 - atlas_yaw)!
		var ay: float = get_whirling_atlas_yaw(t_sec)
		return fposmod((90.0 - ay) + 180.0, 360.0) - 180.0
	return PFExpMotionClipsV2.get_body_yaw_deg(anim_id, t_sec)


## Непрерывная кривая 360° разворота корпуса в Whirling Resonance Assault (в системе 0=Front, 90=Right, 180=Back, 270=Left):
static func get_whirling_atlas_yaw(t_sec: float) -> float:
	# 0.00s: 90°(Right) -> 0.24s: 118°(coil back-right) -> 0.56s: 42°(FR) -> 0.88s: 6°(Front toward camera!)
	# -> 1.14s: -48°(312° FL) -> 1.32s: -115°(245° BL) -> 1.54s: -176°(184° Full Back!) -> 1.74s: -215°(145° BR)
	# -> 2.04s: -318°(42° FR sweep!) -> 2.44s: -282°(78°) -> 2.84s: -270°(90° Right!)
	var pts: Array[Vector2] = [
		Vector2(0.00, 90.0),
		Vector2(0.24, 118.0),
		Vector2(0.54, 42.0),
		Vector2(0.86, 6.0),
		Vector2(1.02, -14.0),
		Vector2(1.24, -108.0),
		Vector2(1.48, -175.0),
		Vector2(1.72, -214.0),
		Vector2(2.04, -318.0),
		Vector2(2.38, -284.0),
		Vector2(2.84, -270.0),
		Vector2(3.20, -270.0),
	]
	return fposmod(_sample_curve(pts, t_sec), 360.0)


## Применяет независимый Visual Orientation Layer к `PFExpPixelSkin2DV3` для любой из 5 анимаций!
## НЕ изменяет логические кости скелета (§25, §44–45).
static func apply_v3_visual_orientations(skin: PFExpPixelSkin2DV3, anim_id: String, t_sec: float, enable_extra_curves: bool = true) -> void:
	skin.reset_visual_orientations()
	skin.spine_arch_px = get_spine_arch_px(anim_id, t_sec)

	if not enable_extra_curves:
		# Режим честного сопоставления с теми же параметрами, что у v2 (§44)!
		skin.use_atlas_yaw_direct = false
		skin.body_yaw_deg = get_legacy_body_yaw_deg(anim_id, t_sec)
		return

	match anim_id:
		"dynamic_combat_run":
			# Живой лёгкий противоход плеч и таза при беге + лёгкий поворот камертона в махе!
			var cyc: float = fposmod(t_sec / PFExpMotionClips.RUN_DURATION, 1.0) * TAU
			skin.use_atlas_yaw_direct = true
			skin.atlas_yaw_deg = 90.0 + sin(cyc) * 16.0
			skin.pelvis_yaw_offset_deg = -sin(cyc) * 18.0
			skin.head_yaw_offset_deg = -sin(cyc) * 14.0 # голова стабилизирована вперёд!
			skin.weapon_yaw_deg = 22.0 + sin(cyc + 0.5) * 24.0
		"acrobatic_shoulder_roll":
			# В перекате через плечо корпус реально уходит в спину 3/4 (135°->158°->90°), открывая спину и сумку (§47)!
			skin.use_atlas_yaw_direct = true
			skin.atlas_yaw_deg = _sample_curve([
				Vector2(0.00, 90.0), Vector2(0.24, 118.0), Vector2(0.56, 156.0),
				Vector2(0.84, 140.0), Vector2(1.12, 96.0), Vector2(1.50, 90.0), Vector2(3.20, 90.0),
			], t_sec)
			skin.pelvis_yaw_offset_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.32, -16.0), Vector2(0.68, 18.0), Vector2(1.20, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.weapon_yaw_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.45, 76.0), Vector2(0.95, 45.0), Vector2(1.40, 0.0), Vector2(3.20, 0.0),
			], t_sec)
		"resonance_combo":
			# В 3-ударном комбо: независимый поворот головы, запаздывание таза и пространственное вращение камертона (§48)!
			var base_ay: float = fposmod(90.0 - PFExpMotionClips.get_body_yaw_deg(anim_id, t_sec), 360.0)
			skin.use_atlas_yaw_direct = true
			skin.atlas_yaw_deg = base_ay
			# Таз чуть запаздывает за плечами на разворотах 1-го и 2-го удара
			skin.pelvis_yaw_offset_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.24, -22.0), Vector2(0.48, 24.0),
				Vector2(0.96, -26.0), Vector2(1.22, 28.0), Vector2(1.55, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			# Голова удерживает взгляд на цели вправо до самого пика вращения
			skin.head_yaw_offset_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.32, 24.0), Vector2(0.68, -26.0),
				Vector2(1.12, 18.0), Vector2(1.45, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			# Пространственный разворот камертона и лёгкое укорочение при прохождении перед грудью!
			skin.weapon_yaw_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.24, 48.0), Vector2(0.48, 0.0),
				Vector2(0.95, 82.0), Vector2(1.18, 40.0), Vector2(1.98, 46.0), Vector2(2.34, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.arm_near_foreshorten = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.42, 0.0), Vector2(0.48, 0.45), Vector2(0.62, 0.0),
				Vector2(1.22, 0.0), Vector2(1.28, 0.50), Vector2(1.44, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.weapon_foreshorten = skin.arm_near_foreshorten * 0.85
		"aerial_reversal_kick":
			# Противоход плеч и таза в воздухе, ударная нога в ракурсе + sole_kick, открытая ладонь на полу (§49)!
			var base_ay_k: float = fposmod(90.0 - PFExpMotionClipsV2.get_body_yaw_deg(anim_id, t_sec), 360.0)
			skin.use_atlas_yaw_direct = true
			skin.atlas_yaw_deg = base_ay_k
			skin.pelvis_yaw_offset_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.48, -28.0), Vector2(0.94, 34.0),
				Vector2(1.10, 28.0), Vector2(1.82, -20.0), Vector2(2.50, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.head_yaw_offset_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.55, 22.0), Vector2(0.98, -32.0),
				Vector2(1.84, 18.0), Vector2(2.50, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.leg_near_yaw_offset_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.86, 0.0), Vector2(0.96, -38.0), Vector2(1.12, -24.0), Vector2(1.44, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.weapon_yaw_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.50, 44.0), Vector2(0.96, 20.0), Vector2(1.84, 36.0), Vector2(2.60, 0.0), Vector2(3.20, 0.0),
			], t_sec)
		"whirling_resonance_assault":
			skin.use_atlas_yaw_direct = true
			skin.atlas_yaw_deg = get_whirling_atlas_yaw(t_sec)
			# Независимый таз (Phase 1 противоход + Phase 5 таз опережает реверс плеч!)
			skin.pelvis_yaw_offset_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.24, -46.0), Vector2(0.54, 18.0),
				Vector2(0.90, -16.0), Vector2(1.32, 22.0), Vector2(1.66, -42.0),
				Vector2(2.04, 24.0), Vector2(2.55, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			# Независимая голова (смотрит на цель в Phase 1, на камеру в Phase 3, завершает поворот отдельно в Phase 7!)
			skin.head_yaw_offset_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.26, -28.0), Vector2(0.62, 22.0),
				Vector2(0.90, -4.0), Vector2(1.34, 26.0), Vector2(1.74, -34.0),
				Vector2(2.06, 22.0), Vector2(2.48, -14.0), Vector2(2.86, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			# Phase 3 (0.76..1.04s): сильный выпад рабочей рукой и камертоном НА КАМЕРУ (Foreshortening!)
			skin.arm_near_foreshorten = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.66, 0.0), Vector2(0.86, 0.92), Vector2(1.00, 0.88),
				Vector2(1.18, 0.0), Vector2(1.36, -0.45), Vector2(1.62, 0.0),
				Vector2(2.02, 0.45), Vector2(2.26, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.arm_far_foreshorten = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.86, -0.35), Vector2(1.34, 0.35), Vector2(1.80, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.weapon_foreshorten = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.68, 0.0), Vector2(0.88, 0.96), Vector2(1.02, 0.90),
				Vector2(1.18, 0.0), Vector2(1.38, -0.60), Vector2(1.68, 0.0), Vector2(3.20, 0.0),
			], t_sec)
			skin.weapon_yaw_deg = _sample_curve([
				Vector2(0.00, 0.0), Vector2(0.26, 46.0), Vector2(0.56, 82.0),
				Vector2(0.88, 0.0), Vector2(1.24, 86.0), Vector2(1.68, 44.0),
				Vector2(2.04, 18.0), Vector2(2.44, 48.0), Vector2(2.84, 0.0), Vector2(3.20, 0.0),
			], t_sec)


static func get_whirling_phase_label(t_sec: float) -> String:
	if t_sec < 0.36:
		return "1. Cross-step Prep (Independent Head/Pelvis)"
	elif t_sec < 0.76:
		return "2. First Rotation (360° Multi-View Turn)"
	elif t_sec < 1.04:
		return "3. Toward-Camera Strike (Foreshortening!)"
	elif t_sec < 1.48:
		return "4. Rotational Follow-through (Back 3/4 & Back)"
	elif t_sec < 1.88:
		return "5. Reversal (Pelvis Leads Shoulders)"
	elif t_sec < 2.24:
		return "6. Finishing Sweep (Weapon Multi-View)"
	elif t_sec < 2.84:
		return "7. Recovery (Head Follow-through)"
	return "8. Final Stance"


# ============================================================================== 3. 360° MULTI-VIEW ROTATION TEST (4.00s, §§60–61)
static func build_rotation_360_pose(t_sec: float) -> Dictionary:
	var ang: float = fposmod((t_sec / ROTATION_DURATION) * 360.0, 360.0)
	var th: float = deg_to_rad(ang)
	# Анатомически согласованная проекция relaxed A-pose при полном повороте 0° -> 360°!
	var p := PFPixelPose.new()
	p.lean_deg = 2.0
	p.crouch = 1.0
	p.head_deg = 2.0
	p.arm_near = Vector2(-18.0 * cos(th) - 8.0 * sin(th), 14.0)
	p.arm_far = Vector2(18.0 * cos(th) + 8.0 * sin(th), 14.0)
	p.leg_near = Vector3(-6.0 * cos(th) + 5.0 * sin(th), 8.0, 0.0)
	p.leg_far = Vector3(6.0 * cos(th) - 5.0 * sin(th), 8.0, 0.0)
	p.item_hand = 3 # без оружия, чтобы были видны обе руки, сумка, пояс и юбка!
	p.cloth_flare = 0.12
	return {"pose": p, "atlas_yaw": ang, "legacy_yaw": fposmod((90.0 - ang) + 180.0, 360.0) - 180.0}


# ============================================================================== 4. INDEPENDENT PART ORIENTATION TEST (3.20s, §§62, 68)
static func eval_independent_parts_test(t_sec: float) -> Dictionary:
	var u: float = fposmod(t_sec / MASTER_DURATION, 1.0)
	var cyc: float = u * TAU
	var torso_yaw: float = _sample_curve([
		Vector2(0.00, 90.0), Vector2(0.80, 15.0), Vector2(1.60, 145.0),
		Vector2(2.40, 320.0), Vector2(3.20, 90.0),
	], t_sec)
	# Голова вращается НЕЗАВИСИМО (в противоположном направлении + наклон вверх/вниз)!
	var head_off: float = sin(cyc * 2.0) * 68.0
	var head_p: float = sin(cyc * 3.0) * 24.0
	# Таз контр-вращается независимо от груди!
	var pelvis_off: float = -sin(cyc) * 46.0
	# Правая рука высоко поднимается и работает камертоном, левая остаётся спокойной!
	var arm_r_raise: float = 18.0 + 125.0 * (0.5 - 0.5 * cos(cyc))
	var leg_r_lift: float = 12.0 + 68.0 * maxf(0.0, sin(cyc - 0.8))
	var leg_r_knee: float = 18.0 + 72.0 * maxf(0.0, sin(cyc - 0.8))

	var p := PFPixelPose.new()
	p.lean_deg = 6.0 * sin(cyc)
	p.crouch = 2.0
	p.head_deg = 0.0
	p.arm_near = Vector2(arm_r_raise, 28.0 + 30.0 * sin(cyc * 2.0))
	p.arm_far = Vector2(-14.0, 24.0)
	p.leg_near = Vector3(leg_r_lift, leg_r_knee, 0.0)
	p.leg_far = Vector3(-14.0, 16.0, 4.0)
	p.item_hand = 0
	p.item_angle_deg = 32.0 + 125.0 * (0.5 - 0.5 * cos(cyc))
	p.item_front = true
	p.item_grip = 0.16
	p.cloth_flare = 0.25

	var w_yaw: float = fposmod(t_sec * 165.0, 180.0) # независимый поворот камертона вокруг оси!
	var w_fore: float = maxf(0.0, sin(cyc * 2.0 - 0.4)) * 0.85
	var phase_txt := "Torso=%.0f° | PelvisOff=%+.0f° | HeadOff=%+.0f° | ForkYaw=%.0f°" % [torso_yaw, pelvis_off, head_off, w_yaw]
	return {
		"pose": p,
		"atlas_yaw": fposmod(torso_yaw, 360.0),
		"pelvis_off": pelvis_off,
		"head_off": head_off,
		"head_pitch": head_p,
		"leg_n_off": -42.0 * maxf(0.0, sin(cyc - 0.8)),
		"weapon_yaw": w_yaw,
		"weapon_fore": w_fore,
		"arm_n_fore": w_fore * 0.65,
		"label": phase_txt,
	}


# ============================================================================== 5. FORESHORTENING COMPARISON TEST (3.20s, §§34–37, 69)
static func eval_foreshortening_test(t_sec: float) -> Dictionary:
	var p := PFPixelPose.new()
	p.lean_deg = 8.0
	p.crouch = 2.4
	p.head_deg = 4.0
	p.arm_near = Vector2(10.0, 32.0)
	p.arm_far = Vector2(-14.0, 28.0)
	p.leg_near = Vector3(14.0, 22.0, 0.0)
	p.leg_far = Vector3(-18.0, 18.0, 4.0)
	p.item_hand = 0
	p.item_angle_deg = 34.0
	p.item_front = true
	p.item_grip = 0.16
	p.cloth_flare = 0.22

	var atlas_y: float = 52.0 # полуоборот 3/4 грудью, чтобы укорочение к камере читалось максимально ясно!
	var arm_n_f: float = 0.0
	var leg_n_f: float = 0.0
	var wpn_f: float = 0.0
	var wpn_y: float = 0.0
	var lbl := ""

	if t_sec < 1.08:
		# 1. Выпад и тянущаяся рука прямо на зрителя!
		var w: float = sin(clampf(t_sec / 1.08, 0.0, 1.0) * PI)
		p.lean_deg = 8.0 + 14.0 * w
		p.arm_near = Vector2(10.0 + 78.0 * w, 32.0 - 22.0 * w)
		p.arm_far = Vector2(-14.0 - 38.0 * w, 28.0 + 16.0 * w)
		p.item_hand = 3 # сначала чистая рука и кисть без оружия!
		atlas_y = lerpf(62.0, 22.0, w)
		arm_n_f = w * 0.96
		lbl = "1. ARM & HAND TOWARD CAMERA (Foreshortening = %.2f)" % arm_n_f
	elif t_sec < 2.14:
		# 2. Высокий выпад/удар ногой в сторону зрителя!
		var w: float = sin(clampf((t_sec - 1.08) / 1.06, 0.0, 1.0) * PI)
		p.lean_deg = 8.0 - 24.0 * w
		p.leg_near = Vector3(14.0 + 84.0 * w, 22.0 - 16.0 * w, -10.0 * w)
		p.leg_far = Vector3(-18.0, 18.0 + 14.0 * w, 4.0)
		p.arm_near = Vector2(-38.0 * w, 38.0)
		p.arm_far = Vector2(44.0 * w, 34.0)
		p.item_hand = 3
		atlas_y = lerpf(62.0, 20.0, w)
		leg_n_f = w * 0.95
		lbl = "2. LEG & BOOT TOWARD CAMERA (Foreshortening = %.2f)" % leg_n_f
	else:
		# 3. Выпад и вращение латунного камертона прямо на зрителя!
		var u3: float = clampf((t_sec - 2.14) / 1.06, 0.0, 1.0)
		var w: float = sin(u3 * PI)
		p.lean_deg = 8.0 + 16.0 * w
		p.arm_near = Vector2(10.0 + 82.0 * w, 32.0 - 20.0 * w)
		p.arm_far = Vector2(-14.0 - 36.0 * w, 32.0)
		p.item_angle_deg = 34.0 + 52.0 * w
		atlas_y = lerpf(56.0, 18.0, w)
		arm_n_f = w * 0.82
		wpn_f = w * 0.98
		wpn_y = u3 * 180.0
		lbl = "3. BRASS TUNING FORK TOWARD CAMERA + AXIAL ROLL (Fore=%.2f, Yaw=%.0f°)" % [wpn_f, wpn_y]

	return {
		"pose": p,
		"atlas_yaw": atlas_y,
		"legacy_yaw": fposmod((90.0 - atlas_y) + 180.0, 360.0) - 180.0,
		"arm_n_fore": arm_n_f,
		"leg_n_fore": leg_n_f,
		"wpn_fore": wpn_f,
		"wpn_yaw": wpn_y,
		"label": lbl,
	}
