@tool
class_name PFExpMotionClipsV2
extends RefCounted
## Библиотека новых анимаций v2 для независимой проверки обобщаемости (§§36–49):
## 1) `aerial_reversal_kick` (3.20 с) — сложная 9-фазная воздушная атака (Preparation -> Takeoff ->
##    Aerial Wind-up -> Horizontal Reversal Kick -> Follow-through -> Landing Prep ->
##    Low 3-Point Landing с опорой свободной руки о землю -> Recovery -> Final Pose),
##    созданная ПОСЛЕ фиксации рендерера v2 и набора частей v2!
## 2) `pose_stress_test` (3.20 с) — плавный непрерывный стресс-тест всей Миры через 10 предельных поз:
##    глубокий присед, руки над головой, сильный сгиб локтей, колено к груди, вытянутая нога вперёд,
##    перекрест рук, глубокий наклон вперёд, прогиб назад, полный разворот торса (-72°..+68°), раскрытие.
##
## ЧЕСТНОСТЬ ЭКСПЕРИМЕНТА:
## - Исходные 3 клипа из `exp_motion_clips.gd` НЕ изменялись ни на один параметр!
## - Все 4 персонажа (Mira A Ref, Mira B Hybrid, Mira C v1, Mira D v2) получают 100% одинаковую
##   скелетную позу, тайминг, горизонтальное перемещение и кривые разворота (smear_alpha = 0.0).

const MASTER_DURATION := 3.20
const KICK_DURATION := 3.20
const STRESS_DURATION := 3.20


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


# ============================================================================== 1. AERIAL REVERSAL KICK (3.20 с, §§37-47)
static func build_aerial_reversal_kick() -> PFPixelPoseClip:
	var clip := PFPixelPoseClip.new()
	clip.clip_name = "aerial_reversal_kick"
	clip.duration = KICK_DURATION
	clip.loop = false

	# Phase 1: Preparation (0.00 - 0.32s)
	# 0.00s — Стойка готовности (камертон в ближней руке, стабильная опора)
	var k0 := _p(
		Vector2(0.0, 0.0), Vector2(0.0, 0.0), 0.0, 8.0, 2.2, 0.0, 6.0,
		Vector2(4.0, 34.0), Vector2(-10.0, 32.0),
		Vector3(14.0, 26.0, 0.0), Vector3(-20.0, 20.0, 6.0),
		34.0, true, 0.16, 0.18, 0.0, 0.0, Vector2.ZERO, 1.0, 1.0
	)
	# 0.18s — Зарядка-присед и предварительный закрут корпуса перед отталкиванием
	var k1 := _p(
		Vector2(0.0, 1.4), Vector2(-1.2, 0.0), 0.6, 24.0, 8.6, -0.6, 18.0,
		Vector2(-36.0, 52.0), Vector2(46.0, 64.0),
		Vector3(44.0, 90.0, 0.0), Vector3(-22.0, 78.0, 12.0),
		-58.0, true, 0.16, 0.45, -0.15, 0.04, Vector2(-0.8, 0.8), 1.0, 1.0
	)
	# 0.32s — Момент взрывного толчка вверх
	var k2 := _p(
		Vector2(0.0, -2.5), Vector2(0.6, 0.0), -0.4, 8.0, 2.5, 0.6, 4.0,
		Vector2(28.0, 48.0), Vector2(72.0, 44.0),
		Vector3(36.0, 56.0, 10.0), Vector3(-26.0, 26.0, 24.0),
		58.0, true, 0.16, 0.62, 0.15, -0.18, Vector2(0.4, 1.4), 0.0, 0.7
	)

	# Phase 2: Takeoff (0.32 - 0.60s)
	# 0.48s — Высокий взлёт, ведущее колено взлетает вверх, корпус начинает разворот
	var k3 := _p(
		Vector2(0.0, -15.5), Vector2(0.5, 0.0), -0.6, -12.0, 0.0, 0.8, -14.0,
		Vector2(92.0, 48.0), Vector2(104.0, 52.0),
		Vector3(62.0, 102.0, 20.0), Vector3(-34.0, 28.0, 32.0),
		128.0, true, 0.16, 0.75, 0.25, -0.42, Vector2(0.8, 2.1), 0.0, 0.0
	)
	# 0.60s — Переход в верхнюю точку прыжка и скручивание таза
	var k4 := _p(
		Vector2(0.0, -22.5), Vector2(-0.4, 0.0), -0.6, -24.0, 0.0, 0.8, -22.0,
		Vector2(18.0, 72.0), Vector2(68.0, 60.0),
		Vector3(82.0, 120.0, 18.0), Vector3(-22.0, 82.0, 28.0),
		154.0, true, 0.16, 0.95, -0.20, 0.48, Vector2(-0.8, 1.4), 0.0, 0.0
	)

	# Phase 3: Aerial Wind-up (0.60 - 0.88s)
	# 0.76s — Компактная воздушная группировка с глубоким закрутом и заряженным коленом!
	var k5 := _p(
		Vector2(0.0, -25.0), Vector2(-1.0, 0.0), -0.4, -38.0, 0.0, 0.6, -32.0,
		Vector2(-84.0, 52.0), Vector2(22.0, 44.0),
		Vector3(98.0, 132.0, 14.0), Vector3(-24.0, 102.0, 26.0),
		-96.0, false, 0.16, 1.25, -0.35, 0.62, Vector2(-1.6, 0.8), 0.0, 0.0
	)
	# 0.86s — Предельный заряд перед выбросом ноги
	var k6 := _p(
		Vector2(0.0, -25.2), Vector2(-1.2, 0.0), -0.4, -46.0, 0.0, 0.8, -38.0,
		Vector2(-108.0, 40.0), Vector2(6.0, 32.0),
		Vector3(106.0, 118.0, 8.0), Vector3(-22.0, 108.0, 28.0),
		-112.0, false, 0.16, 1.32, -0.25, 0.68, Vector2(-2.0, 0.4), 0.0, 0.0
	)

	# Phase 4: Reversal Kick (0.88 - 1.12s) — горизонтальный удар ногой с коротким акцентом-удержанием!
	# 0.94s — УДАР (полностью выпрямленная ударная нога в горизонте, противовес корпуса и рук, камертон сзади!)
	var k7 := _p(
		Vector2(0.0, -23.5), Vector2(-1.6, 0.0), -0.2, -52.0, 0.0, 1.0, -40.0,
		Vector2(-124.0, 26.0), Vector2(-8.0, 24.0),
		Vector3(98.0, 6.0, -14.0), Vector3(-20.0, 102.0, 26.0),
		-116.0, true, 0.16, 1.45, 0.35, 0.76, Vector2(-2.4, -0.2), 0.0, 0.0
	)
	# 1.06s — Impact Hold (читаемое удержание пика горизонтального удара в воздухе!)
	var k8 := _p(
		Vector2(0.0, -22.2), Vector2(-1.5, 0.0), -0.2, -50.0, 0.0, 0.8, -38.0,
		Vector2(-120.0, 28.0), Vector2(-4.0, 28.0),
		Vector3(96.0, 8.0, -12.0), Vector3(-22.0, 98.0, 24.0),
		-112.0, true, 0.16, 1.35, 0.25, 0.72, Vector2(-2.0, -0.4), 0.0, 0.0
	)

	# Phase 5: Aerial Follow-through (1.12 - 1.44s)
	# 1.28s — Инерционный возврат ударной ноги и выравнивание корпуса в падении
	var k9 := _p(
		Vector2(0.0, -16.8), Vector2(-0.4, 0.0), 0.0, -18.0, 0.0, 0.4, -10.0,
		Vector2(-68.0, 42.0), Vector2(36.0, 36.0),
		Vector3(62.0, 64.0, 8.0), Vector3(-26.0, 72.0, 20.0),
		-62.0, true, 0.16, 1.15, -0.20, 0.82, Vector2(-0.8, -1.6), 0.0, 0.0
	)

	# Phase 6: Landing Preparation (1.44 - 1.72s)
	# 1.56s — Подготовка к приземлению: корпус наклоняется вперёд, свободная рука тянется к земле, ноги раскрываются!
	var k10 := _p(
		Vector2(0.0, -7.2), Vector2(0.8, 0.0), 0.2, 26.0, 2.0, 0.0, 20.0,
		Vector2(-48.0, 38.0), Vector2(56.0, 18.0),
		Vector3(56.0, 62.0, 6.0), Vector3(-38.0, 46.0, 22.0),
		-68.0, true, 0.16, 1.20, 0.18, 0.78, Vector2(1.2, -1.8), 0.0, 0.0
	)

	# Phase 7: Low Landing (1.72 - 2.04s) — низкое приземление с касанием земли свободной рукой (3-point landing)!
	# 1.82s — Контакт с землёй: глубокий упор на согнутые ноги + свободная дальняя рука опирается на пол!
	var k11 := _p(
		Vector2(0.0, 2.1), Vector2(1.6, 0.0), 0.6, 62.0, 11.0, -0.8, 46.0,
		Vector2(-58.0, 24.0), Vector2(72.0, 6.0),
		Vector3(100.0, 134.0, 0.0), Vector3(-52.0, 32.0, 24.0),
		-114.0, true, 0.16, 1.38, 0.28, 0.64, Vector2(2.2, 1.2), 1.0, 1.0
	)
	# 2.02s — Удержание массы приземления (чёткая читаемость опоры руки, камертон безопасно отведён назад!)
	var k12 := _p(
		Vector2(0.0, 1.9), Vector2(1.4, 0.0), 0.6, 58.0, 10.4, -0.6, 44.0,
		Vector2(-52.0, 28.0), Vector2(68.0, 10.0),
		Vector3(96.0, 128.0, 0.0), Vector3(-48.0, 34.0, 22.0),
		-104.0, true, 0.16, 0.98, -0.12, 0.30, Vector2(1.6, 0.9), 1.0, 1.0
	)

	# Phase 8: Recovery (2.04 - 2.64s)
	# 2.34s — Отталкивание свободной рукой от пола и контролируемый подъём корпуса
	var k13 := _p(
		Vector2(0.0, 0.6), Vector2(0.8, 0.0), 0.2, 26.0, 5.2, 0.0, 18.0,
		Vector2(-24.0, 40.0), Vector2(28.0, 42.0),
		Vector3(34.0, 62.0, 0.0), Vector3(-28.0, 38.0, 12.0),
		-52.0, true, 0.16, 0.52, 0.12, 0.08, Vector2(0.8, 0.4), 1.0, 1.0
	)
	# 2.64s — Выход в готовую боевую стойку с возвратом камертона вперёд
	var k14 := _p(
		Vector2(0.0, 0.0), Vector2(0.2, 0.0), 0.0, 10.0, 2.6, 0.0, 8.0,
		Vector2(6.0, 36.0), Vector2(-10.0, 34.0),
		Vector3(16.0, 30.0, 0.0), Vector3(-22.0, 22.0, 6.0),
		36.0, true, 0.16, 0.22, -0.05, 0.0, Vector2(0.2, 0.1), 1.0, 1.0
	)

	# Phase 9: Final Pose (2.64 - 3.20s) — чёткая сбалансированная финальная стойка!
	var k15 := k0.clone_pose()

	clip.add_keyframe(0.0000, k0, "ease_in_out")
	clip.add_keyframe(0.0563, k1, "ease_in_out")
	clip.add_keyframe(0.1000, k2, "ease_in")
	clip.add_keyframe(0.1500, k3, "ease_out")
	clip.add_keyframe(0.1875, k4, "ease_in_out")
	clip.add_keyframe(0.2375, k5, "ease_in")
	clip.add_keyframe(0.2688, k6, "ease_in")
	clip.add_keyframe(0.2938, k7, "ease_out")
	clip.add_keyframe(0.3313, k8, "ease_in_out")
	clip.add_keyframe(0.4000, k9, "ease_in_out")
	clip.add_keyframe(0.4875, k10, "ease_in")
	clip.add_keyframe(0.5688, k11, "ease_out")
	clip.add_keyframe(0.6313, k12, "ease_in_out")
	clip.add_keyframe(0.7313, k13, "ease_out")
	clip.add_keyframe(0.8250, k14, "ease_in_out")
	clip.add_keyframe(1.0000, k15, "ease_out")
	return clip


# ============================================================================== 2. POSE STRESS TEST (3.20 с, §49)
static func build_pose_stress_test() -> PFPixelPoseClip:
	var clip := PFPixelPoseClip.new()
	clip.clip_name = "pose_stress_test"
	clip.duration = STRESS_DURATION
	clip.loop = true

	# 0.00s — Нейтральная стартовая стойка
	var s0 := _p(
		Vector2.ZERO, Vector2.ZERO, 0.0, 6.0, 1.5, 0.0, 4.0,
		Vector2(6.0, 28.0), Vector2(-10.0, 26.0),
		Vector3(12.0, 18.0, 0.0), Vector3(-14.0, 14.0, 4.0),
		32.0, true, 0.16, 0.15, 0.0, 0.0, Vector2.ZERO, 1.0, 1.0
	)
	# 0.36s — 1) Глубокий присед (предельный сгиб коленей и таза!)
	var s1 := _p(
		Vector2(0.0, 1.8), Vector2(0.6, 0.0), 0.6, 28.0, 10.6, -0.6, 20.0,
		Vector2(62.0, 48.0), Vector2(46.0, 56.0),
		Vector3(78.0, 122.0, 0.0), Vector3(-24.0, 96.0, 16.0),
		78.0, true, 0.16, 0.35, 0.0, 0.05, Vector2(0.8, 0.8), 1.0, 1.0
	)
	# 0.72s — 2) Поднятие рук высоко над головой (проверка плечевого пояса и пелерины!)
	var s2 := _p(
		Vector2(0.0, -1.2), Vector2(-0.4, 0.0), -0.4, -10.0, 0.0, 1.2, -16.0,
		Vector2(166.0, 18.0), Vector2(154.0, 24.0),
		Vector3(10.0, 10.0, 0.0), Vector3(-16.0, 12.0, 4.0),
		202.0, true, 0.16, 0.25, 0.0, 0.10, Vector2(-0.6, 0.2), 1.0, 1.0
	)
	# 1.06s — 3) Максимальный сгиб локтей + перекрест рук перед корпусом (145°!)
	var s3 := _p(
		Vector2.ZERO, Vector2(0.2, 0.0), 0.0, 14.0, 3.2, 0.2, 10.0,
		Vector2(38.0, 144.0), Vector2(72.0, 128.0),
		Vector3(20.0, 36.0, 0.0), Vector3(-18.0, 30.0, 6.0),
		164.0, true, 0.16, 0.30, 0.15, 0.04, Vector2(0.4, 0.2), 1.0, 1.0
	)
	# 1.40s — 4) Максимальное подтягивание колена к груди (136°!)
	var s4 := _p(
		Vector2(0.0, -2.0), Vector2(-0.5, 0.0), -0.2, 16.0, 1.2, 0.2, 12.0,
		Vector2(-32.0, 74.0), Vector2(54.0, 68.0),
		Vector3(102.0, 136.0, 16.0), Vector3(-6.0, 18.0, 0.0),
		-16.0, true, 0.16, 0.45, -0.15, 0.15, Vector2(0.6, 0.4), 0.0, 1.0
	)
	# 1.74s — 5) Выпрямление ноги далеко вперёд в горизонте!
	var s5 := _p(
		Vector2(0.0, -1.6), Vector2(-1.0, 0.0), -0.2, -18.0, 0.8, 0.4, -12.0,
		Vector2(-68.0, 24.0), Vector2(44.0, 32.0),
		Vector3(96.0, 6.0, -14.0), Vector3(-10.0, 16.0, 0.0),
		-64.0, true, 0.16, 0.65, 0.25, 0.18, Vector2(-1.0, 0.2), 0.0, 1.0
	)
	# 2.06s — 6) Глубокий наклон корпуса вперёд с выносом свободной руки (проверка талии и Part-Local Occlusion!)
	var s6 := _p(
		Vector2(0.0, 0.8), Vector2(1.2, 0.0), 0.4, 54.0, 6.2, -0.4, 38.0,
		Vector2(-42.0, 36.0), Vector2(74.0, 18.0),
		Vector3(44.0, 66.0, 0.0), Vector3(-36.0, 34.0, 16.0),
		-86.0, true, 0.16, 0.85, 0.18, 0.28, Vector2(1.4, 0.6), 1.0, 1.0
	)
	# 2.38s — 7) Прогиб корпуса назад (проверка позвоночника и переднего борта!)
	var s7 := _p(
		Vector2(0.0, -0.4), Vector2(-0.8, 0.0), -0.2, -26.0, 1.4, 0.6, -20.0,
		Vector2(118.0, 42.0), Vector2(-38.0, 48.0),
		Vector3(24.0, 26.0, 0.0), Vector3(-28.0, 24.0, 10.0),
		142.0, true, 0.16, 0.55, -0.20, 0.12, Vector2(-1.2, 0.4), 1.0, 1.0
	)
	# 2.68s — 8) Разворот спиной 3/4 (back34, yaw=-72°)
	var s8 := _p(
		Vector2.ZERO, Vector2(-0.4, 0.0), 0.0, 10.0, 2.4, 0.2, 6.0,
		Vector2(-48.0, 40.0), Vector2(58.0, 34.0),
		Vector3(-18.0, 28.0, 6.0), Vector3(24.0, 24.0, 0.0),
		-82.0, false, 0.16, 0.80, -0.25, 0.16, Vector2(-1.4, 0.0), 1.0, 1.0
	)
	# 2.96s — 9) Разворот грудью 3/4 (front34, yaw=+68°) и раскрытие рук!
	var s9 := _p(
		Vector2.ZERO, Vector2(0.6, 0.0), 0.0, 8.0, 2.2, 0.4, 6.0,
		Vector2(86.0, 14.0), Vector2(-52.0, 26.0),
		Vector3(26.0, 26.0, 0.0), Vector3(-24.0, 22.0, 8.0),
		78.0, true, 0.16, 0.72, 0.25, 0.14, Vector2(1.2, 0.0), 1.0, 1.0
	)
	var s10 := s0.clone_pose()

	clip.add_keyframe(0.0000, s0, "ease_in_out")
	clip.add_keyframe(0.1125, s1, "ease_in_out")
	clip.add_keyframe(0.2250, s2, "ease_in_out")
	clip.add_keyframe(0.3313, s3, "ease_in_out")
	clip.add_keyframe(0.4375, s4, "ease_in_out")
	clip.add_keyframe(0.5438, s5, "ease_in_out")
	clip.add_keyframe(0.6438, s6, "ease_in_out")
	clip.add_keyframe(0.7438, s7, "ease_in_out")
	clip.add_keyframe(0.8375, s8, "ease_in_out")
	clip.add_keyframe(0.9250, s9, "ease_in_out")
	clip.add_keyframe(1.0000, s10, "ease_in_out")
	return clip


# ============================================================================== ОБЩИЕ КРИВЫЕ ПЕРЕМЕЩЕНИЯ, РАЗВОРОТА И ПРОГИБА
static func get_displacement_x(anim_id: String, t_sec: float) -> float:
	if anim_id == "aerial_reversal_kick":
		# Старт -20px -> разбег/взлёт к центру (+18px) -> лёгкий отброс/продвижение при приземлении (+18px -> +16px)
		var launch: float = _smoothstep(0.24, 0.94, t_sec) * 24.0
		var land: float = _smoothstep(1.12, 1.84, t_sec) * 14.0
		return -19.0 + launch + land
	if anim_id == "pose_stress_test":
		return 0.0
	return PFExpMotionClips.get_displacement_x(anim_id, t_sec)


static func get_body_yaw_deg(anim_id: String, t_sec: float) -> float:
	if anim_id == "aerial_reversal_kick":
		var pts: Array[Vector2] = [
			Vector2(0.00, 0.0),
			Vector2(0.18, -28.0),
			Vector2(0.48, 38.0),
			Vector2(0.60, 56.0),
			Vector2(0.76, -48.0),
			Vector2(0.94, -62.0),
			Vector2(1.08, -56.0),
			Vector2(1.32, -22.0),
			Vector2(1.56, 18.0),
			Vector2(1.82, 32.0),
			Vector2(2.34, 10.0),
			Vector2(2.64, 0.0),
			Vector2(3.20, 0.0),
		]
		for i in range(pts.size() - 1):
			if t_sec <= pts[i + 1].x:
				var a: Vector2 = pts[i]
				var b: Vector2 = pts[i + 1]
				var u: float = clampf((t_sec - a.x) / maxf(0.001, b.x - a.x), 0.0, 1.0)
				return lerpf(a.y, b.y, u)
		return 0.0
	if anim_id == "pose_stress_test":
		var pts: Array[Vector2] = [
			Vector2(0.00, 0.0),
			Vector2(2.38, 0.0),
			Vector2(2.68, -72.0),
			Vector2(2.82, 0.0),
			Vector2(2.96, 68.0),
			Vector2(3.20, 0.0),
		]
		for i in range(pts.size() - 1):
			if t_sec <= pts[i + 1].x:
				var a: Vector2 = pts[i]
				var b: Vector2 = pts[i + 1]
				var u: float = clampf((t_sec - a.x) / maxf(0.001, b.x - a.x), 0.0, 1.0)
				return lerpf(a.y, b.y, u)
		return 0.0
	return PFExpMotionClips.get_body_yaw_deg(anim_id, t_sec)


static func get_spine_arch_px(anim_id: String, t_sec: float) -> float:
	if anim_id == "aerial_reversal_kick":
		var kick_arch: float = _smoothstep(0.76, 0.96, t_sec) * (1.0 - _smoothstep(1.08, 1.36, t_sec))
		var land_curl: float = _smoothstep(1.60, 1.84, t_sec) * (1.0 - _smoothstep(2.04, 2.40, t_sec))
		return kick_arch * 1.9 - land_curl * 1.6
	if anim_id == "pose_stress_test":
		var squat_curl: float = _smoothstep(0.18, 0.36, t_sec) * (1.0 - _smoothstep(0.44, 0.64, t_sec))
		var lean_curl: float = _smoothstep(1.86, 2.06, t_sec) * (1.0 - _smoothstep(2.14, 2.30, t_sec))
		var back_arch: float = _smoothstep(2.22, 2.38, t_sec) * (1.0 - _smoothstep(2.46, 2.64, t_sec))
		return back_arch * 2.4 - squat_curl * 1.5 - lean_curl * 1.8
	return PFExpMotionClips.get_spine_arch_px(anim_id, t_sec)


static func get_stress_phase_label(t_sec: float) -> String:
	if t_sec < 0.22:
		return "Neutral Stance"
	elif t_sec < 0.56:
		return "1. Deep Squat"
	elif t_sec < 0.90:
		return "2. Arms Overhead"
	elif t_sec < 1.24:
		return "3. Tight Elbow Bend (144 deg) & Arm Cross"
	elif t_sec < 1.58:
		return "4. Knee-to-Chest Tuck (136 deg)"
	elif t_sec < 1.90:
		return "5. Forward Leg Extension"
	elif t_sec < 2.22:
		return "6. Deep Forward Torso Lean (54 deg)"
	elif t_sec < 2.52:
		return "7. Backward Spine Arch"
	elif t_sec < 2.82:
		return "8. Yaw Turn -> Back 3/4 (-72 deg)"
	elif t_sec < 3.08:
		return "9. Yaw Turn -> Front 3/4 (+68 deg)"
	return "10. Extended -> Neutral Return"


static func get_kick_phase_label(t_sec: float) -> String:
	if t_sec < 0.32:
		return "1. Preparation"
	elif t_sec < 0.60:
		return "2. Takeoff"
	elif t_sec < 0.88:
		return "3. Aerial Wind-up"
	elif t_sec < 1.12:
		return "4. Reversal Kick (Apex)"
	elif t_sec < 1.44:
		return "5. Aerial Follow-through"
	elif t_sec < 1.72:
		return "6. Landing Prep"
	elif t_sec < 2.04:
		return "7. Low 3-Point Landing"
	elif t_sec < 2.64:
		return "8. Recovery"
	return "9. Final Pose"
