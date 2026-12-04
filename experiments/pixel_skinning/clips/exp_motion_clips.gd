@tool
class_name PFExpMotionClips
extends RefCounted
## Авторская библиотека трёх экспериментальных анимаций возрастающей сложности (Части IV–VI):
## 1) dynamic_combat_run      (0.80 с, бесшовный цикл — 4 цикла за 3.20 с)
## 2) acrobatic_shoulder_roll (1.60 с активный перекат + удержание стойки до 3.20 с)
## 3) resonance_combo         (3.20 с непрерывное 3-ударное комбо: Horizontal -> Rotating Reverse -> Aerial Slam)
##
## ЧЕСТНОСТЬ ЭКСПЕРИМЕНТА (§14):
## Mira B (Current Hybrid Parts) и Mira C (Experimental Pixel Skinning) получают АБСОЛЮТНО ОДИНАКОВЫЕ
## экземпляры PFPixelPoseClip, одинаковые позы скелета PFPixelSkeleton2D, одинаковый тайминг и одинаковое
## горизонтальное перемещение get_displacement_x().
## Все позы имеют smear_alpha = 0.0 (никаких следов/эффектов, скрывающих качество персонажа, §26 и §31).

const MASTER_DURATION := 3.20
const RUN_DURATION := 0.80
const ROLL_DURATION := 1.60
const COMBO_DURATION := 3.20
## Скорость условной поверхности для бега на месте (согласована с шагом опорной стопы ~23px за 0.26с -> 88 px/с!)
const RUN_TREADMILL_SPEED_PX := 88.0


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
	piv_n: float = 0.0,
	piv_f: float = 0.0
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
	pose.item_hand = 0
	pose.item_angle_deg = item_ang
	pose.item_grip = item_grip
	pose.item_front = item_front
	pose.smear_alpha = 0.0
	pose.smear_arc_deg = 0.0
	pose.cloth_flare = cloth_flare
	pose.cloth_sway = cloth_sway
	pose.cloth_lift = cloth_lift
	pose.secondary_weight = 0.55
	pose.hair_lag = hair_lag
	pose.contact_near = ct_n
	pose.contact_far = ct_f
	pose.foot_ik_weight_near = 0.0
	pose.foot_ik_weight_far = 0.0
	pose.foot_pivot_near = piv_n
	pose.foot_pivot_far = piv_f
	pose.accent_glow = 0.45
	return pose


# ============================================================================== 1. DYNAMIC COMBAT RUN (0.80s loop)
static func build_dynamic_combat_run() -> PFPixelPoseClip:
	var clip := PFPixelPoseClip.new()
	clip.clip_name = "dynamic_combat_run"
	clip.duration = RUN_DURATION
	clip.loop = true
	clip.ease_curve = "linear"
	clip.animation_fps = 0.0

	# 0.00s (0.000) — Forward Contact (ближняя стопа принимает вес, дальняя толкается назад)
	var k0 := _p(
		Vector2(0.0, 0.2), Vector2(0.8, 0.0), 0.2, 21.0, 1.8, -0.2, 16.0,
		Vector2(-32.0, 48.0), Vector2(56.0, 68.0),
		Vector3(36.0, 14.0, -14.0), Vector3(-38.0, 28.0, 24.0),
		56.0, true, 0.16, 0.95, 0.20, 0.12, Vector2(1.8, 0.2), 1.0, 0.2, -0.7, 0.8
	)
	# 0.10s (0.125) — Compression (максимальное принятие веса, таз в нижней точке, дальнее колено складывается)
	var k1 := _p(
		Vector2(0.0, 1.4), Vector2(0.4, 0.0), 0.9, 25.0, 4.4, -0.8, 19.0,
		Vector2(-16.0, 62.0), Vector2(30.0, 76.0),
		Vector3(10.0, 38.0, 0.0), Vector3(-24.0, 108.0, 34.0),
		64.0, true, 0.16, 1.05, -0.10, 0.05, Vector2(2.0, 0.9), 1.0, 0.0, 0.0, 0.0
	)
	# 0.20s (0.250) — Passing (дальняя нога резко проходит под корпусом с сильным сгибом колена 116°!)
	var k2 := _p(
		Vector2(0.0, -0.4), Vector2(0.6, 0.0), -0.3, 22.0, 1.6, 0.2, 17.0,
		Vector2(14.0, 72.0), Vector2(-14.0, 56.0),
		Vector3(-18.0, 20.0, 10.0), Vector3(48.0, 116.0, 28.0),
		48.0, true, 0.16, 1.15, -0.25, 0.18, Vector2(2.2, -0.1), 0.8, 0.0, 0.6, 0.0
	)
	# 0.30s (0.375) — Push-off & Flight (мощное отталкивание, обе стопы в воздухе!)
	var k3 := _p(
		Vector2(0.0, -3.4), Vector2(1.0, 0.0), -0.8, 17.0, 0.0, 0.6, 13.0,
		Vector2(36.0, 62.0), Vector2(-42.0, 52.0),
		Vector3(-44.0, 22.0, 34.0), Vector3(46.0, 44.0, -8.0),
		42.0, true, 0.16, 1.28, 0.15, 0.32, Vector2(2.4, -0.5), 0.0, 0.0, 1.0, 0.0
	)
	# 0.40s (0.500) — Opposite Contact (дальняя нога принимает вес, ближняя вытянута назад)
	var k4 := _p(
		Vector2(0.0, 0.2), Vector2(0.8, 0.0), 0.2, 21.0, 1.8, -0.2, 16.0,
		Vector2(28.0, 54.0), Vector2(-38.0, 56.0),
		Vector3(-38.0, 28.0, 24.0), Vector3(36.0, 14.0, -14.0),
		46.0, true, 0.16, 0.95, -0.20, 0.12, Vector2(1.8, 0.2), 0.2, 1.0, 0.8, -0.7
	)
	# 0.50s (0.625) — Opposite Compression (дальний опорный шаг, ближнее колено глубоко сгибается)
	var k5 := _p(
		Vector2(0.0, 1.4), Vector2(0.4, 0.0), 0.9, 25.0, 4.4, -0.8, 19.0,
		Vector2(6.0, 64.0), Vector2(-12.0, 66.0),
		Vector3(-24.0, 108.0, 34.0), Vector3(10.0, 38.0, 0.0),
		58.0, true, 0.16, 1.05, 0.10, 0.05, Vector2(2.0, 0.9), 0.0, 1.0, 0.0, 0.0
	)
	# 0.60s (0.750) — Opposite Passing (ближняя нога с коленом 116° проносится вперёд!)
	var k6 := _p(
		Vector2(0.0, -0.4), Vector2(0.6, 0.0), -0.3, 22.0, 1.6, 0.2, 17.0,
		Vector2(-18.0, 56.0), Vector2(24.0, 74.0),
		Vector3(48.0, 116.0, 28.0), Vector3(-18.0, 20.0, 10.0),
		62.0, true, 0.16, 1.15, 0.25, 0.18, Vector2(2.2, -0.1), 0.0, 0.8, 0.0, 0.6
	)
	# 0.70s (0.875) — Opposite Push-off & Flight (вторая фаза полёта!)
	var k7 := _p(
		Vector2(0.0, -3.4), Vector2(1.0, 0.0), -0.8, 17.0, 0.0, 0.6, 13.0,
		Vector2(-38.0, 46.0), Vector2(54.0, 64.0),
		Vector3(46.0, 44.0, -8.0), Vector3(-44.0, 22.0, 34.0),
		60.0, true, 0.16, 1.28, -0.15, 0.32, Vector2(2.4, -0.5), 0.0, 0.0, 0.0, 1.0
	)

	clip.add_keyframe(0.000, k0, "ease_in_out")
	clip.add_keyframe(0.125, k1, "ease_in")
	clip.add_keyframe(0.250, k2, "ease_out")
	clip.add_keyframe(0.375, k3, "ease_in_out")
	clip.add_keyframe(0.500, k4, "ease_in_out")
	clip.add_keyframe(0.625, k5, "ease_in")
	clip.add_keyframe(0.750, k6, "ease_out")
	clip.add_keyframe(0.875, k7, "ease_in_out")
	clip.add_keyframe(1.000, k0.clone_pose(), "ease_in_out")
	return clip


# ============================================================================== 2. ACROBATIC SHOULDER ROLL (1.60s)
static func build_acrobatic_shoulder_roll() -> PFPixelPoseClip:
	var clip := PFPixelPoseClip.new()
	clip.clip_name = "acrobatic_shoulder_roll"
	clip.duration = ROLL_DURATION
	clip.loop = false
	clip.ease_curve = "ease_in_out"
	clip.animation_fps = 0.0

	# 0.00s (0.000) — Боевая стойка перед уклонением
	var r0 := _p(
		Vector2(0.0, 0.0), Vector2(0.0, 0.0), 0.0, 6.0, 1.2, 0.0, 4.0,
		Vector2(-10.0, 28.0), Vector2(26.0, 26.0),
		Vector3(-12.0, 10.0, 0.0), Vector3(18.0, 12.0, 0.0),
		36.0, true, 0.16, 0.15, 0.0, 0.0, Vector2.ZERO, 1.0, 1.0
	)
	# 0.16s (0.100) — Anticipation (глубокий присед, сжатие пружины, рука готовится принять опору, камертон отведён безопасно)
	var r1 := _p(
		Vector2(0.0, 1.8), Vector2(1.2, 0.0), 0.6, 42.0, 9.2, -0.8, 22.0,
		Vector2(-44.0, 64.0), Vector2(88.0, 22.0),
		Vector3(44.0, 92.0, 0.0), Vector3(-16.0, 74.0, 14.0),
		-38.0, true, 0.16, 0.55, 0.0, 0.10, Vector2(1.4, 0.8), 1.0, 1.0
	)
	# 0.30s (0.1875) — Dive (резкий толчок ногами, тело летит вперёд и вниз к плечу)
	var r2 := _p(
		Vector2(0.0, -1.5), Vector2(1.5, 0.0), 0.0, 86.0, 7.5, -0.4, 62.0,
		Vector2(-12.0, 98.0), Vector2(118.0, 28.0),
		Vector3(-56.0, 18.0, 36.0), Vector3(-38.0, 32.0, 30.0),
		-88.0, true, 0.16, 1.25, 0.1, 0.45, Vector2(2.2, -0.4), 0.0, 0.0
	)
	# 0.44s (0.275) — Shoulder Contact & Tuck Entry (касание плечом строго на уровне пола, колени к груди!)
	var r3 := _p(
		Vector2(0.0, -3.5), Vector2(0.0, 0.0), 0.0, 134.0, 10.0, -1.0, 112.0,
		Vector2(54.0, 118.0), Vector2(96.0, 92.0),
		Vector3(-124.0, 128.0, 42.0), Vector3(-106.0, 122.0, 38.0),
		-146.0, true, 0.16, 1.10, 0.2, 0.72, Vector2(1.6, -1.2), 0.0, 0.0
	)
	# 0.58s (0.3625) — INVERTED APEX (полный перевёрнутый перекат через плечо на полу, бёдра над плечами!)
	var r4 := _p(
		Vector2(0.0, -8.0), Vector2(0.0, 0.0), 0.0, 198.0, 6.2, -1.0, 178.0,
		Vector2(92.0, 124.0), Vector2(82.0, 118.0),
		Vector3(-212.0, 134.0, 36.0), Vector3(-194.0, 128.0, 32.0),
		-212.0, true, 0.16, 0.90, -0.1, 0.85, Vector2(0.6, -1.8), 0.0, 0.0
	)
	# 0.72s (0.450) — Rolling Out (выход из переворота 276°, ноги разворачиваются к опоре)
	var r5 := _p(
		Vector2(0.0, -4.0), Vector2(0.6, 0.0), 0.0, 276.0, 8.8, -0.6, 256.0,
		Vector2(78.0, 108.0), Vector2(54.0, 96.0),
		Vector3(-296.0, 114.0, 26.0), Vector3(-280.0, 120.0, 24.0),
		-268.0, true, 0.16, 1.05, -0.2, 0.62, Vector2(-1.0, -0.8), 0.0, 0.0
	)
	# 0.86s (0.5375) — Exit Plant (выход на переднюю стопу в низком динамичном выпаде, lean=394° ≡ +34°!)
	var r6 := _p(
		Vector2(0.0, 1.6), Vector2(1.2, 0.0), 0.6, 394.0, 9.0, -0.4, 376.0,
		Vector2(44.0, 74.0), Vector2(-36.0, 48.0),
		Vector3(-320.0, 68.0, 0.0), Vector3(-396.0, 56.0, 20.0),
		-308.0, true, 0.16, 1.25, 0.25, 0.35, Vector2(2.2, 0.4), 1.0, 0.6
	)
	# 1.08s (0.675) — Recovery (выпрямление корпуса, перехват камертона в боевое положение)
	var r7 := _p(
		Vector2(0.0, 0.4), Vector2(0.4, 0.0), 0.2, 376.0, 3.6, 0.2, 368.0,
		Vector2(14.0, 46.0), Vector2(-12.0, 36.0),
		Vector3(-344.0, 28.0, 0.0), Vector3(-378.0, 24.0, 6.0),
		-322.0, true, 0.16, 0.65, -0.18, 0.10, Vector2(1.0, 0.3), 1.0, 1.0
	)
	# 1.34s (0.8375) — Settle Overshoot (лёгкий естественный довод плеч и плаща)
	var r8 := _p(
		Vector2(0.0, -0.2), Vector2(-0.2, 0.0), -0.3, 364.0, 0.8, 0.3, 362.0,
		Vector2(-12.0, 26.0), Vector2(24.0, 24.0),
		Vector3(-371.0, 9.0, 0.0), Vector3(-342.0, 11.0, 0.0),
		-326.0, true, 0.16, 0.28, 0.12, 0.0, Vector2(0.3, 0.0), 1.0, 1.0
	)
	# 1.60s (1.000) — Финальная устойчивая боевая стойка (удерживается до 3.20с!)
	var r9 := _p(
		Vector2(0.0, 0.0), Vector2(0.0, 0.0), 0.0, 366.0, 1.2, 0.0, 364.0,
		Vector2(-10.0, 28.0), Vector2(26.0, 26.0),
		Vector3(-372.0, 10.0, 0.0), Vector3(-342.0, 12.0, 0.0),
		-324.0, true, 0.16, 0.18, 0.0, 0.0, Vector2.ZERO, 1.0, 1.0
	)

	clip.add_keyframe(0.0000, r0, "ease_in")
	clip.add_keyframe(0.1000, r1, "ease_in")
	clip.add_keyframe(0.1875, r2, "linear")
	clip.add_keyframe(0.2750, r3, "linear")
	clip.add_keyframe(0.3625, r4, "linear")
	clip.add_keyframe(0.4500, r5, "linear")
	clip.add_keyframe(0.5375, r6, "ease_out")
	clip.add_keyframe(0.6750, r7, "ease_in_out")
	clip.add_keyframe(0.8375, r8, "ease_out")
	clip.add_keyframe(1.0000, r9, "ease_out")
	return clip


# ============================================================================== 3. RESONANCE COMBO (3.20s — 3 удара)
static func build_resonance_combo() -> PFPixelPoseClip:
	var clip := PFPixelPoseClip.new()
	clip.clip_name = "resonance_combo"
	clip.duration = COMBO_DURATION
	clip.loop = false
	clip.ease_curve = "ease_in_out"
	clip.animation_fps = 0.0

	# --- УДАР 1: Wide Horizontal Strike (0.00 - 0.76s) ---
	# 0.00s — Стойка
	var c0 := _p(
		Vector2(0.0, 0.0), Vector2(0.0, 0.0), 0.0, 6.0, 1.2, 0.0, 4.0,
		Vector2(-10.0, 28.0), Vector2(26.0, 24.0),
		Vector3(-12.0, 10.0, 0.0), Vector3(18.0, 12.0, 0.0),
		34.0, true, 0.16, 0.18, 0.0, 0.0, Vector2.ZERO, 1.0, 1.0
	)
	# 0.22s (0.0688) — Anticipation (замах камертоном за спину, вес на заднюю ногу, корпус скручен)
	var c1 := _p(
		Vector2(0.0, 1.2), Vector2(-2.2, 0.0), 0.6, -12.0, 4.2, -0.4, -4.0,
		Vector2(-68.0, 54.0), Vector2(68.0, 56.0),
		Vector3(-28.0, 38.0, -4.0), Vector3(24.0, 26.0, 0.0),
		-86.0, false, 0.16, 0.45, -0.25, 0.05, Vector2(-1.4, 0.4), 1.0, 1.0
	)
	# 0.38s (0.1188) — Acceleration (шаг вперёд, разворот таза и корпуса, оружие выходит вперёд)
	var c2 := _p(
		Vector2(0.0, 0.8), Vector2(1.0, 0.0), 0.2, 18.0, 4.8, 0.4, 14.0,
		Vector2(38.0, 34.0), Vector2(-22.0, 42.0),
		Vector3(34.0, 36.0, -6.0), Vector3(-34.0, 26.0, 16.0),
		58.0, true, 0.16, 0.95, 0.15, 0.12, Vector2(1.8, 0.1), 1.0, 0.8
	)
	# 0.48s (0.1500) — STRIKE 1 APEX (широкий размашистый горизонтальный удар перед корпусом!)
	var c3 := _p(
		Vector2(0.0, 1.0), Vector2(2.2, 0.0), 0.4, 26.0, 5.4, 0.8, 22.0,
		Vector2(102.0, 10.0), Vector2(-58.0, 36.0),
		Vector3(44.0, 48.0, 0.0), Vector3(-44.0, 22.0, 20.0),
		94.0, true, 0.16, 1.30, 0.30, 0.22, Vector2(2.4, 0.2), 1.0, 0.8
	)
	# 0.70s (0.2188) — Follow-through 1 (инерция удара, подготовка ко 2-му удару)
	var c4 := _p(
		Vector2(0.0, 0.6), Vector2(1.6, 0.0), 0.2, 20.0, 4.2, 0.4, 16.0,
		Vector2(126.0, 26.0), Vector2(-42.0, 54.0),
		Vector3(38.0, 40.0, 0.0), Vector3(-34.0, 30.0, 12.0),
		134.0, true, 0.16, 0.90, -0.15, 0.10, Vector2(1.2, 0.2), 1.0, 1.0
	)

	# --- УДАР 2: Rotating Reverse Strike (0.76 - 1.60s) ---
	# 0.90s (0.2812) — Transition into Spin (перенос веса, подтягивание оружия, начало разворота)
	var c5 := _p(
		Vector2(0.0, 0.8), Vector2(0.4, 0.0), 0.2, 12.0, 4.6, 0.2, 8.0,
		Vector2(110.0, 74.0), Vector2(36.0, 62.0),
		Vector3(14.0, 44.0, 0.0), Vector3(-16.0, 48.0, 10.0),
		168.0, true, 0.16, 0.85, 0.35, 0.18, Vector2(-0.8, 0.4), 1.0, 0.5
	)
	# 1.10s (0.3438) — BODY ROTATION (настоящий разворот корпуса спиной 3/4, плащ и руки в движении!)
	var c6 := _p(
		Vector2(0.0, 0.4), Vector2(-0.8, 0.0), 0.0, 14.0, 4.2, 0.4, 8.0,
		Vector2(-68.0, 36.0), Vector2(76.0, 26.0),
		Vector3(-26.0, 36.0, 10.0), Vector3(36.0, 28.0, -6.0),
		-112.0, false, 0.16, 1.35, -0.40, 0.30, Vector2(-2.2, 0.0), 0.6, 1.0
	)
	# 1.28s (0.4000) — REVERSE STRIKE APEX (мощный широкий обратный удар с выходом из вращения!)
	var c7 := _p(
		Vector2(0.0, 1.2), Vector2(2.0, 0.0), 0.4, 24.0, 5.6, 0.8, 20.0,
		Vector2(92.0, 12.0), Vector2(-64.0, 32.0),
		Vector3(42.0, 46.0, 0.0), Vector3(-40.0, 32.0, 18.0),
		86.0, true, 0.16, 1.40, 0.45, 0.26, Vector2(2.4, 0.3), 1.0, 0.8
	)
	# 1.50s (0.4688) — Transition to Jump (глубокий заряд коленей перед прыжком!)
	var c8 := _p(
		Vector2(0.0, 2.0), Vector2(0.8, 0.0), 0.8, 26.0, 9.6, -0.8, 18.0,
		Vector2(-32.0, 56.0), Vector2(54.0, 74.0),
		Vector3(46.0, 94.0, 0.0), Vector3(-18.0, 86.0, 12.0),
		18.0, true, 0.16, 0.65, -0.10, 0.05, Vector2(1.2, 1.0), 1.0, 1.0
	)

	# --- УДАР 3: Aerial Resonance Slam (1.60 - 3.20s) ---
	# 1.74s (0.5438) — Jump Takeoff (мощный прыжок вверх, ноги выпрямляются, камертон взлетает!)
	var c9 := _p(
		Vector2(0.0, -13.5), Vector2(0.6, 0.0), -0.6, -8.0, 0.0, 0.8, -14.0,
		Vector2(138.0, 40.0), Vector2(106.0, 56.0),
		Vector3(-14.0, 16.0, 30.0), Vector3(-34.0, 32.0, 34.0),
		172.0, true, 0.16, 0.55, 0.15, -0.35, Vector2(0.6, 2.0), 0.0, 0.0
	)
	# 1.98s (0.6188) — AERIAL APEX & OVERHEAD PREPARATION (верхняя точка прыжка, прогиб спины, замах над головой!)
	var c10 := _p(
		Vector2(0.0, -21.0), Vector2(-0.8, 0.0), -0.8, -22.0, 0.0, 1.2, -24.0,
		Vector2(168.0, 26.0), Vector2(142.0, 48.0),
		Vector3(38.0, 88.0, 26.0), Vector3(-26.0, 78.0, 30.0),
		226.0, true, 0.16, 0.85, -0.20, 0.65, Vector2(-1.4, 1.4), 0.0, 0.0
	)
	# 2.18s (0.6812) — DESCENDING HEAVY STRIKE (молниеносное диагональное обрушение сверху вниз!)
	var c11 := _p(
		Vector2(0.0, -9.0), Vector2(1.4, 0.0), 0.0, 26.0, 2.2, 0.6, 20.0,
		Vector2(106.0, 12.0), Vector2(-36.0, 48.0),
		Vector3(44.0, 48.0, 12.0), Vector3(-32.0, 56.0, 26.0),
		104.0, true, 0.16, 1.20, 0.25, 0.80, Vector2(1.6, -1.6), 0.0, 0.0
	)
	# 2.34s (0.7312) — IMPACT & HEAVY LANDING (ударное приземление, вес, глубина, мощь!)
	var c12 := _p(
		Vector2(0.0, 2.0), Vector2(2.4, 0.0), 1.0, 38.0, 10.8, -1.0, 28.0,
		Vector2(56.0, 16.0), Vector2(-68.0, 40.0),
		Vector3(48.0, 102.0, 0.0), Vector3(-42.0, 68.0, 22.0),
		44.0, true, 0.16, 1.35, 0.35, 0.72, Vector2(2.4, 1.2), 1.0, 1.0
	)
	# 2.52s (0.7875) — Impact Hold (удержание массы удара!)
	var c13 := _p(
		Vector2(0.0, 1.6), Vector2(2.0, 0.0), 0.8, 34.0, 9.6, -0.8, 26.0,
		Vector2(52.0, 18.0), Vector2(-62.0, 44.0),
		Vector3(46.0, 96.0, 0.0), Vector3(-40.0, 64.0, 20.0),
		42.0, true, 0.16, 0.95, -0.15, 0.28, Vector2(1.6, 0.9), 1.0, 1.0
	)
	# 2.84s (0.8875) — Controlled Recovery (подъём и возврат оружия в стойку)
	var c14 := _p(
		Vector2(0.0, 0.4), Vector2(0.6, 0.0), 0.2, 14.0, 3.6, 0.0, 10.0,
		Vector2(10.0, 38.0), Vector2(-6.0, 36.0),
		Vector3(14.0, 32.0, 0.0), Vector3(-22.0, 26.0, 6.0),
		36.0, true, 0.16, 0.45, 0.12, 0.04, Vector2(0.6, 0.2), 1.0, 1.0
	)
	# 3.20s (1.0000) — Final Combat Pose (финальная устойчивая боевая стойка!)
	var c15 := c0.clone_pose()

	clip.add_keyframe(0.0000, c0, "ease_in_out")
	clip.add_keyframe(0.0688, c1, "ease_in_out")
	clip.add_keyframe(0.1188, c2, "ease_in")
	clip.add_keyframe(0.1500, c3, "ease_out")
	clip.add_keyframe(0.2188, c4, "ease_in_out")
	clip.add_keyframe(0.2812, c5, "ease_in")
	clip.add_keyframe(0.3438, c6, "linear")
	clip.add_keyframe(0.4000, c7, "ease_out")
	clip.add_keyframe(0.4688, c8, "ease_in_out")
	clip.add_keyframe(0.5438, c9, "ease_out")
	clip.add_keyframe(0.6188, c10, "ease_in_out")
	clip.add_keyframe(0.6812, c11, "ease_in")
	clip.add_keyframe(0.7312, c12, "ease_out")
	clip.add_keyframe(0.7875, c13, "ease_in_out")
	clip.add_keyframe(0.8875, c14, "ease_out")
	clip.add_keyframe(1.0000, c15, "ease_out")
	return clip


# ============================================================================== ОБЩИЕ КРИВЫЕ ПЕРЕМЕЩЕНИЯ И РАЗВОРОТА
static func _smoothstep(a: float, b: float, x: float) -> float:
	var t: float = clampf((x - a) / maxf(0.0001, b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Синхронное горизонтальное перемещение персонажа внутри ячейки (100% одинаковое для Mira A, B и C!).
static func get_displacement_x(anim_id: String, t_sec: float) -> float:
	match anim_id:
		"dynamic_combat_run":
			# Бег на месте с движущейся поверхностью (§18)
			return 0.0
		"acrobatic_shoulder_roll":
			# Старт -20px -> перекат вперёд 0.16..0.94с -> финиш +20px (удерживается до 3.20с)
			var u: float = _smoothstep(0.14, 0.96, t_sec)
			return lerpf(-20.0, 20.0, u)
		"resonance_combo":
			# Старт -22px -> шаг Удар 1 (+12px) -> шаг Удар 2 (+12px) -> прыжок Удар 3 (+20px) -> +22px
			var s1: float = _smoothstep(0.24, 0.56, t_sec) * 12.0
			var s2: float = _smoothstep(0.82, 1.32, t_sec) * 12.0
			var s3: float = _smoothstep(1.58, 2.34, t_sec) * 20.0
			return -22.0 + s1 + s2 + s3
	return 0.0


## Угол разворота корпуса вокруг вертикальной оси (используется Mira A для ракурсных кадров и Mira C для 3-ракурсного торса/головы).
static func get_body_yaw_deg(anim_id: String, t_sec: float) -> float:
	if anim_id != "resonance_combo":
		return 0.0
	# Удар 1: замах (-38°), удар (+48°), довод (+56°)
	# Удар 2: полный оборот через спину (+56° -> -78° back34 -> +32° front34 -> 0°)
	# Удар 3: раскрытие груди в прыжке (+24° -> 0°)
	var pts: Array[Vector2] = [
		Vector2(0.00, 0.0),
		Vector2(0.22, -38.0),
		Vector2(0.42, 46.0),
		Vector2(0.70, 56.0),
		Vector2(0.90, 64.0),
		Vector2(1.02, -52.0),
		Vector2(1.12, -78.0),
		Vector2(1.22, -40.0),
		Vector2(1.30, 34.0),
		Vector2(1.50, 0.0),
		Vector2(1.98, 26.0),
		Vector2(2.26, 0.0),
		Vector2(3.20, 0.0),
	]
	for i in range(pts.size() - 1):
		if t_sec <= pts[i + 1].x:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var u: float = clampf((t_sec - a.x) / maxf(0.001, b.x - a.x), 0.0, 1.0)
			return lerpf(a.y, b.y, u)
	return 0.0


## Прогиб/округление позвоночника (px по нормали вперёд: - = круглая спина, + = прогиб назад)
static func get_spine_arch_px(anim_id: String, t_sec: float) -> float:
	if anim_id == "acrobatic_shoulder_roll":
		# В группировке переката спина округляется дугой
		var roll_w: float = _smoothstep(0.24, 0.44, t_sec) * (1.0 - _smoothstep(0.72, 0.92, t_sec))
		return -2.4 * roll_w
	if anim_id == "resonance_combo":
		# Прогиб груди в верхней точке прыжка (1.84..2.08с) и резкий наклон вперёд на ударе (2.18..2.44с)
		var air_arch: float = _smoothstep(1.70, 1.98, t_sec) * (1.0 - _smoothstep(2.04, 2.20, t_sec))
		var slam_curl: float = _smoothstep(2.14, 2.34, t_sec) * (1.0 - _smoothstep(2.50, 2.84, t_sec))
		return air_arch * 2.4 - slam_curl * 1.8
	return 0.0
